const std = @import("std");
const assert = std.debug.assert;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const Pair = @import("fitting.zig").Pair;
const Placement = @import("placement.zig").Placement;
const Range = @import("../python.zig").Range;
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const onset = @import("onset.zig");
const ownership = @import("ownership.zig");
const power = @import("power.zig");

pub fn own(placement: *Placement, clause: u32) error{Overflow}!void {
    const tree = placement.tree;

    assert(tree.kind_at(clause) == .match_case);

    const top = tree.child_first_of(clause) orelse return;
    const end = tree.at(top).token_end;

    assert(clause < top);

    var broken = hollows(placement, top);
    var closed: u32 = 0;

    for (top..tree.count()) |index| {
        const node: u32 = @intCast(index);
        const held = tree.at(node);
        if (held.token_start >= end) break;
        if (!is_pattern(held.kind)) continue;

        const pair = pair_of(placement, node);
        const nested = pair != null and node != top;
        const hides = nested or brackets(placement, node);

        if (hides) closed = @max(closed, held.token_end);

        if (pair) |*value| {
            if (node != top) try own_outside(placement, node, value);

            try own_pair(placement, node, value, node == top);
        }

        const exposed = held.token_start >= closed;

        switch (held.kind) {
            .match_as => broken = broken or (exposed and trails_alias(placement, node)),
            .match_or => {
                const led = try own_alternatives(placement, node);

                broken = broken or (exposed and led);
            },
            else => {},
        }
    }

    broken = broken or expands(placement, top);

    if (heads_comment(placement, top)) |comment| {
        try placement.moves(.{
            .at = tree.at(top).token_start,
            .comment = comment,
            .order = comment,
            .own_line = false,
            .rank = .head,
        });
    }

    if (!broken) return own_bare(placement, clause);
    if (pair_of(placement, top)) |outer| return placement.binds(outer.open_at);
    return placement.wraps_whole(top);
}

pub fn own_bare(placement: *Placement, clause: u32) error{Overflow}!void {
    const tree = placement.tree;

    assert(clause < tree.count());

    if (tree.kind_at(clause) != .match_case) return;

    const top = tree.child_first_of(clause) orelse return;

    assert(clause < top);

    if (tree.kind_at(top) != .match_sequence) return;
    if (brackets(placement, top)) return;

    const first = tree.child_first_of(top) orelse return;
    const sole = tree.sibling_next_of(first) == null;
    const wrapped = sole or leads_grouped(placement, top);

    if (wrapped) return placement.wraps_whole(top);
}

pub fn heads(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.raw[position] != .identifier) return false;
    return std.mem.eql(u8, emitter.tokens[position].text(emitter.source), "case");
}

pub fn breaks_alias(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.raw[position] != .as_keyword) return false;
    if (!onset.cased(emitter)) return false;

    const close_at = emitter.prior_token_before(position) orelse return false;
    if (emitter.raw[close_at] != .paren_close) return false;

    const last = emitter.prior_token_before(close_at) orelse return false;
    if (emitter.raw[last] != .comment) return false;

    const open_at = emitter.opened_at(close_at) orelse return false;
    return groups(emitter, .{ .end = close_at, .start = open_at });
}

fn groups(emitter: *const Emitter, range: Range) bool {
    assert(emitter.raw[range.start] == .paren_open);
    assert(emitter.raw[range.end] == .paren_close);

    const before = emitter.prior_token_before(range.start) orelse return false;
    if (emitter.raw[before] == .identifier) return before == emitter.line_first_at;

    var depth: u32 = 0;
    var held = false;

    for (emitter.raw[range.start + 1 .. range.end]) |kind| {
        const skipped = is_layout(kind) or kind == .comment;
        if (skipped) continue;

        held = true;

        if (depth == 0) {
            if (kind == .comma) return false;
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -= 1;
    }

    assert(depth == 0);

    return held;
}

pub fn closes(placement: *const Placement, bounds: struct { node: u32, position: u32 }) bool {
    assert(bounds.node < placement.tree.count());
    assert(bounds.position < placement.emitter.raw.len);

    if (placement.emitter.raw[bounds.position] != .paren_close) return false;
    if (!is_pattern(placement.tree.kind_at(bounds.node))) return false;

    const pair = pair_of(placement, bounds.node) orelse return false;
    if (pair.close_at != bounds.position) return false;

    return listed(placement, .{
        .node = bounds.node,
        .prior = placement.significant_before(pair.open_at),
    });
}

fn heads_comment(placement: *const Placement, top: u32) ?u32 {
    assert(top < placement.tree.count());

    const held = placement.tree.at(top);

    assert(held.token_start + 1 < placement.emitter.raw.len);

    if (held.kind != .match_sequence) return null;
    if (!leads_grouped(placement, top)) return null;

    const comment = held.token_start + 1;
    if (placement.emitter.raw[comment] != .comment) return null;
    return if (placement.emitter.heads_line(comment)) null else comment;
}

fn own_alternatives(placement: *Placement, node: u32) error{Overflow}!bool {
    const tree = placement.tree;

    assert(tree.kind_at(node) == .match_or);

    const first = tree.child_first_of(node) orelse return false;
    var child = tree.sibling_next_of(first);
    var led = false;

    for (0..tree.count()) |_| {
        const operand = child orelse break;

        child = tree.sibling_next_of(operand);

        const pair = pair_of(placement, operand) orelse continue;
        const operator = placement.significant_before(pair.open_at);

        assert(placement.emitter.raw[operator] == .bar);

        for (pair.open_at..pair.inner_start) |index| {
            const position: u32 = @intCast(index);
            if (placement.emitter.raw[position] != .comment) continue;

            led = true;

            try placement.moves(.{
                .at = operator,
                .comment = position,
                .order = position,
                .own_line = true,
                .rank = .lead,
            });
        }
    }

    return led;
}

fn trails_alias(placement: *const Placement, node: u32) bool {
    assert(placement.tree.kind_at(node) == .match_as);

    const inner = placement.tree.child_first_of(node) orelse return false;

    assert(node < inner);

    const pair = pair_of(placement, inner) orelse return false;
    return noted(placement, .{ .end = pair.close_at, .start = pair.inner_end });
}

fn own_pair(
    placement: *Placement,
    node: u32,
    pair: *const Pair,
    top: bool,
) error{Overflow}!void {
    assert(node < placement.tree.count());
    assert(pair.open_at < pair.inner_start);
    assert(pair.inner_end <= pair.close_at);

    const whole = top and releases(placement, node, pair);

    try drops(placement, pair, whole);

    if (whole) {
        try ownership.joins(placement, .{ .end = pair.inner_end, .start = pair.inner_start });

        return ownership.trails(placement, node, pair);
    }

    if (!alternates(placement, node)) {
        try ownership.leads(
            placement,
            .{ .end = pair.inner_start, .start = pair.open_at + 1 },
            false,
        );
    }

    return ownership.restyle(placement, .{ .end = pair.close_at, .start = pair.inner_end });
}

fn own_outside(placement: *Placement, node: u32, pair: *const Pair) error{Overflow}!void {
    assert(node < placement.tree.count());
    assert(pair.open_at < pair.inner_start);
    assert(pair.inner_end <= pair.close_at);

    const emitter = placement.emitter;
    const prior = placement.significant_before(pair.open_at);
    if (!listed(placement, .{ .node = node, .prior = prior })) return;

    for (prior + 1..pair.open_at) |index| {
        const position: u32 = @intCast(index);
        if (emitter.raw[position] != .comment) continue;
        if (!emitter.heads_line(position)) continue;
        if (!leads_inside(placement, .{ .node = node, .prior = prior })) continue;

        try placement.moves(.{
            .at = pair.open_at + 1,
            .comment = position,
            .order = position,
            .own_line = true,
            .rank = .lead,
        });
    }

    const next = power.significant_after(emitter, pair.close_at) orelse return;
    const parted = emitter.raw[next] == .bar or emitter.raw[next] == .comma;
    const after = if (parted) power.significant_after(emitter, next) orelse return else next;
    const last = is_close(emitter.raw[after]);
    var own_line = lined(placement, .{ .end = pair.close_at, .start = pair.inner_end });

    for (pair.close_at + 1..after) |index| {
        const position: u32 = @intCast(index);
        if (emitter.raw[position] != .comment) continue;

        const heads_line = emitter.heads_line(position);

        if (heads_line) {
            if (!last) return;

            own_line = true;
        }

        try placement.moves(.{
            .at = pair.close_at,
            .comment = position,
            .order = position,
            .own_line = own_line,
            .rank = .trail,
        });
    }
}

fn lined(placement: *const Placement, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= placement.emitter.raw.len);

    for (range.start..range.end) |index| {
        const position: u32 = @intCast(index);
        if (placement.emitter.raw[position] != .comment) continue;
        if (placement.emitter.heads_line(position)) return true;
    }

    return false;
}

fn listed(placement: *const Placement, options: struct { node: u32, prior: u32 }) bool {
    assert(is_pattern(placement.tree.kind_at(options.node)));
    assert(options.prior < placement.emitter.raw.len);

    const parent = placement.tree.parent_of(options.node) orelse return false;

    return switch (placement.tree.kind_at(parent)) {
        .match_class => placement.emitter.raw[options.prior] != .equal,
        .match_mapping, .match_sequence => true,
        .match_or => placement.tree.sibling_next_of(options.node) != null,
        else => false,
    };
}

fn leads_inside(placement: *const Placement, options: struct { node: u32, prior: u32 }) bool {
    assert(is_pattern(placement.tree.kind_at(options.node)));
    assert(options.prior < placement.emitter.raw.len);

    if (placement.emitter.raw[options.prior] == .colon) return false;

    const parent = placement.tree.parent_of(options.node) orelse return false;
    return placement.tree.kind_at(parent) != .match_or;
}

fn alternates(placement: *const Placement, node: u32) bool {
    assert(is_pattern(placement.tree.kind_at(node)));

    const parent = placement.tree.parent_of(node) orelse return false;
    if (placement.tree.kind_at(parent) != .match_or) return false;
    return placement.tree.child_first_of(parent) != node;
}

fn drops(placement: *Placement, pair: *const Pair, whole: bool) error{Overflow}!void {
    const raw = placement.emitter.raw;

    assert(raw[pair.open_at] == .paren_open);
    assert(raw[pair.close_at] == .paren_close);

    for (pair.open_at..pair.inner_start) |index| {
        const position: u32 = @intCast(index);
        if (raw[position] != .paren_open) continue;

        const kept = position == pair.open_at and !whole;
        if (kept) continue;

        try placement.drops(position);
    }

    for (pair.inner_end..pair.close_at + 1) |index| {
        const position: u32 = @intCast(index);
        if (raw[position] != .paren_close) continue;

        const kept = position == pair.close_at and !whole;
        if (kept) continue;

        try placement.drops(position);
    }
}

fn releases(placement: *const Placement, node: u32, pair: *const Pair) bool {
    assert(node < placement.tree.count());
    assert(pair.open_at < pair.inner_start);

    switch (placement.tree.kind_at(node)) {
        .match_class => if (named_apart(placement, node)) return false,
        .match_mapping, .match_sequence => {},
        else => return false,
    }

    if (noted(placement, .{ .end = pair.inner_start, .start = pair.open_at })) return false;

    return !lined(placement, .{ .end = pair.close_at, .start = pair.inner_end });
}

fn named_apart(placement: *const Placement, node: u32) bool {
    assert(placement.tree.kind_at(node) == .match_class);

    const name = placement.tree.child_first_of(node) orelse return false;
    const end = placement.tree.at(name).token_end;

    assert(end < placement.emitter.raw.len);

    return placement.emitter.raw[end] == .comment;
}

fn expands(placement: *const Placement, node: u32) bool {
    assert(node < placement.tree.count());

    const held = placement.tree.at(node);

    assert(is_pattern(held.kind));
    assert(held.token_start < held.token_end);

    const compound = held.kind == .match_as or held.kind == .match_or;
    if (!compound) return false;

    const range: Range = .{ .end = held.token_end, .start = held.token_start };
    if (!noted(placement, range)) return false;
    return onset.pattern_expands(placement.emitter, range);
}

fn hollows(placement: *const Placement, node: u32) bool {
    assert(node < placement.tree.count());

    const held = placement.tree.at(node);

    assert(is_pattern(held.kind));
    assert(held.token_start < held.token_end);

    switch (held.kind) {
        .match_as, .match_or => {},
        .match_sequence => if (brackets(placement, node)) return false,
        else => return false,
    }

    var depth: u32 = 0;
    var hollow = false;
    var noted_inside = false;

    for (held.token_start..held.token_end) |scan| {
        const kind = placement.emitter.raw[scan];

        if (kind == .comment) noted_inside = hollow;

        const passed = kind == .comment or is_layout(kind);
        if (passed) continue;

        if (is_close(kind)) {
            if (noted_inside) return true;

            depth -|= 1;
        }

        hollow = is_open(kind) and depth == 0;
        noted_inside = false;

        if (is_open(kind)) depth += 1;
    }

    return false;
}

fn leads_grouped(placement: *const Placement, node: u32) bool {
    assert(placement.tree.kind_at(node) == .match_sequence);

    if (brackets(placement, node)) return false;

    const first = placement.tree.child_first_of(node) orelse return false;

    assert(node < first);

    return placement.tree.at(first).token_start > placement.tree.at(node).token_start;
}

fn brackets(placement: *const Placement, node: u32) bool {
    assert(node < placement.tree.count());

    const held = placement.tree.at(node);

    assert(is_pattern(held.kind));
    assert(held.token_start < held.token_end);

    switch (held.kind) {
        .match_class, .match_mapping => return true,
        .match_sequence => {},
        else => return false,
    }

    const emitter = placement.emitter;
    if (!is_open(emitter.raw[held.token_start])) return false;

    const close_at = emitter.closed_at(held.token_start) orelse return false;
    return close_at + 1 == held.token_end;
}

fn noted(placement: *const Placement, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= placement.emitter.raw.len);

    return std.mem.findScalar(
        Kind,
        placement.emitter.raw[range.start..range.end],
        .comment,
    ) != null;
}

fn pair_of(placement: *const Placement, node: u32) ?Pair {
    assert(node < placement.tree.count());

    const held = placement.tree.at(node);

    assert(is_pattern(held.kind));
    assert(held.token_start < held.token_end);

    const emitter = placement.emitter;
    var found: ?Pair = null;
    var start = held.token_start;
    var last = held.token_end - 1;

    for (0..held.token_start) |_| {
        const open_at = placement.significant_before(start);
        if (emitter.raw[open_at] != .paren_open) break;

        const close_at = power.significant_after(emitter, last) orelse break;
        if (emitter.raw[close_at] != .paren_close) break;
        if (calls(placement, .{ .node = node, .open_at = open_at })) break;

        found = .{
            .close_at = close_at,
            .inner_end = held.token_end,
            .inner_start = held.token_start,
            .open_at = open_at,
        };

        start = open_at;
        last = close_at;
    }

    return found;
}

fn calls(placement: *const Placement, bounds: struct { node: u32, open_at: u32 }) bool {
    assert(bounds.node < placement.tree.count());
    assert(bounds.open_at > 0);
    assert(placement.emitter.raw[bounds.open_at] == .paren_open);

    const parent = placement.tree.parent_of(bounds.node) orelse return false;
    if (placement.tree.kind_at(parent) != .match_class) return false;
    return placement.emitter.raw[placement.significant_before(bounds.open_at)] == .identifier;
}

fn is_pattern(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .match_as,
        .match_class,
        .match_mapping,
        .match_or,
        .match_sequence,
        .match_singleton,
        .match_star,
        .match_value,
        => true,
        else => false,
    };
}

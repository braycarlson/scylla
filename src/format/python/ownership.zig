const std = @import("std");
const assert = std.debug.assert;
const Brackets = @import("../python.zig").Brackets;
const Comment = @import("comment.zig").Comment;
const Kind = @import("../python.zig").Kind;
const Pair = @import("fitting.zig").Pair;
const Placement = @import("placement.zig").Placement;
const Range = @import("../python.zig").Range;
const Run = @import("../python.zig").Run;
const concat = @import("concat.zig");
const ends_operand = @import("../python.zig").ends_operand;
const fitting = @import("fitting.zig");
const interpolated = @import("interpolated.zig");
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const is_string_start = @import("../python.zig").is_string_start;
const onset = @import("onset.zig");
const patterns = @import("patterns.zig");
const power = @import("power.zig");
const prefix_of = @import("literal.zig").prefix_of;
const suffix = @import("suffix.zig");
const triple_double = @import("literal.zig").triple_double;
const triple_single = @import("literal.zig").triple_single;

const AnnotationSite = union(enum) {
    close: u32,
    colon: u32,
};

const Answer = enum {
    always,
    awaited,
    best_fit,
    multiline,
    never,
};

const FieldSpecification = struct {
    field: u32,
    specification: u32,
};

const Ground = struct {
    alternative: bool,
    held: u32,
    levels: u32,
};

const LambdaLine = struct {
    end: u32,
    pair: u32,
    skip: ?u32,
};

const NodePair = struct {
    inner: u32,
    pair: u32,
};

const PairDepth = struct {
    levels: u32,
    pair: u32,
};

const Relation = struct {
    node: u32,
    parent: u32,
};

const Site = enum {
    element,
    enclosed,
    header,
    loose,
    optional,
};

const Tail = struct {
    closed: bool,
    start: u32,
};

const bracket_columns: u32 = ")".len;
const hollow_tokens: u32 = "()".len;

pub fn own(placement: *Placement, node: u32) error{Overflow}!void {
    assert(node < placement.tree.count());

    const tree = placement.tree;
    const parent = tree.parent_of(node) orelse return;

    assert(parent < node);

    switch (tree.kind_at(node)) {
        .async_with, .with => return own_items(placement, node),
        .delete => return own_targets(placement, node),
        .match_case => return patterns.own(placement, node),
        .parenthesized => {
            if (tree.kind_at(parent) == .parenthesized) return;

            if (placement.line.paired) {
                if (bares(placement, node)) return own_bare(placement, node);
            }

            return own_pair(placement, node);
        },
        .tuple => if (!placement.parenthesized(node)) return own_tuple(placement, node),
        else => {},
    }

    if (is_statement(tree.kind_at(node))) return;

    switch (site_of(placement, node)) {
        .element, .enclosed => return,
        .header, .loose, .optional => {},
    }

    if (placement.led_by_comment(node)) return;

    const bodied = tree.kind_at(parent) == .lambda and expands(placement, node);
    const headed = tree.kind_at(node) == .lambda and !headed_bare(placement, node);
    const answered = !bodied and !headed;

    if (answered) {
        switch (answer_of(placement, .{ .node = node, .parent = parent })) {
            .always => {},
            .awaited => if (site_of(placement, node) == .header) return,
            .best_fit, .multiline, .never => return,
        }
    }

    return placement.wraps_whole(node);
}

pub fn own_operand(placement: *Placement, node: u32) error{Overflow}!void {
    const tree = placement.tree;

    assert(node < tree.count());

    const parent = tree.parent_of(node) orelse return;
    if (tree.kind_at(parent) != .await) return;
    if (tree.kind_at(node) == .generator_exp) return placement.wraps_whole(node);
    if (tree.kind_at(node) != .parenthesized) return;
    if (site_of(placement, node) != .loose) return;

    return own_pair(placement, node);
}

pub fn own_item(placement: *Placement, node: u32) error{Overflow}!void {
    const tree = placement.tree;

    assert(node < tree.count());
    assert(!placement.emitter.python_version.at_least(.py39));

    const context = sole_context(placement, node) orelse return;
    if (tree.sibling_next_of(context) == null) return;
    return drops_items(placement, node);
}

fn sole_context(placement: *const Placement, node: u32) ?u32 {
    const tree = placement.tree;

    assert(node < tree.count());
    assert(placement.emitter.raw.len == placement.emitter.tokens.len);

    const headed = tree.kind_at(node) == .with or tree.kind_at(node) == .async_with;
    if (!headed) return null;
    if (!placement.with_paired(node)) return null;

    const item = tree.child_first_of(node).?;
    if (item_last(placement, node) != item) return null;
    return tree.child_first_of(item).?;
}

fn drops_items(placement: *Placement, node: u32) error{Overflow}!void {
    const tree = placement.tree;

    assert(placement.with_paired(node));

    const item = tree.child_first_of(node).?;
    const start = placement.significant_before(tree.at(item).token_start);
    const close_at = power.significant_after(placement.emitter, tree.at(item).token_end - 1).?;
    if (placement.emitter.raw[close_at] != .paren_close) return;

    assert(start < close_at);

    try placement.drops(start);
    try joins(placement, .{ .end = close_at, .start = start + 1 });

    return placement.drops(close_at);
}

pub fn own_bare(placement: *Placement, node: u32) error{Overflow}!void {
    const tree = placement.tree;

    assert(node < tree.count());
    assert(placement.line.paired);

    if (sole_context(placement, node)) |context| {
        const bare = tree.kind_at(context) == .lambda and tree.sibling_next_of(context) == null;
        if (bare) return drops_items(placement, node);
        return;
    }

    if (tree.kind_at(node) != .parenthesized) return;
    if (tree.kind_at(tree.parent_of(node).?) == .parenthesized) return;

    const inner = innermost(placement, node);
    const whole = bares(placement, node);
    const doubled = tree.parent_of(inner) != node;
    const held = whole or doubled;
    if (!held) return;
    if (debugged(placement, node)) return;

    try drops(placement, node, whole);

    if (!whole) return;

    const span = tree.at(inner);

    return joins(placement, .{ .end = span.token_end, .start = span.token_start });
}

fn bares(placement: *const Placement, pair: u32) bool {
    const tree = placement.tree;

    assert(tree.kind_at(pair) == .parenthesized);

    const parent = tree.parent_of(pair).?;
    if (tree.kind_at(parent) == .parenthesized) return false;

    const inner = innermost(placement, pair);
    const held_kind = tree.kind_at(inner);
    const bodied = tree.kind_at(parent) == .lambda and tree.sibling_next_of(pair) == null;
    const valued = held_kind == .lambda and parenthesizes(tree.kind_at(parent));
    const yielded = yields_lambda(placement, inner) and is_assignment(tree.kind_at(parent));
    const bare = valued or yielded or (bodied and !encloses(held_kind));
    if (!bare) return false;
    if (placement.led_by_comment(pair)) return false;
    return !noted_loose(placement, .{ .inner = inner, .pair = pair });
}

fn noted_loose(placement: *const Placement, nodes: NodePair) bool {
    const tree = placement.tree;
    const raw = placement.emitter.raw;

    assert(nodes.pair < nodes.inner);
    assert(tree.kind_at(nodes.pair) == .parenthesized);

    const outer = tree.at(nodes.pair);
    const held = tree.at(nodes.inner);
    const leading = raw[outer.token_start..held.token_start];
    if (std.mem.findScalar(Kind, leading, .comment) != null) return true;

    const trailing = raw[held.token_end..outer.token_end];
    if (std.mem.findScalar(Kind, trailing, .comment) != null) return true;

    return loosely_noted(raw[held.token_start..held.token_end]);
}

fn yields_lambda(placement: *const Placement, node: u32) bool {
    const tree = placement.tree;

    assert(node < tree.count());
    assert(tree.kind_at(node) != .parenthesized);

    const kind = tree.kind_at(node);
    const yielded = kind == .yield or kind == .yield_from;
    if (!yielded) return false;

    const value = tree.child_first_of(node) orelse return false;
    return tree.kind_at(value) == .lambda;
}

fn is_assignment(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .parenthesized);

    return switch (kind) {
        .ann_assign, .assign, .aug_assign => true,
        else => false,
    };
}

fn debugged(placement: *const Placement, node: u32) bool {
    const tree = placement.tree;

    assert(node < tree.count());

    var held = node;

    for (0..tree.count()) |_| {
        held = tree.parent_of(held) orelse return false;

        switch (tree.kind_at(held)) {
            .block, .module => return false,
            .formatted_value => if (placement.debugs(held)) return true,
            else => {},
        }
    }

    unreachable;
}

fn encloses(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .parenthesized);

    return switch (kind) {
        .dict,
        .dict_comp,
        .generator_exp,
        .list,
        .list_comp,
        .named_expr,
        .set,
        .set_comp,
        .tuple,
        .yield,
        .yield_from,
        => true,
        else => false,
    };
}

fn parenthesizes(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .parenthesized);

    return switch (kind) {
        .ann_assign,
        .assert,
        .assign,
        .async_for,
        .aug_assign,
        .except_handler,
        .@"for",
        .@"if",
        .match,
        .match_case,
        .@"return",
        .type_alias,
        .@"while",
        => true,
        else => false,
    };
}

fn own_items(placement: *Placement, node: u32) error{Overflow}!void {
    const tree = placement.tree;

    assert(tree.kind_at(node) == .with or tree.kind_at(node) == .async_with);

    const first = tree.child_first_of(node).?;
    const last = item_last(placement, node);
    const end = tree.at(last).token_end;

    assert(first <= last);

    if (placement.with_paired(node)) {
        const start = placement.significant_before(tree.at(first).token_start);

        if (!redundant(placement, node)) {
            if (context_bound(placement, node)) try placement.binds(start);

            return;
        }

        const close_at = power.significant_after(placement.emitter, end - 1).?;

        try placement.drops(start);
        try joins(placement, .{ .end = close_at, .start = start + 1 });

        return placement.drops(close_at);
    }

    if (first == last) return;
    if (placement.comment >= end) return;

    return placement.wraps(.{ .end = end, .start = tree.at(first).token_start });
}

fn context_bound(placement: *const Placement, node: u32) bool {
    assert(node < placement.tree.count());

    const tree = placement.tree;
    const item = tree.child_first_of(node).?;

    assert(placement.with_paired(node));
    assert(tree.kind_at(item) == .with_item);

    if (item_last(placement, node) != item) return false;

    const context = tree.child_first_of(item).?;
    if (tree.sibling_next_of(context) != null) return false;
    if (tree.kind_at(context) == .parenthesized) return false;
    return answer_of(placement, .{ .node = context, .parent = item }) == .always;
}

pub fn redundant(placement: *const Placement, node: u32) bool {
    const tree = placement.tree;

    assert(placement.with_paired(node));

    const item = tree.child_first_of(node).?;
    if (item_last(placement, node) != item) return false;

    const pair = tree.child_first_of(item).?;
    const context = tree.at(pair);
    if (context.kind == .unary_op) return operator_released(placement, item);
    if (context.kind != .parenthesized) return false;
    if (tree.kind_at(innermost(placement, pair)) == .tuple) return false;

    const raw = placement.emitter.raw;
    if (raw[context.token_start - 1] == .comment) return false;

    const end = tree.at(item).token_end;
    const target = tree.sibling_next_of(pair);
    const start = if (target) |held| tree.at(held).token_start else end;
    if (std.mem.findScalar(Kind, raw[start..end], .comment) != null) return false;

    for (raw[end..]) |kind| {
        switch (kind) {
            .comma, .comment => return false,
            .paren_close => return true,
            else => {},
        }
    }

    return false;
}

pub fn annotates(placement: *const Placement, pair: u32) bool {
    const tree = placement.tree;

    assert(pair < tree.count());

    if (tree.kind_at(pair) != .parenthesized) return false;

    const parent = tree.parent_of(pair).?;

    switch (tree.kind_at(parent)) {
        .async_function_def, .function_def => {},
        else => return false,
    }

    const inner = innermost(placement, pair);
    if (!operator_commented(placement, inner)) return false;

    const arrow_at = placement.significant_before(tree.at(pair).token_start);
    if (placement.emitter.raw[arrow_at] != .arrow) return false;
    if (tied(placement, .{ .inner = inner, .pair = pair })) return false;

    const trailing = placement.emitter.raw[tree.at(inner).token_end..tree.at(pair).token_end];
    if (std.mem.findScalar(Kind, trailing, .comment) != null) return false;

    return switch (answer_of(placement, .{ .node = inner, .parent = parent })) {
        .best_fit => !onset.returns_bare(placement.emitter, arrow_at),
        .never => true,
        .always, .awaited, .multiline => false,
    };
}

pub fn annotation_site(placement: *const Placement, operator: u32) ?AnnotationSite {
    const tree = placement.tree;
    const raw = placement.emitter.raw;

    assert(tree.kind_at(operator) == .unary_op);

    const held = annotation_of(placement, operator) orelse return null;

    if (annotates(placement, held)) {
        const block = tree.sibling_next_of(held) orelse return null;
        if (tree.kind_at(block) != .block) return null;
        return .{ .colon = placement.colon_before(block) };
    }

    if (tree.kind_at(held) != .parenthesized) return null;

    const range = tree.at(held);
    const introducer = placement.significant_before(range.token_start);

    switch (raw[introducer]) {
        .arrow => if (!onset.returns_bare(placement.emitter, introducer)) return null,
        .colon => {
            if (!annotates_valued(placement, held)) return null;
            if (gone(placement, held)) return null;
        },
        else => return null,
    }

    const close_at = range.token_end - 1;

    assert(raw[close_at] == .paren_close);

    if (raw[close_at - 1] == .comment) return null;
    return .{ .close = close_at };
}

fn annotation_of(placement: *const Placement, operator: u32) ?u32 {
    const tree = placement.tree;

    assert(tree.kind_at(operator) == .unary_op);

    var held = operator;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(held) orelse return null;

        switch (tree.kind_at(parent)) {
            .ann_assign, .async_function_def, .function_def => return held,
            .parenthesized => {},
            .unary_op => if (tree.kind_at(held) == .parenthesized) return null,
            else => return null,
        }

        held = parent;
    }

    unreachable;
}

fn operator_released(placement: *const Placement, item: u32) bool {
    const tree = placement.tree;
    const raw = placement.emitter.raw;

    assert(tree.kind_at(item) == .with_item);

    const context = tree.child_first_of(item).?;
    if (tree.sibling_next_of(context) != null) return false;

    const held = tree.at(context);

    assert(held.kind == .unary_op);

    if (raw[held.token_start - 1] != .paren_open) return false;
    if (raw[held.token_end] != .paren_close) return false;
    if (!operator_trailed(placement, context)) return false;
    if (suffixed(placement, context)) return false;
    if (accessed(placement, context)) return false;

    return switch (answer_of(placement, .{ .node = context, .parent = item })) {
        .best_fit, .never => true,
        .always, .awaited, .multiline => false,
    };
}

fn item_last(placement: *const Placement, node: u32) u32 {
    assert(node < placement.tree.count());

    const tree = placement.tree;
    var held = tree.child_first_of(node).?;

    assert(tree.kind_at(held) == .with_item);

    for (0..tree.count()) |_| {
        const next = tree.sibling_next_of(held) orelse break;
        if (tree.kind_at(next) != .with_item) break;

        held = next;
    }

    assert(tree.kind_at(held) == .with_item);

    return held;
}

fn own_targets(placement: *Placement, node: u32) error{Overflow}!void {
    const tree = placement.tree;

    assert(tree.kind_at(node) == .delete);

    const first = tree.child_first_of(node) orelse return;
    if (tree.sibling_next_of(first) == null) return;

    return placement.wraps(.{
        .end = tree.at(node).token_end,
        .start = tree.at(first).token_start,
    });
}

pub fn discards(placement: *Placement, context: u32) error{Overflow}!void {
    assert(context < placement.tree.count());

    const held = placement.tree.at(context);

    assert(held.token_start < held.token_end);

    if (held.kind != .parenthesized) return;
    if (site_of(placement, context) != .enclosed) return;

    for (held.token_start..held.token_end) |index| {
        if (placement.emitter.raw[index] == .comment) return;
    }

    return drops(placement, context, true);
}

pub fn adopts(placement: *Placement, pair: u32) bool {
    assert(pair < placement.tree.count());

    const tree = placement.tree;
    const held = tree.at(pair);
    const raw = placement.emitter.raw;

    assert(held.token_start < held.token_end);

    if (held.kind != .parenthesized) return false;
    if (raw[placement.significant_before(held.token_start)] != .paren_open) return false;

    const next = power.significant_after(placement.emitter, held.token_end - 1) orelse return false;
    return raw[next] == .paren_close;
}

fn own_tuple(placement: *Placement, node: u32) error{Overflow}!void {
    const tree = placement.tree;

    assert(tree.kind_at(node) == .tuple);

    const parent = tree.parent_of(node).?;
    const first = tree.child_first_of(node).?;
    const second = tree.sibling_next_of(first);
    const coupled = if (second) |held| tree.sibling_next_of(held) == null else false;

    const grouped = switch (tree.kind_at(parent)) {
        .ann_assign, .assign, .aug_assign, .except_handler, .expr, .match, .yield => true,
        .async_for, .@"for" => tree.child_first_of(parent) != node or second == null,
        .@"return" => !coupled,
        else => false,
    };

    const fielded = tree.kind_at(parent) == .formatted_value;
    const flat = fielded and flattened(placement, parent);

    if (flat) return;
    if (fielded) return placement.wraps_whole(node);
    if (tree.kind_at(parent) == .subscript) return spreads(placement, node);
    if (!grouped) return;
    if (placement.led_by_comment(node)) return;

    return placement.wraps_whole(node);
}

fn flattened(placement: *const Placement, field: u32) bool {
    const tree = placement.tree;

    assert(field < tree.count());
    assert(tree.kind_at(field) == .formatted_value);

    var held = field;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(held) orelse return false;
        const owner = tree.parent_of(parent) orelse return false;

        const specified = tree.kind_at(parent) == .joined_str and
            tree.kind_at(owner) == .formatted_value and
            tree.child_first_of(owner) != parent;

        const held_specification: FieldSpecification = .{
            .field = owner,
            .specification = parent,
        };

        const flat = specified and !specification_multiline(placement, held_specification);
        if (flat) return true;

        held = parent;
    }

    return false;
}

fn specification_multiline(placement: *const Placement, held: FieldSpecification) bool {
    const tree = placement.tree;
    const emitter = placement.emitter;

    assert(tree.kind_at(held.field) == .formatted_value);
    assert(tree.kind_at(held.specification) == .joined_str);

    const open = emitter.tokens[tree.at(held.field).token_start].offset;
    const colon = emitter.tokens[tree.at(held.specification).token_start].offset;

    assert(open < colon);

    if (std.mem.findScalar(u8, emitter.source[open..colon], '\n') != null) return true;

    var depth: u32 = 0;

    for (tree.at(held.field).token_end..emitter.raw.len) |index| {
        const kind = emitter.raw[index];

        if (kind == .f_string_start) depth += 1;
        if (kind != .f_string_end) continue;
        if (depth == 0) return emitter.tokens[index].length == triple_double.len;

        depth -= 1;
    }

    return false;
}

fn spreads(placement: *Placement, node: u32) error{Overflow}!void {
    assert(node < placement.tree.count());

    const raw = placement.emitter.raw;
    const start = placement.tree.at(node).token_start;

    assert(placement.tree.kind_at(node) == .tuple);

    if (raw[start] != .star) return;
    if (raw[start + 1] != .comment) return;

    return placement.binds(placement.significant_before(start));
}

fn own_pair(placement: *Placement, pair: u32) error{Overflow}!void {
    const tree = placement.tree;

    assert(tree.kind_at(pair) == .parenthesized);

    const inner = innermost(placement, pair);
    const nodes: NodePair = .{ .inner = inner, .pair = pair };

    assert(pair < inner);

    if (documents(placement, nodes)) return own_docstring(placement, nodes);
    if (doubled_binary(placement, nodes)) |kept_pair| {
        return own_doubled_binary(placement, .{ .kept_pair = kept_pair, .pair = pair });
    }

    if (branch_keyword(placement, nodes)) |keyword| {
        return own_branch(placement, nodes, keyword);
    }

    const outer = tree.at(pair);
    const held = tree.at(inner);
    const dropped = gone(placement, pair);

    if (dropped) {
        const ground = grounded(placement, pair) orelse power_floated(placement, inner);
        const wrapped = ground orelse lambda_ground(placement, pair, true);
        if (wrapped) |value| try placement.wraps_whole(value);
    }

    try drops(placement, pair, dropped);

    if (dropped) {
        const parent = tree.parent_of(pair).?;
        const listed = tree.kind_at(parent) == .with_item and with_enclosed(placement, parent);
        const headed = listed or placement.emitter.raw[outer.token_start - 1] == .comment;

        try joins(placement, .{ .end = held.token_end, .start = held.token_start });
        try leads(placement, .{ .end = held.token_start, .start = outer.token_start + 1 }, headed);

        return trails(placement, pair, &placement.pair_of(pair));
    }

    if (binding(placement, nodes)) try placement.binds(outer.token_start);
    if (lambda_ground(placement, pair, false)) |value| try placement.wraps_whole(value);

    try leads(placement, .{ .end = held.token_start, .start = outer.token_start + 1 }, false);

    return restyle(placement, .{ .end = outer.token_end, .start = held.token_end });
}

fn grounded_walk(placement: *const Placement, start: u32) ?u32 {
    const tree = placement.tree;

    assert(start < tree.count());

    var held = start;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(held) orelse return null;

        switch (tree.kind_at(parent)) {
            .bin_op, .bool_op, .compare, .if_exp, .named_expr, .starred, .unary_op => {},
            .expr => return held,
            .tuple => if (placement.parenthesized(parent)) return null,
            .with_item => return if (with_enclosed(placement, parent)) null else held,
            else => return switch (site_of_child(placement, held)) {
                .header, .optional => held,
                .element, .enclosed, .loose => null,
            },
        }

        held = parent;
    }

    return null;
}

fn grounded(placement: *const Placement, pair: u32) ?u32 {
    const tree = placement.tree;

    assert(tree.kind_at(pair) == .parenthesized);

    if (site_of(placement, pair) != .loose) return null;
    if (!floats(placement, pair)) return null;

    return grounded_walk(placement, tree.parent_of(pair).?);
}

fn doubled_binary(placement: *const Placement, nodes: NodePair) ?u32 {
    const tree = placement.tree;

    assert(tree.kind_at(nodes.pair) == .parenthesized);
    assert(nodes.pair < nodes.inner);

    const parent = tree.parent_of(nodes.pair) orelse return null;

    switch (tree.kind_at(parent)) {
        .bin_op, .bool_op, .compare => {},
        else => return null,
    }

    const kept_pair = tree.parent_of(nodes.inner) orelse return null;
    if (kept_pair == nodes.pair) return null;

    assert(tree.kind_at(kept_pair) == .parenthesized);

    const outer = tree.at(nodes.pair);
    const kept = tree.at(kept_pair);
    const raw = placement.emitter.raw;
    const lead = raw[outer.token_start + 1 .. kept.token_start];
    const trail = raw[kept.token_end..outer.token_end];
    const noted = std.mem.findScalar(Kind, lead, .comment) != null or
        std.mem.findScalar(Kind, trail, .comment) != null;
    if (!noted) return null;

    assert(kept_pair > nodes.pair);

    return kept_pair;
}

fn branch_keyword(placement: *const Placement, nodes: NodePair) ?u32 {
    const tree = placement.tree;
    const raw = placement.emitter.raw;

    assert(tree.kind_at(nodes.pair) == .parenthesized);
    assert(nodes.pair < nodes.inner);

    const parent = tree.parent_of(nodes.pair) orelse return null;
    if (tree.kind_at(parent) != .if_exp) return null;
    if (tree.child_first_of(parent) == nodes.pair) return null;

    const start = tree.at(nodes.pair).token_start;
    const lead = raw[start..tree.at(nodes.inner).token_start];
    if (std.mem.findScalar(Kind, lead, .comment) == null) return null;

    const keyword = placement.significant_before(start);

    assert(raw[keyword] == .else_keyword or raw[keyword] == .if_keyword);

    return keyword;
}

fn own_branch(placement: *Placement, nodes: NodePair, keyword: u32) error{Overflow}!void {
    const tree = placement.tree;
    const raw = placement.emitter.raw;
    assert(nodes.pair < nodes.inner);

    const outer = tree.at(nodes.pair);
    const held = tree.at(nodes.inner);
    const kept = tree.at(tree.parent_of(nodes.inner).?);

    assert(keyword < outer.token_start);
    assert(kept.kind == .parenthesized);

    if (grounded_walk(placement, tree.parent_of(nodes.pair).?)) |value| {
        try placement.wraps_whole(value);
    }

    for (keyword + 1..held.token_start) |index| {
        const position: u32 = @intCast(index);

        switch (raw[position]) {
            .comment => try placement.moves(.{
                .at = keyword,
                .comment = position,
                .order = position,
                .own_line = true,
                .rank = .lead,
            }),
            .paren_open => if (position < kept.token_start) try placement.drops(position),
            else => {},
        }
    }

    for (kept.token_end..outer.token_end) |index| {
        const position: u32 = @intCast(index);
        if (raw[position] == .paren_close) try placement.drops(position);
    }

    return restyle(placement, .{ .end = outer.token_end, .start = held.token_end });
}

fn own_doubled_binary(
    placement: *Placement,
    options: struct { kept_pair: u32, pair: u32 },
) error{Overflow}!void {
    const tree = placement.tree;
    const raw = placement.emitter.raw;

    assert(tree.kind_at(options.pair) == .parenthesized);
    assert(tree.kind_at(options.kept_pair) == .parenthesized);
    assert(options.pair < options.kept_pair);

    const outer = tree.at(options.pair);
    const kept = tree.at(options.kept_pair);

    if (grounded_walk(placement, tree.parent_of(options.pair).?)) |value| {
        try placement.wraps_whole(value);
    }

    for (outer.token_start..kept.token_start) |index| {
        const position: u32 = @intCast(index);
        if (raw[position] == .paren_open) try placement.drops(position);
    }

    for (kept.token_end..outer.token_end) |index| {
        const position: u32 = @intCast(index);
        if (raw[position] == .paren_close) try placement.drops(position);
    }

    try leads(placement, .{ .end = kept.token_start, .start = outer.token_start + 1 }, true);

    return restyle(placement, .{ .end = outer.token_end, .start = kept.token_end });
}

fn lambda_ground(placement: *const Placement, pair: u32, dropped: bool) ?u32 {
    const tree = placement.tree;

    assert(tree.kind_at(pair) == .parenthesized);

    const lambda = tree.parent_of(pair).?;

    assert(lambda < pair);

    if (tree.kind_at(lambda) != .lambda) return null;
    if (nested(placement, pair)) return null;
    if (lambda_trailer(placement, pair) == null) return null;

    const ground = lambda_walk(placement, lambda);

    switch (site_of_child(placement, ground.held)) {
        .header, .optional => {},
        .element, .enclosed, .loose => return null,
    }

    if (!lambda_inlined(placement, ground.held)) {
        if (encloses(tree.kind_at(innermost(placement, pair)))) return null;
        return yielding(placement, ground.held) orelse ground.held;
    }

    const forced = dropped and ground.alternative;
    if (forced) return ground.held;

    const counted = if (dropped) ground.levels -| 1 else ground.levels;
    if (!lambda_overflows(placement, .{ .levels = counted, .pair = pair })) return null;
    return ground.held;
}

fn yielding(placement: *const Placement, node: u32) ?u32 {
    const tree = placement.tree;

    assert(node < tree.count());

    const parent = tree.parent_of(node) orelse return null;

    assert(parent < node);

    const yielded = tree.kind_at(parent) == .yield or tree.kind_at(parent) == .yield_from;
    if (!yielded) return null;

    const holder = tree.parent_of(parent) orelse return null;
    return if (is_assignment(tree.kind_at(holder))) parent else null;
}

fn lambda_walk(placement: *const Placement, lambda: u32) Ground {
    const tree = placement.tree;

    assert(tree.kind_at(lambda) == .lambda);

    var ground: Ground = .{ .alternative = false, .held = lambda, .levels = 0 };

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(ground.held).?;

        switch (tree.kind_at(parent)) {
            .if_exp => ground.alternative = true,
            .lambda => ground.levels += 1,
            else => break,
        }

        ground.held = parent;
    }

    assert(ground.held <= lambda);

    return ground;
}

fn lambda_inlined(placement: *const Placement, held: u32) bool {
    const tree = placement.tree;

    assert(held < tree.count());

    const parent = tree.parent_of(held).?;
    const last = tree.sibling_next_of(held) == null;

    assert(parent < held);

    return switch (tree.kind_at(parent)) {
        .ann_assign, .assign, .aug_assign, .type_alias => last,
        .@"return" => true,
        else => false,
    };
}

fn lambda_wrapped(placement: *const Placement, held: u32) bool {
    assert(held < placement.tree.count());
    assert(placement.tree.parent_of(held) != null);

    switch (site_of_child(placement, held)) {
        .header, .optional => {},
        .element, .enclosed, .loose => return false,
    }

    return !lambda_inlined(placement, held);
}

fn lambda_trailer(placement: *const Placement, pair: u32) ?u32 {
    const tree = placement.tree;
    const emitter = placement.emitter;

    assert(tree.kind_at(pair) == .parenthesized);

    const outer = tree.at(pair);
    const inner = innermost(placement, pair);
    const held = tree.at(inner);

    assert(held.token_end < outer.token_end);

    const trailing = emitter.raw[held.token_end..outer.token_end];
    const index = std.mem.findScalar(Kind, trailing, .comment) orelse {
        return callee_landed_comment(placement, inner);
    };
    const comment: u32 = held.token_end + @as(u32, @intCast(index));
    if (emitter.heads_line(comment)) return null;

    assert(comment < outer.token_end);

    return comment;
}

fn lambda_overflows(placement: *const Placement, depth: PairDepth) bool {
    const tree = placement.tree;
    const emitter = placement.emitter;

    assert(tree.kind_at(depth.pair) == .parenthesized);
    assert(depth.levels < tree.count());

    const comment = lambda_trailer(placement, depth.pair) orelse return false;
    const outer = tree.at(depth.pair);
    const inner = innermost(placement, depth.pair);
    const held = tree.at(inner);
    const indent = (placement.indent + 1 + depth.levels) * emitter.indent_width;

    if (comment < held.token_end) {
        const noted = Comment.at(emitter, comment).columns();
        return indent + bracket_columns + noted > emitter.line_width;
    }

    const tail = lambda_tail(placement, inner);

    var extent: fitting.Extent = .{
        .column = if (tail.closed) indent + bracket_columns else indent,
        .end = comment + 1,
        .pair = .{
            .close_at = outer.token_end - 1,
            .inner_end = held.token_end,
            .inner_start = held.token_start,
            .open_at = outer.token_start,
        },
        .start = if (tail.closed) held.token_end else tail.start,
    };

    var scan = extent.start;

    for (tail.start..held.token_end) |_| {
        if (scan >= held.token_end) break;

        const position = scan;
        const kind = emitter.raw[position];

        scan += 1;

        if (kind == .f_string_start) scan = emitter.format_end(position) + 1;
        if (!is_open(kind)) continue;

        const closing = emitter.closed_at(position).?;

        scan = closing + 1;

        if (closing == position + 1) continue;

        extent.column = indent + bracket_columns;
        extent.start = scan;
    }

    assert(extent.start < extent.end);

    return !fitting.fitted(emitter, &extent).fits;
}

fn lambda_tail(placement: *const Placement, inner: u32) Tail {
    const tree = placement.tree;

    assert(inner < tree.count());
    assert(tree.kind_at(inner) != .parenthesized);

    var tail: Tail = .{ .closed = false, .start = tree.at(inner).token_start };
    var node = inner;

    for (0..tree.count()) |_| {
        const last = child_last(placement, node) orelse break;

        switch (tree.kind_at(node)) {
            .bin_op, .bool_op, .compare, .named_expr => {
                tail.start = operator_before(placement, last);
            },
            .if_exp => tail.start = placement.significant_before(tree.at(last).token_start),
            .unary_op => {},
            .lambda => {
                tail.closed = true;

                break;
            },
            else => break,
        }

        node = last;
    }

    assert(tail.start >= tree.at(inner).token_start);

    return tail;
}

fn lambda_held(placement: *const Placement, inner: u32) bool {
    const tree = placement.tree;

    assert(inner < tree.count());
    assert(tree.kind_at(inner) != .parenthesized);

    var lambda = inner;
    var levels: u32 = 0;

    for (0..tree.count()) |_| {
        if (tree.kind_at(lambda) != .lambda) return false;

        const body = child_last(placement, lambda).?;

        if (tree.kind_at(body) == .parenthesized) {
            if (lambda_overflows(placement, .{ .levels = levels, .pair = body })) return true;

            lambda = innermost(placement, body);
        } else {
            lambda = body;
        }

        levels += 1;
    }

    return false;
}

fn child_last(placement: *const Placement, node: u32) ?u32 {
    const tree = placement.tree;

    assert(node < tree.count());

    var child = tree.child_first_of(node) orelse return null;

    for (0..tree.count()) |_| {
        child = tree.sibling_next_of(child) orelse break;
    }

    assert(child > node);

    return child;
}

fn operator_before(placement: *const Placement, operand: u32) u32 {
    const tree = placement.tree;
    const raw = placement.emitter.raw;

    assert(operand < tree.count());

    const operator = placement.significant_before(tree.at(operand).token_start);
    const before = placement.significant_before(operator);
    const negated = raw[operator] == .in_keyword and raw[before] == .not_keyword;
    const inverted = raw[operator] == .not_keyword and raw[before] == .is_keyword;
    const worded = negated or inverted;
    const found = if (worded) before else operator;

    assert(found < tree.at(operand).token_start);

    return found;
}

fn power_floated(placement: *const Placement, node: u32) ?u32 {
    const tree = placement.tree;

    assert(node < tree.count());
    assert(tree.kind_at(node) != .parenthesized);

    var held = node;

    for (0..tree.count()) |_| {
        if (tree.kind_at(held) != .unary_op) return null;

        held = tree.child_first_of(held).?;

        if (!powered(placement, held)) continue;
        return if (floated(placement, held)) held else null;
    }

    return null;
}

fn floated(placement: *const Placement, node: u32) bool {
    assert(node < placement.tree.count());

    const raw = placement.emitter.raw;
    const held = placement.tree.at(node);
    var depth: u32 = 0;

    assert(held.token_start < held.token_end);

    for (raw[held.token_start..held.token_end]) |kind| {
        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (kind != .comment) continue;
        if (depth == 0) return true;
    }

    return false;
}

fn floats(placement: *const Placement, pair: u32) bool {
    assert(pair < placement.tree.count());

    const raw = placement.emitter.raw;
    const held = placement.tree.at(pair);
    var depth: u32 = 0;

    assert(raw[held.token_start] == .paren_open);

    for (raw[held.token_start + 1 .. held.token_end - 1]) |kind| {
        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -= 1;

        if (kind == .comment) {
            if (depth == 0) return true;
        }
    }

    return false;
}

fn with_enclosed(placement: *const Placement, item: u32) bool {
    assert(item < placement.tree.count());

    const tree = placement.tree;
    const statement = tree.parent_of(item).?;

    assert(tree.kind_at(item) == .with_item);

    if (item_last(placement, statement) != tree.child_first_of(statement).?) return true;
    return placement.with_parenthesized(statement);
}

fn own_docstring(placement: *Placement, nodes: NodePair) error{Overflow}!void {
    assert(nodes.pair < placement.tree.count());
    assert(nodes.inner < placement.tree.count());

    const outer = placement.tree.at(nodes.pair);
    const held = placement.tree.at(nodes.inner);

    assert(outer.token_start < held.token_start);
    assert(held.token_end < outer.token_end);

    var led = false;

    for (outer.token_start..held.token_start) |index| {
        const position: u32 = @intCast(index);
        if (placement.emitter.raw[position] != .comment) continue;

        led = true;

        try placement.moves(.{
            .at = outer.token_start,
            .comment = position,
            .order = position,
            .own_line = true,
            .rank = .trail,
        });
    }

    if (led) {
        if (placement.emitter.heads_line(outer.token_start)) {
            try placement.splits(.{ .nested = 0, .position = outer.token_start });
        }
    }

    try placement.unfold(held.token_end - 1);
    try drops(placement, nodes.pair, true);

    return joins(placement, .{ .end = held.token_end, .start = held.token_start });
}

fn documents(placement: *const Placement, nodes: NodePair) bool {
    assert(nodes.pair < placement.tree.count());
    assert(nodes.inner < placement.tree.count());

    const tree = placement.tree;
    const statement = tree.parent_of(nodes.pair).?;
    const held = tree.at(nodes.inner);

    assert(nodes.pair < nodes.inner);

    if (tree.kind_at(statement) != .expr) return false;
    if (held.kind != .constant) return false;
    if (placement.emitter.raw[held.token_start] != .string_plain) return false;

    for (held.token_start..held.token_end) |index| {
        if (placement.emitter.raw[index] == .comment) return false;
    }

    const suite = tree.parent_of(statement).?;
    if (tree.child_first_of(suite) != statement) return false;
    if (tree.kind_at(suite) == .module) return true;

    return switch (tree.kind_at(tree.parent_of(suite).?)) {
        .async_function_def, .class_def, .function_def => true,
        else => false,
    };
}

fn drops(placement: *Placement, pair: u32, whole: bool) error{Overflow}!void {
    const tree = placement.tree;
    const raw = placement.emitter.raw;

    assert(tree.kind_at(pair) == .parenthesized);

    const outer = tree.at(pair);
    const held = tree.at(innermost(placement, pair));

    for (outer.token_start..held.token_start) |index| {
        const position: u32 = @intCast(index);
        if (raw[position] != .paren_open) continue;

        const kept = position == outer.token_start and !whole;
        if (kept) continue;

        try placement.drops(position);
    }

    for (held.token_end..outer.token_end) |index| {
        const position: u32 = @intCast(index);
        if (raw[position] != .paren_close) continue;

        const kept = position + 1 == outer.token_end and !whole;
        if (kept) continue;

        try placement.drops(position);
    }
}

fn binding(placement: *const Placement, nodes: NodePair) bool {
    assert(nodes.pair < placement.tree.count());

    const parent = placement.tree.parent_of(nodes.pair).?;

    assert(placement.tree.kind_at(nodes.pair) == .parenthesized);
    assert(placement.tree.kind_at(nodes.inner) != .parenthesized);

    switch (site_of(placement, nodes.pair)) {
        .element, .enclosed => return false,
        .header, .loose, .optional => {},
    }

    const bodied = placement.tree.kind_at(nodes.inner) == .lambda and
        lambda_inlined(placement, nodes.pair);

    if (!bodied) {
        if (accessed(placement, nodes.inner)) return true;
    }

    return switch (answer_of(placement, .{ .node = nodes.inner, .parent = parent })) {
        .always, .awaited => true,
        .best_fit, .never => false,
        .multiline => switch (placement.tree.kind_at(nodes.inner)) {
            .lambda => lambda_held(placement, nodes.inner),
            .yield, .yield_from => trailed_within(placement, nodes) or
                suffixed(placement, nodes.inner),
            else => suffixed(placement, nodes.inner),
        },
    };
}

fn accessed(placement: *const Placement, node: u32) bool {
    assert(node < placement.tree.count());

    const emitter = placement.emitter;
    const held = placement.tree.at(node);

    assert(held.token_start < held.token_end);

    var depth: u32 = 0;

    for (held.token_start..held.token_end) |index| {
        const position: u32 = @intCast(index);
        const kind = emitter.raw[position];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        const top = depth == 0 and kind == .comment;
        if (!top) continue;
        if (suffix.accessor(emitter, position)) return true;
    }

    return false;
}

fn nested(placement: *const Placement, pair: u32) bool {
    assert(placement.tree.kind_at(pair) == .parenthesized);

    const emitter = placement.emitter;
    const first = placement.line.first;
    const open_at = placement.tree.at(pair).token_start;
    var depth: u32 = 0;

    assert(first <= open_at);

    for (emitter.raw[first..open_at]) |kind| {
        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
    }

    return depth > 0;
}

fn suffixed(placement: *const Placement, node: u32) bool {
    assert(node < placement.tree.count());

    const emitter = placement.emitter;
    const held = placement.tree.at(node);

    assert(held.token_start < held.token_end);
    return suffix.surfaced(emitter, .{ .end = held.token_end, .start = held.token_start });
}

pub fn joins(placement: *Placement, range: Range) error{Overflow}!void {
    const emitter = placement.emitter;

    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    var depth: u32 = 0;

    for (range.start..range.end) |index| {
        const position: u32 = @intCast(index);
        const kind = emitter.raw[position];
        if (kind == .comment) continue;

        const entered = is_open(kind) or kind == .f_string_start;
        const left = is_close(kind) or kind == .f_string_end;

        if (depth == 0) {
            const lined = emitter.heads_line(position) and
                !suffix.operator_dangles(emitter, position);

            if (lined) try placement.joins(position);
        }

        if (entered) depth += 1;
        if (left) depth -= 1;
    }

    assert(depth == 0);
}

pub fn trails(placement: *Placement, node: u32, pair: *const Pair) error{Overflow}!void {
    assert(node < placement.tree.count());
    assert(pair.inner_end <= pair.close_at);

    const emitter = placement.emitter;
    var own_line = false;

    for (pair.inner_end..pair.close_at) |index| {
        const position: u32 = @intCast(index);
        if (emitter.raw[position] != .comment) continue;

        own_line = own_line or emitter.heads_line(position);

        const landing = try placement.trail_landing(.{
            .comment = position,
            .node = node,
            .pair = pair.*,
        });

        try placement.moves(.{
            .at = landing.at + 1,
            .comment = position,
            .order = position,
            .own_line = own_line,
            .rank = if (landing.floats) .float else .trail,
        });
    }
}

pub fn leads(
    placement: *Placement,
    range: Range,
    headed: bool,
) error{Overflow}!void {
    assert(range.start <= range.end);
    assert(range.end <= placement.emitter.raw.len);

    var own_line = headed;

    for (range.start..range.end) |index| {
        const position: u32 = @intCast(index);
        if (placement.emitter.raw[position] != .comment) continue;

        own_line = own_line or placement.emitter.heads_line(position);

        try styles(placement, position, own_line);

        own_line = true;
    }
}

pub fn restyle(placement: *Placement, range: Range) error{Overflow}!void {
    assert(range.start <= range.end);
    assert(range.end <= placement.emitter.raw.len);

    var own_line = false;

    for (range.start..range.end) |index| {
        const position: u32 = @intCast(index);
        if (placement.emitter.raw[position] != .comment) continue;

        own_line = own_line or placement.emitter.heads_line(position);

        try styles(placement, position, own_line);
    }
}

fn styles(placement: *Placement, comment: u32, own_line: bool) error{Overflow}!void {
    assert(placement.emitter.raw[comment] == .comment);
    assert(comment + 1 < placement.emitter.raw.len);

    if (placement.emitter.heads_line(comment) == own_line) return;

    return placement.moves(.{
        .at = comment + 1,
        .comment = comment,
        .order = comment,
        .own_line = own_line,
        .rank = .trail,
    });
}

pub fn gone(placement: *const Placement, pair: u32) bool {
    const tree = placement.tree;

    assert(tree.kind_at(pair) == .parenthesized);

    const parent = tree.parent_of(pair).?;
    if (tree.kind_at(parent) == .parenthesized) return true;

    const site = site_of(placement, pair);

    switch (site) {
        .element => return false,
        .enclosed => return true,
        .header, .loose => {},
        .optional => if (tree.kind_at(parent) != .ann_assign) {
            return body_trailed(placement, pair) or annotates(placement, pair);
        },
    }

    const inner = innermost(placement, pair);
    const nodes: NodePair = .{ .inner = inner, .pair = pair };
    if (tied(placement, nodes)) return false;
    if (lambda_held(placement, inner)) return false;

    const answer = answer_of(placement, .{ .node = inner, .parent = parent });
    if (site == .loose) return answer != .always;

    const valued = site == .optional and operator_commented(placement, inner);

    if (valued) {
        if (answer == .always) return false;
        if (trailed_within(placement, nodes)) return false;
        return !splittable(placement, inner);
    }

    return switch (answer) {
        .always => false,
        .awaited, .never => site == .header,
        .best_fit => settles(placement, nodes),
        .multiline => value: {
            if (site != .header) break :value false;
            if (!assigns(placement, parent)) break :value false;
            if (joined(placement, inner)) break :value true;

            break :value headed_bare(placement, inner) and settles(placement, nodes);
        },
    };
}

fn body_trailed(placement: *const Placement, pair: u32) bool {
    assert(placement.tree.kind_at(pair) == .parenthesized);

    const tree = placement.tree;
    const parent = tree.parent_of(pair).?;

    assert(parent < pair);

    if (tree.kind_at(parent) != .lambda) return false;
    if (bounded(placement, parent)) return false;

    const inner = innermost(placement, pair);

    switch (tree.kind_at(inner)) {
        .call, .subscript => {},
        else => return false,
    }

    if (tied(placement, .{ .inner = inner, .pair = pair })) return false;

    const emitter = placement.emitter;
    const outer = tree.at(pair);
    const held = tree.at(inner);
    const trailing = emitter.raw[held.token_end..outer.token_end];
    const landed = callee_landed_comment(placement, inner);
    const noted = std.mem.findScalar(Kind, trailing, .comment) != null or landed != null;
    if (!noted) return false;

    const opening = emitter.opened_at(held.token_end - 1) orelse return false;
    const hollow = opening + 2 == held.token_end;
    const end = if (hollow) outer.token_end else opening + 1;
    const skip = if (hollow) null else landed;
    const extent = lambda_line(placement, .{ .end = end, .pair = pair, .skip = skip });

    return fitting.fitted(emitter, &extent).fits;
}

fn lambda_line(placement: *const Placement, line: LambdaLine) fitting.Extent {
    const tree = placement.tree;

    assert(tree.kind_at(line.pair) == .parenthesized);
    assert(line.end <= tree.at(line.pair).token_end);
    if (line.skip) |comment| assert(placement.emitter.raw[comment] == .comment);

    const outer = tree.at(line.pair);
    const lambda = tree.parent_of(line.pair).?;
    const held = tree.at(innermost(placement, line.pair));
    const loose = nested(placement, line.pair);
    const ground = lambda_walk(placement, lambda);
    const wrapped = !loose and lambda_wrapped(placement, ground.held);
    const shifted = loose or wrapped;

    const start = if (loose)
        tree.at(lambda).token_start
    else if (wrapped)
        tree.at(ground.held).token_start
    else
        placement.line.first;

    const extent: fitting.Extent = .{
        .column = (placement.indent + @intFromBool(shifted)) * placement.emitter.indent_width,
        .end = line.end,
        .pair = .{
            .close_at = outer.token_end - 1,
            .inner_end = held.token_end,
            .inner_start = held.token_start,
            .open_at = outer.token_start,
        },
        .skip = line.skip,
        .start = start,
    };

    assert(extent.start < extent.end);

    return extent;
}

fn bounded(placement: *const Placement, node: u32) bool {
    assert(node < placement.tree.count());

    const tree = placement.tree;
    const raw = placement.emitter.raw;
    const bounds = tree.parent_of(node).?;
    if (tree.kind_at(bounds) != .slice) return false;

    var colons: u32 = 0;
    var scan = tree.at(bounds).token_start;
    var child = tree.child_first_of(bounds);

    for (0..tree.count()) |_| {
        const held = child orelse break;
        const end = tree.at(held).token_start;

        for (raw[scan..end]) |kind| colons += @intFromBool(kind == .colon);

        if (held == node) break;

        scan = tree.at(held).token_end;
        child = tree.sibling_next_of(held);
    }

    assert(colons <= 2);

    return colons < 2;
}

fn assigns(placement: *const Placement, node: u32) bool {
    assert(node < placement.tree.count());

    return switch (placement.tree.kind_at(node)) {
        .ann_assign, .assign, .aug_assign, .@"return", .type_alias => true,
        else => false,
    };
}

fn joined(placement: *const Placement, node: u32) bool {
    assert(node < placement.tree.count());

    const tree = placement.tree;

    const text = switch (tree.kind_at(node)) {
        .yield, .yield_from => tree.child_first_of(node) orelse node,
        else => node,
    };

    const held = tree.at(text);

    assert(held.token_start < held.token_end);

    return switch (held.kind) {
        .constant, .joined_str => placement.emitter.joins(held.token_start),
        else => false,
    };
}

fn joins_trailed(placement: *const Placement, atom: u32) bool {
    assert(atom < placement.tree.count());

    const emitter = placement.emitter;
    const held = placement.tree.at(atom);

    assert(held.token_start < held.token_end);

    switch (held.kind) {
        .constant, .joined_str => {},
        else => return false,
    }

    const first = held.token_start;
    const last = held.token_end - 1;
    if (!is_string_start(emitter.raw[first])) return false;
    if (emitter.concat_end(first) != last) return false;

    const run: Run = .{ .first = first, .last = last };
    const found = concat.callee(emitter, run, placement.indent) orelse return false;
    return found.joins;
}

fn callee_landed(placement: *const Placement, node: u32) bool {
    assert(node < placement.tree.count());

    return callee_landed_comment(placement, node) != null;
}

fn callee_landed_comment(placement: *const Placement, node: u32) ?u32 {
    assert(node < placement.tree.count());

    const tree = placement.tree;
    var held = node;

    for (0..tree.count()) |_| {
        if (!trailered(tree.kind_at(held))) break;

        held = tree.child_first_of(held).?;
    }

    if (held == node) return null;

    const last = tree.at(held).token_end - 1;
    const comment = placement.emitter.rider(last) orelse return null;
    if (!concat.callee_lands(placement.emitter, .{ .comment = comment, .position = last })) {
        return null;
    }

    assert(comment > last);

    return comment;
}

fn headed_bare(placement: *const Placement, node: u32) bool {
    const tree = placement.tree;

    assert(node < tree.count());

    if (tree.kind_at(node) != .lambda) return false;

    const held = tree.at(node);
    const end = parameters_end(placement, node);

    assert(end > held.token_start);

    return !loosely_noted(placement.emitter.raw[held.token_start..end]);
}

fn loosely_noted(kinds: []const Kind) bool {
    assert(kinds.len > 0);

    var depth: u32 = 0;
    var grouped: u32 = 0;
    var previous: ?Kind = null;

    for (kinds) |kind| {
        if (is_layout(kind)) continue;

        if (kind == .comment) {
            if (depth == grouped) return true;

            continue;
        }

        const operand = if (previous) |held| ends_operand(held) else false;
        const groups = kind == .paren_open and !operand and depth == grouped;

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        grouped = @min(grouped + @intFromBool(groups), depth);
        previous = kind;
    }

    assert(grouped <= depth);

    return false;
}

pub fn parameters_end(placement: *const Placement, lambda: u32) u32 {
    assert(lambda < placement.tree.count());

    const tree = placement.tree;
    const raw = placement.emitter.raw;
    const keyword = tree.at(lambda).token_start;

    assert(tree.kind_at(lambda) == .lambda);
    assert(raw[keyword] == .lambda_keyword);

    var body = tree.child_first_of(lambda).?;

    for (0..tree.count()) |_| {
        body = tree.sibling_next_of(body) orelse break;
    }

    const colon = placement.significant_before(tree.at(body).token_start);
    var last = placement.significant_before(colon);

    assert(raw[colon] == .colon);

    if (raw[last] == .comma) last = placement.significant_before(last);

    assert(last >= keyword);

    return last + 1;
}

pub fn expands(placement: *const Placement, body: u32) bool {
    const tree = placement.tree;

    assert(body < tree.count());

    return switch (tree.kind_at(body)) {
        .call, .subscript => placement.chain_of(body).fluent,
        .dict,
        .dict_comp,
        .generator_exp,
        .list,
        .list_comp,
        .parenthesized,
        .set,
        .set_comp,
        .tuple,
        => false,
        else => true,
    };
}

fn settles(placement: *const Placement, nodes: NodePair) bool {
    assert(nodes.pair < placement.tree.count());
    assert(nodes.inner < placement.tree.count());

    const tree = placement.tree;
    const emitter = placement.emitter;
    const header = header_of(placement, nodes.pair) orelse return false;
    const held = tree.at(nodes.inner);
    const noted = trailed_within(placement, nodes);
    const trailed = noted or callee_landed(placement, nodes.inner);

    assert(nodes.pair < nodes.inner);

    if (noted) {
        if (annotates_valued(placement, nodes.pair)) return false;
    }

    if (trailed) {
        if (tree.parent_of(nodes.pair).? != header) return false;
        if (!assigns(placement, header)) return false;
        if (inlines(placement, nodes.inner)) return true;
        if (!right_to_left(placement, header)) return false;
        if (!trailered(tree.kind_at(nodes.inner))) return false;
    }

    var extent = placement.extent_of(header, placement.pair_of(nodes.pair));
    const fit = fitting.fitted(emitter, &extent);
    if (fit.fits) return true;
    if (trailed) return fit.opens and fit.broken.? >= held.token_start;

    if (operator_commented(placement, nodes.inner)) {
        if (fit.opens) return true;
        if (targets_before(placement, header)) return true;
    }

    extent.column += emitter.indent_width;
    extent.end = held.token_end;
    extent.start = held.token_start;

    return !fitting.fitted(emitter, &extent).fits;
}

fn annotates_valued(placement: *const Placement, pair: u32) bool {
    const tree = placement.tree;

    assert(tree.kind_at(pair) == .parenthesized);

    const parent = tree.parent_of(pair).?;

    assert(parent < pair);

    if (tree.kind_at(parent) != .ann_assign) return false;
    return tree.sibling_next_of(pair) != null;
}

fn trailed_within(placement: *const Placement, nodes: NodePair) bool {
    const tree = placement.tree;

    assert(nodes.pair < nodes.inner);
    assert(tree.kind_at(nodes.pair) == .parenthesized);

    for (tree.at(nodes.inner).token_end..tree.at(nodes.pair).token_end) |index| {
        if (placement.emitter.raw[index] == .comment) return true;
    }

    return false;
}

fn inlines(placement: *const Placement, node: u32) bool {
    assert(node < placement.tree.count());

    const held = placement.tree.at(node);

    assert(held.token_start < held.token_end);

    return switch (held.kind) {
        .constant => placement.emitter.raw[held.token_start] != .ellipsis,
        .joined_str, .name_node => true,
        else => false,
    };
}

fn trailered(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .attribute, .call, .subscript => true,
        else => false,
    };
}

fn right_to_left(placement: *const Placement, statement: u32) bool {
    assert(statement < placement.tree.count());

    const tree = placement.tree;
    const first = tree.child_first_of(statement).?;
    const second = tree.sibling_next_of(first) orelse return false;

    assert(assigns(placement, statement));

    return switch (tree.kind_at(statement)) {
        .ann_assign => tree.sibling_next_of(second) != null and splittable(placement, second),
        .assign => tree.sibling_next_of(second) != null or owns_brackets(tree.kind_at(first)),
        .aug_assign => owns_brackets(tree.kind_at(first)),
        .type_alias => tree.kind_at(second) == .type_params,
        else => false,
    };
}

fn targets_before(placement: *const Placement, statement: u32) bool {
    assert(statement < placement.tree.count());

    const tree = placement.tree;

    return switch (tree.kind_at(statement)) {
        .assign => value: {
            const first = tree.child_first_of(statement).?;
            const second = tree.sibling_next_of(first) orelse break :value false;
            break :value tree.sibling_next_of(second) != null;
        },
        .async_for, .@"for" => true,
        else => false,
    };
}

fn owns_brackets(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .list, .subscript, .tuple => true,
        else => false,
    };
}

fn splittable(placement: *const Placement, node: u32) bool {
    const tree = placement.tree;

    assert(node < tree.count());

    var held = node;

    for (0..tree.count()) |_| {
        const child = tree.child_first_of(held);
        const span = tree.at(held);

        switch (span.kind) {
            .attribute, .starred => if (tree.kind_at(child.?) == .parenthesized) return true,
            .unary_op => {},
            .await,
            .bin_op,
            .bool_op,
            .compare,
            .dict_comp,
            .generator_exp,
            .if_exp,
            .list_comp,
            .set_comp,
            .subscript,
            .yield_from,
            => return true,
            .call => {
                if (tree.kind_at(child.?) == .parenthesized) return true;
                return span.token_end - tree.at(child.?).token_end > hollow_tokens;
            },
            .constant => return span.token_end - span.token_start > 1,
            .dict, .list, .set, .tuple, .yield => return child != null,
            .joined_str => return placement.emitter.fstring_end(span.token_start) !=
                span.token_end - 1,
            .parenthesized => {},
            else => return false,
        }

        held = child.?;
    }

    return false;
}

fn header_of(placement: *const Placement, pair: u32) ?u32 {
    const tree = placement.tree;

    assert(tree.kind_at(pair) == .parenthesized);

    var held = pair;

    if (tree.kind_at(tree.parent_of(pair).?) == .await) {
        held = lifted(placement, pair) orelse return null;
    }

    const parent = tree.parent_of(held).?;

    return switch (tree.kind_at(parent)) {
        .assert => if (tree.child_first_of(parent) == held) parent else null,
        .match_case => null,
        .with_item => tree.parent_of(parent),
        else => parent,
    };
}

fn tied(placement: *const Placement, nodes: NodePair) bool {
    assert(nodes.pair < placement.tree.count());
    assert(nodes.inner < placement.tree.count());

    const emitter = placement.emitter;
    const outer = placement.tree.at(nodes.pair);
    const held = placement.tree.at(nodes.inner);

    assert(outer.token_start < held.token_start);
    assert(outer.token_end > held.token_end);

    if (emitter.raw[outer.token_start -| 1] == .comment) return true;

    for (outer.token_start..held.token_start) |index| {
        if (emitter.raw[index] == .comment) return true;
    }

    const suffix_held = suffixed(placement, nodes.inner) or accessed(placement, nodes.inner);

    if (suffix_held) {
        if (!nested(placement, nodes.pair)) return true;
    }

    for (held.token_end..outer.token_end) |index| {
        const position: u32 = @intCast(index);
        if (emitter.raw[position] != .comment) continue;
        if (emitter.heads_line(position)) return true;
    }

    return false;
}

pub fn multiline(placement: *const Placement, pair: u32) bool {
    assert(placement.tree.kind_at(pair) == .parenthesized);

    const held = innermost(placement, pair);

    assert(held > pair);

    const parent = placement.tree.parent_of(held).?;
    return answer_of(placement, .{ .node = held, .parent = parent }) == .multiline;
}

pub fn innermost(placement: *const Placement, pair: u32) u32 {
    const tree = placement.tree;

    assert(tree.kind_at(pair) == .parenthesized);

    var held = pair;

    for (0..tree.count()) |_| {
        if (tree.kind_at(held) != .parenthesized) break;

        held = tree.child_first_of(held).?;
    }

    assert(tree.kind_at(held) != .parenthesized);

    return held;
}

fn lifted(placement: *const Placement, node: u32) ?u32 {
    assert(node < placement.tree.count());

    const tree = placement.tree;
    var held = tree.parent_of(node).?;

    assert(tree.kind_at(held) == .await);

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(held).?;
        const paired = tree.kind_at(held) == .parenthesized;

        switch (tree.kind_at(parent)) {
            .expr => return if (paired) null else held,
            .parenthesized => {},
            .unary_op => if (paired) return null,
            else => {
                const site = site_of_child(placement, held);
                if (site == .element) return null;
                if (site == .enclosed) return null;
                if (!paired) return held;
                if (site != .header) return null;
                if (tied(placement, .{ .inner = innermost(placement, held), .pair = held })) {
                    return null;
                }
                return held;
            },
        }

        held = parent;
    }

    return null;
}

fn site_of(placement: *const Placement, node: u32) Site {
    assert(node < placement.tree.count());

    const parent = placement.tree.parent_of(node).?;

    assert(node > parent);

    if (placement.tree.kind_at(parent) != .await) return site_of_child(placement, node);
    return if (lifted(placement, node) == null) .loose else .header;
}

fn site_of_child(placement: *const Placement, node: u32) Site {
    assert(node < placement.tree.count());

    const tree = placement.tree;
    const parent = tree.parent_of(node).?;
    const first = tree.child_first_of(parent) == node;
    const last = tree.sibling_next_of(node) == null;
    const sole = first and last;
    const kind = tree.kind_at(node);

    assert(node > parent);

    return switch (tree.kind_at(parent)) {
        .ann_assign => if (first) .element else if (last) .header else .optional,
        .assert, .@"return" => .header,
        .assign, .aug_assign, .type_alias => if (last) .header else .element,
        .async_for, .@"for", .@"if", .@"while" => if (kind == .block) .element else .header,
        .async_function_def, .function_def => switch (kind) {
            .arguments, .block, .type_params => .element,
            else => .optional,
        },
        .decorator, .raise, .yield, .yield_from => .optional,
        .delete => if (sole) .header else .element,
        .except_handler => if (kind == .block) .element else .header,
        .lambda => if (last) .optional else .element,
        .match => if (first) .header else .element,
        .match_case => if (first) .element else if (kind == .block) .element else .header,
        .with_item => if (first) site_of_context(placement, node) else .element,
        else => .element,
    };
}

fn site_of_context(placement: *const Placement, context: u32) Site {
    assert(context < placement.tree.count());

    const tree = placement.tree;
    const item = tree.parent_of(context).?;

    assert(tree.kind_at(item) == .with_item);

    const statement = tree.parent_of(item).?;
    const first = tree.child_first_of(statement) == item;
    const alone = first and item_last(placement, statement) == item;
    if (!alone) return .element;

    const paired = tree.kind_at(context) == .parenthesized;
    const targeted = tree.sibling_next_of(context) != null;

    if (placement.with_parenthesized(statement)) {
        if (targeted) return .element;
        return if (paired) .enclosed else .element;
    }

    if (paired) return .header;
    return if (targeted) .element else .header;
}

fn answer_of(placement: *const Placement, relation: Relation) Answer {
    const tree = placement.tree;

    assert(relation.parent < relation.node);
    assert(tree.kind_at(relation.node) != .parenthesized);

    switch (tree.kind_at(relation.node)) {
        .yield, .yield_from => {},
        .await,
        .bin_op,
        .bool_op,
        .compare,
        .generator_exp,
        .if_exp,
        .lambda,
        .named_expr,
        .unary_op,
        => {
            if (tree.kind_at(relation.parent) == .await) return .always;
            return answer_of_value(placement, relation.node);
        },
        else => return answer_of_value(placement, relation.node),
    }

    if (!is_assignment(tree.kind_at(relation.parent))) return .always;

    const value = tree.child_first_of(relation.node) orelse return .never;
    const led = placement.led_by_comment(value);

    if (tree.kind_at(value) == .parenthesized) return if (led) .multiline else .never;
    if (led) return .never;

    return if (answer_of_value(placement, value) == .multiline) .multiline else .never;
}

fn answer_of_value(placement: *const Placement, node: u32) Answer {
    const tree = placement.tree;

    assert(node < tree.count());

    var awaited = false;
    var held = node;
    var chained = false;

    for (0..tree.count()) |_| {
        const kind = tree.kind_at(held);

        switch (kind) {
            .attribute, .await, .call, .subscript => {},
            .unary_op => {
                if (inverted_trailed(placement, held)) return .always;

                const operand = tree.child_first_of(held).?;
                const led = tree.at(operand).token_start - 1;

                if (powered(placement, operand)) return .never;

                if (placement.emitter.raw[led] == .comment) {
                    if (placement.emitter.heads_line(led)) return .always;
                }

                if (tree.kind_at(operand) == .parenthesized) return .never;
                if (dangles(placement, operand)) return .always;
                if (operator_trailed(placement, operand)) return .always;

                held = operand;

                continue;
            },
            else => return answer_of_end(placement, held, chained),
        }

        if (kind != .await) {
            if (placement.chain_of(held).fluent) return .multiline;
        }

        const trailed = kind == .attribute or kind == .call;

        chained = chained or kind != .await;

        if (trailed) {
            if (dangles(placement, held)) return if (awaited) .awaited else .always;
        }

        held = tree.child_first_of(held).?;

        if (kind == .await) {
            awaited = true;

            if (placement.emitter.raw[tree.at(held).token_start - 1] == .comment) {
                return if (tree.kind_at(held) == .parenthesized) .multiline else .never;
            }
        }

        if (tree.kind_at(held) == .parenthesized) {
            if (kind == .attribute) {
                if (pair_trailed(placement, held)) return .multiline;
            }

            return .never;
        }
    }

    return .best_fit;
}

fn answer_of_end(placement: *const Placement, node: u32, chained: bool) Answer {
    assert(node < placement.tree.count());

    const fitted = chained and joins_trailed(placement, node);
    if (fitted) return .best_fit;

    const numbered = chained and number_wrapped(placement, node);
    if (numbered) return .never;
    return answer_of_atom(placement, node);
}

fn number_wrapped(placement: *const Placement, node: u32) bool {
    assert(node < placement.tree.count());

    const parent = placement.tree.parent_of(node) orelse return false;
    const value = placement.number_of(parent) orelse return false;

    assert(placement.tree.at(node).token_start == value);

    return placement.number_end(value) == value + 1;
}

fn inverted_trailed(placement: *const Placement, node: u32) bool {
    const tree = placement.tree;
    const raw = placement.emitter.raw;

    assert(tree.kind_at(node) == .unary_op);

    var inverted = false;
    var held = node;

    for (0..tree.count()) |_| {
        if (tree.kind_at(held) != .unary_op) break;

        inverted = inverted or raw[tree.at(held).token_start] == .tilde;
        held = tree.child_first_of(held).?;
    }

    if (!inverted) return false;
    if (tree.kind_at(held) != .attribute) return false;

    for (0..tree.count()) |_| {
        const kind = tree.kind_at(held);
        const chained = kind == .attribute or kind == .call or kind == .subscript;
        if (!chained) return false;

        const value = tree.child_first_of(held).?;
        const enclosed = kind == .attribute and tree.kind_at(value) == .parenthesized;

        if (enclosed) return value_trailed(placement, value);

        held = value;
    }

    return false;
}

fn operator_commented(placement: *const Placement, node: u32) bool {
    const tree = placement.tree;

    assert(node < tree.count());

    var held = node;

    for (0..tree.count()) |_| {
        if (tree.kind_at(held) != .unary_op) return false;
        if (operator_trailed(placement, held)) return true;

        held = tree.child_first_of(held).?;
    }

    unreachable;
}

fn operator_trailed(placement: *const Placement, node: u32) bool {
    const emitter = placement.emitter;
    const tree = placement.tree;

    assert(node < tree.count());

    if (tree.kind_at(node) != .unary_op) return false;

    const held = tree.at(node);
    const operand = tree.at(tree.child_first_of(node).?);

    assert(held.token_start < operand.token_start);

    for (held.token_start + 1..operand.token_start) |index| {
        const position: u32 = @intCast(index);
        if (emitter.raw[position] != .comment) continue;
        if (!emitter.heads_line(position)) return true;
    }

    return false;
}

fn pair_trailed(placement: *const Placement, pair: u32) bool {
    const tree = placement.tree;

    assert(tree.kind_at(pair) == .parenthesized);

    var held = pair;

    for (0..tree.count()) |_| {
        if (tree.kind_at(held) != .parenthesized) return false;
        if (value_trailed(placement, held)) return true;

        held = tree.child_first_of(held).?;
    }

    return false;
}

fn value_trailed(placement: *const Placement, pair: u32) bool {
    assert(pair < placement.tree.count());

    const emitter = placement.emitter;
    const close_at = placement.tree.at(pair).token_end - 1;

    assert(placement.tree.kind_at(pair) == .parenthesized);
    assert(emitter.raw[close_at] == .paren_close);

    var scan = close_at;

    for (0..close_at) |_| {
        scan -= 1;

        const kind = emitter.raw[scan];
        if (kind != .comment) return false;
        if (!emitter.heads_line(scan)) return true;
    }

    return false;
}

fn answer_of_atom(placement: *const Placement, node: u32) Answer {
    const tree = placement.tree;

    assert(node < tree.count());

    return switch (tree.kind_at(node)) {
        .bool_op, .if_exp, .lambda, .named_expr, .starred => .multiline,
        .bin_op, .compare => if (texted(placement, node)) .never else .multiline,
        .constant, .joined_str => answer_of_text(placement, node),
        .dict,
        .dict_comp,
        .generator_exp,
        .list,
        .list_comp,
        .set,
        .set_comp,
        .tuple,
        => .never,
        else => .best_fit,
    };
}

fn answer_of_text(placement: *const Placement, node: u32) Answer {
    assert(node < placement.tree.count());

    const emitter = placement.emitter;
    const held = placement.tree.at(node);
    const first = held.token_start;
    const last = held.token_end - 1;

    assert(first <= last);

    if (emitter.raw[first] == .f_string_start) {
        if (emitter.fstring_end(first) != last) return .multiline;
        return if (interpolated.broken(emitter, .{ .first = first, .last = last }))
            .never
        else
            .best_fit;
    }

    if (first < last) return .multiline;
    if (!is_string_start(emitter.raw[first])) return .best_fit;

    const text = emitter.tokens[first].text(emitter.source);
    const body = text[prefix_of(text)..];

    const tripled = std.mem.startsWith(u8, body, triple_double) or
        std.mem.startsWith(u8, body, triple_single);

    if (!tripled) return .best_fit;
    return if (std.mem.findScalar(u8, body, '\n') == null) .best_fit else .never;
}

fn texted(placement: *const Placement, node: u32) bool {
    assert(node < placement.tree.count());

    const tree = placement.tree;
    const left = tree.child_first_of(node).?;

    assert(tree.kind_at(node) == .bin_op or tree.kind_at(node) == .compare);

    switch (tree.kind_at(left)) {
        .constant, .joined_str => {},
        else => return false,
    }

    if (answer_of_text(placement, left) != .never) return false;

    const right = tree.sibling_next_of(left).?;
    if (dangles(placement, right)) return false;

    for (tree.at(left).token_end..tree.at(right).token_start) |index| {
        if (placement.emitter.raw[index] == .comment) return false;
    }

    return bracketed(placement, right);
}

fn bracketed(placement: *const Placement, node: u32) bool {
    const tree = placement.tree;

    assert(node < tree.count());

    return switch (tree.kind_at(node)) {
        .call,
        .dict,
        .dict_comp,
        .generator_exp,
        .list,
        .list_comp,
        .parenthesized,
        .set,
        .set_comp,
        .subscript,
        => true,
        .tuple => placement.parenthesized(node),
        else => false,
    };
}

pub fn powered(placement: *const Placement, node: u32) bool {
    const tree = placement.tree;

    assert(node < tree.count());

    if (tree.kind_at(node) != .bin_op) return false;

    const left = tree.child_first_of(node).?;

    for (tree.at(left).token_end..tree.at(node).token_end) |index| {
        const kind = placement.emitter.raw[index];
        if (kind != .comment) return kind == .star_star;
    }

    return false;
}

fn dangles(placement: *const Placement, node: u32) bool {
    assert(node < placement.tree.count());

    const emitter = placement.emitter;
    const tree = placement.tree;
    const held = tree.at(node);

    assert(held.token_start < held.token_end);

    return switch (held.kind) {
        .attribute => dangles_name(placement, node),
        .call => commented(placement, tree.at(tree.child_first_of(node).?).token_end),
        .dict,
        .dict_comp,
        .generator_exp,
        .list,
        .list_comp,
        .set,
        .set_comp,
        .tuple,
        => opens_commented(placement, held.token_start),
        .subscript => value: {
            const end = tree.at(tree.child_first_of(node).?).token_end;

            for (end..held.token_end) |index| {
                const position: u32 = @intCast(index);
                if (emitter.raw[position] == .comment) continue;

                break :value opens_commented(placement, position);
            }

            break :value false;
        },
        else => false,
    };
}

fn commented(placement: *const Placement, start: u32) bool {
    const raw = placement.emitter.raw;

    assert(start <= raw.len);

    for (raw[start..], start..) |kind, index| {
        if (kind != .comment) return false;
        if (placement.emitter.heads_line(@intCast(index))) return true;
    }

    return false;
}

fn dangles_name(placement: *const Placement, node: u32) bool {
    const emitter = placement.emitter;
    const tree = placement.tree;

    assert(tree.kind_at(node) == .attribute);

    var dotted = false;

    for (tree.at(tree.child_first_of(node).?).token_end..tree.at(node).token_end) |index| {
        const position: u32 = @intCast(index);

        dotted = dotted or emitter.raw[position] == .dot;

        if (emitter.raw[position] != .comment) continue;
        if (dotted) return true;
        if (emitter.heads_line(position)) return true;
    }

    return false;
}

fn opens_commented(placement: *const Placement, position: u32) bool {
    const emitter = placement.emitter;

    assert(position < emitter.raw.len);

    if (!is_open(emitter.raw[position])) return false;
    if (emitter.raw[position + 1] != .comment) return false;
    return !emitter.heads_line(position + 1);
}

fn is_statement(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .ann_assign,
        .assert,
        .assign,
        .async_for,
        .async_function_def,
        .async_with,
        .aug_assign,
        .block,
        .class_def,
        .decorator,
        .delete,
        .else_clause,
        .except_handler,
        .expr,
        .finally_clause,
        .@"for",
        .function_def,
        .@"if",
        .import,
        .import_from,
        .match,
        .match_case,
        .module,
        .raise,
        .@"return",
        .@"try",
        .try_star,
        .type_alias,
        .@"while",
        .with,
        .with_item,
        => true,
        else => false,
    };

    if (kind == .parenthesized) assert(!result);

    return result;
}

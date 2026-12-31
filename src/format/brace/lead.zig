const std = @import("std");
const assert = std.debug.assert;
const access = @import("access.zig");
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const clause = @import("clause.zig");
const comment = @import("comment.zig");
const core = @import("emitter.zig");
const curry = @import("curry.zig");
const emit = @import("emit.zig");
const heritage = @import("heritage.zig");
const items = @import("items.zig");
const join = @import("join.zig");
const level = @import("level.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const own = @import("own.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const targets = @import("targets.zig");
const tern = @import("tern.zig");
const unite = @import("unite.zig");
const walk = @import("../walk.zig");
const Emitter = core.Emitter;

const Lead = struct {
    held: bool,
    leading: u32,
    position: u32,
};

const bar_columns: u32 = 2;
const spread_item_max: u32 = 4096;

pub fn leads(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(emitter.assigns == 0);
    assert(position < emitter.count);

    const parted = access.member_parted(emitter, position);
    const keyed = span.chain_keyed(emitter, position);

    emit.declares_closed(emitter, position);

    emitter.line_before = emitter.line_first;
    emitter.line_first = position;

    const leading = if (emitter.tokens[position].kind == .comment)
        line.coding(emitter, position) orelse position
    else
        position;

    emitter.chained = line.chains(emitter, leading);

    const opens = line.continues(emitter, leading, false);

    const lead: Lead = .{
        .held = line.continues(emitter, leading, true),
        .leading = leading,
        .position = position,
    };

    const based = leads_wanted(emitter, &lead);
    const stepped = based + owings(emitter, parted) + @intFromBool(keyed);

    leads_settled(emitter, &lead, opens, stepped);

    try line.level(emitter, stepped + step_of(emitter, leading));

    const newest = (emitter.lined + core.line_level_max - 1) % core.line_level_max;

    assert(emitter.lines[newest].start <= position);

    emitter.printed = stepped;

    line.rings(emitter, .{ .position = position, .stepped = stepped });
    emitter.line_start = false;
}

fn leads_wanted(emitter: *Emitter, lead: *const Lead) u32 {
    assert(lead.position < emitter.count);
    assert(lead.leading < emitter.count);

    if (unite.decorator_kept(emitter, lead.position)) return emitter.printed;
    if (owing_noted(emitter)) return emitter.printed;

    const mark = emit.mark_of(emitter, lead.leading);
    const inlined = mark & (brace.mark_indexed | brace.mark_inline) == brace.mark_inline;
    if (inlined) return emitter.printed;

    if (split.flushed(emitter, lead.leading)) {
        if (lead.held) return clause.base(emitter);
        return emitter.levels;
    }

    if (seated(emitter, lead)) |found| return found;
    if (lead.held) return carrying(emitter);
    return emitter.levels;
}

fn owing_noted(emitter: *const Emitter) bool {
    assert(emitter.line_before <= emitter.line_first);
    assert(emitter.line_first < emitter.count);

    if (emitter.owing > 0) return false;
    if (!split.unsourced(emitter)) return false;
    if (emitter.tokens[emitter.line_before].kind != .comment) return false;

    const held = line.coded(emitter) orelse return false;
    if (held > emitter.line_before) return false;
    return tern.owing_test(emitter);
}

fn leads_settled(emitter: *Emitter, lead: *const Lead, opens: bool, stepped: u32) void {
    assert(lead.position < emitter.count);
    assert(stepped < std.math.maxInt(u32));

    if (line.opens_a_clause(emitter, lead.position)) {
        emitter.claused_body = false;
        emitter.claused_depth = emitter.depth;
    }

    emitter.claused = line.clauses(emitter, lead.position);
    emitter.continued = opens;

    if (!opens) emitter.based = stepped;

    if (emitter.policy.chain_simples) {
        if (emitter.angled > 0) return;
    }

    if (opens) return;

    leads_typed(emitter, lead.position);
}

fn leads_typed(emitter: *Emitter, position: u32) void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.policy.chain_simples) {
        if (emitter.depth <= emitter.typed_depth) emitter.typed = false;
        if (emitter.typed) return;
    }

    if (emitter.depth == 0) {
        emitter.typed = emit.typing(emitter, position);
    } else if (statement_level(emitter)) {
        emitter.typed = emit.typing_alias(emitter, position);
    } else {
        return;
    }

    emitter.typed_depth = emitter.depth;
}

fn statement_level(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.depth == 0) return true;

    const frame = &emitter.nest[emitter.depth - 1];
    if (frame.kind != .block_start) return false;
    return body.bodied_brace(emitter, frame.open);
}

fn seated(emitter: *const Emitter, lead: *const Lead) ?u32 {
    assert(lead.position < emitter.count);
    assert(lead.leading < emitter.count);

    const leading = lead.leading;

    return targets.level(emitter, leading) orelse
        curry.callee_chain_level(emitter, leading) orelse
        join.arm_empty_level(emitter, leading) orelse
        join.angle_comment_level(emitter, leading) orelse
        tern.comment_wrapped(emitter, leading) orelse
        comment.keyword_comment_level(emitter, leading) orelse
        comment.union_comment_level(emitter, lead.position) orelse
        unite.annotation_comment_level(emitter, leading) orelse
        unite.intersect_level(emitter, leading) orelse
        tern.ternary_forced_level(emitter, leading) orelse
        bind.declares_level(emitter, leading) orelse
        clause.else_level(emitter, leading) orelse
        clause.do_level(emitter, leading) orelse
        tern.comment_branched(emitter, leading) orelse
        own.comment_assigned(emitter, leading) orelse
        list.computed_level(emitter, leading) orelse
        link.chain_cast_close(emitter, leading) orelse
        seated_dedents(emitter, lead.position) orelse
        bind.sequence_level(emitter, leading) orelse
        span.header_bodied(emitter, leading) orelse
        span.binary_level(emitter, leading) orelse
        span.binary_carried(emitter, leading) orelse
        heritage.level_at(emitter, leading) orelse
        unite.union_level(emitter, leading) orelse
        tern.ternary_level(emitter, leading) orelse
        own.assign_chain_level(emitter, leading) orelse
        own.noted_chain_level(emitter, leading) orelse
        span.chain_level(emitter, leading);
}

fn seated_dedents(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.line_first == position);

    if (!line.dedents(emitter, position)) return null;
    if (flat_closed(emitter, position)) return emitter.levels;
    assert(emitter.levels -| 1 < std.math.maxInt(u32));

    return emitter.levels -| 1;
}

fn flat_closed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const frame = emitter.nest[emitter.depth - 1];
    if (frame.close != position) return false;
    if (frame.indents) return false;
    if (!items.item_flat_at(emitter, frame.open)) return false;
    if (emitter.depth == 1) return true;

    const outer = emitter.nest[emitter.depth - 2];
    if (!emitter.tokens[outer.open].is_punctuation(.paren_open)) return true;
    if (!items.item_lined_at(emitter, outer.open)) return false;

    var after = emit.ahead_of(emitter, position) orelse return false;

    if (emitter.tokens[after].is_punctuation(.comma)) {
        after = emit.ahead_of(emitter, after) orelse return false;
    }

    return after == outer.close;
}

fn carrying(emitter: *const Emitter) u32 {
    assert(emitter.line_first < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.chained) {
        if (link.dotted(emitter)) |found| return found;
    }

    if (clause.within(emitter)) {
        if (clause.started(emitter)) return clause.base(emitter);
        const returned = @min(clause.base(emitter), emitter.printed) + 1;

        assert(returned < std.math.maxInt(u32));

        return returned;
    }

    if (emitter.continued) {
        const ended = group_closed(emitter) or item_ended(emitter);
        if (!ended) return emitter.printed;
    }

    const returned = @min(@min(emitter.levels, emitter.printed), emitter.indent) + 1;

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn group_closed(emitter: *const Emitter) bool {
    assert(emitter.line_first < emitter.count);
    assert(emitter.line_before <= emitter.line_first);

    if (!emitter.policy.spread_values) return false;
    if (!emitter.chained) return false;
    if (emitter.tokens[emitter.line_first].kind == .comment) return false;

    const close = line.coded(emitter) orelse return false;
    const kind = emitter.tokens[close].kind;
    const closes = walk.is_close(kind) or kind == .block_end;
    if (!closes) return false;
    if (emitter.line_before > close) return false;

    const open = emitter.brackets.open_of(close) orelse return false;
    return open < emitter.line_before;
}

fn item_ended(emitter: *const Emitter) bool {
    assert(emitter.line_first < emitter.count);
    assert(emitter.line_before <= emitter.line_first);

    if (!emitter.policy.spread_values) return false;
    if (!emitter.chained) return false;

    const head = link.chain_start(emitter, emitter.line_first) orelse return false;
    var depth: u32 = 0;
    var scan = emitter.line_before;

    while (scan < head) : (scan += 1) {
        const token = emitter.tokens[scan];
        const closes = walk.is_close(token.kind) or token.kind == .block_end;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) return true;

            depth -= 1;
        } else if (depth == 0) {
            if (token.is_punctuation(.comma)) return true;
        } else {}
    }

    return false;
}

fn owings(emitter: *Emitter, parted: bool) u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const held = emitter.owing;
    const owns = emitter.owns;

    emitter.owing = 0;
    emitter.owns = 0;

    if (parted) return 0;
    if (emitter.chained) return owns;

    const ungrouped = !owing_operand(emitter) or owing_grouped(emitter);

    if (ungrouped) {
        if (tern.owing_test(emitter)) return held;
        return 0;
    }

    const frame = line.frame(emitter);
    if (level.holds_a_condition(emitter, frame.open)) return 0;

    const owns_more = held > owns and frame.kind == .block_start;
    if (owns_more) return owns;
    return held;
}

fn owing_operand(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (!emitter.policy.chain_simples) return false;
    if (!list.spreads(emitter)) return false;

    const held = line.coded(emitter) orelse return false;
    return span.wrapping_operator(emitter, held);
}

fn step_of(emitter: *const Emitter, leading: u32) u32 {
    assert(leading < emitter.count);
    assert(emitter.line_first <= leading);

    if (emitter.policy.rest_binds) return 0;

    const steps = emit.mark_of(emitter, leading) & brace.mark_steps;

    assert(steps <= brace.mark_steps);

    return steps;
}

pub fn leveled_at(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const found = line.at(emitter, position) orelse return null;

    assert(found.start > 0);
    assert(found.start - 1 <= position);

    return found.level;
}

pub fn spread(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    return spread_within(emitter, .{ .depth = emitter.depth, .position = position });
}

pub fn spread_within(
    emitter: *const Emitter,
    bounds: struct { depth: u32, position: u32 },
) ?struct { u32, u32 } {
    assert(bounds.position < emitter.count);
    assert(bounds.depth <= emitter.depth);

    if (!emitter.policy.chain_simples) return null;

    var spread_level = emitter.printed;
    var open: ?u32 = null;

    for (emitter.nest[0..bounds.depth]) |frame| {
        if (frame.spread == null) continue;
        if (frame.open < emitter.line_first) continue;

        open = frame.open;

        if (frame.hugged > 0) {
            if (hug_whole(emitter, .{ .close = frame.close, .head = frame.hugged })) continue;
        }

        spread_level += 1;
    }

    const held = open orelse return null;
    const start = spread_item_start(emitter, .{ .open = held, .position = bounds.position });

    return .{ start, spread_level };
}

pub fn hug_whole(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.close < emitter.count);

    if (call.functioned(emitter, .{ .from = bounds.head, .to = bounds.close })) return true;

    const end = join.closing_of(emitter, bounds.head) orelse return false;
    const after = emit.ahead_of(emitter, end) orelse return false;
    if (after == bounds.close) return true;
    if (!emitter.tokens[after].is_punctuation(.comma)) return false;
    return emit.ahead_of(emitter, after) == bounds.close;
}

pub fn spread_item(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return null;
    if (emitter.depth == 0) return null;

    const frame = emitter.nest[emitter.depth - 1];
    if (frame.spread == null) return null;
    if (frame.open >= emitter.line_first) return null;

    const item = spread_item_start(emitter, .{ .open = frame.open, .position = position });
    if (item < emitter.line_first) return null;
    return .{ item, emitter.printed + 1 };
}

pub fn spread_item_seat(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (emitter.depth == 0) return null;
    return spread_item_seat_in(emitter, .{ .index = emitter.depth - 1, .position = position });
}

pub fn spread_item_seat_in(
    emitter: *const Emitter,
    bounds: struct { index: u32, position: u32 },
) ?struct { u32, u32 } {
    assert(bounds.position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return null;
    if (bounds.index >= emitter.depth) return null;

    const frame = emitter.nest[bounds.index];
    if (frame.spread == null) return null;
    if (frame.open >= emitter.line_first) return null;

    const item = spread_item_start(emitter, .{ .open = frame.open, .position = bounds.position });
    if (item < emitter.line_first) return null;

    const found = line.at(emitter, frame.open) orelse return null;
    const led = link.line_led(emitter, frame.open) orelse return null;
    const seat_level = spread_item_seat_level(emitter, .{ .led = led, .start = found.start });

    return .{ item, seat_level };
}

pub fn spread_seated(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (spread_item_seat(emitter, position)) |found| return .{ found[0], found[1] };
    return spread_outer_seat(emitter, position);
}

fn spread_outer_seat(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const started, _ = spread(emitter, position) orelse return null;
    var index = emitter.depth;

    while (index > 0) {
        index -= 1;

        const frame = emitter.nest[index];
        if (frame.open >= emitter.line_first) continue;
        if (frame.spread == null) return null;

        _, const seat_level = spread_item_seat_in(
            emitter,
            .{ .index = index, .position = position },
        ) orelse return null;

        return .{ started, seat_level };
    }

    return null;
}

fn spread_item_seat_level(emitter: *const Emitter, bounds: struct { led: u32, start: u32 }) u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(bounds.start > 0);
    assert(bounds.led < std.math.maxInt(u32));

    var seat_level = bounds.led;

    for (0..emitter.depth) |held| {
        const outer = emitter.nest[held];
        if (outer.spread == null) continue;
        if (outer.open < bounds.start - 1) continue;

        if (outer.hugged > 0) {
            if (hug_whole(emitter, .{ .close = outer.close, .head = outer.hugged })) continue;
        }

        seat_level += 1;
    }

    assert(seat_level - bounds.led <= emitter.depth);

    return seat_level;
}

pub fn item_led(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return null;

    var at = position;
    var steps: u32 = 0;
    var index = emitter.depth;

    while (index > 0) {
        index -= 1;

        const frame = emitter.nest[index];
        if (!item_led_eligible(emitter, frame, at)) continue;

        const found = line.at(emitter, at) orelse return null;
        if (spread_item_start(
            emitter,
            .{ .open = frame.open, .position = at },
        ) < found.start) break;

        steps += 1;
        at = frame.open;
    }

    if (steps == 0) return null;

    const led = link.line_led(emitter, at) orelse return null;
    assert(led + steps < std.math.maxInt(u32));

    return led + steps;
}

fn item_led_eligible(emitter: *const Emitter, frame: core.Frame, at: u32) bool {
    assert(at < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (frame.spread == null) return false;
    if (frame.open >= at) return false;

    if (frame.hugged > 0) {
        if (hug_whole(emitter, .{ .close = frame.close, .head = frame.hugged })) return false;
    }

    return true;
}

fn spread_item_start(emitter: *const Emitter, bounds: struct { open: u32, position: u32 }) u32 {
    assert(bounds.open < emitter.count);
    assert(bounds.position < emitter.count);

    const start = spread_item_scan(
        emitter,
        .{ .open = bounds.open, .position = bounds.position },
    );

    core.memo_store(
        emitter,
        .spread_item,
        .{ .answer = start, .argument = bounds.open, .position = bounds.position },
    );

    return start;
}

fn spread_item_scan(emitter: *const Emitter, bounds: struct { open: u32, position: u32 }) u32 {
    assert(bounds.open < emitter.count);
    assert(bounds.position < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.position;
    var steps: u32 = 0;

    while (steps < spread_item_max) : (steps += 1) {
        if (depth == 0) {
            if (core.memo_found(
                emitter,
                .spread_item,
                .{ .argument = bounds.open, .position = scan },
            )) |start| return start;
        }

        const back = emit.back_of(emitter, scan) orelse break;
        if (back <= bounds.open) break;

        const commented = emitter.tokens[back].kind == .comment;
        const skips = commented and emitter.brackets.code_after(back) != null;

        if (skips) {
            const first = emit.comments_first(emitter, back);

            assert(first > bounds.open);

            steps += emitter.brackets.stepped(.{ .from = first, .to = back });
            scan = first;

            continue;
        }

        if (bind.hole_open(emitter, back)) |hole| {
            scan = hole;

            continue;
        }

        if (spread_item_coded_comma(
            emitter,
            .{ .depth = depth, .position = back },
        )) return spread_item_coded(emitter, scan);

        depth = spread_item_depth(emitter, .{ .depth = depth, .position = back });
        scan = back;
    }

    return spread_item_coded(emitter, scan);
}

fn spread_item_depth(emitter: *const Emitter, bounds: struct { depth: u32, position: u32 }) u32 {
    assert(bounds.position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);
    assert(bounds.depth < std.math.maxInt(u32));

    const kind = emitter.tokens[bounds.position].kind;

    if (walk.is_close(kind)) {
        assert(bounds.depth + 1 < std.math.maxInt(u32));

        return bounds.depth + 1;
    }

    if (kind == .block_end) {
        assert(bounds.depth + 1 < std.math.maxInt(u32));

        return bounds.depth + 1;
    }

    if (walk.is_open(kind)) {
        assert(bounds.depth -| 1 < std.math.maxInt(u32));

        return bounds.depth -| 1;
    }

    if (kind == .block_start) {
        assert(bounds.depth -| 1 < std.math.maxInt(u32));

        return bounds.depth -| 1;
    }

    return bounds.depth;
}

fn spread_item_coded_comma(
    emitter: *const Emitter,
    bounds: struct { depth: u32, position: u32 },
) bool {
    assert(bounds.position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (bounds.depth != 0) return false;
    return emitter.tokens[bounds.position].kind.eql(.{ .punctuation = .comma });
}

fn spread_item_coded(emitter: *const Emitter, scan: u32) u32 {
    assert(scan < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (emitter.tokens[scan].kind != .comment) return scan;
    return line.coding(emitter, scan) orelse scan;
}

pub fn wide_wraps(emitter: *const Emitter) u32 {
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed < 2) return 0;

    const room = emitter.options.line_width -| (emitter.printed * emitter.options.indent_width);
    var count: u32 = 0;
    var held: u32 = 0;

    while (held < emitter.wraps_owed - 1) {
        if (wide_wraps_counted(emitter, .{ .held = held, .room = room })) count += 1;

        held += 1;
    }

    assert(count < emitter.wraps_owed);

    return count;
}

pub fn wide_seated(emitter: *const Emitter, seat: u32) bool {
    assert(seat < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed < 2) return false;

    const room = emitter.options.line_width -| (emitter.printed * emitter.options.indent_width);

    for (emitter.wrapped[0 .. emitter.wraps_owed - 1], 0..) |wrapped, index| {
        if (wrapped.start != seat) continue;
        if (wide_wraps_counted(emitter, .{ .held = @intCast(index), .room = room })) return true;
    }

    return false;
}

fn wide_wraps_counted(emitter: *const Emitter, bounds: struct { held: u32, room: u32 }) bool {
    assert(bounds.held < emitter.wraps_owed);

    const wrapped = emitter.wrapped[bounds.held];
    if (wrapped.start < emitter.line_first) return false;

    const wide = switch (wrapped.wrap) {
        .bodied, .hugged, .parens => true,
        else => false,
    };

    if (!wide) return false;
    return emitter.wraps_width[bounds.held] > bounds.room;
}

pub fn led_owed(emitter: *const Emitter) u32 {
    assert(emitter.broken_low <= emitter.broken);

    return emitter.shadow.owed_broken(emitter.broken_low);
}

pub fn chain_levels(emitter: *const Emitter) u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.line_first <= emitter.count);

    var levels_held: u32 = 0;

    for (0..emitter.depth) |index| {
        const held = emitter.nest[index];
        const hugged_line = held.hugged > 0 and held.hugged <= emitter.line_first;
        const spread_paren = held.spread != null and held.kind.eql(.{ .punctuation = .paren_open });
        const parted = spread_paren and held.open < emitter.line_first and !hugged_line;

        levels_held += @intFromBool(parted);
    }

    assert(levels_held <= emitter.depth);

    return levels_held;
}

pub fn spread_levels(emitter: *const Emitter) u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.line_first <= emitter.count);

    var levels_held: u32 = 0;

    for (0..emitter.depth) |index| {
        const held = emitter.nest[index];
        const bracketed = held.kind.eql(.{ .punctuation = .bracket_open });
        const braced = held.kind == .block_start or bracketed;
        const spreads = held.spread != null and held.open < emitter.line_first and braced;

        levels_held += @intFromBool(spreads);
    }

    assert(levels_held <= emitter.depth);

    return levels_held;
}

pub fn ternary_align_columns(emitter: *const Emitter) u32 {
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const room = emitter.options.line_width -| (emitter.printed * emitter.options.indent_width);
    var columns: u32 = 0;
    var held: u32 = 0;

    while (held < emitter.wraps_owed) {
        if (ternary_align_columns_counted(emitter, .{ .held = held, .room = room })) {
            columns += emitter.wraps_aligned[held] * bar_columns;
        }

        held += 1;
    }

    assert(columns % bar_columns == 0);

    return columns;
}

fn ternary_align_columns_counted(
    emitter: *const Emitter,
    bounds: struct { held: u32, room: u32 },
) bool {
    assert(bounds.held < emitter.wraps_owed);

    const wrapped = emitter.wrapped[bounds.held];
    if (wrapped.wrap != .ternary) return false;
    if (ternary_align_columns_led(emitter, wrapped.floor)) return true;
    return emitter.wraps_width[bounds.held] > bounds.room;
}

fn ternary_align_columns_led(emitter: *const Emitter, question: u32) bool {
    assert(question < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const found = line.at(emitter, question) orelse return false;
    return found.start - 1 == question;
}

pub fn ternary_align_outside(emitter: *const Emitter, mark: u32) u32 {
    assert(mark < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const linked = tern.ternary_linked_at(emitter, mark);
    var own_columns: u32 = 0;
    var chained: u32 = 0;

    if (linked) |found| {
        const held, const link_steps = found;

        own_columns = emitter.wraps_aligned[held] * bar_columns;

        if (link_steps > 0) chained = bar_columns;
    }

    const returned = (ternary_align_columns(emitter) -| own_columns) + chained;

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn item_shadowed(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!list.spreads(emitter)) return null;

    const frame = line.frame(emitter);
    if (frame.grouped == null) return null;
    if (frame.open >= emitter.line_first) return null;
    if (span.element_level(emitter, head) == null) return null;
    return emitter.shadow.inset_after(frame.grouped.?);
}

pub fn run_shadowed(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const shadowed_level = item_shadowed(emitter, head) orelse return null;
    const returned = shadowed_level + @intFromBool(call.header_item(emitter, head));

    assert(returned < std.math.maxInt(u32));

    return returned;
}

pub fn owing_grouped(emitter: *const Emitter) bool {
    assert(emitter.wraps_owed <= core.wrap_depth_max);
    assert(emitter.depth <= brace.nest_depth_max);

    for (0..emitter.wraps_owed) |index| {
        if (emitter.wrapped[index].wrap != .paired) return true;
    }

    assert(emitter.depth > 0);

    const frame = emitter.nest[emitter.depth - 1];
    return list.paren_grouped(emitter, .{ .close = frame.close, .open = frame.open });
}

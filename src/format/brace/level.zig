const std = @import("std");
const assert = std.debug.assert;
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const heritage = @import("heritage.zig");
const items = @import("items.zig");
const join = @import("join.zig");
const line = @import("line.zig");
const list = @import("list.zig");
const merge = @import("merge.zig");
const patterns = @import("patterns.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const tern = @import("tern.zig");
const unite = @import("unite.zig");
const tmpl = @import("tmpl.zig");
const walk = @import("../walk.zig");
const wide = @import("wide.zig");
const Emitter = core.Emitter;

pub fn raised(emitter: *const Emitter, position: u32, parted: bool) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.brace_levels) return true;
    if (items.item_flat_at(emitter, position)) return false;
    if (call.flat_paren(emitter, position)) return false;
    if (emitter.depth == 0) return true;
    if (list.computed_commented(emitter, position)) return false;

    if (wide.literal(emitter, position)) return true;

    if (wide.branched(emitter, position)) return true;

    if (wide.listed(emitter, position)) |listed| {
        if (listed == position) return true;
    }

    const outer = emitter.nest[emitter.depth - 1];

    assert(outer.open < emitter.count);

    if (tmpl.hole_level(emitter, outer.open) != null) return true;
    if (items.item_flat_at(emitter, outer.open)) return true;

    const opened = emitter.line_first > outer.open;

    const flat = !outer.parted and !opened and
        !body.parts_at(emitter, .{ .position = position, .previous = outer.open }) and
        !body.parting(emitter, .{ .from = outer.open, .to = position });

    if (flat) {
        if (!split.unsourced(emitter)) return false;
        if (!walk.substituting(emitter.source, emitter.tokens[outer.open])) return false;
        return tmpl.hole_indents(emitter, .{ .close = outer.close, .open = outer.open });
    }

    if (holds_a_condition(emitter, outer.open)) return true;

    if (opened) {
        const led = branch_led(emitter) or equals_led(emitter);
        if (led) return true;
    }

    const hugged = !outer.parted and hugs(emitter, outer.open) and line.carries_on(emitter) and
        !parted and !hugs(emitter, position);

    return !hugged;
}

fn branch_led(emitter: *const Emitter) bool {
    assert(emitter.line_first < emitter.count);
    assert(emitter.depth > 0);

    if (!emitter.policy.chain_simples) return false;

    const text = emitter.tokens[emitter.line_first].text(emitter.source);
    if (walk.eql(text, "?")) return !tern.optional(emitter, emitter.line_first);
    if (walk.eql(text, ":")) return tern.ternary(emitter, emitter.line_first);
    return false;
}

fn equals_led(emitter: *const Emitter) bool {
    assert(emitter.line_first < emitter.count);
    assert(emitter.depth > 0);

    if (!emitter.policy.chain_simples) return false;

    const held = emit.back_of(emitter, emitter.line_first) orelse return false;
    return emitter.tokens[held].is_punctuation(.assign);
}

pub fn holds_a_condition(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const held = emit.back_of(emitter, open) orelse return false;

    assert(held < open);

    return line.header_word(emitter, held);
}

fn hugs(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (body.parts(emitter, open)) return false;

    const held = emit.ahead_of(emitter, open) orelse return false;

    assert(held > open);

    if (emitter.tokens[held].kind == .comment) return false;
    return body.parted_by(
        emitter,
        .{ .from = emitter.tokens[open].end(), .to = emitter.tokens[held].offset },
    ) == 0;
}

pub fn nested(emitter: *const Emitter, position: u32, bounded: bool) u32 {
    assert(position < emitter.count);
    assert(emitter.line_first < emitter.count);

    if (span.union_bodied(emitter, position)) |found| return level_deeper(
        .{ .level = found, .steps = 1 },
    );

    const heads = line.header_word(emitter, emitter.line_first);
    const headed = emitter.policy.header_words.len == 0 or nested_headed(emitter, position);

    const statement = !body.class_valued(emitter, position) and
        (bounded or heritage.bodied(emitter, position) or
            (emit.bodied(emitter, position) and emitter.printed > emitter.levels and !heads and
                headed));

    const lined = emitter.policy.header_lines;
    const carried = if (lined) nested_carried(emitter, position) else null;

    if (statement) return level_deeper(.{ .level = emitter.levels, .steps = 1 });
    if (unite.intersect_chained(emitter, position)) |found| return level_deeper(
        .{ .level = found, .steps = 2 },
    );
    if (carried) |found| return level_deeper(.{ .level = found, .steps = 1 });
    if (merge.operand_level(emitter, position)) |found| return level_deeper(
        .{ .level = found, .steps = 1 },
    );
    if (span.opened_level(emitter, position)) |found| return level_deeper(
        .{ .level = found, .steps = 1 },
    );
    if (list.signature_level(emitter, position)) |found| return level_deeper(
        .{ .level = found, .steps = 1 },
    );
    if (angle_reopened_level(emitter, position)) |found| return level_deeper(
        .{ .level = found, .steps = 1 },
    );

    return level_deeper(.{ .level = emitter.printed, .steps = 1 });
}

fn level_deeper(bounds: struct { level: u32, steps: u32 }) u32 {
    assert(bounds.steps > 0);
    assert(bounds.steps <= 2);
    assert(bounds.level < std.math.maxInt(u32) - bounds.steps);

    const deeper = bounds.level + bounds.steps;

    assert(deeper > bounds.level);

    return deeper;
}

fn angle_reopened_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.line_first < emitter.count);

    if (emitter.tokens[position].kind != .block_start) return null;

    const arrow = emit.back_of(emitter, position) orelse return null;
    if (!walk.eql(emitter.tokens[arrow].text(emitter.source), "=>")) return null;

    const shut = emit.back_of(emitter, arrow) orelse return null;
    if (!emitter.tokens[shut].is_punctuation(.paren_close)) return null;

    const open = emitter.brackets.open_of(shut) orelse return null;
    var assign = emit.back_of(emitter, open) orelse return null;

    if (walk.eql(emitter.tokens[assign].text(emitter.source), "async")) {
        assign = emit.back_of(emitter, assign) orelse return null;
    }

    if (!emitter.tokens[assign].is_punctuation(.assign)) return null;

    const close = emit.back_of(emitter, assign) orelse return null;
    if (!walk.eql(emitter.tokens[close].text(emitter.source), ">")) return null;

    const angle = list.signature_angle_open(emitter, close) orelse return null;
    if (emitter.line_first <= angle) return null;
    if (emitter.line_first >= close) return null;
    return line.level_at(emitter, angle);
}

fn nested_carried(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.policy.header_lines);

    const head = span.header_lined(emitter, position) orelse return null;

    assert(head < position);

    if (!header_braced(emitter, .{ .head = head, .position = position })) return null;
    if (patterns.brace_of(emitter, position) == .pattern) return null;

    const level = line.level_at(emitter, head) orelse return null;
    if (level < emitter.printed) return level;
    return null;
}

fn nested_headed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.policy.header_words.len > 0);

    const head = line.head_word(emitter, position, emitter.policy.header_words) orelse return false;
    if (!line.header_word(emitter, head)) return false;
    return header_braced(emitter, .{ .head = head, .position = position });
}

fn header_braced(emitter: *const Emitter, bounds: struct { head: u32, position: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.position < emitter.count);

    if (!emitter.policy.chain_simples) return true;

    const after = emit.ahead_of(emitter, bounds.head) orelse return false;
    const looped = line.loop_awaited(emitter, after) != null;
    const open = if (looped) emit.ahead_of(emitter, after) orelse return false else after;
    const close = join.closing_of(emitter, open) orelse return false;
    const before = emit.back_of(emitter, bounds.position) orelse return false;

    return before == close;
}

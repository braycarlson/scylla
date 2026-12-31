const std = @import("std");
const assert = std.debug.assert;
const access = @import("access.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const lead = @import("lead.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const span = @import("span.zig");
const walk = @import("../walk.zig");
const Emitter = core.Emitter;
const sign_max: u32 = 16;
const signs: []const []const u8 = &.{ "!", "+", "-", "delete", "typeof", "void", "~" };
pub const Fit = enum { joined, parted };

pub fn fit(
    emitter: *const Emitter,
    bounds: struct { end: u32, equals: u32 },
) ?Fit {
    assert(bounds.equals < bounds.end);
    assert(bounds.end <= emitter.count);

    if (!emitter.policy.chain_simples) return null;

    const open = signed_open(emitter, bounds.equals) orelse return null;
    if (open >= bounds.end) return null;

    const close = emitter.brackets.close_of(open) orelse return null;
    const after = emitter.brackets.code_after(close) orelse emitter.count;
    if (after != bounds.end) return null;

    const word = emitter.brackets.code_after(open) orelse return null;
    if (!line.word_is(emitter, word, &.{ "await", "yield" })) return null;

    const head = emitter.brackets.code_after(word) orelse return null;
    const extent: core.Extent = .{
        .head = head,
        .stop = link.chain_stop(emitter, head) orelse return null,
    };
    if (emitter.brackets.code_after(extent.stop) != close) return null;
    if (access.member_slight(emitter, extent)) return .parted;
    if (link.member_call_chain(emitter, head)) return null;

    const wide = argued_wide(
        emitter,
        .{ .equals = bounds.equals, .extent = extent },
    ) orelse return null;

    return if (wide) .parted else .joined;
}

pub fn chained_wide(emitter: *const Emitter, bounds: struct { end: u32, equals: u32 }) bool {
    assert(bounds.equals < bounds.end);
    assert(bounds.end <= emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (frame.close != bounds.end) return false;
    if (!emitter.tokens[frame.open].is_punctuation(.paren_open)) return false;

    const outer = emitter.brackets.code_before(frame.open) orelse return false;
    if (!line.word_is(emitter, outer, &.{"="})) return false;

    const head = emitter.brackets.code_after(bounds.equals) orelse return false;
    const stop = link.chain_stop(emitter, head) orelse return false;
    if (emitter.brackets.code_after(stop) != bounds.end) return false;
    return argued_wide(
        emitter,
        .{ .equals = bounds.equals, .extent = .{ .head = head, .stop = stop } },
    ) orelse false;
}

fn argued_wide(
    emitter: *const Emitter,
    bounds: struct { equals: u32, extent: core.Extent },
) ?bool {
    assert(bounds.equals < bounds.extent.head);
    assert(bounds.extent.stop < emitter.count);

    const argued = argued_open(emitter, bounds.extent) orelse return null;
    const from, const level = seated(emitter, bounds.equals) orelse return null;
    const columns = span.printed_columns(
        emitter,
        .{ .from = from, .to = argued },
    );
    return level * emitter.options.indent_width + columns > emitter.options.line_width;
}

pub fn arrowed_operand_seat(emitter: *const Emitter, head: u32) ?struct { u32, u32 } {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return null;

    const open = emitter.brackets.code_before(head) orelse return null;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;

    const arrow = emitter.brackets.code_before(open) orelse return null;
    if (!line.word_is(emitter, arrow, &.{"=>"})) return null;

    const close = emitter.brackets.close_of(open) orelse return null;
    const found = line.at(emitter, open) orelse return null;

    assert(found.start > 0);

    const from = found.start - 1;
    const level = found.level;
    const inner = arrowed_levels(emitter, .{ .arrow = arrow, .from = from });
    const columns = (level + inner) * emitter.options.indent_width;
    const flat = span.printed_columns(emitter, .{ .from = from, .to = close });
    const wide = level * emitter.options.indent_width + flat >= emitter.options.line_width;
    if (!wide) return null;

    assert(open < close);

    return .{ open, columns };
}

fn arrowed_levels(emitter: *const Emitter, bounds: struct { arrow: u32, from: u32 }) u32 {
    assert(bounds.from < bounds.arrow);
    assert(bounds.arrow < emitter.count);

    var levels: u32 = 1;
    var paren: ?u32 = null;
    var scan = bounds.from;

    for (bounds.from..bounds.arrow) |_| {
        if (scan >= bounds.arrow) break;

        if (walk.is_open(emitter.tokens[scan].kind)) {
            const close = emitter.brackets.close_of(scan) orelse break;

            if (close < bounds.arrow) {
                scan = close + 1;

                continue;
            }

            const hugging = arrowed_hugging(emitter, .{ .paren = paren, .scan = scan });
            if (!hugging) levels += 1;

            paren = if (emitter.tokens[scan].is_punctuation(.paren_open)) scan else null;
        } else if (line.word_is(emitter, scan, &.{"=>"})) {
            if (paren == null) levels += 1;

            paren = null;
        } else {}

        scan += 1;
    }

    assert(levels > 0);

    return levels;
}

fn arrowed_hugging(emitter: *const Emitter, bounds: struct { paren: ?u32, scan: u32 }) bool {
    assert(bounds.scan < emitter.count);
    assert(walk.is_open(emitter.tokens[bounds.scan].kind));

    if (bounds.paren == null) return false;
    if (emitter.tokens[bounds.scan].is_punctuation(.paren_open)) return false;

    const before = emitter.brackets.code_before(bounds.scan) orelse return false;
    const token = emitter.tokens[before];
    return token.is_punctuation(.paren_open) or token.is_punctuation(.comma);
}

fn argued_open(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    var scan = extent.head;

    for (extent.head..extent.stop) |_| {
        if (scan >= extent.stop) return null;

        if (walk.is_open(emitter.tokens[scan].kind)) {
            const close = emitter.brackets.close_of(scan) orelse return null;
            const emptied = emitter.brackets.code_after(scan) == close;
            if (!emptied) return if (list.calling(emitter, scan)) scan else null;

            scan = close;
        }

        scan += 1;
    }

    return null;
}

fn seated(emitter: *const Emitter, equals: u32) ?struct { u32, u32 } {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (lead.spread(emitter, equals)) |held| return .{ held[0], held[1] };
    if (lead.spread_item(emitter, equals)) |held| return .{ held[0], held[1] };

    const found = line.at(emitter, equals) orelse return null;

    assert(found.start > 0);

    return .{ found.start - 1, found.level };
}

fn signed_open(emitter: *const Emitter, equals: u32) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = emitter.brackets.code_after(equals) orelse return null;
    if (!line.word_is(emitter, scan, signs)) return null;

    for (0..sign_max) |_| {
        scan = emitter.brackets.code_after(scan) orelse return null;
        if (line.word_is(emitter, scan, signs)) continue;
        return if (emitter.tokens[scan].is_punctuation(.paren_open)) scan else null;
    }

    return null;
}

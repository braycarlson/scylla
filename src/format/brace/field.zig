const std = @import("std");
const assert = std.debug.assert;
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const items = @import("items.zig");
const join = @import("join.zig");
const line = @import("line.zig");
const value = @import("value.zig");
const Emitter = core.Emitter;

pub fn split(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (emitter.tokens[step.position].kind == .comment) return null;
    if (emitter.depth == 0) return null;

    if (items.item_typed_at(emitter, step.previous)) return typed(
        emitter,
        .{ .colon = step.previous, .position = step.position },
    );
    if (!items.item_patterned_at(emitter, step.previous)) return null;
    return std.sort.binarySearch(u32, emitter.colons, step.previous, ordered) != null;
}

fn ordered(wanted: u32, held: u32) std.math.Order {
    assert(wanted < std.math.maxInt(u32));
    assert(held < std.math.maxInt(u32));

    return std.math.order(wanted, held);
}

fn typed(emitter: *const Emitter, bounds: struct { colon: u32, position: u32 }) ?bool {
    assert(bounds.position < emitter.count);
    assert(bounds.colon < bounds.position);

    if (emitter.line_first > bounds.position) return null;

    const last = typed_last(emitter, .{ .colon = bounds.colon, .position = bounds.position }) orelse
        return null;
    const whole = join.header_width(emitter, .{ .end = last, .from = emitter.line_first }) orelse
        return null;
    const width = join.header_width(emitter, .{ .end = last, .from = bounds.position }) orelse
        return null;
    const indent = emitter.options.indent_width;
    const room = emitter.options.line_width;

    if (emitter.printed * indent + whole + 1 <= room) return false;
    return (emitter.printed + 1) * indent + width + 1 <= room;
}

fn typed_last(emitter: *const Emitter, bounds: struct { colon: u32, position: u32 }) ?u32 {
    assert(bounds.position < emitter.count);
    assert(bounds.colon < bounds.position);

    const close = line.frame(emitter).close;
    if (close <= bounds.position) return null;
    if (close > emitter.count) return null;

    const stop = value.ended(emitter, .{ .close = close, .position = bounds.colon }) orelse
        return null;
    const before = emit.back_of(emitter, stop) orelse return null;
    const comma = emitter.tokens[before].is_punctuation(.comma);
    const last = if (comma) emit.back_of(emitter, before) orelse return null else before;

    if (last < bounds.position) return null;
    return last;
}

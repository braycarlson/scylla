const std = @import("std");
const assert = std.debug.assert;
const core = @import("emitter.zig");
const Emitter = core.Emitter;

pub fn bar_aligns(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return;
}

pub fn bar_dealigns(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = emitter.bar_aligned orelse return;
    if (close != position) return;

    emitter.bar_aligned = null;
    emitter.bar_parted = false;

    try emitter.document.push(.dealign);
}

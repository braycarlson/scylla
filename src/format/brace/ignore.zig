const std = @import("std");
const assert = std.debug.assert;
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const Emitter = core.Emitter;
const none: u32 = std.math.maxInt(u32);

pub fn suppressed_span(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.suppressed.len % 2 == 0);

    if (emitter.suppressed.len == 0) return null;

    var low: u32 = 0;
    var high: u32 = @intCast(@divExact(emitter.suppressed.len, 2));

    while (low < high) {
        const mid = low + @divFloor(high - low, 2);
        const start = emitter.suppressed[mid * 2];

        assert(start != none);

        if (start == position) {
            const tail = emitter.suppressed[mid * 2 + 1];
            if (tail < position) return null;
            if (tail >= emitter.count) return null;

            assert(tail >= position);

            return tail;
        }

        if (start < position) {
            low = mid + 1;
        } else {
            high = mid;
        }
    }

    return null;
}

pub fn suppressed_spanned(
    emitter: *Emitter,
    bounds: struct { position: u32, tail: u32 },
) error{Overflow}!void {
    assert(bounds.position <= bounds.tail);
    assert(bounds.tail < emitter.count);

    const offset = emitter.tokens[bounds.position].offset;
    const end = emitter.tokens[bounds.tail].end();

    assert(end >= offset);

    emitter.commented = false;
    emitter.previous = bounds.tail;
    emitter.resume_at = bounds.tail + 1;
    emitter.suppress_space = false;

    try emit.push_verbatim(
        emitter,
        bounds.position,
        .{ .offset = offset, .length = end - offset },
    );
}

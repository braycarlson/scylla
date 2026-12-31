const std = @import("std");
const assert = std.debug.assert;
const Buffer = @import("../../../stdx.zig").bounded.Buffer;
const Charmap = @import("../../../text.zig").charmap.Charmap;
pub const DecodeError = Charmap.DecodeError;
pub const EncodeError = Charmap.EncodeError || error{EncodingUnsupported};

pub const Cell = struct {
    byte_cell: u8,
    byte_row: u8,
};

pub const Output = union(enum) {
    none,
    one: u21,
    two: [2]u21,
};

pub const Sink = struct {
    buffer: []u8,
    measuring: bool,
    out_length: u64 = 0,
    read: u64 = 0,
    surplus_max: u64 = 0,
    write: u32 = 0,

    pub fn advance(sink: *Sink, consumed: u32) void {
        assert(consumed > 0);

        sink.read += consumed;

        assert(sink.read <= std.math.maxInt(u64));
    }

    pub fn emit(sink: *Sink, scalar: u21) bool {
        if (scalar > scalar_max) return false;
        if (is_surrogate(scalar)) return false;

        const width = std.unicode.utf8CodepointSequenceLength(scalar) catch unreachable;

        assert(width >= 1);
        assert(width <= 4);

        if (sink.measuring) {
            sink.out_length += width;

            const surplus = sink.out_length -| sink.read;

            if (surplus > sink.surplus_max) sink.surplus_max = surplus;

            return true;
        }

        assert(sink.write + width <= sink.buffer.len);

        const written = std.unicode.utf8Encode(scalar, sink.buffer[sink.write..][0..width]);

        assert((written catch unreachable) == width);

        sink.write += width;

        return true;
    }

    pub fn emit_byte(sink: *Sink, byte: u8) void {
        if (sink.measuring) {
            sink.out_length += 1;

            const surplus = sink.out_length -| sink.read;

            if (surplus > sink.surplus_max) sink.surplus_max = surplus;

            return;
        }

        assert(sink.write < sink.buffer.len);

        sink.buffer[sink.write] = byte;
        sink.write += 1;
    }

    pub fn emit_output(sink: *Sink, output: Output) bool {
        return switch (output) {
            .none => false,
            .one => |scalar| sink.emit(scalar),
            .two => |pair| sink.emit(pair[0]) and sink.emit(pair[1]),
        };
    }

    pub fn emit_step(sink: *Sink, scalar: u21, consumed: u32) bool {
        assert(consumed > 0);

        sink.read += consumed;

        return sink.emit(scalar);
    }

    pub fn emit_output_step(sink: *Sink, output: Output, consumed: u32) bool {
        assert(consumed > 0);

        sink.read += consumed;

        return sink.emit_output(output);
    }
};

const scalar_max: u21 = 0x10ffff;
const stack_staging_max: u32 = 8192;
const surrogate_first: u21 = 0xd800;
const surrogate_last: u21 = 0xdfff;

comptime {
    assert(surrogate_first < surrogate_last);
    assert(surrogate_last < scalar_max);
}

pub fn is_surrogate(scalar: u21) bool {
    return scalar >= surrogate_first and scalar <= surrogate_last;
}

pub fn decode_in_place(
    buffer: *Buffer,
    context: anytype,
    comptime decode_fn: fn (@TypeOf(context), []const u8, *Sink) ?u32,
) DecodeError!void {
    assert(buffer.count() <= buffer.capacity());

    const input_length = buffer.count();
    const capacity = buffer.capacity();
    var measure: Sink = .{ .buffer = &.{}, .measuring = true };

    if (decode_fn(context, buffer.const_slice(), &measure) != null) return error.ByteUndefined;
    if (measure.out_length > capacity) return error.Overflow;

    const out_length: u32 = @intCast(measure.out_length);
    const slack: u64 = capacity - input_length;

    if (measure.surplus_max <= slack) {
        const tail_start = capacity - input_length;

        std.mem.copyBackwards(
            u8,
            buffer.bytes[tail_start..capacity],
            buffer.bytes[0..input_length],
        );

        var sink: Sink = .{ .buffer = buffer.bytes[0..out_length], .measuring = false };
        const failed = decode_fn(context, buffer.bytes[tail_start..capacity], &sink);

        assert(failed == null);
        assert(sink.write == out_length);

        buffer.length = out_length;

        return;
    }

    if (input_length > stack_staging_max) return error.Overflow;

    var staging: [stack_staging_max]u8 = undefined;

    @memcpy(staging[0..input_length], buffer.bytes[0..input_length]);

    var sink: Sink = .{ .buffer = buffer.bytes[0..out_length], .measuring = false };
    const failed = decode_fn(context, staging[0..input_length], &sink);

    assert(failed == null);
    assert(sink.write == out_length);

    buffer.length = out_length;
}

pub fn encode_in_place(
    buffer: *Buffer,
    context: anytype,
    comptime encode_fn: fn (@TypeOf(context), []const u8, *Sink) bool,
) EncodeError!void {
    assert(buffer.count() <= buffer.capacity());

    const input_length = buffer.count();
    const capacity = buffer.capacity();
    var measure: Sink = .{ .buffer = &.{}, .measuring = true };

    if (!encode_fn(context, buffer.const_slice(), &measure)) return error.CharacterUndefined;
    if (measure.out_length > capacity) return error.EncodingUnsupported;

    const out_length: u32 = @intCast(measure.out_length);
    const slack: u64 = capacity - input_length;

    if (measure.surplus_max <= slack) {
        const tail_start = capacity - input_length;

        std.mem.copyBackwards(
            u8,
            buffer.bytes[tail_start..capacity],
            buffer.bytes[0..input_length],
        );

        var sink: Sink = .{ .buffer = buffer.bytes[0..out_length], .measuring = false };
        const ok = encode_fn(context, buffer.bytes[tail_start..capacity], &sink);

        assert(ok);
        assert(sink.write == out_length);

        buffer.length = out_length;

        return;
    }

    if (input_length > stack_staging_max) return error.EncodingUnsupported;

    var staging: [stack_staging_max]u8 = undefined;

    @memcpy(staging[0..input_length], buffer.bytes[0..input_length]);

    var sink: Sink = .{ .buffer = buffer.bytes[0..out_length], .measuring = false };
    const ok = encode_fn(context, staging[0..input_length], &sink);

    assert(ok);
    assert(sink.write == out_length);

    buffer.length = out_length;
}

pub fn read_u16_le(bytes: []const u8, offset: usize) u16 {
    assert(offset + 2 <= bytes.len);

    return std.mem.readInt(u16, bytes[offset..][0..2], .little);
}

pub fn read_u32_le(bytes: []const u8, offset: usize) u32 {
    assert(offset + 4 <= bytes.len);

    return std.mem.readInt(u32, bytes[offset..][0..4], .little);
}

pub fn binary_search_u16_pair(table: []const u8, key: u16) ?u16 {
    assert(table.len % 4 == 0);

    const count = table.len / 4;
    var low: u32 = 0;
    var high: u32 = @intCast(count);

    for (0..32) |_| {
        if (low >= high) return null;

        const mid = low + (high - low) / 2;
        const found = read_u16_le(table, mid * 4);

        if (found == key) return read_u16_le(table, mid * 4 + 2);

        if (found < key) {
            low = mid + 1;
        } else {
            high = mid;
        }
    }

    unreachable;
}

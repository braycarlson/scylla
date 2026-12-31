const std = @import("std");
const assert = std.debug.assert;

const Chunk = struct {
    kind: Kind,
    text: []const u8,

    const Kind = enum { number, text, underscore };

    fn value(chunk: *const Chunk) []const u8 {
        assert(chunk.kind == .number);

        return std.mem.trimStart(u8, chunk.text, "0");
    }

    fn zeros(chunk: *const Chunk) usize {
        const held = chunk.text.len - chunk.value().len;

        assert(held <= chunk.text.len);

        return held;
    }
};

const Chunks = struct {
    at: usize,
    text: []const u8,

    fn next(chunks: *Chunks) ?Chunk {
        const text = chunks.text;

        assert(chunks.at <= text.len);

        if (chunks.at == text.len) return null;

        const start = chunks.at;

        if (text[start] == '_') {
            chunks.at += 1;

            return .{ .kind = .underscore, .text = text[start..chunks.at] };
        }

        const digits = std.ascii.isDigit(text[start]);

        chunks.at += 1;

        for (start + 1..text.len) |_| {
            const byte = text[chunks.at];
            if (std.ascii.isDigit(byte) != digits) break;
            if (byte == '_') break;

            chunks.at += 1;
        }

        const held = text[start..chunks.at];
        const wide = std.mem.trimStart(u8, held, "0").len > digits_max;
        const numeric = digits and !wide;

        return .{ .kind = if (numeric) .number else .text, .text = held };
    }
};

const digits_max: usize = 19;

fn number_order(pair: *const struct { left: []const u8, right: []const u8 }) std.math.Order {
    if (pair.left.len != pair.right.len) return std.math.order(pair.left.len, pair.right.len);

    const held = std.mem.order(u8, pair.left, pair.right);

    if (pair.left.len == 0) assert(held == .eq);

    return held;
}

pub fn version_order(pair: *const struct { left: []const u8, right: []const u8 }) std.math.Order {
    assert(pair.left.len <= std.math.maxInt(u32));

    var lefts: Chunks = .{ .at = 0, .text = pair.left };
    var rights: Chunks = .{ .at = 0, .text = pair.right };
    var zeros: std.math.Order = .eq;

    for (0..pair.left.len + 1) |_| {
        const chunk_left = lefts.next() orelse return if (rights.next() == null) zeros else .lt;
        const chunk_right = rights.next() orelse return .gt;
        const underscored = chunk_left.kind == .underscore or chunk_right.kind == .underscore;

        if (underscored) {
            if (chunk_left.kind != .underscore) return .gt;
            if (chunk_right.kind != .underscore) return .lt;
            continue;
        }

        const numeric = chunk_left.kind == .number and chunk_right.kind == .number;

        if (numeric) {
            const held = number_order(&.{
                .left = chunk_left.value(),
                .right = chunk_right.value(),
            });

            if (held != .eq) return held;
            if (zeros == .eq) zeros = std.math.order(chunk_right.zeros(), chunk_left.zeros());
            continue;
        }

        const held = std.mem.order(u8, chunk_left.text, chunk_right.text);
        if (held != .eq) return held;
    }

    return zeros;
}

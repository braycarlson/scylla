const std = @import("std");
const assert = std.debug.assert;
const unicode = @import("unicode.zig");
const Buffer = @import("../stdx.zig").bounded.Buffer;
const Random = @import("../testing/random.zig");

pub const Charmap = enum(u8) {
    cp1250,
    cp1251,
    cp1252,
    cp1253,
    cp1254,
    cp1255,
    cp1256,
    cp1257,
    cp1258,
    iso8859_10,
    iso8859_11,
    iso8859_13,
    iso8859_14,
    iso8859_15,
    iso8859_16,
    iso8859_2,
    iso8859_3,
    iso8859_4,
    iso8859_5,
    iso8859_6,
    iso8859_7,
    iso8859_8,
    iso8859_9,
    latin_1,

    pub const DecodeError = Buffer.CapacityError || error{ByteUndefined};
    pub const EncodeError = error{CharacterUndefined};

    pub const Origins = struct {
        charmap: ?Charmap,
        offset: u32,
        origin: u32,
        text: []const u8,

        pub fn identity(text: []const u8) Origins {
            assert(text.len <= std.math.maxInt(u32));

            return .{ .charmap = null, .offset = 0, .origin = 0, .text = text };
        }

        pub fn init(text: []const u8, charmap: ?Charmap) Origins {
            assert(text.len <= std.math.maxInt(u32));

            return .{ .charmap = charmap, .offset = 0, .origin = 0, .text = text };
        }

        pub fn origin_of(origins: *Origins, offset: u32) u32 {
            assert(offset <= origins.text.len);

            if (origins.charmap == null) return offset;

            if (offset < origins.offset) {
                for (origins.text[offset..origins.offset]) |byte| {
                    origins.origin -= @intFromBool(!is_continuation(byte));
                }
            } else {
                for (origins.text[origins.offset..offset]) |byte| {
                    origins.origin += @intFromBool(!is_continuation(byte));
                }
            }

            origins.offset = offset;

            assert(origins.origin <= offset);

            if (offset == origins.text.len) return origins.origin;

            const origin = origins.origin - @intFromBool(is_continuation(origins.text[offset]));

            assert(origin <= offset);

            return origin;
        }
    };

    pub fn byte_of(charmap: Charmap, scalar: u21) ?u8 {
        assert(scalar <= scalar_max);

        if (std.math.cast(u7, scalar)) |ascii| return ascii;

        const wanted = std.math.cast(u16, scalar) orelse return null;
        const found = std.mem.findScalar(u16, charmap.scalars(), wanted) orelse return null;
        const byte: u8 = @intCast(byte_first + found);

        assert(charmap.scalar_of(byte) == scalar);

        return byte;
    }

    pub fn decode(charmap: Charmap, buffer: *Buffer) DecodeError!void {
        if (charmap.undefined_at(buffer.const_slice()) != null) return error.ByteUndefined;

        const length = charmap.decoded_length(buffer.const_slice());
        if (length > buffer.capacity()) return error.Overflow;

        var read = buffer.count();
        var write: u32 = @intCast(length);

        assert(read <= write);

        buffer.length = write;

        while (read < write) {
            read -= 1;

            const scalar = charmap.scalar_of(buffer.bytes[read]).?;
            const width = std.unicode.utf8CodepointSequenceLength(scalar) catch unreachable;

            write -= width;

            const encoded = std.unicode.utf8Encode(scalar, buffer.bytes[write..][0..width]);

            assert((encoded catch unreachable) == width);
        }

        assert(read == write);
    }

    fn decoded_length(charmap: Charmap, bytes: []const u8) u64 {
        assert(bytes.len <= std.math.maxInt(u32));

        var length: u64 = 0;

        for (bytes) |byte| {
            const scalar = charmap.scalar_of(byte).?;

            length += std.unicode.utf8CodepointSequenceLength(scalar) catch unreachable;
        }

        assert(length >= bytes.len);

        return length;
    }

    pub fn encode(charmap: Charmap, buffer: *Buffer) EncodeError!void {
        if (!charmap.encodes(buffer.const_slice())) return error.CharacterUndefined;

        const length = buffer.count();
        var read: u32 = 0;
        var write: u32 = 0;

        while (read < length) {
            const scalar = unicode.decode(buffer.bytes[0..length], read).?;

            assert(write <= read);

            buffer.bytes[write] = charmap.byte_of(scalar.value).?;
            read += scalar.width;
            write += 1;
        }

        buffer.truncate(write);
    }

    fn encodes(charmap: Charmap, text: []const u8) bool {
        assert(text.len <= std.math.maxInt(u32));

        var offset: u32 = 0;

        while (offset < text.len) {
            const scalar = unicode.decode(text, offset) orelse return false;
            if (charmap.byte_of(scalar.value) == null) return false;

            offset += scalar.width;
        }

        assert(offset == text.len);

        return true;
    }

    pub fn scalar_of(charmap: Charmap, byte: u8) ?u21 {
        if (byte < byte_first) return byte;

        const index = byte -% byte_first;

        assert(index < byte_count);

        const scalar = charmap.scalars()[index];
        if (scalar == scalar_none) return null;

        assert(scalar >= byte_first);

        return scalar;
    }

    fn scalars(charmap: Charmap) *const [byte_count]u16 {
        return &tables[@backingInt(charmap)];
    }

    pub fn undefined_at(charmap: Charmap, bytes: []const u8) ?u32 {
        assert(bytes.len <= std.math.maxInt(u32));

        for (bytes, 0..) |byte, index| {
            if (charmap.scalar_of(byte) != null) continue;

            const offset: u32 = @intCast(index);

            assert(offset < bytes.len);

            return offset;
        }

        return null;
    }
};

const Held = struct {
    buffer: Buffer,
    bytes: [source_bytes_max_test]u8,
    length: u32,
    storage: [text_bytes_max_test]u8,

    fn defined(held: *Held, charmap: Charmap) void {
        held.length = 0;

        for (0..source_bytes_max_test) |byte| {
            if (charmap.scalar_of(@intCast(byte)) == null) continue;

            held.bytes[held.length] = @intCast(byte);
            held.length += 1;
        }

        assert(held.length >= byte_count);

        held.fill();
    }

    fn fill(held: *Held) void {
        assert(held.length <= source_bytes_max_test);

        held.buffer = .init_storage(&held.storage);
        held.buffer.push(held.raw()) catch unreachable;

        assert(held.buffer.count() == held.length);
    }

    fn raw(held: *const Held) []const u8 {
        return held.bytes[0..held.length];
    }
};

const byte_count: u32 = 128;
const byte_first: u8 = 0x80;
const scalar_max: u21 = 0x10ffff;
const scalar_none: u16 = 0;
const word_length: u32 = 4;
const word_none = "----";

const tables = tables: {
    @setEvalBranchQuota(1 << 16);

    const charmaps = std.enums.values(Charmap);
    const rows = @embedFile("charmaps.txt");
    var held: [charmaps.len][byte_count]u16 = undefined;
    var offset: usize = 0;

    for (charmaps, &held) |charmap, *scalars| {
        const name = @tagName(charmap) ++ "\n";

        assert(std.mem.startsWith(u8, rows[offset..], name));

        offset += name.len;

        for (scalars) |*scalar| {
            scalar.* = word_scalar(rows[offset..][0..word_length]);
            offset += word_length + 1;
        }
    }

    assert(offset == rows.len);

    break :tables held;
};

const source_bytes_max_test: u32 = 256;
const text_bytes_max_test: u32 = 3 * source_bytes_max_test;

comptime {
    assert(byte_first == std.math.maxInt(u8) + 1 - byte_count);
    assert(scalar_none < byte_first);
}

fn is_continuation(byte: u8) bool {
    return byte & 0xc0 == 0x80;
}

fn word_scalar(word: *const [word_length]u8) u16 {
    if (std.mem.eql(u8, word, word_none)) return scalar_none;

    var scalar: u16 = 0;

    for (word) |digit| {
        const value = std.fmt.charToDigit(digit, 16) catch unreachable;

        scalar = scalar << 4 | value;
    }

    assert(scalar >= byte_first);

    return scalar;
}

test "a charmap decodes all 256 bytes as CPython 3.14 decodes them" {
    const samples = [_]struct { charmap: Charmap, digest: u32, undefined_count: u32 }{
        .{ .charmap = .cp1250, .digest = 0x7f23414e, .undefined_count = 5 },
        .{ .charmap = .cp1251, .digest = 0x66e86048, .undefined_count = 1 },
        .{ .charmap = .cp1252, .digest = 0x65b9742b, .undefined_count = 5 },
        .{ .charmap = .cp1253, .digest = 0x129c29d5, .undefined_count = 17 },
        .{ .charmap = .cp1254, .digest = 0x53935307, .undefined_count = 7 },
        .{ .charmap = .cp1255, .digest = 0xdea912f8, .undefined_count = 23 },
        .{ .charmap = .cp1256, .digest = 0x8367b5df, .undefined_count = 0 },
        .{ .charmap = .cp1257, .digest = 0xc4d3d902, .undefined_count = 12 },
        .{ .charmap = .cp1258, .digest = 0x64741354, .undefined_count = 9 },
        .{ .charmap = .iso8859_10, .digest = 0x089868cc, .undefined_count = 0 },
        .{ .charmap = .iso8859_11, .digest = 0x412f376f, .undefined_count = 8 },
        .{ .charmap = .iso8859_13, .digest = 0x5c6439a4, .undefined_count = 0 },
        .{ .charmap = .iso8859_14, .digest = 0x253dd934, .undefined_count = 0 },
        .{ .charmap = .iso8859_15, .digest = 0x231c9963, .undefined_count = 0 },
        .{ .charmap = .iso8859_16, .digest = 0x851621fc, .undefined_count = 0 },
        .{ .charmap = .iso8859_2, .digest = 0x7f9be008, .undefined_count = 0 },
        .{ .charmap = .iso8859_3, .digest = 0xac6b6806, .undefined_count = 7 },
        .{ .charmap = .iso8859_4, .digest = 0xb577d67a, .undefined_count = 0 },
        .{ .charmap = .iso8859_5, .digest = 0x4458fa5e, .undefined_count = 0 },
        .{ .charmap = .iso8859_6, .digest = 0x76c24ccd, .undefined_count = 45 },
        .{ .charmap = .iso8859_7, .digest = 0x8196125c, .undefined_count = 3 },
        .{ .charmap = .iso8859_8, .digest = 0x05d2afb9, .undefined_count = 36 },
        .{ .charmap = .iso8859_9, .digest = 0xfd13f017, .undefined_count = 0 },
        .{ .charmap = .latin_1, .digest = 0xf8eaab81, .undefined_count = 0 },
    };

    for (samples, std.enums.values(Charmap)) |sample, charmap| {
        var hasher: std.hash.Crc32 = .init();
        var undefined_count: u32 = 0;

        for (0..source_bytes_max_test) |byte| {
            const scalar = charmap.scalar_of(@intCast(byte));
            const unit: u16 = @intCast(scalar orelse std.math.maxInt(u16));
            var units: [2]u8 = undefined;

            std.mem.writeInt(u16, &units, unit, .little);
            hasher.update(&units);
            undefined_count += @intFromBool(scalar == null);
        }

        try std.testing.expectEqual(charmap, sample.charmap);
        try std.testing.expectEqual(sample.digest, hasher.final());
        try std.testing.expectEqual(sample.undefined_count, undefined_count);
    }
}

test "every byte a charmap defines decodes to one character that encodes back to it" {
    var held: Held = undefined;

    for (std.enums.values(Charmap)) |charmap| {
        held.defined(charmap);

        try charmap.decode(&held.buffer);

        const text = held.buffer.const_slice();

        try std.testing.expectEqual(held.length, try std.unicode.utf8CountCodepoints(text));

        try charmap.encode(&held.buffer);

        try std.testing.expectEqualSlices(u8, held.raw(), held.buffer.const_slice());
    }
}

test "an origin maps every offset of the decoded text to the byte it came from" {
    var held: Held = undefined;

    for (std.enums.values(Charmap)) |charmap| {
        held.defined(charmap);

        try charmap.decode(&held.buffer);

        const text = held.buffer.const_slice();
        var ascending: Charmap.Origins = .init(text, charmap);
        var offset: u32 = 0;

        for (held.raw(), 0..) |byte, index| {
            const scalar = unicode.decode(text, offset).?;

            try std.testing.expectEqual(charmap.scalar_of(byte), scalar.value);

            for (0..scalar.width) |inside| {
                const asked = offset + @as(u32, @intCast(inside));
                var alone: Charmap.Origins = .init(text, charmap);

                try std.testing.expectEqual(index, ascending.origin_of(asked));
                try std.testing.expectEqual(index, alone.origin_of(asked));
            }

            offset += scalar.width;
        }

        try std.testing.expectEqual(held.length, ascending.origin_of(offset));
        try std.testing.expectEqual(0, ascending.origin_of(0));
        try std.testing.expectEqual(text.len, offset);
    }
}

test "an origin in text that needed no charmap is the offset itself" {
    var origins: Charmap.Origins = .identity("caf\xc3\xa9");

    for ([_]u32{ 5, 0, 3, 4 }) |offset| {
        try std.testing.expectEqual(offset, origins.origin_of(offset));
    }
}

test "a byte a charmap leaves undefined is found and the buffer keeps its bytes" {
    const samples = [_]struct { bytes: []const u8, charmap: Charmap, offset: u32 }{
        .{ .bytes = "\x81", .charmap = .cp1252, .offset = 0 },
        .{ .bytes = "caf\xe9 \x9d\x81", .charmap = .cp1252, .offset = 5 },
        .{ .bytes = "\xe9\xff", .charmap = .iso8859_7, .offset = 1 },
        .{ .bytes = "\xa1\xdb", .charmap = .iso8859_11, .offset = 1 },
    };

    var storage: [64]u8 = undefined;

    for (samples) |sample| {
        var buffer: Buffer = .init_storage(&storage);

        try buffer.push(sample.bytes);

        try std.testing.expectEqual(sample.offset, sample.charmap.undefined_at(sample.bytes));
        try std.testing.expectError(error.ByteUndefined, sample.charmap.decode(&buffer));
        try std.testing.expectEqualStrings(sample.bytes, buffer.const_slice());
    }
}

test "a buffer without room for the decoded text overflows and keeps its bytes" {
    const bytes = "a\x80\xe9";
    var storage: [6]u8 = undefined;
    var narrow: Buffer = .init_storage(storage[0..5]);
    var exact: Buffer = .init_storage(&storage);

    try narrow.push(bytes);
    try std.testing.expectError(error.Overflow, Charmap.cp1252.decode(&narrow));
    try std.testing.expectEqualStrings(bytes, narrow.const_slice());

    try exact.push(bytes);
    try Charmap.cp1252.decode(&exact);
    try std.testing.expectEqualStrings("a\u{20ac}\u{e9}", exact.const_slice());
}

test "a character outside a charmap does not encode and the buffer keeps its text" {
    const samples = [_]struct { charmap: Charmap, text: []const u8 }{
        .{ .charmap = .latin_1, .text = "a\u{20ac}" },
        .{ .charmap = .cp1252, .text = "\u{81}" },
        .{ .charmap = .cp1251, .text = "caf\u{e9}" },
        .{ .charmap = .iso8859_15, .text = "\u{a4}" },
        .{ .charmap = .cp1252, .text = "\u{1f600}" },
        .{ .charmap = .cp1252, .text = "\xe9" },
    };

    var storage: [64]u8 = undefined;

    for (samples) |sample| {
        var buffer: Buffer = .init_storage(&storage);

        try buffer.push(sample.text);

        try std.testing.expectError(error.CharacterUndefined, sample.charmap.encode(&buffer));
        try std.testing.expectEqualStrings(sample.text, buffer.const_slice());
    }
}

test "random bytes round trip and map their origins in any order" {
    var random: Random = .init(0x9e37_79b9_7f4a_7c15);
    var held: Held = undefined;

    for (0..512) |_| {
        const charmaps = std.enums.values(Charmap);
        const charmap = charmaps[random.below(charmaps.len)];

        held.defined(charmap);

        const pool = held.bytes;
        const pool_length = held.length;

        held.length = random.below(source_bytes_max_test) + 1;

        for (held.bytes[0..held.length]) |*byte| byte.* = pool[random.below(pool_length)];

        held.fill();

        try charmap.decode(&held.buffer);

        const text = held.buffer.const_slice();
        var origins: Charmap.Origins = .init(text, charmap);

        for (0..32) |_| {
            const asked = random.below(@intCast(text.len));
            const start = scalar_start(text, asked);
            const count = try std.unicode.utf8CountCodepoints(text[0..start]);

            try std.testing.expectEqual(count, origins.origin_of(asked));
        }

        try charmap.encode(&held.buffer);

        try std.testing.expectEqualSlices(u8, held.raw(), held.buffer.const_slice());
    }
}

fn scalar_start(text: []const u8, offset: u32) u32 {
    assert(offset < text.len);

    var start = offset;

    for (0..unicode.width_max) |_| {
        if (!is_continuation(text[start])) break;

        start -= 1;
    }

    assert(!is_continuation(text[start]));

    return start;
}

const std = @import("std");
const assert = std.debug.assert;
const unicode = @import("../../../text.zig").unicode;
const writer = @import("writer.zig");
const Buffer = @import("../../../stdx.zig").bounded.Buffer;
const Charmap = @import("../../../text.zig").charmap.Charmap;

pub const SingleByte = enum(u8) {
    cp1006,
    cp1125,
    cp437,
    cp720,
    cp737,
    cp775,
    cp850,
    cp852,
    cp855,
    cp856,
    cp857,
    cp858,
    cp860,
    cp861,
    cp862,
    cp863,
    cp864,
    cp865,
    cp866,
    cp869,
    cp874,
    hp_roman8,
    koi8_r,
    koi8_t,
    koi8_u,
    kz1048,
    mac_arabic,
    mac_croatian,
    mac_cyrillic,
    mac_farsi,
    mac_greek,
    mac_iceland,
    mac_latin2,
    mac_roman,
    mac_romanian,
    mac_turkish,
    palmos,
    ptcp154,
    tis_620,

    pub fn byte_of(charmap: SingleByte, scalar: u21) ?u8 {
        assert(scalar <= scalar_max);

        const wanted = std.math.cast(u16, scalar) orelse return null;
        const base = @as(usize, @backingInt(charmap)) * byte_count * 2;
        var index: u32 = byte_count;

        while (index > 0) {
            index -= 1;

            if (writer.read_u16_le(table_bytes, base + index * 2) == wanted) {
                const byte: u8 = @intCast(byte_first + index);

                assert(charmap.scalar_of(byte) == scalar);

                return byte;
            }
        }

        if (charmap == .cp864) {
            if (scalar == cp864_percent_scalar) return cp864_percent_byte;
            if (scalar == cp864_percent_byte) return null;
        }

        if (std.math.cast(u7, scalar)) |ascii| return ascii;
        return null;
    }

    pub fn decode(charmap: SingleByte, buffer: *Buffer) Charmap.DecodeError!void {
        assert(buffer.count() <= buffer.capacity());

        if (charmap.undefined_at(buffer.const_slice()) != null) return error.ByteUndefined;

        const length = charmap.decoded_length(buffer.const_slice());
        if (length > buffer.capacity()) return error.Overflow;

        var read = buffer.count();
        var write: u32 = @intCast(length);

        assert(read <= write);

        buffer.length = write;

        while (read > 0) {
            read -= 1;

            const scalar = charmap.scalar_of(buffer.bytes[read]).?;
            const width = std.unicode.utf8CodepointSequenceLength(scalar) catch unreachable;

            write -= width;

            const encoded = std.unicode.utf8Encode(scalar, buffer.bytes[write..][0..width]);

            assert((encoded catch unreachable) == width);
        }

        assert(write == 0);
    }

    pub fn encode(charmap: SingleByte, buffer: *Buffer) Charmap.EncodeError!void {
        assert(buffer.count() <= buffer.capacity());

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

    pub fn scalar_of(charmap: SingleByte, byte: u8) ?u21 {
        if (byte >= byte_first) assert(byte - byte_first < byte_count);

        if (charmap == .cp864) {
            if (byte == cp864_percent_byte) return cp864_percent_scalar;
        }

        if (byte < byte_first) return byte;

        const index: u32 = byte - byte_first;
        const offset = (@as(usize, @backingInt(charmap)) * byte_count + index) * 2;
        const scalar = writer.read_u16_le(table_bytes, offset);

        if (scalar == scalar_none) return null;

        assert(scalar <= std.math.maxInt(u16) - 1);

        return scalar;
    }

    pub fn undefined_at(charmap: SingleByte, bytes: []const u8) ?u32 {
        assert(bytes.len <= std.math.maxInt(u32));

        for (bytes, 0..) |byte, index| {
            if (charmap.scalar_of(byte) != null) continue;

            const offset: u32 = @intCast(index);

            assert(offset < bytes.len);

            return offset;
        }

        return null;
    }

    fn decoded_length(charmap: SingleByte, bytes: []const u8) u64 {
        assert(bytes.len <= std.math.maxInt(u32));

        var length: u64 = 0;

        for (bytes) |byte| {
            const scalar = charmap.scalar_of(byte).?;

            length += std.unicode.utf8CodepointSequenceLength(scalar) catch unreachable;
        }

        assert(length >= bytes.len);

        return length;
    }

    fn encodes(charmap: SingleByte, text: []const u8) bool {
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
};

const byte_count: u32 = 128;
const byte_first: u8 = 0x80;
const cp864_percent_byte: u8 = '%';
const cp864_percent_scalar: u21 = 0x066a;
const scalar_max: u21 = 0x10ffff;
const scalar_none: u16 = 0xffff;
const table_bytes = @embedFile("charmaps.bin");

comptime {
    const count = @typeInfo(SingleByte).@"enum".field_names.len;

    assert(count == 39);
    assert(table_bytes.len == count * byte_count * 2);
}

test "all 39 single-byte charmaps decode every byte as CPython 3.14 decodes it" {
    const samples = [_]struct { charmap: SingleByte, digest: u32, undefined_count: u32 }{
        .{ .charmap = .cp1006, .digest = 0xe2e0abe5, .undefined_count = 0 },
        .{ .charmap = .cp1125, .digest = 0x27ca0db4, .undefined_count = 0 },
        .{ .charmap = .cp437, .digest = 0xc4247276, .undefined_count = 0 },
        .{ .charmap = .cp720, .digest = 0x2aca4e06, .undefined_count = 0 },
        .{ .charmap = .cp737, .digest = 0x57f9945a, .undefined_count = 0 },
        .{ .charmap = .cp775, .digest = 0xc7bf39e8, .undefined_count = 0 },
        .{ .charmap = .cp850, .digest = 0x3f873e77, .undefined_count = 0 },
        .{ .charmap = .cp852, .digest = 0xf87ffa5d, .undefined_count = 0 },
        .{ .charmap = .cp855, .digest = 0xd1db1d7a, .undefined_count = 0 },
        .{ .charmap = .cp856, .digest = 0x7703c6bf, .undefined_count = 41 },
        .{ .charmap = .cp857, .digest = 0xf93008f8, .undefined_count = 3 },
        .{ .charmap = .cp858, .digest = 0xf94b638c, .undefined_count = 0 },
        .{ .charmap = .cp860, .digest = 0xaacc0b1c, .undefined_count = 0 },
        .{ .charmap = .cp861, .digest = 0xf814ea63, .undefined_count = 0 },
        .{ .charmap = .cp862, .digest = 0xbd21a3cb, .undefined_count = 0 },
        .{ .charmap = .cp863, .digest = 0xb729b631, .undefined_count = 0 },
        .{ .charmap = .cp864, .digest = 0x714d267f, .undefined_count = 6 },
        .{ .charmap = .cp865, .digest = 0x3d4802bf, .undefined_count = 0 },
        .{ .charmap = .cp866, .digest = 0x131f4673, .undefined_count = 0 },
        .{ .charmap = .cp869, .digest = 0x51f3b734, .undefined_count = 9 },
        .{ .charmap = .cp874, .digest = 0xa9067be3, .undefined_count = 31 },
        .{ .charmap = .hp_roman8, .digest = 0xa2f8c778, .undefined_count = 1 },
        .{ .charmap = .koi8_r, .digest = 0x23ff1017, .undefined_count = 0 },
        .{ .charmap = .koi8_t, .digest = 0x566a7b2b, .undefined_count = 19 },
        .{ .charmap = .koi8_u, .digest = 0xbff70307, .undefined_count = 0 },
        .{ .charmap = .kz1048, .digest = 0x37d57f7f, .undefined_count = 1 },
        .{ .charmap = .mac_arabic, .digest = 0x6a2a1a85, .undefined_count = 0 },
        .{ .charmap = .mac_croatian, .digest = 0x1f08f19d, .undefined_count = 0 },
        .{ .charmap = .mac_cyrillic, .digest = 0xcfb866f5, .undefined_count = 0 },
        .{ .charmap = .mac_farsi, .digest = 0x809f76a9, .undefined_count = 0 },
        .{ .charmap = .mac_greek, .digest = 0x3bc10d50, .undefined_count = 0 },
        .{ .charmap = .mac_iceland, .digest = 0x8d21b60b, .undefined_count = 0 },
        .{ .charmap = .mac_latin2, .digest = 0x5e4cba37, .undefined_count = 0 },
        .{ .charmap = .mac_roman, .digest = 0xbfb53c76, .undefined_count = 0 },
        .{ .charmap = .mac_romanian, .digest = 0x88f137ea, .undefined_count = 0 },
        .{ .charmap = .mac_turkish, .digest = 0x3afae125, .undefined_count = 0 },
        .{ .charmap = .palmos, .digest = 0x8936907b, .undefined_count = 0 },
        .{ .charmap = .ptcp154, .digest = 0x6a458b6a, .undefined_count = 0 },
        .{ .charmap = .tis_620, .digest = 0x169a019a, .undefined_count = 9 },
    };

    for (samples, std.enums.values(SingleByte)) |sample, charmap| {
        var hasher: std.hash.Crc32 = .init();
        var undefined_count: u32 = 0;

        for (0..256) |byte| {
            const scalar = charmap.scalar_of(@intCast(byte));
            const unit: u16 = @intCast(scalar orelse scalar_none);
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

test "cp864 percent and mac_arabic duplicate mappings match CPython" {
    try std.testing.expectEqual(@as(?u21, 0x066a), SingleByte.cp864.scalar_of('%'));
    try std.testing.expectEqual(@as(?u8, '%'), SingleByte.cp864.byte_of(0x066a));
    try std.testing.expectEqual(@as(?u8, null), SingleByte.cp864.byte_of('%'));
    try std.testing.expectEqual(@as(?u21, ' '), SingleByte.mac_arabic.scalar_of(0xa0));
    try std.testing.expectEqual(@as(?u8, 0xa0), SingleByte.mac_arabic.byte_of(' '));
    try std.testing.expectEqual(@as(?u8, 0xb2), SingleByte.cp1006.byte_of(0xfe8e));
}

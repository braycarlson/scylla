const std = @import("std");
const assert = std.debug.assert;
const unicode = @import("../../../text.zig").unicode;
const writer = @import("writer.zig");
const Buffer = @import("../../../stdx.zig").bounded.Buffer;
const Cell = writer.Cell;
const Sink = writer.Sink;

pub const Korean = enum(u8) {
    cp949,
    euc_kr,
    iso2022_kr,
    johab,

    pub fn decode(codec: Korean, buffer: *Buffer) writer.DecodeError!void {
        assert(buffer.count() <= buffer.capacity());

        try writer.decode_in_place(buffer, codec, decode_into);

        assert(buffer.count() <= buffer.capacity());
    }

    pub fn encode(codec: Korean, buffer: *Buffer) writer.EncodeError!void {
        assert(buffer.count() <= buffer.capacity());

        try writer.encode_in_place(buffer, codec, encode_into);

        assert(buffer.count() <= buffer.capacity());
    }

    pub fn undefined_at(codec: Korean, source: []const u8) ?u32 {
        assert(source.len <= std.math.maxInt(u32));

        var sink: Sink = .{ .buffer = &.{}, .measuring = true };
        const failed = decode_into(codec, source, &sink);

        if (failed) |offset| assert(offset < source.len);

        return failed;
    }
};

const cp949_bytes = @embedFile("cp949.bin");
const cp949_columns: u32 = 178;
const cp949_rows: usize = 126;
const johab_bytes = @embedFile("johab_nonhangul.bin");
const scalar_none: u16 = 0xffff;

const jung_table = [32]u8{
    255, 255, 255, 0,  1,  2,  3,   4,
    255, 255, 5,   6,  7,  8,  9,   10,
    255, 255, 11,  12, 13, 14, 15,  16,
    255, 255, 17,  18, 19, 20, 255, 255,
};

const jong_table = [32]u8{
    255, 0,  1,   2,  3,  4,  5,   6,
    7,   8,  9,   10, 11, 12, 13,  14,
    15,  16, 255, 17, 18, 19, 20,  21,
    22,  23, 24,  25, 26, 27, 255, 255,
};

const jung_reverse = [21]u8{
    3,  4,  5,  6,  7,  10, 11, 12, 13, 14, 15,
    18, 19, 20, 21, 22, 23, 26, 27, 28, 29,
};

const jong_reverse = [28]u8{
    1,  2,  3,  4,  5,  6,  7,  8,  9,  10, 11, 12, 13, 14,
    15, 16, 17, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29,
};

comptime {
    assert(cp949_bytes.len == cp949_rows * cp949_columns * 2);
    assert(johab_bytes.len % 4 == 0);
}

pub fn ksx1001_scalar(cell: Cell) ?u21 {
    if (cell.byte_row < 0x21) return null;
    if (cell.byte_row > 0x7e) return null;
    if (cell.byte_cell < 0x21) return null;
    if (cell.byte_cell > 0x7e) return null;

    const scalar = cp949_scalar(.{
        .byte_first = cell.byte_row + 0x80,
        .byte_second = cell.byte_cell + 0x80,
    }) orelse return null;

    assert(scalar <= 0xffff);
    assert(!writer.is_surrogate(scalar));

    return scalar;
}

pub fn cp949_scalar(pair: struct { byte_first: u8, byte_second: u8 }) ?u21 {
    if (pair.byte_first < 0x81) return null;
    if (pair.byte_first > 0xfe) return null;
    if (pair.byte_second < 0x41) return null;
    if (pair.byte_second > 0xfe) return null;

    const column = cp949_column(pair.byte_second) orelse return null;
    const row: u32 = pair.byte_first - 0x81;

    assert(row < cp949_rows);
    assert(column < cp949_columns);

    const scalar = writer.read_u16_le(cp949_bytes, (row * cp949_columns + column) * 2);

    if (scalar == scalar_none) return null;
    return scalar;
}

fn cp949_column(byte_second: u8) ?usize {
    const column: u32 = switch (byte_second) {
        0x41...0x5a => byte_second - 0x41,
        0x61...0x7a => 26 + (byte_second - 0x61),
        0x81...0xfe => 52 + (byte_second - 0x81),
        else => return null,
    };

    assert(column < cp949_columns);
    assert(cp949_column_byte(column) == byte_second);

    return column;
}

fn cp949_column_byte(column: u32) u8 {
    assert(column < cp949_columns);

    const byte: u8 = if (column < 26)
        @intCast(0x41 + column)
    else if (column < 52)
        @intCast(0x61 + (column - 26))
    else
        @intCast(0x81 + (column - 52));

    assert(byte >= 0x41);

    return byte;
}

fn euc_kr_scalar(pair: struct { byte_first: u8, byte_second: u8 }) ?u21 {
    if (pair.byte_first < 0xa1) return null;
    if (pair.byte_first > 0xfe) return null;
    if (pair.byte_second < 0xa1) return null;
    if (pair.byte_second > 0xfe) return null;

    if (pair.byte_first == 0xa4) {
        if (pair.byte_second == 0xd4) return null;
    }

    const scalar = cp949_scalar(.{
        .byte_first = pair.byte_first,
        .byte_second = pair.byte_second,
    }) orelse return null;

    assert(scalar <= 0xffff);
    assert(!writer.is_surrogate(scalar));

    return scalar;
}

fn johab_scalar(pair: struct { byte_first: u8, byte_second: u8 }) ?u21 {
    if (pair.byte_first < 0x84) return null;
    if (pair.byte_first > 0xf9) return null;
    if (pair.byte_second < 0x31) return null;
    if (pair.byte_second > 0xfe) return null;

    if (pair.byte_first <= 0xd3) {
        const valid_b2 = (pair.byte_second >= 0x41 and pair.byte_second <= 0x7e) or
            (pair.byte_second >= 0x81 and pair.byte_second <= 0xfe);

        if (valid_b2) {
            const code: u16 = (@as(u16, pair.byte_first) << 8) | pair.byte_second;
            const cho: u8 = @intCast((code >> 10) & 0x1f);
            const jung = jung_table[(code >> 5) & 0x1f];
            const jong = jong_table[code & 0x1f];
            const valid_jamo = cho >= 2 and cho <= 20 and jung != 255 and jong != 255;

            if (valid_jamo) {
                const syllable: u21 = 0xac00 +
                    ((@as(u21, cho - 2) * 21 + jung) * 28 + jong);

                assert(syllable <= 0xd7a3);

                return syllable;
            }
        }
    }

    const key: u16 = (@as(u16, pair.byte_first) << 8) | pair.byte_second;
    const found = writer.binary_search_u16_pair(johab_bytes, key) orelse return null;

    assert(found != scalar_none);

    return found;
}

fn decode_into(codec: Korean, source: []const u8, sink: *Sink) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    return switch (codec) {
        .cp949, .euc_kr, .johab => decode_dbcs(codec, source, sink),
        .iso2022_kr => decode_iso2022_kr(source, sink),
    };
}

fn decode_dbcs(codec: Korean, source: []const u8, sink: *Sink) ?u32 {
    assert(codec != .iso2022_kr);
    assert(source.len <= std.math.maxInt(u32));

    var index: u32 = 0;

    while (index < source.len) {
        const byte_first = source[index];

        if (byte_first < 0x80) {
            index += 1;
            sink.advance(1);
            sink.emit_byte(byte_first);

            continue;
        }

        if (index + 1 >= source.len) return index;

        const byte_second = source[index + 1];

        const scalar = switch (codec) {
            .cp949 => cp949_scalar(.{ .byte_first = byte_first, .byte_second = byte_second }),
            .euc_kr => euc_kr_scalar(.{ .byte_first = byte_first, .byte_second = byte_second }),
            .johab => johab_scalar(.{ .byte_first = byte_first, .byte_second = byte_second }),
            .iso2022_kr => unreachable,
        } orelse return index;

        if (!sink.emit_step(scalar, 2)) return index;

        index += 2;
    }

    assert(index == source.len);

    return null;
}

fn decode_iso2022_kr(source: []const u8, sink: *Sink) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    var index: u32 = 0;
    var g0_ksx = false;
    var g1_ksx = false;
    var shifted = false;

    while (index < source.len) {
        const byte_first = source[index];
        if (byte_first >= 0x80) return index;

        if (byte_first == 0x1b) {
            const consumed = iso2022_kr_escape(source[index..], .{
                .g0_ksx = &g0_ksx,
                .g1_ksx = &g1_ksx,
            }) orelse return index;

            index += consumed;
            sink.advance(consumed);

            continue;
        }

        const is_shift = byte_first == 0x0e or byte_first == 0x0f;

        if (is_shift) {
            shifted = byte_first == 0x0e;
            index += 1;
            sink.advance(1);

            continue;
        }

        if (byte_first < 0x20) {
            if (byte_first == '\n') shifted = false;

            index += 1;
            sink.advance(1);
            sink.emit_byte(byte_first);

            continue;
        }

        const active_ksx = if (shifted) g1_ksx else g0_ksx;

        if (active_ksx) {
            if (index + 1 >= source.len) return index;

            const scalar = ksx1001_scalar(.{
                .byte_cell = source[index + 1],
                .byte_row = byte_first,
            }) orelse return index;

            if (!sink.emit_step(scalar, 2)) return index;

            index += 2;

            continue;
        }

        index += 1;
        sink.advance(1);
        sink.emit_byte(byte_first);
    }

    assert(index == source.len);

    return null;
}

fn iso2022_kr_escape(slice: []const u8, options: struct { g0_ksx: *bool, g1_ksx: *bool }) ?u32 {
    assert(slice.len > 0);
    assert(slice[0] == 0x1b);

    if (std.mem.startsWith(u8, slice, "\x1b$)C")) {
        options.g1_ksx.* = true;

        return 4;
    }

    if (std.mem.startsWith(u8, slice, "\x1b$(C")) {
        options.g0_ksx.* = true;

        return 4;
    }

    if (std.mem.startsWith(u8, slice, "\x1b(B")) {
        options.g0_ksx.* = false;

        return 3;
    }

    return null;
}

fn encode_into(codec: Korean, text: []const u8, sink: *Sink) bool {
    assert(text.len <= std.math.maxInt(u32));

    var offset: u32 = 0;
    var shifted = false;
    var designated = false;

    while (offset < text.len) {
        const scalar = unicode.decode(text, offset) orelse return false;

        offset += scalar.width;
        sink.advance(scalar.width);

        if (scalar.value < 0x80) {
            if (codec == .iso2022_kr) {
                if (shifted) {
                    sink.emit_byte(0x0f);
                    shifted = false;
                }
            }

            sink.emit_byte(@intCast(scalar.value));

            continue;
        }

        const pair = encode_pair(codec, scalar.value) orelse return false;

        if (codec == .iso2022_kr) {
            if (!designated) {
                for ("\x1b$)C") |byte| sink.emit_byte(byte);
                designated = true;
            }

            if (!shifted) {
                sink.emit_byte(0x0e);
                shifted = true;
            }
        }

        sink.emit_byte(pair[0]);
        sink.emit_byte(pair[1]);
    }

    if (codec == .iso2022_kr) {
        if (shifted) sink.emit_byte(0x0f);
    }

    assert(offset == text.len);

    return true;
}

fn encode_pair(codec: Korean, scalar: u21) ?[2]u8 {
    assert(scalar >= 0x80);
    assert(scalar <= 0x10ffff);

    const wanted = std.math.cast(u16, scalar) orelse return null;

    return switch (codec) {
        .cp949 => cp949_find(wanted, false),
        .euc_kr => cp949_find(wanted, true),
        .iso2022_kr => {
            const pair = cp949_find_ksx(wanted) orelse return null;

            return .{ pair[0] - 0x80, pair[1] - 0x80 };
        },
        .johab => johab_encode(wanted),
    };
}

fn cp949_find(wanted: u16, euc_only: bool) ?[2]u8 {
    assert(wanted >= 0x80);

    const row_start: u32 = if (euc_only) 0xa1 - 0x81 else 0;
    const column_start: u32 = if (euc_only) 52 + (0xa1 - 0x81) else 0;

    assert(row_start < cp949_rows);

    for (row_start..cp949_rows) |row| {
        for (column_start..cp949_columns) |column| {
            const excluded = euc_only and row == 0xa4 - 0x81 and column == 52 + (0xd4 - 0x81);
            if (excluded) continue;

            if (writer.read_u16_le(cp949_bytes, (row * cp949_columns + column) * 2) == wanted) {
                return .{ @intCast(0x81 + row), cp949_column_byte(@intCast(column)) };
            }
        }
    }

    return null;
}

fn cp949_find_ksx(wanted: u16) ?[2]u8 {
    assert(wanted >= 0x80);

    const row_start: u32 = 0xa1 - 0x81;
    const column_start: u32 = 52 + (0xa1 - 0x81);

    assert(column_start < cp949_columns);

    for (row_start..cp949_rows) |row| {
        for (column_start..cp949_columns) |column| {
            if (writer.read_u16_le(cp949_bytes, (row * cp949_columns + column) * 2) == wanted) {
                return .{ @intCast(0x81 + row), cp949_column_byte(@intCast(column)) };
            }
        }
    }

    return null;
}

fn johab_encode(wanted: u16) ?[2]u8 {
    assert(wanted >= 0x80);

    const is_hangul = wanted >= 0xac00 and wanted <= 0xd7a3;

    if (is_hangul) {
        const offset = wanted - 0xac00;
        const cho: u16 = @intCast(@divFloor(offset, 21 * 28) + 2);
        const jung: u16 = jung_reverse[@divFloor(offset, 28) % 21];
        const jong: u16 = jong_reverse[offset % 28];
        const code: u16 = (cho << 10) | (jung << 5) | jong;
        const pair = [2]u8{ @intCast(code >> 8), @intCast(code & 0xff) };

        assert(johab_scalar(.{ .byte_first = pair[0], .byte_second = pair[1] }) == wanted);

        return pair;
    }

    const count = johab_bytes.len / 4;

    assert(count > 0);

    for (0..count) |index| {
        if (writer.read_u16_le(johab_bytes, index * 4 + 2) == wanted) {
            const key = writer.read_u16_le(johab_bytes, index * 4);

            return .{ @intCast(key >> 8), @intCast(key & 0xff) };
        }
    }

    return null;
}

test "korean codecs decode cp949, euc_kr, johab, and iso2022_kr" {
    var storage: [128]u8 = undefined;
    var buffer: Buffer = .init_storage(&storage);

    try buffer.push("a = \"\xaa\xa7\"\n");
    try Korean.cp949.decode(&buffer);
    try std.testing.expectEqualStrings("a = \"\u{3047}\"\n", buffer.const_slice());

    buffer.clear();
    try buffer.push("\xb0\xa1");
    try Korean.euc_kr.decode(&buffer);
    try std.testing.expectEqualStrings("\u{ac00}", buffer.const_slice());

    try std.testing.expectEqual(@as(?u32, 0), Korean.euc_kr.undefined_at("\xa4\xd4"));
    try std.testing.expectEqual(@as(?u32, null), Korean.cp949.undefined_at("\xa4\xd4"));

    buffer.clear();
    try buffer.push("\x88\x61");
    try Korean.johab.decode(&buffer);
    try std.testing.expectEqualStrings("\u{ac00}", buffer.const_slice());

    buffer.clear();
    try buffer.push("\x1b$)C\x0e!!\x0fa");
    try Korean.iso2022_kr.decode(&buffer);
    try std.testing.expectEqualStrings("\u{3000}a", buffer.const_slice());
}

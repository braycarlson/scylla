const std = @import("std");
const assert = std.debug.assert;
const unicode = @import("../../../text.zig").unicode;
const writer = @import("writer.zig");
const Buffer = @import("../../../stdx.zig").bounded.Buffer;
const Cell = writer.Cell;
const Output = writer.Output;
const Sink = writer.Sink;

pub const Chinese = enum(u8) {
    big5,
    big5hkscs,
    cp950,
    gb18030,
    gb2312,
    gbk,
    hz,

    pub fn decode(codec: Chinese, buffer: *Buffer) writer.DecodeError!void {
        assert(buffer.count() <= buffer.capacity());

        try writer.decode_in_place(buffer, codec, decode_into);

        assert(buffer.count() <= buffer.capacity());
    }

    pub fn encode(codec: Chinese, buffer: *Buffer) writer.EncodeError!void {
        assert(buffer.count() <= buffer.capacity());

        try writer.encode_in_place(buffer, codec, encode_into);

        assert(buffer.count() <= buffer.capacity());
    }

    pub fn undefined_at(codec: Chinese, source: []const u8) ?u32 {
        assert(source.len <= std.math.maxInt(u32));

        var sink: Sink = .{ .buffer = &.{}, .measuring = true };
        const failed = decode_into(codec, source, &sink);

        if (failed) |offset| assert(offset < source.len);

        return failed;
    }
};

const big5_bytes = @embedFile("big5.bin");
const big5_columns: u32 = 157;
const big5_rows: usize = 89;
const cp950_diff_bytes = @embedFile("cp950_diff.bin");
const gb18030_4b_bytes = @embedFile("gb18030_4b.bin");
const gb18030_bytes = @embedFile("gb18030.bin");
const gb18030_columns: u32 = 190;
const gb18030_rows: usize = 126;
const gb18030_smp_base: u32 = 189_000;
const gbk_mask_bytes = @embedFile("gbk_mask.bin");
const hkscs_diff_bytes = @embedFile("hkscs_diff.bin");
const scalar_none: u16 = 0xffff;

const gb2312_excluded = [_]u16{
    0xa2a1, 0xa2a2, 0xa2a3, 0xa2a4, 0xa2a5, 0xa2a6, 0xa2a7, 0xa2a8,
    0xa2a9, 0xa2aa, 0xa6e0, 0xa6e1, 0xa6e2, 0xa6e3, 0xa6e4, 0xa6e5,
    0xa6e6, 0xa6e7, 0xa6e8, 0xa6e9, 0xa6ea, 0xa6eb, 0xa6ee, 0xa6ef,
    0xa6f0, 0xa6f1, 0xa6f2, 0xa6f4, 0xa6f5, 0xa8bb, 0xa8bd, 0xa8be,
    0xa8c0,
};

const hkscs_pairs = [_][2]u21{
    .{ 0x00ca, 0x0304 },
    .{ 0x00ca, 0x030c },
    .{ 0x00ea, 0x0304 },
    .{ 0x00ea, 0x030c },
};

comptime {
    assert(gb18030_bytes.len == gb18030_rows * gb18030_columns * 2);
    assert(gbk_mask_bytes.len == (gb18030_rows * gb18030_columns + 7) / 8);
    assert(gb18030_4b_bytes.len % 8 == 0);
    assert(big5_bytes.len == big5_rows * big5_columns * 2);
    assert(cp950_diff_bytes.len % 4 == 0);
    assert(hkscs_diff_bytes.len % 8 == 0);
}

pub fn gb2312_scalar(cell: Cell) ?u21 {
    if (cell.byte_row < 0x21) return null;
    if (cell.byte_row > 0x77) return null;
    if (cell.byte_cell < 0x21) return null;
    if (cell.byte_cell > 0x7e) return null;

    const scalar = gb2312_byte_scalar(.{
        .byte_first = cell.byte_row + 0x80,
        .byte_second = cell.byte_cell + 0x80,
    }) orelse return null;

    assert(scalar <= 0xffff);
    assert(!writer.is_surrogate(scalar));

    return scalar;
}

fn gb2312_byte_scalar(pair: struct { byte_first: u8, byte_second: u8 }) ?u21 {
    if (pair.byte_first < 0xa1) return null;
    if (pair.byte_first > 0xf7) return null;
    if (pair.byte_second < 0xa1) return null;
    if (pair.byte_second > 0xfe) return null;

    if (pair.byte_first == 0xa1) {
        if (pair.byte_second == 0xa4) return 0x30fb;
        if (pair.byte_second == 0xaa) return 0x2015;
    }

    const key: u16 = (@as(u16, pair.byte_first) << 8) | pair.byte_second;

    for (gb2312_excluded) |excluded| {
        if (excluded == key) return null;
    }

    const scalar = gbk_scalar(.{
        .byte_first = pair.byte_first,
        .byte_second = pair.byte_second,
    }) orelse return null;

    assert(scalar <= 0xffff);
    assert(scalar != scalar_none);

    return scalar;
}

fn gb18030_index(pair: struct { byte_first: u8, byte_second: u8 }) ?usize {
    if (pair.byte_first < 0x81) return null;
    if (pair.byte_first > 0xfe) return null;
    if (pair.byte_second < 0x40) return null;
    if (pair.byte_second == 0x7f) return null;
    if (pair.byte_second > 0xfe) return null;

    const row: u32 = pair.byte_first - 0x81;

    const column: u32 = if (pair.byte_second < 0x7f)
        pair.byte_second - 0x40
    else
        (pair.byte_second - 0x80) + 63;

    assert(row < gb18030_rows);
    assert(column < gb18030_columns);

    return row * gb18030_columns + column;
}

fn gbk_scalar(pair: struct { byte_first: u8, byte_second: u8 }) ?u21 {
    if (pair.byte_first < 0x81) return null;
    if (pair.byte_first > 0xfe) return null;
    if (pair.byte_second < 0x40) return null;
    if (pair.byte_second > 0xfe) return null;

    const index = gb18030_index(.{
        .byte_first = pair.byte_first,
        .byte_second = pair.byte_second,
    }) orelse return null;

    assert(index < gb18030_rows * gb18030_columns);

    const bit = (gbk_mask_bytes[index >> 3] >> @intCast(index & 7)) & 1;

    if (bit == 0) return null;

    const scalar = writer.read_u16_le(gb18030_bytes, index * 2);

    assert(scalar != scalar_none);

    return scalar;
}

fn gb18030_2b_scalar(pair: struct { byte_first: u8, byte_second: u8 }) ?u21 {
    if (pair.byte_first < 0x81) return null;
    if (pair.byte_first > 0xfe) return null;
    if (pair.byte_second < 0x40) return null;
    if (pair.byte_second > 0xfe) return null;

    const index = gb18030_index(.{
        .byte_first = pair.byte_first,
        .byte_second = pair.byte_second,
    }) orelse return null;

    assert(index < gb18030_rows * gb18030_columns);

    const scalar = writer.read_u16_le(gb18030_bytes, index * 2);

    if (scalar == scalar_none) return null;

    assert(!writer.is_surrogate(scalar));

    return scalar;
}

fn gb18030_4b_scalar(
    options: struct { byte_first: u8, byte_fourth: u8, byte_second: u8, byte_third: u8 },
) ?u21 {
    if (options.byte_first < 0x81) return null;
    if (options.byte_first > 0xfe) return null;
    if (options.byte_second < 0x30) return null;
    if (options.byte_second > 0x39) return null;
    if (options.byte_third < 0x81) return null;
    if (options.byte_third > 0xfe) return null;
    if (options.byte_fourth < 0x30) return null;
    if (options.byte_fourth > 0x39) return null;

    const lin: u32 = (((@as(
        u32,
        options.byte_first - 0x81,
    ) * 10 + (options.byte_second - 0x30)) * 126 +
        (options.byte_third - 0x81)) * 10) + (options.byte_fourth - 0x30);

    if (lin >= gb18030_smp_base) {
        const scalar = 0x10000 + (lin - gb18030_smp_base);

        if (scalar > 0x10ffff) return null;

        assert(scalar >= 0x10000);

        return @intCast(scalar);
    }

    const run_count = gb18030_4b_bytes.len / 8;
    var low: u32 = 0;
    var high: u32 = run_count;

    for (0..16) |_| {
        if (low >= high) return null;

        const mid = low + (high - low) / 2;

        assert(mid < run_count);

        const base = mid * 8;
        const start = writer.read_u32_le(gb18030_4b_bytes, base);
        const count = writer.read_u16_le(gb18030_4b_bytes, base + 6);

        if (lin < start) {
            high = mid;
        } else if (lin < start + count) {
            const cp_start = writer.read_u16_le(gb18030_4b_bytes, base + 4);
            const scalar: u21 = @intCast(cp_start + (lin - start));

            assert(scalar <= 0xffff);
            assert(!writer.is_surrogate(scalar));

            return scalar;
        } else {
            low = mid + 1;
        }
    }

    unreachable;
}

fn big5_base_scalar(pair: struct { byte_first: u8, byte_second: u8 }) ?u21 {
    if (pair.byte_first < 0xa1) return null;
    if (pair.byte_first > 0xf9) return null;
    if (pair.byte_second < 0x40) return null;
    if (pair.byte_second > 0xfe) return null;

    const column: u32 = switch (pair.byte_second) {
        0x40...0x7e => pair.byte_second - 0x40,
        0xa1...0xfe => 63 + (pair.byte_second - 0xa1),
        else => return null,
    };

    const row: u32 = pair.byte_first - 0xa1;

    assert(row < big5_rows);
    assert(column < big5_columns);

    const scalar = writer.read_u16_le(big5_bytes, (row * big5_columns + column) * 2);

    if (scalar == scalar_none) return null;
    return scalar;
}

fn cp950_scalar(pair: struct { byte_first: u8, byte_second: u8 }) ?u21 {
    if (pair.byte_first < 0x80) return null;
    if (pair.byte_second < 0x40) return null;
    if (pair.byte_second > 0xfe) return null;

    const key: u16 = (@as(u16, pair.byte_first) << 8) | pair.byte_second;

    if (writer.binary_search_u16_pair(cp950_diff_bytes, key)) |override| {
        if (override == scalar_none) return null;

        assert(!writer.is_surrogate(override));

        return override;
    }

    const scalar = big5_base_scalar(.{
        .byte_first = pair.byte_first,
        .byte_second = pair.byte_second,
    }) orelse return null;

    assert(!writer.is_surrogate(scalar));

    return scalar;
}

fn hkscs_output(pair: struct { byte_first: u8, byte_second: u8 }) Output {
    assert(pair.byte_first >= 0x80);

    if (pair.byte_second < 0x40) return .none;
    if (pair.byte_second > 0xfe) return .none;

    const key: u16 = (@as(u16, pair.byte_first) << 8) | pair.byte_second;
    const count = hkscs_diff_bytes.len / 8;
    var low: u32 = 0;
    var high: u32 = count;

    for (0..16) |_| {
        if (low >= high) break;

        const mid = low + (high - low) / 2;

        assert(mid < count);

        const base = mid * 8;
        const found = writer.read_u16_le(hkscs_diff_bytes, base);

        if (found == key) {
            const flags = writer.read_u16_le(hkscs_diff_bytes, base + 2);
            const scalar_first = writer.read_u32_le(hkscs_diff_bytes, base + 4);

            if (flags > 0) return .{ .two = hkscs_pairs[flags - 1] };
            if (scalar_first == std.math.maxInt(u32)) return .none;
            return .{ .one = @intCast(scalar_first) };
        }

        if (found < key) {
            low = mid + 1;
        } else {
            high = mid;
        }
    }

    const base_scalar = big5_base_scalar(.{
        .byte_first = pair.byte_first,
        .byte_second = pair.byte_second,
    }) orelse return .none;

    return .{ .one = base_scalar };
}

fn decode_into(codec: Chinese, source: []const u8, sink: *Sink) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    return switch (codec) {
        .gb18030 => decode_gb18030(source, sink),
        .hz => decode_hz(source, sink),
        .big5, .big5hkscs, .cp950, .gb2312, .gbk => decode_dbcs(codec, source, sink),
    };
}

fn decode_dbcs(codec: Chinese, source: []const u8, sink: *Sink) ?u32 {
    assert(codec != .gb18030);
    assert(codec != .hz);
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

        const output: Output = switch (codec) {
            .big5 => if (big5_base_scalar(.{
                .byte_first = byte_first,
                .byte_second = byte_second,
            })) |scalar| .{ .one = scalar } else .none,
            .big5hkscs => hkscs_output(.{ .byte_first = byte_first, .byte_second = byte_second }),
            .cp950 => if (cp950_scalar(.{
                .byte_first = byte_first,
                .byte_second = byte_second,
            })) |scalar| .{ .one = scalar } else .none,
            .gb2312 => if (gb2312_byte_scalar(.{
                .byte_first = byte_first,
                .byte_second = byte_second,
            })) |scalar| .{ .one = scalar } else .none,
            .gbk => if (gbk_scalar(.{
                .byte_first = byte_first,
                .byte_second = byte_second,
            })) |scalar| .{ .one = scalar } else .none,
            .gb18030, .hz => unreachable,
        };

        if (!sink.emit_output_step(output, 2)) return index;

        index += 2;
    }

    assert(index == source.len);

    return null;
}

fn decode_gb18030(source: []const u8, sink: *Sink) ?u32 {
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
        const is_four_byte = byte_second >= 0x30 and byte_second <= 0x39;

        if (is_four_byte) {
            if (index + 3 >= source.len) return index;

            const scalar = gb18030_4b_scalar(.{
                .byte_first = byte_first,
                .byte_fourth = source[index + 3],
                .byte_second = byte_second,
                .byte_third = source[index + 2],
            }) orelse return index;

            if (!sink.emit_step(scalar, 4)) return index;

            index += 4;

            continue;
        }

        const scalar = gb18030_2b_scalar(.{
            .byte_first = byte_first,
            .byte_second = byte_second,
        }) orelse return index;

        if (!sink.emit_step(scalar, 2)) return index;

        index += 2;
    }

    assert(index == source.len);

    return null;
}

fn decode_hz(source: []const u8, sink: *Sink) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    var index: u32 = 0;
    var shifted = false;

    while (index < source.len) {
        const byte_first = source[index];

        if (byte_first >= 0x80) return index;

        if (!shifted) {
            if (byte_first != '~') {
                index += 1;
                sink.advance(1);
                sink.emit_byte(byte_first);

                continue;
            }

            if (index + 1 >= source.len) return index;

            const byte_second = source[index + 1];

            if (byte_second == '~') {
                index += 2;
                sink.advance(2);
                sink.emit_byte('~');
            } else if (byte_second == '\n') {
                index += 2;
                sink.advance(2);
            } else if (byte_second == '{') {
                index += 2;
                sink.advance(2);
                shifted = true;
            } else {
                return index;
            }

            continue;
        }

        if (byte_first == '~') {
            if (index + 1 >= source.len) return index;
            if (source[index + 1] != '}') return index;

            index += 2;
            sink.advance(2);
            shifted = false;

            continue;
        }

        if (index + 1 >= source.len) return index;

        const scalar = gb2312_scalar(.{
            .byte_cell = source[index + 1],
            .byte_row = byte_first,
        }) orelse return index;

        if (!sink.emit_step(scalar, 2)) return index;

        index += 2;
    }

    assert(index == source.len);

    return null;
}

fn encode_into(codec: Chinese, text: []const u8, sink: *Sink) bool {
    assert(text.len <= std.math.maxInt(u32));

    var offset: u32 = 0;
    var shifted = false;

    while (offset < text.len) {
        const scalar = unicode.decode(text, offset) orelse return false;

        offset += scalar.width;
        sink.advance(scalar.width);

        if (scalar.value < 0x80) {
            if (codec == .hz) {
                if (shifted) {
                    sink.emit_byte('~');
                    sink.emit_byte('}');
                    shifted = false;
                }

                if (scalar.value == '~') sink.emit_byte('~');
            }

            sink.emit_byte(@intCast(scalar.value));

            continue;
        }

        if (!encode_non_ascii(codec, scalar.value, &shifted, sink)) return false;
    }

    if (codec == .hz) {
        if (shifted) {
            sink.emit_byte('~');
            sink.emit_byte('}');
        }
    }

    assert(offset == text.len);

    return true;
}

fn encode_non_ascii(codec: Chinese, scalar: u21, shifted: *bool, sink: *Sink) bool {
    assert(scalar >= 0x80);

    switch (codec) {
        .gb18030 => return gb18030_encode_scalar(scalar, sink),
        .gb2312 => return emit_pair_optional(gb2312_find(scalar), sink),
        .gbk => return emit_pair_optional(gb18030_find(scalar, true), sink),
        .hz => {
            const pair = gb2312_find(scalar) orelse return false;

            if (!shifted.*) {
                sink.emit_byte('~');
                sink.emit_byte('{');
                shifted.* = true;
            }

            sink.emit_byte(pair[0] - 0x80);
            sink.emit_byte(pair[1] - 0x80);

            return true;
        },
        .big5 => return emit_pair_optional(big5_find(scalar), sink),
        .cp950 => return emit_pair_optional(cp950_find(scalar), sink),
        .big5hkscs => return emit_pair_optional(hkscs_find(scalar), sink),
    }
}

fn emit_pair_optional(pair: ?[2]u8, sink: *Sink) bool {
    const held = pair orelse return false;

    assert(held[0] >= 0x80);
    assert(held[1] >= 0x40);

    sink.emit_byte(held[0]);
    sink.emit_byte(held[1]);

    return true;
}

fn gb2312_find(scalar: u21) ?[2]u8 {
    assert(scalar >= 0x80);
    assert(scalar <= 0x10ffff);

    if (scalar == 0x30fb) return .{ 0xa1, 0xa4 };
    if (scalar == 0x2015) return .{ 0xa1, 0xaa };

    for (0xa1..0xf8) |b1_usize| {
        for (0xa1..0xff) |b2_usize| {
            const byte_first: u8 = @intCast(b1_usize);
            const byte_second: u8 = @intCast(b2_usize);

            if (gb2312_byte_scalar(.{
                .byte_first = byte_first,
                .byte_second = byte_second,
            }) == scalar) {
                return .{ byte_first, byte_second };
            }
        }
    }

    return null;
}

fn gb18030_find(scalar: u21, gbk_only: bool) ?[2]u8 {
    assert(scalar >= 0x80);
    assert(scalar <= 0x10ffff);

    const wanted = std.math.cast(u16, scalar) orelse return null;

    for (0..gb18030_rows) |row| {
        for (0..gb18030_columns) |column| {
            const index = row * gb18030_columns + column;

            if (gbk_only) {
                if (((gbk_mask_bytes[index >> 3] >> @intCast(index & 7)) & 1) == 0) continue;
            }

            if (writer.read_u16_le(gb18030_bytes, index * 2) == wanted) {
                const byte_second: u8 = if (column < 63)
                    @intCast(0x40 + column)
                else
                    @intCast(0x80 + (column - 63));

                return .{ @intCast(0x81 + row), byte_second };
            }
        }
    }

    return null;
}

fn gb18030_encode_scalar(scalar: u21, sink: *Sink) bool {
    assert(scalar >= 0x80);
    assert(scalar <= 0x10ffff);

    if (gb18030_find(scalar, false)) |pair| {
        sink.emit_byte(pair[0]);
        sink.emit_byte(pair[1]);

        return true;
    }

    const lin: u32 = if (scalar >= 0x10000)
        gb18030_smp_base + (scalar - 0x10000)
    else
        gb18030_4b_linear(@intCast(scalar)) orelse return false;

    const byte_fourth: u8 = @intCast((lin % 10) + 0x30);
    const triples = @divFloor(lin, 10);
    const byte_third: u8 = @intCast((triples % 126) + 0x81);
    const pairs = @divFloor(triples, 126);
    const byte_second: u8 = @intCast((pairs % 10) + 0x30);
    const byte_first: u8 = @intCast(@divFloor(pairs, 10) + 0x81);

    assert(gb18030_4b_scalar(.{
        .byte_first = byte_first,
        .byte_fourth = byte_fourth,
        .byte_second = byte_second,
        .byte_third = byte_third,
    }) == scalar);

    sink.emit_byte(byte_first);
    sink.emit_byte(byte_second);
    sink.emit_byte(byte_third);
    sink.emit_byte(byte_fourth);

    return true;
}

fn gb18030_4b_linear(scalar: u16) ?u32 {
    assert(scalar >= 0x80);

    const run_count = gb18030_4b_bytes.len / 8;

    assert(run_count > 0);

    for (0..run_count) |index| {
        const base = index * 8;
        const cp_start = writer.read_u16_le(gb18030_4b_bytes, base + 4);
        const count = writer.read_u16_le(gb18030_4b_bytes, base + 6);
        const in_run = scalar >= cp_start and scalar < cp_start + count;

        if (in_run) {
            const start = writer.read_u32_le(gb18030_4b_bytes, base);
            const linear = start + (scalar - cp_start);

            assert(linear < gb18030_smp_base);

            return linear;
        }
    }

    return null;
}

fn big5_find(scalar: u21) ?[2]u8 {
    assert(scalar >= 0x80);
    assert(scalar <= 0x10ffff);

    const wanted = std.math.cast(u16, scalar) orelse return null;

    for (0..big5_rows) |row| {
        for (0..big5_columns) |column| {
            if (writer.read_u16_le(big5_bytes, (row * big5_columns + column) * 2) == wanted) {
                const byte_second: u8 = if (column < 63)
                    @intCast(0x40 + column)
                else
                    @intCast(0xa1 + (column - 63));

                return .{ @intCast(0xa1 + row), byte_second };
            }
        }
    }

    return null;
}

fn cp950_find(scalar: u21) ?[2]u8 {
    assert(scalar >= 0x80);
    assert(scalar <= 0x10ffff);

    const wanted = std.math.cast(u16, scalar) orelse return null;
    const count = cp950_diff_bytes.len / 4;

    for (0..count) |index| {
        if (writer.read_u16_le(cp950_diff_bytes, index * 4 + 2) == wanted) {
            const key = writer.read_u16_le(cp950_diff_bytes, index * 4);

            return .{ @intCast(key >> 8), @intCast(key & 0xff) };
        }
    }

    const base = big5_find(scalar) orelse return null;
    if (cp950_scalar(.{ .byte_first = base[0], .byte_second = base[1] }) == scalar) return base;
    return null;
}

fn hkscs_find(scalar: u21) ?[2]u8 {
    assert(scalar >= 0x80);
    assert(scalar <= 0x10ffff);

    const count = hkscs_diff_bytes.len / 8;

    for (0..count) |index| {
        const base = index * 8;
        const flags = writer.read_u16_le(hkscs_diff_bytes, base + 2);

        if (flags == 0) {
            const scalar_first = writer.read_u32_le(hkscs_diff_bytes, base + 4);

            if (scalar_first == scalar) {
                const key = writer.read_u16_le(hkscs_diff_bytes, base);

                return .{ @intCast(key >> 8), @intCast(key & 0xff) };
            }
        }
    }

    const base = big5_find(scalar) orelse return null;
    const out = hkscs_output(.{ .byte_first = base[0], .byte_second = base[1] });

    return switch (out) {
        .one => |found| if (found == scalar) base else null,
        .none, .two => null,
    };
}

test "chinese codecs decode gb2312, gbk, gb18030, hz, big5, cp950, and big5hkscs" {
    var storage: [128]u8 = undefined;
    var buffer: Buffer = .init_storage(&storage);

    try buffer.push("\xb0\xa1");
    try Chinese.gb2312.decode(&buffer);
    try std.testing.expectEqualStrings("\u{554a}", buffer.const_slice());

    buffer.clear();
    try buffer.push("\x81\x40");
    try Chinese.gbk.decode(&buffer);
    try std.testing.expectEqualStrings("\u{4e02}", buffer.const_slice());

    buffer.clear();
    try buffer.push("\x90\x30\x81\x30\x81\x30\x81\x30");
    try Chinese.gb18030.decode(&buffer);
    try std.testing.expectEqualStrings("\u{10000}\u{0080}", buffer.const_slice());

    buffer.clear();
    try buffer.push("a~{!!~}~~b~\nc");
    try Chinese.hz.decode(&buffer);
    try std.testing.expectEqualStrings("a\u{3000}~bc", buffer.const_slice());

    buffer.clear();
    try buffer.push("\xa4\x40");
    try Chinese.big5.decode(&buffer);
    try std.testing.expectEqualStrings("\u{4e00}", buffer.const_slice());

    buffer.clear();
    try buffer.push("\xa3\xe1");
    try Chinese.cp950.decode(&buffer);
    try std.testing.expectEqualStrings("\u{20ac}", buffer.const_slice());

    buffer.clear();
    try buffer.push("\x88\x62");
    try Chinese.big5hkscs.decode(&buffer);
    try std.testing.expectEqualStrings("\u{00ca}\u{0304}", buffer.const_slice());
}

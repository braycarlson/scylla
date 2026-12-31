const std = @import("std");
const assert = std.debug.assert;
const chinese = @import("chinese.zig");
const korean = @import("korean.zig");
const unicode = @import("../../../text.zig").unicode;
const writer = @import("writer.zig");
const Buffer = @import("../../../stdx.zig").bounded.Buffer;
const Charmap = @import("../../../text.zig").charmap.Charmap;
const Cell = writer.Cell;
const Output = writer.Output;
const Sink = writer.Sink;

pub const Japanese = enum(u8) {
    cp932,
    euc_jis_2004,
    euc_jisx0213,
    euc_jp,
    iso2022_jp,
    iso2022_jp_1,
    iso2022_jp_2,
    iso2022_jp_2004,
    iso2022_jp_3,
    iso2022_jp_extension,
    shift_jis,
    shift_jis_2004,
    shift_jisx0213,

    pub fn decode(codec: Japanese, buffer: *Buffer) writer.DecodeError!void {
        assert(buffer.count() <= buffer.capacity());

        try writer.decode_in_place(buffer, codec, decode_into);

        assert(buffer.count() <= buffer.capacity());
    }

    pub fn encode(codec: Japanese, buffer: *Buffer) writer.EncodeError!void {
        assert(buffer.count() <= buffer.capacity());

        try writer.encode_in_place(buffer, codec, encode_into);

        assert(buffer.count() <= buffer.capacity());
    }

    pub fn undefined_at(codec: Japanese, source: []const u8) ?u32 {
        assert(source.len <= std.math.maxInt(u32));

        var sink: Sink = .{ .buffer = &.{}, .measuring = true };
        const failed = decode_into(codec, source, &sink);

        if (failed) |offset| assert(offset < source.len);

        return failed;
    }
};

const Charset = enum(u8) {
    ascii,
    gb2312,
    jis0201_kana,
    jis0201_roman,
    jis0208,
    jis0212,
    jis0213_p1_2000,
    jis0213_p1_2004,
    jis0213_p2,
    ksx1001,
};

const G2Charset = enum(u8) {
    latin_1,
    greek,
    none,
};

const IsoState = struct {
    set_g0: Charset = .ascii,
    set_g2: G2Charset = .none,
    ss2: bool = false,
};

const JisDiff = struct {
    cell: u8,
    row: u8,
    scalar: u21,
};

const PlaneJis = struct {
    cell: u8,
    plane: u8,
    row: u8,
};

const cp932_diff_bytes = @embedFile("cp932_diff.bin");
const jis0208_bytes = @embedFile("jis0208.bin");
const jis0212_bytes = @embedFile("jis0212.bin");
const jis0213_extension_bytes = @embedFile("jis0213_ext.bin");
const jis0213_p1_bytes = @embedFile("jis0213_p1.bin");
const jis0213_p2_bytes = @embedFile("jis0213_p2.bin");
const jis_dim: usize = 94;
const scalar_extension: u16 = 0xfffe;
const scalar_none: u16 = 0xffff;

const jis2004_p1_diffs = [_]JisDiff{
    .{ .cell = 0x21, .row = 0x2e, .scalar = 0x4ff1 },
    .{ .cell = 0x7e, .row = 0x2f, .scalar = 0x525d },
    .{ .cell = 0x54, .row = 0x4f, .scalar = 0x20b9f },
    .{ .cell = 0x7e, .row = 0x4f, .scalar = 0x541e },
    .{ .cell = 0x27, .row = 0x74, .scalar = 0x5653 },
    .{ .cell = 0x7a, .row = 0x7e, .scalar = 0x59f8 },
    .{ .cell = 0x7b, .row = 0x7e, .scalar = 0x5c5b },
    .{ .cell = 0x7c, .row = 0x7e, .scalar = 0x5e77 },
    .{ .cell = 0x7d, .row = 0x7e, .scalar = 0x7626 },
    .{ .cell = 0x7e, .row = 0x7e, .scalar = 0x7e6b },
};

const sjis213_p2_rows = [13][2]u8{
    .{ 1, 8 },
    .{ 3, 4 },
    .{ 5, 12 },
    .{ 13, 14 },
    .{ 15, 78 },
    .{ 79, 80 },
    .{ 81, 82 },
    .{ 83, 84 },
    .{ 85, 86 },
    .{ 87, 88 },
    .{ 89, 90 },
    .{ 91, 92 },
    .{ 93, 94 },
};

comptime {
    assert(jis0208_bytes.len == jis_dim * jis_dim * 2);
    assert(jis0212_bytes.len == jis_dim * jis_dim * 2);
    assert(jis0213_p1_bytes.len == jis_dim * jis_dim * 2);
    assert(jis0213_p2_bytes.len % 4 == 0);
    assert(jis0213_extension_bytes.len % 12 == 0);
    assert(cp932_diff_bytes.len % 4 == 0);
}

fn jis_grid_scalar(table: []const u8, cell: Cell) ?u21 {
    assert(table.len == jis_dim * jis_dim * 2);

    if (cell.byte_row < 0x21) return null;
    if (cell.byte_row > 0x7e) return null;
    if (cell.byte_cell < 0x21) return null;
    if (cell.byte_cell > 0x7e) return null;

    const index = (@as(usize, cell.byte_row - 0x21) * jis_dim + (cell.byte_cell - 0x21)) * 2;

    assert(index + 2 <= table.len);

    const scalar = writer.read_u16_le(table, index);

    if (scalar == scalar_none) return null;
    return scalar;
}

fn jis0213_extension_output(options: struct { byte_cell: u8, byte_row: u8, plane: u8 }) ?Output {
    assert(options.plane == 1 or options.plane == 2);
    assert(options.byte_row >= 0x21);
    assert(options.byte_row <= 0x7e);

    const key: u32 = (@as(
        u32,
        options.plane,
    ) << 16) | (@as(u32, options.byte_row) << 8) | options.byte_cell;

    const count = @divFloor(jis0213_extension_bytes.len, 12);
    var low: u32 = 0;
    var high: u32 = count;

    for (0..16) |_| {
        if (low >= high) return null;

        const mid = low + (high - low) / 2;
        const base = mid * 12;
        const found = writer.read_u32_le(jis0213_extension_bytes, base);

        if (found == key) {
            const scalar_first = writer.read_u32_le(jis0213_extension_bytes, base + 4);
            const scalar_second = writer.read_u32_le(jis0213_extension_bytes, base + 8);

            if (scalar_second != 0) {
                return .{ .two = .{ @intCast(scalar_first), @intCast(scalar_second) } };
            }

            return .{ .one = @intCast(scalar_first) };
        }

        if (found < key) {
            low = mid + 1;
        } else {
            high = mid;
        }
    }

    unreachable;
}

fn jis0213_p1_output(cell: Cell, is_2004: bool) ?Output {
    if (cell.byte_row < 0x21) return null;
    if (cell.byte_row > 0x7e) return null;
    if (cell.byte_cell < 0x21) return null;
    if (cell.byte_cell > 0x7e) return null;

    if (is_2004) {
        for (jis2004_p1_diffs) |diff| {
            if (diff.row != cell.byte_row) continue;
            if (diff.cell == cell.byte_cell) return .{ .one = diff.scalar };
        }
    }

    const index = (@as(usize, cell.byte_row - 0x21) * jis_dim + (cell.byte_cell - 0x21)) * 2;

    assert(index + 2 <= jis0213_p1_bytes.len);

    const value = writer.read_u16_le(jis0213_p1_bytes, index);

    if (value == scalar_none) return null;

    if (value == scalar_extension) return jis0213_extension_output(.{
        .byte_cell = cell.byte_cell,
        .byte_row = cell.byte_row,
        .plane = 1,
    });

    assert(!writer.is_surrogate(value));

    return .{ .one = value };
}

fn jis0213_p2_output(cell: Cell) ?Output {
    if (cell.byte_row < 0x21) return null;
    if (cell.byte_row > 0x7e) return null;
    if (cell.byte_cell < 0x21) return null;
    if (cell.byte_cell > 0x7e) return null;

    const key: u16 = (@as(u16, cell.byte_row) << 8) | cell.byte_cell;
    const value = writer.binary_search_u16_pair(jis0213_p2_bytes, key) orelse return null;

    assert(value != scalar_none);

    if (value == scalar_extension) return jis0213_extension_output(.{
        .byte_cell = cell.byte_cell,
        .byte_row = cell.byte_row,
        .plane = 2,
    });

    assert(!writer.is_surrogate(value));

    return .{ .one = value };
}

fn sjis_to_jis(pair: struct { byte_first: u8, byte_second: u8 }) ?[2]u8 {
    if (pair.byte_first < 0x81) return null;
    if (pair.byte_first > 0xef) return null;
    if (pair.byte_second < 0x40) return null;
    if (pair.byte_second == 0x7f) return null;
    if (pair.byte_second > 0xfc) return null;

    if (pair.byte_first > 0x9f) {
        if (pair.byte_first < 0xe0) return null;
    }

    var byte_row: u8 = if (pair.byte_first <= 0x9f)
        (pair.byte_first - 0x81) * 2 + 0x21
    else
        (pair.byte_first - 0xe0) * 2 + 0x5f;

    const byte_cell: u8 = if (pair.byte_second >= 0x9f) blk: {
        byte_row += 1;

        break :blk pair.byte_second - 0x9f + 0x21;
    } else if (pair.byte_second >= 0x80)
        pair.byte_second - 0x80 + 0x60
    else
        pair.byte_second - 0x40 + 0x21;

    assert(byte_row >= 0x21);
    assert(byte_row <= 0x7e);
    assert(byte_cell >= 0x21);
    assert(byte_cell <= 0x7e);

    return .{ byte_row, byte_cell };
}

fn sjis213_to_plane_jis(options: struct { byte_first: u8, byte_second: u8 }) ?PlaneJis {
    if (options.byte_first < 0x81) return null;
    if (options.byte_first > 0xfc) return null;
    if (options.byte_second < 0x40) return null;
    if (options.byte_second == 0x7f) return null;
    if (options.byte_second > 0xfc) return null;

    if (sjis_to_jis(.{
        .byte_first = options.byte_first,
        .byte_second = options.byte_second,
    })) |jis| {
        return .{ .cell = jis[1], .plane = 1, .row = jis[0] };
    }

    if (options.byte_first < 0xf0) return null;

    const rows = sjis213_p2_rows[options.byte_first - 0xf0];

    assert(rows[0] <= 94);
    assert(rows[1] <= 94);

    if (options.byte_second >= 0x9f) {
        const byte_cell = options.byte_second - 0x9f + 0x21;

        assert(byte_cell >= 0x21);
        assert(byte_cell <= 0x7e);

        return .{ .cell = byte_cell, .plane = 2, .row = rows[1] + 0x20 };
    }

    const byte_cell: u8 = if (options.byte_second >= 0x80)
        options.byte_second - 0x80 + 0x60
    else
        options.byte_second - 0x40 + 0x21;

    assert(byte_cell >= 0x21);
    assert(byte_cell <= 0x7e);

    return .{ .cell = byte_cell, .plane = 2, .row = rows[0] + 0x20 };
}

fn shift_jis_2b_output(codec: Japanese, pair: struct { byte_first: u8, byte_second: u8 }) ?Output {
    if (pair.byte_first < 0x81) return null;
    if (pair.byte_first > 0xfc) return null;
    if (pair.byte_second < 0x40) return null;
    if (pair.byte_second > 0xfc) return null;

    switch (codec) {
        .shift_jis => {
            const jis = sjis_to_jis(.{
                .byte_first = pair.byte_first,
                .byte_second = pair.byte_second,
            }) orelse return null;

            const scalar = jis_grid_scalar(jis0208_bytes, .{
                .byte_cell = jis[1],
                .byte_row = jis[0],
            }) orelse return null;

            return .{ .one = scalar };
        },
        .cp932 => {
            const key: u16 = (@as(u16, pair.byte_first) << 8) | pair.byte_second;

            if (writer.binary_search_u16_pair(cp932_diff_bytes, key)) |override| {
                if (override == scalar_none) return null;
                return .{ .one = override };
            }

            const jis = sjis_to_jis(.{
                .byte_first = pair.byte_first,
                .byte_second = pair.byte_second,
            }) orelse return null;

            const scalar = jis_grid_scalar(jis0208_bytes, .{
                .byte_cell = jis[1],
                .byte_row = jis[0],
            }) orelse return null;

            return .{ .one = scalar };
        },
        .shift_jisx0213, .shift_jis_2004 => {
            if (pair.byte_first == 0x81) {
                if (pair.byte_second == 0x5f) return .{ .one = '\\' };
            }

            const is_x0213_override = codec == .shift_jisx0213 and pair.byte_first == 0xfc and
                pair.byte_second == 0x5a;

            if (is_x0213_override) return .{ .one = 0x9b1d };

            const plane_jis = sjis213_to_plane_jis(.{
                .byte_first = pair.byte_first,
                .byte_second = pair.byte_second,
            }) orelse return null;

            if (plane_jis.plane == 1) {
                return jis0213_p1_output(
                    .{ .byte_cell = plane_jis.cell, .byte_row = plane_jis.row },
                    codec == .shift_jis_2004,
                );
            }

            return jis0213_p2_output(.{ .byte_cell = plane_jis.cell, .byte_row = plane_jis.row });
        },
        else => unreachable,
    }
}

fn decode_into(codec: Japanese, source: []const u8, sink: *Sink) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    return switch (codec) {
        .cp932, .shift_jis, .shift_jis_2004, .shift_jisx0213 => decode_sjis(codec, source, sink),
        .euc_jis_2004, .euc_jisx0213, .euc_jp => decode_euc_jp(codec, source, sink),
        .iso2022_jp,
        .iso2022_jp_1,
        .iso2022_jp_2,
        .iso2022_jp_2004,
        .iso2022_jp_3,
        .iso2022_jp_extension,
        => decode_iso2022(codec, source, sink),
    };
}

fn decode_sjis(codec: Japanese, source: []const u8, sink: *Sink) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    var index: u32 = 0;

    while (index < source.len) {
        const byte_first = source[index];

        if (sjis_single_scalar(codec, byte_first)) |scalar| {
            if (!sink.emit_step(scalar, 1)) return index;

            index += 1;

            continue;
        }

        if (index + 1 >= source.len) return index;

        const output = shift_jis_2b_output(codec, .{
            .byte_first = byte_first,
            .byte_second = source[index + 1],
        }) orelse return index;

        if (!sink.emit_output_step(output, 2)) return index;

        index += 2;
    }

    assert(index == source.len);

    return null;
}

fn sjis_single_scalar(codec: Japanese, byte: u8) ?u21 {
    if (byte >= 0xfd) assert(@as(u21, 0xf8f1) + (byte - 0xfd) <= 0xf8f3);

    if (byte < 0x80) {
        const is_213 = codec == .shift_jisx0213 or codec == .shift_jis_2004;

        if (is_213) {
            if (byte == '\\') return 0x00a5;
            if (byte == '~') return 0x203e;
        }

        return byte;
    }

    const is_kana = byte >= 0xa1 and byte <= 0xdf;

    if (is_kana) {
        const scalar: u21 = @as(u21, 0xff61) + (byte - 0xa1);

        assert(scalar <= 0xff9f);

        return scalar;
    }

    if (codec == .cp932) {
        if (byte == 0x80) return 0x0080;
        if (byte == 0xa0) return 0xf8f0;

        if (byte >= 0xfd) {
            const scalar: u21 = @as(u21, 0xf8f1) + (byte - 0xfd);

            assert(scalar <= 0xf8f3);

            return scalar;
        }
    }

    return null;
}

fn decode_euc_jp(codec: Japanese, source: []const u8, sink: *Sink) ?u32 {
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

        if (byte_first == 0x8e) {
            if (index + 1 >= source.len) return index;

            const byte_second = source[index + 1];
            if (byte_second < 0xa1) return index;
            if (byte_second > 0xdf) return index;

            if (!sink.emit_step(@as(u21, 0xff61) + (byte_second - 0xa1), 2)) return index;

            index += 2;

            continue;
        }

        if (byte_first == 0x8f) {
            if (index + 2 >= source.len) return index;

            const output = euc_jp_3b_output(codec, .{
                .byte_second = source[index + 1],
                .byte_third = source[index + 2],
            }) orelse return index;

            if (!sink.emit_output_step(output, 3)) return index;

            index += 3;

            continue;
        }

        if (index + 1 >= source.len) return index;

        const output = euc_jp_2b_output(codec, .{
            .byte_first = byte_first,
            .byte_second = source[index + 1],
        }) orelse return index;

        if (!sink.emit_output_step(output, 2)) return index;

        index += 2;
    }

    assert(index == source.len);

    return null;
}

fn euc_jp_2b_output(codec: Japanese, pair: struct { byte_first: u8, byte_second: u8 }) ?Output {
    assert(codec == .euc_jp or codec == .euc_jisx0213 or codec == .euc_jis_2004);

    if (pair.byte_first < 0xa1) return null;
    if (pair.byte_first > 0xfe) return null;
    if (pair.byte_second < 0xa1) return null;
    if (pair.byte_second > 0xfe) return null;

    const byte_row = pair.byte_first - 0x80;
    const byte_cell = pair.byte_second - 0x80;

    assert(byte_row >= 0x21);
    assert(byte_cell >= 0x21);

    if (codec == .euc_jp) {
        const scalar = jis_grid_scalar(jis0208_bytes, .{
            .byte_cell = byte_cell,
            .byte_row = byte_row,
        }) orelse return null;

        return .{ .one = scalar };
    }

    if (byte_row == 0x22) {
        if (byte_cell == 0x32) return .{ .one = 0xff5e };
    }

    return jis0213_p1_output(
        .{ .byte_cell = byte_cell, .byte_row = byte_row },
        codec == .euc_jis_2004,
    );
}

fn euc_jp_3b_output(codec: Japanese, options: struct { byte_second: u8, byte_third: u8 }) ?Output {
    assert(codec == .euc_jp or codec == .euc_jisx0213 or codec == .euc_jis_2004);

    if (options.byte_second < 0xa1) return null;
    if (options.byte_second > 0xfe) return null;
    if (options.byte_third < 0xa1) return null;
    if (options.byte_third > 0xfe) return null;

    const byte_row = options.byte_second - 0x80;
    const byte_cell = options.byte_third - 0x80;

    assert(byte_row >= 0x21);
    assert(byte_cell >= 0x21);

    if (codec == .euc_jp) {
        const scalar = jis_grid_scalar(jis0212_bytes, .{
            .byte_cell = byte_cell,
            .byte_row = byte_row,
        }) orelse return null;

        return .{ .one = scalar };
    }

    const is_x0213_override = codec == .euc_jisx0213 and byte_row == 0x7d and byte_cell == 0x3b;
    if (is_x0213_override) return .{ .one = 0x9b1d };

    if (jis0213_p2_output(.{ .byte_cell = byte_cell, .byte_row = byte_row })) |output| {
        return output;
    }

    const scalar = jis_grid_scalar(jis0212_bytes, .{
        .byte_cell = byte_cell,
        .byte_row = byte_row,
    }) orelse return null;

    return .{ .one = scalar };
}

fn decode_iso2022(codec: Japanese, source: []const u8, sink: *Sink) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    var index: u32 = 0;
    var state: IsoState = .{};

    while (index < source.len) {
        const byte_first = source[index];

        if (byte_first >= 0x80) return index;

        if (byte_first == 0x1b) {
            const consumed = iso2022_escape(codec, source[index..], &state) orelse return index;

            index += consumed;
            sink.advance(consumed);

            continue;
        }

        if (byte_first < 0x20) {
            state.ss2 = false;
            index += 1;
            sink.advance(1);
            sink.emit_byte(byte_first);

            continue;
        }

        if (state.ss2) {
            state.ss2 = false;

            const scalar = iso2022_g2_scalar(state.set_g2, byte_first) orelse return index;

            if (!sink.emit_step(scalar, 1)) return index;

            index += 1;

            continue;
        }

        if (!iso2022_emit_char(&state, source, &index, sink)) return index;
    }

    assert(index == source.len);

    return null;
}

fn iso2022_emit_char(state: *const IsoState, source: []const u8, index: *u32, sink: *Sink) bool {
    assert(index.* < source.len);

    const byte_first = source[index.*];

    switch (state.set_g0) {
        .ascii => {
            index.* += 1;
            sink.advance(1);
            sink.emit_byte(byte_first);

            return true;
        },
        .jis0201_roman => {
            const scalar: u21 = if (byte_first == '\\')
                0x00a5
            else if (byte_first == '~')
                0x203e
            else
                byte_first;

            index.* += 1;

            return sink.emit_step(scalar, 1);
        },
        .jis0201_kana => {
            if (byte_first < 0x21) return false;
            if (byte_first > 0x5f) return false;

            index.* += 1;

            return sink.emit_step(@as(u21, 0xff61) + (byte_first - 0x21), 1);
        },
        else => {},
    }

    if (index.* + 1 >= source.len) return false;

    const cell: Cell = .{ .byte_cell = source[index.* + 1], .byte_row = byte_first };

    const output: Output = switch (state.set_g0) {
        .jis0208 => if (jis_grid_scalar(jis0208_bytes, cell)) |one| .{ .one = one } else .none,
        .jis0212 => if (jis_grid_scalar(jis0212_bytes, cell)) |one| .{ .one = one } else .none,
        .jis0213_p1_2000 => jis0213_p1_output(cell, false) orelse .none,
        .jis0213_p1_2004 => jis0213_p1_output(cell, true) orelse .none,
        .jis0213_p2 => jis0213_p2_output(cell) orelse .none,
        .gb2312 => if (chinese.gb2312_scalar(cell)) |one| .{ .one = one } else .none,
        .ksx1001 => if (korean.ksx1001_scalar(cell)) |one| .{ .one = one } else .none,
        .ascii, .jis0201_kana, .jis0201_roman => unreachable,
    };

    if (!sink.emit_output_step(output, 2)) return false;

    index.* += 2;

    return true;
}

fn iso2022_g2_scalar(charset: G2Charset, byte: u8) ?u21 {
    if (byte < 0x20) return null;
    if (byte > 0x7f) return null;

    const scalar: u21 = switch (charset) {
        .none => byte,
        .latin_1 => @as(u21, byte) + 0x80,
        .greek => switch (byte) {
            0x24, 0x25, 0x2a => return null,
            else => Charmap.iso8859_7.scalar_of(byte + 0x80) orelse return null,
        },
    };

    assert(scalar <= 0xffff);

    return scalar;
}

fn iso2022_escape(codec: Japanese, slice: []const u8, state: *IsoState) ?u32 {
    assert(slice.len > 0);
    assert(slice[0] == 0x1b);

    if (std.mem.startsWith(u8, slice, "\x1bN")) {
        state.ss2 = true;

        return 2;
    }

    if (std.mem.startsWith(u8, slice, "\x1b&@\x1b$B")) {
        state.set_g0 = .jis0208;

        return 6;
    }

    if (slice.len < 3) return null;
    if (slice[1] == '(') return iso2022_escape_g0_1b(codec, slice[2], state);
    if (slice[1] == '$') return iso2022_escape_mb(codec, slice, state);
    if (codec != .iso2022_jp_2) return null;
    if (slice[1] != '.') return null;

    if (slice[2] == 'A') {
        state.set_g2 = .latin_1;

        return 3;
    }

    if (slice[2] == 'F') {
        state.set_g2 = .greek;

        return 3;
    }

    return null;
}

fn iso2022_escape_g0_1b(codec: Japanese, final: u8, state: *IsoState) ?u32 {
    assert(codec != .shift_jis);

    switch (final) {
        'B' => {
            state.set_g0 = .ascii;

            return 3;
        },
        'J' => {
            if (codec == .iso2022_jp_3) return null;
            if (codec == .iso2022_jp_2004) return null;

            state.set_g0 = .jis0201_roman;

            return 3;
        },
        'I' => {
            if (codec != .iso2022_jp_extension) return null;

            state.set_g0 = .jis0201_kana;

            return 3;
        },
        else => return null,
    }
}

fn iso2022_escape_mb(codec: Japanese, slice: []const u8, state: *IsoState) ?u32 {
    assert(slice.len >= 3);
    assert(slice[1] == '$');

    const third = slice[2];

    if (third == 'B') {
        state.set_g0 = .jis0208;

        return 3;
    }

    if (third == '@') {
        if (codec == .iso2022_jp_3) return null;
        if (codec == .iso2022_jp_2004) return null;

        state.set_g0 = .jis0208;

        return 3;
    }

    if (third == 'A') {
        if (codec != .iso2022_jp_2) return null;

        state.set_g0 = .gb2312;

        return 3;
    }

    if (slice.len < 4) return null;

    if (third == ')') {
        if (codec != .iso2022_jp_2) return null;
        if (slice[3] == 'A') return 4;
        if (slice[3] == 'C') return 4;
        return null;
    }

    if (third != '(') return null;

    return iso2022_escape_mb_4(codec, slice[3], state);
}

fn iso2022_escape_mb_4(codec: Japanese, final: u8, state: *IsoState) ?u32 {
    assert(codec != .shift_jis);

    switch (final) {
        'D' => switch (codec) {
            .iso2022_jp_1, .iso2022_jp_2, .iso2022_jp_extension => {
                state.set_g0 = .jis0212;

                return 4;
            },
            else => return null,
        },
        'C' => {
            if (codec != .iso2022_jp_2) return null;

            state.set_g0 = .ksx1001;

            return 4;
        },
        'O' => {
            if (codec != .iso2022_jp_3) return null;

            state.set_g0 = .jis0213_p1_2000;

            return 4;
        },
        'Q' => {
            if (codec != .iso2022_jp_2004) return null;

            state.set_g0 = .jis0213_p1_2004;

            return 4;
        },
        'P' => switch (codec) {
            .iso2022_jp_3, .iso2022_jp_2004 => {
                state.set_g0 = .jis0213_p2;

                return 4;
            },
            else => return null,
        },
        else => return null,
    }
}

fn encode_into(codec: Japanese, text: []const u8, sink: *Sink) bool {
    assert(text.len <= std.math.maxInt(u32));

    var offset: u32 = 0;

    while (offset < text.len) {
        const scalar = unicode.decode(text, offset) orelse return false;

        offset += scalar.width;
        sink.advance(scalar.width);

        if (scalar.value < 0x80) {
            if (!encode_ascii(codec, @intCast(scalar.value), sink)) return false;

            continue;
        }

        if (!encode_non_ascii(codec, scalar.value, sink)) return false;
    }

    assert(offset == text.len);

    return true;
}

fn encode_ascii(codec: Japanese, byte: u8, sink: *Sink) bool {
    assert(byte < 0x80);

    const is_213 = codec == .shift_jisx0213 or codec == .shift_jis_2004;

    if (is_213) {
        if (byte == '\\') {
            sink.emit_byte(0x81);
            sink.emit_byte(0x5f);

            return true;
        }

        if (byte == '~') return false;
    }

    assert(byte != 0x80);

    sink.emit_byte(byte);

    return true;
}

fn encode_non_ascii(codec: Japanese, scalar: u21, sink: *Sink) bool {
    assert(scalar >= 0x80);
    assert(scalar <= 0x10ffff);

    switch (codec) {
        .shift_jis, .cp932 => return encode_sjis_non_ascii(codec, scalar, sink),
        .euc_jp => return encode_euc_jp_non_ascii(scalar, sink),
        else => return false,
    }
}

fn encode_sjis_non_ascii(codec: Japanese, scalar: u21, sink: *Sink) bool {
    assert(codec == .shift_jis or codec == .cp932);
    assert(scalar >= 0x80);

    const is_kana = scalar >= 0xff61 and scalar <= 0xff9f;

    if (is_kana) {
        sink.emit_byte(@intCast(0xa1 + (scalar - 0xff61)));

        return true;
    }

    const wanted = std.math.cast(u16, scalar) orelse return false;

    if (codec == .cp932) {
        if (wanted == 0x0080) {
            sink.emit_byte(0x80);

            return true;
        }

        const diff_count = cp932_diff_bytes.len / 4;

        for (0..diff_count) |index| {
            if (writer.read_u16_le(cp932_diff_bytes, index * 4 + 2) == wanted) {
                const key = writer.read_u16_le(cp932_diff_bytes, index * 4);

                sink.emit_byte(@intCast(key >> 8));
                sink.emit_byte(@intCast(key & 0xff));

                return true;
            }
        }
    }

    const jis = jis_grid_find(jis0208_bytes, wanted) orelse return false;
    const sjis = jis_to_sjis(.{ .byte_cell = jis[1], .byte_row = jis[0] });

    sink.emit_byte(sjis[0]);
    sink.emit_byte(sjis[1]);

    return true;
}

fn encode_euc_jp_non_ascii(scalar: u21, sink: *Sink) bool {
    assert(scalar >= 0x80);
    assert(scalar <= 0x10ffff);

    const is_kana = scalar >= 0xff61 and scalar <= 0xff9f;

    if (is_kana) {
        sink.emit_byte(0x8e);
        sink.emit_byte(@intCast(0xa1 + (scalar - 0xff61)));

        return true;
    }

    const wanted = std.math.cast(u16, scalar) orelse return false;

    if (jis_grid_find(jis0208_bytes, wanted)) |jis| {
        sink.emit_byte(jis[0] + 0x80);
        sink.emit_byte(jis[1] + 0x80);

        return true;
    }

    if (jis_grid_find(jis0212_bytes, wanted)) |jis| {
        sink.emit_byte(0x8f);
        sink.emit_byte(jis[0] + 0x80);
        sink.emit_byte(jis[1] + 0x80);

        return true;
    }

    return false;
}

fn jis_grid_find(table: []const u8, wanted: u16) ?[2]u8 {
    assert(table.len == jis_dim * jis_dim * 2);
    assert(wanted != scalar_none);

    for (0..jis_dim) |row| {
        for (0..jis_dim) |column| {
            if (writer.read_u16_le(table, (row * jis_dim + column) * 2) == wanted) {
                return .{ @intCast(0x21 + row), @intCast(0x21 + column) };
            }
        }
    }

    return null;
}

fn jis_to_sjis(cell: Cell) [2]u8 {
    assert(cell.byte_row >= 0x21);
    assert(cell.byte_row <= 0x7e);
    assert(cell.byte_cell >= 0x21);
    assert(cell.byte_cell <= 0x7e);

    const row = cell.byte_row - 0x21;

    const byte_first: u8 = if (row < 62)
        0x81 + @divFloor(row, 2)
    else
        0xe0 + @divFloor(row - 62, 2);

    const byte_second: u8 = if ((row & 1) == 1)
        cell.byte_cell - 0x21 + 0x9f
    else if (cell.byte_cell >= 0x60)
        cell.byte_cell - 0x60 + 0x80
    else
        cell.byte_cell - 0x21 + 0x40;

    assert(sjis_to_jis(.{
        .byte_first = byte_first,
        .byte_second = byte_second,
    }).?[0] == cell.byte_row);

    assert(sjis_to_jis(.{
        .byte_first = byte_first,
        .byte_second = byte_second,
    }).?[1] == cell.byte_cell);

    return .{ byte_first, byte_second };
}

test "japanese codecs decode shift_jis, cp932, euc_jp, jisx0213, and iso2022_jp" {
    var storage: [128]u8 = undefined;
    var buffer: Buffer = .init_storage(&storage);

    try buffer.push("\x82\xa0\xb1");
    try Japanese.shift_jis.decode(&buffer);
    try std.testing.expectEqualStrings("\u{3042}\u{ff71}", buffer.const_slice());

    buffer.clear();
    try buffer.push("\x87\x40");
    try Japanese.cp932.decode(&buffer);
    try std.testing.expectEqualStrings("\u{2460}", buffer.const_slice());

    buffer.clear();
    try buffer.push("\xa4\xa2\x8e\xb1\x8f\xb0\xa1");
    try Japanese.euc_jp.decode(&buffer);
    try std.testing.expectEqualStrings("\u{3042}\u{ff71}\u{4e02}", buffer.const_slice());

    buffer.clear();
    try buffer.push("\x1b$B$&\x1b(B");
    try Japanese.iso2022_jp.decode(&buffer);
    try std.testing.expectEqualStrings("\u{3046}", buffer.const_slice());

    buffer.clear();
    try buffer.push("\x1b.A\x1bN!\x1b$A!!\x1b(B");
    try Japanese.iso2022_jp_2.decode(&buffer);
    try std.testing.expectEqualStrings("\u{00a1}\u{3000}", buffer.const_slice());

    buffer.clear();
    try buffer.push("\x1b$(Q\x4f\x54\x1b(B");
    try Japanese.iso2022_jp_2004.decode(&buffer);
    try std.testing.expectEqualStrings("\u{20b9f}", buffer.const_slice());
}

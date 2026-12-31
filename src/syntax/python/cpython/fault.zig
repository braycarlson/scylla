const std = @import("std");
const assert = std.debug.assert;
const PythonVersion = @import("../stdlib.zig").PythonVersion;
const Span = @import("../../../stdx.zig").bounded.Span;
const identifier = @import("../identifier.zig");
const legacy = @import("legacy.zig");
const raise = @import("raise.zig");
const utf8 = @import("utf8.zig");

pub const Fault = struct {
    anchor: ?u32 = null,
    category: Category = .syntax,
    characters: [2]u21 = @splat(0),
    column: u32,
    counts_bytes: bool = false,
    end: u32,
    format: []const u8,
    is_field: bool = false,
    line: u32,
    name: []const u8 = "",
    numbers: [2]u32 = @splat(0),
    text: ?Span = null,
    version: PythonVersion = .py314,
    width: u32 = 0,

    pub fn offset_in(fault: *const Fault, source: []const u8) u32 {
        assert(source.len <= std.math.maxInt(u32));

        const start = line_offset(source, fault.line);
        const line_end = std.mem.findAnyPos(u8, source, start, "\r\n") orelse source.len;
        const line = source[start..line_end];

        if (fault.column == 0) return fault.anchor orelse start;

        const wanted = fault.column - 1;
        const is_exact = fault.counts_bytes and utf8.failure_in(line) != null;
        const reach = @min(wanted, @as(u32, @intCast(line.len)));
        const end = start + reach;

        assert(end <= source.len);

        if (is_exact) return end;

        var count: u32 = 0;
        var offset: u32 = 0;

        for (0..line.len) |_| {
            if (offset >= line.len) break;

            const width = utf8.width_of(line[offset..]);

            count += if (fault.counts_bytes) width else 1;

            if (count > wanted) break;

            offset += width;
        }

        const found = start + offset;

        assert(offset <= line.len);
        assert(found <= source.len);

        return found;
    }

    pub fn undecodable(source: []const u8, offset: u32, is_ascii: bool) Fault {
        assert(offset < source.len);
        assert(source[offset] >= 0x80);

        const start: u32 = if (std.mem.startsWith(u8, source, bom)) bom.len else 0;
        const pairs: u32 = @intCast(std.mem.count(u8, source[start..offset], "\r\n"));
        const position = offset - start - pairs;

        const message: raise.Message = if (is_ascii) .{
            .characters = .{ source[offset], 0 },
            .format = "'ascii' codec can't decode byte 0x%02x in position %d: " ++
                "ordinal not in range(128)",
            .numbers = .{ position, 0 },
        } else utf8.failure_in(source[offset..]).?.message_at(position);

        return .{
            .anchor = offset,
            .category = .unicode,
            .characters = message.characters,
            .column = 0,
            .end = offset,
            .format = message.format,
            .line = line_count(source, offset),
            .numbers = message.numbers,
        };
    }

    pub fn width_from(fault: *const Fault, offset: u32) u32 {
        assert(fault.format.len > 0);

        const width = if (fault.is_field) fault.width else fault.end -| offset;

        assert(width < std.math.maxInt(u32));

        return width;
    }

    pub fn write(
        fault: *const Fault,
        source: []const u8,
        out: *std.Io.Writer,
    ) std.Io.Writer.Error!void {
        assert(fault.format.len > 0);
        assert(source.len <= std.math.maxInt(u32));

        if (fault.has_legacy_message()) {
            const start = line_offset(source, fault.line);
            const end = std.mem.findAnyPos(u8, source, start, "\r\n") orelse source.len;

            if (try legacy.write(source[start..end], out)) return;
        }

        var character: u8 = 0;
        var index: u32 = 0;
        var number: u8 = 0;

        if (fault.is_field) try out.writeAll("f-string: ");

        for (0..fault.format.len) |_| {
            if (index == fault.format.len) break;

            const rest = fault.format[index..];

            if (rest[0] != '%') {
                try out.writeByte(rest[0]);

                index += 1;
            } else if (std.mem.startsWith(u8, rest, "%04X")) {
                try out.print("{X:0>4}", .{fault.characters[0]});

                index += 4;
            } else if (std.mem.startsWith(u8, rest, "%02x")) {
                try out.print("{x:0>2}", .{fault.characters[0]});

                index += 4;
            } else {
                assert(rest.len >= 2);

                switch (rest[1]) {
                    'c' => {
                        try out.print("{u}", .{fault.characters[character]});

                        character += @intFromBool(character == 0);
                    },
                    'd' => {
                        try out.print("{d}", .{fault.numbers[number]});

                        number += @intFromBool(number == 0);
                    },
                    's', 'U' => try fault.text_write(source, out),
                    else => unreachable,
                }

                index += 2;
            }
        }

        assert(index == fault.format.len);
    }

    fn has_legacy_message(fault: *const Fault) bool {
        const is_modern = fault.is_field or fault.category != .syntax;
        if (is_modern) return false;

        return !fault.version.at_least(.py310);
    }

    fn text_write(
        fault: *const Fault,
        source: []const u8,
        out: *std.Io.Writer,
    ) std.Io.Writer.Error!void {
        const span = fault.text orelse return out.writeAll(fault.name);

        assert(fault.name.len == 0);
        assert(span.end() <= source.len);

        const written = source[span.offset..][0..span.length];
        var buffer: [text_size_max]u8 = undefined;
        const text = identifier.written_for(written, &buffer, fault.version) orelse written;

        return out.writeAll(text);
    }
};

pub const Category = enum(u8) {
    indentation,
    memory,
    syntax,
    tab,
    unicode,
    value,

    pub fn is_syntax(category: Category) bool {
        return switch (category) {
            .indentation, .syntax, .tab => true,
            .memory, .unicode, .value => false,
        };
    }

    pub fn name_of(category: Category) []const u8 {
        const name = switch (category) {
            .indentation => "IndentationError",
            .memory => "MemoryError",
            .syntax => "SyntaxError",
            .tab => "TabError",
            .unicode => "UnicodeDecodeError",
            .value => "ValueError",
        };

        assert(std.mem.endsWith(u8, name, "Error"));

        return name;
    }
};

pub const bom: []const u8 = "\xef\xbb\xbf";
const text_size_max = 256;

pub fn characters_in(text: []const u8) u32 {
    assert(text.len <= std.math.maxInt(u32));

    var count: u32 = 0;
    var offset: u32 = 0;

    for (0..text.len) |_| {
        if (offset >= text.len) break;

        count += 1;
        offset += utf8.width_of(text[offset..]);
    }

    assert(offset >= text.len);
    assert(count <= text.len);

    return count;
}

pub fn line_count(source: []const u8, end: u32) u32 {
    assert(end <= source.len);

    var lines: u32 = 1;

    for (source[0..end], 0..) |byte, index| {
        const is_pair = byte == '\r' and index + 1 < source.len and source[index + 1] == '\n';

        lines += @intFromBool(byte == '\n' or (byte == '\r' and !is_pair));
    }

    assert(lines >= 1);
    assert(lines <= end + 1);

    return lines;
}

pub fn line_offset(source: []const u8, line: u32) u32 {
    assert(line < std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));

    var offset: u32 = if (std.mem.startsWith(u8, source, bom)) bom.len else 0;
    var remaining = line -| 1;

    for (offset..source.len) |index| {
        if (remaining == 0) break;

        const byte = source[index];
        const is_pair = byte == '\r' and index + 1 < source.len and source[index + 1] == '\n';
        const is_line_end = byte == '\n' or (byte == '\r' and !is_pair);

        if (is_line_end) {
            offset = @intCast(index + 1);
            remaining -= 1;
        }
    }

    if (remaining > 0) offset = @intCast(source.len);

    assert(offset <= source.len);

    return offset;
}

test "a fault writes its arguments in order" {
    const source = "print value";
    var storage: [128]u8 = undefined;
    var out: std.Io.Writer = .fixed(&storage);
    const closing: Fault = .{
        .characters = .{ ')', '[' },
        .column = 1,
        .end = 0,
        .format = "closing parenthesis '%c' does not match opening parenthesis '%c' on line %d",
        .line = 1,
        .numbers = .{ 12, 0 },
    };

    try closing.write(source, &out);
    try std.testing.expectEqualStrings(
        "closing parenthesis ')' does not match opening parenthesis '[' on line 12",
        out.buffered(),
    );

    out = .fixed(&storage);

    const statement: Fault = .{
        .column = 1,
        .end = 0,
        .format = "Missing parentheses in call to '%U'. Did you mean %U(...)?",
        .line = 1,
        .text = .{ .length = 5, .offset = 0 },
    };

    try statement.write(source, &out);
    try std.testing.expectEqualStrings(
        "Missing parentheses in call to 'print'. Did you mean print(...)?",
        out.buffered(),
    );

    out = .fixed(&storage);

    const character: Fault = .{
        .characters = .{ 0x201c, 0 },
        .column = 1,
        .end = 0,
        .format = "invalid character '%c' (U+%04X)",
        .line = 1,
    };

    try character.write(source, &out);
    try std.testing.expectEqualStrings("invalid character '\u{201c}' (U+201C)", out.buffered());
}

test "a fault's column counts characters of its line and stops at the line's end" {
    const source = bom ++ "a\r\n\u{e9}bc\rlast";
    const cases = [_]struct { u32, u32, u32 }{
        .{ 1, 0, 3 },
        .{ 1, 1, 3 },
        .{ 1, 2, 4 },
        .{ 1, 9, 4 },
        .{ 2, 1, 6 },
        .{ 2, 2, 8 },
        .{ 2, 3, 9 },
        .{ 3, 1, 11 },
        .{ 3, 5, 15 },
        .{ 4, 1, 15 },
    };

    for (cases) |case| {
        const line, const column, const expected = case;
        const fault: Fault = .{ .column = column, .end = 0, .format = "x", .line = line };

        try std.testing.expectEqual(expected, fault.offset_in(source));
    }

    try std.testing.expectEqual(3, line_count(source, 11));
    try std.testing.expectEqual(1, line_count(source, 5));
}

test "a character cut short counts once" {
    try std.testing.expectEqual(2, characters_in("a\xe2\x82"));
    try std.testing.expectEqual(2, characters_in("a\xe2\x82\xac"));
    try std.testing.expectEqual(3, characters_in("a\xe2b"));
    try std.testing.expectEqual(0, characters_in(""));
}

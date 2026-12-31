const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Kind = @import("../../syntax.zig").python.Kind;
const Scalar = @import("../../text.zig").unicode.Scalar;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../../syntax.zig").Token;
const Tokens = @import("../../syntax.zig").Tokens;
const raw_of = @import("../../syntax.zig").raw.raw_of;
const lex = @import("../../syntax.zig").python.lex.lex;
const unicode = @import("../../text.zig").unicode;

pub const LogicalLine = struct {
    span: Span,
    token_end: u32,
    token_start: u32,
};

pub fn logical_lines(
    tokens: []const Token,
    raw: []const Kind,
    out: *ArrayType(LogicalLine),
) error{Truncated}!void {
    assert(tokens.len == raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    out.clear();

    var start: ?u32 = null;

    for (raw, 0..) |kind, index| {
        const position: u32 = @intCast(index);

        if (kind == .newline) {
            try logical_lines_close(tokens, &start, position, out);

            continue;
        }

        if (carries_text(kind)) {
            if (start == null) start = position;
        }
    }

    try logical_lines_close(tokens, &start, @intCast(raw.len), out);

    assert(start == null);
}

pub fn width_of(line: []const u8, tab_width: u32) u32 {
    assert(tab_width > 0);
    assert(line.len <= std.math.maxInt(u32));

    var characters: u32 = 0;
    var columns: u32 = 0;
    var offset: u32 = 0;

    for (0..line.len) |_| {
        if (offset >= line.len) break;

        const malformed: Scalar = .{ .value = std.unicode.replacement_character, .width = 1 };
        const scalar = unicode.decode(line, offset) orelse malformed;

        if (scalar.value == '\t') {
            const stop = tab_width - characters % tab_width;

            characters += stop;
            columns += stop;
        } else {
            characters += 1;
            columns += unicode.columns_of(scalar.value);
        }

        offset += scalar.width;
    }

    assert(offset == line.len);
    assert(columns <= 3 * @as(u64, characters));

    return columns;
}

fn logical_lines_close(
    tokens: []const Token,
    start: *?u32,
    end: u32,
    out: *ArrayType(LogicalLine),
) error{Truncated}!void {
    const opened = start.* orelse return;

    start.* = null;

    assert(end > opened);
    assert(end <= tokens.len);

    const offset = tokens[opened].offset;
    var close = offset;

    for (tokens[opened..end]) |token| {
        if (token.length > 0) close = token.end();
    }

    assert(close >= offset);

    if (out.full()) return error.Truncated;

    out.push(.{
        .span = .{ .offset = offset, .length = close - offset },
        .token_end = end,
        .token_start = opened,
    });
}

fn carries_text(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .dedent, .indent, .newline => false,
        else => true,
    };
}

fn expect_lines(source: []const u8, expected: []const []const u8) !void {
    assert(source.len <= std.math.maxInt(u32));

    const gpa = std.testing.allocator;
    var tokens = try Tokens.init(gpa, 1 << 12);
    defer tokens.deinit(gpa);

    var raw = try ArrayType(Kind).init(gpa, 1 << 12);
    defer raw.deinit(gpa);

    var out = try ArrayType(LogicalLine).init(gpa, 1 << 8);
    defer out.deinit(gpa);

    try lex(source, &tokens);
    try raw_of(Kind, tokens.slice(), &raw);
    try logical_lines(tokens.slice(), raw.const_slice(), &out);

    try std.testing.expectEqual(expected.len, out.count());

    for (out.const_slice(), expected) |line, text| {
        try std.testing.expectEqualStrings(text, source[line.span.offset..line.span.end()]);
    }
}

test "a bracketed expression over three lines is one logical line" {
    try expect_lines("held = [\n    1,\n]\n", &.{"held = [\n    1,\n]"});
}

test "two statements joined by a semicolon are one logical line" {
    try expect_lines("first = 1; second = 2\n", &.{"first = 1; second = 2"});
}

test "each statement on its own line is its own row" {
    try expect_lines("first = 1\nsecond = 2\n", &.{ "first = 1", "second = 2" });
}

test "an indented body reads one row a statement" {
    try expect_lines("def read():\n    return 1\n", &.{ "def read():", "return 1" });
}

test "a file of nothing reports no row at all" {
    try expect_lines("", &.{});
    try expect_lines("\n\n", &.{});
}

test "a tab advances to the next stop" {
    try std.testing.expectEqual(8, width_of("abc\t", 8));
    try std.testing.expectEqual(9, width_of("abc\td", 8));
    try std.testing.expectEqual(8, width_of("\t", 8));
    try std.testing.expectEqual(16, width_of("abcdefgh\t", 8));
    try std.testing.expectEqual(4, width_of("abc\t", 4));
}

test "a tab stop counts the characters before it and not their columns" {
    try std.testing.expectEqual(6, width_of("# \u{4e2d}\tz", 4));
    try std.testing.expectEqual(11, width_of("# \u{4e2d}\u{4e2d}\tz", 4));
    try std.testing.expectEqual(6, width_of("# e\u{301}\u{301}\u{301}\tz", 4));
    try std.testing.expectEqual(10, width_of("# \u{4e2d}\tz", 8));
    try std.testing.expectEqual(10, width_of("# \u{4e2d}\t\tz", 4));
    try std.testing.expectEqual(8, width_of("# \u{ad}\u{ad}\tab", 4));
}

test "a plain line counts one column a byte" {
    try std.testing.expectEqual(8, width_of("held = 1", 8));
    try std.testing.expectEqual(0, width_of("", 8));
}

test "a wide code point counts two columns" {
    try std.testing.expectEqual(6, width_of("\u{65e5}\u{672c}\u{8a9e}", 8));
    try std.testing.expectEqual(4, width_of("ab\u{65e5}", 8));
}

test "a combining mark counts none" {
    try std.testing.expectEqual(1, width_of("e\u{0301}", 8));
    try std.testing.expectEqual(1, width_of("\u{00e9}", 8));
}

test "a narrow code point past the ascii range still counts one" {
    try std.testing.expectEqual(5, width_of("h\u{e9}llo", 8));
    try std.testing.expectEqual(1, width_of("\u{3bb}", 8));
}

test "a malformed run counts its lead byte and moves on" {
    try std.testing.expectEqual(2, width_of(&.{ 0xE2, 0x28 }, 8));
    try std.testing.expectEqual(1, width_of(&.{0xF0}, 8));
}

test "a lead byte outside the lead range counts one byte" {
    try std.testing.expectEqual(2, width_of(&.{ 0x80, 0x80 }, 8));
    try std.testing.expectEqual(2, width_of(&.{ 0xBF, 'a' }, 8));
    try std.testing.expectEqual(2, width_of(&.{ 0xC0, 0x80 }, 8));
    try std.testing.expectEqual(2, width_of(&.{ 0xC1, 0xBF }, 8));
    try std.testing.expectEqual(4, width_of(&.{ 0xF5, 0x80, 0x80, 0x80 }, 8));
    try std.testing.expectEqual(4, width_of(&.{ 0xF8, 0x80, 0x80, 0x80 }, 8));
    try std.testing.expectEqual(1, width_of(&.{0xFF}, 8));
}

test "the tables follow the unicode database" {
    try std.testing.expectEqual(2, width_of("\u{1f680}", 8));
    try std.testing.expectEqual(2, width_of("\u{a960}", 8));
    try std.testing.expectEqual(2, width_of("\u{fe10}", 8));
    try std.testing.expectEqual(2, width_of("\u{17000}", 8));
    try std.testing.expectEqual(1, width_of("\u{3248}", 8));
    try std.testing.expectEqual(1, width_of("\u{5e9}\u{5b8}\u{5c1}", 8));
    try std.testing.expectEqual(0, width_of("\u{64b}", 8));
    try std.testing.expectEqual(0, width_of("\u{ad}", 8));
    try std.testing.expectEqual(0, width_of("\u{1160}", 8));
    try std.testing.expectEqual(0, width_of("\u{200b}", 8));
    try std.testing.expectEqual(2, width_of("\u{4dc0}", 8));
    try std.testing.expectEqual(2, width_of("\u{31e4}", 8));
    try std.testing.expectEqual(0, width_of("\u{3164}", 8));
    try std.testing.expectEqual(1, width_of("\u{0600}", 8));
    try std.testing.expectEqual(2, width_of("\u{17a4}", 8));
    try std.testing.expectEqual(3, width_of("\u{17d8}", 8));
    try std.testing.expectEqual(0, width_of("\u{0007}", 8));
    try std.testing.expectEqual(0, width_of("\u{0080}", 8));
}

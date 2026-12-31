const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;
const PRNG = @import("../../testing/prng.zig");
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const expression = @import("expression.zig");
const scan = @import("../../text.zig").scan;
const unicode = @import("../../text.zig").unicode;
const Lexed = @import("../testing/lexed.zig").Lexed;

const Bounds = struct {
    end: u32,
    offset: u32,
};

const Scanned = struct {
    kind: Kind,
    end: u32,
};

const Expected = struct {
    kind: Kind,
    text: []const u8,
};

const escape_digit_max: u32 = 6;

const operators_wide = std.StaticStringMap(Kind).initComptime(.{
    .{ "::", .colon_colon },
    .{ "$=", .dollar_equal },
    .{ "*=", .star_equal },
    .{ "^=", .caret_equal },
    .{ "|=", .bar_equal },
    .{ "~=", .tilde_equal },
});

pub fn lex(source: []const u8, tokens: *Tokens) error{Truncated}!void {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.count() == 0);

    var offset = scan.mark_width(source);

    if (scan.front_matter_end(source, offset)) |end| {
        try tokens.push(source, token_of(.comment, .{ .offset = offset, .end = end }));

        offset = end;
    }

    while (offset < source.len) {
        const blank = skip_css_whitespace(source, .{
            .end = @intCast(source.len),
            .start = offset,
        });

        if (blank > offset) {
            offset = blank;

            continue;
        }

        const mark = scan.mark_width(source[offset..]);

        if (mark > 0) {
            offset += mark;

            continue;
        }

        if (is_cdo_at(source, offset)) {
            try push_cdo(source, offset, tokens);
            offset += 4;

            continue;
        }

        const scanned = scanned_of(source, offset);

        assert(scanned.end > offset);
        assert(scanned.end <= source.len);

        const before = offset;

        try tokens.push(source, token_of(scanned.kind, .{ .offset = offset, .end = scanned.end }));
        offset = scanned.end;

        if (scanned.kind == .identifier) {
            if (is_url_open(source, .{ .offset = before, .end = offset })) {
                offset = try scan_url_open(source, offset, tokens);

                continue;
            }
        }

        if (!is_numeric(scanned.kind)) continue;

        const unit = expression.unit_end(source, offset) orelse continue;

        assert(unit > offset);

        try tokens.push(source, token_of(.unit, .{ .offset = offset, .end = unit }));
        offset = unit;
    }

    assert(offset == source.len);
}

fn token_of(kind: Kind, bounds: Bounds) Token {
    assert(kind.is_token());
    assert(bounds.end > bounds.offset);

    return .{
        .offset = bounds.offset,
        .length = bounds.end - bounds.offset,
        .kind = kind.token_kind(),
        .code = kind.to_u16(),
    };
}

fn is_numeric(kind: Kind) bool {
    if (kind.token_kind() != .number) return false;

    const result = kind == .number or kind == .float;

    if (result) assert(kind.token_kind() == .number);

    return result;
}

fn scanned_of(source: []const u8, offset: u32) Scanned {
    assert(offset < source.len);
    assert(css_whitespace_width(source, offset) == 0);

    const byte = source[offset];

    return switch (byte) {
        '/' => if (scan.byte_at(source, offset + 1) == '*') .{
            .kind = .comment,
            .end = comment_end(source, offset),
        } else operator_of(source, offset),
        '"', '\'' => .{
            .kind = .text,
            .end = string_end(source, offset, byte),
        },
        '{' => .{ .kind = .brace_open, .end = offset + 1 },
        '}' => .{ .kind = .brace_close, .end = offset + 1 },
        '@' => .{ .kind = .at, .end = offset + 1 },
        else => number_or_name_of(source, offset),
    };
}

fn number_or_name_of(source: []const u8, offset: u32) Scanned {
    assert(offset < source.len);

    const byte = source[offset];
    const numeric = std.ascii.isDigit(byte) or byte == '+' or byte == '-' or byte == '.';

    if (numeric) {
        if (expression.number_end(source, offset)) |number| {
            return .{ .kind = number.kind, .end = number.reach };
        }
    }

    if (expression.identifier_end(source, offset)) |end| {
        return .{ .kind = .identifier, .end = end };
    }

    return operator_of(source, offset);
}

fn operator_of(source: []const u8, offset: u32) Scanned {
    assert(offset < source.len);

    if (source.len - offset >= 2) {
        if (operators_wide.get(source[offset..][0..2])) |kind| {
            return .{ .kind = kind, .end = offset + 2 };
        }
    }

    if (source[offset] >= 0x80) {
        const width: u32 = if (unicode.decode(source, offset)) |scalar| scalar.width else 1;

        assert(offset + width <= source.len);

        return .{ .kind = .error_token, .end = offset + width };
    }

    const kind: Kind = switch (source[offset]) {
        '!' => .bang,
        '#' => .hash,
        '$' => .dollar,
        '%' => .percent,
        '&' => .ampersand,
        '(' => .paren_open,
        ')' => .paren_close,
        '*' => .star,
        '+' => .plus,
        ',' => .comma,
        '-' => .minus,
        '.' => .dot,
        '/' => .slash,
        ':' => .colon,
        ';' => .semicolon,
        '<' => .less,
        '=' => .equal,
        '>' => .greater,
        '?' => .question,
        '[' => .bracket_open,
        '\\' => .escape,
        ']' => .bracket_close,
        '^' => .caret,
        '|' => .pipe,
        '~' => .tilde,
        else => .error_token,
    };

    assert(kind.is_token());

    return .{ .kind = kind, .end = offset + 1 };
}

fn string_end(source: []const u8, start: u32, quote: u8) u32 {
    assert(start < source.len);
    assert(quote == '"' or quote == '\'');
    assert(source[start] == quote);

    var offset = start + 1;

    while (offset < source.len) {
        const byte = source[offset];

        assert(offset > start);

        if (byte == quote) return offset + 1;
        if (css_newline_width(source, offset) > 0) return offset;

        if (byte == '\\') {
            offset = string_escape_end(source, offset);

            continue;
        }

        offset += 1;
    }

    assert(offset == source.len);

    return offset;
}

fn string_escape_end(source: []const u8, start: u32) u32 {
    assert(start < source.len);
    assert(source[start] == '\\');

    const next = start + 1;
    var offset = next;

    if (next < source.len) {
        const line_break = css_newline_width(source, next);

        if (line_break > 0) {
            offset = next + line_break;
        } else if (std.ascii.isHex(source[next])) {
            const stop: u32 = @intCast(@min(next + escape_digit_max, source.len));

            while (offset < stop) : (offset += 1) {
                if (!std.ascii.isHex(source[offset])) break;
            }

            offset += css_whitespace_width(source, offset);
        } else {
            offset = next + 1;
        }
    }

    assert(offset > start);
    assert(offset <= source.len);

    return offset;
}

fn css_newline_width(source: []const u8, offset: u32) u32 {
    assert(offset <= source.len);

    if (offset == source.len) return 0;

    const width: u32 = switch (source[offset]) {
        '\r' => if (scan.byte_at(source, offset + 1) == '\n') 2 else 1,
        '\n', 0x0c => 1,
        else => 0,
    };

    assert(width <= 2);
    assert(offset + width <= source.len);

    return width;
}

fn css_whitespace_width(source: []const u8, offset: u32) u32 {
    assert(offset <= source.len);

    if (offset == source.len) return 0;

    const line_break = css_newline_width(source, offset);
    if (line_break > 0) return line_break;

    const width: u32 = switch (source[offset]) {
        ' ', '\t' => 1,
        else => 0,
    };

    assert(offset + width <= source.len);

    return width;
}

pub fn url_body_valid(source: []const u8, bounds: struct { end: u32, start: u32 }) bool {
    assert(bounds.start <= bounds.end);
    assert(bounds.end <= source.len);

    var offset = skip_css_whitespace(source, .{ .end = bounds.end, .start = bounds.start });
    if (offset >= bounds.end) return true;

    switch (source[offset]) {
        '"', '\'' => return true,
        else => {},
    }

    while (offset < bounds.end) {
        const byte = source[offset];

        if (css_whitespace_width(source, offset) > 0) {
            offset = skip_css_whitespace(source, .{ .end = bounds.end, .start = offset });

            return offset == bounds.end;
        }

        switch (byte) {
            '"', '\'', '(' => return false,
            '\\' => {
                const next = offset + 1;
                if (next >= bounds.end) return false;
                if (css_newline_width(source, next) > 0) return false;

                offset = @min(string_escape_end(source, offset), bounds.end);

                continue;
            },
            else => if (is_non_printable(byte)) return false,
        }

        offset += 1;
    }

    return true;
}

fn is_cdo_at(source: []const u8, offset: u32) bool {
    assert(offset < source.len);
    assert(source.len <= std.math.maxInt(u32));

    return std.mem.startsWith(u8, source[offset..], "<!--");
}

fn push_cdo(source: []const u8, offset: u32, tokens: *Tokens) error{Truncated}!void {
    assert(offset + 4 <= source.len);
    assert(std.mem.startsWith(u8, source[offset..], "<!--"));

    try tokens.push(source, token_of(.less, .{ .offset = offset, .end = offset + 1 }));
    try tokens.push(source, token_of(.bang, .{ .offset = offset + 1, .end = offset + 2 }));
    try tokens.push(source, token_of(.identifier, .{ .offset = offset + 2, .end = offset + 4 }));
}

fn is_url_open(source: []const u8, bounds: Bounds) bool {
    assert(bounds.end > bounds.offset);
    assert(bounds.end <= source.len);

    if (scan.byte_at(source, bounds.end) != '(') return false;
    return expression.word_is(&.{ .text = source[bounds.offset..bounds.end], .word = "url" });
}

fn scan_url_open(source: []const u8, offset: u32, tokens: *Tokens) error{Truncated}!u32 {
    assert(offset < source.len);
    assert(source[offset] == '(');

    const open_end = offset + 1;
    const limit: u32 = @intCast(source.len);

    assert(open_end <= limit);

    try tokens.push(source, token_of(.paren_open, .{ .offset = offset, .end = open_end }));

    const body_start = skip_css_whitespace(source, .{ .end = limit, .start = open_end });
    if (body_start == limit) return open_end;

    switch (source[body_start]) {
        '"', '\'', ')' => return open_end,
        else => {},
    }

    const reach = bad_url_end(source, body_start);
    const body_end = url_blank_start(source, .{ .end = reach, .offset = body_start });

    assert(body_end > body_start);
    assert(body_end <= reach);

    try tokens.push(source, token_of(.url, .{ .offset = body_start, .end = body_end }));

    return reach;
}

fn url_blank_start(source: []const u8, bounds: Bounds) u32 {
    assert(bounds.offset < bounds.end);
    assert(bounds.end <= source.len);

    var offset = bounds.offset;
    var written = bounds.offset;

    for (bounds.offset..bounds.end) |_| {
        if (offset >= bounds.end) break;

        const width = css_whitespace_width(source, offset);

        if (width > 0) {
            offset += width;

            continue;
        }

        offset = if (expression.escape_starts(source, offset))
            string_escape_end(source, offset)
        else
            offset + 1;

        written = offset;
    }

    assert(written > bounds.offset);
    assert(written <= bounds.end);

    return written;
}

fn bad_url_end(source: []const u8, start: u32) u32 {
    assert(start < source.len);
    assert(source.len <= std.math.maxInt(u32));

    var offset = start;

    while (offset < source.len) {
        const byte = source[offset];
        if (byte == ')') break;

        if (byte == '\\') {
            const next = offset + 1;

            if (next < source.len) {
                if (css_newline_width(source, next) == 0) {
                    offset = string_escape_end(source, offset);

                    continue;
                }
            }
        }

        offset += 1;
    }

    assert(offset > start);
    assert(offset <= source.len);

    return offset;
}

fn skip_css_whitespace(source: []const u8, bounds: struct { end: u32, start: u32 }) u32 {
    assert(bounds.start <= bounds.end);
    assert(bounds.end <= source.len);

    var offset = bounds.start;

    while (offset < bounds.end) {
        const width = css_whitespace_width(source, offset);
        if (width == 0) break;

        offset += width;
    }

    assert(offset >= bounds.start);
    assert(offset <= bounds.end);

    return offset;
}

fn is_non_printable(byte: u8) bool {
    if (byte <= 0x08) return true;
    if (byte == 0x0b) return true;
    if (byte == 0x7f) return true;
    if (byte >= 0x0e) return byte <= 0x1f;
    return false;
}

fn comment_end(source: []const u8, start: u32) u32 {
    assert(start + 2 <= source.len);
    assert(source[start] == '/');
    assert(source[start + 1] == '*');

    const end: u32 = if (std.mem.findPos(u8, source, start + 2, "*/")) |close|
        @intCast(close + 2)
    else
        @intCast(source.len);

    assert(end >= start + 2);
    assert(end <= source.len);

    return end;
}

fn expect_spans(source: []const u8, expected: []const Expected) !void {
    assert(source.len <= std.math.maxInt(u32));

    var lexed: Lexed = try .init(.css, source);
    defer lexed.deinit();

    try std.testing.expectEqual(expected.len, lexed.tokens.count());

    for (expected, lexed.tokens.slice()) |span, token| {
        try std.testing.expectEqual(span.kind, token.exact_kind(Kind).?);
        try std.testing.expectEqual(span.kind.token_kind(), token.kind);
        try std.testing.expectEqualStrings(span.text, token.text(source));
    }
}

fn expect_span_at(source: []const u8, index: u32, expected: Expected) !void {
    assert(source.len <= std.math.maxInt(u32));
    assert(index < std.math.maxInt(u32));
    assert(expected.text.len > 0);

    var lexed: Lexed = try .init(.css, source);
    defer lexed.deinit();

    try lexed.expect_kind_at(index, expected.kind.token_kind());
    try std.testing.expectEqual(expected.kind, lexed.token(index).exact_kind(Kind).?);
    try std.testing.expectEqualStrings(expected.text, lexed.text_at(index));
}

fn expect_in_bounds(lexed: *const Lexed) !void {
    var end_previous: u32 = 0;

    for (lexed.tokens.slice()) |token| {
        try std.testing.expect(token.end() <= lexed.source.len);
        try std.testing.expect(token.offset >= end_previous);
        try std.testing.expect(token.exact_kind(Kind) != null);

        end_previous = token.end();
    }
}

test "a declaration lexes to a name a colon a value and a semicolon" {
    try expect_spans("color: red;", &.{
        .{ .kind = .identifier, .text = "color" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .identifier, .text = "red" },
        .{ .kind = .semicolon, .text = ";" },
    });
}

test "a hyphenated property stays one name" {
    const name: Expected = .{ .kind = .identifier, .text = "background-color" };

    try expect_span_at("background-color: blue;", 0, name);
}

test "an at rule splits its mark from its name" {
    try expect_spans("@media print {}", &.{
        .{ .kind = .at, .text = "@" },
        .{ .kind = .identifier, .text = "media" },
        .{ .kind = .identifier, .text = "print" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .brace_close, .text = "}" },
    });
}

test "a rule body opens and closes a block" {
    var lexed: Lexed = try .init(.css, "a { b: c }");
    defer lexed.deinit();

    const kinds = [_]Token.Kind{
        .identifier,
        .block_start,
        .identifier,
        .{ .punctuation = .colon },
        .identifier,
        .block_end,
    };

    try std.testing.expectEqual(kinds.len, lexed.tokens.count());

    for (kinds, lexed.tokens.slice()) |kind, token| {
        try std.testing.expectEqual(kind, token.kind);
    }
}

test "a comment is one token and an unterminated one runs to the end" {
    const closed: Expected = .{ .kind = .comment, .text = "/* note */" };
    const open: Expected = .{ .kind = .comment, .text = "/* open" };

    try expect_span_at("/* note */ a {}", 0, closed);
    try expect_span_at("/* open", 0, open);
}

test "front matter at the start of the file is one comment" {
    const block = "---\nlayout: \"x\n/* y\n---";
    const front_matter: Expected = .{ .kind = .comment, .text = block };
    const marked = scan.byte_order_mark ++ block ++ "\na{}";
    const name: Expected = .{ .kind = .identifier, .text = "a" };

    try expect_span_at(block ++ "\na{}", 0, front_matter);
    try expect_span_at(block ++ "\na{}", 1, name);
    try expect_span_at(marked, 0, front_matter);
    try expect_span_at(marked, 1, name);
    try expect_span_at("a{}\n---\n---\n", 3, .{ .kind = .identifier, .text = "---" });
    try expect_span_at("---\nb---\na{}", 0, .{ .kind = .identifier, .text = "---" });
}

test "a string keeps its quotes and spans its lines" {
    const double: Expected = .{ .kind = .text, .text = "\"a b\"" };
    const single: Expected = .{ .kind = .text, .text = "'a b'" };

    try expect_span_at("content: \"a b\";", 2, double);
    try expect_span_at("content: 'a b';", 2, single);
}

test "a string ends before an unescaped newline and continues across an escaped one" {
    try expect_spans("a{b:'x\ny'}", &.{
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .text, .text = "'x" },
        .{ .kind = .identifier, .text = "y" },
        .{ .kind = .text, .text = "'}" },
    });

    try expect_span_at("a{b:'x\r\ny'}", 4, .{ .kind = .text, .text = "'x" });
    try expect_span_at("a{b:'x\ry'}", 4, .{ .kind = .text, .text = "'x" });
    try expect_span_at("a{b:'x\x0cy'}", 4, .{ .kind = .text, .text = "'x" });
    try expect_span_at("a{b:'x\\\\\ny'}", 4, .{ .kind = .text, .text = "'x\\\\" });
    try expect_span_at("a{b:'x\\\ny'}", 4, .{ .kind = .text, .text = "'x\\\ny'" });
    try expect_span_at("a{b:'x\\\r\ny'}", 4, .{ .kind = .text, .text = "'x\\\r\ny'" });
    try expect_span_at("a{b:'x\\\ry'}", 4, .{ .kind = .text, .text = "'x\\\ry'" });
    try expect_span_at("a{b:'x\\\x0cy'}", 4, .{ .kind = .text, .text = "'x\\\x0cy'" });
    try expect_span_at("a{b:'x\\\\\\\ny'}", 4, .{ .kind = .text, .text = "'x\\\\\\\ny'" });
    try expect_span_at("a{b:\"\\41\ny\"}", 4, .{ .kind = .text, .text = "\"\\41\ny\"" });
    try expect_span_at("a{b:\"\\41\n\ny\"}", 4, .{ .kind = .text, .text = "\"\\41\n" });
}

test "a dimension splits its number from its unit" {
    try expect_spans("a{b:10px}", &.{
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .number, .text = "10" },
        .{ .kind = .unit, .text = "px" },
        .{ .kind = .brace_close, .text = "}" },
    });

    try expect_span_at("a{b:100%}", 5, .{ .kind = .unit, .text = "%" });
    try expect_span_at("a{b:1.5em}", 4, .{ .kind = .float, .text = "1.5" });
    try expect_span_at("a{b:1.5em}", 5, .{ .kind = .unit, .text = "em" });
}

test "a signed exponent belongs to its number" {
    try expect_span_at("a{b:1e+3px}", 4, .{ .kind = .float, .text = "1e+3" });
    try expect_span_at("a{b:1e+3px}", 5, .{ .kind = .unit, .text = "px" });
    try expect_span_at("a{b:1E-3px}", 4, .{ .kind = .float, .text = "1E-3" });
    try expect_span_at("a{b:1e+px}", 4, .{ .kind = .number, .text = "1" });
}

test "a signed number joins its sign and a spaced sign does not" {
    try expect_span_at("a{b:-50%}", 4, .{ .kind = .number, .text = "-50" });
    try expect_span_at("a{b:+1em}", 4, .{ .kind = .number, .text = "+1" });
    try expect_span_at("a{b:1 - 2}", 5, .{ .kind = .minus, .text = "-" });
}

test "a unit a plain value outruns stays an identifier" {
    try expect_spans("a{b:12px/1.5}", &.{
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .number, .text = "12" },
        .{ .kind = .identifier, .text = "px" },
        .{ .kind = .slash, .text = "/" },
        .{ .kind = .float, .text = "1.5" },
        .{ .kind = .brace_close, .text = "}" },
    });
}

test "the selector marks carry their own kinds" {
    const expected = [_]Kind{
        .identifier,
        .colon_colon,
        .identifier,
        .dot,
        .identifier,
        .hash,
        .identifier,
        .bracket_open,
        .identifier,
        .tilde_equal,
        .identifier,
        .bracket_close,
        .brace_open,
        .brace_close,
    };

    var lexed: Lexed = try .init(.css, "a::b .c#d[e~=f]{}");
    defer lexed.deinit();

    try std.testing.expectEqual(expected.len, lexed.tokens.count());

    for (expected, lexed.tokens.slice()) |wanted, held| {
        try std.testing.expectEqual(wanted, held.exact_kind(Kind).?);
    }
}

test "an escape is part of the name it stands in" {
    try expect_spans(".d\\:e{}", &.{
        .{ .kind = .dot, .text = "." },
        .{ .kind = .identifier, .text = "d\\:e" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .brace_close, .text = "}" },
    });

    try expect_spans(".a\\41\nb{}", &.{
        .{ .kind = .dot, .text = "." },
        .{ .kind = .identifier, .text = "a\\41\nb" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .brace_close, .text = "}" },
    });

    try expect_spans(".a\\41\r\nb{}", &.{
        .{ .kind = .dot, .text = "." },
        .{ .kind = .identifier, .text = "a\\41\r\nb" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .brace_close, .text = "}" },
    });

    try expect_spans(".a\\41\u{00a0}b{}", &.{
        .{ .kind = .dot, .text = "." },
        .{ .kind = .identifier, .text = "a\\41" },
        .{ .kind = .error_token, .text = "\u{00a0}" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .brace_close, .text = "}" },
    });

    try expect_spans(".a\\41\u{3000}b{}", &.{
        .{ .kind = .dot, .text = "." },
        .{ .kind = .identifier, .text = "a\\41" },
        .{ .kind = .error_token, .text = "\u{3000}" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .brace_close, .text = "}" },
    });

    try expect_spans("@-\\61 b -\\-x \\31 0", &.{
        .{ .kind = .at, .text = "@" },
        .{ .kind = .identifier, .text = "-\\61 b" },
        .{ .kind = .identifier, .text = "-\\-x" },
        .{ .kind = .identifier, .text = "\\31 0" },
    });

    try expect_spans("a\\\nb -\\\n", &.{
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .escape, .text = "\\" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .minus, .text = "-" },
        .{ .kind = .escape, .text = "\\" },
    });
}

test "every operator reaches its kind" {
    const cases = [_]Expected{
        .{ .kind = .colon_colon, .text = "::" },
        .{ .kind = .dollar_equal, .text = "$=" },
        .{ .kind = .star_equal, .text = "*=" },
        .{ .kind = .caret_equal, .text = "^=" },
        .{ .kind = .bar_equal, .text = "|=" },
        .{ .kind = .tilde_equal, .text = "~=" },
        .{ .kind = .bang, .text = "!" },
        .{ .kind = .hash, .text = "#" },
        .{ .kind = .dollar, .text = "$" },
        .{ .kind = .percent, .text = "%" },
        .{ .kind = .ampersand, .text = "&" },
        .{ .kind = .paren_open, .text = "(" },
        .{ .kind = .paren_close, .text = ")" },
        .{ .kind = .star, .text = "*" },
        .{ .kind = .plus, .text = "+" },
        .{ .kind = .comma, .text = "," },
        .{ .kind = .minus, .text = "-" },
        .{ .kind = .dot, .text = "." },
        .{ .kind = .slash, .text = "/" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .semicolon, .text = ";" },
        .{ .kind = .less, .text = "<" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .greater, .text = ">" },
        .{ .kind = .question, .text = "?" },
        .{ .kind = .bracket_open, .text = "[" },
        .{ .kind = .bracket_close, .text = "]" },
        .{ .kind = .caret, .text = "^" },
        .{ .kind = .pipe, .text = "|" },
        .{ .kind = .tilde, .text = "~" },
    };

    for (cases) |case| {
        const scanned = operator_of(case.text, 0);

        try std.testing.expectEqual(case.kind, scanned.kind);
        try std.testing.expectEqual(case.text.len, scanned.end);
    }
}

test "a brace is a block kind at any depth and a stray closer is still one" {
    const opens: [72][3]u8 = @splat("a {".*);
    var lexed: Lexed = try .init(.css, std.mem.asBytes(&opens));
    defer lexed.deinit();

    try std.testing.expectEqual(72, lexed.count_of(.block_start));
    try expect_span_at("}", 0, .{ .kind = .brace_close, .text = "}" });
}

test "a selector keeps its marks apart from its name" {
    var lexed: Lexed = try .init(.css, ".card > #main a:hover {}");
    defer lexed.deinit();

    const texts = [_][]const u8{ ".", "card", ">", "#", "main", "a", ":", "hover", "{", "}" };

    try std.testing.expectEqual(texts.len, lexed.tokens.count());

    for (texts, lexed.tokens.slice()) |text, token| {
        try std.testing.expectEqualStrings(text, token.text(lexed.source));
    }
}

test "a non ascii name decodes and a malformed byte stands alone" {
    try expect_spans("caf\u{e9}: \u{2192};", &.{
        .{ .kind = .identifier, .text = "caf\u{e9}" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .identifier, .text = "\u{2192}" },
        .{ .kind = .semicolon, .text = ";" },
    });

    try expect_spans("\xff\xfe a", &.{
        .{ .kind = .error_token, .text = "\xff" },
        .{ .kind = .error_token, .text = "\xfe" },
        .{ .kind = .identifier, .text = "a" },
    });
}

test "byte soup lexes in bounds and stably" {
    const alphabet = "{}:;/*\"'@.#-abc123 \n";
    var prng: PRNG = .init(0x7F4A_7C15_9E37_79B9);
    var buffer: [128]u8 = undefined;

    for (0..256) |_| {
        const source = buffer[0..prng.int_inclusive(u32, buffer.len - 1)];

        for (source) |*byte| {
            byte.* = alphabet[prng.index(alphabet.len)];
        }

        var first: Lexed = try .init(.css, source);
        defer first.deinit();

        var again: Lexed = try .init(.css, source);
        defer again.deinit();

        try std.testing.expectEqualSlices(Token, first.tokens.slice(), again.tokens.slice());
        try expect_in_bounds(&first);
    }
}

test "the lexer holds its invariants on awkward sources" {
    const sources = [_][]const u8{
        "",
        "\n",
        "{",
        "}",
        "@",
        "@media",
        "/*",
        "\"open",
        "a{b:c}",
        "\xef\xbb\xbfa {}",
        "\xff\xfe not utf eight",
        "-",
        "--custom-property: 1;",
        "\\",
        "1.",
        ".5em",
    };

    for (sources) |source| {
        var lexed: Lexed = try .init(.css, source);
        defer lexed.deinit();

        try expect_in_bounds(&lexed);
    }
}

test "html comment open and bad url bodies stay lexically bounded" {
    try expect_spans("<!-- a{b:c} -->", &.{
        .{ .kind = .less, .text = "<" },
        .{ .kind = .bang, .text = "!" },
        .{ .kind = .identifier, .text = "--" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .identifier, .text = "c" },
        .{ .kind = .brace_close, .text = "}" },
        .{ .kind = .identifier, .text = "--" },
        .{ .kind = .greater, .text = ">" },
    });

    try expect_spans("a{b:url(a'b)} c{d:e}", &.{
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .identifier, .text = "url" },
        .{ .kind = .paren_open, .text = "(" },
        .{ .kind = .url, .text = "a'b" },
        .{ .kind = .paren_close, .text = ")" },
        .{ .kind = .brace_close, .text = "}" },
        .{ .kind = .identifier, .text = "c" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "d" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .identifier, .text = "e" },
        .{ .kind = .brace_close, .text = "}" },
    });

    try expect_spans("a{b:url(a(b)} c{d:e}", &.{
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .identifier, .text = "url" },
        .{ .kind = .paren_open, .text = "(" },
        .{ .kind = .url, .text = "a(b" },
        .{ .kind = .paren_close, .text = ")" },
        .{ .kind = .brace_close, .text = "}" },
        .{ .kind = .identifier, .text = "c" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "d" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .identifier, .text = "e" },
        .{ .kind = .brace_close, .text = "}" },
    });

    try expect_spans("url( a/*b*/[c ) u\\72l(//d;e{f) URL('g') url( )", &.{
        .{ .kind = .identifier, .text = "url" },
        .{ .kind = .paren_open, .text = "(" },
        .{ .kind = .url, .text = "a/*b*/[c" },
        .{ .kind = .paren_close, .text = ")" },
        .{ .kind = .identifier, .text = "u\\72l" },
        .{ .kind = .paren_open, .text = "(" },
        .{ .kind = .url, .text = "//d;e{f" },
        .{ .kind = .paren_close, .text = ")" },
        .{ .kind = .identifier, .text = "URL" },
        .{ .kind = .paren_open, .text = "(" },
        .{ .kind = .text, .text = "'g'" },
        .{ .kind = .paren_close, .text = ")" },
        .{ .kind = .identifier, .text = "url" },
        .{ .kind = .paren_open, .text = "(" },
        .{ .kind = .paren_close, .text = ")" },
    });

    try std.testing.expect(url_body_valid("foo.png", .{ .end = 7, .start = 0 }));

    try std.testing.expect(
        url_body_valid("  https://example.com/a.png  ", .{ .end = 29, .start = 0 }),
    );

    try std.testing.expect(url_body_valid("a\\ b.png", .{ .end = 8, .start = 0 }));
    try std.testing.expect(!url_body_valid("x y", .{ .end = 3, .start = 0 }));
    try std.testing.expect(!url_body_valid("a'b", .{ .end = 3, .start = 0 }));
    try std.testing.expect(!url_body_valid("a\"b", .{ .end = 3, .start = 0 }));
    try std.testing.expect(!url_body_valid("a(b", .{ .end = 3, .start = 0 }));
    try std.testing.expect(!url_body_valid("a\x01b", .{ .end = 3, .start = 0 }));
}

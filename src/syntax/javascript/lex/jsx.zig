const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../kind.zig").Kind;
const lex = @import("../lex.zig");
const unicode = @import("../../../text.zig").unicode;
const Lexer = lex.Lexer;
const Mode = lex.Mode;

const Text = struct {
    end: u32,
    kept: bool,
};

const ArrowStart = struct {
    angle: u32,
    from: u32,
};

const WordQuery = struct {
    source: []const u8,
    word: []const u8,
};

const angle_step_max: u32 = 1 << 14;
const entity_length_max: u32 = 33;

pub fn tag_step(lexer: *Lexer, mode: Mode) error{Truncated}!void {
    assert(mode == .jsx_opening or mode == .jsx_closing);
    assert(lexer.top().mode == mode);

    const source = lexer.source;

    blanks(lexer);

    if (lexer.offset >= source.len) return;

    const offset = lexer.offset;
    const byte = source[offset];

    if (try comment(lexer)) return;

    if (byte == '/') {
        if (mode == .jsx_opening) {
            const after = trivia_end(source, offset + 1, lexer.dialect.typed());

            if (byte_at(source, after) == '>') {
                try lexer.push(.jsx_tag_end_self, after + 1);
                lexer.close();

                return;
            }
        }
    }

    if (byte == '<') {
        if (lexer.previous == .equal) {
            try lexer.push(.jsx_tag_start, offset + 1);

            return lexer.open(.jsx_opening);
        }

        if (mode == .jsx_opening) {
            if (lexer.dialect.typed()) {
                if (lexer.previous == .identifier) {
                    try lexer.push(.less, offset + 1);
                    try lexer.open(.jsx_type_arguments);
                    lexer.top().angle_depth = 1;

                    return;
                }
            }
        }
    }

    if (try tag_angle(lexer, byte)) return;

    if (byte == '>') {
        try lexer.push(.jsx_tag_end, offset + 1);
        lexer.close();

        if (mode == .jsx_closing) return;
        return lexer.open(.jsx_children);
    }

    if (byte == '{') {
        try lexer.push(.brace_open, offset + 1);

        return lexer.open(.jsx_expression);
    }

    return tag_atom(lexer, byte);
}

fn tag_angle(lexer: *Lexer, byte: u8) error{Truncated}!bool {
    const frame = lexer.top();
    const end = lexer.offset + 1;

    assert(lexer.offset < lexer.source.len);
    assert(byte == lexer.source[lexer.offset]);

    if (byte == '<') {
        if (frame.depth == std.math.maxInt(u16)) return error.Truncated;

        frame.depth += 1;

        try lexer.push(.less, end);

        return true;
    }

    if (byte != '>') return false;
    if (frame.depth == 0) return false;

    frame.depth -= 1;

    try lexer.push(.greater, end);

    return true;
}

fn tag_atom(lexer: *Lexer, byte: u8) error{Truncated}!void {
    assert(lexer.offset < lexer.source.len);
    assert(byte == lexer.source[lexer.offset]);

    const source = lexer.source;
    const offset = lexer.offset;
    const quoted = byte == '"' or byte == '\'';

    assert(offset < source.len);

    if (quoted) {
        const end = string_end(source, offset);
        const closed = end > offset + 1 and source[end - 1] == byte;

        return lexer.push(if (closed) .string else .error_token, end);
    }

    if (is_name_start_at(source, offset)) {
        const allow_hyphen = !(lexer.dialect.is_tsx() and lexer.previous == .dot);
        return lexer.push(.identifier, name_end(source, offset, allow_hyphen));
    }

    const kind: Kind = switch (byte) {
        ',' => .comma,
        '.' => .dot,
        ':' => .colon,
        '=' => .equal,
        else => .error_token,
    };

    const multibyte_error = kind == .error_token and byte >= 0x80;

    const width: u32 = if (multibyte_error)
        if (unicode.decode(source, offset)) |scalar| scalar.width else 1
    else
        1;

    try lexer.push(kind, offset + width);

    if (kind == .error_token) lexer.close();
}

pub fn children_step(lexer: *Lexer) error{Truncated}!void {
    const source = lexer.source;
    const offset = lexer.offset;

    assert(lexer.top().mode == .jsx_children);
    assert(offset < source.len);

    const byte = source[offset];

    if (byte == '<') return children_tag(lexer);

    if (byte == '{') {
        try lexer.push(.brace_open, offset + 1);

        return lexer.open(.jsx_expression);
    }

    if (byte == '&') {
        if (entity_end(source, offset)) |end| return lexer.push(.jsx_entity, end);
    }

    return children_text(lexer);
}

fn children_tag(lexer: *Lexer) error{Truncated}!void {
    const source = lexer.source;
    const offset = lexer.offset;

    assert(lexer.top().mode == .jsx_children);
    assert(source[offset] == '<');

    if (byte_at(source, offset + 1) == '/') {
        const after_slash = byte_at(source, offset + 2);
        const is_comment = after_slash == '/' or after_slash == '*';

        if (!is_comment) {
            try lexer.push(.jsx_tag_start_close, offset + 2);
            lexer.close();

            return lexer.open(.jsx_closing);
        }
    }

    if (!lexer.dialect.is_tsx()) {
        const after = trivia_end(source, offset + 1, false);

        if (byte_at(source, after) == '/') {
            const after_slash = byte_at(source, after + 1);
            const is_comment = after_slash == '/' or after_slash == '*';

            if (!is_comment) {
                try lexer.push(.jsx_tag_start_close, after + 1);
                lexer.close();

                return lexer.open(.jsx_closing);
            }
        }
    }

    try lexer.push(.jsx_tag_start, offset + 1);

    return lexer.open(.jsx_opening);
}

fn children_text(lexer: *Lexer) error{Truncated}!void {
    const source = lexer.source;
    const offset = lexer.offset;
    const text = text_end(source, offset);

    assert(offset < source.len);

    if (text.end == offset) {
        const kind: Kind = if (source[offset] == '<') .jsx_chars else .error_token;
        return lexer.push(kind, offset + 1);
    }

    if (!text.kept) {
        lexer.offset = text.end;

        return;
    }

    return lexer.push(.jsx_chars, text.end);
}

fn blanks(lexer: *Lexer) void {
    const source = lexer.source;
    const typed = lexer.dialect.typed();

    while (lexer.offset < source.len) {
        const width = lex.whitespace_width(source, lexer.offset, typed);
        if (width == 0) break;

        lexer.offset += width;
    }

    assert(lexer.offset <= source.len);
}

fn comment(lexer: *Lexer) error{Truncated}!bool {
    const source = lexer.source;
    const offset = lexer.offset;

    assert(offset < source.len);

    if (source[offset] != '/') return false;
    if (offset + 1 >= source.len) return false;

    const next = source[offset + 1];

    if (next == '/') {
        try lexer.push(.comment, line_end(source, offset));

        return true;
    }

    if (next != '*') return false;

    if (block_end(source, offset)) |end| {
        try lexer.push(.comment, end);
    } else {
        try lexer.push_coarse(.error_token, .comment, @intCast(source.len));
    }

    return true;
}

pub fn opens_at(
    source: []const u8,
    offset: u32,
    options: struct { previous: ?Kind, typed: bool },
) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(offset <= source.len);
    if (options.previous) |held| assert(held != .comment);

    const previous = options.previous;
    const typed = options.typed;
    if (byte_at(source, offset) != '<') return false;

    const name = trivia_end(source, offset + 1, typed);
    const next = byte_at(source, name) orelse return false;

    if (next != '>') {
        if (!is_name_start_at(source, name)) return false;
    }

    if (previous) |kind| {
        if (holds_a_value(kind)) return false;
    }

    if (next == '>') return true;
    if (!typed) return true;
    return !generic_arrow_at(source, .{ .angle = offset, .from = name });
}

pub fn looks_like_tag(source: []const u8, offset: u32, typed: bool) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(offset < source.len);

    if (source[offset] != '<') return false;

    var cursor = trivia_end(source, offset + 1, typed);
    const first = byte_at(source, cursor) orelse return false;
    if (first == '>') return true;
    if (!is_name_start_at(source, cursor)) return false;

    cursor = name_end(source, cursor, true);

    for (0..angle_step_max) |_| {
        cursor = trivia_end(source, cursor, typed);

        const byte = byte_at(source, cursor) orelse return false;
        if (byte == '>') return true;

        if (byte == '/') {
            const after = trivia_end(source, cursor + 1, typed);
            return byte_at(source, after) == '>';
        }

        const member_separator = byte == '.' or byte == ':';

        if (member_separator) {
            cursor = trivia_end(source, cursor + 1, typed);

            if (!is_name_start_at(source, cursor)) return false;

            cursor = name_end(source, cursor, true);

            continue;
        }

        const typed_angles = byte == '<' and typed;

        if (typed_angles) {
            cursor = angles_end(source, cursor) orelse return false;

            continue;
        }

        if (byte == '{') {
            cursor = braces_end(source, cursor);

            continue;
        }

        if (is_name_start_at(source, cursor)) {
            cursor = attribute_end(source, cursor, typed) orelse return false;

            continue;
        }

        return false;
    }

    return false;
}

fn attribute_end(source: []const u8, from: u32, typed: bool) ?u32 {
    assert(from < source.len);
    assert(is_name_start_at(source, from));

    var cursor = name_end(source, from, true);

    if (byte_at(source, cursor) == ':') {
        cursor += 1;

        if (!is_name_start_at(source, cursor)) return null;

        cursor = name_end(source, cursor, true);
    }

    const after_name = trivia_end(source, cursor, typed);
    if (byte_at(source, after_name) != '=') return after_name;

    const value = trivia_end(source, after_name + 1, typed);
    const lead = byte_at(source, value) orelse return null;
    if (lead == '"') return string_end(source, value);
    if (lead == '\'') return string_end(source, value);
    if (lead == '{') return braces_end(source, value);

    if (lead == '<') {
        const end = value + 1;

        assert(end <= source.len);

        return end;
    }

    return null;
}

fn trivia_end(source: []const u8, from: u32, typed: bool) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(from < std.math.maxInt(u32));

    const limit: u32 = @intCast(source.len);
    var offset = from;

    assert(from <= limit);

    for (0..angle_step_max) |_| {
        assert(offset <= limit);

        if (offset >= limit) return limit;

        const width = lex.whitespace_width(source, offset, typed);

        if (width > 0) {
            offset += width;

            continue;
        }

        if (source[offset] != '/') break;

        const next = byte_at(source, offset + 1) orelse break;

        if (next == '/') {
            offset = line_end(source, offset);
        } else if (next == '*') {
            offset = block_end(source, offset) orelse limit;
        } else {
            break;
        }
    }

    assert(offset >= from);
    assert(offset <= limit);

    return offset;
}

fn byte_at(source: []const u8, offset: u32) ?u8 {
    assert(source.len <= std.math.maxInt(u32));

    if (offset >= source.len) return null;
    return source[offset];
}

fn is_blank(byte: u8) bool {
    if (byte > ' ') return false;

    const result = switch (byte) {
        '\t', '\n', 0x0b, 0x0c, '\r', ' ' => true,
        else => false,
    };

    if (result) assert(!std.ascii.isAlphanumeric(byte));

    return result;
}

fn is_name_start_at(source: []const u8, offset: u32) bool {
    assert(source.len <= std.math.maxInt(u32));

    if (offset >= source.len) return false;

    const byte = source[offset];
    if (byte < 0x80) return std.ascii.isAlphabetic(byte) or byte == '$' or byte == '_';

    const scalar = unicode.decode(source, offset) orelse return false;
    return unicode.is_id_start(scalar.value);
}

fn is_name_byte(byte: u8) bool {
    if (!std.ascii.isAscii(byte)) return false;

    const result = std.ascii.isAlphanumeric(byte) or byte == '$' or byte == '-' or byte == '_';

    if (result) assert(!is_blank(byte));

    return result;
}

fn holds_a_value(kind: Kind) bool {
    if (!kind.is_token()) return false;

    const result = switch (kind) {
        .bracket_close, .false_keyword, .identifier, .jsx_tag_end => true,
        .jsx_tag_end_self, .minus_minus, .null_keyword, .number, .paren_close => true,
        .plus_plus, .private_identifier, .regex, .string, .super_keyword => true,
        .template_chars, .template_end, .this_keyword, .true_keyword => true,
        .undefined_keyword => true,
        else => false,
    };

    if (result) assert(kind.is_token());
    if (result) assert(kind != .comment);

    return result;
}

fn entity_end(source: []const u8, from: u32) ?u32 {
    assert(from < source.len);
    assert(source[from] == '&');

    const limit: u32 = @intCast(source.len);
    const stop = @min(limit, from + entity_length_max);
    var offset = from + 1;

    if (byte_at(source, offset) == '#') {
        offset += 1;

        const hexadecimal = byte_at(source, offset) == 'x' or byte_at(source, offset) == 'X';

        if (hexadecimal) offset += 1;

        const start = offset;

        while (offset < stop) : (offset += 1) {
            const byte = source[offset];
            const held = if (hexadecimal) std.ascii.isHex(byte) else std.ascii.isDigit(byte);
            if (!held) break;
        }

        const width = offset -| start;
        const room: u32 = if (hexadecimal) 6 else 5;

        if (width == 0) return null;
        if (width > room) return null;
        if (byte_at(source, offset) != ';') return null;
        assert(source[offset] == ';');

        return offset + 1;
    }

    const start = offset;

    while (offset < stop) : (offset += 1) {
        if (!std.ascii.isAlphabetic(source[offset])) break;
    }

    const width = offset - start;
    if (width == 0) return null;
    if (width > 30) return null;
    if (byte_at(source, offset) != ';') return null;
    assert(source[offset] == ';');

    return offset + 1;
}

fn text_end(source: []const u8, from: u32) Text {
    assert(source.len <= std.math.maxInt(u32));
    assert(from < std.math.maxInt(u32));

    const limit: u32 = @intCast(source.len);
    var offset = from;
    var at_newline = false;
    var saw_text = false;

    assert(from <= limit);

    while (offset < limit) : (offset += 1) {
        const byte = source[offset];
        if (byte == '<') break;
        if (byte == '{') break;
        if (byte == '>') break;
        if (byte == '}') break;

        if (byte == '&') {
            if (entity_end(source, offset) != null) break;
        }

        if (byte == '\n') {
            at_newline = true;
        } else {
            at_newline = at_newline and is_blank(byte);

            if (!at_newline) saw_text = true;
        }
    }

    assert(offset <= limit);

    return .{ .end = offset, .kept = saw_text };
}

fn line_end(source: []const u8, from: u32) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(from < std.math.maxInt(u32));

    const limit: u32 = @intCast(source.len);
    var offset = from + 2;

    assert(from + 1 < limit);

    while (offset < limit) : (offset += 1) {
        const byte = source[offset];
        if (byte == '\n') break;
        if (byte == '\r') break;

        if (byte >= 0x80) {
            if (unicode.decode(source, offset)) |scalar| {
                if (unicode.is_line_terminator(scalar.value)) break;
            }
        }
    }

    assert(offset <= limit);

    return offset;
}

fn block_end(source: []const u8, from: u32) ?u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(from < std.math.maxInt(u32));

    const limit: u32 = @intCast(source.len);
    var offset = from + 2;

    assert(from + 1 < limit);

    while (offset < limit) : (offset += 1) {
        if (source[offset] == '*') {
            if (byte_at(source, offset + 1) == '/') {
                assert(source[offset + 1] == '/');

                return @min(offset + 2, limit);
            }
        }
    }

    return null;
}

fn name_end(source: []const u8, from: u32, allow_hyphen: bool) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(from < source.len);
    assert(is_name_start_at(source, from));

    const limit: u32 = @intCast(source.len);
    var offset = from;

    while (offset < limit) {
        const byte = source[offset];

        if (byte < 0x80) {
            const part = std.ascii.isAlphanumeric(byte) or
                byte == '$' or
                byte == '_' or
                (allow_hyphen and byte == '-');

            if (!part) break;

            offset += 1;

            continue;
        }

        const scalar = unicode.decode(source, offset) orelse break;
        const part = unicode.is_id_continue(scalar.value) or
            scalar.value == 0x200c or
            scalar.value == 0x200d;

        if (!part) break;

        offset += scalar.width;
    }

    assert(offset > from);
    assert(offset <= limit);

    return offset;
}

fn generic_arrow_at(source: []const u8, start: ArrowStart) bool {
    assert(start.from < source.len);
    assert(source[start.angle] == '<');
    assert(is_name_start_at(source, start.from));

    var name = start.from;

    if (word_at(&.{ .source = source, .word = "const" }, name)) {
        name = trivia_end(source, name_end(source, name, true), true);

        if (!is_name_start_at(source, name)) return false;
    }

    const third = trivia_end(source, name_end(source, name, true), true);
    const byte = byte_at(source, third) orelse return false;
    if (byte == ',') return true;
    if (byte == '=') return true;
    if (!word_at(&.{ .source = source, .word = "extends" }, third)) return false;

    const fourth = trivia_end(source, name_end(source, third, true), true);
    const after = byte_at(source, fourth) orelse return false;

    return after != '=' and after != '>' and after != '/';
}

pub fn arrow_after_angles(source: []const u8, from: u32, typed: bool) bool {
    assert(from < source.len);
    assert(source[from] == '<');

    const after = parameters_end(source, from, typed) orelse return false;
    if (byte_at(source, after) == ':') return typed;
    return std.mem.startsWith(u8, source[after..], "=>");
}

pub fn function_type_at(source: []const u8, from: u32) bool {
    assert(from < source.len);
    assert(source[from] == '<');

    const after = parameters_end(source, from, true) orelse return false;
    return std.mem.startsWith(u8, source[after..], "=>");
}

fn parameters_end(source: []const u8, from: u32, typed: bool) ?u32 {
    assert(from < source.len);
    assert(source[from] == '<');

    const angles = angles_end(source, from) orelse return null;
    const open = trivia_end(source, angles, typed);
    if (byte_at(source, open) != '(') return null;

    const close = parens_end(source, open) orelse return null;
    const after = trivia_end(source, close, typed);

    assert(after > from);
    assert(after <= source.len);

    return after;
}

fn angles_end(source: []const u8, from: u32) ?u32 {
    assert(source[from] == '<');

    const limit: u32 = @intCast(source.len);
    var depth: u32 = 0;
    var offset = from;

    assert(from < limit);

    for (0..angle_step_max) |_| {
        if (offset >= limit) return null;

        const byte = source[offset];
        if (byte == ';') return null;
        if (byte == '}') return null;

        if (byte == '=') {
            if (byte_at(source, offset + 1) == '>') {
                offset += 2;

                continue;
            }
        }

        if (byte == '{') {
            offset = braces_end(source, offset);

            continue;
        }

        if (is_quote(byte)) {
            offset = string_end(source, offset);

            continue;
        }

        if (byte == '<') depth += 1;

        if (byte == '>') {
            assert(depth > 0);

            depth -= 1;

            if (depth == 0) {
                assert(source[offset] == '>');

                return offset + 1;
            }
        }

        offset += 1;
    }

    return null;
}

fn braces_end(source: []const u8, from: u32) u32 {
    assert(source[from] == '{');

    const limit: u32 = @intCast(source.len);
    var depth: u32 = 0;
    var offset = from;

    assert(from < limit);

    for (0..angle_step_max) |_| {
        if (offset >= limit) return limit;

        const byte = source[offset];

        if (is_quote(byte)) {
            offset = string_end(source, offset);

            continue;
        }

        if (byte == '{') depth += 1;

        if (byte == '}') {
            assert(depth > 0);

            depth -= 1;

            if (depth == 0) {
                assert(source[offset] == '}');

                return offset + 1;
            }
        }

        offset += 1;
    }

    return limit;
}

fn parens_end(source: []const u8, from: u32) ?u32 {
    assert(source[from] == '(');

    const limit: u32 = @intCast(source.len);
    var depth: u32 = 0;
    var offset = from;

    assert(from < limit);

    for (0..angle_step_max) |_| {
        if (offset >= limit) return null;

        const byte = source[offset];

        if (is_quote(byte)) {
            offset = string_end(source, offset);

            continue;
        }

        if (byte == '(') depth += 1;

        if (byte == ')') {
            assert(depth > 0);

            depth -= 1;

            if (depth == 0) {
                assert(source[offset] == ')');

                return offset + 1;
            }
        }

        offset += 1;
    }

    return null;
}

fn is_quote(byte: u8) bool {
    if (byte > '`') return false;

    const result = byte == '"' or byte == '\'' or byte == '`';

    if (result) assert(!is_name_byte(byte));

    return result;
}

fn word_at(query: *const WordQuery, from: u32) bool {
    assert(from <= query.source.len);
    assert(query.word.len > 0);

    if (from >= query.source.len) return false;
    if (!is_name_start_at(query.source, from)) return false;
    return std.mem.eql(u8, query.source[from..name_end(query.source, from, true)], query.word);
}

fn string_end(source: []const u8, from: u32) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(from < source.len);

    const limit: u32 = @intCast(source.len);
    const quote = source[from];
    var offset = from + 1;

    assert(from < limit);

    while (offset < limit) : (offset += 1) {
        if (source[offset] == quote) {
            assert(offset + 1 <= limit);

            return offset + 1;
        }
    }

    return limit;
}

test "jsx tags accept non-ascii names unicode whitespace and spaced tag slashes" {
    const Tokens = @import("../../tokens.zig");
    const gpa = std.testing.allocator;

    const valid_js = [_][]const u8{
        "x = <\u{65e5}\u{672c} />;",
        "x = <a \u{65e5}\u{672c}=\"x\" />;",
        "x = <\u{65e5}\u{672c}\u{8a9e}></\u{65e5}\u{672c}\u{8a9e}>;",
        "x = <a\u{00a0}b=\"1\"/>;",
        "x = <a\u{3000}b=\"1\"/>;",
        "x = <a\u{feff}b=\"1\"/>;",
        "x = <a\u{2028}b=\"1\"/>;",
        "x = <a / >;",
        "x = <a /* c */ / >;",
        "x = <a / /* c */ >;",
        "x = <a /\n>;",
        "x = <a>< /a>;",
        "x = <a><// c\n/a>;",
        "x = <a></* c *//a>;",
    };

    for (valid_js) |source| {
        var tokens: Tokens = try .init(gpa, 1 << 10);
        defer tokens.deinit(gpa);

        try lex.lex(source, &tokens, .javascript);

        for (tokens.slice()) |token| {
            try std.testing.expect(token.exact_kind(Kind).? != .error_token);
        }
    }

    var tsx_close: Tokens = try .init(gpa, 1 << 10);
    defer tsx_close.deinit(gpa);

    try lex.lex("x = <a>< /a>;", &tsx_close, .tsx);

    var saw_close = false;

    for (tsx_close.slice()) |token| {
        if (token.exact_kind(Kind).? == .jsx_tag_start_close) saw_close = true;
    }

    try std.testing.expect(!saw_close);
}

test "tsx tag member names reject hyphens after dot and lex type arguments as typescript" {
    const Tokens = @import("../../tokens.zig");
    const gpa = std.testing.allocator;

    for ([_][]const u8{ "x = <a.b-c />;", "x = <a-b.c-d />;", "x = <this.a-b />;" }) |source| {
        var tokens: Tokens = try .init(gpa, 1 << 10);
        defer tokens.deinit(gpa);

        try lex.lex(source, &tokens, .tsx);

        var saw_error = false;

        for (tokens.slice()) |token| {
            if (token.exact_kind(Kind).? == .error_token) saw_error = true;
        }

        try std.testing.expect(saw_error);
    }

    const valid_tsx = [_][]const u8{
        "x = <a-b.c />;",
        "x = <a:b-c />;",
        "x = <a b-c=\"1\" />;",
        "x = <Foo<A | B> />;",
        "x = <Foo<A[]> />;",
        "x = <Foo<() => void> />;",
        "x = <Foo<typeof a> />;",
        "x = <Foo<`a${B}`> />;",
        "x = <Foo<A extends B ? C : D>></Foo>;",
        "x = <a\u{0085}b=\"1\"/>;",
    };

    for (valid_tsx) |source| {
        var tokens: Tokens = try .init(gpa, 1 << 10);
        defer tokens.deinit(gpa);

        try lex.lex(source, &tokens, .tsx);

        for (tokens.slice()) |token| {
            try std.testing.expect(token.exact_kind(Kind).? != .error_token);
        }
    }

    var bad_keyword: Tokens = try .init(gpa, 1 << 10);
    defer bad_keyword.deinit(gpa);

    try lex.lex("x = <Foo<if> />;", &bad_keyword, .tsx);

    var saw_if = false;

    for (bad_keyword.slice()) |token| {
        if (token.exact_kind(Kind).? == .if_keyword) saw_if = true;
    }

    try std.testing.expect(saw_if);
}

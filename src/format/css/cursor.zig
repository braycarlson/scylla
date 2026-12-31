const std = @import("std");
const assert = std.debug.assert;
const is_name_byte = @import("../../syntax.zig").css.expression.is_name_byte;
const scan = @import("../../text.zig").scan;

pub const Code = struct {
    at: u32,
    before: u32,
    byte: u8,
    depth: u32,
    prior: u32,
};

pub const Cursor = struct {
    bytes: []const u8,
    depth: u32,
    last: u32,
    offset: u32,
    reach: u32,

    pub fn init(bytes: []const u8, from: u32) Cursor {
        assert(bytes.len <= std.math.maxInt(u32));
        assert(from <= bytes.len);

        return .{ .bytes = bytes, .depth = 0, .last = from, .offset = from, .reach = from };
    }

    pub fn next(cursor: *Cursor) ?Code {
        assert(cursor.last <= cursor.reach);
        assert(cursor.reach <= cursor.offset);
        assert(cursor.offset <= cursor.bytes.len);

        while (cursor.offset < cursor.bytes.len) {
            const at = cursor.offset;
            const byte = cursor.bytes[at];

            if (passed(cursor.bytes, at)) |end| {
                assert(end > at);

                cursor.offset = end;
                cursor.reach = end;

                if (byte != '/') cursor.last = end;

                continue;
            }

            const before = cursor.last;
            const outer = cursor.depth;
            const prior = cursor.reach;

            cursor.depth = deepened(outer, byte);
            cursor.offset = at + 1;

            if (!scan.is_ascii_whitespace(byte)) {
                cursor.last = at + 1;
                cursor.reach = at + 1;
            }

            return .{
                .at = at,
                .before = before,
                .byte = byte,
                .depth = @min(outer, cursor.depth),
                .prior = prior,
            };
        }

        return null;
    }
};

pub const Lead = struct {
    above: bool,
    beside: bool,
    end: u32,
    indent: u32,

    pub fn at(bytes: []const u8, from: u32) Lead {
        assert(from <= bytes.len);
        assert(bytes.len <= std.math.maxInt(u32));

        var lead: Lead = .{ .above = false, .beside = false, .end = from, .indent = 0 };
        var alone = from == 0;
        var commented = false;
        var line = from;

        while (lead.end < bytes.len) {
            const held = lead.end;

            if (scan.is_ascii_whitespace(bytes[held])) {
                lead.end = held + 1;

                if (bytes[held] != '\n') continue;

                lead.above = commented;
                lead.beside = false;
                alone = true;
                line = held + 1;

                continue;
            }

            const comments = opens_a_comment(bytes, held);
            const stop = if (comments) comment_stop(bytes, held) else html_comment_end(bytes, held);
            if (stop == held) break;

            commented = comments and alone;
            lead.beside = comments;
            lead.end = stop;
        }

        while (line + lead.indent < lead.end) : (lead.indent += 1) {
            if (bytes[line + lead.indent] != ' ') break;
        }

        assert(lead.end >= from);
        assert(lead.indent <= lead.end - from);

        return lead;
    }
};

pub const Statement = struct {
    above: bool,
    beside: bool,
    body: u32,
    colon: ?u32,
    first: u32,
    form: Form,
    indent: u32,
    kept: bool,
    last: u32,
    listed: bool,

    pub const Form = enum {
        closer,
        declaration,
        rule,
        selector,
    };

    pub fn at(bytes: []const u8, from: u32) ?Statement {
        assert(from <= bytes.len);
        assert(bytes.len <= std.math.maxInt(u32));

        const lead: Lead = .at(bytes, from);
        if (lead.end >= bytes.len) return null;

        var statement: Statement = .{
            .above = lead.above,
            .beside = lead.beside,
            .body = lead.end + 1,
            .colon = null,
            .first = lead.end,
            .form = .declaration,
            .indent = lead.indent,
            .kept = false,
            .last = lead.end + 1,
            .listed = false,
        };

        switch (bytes[lead.end]) {
            '@' => statement.form = .rule,
            '}' => statement.form = .closer,
            else => {},
        }

        if (statement.form != .closer) statement.read(bytes);
        if (statement.form != .declaration) statement.colon = null;

        if (statement.colon) |colon| {
            statement.kept = steps_in(bytes[0..statement.body], .{
                .from = colon + 1,
                .indent = lead.indent,
            });
        }

        assert(statement.first < statement.last);
        assert(statement.body <= statement.last);
        assert(statement.last <= bytes.len);

        return statement;
    }

    pub fn opens(statement: *const Statement, bytes: []const u8) bool {
        assert(statement.last > 0);
        assert(statement.last <= bytes.len);

        if (statement.body == statement.last) return false;
        return bytes[statement.last - 1] == '{';
    }

    fn read(statement: *Statement, bytes: []const u8) void {
        assert(statement.first < bytes.len);
        assert(statement.form != .closer);

        var cursor: Cursor = .init(bytes, statement.first);

        for (statement.first..bytes.len) |_| {
            const code = cursor.next() orelse break;
            if (code.depth > 0) continue;

            switch (code.byte) {
                ',' => statement.listed = true,
                ':' => {
                    if (statement.colon == null) statement.colon = code.at;
                },
                ';', '{' => {
                    const selects = code.byte == '{' and statement.form == .declaration;

                    if (selects) statement.form = .selector;

                    statement.body = code.prior;
                    statement.last = code.at + 1;

                    return;
                },
                '}' => {
                    statement.body = code.before;
                    statement.last = code.before;

                    return;
                },
                else => {},
            }
        }

        statement.body = cursor.last;
        statement.last = cursor.last;
    }
};

pub const break_forced: u8 = '\n';
pub const break_soft: u8 = '\r';

pub fn blank_end(bytes: []const u8, from: u32) u32 {
    assert(from <= bytes.len);
    assert(bytes.len <= std.math.maxInt(u32));

    var held = from;

    while (held < bytes.len) : (held += 1) {
        if (!scan.is_ascii_whitespace(bytes[held])) break;
    }

    assert(held >= from);
    if (held < bytes.len) assert(!scan.is_ascii_whitespace(bytes[held]));

    return held;
}

pub fn code_end(bytes: []const u8) u32 {
    assert(bytes.len <= std.math.maxInt(u32));

    var cursor: Cursor = .init(bytes, 0);

    for (0..bytes.len) |_| {
        _ = cursor.next() orelse break;
    }

    assert(cursor.last <= bytes.len);

    return cursor.last;
}

pub fn comment_stop(bytes: []const u8, from: u32) u32 {
    assert(from + 2 <= bytes.len);
    assert(opens_a_comment(bytes, from));

    const end = scan.find(&.{ .haystack = bytes[from + 2 ..], .needle = "*/" });
    const stop = if (end) |found| from + 4 + found else @as(u32, @intCast(bytes.len));

    assert(stop > from);
    assert(stop <= bytes.len);

    return stop;
}

pub fn is_quote(byte: u8) bool {
    return switch (byte) {
        '"', '\'' => true,
        else => false,
    };
}

pub fn line_stop(bytes: []const u8, from: u32) u32 {
    assert(from <= bytes.len);
    assert(bytes.len <= std.math.maxInt(u32));

    var cursor: Cursor = .init(bytes, from);

    for (from..bytes.len) |_| {
        const code = cursor.next() orelse break;
        if (code.byte == '\n') return code.at;
    }

    return @intCast(bytes.len);
}

pub fn name_end(bytes: []const u8, from: u32) u32 {
    assert(from <= bytes.len);
    assert(bytes.len <= std.math.maxInt(u32));

    var held = from;

    while (held < bytes.len) {
        if (bytes[held] == '\\') {
            const stop = escape_stop(bytes, held);
            if (stop == held + 1) break;

            held = stop;

            continue;
        }

        if (!is_name_byte(bytes[held])) break;

        held += 1;
    }

    assert(held >= from);
    assert(held <= bytes.len);

    return held;
}

pub fn opens_a_comment(bytes: []const u8, at: u32) bool {
    assert(at <= bytes.len);

    return std.mem.startsWith(u8, bytes[at..], "/*");
}

pub fn opens_a_url(bytes: []const u8, at: u32) bool {
    assert(at < bytes.len);
    assert(bytes.len <= std.math.maxInt(u32));

    if (at + 4 > bytes.len) return false;
    if (!std.ascii.eqlIgnoreCase(bytes[at .. at + 3], "url")) return false;
    if (bytes[at + 3] != '(') return false;
    if (at == 0) return true;
    return !is_name_byte(bytes[at - 1]);
}

pub fn string_end(bytes: []const u8, from: u32) u32 {
    assert(from < bytes.len);
    assert(is_quote(bytes[from]));

    const quote = bytes[from];
    const size: u32 = @intCast(bytes.len);
    var held = from + 1;

    while (held < size) {
        if (bytes[held] == quote) break;

        held += if (bytes[held] == '\\') 2 else 1;
    }

    const end = @min(held + 1, size);

    assert(end > from);
    assert(end <= bytes.len);

    return end;
}

pub fn text_end(bytes: []const u8) u32 {
    assert(bytes.len <= std.math.maxInt(u32));

    var cursor: Cursor = .init(bytes, 0);

    for (0..bytes.len) |_| {
        _ = cursor.next() orelse break;
    }

    assert(cursor.reach >= cursor.last);
    assert(cursor.reach <= bytes.len);

    return cursor.reach;
}

pub fn top_level(bytes: []const u8, from: u32, wanted: u8) ?u32 {
    assert(from <= bytes.len);
    assert(!is_quote(wanted));

    var cursor: Cursor = .init(bytes, from);

    for (from..bytes.len) |_| {
        const code = cursor.next() orelse break;
        if (code.depth > 0) continue;
        if (code.byte == wanted) return code.at;
    }

    return null;
}

pub fn url_end(bytes: []const u8, at: u32) ?u32 {
    assert(at < bytes.len);
    assert(bytes.len <= std.math.maxInt(u32));

    if (!opens_a_url(bytes, at)) return null;

    var held = blank_end(bytes, at + 4);
    if (held >= bytes.len) return null;
    if (is_quote(bytes[held])) return null;

    var depth: u32 = 1;

    while (held < bytes.len) {
        const byte = bytes[held];

        held = if (byte == '\\') scan.escape_end(bytes, held) else held + 1;

        switch (byte) {
            '(' => depth += 1,
            ')' => depth -= 1,
            else => {},
        }

        if (depth == 0) return held;
    }

    return null;
}

fn deepened(depth: u32, byte: u8) u32 {
    assert(depth < std.math.maxInt(u32));

    const held: u32 = switch (byte) {
        '(', '[' => depth + 1,
        ')', ']', '}' => depth -| 1,
        '{' => if (depth == 0) 0 else depth + 1,
        else => depth,
    };

    assert(held + 1 >= depth);
    assert(held <= depth + 1);

    return held;
}

fn escape_stop(bytes: []const u8, at: u32) u32 {
    assert(at < bytes.len);
    assert(bytes[at] == '\\');

    const end = scan.escape_end(bytes, at);
    if (end == at + 1) return end;

    const broken = bytes[end - 1] == break_forced or bytes[end - 1] == break_soft;
    const stop = end - @intFromBool(broken);

    assert(stop > at);
    assert(stop <= bytes.len);

    return stop;
}

fn html_comment_end(bytes: []const u8, at: u32) u32 {
    assert(at < bytes.len);
    assert(bytes.len <= std.math.maxInt(u32));

    if (std.mem.startsWith(u8, bytes[at..], "<!--")) return at + 4;
    if (std.mem.startsWith(u8, bytes[at..], "-->")) return at + 3;
    return at;
}

fn passed(bytes: []const u8, at: u32) ?u32 {
    assert(at < bytes.len);
    assert(bytes.len <= std.math.maxInt(u32));

    return switch (bytes[at]) {
        '"', '\'' => string_end(bytes, at),
        '/' => if (opens_a_comment(bytes, at)) comment_stop(bytes, at) else null,
        '\\' => @max(name_end(bytes, at), at + 1),
        'U', 'u' => url_end(bytes, at),
        else => null,
    };
}

fn steps_in(bytes: []const u8, bounds: struct { from: u32, indent: u32 }) bool {
    assert(bounds.from <= bytes.len);
    assert(bounds.indent <= bytes.len);

    if (scan.byte_at(bytes, bounds.from) != '\n') return false;

    const first = blank_end(bytes, bounds.from);
    const line = std.mem.findScalarLast(u8, bytes[bounds.from..first], '\n') orelse return false;

    return first - bounds.from - line - 1 > bounds.indent;
}

test "a cursor passes over strings, comments, urls and escapes" {
    const source = "a\"(b\"/* c) */d url(e;f)g\\;h";
    var bytes: [source.len]u8 = undefined;
    var count: u32 = 0;
    var cursor: Cursor = .init(source, 0);

    for (0..source.len) |_| {
        const code = cursor.next() orelse break;

        bytes[count] = code.byte;
        count += 1;
    }

    const past = cursor.next();

    try std.testing.expectEqual(null, past);
    try std.testing.expectEqual(0, cursor.depth);
    try std.testing.expectEqual(source.len, cursor.last);
    try std.testing.expectEqualStrings("ad g", bytes[0..count]);
}

const StatementCase = struct {
    form: Statement.Form,
    listed: bool,
    text: []const u8,
};

test "a cursor counts brackets and the braces inside them" {
    const source = "a(b[c]{d})e{f}g";
    var cursor: Cursor = .init(source, 0);

    for (source, "001121121000000") |byte, digit| {
        const code = cursor.next() orelse return error.TestUnexpectedResult;

        try std.testing.expectEqual(byte, code.byte);
        try std.testing.expectEqual(digit - '0', code.depth);
    }

    const past = cursor.next();

    try std.testing.expectEqual(null, past);
}

test "a cursor tells the last code from the last comment" {
    var cursor: Cursor = .init("a/* b */c", 0);
    const first = cursor.next().?;
    const second = cursor.next().?;

    try std.testing.expectEqual(0, first.before);
    try std.testing.expectEqual(0, first.prior);
    try std.testing.expectEqual(1, second.before);
    try std.testing.expectEqual(8, second.prior);
    try std.testing.expectEqual(8, second.at);
    try std.testing.expectEqual(1, code_end("a /* b */ "));
    try std.testing.expectEqual(9, text_end("a /* b */ "));
}

test "a statement ends at its semicolon, its brace or the brace past it" {
    const source = "a, b /* c */ {\n    d: e(f; g);\n    @h i;\n    j: k\n}\n";

    const cases = [_]StatementCase{
        .{ .form = .selector, .listed = true, .text = "a, b /* c */ {" },
        .{ .form = .declaration, .listed = false, .text = "d: e(f; g);" },
        .{ .form = .rule, .listed = false, .text = "@h i;" },
        .{ .form = .declaration, .listed = false, .text = "j: k" },
        .{ .form = .closer, .listed = false, .text = "}" },
    };

    var offset: u32 = 0;

    for (cases) |case| {
        const statement = Statement.at(source, offset) orelse return error.TestUnexpectedResult;

        try std.testing.expectEqual(case.form, statement.form);
        try std.testing.expectEqual(case.listed, statement.listed);
        try std.testing.expectEqualStrings(case.text, source[statement.first..statement.last]);

        offset = statement.last;
    }

    try std.testing.expectEqual(null, Statement.at(source, offset));
}

test "a lead tells a comment above a statement from one beside it" {
    const above: Lead = .at("/* a */\n  b", 0);
    const beside: Lead = .at("    /* a */ b", 0);

    try std.testing.expect(above.above);
    try std.testing.expect(!above.beside);
    try std.testing.expectEqual(2, above.indent);
    try std.testing.expectEqual(10, above.end);
    try std.testing.expect(!beside.above);
    try std.testing.expect(beside.beside);
    try std.testing.expectEqual(4, beside.indent);
    try std.testing.expectEqual(12, beside.end);

    const trailing: Lead = .at("a;/* b */\nc", 2);

    try std.testing.expect(!trailing.above);
    try std.testing.expect(!trailing.beside);
}

test "a url ends at its own parenthesis and a quoted one is a call" {
    try std.testing.expectEqual(9, url_end("url(a\\)b)c", 0).?);
    try std.testing.expectEqual(11, url_end("URL( a(b)c) d", 0).?);
    try std.testing.expectEqual(null, url_end("url(\"a\")", 0));
    try std.testing.expectEqual(null, url_end("url(a", 0));
    try std.testing.expectEqual(null, url_end("curl(a)", 1));
    try std.testing.expect(opens_a_url("url(\"a\")", 0));
    try std.testing.expect(!opens_a_url("curl(a)", 1));
}

test "a name keeps its escapes and ends before a line break" {
    try std.testing.expectEqual(6, name_end("a\\41 b", 0));
    try std.testing.expectEqual(4, name_end("a\\41\nb", 0));
    try std.testing.expectEqual(4, name_end("a\\(b(c)", 0));
    try std.testing.expectEqual(1, name_end("a\\\nb", 0));
    try std.testing.expectEqual(0, name_end(".a", 0));
}

test "a line ends at the first break outside a string and a comment" {
    try std.testing.expectEqual(16, line_stop("\"a\\\nb\" /* c\nd */\ne", 0));
    try std.testing.expectEqual(3, line_stop("a b", 0));
    try std.testing.expectEqual(4, top_level("(,)a,b", 0, ',').?);
    try std.testing.expectEqual(null, top_level("(,)", 0, ','));
}

const std = @import("std");
const assert = std.debug.assert;
const PythonVersion = @import("../stdlib.zig").PythonVersion;
const Span = @import("../../../stdx.zig").bounded.Span;
const unicode = @import("../../../text.zig").unicode;
const unicode_versions = @import("../unicode_versions.zig");
const is_printable = @import("../unicode_printable.zig").is_printable;
const fault_module = @import("fault.zig");
const number = @import("tokenizer_number.zig");
const string = @import("tokenizer_string.zig");
const token_module = @import("token.zig");
const utf8 = @import("utf8.zig");
const Fault = fault_module.Fault;
const Prefixes = string.Prefixes;
const Token = token_module.Token;
const TokenKind = token_module.TokenKind;

pub const Tokenizer = struct {
    brackets: [levels_max]Bracket,
    buffer_start: u32,
    cursor: u32,
    done: Done,
    fault: ?Fault,
    indent: u8,
    indents: [indents_max]Indent,
    is_barry: bool,
    is_line_start: bool,
    level: u8,
    line: u32,
    line_end: u32,
    line_start: u32,
    literal_line: u32,
    literal_line_start: u32,
    mode: u8,
    modes: [modes_max]Mode,
    pending: i16,
    source: []const u8,
    start: ?u32,
    text_end: u32,
    version: PythonVersion,
    window: Window,

    pub fn reset(tokenizer: *Tokenizer, options: *const Options) void {
        assert(options.window.start <= options.window.end);
        assert(options.window.end <= options.source.len);

        tokenizer.brackets = @splat(.none);
        tokenizer.buffer_start = options.window.start;
        tokenizer.cursor = options.window.start;
        tokenizer.done = .ready;
        tokenizer.fault = null;
        tokenizer.indent = 0;
        tokenizer.indents[0] = .{ .column = 0, .column_alternate = 0 };
        tokenizer.is_barry = false;
        tokenizer.is_line_start = true;
        tokenizer.level = 0;
        tokenizer.line = options.line;
        tokenizer.line_end = options.window.start;
        tokenizer.line_start = options.window.start;
        tokenizer.literal_line = options.line;
        tokenizer.literal_line_start = options.window.start;
        tokenizer.mode = 0;
        tokenizer.modes[0].is_literal = false;
        tokenizer.pending = 0;
        tokenizer.source = options.source;
        tokenizer.start = null;
        tokenizer.version = options.version;
        tokenizer.window = options.window;
        tokenizer.text_end = options.window.end + @intFromBool(tokenizer.window_adds_line());

        assert(tokenizer.text_end >= tokenizer.window.end);
    }

    pub fn before(t: *const Tokenizer) u32 {
        assert(t.cursor > t.window.start);
        assert(t.cursor <= t.text_end);

        const is_pair = t.cursor <= t.window.end and
            t.cursor >= t.window.start + 2 and
            t.source[t.cursor - 1] == '\n' and
            t.source[t.cursor - 2] == '\r';

        const offset = t.cursor - 1 - @intFromBool(is_pair);

        assert(offset >= t.window.start);

        return offset;
    }

    pub fn size_between(tokenizer: *const Tokenizer, bounds: struct { end: u32, start: u32 }) u32 {
        assert(bounds.start <= bounds.end);
        assert(bounds.end <= tokenizer.text_end);

        const limit = @min(bounds.end, tokenizer.window.end);
        const text = if (bounds.start < limit) tokenizer.source[bounds.start..limit] else "";
        const pairs: u32 = @intCast(std.mem.count(u8, text, "\r\n"));
        const size = bounds.end - bounds.start - pairs;

        assert(size <= bounds.end - bounds.start);

        return size;
    }

    pub fn characters_between(
        tokenizer: *const Tokenizer,
        bounds: struct { end: u32, start: u32 },
    ) u32 {
        assert(bounds.start <= bounds.end);
        assert(bounds.end <= tokenizer.text_end);

        const limit = @min(bounds.end, tokenizer.window.end);
        const text = if (bounds.start < limit) tokenizer.source[bounds.start..limit] else "";
        const pairs: u32 = @intCast(std.mem.count(u8, text, "\r\n"));
        const past = bounds.end - bounds.start - @as(u32, @intCast(text.len));
        const count = fault_module.characters_in(text) + past - pairs;

        assert(count <= bounds.end - bounds.start);

        return count;
    }

    pub fn fail(tokenizer: *Tokenizer, format: []const u8, details: *const Details) FailedError {
        assert(details.number < std.math.maxInt(u32));
        assert(format.len > 0);

        const column = tokenizer.characters_between(.{
            .end = tokenizer.cursor,
            .start = tokenizer.line_start,
        });

        return tokenizer.fail_at(.{ .column = column, .end = tokenizer.cursor }, format, details);
    }

    pub fn fail_at(
        tokenizer: *Tokenizer,
        place: Place,
        format: []const u8,
        details: *const Details,
    ) FailedError {
        assert(details.number < std.math.maxInt(u32));
        assert(format.len > 0);

        const is_kept = tokenizer.done == .failed and tokenizer.version.at_least(.py312);

        if (!is_kept) {
            tokenizer.fault = .{
                .characters = details.characters,
                .column = place.column,
                .end = @min(place.end, tokenizer.window.end),
                .format = format,
                .line = tokenizer.line,
                .name = details.name,
                .numbers = .{ details.number, 0 },
            };
        }

        tokenizer.done = .failed;

        return error.Failed;
    }

    pub fn line_end_of(t: *const Tokenizer, start: u32) u32 {
        assert(start >= t.window.start);
        assert(start <= t.text_end);

        if (start >= t.window.end) return t.text_end;

        const rest = t.source[start..t.window.end];
        const ending = std.mem.findAny(u8, rest, "\r\n") orelse return t.text_end;
        const is_pair = rest[ending] == '\r' and
            ending + 1 < rest.len and
            rest[ending + 1] == '\n';

        const end = start + @as(u32, @intCast(ending)) + 1 + @intFromBool(is_pair);

        assert(end > start);
        assert(end <= t.window.end);

        return end;
    }

    pub fn line_start_of(t: *const Tokenizer, offset: u32) u32 {
        assert(offset >= t.window.start);
        assert(offset <= t.text_end);

        const text = t.source[t.window.start..@min(offset, t.window.end)];
        const ending = std.mem.findLastAny(u8, text, "\r\n") orelse return t.window.start;
        const start = t.window.start + @as(u32, @intCast(ending)) + 1;

        assert(start <= offset);

        return start;
    }

    pub fn literal_prefix(t: *const Tokenizer) u21 {
        assert(t.mode < modes_max);

        const is_template = t.mode > 0 and t.modes[t.mode].is_template;

        return if (is_template) 't' else 'f';
    }

    pub fn next(t: *Tokenizer) Token {
        assert(t.cursor <= t.line_end);
        assert(t.line_end <= t.text_end);

        const scanned = if (t.modes[t.mode].is_literal) string.middle(t) else t.regular();

        return scanned catch t.token_unstarted(.failed);
    }

    pub fn read(t: *Tokenizer) ?u8 {
        if (t.cursor == t.line_end) {
            if (t.done != .ready) return null;
            if (!t.line_load()) return null;
        }

        assert(t.cursor < t.line_end);

        const byte = t.byte_at(t.cursor);

        if (byte != '\r') {
            t.cursor += 1;

            return byte;
        }

        const is_pair = t.cursor + 1 < t.window.end and t.source[t.cursor + 1] == '\n';

        t.cursor += 1 + @as(u32, @intFromBool(is_pair));

        return '\n';
    }

    pub fn regular(tokenizer: *Tokenizer) FailedError!Token {
        const lines_max = tokenizer.text_end - tokenizer.window.start + 2;

        for (0..lines_max) |_| {
            const is_blank = try tokenizer.indentation();

            tokenizer.start = tokenizer.cursor;

            if (tokenizer.pending != 0) return tokenizer.pending_token();

            tokenizer.unread(tokenizer.read());

            switch (try tokenizer.word(is_blank)) {
                .blank => {},
                .token => |found| return found,
            }
        }

        unreachable;
    }

    fn token_unstarted(tokenizer: *const Tokenizer, kind: TokenKind) Token {
        assert(tokenizer.cursor <= tokenizer.text_end);

        const start_none: ?u32 = null;

        return tokenizer.token(kind, start_none, tokenizer.cursor);
    }

    pub fn token(tokenizer: *const Tokenizer, kind: TokenKind, start: ?u32, end: u32) Token {
        if (start) |offset| assert(offset <= end);

        const is_literal = switch (kind) {
            .fstring_end,
            .fstring_middle,
            .fstring_start,
            .string,
            .tstring_end,
            .tstring_middle,
            .tstring_start,
            => true,
            else => false,
        };

        const line_start = if (is_literal) tokenizer.literal_line_start else tokenizer.line_start;
        const is_anchored = if (start) |offset| offset >= line_start else false;

        assert(end <= tokenizer.text_end);

        return .{
            .column = if (is_anchored) @intCast(start.? - line_start) else Token.column_none,
            .end = @min(end, tokenizer.window.end),
            .kind = kind,
            .level = tokenizer.level,
            .line = if (is_literal) tokenizer.literal_line else tokenizer.line,
            .start = if (is_anchored) start.? else line_start,
        };
    }

    pub fn unread(tokenizer: *Tokenizer, byte: ?u8) void {
        const value = byte orelse return;

        tokenizer.cursor = tokenizer.before();

        assert(tokenizer.cursor < tokenizer.line_end);
        assert(tokenizer.byte_at(tokenizer.cursor) == value or value == '\n');
    }

    fn byte_at(tokenizer: *const Tokenizer, offset: u32) u8 {
        assert(offset >= tokenizer.window.start);
        assert(offset < tokenizer.text_end);

        if (offset == tokenizer.window.end) return '\n';

        if (tokenizer.window.is_field) {
            if (offset == tokenizer.window.start) return '(';
            if (offset + 1 == tokenizer.window.end) return ')';
        }

        return tokenizer.source[offset];
    }

    fn continuation(tokenizer: *Tokenizer) FailedError!void {
        assert(tokenizer.cursor > tokenizer.window.start);

        if (tokenizer.read() != '\n') {
            if (!tokenizer.version.at_least(.py39)) tokenizer.cursor = tokenizer.line_end;

            tokenizer.done = .continuation_text;

            return error.Failed;
        }

        const byte = tokenizer.read();

        if (byte == null) {
            tokenizer.done = .ended;
            tokenizer.cursor = tokenizer.line_end;

            return error.Failed;
        }

        tokenizer.unread(byte);
    }

    fn dots(tokenizer: *Tokenizer) FailedError!Token {
        assert(tokenizer.start != null);

        const second = tokenizer.read();

        if (is_digit(second)) return number.fraction(tokenizer, second);

        if (second != '.') {
            tokenizer.unread(second);

            return tokenizer.token(.dot, tokenizer.start, tokenizer.cursor);
        }

        const third = tokenizer.read();

        if (third == '.') return tokenizer.token(.ellipsis, tokenizer.start, tokenizer.cursor);

        tokenizer.unread(third);
        tokenizer.unread(second);

        return tokenizer.token(.dot, tokenizer.start, tokenizer.cursor);
    }

    fn end_token(tokenizer: *Tokenizer) FailedError!Token {
        assert(tokenizer.cursor == tokenizer.line_end);
        assert(tokenizer.done != .ready);

        const is_unclosed = tokenizer.level > 0 and tokenizer.version.at_least(.py310);
        if (is_unclosed) return error.Failed;
        if (tokenizer.done != .ended) return error.Failed;

        return tokenizer.token_unstarted(.end_marker);
    }

    fn identifier(tokenizer: *Tokenizer, first: u8) FailedError!Token {
        assert(is_identifier_start(first));

        var byte: ?u8 = first;
        var prefixes: Prefixes = .{};

        for (0..Prefixes.count_max + 1) |_| {
            if (!prefixes.accept(byte, tokenizer.version)) break;

            byte = tokenizer.read();

            const is_quote = byte == '"' or byte == '\'';
            if (is_quote) return string.prefixed(tokenizer, byte.?, prefixes);
        }

        var is_ascii = true;

        for (0..tokenizer.text_end - tokenizer.window.start + 1) |_| {
            if (!is_identifier_continue(byte)) break;
            if (byte.? >= 0x80) is_ascii = false;

            byte = tokenizer.read();
        }

        tokenizer.unread(byte);

        if (!is_ascii) try tokenizer.identifier_check();

        return tokenizer.token(.name, tokenizer.start, tokenizer.cursor);
    }

    fn identifier_check(tokenizer: *Tokenizer) FailedError!void {
        const start = tokenizer.start.?;
        const end = tokenizer.cursor;
        var offset = start;

        assert(start < end);

        if (utf8.failure_in(tokenizer.source[start..end]) != null) {
            tokenizer.done = .undecodable;

            return error.Failed;
        }

        for (start..end) |_| {
            if (offset >= end) break;

            const scalar = unicode.decode(tokenizer.source, offset).?;

            offset += scalar.width;

            const is_accepted = is_identifier_scalar(
                scalar.value,
                scalar.width == offset - start,
                tokenizer.version,
            );

            if (is_accepted) continue;

            if (!tokenizer.version.at_least(.py39)) {
                tokenizer.done = .undecodable;

                return error.Failed;
            }

            tokenizer.cursor = offset;

            return tokenizer.fail(
                if (is_printable(scalar.value, tokenizer.version))
                    "invalid character '%c' (U+%04X)"
                else
                    "invalid non-printable character U+%04X",
                &.{ .characters = .{ scalar.value, 0 } },
            );
        }

        assert(offset == end);
    }

    fn indentation(tokenizer: *Tokenizer) FailedError!bool {
        tokenizer.start = null;

        if (!tokenizer.is_line_start) return false;

        tokenizer.is_line_start = false;

        var column: Indent = .{ .column = 0, .column_alternate = 0 };
        var column_continued: u32 = 0;
        var byte: ?u8 = null;

        for (0..tokenizer.text_end - tokenizer.window.start + 2) |_| {
            byte = tokenizer.read();

            const is_joined = byte == '\\' and tokenizer.version.at_least(.py310);

            if (is_joined) {
                if (column_continued == 0) column_continued = column.column;

                try tokenizer.continuation();

                continue;
            }

            if (!column.advance(byte)) break;
        }

        tokenizer.unread(byte);

        const is_blank = byte == '#' or byte == '\n' or
            (byte == '\\' and tokenizer.version == .py39);

        const is_settled = is_blank or tokenizer.level > 0;
        if (is_settled) return is_blank;

        if (column_continued != 0) {
            column = .{ .column = column_continued, .column_alternate = column_continued };
        }

        try tokenizer.indentation_apply(column);

        return false;
    }

    fn indentation_apply(t: *Tokenizer, column: Indent) FailedError!void {
        assert(t.level == 0);
        assert(t.pending == 0);

        const current = t.indents[t.indent];

        if (column.column > current.column) {
            if (t.indent + 1 >= indents_max) return t.indentation_fail(.too_deep);
            if (column.column_alternate <= current.column_alternate) {
                return t.indentation_fail(.tab_space);
            }

            t.pending = 1;
            t.indent += 1;
            t.indents[t.indent] = column;

            return;
        }

        for (0..indents_max) |_| {
            const is_matched = t.indent == 0 or column.column >= t.indents[t.indent].column;
            if (is_matched) break;

            t.pending -= 1;
            t.indent -= 1;
        }

        const outer = t.indents[t.indent];

        if (column.column != outer.column) return t.indentation_fail(.dedent);
        if (column.column_alternate != outer.column_alternate) {
            return t.indentation_fail(.tab_space);
        }
    }

    fn indentation_fail(tokenizer: *Tokenizer, done: Done) FailedError {
        assert(done == .dedent or done == .tab_space or done == .too_deep);

        tokenizer.done = done;
        tokenizer.cursor = tokenizer.line_end;

        return error.Failed;
    }

    fn line_load(tokenizer: *Tokenizer) bool {
        assert(tokenizer.cursor == tokenizer.line_end);
        assert(tokenizer.done == .ready);

        if (tokenizer.line_end == tokenizer.text_end) {
            tokenizer.done = .ended;

            return false;
        }

        if (tokenizer.start == null) tokenizer.buffer_start = tokenizer.cursor;

        tokenizer.line_start = tokenizer.cursor;
        tokenizer.line += 1;

        tokenizer.line_end = tokenizer.line_end_of(tokenizer.cursor);

        assert(tokenizer.line_end <= tokenizer.text_end);

        return true;
    }

    fn operator(tokenizer: *Tokenizer, byte: u8) FailedError!Token {
        assert(byte != '\n');
        assert(tokenizer.start != null);

        if (string.format_colon(tokenizer, byte)) |found| return found;

        if (tokenizer.operator_long(byte)) |kind| {
            return tokenizer.token(kind, tokenizer.start, tokenizer.cursor);
        }

        switch (byte) {
            '(', '[', '{' => try tokenizer.operator_open(byte),
            ')', ']', '}' => try tokenizer.operator_close(byte),
            else => {},
        }

        const is_refused = !is_printable(byte, tokenizer.version) and
            tokenizer.version.at_least(.py311);

        if (is_refused) {
            return tokenizer.fail(
                "invalid non-printable character U+%04X",
                &.{ .characters = .{ byte, 0 } },
            );
        }

        const kind = TokenKind.of_operator(&.{byte}) orelse .operator;
        const is_unknown = kind == .exclamation and !tokenizer.version.at_least(.py312);

        return tokenizer.token(
            if (is_unknown)
                .operator
            else
                kind,
            tokenizer.start,
            tokenizer.cursor,
        );
    }

    fn operator_close(t: *Tokenizer, byte: u8) FailedError!void {
        assert(byte == ')' or byte == ']' or byte == '}');

        const is_stray = t.mode > 0 and t.modes[t.mode].brace_depth == 0 and byte == '}';

        if (is_stray) {
            return string.fail(t, "%c-string: single '}' is not allowed", .none);
        }

        if (t.level == 0) {
            return t.fail("unmatched '%c'", &.{ .characters = .{ byte, 0 } });
        }

        t.level -= 1;

        const bracket = t.brackets[t.level];

        if (bracket.closer() != byte) {
            const is_field_end = t.mode > 0 and
                bracket.byte == '{' and t.modes[t.mode].is_field_top();

            if (is_field_end) {
                return string.fail(
                    t,
                    "%c-string: unmatched '%c'",
                    .{ .characters = .{ byte, 0 } },
                );
            }

            return t.fail(
                if (bracket.line == t.line)
                    "closing parenthesis '%c' does not match opening parenthesis '%c'"
                else
                    "closing parenthesis '%c' does not match opening parenthesis '%c' on line %d",
                &.{ .characters = .{ byte, bracket.byte }, .number = bracket.line },
            );
        }

        if (t.mode > 0) try string.close(t, byte);
    }

    fn operator_long(tokenizer: *Tokenizer, byte: u8) ?TokenKind {
        assert(byte != '\n');

        const second = tokenizer.read();
        const value = second orelse return null;
        const is_diamond = byte == '<' and value == '>';
        const is_known = !is_diamond or tokenizer.is_barry or !tokenizer.version.at_least(.py315);
        const pair = if (is_diamond) .not_equal else TokenKind.of_operator(&.{ byte, value });
        const is_single = pair == null or !is_known;

        if (is_single) {
            tokenizer.unread(second);

            return null;
        }

        const third = tokenizer.read();

        if (third) |last| {
            if (TokenKind.of_operator(&.{ byte, value, last })) |kind| return kind;
        }

        tokenizer.unread(third);

        return pair;
    }

    fn operator_open(t: *Tokenizer, byte: u8) FailedError!void {
        assert(byte == '(' or byte == '[' or byte == '{');

        if (t.level >= levels_max) return t.fail("too many nested parentheses", &.none);

        t.brackets[t.level] = .{ .byte = byte, .line = t.line, .start = t.start.? };
        t.level += 1;

        if (t.mode > 0) t.modes[t.mode].brace_depth += 1;
    }

    fn pending_token(tokenizer: *Tokenizer) Token {
        assert(tokenizer.pending != 0);

        if (tokenizer.pending < 0) {
            tokenizer.pending += 1;

            return tokenizer.token_unstarted(.dedent);
        }

        tokenizer.pending -= 1;

        return tokenizer.token_unstarted(.indent);
    }

    fn scan(tokenizer: *Tokenizer, byte: u8) FailedError!Token {
        assert(byte != '\n');
        assert(byte != '\\');

        if (is_identifier_start(byte)) return tokenizer.identifier(byte);
        if (byte == '.') return tokenizer.dots();
        if (is_digit(byte)) return number.scan(tokenizer, byte);

        const is_quote = byte == '"' or byte == '\'';
        if (is_quote) return string.scan(tokenizer, byte);

        return tokenizer.operator(byte);
    }

    fn window_adds_line(tokenizer: *const Tokenizer) bool {
        const is_bare = tokenizer.window.is_field and !tokenizer.version.at_least(.py39);

        return !is_bare and !tokenizer.window_ends_line();
    }

    fn window_ends_line(t: *const Tokenizer) bool {
        const is_complete = t.window.is_field or t.window.start == t.window.end;
        if (is_complete) return false;

        const text = t.source[t.window.start..t.window.end];

        if (std.mem.endsWith(u8, text, "\r\n")) return t.version.at_least(.py312);

        return text[text.len - 1] == '\n' or text[text.len - 1] == '\r';
    }

    fn word(tokenizer: *Tokenizer, is_blank: bool) FailedError!Word {
        for (0..tokenizer.text_end - tokenizer.window.start + 2) |_| {
            tokenizer.start = null;

            const byte = tokenizer.word_start();
            const value = byte orelse return .{ .token = try tokenizer.end_token() };

            if (value == '\n') {
                tokenizer.is_line_start = true;

                const is_skipped = is_blank or tokenizer.level > 0;
                if (is_skipped) return .blank;

                return .{ .token = tokenizer.token(.newline, tokenizer.start, tokenizer.before()) };
            }

            if (value != '\\') return .{ .token = try tokenizer.scan(value) };

            try tokenizer.continuation();
        }

        unreachable;
    }

    fn word_start(tokenizer: *Tokenizer) ?u8 {
        assert(tokenizer.start == null);

        var byte: ?u8 = ' ';

        for (0..tokenizer.text_end - tokenizer.window.start + 2) |_| {
            byte = tokenizer.read();

            const is_text = byte != ' ' and byte != '\t' and byte != form_feed;
            if (is_text) break;
        }

        tokenizer.start = if (byte == null) tokenizer.cursor else tokenizer.before();

        if (byte != '#') return byte;

        for (0..tokenizer.text_end - tokenizer.window.start + 2) |_| {
            const is_end = byte == null or byte == '\n';
            if (is_end) break;

            byte = tokenizer.read();
        }

        assert(byte == null or byte == '\n');

        return byte;
    }
};

pub const Bracket = struct {
    byte: u8,
    line: u32,
    start: u32,

    const none: Bracket = .{ .byte = 0, .line = 0, .start = 0 };

    fn closer(bracket: Bracket) u8 {
        assert(bracket.byte != 0);

        return switch (bracket.byte) {
            '(' => ')',
            '[' => ']',
            '{' => '}',
            else => unreachable,
        };
    }
};

pub const Details = struct {
    characters: [2]u21 = @splat(0),
    name: []const u8 = "",
    number: u32 = 0,

    pub const none: Details = .{};
};

pub const Done = enum(u8) {
    ready,
    continuation_text,
    dedent,
    ended,
    failed,
    string_end_file,
    string_end_line,
    tab_space,
    too_deep,
    undecodable,
};

pub const Place = struct {
    column: u32,
    end: u32,
};

pub const FailedError = error{Failed};

pub const Mode = struct {
    brace_depth: i16,
    line_first: u32,
    line_start_first: u32,
    is_format_specification: bool,
    is_literal: bool,
    is_raw: bool,
    is_template: bool,
    expression_depth: i8,
    quote: u8,
    quote_size: u8,
    start: u32,

    pub fn is_field_top(mode: *const Mode) bool {
        assert(mode.expression_depth >= -1);

        return mode.brace_depth - 1 == mode.expression_depth;
    }
};

pub const Options = struct {
    line: u32,
    source: []const u8,
    version: PythonVersion,
    window: Window,
};

pub const Window = struct {
    end: u32,
    is_field: bool = false,
    start: u32,
};

const Word = union(enum) {
    blank,
    token: Token,
};

const Indent = struct {
    column: u32,
    column_alternate: u32,

    fn advance(indent: *Indent, byte: ?u8) bool {
        switch (byte orelse return false) {
            ' ' => {
                indent.column += 1;
                indent.column_alternate += 1;
            },
            '\t' => {
                indent.column = (@divFloor(indent.column, tab_size) + 1) * tab_size;
                indent.column_alternate += 1;
            },
            form_feed => indent.* = .{ .column = 0, .column_alternate = 0 },
            else => return false,
        }

        return true;
    }
};

pub const levels_max: u32 = 200;
pub const modes_max: u32 = 150;
const form_feed: u8 = 0x0c;
const indents_max: u32 = 100;
const tab_size: u32 = 8;

pub fn is_closer(byte: u8) bool {
    return switch (byte) {
        ')', ']', '}' => true,
        else => false,
    };
}

pub fn is_digit(byte: ?u8) bool {
    return switch (byte orelse return false) {
        '0'...'9' => true,
        else => false,
    };
}

pub fn is_identifier_continue(byte: ?u8) bool {
    return is_digit(byte) or is_identifier_start(byte);
}

fn is_identifier_scalar(scalar: u21, is_first: bool, version: PythonVersion) bool {
    assert(scalar <= 0x10ffff);

    if (scalar < 0x80) {
        const byte: u8 = @intCast(scalar);

        return if (is_first) is_identifier_start(byte) else is_identifier_continue(byte);
    }

    if (is_first) return unicode_versions.is_start(scalar, version);

    return unicode_versions.is_continue(scalar, version);
}

fn is_identifier_start(byte: ?u8) bool {
    return switch (byte orelse return false) {
        'A'...'Z', '_', 'a'...'z', 0x80...0xff => true,
        else => false,
    };
}

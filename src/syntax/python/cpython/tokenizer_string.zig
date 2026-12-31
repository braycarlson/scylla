const std = @import("std");
const assert = std.debug.assert;
const PythonVersion = @import("../stdlib.zig").PythonVersion;
const token_module = @import("token.zig");
const tokenizer_module = @import("tokenizer.zig");
const Details = tokenizer_module.Details;
const FailedError = tokenizer_module.FailedError;
const Mode = tokenizer_module.Mode;
const Token = token_module.Token;
const TokenKind = token_module.TokenKind;
const Tokenizer = tokenizer_module.Tokenizer;

pub const Prefixes = struct {
    has_bytes: bool = false,
    has_format: bool = false,
    has_raw: bool = false,
    has_template: bool = false,
    has_unicode: bool = false,

    pub const count_max: u32 = 5;

    pub fn accept(prefixes: *Prefixes, byte: ?u8, version: PythonVersion) bool {
        const value = byte orelse return false;

        if (version.at_least(.py314)) return prefixes.accept_any(value);

        const has_kind = prefixes.has_bytes or prefixes.has_unicode or prefixes.has_format;

        assert(!prefixes.has_template);

        switch (value) {
            'B', 'b' => {
                if (has_kind) return false;

                prefixes.has_bytes = true;
            },
            'F', 'f' => {
                if (has_kind) return false;

                prefixes.has_format = true;
            },
            'R', 'r' => {
                const is_taken = prefixes.has_raw or prefixes.has_unicode;
                if (is_taken) return false;

                prefixes.has_raw = true;
            },
            'U', 'u' => {
                const is_taken = has_kind or prefixes.has_raw;
                if (is_taken) return false;

                prefixes.has_unicode = true;
            },
            else => return false,
        }

        return true;
    }

    fn accept_any(prefixes: *Prefixes, byte: u8) bool {
        const seen = switch (byte) {
            'B', 'b' => &prefixes.has_bytes,
            'F', 'f' => &prefixes.has_format,
            'R', 'r' => &prefixes.has_raw,
            'T', 't' => &prefixes.has_template,
            'U', 'u' => &prefixes.has_unicode,
            else => return false,
        };

        if (seen.*) return false;

        seen.* = true;

        return true;
    }

    fn conflict(prefixes: *const Prefixes) ?[]const u8 {
        if (prefixes.has_unicode) {
            if (prefixes.has_bytes) return "'u' and 'b' prefixes are incompatible";
            if (prefixes.has_raw) return "'u' and 'r' prefixes are incompatible";
            if (prefixes.has_format) return "'u' and 'f' prefixes are incompatible";
            if (prefixes.has_template) return "'u' and 't' prefixes are incompatible";
        }

        if (prefixes.has_bytes) {
            if (prefixes.has_format) return "'b' and 'f' prefixes are incompatible";
            if (prefixes.has_template) return "'b' and 't' prefixes are incompatible";
        }

        const is_mixed = prefixes.has_format and prefixes.has_template;

        if (is_mixed) {
            return "'f' and 't' prefixes are incompatible";
        }

        return null;
    }
};

const Quote = struct {
    byte: u8,
    size: u8,
};

const expression_depth_max: i8 = 3;

pub fn close(t: *Tokenizer, byte: u8) FailedError!void {
    assert(tokenizer_module.is_closer(byte));
    assert(t.mode > 0);

    const mode = &t.modes[t.mode];

    mode.brace_depth -= 1;

    if (mode.brace_depth < 0) {
        return fail(t, "%c-string: unmatched '%c'", .{ .characters = .{ byte, 0 } });
    }

    const is_field_end = byte == '}' and mode.brace_depth == mode.expression_depth;

    if (is_field_end) {
        mode.expression_depth -= 1;
        mode.is_format_specification = false;
        mode.is_literal = true;
    }
}

pub fn fail(t: *Tokenizer, format: []const u8, details: Details) FailedError {
    assert(format.len > 0);
    assert(t.mode > 0);
    assert(details.characters[1] == 0);

    const prefix: u21 = if (t.modes[t.mode].is_template) 't' else 'f';

    return t.fail(format, &.{
        .characters = .{ prefix, details.characters[0] },
        .number = details.number,
    });
}

pub fn format_colon(t: *Tokenizer, byte: u8) ?Token {
    const is_plain = t.mode == 0 or byte != ':';
    if (is_plain) return null;

    const mode = &t.modes[t.mode];
    const is_nested = mode.expression_depth < 0 or !mode.is_field_top();
    if (is_nested) return null;

    mode.is_format_specification = true;
    mode.is_literal = true;

    return t.token(.colon, t.start, t.cursor);
}

pub fn middle(t: *Tokenizer) FailedError!Token {
    const mode = &t.modes[t.mode];

    assert(t.mode > 0);
    assert(mode.is_literal);

    t.start = t.cursor;
    t.literal_line = t.line;
    t.literal_line_start = t.line_start;

    const byte = t.read();

    if (byte == '{') {
        const second = t.read();

        t.unread(second);
        t.unread(byte);

        if (second != '{') {
            try field_open(t);

            return t.regular();
        }
    } else {
        t.unread(byte);
    }

    if (middle_ends(t)) {
        t.mode -= 1;

        return t.token(literal_kind(mode, .fstring_end), t.start, t.cursor);
    }

    return middle_text(t);
}

pub fn prefixed(tokenizer: *Tokenizer, quote: u8, prefixes: Prefixes) FailedError!Token {
    assert(quote == '"' or quote == '\'');

    if (prefixes.conflict()) |format| {
        const start = tokenizer.start.?;
        const column = if (tokenizer.version.at_least(.py315))
            tokenizer.characters_between(.{ .end = start, .start = tokenizer.line_start }) + 1
        else
            tokenizer.size_between(.{ .end = start, .start = tokenizer.line_start }) + 1;

        return tokenizer.fail_at(
            .{ .column = column, .end = tokenizer.cursor - 1 },
            format,
            &.none,
        );
    }

    const is_formatted = prefixes.has_format or prefixes.has_template;
    const is_scanned = !is_formatted or !tokenizer.version.at_least(.py312);
    if (is_scanned) return scan(tokenizer, quote);

    return literal_open(tokenizer, quote, prefixes);
}

pub fn scan(tokenizer: *Tokenizer, byte: u8) FailedError!Token {
    assert(byte == '"' or byte == '\'');
    assert(tokenizer.start != null);

    tokenizer.literal_line = tokenizer.line;
    tokenizer.literal_line_start = tokenizer.line_start;

    var end_size: u8 = 0;
    var has_escaped_quote = false;
    const quote = quote_open(tokenizer, byte, &end_size);

    for (0..tokenizer.text_end - tokenizer.window.start + 1) |_| {
        if (end_size == quote.size) break;

        const next = tokenizer.read();
        const is_unterminated = next == null or (quote.size == 1 and next == '\n');

        if (is_unterminated) {
            return scan_fail(tokenizer, quote, next, has_escaped_quote);
        }

        if (next == byte) {
            end_size += 1;
        } else {
            end_size = 0;

            if (next == '\\') has_escaped_quote = tokenizer.read() == byte or has_escaped_quote;
        }
    }

    assert(end_size == quote.size);

    return tokenizer.token(.string, tokenizer.start, tokenizer.cursor);
}

fn field_open(t: *Tokenizer) FailedError!void {
    const mode = &t.modes[t.mode];

    mode.expression_depth += 1;

    if (mode.expression_depth >= expression_depth_max) {
        return fail(t, "%c-string: expressions nested too deeply", .none);
    }

    mode.is_literal = false;
}

fn literal_kind(mode: *const Mode, kind: TokenKind) TokenKind {
    if (!mode.is_template) return kind;

    return switch (kind) {
        .fstring_end => .tstring_end,
        .fstring_middle => .tstring_middle,
        .fstring_start => .tstring_start,
        else => unreachable,
    };
}

fn literal_open(t: *Tokenizer, byte: u8, prefixes: Prefixes) FailedError!Token {
    assert(byte == '"' or byte == '\'');
    assert(t.version.at_least(.py312));

    t.literal_line = t.line;
    t.literal_line_start = t.line_start;

    var end_size: u8 = 0;
    const quote = quote_open(t, byte, &end_size);

    if (end_size > 0) t.unread(byte);

    if (t.mode + 1 >= tokenizer_module.modes_max) {
        return t.fail(
            if (t.version.at_least(.py314))
                "too many nested f-strings or t-strings"
            else
                "too many nested f-strings",
            &.none,
        );
    }

    t.mode += 1;
    t.modes[t.mode] = .{
        .brace_depth = 0,
        .expression_depth = -1,
        .line_first = t.line,
        .line_start_first = t.line_start,
        .is_format_specification = false,
        .is_literal = true,
        .is_raw = prefixes.has_raw,
        .is_template = prefixes.has_template,
        .quote = quote.byte,
        .quote_size = quote.size,
        .start = t.start.?,
    };

    return t.token(
        if (prefixes.has_template) .tstring_start else .fstring_start,
        t.start,
        t.cursor,
    );
}

fn middle_brace(t: *Tokenizer, is_specification: bool) FailedError!Token {
    const mode = &t.modes[t.mode];
    const next = t.read();
    const is_doubled = next == '{' and !is_specification;

    if (is_doubled) {
        return t.token(literal_kind(mode, .fstring_middle), t.start, t.cursor - 1);
    }

    t.unread(next);
    t.unread('{');

    try field_open(t);

    mode.is_format_specification = false;

    return t.token(literal_kind(mode, .fstring_middle), t.start, t.cursor);
}

fn middle_close(t: *Tokenizer, options: struct { is_named: bool, is_specification: bool }) Token {
    const mode = &t.modes[t.mode];
    const kind = literal_kind(mode, .fstring_middle);

    if (options.is_named) return t.token(kind, t.start, t.cursor);

    const next = t.read();
    const is_doubled = next == '}' and !options.is_specification and mode.brace_depth == 0;

    if (is_doubled) {
        return t.token(kind, t.start, t.cursor - 1);
    }

    t.unread(next);
    t.unread('}');

    mode.is_literal = false;

    if (t.version.at_least(.py313)) mode.is_format_specification = false;

    return t.token(kind, t.start, t.cursor);
}

fn middle_ends(t: *Tokenizer) bool {
    const mode = &t.modes[t.mode];

    assert(mode.quote_size == 1 or mode.quote_size == 3);

    for (0..mode.quote_size) |_| {
        const byte = t.read();

        if (byte != mode.quote) {
            t.unread(byte);

            return false;
        }
    }

    return true;
}

fn middle_escape(t: *Tokenizer) bool {
    const next = t.read();
    const is_brace = next == '{' or next == '}';

    if (is_brace) {
        t.unread(next);

        return false;
    }

    const is_plain = t.modes[t.mode].is_raw or next != 'N';
    if (is_plain) return false;

    const brace = t.read();

    if (brace == '{') return true;

    t.unread(brace);

    return false;
}

fn middle_fail(t: *Tokenizer, byte: ?u8) FailedError {
    const mode = &t.modes[t.mode];
    const line = t.line;

    assert(byte == null or byte == '\n');

    t.cursor = mode.start + 1;
    t.line = mode.line_first;
    t.line_start = mode.line_start_first;

    if (mode.quote_size == 1) {
        return fail(
            t,
            "unterminated %c-string literal (detected at line %d)",
            .{ .number = line },
        );
    }

    const failed = fail(
        t,
        "unterminated triple-quoted %c-string literal (detected at line %d)",
        .{ .number = line },
    );

    if (byte == null) t.done = .string_end_file;

    return failed;
}

fn middle_line(t: *Tokenizer) FailedError!Token {
    const mode = &t.modes[t.mode];
    const is_line_bound = mode.quote_size == 1 and t.version.at_least(.py313);

    if (is_line_bound) {
        const prefix: u21 = if (mode.is_template) 't' else 'f';

        return fail(
            t,
            "%c-string: newlines are not allowed in format specifiers for single quoted %c-strings",
            .{ .characters = .{ prefix, 0 } },
        );
    }

    t.unread('\n');

    mode.is_format_specification = false;
    mode.is_literal = false;

    return t.token(literal_kind(mode, .fstring_middle), t.start, t.cursor);
}

fn middle_text(t: *Tokenizer) FailedError!Token {
    const mode = &t.modes[t.mode];
    var end_size: u8 = 0;
    var is_named = false;

    for (0..t.text_end - t.window.start + 1) |_| {
        if (end_size == mode.quote_size) break;

        const byte = t.read();
        const is_specification = mode.is_format_specification and mode.expression_depth >= 0;
        const is_unterminated = byte == null or (mode.quote_size == 1 and byte == '\n');

        if (is_unterminated) {
            const is_line_end = is_specification and byte == '\n';
            if (is_line_end) return middle_line(t);

            return middle_fail(t, byte);
        }

        if (byte == mode.quote) {
            end_size += 1;

            continue;
        }

        end_size = 0;

        switch (byte.?) {
            '{' => return middle_brace(t, is_specification),
            '}' => return middle_close(t, .{
                .is_named = is_named,
                .is_specification = is_specification,
            }),
            '\\' => is_named = middle_escape(t) or is_named,
            else => {},
        }
    }

    for (0..mode.quote_size) |_| t.unread(mode.quote);

    return t.token(literal_kind(mode, .fstring_middle), t.start, t.cursor);
}

fn quote_open(tokenizer: *Tokenizer, byte: u8, end_size: *u8) Quote {
    assert(byte == '"' or byte == '\'');
    assert(end_size.* == 0);

    const second = tokenizer.read();

    if (second != byte) {
        tokenizer.unread(second);

        return .{ .byte = byte, .size = 1 };
    }

    const third = tokenizer.read();

    if (third == byte) return .{ .byte = byte, .size = 3 };

    tokenizer.unread(third);

    end_size.* = 1;

    return .{ .byte = byte, .size = 1 };
}

fn scan_fail(
    t: *Tokenizer,
    quote: Quote,
    byte: ?u8,
    has_escaped_quote: bool,
) FailedError {
    assert(byte == null or byte == '\n');

    if (!t.version.at_least(.py310)) {
        t.cursor = t.line_end;

        const is_file_end = byte == null and quote.size == 3;
        t.done = if (is_file_end) .string_end_file else .string_end_line;

        return error.Failed;
    }

    const line = t.line;

    t.cursor = t.start.? + 1;
    t.line = t.literal_line;
    t.line_start = t.literal_line_start;

    if (t.mode > 0) {
        const mode = &t.modes[t.mode];
        const is_enclosing = mode.quote == quote.byte and mode.quote_size == quote.size;
        if (is_enclosing) return scan_fail_field(t);
    }

    const is_hinted = has_escaped_quote and t.version.at_least(.py313);
    const format = if (quote.size == 3)
        "unterminated triple-quoted string literal (detected at line %d)"
    else if (is_hinted)
        "unterminated string literal (detected at line %d); " ++
            "perhaps you escaped the end quote?"
    else
        "unterminated string literal (detected at line %d)";

    const failed = t.fail(format, &.{ .number = line });

    if (byte == null) {
        t.done = if (quote.size == 3) .string_end_file else .string_end_line;
    }

    return failed;
}

fn scan_fail_field(t: *Tokenizer) FailedError {
    assert(t.mode > 0);

    if (t.version.at_least(.py315)) {
        const mode = &t.modes[t.mode];
        const level = @as(i32, t.level) - mode.brace_depth + mode.expression_depth;
        const is_known = level >= 0 and level < tokenizer_module.levels_max;
        const bracket_line = if (is_known) t.brackets[@intCast(level)].line else t.line;

        if (bracket_line != t.line) {
            return fail(
                t,
                "%c-string: expecting '}' to close '{' on line %d",
                .{ .number = bracket_line },
            );
        }
    }

    return fail(t, "%c-string: expecting '}'", .none);
}

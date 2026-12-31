const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Kind = @import("kind.zig").Kind;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../token.zig");
const escape = @import("escape.zig");
const scan = @import("../../text.zig").scan;
const unicode = @import("../../text.zig").unicode;
const unicode_versions = @import("unicode_versions.zig");

const RadixKind = enum {
    binary,
    hex,
    octal,
};

const ByteRange = struct {
    end: u32,
    start: u32,
};

const DigitRun = struct {
    end: u32,
    fault: ?u32,
    nonzero_first: ?u32,
};

const FStringContext = struct {
    expression_end: ?u32,
    expression_has_scanner_error: bool,
    expression_has_token: bool,
    expression_mismatched: bool,
    expression_start: ?u32,
    outer_end: u32,
    outer_from: u32,
    outer_start: u32,
    outer_to: u32,
    specification_colon: ?u32,
};

const FStringDelim = struct {
    byte: u8,
    width: u8,
};

const FStringStep = enum {
    closed,
    inside,
    opened,
    outside,
};

const FStringStack = struct {
    delims: [fstring_depth_max]FStringDelim = undefined,
    depth: u32 = 0,

    fn step(stack: *FStringStack, source: []const u8, kind: Kind, token: Token) FStringStep {
        assert(source.len <= std.math.maxInt(u32));
        assert(token.end() <= source.len);

        if (kind == .f_string_start) {
            if (stack.depth < fstring_depth_max) {
                stack.delims[stack.depth] = fstring_delim_of(source, token);
            }

            stack.depth += 1;

            return .opened;
        }

        if (stack.depth == 0) return .outside;

        if (kind == .f_string_end) {
            stack.depth -= 1;

            return .closed;
        }

        if (kind == .error_token) {
            if (stack.depth <= fstring_depth_max) {
                if (fstring_delim_matches(stack.delims[stack.depth - 1], source, token)) {
                    stack.depth -= 1;

                    return .closed;
                }
            }
        }

        return .inside;
    }
};

const FStringReparseKind = enum {
    parser,
    tokenizer,
};

const FStringReparse = struct {
    kind: FStringReparseKind,
    offset: u32,
};

const FStringRange = struct {
    from: u32,
    outer_end: u32,
    outer_start: u32,
    target: u32,
    to: u32,
};

const FStringBuildState = struct {
    brackets: [fstring_bracket_max]u8 = undefined,
    captured: bool = false,
    expression_brackets: u32 = 0,
    in_expression: bool = false,
};

const BracketEntry = struct {
    kind: u8,
    offset: u32,
};

const IndentErrorKind = enum {
    deep,
    tab,
    unindent,
};

const IndentMeasure = struct {
    alternate: u32,
    column: u32,
};

const PriorityState = struct {
    brackets: [bracket_stack_max]BracketEntry = undefined,
    count: u32 = 0,
    quote_limit: ?u32 = null,
};

const PriorityAction = union(enum) {
    keep,
    none,
    replace: Span,
    stop,
};

const FStringTrack = union(enum) {
    keep,
    replace: Span,
    stop,
};

const FetchReach = struct {
    eof: bool,
    limit: u32,
    line: u32,
};

const BetweenMatch = struct {
    closing_index: usize,
    span: Span,
};

const BetweenScan = union(enum) {
    matched: BetweenMatch,
    none,
    stopped: u32,
};

const ExprMode = enum {
    after_await,
    after_factor,
    after_not,
    operand,
    operator,
};

const ExprScanKind = enum {
    complete,
    eof_in_bracket,
    failed,
    incomplete_if,
};

const ExprScanOptions = struct {
    allow_named: bool = false,
    allow_star: bool = false,
    allow_start_string: bool = true,
    open_depth: u32 = 0,
};

const ExprScanResult = struct {
    end_offset: u32,
    index_next: u32,
    kind: ExprScanKind,
};

const ExprScanState = struct {
    brackets: [bracket_stack_max]u8 = undefined,
    depth: u32 = 0,
    end_last: u32 = 0,
    mode: ExprMode = .operand,
    pending_if: u32 = 0,
    started: bool = false,
};

const ExprStep = union(enum) {
    advance: u32,
    done: ExprScanResult,
};

const LambdaParamState = struct {
    after_equal: bool = false,
    depth_local: u32 = 0,
    expect_parameter: bool = true,
};

const TestSpan = struct {
    column: u32,
    line: u32,
};

const TestToken = struct {
    kind: Kind,
    text: []const u8,
};

const TestBuffer = struct {
    count: usize = 0,
    position: u32 = 0,
    raw: [512]Kind = undefined,
    source: [512]u8 = undefined,
    tokens: [512]Token = undefined,

    fn push_byte(buffer: *TestBuffer, byte: u8, kind: Kind) void {
        assert(buffer.position < buffer.source.len);
        assert(buffer.count < buffer.tokens.len);

        buffer.source[buffer.position] = byte;

        buffer.tokens[buffer.count] = .{
            .kind = .identifier,
            .length = 1,
            .offset = buffer.position,
        };

        buffer.raw[buffer.count] = kind;
        buffer.position += 1;
        buffer.count += 1;
    }
};

const number_followers = std.StaticStringMap(void).initComptime(.{
    .{ "and", {} },
    .{ "else", {} },
    .{ "for", {} },
    .{ "if", {} },
    .{ "in", {} },
    .{ "is", {} },
    .{ "not", {} },
    .{ "or", {} },
});

const fstring_bracket_max: u32 = 200;
const fstring_depth_max: u32 = 64;
const bracket_stack_max: u32 = 256;
const indent_stack_max: u32 = 100;
const tab_width: u32 = 8;
pub const detail_ast_38: u8 = 252;
pub const detail_comma_hint: u8 = 254;
pub const detail_juxta_314: u8 = 253;
const test_tokens_max: usize = 64;

pub fn apply(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    diagnostics: *ArrayType(Diagnostic),
    version: PythonVersion,
) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);

    if (diagnostics.count() == 0) return;

    const earliest_index = earliest_diagnostic_index(diagnostics.const_slice());
    const earliest_original = diagnostics.const_slice()[earliest_index];
    const indent_first = is_indent_diagnostic(source, earliest_original);
    var fstring_limit: ?u32 = null;

    for (diagnostics.slice(), 0..) |*diagnostic, index| {
        adjust_indent_diagnostic(source, tokens, raw, diagnostic, version);

        if (version.at_least(.py312)) {
            adjust_error_token(source, tokens, raw, diagnostic, version);
            _ = adjust_fstring_diagnostic(source, tokens, raw, diagnostic, version);
        } else {
            const limit = adjust_fstring_diagnostic(source, tokens, raw, diagnostic, version);

            if (index == earliest_index) fstring_limit = limit;

            adjust_error_token(source, tokens, raw, diagnostic, version);
        }
    }

    if (indent_first) {
        diagnostics.buffer[0] = diagnostics.buffer[earliest_index];
        diagnostics.item_count = 1;

        return;
    }

    if (version == .py38) {
        if (is_backslash_diagnostic(source, earliest_original)) {
            collapse_backslash_38(source, diagnostics);
        }
    }

    if (version.at_least(.py310)) {
        if (prioritize_310(source, tokens, raw, diagnostics, fstring_limit, version)) return;
    }

    if (version.at_least(.py311)) {
        if (!version.at_least(.py314)) invalid_star_trailer_311(tokens, raw, diagnostics);
    }

    if (version.at_least(.py314)) {
        words_between_strings_314(source, tokens, raw, diagnostics);
    }
}

fn is_indent_diagnostic(source: []const u8, diagnostic: Diagnostic) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(diagnostic.span.offset <= source.len);

    if (diagnostic.kind == .unexpected_indent) return true;
    if (diagnostic.found != Kind.error_token.to_u16()) return false;
    if (diagnostic.span.length == 0) return false;
    if (diagnostic.span.end() > source.len) return false;
    return all_indent_bytes(diagnostic.span.text(source));
}

fn is_backslash_diagnostic(source: []const u8, diagnostic: Diagnostic) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(diagnostic.span.offset <= source.len);

    if (diagnostic.found != Kind.error_token.to_u16()) return false;
    if (diagnostic.span.length == 0) return false;
    if (diagnostic.span.end() > source.len) return false;
    return source[diagnostic.span.offset] == '\\';
}

pub fn eof_span(source: []const u8, version: PythonVersion) Span {
    assert(source.len <= std.math.maxInt(u32));

    const end: u32 = @intCast(source.len);
    const has_crlf = source.len >= 2 and source[source.len - 2] == '\r' and
        source[source.len - 1] == '\n';

    if (has_crlf) {
        if (version.at_least(.py312)) return .{ .offset = end - 2, .length = 0 };
        return .{ .offset = end, .length = 0 };
    }

    if (source.len >= 1) {
        if (source[source.len - 1] == '\n') return .{ .offset = end - 1, .length = 0 };
    }

    assert(end == source.len);

    return .{ .offset = end, .length = 0 };
}

pub fn number_error_span(source: []const u8, start: u32, version: PythonVersion) ?Span {
    assert(source.len <= std.math.maxInt(u32));
    assert(start < source.len);

    const first = source[start];
    const is_dot_float = first == '.' and start + 1 < source.len and
        std.ascii.isDigit(source[start + 1]);

    if (!std.ascii.isDigit(first)) {
        if (!is_dot_float) return null;
    }

    if (first == '0') {
        if (radix_of(scan.byte_at(source, start + 1))) |radix| {
            return number_radix_error(source, start, radix, version);
        }
    }

    return number_decimal_error(source, start, is_dot_float, version);
}

fn adjust_error_token(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    diagnostic: *Diagnostic,
    version: PythonVersion,
) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);

    if (diagnostic.found != Kind.error_token.to_u16()) return;

    const span = diagnostic.span;
    if (span.length == 0) return;
    if (span.end() > source.len) return;

    const byte = source[span.offset];

    if (byte == '\\') {
        diagnostic.span = backslash_error_span(source, span, version);

        return;
    }

    const is_number = std.ascii.isDigit(byte) or
        (byte == '.' and span.length >= 2 and std.ascii.isDigit(source[span.offset + 1]));

    if (is_number) {
        if (number_error_span(source, span.offset, version)) |adjusted| {
            diagnostic.span = adjusted;
        } else {
            diagnostic.span = .{ .offset = span.end(), .length = 0 };
        }

        return;
    }

    if (!version.at_least(.py310)) {
        const text = span.text(source);

        if (is_string_token_bytes(text)) {
            if (!scan.string_is_terminated(text, .escaped)) {
                if (is_triple_string_bytes(text)) {
                    diagnostic.span = eof_span(source, version);
                } else {
                    diagnostic.span = .{ .offset = span.end(), .length = 0 };
                }

                return;
            }
        }
    }

    if (!version.at_least(.py314)) {
        adjust_non_ascii_token(source, tokens, raw, diagnostic, version);
    }
}

fn backslash_error_span(source: []const u8, span: Span, version: PythonVersion) Span {
    assert(span.end() <= source.len);
    assert(source[span.offset] == '\\');

    if (span.end() == source.len) {
        if (span.length == 1) return .{ .offset = @intCast(source.len), .length = 0 };
        return .{ .offset = span.offset + 1, .length = 0 };
    }

    if (version == .py38) {
        return .{ .offset = line_end_of(source, span.offset + 1), .length = 0 };
    }

    return .{ .offset = span.offset + 1, .length = 0 };
}

fn radix_of(byte: ?u8) ?RadixKind {
    const held = byte orelse return null;

    return switch (held) {
        'b', 'B' => .binary,
        'o', 'O' => .octal,
        'x', 'X' => .hex,
        else => null,
    };
}

fn is_radix_valid(radix: RadixKind, byte: u8) bool {
    return switch (radix) {
        .binary => byte == '0' or byte == '1',
        .octal => byte >= '0' and byte <= '7',
        .hex => std.ascii.isHex(byte),
    };
}

fn is_radix_bad_digit(radix: RadixKind, byte: u8) bool {
    return switch (radix) {
        .binary => byte >= '2' and byte <= '9',
        .octal => byte == '8' or byte == '9',
        .hex => false,
    };
}

fn number_radix_error(
    source: []const u8,
    start: u32,
    radix: RadixKind,
    version: PythonVersion,
) ?Span {
    assert(start + 1 < source.len);
    assert(source[start] == '0');

    var position: u32 = start + 2;
    var has_digit = false;

    while (position < source.len) {
        const byte = source[position];

        if (byte == '_') {
            if (scan.byte_at(source, position + 1)) |next| {
                if (is_radix_valid(radix, next)) {
                    position += 2;
                    has_digit = true;

                    continue;
                }

                if (is_radix_bad_digit(radix, next)) {
                    const target = if (version.at_least(.py310)) position + 1 else position;

                    return .{ .offset = target, .length = 0 };
                }
            }

            return .{ .offset = position, .length = 0 };
        }

        if (is_radix_valid(radix, byte)) {
            position += 1;
            has_digit = true;

            continue;
        }

        if (is_radix_bad_digit(radix, byte)) {
            if (!has_digit) {
                if (!version.at_least(.py310)) return .{ .offset = start + 1, .length = 0 };
            }

            return .{ .offset = position, .length = 0 };
        }

        break;
    }

    if (!has_digit) return .{ .offset = start + 1, .length = 0 };

    if (number_follower_invalid(source, position, version)) {
        return .{ .offset = position - 1, .length = 0 };
    }

    return null;
}

fn number_decimal_error(
    source: []const u8,
    start: u32,
    is_dot_float: bool,
    version: PythonVersion,
) ?Span {
    assert(start < source.len);
    assert(source.len <= std.math.maxInt(u32));

    var position = start;
    var is_float = is_dot_float;
    var bare_exponent = false;
    var nonzero_first: ?u32 = null;

    if (!is_float) {
        const int_run = decimal_digits_scan(source, position);
        if (int_run.fault) |at| return .{ .offset = at, .length = 0 };

        position = int_run.end;
        nonzero_first = int_run.nonzero_first;
    }

    if (scan.byte_at(source, position) == '.') {
        is_float = true;

        const frac = decimal_fraction_scan(source, position + 1);
        if (frac.fault) |at| return .{ .offset = at, .length = 0 };

        position = frac.end;
    }

    if (scan.byte_at(source, position)) |byte| {
        if (is_exponent_byte(byte)) {
            const exp = decimal_exponent_scan(source, position);
            if (exp.fault) |at| return .{ .offset = at, .length = 0 };

            if (exp.end > position) {
                is_float = true;
                position = exp.end;
            } else {
                bare_exponent = true;
            }
        }
    }

    if (scan.byte_at(source, position)) |byte| {
        if (is_imaginary_byte(byte)) {
            is_float = true;
            position += 1;
        }
    }

    if (!is_float) {
        if (!bare_exponent) {
            if (leading_zero_error_span(
                source,
                nonzero_first,
                .{ .position = position, .start = start },
                version,
            )) |span| return span;
        }
    }

    if (number_follower_invalid(source, position, version)) {
        return .{ .offset = position - 1, .length = 0 };
    }

    return null;
}

fn leading_zero_error_span(
    source: []const u8,
    nonzero_first: ?u32,
    bounds: struct { position: u32, start: u32 },
    version: PythonVersion,
) ?Span {
    assert(bounds.start < source.len);
    assert(bounds.position > bounds.start);
    assert(bounds.position <= source.len);
    if (nonzero_first) |nonzero| assert(nonzero < bounds.position);

    if (source[bounds.start] != '0') return null;

    const nonzero = nonzero_first orelse return null;

    assert(nonzero > bounds.start);

    if (version.at_least(.py310)) return .between(.{ .start = bounds.start, .stop = nonzero });
    return .{ .offset = bounds.position - 1, .length = 0 };
}

fn decimal_fraction_scan(source: []const u8, start: u32) DigitRun {
    assert(start <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (scan.byte_at(source, start)) |digit| {
        if (std.ascii.isDigit(digit)) return decimal_digits_scan(source, start);
    }

    return .{ .end = start, .fault = null, .nonzero_first = null };
}

fn is_exponent_byte(byte: u8) bool {
    return byte == 'e' or byte == 'E';
}

fn is_imaginary_byte(byte: u8) bool {
    return byte == 'j' or byte == 'J';
}

fn decimal_digits_scan(source: []const u8, start: u32) DigitRun {
    assert(start < source.len);
    assert(std.ascii.isDigit(source[start]));

    var position = start;
    var nonzero_first: ?u32 = null;

    while (position < source.len) {
        const byte = source[position];

        if (std.ascii.isDigit(byte)) {
            if (byte != '0') {
                if (nonzero_first == null) nonzero_first = position;
            }

            position += 1;

            continue;
        }

        if (byte == '_') {
            if (scan.byte_at(source, position + 1)) |next| {
                if (std.ascii.isDigit(next)) {
                    position += 1;

                    continue;
                }
            }

            return .{ .end = position, .fault = position, .nonzero_first = nonzero_first };
        }

        break;
    }

    assert(position > start);

    return .{ .end = position, .fault = null, .nonzero_first = nonzero_first };
}

fn decimal_exponent_scan(source: []const u8, exponent_position: u32) DigitRun {
    assert(exponent_position < source.len);
    assert(source[exponent_position] == 'e' or source[exponent_position] == 'E');

    const next = scan.byte_at(source, exponent_position + 1) orelse {
        return .{ .end = exponent_position, .fault = null, .nonzero_first = null };
    };

    const is_sign = next == '+' or next == '-';

    if (is_sign) {
        const digits = exponent_position + 2;

        if (digits < source.len) {
            if (std.ascii.isDigit(source[digits])) return decimal_digits_scan(source, digits);
        }

        return .{
            .end = exponent_position + 1,
            .fault = exponent_position + 1,
            .nonzero_first = null,
        };
    }

    if (std.ascii.isDigit(next)) return decimal_digits_scan(source, exponent_position + 1);
    return .{ .end = exponent_position, .fault = null, .nonzero_first = null };
}

fn number_follower_invalid(source: []const u8, position: u32, version: PythonVersion) bool {
    assert(position <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!version.at_least(.py310)) return false;
    if (position >= source.len) return false;

    const byte = source[position];
    if (byte >= 0x80) return version == .py310;
    if (std.ascii.isDigit(byte)) return true;
    if (!std.ascii.isAlphabetic(byte)) {
        if (byte != '_') return false;
    }

    const stop = identifier_end_of(source, position, version);
    return !number_followers.has(source[position..stop]);
}

fn identifier_end_of(source: []const u8, start: u32, version: PythonVersion) u32 {
    assert(start < source.len);
    assert(source.len <= std.math.maxInt(u32));

    var position = start;

    while (position < source.len) {
        const byte = source[position];

        if (byte < 0x80) {
            if (!scan.is_identifier_part(byte)) break;

            position += 1;

            continue;
        }

        const scalar = unicode.decode(source, position) orelse break;
        if (!unicode_versions.is_continue(scalar.value, version)) break;

        position += scalar.width;
    }

    assert(position >= start);
    assert(position <= source.len);

    return position;
}

fn adjust_non_ascii_token(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    diagnostic: *Diagnostic,
    version: PythonVersion,
) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);

    const span = diagnostic.span;
    const text = span.text(source);
    const quote_like = is_string_token_bytes(text);

    if (quote_like) {
        if (std.unicode.utf8ValidateSlice(text)) return;

        diagnostic.span = invalid_utf8_string_span(source, tokens, raw, span, version);

        return;
    }

    if (text[0] < 0x80) return;

    const valid_utf8 = std.unicode.utf8ValidateSlice(text);

    if (valid_utf8) {
        if (version != .py38) return;
    }

    if (identifier_run_span(source, span.offset, version, !valid_utf8)) |adjusted| {
        diagnostic.span = adjusted;
    }
}

fn is_triple_string_bytes(bytes: []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));

    const limit = @min(bytes.len, 2);
    var index: usize = 0;

    while (index < limit) : (index += 1) {
        if (!std.ascii.isAlphabetic(bytes[index])) break;
    }

    assert(index <= limit);

    if (index + 3 > bytes.len) return false;

    const quote = bytes[index];
    return (quote == '\'' or quote == '"') and bytes[index + 1] == quote and
        bytes[index + 2] == quote;
}

fn is_string_token_bytes(bytes: []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));

    const limit = @min(bytes.len, 2);
    var index: usize = 0;

    while (index < limit) : (index += 1) {
        if (!std.ascii.isAlphabetic(bytes[index])) break;
    }

    assert(index <= limit);

    if (index >= bytes.len) return false;
    return bytes[index] == '\'' or bytes[index] == '"';
}

fn is_bytes_string_prefix(bytes: []const u8) bool {
    assert(bytes.len > 0);
    assert(bytes.len <= std.math.maxInt(u32));

    const limit = @min(bytes.len, 2);
    var index: usize = 0;

    while (index < limit) : (index += 1) {
        switch (std.ascii.toLower(bytes[index])) {
            'b' => return true,
            '\'', '"' => return false,
            else => {},
        }
    }

    return false;
}

fn invalid_utf8_string_span(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    span: Span,
    version: PythonVersion,
) Span {
    assert(span.end() <= source.len);
    assert(tokens.len == raw.len);

    if (version.at_least(.py312)) return span;

    const literal_bytes = span.length > 0 and is_bytes_string_prefix(span.text(source));

    if (version == .py38) {
        if (literal_bytes) return .{ .offset = span.offset, .length = 0 };

        const start = string_concat_start(tokens, raw, span.offset);

        return .{ .offset = start, .length = 0 };
    }

    if (version == .py311) {
        if (literal_bytes) return span;

        const start_line_start = line_start_of(source, span.offset);
        const end_line_start = line_start_of(source, span.end());
        const end_line_stop = line_end_of(source, end_line_start);
        const text = source[start_line_start..end_line_stop];
        const end_line = source[end_line_start..end_line_stop];
        const raw_column = (span.end() - end_line_start) + 1;
        const target = utf8_replace_column(text, raw_column);
        const mapped = end_line_start + column_to_offset(end_line, target);

        assert(end_line_start >= start_line_start);
        assert(mapped <= end_line_stop);

        return .{ .offset = mapped, .length = 0 };
    }

    return .{ .offset = span.end(), .length = 0 };
}

fn string_concat_start(tokens: []const Token, raw: []const Kind, offset: u32) u32 {
    assert(tokens.len == raw.len);
    assert(offset < std.math.maxInt(u32));

    var index: usize = 0;

    while (index < tokens.len) : (index += 1) {
        if (tokens[index].offset == offset) break;
    }

    if (index >= tokens.len) return offset;

    var start = offset;

    while (index > 0) {
        index -= 1;

        switch (raw[index]) {
            .comment => continue,
            .string_bytes, .string_plain, .f_string_start, .f_string_end, .f_string_middle => {
                start = tokens[index].offset;
            },
            else => break,
        }
    }

    assert(start <= offset);

    return start;
}

fn identifier_run_span(
    source: []const u8,
    offset: u32,
    version: PythonVersion,
    invalid_utf8: bool,
) ?Span {
    assert(offset < source.len);
    assert(source.len <= std.math.maxInt(u32));

    const first = source[offset];
    const starts_ident = first >= 0x80 or std.ascii.isAlphabetic(first) or first == '_';
    if (!starts_ident) return null;

    const line_stop = line_end_of(source, offset);
    var run_end = offset;

    while (run_end < line_stop) {
        if (!is_potential_ident_byte(source[run_end])) break;

        run_end += 1;
    }

    if (run_end <= offset) return null;

    if (version == .py38) {
        const last = character_start_last(source, .{ .end = run_end, .start = offset });

        return .{ .offset = last, .length = 0 };
    }

    if (!invalid_utf8) return null;

    if (version.at_least(.py311)) {
        const line_start = line_start_of(source, offset);
        const line = source[line_start..line_stop];
        const raw_column = run_end - line_start;
        const target = utf8_replace_column(line, raw_column);
        const mapped = line_start + column_to_offset(line, target);

        return .{ .offset = mapped, .length = 0 };
    }

    return .{ .offset = run_end - 1, .length = 0 };
}

fn character_start_last(source: []const u8, range: ByteRange) u32 {
    assert(range.start < range.end);
    assert(range.end <= source.len);

    var position = range.start;
    var last = range.start;

    while (position < range.end) {
        last = position;

        if (source[position] < 0x80) {
            position += 1;

            continue;
        }

        if (unicode.decode(source, position)) |scalar| {
            position += scalar.width;
        } else {
            position += 1;
        }
    }

    assert(last >= range.start);
    assert(last < range.end);

    return last;
}

fn is_potential_ident_byte(byte: u8) bool {
    if (byte >= 0x80) return true;
    return std.ascii.isAlphanumeric(byte) or byte == '_';
}

pub fn utf8_replace_column(line: []const u8, raw_column_bytes: u32) u32 {
    assert(line.len <= std.math.maxInt(u32));
    assert(raw_column_bytes <= line.len + 1);

    var position: u32 = 0;
    var encoded: u32 = 0;
    var chars: u32 = 0;

    while (position < line.len) {
        if (line[position] == '\r') {
            const crlf = position + 1 < line.len and line[position + 1] == '\n';

            position += if (crlf) 2 else 1;
            encoded += 1;
        } else if (unicode.decode(line, position)) |scalar| {
            position += scalar.width;
            encoded += scalar.width;
        } else {
            position += 1;
            encoded += 3;
        }

        chars += 1;

        if (encoded >= raw_column_bytes) {
            assert(chars >= 1);

            return chars;
        }
    }

    const result = chars + 1;

    assert(result >= 1);

    return result;
}

pub fn column_to_offset(line: []const u8, target_column: u32) u32 {
    assert(line.len <= std.math.maxInt(u32));
    assert(target_column >= 1);

    var chars: u32 = 1;
    var position: u32 = 0;

    while (position < line.len) : (position += 1) {
        if (chars == target_column) return position;

        if ((line[position] & 0xC0) != 0x80) chars += 1;
    }

    return @intCast(line.len);
}

fn fstring_delim_of(source: []const u8, token: Token) FStringDelim {
    assert(source.len <= std.math.maxInt(u32));
    assert(token.end() <= source.len);

    const text = token.text(source);
    var width: u8 = 0;
    var quote: u8 = '\'';

    for (text) |byte| {
        const is_quote = byte == '\'' or byte == '"';

        if (is_quote) {
            quote = byte;
            width +|= 1;
        }
    }

    assert(width >= 1);

    return .{ .byte = quote, .width = width };
}

fn fstring_delim_matches(delim: FStringDelim, source: []const u8, token: Token) bool {
    assert(delim.width >= 1);
    assert(token.end() <= source.len);

    if (token.length != delim.width) return false;

    for (token.text(source)) |byte| {
        if (byte != delim.byte) return false;
    }

    return true;
}

fn adjust_fstring_diagnostic(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    diagnostic: *Diagnostic,
    version: PythonVersion,
) ?u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);

    const closes = version.at_least(.py312) and diagnostic.found == Kind.f_string_end.to_u16();
    if (closes) return null;

    const context = fstring_context(source, tokens, raw, diagnostic.span.offset) orelse return null;
    const is_outer_walrus = diagnostic.found == Kind.colon_equal.to_u16() and
        diagnostic.span.offset == context.outer_start and
        diagnostic.span.end() == context.outer_end;
    if (is_outer_walrus) return null;

    if (version.at_least(.py312)) {
        adjust_fstring_312(source, diagnostic, &context);

        return null;
    }

    const unexpected_fstring_start = diagnostic.found == Kind.f_string_start.to_u16() and
        diagnostic.span.offset == context.outer_start;
    if (unexpected_fstring_start) return null;

    const after_offset = fstring_concat_after(
        source,
        tokens,
        raw,
        .{ .outer_from = context.outer_from, .outer_to = context.outer_to },
        version,
    );

    const inside_expression = context.expression_start != null and
        context.expression_end != null and context.expression_has_token and
        !context.expression_has_scanner_error and !context.expression_mismatched and
        diagnostic.span.offset >= context.expression_start.? and
        diagnostic.span.offset <= context.expression_end.?;

    if (inside_expression) {
        if (fstring_reparse_of(source, diagnostic.*, context.expression_end.?, version)) |reparse| {
            const target = fstring_reparse_target(
                source,
                .{
                    .expression_start = context.expression_start.?,
                    .outer_start = context.outer_start,
                },
                reparse,
                version,
            );

            diagnostic.span = .{ .offset = target, .length = 0 };

            return after_offset;
        }
    }

    const fallback = if (version == .py38)
        fstring_concat_start(source, tokens, raw, context.outer_from)
    else
        after_offset;

    diagnostic.span = .{ .offset = fallback, .length = 0 };

    return after_offset;
}

fn fstring_reparse_target(
    source: []const u8,
    options: struct { expression_start: u32, outer_start: u32 },
    reparse: FStringReparse,
    version: PythonVersion,
) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(options.outer_start <= options.expression_start);
    assert(options.expression_start <= reparse.offset);
    assert(reparse.offset <= source.len);

    const prefix = source[options.expression_start..reparse.offset];
    const newline_last = std.mem.findScalarLast(u8, prefix, '\n');
    const use_first_line = version == .py38 or (version == .py39 and reparse.kind == .tokenizer);

    if (newline_last) |nl_index| {
        const relative_column = utf8_char_count(prefix[nl_index + 1 ..]) + 1;
        const line_start = if (use_first_line)
            nth_line_start(source, @intCast(std.mem.count(u8, prefix, "\n")))
        else
            line_start_of(source, reparse.offset);
        const line_end = line_end_of(source, line_start);
        const result = line_start + column_to_offset(source[line_start..line_end], relative_column);

        assert(result <= source.len);

        return result;
    }

    const relative_column = utf8_char_count(prefix) + 2;
    const line_start = if (use_first_line) 0 else line_start_of(source, options.outer_start);
    const line_end = line_end_of(source, line_start);
    const result = line_start + column_to_offset(source[line_start..line_end], relative_column);

    assert(result <= source.len);

    return result;
}

pub fn fstring_reparse_span(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    span: Span,
    version: PythonVersion,
) ?Span {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(span.end() <= source.len);

    if (version.at_least(.py312)) return null;

    const context = fstring_context(source, tokens, raw, span.offset) orelse return null;
    const expression_start = context.expression_start orelse return null;
    const expression_end = context.expression_end orelse return null;
    if (span.offset < expression_start) return null;
    if (span.offset > expression_end) return null;

    const line_anchor = if (version == .py38) context.outer_start else expression_start;

    const target = fstring_reparse_target(
        source,
        .{ .expression_start = expression_start, .outer_start = line_anchor },
        .{ .kind = .parser, .offset = span.offset },
        version,
    );

    assert(target <= source.len);

    return .{ .offset = target, .length = 0 };
}

fn nth_line_start(source: []const u8, line_index: u32) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(line_index <= source.len);

    var remaining = line_index;
    var position: u32 = 0;

    while (position < source.len) : (position += 1) {
        if (remaining == 0) return position;
        if (source[position] == '\n') remaining -= 1;
    }

    assert(position <= source.len);

    return position;
}

fn fstring_reparse_of(
    source: []const u8,
    diagnostic: Diagnostic,
    expression_end: u32,
    version: PythonVersion,
) ?FStringReparse {
    assert(source.len <= std.math.maxInt(u32));
    assert(diagnostic.span.offset <= source.len);
    assert(expression_end <= source.len);
    assert(!version.at_least(.py312));

    if (diagnostic.found != Kind.error_token.to_u16()) {
        return .{ .kind = .parser, .offset = diagnostic.span.offset };
    }

    const span = diagnostic.span;
    if (span.offset >= expression_end) return null;
    if (span.length == 0) return null;
    if (span.end() > source.len) return null;

    const text = span.text(source);
    const first = text[0];

    switch (first) {
        '\\', '#', '\'', '"', '\n', '\r', '}' => return null,
        else => {},
    }

    if (is_string_token_bytes(text)) {
        if (!scan.string_is_terminated(text, .escaped)) return null;
    }

    const is_number = std.ascii.isDigit(first) or
        (first == '.' and span.length >= 2 and std.ascii.isDigit(text[1]));

    if (is_number) {
        if (number_error_span(source, span.offset, version)) |adjusted| {
            return .{ .kind = .tokenizer, .offset = adjusted.offset };
        }

        return .{ .kind = .parser, .offset = span.end() };
    }

    if (first >= 0x80) {
        const invalid_utf8 = !std.unicode.utf8ValidateSlice(text);
        const needs_run = version == .py38 or invalid_utf8;
        const adjusted = if (needs_run)
            identifier_run_span(source, span.offset, version, invalid_utf8) orelse span
        else
            span;

        return .{ .kind = .tokenizer, .offset = adjusted.offset };
    }

    if (span.length == 1) {
        const is_open = first == '(' or first == '[' or first == '{';
        if (is_open) return .{ .kind = .tokenizer, .offset = span.offset };
    }

    return .{ .kind = .parser, .offset = span.offset };
}

fn utf8_char_count(bytes: []const u8) u32 {
    assert(bytes.len <= std.math.maxInt(u32));

    var chars: u32 = 0;

    for (bytes) |byte| {
        if ((byte & 0xC0) != 0x80) chars += 1;
    }

    assert(chars <= bytes.len);

    return chars;
}

fn adjust_fstring_312(
    source: []const u8,
    diagnostic: *Diagnostic,
    context: *const FStringContext,
) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(context.outer_start <= context.outer_end);

    if (diagnostic.found != Kind.error_token.to_u16()) return;

    const span = diagnostic.span;
    const is_open_brace = span.length == 1 and span.offset < source.len and
        source[span.offset] == '{';

    if (is_open_brace) {
        if (context.specification_colon) |colon| {
            diagnostic.span = .{ .offset = colon, .length = 0 };

            return;
        }
    }

    if (span.length > 0) {
        if (span.offset < source.len) {
            const byte = source[span.offset];
            const is_quote = byte == '\'' or byte == '"';

            if (is_quote) diagnostic.span = .{ .offset = span.offset, .length = 0 };
        }
    }
}

fn fstring_context(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    target: u32,
) ?FStringContext {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(target <= source.len);

    var stack: FStringStack = .{};
    var outer_start: u32 = 0;
    var outer_index: u32 = 0;

    for (raw, tokens, 0..) |kind, token, index| {
        const step = stack.step(source, kind, token);

        if (step == .opened) {
            if (stack.depth == 1) {
                outer_start = token.offset;
                outer_index = @intCast(index);
            }
        } else if (step == .closed) {
            const encloses = stack.depth == 0 and target >= outer_start and target < token.end();

            if (encloses) {
                const range: FStringRange = .{
                    .from = outer_index,
                    .outer_end = token.end(),
                    .outer_start = outer_start,
                    .target = target,
                    .to = @intCast(index + 1),
                };

                return build_fstring_context(source, tokens, raw, &range);
            }
        } else {}
    }

    if (stack.depth == 0) return null;
    if (target < outer_start) return null;

    var end_last = tokens[tokens.len - 1].end();
    var stop = tokens.len;

    while (stop > outer_index) {
        stop -= 1;

        const ignored = raw[stop] == .newline or raw[stop] == .dedent or raw[stop] == .comment;

        if (!ignored) {
            end_last = tokens[stop].end();

            break;
        }
    }

    const range: FStringRange = .{
        .from = outer_index,
        .outer_end = end_last,
        .outer_start = outer_start,
        .target = target,
        .to = @intCast(stop + 1),
    };

    return build_fstring_context(source, tokens, raw, &range);
}

fn fstring_concat_start(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    outer_index: u32,
) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(outer_index < tokens.len);

    const open_depth = open_bracket_depth_before(source, tokens, raw, outer_index);
    var start = tokens[outer_index].offset;
    var index: usize = outer_index;

    while (index > 0) {
        index -= 1;

        const kind = raw[index];
        if (kind == .comment) continue;

        if (open_depth > 0) {
            if (is_expression_ignored_in_brackets(kind)) continue;
        }

        const is_string = kind == .string_plain or kind == .string_bytes;

        if (is_string) {
            start = tokens[index].offset;

            continue;
        }

        if (kind == .f_string_end) {
            const matched = match_fstring_start_back(raw, index) orelse break;

            start = tokens[matched].offset;
            index = matched;

            continue;
        }

        break;
    }

    assert(start <= tokens[outer_index].offset);

    return start;
}

fn match_fstring_start_back(raw: []const Kind, end_index: usize) ?usize {
    assert(end_index < raw.len);
    assert(raw[end_index] == .f_string_end);

    var depth: u32 = 1;
    var index = end_index;

    while (index > 0) {
        index -= 1;

        if (raw[index] == .f_string_end) {
            depth += 1;
        } else if (raw[index] == .f_string_start) {
            depth -= 1;

            if (depth == 0) return index;
        } else {}
    }

    return null;
}

pub fn fstring_concat_after(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    options: struct { outer_from: u32, outer_to: u32 },
    version: PythonVersion,
) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(options.outer_from < options.outer_to);
    assert(options.outer_to <= tokens.len);

    const open_depth = open_bracket_depth_before(source, tokens, raw, options.outer_from);
    var index: usize = options.outer_to;
    var comment_first: ?usize = null;

    while (index < tokens.len) {
        const kind = raw[index];

        if (kind == .comment) {
            if (comment_first == null) comment_first = index;

            index += 1;

            continue;
        }

        if (open_depth > 0) {
            if (is_expression_ignored_in_brackets(kind)) {
                index += 1;

                continue;
            }
        }

        const is_string = kind == .string_plain or kind == .string_bytes;

        if (is_string) {
            comment_first = null;
            index += 1;

            continue;
        }

        if (kind == .f_string_start) {
            const after = skip_fstring_closing(source, tokens, raw, index) orelse break;

            comment_first = null;
            index = after;

            continue;
        }

        break;
    }

    return fstring_after_offset(source, tokens, raw, index, comment_first, version);
}

fn fstring_after_offset(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    index: usize,
    comment_first: ?usize,
    version: PythonVersion,
) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(index <= tokens.len);
    if (comment_first) |comment| assert(comment < tokens.len);

    if (index < tokens.len) {
        if (raw[index] == .newline) {
            if (comment_first) |comment| return tokens[comment].offset;
        }

        if (raw[index] == .error_token) {
            if (tokens[index].length > 0) {
                if (source[tokens[index].offset] == '\\') {
                    return backslash_error_span(source, tokens[index].span(), version).offset;
                }
            }
        }

        return tokens[index].offset;
    }

    if (comment_first) |comment| return tokens[comment].offset;
    return eof_span(source, version).offset;
}

fn skip_fstring_closing(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    start: usize,
) ?usize {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(start < tokens.len);
    assert(raw[start] == .f_string_start);

    var stack: FStringStack = .{};

    for (start..tokens.len) |index| {
        const step = stack.step(source, raw[index], tokens[index]);

        if (step == .closed) {
            if (stack.depth == 0) {
                const after = index + 1;

                assert(after <= tokens.len);

                return after;
            }
        }
    }

    return null;
}

fn reset_fstring_expression(context: *FStringContext, expression_start: u32) void {
    assert(expression_start >= context.outer_start);
    assert(expression_start <= context.outer_end);

    context.expression_start = expression_start;
    context.expression_end = null;
    context.expression_has_scanner_error = false;
    context.expression_has_token = false;
    context.expression_mismatched = false;
}

fn build_fstring_context(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    range: *const FStringRange,
) FStringContext {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(range.from < range.to);
    assert(range.to <= tokens.len);

    var context: FStringContext = .{
        .expression_end = null,
        .expression_has_scanner_error = false,
        .expression_has_token = false,
        .expression_mismatched = false,
        .expression_start = null,
        .outer_end = range.outer_end,
        .outer_from = range.from,
        .outer_start = range.outer_start,
        .outer_to = range.to,
        .specification_colon = null,
    };
    var state: FStringBuildState = .{};

    for (range.from..range.to) |index| {
        const kind = raw[index];
        const token = tokens[index];

        if (!state.in_expression) {
            step_fstring_outside(kind, token, range.target, &state, &context);

            continue;
        }

        if (state.expression_brackets == 0) {
            if (is_field_terminator(kind)) {
                terminate_fstring_field(kind, token, range.target, &state, &context);

                continue;
            }
        }

        record_fstring_expression_token(source, kind, token, &state, &context);
    }

    return context;
}

fn step_fstring_outside(
    kind: Kind,
    token: Token,
    target: u32,
    state: *FStringBuildState,
    context: *FStringContext,
) void {
    assert(kind.is_token());
    assert(!state.in_expression);
    assert(token.offset >= context.outer_start);

    if (kind == .brace_open) {
        if (!state.captured) {
            if (token.end() <= target) reset_fstring_expression(context, token.end());
        }

        state.in_expression = true;
        state.expression_brackets = 0;

        return;
    }

    if (kind == .colon) {
        if (token.offset <= target) context.specification_colon = token.offset;
    }
}

fn terminate_fstring_field(
    kind: Kind,
    token: Token,
    target: u32,
    state: *FStringBuildState,
    context: *FStringContext,
) void {
    assert(is_field_terminator(kind));
    assert(state.in_expression);
    assert(token.offset >= context.outer_start);

    if (!state.captured) {
        if (context.expression_start != null) {
            if (target <= token.offset) {
                context.expression_end = token.offset;
                state.captured = true;
            }
        }
    }

    if (kind == .colon) {
        if (token.offset <= target) context.specification_colon = token.offset;
    }

    state.in_expression = false;
}

fn record_fstring_expression_token(
    source: []const u8,
    kind: Kind,
    token: Token,
    state: *FStringBuildState,
    context: *FStringContext,
) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(token.end() <= source.len);

    const active = !state.captured and context.expression_start != null;

    if (active) {
        if (is_fstring_scanner_error_token(source, kind, token)) {
            context.expression_has_scanner_error = true;
        }
    }

    var mismatched = false;

    track_expression_brackets(source, kind, token, state, &mismatched);

    if (active) {
        if (mismatched) context.expression_mismatched = true;
        if (kind != .comment) context.expression_has_token = true;
    }
}

fn is_fstring_scanner_error_token(source: []const u8, kind: Kind, token: Token) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(token.end() <= source.len);

    if (kind == .comment) return true;
    if (kind != .error_token) return false;
    if (token.length == 0) return false;

    const text = token.text(source);
    const first = text[0];

    if (first == '\\') return true;
    if (first == '#') return true;

    if (is_string_token_bytes(text)) {
        return !scan.string_is_terminated(text, .escaped);
    }

    return false;
}

fn is_field_terminator(kind: Kind) bool {
    assert(kind.is_token());

    return kind == .brace_close or kind == .colon or kind == .bang or kind == .equal;
}

fn track_expression_brackets(
    source: []const u8,
    kind: Kind,
    token: Token,
    state: *FStringBuildState,
    mismatched: *bool,
) void {
    assert(kind.is_token());
    assert(state.expression_brackets <= fstring_bracket_max);
    assert(token.end() <= source.len);

    if (expression_opener_byte(source, kind, token)) |opener| {
        if (state.expression_brackets >= fstring_bracket_max) {
            mismatched.* = true;

            return;
        }

        state.brackets[state.expression_brackets] = opener;
        state.expression_brackets += 1;

        return;
    }

    switch (kind) {
        .brace_close, .bracket_close, .paren_close => {
            if (state.expression_brackets == 0) {
                mismatched.* = true;

                return;
            }

            if (!bracket_matches(state.brackets[state.expression_brackets - 1], kind)) {
                mismatched.* = true;

                return;
            }

            state.expression_brackets -= 1;
        },
        else => {},
    }
}

fn expression_opener_byte(source: []const u8, kind: Kind, token: Token) ?u8 {
    assert(kind.is_token());
    assert(token.end() <= source.len);

    return switch (kind) {
        .brace_open => '{',
        .bracket_open => '[',
        .paren_open => '(',
        .error_token => blk: {
            if (token.length != 1) break :blk null;

            const byte = source[token.offset];

            break :blk switch (byte) {
                '(', '[', '{' => byte,
                else => null,
            };
        },
        else => null,
    };
}

fn adjust_indent_diagnostic(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    diagnostic: *Diagnostic,
    version: PythonVersion,
) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);

    if (diagnostic.kind == .unexpected_indent) {
        var position = diagnostic.span.offset;

        while (position < source.len) : (position += 1) {
            if (!is_indent_byte(source[position])) break;
        }

        if (position > diagnostic.span.offset) {
            diagnostic.span = .{ .offset = position - 1, .length = 0 };
        }

        return;
    }

    if (diagnostic.kind == .expected_block) {
        if (diagnostic.found == Kind.dedent.to_u16()) {
            adjust_dedent_block(source, diagnostic);

            return;
        }

        if (diagnostic.found != Kind.error_token.to_u16()) return;
    }

    if (diagnostic.found != Kind.error_token.to_u16()) return;
    if (diagnostic.span.length == 0) return;
    if (diagnostic.span.end() > source.len) return;
    if (!all_indent_bytes(diagnostic.span.text(source))) return;

    const indent_kind = indent_error_kind(source, tokens, raw, diagnostic.span);

    if (diagnostic.kind == .expected_block) {
        diagnostic.kind = if (indent_kind == .deep) .depth_exceeded else .unexpected_indent;
    }

    if (indent_kind != .unindent) {
        if (version.at_least(.py39)) {
            diagnostic.span = .{
                .offset = line_start_of(source, diagnostic.span.offset),
                .length = 0,
            };

            return;
        }
    }

    diagnostic.span = .{ .offset = line_end_of(source, diagnostic.span.end()), .length = 0 };
}

fn adjust_dedent_block(source: []const u8, diagnostic: *Diagnostic) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(diagnostic.kind == .expected_block);

    const line_start = line_start_of(source, diagnostic.span.offset);
    var position = line_start;

    while (position < source.len) : (position += 1) {
        if (!is_indent_byte(source[position])) break;
    }

    const on_indent_line = position > line_start and
        diagnostic.span.offset <= position and
        position < source.len and
        source[position] != '\n' and
        source[position] != '\r';

    if (on_indent_line) {
        diagnostic.span = .{ .offset = position - 1, .length = 0 };
    }
}

fn is_indent_byte(byte: u8) bool {
    return byte == ' ' or byte == '\t' or byte == 0x0c;
}

fn all_indent_bytes(bytes: []const u8) bool {
    assert(bytes.len > 0);
    assert(bytes.len <= std.math.maxInt(u32));

    for (bytes) |byte| {
        if (!is_indent_byte(byte)) return false;
    }

    return true;
}

fn measure_indent(bytes: []const u8) IndentMeasure {
    assert(bytes.len <= std.math.maxInt(u32));

    var column: u32 = 0;
    var alternate: u32 = 0;

    for (bytes) |byte| {
        switch (byte) {
            ' ' => {
                column +|= 1;
                alternate +|= 1;
            },
            '\t' => {
                column +|= tab_width - column % tab_width;
                alternate +|= 1;
            },
            0x0c => {
                column = 0;
                alternate = 0;
            },
            else => break,
        }
    }

    assert(alternate <= column);

    return .{ .alternate = alternate, .column = column };
}

fn indent_error_kind(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    span: Span,
) IndentErrorKind {
    assert(tokens.len == raw.len);
    assert(span.end() <= source.len);

    var columns: [indent_stack_max]u32 = @splat(0);
    var alternates: [indent_stack_max]u32 = @splat(0);
    var depth: u32 = 1;

    for (raw, tokens) |kind, token| {
        if (token.offset >= span.offset) break;

        if (kind == .indent) {
            if (depth < indent_stack_max) {
                const end = indent_end_of(source, token.offset);
                const measured = measure_indent(source[token.offset..end]);

                columns[depth] = measured.column;
                alternates[depth] = measured.alternate;
                depth += 1;
            }
        } else if (kind == .dedent) {
            if (depth > 1) depth -= 1;
        } else {}
    }

    const found = measure_indent(span.text(source));

    if (depth >= indent_stack_max) {
        if (found.column > columns[depth - 1]) return .deep;
    }

    if (found.column > columns[depth - 1]) {
        if (found.alternate <= alternates[depth - 1]) return .tab;
    }

    for (0..depth) |level| {
        if (columns[level] == found.column) return .tab;
    }

    return .unindent;
}

fn indent_end_of(source: []const u8, start: u32) u32 {
    assert(start <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    var position = start;

    while (position < source.len) : (position += 1) {
        if (!is_indent_byte(source[position])) break;
    }

    assert(position >= start);
    assert(position <= source.len);

    return position;
}

fn has_fatal_diagnostic(slice: []const Diagnostic) bool {
    assert(slice.len > 0);
    assert(slice.len <= std.math.maxInt(u32));

    for (slice) |diag| {
        switch (diag.kind) {
            .depth_exceeded,
            .encoding_invalid,
            .encoding_undecodable,
            .encoding_unsupported,
            .invalid_utf8_byte,
            .null_byte,
            => return true,
            else => {},
        }
    }

    return false;
}

fn prioritize_310(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    diagnostics: *ArrayType(Diagnostic),
    fstring_limit: ?u32,
    version: PythonVersion,
) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(version.at_least(.py310));
    assert(diagnostics.count() > 0);
    if (fstring_limit) |limit| assert(limit <= source.len);

    if (has_fatal_diagnostic(diagnostics.const_slice())) return true;

    const error_first = earliest_diagnostic(diagnostics.const_slice());
    const reach = fetch_reach_for(source, tokens, raw, error_first, fstring_limit, version);

    var state: PriorityState = .{
        .quote_limit = if (error_first.detail == detail_comma_hint) reach.limit else null,
    };

    var fstr: FStringStack = .{};
    var fstring_before_error = false;

    for (raw, tokens) |kind, token| {
        if (fstr.depth == 0) {
            if (kind == .f_string_start) {
                fstring_before_error = token.offset <= error_first.span.offset;
                _ = fstr.step(source, kind, token);

                continue;
            }
        } else {
            const track_fstring = version.at_least(.py312) and fstring_before_error;

            if (track_fstring) {
                if (apply_fstring_track(source, kind, token, &state, diagnostics)) return true;
            }

            _ = fstr.step(source, kind, token);

            continue;
        }

        switch (priority_token_action(source, kind, token, &state, reach.limit, version)) {
            .keep => return false,
            .none => {},
            .replace => |span| {
                replace_diagnostic(diagnostics, kind, span);

                return true;
            },
            .stop => break,
        }
    }

    if (state.count == 0) return false;

    return unclosed_bracket_replace(
        source,
        state.brackets[state.count - 1],
        error_first,
        reach,
        diagnostics,
    );
}

fn fetch_reach_for(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    error_first: Diagnostic,
    fstring_limit: ?u32,
    version: PythonVersion,
) FetchReach {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(error_first.span.offset <= source.len);
    assert(version.at_least(.py310));
    if (fstring_limit) |limit| assert(limit <= source.len);

    if (fstring_limit) |limit| {
        if (limit >= eof_span(source, version).offset) return fetch_reach_eof(source);

        const line = line_number_of(source, limit);

        assert(line >= 1);

        return .{ .eof = false, .limit = limit, .line = line };
    }

    return fetch_reach(source, tokens, raw, error_first, version);
}

fn unclosed_bracket_replace(
    source: []const u8,
    top: BracketEntry,
    error_first: Diagnostic,
    reach: FetchReach,
    diagnostics: *ArrayType(Diagnostic),
) bool {
    assert(diagnostics.count() > 0);
    assert(top.offset <= source.len);
    assert(error_first.span.end() <= source.len);

    const effective_line = if (error_first.detail == detail_comma_hint)
        reach.line
    else blk: {
        const end_offset = if (error_first.span.length > 0)
            error_first.span.end() - 1
        else
            error_first.span.offset;

        break :blk @max(line_number_of(source, end_offset), reach.line);
    };
    const should_replace = reach.eof or line_number_of(source, top.offset) < effective_line;

    if (should_replace) {
        replace_diagnostic(diagnostics, .error_token, .{ .offset = top.offset, .length = 0 });

        return true;
    }

    return false;
}

fn invalid_star_trailer_311(
    tokens: []const Token,
    raw: []const Kind,
    diagnostics: *ArrayType(Diagnostic),
) void {
    assert(diagnostics.count() > 0);
    assert(tokens.len == raw.len);

    if (has_fatal_diagnostic(diagnostics.const_slice())) return;

    const error_first = earliest_diagnostic(diagnostics.const_slice());
    const start_index = token_index_at(tokens, raw, error_first.span.offset) orelse return;
    if (!is_trailer_base_token(raw[start_index])) return;

    const position = skip_comments_from(raw, start_index + 1);
    if (position >= tokens.len) return;
    if (raw[position] != .bracket_open) {
        if (raw[position] != .paren_open) return;
    }

    var depth: u32 = 1;
    var index = position + 1;

    while (index < tokens.len) : (index += 1) {
        if (depth == 0) break;

        const kind = raw[index];

        switch (kind) {
            .brace_open, .bracket_open, .paren_open => depth += 1,
            .brace_close, .bracket_close, .paren_close => depth -= 1,
            .dedent, .newline => return,
            .star => {
                if (depth != 1) continue;

                const after = skip_comments_from(raw, index + 1);
                if (after >= tokens.len) continue;
                if (raw[after] != .comma) continue;

                replace_diagnostic(diagnostics, .comma, tokens[after].span());

                return;
            },
            else => {},
        }
    }
}

fn skip_comments_from(raw: []const Kind, start: usize) usize {
    assert(start <= raw.len);

    var position = start;

    while (position < raw.len) : (position += 1) {
        if (raw[position] != .comment) break;
    }

    assert(position <= raw.len);

    return position;
}

fn is_trailer_base_token(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .brace_close,
        .bracket_close,
        .ellipsis,
        .false_keyword,
        .f_string_end,
        .identifier,
        .none_keyword,
        .number_binary,
        .number_complex,
        .number_float,
        .number_hexadecimal,
        .number_integer,
        .number_octal,
        .paren_close,
        .string_bytes,
        .string_plain,
        .true_keyword,
        => true,
        else => false,
    };
}

fn token_index_at(tokens: []const Token, raw: []const Kind, offset: u32) ?usize {
    assert(tokens.len == raw.len);
    assert(tokens.len <= std.math.maxInt(u32));

    for (tokens, 0..) |token, index| {
        if (raw[index] == .comment) continue;
        if (token.offset == offset) return index;
        if (token.offset > offset) return null;
    }

    return null;
}

fn words_between_strings_314(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    diagnostics: *ArrayType(Diagnostic),
) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(diagnostics.count() > 0);
    assert(tokens.len == raw.len);

    const error_first = earliest_diagnostic(diagnostics.const_slice());
    const line_start = line_start_of(source, error_first.span.offset);
    const line_end = line_end_of(source, error_first.span.offset);
    var open_depth: u32 = 0;
    var fstr_depth: u32 = 0;
    var string_before = false;

    for (tokens, raw, 0..) |token, kind, index| {
        if (token.offset > line_end) break;

        if (kind == .f_string_start) {
            fstr_depth += 1;
            string_before = false;

            continue;
        }

        if (kind == .f_string_end) {
            fstr_depth -|= 1;
            string_before = fstr_depth == 0;

            continue;
        }

        if (fstr_depth > 0) continue;
        if (kind == .comment) continue;

        const ignored = open_depth > 0 and is_expression_ignored_in_brackets(kind);
        if (ignored) continue;

        if (is_plain_or_bytes_string(kind)) {
            const on_error_line = token.end() >= line_start;
            const candidate = !string_before and (on_error_line or open_depth > 0);

            if (candidate) {
                if (between_strings_try_replace(
                    source,
                    tokens,
                    raw,
                    index,
                    open_depth,
                    error_first,
                    diagnostics,
                )) return;
            }

            string_before = true;

            continue;
        }

        string_before = false;
        open_depth = step_open_depth(open_depth, kind);
    }
}

fn step_open_depth(open_depth: u32, kind: Kind) u32 {
    assert(kind.is_token());
    assert(open_depth < std.math.maxInt(u32));

    return switch (kind) {
        .brace_open, .bracket_open, .paren_open => open_depth + 1,
        .brace_close, .bracket_close, .paren_close => open_depth -| 1,
        else => open_depth,
    };
}

fn between_strings_try_replace(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    index: usize,
    open_depth: u32,
    error_first: Diagnostic,
    diagnostics: *ArrayType(Diagnostic),
) bool {
    assert(index < tokens.len);
    assert(tokens.len == raw.len);
    assert(open_depth <= index);
    assert(error_first.span.offset <= source.len);

    switch (between_strings_scan(source, tokens, raw, index, open_depth)) {
        .matched => |found| {
            const covers_error = error_first.span.offset >= tokens[index].offset and
                error_first.span.offset <= tokens[found.closing_index].offset;

            if (covers_error) {
                replace_diagnostic(diagnostics, .identifier, found.span);

                return true;
            }

            return false;
        },
        .none, .stopped => return false,
    }
}

fn between_strings_scan(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    string_first: usize,
    open_depth: u32,
) BetweenScan {
    assert(source.len <= std.math.maxInt(u32));
    assert(string_first < tokens.len);
    assert(open_depth <= string_first);
    assert(tokens.len == raw.len);

    var position = skip_expression_layout(raw, string_first + 1, open_depth);
    if (position >= tokens.len) return .none;
    if (is_plain_or_bytes_string(raw[position])) return .none;

    if (raw[position] == .f_string_start) {
        if (is_template_fstring(source, tokens[position])) return .none;
    }

    const index_first = position;
    var end_first: u32 = @intCast(position);
    var mid_end = tokens[position].end();
    var expression_count: u32 = 0;

    for (0..tokens.len) |_| {
        const scanned = scan_expression(source, tokens, raw, position, .{
            .allow_named = false,
            .allow_star = false,
            .allow_start_string = false,
            .open_depth = open_depth,
        });

        switch (scanned.kind) {
            .complete => {
                if (expression_count == 0) end_first = scanned.index_next;

                mid_end = scanned.end_offset;
                expression_count += 1;
                position = skip_expression_layout(raw, scanned.index_next, open_depth);
                if (position >= tokens.len) return .{ .stopped = @intCast(tokens.len) };

                const kind_next = raw[position];

                if (is_plain_or_bytes_string(kind_next)) {
                    const start = strip_grouped_start(
                        tokens,
                        raw,
                        .{ .end_index = end_first, .start_index = index_first },
                        open_depth,
                    );

                    return .{ .matched = .{
                        .closing_index = position,
                        .span = .between(.{ .start = start, .stop = mid_end }),
                    } };
                }

                if (kind_next == .error_token) return .{ .stopped = @intCast(position) };
            },
            .eof_in_bracket => return .{ .stopped = @intCast(tokens.len) },
            .failed, .incomplete_if => {
                return if (expression_count > 0) .{ .stopped = scanned.index_next } else .none;
            },
        }
    }

    return .none;
}

fn is_plain_or_bytes_string(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .string_bytes, .string_plain => true,
        else => false,
    };
}

fn strip_grouped_start(
    tokens: []const Token,
    raw: []const Kind,
    options: struct { end_index: usize, start_index: usize },
    open_depth: u32,
) u32 {
    assert(tokens.len == raw.len);
    assert(options.start_index < tokens.len);
    assert(options.end_index <= tokens.len);
    assert(open_depth <= tokens.len);

    var start = options.start_index;
    var end = options.end_index;

    for (0..bracket_stack_max) |_| {
        if (start >= end) break;
        if (raw[start] != .paren_open) break;

        const close = paren_group_closing_index(raw, .{
            .limit = end,
            .open_index = start,
        }) orelse break;

        const after = skip_expression_layout(raw, close + 1, open_depth);
        if (after < end) break;

        if (!is_single_grouped_expression(raw, .{ .close = close, .start = @intCast(start + 1) })) {
            break;
        }

        start = skip_expression_layout(raw, start + 1, open_depth + 1);
        end = close;
    }

    assert(start < tokens.len);

    return tokens[start].offset;
}

fn paren_group_closing_index(
    raw: []const Kind,
    bounds: struct { limit: usize, open_index: usize },
) ?usize {
    assert(bounds.open_index < raw.len);
    assert(bounds.limit <= raw.len);
    assert(raw[bounds.open_index] == .paren_open);

    var depth: u32 = 0;
    var index = bounds.open_index;

    while (index < bounds.limit) : (index += 1) {
        switch (raw[index]) {
            .brace_open, .bracket_open, .paren_open => depth += 1,
            .brace_close, .bracket_close, .paren_close => {
                if (depth == 0) return null;

                depth -= 1;

                if (depth == 0) return if (raw[index] == .paren_close) index else null;
            },
            else => {},
        }
    }

    return null;
}

fn is_single_grouped_expression(
    raw: []const Kind,
    bounds: struct { close: usize, start: u32 },
) bool {
    assert(bounds.start <= bounds.close);
    assert(bounds.close <= raw.len);

    var depth: u32 = 0;
    var has_token = false;
    var index = bounds.start;

    while (index < bounds.close) : (index += 1) {
        const kind = raw[index];
        if (kind == .comment) continue;
        if (is_expression_ignored_in_brackets(kind)) continue;

        has_token = true;

        switch (kind) {
            .brace_open, .bracket_open, .paren_open => depth += 1,
            .brace_close, .bracket_close, .paren_close => depth -|= 1,
            .comma, .for_keyword, .yield_keyword => {
                if (depth == 0) return false;
            },
            else => {},
        }
    }

    return has_token;
}

fn expression_done(kind: ExprScanKind, state: *const ExprScanState, index_next: u32) ExprStep {
    assert(state.depth <= bracket_stack_max);
    assert(index_next < std.math.maxInt(u32));

    return .{ .done = .{ .end_offset = state.end_last, .index_next = index_next, .kind = kind } };
}

fn scan_expression(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    start: usize,
    options: ExprScanOptions,
) ExprScanResult {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(start <= tokens.len);
    assert(options.open_depth <= tokens.len);

    var state: ExprScanState = .{};
    var position: u32 = @intCast(start);

    for (0..tokens.len + 1) |_| {
        const depth_total = options.open_depth + state.depth;
        position = @intCast(skip_expression_layout(raw, position, depth_total));

        if (position >= tokens.len) {
            const result_kind: ExprScanKind = if (state.depth > 0)
                .eof_in_bracket
            else if (state.mode == .operator)
                (if (state.pending_if > 0) .incomplete_if else .complete)
            else
                .failed;

            return .{ .end_offset = state.end_last, .index_next = position, .kind = result_kind };
        }

        const step = if (state.mode == .operator)
            step_expression_operator(source, tokens, raw, position, &state, options)
        else
            step_expression_operand(source, tokens, raw, position, &state, options);

        switch (step) {
            .advance => |next| position = next,
            .done => |result| return result,
        }
    }

    return .{ .end_offset = state.end_last, .index_next = position, .kind = .failed };
}

fn step_expression_operand(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    position: u32,
    state: *ExprScanState,
    options: ExprScanOptions,
) ExprStep {
    assert(source.len <= std.math.maxInt(u32));
    assert(position < tokens.len);
    assert(tokens.len == raw.len);
    assert(options.open_depth <= tokens.len);

    const kind = raw[position];
    const token = tokens[position];
    const depth_total = options.open_depth + state.depth;

    if (state.depth > 0) {
        if (is_expression_closer(kind)) {
            return expression_close_bracket(kind, token, position, state);
        }

        const is_separator = kind == .comma or kind == .colon;

        if (is_separator) {
            state.end_last = token.end();
            state.started = true;
            state.mode = .operand;

            return .{ .advance = position + 1 };
        }
    }

    if (kind == .lambda_keyword) {
        if (state.mode != .operand) return expression_done(.failed, state, position);

        const after_colon = consume_lambda_parameters(raw, position + 1, depth_total) orelse {
            return expression_done(.failed, state, position);
        };

        state.end_last = tokens[after_colon - 1].end();
        state.started = true;
        state.mode = .operand;

        return .{ .advance = @intCast(after_colon) };
    }

    if (step_expression_prefix(kind, token, position, state, options)) |prefix_step| {
        return prefix_step;
    }

    return step_expression_atom(source, tokens, raw, position, state, options);
}

fn step_expression_prefix(
    kind: Kind,
    token: Token,
    position: u32,
    state: *ExprScanState,
    options: ExprScanOptions,
) ?ExprStep {
    assert(kind.is_token());
    assert(token.offset <= token.end());
    assert(position < std.math.maxInt(u32));
    assert(state.depth <= bracket_stack_max);

    switch (kind) {
        .not_keyword => {
            if (state.mode != .operand) {
                if (state.mode != .after_not) {
                    return expression_done(.failed, state, position);
                }
            }

            state.end_last = token.end();
            state.started = true;
            state.mode = .after_not;

            return .{ .advance = position + 1 };
        },
        .await_keyword => {
            if (state.mode == .after_await) {
                return expression_done(.failed, state, position);
            }

            state.end_last = token.end();
            state.started = true;
            state.mode = .after_await;

            return .{ .advance = position + 1 };
        },
        .plus, .minus, .tilde => {
            if (state.mode == .after_await) {
                return expression_done(.failed, state, position);
            }

            state.end_last = token.end();
            state.started = true;
            state.mode = .after_factor;

            return .{ .advance = position + 1 };
        },
        .star, .star_star => {
            const star_ok = (options.allow_star and state.depth == 0 and !state.started) or
                state.depth > 0;
            if (!star_ok) return null;

            state.end_last = token.end();
            state.started = true;
            state.mode = .operand;

            return .{ .advance = position + 1 };
        },
        else => return null,
    }
}

fn step_expression_atom(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    position: u32,
    state: *ExprScanState,
    options: ExprScanOptions,
) ExprStep {
    assert(source.len <= std.math.maxInt(u32));
    assert(position < tokens.len);
    assert(tokens.len == raw.len);
    assert(options.open_depth <= tokens.len);

    const kind = raw[position];
    const token = tokens[position];

    switch (kind) {
        .ellipsis,
        .false_keyword,
        .identifier,
        .none_keyword,
        .number_binary,
        .number_complex,
        .number_float,
        .number_hexadecimal,
        .number_integer,
        .number_octal,
        .true_keyword,
        => {
            state.end_last = token.end();
            state.started = true;
            state.mode = .operator;

            return .{ .advance = position + 1 };
        },
        .f_string_start, .string_bytes, .string_plain => {
            if (kind != .f_string_start) {
                const blocked = !options.allow_start_string and !state.started;
                if (blocked) return expression_done(.failed, state, position);
            }

            const depth_total = options.open_depth + state.depth;

            const after = consume_string_run(source, tokens, raw, position, depth_total) orelse {
                return expression_done(.failed, state, position);
            };

            state.end_last = tokens[after - 1].end();
            state.started = true;
            state.mode = .operator;

            return .{ .advance = @intCast(after) };
        },
        .brace_open, .bracket_open, .paren_open => {
            if (state.depth >= bracket_stack_max) {
                return expression_done(.failed, state, position);
            }

            state.brackets[state.depth] = source[token.offset];
            state.depth += 1;
            state.end_last = token.end();
            state.started = true;
            state.mode = .operand;

            return .{ .advance = position + 1 };
        },
        else => return expression_done(.failed, state, position),
    }
}

fn step_expression_operator(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    position: u32,
    state: *ExprScanState,
    options: ExprScanOptions,
) ExprStep {
    assert(source.len <= std.math.maxInt(u32));
    assert(position < tokens.len);
    assert(tokens.len == raw.len);
    assert(options.open_depth <= tokens.len);

    const kind = raw[position];

    if (kind == .dot) {
        const depth_total = options.open_depth + state.depth;
        const after: u32 = @intCast(skip_expression_layout(raw, position + 1, depth_total));

        if (after < tokens.len) {
            if (raw[after] == .identifier) {
                state.end_last = tokens[after].end();

                return .{ .advance = after + 1 };
            }
        }

        return expression_done(.failed, state, after);
    }

    const is_trailer_open = kind == .paren_open or kind == .bracket_open;

    if (is_trailer_open) {
        if (state.depth >= bracket_stack_max) {
            return expression_done(.failed, state, position);
        }

        const token = tokens[position];

        state.brackets[state.depth] = source[token.offset];
        state.depth += 1;
        state.end_last = token.end();
        state.mode = .operand;

        return .{ .advance = position + 1 };
    }

    if (step_expression_infix(tokens, raw, position, state, options)) |infix_step| {
        return infix_step;
    }

    if (state.depth > 0) {
        return step_expression_bracket_operator(tokens, raw, position, state, options);
    }

    if (state.pending_if > 0) return expression_done(.incomplete_if, state, position);
    return expression_done(.complete, state, position);
}

fn step_expression_infix(
    tokens: []const Token,
    raw: []const Kind,
    position: u32,
    state: *ExprScanState,
    options: ExprScanOptions,
) ?ExprStep {
    assert(position < tokens.len);
    assert(tokens.len == raw.len);
    assert(options.open_depth <= tokens.len);

    const kind = raw[position];
    const token = tokens[position];

    if (is_expression_binary_operator(kind)) {
        state.end_last = token.end();
        state.mode = .operand;

        return .{ .advance = position + 1 };
    }

    if (kind == .colon_equal) {
        if (!options.allow_named) {
            if (state.depth == 0) return null;
        }

        state.end_last = token.end();
        state.mode = .operand;

        return .{ .advance = position + 1 };
    }

    if (kind == .if_keyword) {
        if (state.depth == 0) state.pending_if += 1;

        state.end_last = token.end();
        state.mode = .operand;

        return .{ .advance = position + 1 };
    }

    if (kind == .else_keyword) {
        if (state.depth == 0) {
            if (state.pending_if == 0) return null;

            state.pending_if -= 1;
        }

        state.end_last = token.end();
        state.mode = .operand;

        return .{ .advance = position + 1 };
    }

    return step_expr_keyword_infix(tokens, raw, position, state, options);
}

fn step_expr_keyword_infix(
    tokens: []const Token,
    raw: []const Kind,
    position: u32,
    state: *ExprScanState,
    options: ExprScanOptions,
) ?ExprStep {
    assert(position < tokens.len);
    assert(tokens.len == raw.len);
    assert(options.open_depth <= tokens.len);

    const kind = raw[position];
    const depth_total = options.open_depth + state.depth;

    if (kind == .is_keyword) {
        const after: u32 = @intCast(skip_expression_layout(raw, position + 1, depth_total));

        if (after < tokens.len) {
            if (raw[after] == .not_keyword) {
                state.end_last = tokens[after].end();
                state.mode = .operand;

                return .{ .advance = after + 1 };
            }
        }

        const token = tokens[position];

        state.end_last = token.end();
        state.mode = .operand;

        return .{ .advance = position + 1 };
    }

    if (kind == .not_keyword) {
        const after: u32 = @intCast(skip_expression_layout(raw, position + 1, depth_total));

        if (after < tokens.len) {
            if (raw[after] == .in_keyword) {
                state.end_last = tokens[after].end();
                state.mode = .operand;

                return .{ .advance = after + 1 };
            }
        }
    }

    return null;
}

fn step_expression_bracket_operator(
    tokens: []const Token,
    raw: []const Kind,
    position: u32,
    state: *ExprScanState,
    options: ExprScanOptions,
) ExprStep {
    assert(position < tokens.len);
    assert(tokens.len == raw.len);
    assert(state.depth > 0);
    assert(options.open_depth <= tokens.len);

    const kind = raw[position];
    const token = tokens[position];
    const depth_total = options.open_depth + state.depth;

    if (is_expression_closer(kind)) return expression_close_bracket(kind, token, position, state);

    switch (kind) {
        .colon, .comma, .equal, .for_keyword, .from_keyword, .yield_keyword => {
            state.end_last = token.end();
            state.mode = .operand;

            return .{ .advance = position + 1 };
        },
        .async_keyword => {
            const after: u32 = @intCast(skip_expression_layout(raw, position + 1, depth_total));

            if (after < tokens.len) {
                if (raw[after] == .for_keyword) {
                    state.end_last = tokens[after].end();
                    state.mode = .operand;

                    return .{ .advance = after + 1 };
                }
            }

            return expression_done(.failed, state, position);
        },
        else => return expression_done(.failed, state, position),
    }
}

fn expression_close_bracket(
    kind: Kind,
    token: Token,
    position: u32,
    state: *ExprScanState,
) ExprStep {
    assert(is_expression_closer(kind));
    assert(token.offset <= token.end());
    assert(position < std.math.maxInt(u32));
    assert(state.depth > 0);

    if (!bracket_matches(state.brackets[state.depth - 1], kind)) {
        return expression_done(.failed, state, position);
    }

    state.depth -= 1;
    state.end_last = token.end();
    state.started = true;
    state.mode = .operator;

    return .{ .advance = position + 1 };
}

fn consume_lambda_parameters(raw: []const Kind, start: usize, depth_outer: u32) ?usize {
    assert(start <= raw.len);
    assert(depth_outer <= raw.len + bracket_stack_max);

    var index = start;
    var state: LambdaParamState = .{};

    for (0..raw.len + 1) |_| {
        index = skip_expression_layout(raw, index, depth_outer + state.depth_local);
        if (index >= raw.len) return null;

        const kind = raw[index];

        if (state.depth_local == 0) {
            if (kind == .colon) {
                const after = index + 1;

                assert(after <= raw.len);

                return after;
            }
        }

        if (!step_lambda_parameter(kind, &state)) return null;

        index += 1;
    }

    return null;
}

fn step_lambda_parameter(kind: Kind, state: *LambdaParamState) bool {
    assert(kind.is_token());
    assert(state.depth_local <= std.math.maxInt(u32));

    switch (kind) {
        .comma => {
            if (state.depth_local == 0) {
                state.after_equal = false;
                state.expect_parameter = true;
            }

            return true;
        },
        .brace_open, .bracket_open, .paren_open => {
            if (!state.after_equal) return false;

            state.depth_local += 1;

            return true;
        },
        .brace_close, .bracket_close, .paren_close => {
            if (state.depth_local == 0) return false;

            state.depth_local -= 1;

            return true;
        },
        .equal => {
            if (state.depth_local == 0) state.after_equal = true;

            return true;
        },
        .identifier => {
            const bare_parameter = state.depth_local == 0 and !state.after_equal;

            if (bare_parameter) {
                if (!state.expect_parameter) return false;

                state.expect_parameter = false;
            }

            return true;
        },
        .slash, .star, .star_star => {
            if (state.depth_local == 0) {
                if (!state.after_equal) state.expect_parameter = true;
            }

            return true;
        },
        else => return state.after_equal,
    }
}

fn consume_string_run(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    start: usize,
    depth: u32,
) ?usize {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(start < tokens.len);
    assert(depth <= tokens.len + bracket_stack_max);

    var position = start;
    var has_bytes = false;
    var has_template = false;
    var has_text = false;
    var end_index_last: usize = start;

    for (0..tokens.len) |_| {
        const kind = raw[position];

        if (kind == .string_bytes) {
            has_bytes = true;
            end_index_last = position + 1;
        } else if (kind == .string_plain) {
            has_text = true;
            end_index_last = position + 1;
        } else if (kind == .f_string_start) {
            if (is_template_fstring(source, tokens[position])) {
                has_template = true;
            } else {
                has_text = true;
            }

            end_index_last = skip_fstring_tokens(raw, position) orelse return null;
        } else {
            break;
        }

        if (has_bytes) {
            if (has_text) return null;
            if (has_template) return null;
        }

        if (has_template) {
            if (has_text) return null;
        }

        position = skip_expression_layout(raw, end_index_last, depth);
        if (position >= tokens.len) break;
    }

    assert(end_index_last > start);

    return end_index_last;
}

fn skip_fstring_tokens(raw: []const Kind, start: usize) ?usize {
    assert(start < raw.len);
    assert(raw[start] == .f_string_start);

    var depth: u32 = 0;
    var index = start;

    while (index < raw.len) : (index += 1) {
        if (raw[index] == .f_string_start) depth += 1;

        if (raw[index] == .f_string_end) {
            depth -= 1;

            if (depth == 0) {
                const after = index + 1;

                assert(after <= raw.len);

                return after;
            }
        }
    }

    return null;
}

fn is_template_fstring(source: []const u8, token: Token) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(token.end() <= source.len);

    const text = token.text(source);
    const limit = @min(text.len, 2);
    var index: usize = 0;

    while (index < limit) : (index += 1) {
        switch (std.ascii.toLower(text[index])) {
            't' => return true,
            '\'', '"' => return false,
            else => {},
        }
    }

    return false;
}

fn skip_expression_layout(raw: []const Kind, start: usize, depth: u32) usize {
    assert(start <= raw.len);

    var position = start;

    while (position < raw.len) : (position += 1) {
        const kind = raw[position];
        if (kind == .comment) continue;

        if (depth > 0) {
            if (is_expression_ignored_in_brackets(kind)) continue;
        }

        break;
    }

    assert(position <= raw.len);

    return position;
}

fn is_expression_ignored_in_brackets(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .dedent, .indent, .newline => true,
        else => false,
    };
}

fn is_expression_closer(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .brace_close, .bracket_close, .paren_close => true,
        else => false,
    };
}

fn is_expression_binary_operator(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .ampersand,
        .and_keyword,
        .at,
        .bar,
        .caret,
        .equal_equal,
        .greater,
        .greater_equal,
        .greater_greater,
        .in_keyword,
        .less,
        .less_equal,
        .less_less,
        .minus,
        .not_equal,
        .or_keyword,
        .percent,
        .plus,
        .slash,
        .slash_slash,
        .star,
        .star_star,
        => true,
        else => false,
    };
}

fn fetch_reach(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    error_first: Diagnostic,
    version: PythonVersion,
) FetchReach {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(error_first.span.offset <= source.len);
    assert(version.at_least(.py310));

    if (error_first.found == null) return fetch_reach_eof(source);
    if (error_first.span.offset >= eof_span(source, version).offset) return fetch_reach_eof(source);

    const error_index = token_at_or_after(tokens, raw, error_first.span.offset) orelse {
        return fetch_reach_eof(source);
    };
    const default_reach = fetch_reach_index(source, tokens, raw, error_index, 0);
    const literal_fault = is_literal_fault_diagnostic(
        source,
        tokens,
        raw,
        error_index,
        error_first,
        version,
    );
    if (literal_fault) return default_reach;

    const open_depth = open_bracket_depth_before(source, tokens, raw, error_index);
    if (is_non_expression_context(raw, error_index, version)) return default_reach;

    if (raw[error_index] == .arrow) {
        return fetch_reach_return_annotation(source, tokens, raw, error_index, open_depth);
    }

    if (version.at_least(.py314)) {
        if (fetch_reach_between_strings_314(source, tokens, raw, error_index, open_depth)) |found| {
            return found;
        }
    }

    if (open_depth > 0) {
        if (raw[error_index] == .equal) {
            return fetch_reach_after_equal(source, tokens, raw, error_index, open_depth);
        }
    }

    return fetch_reach_expressions(source, tokens, raw, error_index, error_first, open_depth);
}

fn fetch_reach_expressions(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    error_index: usize,
    error_first: Diagnostic,
    open_depth: u32,
) FetchReach {
    assert(source.len <= std.math.maxInt(u32));
    assert(error_index < tokens.len);
    assert(tokens.len == raw.len);
    assert(error_first.span.offset <= source.len);
    assert(open_depth <= error_index);

    if (open_depth == 0) {
        if (is_single_token_diagnostic(tokens[error_index], error_first)) {
            if (is_legacy_name_prefix(raw, error_index)) {
                return fetch_reach_legacy_chain(source, tokens, raw, error_index);
            }
        }
    }

    const allow_star = !is_after_binary_operator(raw, error_index, open_depth);

    const expression_first = scan_expression(source, tokens, raw, error_index, .{
        .allow_named = true,
        .allow_star = allow_star,
        .allow_start_string = true,
        .open_depth = open_depth,
    });

    switch (expression_first.kind) {
        .eof_in_bracket => return fetch_reach_eof(source),
        .failed, .incomplete_if => {
            return fetch_reach_index(source, tokens, raw, expression_first.index_next, open_depth);
        },
        .complete => {},
    }

    const index_after_first = skip_expression_layout(raw, expression_first.index_next, open_depth);
    if (index_after_first >= tokens.len) return fetch_reach_eof(source);

    const equal_follow = open_depth > 0 or is_statement_start(raw, error_index);

    if (equal_follow) {
        if (raw[index_after_first] == .equal) {
            return fetch_reach_after_equal(source, tokens, raw, index_after_first, open_depth);
        }
    }

    if (is_single_token_diagnostic(tokens[error_index], error_first)) {
        return fetch_reach_index(source, tokens, raw, index_after_first, open_depth);
    }

    return fetch_reach_second_expression(
        source,
        tokens,
        raw,
        .{ .error_index = error_index, .index_after_first = index_after_first },
        open_depth,
    );
}

fn fetch_reach_second_expression(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    options: struct { error_index: usize, index_after_first: usize },
    open_depth: u32,
) FetchReach {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(options.error_index < tokens.len);
    assert(options.index_after_first < tokens.len);
    assert(open_depth <= options.error_index);

    var second_start = options.index_after_first;
    const is_bracket_print = open_depth > 0 and raw[options.error_index] == .identifier and
        std.mem.eql(u8, tokens[options.error_index].text(source), "print");

    if (is_bracket_print) {
        const after_argument = scan_expression(source, tokens, raw, second_start, .{
            .allow_named = true,
            .allow_star = true,
            .allow_start_string = true,
            .open_depth = open_depth,
        });

        if (after_argument.kind == .complete) {
            const candidate = skip_expression_layout(raw, after_argument.index_next, open_depth);
            if (candidate >= tokens.len) return fetch_reach_eof(source);
            if (!can_start_second_expression(raw[candidate])) {
                return fetch_reach_index(source, tokens, raw, candidate, open_depth);
            }

            second_start = candidate;
        }
    }

    const expression_second = scan_expression(source, tokens, raw, second_start, .{
        .allow_named = true,
        .allow_star = true,
        .allow_start_string = true,
        .open_depth = open_depth,
    });

    if (expression_second.kind == .eof_in_bracket) return fetch_reach_eof(source);
    return fetch_reach_index(source, tokens, raw, expression_second.index_next, open_depth);
}

fn fetch_reach_legacy_chain(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    start_index: usize,
) FetchReach {
    assert(source.len <= std.math.maxInt(u32));
    assert(start_index < tokens.len);
    assert(tokens.len == raw.len);

    var position = start_index;

    for (0..tokens.len) |_| {
        position = skip_expression_layout(raw, position, 0);
        if (position >= tokens.len) return fetch_reach_eof(source);
        if (raw[position] != .identifier) break;

        const after = skip_expression_layout(raw, position + 1, 0);
        if (after >= tokens.len) return fetch_reach_eof(source);
        if (raw[after] == .paren_open) break;

        position = after;
    }

    const first = scan_expression(source, tokens, raw, position, .{
        .allow_named = false,
        .allow_star = true,
        .allow_start_string = true,
        .open_depth = 0,
    });

    if (first.kind == .eof_in_bracket) return fetch_reach_eof(source);
    if (first.kind != .complete) {
        return fetch_reach_index(source, tokens, raw, first.index_next, 0);
    }

    const next = skip_expression_layout(raw, first.index_next, 0);
    if (next >= tokens.len) return fetch_reach_eof(source);
    if (!can_start_second_expression(raw[next])) {
        return fetch_reach_index(source, tokens, raw, next, 0);
    }

    const second = scan_expression(source, tokens, raw, next, .{
        .allow_named = false,
        .allow_star = true,
        .allow_start_string = true,
        .open_depth = 0,
    });

    if (second.kind == .eof_in_bracket) return fetch_reach_eof(source);
    return fetch_reach_index(source, tokens, raw, second.index_next, 0);
}

fn fetch_reach_return_annotation(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    arrow_index: usize,
    open_depth: u32,
) FetchReach {
    assert(source.len <= std.math.maxInt(u32));
    assert(arrow_index < tokens.len);
    assert(open_depth <= arrow_index);
    assert(raw[arrow_index] == .arrow);

    const start = skip_expression_layout(raw, arrow_index + 1, open_depth);
    const scanned = scan_expression(source, tokens, raw, start, .{
        .allow_named = false,
        .allow_star = false,
        .allow_start_string = true,
        .open_depth = open_depth,
    });

    if (scanned.kind == .eof_in_bracket) return fetch_reach_eof(source);

    if (scanned.kind == .failed) {
        const fail_index = scanned.index_next;
        const depth_at_fail = open_bracket_depth_before(source, tokens, raw, fail_index);

        if (depth_at_fail > open_depth) {
            if (fail_index < tokens.len) {
                const extra = scan_expression(source, tokens, raw, fail_index, .{
                    .allow_named = true,
                    .allow_star = true,
                    .allow_start_string = true,
                    .open_depth = depth_at_fail,
                });

                if (extra.kind == .eof_in_bracket) return fetch_reach_eof(source);
                return fetch_reach_index(source, tokens, raw, extra.index_next, depth_at_fail);
            }
        }
    }

    return fetch_reach_index(source, tokens, raw, scanned.index_next, open_depth);
}

fn fetch_reach_after_equal(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    equal_index: usize,
    open_depth: u32,
) FetchReach {
    assert(source.len <= std.math.maxInt(u32));
    assert(equal_index < tokens.len);
    assert(open_depth <= equal_index);
    assert(raw[equal_index] == .equal);

    const rhs_start = skip_expression_layout(raw, equal_index + 1, open_depth);
    if (rhs_start >= tokens.len) return fetch_reach_eof(source);

    const rhs = scan_expression(source, tokens, raw, rhs_start, .{
        .allow_named = false,
        .allow_star = false,
        .allow_start_string = true,
        .open_depth = open_depth,
    });

    if (rhs.kind == .eof_in_bracket) return fetch_reach_eof(source);
    return fetch_reach_index(source, tokens, raw, rhs.index_next, open_depth);
}

fn fetch_reach_between_strings_314(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    error_index: usize,
    open_depth: u32,
) ?FetchReach {
    assert(source.len <= std.math.maxInt(u32));
    assert(error_index < tokens.len);
    assert(open_depth <= error_index);
    assert(tokens.len == raw.len);

    var string_index: ?usize = null;

    if (is_plain_or_bytes_string(raw[error_index])) {
        string_index = error_index;
    } else if (significant_index_before(raw, error_index, open_depth)) |before| {
        if (is_plain_or_bytes_string(raw[before])) string_index = before;
    } else {}

    const string_start = string_index orelse return null;

    return switch (between_strings_scan(source, tokens, raw, string_start, open_depth)) {
        .matched => |found| fetch_reach_index(source, tokens, raw, found.closing_index, open_depth),
        .stopped => |stop| fetch_reach_index(source, tokens, raw, stop, open_depth),
        .none => null,
    };
}

fn fetch_reach_eof(source: []const u8) FetchReach {
    assert(source.len <= std.math.maxInt(u32));

    const end: u32 = @intCast(source.len);
    const line = line_number_of(source, end);

    assert(line >= 1);

    return .{ .eof = true, .limit = end, .line = line };
}

fn fetch_reach_index(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    index: usize,
    open_depth: u32,
) FetchReach {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(index <= tokens.len);
    assert(open_depth <= tokens.len);

    const next = skip_expression_layout(raw, index, open_depth);
    if (next >= tokens.len) return fetch_reach_eof(source);

    if (raw[next] == .error_token) {
        if (backslash_is_eof(source, tokens[next])) return fetch_reach_eof(source);
    }

    const offset = tokens[next].offset;
    const line = line_number_of(source, offset);

    assert(line >= 1);

    return .{ .eof = false, .limit = offset, .line = line };
}

fn token_at_or_after(tokens: []const Token, raw: []const Kind, offset: u32) ?usize {
    assert(tokens.len == raw.len);
    assert(tokens.len <= std.math.maxInt(u32));

    for (tokens, 0..) |token, index| {
        if (raw[index] == .comment) continue;
        if (token.offset >= offset) return index;
    }

    return null;
}

fn significant_index_before(raw: []const Kind, before: usize, open_depth: u32) ?usize {
    assert(before <= raw.len);
    assert(open_depth <= raw.len);

    var index = before;

    while (index > 0) {
        index -= 1;

        const kind = raw[index];
        if (kind == .comment) continue;

        if (open_depth > 0) {
            if (is_expression_ignored_in_brackets(kind)) continue;
        }

        return index;
    }

    return null;
}

fn open_bracket_depth_before(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    limit: usize,
) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(limit <= raw.len);

    var depth: u32 = 0;
    var fstr: FStringStack = .{};

    for (raw[0..limit], tokens[0..limit]) |kind, token| {
        if (fstr.step(source, kind, token) != .outside) continue;

        switch (kind) {
            .brace_open, .bracket_open, .paren_open => depth += 1,
            .brace_close, .bracket_close, .paren_close => depth -|= 1,
            else => {},
        }
    }

    assert(depth <= limit);

    return depth;
}

fn is_single_token_diagnostic(token: Token, diagnostic: Diagnostic) bool {
    assert(diagnostic.span.offset <= std.math.maxInt(u32));
    assert(token.offset <= token.end());

    return diagnostic.span.end() <= token.end();
}

fn is_literal_fault_diagnostic(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    error_index: usize,
    diagnostic: Diagnostic,
    version: PythonVersion,
) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(error_index < tokens.len);

    if (!version.at_least(.py312)) return false;

    const kind = raw[error_index];
    const token = tokens[error_index];

    if (diagnostic.found != kind.to_u16()) return false;
    if (diagnostic.span.length != token.length) return false;

    const is_string = kind == .string_plain or kind == .string_bytes;

    if (is_string) {
        return escape.literal_fault_for(token.text(source), version) != null;
    }

    if (kind == .f_string_end) {
        return fstring_has_bad_escape(source, tokens, raw, error_index, version);
    }

    return false;
}

fn fstring_has_bad_escape(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    end_index: usize,
    version: PythonVersion,
) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(end_index < tokens.len);
    assert(raw[end_index] == .f_string_end);

    const start_index = match_fstring_start_back(raw, end_index) orelse return false;
    const is_raw = std.mem.findAny(u8, tokens[start_index].text(source), "Rr") != null;
    var depth: u32 = 0;
    var fields: u32 = 0;

    for (start_index + 1..end_index) |index| {
        const kind = raw[index];

        if (kind == .f_string_start) {
            depth += 1;

            continue;
        }

        if (kind == .f_string_end) {
            depth -|= 1;

            continue;
        }

        if (depth > 0) continue;

        if (kind == .brace_open) {
            fields += 1;

            continue;
        }

        if (kind == .brace_close) {
            fields -|= 1;

            continue;
        }

        if (kind != .f_string_middle) continue;

        if (is_raw) {
            const check_raw = version == .py312 and fields > 0;
            if (!check_raw) continue;
        }

        if (escape.invalid_for(tokens[index].text(source), true, version) != null) return true;
    }

    return false;
}

fn is_after_binary_operator(raw: []const Kind, error_index: usize, open_depth: u32) bool {
    assert(error_index < raw.len);
    assert(open_depth <= error_index);

    const before = significant_index_before(raw, error_index, open_depth) orelse return false;
    return is_expression_binary_operator(raw[before]);
}

fn is_legacy_name_prefix(raw: []const Kind, error_index: usize) bool {
    assert(error_index < raw.len);

    const before = significant_index_before(raw, error_index, 0) orelse return false;
    if (raw[before] != .identifier) return false;

    const prior = significant_index_before(raw, before, 0) orelse return true;

    return switch (raw[prior]) {
        .and_keyword,
        .assert_keyword,
        .colon,
        .comma,
        .dedent,
        .elif_keyword,
        .equal,
        .if_keyword,
        .indent,
        .newline,
        .not_keyword,
        .or_keyword,
        .raise_keyword,
        .return_keyword,
        .semicolon,
        .while_keyword,
        .yield_keyword,
        => true,
        else => false,
    };
}

fn is_non_expression_context(raw: []const Kind, error_index: usize, version: PythonVersion) bool {
    assert(error_index < raw.len);
    assert(version.at_least(.py310));

    var depth_local: u32 = 0;
    var index = error_index;
    var saw_comma = false;
    var saw_expression_marker = false;
    var saw_in = false;

    while (index > 0) {
        index -= 1;

        const kind = raw[index];
        if (kind == .comment) continue;

        if (depth_local > 0) {
            switch (kind) {
                .brace_close, .bracket_close, .paren_close => depth_local += 1,
                .brace_open, .bracket_open, .paren_open => depth_local -= 1,
                else => {},
            }

            continue;
        }

        switch (kind) {
            .newline, .semicolon => return false,
            .colon, .equal => {
                if (!saw_comma) saw_expression_marker = true;
            },
            .comma => saw_comma = true,
            .in_keyword => saw_in = true,
            .import_keyword => return true,
            .lambda_keyword => return !saw_expression_marker,
            .for_keyword => return saw_in,
            .paren_open => {
                if (saw_expression_marker) return false;
                return is_def_or_import_opener(raw, index);
            },
            .brace_open => {
                if (saw_expression_marker) return false;

                return is_dictionary_non_expression(
                    raw,
                    .{ .brace_index = @intCast(index), .error_index = error_index },
                    version,
                );
            },
            .bracket_open => return false,
            .brace_close, .bracket_close, .paren_close => depth_local += 1,
            else => {},
        }
    }

    return false;
}

fn is_dictionary_non_expression(
    raw: []const Kind,
    options: struct { brace_index: u32, error_index: usize },
    version: PythonVersion,
) bool {
    assert(options.brace_index < options.error_index);
    assert(options.error_index < raw.len);

    if (!is_dictionary_colon_before(raw, .{
        .brace_index = options.brace_index,
        .limit = options.error_index,
    })) return false;

    if (raw[options.error_index] == .equal) return true;
    return !version.at_least(.py315);
}

fn is_dictionary_colon_before(
    raw: []const Kind,
    bounds: struct { brace_index: usize, limit: usize },
) bool {
    assert(bounds.brace_index < bounds.limit);
    assert(bounds.limit <= raw.len);
    assert(raw[bounds.brace_index] == .brace_open);

    var depth: u32 = 0;
    var index = bounds.brace_index + 1;

    while (index < bounds.limit) : (index += 1) {
        switch (raw[index]) {
            .brace_open, .bracket_open, .paren_open => depth += 1,
            .brace_close, .bracket_close, .paren_close => depth -|= 1,
            .colon => {
                if (depth == 0) return true;
            },
            else => {},
        }
    }

    return false;
}

fn is_def_or_import_opener(raw: []const Kind, paren_index: usize) bool {
    assert(paren_index < raw.len);
    assert(raw[paren_index] == .paren_open);

    const before = significant_index_before(raw, paren_index, 0) orelse return false;
    if (raw[before] == .import_keyword) return true;
    if (raw[before] != .identifier) return false;

    const before_name = significant_index_before(raw, before, 0) orelse return false;
    return raw[before_name] == .def_keyword;
}

fn can_start_second_expression(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .await_keyword,
        .brace_open,
        .bracket_open,
        .ellipsis,
        .f_string_start,
        .false_keyword,
        .identifier,
        .lambda_keyword,
        .minus,
        .none_keyword,
        .not_keyword,
        .number_binary,
        .number_complex,
        .number_float,
        .number_hexadecimal,
        .number_integer,
        .number_octal,
        .paren_open,
        .plus,
        .star,
        .star_star,
        .string_bytes,
        .string_plain,
        .tilde,
        .true_keyword,
        => true,
        else => false,
    };
}

fn earliest_diagnostic_index(slice: []const Diagnostic) usize {
    assert(slice.len > 0);

    var best: usize = 0;

    for (slice[1..], 1..) |diag, index| {
        if (diag.span.offset < slice[best].span.offset) best = index;
    }

    assert(best < slice.len);

    return best;
}

fn earliest_diagnostic(slice: []const Diagnostic) Diagnostic {
    assert(slice.len > 0);
    assert(slice.len <= std.math.maxInt(u32));

    return slice[earliest_diagnostic_index(slice)];
}

fn replace_diagnostic(diagnostics: *ArrayType(Diagnostic), kind: Kind, span: Span) void {
    assert(diagnostics.count() > 0);
    assert(kind.is_token());

    diagnostics.buffer[0] = .{
        .expected = null,
        .found = kind.to_u16(),
        .kind = .unexpected_token,
        .span = span,
    };
    diagnostics.item_count = 1;
}

fn apply_fstring_track(
    source: []const u8,
    kind: Kind,
    token: Token,
    state: *PriorityState,
    diagnostics: *ArrayType(Diagnostic),
) bool {
    assert(diagnostics.count() > 0);
    assert(token.end() <= source.len);

    switch (track_fstring_bracket(source, kind, token, state)) {
        .keep => return false,
        .replace => |span| {
            replace_diagnostic(diagnostics, .error_token, span);

            return true;
        },
        .stop => return true,
    }
}

fn track_fstring_bracket(
    source: []const u8,
    kind: Kind,
    token: Token,
    state: *PriorityState,
) FStringTrack {
    assert(state.count <= bracket_stack_max);
    assert(token.end() <= source.len);

    switch (kind) {
        .brace_open, .bracket_open, .paren_open => {
            if (state.count < bracket_stack_max) {
                state.brackets[state.count] = .{
                    .kind = source[token.offset],
                    .offset = token.offset,
                };
                state.count += 1;
            }
        },
        .brace_close, .bracket_close, .paren_close => {
            if (state.count == 0) return .stop;
            if (!bracket_matches(state.brackets[state.count - 1].kind, kind)) return .stop;

            state.count -= 1;
        },
        .error_token => {
            if (fstring_quote_replace(source, token, state)) |span| {
                return .{ .replace = span };
            }

            return .stop;
        },
        else => {},
    }

    return .keep;
}

fn fstring_quote_replace(
    source: []const u8,
    token: Token,
    state: *const PriorityState,
) ?Span {
    assert(token.end() <= source.len);
    assert(state.count <= bracket_stack_max);

    const limit = state.quote_limit orelse return null;
    if (token.offset > limit) return null;
    if (state.count == 0) return null;
    if (state.brackets[state.count - 1].kind != '{') return null;
    if (!is_quote_error_token(source, token)) return null;

    return .{ .offset = token.offset, .length = 0 };
}

fn is_quote_error_token(source: []const u8, token: Token) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (token.length != 1) {
        if (token.length != 3) return false;
    }

    const first = source[token.offset];
    const quote = first == '\'' or first == '"';
    if (!quote) return false;

    for (token.text(source)) |byte| {
        if (byte != first) return false;
    }

    return true;
}

fn priority_token_action(
    source: []const u8,
    kind: Kind,
    token: Token,
    state: *PriorityState,
    reach_limit: u32,
    version: PythonVersion,
) PriorityAction {
    assert(state.count <= bracket_stack_max);
    assert(token.end() <= source.len);

    switch (kind) {
        .brace_open, .bracket_open, .paren_open => {
            if (state.count < bracket_stack_max) {
                state.brackets[state.count] = .{
                    .kind = source[token.offset],
                    .offset = token.offset,
                };
                state.count += 1;
            }

            return .none;
        },
        .brace_close, .bracket_close, .paren_close => {
            const matched = state.count > 0 and
                bracket_matches(state.brackets[state.count - 1].kind, kind);
            if (!matched) return .{ .replace = .{ .offset = token.offset, .length = 0 } };

            state.count -= 1;

            return .none;
        },
        .error_token => {
            return priority_error_token_action(source, token, version, reach_limit);
        },
        else => return .none,
    }
}

fn priority_error_token_action(
    source: []const u8,
    token: Token,
    version: PythonVersion,
    reach_limit: u32,
) PriorityAction {
    assert(token.end() <= source.len);
    assert(version.at_least(.py310));

    if (token.length == 0) return .none;

    const text = token.text(source);
    if (all_indent_bytes(text)) return .stop;

    const first = text[0];

    if (first == '\\') {
        if (backslash_is_eof(source, token)) return .none;
        if (token.offset > reach_limit) return .stop;
        return .{ .replace = backslash_error_span(source, token.span(), version) };
    }

    if (first >= 0x80) {
        if (!std.unicode.utf8ValidateSlice(text)) {
            const span = identifier_run_span(source, token.offset, version, true) orelse
                Span{ .offset = token.offset, .length = 0 };

            return .{ .replace = span };
        }

        return .{ .replace = .{ .offset = token.offset, .length = 0 } };
    }

    if (version.at_least(.py311)) {
        if (is_control_error_byte(first)) {
            return .{ .replace = .{ .offset = token.offset, .length = 0 } };
        }
    }

    if (token.length == 1) {
        const is_open = first == '(' or first == '[' or first == '{';
        if (is_open) return .{ .replace = .{ .offset = token.offset, .length = 0 } };
    }

    const is_number = std.ascii.isDigit(first) or
        (first == '.' and token.length >= 2 and std.ascii.isDigit(text[1]));
    if (is_number) {
        if (number_error_span(source, token.offset, version)) |span| {
            return .{ .replace = span };
        }

        return .none;
    }

    return priority_string_error_action(token, &.{ .source = source, .text = text }, version);
}

fn priority_string_error_action(
    token: Token,
    options: *const struct { source: []const u8, text: []const u8 },
    version: PythonVersion,
) PriorityAction {
    assert(token.end() <= options.source.len);
    assert(options.text.len == token.length);
    assert(version.at_least(.py310));

    if (is_string_token_bytes(options.text)) {
        if (!scan.string_is_terminated(options.text, .escaped)) {
            if (version.at_least(.py312)) {
                if (is_format_token_prefix(options.text)) return .keep;
            }

            return .{ .replace = .{ .offset = token.offset, .length = 0 } };
        }
    }

    if (version.at_least(.py314)) {
        if (token.end() < options.source.len) {
            const next = options.source[token.end()];
            const is_quote = next == '\'' or next == '"';

            if (is_quote) {
                if (is_incompatible_prefix(options.text)) return .{ .replace = token.span() };
            }
        }
    }

    return .none;
}

fn backslash_is_eof(source: []const u8, token: Token) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(token.end() <= source.len);

    if (token.length == 0) return false;
    if (token.end() != source.len) return false;
    if (source[token.offset] != '\\') return false;

    for (source[token.offset + 1 .. token.end()]) |byte| {
        const line_end = byte == '\n' or byte == '\r';
        if (!line_end) return false;
    }

    return true;
}

fn is_statement_start(raw: []const Kind, index: usize) bool {
    assert(index < raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    var position = index;

    while (position > 0) {
        position -= 1;

        switch (raw[position]) {
            .comment => continue,
            .colon, .dedent, .indent, .newline, .semicolon => return true,
            else => return false,
        }
    }

    return true;
}

fn is_control_error_byte(byte: u8) bool {
    if (byte == 0x7f) return true;
    if (byte >= 0x20) return false;

    return switch (byte) {
        '\t', '\n', '\r', 0x0c => false,
        else => true,
    };
}

fn is_format_token_prefix(text: []const u8) bool {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    const limit = @min(text.len, 2);
    var position: usize = 0;

    while (position < limit) : (position += 1) {
        switch (std.ascii.toLower(text[position])) {
            'f', 't' => return true,
            '\'', '"' => return false,
            else => {},
        }
    }

    return false;
}

fn is_incompatible_prefix(word: []const u8) bool {
    assert(word.len <= std.math.maxInt(u32));

    if (word.len < 2) return false;
    if (word.len > 5) return false;

    var seen: u8 = 0;

    for (word) |byte| {
        const bit: u8 = switch (std.ascii.toLower(byte)) {
            'b' => 1 << 0,
            'f' => 1 << 1,
            'r' => 1 << 2,
            't' => 1 << 3,
            'u' => 1 << 4,
            else => return false,
        };

        if (seen & bit != 0) return false;

        seen |= bit;
    }

    assert(seen != 0);

    return true;
}

fn bracket_matches(opener: u8, closer: Kind) bool {
    assert(closer.is_token());

    return switch (closer) {
        .paren_close => opener == '(',
        .bracket_close => opener == '[',
        .brace_close => opener == '{',
        else => false,
    };
}

fn collapse_backslash_38(source: []const u8, diagnostics: *ArrayType(Diagnostic)) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(diagnostics.count() > 0);

    if (diagnostics.count() <= 1) return;

    for (diagnostics.const_slice()) |diag| {
        if (diag.found != Kind.error_token.to_u16()) continue;
        if (diag.span.length != 0) continue;

        const line_start = line_start_of(source, diag.span.offset);
        const line_end = line_end_of(source, line_start);
        if (diag.span.offset != line_end) continue;

        if (std.mem.findScalar(u8, source[line_start..line_end], '\\') != null) {
            diagnostics.buffer[0] = diag;
            diagnostics.item_count = 1;

            return;
        }
    }
}

pub fn line_number_of(source: []const u8, offset: u32) u32 {
    assert(offset <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    var lines: u32 = 1;
    var position: u32 = 0;

    while (position < offset) {
        if (source[position] == '\r') {
            lines += 1;

            const has_lf = position + 1 < offset and source[position + 1] == '\n';
            position += if (has_lf) 2 else 1;
        } else if (source[position] == '\n') {
            lines += 1;
            position += 1;
        } else {
            position += 1;
        }
    }

    assert(lines >= 1);

    return lines;
}

pub fn line_start_of(source: []const u8, offset: u32) u32 {
    assert(offset <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    var position = offset;

    while (position > 0) {
        const previous = source[position - 1];
        if (previous == '\n') break;
        if (previous == '\r') break;

        position -= 1;
    }

    assert(position <= offset);

    return position;
}

pub fn line_end_of(source: []const u8, start: u32) u32 {
    assert(start <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const end: u32 = @intCast(std.mem.findAnyPos(u8, source, start, "\n\r") orelse source.len);

    assert(end >= start);

    return end;
}

pub fn line_skip_of(source: []const u8, end: u32) u32 {
    assert(end <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const skipped = end + scan.line_break_width(source, end);

    assert(skipped >= end);
    assert(skipped <= source.len);

    return skipped;
}

fn test_diag(
    source: []const u8,
    kind: Diagnostic.Kind,
    bounds: struct { length: u32, offset: u32 },
    found: ?Kind,
) Diagnostic {
    assert(bounds.offset <= source.len);
    assert(bounds.offset + bounds.length <= source.len);

    return .{
        .expected = null,
        .found = if (found) |token_kind| token_kind.to_u16() else null,
        .kind = kind,
        .span = .{ .offset = bounds.offset, .length = bounds.length },
    };
}

fn test_expect_position(options: struct { column: u32, line: u32 }, actual: TestSpan) !void {
    assert(options.line >= 1);
    assert(options.column >= 1);
    assert(actual.line >= 1);
    assert(actual.column >= 1);

    try std.testing.expectEqual(TestSpan{ .column = options.column, .line = options.line }, actual);
}

fn test_apply(
    source: []const u8,
    items: []const TestToken,
    initial: Diagnostic,
    version: PythonVersion,
) TestSpan {
    assert(source.len > 0);
    assert(items.len > 0);
    assert(items.len <= test_tokens_max);
    assert(initial.span.end() <= source.len);

    var tokens_buffer: [test_tokens_max]Token = undefined;
    var raw_buffer: [test_tokens_max]Kind = undefined;
    var cursor: u32 = 0;

    for (items, 0..) |item, index| {
        if (item.text.len == 0) {
            tokens_buffer[index] = .{ .kind = .identifier, .length = 0, .offset = cursor };
        } else {
            const found = std.mem.findPos(u8, source, cursor, item.text).?;
            const offset: u32 = @intCast(found);
            const length: u32 = @intCast(item.text.len);

            tokens_buffer[index] = .{ .kind = .identifier, .length = length, .offset = offset };
            cursor = offset + length;
        }

        raw_buffer[index] = item.kind;
    }

    var diag_buffer: [8]Diagnostic = undefined;
    var diags: ArrayType(Diagnostic) = .init_storage(&diag_buffer);

    diags.push(initial);
    apply(source, tokens_buffer[0..items.len], raw_buffer[0..items.len], &diags, version);

    assert(diags.count() > 0);

    return test_first_span(source, diags.const_slice());
}

fn test_first_span(source: []const u8, slice: []const Diagnostic) TestSpan {
    assert(source.len > 0);
    assert(slice.len > 0);

    const first = earliest_diagnostic(slice);
    const line = line_number_of(source, first.span.offset);
    const start = line_start_of(source, first.span.offset);
    const column = utf8_char_count(source[start..first.span.offset]) + 1;

    assert(line >= 1);
    assert(column >= 1);

    return .{ .column = column, .line = line };
}

fn test_fstring_parens_apply(nest_count: u32, version: PythonVersion) TestSpan {
    assert(nest_count > 0);
    assert(nest_count <= 205);

    var buffer: TestBuffer = .{};
    const prefix = "x = f'{";

    @memcpy(buffer.source[0..prefix.len], prefix);
    buffer.position = prefix.len;

    const head = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
    };
    var head_cursor: u32 = 0;

    for (head) |item| {
        const found: u32 = @intCast(std.mem.findPos(u8, prefix, head_cursor, item.text).?);
        const length: u32 = @intCast(item.text.len);

        buffer.tokens[buffer.count] = .{ .kind = .identifier, .length = length, .offset = found };
        buffer.raw[buffer.count] = item.kind;
        head_cursor = found + length;
        buffer.count += 1;
    }

    var error_offset: u32 = 0;

    for (0..nest_count) |index| {
        if (index == 199) error_offset = buffer.position;

        buffer.push_byte('(', if (index >= 199) .error_token else .paren_open);
    }

    buffer.push_byte('a', .identifier);

    for (0..nest_count) |_| buffer.push_byte(')', .paren_close);

    buffer.push_byte('}', .brace_close);
    buffer.push_byte('\'', .f_string_end);
    buffer.push_byte('\n', .newline);

    const source = buffer.source[0..buffer.position];
    var diag_buffer: [8]Diagnostic = undefined;
    var diags: ArrayType(Diagnostic) = .init_storage(&diag_buffer);

    diags.push(test_diag(
        source,
        .unexpected_token,
        .{ .length = 1, .offset = error_offset },
        .error_token,
    ));

    apply(source, buffer.tokens[0..buffer.count], buffer.raw[0..buffer.count], &diags, version);

    assert(diags.count() > 0);

    return test_first_span(source, diags.const_slice());
}

test "3.10+ unclosed bracket replaces same-line error reaching eof" {
    const Case = struct {
        column_expected: u32,
        found_initial: Kind,
        items: []const TestToken,
        length_initial: u32,
        offset_initial: u32,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .column_expected = 2,
            .found_initial = .identifier,
            .items = &.{
                .{ .kind = .identifier, .text = "f" },
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .identifier, .text = "a" },
                .{ .kind = .identifier, .text = "b" },
                .{ .kind = .newline, .text = "\n" },
            },
            .length_initial = 3,
            .offset_initial = 2,
            .source = "f(a b\n",
        },
        .{
            .column_expected = 2,
            .found_initial = .identifier,
            .items = &.{
                .{ .kind = .identifier, .text = "f" },
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .identifier, .text = "a" },
                .{ .kind = .comma, .text = "," },
                .{ .kind = .identifier, .text = "b" },
                .{ .kind = .identifier, .text = "c" },
                .{ .kind = .newline, .text = "\n" },
            },
            .length_initial = 3,
            .offset_initial = 5,
            .source = "f(a, b c\n",
        },
        .{
            .column_expected = 1,
            .found_initial = .number_integer,
            .items = &.{
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .number_integer, .text = "1" },
                .{ .kind = .if_keyword, .text = "if" },
                .{ .kind = .number_integer, .text = "2" },
                .{ .kind = .newline, .text = "\n" },
            },
            .length_initial = 6,
            .offset_initial = 1,
            .source = "(1 if 2\n",
        },
        .{
            .column_expected = 1,
            .found_initial = .identifier,
            .items = &.{
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .identifier, .text = "print" },
                .{ .kind = .identifier, .text = "a" },
                .{ .kind = .newline, .text = "\n" },
            },
            .length_initial = 7,
            .offset_initial = 1,
            .source = "(print a\n",
        },
        .{
            .column_expected = 1,
            .found_initial = .equal,
            .items = &.{
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .identifier, .text = "a" },
                .{ .kind = .comma, .text = "," },
                .{ .kind = .identifier, .text = "b" },
                .{ .kind = .equal, .text = "=" },
                .{ .kind = .number_integer, .text = "1" },
                .{ .kind = .newline, .text = "\n" },
            },
            .length_initial = 1,
            .offset_initial = 6,
            .source = "(a, b = 1\n",
        },
        .{
            .column_expected = 1,
            .found_initial = .equal,
            .items = &.{
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .identifier, .text = "a" },
                .{ .kind = .equal, .text = "=" },
                .{ .kind = .number_integer, .text = "1" },
                .{ .kind = .newline, .text = "\n" },
            },
            .length_initial = 1,
            .offset_initial = 3,
            .source = "(a = 1\n",
        },
        .{
            .column_expected = 6,
            .found_initial = .identifier,
            .items = &.{
                .{ .kind = .identifier, .text = "x" },
                .{ .kind = .equal, .text = "=" },
                .{ .kind = .identifier, .text = "f" },
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .identifier, .text = "a" },
                .{ .kind = .ellipsis, .text = "..." },
                .{ .kind = .newline, .text = "\n" },
            },
            .length_initial = 4,
            .offset_initial = 6,
            .source = "x = f(a...\n",
        },
        .{
            .column_expected = 13,
            .found_initial = .arrow,
            .items = &.{
                .{ .kind = .def_keyword, .text = "def" },
                .{ .kind = .identifier, .text = "f" },
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .paren_close, .text = ")" },
                .{ .kind = .arrow, .text = "->" },
                .{ .kind = .identifier, .text = "X" },
                .{ .kind = .bracket_open, .text = "[" },
                .{ .kind = .identifier, .text = "Y" },
                .{ .kind = .colon, .text = ":" },
                .{ .kind = .ellipsis, .text = "..." },
                .{ .kind = .newline, .text = "\n" },
            },
            .length_initial = 2,
            .offset_initial = 8,
            .source = "def f() -> X[Y: ...\n",
        },
        .{
            .column_expected = 8,
            .found_initial = .identifier,
            .items = &.{
                .{ .kind = .identifier, .text = "u" },
                .{ .kind = .identifier, .text = "User" },
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .newline, .text = "\n" },
            },
            .length_initial = 4,
            .offset_initial = 3,
            .source = "u  User(\n",
        },
        .{
            .column_expected = 5,
            .found_initial = .identifier,
            .items = &.{
                .{ .kind = .identifier, .text = "a" },
                .{ .kind = .identifier, .text = "b" },
                .{ .kind = .bracket_open, .text = "[" },
                .{ .kind = .number_integer, .text = "0" },
                .{ .kind = .newline, .text = "\n" },
            },
            .length_initial = 1,
            .offset_initial = 3,
            .source = "a  b[0\n",
        },
    };

    for (cases) |case| {
        const diag = test_diag(
            case.source,
            .unexpected_token,
            .{ .length = case.length_initial, .offset = case.offset_initial },
            case.found_initial,
        );

        const span_310 = test_apply(case.source, case.items, diag, .py310);
        const span_315 = test_apply(case.source, case.items, diag, .py315);

        try test_expect_position(.{ .column = case.column_expected, .line = 1 }, span_310);
        try test_expect_position(.{ .column = case.column_expected, .line = 1 }, span_315);
    }
}

test "3.10+ unclosed bracket keeps same-line hint stopping before eof" {
    const keep_abc = "(a b c\n";
    const items_abc = [_]TestToken{
        .{ .kind = .paren_open, .text = "(" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .identifier, .text = "c" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_abc = test_diag(
        keep_abc,
        .unexpected_token,
        .{ .length = 3, .offset = 1 },
        .identifier,
    );

    try test_expect_position(
        .{ .column = 2, .line = 1 },
        test_apply(keep_abc, &items_abc, diag_abc, .py310),
    );

    const keep_eq = "(a = 1 b\n";
    const items_eq = [_]TestToken{
        .{ .kind = .paren_open, .text = "(" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .number_integer, .text = "1" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_eq = test_diag(
        keep_eq,
        .unexpected_token,
        .{ .length = 5, .offset = 1 },
        .identifier,
    );

    try test_expect_position(
        .{ .column = 2, .line = 1 },
        test_apply(keep_eq, &items_eq, diag_eq, .py314),
    );

    const keep_star = "(1 + *\n";
    const items_star = [_]TestToken{
        .{ .kind = .paren_open, .text = "(" },
        .{ .kind = .number_integer, .text = "1" },
        .{ .kind = .plus, .text = "+" },
        .{ .kind = .star, .text = "*" },
        .{ .kind = .newline, .text = "\n" },
    };
    const diag_star = test_diag(keep_star, .unexpected_token, .{ .length = 1, .offset = 5 }, .star);

    try test_expect_position(
        .{ .column = 6, .line = 1 },
        test_apply(keep_star, &items_star, diag_star, .py310),
    );

    const keep_def = "def f(a b\n";
    const items_def = [_]TestToken{
        .{ .kind = .def_keyword, .text = "def" },
        .{ .kind = .identifier, .text = "f" },
        .{ .kind = .paren_open, .text = "(" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_def = test_diag(
        keep_def,
        .unexpected_token,
        .{ .length = 1, .offset = 8 },
        .identifier,
    );

    try test_expect_position(
        .{ .column = 9, .line = 1 },
        test_apply(keep_def, &items_def, diag_def, .py310),
    );

    const dictionary_key = "x = {a: 1, b c\n";
    const items_dictionary = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .number_integer, .text = "1" },
        .{ .kind = .comma, .text = "," },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .identifier, .text = "c" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_dictionary = test_diag(
        dictionary_key,
        .unexpected_token,
        .{ .length = 3, .offset = 11 },
        .identifier,
    );

    try test_expect_position(
        .{ .column = 12, .line = 1 },
        test_apply(dictionary_key, &items_dictionary, diag_dictionary, .py310),
    );

    try test_expect_position(
        .{ .column = 12, .line = 1 },
        test_apply(dictionary_key, &items_dictionary, diag_dictionary, .py314),
    );

    try test_expect_position(
        .{ .column = 5, .line = 1 },
        test_apply(dictionary_key, &items_dictionary, diag_dictionary, .py315),
    );
}

test "3.14+ between-strings hint checks prefix operators and lambda" {
    const Case = struct {
        column_expected: u32,
        items: []const TestToken,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .column_expected = 2,
            .items = &.{
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .string_plain, .text = "\"x\"" },
                .{ .kind = .tilde, .text = "~" },
                .{ .kind = .string_plain, .text = "\"y\"" },
                .{ .kind = .paren_close, .text = ")" },
                .{ .kind = .newline, .text = "\n" },
            },
            .source = "(\"x\" ~ \"y\")\n",
        },
        .{
            .column_expected = 2,
            .items = &.{
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .string_plain, .text = "\"x\"" },
                .{ .kind = .not_keyword, .text = "not" },
                .{ .kind = .string_plain, .text = "\"y\"" },
                .{ .kind = .paren_close, .text = ")" },
                .{ .kind = .newline, .text = "\n" },
            },
            .source = "(\"x\" not \"y\")\n",
        },
        .{
            .column_expected = 2,
            .items = &.{
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .string_plain, .text = "\"x\"" },
                .{ .kind = .lambda_keyword, .text = "lambda" },
                .{ .kind = .colon, .text = ":" },
                .{ .kind = .string_plain, .text = "\"y\"" },
                .{ .kind = .paren_close, .text = ")" },
                .{ .kind = .newline, .text = "\n" },
            },
            .source = "(\"x\" lambda: \"y\")\n",
        },
        .{
            .column_expected = 2,
            .items = &.{
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .string_plain, .text = "\"x\"" },
                .{ .kind = .identifier, .text = "y" },
                .{ .kind = .plus, .text = "+" },
                .{ .kind = .string_plain, .text = "\"z\"" },
                .{ .kind = .paren_close, .text = ")" },
                .{ .kind = .newline, .text = "\n" },
            },
            .source = "(\"x\" y + \"z\")\n",
        },
        .{
            .column_expected = 6,
            .items = &.{
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .string_plain, .text = "\"x\"" },
                .{ .kind = .lambda_keyword, .text = "lambda" },
                .{ .kind = .colon, .text = ":" },
                .{ .kind = .identifier, .text = "y" },
                .{ .kind = .string_plain, .text = "\"z\"" },
                .{ .kind = .paren_close, .text = ")" },
                .{ .kind = .newline, .text = "\n" },
            },
            .source = "(\"x\" lambda: y \"z\")\n",
        },
        .{
            .column_expected = 6,
            .items = &.{
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .string_plain, .text = "\"x\"" },
                .{ .kind = .tilde, .text = "~" },
                .{ .kind = .identifier, .text = "y" },
                .{ .kind = .string_plain, .text = "\"z\"" },
                .{ .kind = .paren_close, .text = ")" },
                .{ .kind = .newline, .text = "\n" },
            },
            .source = "(\"x\" ~ y \"z\")\n",
        },
        .{
            .column_expected = 6,
            .items = &.{
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .string_plain, .text = "\"x\"" },
                .{ .kind = .not_keyword, .text = "not" },
                .{ .kind = .identifier, .text = "y" },
                .{ .kind = .string_plain, .text = "\"z\"" },
                .{ .kind = .paren_close, .text = ")" },
                .{ .kind = .newline, .text = "\n" },
            },
            .source = "(\"x\" not y \"z\")\n",
        },
        .{
            .column_expected = 6,
            .items = &.{
                .{ .kind = .paren_open, .text = "(" },
                .{ .kind = .string_plain, .text = "\"x\"" },
                .{ .kind = .await_keyword, .text = "await" },
                .{ .kind = .identifier, .text = "y" },
                .{ .kind = .string_plain, .text = "\"z\"" },
                .{ .kind = .paren_close, .text = ")" },
                .{ .kind = .newline, .text = "\n" },
            },
            .source = "(\"x\" await y \"z\")\n",
        },
    };

    for (cases) |case| {
        const diag = test_diag(
            case.source,
            .unexpected_token,
            .{ .length = 3, .offset = 1 },
            .string_plain,
        );

        const span_314 = test_apply(case.source, case.items, diag, .py314);
        const span_315 = test_apply(case.source, case.items, diag, .py315);

        try test_expect_position(.{ .column = case.column_expected, .line = 1 }, span_314);
        try test_expect_position(.{ .column = case.column_expected, .line = 1 }, span_315);
    }

    const lambda_case = cases[4];

    const diag_313 = test_diag(
        lambda_case.source,
        .unexpected_token,
        .{ .length = 3, .offset = 1 },
        .string_plain,
    );

    try test_expect_position(
        .{ .column = 2, .line = 1 },
        test_apply(lambda_case.source, lambda_case.items, diag_313, .py313),
    );
}

test "3.10+ later bad backslash replaces only when fetched" {
    const keep_module = "%\\";
    const items_module = [_]TestToken{
        .{ .kind = .percent, .text = "%" },
        .{ .kind = .error_token, .text = "\\" },
    };

    const diag_module = test_diag(
        keep_module,
        .unexpected_token,
        .{ .length = 1, .offset = 0 },
        .percent,
    );

    try test_expect_position(
        .{ .column = 1, .line = 1 },
        test_apply(keep_module, &items_module, diag_module, .py310),
    );

    const keep_dollar = "x = $ \\ z\n";
    const items_dollar = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .error_token, .text = "$" },
        .{ .kind = .error_token, .text = "\\" },
        .{ .kind = .identifier, .text = "z" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_dollar = test_diag(
        keep_dollar,
        .unexpected_token,
        .{ .length = 1, .offset = 4 },
        .error_token,
    );

    try test_expect_position(
        .{ .column = 5, .line = 1 },
        test_apply(keep_dollar, &items_dollar, diag_dollar, .py310),
    );

    const keep_eq = "x = = 1 \\ z\n";
    const items_eq = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .number_integer, .text = "1" },
        .{ .kind = .error_token, .text = "\\" },
        .{ .kind = .identifier, .text = "z" },
        .{ .kind = .newline, .text = "\n" },
    };
    const diag_eq = test_diag(keep_eq, .unexpected_token, .{ .length = 1, .offset = 4 }, .equal);

    try test_expect_position(
        .{ .column = 5, .line = 1 },
        test_apply(keep_eq, &items_eq, diag_eq, .py310),
    );

    const keep_three = "x = 1 2 3 \\ z\n";
    const items_three = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .number_integer, .text = "1" },
        .{ .kind = .number_integer, .text = "2" },
        .{ .kind = .number_integer, .text = "3" },
        .{ .kind = .error_token, .text = "\\" },
        .{ .kind = .identifier, .text = "z" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_three = test_diag(
        keep_three,
        .unexpected_token,
        .{ .length = 1, .offset = 6 },
        .number_integer,
    );

    try test_expect_position(
        .{ .column = 7, .line = 1 },
        test_apply(keep_three, &items_three, diag_three, .py310),
    );

    const take_two = "x = 1 2 \\ z\n";
    const items_two = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .number_integer, .text = "1" },
        .{ .kind = .number_integer, .text = "2" },
        .{ .kind = .error_token, .text = "\\" },
        .{ .kind = .identifier, .text = "z" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_two = test_diag(
        take_two,
        .unexpected_token,
        .{ .length = 1, .offset = 6 },
        .number_integer,
    );

    try test_expect_position(
        .{ .column = 10, .line = 1 },
        test_apply(take_two, &items_two, diag_two, .py310),
    );

    const string_bs = "x = \"a\" b c \\ z\n";
    const items_string = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .string_plain, .text = "\"a\"" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .identifier, .text = "c" },
        .{ .kind = .error_token, .text = "\\" },
        .{ .kind = .identifier, .text = "z" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_string = test_diag(
        string_bs,
        .unexpected_token,
        .{ .length = 1, .offset = 8 },
        .identifier,
    );

    try test_expect_position(
        .{ .column = 9, .line = 1 },
        test_apply(string_bs, &items_string, diag_string, .py313),
    );

    try test_expect_position(
        .{ .column = 14, .line = 1 },
        test_apply(string_bs, &items_string, diag_string, .py314),
    );
}

test "pre-3.12 f-string unmatched bracket lands on outer f-string" {
    const paren = "x = f'{a)}'\n";
    const items_paren = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .paren_close, .text = ")" },
        .{ .kind = .brace_close, .text = "}" },
        .{ .kind = .f_string_end, .text = "'" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_paren = test_diag(
        paren,
        .unexpected_token,
        .{ .length = 1, .offset = 8 },
        .paren_close,
    );

    try test_expect_position(
        .{ .column = 5, .line = 1 },
        test_apply(paren, &items_paren, diag_paren, .py38),
    );

    try test_expect_position(
        .{ .column = 12, .line = 1 },
        test_apply(paren, &items_paren, diag_paren, .py39),
    );

    try test_expect_position(
        .{ .column = 12, .line = 1 },
        test_apply(paren, &items_paren, diag_paren, .py311),
    );

    try test_expect_position(
        .{ .column = 9, .line = 1 },
        test_apply(paren, &items_paren, diag_paren, .py312),
    );

    const mismatch = "x = f'{[a)}'\n";
    const items_mismatch = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .bracket_open, .text = "[" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .paren_close, .text = ")" },
        .{ .kind = .brace_close, .text = "}" },
        .{ .kind = .f_string_end, .text = "'" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_mismatch = test_diag(
        mismatch,
        .unexpected_token,
        .{ .length = 1, .offset = 9 },
        .paren_close,
    );

    try test_expect_position(
        .{ .column = 5, .line = 1 },
        test_apply(mismatch, &items_mismatch, diag_mismatch, .py38),
    );

    try test_expect_position(
        .{ .column = 13, .line = 1 },
        test_apply(mismatch, &items_mismatch, diag_mismatch, .py39),
    );

    const second_field = "x = f'{a!r}{b)}'\n";
    const items_second = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .bang, .text = "!" },
        .{ .kind = .identifier, .text = "r" },
        .{ .kind = .brace_close, .text = "}" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .paren_close, .text = ")" },
        .{ .kind = .brace_close, .text = "}" },
        .{ .kind = .f_string_end, .text = "'" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_second = test_diag(
        second_field,
        .unexpected_token,
        .{ .length = 1, .offset = 13 },
        .paren_close,
    );

    try test_expect_position(
        .{ .column = 5, .line = 1 },
        test_apply(second_field, &items_second, diag_second, .py38),
    );

    try test_expect_position(
        .{ .column = 17, .line = 1 },
        test_apply(second_field, &items_second, diag_second, .py311),
    );

    const line2 = "y = 1\nx = f'{a)}'\n";
    const items_line2 = [_]TestToken{
        .{ .kind = .identifier, .text = "y" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .number_integer, .text = "1" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .paren_close, .text = ")" },
        .{ .kind = .brace_close, .text = "}" },
        .{ .kind = .f_string_end, .text = "'" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_line2 = test_diag(
        line2,
        .unexpected_token,
        .{ .length = 1, .offset = 14 },
        .paren_close,
    );

    try test_expect_position(
        .{ .column = 5, .line = 2 },
        test_apply(line2, &items_line2, diag_line2, .py38),
    );

    try test_expect_position(
        .{ .column = 12, .line = 2 },
        test_apply(line2, &items_line2, diag_line2, .py311),
    );
}

test "pre-3.12 f-string reparsed lexer errors map relative to field" {
    const qmark = "x = f'{a ? b}'\n";
    const items_qmark = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .error_token, .text = "?" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .brace_close, .text = "}" },
        .{ .kind = .f_string_end, .text = "'" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_qmark = test_diag(
        qmark,
        .unexpected_token,
        .{ .length = 1, .offset = 9 },
        .error_token,
    );

    try test_expect_position(
        .{ .column = 4, .line = 1 },
        test_apply(qmark, &items_qmark, diag_qmark, .py38),
    );

    try test_expect_position(
        .{ .column = 4, .line = 1 },
        test_apply(qmark, &items_qmark, diag_qmark, .py311),
    );

    const bin = "x = f'{0b12}'\n";
    const items_bin = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .error_token, .text = "0b12" },
        .{ .kind = .brace_close, .text = "}" },
        .{ .kind = .f_string_end, .text = "'" },
        .{ .kind = .newline, .text = "\n" },
    };
    const diag_bin = test_diag(bin, .unexpected_token, .{ .length = 4, .offset = 7 }, .error_token);

    try test_expect_position(
        .{ .column = 5, .line = 1 },
        test_apply(bin, &items_bin, diag_bin, .py39),
    );

    try test_expect_position(
        .{ .column = 5, .line = 1 },
        test_apply(bin, &items_bin, diag_bin, .py311),
    );

    const line2_dollar = "y = 1\nx = f'{$}'\n";
    const items_dollar = [_]TestToken{
        .{ .kind = .identifier, .text = "y" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .number_integer, .text = "1" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .error_token, .text = "$" },
        .{ .kind = .brace_close, .text = "}" },
        .{ .kind = .f_string_end, .text = "'" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_dollar = test_diag(
        line2_dollar,
        .unexpected_token,
        .{ .length = 1, .offset = 13 },
        .error_token,
    );

    try test_expect_position(
        .{ .column = 2, .line = 1 },
        test_apply(line2_dollar, &items_dollar, diag_dollar, .py38),
    );

    try test_expect_position(
        .{ .column = 2, .line = 2 },
        test_apply(line2_dollar, &items_dollar, diag_dollar, .py39),
    );

    try test_expect_position(
        .{ .column = 2, .line = 2 },
        test_apply(line2_dollar, &items_dollar, diag_dollar, .py311),
    );

    const line2_number = "y = 1\nx = f'{1__0}'\n";
    const items_number = [_]TestToken{
        .{ .kind = .identifier, .text = "y" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .number_integer, .text = "1" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .error_token, .text = "1__0" },
        .{ .kind = .brace_close, .text = "}" },
        .{ .kind = .f_string_end, .text = "'" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_number = test_diag(
        line2_number,
        .unexpected_token,
        .{ .length = 4, .offset = 13 },
        .error_token,
    );

    try test_expect_position(
        .{ .column = 3, .line = 1 },
        test_apply(line2_number, &items_number, diag_number, .py38),
    );

    try test_expect_position(
        .{ .column = 3, .line = 1 },
        test_apply(line2_number, &items_number, diag_number, .py39),
    );

    try test_expect_position(
        .{ .column = 3, .line = 2 },
        test_apply(line2_number, &items_number, diag_number, .py310),
    );
}

test "pre-3.12 f-string 200 parens reparse while 201 and scanner errors stay outer" {
    try test_expect_position(.{ .column = 201, .line = 1 }, test_fstring_parens_apply(200, .py39));
    try test_expect_position(.{ .column = 201, .line = 1 }, test_fstring_parens_apply(200, .py311));
    try test_expect_position(.{ .column = 5, .line = 1 }, test_fstring_parens_apply(201, .py38));
    try test_expect_position(.{ .column = 413, .line = 1 }, test_fstring_parens_apply(201, .py39));

    const backslash = "x = f'{a\\n}'\n";
    const items_bs = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .error_token, .text = "\\" },
        .{ .kind = .identifier, .text = "n" },
        .{ .kind = .brace_close, .text = "}" },
        .{ .kind = .f_string_end, .text = "'" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_bs = test_diag(
        backslash,
        .unexpected_token,
        .{ .length = 1, .offset = 8 },
        .error_token,
    );

    try test_expect_position(
        .{ .column = 5, .line = 1 },
        test_apply(backslash, &items_bs, diag_bs, .py38),
    );

    try test_expect_position(
        .{ .column = 13, .line = 1 },
        test_apply(backslash, &items_bs, diag_bs, .py311),
    );
}

test "3.10+ later-error scan stops at indentation error" {
    const dedent_quote = "x = 1 2\nif y:\n        a\n    b\nz = \"\n";
    const items_dedent = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .number_integer, .text = "1" },
        .{ .kind = .number_integer, .text = "2" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .if_keyword, .text = "if" },
        .{ .kind = .identifier, .text = "y" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .indent, .text = "        " },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .error_token, .text = "    " },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .identifier, .text = "z" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .error_token, .text = "\"" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_dedent = test_diag(
        dedent_quote,
        .unexpected_token,
        .{ .length = 1, .offset = 6 },
        .number_integer,
    );

    try test_expect_position(
        .{ .column = 7, .line = 1 },
        test_apply(dedent_quote, &items_dedent, diag_dedent, .py310),
    );

    try test_expect_position(
        .{ .column = 7, .line = 1 },
        test_apply(dedent_quote, &items_dedent, diag_dedent, .py315),
    );

    const tab_quote = "x = 1 2\nif y:\n        a\n\tb\nz = \"\n";
    const items_tab = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .number_integer, .text = "1" },
        .{ .kind = .number_integer, .text = "2" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .if_keyword, .text = "if" },
        .{ .kind = .identifier, .text = "y" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .indent, .text = "        " },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .error_token, .text = "\t" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .identifier, .text = "z" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .error_token, .text = "\"" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_tab = test_diag(
        tab_quote,
        .unexpected_token,
        .{ .length = 1, .offset = 6 },
        .number_integer,
    );

    try test_expect_position(
        .{ .column = 7, .line = 1 },
        test_apply(tab_quote, &items_tab, diag_tab, .py310),
    );

    const dedent_bracket = "x = 1 2\nif y:\n    a\n  b\nz = (]\n";
    const items_bracket = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .number_integer, .text = "1" },
        .{ .kind = .number_integer, .text = "2" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .if_keyword, .text = "if" },
        .{ .kind = .identifier, .text = "y" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .indent, .text = "    " },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .error_token, .text = "  " },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .identifier, .text = "z" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .paren_open, .text = "(" },
        .{ .kind = .bracket_close, .text = "]" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_bracket = test_diag(
        dedent_bracket,
        .unexpected_token,
        .{ .length = 1, .offset = 6 },
        .number_integer,
    );

    try test_expect_position(
        .{ .column = 7, .line = 1 },
        test_apply(dedent_bracket, &items_bracket, diag_bracket, .py310),
    );

    const traceback_shape = ",\n    y\n  \"\n";
    const items_tb = [_]TestToken{
        .{ .kind = .comma, .text = "," },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .indent, .text = "    " },
        .{ .kind = .identifier, .text = "y" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .error_token, .text = "  " },
        .{ .kind = .error_token, .text = "\"" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_tb = test_diag(
        traceback_shape,
        .unexpected_token,
        .{ .length = 1, .offset = 0 },
        .comma,
    );

    try test_expect_position(
        .{ .column = 1, .line = 1 },
        test_apply(traceback_shape, &items_tb, diag_tb, .py310),
    );

    const before_indent = "x = 1 2\nz = \"\nif y:\n    a\n  b\n";
    const items_before = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .number_integer, .text = "1" },
        .{ .kind = .number_integer, .text = "2" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .identifier, .text = "z" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .error_token, .text = "\"" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .if_keyword, .text = "if" },
        .{ .kind = .identifier, .text = "y" },
        .{ .kind = .colon, .text = ":" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .indent, .text = "    " },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .error_token, .text = "  " },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_before = test_diag(
        before_indent,
        .unexpected_token,
        .{ .length = 1, .offset = 6 },
        .number_integer,
    );

    try test_expect_position(
        .{ .column = 5, .line = 2 },
        test_apply(before_indent, &items_before, diag_before, .py310),
    );
}

test "leading-zero decimal before bare exponent letter follows exponent path" {
    const s05e = "x = 05E\n";
    const t05e = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .error_token, .text = "05" },
        .{ .kind = .identifier, .text = "E" },
        .{ .kind = .newline, .text = "\n" },
    };
    const d05e = test_diag(s05e, .unexpected_token, .{ .length = 2, .offset = 4 }, .error_token);

    try test_expect_position(.{ .column = 7, .line = 1 }, test_apply(s05e, &t05e, d05e, .py38));
    try test_expect_position(.{ .column = 7, .line = 1 }, test_apply(s05e, &t05e, d05e, .py39));
    try test_expect_position(.{ .column = 6, .line = 1 }, test_apply(s05e, &t05e, d05e, .py310));
    try test_expect_position(.{ .column = 6, .line = 1 }, test_apply(s05e, &t05e, d05e, .py315));

    const s05ex = "x = 05ex\n";
    const t05ex = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .error_token, .text = "05" },
        .{ .kind = .identifier, .text = "ex" },
        .{ .kind = .newline, .text = "\n" },
    };
    const d05ex = test_diag(s05ex, .unexpected_token, .{ .length = 2, .offset = 4 }, .error_token);

    try test_expect_position(.{ .column = 6, .line = 1 }, test_apply(s05ex, &t05ex, d05ex, .py310));

    const s007e = "x = 007E\n";
    const t007e = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .error_token, .text = "007" },
        .{ .kind = .identifier, .text = "E" },
        .{ .kind = .newline, .text = "\n" },
    };
    const d007e = test_diag(s007e, .unexpected_token, .{ .length = 3, .offset = 4 }, .error_token);

    try test_expect_position(.{ .column = 8, .line = 1 }, test_apply(s007e, &t007e, d007e, .py38));
    try test_expect_position(.{ .column = 7, .line = 1 }, test_apply(s007e, &t007e, d007e, .py310));

    const s051e = "x = 05_1E\n";
    const t051e = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .error_token, .text = "05_1" },
        .{ .kind = .identifier, .text = "E" },
        .{ .kind = .newline, .text = "\n" },
    };
    const d051e = test_diag(s051e, .unexpected_token, .{ .length = 4, .offset = 4 }, .error_token);

    try test_expect_position(.{ .column = 8, .line = 1 }, test_apply(s051e, &t051e, d051e, .py310));

    const s05else = "x = 05else\n";
    const t05else = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .error_token, .text = "05" },
        .{ .kind = .else_keyword, .text = "else" },
        .{ .kind = .newline, .text = "\n" },
    };

    const d05else = test_diag(
        s05else,
        .unexpected_token,
        .{ .length = 2, .offset = 4 },
        .error_token,
    );

    try test_expect_position(
        .{ .column = 7, .line = 1 },
        test_apply(s05else, &t05else, d05else, .py38),
    );

    try test_expect_position(
        .{ .column = 7, .line = 1 },
        test_apply(s05else, &t05else, d05else, .py310),
    );

    try test_expect_position(
        .{ .column = 7, .line = 1 },
        test_apply(s05else, &t05else, d05else, .py315),
    );

    const later_else = "a b\nx = 05else\n";
    const items_later_else = [_]TestToken{
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .identifier, .text = "b" },
        .{ .kind = .newline, .text = "\n" },
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .error_token, .text = "05" },
        .{ .kind = .else_keyword, .text = "else" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_later = test_diag(
        later_else,
        .unexpected_token,
        .{ .length = 1, .offset = 2 },
        .identifier,
    );

    try test_expect_position(
        .{ .column = 3, .line = 1 },
        test_apply(later_else, &items_later_else, diag_later, .py310),
    );
}

test "3.8 bad identifier directly after a number lands at identifier end" {
    const deg_k = "1273.15\u{00b0}K\n";
    const items_deg = [_]TestToken{
        .{ .kind = .number_float, .text = "1273.15" },
        .{ .kind = .error_token, .text = "\u{00b0}" },
        .{ .kind = .identifier, .text = "K" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_deg = test_diag(
        deg_k,
        .unexpected_token,
        .{ .length = 2, .offset = 7 },
        .error_token,
    );

    try test_expect_position(
        .{ .column = 9, .line = 1 },
        test_apply(deg_k, &items_deg, diag_deg, .py38),
    );

    try test_expect_position(
        .{ .column = 8, .line = 1 },
        test_apply(deg_k, &items_deg, diag_deg, .py39),
    );

    try test_expect_position(
        .{ .column = 8, .line = 1 },
        test_apply(deg_k, &items_deg, diag_deg, .py311),
    );

    const fig_two = "12.3\u{2007}\u{2007}\n";
    const items_fig = [_]TestToken{
        .{ .kind = .number_float, .text = "12.3" },
        .{ .kind = .error_token, .text = "\u{2007}" },
        .{ .kind = .error_token, .text = "\u{2007}" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_fig = test_diag(
        fig_two,
        .unexpected_token,
        .{ .length = 3, .offset = 4 },
        .error_token,
    );

    try test_expect_position(
        .{ .column = 6, .line = 1 },
        test_apply(fig_two, &items_fig, diag_fig, .py38),
    );

    try test_expect_position(
        .{ .column = 5, .line = 1 },
        test_apply(fig_two, &items_fig, diag_fig, .py39),
    );
}

test "3.8 to 3.11 f-string errors land on concatenation start or token after run" {
    const plus = "f'{a' + 1\n";
    const items_plus = [_]TestToken{
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .error_token, .text = "'" },
        .{ .kind = .plus, .text = "+" },
        .{ .kind = .number_integer, .text = "1" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_plus = test_diag(
        plus,
        .unexpected_token,
        .{ .length = 1, .offset = 4 },
        .error_token,
    );

    try test_expect_position(
        .{ .column = 1, .line = 1 },
        test_apply(plus, &items_plus, diag_plus, .py38),
    );

    try test_expect_position(
        .{ .column = 7, .line = 1 },
        test_apply(plus, &items_plus, diag_plus, .py39),
    );

    try test_expect_position(
        .{ .column = 7, .line = 1 },
        test_apply(plus, &items_plus, diag_plus, .py311),
    );

    const spaces = "f'{a'  \n";
    const items_spaces = [_]TestToken{
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .error_token, .text = "'" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_spaces = test_diag(
        spaces,
        .unexpected_token,
        .{ .length = 1, .offset = 4 },
        .error_token,
    );

    try test_expect_position(
        .{ .column = 8, .line = 1 },
        test_apply(spaces, &items_spaces, diag_spaces, .py39),
    );

    const comment = "f'{a' # c\n";
    const items_comment = [_]TestToken{
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .error_token, .text = "'" },
        .{ .kind = .comment, .text = "# c" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_comment = test_diag(
        comment,
        .unexpected_token,
        .{ .length = 1, .offset = 4 },
        .error_token,
    );

    try test_expect_position(
        .{ .column = 7, .line = 1 },
        test_apply(comment, &items_comment, diag_comment, .py310),
    );

    const paren_nl = "(f'{a'\n)\n";
    const items_paren = [_]TestToken{
        .{ .kind = .paren_open, .text = "(" },
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .error_token, .text = "'" },
        .{ .kind = .paren_close, .text = ")" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_paren = test_diag(
        paren_nl,
        .unexpected_token,
        .{ .length = 1, .offset = 5 },
        .error_token,
    );

    try test_expect_position(
        .{ .column = 2, .line = 1 },
        test_apply(paren_nl, &items_paren, diag_paren, .py38),
    );

    try test_expect_position(
        .{ .column = 1, .line = 2 },
        test_apply(paren_nl, &items_paren, diag_paren, .py310),
    );

    const concat_38 = "'b' f'{a'\n";
    const items_c38 = [_]TestToken{
        .{ .kind = .string_plain, .text = "'b'" },
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .error_token, .text = "'" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_c38 = test_diag(
        concat_38,
        .unexpected_token,
        .{ .length = 1, .offset = 8 },
        .error_token,
    );

    try test_expect_position(
        .{ .column = 1, .line = 1 },
        test_apply(concat_38, &items_c38, diag_c38, .py38),
    );

    try test_expect_position(
        .{ .column = 10, .line = 1 },
        test_apply(concat_38, &items_c38, diag_c38, .py310),
    );

    const concat_fstr = "f'b' f'{a'\n";
    const items_cf = [_]TestToken{
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .f_string_middle, .text = "b" },
        .{ .kind = .f_string_end, .text = "'" },
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .error_token, .text = "'" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_cf = test_diag(
        concat_fstr,
        .unexpected_token,
        .{ .length = 1, .offset = 9 },
        .error_token,
    );

    try test_expect_position(
        .{ .column = 1, .line = 1 },
        test_apply(concat_fstr, &items_cf, diag_cf, .py38),
    );

    try test_expect_position(
        .{ .column = 11, .line = 1 },
        test_apply(concat_fstr, &items_cf, diag_cf, .py310),
    );

    const conv_plus = "x = f'{a!x}' + 1\n";
    const items_conv = [_]TestToken{
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .equal, .text = "=" },
        .{ .kind = .f_string_start, .text = "f'" },
        .{ .kind = .brace_open, .text = "{" },
        .{ .kind = .identifier, .text = "a" },
        .{ .kind = .bang, .text = "!" },
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .brace_close, .text = "}" },
        .{ .kind = .f_string_end, .text = "'" },
        .{ .kind = .plus, .text = "+" },
        .{ .kind = .number_integer, .text = "1" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_conv = test_diag(
        conv_plus,
        .unexpected_token,
        .{ .length = 1, .offset = 9 },
        .identifier,
    );

    try test_expect_position(
        .{ .column = 5, .line = 1 },
        test_apply(conv_plus, &items_conv, diag_conv, .py38),
    );

    try test_expect_position(
        .{ .column = 14, .line = 1 },
        test_apply(conv_plus, &items_conv, diag_conv, .py310),
    );
}

test "3.12+ bad string literal beats following backslash error" {
    const string_bs = "\"\\xhh\" \\ x\n";
    const items_string = [_]TestToken{
        .{ .kind = .string_plain, .text = "\"\\xhh\"" },
        .{ .kind = .error_token, .text = "\\" },
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_string = test_diag(
        string_bs,
        .unexpected_token,
        .{ .length = 6, .offset = 0 },
        .string_plain,
    );

    try test_expect_position(
        .{ .column = 1, .line = 1 },
        test_apply(string_bs, &items_string, diag_string, .py312),
    );

    try test_expect_position(
        .{ .column = 1, .line = 1 },
        test_apply(string_bs, &items_string, diag_string, .py315),
    );

    try test_expect_position(
        .{ .column = 9, .line = 1 },
        test_apply(string_bs, &items_string, diag_string, .py311),
    );

    const fstr_bs = "f\"\\xhh\" \\\n";
    const items_fstr = [_]TestToken{
        .{ .kind = .f_string_start, .text = "f\"" },
        .{ .kind = .f_string_middle, .text = "\\xhh" },
        .{ .kind = .f_string_end, .text = "\"" },
        .{ .kind = .error_token, .text = "\\\n" },
    };

    const diag_fstr = test_diag(
        fstr_bs,
        .unexpected_token,
        .{ .length = 1, .offset = 6 },
        .f_string_end,
    );

    try test_expect_position(
        .{ .column = 7, .line = 1 },
        test_apply(fstr_bs, &items_fstr, diag_fstr, .py312),
    );

    try test_expect_position(
        .{ .column = 7, .line = 1 },
        test_apply(fstr_bs, &items_fstr, diag_fstr, .py315),
    );

    const literal_bytes_bs = "b\"\u{00e9}\" \\ x\n";
    const items_bytes = [_]TestToken{
        .{ .kind = .string_bytes, .text = "b\"\u{00e9}\"" },
        .{ .kind = .error_token, .text = "\\" },
        .{ .kind = .identifier, .text = "x" },
        .{ .kind = .newline, .text = "\n" },
    };

    const diag_bytes = test_diag(
        literal_bytes_bs,
        .unexpected_token,
        .{ .length = 5, .offset = 0 },
        .string_bytes,
    );

    try test_expect_position(
        .{ .column = 7, .line = 1 },
        test_apply(literal_bytes_bs, &items_bytes, diag_bytes, .py311),
    );

    try test_expect_position(
        .{ .column = 1, .line = 1 },
        test_apply(literal_bytes_bs, &items_bytes, diag_bytes, .py312),
    );

    try test_expect_position(
        .{ .column = 1, .line = 1 },
        test_apply(literal_bytes_bs, &items_bytes, diag_bytes, .py315),
    );
}

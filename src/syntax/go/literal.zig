const std = @import("std");
const assert = std.debug.assert;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Kind = @import("kind.zig").Kind;
const Token = @import("../token.zig");
const scan = @import("../../text.zig").scan;
const unicode = @import("../../text.zig").unicode;

pub const LiteralError = struct {
    kind: Diagnostic.Kind,
    length: u32,
    offset: u32,
};

pub const LiteralErrors = struct {
    bytes: ByteErrors,
    escapes: EscapeErrors,
    held: HeldErrors,

    pub fn init(source: []const u8, token: Token, kind: Kind) LiteralErrors {
        assert(token.end() <= source.len);
        assert(token.length > 0);
        assert(is_checked(kind));

        const literal: Literal = .{ .offset = token.offset, .text = token.text(source) };

        var errors: LiteralErrors = .{
            .bytes = .{ .index = 0, .literal = literal },
            .escapes = .{ .end = 0, .index = 0, .literal = literal },
            .held = .empty,
        };

        switch (kind) {
            .comment => errors.held.comment_add(source, token),
            .number => {
                errors.bytes.index = token.length;
                errors.held.number_add(&literal);
            },
            .rune_literal => {
                errors.escapes = .init(&literal);
                errors.held.rune_add(&errors.escapes);
            },
            .string_literal => {
                const is_open = !is_terminated(kind, literal.text);

                if (literal.text[0] == '"') errors.escapes = .init(&literal);
                if (is_open) errors.held.add(literal.error_whole(.unexpected_token));
            },
            else => unreachable,
        }

        return errors;
    }

    pub fn count_max(errors: *const LiteralErrors) u32 {
        const length: u32 = @intCast(errors.bytes.literal.text.len);

        assert(length <= (std.math.maxInt(u32) - held_count_max) / 2);

        return 2 * length + held_count_max;
    }

    pub fn next(errors: *LiteralErrors) ?LiteralError {
        if (errors.held.next()) |found| return found;
        if (errors.bytes.next()) |found| return found;
        return errors.escapes.next();
    }
};

const ByteErrors = struct {
    index: u32,
    literal: Literal,

    fn next(errors: *ByteErrors) ?LiteralError {
        const text = errors.literal.text;

        assert(errors.index <= text.len);

        for (errors.index..text.len) |_| {
            const index = errors.index;
            if (index == text.len) return null;

            const is_ordinary = text[index] > 0 and text[index] < 0x80;

            if (is_ordinary) {
                errors.index = index + 1;

                continue;
            }

            const scalar = unicode.decode(text, index) orelse {
                errors.index = index + 1;

                return errors.literal.error_at(.invalid_byte, index);
            };

            errors.index = index + scalar.width;

            if (scalar.value == 0) return errors.literal.error_at(.null_byte, index);

            if (scalar.value == byte_order_mark) {
                return errors.literal.error_at(.invalid_byte, index);
            }
        }

        return null;
    }
};

const DigitRun = struct {
    end: u32,
    has_digits: bool,
    has_separators: bool,
    invalid: ?u32,
};

const Escape = struct {
    end: u32,
    fault: ?u32,

    fn init(text: []const u8, start: u32) Escape {
        assert(start > 0);
        assert(start <= text.len);
        assert(text[start - 1] == '\\');

        const byte = scan.byte_at(text, start) orelse return .{ .end = start, .fault = start };
        if (byte == text[0]) return .{ .end = start + 1, .fault = null };

        const digits: EscapeDigits = switch (byte) {
            '0'...'7' => .{ .base = 8, .count = 3, .start = start, .value_max = 255 },
            'U' => .{ .base = 16, .count = 8, .start = start + 1, .value_max = scalar_max },
            '\\', 'a', 'b', 'f', 'n', 'r', 't', 'v' => return .{ .end = start + 1, .fault = null },
            'u' => .{ .base = 16, .count = 4, .start = start + 1, .value_max = scalar_max },
            'x' => .{ .base = 16, .count = 2, .start = start + 1, .value_max = 255 },
            else => return .{ .end = start, .fault = start },
        };

        const end = digits.start + digits.count;
        var value: u32 = 0;

        for (digits.start..end) |position| {
            const index: u32 = @intCast(position);
            const digit = digit_value(scan.byte_at(text, index) orelse 0);
            const is_digit = index < text.len and digit < digits.base;

            if (!is_digit) return .{ .end = index, .fault = index };

            value = value * digits.base + digit;
        }

        const is_surrogate = value >= surrogate_first and value <= surrogate_last;
        const is_scalar = value <= digits.value_max and !is_surrogate;

        return .{ .end = end, .fault = if (is_scalar) null else start };
    }
};

const EscapeDigits = struct {
    base: u8,
    count: u8,
    start: u32,
    value_max: u32,
};

const EscapeErrors = struct {
    end: u32,
    index: u32,
    literal: Literal,

    fn init(literal: *const Literal) EscapeErrors {
        assert(literal.text.len > 0);
        assert(literal.text[0] == '"' or literal.text[0] == '\'');

        const length: u32 = @intCast(literal.text.len);
        const end = if (scan.string_is_terminated(literal.text, .escaped)) length - 1 else length;

        assert(end > 0);

        return .{ .end = end, .index = 1, .literal = literal.* };
    }

    fn next(errors: *EscapeErrors) ?LiteralError {
        const text = errors.literal.text;

        assert(errors.end <= text.len);

        for (errors.index..errors.end) |_| {
            if (errors.index >= errors.end) return null;

            const body = text[0..errors.end];
            const slash = std.mem.findScalarPos(u8, body, errors.index, '\\') orelse return null;
            const escape: Escape = .init(text, @intCast(slash + 1));

            assert(escape.end > errors.index);

            errors.index = escape.end;

            if (escape.fault) |fault| return errors.literal.error_at(.invalid_literal, fault);
        }

        return null;
    }

    fn scalar_count(errors: *const EscapeErrors) ?u32 {
        const text = errors.literal.text;

        assert(errors.index == 1);
        assert(errors.end <= text.len);

        var count: u32 = 0;
        var index = errors.index;

        for (errors.index..errors.end) |_| {
            if (index >= errors.end) break;

            count += 1;

            if (text[index] == '\\') {
                const escape: Escape = .init(text, index + 1);
                if (escape.fault != null) return null;

                index = escape.end;
            } else {
                index += if (unicode.decode(text, index)) |scalar| scalar.width else 1;
            }
        }

        assert(count < errors.end);

        return count;
    }
};

const HeldErrors = struct {
    count: u32,
    errors: [held_count_max]LiteralError,
    index: u32,

    const empty: HeldErrors = .{ .count = 0, .errors = undefined, .index = 0 };

    fn add(held: *HeldErrors, added: LiteralError) void {
        assert(held.count < held.errors.len);
        assert(held.index == 0);

        held.errors[held.count] = added;
        held.count += 1;
    }

    fn comment_add(held: *HeldErrors, source: []const u8, token: Token) void {
        assert(token.end() <= source.len);
        assert(held.count == 0);

        const literal: Literal = .{ .offset = token.offset, .text = token.text(source) };

        if (is_terminated(.comment, literal.text)) {
            if (directive_error(source, token)) |found| held.add(found);
        } else {
            held.add(literal.error_whole(.unexpected_token));
        }
    }

    fn next(held: *HeldErrors) ?LiteralError {
        assert(held.index <= held.count);

        if (held.index == held.count) return null;

        defer held.index += 1;

        return held.errors[held.index];
    }

    fn number_add(held: *HeldErrors, literal: *const Literal) void {
        assert(held.count == 0);
        assert(literal.text.len > 0);

        const text = literal.text;
        var number: Number = .init(text, 0);
        var is_integer = true;

        if (scan.byte_at(text, number.offset) == '.') {
            is_integer = false;

            const has_point = number.prefix != 'b' and number.prefix != 'o';
            if (!has_point) held.add(literal.error_at(.invalid_literal, number.offset));

            number.offset += 1;
            _ = number.digits_scan(text, number.base);
        }

        if (!number.has_digits) held.add(literal.error_at(.invalid_literal, number.offset));

        if (exponent_at(text, number.offset)) |letter| {
            is_integer = false;

            if (!number.takes_exponent(letter)) {
                held.add(literal.error_at(.invalid_literal, number.offset));
            }

            const run = number.exponent_scan(text);

            if (!run.has_digits) held.add(literal.error_at(.invalid_literal, number.offset));
        } else if (number.prefix == 'x') {
            if (!is_integer) held.add(literal.error_at(.invalid_literal, number.offset));
        } else {}

        if (scan.byte_at(text, number.offset) == 'i') is_integer = false;

        if (is_integer) {
            if (number.invalid) |invalid| held.add(literal.error_at(.invalid_literal, invalid));
        }

        if (number.has_separators) {
            if (separator_invalid(text)) |invalid| {
                held.add(literal.error_at(.invalid_literal, invalid));
            }
        }
    }

    fn rune_add(held: *HeldErrors, escapes: *const EscapeErrors) void {
        const literal = &escapes.literal;

        assert(held.count == 0);
        assert(literal.text[0] == '\'');

        const count = escapes.scalar_count() orelse return;
        const is_open = !is_terminated(.rune_literal, literal.text);

        if (is_open) {
            held.add(literal.error_whole(.unexpected_token));

            return;
        }

        if (count != 1) held.add(literal.error_whole(.invalid_literal));
    }
};

const Literal = struct {
    offset: u32,
    text: []const u8,

    fn error_at(literal: *const Literal, kind: Diagnostic.Kind, index: u32) LiteralError {
        assert(index <= literal.text.len);

        var length: u32 = 0;

        if (index < literal.text.len) {
            length = if (unicode.decode(literal.text, index)) |scalar| scalar.width else 1;
        }

        return .{ .kind = kind, .length = length, .offset = literal.offset + index };
    }

    fn error_whole(literal: *const Literal, kind: Diagnostic.Kind) LiteralError {
        assert(literal.text.len > 0);

        return .{
            .kind = kind,
            .length = @intCast(literal.text.len),
            .offset = literal.offset,
        };
    }
};

const Number = struct {
    base: u8,
    has_digits: bool,
    has_separators: bool,
    invalid: ?u32,
    offset: u32,
    prefix: u8,

    fn init(source: []const u8, start: u32) Number {
        assert(start < source.len);

        var number: Number = .{
            .base = 10,
            .has_digits = false,
            .has_separators = false,
            .invalid = null,
            .offset = start,
            .prefix = 0,
        };

        if (source[start] == '.') return number;

        if (source[start] == '0') number.prefix_scan(source);

        const run = number.digits_scan(source, number.base);

        number.invalid = run.invalid;

        assert(number.offset > start);

        return number;
    }

    fn digits_scan(number: *Number, source: []const u8, base: u8) DigitRun {
        assert(number.offset <= source.len);
        assert(base == 10 or base == number.base);

        const run = digits_run(source, number.offset, base);

        number.offset = run.end;
        number.has_digits = number.has_digits or run.has_digits;
        number.has_separators = number.has_separators or run.has_separators;

        return run;
    }

    fn exponent_scan(number: *Number, source: []const u8) DigitRun {
        assert(exponent_at(source, number.offset) != null);

        number.offset += 1;

        const sign = scan.byte_at(source, number.offset) orelse 0;
        const has_sign = sign == '+' or sign == '-';

        if (has_sign) number.offset += 1;

        return number.digits_scan(source, 10);
    }

    fn prefix_scan(number: *Number, source: []const u8) void {
        assert(source[number.offset] == '0');

        const marker = std.ascii.toLower(scan.byte_at(source, number.offset + 1) orelse 0);

        number.base = switch (marker) {
            'b' => 2,
            'x' => 16,
            else => 8,
        };

        number.prefix = switch (marker) {
            'b', 'o', 'x' => marker,
            else => '0',
        };

        number.has_digits = number.prefix == '0';
        number.offset += if (number.has_digits) 1 else 2;
    }

    fn takes_exponent(number: *const Number, letter: u8) bool {
        assert(letter == 'e' or letter == 'p');

        if (letter == 'p') return number.prefix == 'x';
        return number.prefix == 0 or number.prefix == '0';
    }
};

const Trailing = struct {
    start: u32,
    value: ?u64,
};

const byte_order_mark: u21 = 0xfeff;
const directive_number_max: i64 = 1 << 30;
const directive_prefix = "line ";
const directive_start: u32 = 2 + directive_prefix.len;
const held_count_max = 6;
const scalar_max: u32 = 0x10ffff;
const surrogate_first: u32 = 0xd800;
const surrogate_last: u32 = 0xdfff;

fn digit_value(byte: u8) u8 {
    const value: u8 = switch (byte) {
        '0'...'9' => byte - '0',
        'A'...'F' => byte - 'A' + 10,
        'a'...'f' => byte - 'a' + 10,
        else => 16,
    };

    assert(value <= 16);

    return value;
}

fn digits_run(source: []const u8, start: u32, base: u8) DigitRun {
    assert(start <= source.len);
    assert(base == 2 or base == 8 or base == 10 or base == 16);

    const base_scanned = @max(base, 10);

    var run: DigitRun = .{
        .end = @intCast(source.len),
        .has_digits = false,
        .has_separators = false,
        .invalid = null,
    };

    for (source[start..], start..) |byte, index| {
        const value = digit_value(byte);

        if (byte == '_') {
            run.has_separators = true;
        } else if (value < base_scanned) {
            run.has_digits = true;

            if (value >= base) run.invalid = run.invalid orelse @intCast(index);
        } else {
            run.end = @intCast(index);

            break;
        }
    }

    assert(run.end >= start);

    return run;
}

fn directive_error(source: []const u8, token: Token) ?LiteralError {
    assert(token.end() <= source.len);
    assert(token.length >= 2);

    const text = directive_text(source, token) orelse return null;
    const tail = trailing_number(text) orelse return null;
    const offset = token.offset + directive_start;

    const tail_error: LiteralError = .{
        .kind = .invalid_literal,
        .length = @as(u32, @intCast(text.len)) - tail.start,
        .offset = offset + tail.start,
    };

    const tail_value = tail.value orelse return tail_error;
    const is_tail_valid = is_directive_number(tail_value);
    const line = trailing_number(text[0 .. tail.start - 1]) orelse {
        return if (is_tail_valid) null else tail_error;
    };

    if (!is_tail_valid) return tail_error;

    const line_value = line.value orelse return null;
    if (is_directive_number(line_value)) return null;

    return .{
        .kind = .invalid_literal,
        .length = tail.start - 1 - line.start,
        .offset = offset + line.start,
    };
}

fn directive_number(text: []const u8) ?u64 {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len == 0) return null;

    var value: u64 = 0;

    for (text) |byte| {
        if (!std.ascii.isDigit(byte)) return null;

        value = std.math.mul(u64, value, 10) catch |err| switch (err) {
            error.Overflow => return null,
        };

        value = std.math.add(u64, value, byte - '0') catch |err| switch (err) {
            error.Overflow => return null,
        };

        assert(value >= byte - '0');
    }

    return value;
}

fn directive_text(source: []const u8, token: Token) ?[]const u8 {
    assert(token.end() <= source.len);
    assert(token.length >= 2);

    var text = token.text(source);

    if (text[1] == '*') {
        text = text[0 .. text.len - 2];
    } else {
        const starts_line = token.offset == 0 or source[token.offset - 1] == '\n';
        if (!starts_line) return null;

        text = source[token.offset..scan.line_end(source, token.offset)];

        if (std.mem.endsWith(u8, text, "\r")) text = text[0 .. text.len - 1];
    }

    if (!std.mem.startsWith(u8, text[2..], directive_prefix)) return null;
    return text[directive_start..];
}

fn exponent_at(source: []const u8, offset: u32) ?u8 {
    assert(offset <= source.len);

    return switch (std.ascii.toLower(scan.byte_at(source, offset) orelse 0)) {
        'e', 'p' => |letter| letter,
        else => null,
    };
}

pub fn is_checked(kind: Kind) bool {
    return switch (kind) {
        .comment, .number, .rune_literal, .string_literal => true,
        else => false,
    };
}

fn is_directive_number(value: u64) bool {
    const signed: i64 = @bitCast(value);

    return signed != 0 and signed <= directive_number_max;
}

pub fn is_terminated(kind: Kind, text: []const u8) bool {
    assert(text.len > 0);

    return switch (kind) {
        .comment => switch (text[1]) {
            '*' => text.len >= 4 and std.mem.endsWith(u8, text, "*/"),
            else => true,
        },
        .rune_literal => scan.string_is_terminated(text, .escaped),
        .string_literal => scan.string_is_terminated(text, if (text[0] == '`') .raw else .escaped),
        else => true,
    };
}

pub fn number_end(source: []const u8, start: u32) u32 {
    assert(start < source.len);
    assert(std.ascii.isDigit(source[start]) or source[start] == '.');

    var number: Number = .init(source, start);

    if (scan.byte_at(source, number.offset) == '.') {
        number.offset += 1;
        _ = number.digits_scan(source, number.base);
    }

    if (exponent_at(source, number.offset) != null) _ = number.exponent_scan(source);
    if (scan.byte_at(source, number.offset) == 'i') number.offset += 1;

    assert(number.offset > start);
    assert(number.offset <= source.len);

    return number.offset;
}

fn separator_invalid(text: []const u8) ?u32 {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    const has_prefix = text.len >= 2 and text[0] == '0';
    const marker = if (has_prefix) std.ascii.toLower(text[1]) else 0;
    const is_marked = marker == 'b' or marker == 'o' or marker == 'x';
    const start: u32 = if (is_marked) 2 else 0;
    var has_digit_before = is_marked;
    var separator_before: ?u32 = null;

    for (text[start..], start..) |byte, position| {
        const is_digit = if (marker == 'x') std.ascii.isHex(byte) else std.ascii.isDigit(byte);

        if (byte == '_') {
            const index: u32 = @intCast(position);
            if (!has_digit_before) return index;

            separator_before = index;
        } else if (is_digit) {
            separator_before = null;
        } else {
            if (separator_before) |separator| return separator;
        }

        has_digit_before = is_digit;
    }

    if (separator_before) |separator| assert(separator == text.len - 1);

    return separator_before;
}

fn trailing_number(text: []const u8) ?Trailing {
    assert(text.len <= std.math.maxInt(u32));

    const colon = std.mem.findScalarLast(u8, text, ':') orelse return null;
    const start: u32 = @intCast(colon + 1);

    return .{ .start = start, .value = directive_number(text[start..]) };
}

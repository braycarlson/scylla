const std = @import("std");
const assert = std.debug.assert;
const token_module = @import("token.zig");
const tokenizer_module = @import("tokenizer.zig");
const FailedError = tokenizer_module.FailedError;
const Token = token_module.Token;
const Tokenizer = tokenizer_module.Tokenizer;

const Radix = enum {
    binary,
    hexadecimal,
    octal,

    fn has_digit(radix: Radix, byte: ?u8) bool {
        return switch (byte orelse return false) {
            '0', '1' => true,
            '2'...'7' => radix != .binary,
            '8', '9' => radix == .hexadecimal,
            'A'...'F', 'a'...'f' => radix == .hexadecimal,
            else => false,
        };
    }
};

const Following = struct {
    byte: ?u8,
};

pub fn fraction(tokenizer: *Tokenizer, byte: ?u8) FailedError!Token {
    if (byte != null) assert(tokenizer.cursor > tokenizer.start.?);
    assert(tokenizer.start != null);

    const next = if (tokenizer_module.is_digit(byte)) (try decimal_tail(tokenizer)).byte else byte;

    return exponent(tokenizer, next);
}

pub fn scan(tokenizer: *Tokenizer, first: u8) FailedError!Token {
    assert(tokenizer_module.is_digit(first));
    assert(tokenizer.start != null);

    if (first != '0') return decimal(tokenizer, (try decimal_tail(tokenizer)).byte);

    const second = tokenizer.read();

    return switch (second orelse return zeros(tokenizer, second)) {
        'B', 'b' => radix_scan(tokenizer, .binary),
        'O', 'o' => radix_scan(tokenizer, .octal),
        'X', 'x' => radix_scan(tokenizer, .hexadecimal),
        else => zeros(tokenizer, second),
    };
}

fn decimal(tokenizer: *Tokenizer, byte: ?u8) FailedError!Token {
    assert(!tokenizer_module.is_digit(byte));

    if (byte == '.') return fraction(tokenizer, tokenizer.read());

    return exponent(tokenizer, byte);
}

fn decimal_tail(tokenizer: *Tokenizer) FailedError!Following {
    const digits_max = tokenizer.text_end - tokenizer.window.start + 1;

    for (0..digits_max) |_| {
        var byte = tokenizer.read();

        if (tokenizer_module.is_digit(byte)) continue;
        if (byte != '_') return .{ .byte = byte };

        byte = tokenizer.read();

        if (!tokenizer_module.is_digit(byte)) {
            tokenizer.unread(byte);

            return tokenizer.fail("invalid decimal literal", &.none);
        }
    }

    unreachable;
}

fn end_check(tokenizer: *Tokenizer, byte: ?u8, format: []const u8) FailedError!void {
    if (byte != null) assert(tokenizer.cursor > tokenizer.start.?);
    assert(format.len > 0);

    if (!tokenizer.version.at_least(.py310)) return;

    const value = byte orelse return;
    const is_keyword = switch (value) {
        'a' => looks_at(tokenizer, "nd"),
        'e' => looks_at(tokenizer, "lse"),
        'f' => looks_at(tokenizer, "or"),
        'i' => starts_if_in_is(tokenizer),
        'n' => looks_at(tokenizer, "ot"),
        'o' => looks_at(tokenizer, "r"),
        else => false,
    };

    const is_separate = is_keyword or !tokenizer_module.is_identifier_continue(value);
    if (is_separate) return;

    const is_later = value >= 0x80 and tokenizer.version.at_least(.py311);
    if (is_later) return;

    tokenizer.unread(byte);

    return tokenizer.fail(format, &.none);
}

fn exponent(tokenizer: *Tokenizer, byte: ?u8) FailedError!Token {
    if (byte != null) assert(tokenizer.cursor > tokenizer.start.?);
    assert(tokenizer.start != null);

    const is_plain = byte != 'e' and byte != 'E';
    if (is_plain) return imaginary(tokenizer, byte);

    const sign = tokenizer.read();
    const is_signed = sign == '+' or sign == '-';

    if (is_signed) {
        const digit = tokenizer.read();

        if (!tokenizer_module.is_digit(digit)) {
            tokenizer.unread(digit);

            return tokenizer.fail("invalid decimal literal", &.none);
        }

        return imaginary(tokenizer, (try decimal_tail(tokenizer)).byte);
    }

    if (tokenizer_module.is_digit(sign)) {
        return imaginary(tokenizer, (try decimal_tail(tokenizer)).byte);
    }

    tokenizer.unread(sign);

    try end_check(tokenizer, byte, "invalid decimal literal");

    tokenizer.unread(byte);

    return tokenizer.token(.number, tokenizer.start, tokenizer.cursor);
}

fn imaginary(tokenizer: *Tokenizer, byte: ?u8) FailedError!Token {
    if (byte != null) assert(tokenizer.cursor > tokenizer.start.?);
    assert(tokenizer.start != null);

    var last = byte;
    const is_imaginary = byte == 'j' or byte == 'J';

    if (is_imaginary) {
        last = tokenizer.read();

        try end_check(tokenizer, last, "invalid imaginary literal");
    } else {
        try end_check(tokenizer, last, "invalid decimal literal");
    }

    tokenizer.unread(last);

    return tokenizer.token(.number, tokenizer.start, tokenizer.cursor);
}

fn looks_at(tokenizer: *Tokenizer, comptime text: []const u8) bool {
    comptime assert(text.len > 0);

    var read: [text.len + 1]?u8 = undefined;
    var count: u32 = 0;
    var is_word = true;

    for (text) |wanted| {
        read[count] = tokenizer.read();
        count += 1;

        if (read[count - 1] != wanted) {
            is_word = false;

            break;
        }
    }

    if (is_word) {
        read[count] = tokenizer.read();
        is_word = !tokenizer_module.is_identifier_continue(read[count]);
        count += 1;
    }

    for (0..count) |index| tokenizer.unread(read[count - 1 - index]);

    return is_word;
}

fn radix_digit_fail(tokenizer: *Tokenizer, radix: Radix, byte: ?u8) FailedError {
    assert(!radix.has_digit(byte));

    if (tokenizer_module.is_digit(byte)) return radix_digit_large(tokenizer, radix, byte.?);

    tokenizer.unread(byte);

    return tokenizer.fail(radix_format(radix), &.none);
}

fn radix_digit_large(tokenizer: *Tokenizer, radix: Radix, digit: u8) FailedError {
    assert(radix != .hexadecimal);
    assert(!radix.has_digit(digit));

    return tokenizer.fail(
        if (radix == .binary)
            "invalid digit '%c' in binary literal"
        else
            "invalid digit '%c' in octal literal",
        &.{ .characters = .{ digit, 0 } },
    );
}

fn radix_format(radix: Radix) []const u8 {
    return switch (radix) {
        .binary => "invalid binary literal",
        .hexadecimal => "invalid hexadecimal literal",
        .octal => "invalid octal literal",
    };
}

fn radix_scan(tokenizer: *Tokenizer, radix: Radix) FailedError!Token {
    assert(tokenizer.start != null);

    const digits_max = tokenizer.text_end - tokenizer.window.start + 1;
    var byte = tokenizer.read();

    for (0..digits_max) |_| {
        if (byte == '_') byte = tokenizer.read();

        if (!radix.has_digit(byte)) {
            const is_returned = !tokenizer.version.at_least(.py310) and
                tokenizer_module.is_digit(byte);

            if (is_returned) tokenizer.unread(byte);

            return radix_digit_fail(tokenizer, radix, byte);
        }

        for (0..digits_max) |_| {
            byte = tokenizer.read();

            if (!radix.has_digit(byte)) break;
        }

        if (byte != '_') break;
    }

    if (tokenizer_module.is_digit(byte)) return radix_digit_large(tokenizer, radix, byte.?);

    try end_check(tokenizer, byte, radix_format(radix));

    tokenizer.unread(byte);

    return tokenizer.token(.number, tokenizer.start, tokenizer.cursor);
}

fn starts_if_in_is(tokenizer: *Tokenizer) bool {
    const byte = tokenizer.read();

    tokenizer.unread(byte);

    return byte == 'f' or byte == 'n' or byte == 's';
}

fn zeros(tokenizer: *Tokenizer, second: ?u8) FailedError!Token {
    if (second != null) assert(tokenizer.cursor > tokenizer.start.?);
    assert(tokenizer.start != null);

    const digits_max = tokenizer.text_end - tokenizer.window.start + 1;
    var byte = second;

    for (0..digits_max) |_| {
        if (byte == '_') {
            byte = tokenizer.read();

            if (!tokenizer_module.is_digit(byte)) {
                tokenizer.unread(byte);

                return tokenizer.fail("invalid decimal literal", &.none);
            }
        }

        if (byte != '0') break;

        byte = tokenizer.read();
    }

    const zeros_end = tokenizer.cursor;

    if (!tokenizer_module.is_digit(byte)) return decimal(tokenizer, byte);

    byte = (try decimal_tail(tokenizer)).byte;

    const is_float = switch (byte orelse 0) {
        '.', 'E', 'J', 'e', 'j' => true,
        else => false,
    };

    if (is_float) return decimal(tokenizer, byte);

    tokenizer.unread(byte);

    return zeros_fail(tokenizer, zeros_end);
}

fn zeros_fail(tokenizer: *Tokenizer, zeros_end: u32) FailedError {
    const format = "leading zeros in decimal integer literals are not permitted; " ++
        "use an 0o prefix for octal integers";

    assert(zeros_end <= tokenizer.cursor);

    if (!tokenizer.version.at_least(.py310)) return tokenizer.fail(format, &.none);

    const start = tokenizer.start.?;
    const column = if (tokenizer.version.at_least(.py315))
        tokenizer.characters_between(.{ .end = start, .start = tokenizer.line_start }) + 1
    else
        tokenizer.size_between(.{ .end = start, .start = tokenizer.line_start }) + 1;

    return tokenizer.fail_at(.{ .column = column, .end = zeros_end - 1 }, format, &.none);
}

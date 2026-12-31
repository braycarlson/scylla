const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;
const unicode = @import("../../text.zig").unicode;

pub const Fault = enum(u8) {
    none,
    invalid_byte,
    invalid_literal,
    unterminated_comment,
    unterminated_literal,
};

const StringMode = enum(u8) {
    byte,
    c_string,
    normal,
};

const Delimited = struct {
    body_end: usize,
    body_start: usize,
    raw: bool,
    suffix_start: usize,
};

const EscapeResult = union(enum) {
    fault: Fault,
    next: u32,
};

const NumberScan = struct {
    end: usize,
    valid: bool,
};

const Radix = struct {
    base: u8,
    start: u32,
};

const suffixes_float = [_][]const u8{ "f16", "f32", "f64", "f128" };

const suffixes_integer = [_][]const u8{
    "i8",
    "i16",
    "i32",
    "i64",
    "i128",
    "isize",
    "u8",
    "u16",
    "u32",
    "u64",
    "u128",
    "usize",
};

pub fn check_token(kind: Kind, text: []const u8) Fault {
    assert(kind.is_token());
    assert(text.len > 0);

    return switch (kind) {
        .comment, .doc_comment => check_comment(text, kind),
        .number => check_number(text),
        .string_literal => check_string(text, .normal),
        .byte_string_literal => check_string(text, .byte),
        .c_string_literal => check_string(text, .c_string),
        .char_literal => check_char(text, .normal),
        .byte_literal => check_char(text, .byte),
        else => .none,
    };
}

pub fn check_comment(text: []const u8, kind: Kind) Fault {
    assert(text.len > 0);
    assert(kind == .comment or kind == .doc_comment);

    if (std.mem.startsWith(u8, text, "/*")) {
        if (!block_comment_closed(text)) return .unterminated_comment;
    }

    const plain = std.mem.startsWith(u8, text, "////") or std.mem.startsWith(u8, text, "/***");
    const documented = kind == .doc_comment and !plain;
    const tainted = documented and has_bare_cr(text);
    if (tainted) return .invalid_byte;

    return .none;
}

pub fn check_number(text: []const u8) Fault {
    assert(text.len > 0);
    assert(std.ascii.isDigit(text[0]));

    const scanned = scan_number_body(text);

    assert(scanned.end <= text.len);

    if (!scanned.valid) return .invalid_literal;
    return .none;
}

pub fn has_number_suffix(text: []const u8) bool {
    assert(text.len > 0);
    assert(std.ascii.isDigit(text[0]));

    const scanned = scan_number_body(text);

    assert(scanned.end <= text.len);

    return scanned.end < text.len;
}

pub fn has_unknown_suffix(text: []const u8) bool {
    assert(text.len > 0);
    assert(std.ascii.isDigit(text[0]));

    const scanned = scan_number_body(text);

    assert(scanned.end <= text.len);

    if (scanned.end == text.len) return false;

    const suffix = text[scanned.end..];

    for (suffixes_float) |known| {
        if (std.mem.eql(u8, suffix, known)) return number_radix(text).base != 10;
    }

    const body = text[0..scanned.end];
    const fractional = std.mem.findScalar(u8, body, '.') != null;
    const exponential = number_radix(text).base == 10 and std.mem.findAny(u8, body, "eE") != null;
    const floated = fractional or exponential;
    if (floated) return true;

    for (suffixes_integer) |known| {
        if (std.mem.eql(u8, suffix, known)) return false;
    }

    return true;
}

pub fn has_string_suffix(text: []const u8) bool {
    assert(text.len > 0);

    const delimited = split_string(text) orelse return false;

    assert(delimited.suffix_start <= text.len);

    return delimited.suffix_start < text.len;
}

fn check_string(text: []const u8, mode: StringMode) Fault {
    assert(text.len > 0);

    const delimited = split_string(text) orelse return .unterminated_literal;

    assert(delimited.body_start <= delimited.body_end);
    assert(delimited.suffix_start <= text.len);

    if (std.mem.eql(u8, text[delimited.suffix_start..], "_")) return .invalid_literal;

    const body = text[delimited.body_start..delimited.body_end];

    if (delimited.raw) return check_raw_body(body, mode);
    return check_escaped_body(body, mode);
}

fn check_char(text: []const u8, mode: StringMode) Fault {
    assert(text.len > 0);
    assert(mode == .normal or mode == .byte);

    const start: usize = if (mode == .byte) 1 else 0;
    if (start >= text.len) return .unterminated_literal;
    if (text[start] != '\'') return .unterminated_literal;

    const close = find_char_close(text, start + 1) orelse return .unterminated_literal;

    assert(close > start);
    assert(close < text.len);

    if (std.mem.eql(u8, text[close + 1 ..], "_")) return .invalid_literal;

    const body = text[start + 1 .. close];
    if (body.len == 0) return .invalid_literal;

    return check_char_body(body, mode);
}

fn check_char_body(body: []const u8, mode: StringMode) Fault {
    assert(body.len > 0);
    assert(mode == .normal or mode == .byte);

    if (body[0] == '\\') {
        const result = scan_escape(body, 1, mode, false);

        return switch (result) {
            .fault => |fault| fault,
            .next => |next| if (next == body.len) .none else .invalid_literal,
        };
    }

    switch (body[0]) {
        '\t', '\n', '\r', '\'' => return .invalid_literal,
        else => {},
    }

    if (mode == .byte) {
        if (body[0] >= 0x80) return .invalid_literal;
        return if (body.len == 1) .none else .invalid_literal;
    }

    const width = char_width(body, 0) orelse return .invalid_literal;

    assert(width > 0);

    return if (width == body.len) .none else .invalid_literal;
}

fn check_raw_body(body: []const u8, mode: StringMode) Fault {
    assert(body.len <= std.math.maxInt(u32));

    for (body, 0..) |byte, index| {
        if (byte == '\r') {
            if (!crlf_at(body, index)) return .invalid_byte;
        }

        if (mode == .byte) {
            if (byte >= 0x80) return .invalid_literal;
        }

        if (mode == .c_string) {
            if (byte == 0) return .invalid_literal;
        }
    }

    return .none;
}

fn check_escaped_body(body: []const u8, mode: StringMode) Fault {
    assert(body.len <= std.math.maxInt(u32));

    var index: usize = 0;

    for (0..body.len + 1) |_| {
        if (index >= body.len) return .none;

        const byte = body[index];

        if (byte == '\\') {
            switch (scan_escape(body, index + 1, mode, true)) {
                .fault => |fault| return fault,
                .next => |next| {
                    assert(next > index);

                    index = next;
                },
            }

            continue;
        }

        if (byte == '\r') {
            if (!crlf_at(body, index)) return .invalid_byte;
        }

        if (mode == .byte) {
            if (byte >= 0x80) return .invalid_literal;
        }

        if (mode == .c_string) {
            if (byte == 0) return .invalid_literal;
        }

        index += 1;
    }

    unreachable;
}

fn scan_escape(body: []const u8, start: usize, mode: StringMode, multiline: bool) EscapeResult {
    assert(start <= body.len);

    if (start >= body.len) return .{ .fault = .invalid_literal };

    const byte = body[start];

    switch (byte) {
        'n', 'r', 't', '\\', '\'', '"' => return .{ .next = @intCast(start + 1) },
        '0' => {
            if (mode == .c_string) return .{ .fault = .invalid_literal };
            return .{ .next = @intCast(start + 1) };
        },
        'x' => return scan_hex_escape(body, start + 1, mode),
        'u' => return scan_unicode_escape(body, start + 1, mode),
        '\n' => {
            if (!multiline) return .{ .fault = .invalid_literal };
            return .{ .next = @intCast(skip_continuation_space(body, start + 1)) };
        },
        '\r' => {
            if (!multiline) return .{ .fault = .invalid_literal };

            if (!crlf_at(body, start)) {
                return .{ .fault = .invalid_literal };
            }

            return .{ .next = @intCast(skip_continuation_space(body, start + 2)) };
        },
        else => return .{ .fault = .invalid_literal },
    }
}

fn scan_hex_escape(body: []const u8, start: usize, mode: StringMode) EscapeResult {
    assert(start <= body.len);

    if (start + 2 > body.len) return .{ .fault = .invalid_literal };

    const high = hex_value(body[start]) orelse return .{ .fault = .invalid_literal };
    const low = hex_value(body[start + 1]) orelse return .{ .fault = .invalid_literal };
    const value: u8 = (high << 4) | low;

    if (mode == .normal) {
        if (value > 0x7f) return .{ .fault = .invalid_literal };
    }

    if (mode == .c_string) {
        if (value == 0) return .{ .fault = .invalid_literal };
    }

    assert(start + 2 <= body.len);

    return .{ .next = @intCast(start + 2) };
}

fn scan_unicode_escape(body: []const u8, start: usize, mode: StringMode) EscapeResult {
    assert(start <= body.len);

    if (mode == .byte) return .{ .fault = .invalid_literal };
    if (start >= body.len) return .{ .fault = .invalid_literal };
    if (body[start] != '{') return .{ .fault = .invalid_literal };

    var index = start + 1;
    if (index >= body.len) return .{ .fault = .invalid_literal };
    if (hex_value(body[index]) == null) return .{ .fault = .invalid_literal };

    var value: u32 = 0;
    var digits: u32 = 0;

    for (0..body.len - index + 1) |_| {
        if (index >= body.len) return .{ .fault = .invalid_literal };

        const byte = body[index];

        if (byte == '}') {
            assert(digits > 0);

            if (digits > 6) return .{ .fault = .invalid_literal };
            if (value > 0x10ffff) return .{ .fault = .invalid_literal };

            if (value >= 0xd800) {
                if (value <= 0xdfff) return .{ .fault = .invalid_literal };
            }

            if (mode == .c_string) {
                if (value == 0) return .{ .fault = .invalid_literal };
            }

            return .{ .next = @intCast(index + 1) };
        }

        if (byte == '_') {
            index += 1;

            continue;
        }

        const digit = hex_value(byte) orelse return .{ .fault = .invalid_literal };

        if (digits < 6) value = (value << 4) | digit;

        digits += 1;
        index += 1;
    }

    return .{ .fault = .invalid_literal };
}

fn skip_continuation_space(body: []const u8, start: usize) usize {
    assert(start <= body.len);

    var index = start;

    while (index < body.len) : (index += 1) {
        switch (body[index]) {
            ' ', '\t', '\n', '\r' => {},
            else => break,
        }
    }

    assert(index >= start);
    assert(index <= body.len);

    return index;
}

fn scan_number_body(text: []const u8) NumberScan {
    assert(text.len > 0);
    assert(std.ascii.isDigit(text[0]));

    const radix = number_radix(text);
    const integer = scan_integer_digits(text, radix.start, radix.base);
    var index = integer.end;
    var valid = integer.valid;

    if (index < text.len) {
        if (text[index] == '.') {
            if (radix.base != 10) valid = false;

            index = skip_decimal_digits(text, index + 1);
        }
    }

    if (radix.base != 16) {
        if (index < text.len) {
            if (is_exponent_marker(text[index])) {
                if (radix.base != 10) valid = false;

                const exponent = scan_exponent(text, index + 1);

                index = exponent.end;

                if (!exponent.valid) valid = false;
            }
        }
    }

    assert(index <= text.len);

    return .{ .end = index, .valid = valid };
}

fn number_radix(text: []const u8) Radix {
    assert(text.len > 0);
    assert(std.ascii.isDigit(text[0]));

    if (text.len < 2) return .{ .base = 10, .start = 0 };
    if (text[0] != '0') return .{ .base = 10, .start = 0 };

    return switch (text[1]) {
        'b' => .{ .base = 2, .start = 2 },
        'o' => .{ .base = 8, .start = 2 },
        'x' => .{ .base = 16, .start = 2 },
        else => .{ .base = 10, .start = 0 },
    };
}

fn scan_integer_digits(text: []const u8, start: usize, base: u8) NumberScan {
    assert(start <= text.len);
    assert(base == 2 or base == 8 or base == 10 or base == 16);

    var index = start;
    var has_digit = false;
    var valid = true;

    while (index < text.len) : (index += 1) {
        const byte = text[index];

        if (byte == '_') continue;

        if (base == 16) {
            if (!std.ascii.isHex(byte)) break;

            has_digit = true;

            continue;
        }

        if (!std.ascii.isDigit(byte)) break;

        if (base == 2) {
            if (byte > '1') valid = false;
        }

        if (base == 8) {
            if (byte > '7') valid = false;
        }

        has_digit = true;
    }

    if (!has_digit) valid = false;

    assert(index >= start);
    assert(index <= text.len);

    return .{ .end = index, .valid = valid };
}

fn skip_decimal_digits(text: []const u8, start: usize) usize {
    assert(start <= text.len);

    var index = start;

    while (index < text.len) : (index += 1) {
        const byte = text[index];

        if (byte == '_') continue;
        if (!std.ascii.isDigit(byte)) break;
    }

    assert(index >= start);
    assert(index <= text.len);

    return index;
}

fn scan_exponent(text: []const u8, start: usize) NumberScan {
    assert(start <= text.len);

    var index = start;

    if (index < text.len) {
        switch (text[index]) {
            '+', '-' => index += 1,
            else => {},
        }
    }

    var has_exponent = false;

    while (index < text.len) : (index += 1) {
        const byte = text[index];

        if (byte == '_') continue;
        if (!std.ascii.isDigit(byte)) break;

        has_exponent = true;
    }

    assert(index >= start);
    assert(index <= text.len);

    return .{ .end = index, .valid = has_exponent };
}

fn split_string(text: []const u8) ?Delimited {
    assert(text.len > 0);

    const quote = std.mem.findScalar(u8, text, '"') orelse return null;
    const prefix = text[0..quote];

    if (std.mem.findScalar(u8, prefix, 'r') != null) {
        const hashes = std.mem.countScalar(u8, prefix, '#');
        var index = quote + 1;

        while (index < text.len) : (index += 1) {
            if (text[index] != '"') continue;

            const stop = index + 1 + hashes;
            if (stop > text.len) return null;

            if (std.mem.allEqual(u8, text[index + 1 .. stop], '#')) {
                assert(stop <= text.len);

                return .{
                    .body_end = index,
                    .body_start = quote + 1,
                    .raw = true,
                    .suffix_start = stop,
                };
            }
        }

        return null;
    }

    var index = quote + 1;

    while (index < text.len) {
        if (text[index] == '\\') {
            index += 2;

            continue;
        }

        if (text[index] == '"') {
            assert(index + 1 <= text.len);

            return .{
                .body_end = index,
                .body_start = quote + 1,
                .raw = false,
                .suffix_start = index + 1,
            };
        }

        index += 1;
    }

    return null;
}

fn find_char_close(text: []const u8, start: usize) ?usize {
    assert(start <= text.len);

    var index = start;

    while (index < text.len) {
        if (text[index] == '\\') {
            index += 2;

            continue;
        }

        if (text[index] == '\'') return index;

        index += 1;
    }

    return null;
}

fn block_comment_closed(text: []const u8) bool {
    assert(std.mem.startsWith(u8, text, "/*"));

    var depth: u32 = 0;
    var index: usize = 0;

    while (index + 1 < text.len) {
        const pair = text[index..][0..2];

        if (std.mem.eql(u8, pair, "/*")) {
            depth += 1;
            index += 2;

            continue;
        }

        if (std.mem.eql(u8, pair, "*/")) {
            depth -|= 1;
            index += 2;

            if (depth == 0) return index == text.len;

            continue;
        }

        index += 1;
    }

    return false;
}

fn has_bare_cr(bytes: []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));

    var index: usize = 0;

    while (index < bytes.len) {
        const found = std.mem.findScalarPos(u8, bytes, index, '\r') orelse return false;
        if (found + 1 >= bytes.len) return true;
        if (bytes[found + 1] != '\n') return true;

        index = found + 1;
    }

    return false;
}

fn crlf_at(body: []const u8, index: usize) bool {
    assert(index < body.len);
    assert(body[index] == '\r');

    if (index + 1 >= body.len) return false;
    return body[index + 1] == '\n';
}

fn is_exponent_marker(byte: u8) bool {
    return switch (byte) {
        'e', 'E' => true,
        else => false,
    };
}

fn hex_value(byte: u8) ?u8 {
    const result: u8 = switch (byte) {
        '0'...'9' => byte - '0',
        'a'...'f' => byte - 'a' + 10,
        'A'...'F' => byte - 'A' + 10,
        else => return null,
    };

    assert(result < 16);

    return result;
}

fn char_width(bytes: []const u8, offset: u32) ?usize {
    assert(offset < bytes.len);

    if (bytes[offset] < 0x80) return 1;

    const decoded = unicode.decode(bytes, offset) orelse return null;

    assert(decoded.width >= 2);

    return decoded.width;
}

test "number validation catches invalid digits exponents and non-decimal floats" {
    const invalid = [_][]const u8{
        "0b102",
        "0o78",
        "0x",
        "0b_",
        "0o_",
        "0x_",
        "1e",
        "1e+",
        "1e-",
        "1e_",
        "1e+_",
        "1.0e",
        "1.0e+_",
        "42.2e+f32",
        "0b1.0",
        "0x1.5",
        "0x1.",
        "0b1.",
        "0o7.",
        "0o7e1",
        "0b1e1",
        "0b1e",
        "0o7e",
    };

    for (invalid) |sample| {
        try std.testing.expectEqual(Fault.invalid_literal, check_number(sample));
    }

    const valid = [_][]const u8{
        "0",
        "1u7",
        "1_f32",
        "1_",
        "1.0_",
        "0x1_",
        "0x1e1",
        "0x1_u8",
        "0b1_0u8",
        "0o7_7",
        "1.5e-3f32",
        "1e+5",
        "1.0_e1",
        "1.0e_1",
        "0b1a",
        "0x1g",
    };

    for (valid) |sample| {
        try std.testing.expectEqual(Fault.none, check_number(sample));
    }

    try std.testing.expect(has_number_suffix("0u8"));
    try std.testing.expect(has_number_suffix("0_u8"));
    try std.testing.expect(!has_number_suffix("0"));
    try std.testing.expect(!has_number_suffix("0_"));
    try std.testing.expect(!has_number_suffix("0_0"));
    try std.testing.expect(!has_number_suffix("0x1"));
    try std.testing.expect(!has_number_suffix("1e2"));
}

test "string char and comment validation matches rustc unescape rules" {
    try std.testing.expectEqual(Fault.invalid_literal, check_token(.string_literal, "\"\\q\""));
    try std.testing.expectEqual(Fault.invalid_literal, check_token(.string_literal, "\"\\x80\""));
    try std.testing.expectEqual(Fault.invalid_literal, check_token(.char_literal, "'\\x'"));
    try std.testing.expectEqual(
        Fault.invalid_literal,
        check_token(.string_literal, "\"\\u{110000}\""),
    );
    try std.testing.expectEqual(
        Fault.invalid_literal,
        check_token(.string_literal, "\"\\u{D800}\""),
    );
    try std.testing.expectEqual(
        Fault.invalid_literal,
        check_token(.string_literal, "\"\\u{0000000}\""),
    );
    try std.testing.expectEqual(
        Fault.invalid_literal,
        check_token(.string_literal, "\"\\u{41\""),
    );
    try std.testing.expectEqual(
        Fault.invalid_literal,
        check_token(.byte_string_literal, "b\"\\u{41}\""),
    );
    try std.testing.expectEqual(
        Fault.invalid_literal,
        check_token(.byte_string_literal, "b\"\u{00e9}\""),
    );
    try std.testing.expectEqual(
        Fault.invalid_literal,
        check_token(.byte_string_literal, "br\"\u{00e9}\""),
    );
    try std.testing.expectEqual(
        Fault.invalid_literal,
        check_token(.c_string_literal, "c\"a\\0b\""),
    );
    try std.testing.expectEqual(
        Fault.invalid_literal,
        check_token(.c_string_literal, "c\"a\\x00b\""),
    );
    try std.testing.expectEqual(
        Fault.invalid_literal,
        check_token(.c_string_literal, "c\"a\\u{0}b\""),
    );
    try std.testing.expectEqual(
        Fault.invalid_literal,
        check_token(.c_string_literal, "c\"a\x00b\""),
    );
    try std.testing.expectEqual(
        Fault.invalid_literal,
        check_token(.c_string_literal, "cr\"a\x00b\""),
    );
    try std.testing.expectEqual(Fault.invalid_literal, check_token(.char_literal, "'\\n\\n'"));
    try std.testing.expectEqual(Fault.invalid_literal, check_token(.char_literal, "'\t'"));
    try std.testing.expectEqual(Fault.invalid_literal, check_token(.char_literal, "'\n'"));
    try std.testing.expectEqual(Fault.invalid_literal, check_token(.char_literal, "'\r'"));
    try std.testing.expectEqual(Fault.invalid_literal, check_token(.string_literal, "\"x\"_"));
    try std.testing.expectEqual(Fault.invalid_byte, check_token(.string_literal, "\"a\rb\""));
    try std.testing.expectEqual(Fault.invalid_byte, check_token(.string_literal, "r\"a\rb\""));
    try std.testing.expectEqual(Fault.invalid_byte, check_token(.doc_comment, "/// a\rb"));
    try std.testing.expectEqual(Fault.invalid_byte, check_token(.doc_comment, "/** a\rb */"));
    try std.testing.expectEqual(Fault.none, check_token(.doc_comment, "//// a\rb"));
    try std.testing.expectEqual(Fault.none, check_token(.doc_comment, "/*** a\rb */"));
    try std.testing.expectEqual(Fault.none, check_token(.comment, "// a\rb"));
    try std.testing.expectEqual(Fault.none, check_token(.comment, "/* a\rb */"));
    try std.testing.expectEqual(Fault.unterminated_literal, check_token(.string_literal, "\"abc"));
    try std.testing.expectEqual(
        Fault.unterminated_literal,
        check_token(.string_literal, "r#\"abc"),
    );
    try std.testing.expectEqual(
        Fault.unterminated_comment,
        check_token(.comment, "/* open"),
    );
    try std.testing.expectEqual(Fault.none, check_token(.string_literal, "\"\\x7f\\u{1_}\""));
    try std.testing.expectEqual(Fault.none, check_token(.byte_string_literal, "b\"\\xff\\0\""));
    try std.testing.expectEqual(Fault.none, check_token(.c_string_literal, "c\"\\xff\\u{41}\""));
    try std.testing.expectEqual(Fault.none, check_token(.string_literal, "\"\\\n  a\""));
    try std.testing.expectEqual(Fault.none, check_token(.string_literal, "\"a\r\nb\""));
    try std.testing.expectEqual(Fault.none, check_token(.string_literal, "\"x\"foo"));
    try std.testing.expect(has_string_suffix("\"C\"suffix"));
    try std.testing.expect(!has_string_suffix("\"C\""));
    try std.testing.expect(!has_string_suffix("r#\"C\"#"));
}

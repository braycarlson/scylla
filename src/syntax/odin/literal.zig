const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;
const Span = @import("../../stdx.zig").bounded.Span;
const Tag = @import("parse_error.zig").Tag;
const Token = @import("../token.zig");

pub const Fault = struct {
    span: Span,
    tag: Tag,
};

pub const TokenFaults = struct {
    index: u32,
    kind: Kind,
    source: []const u8,
    stage: Stage,
    token: Token,

    const Stage = enum { body, done, end, rune };

    pub fn init(source: []const u8, token: Token, kind: Kind) TokenFaults {
        assert(token.end() <= source.len);
        assert(token.length > 0);
        assert(kind.is_token());

        return .{
            .index = token.offset,
            .kind = kind,
            .source = source,
            .stage = if (is_plain(token.text(source))) .end else .body,
            .token = token,
        };
    }

    pub fn count_max(faults: *const TokenFaults) u32 {
        assert(faults.token.length > 0);

        return faults.token.length + fault_excess_max;
    }

    pub fn next(faults: *TokenFaults) ?Fault {
        assert(faults.index >= faults.token.offset);
        assert(faults.index <= faults.token.end());

        stage: switch (faults.stage) {
            .body => {
                const end = faults.token.end();

                for (faults.index..end) |_| {
                    if (faults.index >= end) break;
                    if (faults.step()) |fault| return fault;
                }

                faults.stage = .end;

                continue :stage .end;
            },
            .end => {
                faults.stage = .rune;

                if (faults.end_fault()) |fault| return fault;

                continue :stage .rune;
            },
            .rune => {
                faults.stage = .done;

                if (faults.kind != .character) return null;
                if (is_rune_single(faults.token.text(faults.source))) return null;

                return .{ .span = faults.token.span(), .tag = .rune_invalid };
            },
            .done => return null,
        }
    }

    fn step(faults: *TokenFaults) ?Fault {
        assert(faults.index < faults.token.end());
        assert(faults.stage == .body);

        const byte = faults.source[faults.index];

        if (byte == 0) return faults.fault_here(.null_character, 1);
        if (byte >= 0x80) return faults.step_wide();
        if (byte == '\\') return faults.step_escape();

        faults.index += 1;

        return null;
    }

    fn step_escape(faults: *TokenFaults) ?Fault {
        assert(faults.source[faults.index] == '\\');
        assert(faults.index < faults.token.end());

        const text = faults.token.text(faults.source);
        faults.index += 1;

        if (!is_escaped(faults.kind, text)) return null;

        const start = faults.index - faults.token.offset;
        const escape: Escape = .of(text, start);

        faults.index += escape.length;

        return switch (escape.outcome) {
            .complete => null,
            .invalid => faults.fault_at_index(.escape_character_invalid),
            .unknown => faults.fault_at_index(.escape_unknown),
            .unterminated => faults.fault_at_index(.escape_unterminated),
        };
    }

    fn step_wide(faults: *TokenFaults) ?Fault {
        assert(faults.source[faults.index] >= 0x80);
        assert(faults.index < faults.token.end());

        const character = decode(faults.source[faults.index..faults.token.end()]) orelse {
            return faults.fault_here(.encoding_invalid, 1);
        };

        if (character.scalar == byte_order_mark) {
            if (faults.index > 0) {
                return faults.fault_here(.byte_order_mark_invalid, character.length);
            }
        }

        faults.index += character.length;

        return null;
    }

    fn fault_at_index(faults: *const TokenFaults, tag: Tag) Fault {
        assert(faults.index <= faults.token.end());
        assert(tag != .none);

        const offset = if (faults.index == faults.token.end())
            line_end(faults.source, faults.index)
        else
            faults.index;

        return .{ .span = .{ .length = 0, .offset = offset }, .tag = tag };
    }

    fn fault_here(faults: *TokenFaults, tag: Tag, length: u32) Fault {
        assert(length > 0);
        assert(faults.index + length <= faults.token.end());

        const offset = faults.index;

        faults.index += length;

        return .{ .span = .{ .length = length, .offset = offset }, .tag = tag };
    }

    fn end_fault(faults: *const TokenFaults) ?Fault {
        assert(faults.stage != .body);
        assert(faults.token.length > 0);

        const text = faults.token.text(faults.source);
        const source_end: u32 = @intCast(faults.source.len);

        const tag: Tag = switch (faults.kind) {
            .character => if (is_string_closed(text)) return null else .rune_unterminated,
            .comment_block => if (is_comment_closed(text)) return null else .comment_unterminated,
            .float => {
                if (!is_hexadecimal_float(text)) return null;
                if (is_float_digit_count(text)) return null;

                return .{
                    .span = .{ .length = 0, .offset = faults.token.end() },
                    .tag = .float_digit_count,
                };
            },
            .not_in_keyword => {
                if (!std.mem.eql(u8, text, not_in_misspelling)) return null;
                return .{ .span = faults.token.span(), .tag = .not_in_misspelled };
            },
            .text => blk: {
                if (is_string_closed(text)) return null;
                if (is_triple_quoted(text)) break :blk .string_triple_unterminated;
                break :blk .string_unterminated;
            },
            else => return null,
        };

        const runs_on = switch (tag) {
            .comment_unterminated, .string_triple_unterminated => true,
            else => text[0] == '`',
        };

        const offset = if (runs_on) source_end else line_end(faults.source, faults.token.end());
        return .{ .span = .{ .length = 0, .offset = offset }, .tag = tag };
    }
};

const Character = struct {
    length: u32,
    scalar: u21,
};

const Escape = struct {
    length: u32,
    outcome: Outcome,
    value: u32,

    const Outcome = enum { complete, invalid, unknown, unterminated };

    fn of(text: []const u8, start: usize) Escape {
        assert(start > 0);
        assert(start <= text.len);

        if (start == text.len) return .{ .length = 0, .outcome = .unterminated, .value = 0 };

        const shape: EscapeShape = switch (text[start]) {
            '"', '\'', '\\', 'a', 'b', 'e', 'f', 'n', 'r', 't', 'v' => |letter| return .{
                .length = 1,
                .outcome = .complete,
                .value = escape_byte(letter),
            },
            '0'...'7' => .{ .base = 8, .digit_count = 3, .prefix_length = 0 },
            'U' => .{ .base = 16, .digit_count = 8, .prefix_length = 1 },
            'u' => .{ .base = 16, .digit_count = 4, .prefix_length = 1 },
            'x' => .{ .base = 16, .digit_count = 2, .prefix_length = 1 },
            else => return .{ .length = 0, .outcome = .unknown, .value = 0 },
        };

        var length = shape.prefix_length;
        var value: u32 = 0;

        for (0..shape.digit_count) |_| {
            if (start + length >= text.len) {
                return .{ .length = length, .outcome = .unterminated, .value = value };
            }

            const digit = digit_value(text[start + length]);

            if (digit >= shape.base) {
                return .{ .length = length, .outcome = .invalid, .value = value };
            }

            value = value * shape.base + digit;
            length += 1;
        }

        assert(length == shape.prefix_length + shape.digit_count);

        return .{ .length = length, .outcome = .complete, .value = value };
    }
};

const EscapeShape = struct {
    base: u8,
    digit_count: u32,
    prefix_length: u32,
};

const Lines = struct {
    indentation: []const u8,
    offset: u32,
    text: []const u8,
};

const byte_order_mark: u21 = 0xFEFF;
const exponent_max: u32 = 308;
const fault_excess_max: u32 = 3;
const not_in_misspelling: []const u8 = "notin";
const scalar_max: u32 = 0x10_FFFF;

pub fn character_fault(source: []const u8, token: Token) Fault {
    assert(token.end() <= source.len);
    assert(token.length > 0);

    const text = token.text(source);

    const tag: Tag = switch (text[0]) {
        0 => .null_character,
        '\\' => {
            const length: u32 = if (token.length > 1) 1 else 0;

            return .{
                .span = .{ .length = length, .offset = token.offset + 1 },
                .tag = .backslash_newline_expected,
            };
        },
        0x80...0xFF => blk: {
            const character = decode(text) orelse break :blk .encoding_invalid;
            if (character.scalar == byte_order_mark) break :blk .byte_order_mark_invalid;
            break :blk .character_invalid;
        },
        else => .character_invalid,
    };

    return .{ .span = token.span(), .tag = tag };
}

pub fn is_checked(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .character,
        .comment,
        .comment_block,
        .comment_tag,
        .float,
        .not_in_keyword,
        .text,
        => true,
        else => false,
    };
}

pub fn is_digitless(text: []const u8) bool {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    if (text.len != 2) return false;
    if (text[0] != '0') return false;
    return base_of(text) != null or text[1] == 'h';
}

pub fn is_imaginary(text: []const u8) bool {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    if (text.len >= 2) {
        if (text[0] == '0') {
            if (base_of(text) != null) return false;
        }
    }

    return switch (text[text.len - 1]) {
        'i', 'j', 'k' => true,
        else => false,
    };
}

pub fn string_value(text: []const u8, buffer: []u8) []const u8 {
    assert(text.len > 0);
    assert(buffer.len > 0);

    if (is_triple_quoted(text)) return text;
    if (!is_quoted_valid(text)) return text;

    const body = text[1 .. text.len - 1];
    if (text[0] == '`') return body;
    if (std.mem.findScalar(u8, body, '\\') == null) return body;
    if (body.len > buffer.len) return body;

    var count: usize = 0;
    var index: usize = 0;

    for (0..body.len) |_| {
        if (index == body.len) break;

        const end = character_end(body, index).?;

        if (body[index] == '\\') {
            count += escape_write(body, index + 1, buffer[count..]);
        } else {
            @memcpy(buffer[count..][0 .. end - index], body[index..end]);
            count += end - index;
        }

        index = end;
    }

    return buffer[0..count];
}

pub fn value_fault(source: []const u8, token: Token, kind: Kind) ?Fault {
    assert(token.end() <= source.len);
    assert(token.length > 0);

    const text = token.text(source);

    const tag: Tag = switch (kind) {
        .character => if (is_quoted_valid(text)) return null else .rune_invalid,
        .float => blk: {
            if (is_hexadecimal_float(text)) return null;
            if (is_imaginary(text)) return null;

            if (std.mem.findAny(u8, text, ".-") == null) {
                if (is_integer_valid(text)) return null;
                break :blk .integer_invalid;
            }

            if (is_fraction_valid(text)) return null;
            break :blk .float_invalid;
        },
        .number => blk: {
            if (is_imaginary(text)) return null;
            if (is_integer_valid(text)) return null;
            break :blk .integer_invalid;
        },
        .text => {
            if (is_triple_quoted(text)) {
                if (text.len >= 6) return triple_fault(text, token);
            }

            if (is_quoted_valid(text)) return null;
            return .{ .span = token.span(), .tag = .string_invalid };
        },
        else => return null,
    };

    return .{ .span = token.span(), .tag = tag };
}

fn base_of(text: []const u8) ?u8 {
    assert(text.len >= 2);
    assert(text[0] == '0');

    return switch (text[1]) {
        'b' => 2,
        'd' => 10,
        'o' => 8,
        'x' => 16,
        'z' => 12,
        else => null,
    };
}

fn character_end(body: []const u8, start: usize) ?usize {
    assert(start < body.len);
    assert(body.len <= std.math.maxInt(u32));

    if (body[start] >= 0x80) {
        const character = decode(body[start..]) orelse return start + 1;

        assert(start + character.length <= body.len);

        return start + character.length;
    }

    if (body[start] != '\\') return start + 1;
    if (start + 1 == body.len) return null;

    const escape: Escape = .of(body, start + 1);
    if (escape.outcome != .complete) return null;

    const value_max: u32 = switch (body[start + 1]) {
        'U', 'u' => scalar_max,
        else => std.math.maxInt(u8),
    };

    if (escape.value > value_max) return null;

    const end = start + 1 + escape.length;

    assert(end <= body.len);

    return end;
}

fn decode(text: []const u8) ?Character {
    assert(text.len > 0);
    assert(text[0] >= 0x80);

    const length = std.unicode.utf8ByteSequenceLength(text[0]) catch |err| switch (err) {
        error.Utf8InvalidStartByte => return null,
    };

    if (length > text.len) return null;

    const scalar = std.unicode.utf8Decode(text[0..length]) catch |err| switch (err) {
        error.Utf8CodepointTooLarge,
        error.Utf8EncodesSurrogateHalf,
        error.Utf8ExpectedContinuation,
        error.Utf8OverlongEncoding,
        => return null,
    };

    return .{ .length = length, .scalar = scalar };
}

fn digit_value(byte: u8) u8 {
    const value = switch (byte) {
        '0'...'9' => byte - '0',
        'A'...'F' => byte - 'A' + 10,
        'a'...'f' => byte - 'a' + 10,
        else => 16,
    };

    assert(value <= 16);

    return value;
}

fn escape_byte(letter: u8) u8 {
    assert(letter != 0);

    return switch (letter) {
        '"', '\'', '\\' => letter,
        'a' => 0x07,
        'b' => 0x08,
        'e' => 0x1B,
        'f' => 0x0C,
        'n' => '\n',
        'r' => '\r',
        't' => '\t',
        'v' => 0x0B,
        else => unreachable,
    };
}

fn escape_write(body: []const u8, start: usize, buffer: []u8) u32 {
    assert(start < body.len);
    assert(buffer.len > 0);

    const escape: Escape = .of(body, start);

    switch (body[start]) {
        'U', 'u' => return std.unicode.wtf8Encode(@intCast(escape.value), buffer) catch |err| {
            switch (err) {
                error.CodepointTooLarge => unreachable,
            }
        },
        else => {
            buffer[0] = @intCast(escape.value);

            return 1;
        },
    }
}

fn escapes_valid(body: []const u8) bool {
    assert(body.len <= std.math.maxInt(u32));

    var index: usize = 0;

    for (0..body.len) |_| {
        if (index >= body.len) break;

        index = character_end(body, index) orelse return false;
    }

    return true;
}

fn is_comment_closed(text: []const u8) bool {
    assert(text.len >= 2);
    assert(std.mem.startsWith(u8, text, "/*"));

    var depth: u32 = 0;
    var index: usize = 0;

    for (0..text.len) |_| {
        if (index + 1 >= text.len) break;

        const pair = text[index..][0..2];

        if (std.mem.eql(u8, pair, "/*")) {
            depth += 1;
            index += 2;
        } else if (std.mem.eql(u8, pair, "*/")) {
            depth -= 1;
            index += 2;
        } else {
            index += 1;
        }

        if (depth == 0) return true;
    }

    return false;
}

fn is_escaped(kind: Kind, text: []const u8) bool {
    assert(kind.is_token());
    assert(text.len > 0);

    return switch (kind) {
        .character => true,
        .text => text[0] == '"',
        else => false,
    };
}

fn is_exponent_valid(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    const digits = std.mem.cutPrefix(u8, text, "+") orelse text;
    var digit_count: u32 = 0;
    var value: u32 = 0;

    for (digits) |byte| {
        if (byte == '_') continue;
        if (!std.ascii.isDigit(byte)) break;

        digit_count += 1;
        value = @min(value * 10 + (byte - '0'), exponent_max + 1);
    }

    assert(digit_count <= digits.len);

    return digit_count > 0 and value <= exponent_max;
}

fn is_float_digit_count(text: []const u8) bool {
    assert(is_hexadecimal_float(text));

    const digits = text[2..];
    const digit_count = digits.len - std.mem.countScalar(u8, digits, '_');

    return switch (digit_count) {
        4, 8, 16 => true,
        else => false,
    };
}

fn is_fraction_valid(text: []const u8) bool {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    const mantissa_end = std.mem.findAny(u8, text, "Ee") orelse text.len;
    var digit_count: u32 = 0;
    var point_count: u32 = 0;

    for (text[0..mantissa_end]) |byte| {
        switch (byte) {
            '.' => point_count += 1,
            '0'...'9' => digit_count += 1,
            '_' => {},
            else => return false,
        }
    }

    if (digit_count == 0) return false;
    if (point_count > 1) return false;
    if (mantissa_end == text.len) return true;

    const exponent = text[mantissa_end + 1 ..];
    const digits = std.mem.cutPrefix(u8, exponent, "-") orelse
        std.mem.cutPrefix(u8, exponent, "+") orelse exponent;

    digit_count = 0;

    for (digits) |byte| {
        if (byte == '_') continue;
        if (!std.ascii.isDigit(byte)) return false;

        digit_count += 1;
    }

    return digit_count > 0;
}

fn is_hexadecimal_float(text: []const u8) bool {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    return std.mem.startsWith(u8, text, "0h");
}

fn is_integer_valid(text: []const u8) bool {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    const is_prefixed = text.len > 2 and text[0] == '0';
    const prefixed = if (is_prefixed) base_of(text) else null;
    const base = prefixed orelse 10;
    const digits = if (prefixed == null) text else text[2..];
    var digit_count: u32 = 0;

    for (digits, 0..) |byte, index| {
        if (byte == '_') continue;

        if (digit_value(byte) < base) {
            digit_count += 1;

            continue;
        }

        if (digit_count == 0) return false;
        if (base != 10) return false;
        if (std.ascii.toLower(byte) != 'e') return false;
        return is_exponent_valid(digits[index + 1 ..]);
    }

    return digit_count > 0;
}

fn is_plain(text: []const u8) bool {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    var is_special = false;

    for (text) |byte| {
        const is_odd = byte == 0 or byte == '\\' or byte >= 0x80;
        is_special = is_special or is_odd;
    }

    return !is_special;
}

fn is_quoted_valid(text: []const u8) bool {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    if (text.len < 2) return false;

    const quote = text[0];
    if (text[text.len - 1] != quote) return false;

    const body = text[1 .. text.len - 1];

    if (quote == '`') return std.mem.findScalar(u8, body, '`') == null;
    if (std.mem.findScalar(u8, body, '\n') != null) return false;

    var index: usize = 0;

    for (0..body.len) |step_count| {
        if (index == body.len) break;
        if (body[index] == quote) return false;

        if (quote == '\'') {
            if (step_count > 0) return false;
        }

        index = character_end(body, index) orelse return false;
    }

    return index == body.len;
}

fn is_rune_single(text: []const u8) bool {
    assert(text.len > 0);
    assert(text[0] == '\'');

    const is_closed = is_string_closed(text);
    const body = if (is_closed) text[1 .. text.len - 1] else text[1..];
    var count: u32 = 0;
    var index: usize = 0;

    for (0..body.len) |_| {
        if (index >= body.len) break;

        if (body[index] == '\\') {
            const escape: Escape = .of(body, index + 1);
            if (escape.outcome != .complete) return true;

            index += 1 + escape.length;
        } else if (body[index] >= 0x80) {
            index += if (decode(body[index..])) |character| character.length else 1;
        } else {
            index += 1;
        }

        count += 1;
    }

    return count == 1;
}

fn is_string_closed(text: []const u8) bool {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    const quote = text[0];
    const quote_count: u32 = if (is_triple_quoted(text)) 3 else 1;

    if (text.len < quote_count * 2) return false;

    const body = text[0 .. text.len - quote_count];

    for (text[body.len..]) |byte| {
        if (byte != quote) return false;
    }

    if (quote == '`') return true;

    const ahead = std.mem.trimEnd(u8, body, "\\");

    return (body.len - ahead.len) % 2 == 0;
}

fn is_triple_quoted(text: []const u8) bool {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    if (text[0] == '\'') return false;
    if (text.len < 3) return false;
    return text[1] == text[0] and text[2] == text[0];
}

fn line_end(source: []const u8, offset: u32) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(offset <= source.len);

    return @intCast(std.mem.findScalarPos(u8, source, offset, '\n') orelse source.len);
}

fn lines_fault(lines: *const Lines) ?Fault {
    assert(lines.text.len <= std.math.maxInt(u32));
    assert(lines.indentation.len <= std.math.maxInt(u32));

    var start: usize = 0;

    for (0..lines.text.len + 1) |_| {
        const end = std.mem.findScalarPos(u8, lines.text, start, '\n') orelse lines.text.len;
        const line = std.mem.cutSuffix(u8, lines.text[start..end], "\r") orelse
            lines.text[start..end];

        if (std.mem.findNone(u8, line, " \t")) |first| {
            const shared = std.mem.findDiff(u8, line, lines.indentation) orelse line.len;

            if (shared < lines.indentation.len) {
                const is_mixed = shared < first;
                const offset = lines.offset + @as(u32, @intCast(start + first));

                return .{
                    .span = .{ .length = 1, .offset = offset },
                    .tag = if (is_mixed) .string_indentation_mixed else .string_indentation_short,
                };
            }
        }

        if (end == lines.text.len) break;

        start = end + 1;
    }

    return null;
}

fn triple_fault(text: []const u8, token: Token) ?Fault {
    assert(is_triple_quoted(text));
    assert(token.length == text.len);

    for (text[text.len - 3 ..]) |byte| {
        if (byte != text[0]) return .{ .span = token.span(), .tag = .string_multiline_invalid };
    }

    const body = text[3 .. text.len - 3];

    if (std.mem.findScalar(u8, body, '\n')) |line_first_end| {
        const body_offset = token.offset + 3;

        if (std.mem.findNone(u8, body[0..line_first_end], " \t\r")) |index| {
            return .{
                .span = .{ .length = 1, .offset = body_offset + @as(u32, @intCast(index)) },
                .tag = .string_opening_content,
            };
        }

        const line_last = std.mem.findScalarLast(u8, body, '\n').? + 1;

        if (std.mem.findNone(u8, body[line_last..], " \t")) |index| {
            return .{
                .span = .{
                    .length = 1,
                    .offset = body_offset + @as(u32, @intCast(line_last + index)),
                },
                .tag = .string_closing_content,
            };
        }

        if (line_last > line_first_end + 1) {
            const fault = lines_fault(&.{
                .indentation = body[line_last..],
                .offset = body_offset + @as(u32, @intCast(line_first_end + 1)),
                .text = body[line_first_end + 1 .. line_last - 1],
            });

            if (fault != null) return fault;
        }
    }

    if (text[0] == '`') return null;
    if (escapes_valid(body)) return null;
    return .{ .span = token.span(), .tag = .string_escape_invalid };
}

test "a string's value decodes each escape and keeps the rest" {
    const Case = struct {
        text: []const u8,
        value: []const u8,
    };

    const cases = [_]Case{
        .{ .text = "\"\"", .value = "" },
        .{ .text = "\"plain\"", .value = "plain" },
        .{ .text = "`a\\n`", .value = "a\\n" },
        .{ .text = "\"a\\nb\\tc\"", .value = "a\nb\tc" },
        .{ .text = "\"\\x41\\102\\u0043\\U00000044\"", .value = "ABCD" },
        .{ .text = "\"\\u00e9\\U0001F600\"", .value = "\u{e9}\u{1F600}" },
        .{ .text = "\"\\\"\\\\\"", .value = "\"\\" },
        .{ .text = "\"\\a\\b\\e\\f\\r\\v\"", .value = "\x07\x08\x1b\x0c\r\x0b" },
        .{ .text = "\"\\q\"", .value = "\"\\q\"" },
    };

    for (&cases) |*case| {
        var buffer: [64]u8 = undefined;

        try std.testing.expectEqualStrings(case.value, string_value(case.text, &buffer));
    }
}

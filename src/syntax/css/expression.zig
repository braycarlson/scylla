const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;
const scan = @import("../../text.zig").scan;
const unicode = @import("../../text.zig").unicode;

pub const Number = struct {
    kind: Kind,
    reach: u32,
};

pub const Name = struct {
    offset: u32,
    text: []const u8,

    pub fn next(name: *Name) ?u21 {
        assert(name.offset <= name.text.len);

        if (name.offset == name.text.len) return null;

        const start = name.offset;

        if (name.text[start] != '\\') {
            const scalar = unicode.decode(name.text, start) orelse {
                name.offset += 1;

                return std.unicode.replacement_character;
            };

            name.offset += scalar.width;

            return scalar.value;
        }

        name.offset = escape_end(name.text, start);

        if (name.offset == start + 1) return std.unicode.replacement_character;
        if (std.ascii.isHex(name.text[start + 1])) return name.hex_value(start + 1);

        const scalar = unicode.decode(name.text, start + 1) orelse {
            return std.unicode.replacement_character;
        };

        return scalar.value;
    }

    fn hex_value(name: *const Name, start: u32) u21 {
        assert(start < name.offset);
        assert(name.offset <= name.text.len);

        var value: u32 = 0;

        for (name.text[start..name.offset]) |byte| {
            if (!std.ascii.isHex(byte)) break;

            value = value * 16 + (std.fmt.charToDigit(byte, 16) catch unreachable);
        }

        const surrogate = value >= 0xd800 and value <= 0xdfff;
        const invalid = value == 0 or surrogate or value > 0x10ffff;
        const scalar = if (invalid) std.unicode.replacement_character else value;

        assert(scalar > 0);
        assert(scalar <= 0x10ffff);

        return @intCast(scalar);
    }
};

const word_bytes_max: u32 = 64;
const hex_width_max: u32 = 8;
const hex_width_min: u32 = 3;
pub const nest_depth_max: u32 = 64;
pub const scan_step_max: u32 = 1 << 16;

pub const selector_literals = [_][]const u8{
    "has",
    "host",
    "host-context",
    "is",
    "not",
    "nth-child",
    "nth-last-child",
    "where",
};

pub const nth_literals = [_][]const u8{ "nth-child", "nth-last-child" };
pub const nth_type_literals = [_][]const u8{ "nth-last-of-type", "nth-of-type" };
pub const query_joins = [_][]const u8{ "and", "or" };
pub const query_prefixes = [_][]const u8{ "not", "only" };

comptime {
    assert(hex_width_min < hex_width_max);
    assert(nest_depth_max > 0);
    assert(scan_step_max > nest_depth_max);
}

pub fn word_in_folded(words: []const []const u8, word: []const u8) bool {
    assert(words.len > 0);
    assert(word.len <= std.math.maxInt(u32));

    for (words) |listed| {
        if (word_is(&.{ .text = word, .word = listed })) return true;
    }

    return false;
}

pub fn word_is(options: *const struct { text: []const u8, word: []const u8 }) bool {
    assert(options.word.len > 0);
    assert(options.text.len <= std.math.maxInt(u32));

    if (std.mem.findScalar(u8, options.text, '\\') == null) {
        return std.ascii.eqlIgnoreCase(options.text, options.word);
    }

    var name: Name = .{ .offset = 0, .text = options.text };

    for (options.word) |byte| {
        assert(byte < 0x80);

        const held = name.next() orelse return false;
        if (held >= 0x80) return false;
        if (std.ascii.toLower(@intCast(held)) != std.ascii.toLower(byte)) return false;
    }

    return name.next() == null;
}

pub fn names_keyframes(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    var bytes: [word_bytes_max]u8 = undefined;
    const name = name_decoded(text, &bytes) orelse return false;
    if (!std.ascii.endsWithIgnoreCase(name, "keyframes")) return false;

    for (name) |byte| {
        if (byte == '-') continue;
        if (!std.ascii.isAlphabetic(byte)) return false;
    }

    return true;
}

pub fn property_is(options: *const struct { text: []const u8, word: []const u8 }) bool {
    assert(options.text.len <= std.math.maxInt(u32));
    assert(options.word.len > 0);
    assert(options.word[0] != '-');

    var bytes: [word_bytes_max]u8 = undefined;
    const name = name_decoded(options.text, &bytes) orelse return false;
    if (!std.mem.startsWith(u8, name, "-")) return std.ascii.eqlIgnoreCase(name, options.word);

    const vendor_end = std.mem.findScalarPos(u8, name, 1, '-') orelse return false;
    if (vendor_end == 1) return false;
    return std.ascii.eqlIgnoreCase(name[vendor_end + 1 ..], options.word);
}

pub fn continuation_width(text: []const u8, offset: u32) u32 {
    assert(offset <= text.len);
    assert(text.len <= std.math.maxInt(u32));

    if (offset + 1 >= text.len) return 0;
    if (text[offset] != '\\') return 0;

    return switch (text[offset + 1]) {
        '\n', 0x0c => 2,
        '\r' => if (std.mem.startsWith(u8, text[offset + 2 ..], "\n")) 3 else 2,
        else => 0,
    };
}

pub fn name_decoded(text: []const u8, buffer: []u8) ?[]const u8 {
    assert(buffer.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    if (std.mem.findScalar(u8, text, '\\') == null) return text;

    var name: Name = .{ .offset = 0, .text = text };
    var length: u32 = 0;

    for (0..text.len + 1) |_| {
        const held = name.next() orelse return buffer[0..length];
        if (held >= 0x80) return null;
        if (length == buffer.len) return null;

        buffer[length] = @intCast(held);
        length += 1;
    }

    unreachable;
}

pub fn is_custom_name(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    var name: Name = .{ .offset = 0, .text = text };

    for (0..2) |_| {
        const held = name.next() orelse return false;
        if (held != '-') return false;
    }

    return true;
}

fn is_delimiter(byte: u8) bool {
    const result = switch (byte) {
        '\t', '\n', 0x0b, 0x0c, '\r', ' ', '!', '(', ')', ',', ';', '[', ']', '{', '}' => true,
        else => false,
    };

    if (result) assert(byte < 0x80);

    return result;
}

pub fn is_name_byte(byte: u8) bool {
    if (byte < '-') return false;

    const result = std.ascii.isAlphanumeric(byte) or byte == '_' or byte == '-' or byte >= 0x80;

    if (result) assert(!is_delimiter(byte));

    return result;
}

pub fn is_name_start(byte: u8) bool {
    if (byte < '-') return false;

    const result = std.ascii.isAlphabetic(byte) or byte == '_' or byte == '-' or byte >= 0x80;

    if (result) assert(is_name_byte(byte));

    return result;
}

fn is_unit_byte(byte: u8) bool {
    if (byte < '%') return false;

    const result = std.ascii.isAlphabetic(byte) or byte == '%';

    if (result) assert(!is_delimiter(byte));

    return result;
}

pub fn is_value_operator(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .minus, .plus, .slash, .star => true,
        else => false,
    };
}

pub fn is_combinator(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .greater, .pipe, .plus, .tilde => true,
        else => false,
    };
}

pub fn combinator_node(kind: Kind) Kind {
    assert(kind.is_token());

    const node: Kind = switch (kind) {
        .greater => .child_selector,
        .pipe => .namespace_selector,
        .plus => .adjacent_sibling_selector,
        else => .sibling_selector,
    };

    assert(node.is_node());

    return node;
}

pub fn opens_a_selector(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .ampersand,
        .bracket_open,
        .colon,
        .colon_colon,
        .dot,
        .hash,
        .identifier,
        .star,
        => true,
        else => false,
    };
}

pub fn is_tight_postfix(kind: Kind) bool {
    assert(kind.is_token());

    const result = kind == .dot;

    if (result) assert(opens_a_selector(kind));

    return result;
}

pub fn is_loose_postfix(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .bracket_open, .colon, .colon_colon, .hash => true,
        else => false,
    };
}

fn escape_end(source: []const u8, start: u32) u32 {
    assert(start < source.len);
    assert(source[start] == '\\');

    return scan.escape_end(source, start);
}

pub fn escape_starts(source: []const u8, offset: u32) bool {
    assert(offset <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (offset >= source.len) return false;
    if (source[offset] != '\\') return false;
    if (offset + 1 == source.len) return true;

    return switch (source[offset + 1]) {
        '\n', '\r', 0x0c => false,
        else => true,
    };
}

pub fn identifier_end(source: []const u8, start: u32) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    if (start >= source.len) return null;

    if (source[start] == '-') {
        const second = start + 1;
        if (second >= source.len) return null;

        const opens = source[second] == '-' or name_byte_end(source, second) != null;

        if (!opens) return null;
        if (std.ascii.isDigit(source[second])) return null;
    } else {
        const starts = escape_starts(source, start) or is_name_start(source[start]);

        if (!starts) return null;
        if (name_byte_end(source, start) == null) return null;
    }

    var offset = start;

    while (name_byte_end(source, offset)) |end| {
        assert(end > offset);

        offset = end;
    }

    assert(offset > start);
    assert(offset <= source.len);

    return offset;
}

fn name_byte_end(source: []const u8, offset: u32) ?u32 {
    assert(offset <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (offset == source.len) return null;
    if (escape_starts(source, offset)) return escape_end(source, offset);

    const byte = source[offset];
    if (!is_name_byte(byte)) return null;
    if (byte < 0x80) return offset + 1;

    const scalar = unicode.decode(source, offset) orelse return null;
    if (unicode.is_whitespace(scalar.value)) return null;
    if (unicode.is_line_terminator(scalar.value)) return null;

    const end = offset + scalar.width;

    assert(end > offset);
    assert(end <= source.len);

    return end;
}

pub fn plain_value_end(source: []const u8, start: u32) ?u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(start < std.math.maxInt(u32));

    var offset = start;

    for (0..source.len + 1) |_| {
        if (offset >= source.len) break;

        const byte = source[offset];
        const joiner = byte == '-' or byte == '_';

        if (joiner) {
            offset += 1;

            continue;
        }

        if (byte == '/') {
            if (slash_runs(source, offset)) {
                offset += 2;

                continue;
            }
        }

        break;
    }

    if (offset >= source.len) return null;
    if (!std.ascii.isAlphabetic(source[offset])) return null;

    offset += 1;

    const end = plain_value_tail(source, offset);

    assert(end >= offset);

    return end;
}

fn plain_value_tail(source: []const u8, start: u32) u32 {
    assert(start > 0);
    assert(start <= source.len);

    var offset = start;

    for (0..source.len + 1) |_| {
        if (offset >= source.len) break;

        const byte = source[offset];

        if (byte == '/') {
            if (!slash_runs(source, offset)) break;

            offset += 2;

            continue;
        }

        if (is_delimiter(byte)) break;
        if (scan.whitespace_width(source, offset) > 0) break;

        offset += 1;
    }

    assert(offset >= start);
    assert(offset <= source.len);

    return offset;
}

fn slash_runs(source: []const u8, offset: u32) bool {
    assert(offset < source.len);
    assert(source[offset] == '/');

    if (offset + 1 >= source.len) return false;

    const byte = source[offset + 1];
    return byte != '*' and !is_delimiter(byte);
}

pub fn number_end(source: []const u8, start: u32) ?Number {
    assert(source.len <= std.math.maxInt(u32));

    if (start >= source.len) return null;

    const byte = source[start];
    const signed = byte == '+' or byte == '-';
    var offset = start + @intFromBool(signed);
    var digits: u32 = 0;

    while (offset < source.len) : (offset += 1) {
        if (!std.ascii.isDigit(source[offset])) break;

        digits += 1;
    }

    const dotted = digit_follows_dot(source, offset);

    if (digits == 0) {
        if (!dotted) return null;
    }

    var float = dotted;

    if (dotted) {
        offset += 1;

        while (offset < source.len) : (offset += 1) {
            if (!std.ascii.isDigit(source[offset])) break;
        }
    }

    if (exponent_end(source, offset)) |reach| {
        float = true;
        offset = reach;
    }

    assert(offset > start);
    assert(offset <= source.len);

    return .{ .kind = if (float) .float else .number, .reach = offset };
}

fn digit_follows_dot(source: []const u8, offset: u32) bool {
    assert(offset <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (offset + 1 >= source.len) return false;
    if (source[offset] != '.') return false;
    return std.ascii.isDigit(source[offset + 1]);
}

fn exponent_end(source: []const u8, start: u32) ?u32 {
    assert(start <= source.len);

    if (start >= source.len) return null;

    if (source[start] != 'e') {
        if (source[start] != 'E') return null;
    }

    const signed = start + 1 < source.len and
        (source[start + 1] == '+' or source[start + 1] == '-');

    var offset = start + 1 + @intFromBool(signed);

    if (offset >= source.len) return null;
    if (!std.ascii.isDigit(source[offset])) return null;

    while (offset < source.len) : (offset += 1) {
        if (!std.ascii.isDigit(source[offset])) break;
    }

    assert(offset > start);
    assert(offset <= source.len);

    return offset;
}

pub fn unit_end(source: []const u8, start: u32) ?u32 {
    assert(start <= source.len);

    var offset = start;

    while (offset < source.len) : (offset += 1) {
        if (!is_unit_byte(source[offset])) break;
    }

    if (offset == start) return null;

    if (plain_value_end(source, start)) |reach| {
        if (reach > offset) return null;
    }

    assert(offset > start);

    return offset;
}

pub fn hex_end(source: []const u8, start: u32) ?u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(start < std.math.maxInt(u32));

    const stop: u32 = @intCast(@min(start +| hex_width_max, source.len));
    var offset = start;

    while (offset < stop) : (offset += 1) {
        if (!std.ascii.isHex(source[offset])) break;
    }

    if (offset < start + hex_width_min) return null;

    assert(offset - start >= hex_width_min);
    assert(offset - start <= hex_width_max);

    return offset;
}

test "a plain value stops at a delimiter and swallows a slash" {
    try std.testing.expectEqual(3, plain_value_end("red;", 0));
    try std.testing.expectEqual(5, plain_value_end("a.png)", 0));
    try std.testing.expectEqual(6, plain_value_end("px/1.5 x", 0));
    try std.testing.expectEqual(13, plain_value_end("//x.com/a.png)", 0));
    try std.testing.expectEqual(null, plain_value_end("/* note */", 0));
    try std.testing.expectEqual(null, plain_value_end("100%", 0));
    try std.testing.expectEqual(20, plain_value_end("startColorstr='#fff')", 0));
}

test "an identifier runs over its name bytes" {
    try std.testing.expectEqual(9, identifier_end("-webkit-x(", 0));
    try std.testing.expectEqual(5, identifier_end("--gap)", 0));
    try std.testing.expectEqual(null, identifier_end("1px", 0));
}

test "a number splits from its unit unless a plain value is longer" {
    try std.testing.expectEqual(Number{ .kind = .number, .reach = 2 }, number_end("10px", 0));
    try std.testing.expectEqual(4, unit_end("10px", 2));
    try std.testing.expectEqual(Number{ .kind = .float, .reach = 3 }, number_end("1.5em", 0));
    try std.testing.expectEqual(5, unit_end("1.5em", 3));
    try std.testing.expectEqual(Number{ .kind = .number, .reach = 3 }, number_end("-50%", 0));
    try std.testing.expectEqual(4, unit_end("-50%", 3));
    try std.testing.expectEqual(Number{ .kind = .number, .reach = 2 }, number_end("12px/1.5", 0));
    try std.testing.expectEqual(null, unit_end("12px/1.5", 2));
    try std.testing.expectEqual(Number{ .kind = .float, .reach = 2 }, number_end(".5;", 0));
    try std.testing.expectEqual(Number{ .kind = .float, .reach = 3 }, number_end("1e5;", 0));
    try std.testing.expectEqual(null, number_end("px", 0));
}

test "a colour takes three to eight hexadecimal digits" {
    try std.testing.expectEqual(3, hex_end("fff;", 0));
    try std.testing.expectEqual(8, hex_end("aabbccdd;", 0));
    try std.testing.expectEqual(8, hex_end("aabbccddee;", 0));
    try std.testing.expectEqual(null, hex_end("ff;", 0));
}

test "an escape takes its digits or its one byte" {
    try std.testing.expectEqual(4, escape_end("\\41 y", 0));
    try std.testing.expectEqual(2, escape_end("\\:e", 0));
    try std.testing.expectEqual(1, escape_end("\\", 0));
}

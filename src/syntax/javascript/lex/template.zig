const std = @import("std");
const assert = std.debug.assert;
const Lexer = @import("../lex.zig").Lexer;

pub const EscapeError = enum(u8) {
    code_point_out_of_bounds,
    decimal_escape,
    invalid_hex,
    invalid_unicode,
    octal_escape,
};

pub const EscapeFault = struct {
    offset: u32,
    reason: EscapeError,
};

const EscapeStep = union(enum) {
    err: EscapeError,
    ok: u32,
};

const HexScan = struct {
    from: u32,
    limit: u32,
};

pub fn chars_step(lexer: *Lexer) error{Truncated}!void {
    const source = lexer.source;
    const offset = lexer.offset;

    assert(lexer.top().mode == .template);
    assert(offset < source.len);

    if (source[offset] == '`') {
        try lexer.push(.template_end, offset + 1);
        lexer.close();

        return;
    }

    if (opens_a_substitution(source, offset)) {
        try lexer.push(.substitution_start, offset + 2);

        return lexer.open(.substitution);
    }

    const end = literal_end(source, offset);

    assert(end > offset);

    try lexer.push(.template_chars, end);
}

pub fn escape_error(text: []const u8, templated: bool) ?EscapeFault {
    var offset: u32 = 0;

    assert(text.len <= std.math.maxInt(u32));

    for (0..text.len + 1) |_| {
        const slash = std.mem.findScalarPos(u8, text, offset, '\\') orelse return null;
        const slash_offset: u32 = @intCast(slash);
        const after = slash_offset + 1;
        if (after >= text.len) return null;

        switch (escape_step(text, after, templated)) {
            .ok => |width| {
                assert(width > 0);

                offset = after + width;
            },
            .err => |reason| return .{ .offset = slash_offset, .reason = reason },
        }
    }

    return null;
}

pub fn escapes_valid(text: []const u8, templated: bool) bool {
    assert(text.len <= std.math.maxInt(u32));

    const fault = escape_error(text, templated);
    const valid = fault == null;

    if (!valid) assert(fault.?.offset < text.len);

    return valid;
}

fn escape_step(text: []const u8, from: u32, templated: bool) EscapeStep {
    assert(from < text.len);
    assert(text[from - 1] == '\\');

    return switch (text[from]) {
        'x' => {
            assert(from + 1 <= text.len);

            if (hex_count(text, .{ .from = from + 1, .limit = 2 }) == 2) return .{ .ok = 3 };
            return .{ .err = .invalid_hex };
        },
        'u' => unicode_step(text, from),
        '0' => {
            if (templated) {
                const next = if (from + 1 < text.len) text[from + 1] else 0;
                if (std.ascii.isDigit(next)) return .{ .err = .octal_escape };
            }

            return .{ .ok = 1 };
        },
        '1'...'7' => if (templated) .{ .err = .octal_escape } else .{ .ok = 1 },
        '8'...'9' => if (templated) .{ .err = .decimal_escape } else .{ .ok = 1 },
        else => .{ .ok = 1 },
    };
}

fn unicode_step(text: []const u8, from: u32) EscapeStep {
    assert(from < text.len);
    assert(text[from] == 'u');

    if (from + 1 >= text.len) return .{ .err = .invalid_unicode };

    if (text[from + 1] != '{') {
        assert(from + 1 < text.len);

        if (hex_count(text, .{ .from = from + 1, .limit = 4 }) == 4) return .{ .ok = 5 };
        return .{ .err = .invalid_unicode };
    }

    const digits = hex_count(text, .{ .from = from + 2, .limit = @intCast(text.len) });
    const close = from + 2 + digits;

    if (digits == 0) return .{ .err = .invalid_unicode };
    if (close >= text.len) return .{ .err = .invalid_unicode };
    if (text[close] != '}') return .{ .err = .invalid_unicode };

    var value: u32 = 0;

    for (text[from + 2 .. close]) |byte| {
        const digit: u32 = std.fmt.charToDigit(byte, 16) catch unreachable;

        value = (value << 4) | digit;

        if (value > 0x10ffff) return .{ .err = .code_point_out_of_bounds };
    }

    assert(close + 1 - from <= text.len);

    return .{ .ok = close + 1 - from };
}

fn hex_count(text: []const u8, scan: HexScan) u32 {
    assert(text.len <= std.math.maxInt(u32));
    assert(scan.from < std.math.maxInt(u32));

    var count: u32 = 0;

    assert(scan.limit > 0);

    while (count < scan.limit) : (count += 1) {
        if (scan.from + count >= text.len) break;
        if (!std.ascii.isHex(text[scan.from + count])) break;
    }

    assert(count <= scan.limit);

    return count;
}

fn opens_a_substitution(source: []const u8, offset: u32) bool {
    assert(offset < source.len);

    if (source[offset] != '$') return false;
    if (offset + 1 >= source.len) return false;
    return source[offset + 1] == '{';
}

fn literal_end(source: []const u8, from: u32) u32 {
    assert(source[from] != '`');

    const limit: u32 = @intCast(source.len);
    var offset = from;

    assert(from < limit);

    while (offset < limit) {
        const byte = source[offset];

        if (byte == '\\') {
            offset = @min(offset + 2, limit);

            continue;
        }

        if (byte == '`') break;
        if (opens_a_substitution(source, offset)) break;

        offset += 1;
    }

    assert(offset > from);
    assert(offset <= limit);

    return offset;
}

test "escape_error classifies invalid string and template escapes" {
    try std.testing.expectEqual(
        @as(?EscapeFault, null),
        escape_error("\\x41\\u0041\\u{10ffff}", true),
    );
    try std.testing.expectEqual(
        @as(?EscapeFault, null),
        escape_error("\\u{000000000000000000000061}", true),
    );
    try std.testing.expectEqual(
        EscapeFault{ .offset = 0, .reason = .invalid_hex },
        escape_error("\\x0", false).?,
    );
    try std.testing.expectEqual(
        EscapeFault{ .offset = 0, .reason = .invalid_unicode },
        escape_error("\\unicode", true).?,
    );
    try std.testing.expectEqual(
        EscapeFault{ .offset = 0, .reason = .invalid_unicode },
        escape_error("\\u{41", false).?,
    );
    try std.testing.expectEqual(
        EscapeFault{ .offset = 0, .reason = .code_point_out_of_bounds },
        escape_error("\\u{110000}", false).?,
    );
    try std.testing.expectEqual(
        EscapeFault{ .offset = 0, .reason = .octal_escape },
        escape_error("\\01", true).?,
    );
    try std.testing.expectEqual(
        EscapeFault{ .offset = 0, .reason = .decimal_escape },
        escape_error("\\8", true).?,
    );
    try std.testing.expectEqual(@as(?EscapeFault, null), escape_error("\\01\\8", false));
}

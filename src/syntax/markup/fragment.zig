const std = @import("std");
const assert = std.debug.assert;

pub const Reading = enum {
    code,
    markup,
    masked,
    undecided,
};

pub const Piece = struct {
    end: u32,
    joined: bool,
    start: u32,
};

pub fn reading(source: []const u8, piece: *const Piece) Reading {
    assert(piece.start <= piece.end);
    assert(piece.end <= source.len);

    var held: Reading = .undecided;

    for (source[piece.start..piece.end], piece.start..) |byte, position| {
        if (byte == '<') return angle_reading(source, piece, @intCast(position));
        if (byte != '&') continue;
        if (follows_operand(source[piece.start..position])) held = .masked;
    }

    return held;
}

fn angle_reading(source: []const u8, piece: *const Piece, position: u32) Reading {
    assert(position < piece.end);
    assert(source[position] == '<');

    const before = source[piece.start..position];
    const rest = source[position + 1 .. piece.end];

    if (rest.len == 0) {
        if (follows_operand(before)) return .code;
        return if (piece.joined) .markup else .code;
    }

    if (std.mem.startsWith(u8, rest, "!--")) return .markup;
    if (std.ascii.startsWithIgnoreCase(rest, "!doctype")) return .markup;

    if (rest[0] == '/') {
        if (rest.len == 1) return if (piece.joined) .markup else .code;
        return if (std.ascii.isAlphabetic(rest[1])) .markup else .code;
    }

    if (!std.ascii.isAlphabetic(rest[0])) return .code;
    if (opens_string(before)) return .code;
    if (!follows_operand(before)) return .markup;
    return if (holds_operator(rest, piece.joined)) .code else .markup;
}

fn follows_operand(before: []const u8) bool {
    if (before.len == 0) return false;

    return switch (before[before.len - 1]) {
        '0'...'9', 'A'...'Z', 'a'...'z', '_', '$', ')', ']' => true,
        else => false,
    };
}

fn holds_operator(rest: []const u8, joined: bool) bool {
    assert(rest.len > 0);

    var quote: ?u8 = null;

    for (rest) |byte| {
        if (quote) |held| {
            if (byte == held) quote = null;

            continue;
        }

        switch (byte) {
            '"', '\'' => quote = byte,
            '>' => return false,
            '&', '(', ')', '*', '+', ';', '?', '{', '|', '}' => return true,
            else => {},
        }
    }

    return !joined;
}

fn opens_string(before: []const u8) bool {
    if (before.len == 0) return false;

    const quoted = switch (before[before.len - 1]) {
        '"', '\'', '`' => true,
        else => false,
    };

    if (!quoted) return false;

    const lead = std.mem.trimEnd(u8, before[0 .. before.len - 1], " \t\r\n");

    if (lead.len == 0) return false;

    return switch (lead[lead.len - 1]) {
        '(', '+', ',', ':', '=', '?', '[' => true,
        else => false,
    };
}

test "the first angle bracket decides whether a fragment reads as markup or as code" {
    const Sample = struct {
        reading: Reading,
        source: []const u8,
    };

    const samples = [_]Sample{
        .{ .reading = .code, .source = "for (let i = 0; i < n; i++) {}" },
        .{ .reading = .code, .source = "for(i=0;i<n;i++){}" },
        .{ .reading = .code, .source = "if (a<b) { run(); }" },
        .{ .reading = .code, .source = "a<b && c>d" },
        .{ .reading = .code, .source = "if (a <= b) {}" },
        .{ .reading = .code, .source = "held.innerHTML = '<p>'; a < b" },
        .{ .reading = .code, .source = "1 << 2" },
        .{ .reading = .markup, .source = "<p>a < b</p>" },
        .{ .reading = .markup, .source = "Hello<b>x</b>" },
        .{ .reading = .markup, .source = "x</div>" },
        .{ .reading = .markup, .source = "<!-- a -->" },
        .{ .reading = .markup, .source = "say \"<b>x</b>\"" },
        .{ .reading = .masked, .source = "mask = a&b;" },
        .{ .reading = .undecided, .source = "Cats &foo; dogs" },
        .{ .reading = .undecided, .source = "" },
    };

    for (samples) |sample| {
        const held = reading(sample.source, &.{
            .end = @intCast(sample.source.len),
            .joined = false,
            .start = 0,
        });

        try std.testing.expectEqual(sample.reading, held);
    }
}

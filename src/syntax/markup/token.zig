const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;
const Span = @import("../../stdx.zig").bounded.Span;
const Tokens = @import("tokens.zig").Tokens;
const bits = @import("bits.zig");

pub const Token = struct {
    kind: Kind,
    length: u32,
    offset: u32,

    pub fn end(token: Token) u32 {
        assert(token.length <= std.math.maxInt(u32) - token.offset);

        return token.offset + token.length;
    }

    pub fn span(token: Token) Span {
        assert(token.length <= std.math.maxInt(u32) - token.offset);

        const held: Span = .{ .length = token.length, .offset = token.offset };

        assert(held.end() == token.end());

        return held;
    }

    pub fn text(token: Token, source: []const u8) []const u8 {
        assert(token.end() <= source.len);

        const stop = token.end();

        assert(stop <= source.len);
        assert(token.offset <= stop);

        return source[token.offset..stop];
    }

    pub fn unquote(token: Token, source: []const u8) ?Span {
        assert(token.kind.is_token());
        assert(source.len <= std.math.maxInt(u32));

        const spelled = token.text(source);
        if (spelled.len == 0) return null;

        const quote = spelled[0];

        if (quote != '"') {
            if (quote != '\'') return token.span();
        }

        if (spelled.len < 2) return null;

        const stop = bits.quoted_end(spelled, .{ .start = 0, .end = token.length }) orelse {
            return null;
        };
        if (stop != token.length) return null;

        assert(token.length >= 2);
        assert(spelled[spelled.len - 1] == quote);

        return .{ .length = token.length - 2, .offset = token.offset + 1 };
    }
};

pub fn source_length(source: []const u8) u32 {
    assert(source.len <= std.math.maxInt(u32));

    const held: u32 = @intCast(source.len);

    assert(held == source.len);

    return held;
}

test Token {
    const source = "{% include 'card.html' %}";
    const argument: Token = .{ .kind = .string, .length = 11, .offset = 11 };
    const inner = argument.unquote(source) orelse return error.TestUnexpectedResult;

    try std.testing.expectEqualStrings("'card.html'", argument.text(source));
    try std.testing.expectEqualStrings("card.html", inner.text(source));
    try std.testing.expectEqual(22, argument.end());
}

test "unquote keeps escaped literals and rejects unclosed quotes" {
    const cases = [_]struct { source: []const u8, wanted: ?[]const u8 }{
        .{ .source = "'it\\'s late'", .wanted = "it\\'s late" },
        .{ .source = "\"a \\\"b\\\" c\"", .wanted = "a \\\"b\\\" c" },
        .{ .source = "'path\\\\to\\\\file'", .wanted = "path\\\\to\\\\file" },
        .{ .source = "'a\\\\'", .wanted = "a\\\\" },
        .{ .source = "''", .wanted = "" },
        .{ .source = "\"\"", .wanted = "" },
        .{ .source = "name", .wanted = "name" },
        .{ .source = "'a\\'", .wanted = null },
        .{ .source = "'a\\\\\\'", .wanted = null },
        .{ .source = "'abc\"", .wanted = null },
        .{ .source = "'abc", .wanted = null },
        .{ .source = "'", .wanted = null },
        .{ .source = "'a'b'", .wanted = null },
    };

    for (cases) |case| {
        const length = source_length(case.source);
        const held: Token = .{ .kind = .string, .length = length, .offset = 0 };
        const inner = held.unquote(case.source);

        if (case.wanted) |expected| {
            const span = inner orelse return error.TestUnexpectedResult;

            try std.testing.expectEqualStrings(expected, span.text(case.source));
        } else {
            try std.testing.expectEqual(null, inner);
        }
    }
}

test "a push past the reservation overflows and keeps what was pushed" {
    var tokens: Tokens = try .init(std.testing.allocator, 1);
    defer tokens.deinit(std.testing.allocator);

    try tokens.push(.text, .between(.{ .start = 0, .stop = 2 }));

    const pushed = tokens.push(.text, .between(.{ .start = 2, .stop = 3 }));

    try std.testing.expectError(error.Overflow, pushed);
    try std.testing.expectEqual(1, tokens.count());
    try std.testing.expectEqual(2, tokens.end_previous);
    try std.testing.expectEqual(tokens.capacity(), tokens.count());
}

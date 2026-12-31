const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;
pub const precedence_lowest: u8 = 1;
const precedence_or: u8 = precedence_lowest;
const precedence_and: u8 = 2;
const precedence_comparison: u8 = 3;
const precedence_addition: u8 = 4;
const precedence_multiplication: u8 = 5;

comptime {
    assert(precedence_or < precedence_and);
    assert(precedence_and < precedence_comparison);
    assert(precedence_comparison < precedence_addition);
    assert(precedence_addition < precedence_multiplication);
}

pub fn precedence_of(kind: Kind) ?u8 {
    assert(kind.is_token());

    const precedence: u8 = switch (kind) {
        .bar_bar => precedence_or,
        .ampersand_ampersand => precedence_and,
        .bang_equal,
        .equal_equal,
        .greater,
        .greater_equal,
        .less,
        .less_equal,
        => precedence_comparison,
        .bar, .caret, .minus, .plus => precedence_addition,
        .ampersand,
        .ampersand_caret,
        .greater_greater,
        .less_less,
        .percent,
        .slash,
        .star,
        => precedence_multiplication,
        else => return null,
    };

    assert(precedence >= precedence_lowest);
    assert(precedence <= precedence_multiplication);

    return precedence;
}

pub fn assigns(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .ampersand_caret_equal,
        .ampersand_equal,
        .bar_equal,
        .caret_equal,
        .colon_equal,
        .equal,
        .greater_greater_equal,
        .less_less_equal,
        .minus_equal,
        .percent_equal,
        .plus_equal,
        .slash_equal,
        .star_equal,
        => true,
        else => false,
    };

    if (result) assert(precedence_of(kind) == null);

    return result;
}

pub fn is_literal(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .number, .rune_literal, .string_literal => true,
        else => false,
    };

    if (result) assert(!assigns(kind));

    return result;
}

pub fn is_type_element(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .array_type,
        .chan_type,
        .func_type,
        .interface_type,
        .map_type,
        .struct_type,
        => true,
        else => false,
    };
}

pub fn starts_type(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .arrow,
        .bracket_open,
        .chan_keyword,
        .func_keyword,
        .identifier,
        .interface_keyword,
        .map_keyword,
        .paren_open,
        .star,
        .struct_keyword,
        => true,
        else => false,
    };

    if (result) assert(!is_literal(kind));

    return result;
}

test "an operator binds as strongly as in the language specification" {
    const Case = struct {
        kinds: []const Kind,
        precedence: ?u8,
    };

    const cases = [_]Case{
        .{ .kinds = &.{.bar_bar}, .precedence = 1 },
        .{ .kinds = &.{.ampersand_ampersand}, .precedence = 2 },
        .{ .kinds = &.{ .equal_equal, .bang_equal, .less, .greater_equal }, .precedence = 3 },
        .{ .kinds = &.{ .plus, .minus, .bar, .caret }, .precedence = 4 },
        .{ .kinds = &.{ .star, .slash, .percent, .ampersand_caret }, .precedence = 5 },
        .{ .kinds = &.{ .arrow, .bang, .colon, .equal, .tilde }, .precedence = null },
    };

    for (cases) |case| {
        for (case.kinds) |kind| {
            try std.testing.expectEqual(case.precedence, precedence_of(kind));
        }
    }
}

const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;

pub fn assignment_of(kind: Kind) ?Kind {
    if (!kind.is_token()) return null;

    const node: Kind = switch (kind) {
        .colon_equal, .equal => .assignment_statement,
        .ampersand_ampersand_equal,
        .ampersand_equal,
        .ampersand_tilde_equal,
        .bar_bar_equal,
        .bar_equal,
        .greater_greater_equal,
        .less_less_equal,
        .minus_equal,
        .percent_equal,
        .percent_percent_equal,
        .plus_equal,
        .slash_equal,
        .star_equal,
        .tilde_equal,
        => .update_statement,
        else => return null,
    };

    assert(kind.is_token());

    assert(node.category() == .assignment);

    return node;
}

pub fn is_identifier(kind: Kind) bool {
    assert(kind.is_token());

    return kind == .identifier or is_universal(kind);
}

pub fn is_name(kind: Kind) bool {
    assert(kind.is_token());

    const result = is_identifier(kind);

    if (kind == .context_keyword) assert(!result);
    if (kind == .typeid_keyword) assert(!result);

    return result;
}

pub fn literal_node(kind: Kind) ?Kind {
    assert(kind.is_token());

    const node: Kind = switch (kind) {
        .character => .character_node,
        .false_keyword, .true_keyword => .boolean,
        .float => .float_node,
        .nil_keyword => .nil,
        .number => .number_node,
        .text => .string,
        else => return null,
    };

    assert(node.category() == .value);

    return node;
}

fn is_universal(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .false_keyword, .nil_keyword, .true_keyword => true,
        else => false,
    };
}

test "assignments and literals map tokens to nodes" {
    try std.testing.expectEqual(Kind.assignment_statement, assignment_of(.colon_equal).?);
    try std.testing.expectEqual(Kind.update_statement, assignment_of(.plus_equal).?);
    try std.testing.expectEqual(null, assignment_of(.equal_equal));
    try std.testing.expectEqual(Kind.boolean, literal_node(.true_keyword).?);
    try std.testing.expectEqual(null, literal_node(.identifier));
}

test "a universal name is an identifier, and context and typeid are keywords" {
    for ([_]Kind{ .false_keyword, .identifier, .nil_keyword, .true_keyword }) |kind| {
        try std.testing.expect(is_identifier(kind));
        try std.testing.expect(is_name(kind));
    }

    for ([_]Kind{ .context_keyword, .typeid_keyword }) |kind| {
        try std.testing.expect(!is_identifier(kind));
        try std.testing.expect(!is_name(kind));
    }

    try std.testing.expect(!is_name(.number));
    try std.testing.expect(!is_name(.map_keyword));
}

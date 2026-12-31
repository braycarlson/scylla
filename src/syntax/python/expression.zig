const std = @import("std");
const assert = std.debug.assert;
const Checkpoint = @import("../tree.zig").Checkpoint;
const Kind = @import("kind.zig").Kind;
const frame_depth_max = @import("../tree.zig").frame_depth_max;

pub const Options = struct {
    assert_expression: bool = false,
    bracketed: bool = false,
    expression_statement: bool = false,
    keywords: bool = false,
    lone: bool = true,
    named: bool = false,
    no_in: bool,
    target_op: TargetOp = .none,
    tuple: bool,
    unpacks: bool = false,
    yields: bool = false,
};

pub const TargetOp = enum {
    del_or_for,
    none,
    return_ann,
    with_as,
};

pub const Variant = enum {
    bare,
    binary,
    brace,
    bracket,
    call,
    class_arguments,
    conditional,
    formatted,
    joined,
    keyword,
    lambda,
    legacy,
    mapping,
    paren,
    pattern_group,
    sequence,
    subscript,
    top,
    unary,
    yield,
};

pub const Frame = struct {
    assert_expression: bool,
    bracket: ?Checkpoint,
    checkpoint: ?Checkpoint,
    clause: ?Checkpoint,
    closer: Kind,
    closer_depth: u32,
    colon_position: u32,
    comma_position: u32,
    comprehension: bool,
    content: ?Checkpoint,
    dictionary: bool,
    element: ?Checkpoint,
    element_kw: bool,
    element_values: u32,
    elements: u32,
    for_diag: u32,
    for_element_offset: u32,
    for_in_position: u32,
    for_position: u32,
    for_rule: u32,
    group_index: u32,
    in_formatted: bool,
    keyed: bool,
    keyword_position_first: u32,
    keywords: bool,
    kind: Kind,
    loose: bool,
    named: bool,
    narrowed_star: bool,
    no_in: bool,
    operator_position: u32,
    plain: bool,
    positional_diag: u32,
    positional_position: u32,
    positional_rule: u32,
    positional_seen: bool,
    power: u8,
    signature: Signature,
    slice: bool,
    stage: u8,
    star_position: u32,
    star_position_first: u32,
    starred: bool,
    target_op: TargetOp,
    token: Kind,
    tuple: bool,
    unpacked: bool,
    unpacks: bool,
    values: u32,
    variant: Variant,
    walrus: bool,
    yields: bool,

    pub const empty: Frame = .{
        .assert_expression = false,
        .bracket = null,
        .checkpoint = null,
        .clause = null,
        .closer = .error_token,
        .closer_depth = 0,
        .colon_position = std.math.maxInt(u32),
        .comma_position = std.math.maxInt(u32),
        .comprehension = false,
        .content = null,
        .dictionary = false,
        .element = null,
        .element_kw = false,
        .element_values = 0,
        .elements = 0,
        .for_diag = std.math.maxInt(u32),
        .for_element_offset = std.math.maxInt(u32),
        .for_in_position = std.math.maxInt(u32),
        .for_position = std.math.maxInt(u32),
        .for_rule = 0,
        .group_index = 0,
        .in_formatted = false,
        .keyed = false,
        .keyword_position_first = std.math.maxInt(u32),
        .keywords = false,
        .kind = .error_node,
        .loose = false,
        .named = false,
        .narrowed_star = false,
        .no_in = false,
        .operator_position = std.math.maxInt(u32),
        .plain = false,
        .positional_diag = std.math.maxInt(u32),
        .positional_position = std.math.maxInt(u32),
        .positional_rule = 0,
        .positional_seen = false,
        .power = power_barrier,
        .signature = .empty,
        .slice = false,
        .stage = 0,
        .star_position = std.math.maxInt(u32),
        .star_position_first = std.math.maxInt(u32),
        .starred = false,
        .target_op = .none,
        .token = .error_token,
        .tuple = false,
        .unpacked = false,
        .unpacks = false,
        .values = 0,
        .variant = .top,
        .walrus = false,
        .yields = false,
    };

    pub fn is_group(frame: *const Frame) bool {
        assert(frame.kind.is_node());
        assert(frame.closer.is_token());

        return switch (frame.variant) {
            .bare,
            .brace,
            .bracket,
            .call,
            .class_arguments,
            .formatted,
            .joined,
            .lambda,
            .legacy,
            .mapping,
            .paren,
            .pattern_group,
            .sequence,
            .subscript,
            .top,
            .yield,
            => true,
            .binary, .conditional, .keyword, .unary => false,
        };
    }

    pub fn is_pattern(frame: *const Frame) bool {
        assert(frame.kind.is_node());
        assert(frame.closer.is_token());

        return switch (frame.variant) {
            .class_arguments, .mapping, .pattern_group, .sequence => true,
            else => false,
        };
    }

    pub fn is_bracketed(frame: *const Frame) bool {
        assert(frame.kind.is_node());
        assert(frame.closer.is_token());

        return switch (frame.variant) {
            .bare, .brace, .bracket, .call, .paren, .subscript => true,
            else => false,
        };
    }
};

pub const Signature = struct {
    bare: bool,
    bare_position: u32,
    closed: bool,
    defaulted: bool,
    keyword: bool,
    named: bool,
    position_first: u32,
    slashed: bool,

    pub const Parameter = struct {
        defaulted: bool,
        named: bool,
    };

    pub const Reason = enum {
        after_var_keyword,
        bare_star_followed_by_var_keyword,
        default_on_star,
        duplicate_slash,
        duplicate_star,
        missing_name,
        non_default_after_default,
        ok,
        slash_after_star,
        slash_first,
    };

    pub const empty: Signature = .{
        .bare = false,
        .bare_position = std.math.maxInt(u32),
        .closed = false,
        .defaulted = false,
        .keyword = false,
        .named = false,
        .position_first = std.math.maxInt(u32),
        .slashed = false,
    };

    pub fn admits(signature: *Signature, lead: Kind, parameter: Parameter) bool {
        assert(lead.is_token());
        if (signature.bare) assert(signature.keyword);

        return signature.check(lead, parameter) == .ok;
    }

    pub fn check(signature: *Signature, lead: Kind, parameter: Parameter) Reason {
        assert(lead.is_token());
        if (signature.bare) assert(signature.keyword);

        if (signature.closed) return .after_var_keyword;

        switch (lead) {
            .slash => {
                const already_slashed = signature.slashed;
                const after_star = signature.keyword;
                const has_named = signature.named;

                signature.bare = false;
                signature.slashed = true;

                if (already_slashed) return .duplicate_slash;
                if (after_star) return .slash_after_star;
                if (!has_named) return .slash_first;
                if (parameter.named) return .missing_name;
                if (parameter.defaulted) return .missing_name;
                return .ok;
            },
            .star => {
                const had_keyword = signature.keyword;

                signature.bare = !parameter.named;
                signature.keyword = true;

                if (had_keyword) return .duplicate_star;
                if (parameter.defaulted) return .default_on_star;
                return .ok;
            },
            .star_star => {
                const had_bare = signature.bare;

                signature.bare = false;
                signature.closed = true;

                if (had_bare) return .bare_star_followed_by_var_keyword;
                if (!parameter.named) return .missing_name;
                if (parameter.defaulted) return .default_on_star;
                return .ok;
            },
            else => {
                const ordered = signature.keyword or parameter.defaulted or !signature.defaulted;

                if (!signature.keyword) {
                    if (parameter.defaulted) signature.defaulted = true;
                }

                signature.bare = false;
                signature.named = true;

                if (!parameter.named) return .missing_name;
                if (!ordered) return .non_default_after_default;
                return .ok;
            },
        }
    }
};

const Infix = struct {
    node: Kind,
    left: u8,
    right: u8,
};

pub const options_as_target: Options = .{
    .no_in = false,
    .target_op = .with_as,
    .tuple = false,
    .unpacks = true,
};

pub const options_as_target_bracketed: Options = .{
    .bracketed = true,
    .no_in = false,
    .target_op = .with_as,
    .tuple = false,
    .unpacks = true,
};

pub const options_assert: Options = .{ .assert_expression = true, .no_in = false, .tuple = false };

pub const options_del_target: Options = .{
    .no_in = false,
    .target_op = .del_or_for,
    .tuple = false,
    .unpacks = true,
};

pub const options_expression_statement: Options = .{
    .expression_statement = true,
    .no_in = false,
    .tuple = true,
    .yields = true,
};

pub const options_named: Options = .{ .named = true, .no_in = false, .tuple = false };

pub const options_named_bracketed: Options = .{
    .bracketed = true,
    .named = true,
    .no_in = false,
    .tuple = false,
};

pub const options_return: Options = .{ .no_in = false, .target_op = .return_ann, .tuple = false };
pub const options_single: Options = .{ .no_in = false, .tuple = false };

pub const options_single_bracketed: Options = .{
    .bracketed = true,
    .no_in = false,
    .tuple = false,
};

pub const options_starred: Options = .{ .no_in = false, .tuple = false, .unpacks = true };

pub const options_starred_bracketed: Options = .{
    .bracketed = true,
    .no_in = false,
    .tuple = false,
    .unpacks = true,
};

pub const options_starred_tuple: Options = .{ .no_in = false, .tuple = true, .unpacks = true };

pub const options_subject: Options = .{
    .lone = false,
    .named = true,
    .no_in = false,
    .tuple = true,
};

pub const options_target: Options = .{ .no_in = true, .target_op = .del_or_for, .tuple = true };
pub const options_tuple: Options = .{ .no_in = false, .tuple = true };
pub const options_valued: Options = .{ .no_in = false, .tuple = true, .yields = true };
pub const depth_max: u32 = frame_depth_max;
pub const value_count_max: u32 = depth_max * 2;
pub const power_barrier: u8 = 0;
pub const power_starred: u8 = 1;
pub const power_walrus_left: u8 = 4;
pub const power_walrus_right: u8 = 3;
pub const power_conditional_left: u8 = 6;
pub const power_conditional_right: u8 = 5;
const power_or_left: u8 = 8;
const power_or_right: u8 = 9;
const power_and_left: u8 = 10;
const power_and_right: u8 = 11;
pub const power_not: u8 = 12;
pub const power_compare_left: u8 = 14;
pub const power_compare_right: u8 = 15;
pub const power_bar_left: u8 = 16;
pub const power_bar_right: u8 = 17;
const power_caret_left: u8 = 18;
const power_caret_right: u8 = 19;
const power_ampersand_left: u8 = 20;
const power_ampersand_right: u8 = 21;
const power_shift_left: u8 = 22;
const power_shift_right: u8 = 23;
const power_additive_left: u8 = 24;
const power_additive_right: u8 = 25;
const power_multiplicative_left: u8 = 26;
const power_multiplicative_right: u8 = 27;
pub const power_sign: u8 = 28;
const power_power_left: u8 = 32;
const power_power_right: u8 = 29;
pub const power_await: u8 = 34;

const ampersand: Infix = .{
    .node = .bin_op,
    .left = power_ampersand_left,
    .right = power_ampersand_right,
};

const additive: Infix = .{
    .node = .bin_op,
    .left = power_additive_left,
    .right = power_additive_right,
};

const bar: Infix = .{ .node = .bin_op, .left = power_bar_left, .right = power_bar_right };
const boolean_and: Infix = .{ .node = .bool_op, .left = power_and_left, .right = power_and_right };
const boolean_or: Infix = .{ .node = .bool_op, .left = power_or_left, .right = power_or_right };
const caret: Infix = .{ .node = .bin_op, .left = power_caret_left, .right = power_caret_right };

const compare: Infix = .{
    .node = .compare,
    .left = power_compare_left,
    .right = power_compare_right,
};

const multiplicative: Infix = .{
    .node = .bin_op,
    .left = power_multiplicative_left,
    .right = power_multiplicative_right,
};

const power: Infix = .{ .node = .bin_op, .left = power_power_left, .right = power_power_right };
const shift: Infix = .{ .node = .bin_op, .left = power_shift_left, .right = power_shift_right };

const walrus: Infix = .{
    .node = .named_expr,
    .left = power_walrus_left,
    .right = power_walrus_right,
};

comptime {
    assert(power_barrier < power_starred);
    assert(power_walrus_right < power_walrus_left);
    assert(power_conditional_right < power_conditional_left);
    assert(power_power_right < power_power_left);
    assert(power_await > power_power_left);
}

pub fn closer_of(opener: Kind) Kind {
    assert(opener.is_token());

    const closer: Kind = switch (opener) {
        .brace_open => .brace_close,
        .bracket_open => .bracket_close,
        else => .paren_close,
    };

    assert(closer.is_token());

    return closer;
}

pub fn infix_of(kind: Kind) ?Infix {
    assert(kind.is_token());

    const infix: Infix = switch (kind) {
        .ampersand => ampersand,
        .and_keyword => boolean_and,
        .at, .percent, .slash, .slash_slash, .star => multiplicative,
        .bar => bar,
        .caret => caret,
        .colon_equal => walrus,
        .equal_equal,
        .greater,
        .greater_equal,
        .in_keyword,
        .is_keyword,
        .less,
        .less_equal,
        .not_equal,
        => compare,
        .greater_greater, .less_less => shift,
        .minus, .plus => additive,
        .or_keyword => boolean_or,
        .star_star => power,
        else => return null,
    };

    assert(infix.node.is_node());
    assert(infix.left != infix.right);

    return infix;
}

pub fn is_literal(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .ellipsis,
        .false_keyword,
        .none_keyword,
        .number_binary,
        .number_complex,
        .number_float,
        .number_hexadecimal,
        .number_integer,
        .number_octal,
        .string_bytes,
        .string_plain,
        .true_keyword,
        => true,
        else => false,
    };
}

pub fn is_string(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .string_bytes, .string_plain => true,
        else => false,
    };
}

pub fn is_contributor(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .f_string_middle, .string_bytes, .string_plain => true,
        else => false,
    };
}

pub fn is_piece(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .f_string_end, .f_string_middle, .f_string_start => true,
        else => is_string(kind),
    };
}

pub fn group_kind(frame: *const Frame, seen: u32) Kind {
    assert(frame.is_group());

    return switch (frame.variant) {
        .brace => brace_kind(frame, seen),
        .bracket => if (frame.comprehension) .list_comp else .list,
        .call => .call,
        .paren => paren_kind(frame, seen),
        .subscript => .subscript,
        else => .error_node,
    };
}

fn brace_kind(frame: *const Frame, seen: u32) Kind {
    assert(frame.variant == .brace);

    if (frame.comprehension) {
        if (frame.dictionary) return .dict_comp;
        return .set_comp;
    }

    if (frame.dictionary) return .dict;

    const empty = seen == 0 and frame.elements == 0;
    if (empty) return .dict;
    return .set;
}

fn paren_kind(frame: *const Frame, seen: u32) Kind {
    assert(frame.variant == .paren);

    if (frame.comprehension) return .generator_exp;

    const single = seen == 1 and frame.elements == 0;
    if (single) return .parenthesized;
    return .tuple;
}

pub fn is_pattern_literal(kind: Kind) bool {
    assert(kind.is_token());

    return kind != .ellipsis and is_literal(kind);
}

pub fn is_number(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .number_binary,
        .number_complex,
        .number_float,
        .number_hexadecimal,
        .number_integer,
        .number_octal,
        => true,
        else => false,
    };

    if (result) assert(kind.is_token());

    return result;
}

test "an infix operator binds by its class and builds its node" {
    try std.testing.expectEqual(Kind.bin_op, infix_of(.plus).?.node);
    try std.testing.expectEqual(power_additive_left, infix_of(.minus).?.left);
    try std.testing.expectEqual(Kind.compare, infix_of(.is_keyword).?.node);
    try std.testing.expectEqual(Kind.bool_op, infix_of(.or_keyword).?.node);
    try std.testing.expectEqual(Kind.named_expr, infix_of(.colon_equal).?.node);
    try std.testing.expectEqual(power_power_right, infix_of(.star_star).?.right);
    try std.testing.expectEqual(null, infix_of(.comma));
}

test "a literal, a string and a piece are told apart" {
    try std.testing.expect(is_literal(.ellipsis));
    try std.testing.expect(!is_literal(.string_format));
    try std.testing.expect(is_string(.string_bytes));
    try std.testing.expect(is_contributor(.f_string_middle));
    try std.testing.expect(is_piece(.f_string_start));
    try std.testing.expect(is_piece(.string_plain));
    try std.testing.expect(!is_piece(.identifier));
    try std.testing.expectEqual(Kind.brace_close, closer_of(.brace_open));
    try std.testing.expectEqual(Kind.paren_close, closer_of(.paren_open));
}

test "a parameter signature refuses a default on the positional-only slash" {
    const plain: Signature.Parameter = .{ .defaulted = false, .named = true };
    const slash_defaulted: Signature.Parameter = .{ .defaulted = true, .named = false };
    const slash_plain: Signature.Parameter = .{ .defaulted = false, .named = false };
    const with_default: Signature.Parameter = .{ .defaulted = true, .named = true };
    var defaulted_slash: Signature = .empty;

    try std.testing.expect(defaulted_slash.admits(.identifier, plain));
    try std.testing.expect(!defaulted_slash.admits(.slash, slash_defaulted));

    var defaulted_before: Signature = .empty;

    try std.testing.expect(defaulted_before.admits(.identifier, with_default));
    try std.testing.expect(defaulted_before.admits(.slash, slash_plain));
}

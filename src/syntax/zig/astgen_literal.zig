const std = @import("std");
const assert = std.debug.assert;
const CompileErrorKind = @import("astgen_error.zig").CompileErrorKind;
const Kind = @import("kind.zig").Kind;
const NumberBase = @import("astgen_error.zig").NumberBase;

pub const Literal = struct {
    failure: ?LiteralFailure,
    has_null: bool,
    length: u32,
};

pub const LiteralFailure = struct {
    index: u32,
    kind: CompileErrorKind,
};

pub const PrimitiveKind = enum {
    bit_width_exceeded,
    leading_zero,
    other,
    primitive,
    signed_zero,
};

pub const StaticRef = enum(u8) {
    none,
    bool_false,
    bool_true,
    bool_type,
    comptime_int_type,
    empty_tuple,
    negative_one,
    null_value,
    one,
    one_u1,
    one_u8,
    one_usize,
    primitive_type,
    type_type,
    u1_type,
    u8_type,
    uncoerced_primitive_type,
    undef,
    undef_bool,
    undef_u1,
    undef_usize,
    unreachable_value,
    usize_type,
    void_type,
    void_value,
    zero,
    zero_u1,
    zero_u8,
    zero_usize,
};

pub const StaticCoercion = struct {
    target: StaticRef,
    value: StaticRef,
};

const primitive_references = std.StaticStringMap(StaticRef).initComptime(.{
    .{ "bool", .bool_type },
    .{ "comptime_int", .comptime_int_type },
    .{ "false", .bool_false },
    .{ "i128", .primitive_type },
    .{ "i16", .primitive_type },
    .{ "i32", .primitive_type },
    .{ "i64", .primitive_type },
    .{ "i8", .primitive_type },
    .{ "null", .null_value },
    .{ "true", .bool_true },
    .{ "type", .type_type },
    .{ "u0", .uncoerced_primitive_type },
    .{ "u1", .u1_type },
    .{ "u128", .primitive_type },
    .{ "u16", .primitive_type },
    .{ "u256", .uncoerced_primitive_type },
    .{ "u29", .primitive_type },
    .{ "u32", .primitive_type },
    .{ "u64", .primitive_type },
    .{ "u8", .u8_type },
    .{ "u80", .uncoerced_primitive_type },
    .{ "undefined", .undef },
    .{ "usize", .usize_type },
    .{ "void", .void_type },
});

pub fn char_literal_parse(text: []const u8) std.zig.string_literal.ParsedCharLiteral {
    assert(text.len > 0);
    assert(text[0] == '\'');

    if (text.len < 3) return std.zig.string_literal.parseCharLiteral(text);
    if (text[text.len - 1] != '\'') return std.zig.string_literal.parseCharLiteral(text);
    if (text[1] == '\\') return std.zig.string_literal.parseCharLiteral(text);
    if (text[1] == 0) return std.zig.string_literal.parseCharLiteral(text);

    const inner = text[1 .. text.len - 1];

    const length = std.unicode.utf8ByteSequenceLength(inner[0]) catch {
        return .{ .failure = .{ .invalid_unicode_codepoint = 1 } };
    };

    if (inner.len < length) {
        return .{ .failure = .{ .invalid_unicode_codepoint = 1 } };
    }

    return std.zig.string_literal.parseCharLiteral(text);
}

pub fn is_null_test_string(text: []const u8) bool {
    assert(text.len > 0);

    if (text[0] != '"') return false;
    return literal_scan(text).has_null;
}

pub fn literal_scan(bytes: []const u8) Literal {
    assert(bytes.len >= 1);
    assert(bytes[0] == '"');

    var index: usize = 1;
    var length: u32 = 0;
    var has_null = false;

    while (index < bytes.len) {
        const byte = bytes[index];

        if (byte == '"') break;

        assert(byte != '\n');

        if (byte != '\\') {
            has_null = has_null or byte == 0;
            length += 1;
            index += 1;
            continue;
        }

        const escape_index = index + 1;
        const codepoint = switch (std.zig.string_literal.parseEscapeSequence(bytes, &index)) {
            .success => |held| held,
            .failure => |failure| return literal_failure(literal_kind(failure), failure.offset()),
        };

        has_null = has_null or codepoint == 0;

        if (bytes[escape_index] != 'u') {
            length += 1;
            continue;
        }

        var buffer: [4]u8 = undefined;
        const count = std.unicode.utf8Encode(codepoint, &buffer) catch {
            return literal_failure(.literal_unicode_codepoint_invalid, escape_index + 1);
        };

        length += count;
    }

    return .{ .failure = null, .has_null = has_null, .length = length };
}

fn literal_failure(kind: CompileErrorKind, index: u64) Literal {
    assert(index <= std.math.maxInt(u32));

    const failure: LiteralFailure = .{ .index = @intCast(index), .kind = kind };

    return .{ .failure = failure, .has_null = false, .length = 0 };
}

pub fn literal_kind(failure: std.zig.string_literal.Error) CompileErrorKind {
    assert(failure != .invalid_character);

    const kind: CompileErrorKind = switch (failure) {
        .invalid_escape_character => .literal_escape_invalid,
        .expected_hex_digit => .literal_hex_digit_expected,
        .empty_unicode_escape_sequence => .literal_unicode_escape_empty,
        .expected_hex_digit_or_rbrace => .literal_hex_digit_or_brace_expected,
        .invalid_unicode_codepoint => .literal_unicode_codepoint_invalid,
        .expected_lbrace => .literal_left_brace_expected,
        .expected_rbrace => .literal_right_brace_expected,
        .expected_single_quote => .literal_single_quote_expected,
        .invalid_character => unreachable,
        .empty_char_literal => .literal_character_empty,
    };

    assert(kind.message().len > 0);

    return kind;
}

pub fn number_kind(failure: std.zig.number_literal.Error) ?CompileErrorKind {
    return switch (failure) {
        .leading_zero => .number_leading_zero,
        .digit_after_base => .number_digit_after_base,
        .upper_case_base => .number_base_uppercase,
        .invalid_float_base => .number_base_float,
        .repeated_underscore => .number_separator_repeated,
        .invalid_underscore_after_special => .number_digit_before_separator,
        .invalid_digit => .number_digit_invalid,
        .invalid_digit_exponent => .number_exponent_digit_invalid,
        .duplicate_exponent => .number_exponent_duplicate,
        .exponent_after_underscore => .number_digit_before_exponent,
        .special_after_underscore => .number_digit_before_special,
        .trailing_special => .number_digit_after_special,
        .trailing_underscore => .number_separator_trailing,
        .invalid_exponent_sign => .number_exponent_sign,
        .period_after_exponent => .number_exponent_period,
        .duplicate_period, .invalid_character => null,
    };
}

pub fn number_offset(failure: std.zig.number_literal.Error) u64 {
    return switch (failure) {
        .leading_zero, .digit_after_base, .duplicate_period => 0,
        .invalid_digit => |held| held.i,
        inline else => |held| held,
    };
}

pub fn number_base_of(base: std.zig.number_literal.Base) NumberBase {
    return switch (base) {
        .binary => .binary,
        .decimal => .decimal,
        .hex => .hex,
        .octal => .octal,
    };
}

pub fn primitive_kind(text: []const u8) PrimitiveKind {
    assert(text.len > 0);

    if (std.zig.primitives.names.has(text)) return .primitive;
    if (text.len < 2) return .other;

    switch (text[0]) {
        'i', 'u' => {},
        else => return .other,
    }

    if (std.mem.eql(u8, text, "i0")) return .signed_zero;

    var width: u16 = 0;

    for (text[1..]) |byte| {
        if (!std.ascii.isDigit(byte)) return .other;

        if (width != 0) {
            width = std.math.mul(u16, width, 10) catch |err| switch (err) {
                error.Overflow => return .bit_width_exceeded,
            };
        }

        width = std.math.add(u16, width, byte - '0') catch |err| switch (err) {
            error.Overflow => return .bit_width_exceeded,
        };
    }

    if (text[1] == '0') {
        if (text.len >= 3) return .leading_zero;
    }

    return .primitive;
}

pub fn is_primitive(text: []const u8) bool {
    assert(text.len > 0);

    if (text[0] == '@') return false;

    return std.zig.primitives.isPrimitive(text);
}

pub fn primitive_static_reference(text: []const u8) StaticRef {
    assert(text.len > 0);
    assert(text[0] != '@');

    if (primitive_references.get(text)) |reference| return reference;
    if (std.zig.primitives.names.has(text)) return .primitive_type;

    return .none;
}

pub fn static_reference_coerced(coercion: StaticCoercion) StaticRef {
    const target = coercion.target;
    const value = coercion.value;

    if (value == .none) return .none;

    return switch (target) {
        .type_type => switch (value) {
            .bool_type,
            .comptime_int_type,
            .primitive_type,
            .type_type,
            .u1_type,
            .u8_type,
            .usize_type,
            .void_type,
            => value,
            else => .none,
        },
        .comptime_int_type => switch (value) {
            .zero, .zero_u1, .zero_u8, .zero_usize => .zero,
            .one, .one_u1, .one_u8, .one_usize => .one,
            .negative_one => .negative_one,
            else => .none,
        },
        .usize_type => switch (value) {
            .undef, .undef_u1, .undef_usize => .undef_usize,
            .zero, .zero_u1, .zero_u8, .zero_usize => .zero_usize,
            .one, .one_u1, .one_u8, .one_usize => .one_usize,
            else => .none,
        },
        .u1_type => switch (value) {
            .undef, .undef_u1 => .undef_u1,
            .zero, .zero_u1, .zero_usize => .zero_u1,
            .one, .one_u1, .one_usize => .one_u1,
            else => .none,
        },
        .u8_type => switch (value) {
            .zero, .zero_u8, .zero_usize => .zero_u8,
            .one, .one_u8, .one_usize => .one_u8,
            else => .none,
        },
        .bool_type => switch (value) {
            .undef, .undef_bool => .undef_bool,
            .bool_true, .bool_false => value,
            else => .none,
        },
        .void_type => if (value == .void_value) .void_value else .none,
        else => .none,
    };
}

pub fn is_assignment(kind: Kind) bool {
    return switch (kind) {
        .assign,
        .assign_add,
        .assign_add_sat,
        .assign_add_wrap,
        .assign_bit_and,
        .assign_bit_or,
        .assign_bit_xor,
        .assign_div,
        .assign_mod,
        .assign_mul,
        .assign_mul_sat,
        .assign_mul_wrap,
        .assign_shl,
        .assign_shl_sat,
        .assign_shr,
        .assign_sub,
        .assign_sub_sat,
        .assign_sub_wrap,
        => true,
        else => false,
    };
}

pub fn is_assignment_saturating(kind: Kind) bool {
    return switch (kind) {
        .assign_add_sat, .assign_mul_sat, .assign_shl_sat, .assign_sub_sat => true,
        else => false,
    };
}

pub fn is_operation(kind: Kind) bool {
    return switch (kind) {
        .add,
        .add_sat,
        .add_wrap,
        .address_of,
        .anyframe_type,
        .array_access,
        .array_cat,
        .bang_equal_node,
        .bit_and,
        .bit_not,
        .bit_or,
        .bit_xor,
        .bool_and,
        .bool_not,
        .bool_or,
        .deref,
        .div,
        .equal_equal_node,
        .error_union,
        .field_access,
        .greater_or_equal,
        .greater_than,
        .less_or_equal,
        .less_than,
        .merge_error_sets,
        .mod,
        .mul,
        .mul_sat,
        .mul_wrap,
        .negation,
        .negation_wrap,
        .optional_type,
        .@"resume",
        .shl,
        .shl_sat,
        .shr,
        .slice,
        .sub,
        .sub_sat,
        .sub_wrap,
        .@"try",
        .unwrap_optional,
        => true,
        else => false,
    };
}

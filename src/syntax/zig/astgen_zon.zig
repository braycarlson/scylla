const std = @import("std");
const assert = std.debug.assert;
const CompileErrorKind = @import("astgen_error.zig").CompileErrorKind;
const Kind = @import("kind.zig").Kind;

pub const Disallowed = struct {
    kind: CompileErrorKind,
    token_first: bool,
};

pub fn disallowed(kind: Kind) ?Disallowed {
    assert(kind.is_node());

    if (is_operator(kind)) return .{ .kind = .zon_operator, .token_first = true };
    if (is_type(kind)) return .{ .kind = .zon_type, .token_first = false };

    if (is_control_flow(kind)) {
        return .{ .kind = .zon_control_flow, .token_first = false };
    }

    return switch (kind) {
        .address_of, .deref => .{ .kind = .zon_pointer, .token_first = true },
        .array_access => .{ .kind = .zon_array_access, .token_first = false },
        .@"asm" => .{ .kind = .zon_asm, .token_first = false },
        .builtin_call => .{ .kind = .zon_builtin_call, .token_first = false },
        .@"comptime" => .{ .kind = .zon_comptime, .token_first = false },
        .error_value => .{ .kind = .zon_error, .token_first = false },
        .field_access => .{ .kind = .zon_field_access, .token_first = false },
        .slice => .{ .kind = .zon_slice, .token_first = false },
        .unwrap_optional => .{ .kind = .zon_optional, .token_first = true },
        else => null,
    };
}

pub fn is_keyword_value(text: []const u8) bool {
    assert(text.len > 0);

    if (std.mem.eql(u8, text, "true")) return true;
    if (std.mem.eql(u8, text, "false")) return true;
    if (std.mem.eql(u8, text, "null")) return true;
    if (std.mem.eql(u8, text, "inf")) return true;
    return std.mem.eql(u8, text, "nan");
}

fn is_operator(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .add,
        .add_sat,
        .add_wrap,
        .array_cat,
        .bang_equal_node,
        .bit_and,
        .bit_not,
        .bit_or,
        .bit_xor,
        .bool_and,
        .bool_not,
        .bool_or,
        .div,
        .equal_equal_node,
        .greater_or_equal,
        .greater_than,
        .less_or_equal,
        .less_than,
        .mod,
        .mul,
        .mul_sat,
        .mul_wrap,
        .negation_wrap,
        .shl,
        .shl_sat,
        .shr,
        .sub,
        .sub_sat,
        .sub_wrap,
        => true,
        else => false,
    };
}

fn is_type(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .anyframe_literal,
        .anyframe_type,
        .array_type,
        .container_decl,
        .error_set_decl,
        .error_union,
        .fn_proto,
        .merge_error_sets,
        .optional_type,
        .ptr_type,
        .tagged_union,
        => true,
        else => false,
    };
}

fn is_control_flow(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .@"break",
        .call,
        .@"catch",
        .@"continue",
        .@"for",
        .@"if",
        .@"nosuspend",
        .@"orelse",
        .@"resume",
        .@"return",
        .@"suspend",
        .@"switch",
        .@"try",
        .unreachable_literal,
        .@"while",
        => true,
        else => false,
    };
}

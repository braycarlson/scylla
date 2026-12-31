const std = @import("std");
const assert = std.debug.assert;
const BuiltinFn = std.zig.BuiltinFn;
const CastBuiltin = @import("astgen_error.zig").CastBuiltin;

pub const Argument = enum {
    comptime_none,
    comptime_typed,
    float,
    none,
    object,
    reachable_none,
    reachable_typed,
    typed,
};

pub const cast_address_space: u8 = 1 << 0;
pub const cast_alignment: u8 = 1 << 1;
pub const cast_constant: u8 = 1 << 2;
pub const cast_pointer: u8 = 1 << 3;
pub const cast_volatile: u8 = 1 << 4;

pub const builtin_parameter_bounds = parameter_bounds: {
    var bounds: std.enums.EnumArray(BuiltinFn.Tag, u32) = .initFill(std.math.maxInt(u32));

    for (BuiltinFn.list.values()) |information| {
        if (information.param_count) |count| bounds.set(information.tag, count);
    }

    break :parameter_bounds bounds;
};

pub fn cast_bit(tag: BuiltinFn.Tag) u8 {
    return switch (tag) {
        .addrspace_cast => cast_address_space,
        .align_cast => cast_alignment,
        .const_cast => cast_constant,
        .ptr_cast => cast_pointer,
        .volatile_cast => cast_volatile,
        else => 0,
    };
}

pub fn cast_builtin(tag: BuiltinFn.Tag) ?CastBuiltin {
    return switch (tag) {
        .addrspace_cast => .addrspace_cast,
        .align_cast => .align_cast,
        .bit_cast => .bit_cast,
        .enum_from_int => .enum_from_int,
        .error_cast => .error_cast,
        .field_parent_ptr => .field_parent_pointer,
        .float_cast => .float_cast,
        .float_from_int => .float_from_int,
        .from_backing_int => .from_backing_int,
        .int_cast => .int_cast,
        .int_from_float => .int_from_float,
        .ptr_cast => .pointer_cast,
        .ptr_from_int => .pointer_from_int,
        .splat => .splat,
        .truncate => .truncate,
        else => null,
    };
}

pub fn cast_flags_builtin(flags: u8) CastBuiltin {
    assert(flags & (cast_pointer | cast_alignment | cast_address_space) != 0);

    if (flags & cast_pointer != 0) return .pointer_cast;
    if (flags & cast_alignment != 0) return .align_cast;
    return .addrspace_cast;
}

pub fn builtin_argument(tag: BuiltinFn.Tag, index: u32) Argument {
    assert(index < builtin_parameter_bounds.get(tag));

    return switch (tag) {
        .as => if (index == 0) .comptime_typed else .reachable_typed,
        .bit_cast, .TypeOf => .reachable_none,
        .field => if (index == 0) .object else .comptime_typed,
        .union_init => if (index == 2) .reachable_typed else .comptime_typed,
        .@"export", .prefetch, .c_va_arg => if (index == 0) .none else .comptime_typed,
        .shl_exact, .shr_exact, .memset => if (index == 0) .none else .typed,
        .wasm_memory_grow, .mul_add => if (index == 0) .comptime_typed else .typed,
        .reduce => if (index == 0) .typed else .none,
        .field_parent_ptr, .call, .select => if (index == 0) .comptime_typed else .none,
        .cmpxchg_strong,
        .cmpxchg_weak,
        .atomic_load,
        .atomic_rmw,
        .atomic_store,
        => switch (index) {
            0 => .comptime_typed,
            1 => .none,
            else => .typed,
        },
        .shuffle => switch (index) {
            0 => .comptime_typed,
            3 => .comptime_none,
            else => .none,
        },
        else => builtin_argument_uniform(tag),
    };
}

fn builtin_argument_uniform(tag: BuiltinFn.Tag) Argument {
    return switch (tag) {
        .sqrt,
        .sin,
        .cos,
        .tan,
        .exp,
        .exp2,
        .log,
        .log2,
        .log10,
        .floor,
        .ceil,
        .trunc,
        .round,
        => .float,
        .set_float_mode,
        .set_eval_branch_quota,
        .embed_file,
        .error_name,
        .set_runtime_safety,
        .panic,
        .from_backing_int,
        .splat,
        => .typed,
        .branch_hint,
        .compile_error,
        .FieldType,
        .has_decl,
        .has_field,
        .offset_of,
        .bit_offset_of,
        .@"extern",
        .type_info,
        .size_of,
        .bit_size_of,
        .align_of,
        .Int,
        .Tuple,
        .Pointer,
        .Fn,
        .Struct,
        .Union,
        .Enum,
        .SpirvType,
        .Vector,
        .wasm_memory_size,
        .work_item_id,
        .work_group_size,
        .work_group_id,
        => .comptime_typed,
        else => .none,
    };
}

pub fn builtin_prepares(tag: BuiltinFn.Tag, index: u32) bool {
    assert(index < builtin_parameter_bounds.get(tag));

    return switch (tag) {
        .atomic_load,
        .atomic_rmw,
        .atomic_store,
        .branch_hint,
        .call,
        .from_backing_int,
        .Int,
        .prefetch,
        .reduce,
        .set_float_mode,
        .SpirvType,
        .splat,
        => index == 0,
        .cmpxchg_strong,
        .cmpxchg_weak,
        .@"export",
        .@"extern",
        .memset,
        .shl_exact,
        .shr_exact,
        => index == 1,
        .Enum, .Pointer, .Struct, .Union => index == 0 or index == 3,
        .Fn => index < 2,
        .union_init => index == 2,
        else => false,
    };
}

pub fn builtin_traces(tag: BuiltinFn.Tag) bool {
    const traced = tag == .error_cast or tag == .panic;

    assert(!traced or builtin_parameter_bounds.get(tag) == 1);

    return traced;
}

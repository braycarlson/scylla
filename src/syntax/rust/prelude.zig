const std = @import("std");
const assert = std.debug.assert;

pub const Origin = enum {
    core,
    language,
    std,
};

pub const Prelude = enum {
    core,
    none,
    std,

    pub fn holds(prelude: Prelude, origin: Origin) bool {
        const result = switch (origin) {
            .core => prelude != .none,
            .language => true,
            .std => prelude == .std,
        };

        if (prelude == .std) assert(result);
        if (origin == .language) assert(result);

        return result;
    }
};

const lifetimes = std.StaticStringMap(Origin).initComptime(.{
    .{ "'_", .language },
    .{ "'static", .language },
});

const macros = std.StaticStringMap(Origin).initComptime(.{
    .{ "assert", .language },
    .{ "assert_eq", .core },
    .{ "assert_ne", .core },
    .{ "cfg", .language },
    .{ "cfg_select", .language },
    .{ "column", .language },
    .{ "compile_error", .language },
    .{ "concat", .language },
    .{ "concat_bytes", .language },
    .{ "const_format_args", .language },
    .{ "dbg", .std },
    .{ "debug_assert", .core },
    .{ "debug_assert_eq", .core },
    .{ "debug_assert_ne", .core },
    .{ "deref", .core },
    .{ "env", .language },
    .{ "eprint", .std },
    .{ "eprintln", .std },
    .{ "file", .language },
    .{ "format", .std },
    .{ "format_args", .language },
    .{ "include", .language },
    .{ "include_bytes", .language },
    .{ "include_str", .language },
    .{ "is_aarch64_feature_detected", .std },
    .{ "is_arm_feature_detected", .std },
    .{ "is_loongarch_feature_detected", .std },
    .{ "is_mips64_feature_detected", .std },
    .{ "is_mips_feature_detected", .std },
    .{ "is_powerpc64_feature_detected", .std },
    .{ "is_powerpc_feature_detected", .std },
    .{ "is_riscv_feature_detected", .std },
    .{ "is_s390x_feature_detected", .std },
    .{ "is_x86_feature_detected", .std },
    .{ "line", .language },
    .{ "log_syntax", .language },
    .{ "matches", .core },
    .{ "module_path", .language },
    .{ "option_env", .language },
    .{ "panic", .language },
    .{ "pattern_type", .language },
    .{ "print", .std },
    .{ "println", .std },
    .{ "stringify", .language },
    .{ "thread_local", .std },
    .{ "todo", .core },
    .{ "trace_macros", .language },
    .{ "try", .core },
    .{ "type_ascribe", .core },
    .{ "unimplemented", .core },
    .{ "unreachable", .language },
    .{ "vec", .std },
    .{ "write", .core },
    .{ "writeln", .core },
});

const types = std.StaticStringMap(Origin).initComptime(.{
    .{ "AsMut", .core },
    .{ "AsRef", .core },
    .{ "AsyncFn", .core },
    .{ "AsyncFnMut", .core },
    .{ "AsyncFnOnce", .core },
    .{ "Box", .std },
    .{ "Clone", .core },
    .{ "Copy", .core },
    .{ "Default", .core },
    .{ "DoubleEndedIterator", .core },
    .{ "Drop", .core },
    .{ "Eq", .core },
    .{ "Err", .core },
    .{ "ExactSizeIterator", .core },
    .{ "Extend", .core },
    .{ "Fn", .core },
    .{ "FnMut", .core },
    .{ "FnOnce", .core },
    .{ "From", .core },
    .{ "FromIterator", .core },
    .{ "Future", .core },
    .{ "Into", .core },
    .{ "IntoFuture", .core },
    .{ "IntoIterator", .core },
    .{ "Iterator", .core },
    .{ "None", .core },
    .{ "Ok", .core },
    .{ "Option", .core },
    .{ "Ord", .core },
    .{ "PartialEq", .core },
    .{ "PartialOrd", .core },
    .{ "Result", .core },
    .{ "Self", .language },
    .{ "Send", .core },
    .{ "Sized", .core },
    .{ "Some", .core },
    .{ "String", .std },
    .{ "Sync", .core },
    .{ "ToOwned", .std },
    .{ "ToString", .std },
    .{ "TryFrom", .core },
    .{ "TryInto", .core },
    .{ "Unpin", .core },
    .{ "Vec", .std },
    .{ "bool", .language },
    .{ "char", .language },
    .{ "f128", .language },
    .{ "f16", .language },
    .{ "f32", .language },
    .{ "f64", .language },
    .{ "i128", .language },
    .{ "i16", .language },
    .{ "i32", .language },
    .{ "i64", .language },
    .{ "i8", .language },
    .{ "isize", .language },
    .{ "str", .language },
    .{ "u128", .language },
    .{ "u16", .language },
    .{ "u32", .language },
    .{ "u64", .language },
    .{ "u8", .language },
    .{ "usize", .language },
});

const values = std.StaticStringMap(Origin).initComptime(.{
    .{ "Err", .core },
    .{ "None", .core },
    .{ "Ok", .core },
    .{ "Self", .language },
    .{ "Some", .core },
    .{ "align_of", .core },
    .{ "align_of_val", .core },
    .{ "drop", .core },
    .{ "size_of", .core },
    .{ "size_of_val", .core },
});

pub fn lifetime_origin(name: []const u8) ?Origin {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return lifetimes.get(name);
}

pub fn macro_origin(name: []const u8) ?Origin {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return macros.get(name);
}

pub fn type_origin(name: []const u8) ?Origin {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return types.get(name);
}

pub fn value_origin(name: []const u8) ?Origin {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return values.get(name);
}

test "each prelude holds the names rustc finds in it" {
    const cases = [_]struct { name: []const u8, origin: ?Origin, prelude: Prelude, seen: bool }{
        .{ .name = "Option", .origin = type_origin("Option"), .prelude = .core, .seen = true },
        .{ .name = "Option", .origin = type_origin("Option"), .prelude = .none, .seen = false },
        .{ .name = "Vec", .origin = type_origin("Vec"), .prelude = .core, .seen = false },
        .{ .name = "Vec", .origin = type_origin("Vec"), .prelude = .std, .seen = true },
        .{ .name = "u8", .origin = type_origin("u8"), .prelude = .none, .seen = true },
        .{ .name = "None", .origin = value_origin("None"), .prelude = .core, .seen = true },
        .{ .name = "drop", .origin = value_origin("drop"), .prelude = .none, .seen = false },
        .{ .name = "println", .origin = macro_origin("println"), .prelude = .core, .seen = false },
        .{
            .name = "assert_eq",
            .origin = macro_origin("assert_eq"),
            .prelude = .core,
            .seen = true,
        },
        .{
            .name = "assert_eq",
            .origin = macro_origin("assert_eq"),
            .prelude = .none,
            .seen = false,
        },
        .{ .name = "panic", .origin = macro_origin("panic"), .prelude = .none, .seen = true },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}\n", .{case.name});

        try std.testing.expectEqual(case.seen, case.prelude.holds(case.origin.?));
    }
}

test "a name outside the preludes has no origin" {
    try std.testing.expectEqual(null, type_origin("HashMap"));
    try std.testing.expectEqual(null, type_origin("drop"));
    try std.testing.expectEqual(null, value_origin("Vec"));
    try std.testing.expectEqual(null, value_origin("println"));
    try std.testing.expectEqual(null, macro_origin("Vec"));
    try std.testing.expectEqual(null, macro_origin("addr_of"));
    try std.testing.expectEqual(null, lifetime_origin("'a"));
}

const std = @import("std");
const assert = std.debug.assert;
const front_module = @import("front.zig");
const Front = front_module.Front;
const Language = @import("language.zig").Language;
const Capacity = Front.Capacity;
const Options = Front.Options;
const Scratch = Front.Scratch;
const frame_depth_max = @import("tree.zig").frame_depth_max;
const nestings = @import("testing/nesting.zig");
const scope_depth_max = @import("semantic.zig").scope_depth_max;

const Case = struct {
    close: []const u8,
    language: Language,
    open: []const u8,
    separator: []const u8,
};

const NestedShape = struct {
    body: []const u8 = "",
    close: []const u8 = "",
    count: u32 = 3_000,
    head: []const u8,
    open: []const u8,
    tail: []const u8,
};

const Read = struct {
    check_count: u32,
    error_count: u32,
    parsed: Front.Error!void,
};

const element_count: u32 = 4_096;
const source_bytes_max: u32 = 1 << 19;

const every_case = [_]Case{
    .{ .close = "}\n", .language = .css, .open = ":root {\n", .separator = "" },
    .{
        .close = "}\n",
        .language = .go,
        .open = "package held\n\nvar Held = []int{",
        .separator = ", ",
    },
    .{ .close = "];\n", .language = .javascript, .open = "const held = [", .separator = ", " },
    .{
        .close = "}\n",
        .language = .odin,
        .open = "package held\n\nheld := []int{",
        .separator = ", ",
    },
    .{ .close = "]\n", .language = .python, .open = "held = [", .separator = ", " },
    .{
        .close = "];\n",
        .language = .rust,
        .open = "pub const HELD: &[u32] = &[",
        .separator = ", ",
    },
    .{ .close = "];\n", .language = .typescript, .open = "const held = [", .separator = ", " },
    .{
        .close = "};\n",
        .language = .zig,
        .open = "pub const held = [_]u32{",
        .separator = ", ",
    },
};

const capacity_test: Capacity = .{
    .diagnostic_count_max = 1 << 10,
    .event_count_max = 1 << 22,
    .node_count_max = 1 << 20,
    .semantic = .{
        .binding_count_max = 1 << 15,
        .fact_count_max = 1 << 12,
        .reference_count_max = 1 << 15,
        .scope_count_max = 1 << 14,
    },
    .tag_count_max = 1 << 12,
    .token_count_max = 1 << 20,
};

const options_test: Options = .{
    .globals = &.{},
    .python_version = .py310,
    .vocabulary = .empty,
};

fn source_of(case: *const Case, buffer: []u8) ![]const u8 {
    assert(buffer.len == source_bytes_max);

    var writer: std.Io.Writer = .fixed(buffer);

    assert(case.open.len > 0);

    try writer.writeAll(case.open);

    for (0..element_count) |index| {
        if (index > 0) try writer.writeAll(case.separator);

        if (case.language == .css) {
            try writer.print("    --k{d}: 0;\n", .{index});

            continue;
        }

        try writer.print("{d}", .{index % 9});
    }

    try writer.writeAll(case.close);

    return writer.buffered();
}

fn read(language: Language, source: []const u8) !Read {
    assert(source.len <= source_bytes_max);
    assert(language != .markup);

    return read_with(language, source, &options_test);
}

fn read_with(language: Language, source: []const u8, options: *const Options) !Read {
    const gpa = std.testing.allocator;

    assert(source.len <= source_bytes_max);
    assert(language != .markup);

    var scratch: Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(language));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, language);
    defer front.deinit(gpa);

    const parsed = front.parse(&scratch, .of(front.language), source, options);

    const check_count: u32 = switch (language) {
        .python => @intCast(front_module.python_checks_of(&front).len),
        .zig => @intCast(front_module.zig_checks_of(&front).len),
        else => 0,
    };

    return .{
        .check_count = check_count,
        .error_count = @intCast(front.diagnostics().len),
        .parsed = parsed,
    };
}

fn nested_source(buffer: []u8, shape: *const NestedShape, count: u32) ![]const u8 {
    assert(buffer.len == source_bytes_max);
    assert(count > 0);

    var writer: std.Io.Writer = .fixed(buffer);

    try writer.writeAll(shape.head);

    for (0..count) |_| try writer.writeAll(shape.open);

    try writer.writeAll(shape.body);

    for (0..count) |_| try writer.writeAll(shape.close);

    try writer.writeAll(shape.tail);

    return writer.buffered();
}

fn zig_else_if_source(buffer: []u8, arms: u32) ![]const u8 {
    assert(buffer.len == source_bytes_max);
    assert(arms > 0);

    var writer: std.Io.Writer = .fixed(buffer);

    try writer.writeAll("pub fn f(a: u32) u32 {\n    if (a == 0) {\n        return 0;\n    }");

    for (1..arms) |index| {
        try writer.print(" else if (a == {d}) {{\n        return {d};\n    }}", .{ index, index });
    }

    try writer.print(" else {{\n        return {d};\n    }}\n}}\n", .{arms});

    return writer.buffered();
}

fn zig_nested_containers_source(buffer: []u8, count: u32) ![]const u8 {
    assert(buffer.len == source_bytes_max);
    assert(count > 0);

    var writer: std.Io.Writer = .fixed(buffer);

    for (0..count) |index| {
        try writer.print("const S{d} = struct {{ pub fn f() void {{ ", .{index});
    }

    for (0..count) |step| {
        const index = count - 1 - step;

        if (index + 1 < count) try writer.print("_ = S{d}; ", .{index + 1});

        try writer.writeAll("} };\n");
    }

    return writer.buffered();
}

fn python_elif_source(buffer: []u8, clauses: u32) ![]const u8 {
    assert(buffer.len == source_bytes_max);
    assert(clauses > 0);

    var writer: std.Io.Writer = .fixed(buffer);

    try writer.writeAll("if a:\n    x = 0\n");

    for (0..clauses) |_| try writer.writeAll("elif a:\n    x = 1\n");

    try writer.writeAll("else:\n    x = 2\n");

    return writer.buffered();
}

test "a flat literal of four thousand elements is not nesting" {
    const gpa = std.testing.allocator;
    const buffer = try gpa.alloc(u8, source_bytes_max);
    defer gpa.free(buffer);

    for (&every_case) |*case| {
        errdefer std.debug.print("{s} reads {d} flat elements\n", .{
            case.language.name(),
            element_count,
        });

        const source = try source_of(case, buffer);
        const held = try read(case.language, source);

        try held.parsed;
        try std.testing.expectEqual(0, held.error_count);
    }
}

test "every python construct reads at the deepest nesting cpython takes" {
    const gpa = std.testing.allocator;
    const buffer = try gpa.alloc(u8, nestings.source_bytes_max);
    defer gpa.free(buffer);

    for (&nestings.python) |*nesting| {
        errdefer std.debug.print("{s} reads {d} levels\n", .{ nesting.name, nesting.level_max });

        var writer: std.Io.Writer = .fixed(buffer);

        try nesting.write(nesting.level_max, &writer);

        const version: Options = if (nesting.format) .{
            .globals = &.{},
            .python_version = .py312,
            .vocabulary = .empty,
        } else options_test;

        const held = try read_with(.python, writer.buffered(), &version);

        try held.parsed;
        try std.testing.expectEqual(0, held.error_count);
    }
}

test "a flat run of four thousand python elements is not nesting" {
    const gpa = std.testing.allocator;
    const buffer = try gpa.alloc(u8, nestings.source_bytes_max);
    defer gpa.free(buffer);

    for (&nestings.python_flat) |*nesting| {
        errdefer std.debug.print("{s} reads {d} elements\n", .{
            nesting.name,
            nestings.flat_count,
        });

        var writer: std.Io.Writer = .fixed(buffer);

        try nesting.write(nestings.flat_count, &writer);

        const version: Options = if (nesting.format) .{
            .globals = &.{},
            .python_version = .py312,
            .vocabulary = .empty,
        } else options_test;

        const held = try read_with(.python, writer.buffered(), &version);

        try held.parsed;
        try std.testing.expectEqual(0, held.error_count);
    }
}

test "deep zig else if chains, blocks, containers, and expressions complete" {
    const gpa = std.testing.allocator;
    const buffer = try gpa.alloc(u8, source_bytes_max);
    defer gpa.free(buffer);

    const arms = try zig_else_if_source(buffer, 1_000);
    const held_arms = try read(.zig, arms);

    try held_arms.parsed;
    try std.testing.expectEqual(0, held_arms.error_count);
    try std.testing.expectEqual(0, held_arms.check_count);

    const shapes = [_]struct { count: u32, shape: NestedShape }{
        .{
            .count = 260,
            .shape = .{ .close = "} ", .head = "pub fn f() void ", .open = "{ ", .tail = "\n" },
        },
        .{
            .count = 130,
            .shape = .{
                .close = "} ",
                .head = "pub fn f(c: bool) void {\n",
                .open = "if (c) { ",
                .tail = "\n}\n",
            },
        },
        .{
            .count = 1_100,
            .shape = .{ .body = "1", .head = "pub const x = ", .open = "-", .tail = ";\n" },
        },
    };

    for (&shapes) |*entry| {
        const source = try nested_source(buffer, &entry.shape, entry.count);
        const held = try read(.zig, source);

        try held.parsed;
        try std.testing.expectEqual(0, held.error_count);
        try std.testing.expectEqual(0, held.check_count);
    }

    const containers = try zig_nested_containers_source(buffer, 90);
    const held_containers = try read(.zig, containers);

    try held_containers.parsed;
    try std.testing.expectEqual(0, held_containers.error_count);
    try std.testing.expectEqual(0, held_containers.check_count);

    const past_scope = try zig_else_if_source(buffer, scope_depth_max + 2);
    const held_past = try read(.zig, past_scope);

    try std.testing.expectError(error.DepthExceeded, held_past.parsed);
}

test "long python elif chains and deep operator chains complete" {
    const gpa = std.testing.allocator;
    const buffer = try gpa.alloc(u8, source_bytes_max);
    defer gpa.free(buffer);

    const py312: Options = .{
        .globals = &.{},
        .python_version = .py312,
        .vocabulary = .empty,
    };

    const elifs_2000 = try python_elif_source(buffer, 2_000);
    const held_2000 = try read(.python, elifs_2000);

    try held_2000.parsed;
    try std.testing.expectEqual(0, held_2000.error_count);
    try std.testing.expectEqual(0, held_2000.check_count);

    const elifs_5000 = try python_elif_source(buffer, 5_000);
    const held_5000 = try read_with(.python, elifs_5000, &py312);

    try held_5000.parsed;
    try std.testing.expectEqual(0, held_5000.error_count);
    try std.testing.expectEqual(0, held_5000.check_count);

    const shapes = [_]NestedShape{
        .{ .head = "x = 1", .open = " + 1", .tail = "\n" },
        .{ .head = "x = a", .open = " | b", .tail = "\n" },
        .{ .head = "x = a", .open = ".b", .tail = "\n" },
        .{ .head = "x = f", .open = "()", .tail = "\n" },
        .{ .head = "x = a", .open = "[0]", .tail = "\n" },
        .{ .head = "x = ", .open = "-", .tail = "1\n" },
        .{ .head = "x = ", .open = "1 if a else ", .tail = "1\n" },
        .{ .count = 2_983, .head = "x = ", .open = "lambda: ", .tail = "1\n" },
    };

    for (&shapes) |*shape| {
        const source = try nested_source(buffer, shape, shape.count);
        const held = try read_with(.python, source, &py312);

        try held.parsed;
        try std.testing.expectEqual(0, held.error_count);
        try std.testing.expectEqual(0, held.check_count);
    }

    const past_shape: NestedShape = .{ .head = "x = 1", .open = " + 1", .tail = "\n" };
    const past_frame = try nested_source(buffer, &past_shape, frame_depth_max + 2);
    const held_past = try read_with(.python, past_frame, &py312);

    try std.testing.expectError(error.DepthExceeded, held_past.parsed);
}

test "deep odin blocks, ifs, parens, procs, literals, structs, and comments complete" {
    const gpa = std.testing.allocator;
    const buffer = try gpa.alloc(u8, source_bytes_max);
    defer gpa.free(buffer);

    const shapes = [_]struct { count: u32, shape: NestedShape }{
        .{
            .count = 4_096,
            .shape = .{
                .close = "} ",
                .head = "package p\nmain :: proc() {\n",
                .open = "{ ",
                .tail = "\n}\n",
            },
        },
        .{
            .count = 2_081,
            .shape = .{
                .close = "} ",
                .head = "package p\nmain :: proc() {\n",
                .open = "if true { ",
                .tail = "\n}\n",
            },
        },
        .{
            .count = 518,
            .shape = .{
                .body = "1",
                .close = ")",
                .head = "package p\nx :: ",
                .open = "(",
                .tail = "\n",
            },
        },
        .{
            .count = 267,
            .shape = .{
                .body = "1",
                .close = "}",
                .head = "package p\nf :: ",
                .open = "proc() { _ = ",
                .tail = "\n",
            },
        },
        .{
            .count = 643,
            .shape = .{
                .close = "}",
                .head = "package p\nx := ",
                .open = "T{",
                .tail = "\n",
            },
        },
        .{
            .count = 468,
            .shape = .{
                .body = "int",
                .close = "}",
                .head = "package p\nT :: ",
                .open = "struct { x: ",
                .tail = "\n",
            },
        },
        .{
            .count = 4_096,
            .shape = .{
                .close = "*/",
                .head = "package p\n",
                .open = "/*",
                .tail = "\nx :: 1\n",
            },
        },
    };

    for (&shapes) |*entry| {
        const source = try nested_source(buffer, &entry.shape, entry.count);
        const held = try read(.odin, source);

        try held.parsed;
        try std.testing.expectEqual(0, held.error_count);
    }

    const past_shape: NestedShape = .{
        .close = "} ",
        .head = "package p\nmain :: proc() {\n",
        .open = "{ ",
        .tail = "\n}\n",
    };

    const past_source = try nested_source(buffer, &past_shape, frame_depth_max + 2);
    const held_past = try read(.odin, past_source);

    try std.testing.expectError(error.DepthExceeded, held_past.parsed);
    try std.testing.expectEqual(0, held_past.error_count);
}

test "deep go blocks, func literals, parens, calls, and chains complete" {
    const gpa = std.testing.allocator;
    const buffer = try gpa.alloc(u8, source_bytes_max);
    defer gpa.free(buffer);

    const go_shapes = [_]struct { count: u32, shape: NestedShape }{
        .{
            .count = 5_000,
            .shape = .{
                .close = "}",
                .head = "package p\nfunc f() {\n",
                .open = "{",
                .tail = "\n}\n",
            },
        },
        .{
            .count = 2_000,
            .shape = .{
                .close = "}",
                .head = "package p\nvar v = ",
                .open = "func() {",
                .tail = "\n",
            },
        },
        .{
            .count = 5_000,
            .shape = .{
                .body = "1",
                .close = ")",
                .head = "package p\nvar v = ",
                .open = "(",
                .tail = "\n",
            },
        },
        .{
            .count = 5_000,
            .shape = .{
                .body = "1",
                .close = ")",
                .head = "package p\nvar v = ",
                .open = "f(",
                .tail = "\n",
            },
        },
        .{
            .count = 20_000,
            .shape = .{ .head = "package p\nvar x = a", .open = ".b", .tail = "\n" },
        },
        .{
            .count = 10_000,
            .shape = .{ .head = "package p\nvar x = a", .open = ".b()", .tail = "\n" },
        },
        .{
            .count = 20_000,
            .shape = .{ .head = "package p\nvar x = a", .open = " + a", .tail = "\n" },
        },
        .{
            .count = 20_000,
            .shape = .{ .head = "package p\nvar x = a", .open = "[0]", .tail = "\n" },
        },
    };

    for (&go_shapes) |*entry| {
        const source = try nested_source(buffer, &entry.shape, entry.count);
        const held = try read(.go, source);

        try held.parsed;
        try std.testing.expectEqual(0, held.error_count);
    }
}

test "deep go consecutive labels and odin binary chains complete" {
    const gpa = std.testing.allocator;
    const buffer = try gpa.alloc(u8, source_bytes_max);
    defer gpa.free(buffer);

    var label_writer: std.Io.Writer = .fixed(buffer);

    try label_writer.writeAll("package p\nfunc f() {\n");

    for (0..20_000) |index| try label_writer.print("L{d}: ", .{index});

    try label_writer.writeAll("\n}\n");

    const held_labels = try read(.go, label_writer.buffered());

    try held_labels.parsed;
    try std.testing.expectEqual(0, held_labels.error_count);

    const odin_binary: NestedShape = .{
        .head = "package p\nx :: 1",
        .open = " + 1",
        .tail = "\n",
    };
    const odin_source = try nested_source(buffer, &odin_binary, 20_000);
    const held_odin = try read(.odin, odin_source);

    try held_odin.parsed;
    try std.testing.expectEqual(0, held_odin.error_count);
}

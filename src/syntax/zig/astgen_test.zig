const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const CompileError = @import("astgen.zig").CompileError;
const CompileErrorKind = @import("astgen.zig").CompileErrorKind;
const Completion = @import("astgen.zig").Completion;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const Note = @import("astgen.zig").Note;
const NoteKind = @import("astgen.zig").NoteKind;
const Parser = @import("parse.zig").Parser;
const Scratch = @import("astgen.zig").Scratch;
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const error_count_max_default = @import("astgen.zig").error_count_max_default;
const generate = @import("astgen.zig").generate;
const generate_zon = @import("astgen.zig").generate_zon;
const lex = @import("lex.zig").lex;
const note_count_max_default = @import("astgen.zig").note_count_max_default;
const raw_of = @import("../raw.zig").raw_of;
const Tree = TreeType(Kind);

const Fixture = struct {
    errors: ArrayType(CompileError),
    events: EventsType(Kind),
    gpa: std.mem.Allocator,
    notes: ArrayType(Note),
    parser: *Parser,
    raw: ArrayType(Kind),
    scratch: Scratch,
    tokens: Tokens,
    tree: Tree,

    fn init(fixture: *Fixture, gpa: std.mem.Allocator, token_count_max: u32) !void {
        assert(token_count_max > 0);
        assert(token_count_max <= fixture_token_count_limit);

        fixture.gpa = gpa;

        fixture.errors = try .init(gpa, error_count_max_default);
        errdefer fixture.errors.deinit(gpa);

        try fixture.events.init(gpa, token_count_max * 4);
        errdefer fixture.events.deinit(gpa);

        fixture.notes = try .init(gpa, note_count_max_default);
        errdefer fixture.notes.deinit(gpa);

        fixture.parser = try gpa.create(Parser);
        errdefer gpa.destroy(fixture.parser);

        fixture.raw = try .init(gpa, token_count_max);
        errdefer fixture.raw.deinit(gpa);

        try fixture.scratch.init(gpa, &.{
            .binding_count_max = token_count_max,
            .entry_count_max = token_count_max,
        });

        errdefer fixture.scratch.deinit(gpa);

        fixture.tokens = try .init(gpa, token_count_max);
        errdefer fixture.tokens.deinit(gpa);

        fixture.tree = try .init(gpa, .{
            .diagnostic_count_max = fixture_diagnostic_count_max,
            .node_count_max = token_count_max,
        });
    }

    fn deinit(fixture: *Fixture) void {
        const gpa = fixture.gpa;

        assert(fixture.errors.count() <= fixture.errors.capacity());
        assert(fixture.notes.count() <= fixture.notes.capacity());
        assert(fixture.raw.capacity() == fixture.tokens.items.capacity());

        fixture.tree.deinit(gpa);
        fixture.tokens.deinit(gpa);
        fixture.scratch.deinit(gpa);
        fixture.raw.deinit(gpa);
        gpa.destroy(fixture.parser);
        fixture.notes.deinit(gpa);
        fixture.events.deinit(gpa);
        fixture.errors.deinit(gpa);
        fixture.* = undefined;
    }

    fn completion_of(fixture: *Fixture, source: []const u8) !Completion {
        assert(source.len > 0);

        fixture.tokens.clear();
        fixture.raw.clear();

        try lex(source, &fixture.tokens);
        try raw_of(Kind, fixture.tokens.slice(), &fixture.raw);

        const structure = fixture.parser.build(
            source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &fixture.events,
            &fixture.tree,
        );

        try std.testing.expectEqual(.complete, structure);
        try std.testing.expectEqual(0, fixture.tree.diagnostic_slice().len);

        return generate(
            &.{
                .raw = fixture.raw.const_slice(),
                .source = source,
                .tokens = fixture.tokens.slice(),
                .tree = &fixture.tree,
            },
            &fixture.scratch,
            &fixture.errors,
            &fixture.notes,
        );
    }

    fn zon_completion_of(fixture: *Fixture, source: []const u8) !Completion {
        assert(source.len > 0);

        fixture.tokens.clear();
        fixture.raw.clear();

        try lex(source, &fixture.tokens);
        try raw_of(Kind, fixture.tokens.slice(), &fixture.raw);

        const structure = fixture.parser.build_zon(
            source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &fixture.events,
            &fixture.tree,
        );

        try std.testing.expectEqual(.complete, structure);
        try std.testing.expectEqual(0, fixture.tree.diagnostic_slice().len);

        return generate_zon(
            &.{
                .raw = fixture.raw.const_slice(),
                .source = source,
                .tokens = fixture.tokens.slice(),
                .tree = &fixture.tree,
            },
            &fixture.scratch,
            &fixture.errors,
            &fixture.notes,
        );
    }

    fn rows_compare(fixture: *const Fixture, source: []const u8, expected: []const Row) !void {
        const errors = fixture.errors.const_slice();

        assert(source.len > 0);
        assert(expected.len <= error_count_max_default);

        try std.testing.expectEqual(expected.len, errors.len);

        for (errors, expected) |held, row| {
            const position = position_of(source, held.main);

            try std.testing.expect(held.span.offset <= held.main);
            try std.testing.expect(held.main <= held.span.end());
            try std.testing.expectEqual(row.kind, held.kind);
            try std.testing.expectEqual(row.line, position.line);
            try std.testing.expectEqual(row.column, position.column);
        }
    }
};

const Position = struct {
    column: u32,
    line: u32,
};

const Row = struct {
    column: u32,
    kind: CompileErrorKind,
    line: u32,
};

const fixture_diagnostic_count_max: u32 = 1 << 6;
const fixture_token_count_limit: u32 = 1 << 20;
const fixture_token_count_max: u32 = 1 << 12;

fn position_of(source: []const u8, offset: u32) Position {
    assert(offset <= source.len);

    const line_start = if (std.mem.findScalarLast(u8, source[0..offset], '\n')) |index|
        index + 1
    else
        0;

    const line = std.mem.count(u8, source[0..offset], "\n") + 1;

    assert(line_start <= offset);

    return .{ .column = @intCast(offset - line_start + 1), .line = @intCast(line) };
}

fn rows_expect(source: []const u8, expected: []const Row) !void {
    assert(source.len > 0);
    assert(expected.len <= error_count_max_default);

    try rows_expect_sized(source, fixture_token_count_max, expected);
}

fn rows_expect_sized(source: []const u8, token_count_max: u32, expected: []const Row) !void {
    assert(source.len > 0);
    assert(token_count_max <= fixture_token_count_limit);
    assert(expected.len <= error_count_max_default);

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, token_count_max);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.completion_of(source));
    try fixture.rows_compare(source, expected);
}

fn zon_rows_expect(source: []const u8, expected: []const Row) !void {
    assert(source.len > 0);
    assert(expected.len <= error_count_max_default);

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, fixture_token_count_max);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.zon_completion_of(source));
    try fixture.rows_compare(source, expected);
}

test "astgen a variadic builtin takes nine or more arguments" {
    try rows_expect(
        "const a = @max(1, 2, 3, 4, 5, 6, 7, 8, 9);\n" ++
            "const b = @min(1, 2, 3, 4, 5, 6, 7, 8, 9, 10);\n" ++
            "const T = @TypeOf(1, 2, 3, 4, 5, 6, 7, 8, 9);\n",
        &.{},
    );
}

test "astgen a file with more errors than the table holds reports the table full" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "fn f() void {\n");

    for (0..error_count_max_default + 1) |index| {
        try source.print(gpa, "    const name_{d} = 0;\n", .{index});
    }

    try source.appendSlice(gpa, "}\n");

    var fixture: Fixture = undefined;

    try fixture.init(gpa, fixture_token_count_limit);
    defer fixture.deinit();

    try std.testing.expectEqual(.errors_full, try fixture.completion_of(source.items));
    try std.testing.expectEqual(error_count_max_default, fixture.errors.count());
}

const AsmOutputsOptions = struct {
    clobber: bool,
    returned: bool,
};

fn asm_outputs_source(
    gpa: std.mem.Allocator,
    source: *std.ArrayList(u8),
    count: u32,
    options: AsmOutputsOptions,
) !void {
    assert(count > 0);
    assert(count <= 32);

    source.clearRetainingCapacity();

    if (options.returned) {
        try source.appendSlice(gpa, "fn f() void {\n    _ = asm volatile (\"\" : ");
    } else {
        try source.appendSlice(gpa, "fn f() void {\n    var v: u8 = 0;\n    asm volatile (\"\" : ");
    }

    for (0..count) |index| {
        if (index > 0) try source.appendSlice(gpa, ", ");

        if (options.returned) {
            try source.print(gpa, "[o{d}] \"=r\" (-> u8)", .{index});
        } else {
            try source.print(gpa, "[o{d}] \"=r\" (v)", .{index});
        }
    }

    if (options.clobber) try source.appendSlice(gpa, " : : .{ .memory = true }");

    try source.appendSlice(gpa, ");\n}\n");
}

fn asm_inputs_source(
    gpa: std.mem.Allocator,
    source: *std.ArrayList(u8),
    count: u32,
    clobber: bool,
) !void {
    assert(count > 0);
    assert(count <= 64);

    source.clearRetainingCapacity();

    try source.appendSlice(gpa, "fn f() void {\n    asm volatile (\"\" : : ");

    for (0..count) |index| {
        if (index > 0) try source.appendSlice(gpa, ", ");

        try source.print(gpa, "[i{d}] \"r\" (1)", .{index});
    }

    if (clobber) try source.appendSlice(gpa, " : .{ .memory = true }");

    try source.appendSlice(gpa, ");\n}\n");
}

test "astgen too many asm outputs reads at the seventeenth output when present" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try asm_outputs_source(gpa, &source, 15, .{ .clobber = false, .returned = false });
    try rows_expect(source.items, &.{});

    try asm_outputs_source(gpa, &source, 15, .{ .clobber = true, .returned = false });
    try rows_expect(source.items, &.{});

    const expected_variable_16 = [_]Row{
        .{ .column = 255, .kind = .assembly_outputs_overflow, .line = 3 },
    };
    const expected_variable_17 = [_]Row{
        .{ .column = 271, .kind = .assembly_outputs_overflow, .line = 3 },
    };

    try asm_outputs_source(gpa, &source, 16, .{ .clobber = false, .returned = false });
    try rows_expect(source.items, &expected_variable_16);

    try asm_outputs_source(gpa, &source, 16, .{ .clobber = true, .returned = false });
    try rows_expect(source.items, &expected_variable_16);

    try asm_outputs_source(gpa, &source, 17, .{ .clobber = false, .returned = false });
    try rows_expect(source.items, &expected_variable_17);

    try asm_outputs_source(gpa, &source, 18, .{ .clobber = false, .returned = false });
    try rows_expect(source.items, &expected_variable_17);

    const expected_returned_16 = [_]Row{
        .{ .column = 319, .kind = .assembly_outputs_overflow, .line = 2 },
    };
    const expected_returned_17 = [_]Row{
        .{ .column = 339, .kind = .assembly_outputs_overflow, .line = 2 },
    };

    try asm_outputs_source(gpa, &source, 16, .{ .clobber = false, .returned = true });
    try rows_expect(source.items, &expected_returned_16);

    try asm_outputs_source(gpa, &source, 17, .{ .clobber = false, .returned = true });
    try rows_expect(source.items, &expected_returned_17);
}

test "astgen too many asm inputs reads at the thirty third input when present" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try asm_inputs_source(gpa, &source, 31, false);
    try rows_expect(source.items, &.{});

    try asm_inputs_source(gpa, &source, 31, true);
    try rows_expect(source.items, &.{});

    const expected_32 = [_]Row{
        .{ .column = 482, .kind = .assembly_inputs_overflow, .line = 2 },
    };
    const expected_33 = [_]Row{
        .{ .column = 497, .kind = .assembly_inputs_overflow, .line = 2 },
    };

    try asm_inputs_source(gpa, &source, 32, false);
    try rows_expect(source.items, &expected_32);

    try asm_inputs_source(gpa, &source, 32, true);
    try rows_expect(source.items, &expected_32);

    try asm_inputs_source(gpa, &source, 33, false);
    try rows_expect(source.items, &expected_33);

    try asm_inputs_source(gpa, &source, 34, true);
    try rows_expect(source.items, &expected_33);
}

test "astgen noalias past the thirty second parameter reads at the keyword" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "fn f(");

    for (0..33) |index| {
        if (index > 0) try source.appendSlice(gpa, ", ");

        try source.print(gpa, "noalias p{d}: *u8", .{index});
    }

    try source.appendSlice(gpa, ") void {\n");

    for (0..33) |index| try source.print(gpa, "    _ = p{d};\n", .{index});

    try source.appendSlice(gpa, "}\n");

    try rows_expect(source.items, &.{
        .{ .column = 572, .kind = .noalias_overflow, .line = 1 },
    });
}

test "astgen a tuple with more than 65535 fields reads at the container" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "const T = struct {\n");

    for (0..65536) |_| try source.appendSlice(gpa, "    u8,\n");

    try source.appendSlice(gpa, "};\n");

    try rows_expect_sized(source.items, fixture_token_count_limit, &.{
        .{ .column = 11, .kind = .tuple_field_count, .line = 1 },
    });
}

test "astgen a clean file with a loop and a test reads as nothing" {
    try rows_expect(
        \\const std = @import("std");
        \\
        \\pub fn main() void {
        \\    var i: u32 = 0;
        \\    while (i < 10) : (i += 1) {
        \\        std.debug.print("{d}\n", .{i});
        \\    }
        \\}
        \\
        \\test "x" {
        \\    const a: u8 = 1;
        \\    try std.testing.expect(a == 1);
        \\}
        \\
    , &.{});
}

test "astgen a clean switch with a tag capture reads as nothing" {
    try rows_expect(
        \\const E = enum { a, b, c };
        \\fn f(e: E) u8 {
        \\    return switch (e) {
        \\        .a => 1,
        \\        .b, .c => |t| @intFromEnum(t),
        \\    };
        \\}
        \\
    , &.{});
}

test "astgen a clean struct with a method reads as nothing" {
    try rows_expect(
        \\const S = struct {
        \\    a: u8 = 0,
        \\    b: []const u8,
        \\
        \\    pub fn init(b: []const u8) S {
        \\        return .{ .b = b };
        \\    }
        \\};
        \\
    , &.{});
}

test "astgen clean labeled loops read as nothing" {
    try rows_expect(
        \\fn f(xs: []const u8) u32 {
        \\    var total: u32 = 0;
        \\    for (xs, 0..) |x, i| {
        \\        total += x + @as(u32, @intCast(i));
        \\    }
        \\    outer: while (true) {
        \\        break :outer;
        \\    }
        \\    return total;
        \\}
        \\
    , &.{});
}

test "astgen a clean error switch reads as nothing" {
    try rows_expect(
        \\const Error = error{ A, B };
        \\fn f(x: u8) Error!u8 {
        \\    if (x == 0) return error.A;
        \\    return x;
        \\}
        \\fn g() void {
        \\    const v = f(1) catch |err| switch (err) {
        \\        error.A => 0,
        \\        error.B => 1,
        \\    };
        \\    _ = v;
        \\}
        \\
    , &.{});
}

test "astgen for capture extra reads where ast-check reports it" {
    try rows_expect(
        \\fn f(xs: []const u8) void {
        \\    for (xs) |x, y| {
        \\        _ = x;
        \\        _ = y;
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 18, .kind = .for_capture_extra, .line = 2 },
    });
}

test "astgen for input uncaptured reads where ast-check reports it" {
    try rows_expect(
        \\fn f(xs: []const u8) void {
        \\    for (xs, xs) |x| {
        \\        _ = x;
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 14, .kind = .for_input_uncaptured, .line = 2 },
    });
}

test "astgen a for loop with more than one mismatch reads at the first" {
    try rows_expect(
        "fn f(a: []u8, b: []u8, c: []u8) void { for (a, b, c) |x| { _ = x; } }\n",
        &.{.{ .column = 48, .kind = .for_input_uncaptured, .line = 1 }},
    );

    try rows_expect(
        "fn f(a: []u8) void { for (a) |x, y, z| { _ = x; _ = y; _ = z; } }\n",
        &.{.{ .column = 34, .kind = .for_capture_extra, .line = 1 }},
    );

    try rows_expect(
        "fn f(a: []u8) void { for (a) |x, y, | { _ = x; _ = y; } }\n",
        &.{.{ .column = 34, .kind = .for_capture_extra, .line = 1 }},
    );
}

test "astgen pointer qualifier extra reads where ast-check reports it" {
    try rows_expect("const T = *const const u8;\n", &.{
        .{ .column = 18, .kind = .pointer_qualifier_extra, .line = 1 },
    });
}

test "astgen an undeclared identifier from the issue reads at the name" {
    try rows_expect("const a = b;\n", &.{
        .{ .column = 11, .kind = .identifier_undeclared, .line = 1 },
    });
}

test "astgen an unused local constant from the issue reads at the name" {
    try rows_expect(
        \\fn f() void {
        \\    const x = 1;
        \\}
        \\
    , &.{
        .{ .column = 11, .kind = .{ .local_unused = .local_constant }, .line = 2 },
    });
}

test "astgen an unused function parameter from the issue reads at the name" {
    try rows_expect("fn f(x: u8) void {}\n", &.{
        .{ .column = 6, .kind = .{ .local_unused = .function_parameter }, .line = 1 },
    });
}

test "astgen an unused capture from the issue reads at the capture" {
    try rows_expect(
        \\fn f(o: ?u8) void {
        \\    if (o) |v| {}
        \\}
        \\
    , &.{
        .{ .column = 13, .kind = .{ .local_unused = .capture }, .line = 2 },
    });
}

test "astgen a pointless discard from the issue reads at the second discard" {
    try rows_expect(
        \\fn f() void {
        \\    var x: u8 = 0;
        \\    _ = &x;
        \\    _ = x;
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .{ .discard_pointless = .local_variable }, .line = 4 },
    });
}

test "astgen a variable never mutated from the issue reads at the name" {
    try rows_expect(
        \\fn f() void {
        \\    var x: u8 = 0;
        \\    _ = x;
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .local_never_mutated, .line = 2 },
    });
}

test "astgen a local shadowing a container constant from the issue reads at the name" {
    try rows_expect(
        \\const x = 1;
        \\fn f() void {
        \\    const x = 2;
        \\    _ = x;
        \\}
        \\
    , &.{
        .{ .column = 11, .kind = .{ .shadows_declaration = .local_constant }, .line = 3 },
    });
}

test "astgen two top level constants from the issue read at the first name" {
    try rows_expect(
        \\const x = 1;
        \\const x = 2;
        \\
    , &.{
        .{ .column = 7, .kind = .{ .member_duplicate = .@"struct" }, .line = 1 },
    });
}

test "astgen duplicate fields from the issue read at the first field" {
    try rows_expect(
        \\const S = struct {
        \\    a: u8,
        \\    a: u8,
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .{ .member_duplicate = .@"struct" }, .line = 2 },
    });
}

test "astgen a break outside a loop from the issue reads at the break" {
    try rows_expect(
        \\fn f() void {
        \\    break;
        \\}
        \\
    , &.{
        .{ .column = 5, .kind = .break_outside_loop, .line = 2 },
    });
}

test "astgen a return inside a defer from the issue reads at the return" {
    try rows_expect(
        \\fn f() void {
        \\    defer return;
        \\}
        \\
    , &.{
        .{ .column = 11, .kind = .return_defer, .line = 2 },
    });
}

test "astgen a constant named like a primitive from the issue reads at the name" {
    try rows_expect("const u8 = 3;\n", &.{
        .{ .column = 7, .kind = .primitive_shadow, .line = 1 },
    });
}

test "astgen a local named like a primitive reads at the name" {
    try rows_expect(
        \\fn f() void {
        \\    const u8 = 3;
        \\    _ = u8;
        \\}
        \\
    , &.{
        .{ .column = 11, .kind = .primitive_shadow, .line = 2 },
    });
}

test "astgen a name declared in two enclosing containers from the issue reads as ambiguous" {
    try rows_expect(
        \\const x = 1;
        \\const S = struct {
        \\    const x = 2;
        \\    const y = x;
        \\};
        \\
    , &.{
        .{ .column = 15, .kind = .reference_ambiguous, .line = 4 },
    });
}

test "astgen address space local reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    const x: u8 addrspace(.generic) = 1;
        \\    _ = x;
        \\}
        \\
    , &.{
        .{ .column = 28, .kind = .address_space_local, .line = 2 },
    });
}

test "astgen array size infer reads where ast-check reports it" {
    try rows_expect("const T = [_]u8;\n", &.{
        .{ .column = 12, .kind = .array_size_infer, .line = 1 },
    });
}

test "astgen assembly global operands reads where ast-check reports it" {
    try rows_expect(
        \\comptime {
        \\    asm ("" : [r] "=r" (-> u8));
        \\}
        \\
    , &.{
        .{ .column = 5, .kind = .assembly_global_operands, .line = 2 },
    });
}

test "astgen assembly global volatile reads where ast-check reports it" {
    try rows_expect(
        \\comptime {
        \\    asm volatile ("");
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .assembly_global_volatile, .line = 2 },
    });
}

test "astgen assembly output value multiple reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    _ = asm ("" : [a] "=r" (-> u8), [b] "=r" (-> u8));
        \\}
        \\
    , &.{
        .{ .column = 38, .kind = .assembly_output_value_multiple, .line = 2 },
    });
}

test "astgen assembly volatile missing reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    asm ("");
        \\}
        \\
    , &.{
        .{ .column = 5, .kind = .assembly_volatile_missing, .line = 2 },
    });
}

test "astgen assignment invalid reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    1 = 2;
        \\}
        \\
    , &.{
        .{ .column = 5, .kind = .assignment_invalid, .line = 2 },
    });
}

test "astgen backing integer non packed reads where ast-check reports it" {
    try rows_expect(
        \\const S = struct(u8) {
        \\    a: u8,
        \\};
        \\
    , &.{
        .{ .column = 18, .kind = .backing_integer_non_packed, .line = 1 },
    });
}

test "astgen branch hint position reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    _ = 1;
        \\    @branchHint(.cold);
        \\}
        \\
    , &.{
        .{ .column = 5, .kind = .branch_hint_position, .line = 3 },
    });
}

test "astgen break defer reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    while (true) {
        \\        defer break;
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 15, .kind = .break_defer, .line = 3 },
    });
}

test "astgen break outside loop value reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    const x = break;
        \\    _ = x;
        \\}
        \\
    , &.{
        .{ .column = 15, .kind = .break_outside_loop, .line = 2 },
    });
}

test "astgen builtin arguments reads where ast-check reports it" {
    try rows_expect("const x = @sizeOf(u8, u16);\n", &.{
        .{ .column = 11, .kind = .builtin_arguments, .line = 1 },
    });
}

test "astgen builtin arguments one min reads where ast-check reports it" {
    try rows_expect("const x = @TypeOf();\n", &.{
        .{ .column = 11, .kind = .builtin_arguments_one_min, .line = 1 },
    });
}

test "astgen builtin arguments two min reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    _ = @min(1);
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .builtin_arguments_two_min, .line = 2 },
    });
}

test "astgen builtin invalid reads where ast-check reports it" {
    try rows_expect("const x = @notABuiltin(1);\n", &.{
        .{ .column = 11, .kind = .builtin_invalid, .line = 1 },
    });
}

test "astgen builtin outside function reads where ast-check reports it" {
    try rows_expect("const x = @returnAddress();\n", &.{
        .{ .column = 11, .kind = .builtin_outside_function, .line = 1 },
    });
}

test "astgen builtin redundant reads where ast-check reports it" {
    try rows_expect(
        \\fn f(p: *u8) *u16 {
        \\    return @ptrCast(@ptrCast(p));
        \\}
        \\
    , &.{
        .{ .column = 21, .kind = .builtin_redundant, .line = 2 },
    });
}

test "astgen c pointer allowzero reads where ast-check reports it" {
    try rows_expect("const T = [*c]allowzero u8;\n", &.{
        .{ .column = 15, .kind = .c_pointer_allowzero, .line = 1 },
    });
}

test "astgen c variadic start reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    _ = @cVaStart();
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .c_variadic_start, .line = 2 },
    });
}

test "astgen callconv inline reads where ast-check reports it" {
    try rows_expect("inline fn f() callconv(.c) void {}\n", &.{
        .{ .column = 25, .kind = .callconv_inline, .line = 1 },
    });
}

test "astgen capture discard reads where ast-check reports it" {
    try rows_expect(
        \\fn f(x: union(enum) { a: u8 }) void {
        \\    switch (x) {
        \\        .a => |_| {},
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 16, .kind = .capture_discard, .line = 3 },
    });
}

test "astgen capture error discard reads where ast-check reports it" {
    try rows_expect(
        \\fn f(x: anyerror!u8) void {
        \\    _ = x catch |_| 0;
        \\}
        \\
    , &.{
        .{ .column = 18, .kind = .capture_error_discard, .line = 2 },
    });
}

test "astgen capture range reference reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    for (0..3) |*i| {
        \\        _ = i;
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 18, .kind = .capture_range_reference, .line = 2 },
    });
}

test "astgen capture tag discard reads where ast-check reports it" {
    try rows_expect(
        \\fn f(x: union(enum) { a: u8 }) void {
        \\    switch (x) {
        \\        .a => |v, _| {
        \\            _ = v;
        \\        },
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 19, .kind = .capture_tag_discard, .line = 3 },
    });
}

test "astgen capture tag error union reads where ast-check reports it" {
    try rows_expect(
        \\fn f(x: anyerror!u8) void {
        \\    _ = x catch |e| switch (e) {
        \\        else => |v, t| {
        \\            _ = v;
        \\            _ = t;
        \\            return;
        \\        },
        \\    };
        \\}
        \\
    , &.{
        .{ .column = 21, .kind = .capture_tag_error_union, .line = 3 },
    });
}

test "astgen comptime const redundant reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    comptime const x = 1;
        \\    _ = x;
        \\}
        \\
    , &.{
        .{ .column = 5, .kind = .comptime_const_redundant, .line = 2 },
    });
}

test "astgen comptime field default missing reads where ast-check reports it" {
    try rows_expect(
        \\const S = struct {
        \\    comptime a: u8,
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .comptime_field_default_missing, .line = 2 },
    });
}

test "astgen comptime redundant reads where ast-check reports it" {
    try rows_expect("const x = comptime 1;\n", &.{
        .{ .column = 11, .kind = .comptime_redundant, .line = 1 },
    });
}

test "astgen comptime var redundant reads where ast-check reports it" {
    try rows_expect(
        \\comptime {
        \\    comptime var x = 1;
        \\    x += 1;
        \\}
        \\
    , &.{
        .{ .column = 5, .kind = .comptime_variable_redundant, .line = 2 },
    });
}

test "astgen continue defer reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    while (true) {
        \\        defer continue;
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 15, .kind = .continue_defer, .line = 3 },
    });
}

test "astgen continue loop operand reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    a: while (true) {
        \\        continue :a 1;
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .continue_loop_operand, .line = 3 },
    });
}

test "astgen continue operand unlabeled reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    while (true) {
        \\        continue 1;
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .continue_operand_unlabeled, .line = 3 },
    });
}

test "astgen continue outside loop reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    continue;
        \\}
        \\
    , &.{
        .{ .column = 5, .kind = .continue_outside_loop, .line = 2 },
    });
}

test "astgen continue outside target reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    a: {
        \\        continue :a;
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .continue_outside_target, .line = 3 },
    });
}

test "astgen continue switch operand missing reads where ast-check reports it" {
    try rows_expect(
        \\fn f(x: u8) void {
        \\    s: switch (x) {
        \\        else => continue :s,
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 17, .kind = .continue_switch_operand_missing, .line = 3 },
    });
}

test "astgen declaration shadows reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    const x = 1;
        \\    _ = x;
        \\    const S = struct {
        \\        const x = 2;
        \\    };
        \\    _ = S;
        \\}
        \\
    , &.{
        .{ .column = 15, .kind = .{ .declaration_shadows = .local_constant }, .line = 5 },
    });
}

test "astgen decltest duplicate reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {}
        \\test f {}
        \\test f {}
        \\
    , &.{
        .{ .column = 6, .kind = .decltest_duplicate, .line = 2 },
    });
}

test "astgen destructure count reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    const a, const b = .{ 1, 2, 3 };
        \\    _ = a;
        \\    _ = b;
        \\}
        \\
    , &.{
        .{ .column = 25, .kind = .destructure_count, .line = 2 },
    });
}

test "astgen destructure empty reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    const a, const b = .{};
        \\    _ = a;
        \\    _ = b;
        \\}
        \\
    , &.{
        .{ .column = 25, .kind = .destructure_empty, .line = 2 },
    });
}

test "astgen destructure struct reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    const a, const b = .{ .x = 1, .y = 2 };
        \\    _ = a;
        \\    _ = b;
        \\}
        \\
    , &.{
        .{ .column = 25, .kind = .destructure_struct, .line = 2 },
    });
}

test "astgen discard pointless reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    const x = 1;
        \\    _ = x;
        \\    _ = x;
        \\}
        \\
    , &.{});
}

test "astgen discard pointless capture reads where ast-check reports it" {
    try rows_expect(
        \\fn f(o: ?u8) void {
        \\    if (o) |v| {
        \\        _ = v;
        \\        _ = v + 1;
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 13, .kind = .{ .discard_pointless = .capture }, .line = 3 },
    });
}

test "astgen enum field align reads where ast-check reports it" {
    try rows_expect(
        \\const E = enum {
        \\    a align(4),
        \\};
        \\
    , &.{
        .{ .column = 13, .kind = .enum_field_align, .line = 2 },
    });
}

test "astgen enum field comptime reads where ast-check reports it" {
    try rows_expect(
        \\const E = enum {
        \\    comptime a,
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .enum_field_comptime, .line = 2 },
    });
}

test "astgen enum field name missing reads where ast-check reports it" {
    try rows_expect(
        \\const E = enum {
        \\    [2]u8,
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .enum_field_name_missing, .line = 2 },
    });
}

test "astgen enum field type reads where ast-check reports it" {
    try rows_expect(
        \\const E = enum {
        \\    a: u8,
        \\};
        \\
    , &.{
        .{ .column = 8, .kind = .enum_field_type, .line = 2 },
    });
}

test "astgen enum layout reads where ast-check reports it" {
    try rows_expect(
        \\const E = extern enum {
        \\    a,
        \\};
        \\
    , &.{
        .{ .column = 11, .kind = .enum_layout, .line = 1 },
    });
}

test "astgen enum mark last reads where ast-check reports it" {
    try rows_expect(
        \\const E = enum(u8) {
        \\    _,
        \\    a,
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .enum_mark_last, .line = 2 },
    });
}

test "astgen enum mark value reads where ast-check reports it" {
    try rows_expect(
        \\const E = enum(u8) {
        \\    a,
        \\    _ = 1,
        \\};
        \\
    , &.{
        .{ .column = 9, .kind = .enum_mark_value, .line = 3 },
    });
}

test "astgen enum tag type missing reads where ast-check reports it" {
    try rows_expect(
        \\const E = enum {
        \\    a,
        \\    _,
        \\};
        \\
    , &.{
        .{ .column = 11, .kind = .enum_tag_type_missing, .line = 1 },
    });
}

test "astgen enum value tag type missing reads where ast-check reports it" {
    try rows_expect(
        \\const E = enum {
        \\    a = 1,
        \\};
        \\
    , &.{
        .{ .column = 11, .kind = .enum_value_tag_type_missing, .line = 1 },
    });
}

test "astgen error set duplicate reads where ast-check reports it" {
    try rows_expect("const E = error{ A, B, A };\n", &.{
        .{ .column = 24, .kind = .error_set_duplicate, .line = 1 },
    });
}

test "astgen extern initializer reads where ast-check reports it" {
    try rows_expect("extern var x: u8 = 1;\n", &.{
        .{ .column = 20, .kind = .extern_initializer, .line = 1 },
    });
}

test "astgen file tuple reads where ast-check reports it" {
    try rows_expect("u8,\n", &.{
        .{ .column = 1, .kind = .file_tuple, .line = 1 },
    });
}

test "astgen for counter discard reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    for (0..) |_| {}
        \\}
        \\
    , &.{
        .{ .column = 16, .kind = .for_counter_discard, .line = 2 },
        .{ .column = 5, .kind = .for_unbounded, .line = 2 },
    });
}

test "astgen for unbounded reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    for (0..) |i| {
        \\        _ = i;
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 5, .kind = .for_unbounded, .line = 2 },
    });
}

test "astgen function body missing reads where ast-check reports it" {
    try rows_expect("fn f() void;\n", &.{
        .{ .column = 1, .kind = .function_body_missing, .line = 1 },
    });
}

test "astgen function name missing reads where ast-check reports it" {
    try rows_expect("fn () void {}\n", &.{
        .{ .column = 1, .kind = .function_name_missing, .line = 1 },
    });
}

test "astgen function prototype inferred error reads where ast-check reports it" {
    try rows_expect("extern fn f() !void;\n", &.{
        .{ .column = 15, .kind = .function_prototype_inferred_error, .line = 1 },
    });
}

test "astgen function type addrspace reads where ast-check reports it" {
    try rows_expect("const F = fn () addrspace(.generic) void;\n", &.{
        .{ .column = 28, .kind = .function_type_addrspace, .line = 1 },
    });
}

test "astgen function type align reads where ast-check reports it" {
    try rows_expect("const F = fn () align(4) void;\n", &.{
        .{ .column = 23, .kind = .function_type_align, .line = 1 },
    });
}

test "astgen function type inferred error reads where ast-check reports it" {
    try rows_expect("const F = fn () !void;\n", &.{
        .{ .column = 17, .kind = .function_type_inferred_error, .line = 1 },
    });
}

test "astgen function type linksection reads where ast-check reports it" {
    try rows_expect("const F = fn () linksection(\".x\") void;\n", &.{
        .{ .column = 29, .kind = .function_type_linksection, .line = 1 },
    });
}

test "astgen function type named reads where ast-check reports it" {
    try rows_expect("const F = fn g() void;\n", &.{
        .{ .column = 14, .kind = .function_type_named, .line = 1 },
    });
}

test "astgen identifier empty reads where ast-check reports it" {
    try rows_expect("const @\"\" = 1;\n", &.{
        .{ .column = 7, .kind = .identifier_empty, .line = 1 },
    });
}

test "astgen identifier null reads where ast-check reports it" {
    try rows_expect("const @\"\\x00\" = 1;\n", &.{
        .{ .column = 7, .kind = .identifier_null, .line = 1 },
    });
}

test "astgen identifier undeclared reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    _ = y;
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .identifier_undeclared, .line = 2 },
    });
}

test "astgen identifier '_' reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    _ = _;
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .identifier_underscore, .line = 2 },
    });
}

test "astgen import operand reads where ast-check reports it" {
    try rows_expect("const x = @import(1);\n", &.{
        .{ .column = 19, .kind = .import_operand, .line = 1 },
    });
}

test "astgen import path empty reads where ast-check reports it" {
    try rows_expect("const x = @import(\"\");\n", &.{
        .{ .column = 19, .kind = .import_path_empty, .line = 1 },
    });
}

test "astgen import path null reads where ast-check reports it" {
    try rows_expect("const x = @import(\"a\\x00\");\n", &.{
        .{ .column = 19, .kind = .import_path_null, .line = 1 },
    });
}

test "astgen in comptime redundant reads where ast-check reports it" {
    try rows_expect("const x = @inComptime();\n", &.{
        .{ .column = 11, .kind = .in_comptime_redundant, .line = 1 },
    });
}

test "astgen inline redundant reads where ast-check reports it" {
    try rows_expect(
        \\comptime {
        \\    inline for (.{1}) |x| {
        \\        _ = x;
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 5, .kind = .inline_redundant, .line = 2 },
    });
}

test "astgen integer bit width exceeded reads where ast-check reports it" {
    try rows_expect("const T = u65536;\n", &.{
        .{ .column = 11, .kind = .integer_bit_width_exceeded, .line = 1 },
    });
}

test "astgen integer leading zero reads where ast-check reports it" {
    try rows_expect("const T = u08;\n", &.{
        .{ .column = 11, .kind = .integer_leading_zero, .line = 1 },
    });
}

test "astgen integer signed zero reads where ast-check reports it" {
    try rows_expect("const T = i0;\n", &.{
        .{ .column = 11, .kind = .integer_signed_zero, .line = 1 },
    });
}

test "astgen label block unused reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    a: {}
        \\}
        \\
    , &.{
        .{ .column = 5, .kind = .label_block_unused, .line = 2 },
    });
}

test "astgen label for unused reads where ast-check reports it" {
    try rows_expect(
        \\fn f(xs: []const u8) void {
        \\    a: for (xs) |x| {
        \\        _ = x;
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 5, .kind = .label_for_unused, .line = 2 },
    });
}

test "astgen label not found reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    while (true) {
        \\        break :a;
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 16, .kind = .label_not_found, .line = 3 },
    });
}

test "astgen label redefinition reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    a: while (true) {
        \\        a: while (true) {
        \\            break :a;
        \\        }
        \\        break :a;
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .label_redefinition, .line = 3 },
    });
}

test "astgen label switch unused reads where ast-check reports it" {
    try rows_expect(
        \\fn f(x: u8) void {
        \\    s: switch (x) {
        \\        else => {},
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 5, .kind = .label_switch_unused, .line = 2 },
    });
}

test "astgen label while unused reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    a: while (true) {}
        \\}
        \\
    , &.{
        .{ .column = 5, .kind = .label_while_unused, .line = 2 },
    });
}

test "astgen library name empty reads where ast-check reports it" {
    try rows_expect("extern \"\" fn f() void;\n", &.{
        .{ .column = 8, .kind = .library_name_empty, .line = 1 },
    });
}

test "astgen library name null reads where ast-check reports it" {
    try rows_expect("extern \"a\\x00\" fn f() void;\n", &.{
        .{ .column = 8, .kind = .library_name_null, .line = 1 },
    });
}

test "astgen literal character empty reads where ast-check reports it" {
    try rows_expect("const c = '';\n", &.{
        .{ .column = 11, .kind = .literal_character_empty, .line = 1 },
    });
}

test "astgen literal escape invalid reads where ast-check reports it" {
    try rows_expect("const s = \"\\q\";\n", &.{
        .{ .column = 13, .kind = .literal_escape_invalid, .line = 1 },
    });
}

test "astgen literal hex digit expected reads where ast-check reports it" {
    try rows_expect("const s = \"\\xz0\";\n", &.{
        .{ .column = 14, .kind = .literal_hex_digit_expected, .line = 1 },
    });
}

test "astgen literal hex digit or brace expected reads where ast-check reports it" {
    try rows_expect("const s = \"\\u{z}\";\n", &.{
        .{ .column = 15, .kind = .literal_hex_digit_or_brace_expected, .line = 1 },
    });
}

test "astgen literal left brace expected reads where ast-check reports it" {
    try rows_expect("const s = \"\\u0041\";\n", &.{
        .{ .column = 14, .kind = .literal_left_brace_expected, .line = 1 },
    });
}

test "astgen literal right brace expected reads where ast-check reports it" {
    try rows_expect("const s = \"\\u{41\";\n", &.{
        .{ .column = 17, .kind = .literal_hex_digit_or_brace_expected, .line = 1 },
    });
}

test "astgen literal single quote expected reads where ast-check reports it" {
    try rows_expect("const c = 'ab';\n", &.{
        .{ .column = 13, .kind = .literal_single_quote_expected, .line = 1 },
    });
}

test "astgen literal unicode codepoint invalid reads where ast-check reports it" {
    try rows_expect("const s = \"\\u{110000}\";\n", &.{
        .{ .column = 20, .kind = .literal_unicode_codepoint_invalid, .line = 1 },
    });
}

test "astgen literal unicode escape empty reads where ast-check reports it" {
    try rows_expect("const s = \"\\u{}\";\n", &.{
        .{ .column = 15, .kind = .literal_unicode_escape_empty, .line = 1 },
    });
}

test "astgen local address expired reads where ast-check reports it" {
    try rows_expect(
        \\fn f() *u8 {
        \\    var x: u8 = 0;
        \\    x += 1;
        \\    return &x;
        \\}
        \\
    , &.{
        .{ .column = 13, .kind = .local_address_expired, .line = 4 },
    });
}

test "astgen local never mutated reads where ast-check reports it" {
    try rows_expect(
        \\fn f() u8 {
        \\    var x: u8 = 0;
        \\    return x;
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .local_never_mutated, .line = 2 },
    });
}

test "astgen local unused reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    var x: u8 = 0;
        \\    x = 1;
        \\}
        \\
    , &.{});
}

test "astgen member duplicate enum reads where ast-check reports it" {
    try rows_expect(
        \\const E = enum {
        \\    a,
        \\    a,
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .{ .member_duplicate = .@"enum" }, .line = 2 },
    });
}

test "astgen member duplicate fn reads where ast-check reports it" {
    try rows_expect(
        \\fn a() void {}
        \\fn a() void {}
        \\
    , &.{
        .{ .column = 4, .kind = .{ .member_duplicate = .@"struct" }, .line = 1 },
    });
}

test "astgen member duplicate opaque reads where ast-check reports it" {
    try rows_expect(
        \\const O = opaque {
        \\    const a = 1;
        \\    const a = 2;
        \\};
        \\
    , &.{
        .{ .column = 11, .kind = .{ .member_duplicate = .@"opaque" }, .line = 2 },
    });
}

test "astgen member duplicate test reads where ast-check reports it" {
    try rows_expect(
        \\const S = struct {
        \\    a: u8,
        \\    const a = 1;
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .{ .member_duplicate = .@"struct" }, .line = 2 },
    });
}

test "astgen member duplicate union reads where ast-check reports it" {
    try rows_expect(
        \\const U = union {
        \\    a: u8,
        \\    a: u16,
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .{ .member_duplicate = .@"union" }, .line = 2 },
    });
}

test "astgen mutable inaccessible reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    var x: u8 = 0;
        \\    x += 1;
        \\    const S = struct {
        \\        fn g() u8 {
        \\            return x;
        \\        }
        \\    };
        \\    _ = S;
        \\}
        \\
    , &.{
        .{ .column = 20, .kind = .mutable_inaccessible, .line = 6 },
    });
}

test "astgen nosuspend redundant reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    nosuspend {
        \\        nosuspend {}
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .nosuspend_redundant, .line = 3 },
    });
}

test "astgen number base float reads where ast-check reports it" {
    try rows_expect("const x = 0b1.0;\n", &.{
        .{ .column = 12, .kind = .number_base_float, .line = 1 },
    });
}

test "astgen number base uppercase reads where ast-check reports it" {
    try rows_expect("const x = 0X10;\n", &.{
        .{ .column = 12, .kind = .number_base_uppercase, .line = 1 },
    });
}

test "astgen number digit after base reads where ast-check reports it" {
    try rows_expect("const x = 0x_1;\n", &.{
        .{ .column = 13, .kind = .number_digit_before_separator, .line = 1 },
    });
}

test "astgen number digit after special reads where ast-check reports it" {
    try rows_expect("const x = 1._0;\n", &.{
        .{ .column = 13, .kind = .number_digit_before_separator, .line = 1 },
    });
}

test "astgen number digit before exponent reads where ast-check reports it" {
    try rows_expect("const x = 1_e2;\n", &.{
        .{ .column = 13, .kind = .number_digit_before_exponent, .line = 1 },
    });
}

test "astgen number digit before separator reads where ast-check reports it" {
    try rows_expect("const x = 1__0;\n", &.{
        .{ .column = 13, .kind = .number_separator_repeated, .line = 1 },
    });
}

test "astgen number digit before special reads where ast-check reports it" {
    try rows_expect("const x = 1_.0;\n", &.{
        .{ .column = 13, .kind = .number_digit_before_special, .line = 1 },
    });
}

test "astgen number digit invalid reads where ast-check reports it" {
    try rows_expect("const x = 0b12;\n", &.{
        .{ .column = 14, .kind = .number_digit_invalid, .line = 1 },
    });
}

test "astgen number exponent digit invalid reads where ast-check reports it" {
    try rows_expect("const x = 1e2a;\n", &.{
        .{ .column = 14, .kind = .number_digit_invalid, .line = 1 },
    });
}

test "astgen number exponent duplicate reads where ast-check reports it" {
    try rows_expect("const x = 1e2e3;\n", &.{
        .{ .column = 14, .kind = .number_exponent_duplicate, .line = 1 },
    });
}

test "astgen number exponent period reads where ast-check reports it" {
    try rows_expect("const x = 1e2.0;\n", &.{
        .{ .column = 14, .kind = .number_exponent_period, .line = 1 },
    });
}

test "astgen number exponent sign reads where ast-check reports it" {
    try rows_expect("const x = 0x1e+2;\n", &.{
        .{ .column = 15, .kind = .number_exponent_sign, .line = 1 },
    });
}

test "astgen number leading zero reads where ast-check reports it" {
    try rows_expect("const x = 01;\n", &.{
        .{ .column = 11, .kind = .number_leading_zero, .line = 1 },
    });
}

test "astgen number negative zero reads where ast-check reports it" {
    try rows_expect("const x = -0;\n", &.{
        .{ .column = 12, .kind = .number_negative_zero, .line = 1 },
    });
}

test "astgen number separator repeated reads where ast-check reports it" {
    try rows_expect("const x = 1__2;\n", &.{
        .{ .column = 13, .kind = .number_separator_repeated, .line = 1 },
    });
}

test "astgen number separator trailing reads where ast-check reports it" {
    try rows_expect("const x = 1_;\n", &.{
        .{ .column = 12, .kind = .number_separator_trailing, .line = 1 },
    });
}

test "astgen opaque field reads where ast-check reports it" {
    try rows_expect(
        \\const O = opaque {
        \\    a: u8,
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .opaque_field, .line = 2 },
    });
}

test "astgen opaque layout reads where ast-check reports it" {
    try rows_expect("const O = extern opaque {};\n", &.{
        .{ .column = 11, .kind = .opaque_layout, .line = 1 },
    });
}

test "astgen packed struct field align reads where ast-check reports it" {
    try rows_expect(
        \\const S = packed struct {
        \\    a: u8 align(1),
        \\};
        \\
    , &.{
        .{ .column = 17, .kind = .packed_struct_field_align, .line = 2 },
    });
}

test "astgen packed union field align reads where ast-check reports it" {
    try rows_expect(
        \\const U = packed union {
        \\    a: u8 align(1),
        \\};
        \\
    , &.{
        .{ .column = 17, .kind = .packed_union_field_align, .line = 2 },
    });
}

test "astgen parameter name missing reads where ast-check reports it" {
    try rows_expect("fn f(u8) void {}\n", &.{
        .{ .column = 6, .kind = .parameter_name_missing, .line = 1 },
    });
}

test "astgen parameter name or type missing reads where ast-check reports it" {
    try rows_expect("fn f(x) void {}\n", &.{
        .{ .column = 6, .kind = .parameter_name_or_type_missing, .line = 1 },
    });
}

test "astgen pointer discard reads where ast-check reports it" {
    try rows_expect(
        \\fn f(o: ?u8) void {
        \\    if (o) |*_| {}
        \\}
        \\
    , &.{
        .{ .column = 13, .kind = .pointer_discard, .line = 2 },
    });
}

test "astgen primitive shadow reads where ast-check reports it" {
    try rows_expect(
        \\const S = struct {
        \\    const bool = 1;
        \\};
        \\
    , &.{
        .{ .column = 11, .kind = .primitive_shadow, .line = 2 },
    });
}

test "astgen redeclaration reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    const x = 1;
        \\    const x = 2;
        \\    _ = x;
        \\}
        \\
    , &.{
        .{ .column = 11, .kind = .{ .redeclaration = .local_constant }, .line = 3 },
    });
}

test "astgen reference ambiguous reads where ast-check reports it" {
    try rows_expect(
        \\const x = 1;
        \\const A = struct {
        \\    const x = 2;
        \\    const B = struct {
        \\        const y = x;
        \\    };
        \\};
        \\
    , &.{
        .{ .column = 19, .kind = .reference_ambiguous, .line = 5 },
    });
}

test "astgen result type unknown reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    const x = @intCast(1);
        \\    _ = x;
        \\}
        \\
    , &.{
        .{ .column = 15, .kind = .result_type_unknown, .line = 2 },
    });
}

test "astgen return defer reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    defer {
        \\        return;
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .return_defer, .line = 3 },
    });
}

test "astgen return outside function reads where ast-check reports it" {
    try rows_expect("const x = return;\n", &.{
        .{ .column = 11, .kind = .return_outside_function, .line = 1 },
    });
}

test "astgen section local reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    const x: u8 linksection(".x") = 1;
        \\    _ = x;
        \\}
        \\
    , &.{
        .{ .column = 29, .kind = .section_local, .line = 2 },
    });
}

test "astgen shadows declaration reads where ast-check reports it" {
    try rows_expect(
        \\const x = 1;
        \\fn f(x: u8) void {
        \\    _ = x;
        \\}
        \\
    , &.{
        .{ .column = 6, .kind = .{ .shadows_declaration = .function_parameter }, .line = 2 },
    });
}

test "astgen shadows outer reads where ast-check reports it" {
    try rows_expect(
        \\fn f(x: u8) void {
        \\    {
        \\        const x = 1;
        \\        _ = x;
        \\    }
        \\    _ = x;
        \\}
        \\
    , &.{
        .{
            .column = 15,
            .kind = .{
                .shadows_outer = .{
                    .category = .local_constant,
                    .previous = .function_parameter,
                },
            },
            .line = 3,
        },
    });
}

test "astgen string compare reads where ast-check reports it" {
    try rows_expect(
        \\fn f(a: []const u8) bool {
        \\    return a == "x";
        \\}
        \\
    , &.{
        .{ .column = 14, .kind = .{ .string_compare = .equal }, .line = 2 },
    });
}

test "astgen struct field comptime layout reads where ast-check reports it" {
    try rows_expect(
        \\const S = extern struct {
        \\    comptime a: u8 = 0,
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .{ .struct_field_comptime_layout = .@"extern" }, .line = 2 },
    });
}

test "astgen struct field duplicate reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    const x = .{ .a = 1, .a = 2 };
        \\    _ = x;
        \\}
        \\
    , &.{
        .{ .column = 19, .kind = .struct_field_duplicate, .line = 2 },
    });
}

test "astgen struct init array reads where ast-check reports it" {
    try rows_expect("const x = [2]u8{ .a = 1 };\n", &.{
        .{ .column = 11, .kind = .struct_init_array, .line = 1 },
    });
}

test "astgen suspend nested reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    suspend {
        \\        suspend {}
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .suspend_nested, .line = 3 },
    });
}

test "astgen suspend nosuspend reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    nosuspend {
        \\        suspend {}
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .suspend_nosuspend, .line = 3 },
    });
}

test "astgen switch else multiple reads where ast-check reports it" {
    try rows_expect(
        \\fn f(x: u8) void {
        \\    switch (x) {
        \\        else => {},
        \\        else => {},
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .switch_else_multiple, .line = 4 },
    });
}

test "astgen switch error capture reference reads where ast-check reports it" {
    try rows_expect(
        \\fn f(x: anyerror!u8) void {
        \\    if (x) |v| {
        \\        _ = v;
        \\    } else |e| switch (e) {
        \\        else => |*p| {
        \\            _ = p;
        \\        },
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 19, .kind = .switch_error_capture_reference, .line = 5 },
    });
}

test "astgen switch string reads where ast-check reports it" {
    try rows_expect(
        \\fn f(x: []const u8) void {
        \\    switch (x) {
        \\        "a" => {},
        \\        else => {},
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .switch_string, .line = 3 },
    });
}

test "astgen switch '_' error reads where ast-check reports it" {
    try rows_expect(
        \\fn f(x: anyerror!u8) void {
        \\    _ = x catch |e| switch (e) {
        \\        _ => 0,
        \\    };
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .switch_underscore_error, .line = 3 },
    });
}

test "astgen switch '_' inline reads where ast-check reports it" {
    try rows_expect(
        \\fn f(x: enum(u8) { a, _ }) void {
        \\    switch (x) {
        \\        .a => {},
        \\        inline _ => {},
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 16, .kind = .switch_underscore_inline, .line = 4 },
    });
}

test "astgen switch '_' multiple reads where ast-check reports it" {
    try rows_expect(
        \\fn f(x: enum(u8) { a, _ }) void {
        \\    switch (x) {
        \\        .a => {},
        \\        _ => {},
        \\        _ => {},
        \\    }
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .switch_underscore_multiple, .line = 5 },
    });
}

test "astgen test local reads where ast-check reports it" {
    try rows_expect(
        \\test {
        \\    const x = 1;
        \\    _ = x;
        \\    const S = struct {
        \\        test x {}
        \\    };
        \\    _ = S;
        \\}
        \\
    , &.{
        .{ .column = 14, .kind = .{ .test_local = .local_constant }, .line = 5 },
        .{ .column = 9, .kind = .{ .discard_pointless = .local_constant }, .line = 3 },
    });
}

test "astgen test name duplicate reads where ast-check reports it" {
    try rows_expect(
        \\test "a" {}
        \\test "a" {}
        \\
    , &.{
        .{ .column = 6, .kind = .test_name_duplicate, .line = 1 },
    });
}

test "astgen test name empty reads where ast-check reports it" {
    try rows_expect("test \"\" {}\n", &.{
        .{ .column = 6, .kind = .test_name_empty, .line = 1 },
    });
}

test "astgen test name null reads where ast-check reports it" {
    try rows_expect("test \"a\\x00\" {}\n", &.{
        .{ .column = 6, .kind = .test_name_null, .line = 1 },
    });
}

test "astgen test primitive reads where ast-check reports it" {
    try rows_expect("test u8 {}\n", &.{
        .{ .column = 6, .kind = .test_primitive, .line = 1 },
    });
}

test "astgen threadlocal constant reads where ast-check reports it" {
    try rows_expect("threadlocal const x: u8 = 1;\n", &.{
        .{ .column = 1, .kind = .threadlocal_constant, .line = 1 },
    });
}

test "astgen try defer reads where ast-check reports it" {
    try rows_expect(
        \\fn f() !void {
        \\    defer try g();
        \\}
        \\fn g() !void {}
        \\
    , &.{
        .{ .column = 11, .kind = .try_defer, .line = 2 },
    });
}

test "astgen try outside function reads where ast-check reports it" {
    try rows_expect(
        \\const x = try g();
        \\fn g() !u8 {
        \\    return 1;
        \\}
        \\
    , &.{
        .{ .column = 11, .kind = .try_outside_function, .line = 1 },
    });
}

test "astgen tuple backing integer reads where ast-check reports it" {
    try rows_expect(
        \\const T = struct(u8) {
        \\    u8,
        \\};
        \\
    , &.{
        .{ .column = 18, .kind = .tuple_backing_integer, .line = 1 },
    });
}

test "astgen tuple declaration reads where ast-check reports it" {
    try rows_expect(
        \\const T = struct {
        \\    u8,
        \\    const x = 1;
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .tuple_declaration, .line = 3 },
    });
}

test "astgen tuple field align reads where ast-check reports it" {
    try rows_expect(
        \\const T = struct {
        \\    u8,
        \\    a: u8 align(1),
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .tuple_field_named, .line = 3 },
    });
}

test "astgen tuple field default reads where ast-check reports it" {
    try rows_expect(
        \\const T = struct {
        \\    u8,
        \\    u8 = 1,
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .tuple_field_default, .line = 3 },
    });
}

test "astgen tuple field named reads where ast-check reports it" {
    try rows_expect(
        \\const T = struct {
        \\    u8,
        \\    a: u8,
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .tuple_field_named, .line = 3 },
    });
}

test "astgen tuple layout reads where ast-check reports it" {
    try rows_expect(
        \\const T = extern struct {
        \\    u8,
        \\};
        \\
    , &.{
        .{ .column = 18, .kind = .{ .tuple_layout = .@"extern" }, .line = 1 },
    });
}

test "astgen union enum tag layout reads where ast-check reports it" {
    try rows_expect(
        \\const U = packed union(enum) {
        \\    a: u8,
        \\};
        \\
    , &.{
        .{ .column = 24, .kind = .{ .union_enum_tag_layout = .@"packed" }, .line = 1 },
    });
}

test "astgen union enum tag layout extern reads where ast-check reports it" {
    try rows_expect(
        \\const U = extern union(u8) {
        \\    a: u8,
        \\};
        \\
    , &.{
        .{ .column = 24, .kind = .{ .union_enum_tag_layout = .@"extern" }, .line = 1 },
    });
}

test "astgen union field comptime reads where ast-check reports it" {
    try rows_expect(
        \\const U = union {
        \\    comptime a: u8,
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .union_field_comptime, .line = 2 },
    });
}

test "astgen union field name missing reads where ast-check reports it" {
    try rows_expect(
        \\const U = union {
        \\    [2]u8,
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .union_field_name_missing, .line = 2 },
    });
}

test "astgen union field type missing reads where ast-check reports it" {
    try rows_expect(
        \\const U = union {
        \\    a,
        \\};
        \\
    , &.{
        .{ .column = 5, .kind = .union_field_type_missing, .line = 2 },
    });
}

test "astgen union tag inferred required reads where ast-check reports it" {
    try rows_expect(
        \\const U = union {
        \\    a: u8 = 1,
        \\};
        \\
    , &.{
        .{ .column = 11, .kind = .union_tag_type_missing, .line = 1 },
    });
}

test "astgen union tag type missing reads where ast-check reports it" {
    try rows_expect(
        \\const U = union(enum) {
        \\    a: u8 = 1,
        \\};
        \\
    , &.{
        .{ .column = 11, .kind = .union_tag_type_missing, .line = 1 },
    });
}

test "astgen unreachable code reads where ast-check reports it" {
    try rows_expect(
        \\fn f() void {
        \\    return;
        \\    const x = 1;
        \\    _ = x;
        \\}
        \\
    , &.{
        .{ .column = 5, .kind = .unreachable_code, .line = 3 },
        .{ .column = 7, .kind = .unreachable_code, .line = 4 },
    });
}

test "astgen variable type infer reads where ast-check reports it" {
    try rows_expect("extern var x;\n", &.{
        .{ .column = 8, .kind = .variable_type_infer, .line = 1 },
    });
}

test "astgen variable uninitialized reads where ast-check reports it" {
    try rows_expect("var x: u8;\n", &.{
        .{ .column = 1, .kind = .variable_uninitialized, .line = 1 },
    });
}

test "astgen an unused variable in a comptime block reads at the name" {
    try rows_expect(
        \\comptime {
        \\    var x: u8 = 0;
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .{ .local_unused = .local_variable }, .line = 2 },
    });
}

test "astgen an unused variable in a nested comptime block reads at the name" {
    try rows_expect(
        \\const S = struct {
        \\    comptime {
        \\        _ = 1;
        \\        var x: u8 = 0;
        \\    }
        \\};
        \\
    , &.{
        .{ .column = 13, .kind = .{ .local_unused = .local_variable }, .line = 4 },
    });
}

test "astgen an unused variable after a call in a comptime block reads at the name" {
    try rows_expect(
        \\comptime {
        \\    assert(1 == 1);
        \\    var x: u8 = 0;
        \\}
        \\fn assert(ok: bool) void {
        \\    _ = ok;
        \\}
        \\
    , &.{
        .{ .column = 9, .kind = .{ .local_unused = .local_variable }, .line = 3 },
    });
}

test "zongen accepts every valid zon expression" {
    const valid = [_][]const u8{
        "true",
        "false",
        "null",
        "inf",
        "-inf",
        "nan",
        "0",
        "-33",
        "-0.0",
        "-0x0.0p0",
        "36893488147419103232",
        "' '",
        "\"hello\\x00\"",
        "\\\\line one\n\\\\line two\n",
        ".enum_value",
        ".@\"escaped name\"",
        ".{}",
        ".{ 'a', 'b', 'c' }",
        ".{ .x = 1.5, .y = .{ .x = -2, .z = nan } }",
    };

    for (valid) |source| try zon_rows_expect(source, &.{});
}

test "zongen reports disallowed operators and expressions where ast-check does" {
    try zon_rows_expect("1 + 2", &.{.{ .column = 3, .kind = .zon_operator, .line = 1 }});
    try zon_rows_expect("!true", &.{.{ .column = 1, .kind = .zon_operator, .line = 1 }});
    try zon_rows_expect("~1", &.{.{ .column = 1, .kind = .zon_operator, .line = 1 }});
    try zon_rows_expect("-%1", &.{.{ .column = 1, .kind = .zon_operator, .line = 1 }});
    try zon_rows_expect(".{ .v = &.{ 1 } }", &.{.{ .column = 9, .kind = .zon_pointer, .line = 1 }});
    try zon_rows_expect("a.*", &.{.{ .column = 2, .kind = .zon_pointer, .line = 1 }});
    try zon_rows_expect("a.?", &.{.{ .column = 2, .kind = .zon_optional, .line = 1 }});
    try zon_rows_expect("a. ?", &.{.{ .column = 2, .kind = .zon_optional, .line = 1 }});
    try zon_rows_expect("a.b", &.{.{ .column = 2, .kind = .zon_field_access, .line = 1 }});
    try zon_rows_expect("a[0]", &.{.{ .column = 2, .kind = .zon_array_access, .line = 1 }});
    try zon_rows_expect("a[0..1]", &.{.{ .column = 2, .kind = .zon_slice, .line = 1 }});
    try zon_rows_expect("error.Foo", &.{.{ .column = 1, .kind = .zon_error, .line = 1 }});
    try zon_rows_expect("@as(u8, 1)", &.{.{ .column = 1, .kind = .zon_builtin_call, .line = 1 }});
    try zon_rows_expect("comptime 1", &.{.{ .column = 1, .kind = .zon_comptime, .line = 1 }});
    try zon_rows_expect("asm volatile (\"nop\")", &.{
        .{ .column = 1, .kind = .zon_asm, .line = 1 },
    });
}

test "zongen reports types, control flow, and blocks where ast-check does" {
    try zon_rows_expect(".{ .foo = struct {} }", &.{
        .{ .column = 11, .kind = .zon_type, .line = 1 },
    });
    try zon_rows_expect("packed struct {}", &.{.{ .column = 8, .kind = .zon_type, .line = 1 }});
    try zon_rows_expect("[3]i32{ 1, 2, 3 }", &.{.{ .column = 1, .kind = .zon_type, .line = 1 }});
    try zon_rows_expect("fn foo() void {}", &.{.{ .column = 1, .kind = .zon_type, .line = 1 }});
    try zon_rows_expect("Vec2{ .x = 1.0 }", &.{.{ .column = 1, .kind = .zon_type, .line = 1 }});
    try zon_rows_expect("a.B{ .x = 1 }", &.{.{ .column = 2, .kind = .zon_type, .line = 1 }});
    try zon_rows_expect("E!u8", &.{.{ .column = 2, .kind = .zon_type, .line = 1 }});
    try zon_rows_expect("foo(1)", &.{.{ .column = 4, .kind = .zon_control_flow, .line = 1 }});
    try zon_rows_expect("null orelse 1", &.{
        .{ .column = 6, .kind = .zon_control_flow, .line = 1 },
    });
    try zon_rows_expect("blk: while (true) break :blk 1", &.{
        .{ .column = 6, .kind = .zon_control_flow, .line = 1 },
    });
    try zon_rows_expect("blk: switch (1) { else => break :blk 1 }", &.{
        .{ .column = 1, .kind = .zon_control_flow, .line = 1 },
    });
    try zon_rows_expect(".{ .foo = {} }", &.{.{ .column = 11, .kind = .zon_void, .line = 1 }});
    try zon_rows_expect("blk: {}", &.{.{ .column = 6, .kind = .zon_void, .line = 1 }});
    try zon_rows_expect("{ 1; }", &.{.{ .column = 1, .kind = .zon_block, .line = 1 }});
}

test "zongen reports literal, negation, grouping, and identifier errors" {
    try zon_rows_expect("0012", &.{.{ .column = 1, .kind = .number_leading_zero, .line = 1 }});
    try zon_rows_expect("368934881474191032a32", &.{
        .{ .column = 19, .kind = .number_digit_invalid, .line = 1 },
    });
    try zon_rows_expect("-0", &.{.{ .column = 2, .kind = .number_negative_zero, .line = 1 }});
    try zon_rows_expect("-0x0", &.{.{ .column = 2, .kind = .number_negative_zero, .line = 1 }});
    try zon_rows_expect("--1", &.{.{ .column = 1, .kind = .zon_negation, .line = 1 }});
    try zon_rows_expect("--1.0", &.{.{ .column = 1, .kind = .zon_negation, .line = 1 }});
    try zon_rows_expect("-'a'", &.{.{ .column = 1, .kind = .zon_negation, .line = 1 }});
    try zon_rows_expect("-nan", &.{.{ .column = 1, .kind = .zon_negation, .line = 1 }});
    try zon_rows_expect("-@\"inf\"", &.{.{ .column = 1, .kind = .zon_negation, .line = 1 }});
    try zon_rows_expect("'\\a'", &.{.{ .column = 3, .kind = .literal_escape_invalid, .line = 1 }});
    try zon_rows_expect("\"\\\"\\a\\\"\"", &.{
        .{ .column = 5, .kind = .literal_escape_invalid, .line = 1 },
    });
    try zon_rows_expect(".{ .value = truefalse }", &.{
        .{ .column = 13, .kind = .zon_identifier, .line = 1 },
    });
    try zon_rows_expect("@\"true\"", &.{.{ .column = 1, .kind = .zon_identifier, .line = 1 }});
    try zon_rows_expect(".@\"\\x00\"", &.{.{ .column = 2, .kind = .identifier_null, .line = 1 }});
    try zon_rows_expect(".@\"\"", &.{.{ .column = 2, .kind = .identifier_empty, .line = 1 }});
    try zon_rows_expect("(0012)", &.{
        .{ .column = 1, .kind = .zon_grouping, .line = 1 },
        .{ .column = 2, .kind = .number_leading_zero, .line = 1 },
    });
}

test "zongen reports duplicate struct fields per struct with escaped equivalence" {
    try zon_rows_expect(".{ .a = 0012, .a = 0034 }", &.{
        .{ .column = 9, .kind = .number_leading_zero, .line = 1 },
        .{ .column = 5, .kind = .struct_field_duplicate, .line = 1 },
        .{ .column = 20, .kind = .number_leading_zero, .line = 1 },
    });

    try zon_rows_expect(".{ .@\"a\" = 1, .@\"\\x61\" = 2, .a = 3 }", &.{
        .{ .column = 5, .kind = .struct_field_duplicate, .line = 1 },
    });

    try zon_rows_expect(
        ".{ .a = .{ .a = 1, .b = 2 }, .b = .{ .b = 3, .b = 4 }, .a = 5 }",
        &.{
            .{ .column = 39, .kind = .struct_field_duplicate, .line = 1 },
            .{ .column = 5, .kind = .struct_field_duplicate, .line = 1 },
        },
    );

    try zon_rows_expect(".{ .@\"\" = 0012, .b = 0034 }", &.{
        .{ .column = 5, .kind = .identifier_empty, .line = 1 },
        .{ .column = 11, .kind = .number_leading_zero, .line = 1 },
        .{ .column = 22, .kind = .number_leading_zero, .line = 1 },
    });
}

test "zongen reports table full when errors outgrow capacity" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, ".{ ");

    for (0..error_count_max_default + 1) |_| {
        try source.appendSlice(gpa, "0012, ");
    }

    try source.appendSlice(gpa, "}\n");

    var fixture: Fixture = undefined;

    try fixture.init(gpa, fixture_token_count_limit);
    defer fixture.deinit();

    try std.testing.expectEqual(.errors_full, try fixture.zon_completion_of(source.items));
    try std.testing.expectEqual(error_count_max_default, fixture.errors.count());
}

test "astgen comptime tuple field with function type matches ast-check" {
    try rows_expect(
        \\fn f(_: u8) void {}
        \\const S = struct { comptime fn (u8) void = f };
        \\
    , &.{});

    try rows_expect("const S = struct { comptime fn (u8) void };\n", &.{
        .{ .column = 20, .kind = .comptime_field_default_missing, .line = 1 },
    });

    try rows_expect(
        \\fn f(_: u8) void {}
        \\const S = opaque { comptime fn (u8) void = f };
        \\
    , &.{
        .{ .column = 29, .kind = .opaque_field, .line = 2 },
    });
}

test "astgen unreachable code after address-of diverging and noreturn local" {
    try rows_expect("fn f() void { const x = &return; _ = x; }\n", &.{
        .{ .column = 15, .kind = .unreachable_code, .line = 1 },
    });

    try rows_expect("fn f() void { return &return; }\n", &.{
        .{ .column = 15, .kind = .unreachable_code, .line = 1 },
    });

    try rows_expect("fn f() void { &return; const x = 1; _ = x; }\n", &.{
        .{ .column = 24, .kind = .unreachable_code, .line = 1 },
        .{ .column = 39, .kind = .unreachable_code, .line = 1 },
    });

    try rows_expect("fn f() void { var x: u8 = &unreachable; _ = x; }\n", &.{
        .{ .column = 15, .kind = .unreachable_code, .line = 1 },
        .{ .column = 19, .kind = .local_never_mutated, .line = 1 },
    });

    try rows_expect("fn f(a: anytype) void { _ = &unreachable == a; }\n", &.{
        .{ .column = 42, .kind = .unreachable_code, .line = 1 },
    });

    try rows_expect("fn f() void { const z = return; _ = z + 1; }\n", &.{
        .{ .column = 15, .kind = .unreachable_code, .line = 1 },
        .{ .column = 39, .kind = .unreachable_code, .line = 1 },
    });

    try rows_expect("fn f() void { const z = return; return z; }\n", &.{
        .{ .column = 15, .kind = .unreachable_code, .line = 1 },
        .{ .column = 33, .kind = .unreachable_code, .line = 1 },
    });

    try rows_expect("fn f() void { const z = return; const x = z; _ = x; }\n", &.{
        .{ .column = 15, .kind = .unreachable_code, .line = 1 },
        .{ .column = 33, .kind = .unreachable_code, .line = 1 },
    });

    try rows_expect("fn f() void { const z = return; const x = &z; _ = x; }\n", &.{
        .{ .column = 15, .kind = .unreachable_code, .line = 1 },
    });
}

test "astgen duplicate test names with null bytes report null byte errors" {
    try rows_expect("test \"a\\x00\" {} test \"a\\x00\" {}\n", &.{
        .{ .column = 6, .kind = .test_name_null, .line = 1 },
        .{ .column = 22, .kind = .test_name_null, .line = 1 },
    });

    try rows_expect("test \"a\\x00\" {} test \"b\" {} test \"b\" {}\n", &.{
        .{ .column = 22, .kind = .test_name_duplicate, .line = 1 },
    });

    try rows_expect("test \"\" {} test \"\" {}\n", &.{
        .{ .column = 6, .kind = .test_name_duplicate, .line = 1 },
    });
}

test "astgen errors on a labeled switch point at the label" {
    try rows_expect(
        "fn f(a: u8) void { return; lbl: switch (a) { 0 => continue :lbl 1, else => {} } }\n",
        &.{
            .{ .column = 28, .kind = .unreachable_code, .line = 1 },
        },
    );

    try rows_expect("const x = @import(lbl: switch (0) { else => \"a\" });\n", &.{
        .{ .column = 19, .kind = .import_operand, .line = 1 },
    });
}

test "astgen comptime inside pointer and array types reports only redundant comptime" {
    try rows_expect("fn f() void { _ = *comptime \"s\" == 0; }\n", &.{
        .{ .column = 20, .kind = .comptime_redundant, .line = 1 },
    });

    try rows_expect("fn f() void { const a = [_]comptime u8{ 1, 2 }; _ = a; }\n", &.{
        .{ .column = 28, .kind = .comptime_redundant, .line = 1 },
    });
}

test "astgen and zongen reject char literals with truncated utf-8 without panicking" {
    try rows_expect("const c = '\xf0\x9f';\n", &.{
        .{ .column = 12, .kind = .literal_unicode_codepoint_invalid, .line = 1 },
    });

    try rows_expect("const c = '\xc3';\n", &.{
        .{ .column = 12, .kind = .literal_unicode_codepoint_invalid, .line = 1 },
    });

    try zon_rows_expect("'\xf0\x9f'", &.{
        .{ .column = 2, .kind = .literal_unicode_codepoint_invalid, .line = 1 },
    });

    try zon_rows_expect("'\xc3'", &.{
        .{ .column = 2, .kind = .literal_unicode_codepoint_invalid, .line = 1 },
    });
}

test "astgen separates a statement after else comptime block from the if" {
    try rows_expect("fn f(a: bool) void { if (a) {} else comptime {} _ = .{}; }\n", &.{});
    try rows_expect("fn f(a: bool, b: bool) void { if (a) {} else comptime {} _ = !b; }\n", &.{});
    try rows_expect(
        "fn f(a: bool, b: anytype) void { if (a) {} else comptime {} (b).run(); }\n",
        &.{},
    );
}

test "astgen reports a for loop missing a capture at end of file without panicking" {
    try rows_expect("const a = .{1};\nconst b = .{2};\nconst x = for (a, b) |y| y;", &.{
        .{ .column = 28, .kind = .for_capture_extra, .line = 3 },
    });
}

test "astgen places an extra for capture at the end of the file like std.zig.AstGen" {
    const head = "const a = .{1};\nconst b = .{2};\n";
    const cases = [_][:0]const u8{
        head ++ "const x = for (a, b) |y| y;",
        head ++ "const x = for (a, b) |y| y;\n",
        head ++ "const x = for (a, b) |y| y;\n\n\n",
        head ++ "const x = for (a, b) |y| y; // end",
        head ++ "const x = for (a, b) |y| y;\n// end\n",
        head ++ "const x = for (a, b, a) |*y, z| y;\n",
        head ++ "const x = for (a, b) |y| y;\nconst z = 1;\n",
        head ++ "const x = for (a, b) |y| y else 1;\n",
    };

    for (cases) |source| try oracle_matches(source, false);
}

test "astgen destructured var accepts align and rejects addrspace or linksection" {
    try rows_expect(
        "test { var a: u8 align(4), var b = .{ 1, 2 }; _ = &a; _ = &b; }\n",
        &.{},
    );
    try rows_expect(
        "test { var a align(4), var b = .{ 1, 2 }; _ = &a; _ = &b; }\n",
        &.{},
    );
    try rows_expect(
        "test { var a, var b: u8 align(4) = .{ 1, 2 }; _ = &a; _ = &b; }\n",
        &.{},
    );
    try rows_expect(
        "test { const a: u8 align(4), const b align(8) = .{ 1, 2 }; _ = a; _ = b; }\n",
        &.{},
    );
    try rows_expect(
        "test { comptime var a: u8 align(4), var b = .{ 1, 2 }; _ = &a; _ = &b; }\n",
        &.{},
    );
    try rows_expect(
        "test { comptime { var a: u8 align(4), var b = .{ 1, 2 }; _ = &a; _ = &b; } }\n",
        &.{},
    );

    try rows_expect(
        "test { var a: u8 addrspace(.generic), var b = .{ 1, 2 }; _ = &a; _ = &b; }\n",
        &.{.{ .column = 29, .kind = .address_space_local, .line = 1 }},
    );
    try rows_expect(
        "test { var a: u8 linksection(\"x\"), var b = .{ 1, 2 }; _ = &a; _ = &b; }\n",
        &.{.{ .column = 30, .kind = .section_local, .line = 1 }},
    );
    try rows_expect(
        "test { var a addrspace(.generic), var b = .{ 1, 2 }; _ = &a; _ = &b; }\n",
        &.{.{ .column = 25, .kind = .address_space_local, .line = 1 }},
    );
    try rows_expect(
        "test { var a, var b linksection(\"x\") = .{ 1, 2 }; _ = &a; _ = &b; }\n",
        &.{.{ .column = 33, .kind = .section_local, .line = 1 }},
    );
}

fn capture_locals_source(
    gpa: std.mem.Allocator,
    source: *std.ArrayList(u8),
    count: u32,
    init_clause: []const u8,
    nested: bool,
) !void {
    assert(count > 0);
    assert(init_clause.len > 0);

    source.clearRetainingCapacity();

    try source.appendSlice(gpa, "fn f() void {\n");

    for (0..count) |index| {
        try source.print(gpa, "const a{d}{s};\n", .{ index, init_clause });
    }

    if (nested) {
        try source.appendSlice(gpa, "_ = struct { const I = struct { comptime {\n");
    } else {
        try source.appendSlice(gpa, "_ = struct { comptime {\n");
    }

    for (0..count) |index| {
        try source.print(gpa, "_=a{d};\n", .{index});
    }

    if (nested) {
        try source.appendSlice(gpa, "} }; };\n}\n");
    } else {
        try source.appendSlice(gpa, "} };\n}\n");
    }
}

test "astgen namespace capture limit enforces 65536 captures across namespaces" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var fixture: Fixture = undefined;

    try fixture.init(gpa, fixture_token_count_limit);
    defer fixture.deinit();

    try capture_locals_source(gpa, &source, 65536, "=2", false);
    try std.testing.expectEqual(.complete, try fixture.completion_of(source.items));
    try fixture.rows_compare(source.items, &.{});

    try capture_locals_source(gpa, &source, 65537, "=2", false);
    try std.testing.expectEqual(.complete, try fixture.completion_of(source.items));
    try fixture.rows_compare(source.items, &.{
        .{ .column = 5, .kind = .namespace_capture_count, .line = 65539 },
    });

    const local_notes = fixture.errors.const_slice()[0].notes_of(fixture.notes.const_slice());

    try std.testing.expectEqual(2, local_notes.len);
    try std.testing.expectEqual(NoteKind.captured_value_here, local_notes[0].kind);
    try std.testing.expectEqualStrings("a65536", local_notes[0].span.text(source.items));
    try std.testing.expectEqual(NoteKind.value_used_here, local_notes[1].kind);
    try std.testing.expectEqualStrings("a65536", local_notes[1].span.text(source.items));

    try capture_locals_source(gpa, &source, 65537, "=2", true);
    try std.testing.expectEqual(.complete, try fixture.completion_of(source.items));
    try fixture.rows_compare(source.items, &.{
        .{ .column = 5, .kind = .namespace_capture_count, .line = 65539 },
    });

    try capture_locals_source(gpa, &source, 65537, ":u32=0", false);
    try std.testing.expectEqual(.complete, try fixture.completion_of(source.items));
    try fixture.rows_compare(source.items, &.{
        .{ .column = 5, .kind = .namespace_capture_count, .line = 65539 },
    });

    try capture_locals_source(gpa, &source, 65537, "=u7", false);
    try std.testing.expectEqual(.complete, try fixture.completion_of(source.items));
    try fixture.rows_compare(source.items, &.{
        .{ .column = 5, .kind = .namespace_capture_count, .line = 65539 },
    });

    try capture_locals_source(gpa, &source, 65537, ":u8=undefined", false);
    try std.testing.expectEqual(.complete, try fixture.completion_of(source.items));
    try fixture.rows_compare(source.items, &.{
        .{ .column = 5, .kind = .namespace_capture_count, .line = 65539 },
    });
}

test "astgen namespace capture limit counts an alias of a captured local once" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var fixture: Fixture = undefined;

    try fixture.init(gpa, fixture_token_count_limit);
    defer fixture.deinit();

    const Alias = struct { alias: []const u8, counted: bool };
    const rows = [_]Alias{
        .{ .alias = "const z=a0;", .counted = false },
        .{ .alias = "const z=(a0);", .counted = false },
        .{ .alias = "const y=a0;const z=y;", .counted = false },
        .{ .alias = "const z:u32=a0;", .counted = true },
        .{ .alias = "const z=nosuspend a0;", .counted = false },
        .{ .alias = "const z=blk:{break :blk a0;};", .counted = true },
        .{ .alias = "const z=a0+0;", .counted = true },
        .{ .alias = "const z=1;", .counted = false },
    };

    for (rows) |row| {
        source.clearRetainingCapacity();
        try source.appendSlice(gpa, "fn f() void {\n");

        for (0..65536) |index| try source.print(gpa, "const a{d}=2;\n", .{index});

        try source.print(gpa, "{s}\n_=struct{{comptime{{\n", .{row.alias});

        for (0..65536) |index| try source.print(gpa, "_=a{d};\n", .{index});

        try source.appendSlice(gpa, "_=z+0;\n}};\n}\n");
        try std.testing.expectEqual(.complete, try fixture.completion_of(source.items));

        const errors = fixture.errors.const_slice();
        const limited = errors.len > 0 and errors[0].kind == .namespace_capture_count;

        try std.testing.expectEqual(row.counted, limited);
    }
}

test "astgen static constant refs need no namespace capture tunnel" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var fixture: Fixture = undefined;

    try fixture.init(gpa, fixture_token_count_limit);
    defer fixture.deinit();

    const clauses = [_][]const u8{
        "=0",
        "=1",
        "=-1",
        "=true",
        "=false",
        "=null",
        "=undefined",
        "=u8",
        "=.{}",
        "={}",
        ":u8=0",
        ":usize=undefined",
        ":void={}",
    };

    for (clauses) |clause| {
        try capture_locals_source(gpa, &source, 65537, clause, false);
        try std.testing.expectEqual(.complete, try fixture.completion_of(source.items));
        try fixture.rows_compare(source.items, &.{});
    }
}

test "astgen namespace capture limit distinguishes value vs ref and generic scopes" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var fixture: Fixture = undefined;

    try fixture.init(gpa, fixture_token_count_limit);
    defer fixture.deinit();

    try source.appendSlice(gpa, "fn f() void {\n");

    for (0..32769) |index| {
        try source.print(gpa, "comptime var a{d}:u8=0;\n", .{index});
    }

    try source.appendSlice(gpa, "_ = struct { comptime {\n");

    for (0..32769) |index| {
        try source.print(gpa, "_=&a{d};_=a{d}+0;\n", .{ index, index });
    }

    try source.appendSlice(gpa, "} };\n_ = &a32768;\n}\n");
    try std.testing.expectEqual(.complete, try fixture.completion_of(source.items));
    try fixture.rows_compare(source.items, &.{
        .{ .column = 5, .kind = .namespace_capture_count, .line = 32771 },
    });

    source.clearRetainingCapacity();

    for (0..65537) |index| try source.print(gpa, "const a{d}=2;\n", .{index});

    try source.appendSlice(gpa, "const S = struct { comptime {\n");

    for (0..65537) |index| try source.print(gpa, "_=a{d};\n", .{index});

    try source.appendSlice(gpa, "} };\n");
    try std.testing.expectEqual(.complete, try fixture.completion_of(source.items));
    try fixture.rows_compare(source.items, &.{});

    source.clearRetainingCapacity();
    try source.appendSlice(gpa, "fn f() void {\n_ = struct {\n");

    for (0..65537) |index| try source.print(gpa, "const a{d}=2;\n", .{index});

    try source.appendSlice(gpa, "const I = struct { comptime {\n");

    for (0..65537) |index| try source.print(gpa, "_=a{d};\n", .{index});

    try source.appendSlice(gpa, "} };\n};\n}\n");
    try std.testing.expectEqual(.complete, try fixture.completion_of(source.items));
    try fixture.rows_compare(source.items, &.{
        .{ .column = 11, .kind = .namespace_capture_count, .line = 65540 },
    });

    const declaration_notes = fixture.errors.const_slice()[0].notes_of(fixture.notes.const_slice());

    try std.testing.expectEqual(2, declaration_notes.len);
    try std.testing.expectEqual(NoteKind.captured_value_here, declaration_notes[0].kind);
    try std.testing.expectEqualStrings(
        "const a65536=2",
        declaration_notes[0].span.text(source.items),
    );
    try std.testing.expectEqual(NoteKind.value_used_here, declaration_notes[1].kind);
    try std.testing.expectEqualStrings("a65536", declaration_notes[1].span.text(source.items));
}

test "astgen noreturn local does not diverge in typed, pointer, discard, or destructure" {
    const single = [_]Row{.{ .column = 5, .kind = .unreachable_code, .line = 2 }};

    try rows_expect(
        "fn f() void {\n    const a = return;\n    const b: u8 = a;\n    _ = b;\n}\n",
        &single,
    );
    try rows_expect(
        "fn f() void {\n    const a = return;\n    var b: u8 = a;\n    _ = &b;\n}\n",
        &single,
    );
    try rows_expect(
        "fn f() void {\n    const a = return;\n    var b = a;\n    _ = &b;\n}\n",
        &single,
    );
    try rows_expect(
        "fn f() void {\n    const a = return;\n    const b align(4) = a;\n    _ = b;\n}\n",
        &single,
    );
    try rows_expect(
        "fn f() void {\n    const a align(4) = return;\n    _ = a + 1;\n}\n",
        &single,
    );
    try rows_expect(
        "fn f() void {\n" ++
            "    const a = return;\n" ++
            "    const b, const c = a;\n" ++
            "    _ = b;\n" ++
            "    _ = c;\n" ++
            "}\n",
        &single,
    );
    try rows_expect("fn f() void {\n    const a = return;\n    _ = a;\n}\n", &single);
}

test "astgen noreturn local does not diverge under @as, blocks, calls, or initializers" {
    const single = [_]Row{.{ .column = 5, .kind = .unreachable_code, .line = 2 }};
    const single_line_three = [_]Row{.{ .column = 5, .kind = .unreachable_code, .line = 3 }};

    try rows_expect("fn f() void {\n    const a = return;\n    _ = @as(u8, a);\n}\n", &single);
    try rows_expect("fn f() void {\n    const a = return;\n    _ = @as(u8, a) + 1;\n}\n", &single);
    try rows_expect("fn f() u8 {\n    const a = return 0;\n    return @as(u8, a);\n}\n", &single);
    try rows_expect(
        "fn f() void {\n    const a = return;\n    _ = blk: { break :blk a; };\n}\n",
        &single,
    );
    try rows_expect(
        "fn f() void {\n" ++
            "    const a = return;\n" ++
            "    const b: u8 = blk: { break :blk a; };\n" ++
            "    _ = b;\n" ++
            "}\n",
        &single,
    );
    try rows_expect(
        "fn f() u8 {\n    const a = return 0;\n    return blk: { break :blk a; };\n}\n",
        &single,
    );
    try rows_expect(
        "fn f2(x: u8) void { _ = x; }\n" ++
            "fn f() void {\n" ++
            "    const a = return;\n" ++
            "    f2(@as(u8, a));\n" ++
            "}\n",
        &single_line_three,
    );
    try rows_expect(
        "fn f() void {\n    const a = return;\n    _ = .{ .x = @as(u8, a) };\n}\n",
        &single,
    );
    try rows_expect(
        "const U = union(enum) { x: u8 };\n" ++
            "fn f() void {\n" ++
            "    const a = return;\n" ++
            "    _ = @unionInit(U, \"x\", a);\n" ++
            "}\n",
        &single_line_three,
    );
}

test "astgen noreturn local divergence matches ast-check across inits and branches" {
    const single = [_]Row{.{ .column = 5, .kind = .unreachable_code, .line = 2 }};

    try rows_expect(
        "fn f() void {\n    const a = unreachable;\n    const b: u8 = a;\n    _ = b;\n}\n",
        &single,
    );
    try rows_expect(
        "fn f() void {\n    const a = @panic(\"x\");\n    const b: u8 = a;\n    _ = b;\n}\n",
        &single,
    );
    try rows_expect(
        "fn f() void {\n    const a = @compileError(\"x\");\n    const b: u8 = a;\n    _ = b;\n}\n",
        &single,
    );

    try rows_expect(
        "fn f() void {\n" ++
            "    const a = return;\n" ++
            "    var b = blk: { break :blk a; };\n" ++
            "    _ = &b;\n" ++
            "}\n",
        &.{
            .{ .column = 5, .kind = .unreachable_code, .line = 2 },
            .{ .column = 20, .kind = .unreachable_code, .line = 3 },
        },
    );
    try rows_expect(
        "fn f(x: u8) void {\n" ++
            "    const a = return;\n" ++
            "    sw: switch (x) { 0 => continue :sw a, else => {} }\n" ++
            "}\n",
        &.{
            .{ .column = 5, .kind = .unreachable_code, .line = 2 },
            .{ .column = 27, .kind = .unreachable_code, .line = 3 },
        },
    );
    try rows_expect(
        "fn f() void {\n    _ = @as(u8, return) + 1;\n}\n",
        &.{
            .{ .column = 9, .kind = .unreachable_code, .line = 2 },
            .{ .column = 25, .kind = .unreachable_code, .line = 2 },
        },
    );
}

test "astgen noreturn locals follow the last instruction of the scope like std.zig.AstGen" {
    const initializers = [_][]const u8{
        "unreachable",
        "return",
        "@panic(\"\")",
        "@trap()",
        "@compileError(\"\")",
    };
    const uses = [_][]const u8{
        "_ = (a catch 1)[0];",
        "_ = (try a).b;",
        "_ = (a orelse 1).b;",
        "_ = @field(b: { break :b a; }, \"b\");",
        "_ = (return) + @as(u8, a);",
        "_ = (return) ++ @as(u8, a);",
        "_ = @TypeOf(return, @as(u8, a), x);",
        "_ = .{ @as(u8, return), @as(u8, a) };",
        "_ = @memset(return, @as(u8, a));",
        "_ = @min(return, @as(u8, a));",
        "_ = @atomicLoad(u8, return, @as(u8, a));",
        "_ = @unionInit(u8, \"b\", a);",
        "_ = @as(u8, @splat(@as(u8, a)));",
        "_ = x[return..@as(u8, a)];",
        "_ = x[0..return :@as(u8, a)];",
        "_ = x[return..][0..@as(u8, a)];",
        "_ = x[return..][1..@as(u8, a)];",
        "const y = (s: switch (x) { 1 => 1, 2 => continue :s 3, else => break :s a }); _ = y;",
        "_ = nosuspend (return) + @as(u8, a);",
        "comptime { _ = (return) + @as(u8, a); }",
        "const y: T = .{}; _ = y;",
        "const y: T = b: { break :b .{ .b = a }; }; _ = y;",
    };
    var buffer: [512]u8 = undefined;

    for (initializers) |initializer| {
        for (uses) |use| {
            const source = try std.mem.printSentinel(
                &buffer,
                "fn f(x: T) T {{\n    const a = {s};\n    {s}\n}}\n",
                .{ initializer, use },
                0,
            );

            try oracle_matches(source, false);
        }
    }
}

test "astgen noreturn local in a runtime comptime operand does not diverge" {
    const single = [_]Row{.{ .column = 5, .kind = .unreachable_code, .line = 2 }};

    try rows_expect("fn f() void {\n    const a = unreachable;\n    _ = a!u8;\n}\n", &single);
    try rows_expect("fn f() void {\n    const a = unreachable;\n    _ = error{A}!a;\n}\n", &single);
    try rows_expect(
        "fn f() void {\n    const a = unreachable;\n    _ = a || error{B};\n}\n",
        &single,
    );
    try rows_expect("fn f() void {\n    const a = unreachable;\n    _ = [a]u8;\n}\n", &single);
    try rows_expect("fn f() void {\n    const a = unreachable;\n    _ = [2:a]u8;\n}\n", &single);
    try rows_expect(
        "fn f() void {\n" ++
            "    const a = unreachable;\n" ++
            "    const b: [a]u8 = undefined;\n" ++
            "    _ = b;\n" ++
            "}\n",
        &single,
    );
    try rows_expect("fn f() void {\n    const a = unreachable;\n    _ = [a]u8{1};\n}\n", &single);
    try rows_expect(
        "fn f() void {\n    const a = unreachable;\n    comptime var b = a;\n    _ = &b;\n}\n",
        &single,
    );
    try rows_expect("fn f() void {\n    const a = @trap();\n    _ = [a]u8;\n}\n", &single);

    try rows_expect(
        "fn f() void {\n" ++
            "    comptime {\n" ++
            "        const a = unreachable;\n" ++
            "        _ = [a]u8;\n" ++
            "    }\n" ++
            "}\n",
        &.{
            .{ .column = 9, .kind = .unreachable_code, .line = 3 },
            .{ .column = 13, .kind = .unreachable_code, .line = 4 },
        },
    );
    try rows_expect(
        "fn f() void {\n" ++
            "    comptime {\n" ++
            "        const a = unreachable;\n" ++
            "        _ = a!u8;\n" ++
            "    }\n" ++
            "}\n",
        &.{
            .{ .column = 9, .kind = .unreachable_code, .line = 3 },
            .{ .column = 14, .kind = .unreachable_code, .line = 4 },
        },
    );
}

test "astgen nosuspend marker scoping matches AstGen sub-blocks in control flow" {
    try rows_expect(
        "fn f(o: ?u8) void {\n    _ = nosuspend (nosuspend o) orelse nosuspend 1;\n}\n",
        &.{.{ .column = 20, .kind = .nosuspend_redundant, .line = 2 }},
    );
    try rows_expect(
        "fn f(e: anyerror!u8) void {\n    _ = nosuspend (nosuspend e) catch nosuspend 1;\n}\n",
        &.{.{ .column = 20, .kind = .nosuspend_redundant, .line = 2 }},
    );
    try rows_expect(
        "fn f(c: bool) void {\n" ++
            "    _ = nosuspend switch (c) { true => nosuspend 1, false => nosuspend 2 };\n" ++
            "}\n",
        &.{.{ .column = 40, .kind = .nosuspend_redundant, .line = 2 }},
    );
    try rows_expect(
        "fn f(c: u8) void {\n" ++
            "    _ = nosuspend switch (c) { nosuspend 1 => nosuspend 2, else => nosuspend 3 };\n" ++
            "}\n",
        &.{.{ .column = 32, .kind = .nosuspend_redundant, .line = 2 }},
    );
    try rows_expect(
        "fn f(e: anyerror!u8) void {\n" ++
            "    _ = nosuspend e catch |err| switch (err) {\n" ++
            "        error.A => nosuspend 1,\n" ++
            "        else => nosuspend 2,\n" ++
            "    };\n" ++
            "}\n",
        &.{.{ .column = 20, .kind = .nosuspend_redundant, .line = 3 }},
    );
    try rows_expect(
        "fn f(c: bool) void {\n" ++
            "    _ = nosuspend sw: switch (c) { true => nosuspend 1, false => nosuspend 2 };\n" ++
            "}\n",
        &.{
            .{ .column = 44, .kind = .nosuspend_redundant, .line = 2 },
            .{ .column = 19, .kind = .label_switch_unused, .line = 2 },
        },
    );
    try rows_expect(
        "fn f(c: bool) void {\n" ++
            "    _ = nosuspend switch (c) {\n" ++
            "        inline true => nosuspend 1,\n" ++
            "        false => nosuspend 2,\n" ++
            "    };\n" ++
            "}\n",
        &.{.{ .column = 24, .kind = .nosuspend_redundant, .line = 3 }},
    );
    try rows_expect(
        "fn f(e: anyerror!u8) void {\n" ++
            "    _ = nosuspend if (e) |v| nosuspend v else |err| switch (err) {\n" ++
            "        else => nosuspend 1,\n" ++
            "    };\n" ++
            "}\n",
        &.{.{ .column = 30, .kind = .nosuspend_redundant, .line = 2 }},
    );
}

test "astgen nosuspend marker scoping matches AstGen in fn types and TypeOf" {
    try rows_expect(
        "fn f() void {\n" ++
            "    _ = nosuspend .{ fn ([nosuspend 1]u8, [nosuspend 2]u8) void, nosuspend 3 };\n" ++
            "}\n",
        &.{
            .{ .column = 27, .kind = .nosuspend_redundant, .line = 2 },
            .{ .column = 44, .kind = .nosuspend_redundant, .line = 2 },
            .{ .column = 66, .kind = .nosuspend_redundant, .line = 2 },
        },
    );
    try rows_expect(
        "fn f() void {\n" ++
            "    _ = nosuspend comptime .{ fn () [nosuspend 1]u8, nosuspend 2 };\n" ++
            "}\n",
        &.{
            .{ .column = 38, .kind = .nosuspend_redundant, .line = 2 },
            .{ .column = 54, .kind = .nosuspend_redundant, .line = 2 },
        },
    );
    try rows_expect(
        "const x = nosuspend .{ fn () [nosuspend 1]u8, nosuspend 3 };\n",
        &.{
            .{ .column = 31, .kind = .nosuspend_redundant, .line = 1 },
            .{ .column = 47, .kind = .nosuspend_redundant, .line = 1 },
        },
    );
    try rows_expect(
        "fn f() void {\n" ++
            "    _ = nosuspend comptime .{\n" ++
            "        fn () callconv(nosuspend .c) [nosuspend 1]u8,\n" ++
            "        nosuspend 2,\n" ++
            "    };\n" ++
            "}\n",
        &.{
            .{ .column = 24, .kind = .nosuspend_redundant, .line = 3 },
            .{ .column = 9, .kind = .nosuspend_redundant, .line = 4 },
        },
    );
    try rows_expect(
        "fn f() void {\n    _ = nosuspend @TypeOf(nosuspend 1, nosuspend 2);\n}\n",
        &.{.{ .column = 27, .kind = .nosuspend_redundant, .line = 2 }},
    );
    try rows_expect(
        "fn f() void {\n" ++
            "    _ = nosuspend @TypeOf(nosuspend 1, blk: { suspend {} break :blk 1; });\n" ++
            "}\n",
        &.{.{ .column = 27, .kind = .nosuspend_redundant, .line = 2 }},
    );
}

test "astgen accepts container declarations named underscore reached via quoted syntax" {
    try rows_expect("const _ = 5;\nfn f() u8 { return @\"_\"; }\n", &.{});
    try rows_expect("fn _(x: u8) u8 { return x + 1; }\nfn g() u8 { return @\"_\"(1); }\n", &.{});
    try rows_expect("var _: u8 = 5;\nfn f() u8 { return @\"_\"; }\n", &.{});
    try rows_expect("const _ = 5;\ntest @\"_\" {}\n", &.{});
    try rows_expect("const _ = 5;\ntest _ {}\n", &.{
        .{ .column = 6, .kind = .identifier_underscore, .line = 2 },
    });
    try rows_expect("fn f() void { const _ = 5; }\n", &.{
        .{ .column = 21, .kind = .identifier_underscore, .line = 1 },
    });
}

const SpanRow = struct {
    kind: CompileErrorKind,
    main_column: u32,
    main_line: u32,
    span_text: []const u8,
};

const MessageRow = struct {
    kind: CompileErrorKind,
    message: []const u8,
};

fn spans_expect(source: []const u8, zon: bool, expected: []const SpanRow) !void {
    assert(source.len > 0);
    assert(expected.len <= error_count_max_default);

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, fixture_token_count_max);
    defer fixture.deinit();

    const completion = if (zon)
        try fixture.zon_completion_of(source)
    else
        try fixture.completion_of(source);

    try std.testing.expectEqual(.complete, completion);

    const errors = fixture.errors.const_slice();

    try std.testing.expectEqual(expected.len, errors.len);

    for (errors, expected) |held, row| {
        const position = position_of(source, held.main);

        try std.testing.expectEqual(row.kind, held.kind);
        try std.testing.expectEqual(row.main_line, position.line);
        try std.testing.expectEqual(row.main_column, position.column);
        try std.testing.expectEqualStrings(row.span_text, held.span.text(source));
    }
}

fn messages_expect(source: []const u8, zon: bool, expected: []const MessageRow) !void {
    assert(source.len > 0);
    assert(expected.len <= error_count_max_default);

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator, fixture_token_count_max);
    defer fixture.deinit();

    const completion = if (zon)
        try fixture.zon_completion_of(source)
    else
        try fixture.completion_of(source);

    try std.testing.expectEqual(.complete, completion);

    const errors = fixture.errors.const_slice();

    try std.testing.expectEqual(expected.len, errors.len);

    for (errors, expected) |held, row| {
        var buffer: [256]u8 = undefined;
        var out: std.Io.Writer = .fixed(&buffer);

        try held.message_write(source, &out);
        try std.testing.expectEqual(row.kind, held.kind);
        try std.testing.expectEqualStrings(row.message, out.buffered());
    }
}

test "astgen asm overflow spans the seventeenth output and thirty third input" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "fn f() void {\n    var x: u8 = 0;\n    asm volatile (\n");
    try source.appendSlice(gpa, "        \"\"\n        : ");

    for (0..17) |index| {
        if (index > 0) try source.appendSlice(gpa, ",\n        ");

        try source.print(gpa, "[o{d}] \"=r\" (x)", .{index});
    }

    try source.appendSlice(gpa, ",\n    );\n}\n");
    try spans_expect(source.items, false, &.{
        .{
            .kind = .assembly_outputs_overflow,
            .main_column = 10,
            .main_line = 21,
            .span_text = "[o16] \"=r\" (x)",
        },
    });

    try asm_inputs_source(gpa, &source, 33, false);
    try spans_expect(source.items, false, &.{
        .{
            .kind = .assembly_inputs_overflow,
            .main_column = 497,
            .main_line = 2,
            .span_text = "[i32] \"r\" (1)",
        },
    });
}

test "astgen primitive integer refs and type coercions match AstGen capture tunneling" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var fixture: Fixture = undefined;

    try fixture.init(gpa, fixture_token_count_limit);
    defer fixture.deinit();

    const static_clauses = [_][]const u8{
        "=u0",
        "=i8",
        "=u16",
        "=i16",
        "=u29",
        "=u32",
        "=i32",
        "=u64",
        "=i64",
        "=u80",
        "=u128",
        "=i128",
        "=u256",
        ":type=i32",
        ":type=u29",
        ":type=i128",
        ":type=c_int",
        "=@as(u8,0)",
        "=@as(type,i32)",
        "=@EnumLiteral()",
        ":type=@EnumLiteral()",
    };

    for (static_clauses) |clause| {
        try capture_locals_source(gpa, &source, 65537, clause, false);
        try std.testing.expectEqual(.complete, try fixture.completion_of(source.items));
        try fixture.rows_compare(source.items, &.{});
    }

    const tunneled_clauses = [_][]const u8{
        ":type=u0",
        ":type=u80",
        ":type=u256",
        "=@as(type,u0)",
        "=i7",
    };

    for (tunneled_clauses) |clause| {
        try capture_locals_source(gpa, &source, 65537, clause, false);
        try std.testing.expectEqual(.complete, try fixture.completion_of(source.items));
        try fixture.rows_compare(source.items, &.{
            .{ .column = 5, .kind = .namespace_capture_count, .line = 65539 },
        });
    }
}

test "astgen node compile errors span from first to last token like Ast.nodeToSpan" {
    try spans_expect("fn f() void {\n    return;\n    _ = 1;\n}\n", false, &.{
        .{ .kind = .unreachable_code, .main_column = 7, .main_line = 3, .span_text = "_ = 1" },
    });
    try spans_expect("fn f(y: *u8) void {\n    const x = @ptrCast(y);\n    _ = x;\n}\n", false, &.{
        .{
            .kind = .result_type_unknown,
            .main_column = 15,
            .main_line = 2,
            .span_text = "@ptrCast(y)",
        },
    });
    try spans_expect(
        "fn f() void {\n    const a, const b = .{ 1, 2, 3 };\n    _ = a;\n    _ = b;\n}\n",
        false,
        &.{
            .{
                .kind = .destructure_count,
                .main_column = 25,
                .main_line = 2,
                .span_text = ".{ 1, 2, 3 }",
            },
        },
    );
    try spans_expect("fn f() void {\n    return unreachable;\n}\n", false, &.{
        .{
            .kind = .unreachable_code,
            .main_column = 5,
            .main_line = 2,
            .span_text = "return unreachable",
        },
    });
    try spans_expect("pub var x: u8;\n", false, &.{
        .{
            .kind = .variable_uninitialized,
            .main_column = 5,
            .main_line = 1,
            .span_text = "pub var x: u8",
        },
    });
    try spans_expect("extern var x;\n", false, &.{
        .{
            .kind = .variable_type_infer,
            .main_column = 8,
            .main_line = 1,
            .span_text = "extern var x",
        },
    });
    try spans_expect("pub fn () void {}\n", false, &.{
        .{
            .kind = .function_name_missing,
            .main_column = 5,
            .main_line = 1,
            .span_text = "pub fn () void {}",
        },
    });
    try spans_expect("const T = packed struct { u8 };\n", false, &.{
        .{
            .kind = .{ .tuple_layout = .@"packed" },
            .main_column = 18,
            .main_line = 1,
            .span_text = "packed struct { u8 }",
        },
    });
}

test "astgen node spans clip to the main token line across all four branches" {
    try spans_expect("fn f() void {\n    return;\n    _ =\n        1;\n}\n", false, &.{
        .{ .kind = .unreachable_code, .main_column = 7, .main_line = 3, .span_text = "_ =" },
    });
    try spans_expect("fn f() void {\n    return;\n    _\n        = 1;\n}\n", false, &.{
        .{ .kind = .unreachable_code, .main_column = 9, .main_line = 4, .span_text = "= 1" },
    });
    try spans_expect("fn f() void {\n    return;\n    _\n        =\n        1;\n}\n", false, &.{
        .{ .kind = .unreachable_code, .main_column = 9, .main_line = 4, .span_text = "=" },
    });
    try spans_expect("const T = packed struct {\n    u8,\n};\n", false, &.{
        .{
            .kind = .{ .tuple_layout = .@"packed" },
            .main_column = 18,
            .main_line = 1,
            .span_text = "packed struct",
        },
    });
    try spans_expect("comptime { comptime 1; }\n", false, &.{
        .{
            .kind = .comptime_redundant,
            .main_column = 12,
            .main_line = 1,
            .span_text = "comptime",
        },
    });
    try spans_expect(
        "fn f() void { var x: u8 addrspace(.generic) = 0; _ = &x; }\n",
        false,
        &.{
            .{
                .kind = .address_space_local,
                .main_column = 36,
                .main_line = 1,
                .span_text = "generic",
            },
        },
    );
    try spans_expect(
        "fn f() void { var x: u8 linksection(\"a\" ++ \"b\") = 0; _ = &x; }\n",
        false,
        &.{
            .{ .kind = .section_local, .main_column = 41, .main_line = 1, .span_text = "++" },
        },
    );
}

test "zongen node and token errors match ZonGen spans" {
    try spans_expect(".{ .a = a.b }\n", true, &.{
        .{ .kind = .zon_field_access, .main_column = 10, .main_line = 1, .span_text = "a.b" },
    });
    try spans_expect("@as(u8, 1)\n", true, &.{
        .{
            .kind = .zon_builtin_call,
            .main_column = 1,
            .main_line = 1,
            .span_text = "@as(u8, 1)",
        },
    });
    try spans_expect("switch (1) {}\n", true, &.{
        .{
            .kind = .zon_control_flow,
            .main_column = 1,
            .main_line = 1,
            .span_text = "switch (1) {}",
        },
    });
    try spans_expect("lbl: switch (1) {}\n", true, &.{
        .{
            .kind = .zon_control_flow,
            .main_column = 1,
            .main_line = 1,
            .span_text = "lbl: switch (1) {}",
        },
    });
    try spans_expect("lbl: {}\n", true, &.{
        .{ .kind = .zon_void, .main_column = 6, .main_line = 1, .span_text = "lbl: {}" },
    });
    try spans_expect("a[0]\n", true, &.{
        .{ .kind = .zon_array_access, .main_column = 2, .main_line = 1, .span_text = "a[0]" },
    });
    try spans_expect("a[0..1]\n", true, &.{
        .{ .kind = .zon_slice, .main_column = 2, .main_line = 1, .span_text = "a[0..1]" },
    });
    try spans_expect("1 + 2\n", true, &.{
        .{ .kind = .zon_operator, .main_column = 3, .main_line = 1, .span_text = "+" },
    });
    try spans_expect("a.*\n", true, &.{
        .{ .kind = .zon_pointer, .main_column = 2, .main_line = 1, .span_text = ".*" },
    });
    try spans_expect("a.?\n", true, &.{
        .{ .kind = .zon_optional, .main_column = 2, .main_line = 1, .span_text = "." },
    });
    try spans_expect("(1)\n", true, &.{
        .{ .kind = .zon_grouping, .main_column = 1, .main_line = 1, .span_text = "(" },
    });
}

test "astgen every kind carries a message" {
    const information = @typeInfo(CompileErrorKind).@"union";

    inline for (information.field_names, information.field_types) |name, Payload| {
        if (Payload == void) {
            const held = @unionInit(CompileErrorKind, name, {});

            try std.testing.expect(held.message().len > 0);
        }
    }

    const note_information = @typeInfo(NoteKind).@"union";

    inline for (note_information.field_names, note_information.field_types) |name, Payload| {
        if (Payload == void) {
            const held = @unionInit(NoteKind, name, {});

            try std.testing.expect(held.message().len > 0);
        }
    }

    const shadow: CompileErrorKind = .{
        .shadows_outer = .{ .category = .capture, .previous = .local_variable },
    };

    try std.testing.expectEqualStrings(
        "capture shadows local variable from outer scope",
        shadow.message(),
    );
    try std.testing.expectEqualStrings(
        "struct declared here",
        (NoteKind{ .container_declared_here = .@"struct" }).message(),
    );
    try std.testing.expectEqualStrings(
        "local constant declared here",
        (NoteKind{ .local_declared_here = .local_constant }).message(),
    );
}

test "astgen message_write interpolates identifier, label, and duplicate names" {
    try messages_expect("const a = missing;\n", false, &.{
        .{ .kind = .identifier_undeclared, .message = "use of undeclared identifier 'missing'" },
    });
    try messages_expect("const a = @\"foo\\x41\";\n", false, &.{
        .{ .kind = .identifier_undeclared, .message = "use of undeclared identifier 'fooA'" },
    });
    try messages_expect("fn f() void { break :nope; }\n", false, &.{
        .{ .kind = .label_not_found, .message = "label not found: 'nope'" },
    });
    try messages_expect("fn f() void { outer: { outer: {} } }\n", false, &.{
        .{ .kind = .label_redefinition, .message = "redefinition of label 'outer'" },
    });
    try messages_expect("const S = struct { a: u8, @\"a\": u8 };\n", false, &.{
        .{
            .kind = .{ .member_duplicate = .@"struct" },
            .message = "duplicate struct member name 'a'",
        },
    });
    try messages_expect("const a = 1;\ntest a {}\ntest @\"a\" {}\n", false, &.{
        .{ .kind = .decltest_duplicate, .message = "duplicate decltest 'a'" },
    });
    try messages_expect("test \"a\\nb\" {}\ntest \"a\\x0ab\" {}\n", false, &.{
        .{ .kind = .test_name_duplicate, .message = "duplicate test name 'a\nb'" },
    });
    try messages_expect("const E = error{ A, @\"A\" };\n", false, &.{
        .{ .kind = .error_set_duplicate, .message = "duplicate error set field 'A'" },
    });
    try messages_expect("fn f() *u8 { var x: u8 = 0; return &x; }\n", false, &.{
        .{
            .kind = .local_address_expired,
            .message = "returning address of expired local variable 'x'",
        },
    });
    try messages_expect(
        "fn f() void { var x: u8 = 0; _ = struct { fn g() u8 { return x; } }; _ = &x; }\n",
        false,
        &.{
            .{ .kind = .mutable_inaccessible, .message = "mutable 'x' not accessible from here" },
        },
    );
    try messages_expect(
        "fn f() void { var @\"x\": u8 addrspace(.generic) = 0; _ = &@\"x\"; }\n",
        false,
        &.{
            .{
                .kind = .address_space_local,
                .message = "cannot set address space of local variable '@\"x\"'",
            },
        },
    );
    try messages_expect(
        "fn f() void { var x: u8 linksection(\"a\") = 0; _ = &x; }\n",
        false,
        &.{
            .{ .kind = .section_local, .message = "cannot set section of local variable 'x'" },
        },
    );
}

test "astgen message_write interpolates shadowing and primitive integer errors" {
    try messages_expect(
        "fn f() void { const x = 1; _ = struct { const @\"x\" = 2; }; _ = x; }\n",
        false,
        &.{
            .{
                .kind = .{ .declaration_shadows = .local_constant },
                .message = "declaration '@\"x\"' shadows local constant from outer scope",
            },
        },
    );
    try messages_expect(
        "fn f() void { const x = 1; const @\"x\" = 2; _ = x; }\n",
        false,
        &.{
            .{
                .kind = .{ .redeclaration = .local_constant },
                .message = "redeclaration of local constant 'x'",
            },
        },
    );
    try messages_expect(
        "const x = 1;\nfn f() void { const @\"x\" = 2; _ = @\"x\"; }\n",
        false,
        &.{
            .{
                .kind = .{ .shadows_declaration = .local_constant },
                .message = "local constant shadows declaration of 'x'",
            },
        },
    );
    try messages_expect(
        "fn f(x: u8) void { { var @\"x\": u8 = 2; _ = &@\"x\"; } _ = x; }\n",
        false,
        &.{
            .{
                .kind = .{ .shadows_outer = .{
                    .category = .local_variable,
                    .previous = .function_parameter,
                } },
                .message = "local variable 'x' shadows function parameter from outer scope",
            },
        },
    );
    try messages_expect("const u8 = 1;\n", false, &.{
        .{ .kind = .primitive_shadow, .message = "name shadows primitive 'u8'" },
    });
    try messages_expect("const T = u65536;\n", false, &.{
        .{
            .kind = .integer_bit_width_exceeded,
            .message = "primitive integer type 'u65536' exceeds maximum bit width of 65535",
        },
    });
    try messages_expect("const T = u01;\n", false, &.{
        .{
            .kind = .integer_leading_zero,
            .message = "primitive integer type 'u01' has leading zero",
        },
    });
}

test "astgen message_write interpolates builtin and destructure messages" {
    try messages_expect("const a = @bogus();\n", false, &.{
        .{ .kind = .builtin_invalid, .message = "invalid builtin function: '@bogus'" },
    });
    try messages_expect("const a = @as(u8);\n", false, &.{
        .{ .kind = .builtin_arguments, .message = "expected 2 arguments, found 1" },
    });
    try messages_expect("const a = @intCast();\n", false, &.{
        .{ .kind = .builtin_arguments, .message = "expected 1 argument, found 0" },
    });
    try messages_expect("const a = @max(1);\n", false, &.{
        .{
            .kind = .builtin_arguments_two_min,
            .message = "expected at least 2 arguments, found 1",
        },
    });
    try messages_expect("const a = @returnAddress();\n", false, &.{
        .{
            .kind = .builtin_outside_function,
            .message = "'@returnAddress' outside function scope",
        },
    });
    try messages_expect("fn f(p: *u8) void { _ = @ptrCast(@ptrCast(p)); }\n", false, &.{
        .{ .kind = .builtin_redundant, .message = "redundant @ptrCast" },
    });
    try messages_expect("fn f(p: *const u8) void { _ = @constCast(@alignCast(p)); }\n", false, &.{
        .{ .kind = .result_type_unknown, .message = "@alignCast must have a known result type" },
    });
    try messages_expect(
        "fn f(p: *const u8) void { _ = @constCast(@fieldParentPtr(\"a\", p)); }\n",
        false,
        &.{
            .{
                .kind = .result_type_unknown,
                .message = "@alignCast must have a known result type",
            },
        },
    );
    try messages_expect("fn f(p: *u8) void { _ = @alignCast(@ptrCast(p)); }\n", false, &.{
        .{ .kind = .result_type_unknown, .message = "@ptrCast must have a known result type" },
    });
    try messages_expect("fn f(p: *u8) void { _ = @fieldParentPtr(\"a\", p); }\n", false, &.{
        .{
            .kind = .result_type_unknown,
            .message = "@fieldParentPtr must have a known result type",
        },
    });
    try messages_expect(
        "fn f() void { const a, const b = .{ 1, 2, 3 }; _ = a; _ = b; }\n",
        false,
        &.{
            .{
                .kind = .destructure_count,
                .message = "expected 2 elements for destructure, found 3",
            },
        },
    );
}

test "astgen and zongen message_write interpolate number, literal, and ZON operator messages" {
    try messages_expect("const a = 0012;\n", false, &.{
        .{ .kind = .number_leading_zero, .message = "number '0012' has leading zero" },
    });
    try messages_expect("0012\n", true, &.{
        .{ .kind = .number_leading_zero, .message = "number '0012' has leading zero" },
    });
    try messages_expect(
        "const a = 0b12;\nconst b = 0o18;\nconst c = 1z;\nconst d = 0x1z;\n",
        false,
        &.{
            .{ .kind = .number_digit_invalid, .message = "invalid digit '2' for binary base" },
            .{ .kind = .number_digit_invalid, .message = "invalid digit '8' for octal base" },
            .{ .kind = .number_digit_invalid, .message = "invalid digit 'z' for decimal base" },
            .{ .kind = .number_digit_invalid, .message = "invalid digit 'z' for hex base" },
        },
    );
    try messages_expect("0x1z\n", true, &.{
        .{ .kind = .number_digit_invalid, .message = "invalid digit 'z' for hex base" },
    });
    try messages_expect("const a = 0x1pa;\n", false, &.{
        .{ .kind = .number_exponent_digit_invalid, .message = "invalid digit 'a' in exponent" },
    });
    try messages_expect("const a = 1_.0;\n", false, &.{
        .{ .kind = .number_digit_before_special, .message = "expected digit before '.'" },
    });
    try messages_expect("const a = 1e;\nconst b = 1e+;\n", false, &.{
        .{ .kind = .number_digit_after_special, .message = "expected digit after '1'" },
        .{ .kind = .number_digit_after_special, .message = "expected digit after 'e'" },
    });
    try messages_expect("const a = 0x1e+1;\n", false, &.{
        .{
            .kind = .number_exponent_sign,
            .message = "sign '+' cannot follow digit 'e' in hex base",
        },
    });
    try messages_expect(
        "const a = \"\\q\";\nconst b = \"\\x0\";\nconst c = \"\\u{1g}\";\n" ++
            "const d = \"\\u1\";\nconst e = 'ab';\n",
        false,
        &.{
            .{ .kind = .literal_escape_invalid, .message = "invalid escape character: 'q'" },
            .{ .kind = .literal_hex_digit_expected, .message = "expected hex digit, found '\"'" },
            .{
                .kind = .literal_hex_digit_or_brace_expected,
                .message = "expected hex digit or '}', found 'g'",
            },
            .{ .kind = .literal_left_brace_expected, .message = "expected '{', found '1'" },
            .{
                .kind = .literal_single_quote_expected,
                .message = "expected single quote ('), found 'b'",
            },
        },
    );

    const right_brace: CompileError = .{
        .kind = .literal_right_brace_expected,
        .main = 0,
        .span = .{ .offset = 0, .length = 1 },
    };
    var buffer: [64]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    try right_brace.message_write("x", &out);
    try std.testing.expectEqualStrings("expected '}', found 'x'", out.buffered());

    try messages_expect("1 + 2\n", true, &.{
        .{ .kind = .zon_operator, .message = "operator '+' is not allowed in ZON" },
    });
    try messages_expect("-%1\n", true, &.{
        .{ .kind = .zon_operator, .message = "operator '-%' is not allowed in ZON" },
    });
}

fn oracle_bundle_of(
    gpa: std.mem.Allocator,
    source: [:0]const u8,
    zon: bool,
) !std.zig.ErrorBundle {
    assert(source.len > 0);

    const mode: std.zig.Ast.Mode = if (zon) .zon else .zig;
    var ast = try std.zig.Ast.parse(gpa, source, .{ .mode = mode });
    defer ast.deinit(gpa);

    try std.testing.expectEqual(0, ast.errors.len);

    var wip = try std.zig.ErrorBundle.Wip.init(gpa);
    defer wip.deinit();

    if (zon) {
        var zoir = try std.zig.ZonGen.generate(gpa, ast, .{ .parse_str_lits = true });
        defer zoir.deinit(gpa);

        if (zoir.hasCompileErrors()) {
            try wip.addZoirErrorMessages(zoir, ast, source, "test.zon");
        }
    } else {
        var zir = try std.zig.AstGen.generate(gpa, ast);
        defer zir.deinit(gpa);

        if (zir.hasCompileErrors()) {
            try wip.addZirErrorMessages(zir, ast, source, "test.zig");
        }
    }

    return wip.toOwnedBundle("");
}

fn oracle_note_matches(
    bundle: std.zig.ErrorBundle,
    expected_index: std.zig.ErrorBundle.MessageIndex,
    note: Note,
    source: [:0]const u8,
) !void {
    assert(@backingInt(expected_index) < bundle.extra.len);
    assert(note.span.end() <= source.len);

    const expected = bundle.getErrorMessage(expected_index);
    const location = bundle.getSourceLocation(expected.src_loc);
    var buffer: [256]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    try note.message_write(source, &out);
    try std.testing.expectEqualStrings(bundle.nullTerminatedString(expected.msg), out.buffered());
    try std.testing.expectEqual(location.span_start, note.span.offset);
    try std.testing.expectEqual(location.span_main, note.main);
    try std.testing.expectEqual(location.span_end, note.span.end());
}

fn oracle_matches(source: [:0]const u8, zon: bool) !void {
    const gpa = std.testing.allocator;

    assert(source.len > 0);

    var fixture: Fixture = undefined;

    try fixture.init(gpa, fixture_token_count_max);
    defer fixture.deinit();

    const completion = if (zon)
        try fixture.zon_completion_of(source)
    else
        try fixture.completion_of(source);

    try std.testing.expectEqual(.complete, completion);

    var bundle = try oracle_bundle_of(gpa, source, zon);
    defer bundle.deinit(gpa);

    const expected_messages = bundle.getMessages();
    const actual_errors = fixture.errors.const_slice();
    const all_notes = fixture.notes.const_slice();

    try std.testing.expectEqual(expected_messages.len, actual_errors.len);

    for (expected_messages, actual_errors) |expected_index, actual| {
        const expected = bundle.getErrorMessage(expected_index);
        const expected_message = bundle.nullTerminatedString(expected.msg);
        const location = bundle.getSourceLocation(expected.src_loc);
        var buffer: [256]u8 = undefined;
        var out: std.Io.Writer = .fixed(&buffer);

        try actual.message_write(source, &out);
        try std.testing.expectEqualStrings(expected_message, out.buffered());
        try std.testing.expectEqual(location.span_start, actual.span.offset);
        try std.testing.expectEqual(location.span_main, actual.main);
        try std.testing.expectEqual(location.span_end, actual.span.end());

        const expected_notes = bundle.getNotes(expected_index);
        const actual_notes = actual.notes_of(all_notes);

        try std.testing.expectEqual(expected_notes.len, actual_notes.len);

        for (expected_notes, actual_notes) |expected_note, actual_note| {
            try oracle_note_matches(bundle, expected_note, actual_note, source);
        }
    }
}

test "literal and number error spans match std.zig.AstGen and std.zig.ZonGen" {
    const zig_cases = [_][:0]const u8{
        "const x = 0x1__0;\n",
        "const x = 0b1021;\n",
        "const x = 00;\n",
        "const x = 00.5;\n",
        "const x = 1e;\n",
        "const x = 1e+;\n",
        "const s = \"a\\qb\";\n",
        "const c = '\\q';\n",
        "const c = '';\n",
        "const c = 'ab';\n",
        "const @\"a\\qb\" = 1;\n",
    };

    for (zig_cases) |source| try oracle_matches(source, false);

    const zon_cases = [_][:0]const u8{
        ".{ .a = 1__0 }\n",
        ".{ .a = \"x\\qy\" }\n",
        ".{ .a = '\\q' }\n",
        ".{ .a = 00 }\n",
        ".{ .a = 00.5 }\n",
        ".{ .@\"a\\qb\" = 1 }\n",
    };

    for (zon_cases) |source| try oracle_matches(source, true);
}

test "astgen error notes match std.zig.AstGen across control flow, scopes, and declarations" {
    const cases = [_][:0]const u8{
        "fn f() void { var a: u8 = undefined; a, _ = @intCast(1); _ = a; }\n",
        "fn f() void { _ = @intCast(1); }\n",
        "fn f() void { var a: u8 = undefined; var b: u8 = undefined; " ++
            "a, b = .{ 1 }; _ = a; _ = b; }\n",
        "fn f() void { var a: u8 = undefined; a, _ = .{}; _ = a; }\n",
        "fn f() void { var a: u8 = undefined; a, _ = .{ .x = 1 }; _ = a; }\n",
        "fn f() u8 { return (return 1) + 2; }\n",
        "fn f() void { const x = blk: { break :blk (return); }; _ = x; }\n",
        "fn f() void { return; const x = 1; _ = x; }\n",
        "fn f() void { (return); const x = 1; _ = x; }\n",
        "fn f() void { nosuspend { nosuspend {} } }\n",
        "fn f() void { nosuspend { suspend {} } }\n",
        "fn f() void { suspend { suspend {} } }\n",
        "fn f() void { while (true) { defer { break; } } }\n",
        "fn f() void { while (true) { defer { continue; } } }\n",
        "fn g() !void {}\nfn f() !void { defer { try g(); } }\n",
        "fn f() void { defer { return; } }\n",
        "fn f() void { blk: { blk: { break :blk; } } }\n",
        "fn f() void { const a = 1; _ = a; _ = a + 1; _ = a + 2; }\n",
        "fn f() void { var a: u8 = 1; _ = a; }\n",
        "fn f(foo) void {}\n",
        "fn f(@\"foo\") void {}\n",
        "fn f() void { const a = 1; const S = struct { test a {} }; _ = S; }\n",
        "const a = 1;\nconst S = struct { const a = 2; const T = struct { const b = a; }; };\n",
        "const a = 1;\nconst S = struct { const a = 2; const T = struct { test a {} }; };\n",
        "const T = struct { u32, const x = 1; };\n",
        "const E = enum { a: u8 };\n",
        "const E = enum { a, _ };\n",
        "const E = enum { a = 1 };\n",
        "const U = union { a: u8 = 1 };\n",
        "const E = enum(u8) { a };\nconst U = union(E) { a: u8 = 1 };\n",
        "const E = error{ a, a };\n",
        "fn f(x: anyerror!u8) void { _ = x catch |e| switch (e) { _ => {} }; }\n",
        "fn f(x: u8) void { switch (x) { _ => {}, _ => {} } }\n",
        "fn f(x: u8) void { switch (x) { else => {}, else => {} } }\n",
        "fn f() void { var a: u8 = 1; const S = struct { fn g() u8 { return a; } }; " ++
            "_ = S; _ = &a; }\n",
        "fn f() void { var a: u8 = 1; const S = struct { " ++
            "const T = struct { fn g() u8 { return a; } }; }; _ = S; _ = &a; }\n",
        "fn f() *u8 { var a: u8 = 1; return &a; }\n",
        "const x = -0;\n",
        "fn f() void { const u8 = 1; _ = u8; }\n",
        "const u8 = 1;\n",
        "const a = 1;\nfn f() void { const a = 2; _ = a; }\n",
        "fn f() void { const a = 1; { const a = 2; _ = a; } _ = a; }\n",
        "fn f() void { const a = 1; const a = 2; _ = a; }\n",
        "fn f() void { const a = 1; const S = struct { const a = 2; }; _ = S; _ = a; }\n",
        "const a = 1;\nconst a = 2;\nconst a = 3;\n",
        "const a = 1; const a = 2;\n",
        "pub const a = 1;\npub const a = 2;\n",
        "//! doc\nconst a = 1;\nconst a = 2;\n",
        "test \"a\" {}\ntest \"a\" {}\ntest \"a\" {}\n",
        "const a = 1;\ntest a {}\ntest a {}\n",
        "const S = struct { a: u8 };\nconst x: S = .{ .a = 1, .a = 2, .a = 3 };\n",
    };

    for (cases) |source| try oracle_matches(source, false);
}

test "zongen error notes match std.zig.ZonGen" {
    const cases = [_][:0]const u8{
        ".{ .a = {} }\n",
        ".{ .a = { 1; } }\n",
        "T{ .a = 1 }\n",
        ".{ .a = struct {} }\n",
        ".{ .a = u8 }\n",
        ".{ .a = (1) }\n",
        ".{ .a = foo }\n",
        ".{ .a = 1, .a = 2 }\n",
        ".{ .a = -0 }\n",
        ".{ .a = 00 }\n",
        ".{ .a = 00.5 }\n",
    };

    for (cases) |source| try oracle_matches(source, true);
}

test "note storage truncates cleanly without truncating errors" {
    const gpa = std.testing.allocator;
    const source = "const a = -0;\nconst b = -0;\n";
    var fixture: Fixture = undefined;

    try fixture.init(gpa, fixture_token_count_max);
    defer fixture.deinit();

    var small_notes: ArrayType(Note) = try .init(gpa, 1);
    defer small_notes.deinit(gpa);

    fixture.tokens.clear();
    fixture.raw.clear();

    try lex(source, &fixture.tokens);
    try raw_of(Kind, fixture.tokens.slice(), &fixture.raw);

    const structure = fixture.parser.build(
        source,
        fixture.tokens.slice(),
        fixture.raw.const_slice(),
        &fixture.events,
        &fixture.tree,
    );

    try std.testing.expectEqual(.complete, structure);

    const completion = generate(
        &.{
            .raw = fixture.raw.const_slice(),
            .source = source,
            .tokens = fixture.tokens.slice(),
            .tree = &fixture.tree,
        },
        &fixture.scratch,
        &fixture.errors,
        &small_notes,
    );

    try std.testing.expectEqual(.complete, completion);
    try std.testing.expectEqual(2, fixture.errors.count());
    try std.testing.expectEqual(1, small_notes.count());
    try std.testing.expectEqual(1, fixture.errors.const_slice()[0].note_count);
    try std.testing.expectEqual(0, fixture.errors.const_slice()[1].note_count);
    try std.testing.expectEqual(
        NoteKind.use_integer_zero,
        fixture.errors.const_slice()[0].notes_of(small_notes.const_slice())[0].kind,
    );
}

test "astgen asm output operand errors quote the operand name on the asm span" {
    const single = "export fn f() void { asm volatile (\"\" : [o] \"=r\" (missing)); }\n";
    const multiline = "export fn f() void {\n    asm volatile (\"\"\n" ++
        "        : [o] \"=r\" (missing),\n    );\n}\n";
    const quoted = "export fn f() void { asm volatile (\"\" : [o] \"=r\" (@\"not found\")); }\n";
    const mutable = "export fn f() void {\n    var x: usize = 0;\n    const S = struct {\n" ++
        "        fn g() void {\n            asm volatile (\"\" : [o] \"=r\" (x));\n" ++
        "        }\n    };\n    _ = S.g;\n    _ = &x;\n}\n";

    try oracle_matches(single, false);
    try oracle_matches(multiline, false);
    try oracle_matches(quoted, false);
    try oracle_matches(mutable, false);

    try messages_expect(single, false, &.{
        .{ .kind = .identifier_undeclared, .message = "use of undeclared identifier 'missing'" },
    });
    try messages_expect(multiline, false, &.{
        .{ .kind = .identifier_undeclared, .message = "use of undeclared identifier 'missing'" },
    });
    try messages_expect(quoted, false, &.{
        .{
            .kind = .identifier_undeclared,
            .message = "use of undeclared identifier 'not found'",
        },
    });
    try messages_expect(mutable, false, &.{
        .{ .kind = .mutable_inaccessible, .message = "mutable 'x' not accessible from here" },
    });
}

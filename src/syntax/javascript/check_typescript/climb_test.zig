const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../../stdx.zig").bounded.ArrayType;
const Context = @import("../check_context.zig").Context;
const EventsType = @import("../../tree.zig").EventsType;
const Kind = @import("../kind.zig").Kind;
const Parser = @import("../parse.zig").Parser;
const Scratch = @import("../scratch.zig");
const Tokens = @import("../../tokens.zig");
const TreeType = @import("../../tree.zig").TreeType;
const lex = @import("../lex.zig").lex;
const names = @import("names.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const raw_of = @import("../../raw.zig").raw_of;
const relex = @import("../relex.zig");
const resolve = @import("resolve.zig");
const scan = @import("scan.zig");
const surroundings = @import("surroundings.zig");
const symbols = @import("symbols.zig");
const Events = EventsType(Kind);
const Surroundings = surroundings.Surroundings;
const Table = symbols.Table;
const Tree = TreeType(Kind);
const flag = symbols.flag;

pub const Fixture = struct {
    events: Events,
    parser: *Parser,
    raw: ArrayType(Kind),
    scratch: []align(Scratch.alignment) u8,
    tokens: Tokens,
    tree: Tree,

    pub fn init(fixture: *Fixture, gpa: std.mem.Allocator) !void {
        fixture.parser = try gpa.create(Parser);
        errdefer gpa.destroy(fixture.parser);

        try fixture.events.init(gpa, node_count_max * 4);
        errdefer fixture.events.deinit(gpa);

        fixture.raw = try .init(gpa, node_count_max);
        errdefer fixture.raw.deinit(gpa);

        fixture.scratch = try gpa.alignedAlloc(u8, .fromByteUnits(Scratch.alignment), scratch_size);
        errdefer gpa.free(fixture.scratch);

        fixture.tokens = try .init(gpa, node_count_max);
        errdefer fixture.tokens.deinit(gpa);

        fixture.tree = try .init(gpa, .{
            .diagnostic_count_max = diagnostic_count_max,
            .node_count_max = node_count_max,
        });

        assert(fixture.tree.count() == 0);
        assert(fixture.scratch.len == scratch_size);
    }

    pub fn deinit(fixture: *Fixture, gpa: std.mem.Allocator) void {
        assert(fixture.scratch.len == scratch_size);
        assert(fixture.tree.count() <= node_count_max);

        fixture.tree.deinit(gpa);
        fixture.tokens.deinit(gpa);
        gpa.free(fixture.scratch);
        fixture.raw.deinit(gpa);
        fixture.events.deinit(gpa);
        gpa.destroy(fixture.parser);
        fixture.* = undefined;
    }

    pub fn build(fixture: *Fixture, source: []const u8) !void {
        assert(source.len > 0);
        assert(source.len <= std.math.maxInt(u32));

        fixture.tokens.clear();

        try lex(source, &fixture.tokens, .typescript);
        try raw_of(Kind, fixture.tokens.slice(), &fixture.raw);

        const built = try relex.build(
            fixture.parser,
            source,
            .{ .raw = &fixture.raw, .tokens = &fixture.tokens },
            &fixture.events,
            &fixture.tree,
            .{ .dialect = .typescript, .goal = .module },
        );

        try std.testing.expectEqual(.complete, built);
    }

    pub fn context_of(fixture: *const Fixture, scratch: *Scratch, source: []const u8) Context {
        assert(scratch.used == 0);
        assert(fixture.tokens.slice().len == fixture.raw.const_slice().len);

        return .{
            .ambient = false,
            .dialect = .typescript,
            .goal = .module,
            .is_semantic = false,
            .module_extension = false,
            .offset_end = std.math.maxInt(u32),
            .position_end = @intCast(fixture.tokens.slice().len),
            .raw = fixture.raw.const_slice(),
            .scratch = scratch,
            .source = source,
            .tokens = fixture.tokens.slice(),
        };
    }
};

pub const Program = struct {
    buffer: *std.ArrayList(u8),
    depth: u32 = 0,
    gpa: std.mem.Allocator,
    pieces: [piece_count_max]Piece = undefined,
    random: std.Random,

    const Piece = union(enum) {
        operand,
        text: []const u8,
        type,
    };

    fn push(program: *Program, pieces: []const Piece) void {
        assert(pieces.len > 0);
        assert(program.depth + pieces.len <= piece_count_max);

        for (0..pieces.len) |index| {
            program.pieces[program.depth] = pieces[pieces.len - 1 - index];
            program.depth += 1;
        }
    }

    fn write_type(program: *Program, budget: u32) !void {
        assert(program.depth == 0);
        assert(budget > 0);

        var left = budget;

        program.push(&.{.type});

        for (0..budget * piece_count_max) |_| {
            if (program.depth == 0) return;

            program.depth -= 1;

            const piece = program.pieces[program.depth];

            if (piece == .text) {
                try program.buffer.appendSlice(program.gpa, piece.text);

                continue;
            }

            if (left == 0) {
                try program.buffer.appendSlice(program.gpa, program.name());

                continue;
            }

            left -= 1;

            const operand = piece == .operand or program.random.uintLessThan(u32, 3) == 0;

            program.push(if (operand) program.operand_any() else &conditional);
        }

        unreachable;
    }

    fn name(program: *const Program) []const u8 {
        assert(name_texts.len > 0);
        assert(program.depth <= piece_count_max);

        return name_texts[program.random.uintLessThan(u32, name_texts.len)];
    }

    fn operand_any(program: *const Program) []const Piece {
        assert(operands.len > 0);
        assert(program.depth <= piece_count_max);

        return operands[program.random.uintLessThan(u32, operands.len)];
    }

    pub fn write(program: *Program) !void {
        assert(program.depth == 0);
        assert(program.buffer.items.len < node_count_max);

        for (0..4) |_| {
            const wrapper = wrappers[program.random.uintLessThan(u32, wrappers.len)];

            try program.buffer.appendSlice(program.gpa, wrapper[0]);
            try program.write_type(1 + program.random.uintLessThan(u32, 40));
            try program.buffer.appendSlice(program.gpa, wrapper[1]);
        }
    }
};

const conditional = [_]Program.Piece{
    .operand,
    .{ .text = " extends " },
    .operand,
    .{ .text = " ? " },
    .type,
    .{ .text = " : " },
    .type,
};

const diagnostic_count_max: u32 = 1 << 10;
const name_texts = [_][]const u8{ "A", "T", "U", "V", "W", "X" };
const node_count_max: u32 = 1 << 14;

const operands = [_][]const Program.Piece{
    &.{ .{ .text = "(" }, .type, .{ .text = ")" } },
    &.{ .{ .text = "(" }, .type, .{ .text = ")[]" } },
    &.{ .{ .text = "(<W>(a: " }, .type, .{ .text = ") => " }, .type, .{ .text = ")" } },
    &.{ .{ .text = "[" }, .type, .{ .text = ", " }, .operand, .{ .text = "]" } },
    &.{ .{ .text = "[infer U, " }, .type, .{ .text = "]" } },
    &.{ .{ .text = "A<" }, .type, .{ .text = ">" } },
    &.{.{ .text = "(infer U)" }},
    &.{.{ .text = "(infer V)" }},
    &.{.{ .text = "T" }},
    &.{.{ .text = "U" }},
    &.{.{ .text = "{ [X in V]: U }" }},
};

const piece_count_max: u32 = 1 << 10;
const namespace_part_count: u32 = 40;
const program_count: u32 = 400;
const scratch_size: u32 = 1 << 21;

const wrappers = [_][2][]const u8{
    .{ "class C<V> { declare a: ", "; b: V; }\n" },
    .{ "class C<V> { a: ", "; declare b: V; c: U; }\n" },
    .{ "declare namespace N { type U<T> = ", "; }\n" },
    .{ "function f<U>(a: ", "): U { let b: V; }\n" },
    .{ "namespace N { type U = 1; type V<T> = ", "; }\n" },
    .{ "type A<T> = ", ";\n" },
};

fn scope_itself(table: *const Table, node: u32) u32 {
    assert(node < table.tree.count());
    assert(!table.exhausted);

    return node;
}

fn expect_climbs(table: *const Table, skipped: *u32) !void {
    const context = table.context;
    const tree = table.tree;

    assert(tree.count() > 0);
    assert(!table.exhausted);

    for (0..tree.count()) |position| {
        const node: u32 = @intCast(position);
        const ambient = scan.is_below_ambient(context, tree, node);

        try std.testing.expectEqual(ambient, scan.in_ambient_context(context, tree, node));

        switch (tree.kind_at(node)) {
            .conditional_type => {
                skipped.* += @intFromBool(table.conditional_outer(node) != node);

                continue;
            },
            .identifier_node, .type_identifier => {},
            else => continue,
        }

        const name = names.symbol_name(context, tree, node) orelse continue;

        for ([_]u32{ flag.type_parameter, flag.types, flag.value }) |meaning| {
            const wanted: resolve.Wanted = .{ .meaning = meaning, .name = name };
            const plain = resolve.climb_from(table, node, wanted, scope_itself);

            try std.testing.expectEqual(plain, resolve.resolve_from(table, node, wanted));
        }
    }
}

test "a climb past a chain of conditional types finds what a climb through it finds" {
    const gpa = std.testing.allocator;
    var fixture: Fixture = undefined;

    try fixture.init(gpa);
    defer fixture.deinit(gpa);

    var prng: std.Random.DefaultPrng = .init(std.testing.random_seed);
    var skipped: u32 = 0;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    for (0..program_count) |_| {
        source.clearRetainingCapacity();

        var program: Program = .{ .buffer = &source, .gpa = gpa, .random = prng.random() };

        try program.write();

        errdefer std.debug.print("{s}\n", .{source.items});

        try fixture.build(source.items);

        var scratch: Scratch = .init(fixture.scratch);
        var context = fixture.context_of(&scratch, source.items);

        context.ambient_ranges = scan.ambient_ranges(&context, &fixture.tree).?;

        const table: Table = .init(&context, &fixture.tree, true);

        try expect_climbs(&table, &skipped);
    }

    try std.testing.expect(skipped > program_count);
}

fn expect_descent(tree: *const Tree, root: u32, random: std.Random) !void {
    assert(root < tree.count());
    assert(tree.count() <= node_count_max);

    var descent: scan.Descent = .init(tree, root);
    var skipped: [node_count_max]bool = @splat(false);
    var wanted = root;

    for (0..tree.count() + 1) |_| {
        while (wanted <= tree.descendant_last_of(root)) : (wanted += 1) {
            if (wanted == root) break;
            if (!skipped[tree.parent_of(wanted).?]) break;

            skipped[wanted] = true;
        }

        const node = descent.next() orelse break;

        try std.testing.expectEqual(wanted, node);

        wanted += 1;

        if (random.uintLessThan(u32, 4) == 0) {
            skipped[node] = true;
            descent.skip(tree, node);
        }
    }

    try std.testing.expectEqual(tree.descendant_last_of(root) + 1, wanted);
}

fn expect_texts(context: *const Context, tree: *const Tree) !u32 {
    assert(tree.count() > 0);
    assert(context.scratch.used <= context.scratch.bytes.len);

    var kept: std.StringHashMapUnmanaged(void) = .empty;
    defer kept.deinit(std.testing.allocator);

    var repeated: u32 = 0;
    var texts: names.TextTable = .empty;

    for (0..tree.count()) |position| {
        const node: u32 = @intCast(position);
        const entry = try kept.getOrPut(std.testing.allocator, context.node_text(tree, node));
        const wanted: names.TextTable.Kept = if (entry.found_existing) .repeated else .fresh;

        try std.testing.expectEqual(wanted, texts.keep(context, tree, node));

        repeated += @intFromBool(entry.found_existing);
    }

    assert(repeated < tree.count());

    return repeated;
}

test "a descent visits each node that no skipped node holds" {
    const gpa = std.testing.allocator;
    var fixture: Fixture = undefined;

    try fixture.init(gpa);
    defer fixture.deinit(gpa);

    var prng: std.Random.DefaultPrng = .init(std.testing.random_seed);
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    for (0..program_count) |_| {
        source.clearRetainingCapacity();

        var program: Program = .{ .buffer = &source, .gpa = gpa, .random = prng.random() };

        try program.write();

        errdefer std.debug.print("{s}\n", .{source.items});

        try fixture.build(source.items);
        try expect_descent(&fixture.tree, 0, prng.random());

        const root = prng.random().uintLessThan(u32, @intCast(fixture.tree.count()));

        try expect_descent(&fixture.tree, root, prng.random());
    }
}

fn write_namespaces(gpa: std.mem.Allocator, source: *std.ArrayList(u8), random: std.Random) !void {
    const parts = [_][]const u8{
        "export const enum E { a } ",
        "export type T = 1; ",
        "interface I {} ",
        "let x = 1; ",
        "namespace A { ",
        "namespace A { ",
        "namespace A.B { ",
        "declare namespace A {} ",
        "} ",
        "} ",
        "} ",
    };

    assert(source.items.len == 0);
    assert(parts.len > 0);

    var depth: u32 = 0;

    for (0..namespace_part_count) |_| {
        const part = parts[random.uintLessThan(u32, parts.len)];

        if (part[0] == '}') {
            if (depth == 0) continue;

            depth -= 1;
        } else {
            depth += @intFromBool(std.mem.endsWith(u8, part, "{ "));
        }

        try source.appendSlice(gpa, part);
    }

    for (0..depth) |_| try source.appendSlice(gpa, "} ");
}

test "a kept namespace state is the one that a scan of the body finds" {
    const gpa = std.testing.allocator;
    var fixture: Fixture = undefined;

    try fixture.init(gpa);
    defer fixture.deinit(gpa);

    var counts: std.EnumArray(nodes.NamespaceState, u32) = .initFill(0);
    var prng: std.Random.DefaultPrng = .init(std.testing.random_seed);
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    for (0..program_count) |_| {
        source.clearRetainingCapacity();

        try write_namespaces(gpa, &source, prng.random());

        errdefer std.debug.print("{s}\n", .{source.items});

        if (source.items.len == 0) continue;

        try fixture.build(source.items);

        const tree = &fixture.tree;
        var scratch: Scratch = .init(fixture.scratch);
        const plain = fixture.context_of(&scratch, source.items);
        var kept = plain;
        var states: nodes.NamespaceStates = .empty;

        kept.namespaces = &states;

        const start = prng.random().uintLessThan(u32, @intCast(tree.count()));

        for (0..tree.count()) |step| {
            const node = (start + @as(u32, @intCast(step))) % tree.count();

            switch (tree.kind_at(node)) {
                .internal_module, .module => {},
                else => continue,
            }

            const wanted = nodes.namespace_state(&plain, tree, node);

            try std.testing.expectEqual(wanted, nodes.namespace_state(&kept, tree, node));

            counts.getPtr(wanted).* += 1;
        }
    }

    for (counts.values) |count| try std.testing.expect(count > program_count);
}

test "a table of texts tells a repeated text from a new one" {
    const gpa = std.testing.allocator;
    var fixture: Fixture = undefined;

    try fixture.init(gpa);
    defer fixture.deinit(gpa);

    var prng: std.Random.DefaultPrng = .init(std.testing.random_seed);
    var repeated: u32 = 0;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try std.testing.expectEqual(
        std.hash.Fnv1a_32.hash("costarring"),
        std.hash.Fnv1a_32.hash("liquid"),
    );

    for (0..program_count) |_| {
        source.clearRetainingCapacity();
        try source.appendSlice(gpa, "type costarring = liquid;\n");

        var program: Program = .{ .buffer = &source, .gpa = gpa, .random = prng.random() };

        try program.write();

        errdefer std.debug.print("{s}\n", .{source.items});

        try fixture.build(source.items);

        var scratch: Scratch = .init(fixture.scratch);
        const context = fixture.context_of(&scratch, source.items);

        repeated += try expect_texts(&context, &fixture.tree);
    }

    try std.testing.expect(repeated > program_count);
}

const nests = [_][2][]const u8{
    .{ "(() => { ", "})(); " },
    .{ "(async () => { ", "})(); " },
    .{ "(function* () { ", "})(); " },
    .{ "[d = (() => { ", "})()] = c; " },
    .{ "class C { @(() => { ", "}) m() {} } " },
    .{ "class C { [(() => { ", "})()] = 1; } " },
    .{ "class C { a = (() => { ", "})(); } " },
    .{ "class C { static a = (() => { ", "})(); } " },
    .{ "class C { static { ", "} } " },
    .{ "const { a: [b = () => { ", "}] } = c; " },
    .{ "for (const [e = () => { ", "}] of c) {} " },
    .{ "function f() { ", "} " },
    .{ "function g([h = () => { ", "}]: any) {} " },
    .{ "interface I { [(() => { ", "})()]: 1 } " },
    .{ "{ ", "} " },
    .{ "{ ", "} " },
    .{ "{ ", "} " },
    .{ "{ ", "} " },
};

const nests_max: u32 = 64;
const nodes_checked: u32 = 128;

fn write_nested(gpa: std.mem.Allocator, source: *std.ArrayList(u8), random: std.Random) !void {
    var held: [nests_max]u32 = undefined;
    const depth = random.intRangeAtMost(u32, 1, nests_max);

    assert(source.items.len == 0);
    assert(depth <= held.len);

    for (held[0..depth]) |*nest| {
        nest.* = random.uintLessThan(u32, nests.len);

        try source.appendSlice(gpa, nests[nest.*][0]);
        try source.appendSlice(gpa, "a; ");
    }

    for (0..depth) |index| {
        try source.appendSlice(gpa, "b; ");
        try source.appendSlice(gpa, nests[held[depth - 1 - index]][1]);
    }
}

fn is_declared(tree: *const Tree, pattern: u32) bool {
    assert(pattern < tree.count());
    assert(tree.kind_at(pattern).is_node());

    var above = pattern;

    for (0..tree.count()) |_| {
        switch (tree.kind_at(above)) {
            .array_pattern, .assignment_pattern, .object_assignment_pattern => {},
            .object_pattern, .pair_pattern, .rest_pattern => {},
            .catch_clause, .optional_parameter, .required_parameter => return above != pattern,
            .variable_declarator => return above != pattern,
            else => return false,
        }

        above = tree.parent_of(above) orelse return false;
    }

    unreachable;
}

fn keep_first(held: *u32, node: u32) void {
    assert(node != surroundings.none);
    assert(held.* == surroundings.none or held.* >= node);

    if (held.* == surroundings.none) held.* = node;
}

fn surroundings_climbed(context: *const Context, tree: *const Tree, node: u32) Surroundings {
    assert(node < tree.count());
    assert(context.dialect.typed());

    var inner = node;
    var result: Surroundings = .{ .declared = is_declared(tree, node) };

    for (0..tree.count()) |_| {
        const kind = tree.kind_at(inner);

        if (kind == .computed_property_name) keep_first(&result.computed, inner);
        if (kind == .decorator) keep_first(&result.decorator, inner);

        if (symbols.is_function(tree, inner)) {
            const invoked = resolve.invoked_at_once(tree, inner) != null;

            if (!invoked) keep_first(&result.initializer, inner);
            if (!invoked) keep_first(&result.deferral, inner);
            if (resolve.suspends(context, tree, inner)) keep_first(&result.deferral, inner);
        }

        switch (kind) {
            .interface_declaration, .object_type, .type_alias_declaration => result.shaped = true,
            else => {},
        }

        const parent = tree.parent_of(inner) orelse return result;

        switch (tree.kind_at(parent)) {
            .array_pattern, .object_pattern => {
                if (is_declared(tree, parent)) keep_first(&result.element, inner);
            },
            .public_field_definition => switch (kind) {
                .computed_property_name, .decorator => {},
                else => if (!resolve.member_is_static(context, tree, parent)) {
                    keep_first(&result.initializer, inner);
                },
            },
            else => {},
        }

        inner = parent;
    }

    unreachable;
}

test "the kept surroundings of a node are those that a climb finds" {
    const gpa = std.testing.allocator;
    var fixture: Fixture = undefined;

    try fixture.init(gpa);
    defer fixture.deinit(gpa);

    var kept: u32 = 0;
    var prng: std.Random.DefaultPrng = .init(std.testing.random_seed);
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    for (0..program_count) |_| {
        source.clearRetainingCapacity();

        try write_nested(gpa, &source, prng.random());

        errdefer std.debug.print("{s}\n", .{source.items});

        try fixture.build(source.items);

        const tree = &fixture.tree;
        var scratch: Scratch = .init(fixture.scratch);
        const context = fixture.context_of(&scratch, source.items);
        const table: Table = .init(&context, tree, true);

        try std.testing.expect(!table.exhausted);

        for (0..nodes_checked) |_| {
            const node = prng.random().uintLessThan(u32, @intCast(tree.count()));
            const climbed = surroundings_climbed(&context, tree, node);

            try std.testing.expectEqual(climbed, surroundings.around(&table, node));
        }

        kept += @intFromBool(table.answers_of().surroundings.root != symbols.none);

        try std.testing.expect(!scratch.refused);
    }

    try std.testing.expect(kept > program_count / 2);
}

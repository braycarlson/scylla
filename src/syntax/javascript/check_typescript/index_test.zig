const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Fixture = @import("climb_test.zig").Fixture;
const Hoisted = @import("../check_ecmascript.zig").Hoisted;
const Kind = @import("../kind.zig").Kind;
const Program = @import("climb_test.zig").Program;
const Scratch = @import("../scratch.zig");
const TreeType = @import("../../tree.zig").TreeType;
const member_index = @import("member_index.zig");
const names = @import("names.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const resolve = @import("resolve.zig");
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const Table = symbols.Table;
const Tree = TreeType(Kind);
const flag = symbols.flag;

const Nest = struct {
    buffer: *std.ArrayList(u8),
    gpa: std.mem.Allocator,
    random: std.Random,

    fn append(nest: *Nest, text: []const u8) !void {
        assert(text.len > 0);
        assert(nest.buffer.items.len <= std.math.maxInt(u32));

        for (text) |byte| {
            if (byte == '%') {
                try nest.buffer.append(nest.gpa, name_letters[nest.pick(name_letters.len)]);
            } else {
                try nest.buffer.append(nest.gpa, byte);
            }
        }
    }

    fn pick(nest: *const Nest, count: u32) u32 {
        assert(count > 0);

        const result = nest.random.uintLessThan(u32, count);

        assert(result < count);

        return result;
    }

    fn write(nest: *Nest) !void {
        const depth = 1 + nest.pick(depth_max);
        const repeated = nest.pick(3) == 0;
        const shape = nest.pick(layers.len);
        var closings: [depth_max][]const u8 = undefined;

        assert(depth <= depth_max);
        assert(nest.buffer.items.len == 0);

        try nest.append(prelude);

        for (closings[0..depth]) |*closing| {
            const layer = &layers[if (repeated) shape else nest.pick(layers.len)];

            if (nest.pick(8) == 0) try nest.append(leaves[nest.pick(leaves.len)]);

            try nest.append(layer[0]);

            closing.* = layer[1];
        }

        for (0..3) |_| try nest.append(leaves[nest.pick(leaves.len)]);

        for (0..depth) |index| {
            try nest.append(closings[depth - 1 - index]);

            if (nest.pick(8) == 0) try nest.append(leaves[nest.pick(leaves.len)]);
        }
    }
};

const depth_max: u32 = 90;

const layers = [_][2][]const u8{
    .{ "(class % { static % = () => { ", " }; });\n" },
    .{ "(class % extends (class {}) { % = () => { ", " }; });\n" },
    .{ "class % { m(@% x: %) { ", " } }\n" },
    .{ "class % { static { ", " } }\n" },
    .{ "class %<%> extends (() => { ", " })() {}\n" },
    .{ "class %<%> { [(() => { ", " })()]: %; }\n" },
    .{ "class %<%> { constructor(@(() => { ", " }) x: %) {} }\n" },
    .{ "const % = (%: %) => { ", " };\n" },
    .{ "for (const % of %) { ", " }\n" },
    .{ "for (let % = %;;) { ", " }\n" },
    .{ "for (var % of %) { ", " }\n" },
    .{ "for (var % in %) switch (%) { case %: ", " }\n" },
    .{ "function % ({ % = () => { ", " } }: any) {}\n" },
    .{ "function %(% = () => { ", " }) {}\n" },
    .{ "function %<%>(%: %): % { ", " }\n" },
    .{ "if (%) { ", " } else { var % = %; }\n" },
    .{ "switch (%) { case %: { ", " } }\n" },
    .{ "try {} catch (%) { ", " }\n" },
    .{ "{ let % = %; ", " }\n" },
};

const leaves = [_][]const u8{
    "%;\n",
    "const { %, a: [%, ...%] } = %;\n",
    "enum % { %, b = % }\n",
    "function %() { var % = %; }\n",
    "interface %<%> { [%]: %; b: typeof % }\n",
    "let % = %;\n",
    "type %<%> = { [% in %]: % };\n",
    "type %<%> = % extends (infer % extends %) ? % : %;\n",
    "var % = %, { a: %, b: [%] } = %;\n",
    "var %: %;\n",
};

const member_keys = [_][]const u8{ "'1'", "'a'", "0x1", "1", "[\"a\"]", "[1]", "a", "b", "c" };
const name_letters = "ABCDEFGPQ";
const prelude = "interface P {}\ndeclare const Q: any;\n";
const program_count: u32 = 300;

fn scope_itself(table: *const Table, node: u32) u32 {
    assert(node < table.tree.count());
    assert(!table.exhausted);

    return node;
}

fn expect_resolutions(table: *const Table) !void {
    const tree = table.tree;

    assert(tree.count() > 0);
    assert(!table.exhausted);

    for (0..tree.count()) |position| {
        const node: u32 = @intCast(position);

        switch (tree.kind_at(node)) {
            .identifier_node, .type_identifier => {},
            else => continue,
        }

        const name = names.symbol_name(table.context, tree, node) orelse continue;

        for ([_]u32{ flag.type_parameter, flag.types, flag.value }) |meaning| {
            const wanted: resolve.Wanted = .{ .meaning = meaning, .name = name };
            const plain = resolve.climb_from(table, node, wanted, scope_itself);

            try std.testing.expectEqual(plain, resolve.resolve_from(table, node, wanted));
        }
    }
}

fn infer_climbed(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .infer_type);

    var inner = node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(inner) orelse return null;

        if (tree.kind_at(parent) == .conditional_type) {
            if (scan.child_at(tree, .{ .node = parent, .target = 1 }) == inner) return parent;
        }

        inner = parent;
    }

    unreachable;
}

fn expect_infers(table: *const Table) !u32 {
    const tree = table.tree;
    var found: u32 = 0;

    assert(tree.count() > 0);
    assert(!table.exhausted);

    for (0..tree.count()) |position| {
        const node: u32 = @intCast(position);
        if (tree.kind_at(node) != .infer_type) continue;

        const climbed = infer_climbed(tree, node);

        try std.testing.expectEqual(climbed, table.infer_conditional(node));

        found += @intFromBool(climbed != null);
    }

    assert(found <= tree.count());

    return found;
}

fn expect_member(table: *const Table, body: u32, name: *const names.MemberName) !void {
    const tree = table.tree;

    assert(tree.kind_at(body) == .enum_body);
    assert(name.atom.text.len <= table.context.source.len);

    var child = tree.child_first_of(body);
    var distance: u32 = 0;
    var initializer: u32 = symbols.none;
    const held = member_index.find(table, body, name);

    for (0..tree.count()) |_| {
        const member = child orelse break;
        const assigned = tree.kind_at(member) == .enum_assignment;
        const key = if (assigned) tree.child_first_of(member).? else member;

        if (assigned) {
            distance = 0;
            initializer = tree.sibling_next_of(key).?;
        }

        if (names.symbol_name(table.context, tree, key)) |written| {
            if (written.eql(name)) {
                try std.testing.expectEqual(body, held.?.body);
                try std.testing.expectEqual(distance, held.?.distance);
                try std.testing.expectEqual(initializer, held.?.initializer);
                try std.testing.expectEqual(member, held.?.node);

                return;
            }
        }

        child = tree.sibling_next_of(member);
        distance += 1;
    }

    try std.testing.expectEqual(null, held);
}

fn expect_pattern(names_found: *std.ArrayList(u32), tree: *const Tree, pattern: u32) !void {
    assert(pattern < tree.count());
    assert(names_found.items.len <= tree.count());

    var targets: nodes.PatternBindings = .init(tree, pattern);

    for (0..tree.count()) |_| {
        const name = targets.next(tree) orelse return;

        try names_found.append(std.testing.allocator, name);
    }

    unreachable;
}

fn append_statement_names(
    context: *const Context,
    tree: *const Tree,
    root: u32,
    found: *std.ArrayList(u32),
) !void {
    assert(root < tree.count());
    assert(found.items.len == 0);

    var statements: nodes.Statements = .init(tree, root);

    for (0..tree.count() + 1) |_| {
        const statement = statements.next(tree) orelse return;

        switch (tree.kind_at(statement)) {
            .for_in_statement => {
                const kind = nodes.for_in_declaration_kind(context, tree, statement);
                if (kind != .variable_declaration) continue;

                try expect_pattern(found, tree, tree.child_first_of(statement).?);
            },
            .variable_declaration => {
                var child = tree.child_first_of(statement);

                for (0..tree.count()) |_| {
                    const declarator = child orelse break;

                    try expect_pattern(found, tree, tree.child_first_of(declarator).?);

                    child = tree.sibling_next_of(declarator);
                }
            },
            else => {},
        }
    }

    unreachable;
}

fn expect_hoisted(context: *const Context, tree: *const Tree) !u32 {
    const gpa = std.testing.allocator;
    var expected: std.ArrayList(u32) = .empty;
    defer expected.deinit(gpa);

    var found: u32 = 0;
    var hoisted: Hoisted = .{};

    assert(tree.count() > 0);
    assert(context.scratch.used <= context.scratch.bytes.len);

    hoisted.collect(context, tree);

    for (0..tree.count()) |position| {
        const root: u32 = @intCast(position);

        switch (tree.kind_at(root)) {
            .for_in_statement, .for_statement, .if_statement, .statement_block => {},
            .switch_body, .variable_declaration => {},
            else => continue,
        }

        expected.clearRetainingCapacity();
        try append_statement_names(context, tree, root, &expected);

        for (letter_nodes(tree)) |wanted| {
            const name = wanted orelse continue;
            const text = context.node_text(tree, name);
            var matches = hoisted.find(context, tree, .{ .name = name, .root = root });

            for (expected.items) |held| {
                if (!std.mem.eql(u8, context.node_text(tree, held), text)) continue;

                const actual = matches.next();

                try std.testing.expectEqual(held, actual);

                found += 1;
            }

            const surplus = matches.next();

            try std.testing.expectEqual(null, surplus);
        }
    }

    assert(found == 0 or hoisted.count > 0);

    return found;
}

fn letter_nodes(tree: *const Tree) [name_letters.len]?u32 {
    var count: u32 = 0;
    var result: [name_letters.len]?u32 = @splat(null);

    assert(tree.count() > 0);

    for (0..tree.count()) |position| {
        if (count == result.len) break;
        if (tree.kind_at(@intCast(position)) != .identifier_node) continue;

        result[count] = @intCast(position);
        count += 1;
    }

    assert(count <= result.len);

    return result;
}

test "a climb that passes many scopes at once finds what a climb through each finds" {
    const gpa = std.testing.allocator;
    var fixture: Fixture = undefined;

    try fixture.init(gpa);
    defer fixture.deinit(gpa);

    var hoisted: u32 = 0;
    var passed: u32 = 0;
    var prng: std.Random.DefaultPrng = .init(std.testing.random_seed);
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    for (0..program_count) |_| {
        source.clearRetainingCapacity();

        var nest: Nest = .{ .buffer = &source, .gpa = gpa, .random = prng.random() };

        try nest.write();

        errdefer std.debug.print("{s}\n", .{source.items});

        try fixture.build(source.items);

        var scratch: Scratch = .init(fixture.scratch);
        const context = fixture.context_of(&scratch, source.items);

        hoisted += try expect_hoisted(&context, &fixture.tree);

        const table: Table = .init(&context, &fixture.tree, true);

        try expect_resolutions(&table);

        passed += @intFromBool(table.answers_of().ascents.root != symbols.none);
    }

    try std.testing.expect(hoisted > program_count);
    try std.testing.expect(passed > program_count / 4);
}

test "the conditional type of an inferred name is the nearest that compares it" {
    const gpa = std.testing.allocator;
    var fixture: Fixture = undefined;

    try fixture.init(gpa);
    defer fixture.deinit(gpa);

    var found: u32 = 0;
    var prng: std.Random.DefaultPrng = .init(std.testing.random_seed);
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    for (0..program_count) |_| {
        source.clearRetainingCapacity();

        var program: Program = .{ .buffer = &source, .gpa = gpa, .random = prng.random() };

        try program.write();

        errdefer std.debug.print("{s}\n", .{source.items});

        try fixture.build(source.items);

        var scratch: Scratch = .init(fixture.scratch);
        const context = fixture.context_of(&scratch, source.items);
        const table: Table = .init(&context, &fixture.tree, true);

        found += try expect_infers(&table);
    }

    try std.testing.expect(found > program_count);
}

test "a member found in the index is the first that a scan of the body finds" {
    const gpa = std.testing.allocator;
    var fixture: Fixture = undefined;

    try fixture.init(gpa);
    defer fixture.deinit(gpa);

    var prng: std.Random.DefaultPrng = .init(std.testing.random_seed);
    const random = prng.random();
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    for (0..program_count) |_| {
        source.clearRetainingCapacity();

        for (0..3) |_| {
            try source.appendSlice(gpa, "enum E { ");

            for (0..random.uintLessThan(u32, 12)) |_| {
                const key = member_keys[random.uintLessThan(u32, member_keys.len)];

                try source.appendSlice(gpa, key);
                try source.appendSlice(gpa, if (random.boolean()) " = 1, " else ", ");
            }

            try source.appendSlice(gpa, "}\n");
        }

        errdefer std.debug.print("{s}\n", .{source.items});

        try fixture.build(source.items);

        var scratch: Scratch = .init(fixture.scratch);
        const context = fixture.context_of(&scratch, source.items);
        const tree = &fixture.tree;
        const table: Table = .init(&context, tree, true);

        for (0..tree.count()) |position| {
            const body: u32 = @intCast(position);
            if (tree.kind_at(body) != .enum_body) continue;

            for (0..tree.count()) |other| {
                const name = names.symbol_name(&context, tree, @intCast(other)) orelse continue;

                try expect_member(&table, body, &name);
            }
        }
    }
}

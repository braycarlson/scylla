const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Calls = @import("../calls.zig").Calls;
const Front = @import("../front.zig").Front;
const ReceiverShapes = javascript.ReceiverShapes;
const Shape = @import("../calls.zig").Shape;
const SpineStep = javascript.SpineStep;
const Spines = @This();
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const javascript = @import("javascript.zig");

arm: ReceiverShapes,
entries: ArrayType(?Entry),
next: ReceiverShapes,
shapes: ArrayType(Shape),
sole: ReceiverShapes,
steps: ArrayType(Step),

pub const Entry = struct {
    branched: bool,
    hops: u8,
    shape_count: u16,
    shape_start: u32,
};

pub const Found = struct {
    branched: bool,
    hops: u32,
    shapes: []const Shape,
};

pub const Step = struct {
    action: SpineStep,
    node: ?u32,
};

pub const walk_steps_max: u32 = frame_depth_max;
const nodes_per_shape: u32 = 4;
const walks_nested_max: u32 = 2;

pub fn init(gpa: std.mem.Allocator, node_count_max: u32) std.mem.Allocator.Error!Spines {
    assert(node_count_max > 0);
    assert(walk_steps_max > 0);

    var entries: ArrayType(?Entry) = try .init(gpa, node_count_max);
    errdefer entries.deinit(gpa);

    const shape_count_max = @divFloor(node_count_max, nodes_per_shape) + javascript.targets_max;
    var shapes: ArrayType(Shape) = try .init(gpa, shape_count_max);
    errdefer shapes.deinit(gpa);

    const steps: ArrayType(Step) = try .init(gpa, walk_steps_max * walks_nested_max);

    return .{
        .arm = .{},
        .entries = entries,
        .next = .{},
        .shapes = shapes,
        .sole = .{},
        .steps = steps,
    };
}

pub fn deinit(spines: *Spines, gpa: std.mem.Allocator) void {
    assert(spines.steps.empty());
    assert(spines.entries.count() <= spines.entries.capacity());

    spines.steps.deinit(gpa);
    spines.shapes.deinit(gpa);
    spines.entries.deinit(gpa);
    spines.* = undefined;
}

pub fn create(gpa: std.mem.Allocator, node_count_max: u32) std.mem.Allocator.Error!*Spines {
    assert(node_count_max > 0);
    assert(walk_steps_max > 0);

    const spines = try gpa.create(Spines);
    errdefer gpa.destroy(spines);

    spines.* = try .init(gpa, node_count_max);

    return spines;
}

pub fn destroy(spines: *Spines, gpa: std.mem.Allocator) void {
    assert(spines.steps.empty());
    assert(spines.entries.count() <= spines.entries.capacity());

    spines.deinit(gpa);
    gpa.destroy(spines);
}

pub fn begin(spines: *Spines, node_count: u32) void {
    assert(node_count <= spines.entries.capacity());

    spines.clear();

    const entry_none: ?Entry = null;

    for (0..node_count) |_| spines.entries.push(entry_none);

    assert(spines.entries.count() == node_count);
}

pub fn clear(spines: *Spines) void {
    assert(spines.steps.empty());

    spines.entries.clear();
    spines.shapes.clear();

    assert(spines.shapes.empty());
}

pub fn entry_of(spines: *const Spines, node: u32) ?Entry {
    if (spines.entries.empty()) return null;

    assert(node < spines.entries.count());

    const entry = spines.entries.get(node) orelse return null;

    assert(entry.shape_start + entry.shape_count <= spines.shapes.count());

    return entry;
}

pub fn remember(spines: *Spines, node: u32, found: *const Found) void {
    assert(found.shapes.len <= javascript.targets_max);
    assert(found.hops <= std.math.maxInt(u8));

    if (spines.entries.empty()) return;

    assert(node < spines.entries.count());

    if (found.shapes.len > spines.shapes.unused_capacity()) return;

    const entry = &spines.entries.slice()[node];

    assert(entry.* == null);

    entry.* = .{
        .branched = found.branched,
        .hops = @intCast(found.hops),
        .shape_count = @intCast(found.shapes.len),
        .shape_start = spines.shapes.count(),
    };

    spines.shapes.push_slice(found.shapes);
}

pub fn shapes_of(spines: *const Spines, entry: *const Entry) []const Shape {
    assert(entry.shape_count <= javascript.targets_max);
    assert(entry.shape_start + entry.shape_count <= spines.shapes.count());

    return spines.shapes.const_slice()[entry.shape_start..][0..entry.shape_count];
}

test "an expression keeps its shapes whatever was asked before it" {
    const gpa = std.testing.allocator;
    var source: std.Random.DefaultPrng = .init(std.testing.random_seed);
    const random = source.random();
    var fixture: Fixture = undefined;

    try fixture.init(gpa);
    defer fixture.deinit(gpa);

    var program: Program = .{ .buffer = undefined, .random = random, .spare = undefined };
    var text: [program_bytes_max]u8 = undefined;
    var resolved: u32 = 0;

    for (0..round_count) |_| {
        var out: std.Io.Writer = .fixed(&text);

        try program.write(&out);
        try fixture.parse(out.buffered());

        for ([_]Order{ .backward, .forward, .shuffled }) |order| {
            resolved += fixture.expect_agreement(order, random) catch |err| {
                std.debug.print("{t}: {s}\n", .{ order, out.buffered() });

                return err;
            };
        }
    }

    try std.testing.expect(resolved > round_count);
}

const Fixture = struct {
    front: Front,
    nodes: [capacity_test.node_count_max]u32,
    plain: Calls,
    scratch: Front.Scratch,
    tables: Calls,

    fn init(fixture: *Fixture, gpa: std.mem.Allocator) !void {
        try fixture.scratch.init(gpa, &capacity_test, .initOne(.typescript));
        errdefer fixture.scratch.deinit(gpa);

        try fixture.front.init(gpa, &capacity_test, .typescript);
        errdefer fixture.front.deinit(gpa);

        try fixture.plain.init(gpa, capacity_tables_test);
        errdefer fixture.plain.deinit(gpa);

        try fixture.tables.init(gpa, capacity_tables_test);

        assert(fixture.tables.spines.entries.empty());
        assert(fixture.plain.spines.entries.empty());
    }

    fn deinit(fixture: *Fixture, gpa: std.mem.Allocator) void {
        assert(fixture.plain.spines.entries.empty());
        assert(fixture.front.outcome != null);

        fixture.tables.deinit(gpa);
        fixture.plain.deinit(gpa);
        fixture.front.deinit(gpa);
        fixture.scratch.deinit(gpa);
        fixture.* = undefined;
    }

    fn expect_agreement(fixture: *Fixture, order: Order, random: std.Random) !u32 {
        const front = &fixture.front;
        const node_count = front.node_count();
        const nodes = fixture.nodes[0..node_count];

        assert(node_count > 0);

        for (nodes, 0..) |*node, index| node.* = @intCast(index);

        switch (order) {
            .backward => std.mem.reverse(u32, nodes),
            .forward => {},
            .shuffled => random.shuffle(u32, nodes),
        }

        fixture.tables.spines.begin(node_count);

        var found: ReceiverShapes = .{};
        var resolved: u32 = 0;
        var wanted: ReceiverShapes = .{};

        for (nodes) |node| {
            const view = front.view(node).?;

            javascript.receiver_shapes_of(&fixture.plain, front, view, &wanted);
            javascript.receiver_shapes_of(&fixture.tables, front, view, &found);

            try std.testing.expectEqualSlices(Shape, wanted.slice(), found.slice());

            resolved += wanted.count;
        }

        assert(fixture.plain.spines.entries.empty());
        assert(fixture.tables.spines.entries.count() == node_count);
        assert(resolved <= node_count * javascript.targets_max);

        return resolved;
    }

    fn parse(fixture: *Fixture, source: []const u8) !void {
        assert(source.len > 0);

        try fixture.front.parse(&fixture.scratch, .of(.typescript), source, &options_test);

        for (fixture.front.diagnostics()) |diagnostic| {
            try std.testing.expect(diagnostic.is_semantic);
        }

        fixture.plain.build(&fixture.front, &returns_test);
        fixture.plain.spines.clear();
        fixture.tables.build(&fixture.front, &returns_test);

        assert(fixture.front.outcome.? == .complete);
    }
};

const Order = enum {
    backward,
    forward,
    shuffled,
};

const Program = struct {
    buffer: [program_bytes_max]u8,
    random: std.Random,
    spare: [program_bytes_max]u8,

    const bases = [_][]const u8{
        "B",
        "B.s()",
        "new A()",
        "new B()",
        "p",
        "q",
        "this",
        "unknown",
        "v0",
        "v1",
        "v2",
        "v3",
        "w",
    };

    const statements = [_][2][]const u8{
        .{ "const v0 = ", ";\n" },
        .{ "const v1 = ", ";\n" },
        .{ "const [v2] = ", ";\n" },
        .{ "const { e: v3 } = ", ";\n" },
        .{ "const link0 = ", ";\n" },
        .{ "for (const w of ", ") { w.a().g; }\n" },
        .{ "if (v0 instanceof B) { ", "; v0.f().c(); }\n" },
        .{ "if (!(p.e instanceof B)) return; p.e.f(); ", ";\n" },
        .{ "return ", ";\n" },
    };

    const wraps = [_][2][]const u8{
        .{ "", "!" },
        .{ "", ".a()" },
        .{ "", ".b()" },
        .{ "", ".c()" },
        .{ "", ".e" },
        .{ "", ".f()" },
        .{ "", ".g" },
        .{ "", ".m" },
        .{ "", ".t" },
        .{ "", "[\"a\"]()" },
        .{ "", "[\"e\"]" },
        .{ "", "[0]" },
        .{ "", "[1]" },
        .{ "(", " ?? v1)" },
        .{ "(", " as B)" },
        .{ "(", ")" },
        .{ "(await ", ")" },
        .{ "(v0 ? ", " : new B())" },
        .{ "(v0 ? new A() : ", ")" },
        .{ "(v2 || ", ")" },
        .{ "Array.from(", ")" },
        .{ "[", ", new A()]" },
        .{ "[...", "]" },
        .{ "[new B(), ", "]" },
    };

    fn write(program: *Program, out: *std.Io.Writer) !void {
        try out.writeAll(classes_test);
        try out.writeAll("class C extends B {\n    async r(p: A, q?: B) {\n");

        for (statements) |statement| {
            const written = try program.expression();

            try out.writeAll(statement[0]);
            try out.writeAll(written);
            try out.writeAll(statement[1]);
        }

        for (1..link_count) |index| {
            try out.print("const link{d} = link{d}.a();\n", .{ index, index - 1 });
        }

        try out.writeAll("    }\n}\n");

        assert(out.end > classes_test.len);
        assert(out.end < program_bytes_max);
    }

    fn expression(program: *Program) ![]const u8 {
        const base = bases[program.random.uintLessThan(u32, bases.len)];
        const wrap_count = program.random.uintLessThan(u32, wrap_count_max);
        var current: []u8 = &program.buffer;
        var other: []u8 = &program.spare;
        var length = base.len;

        assert(current.len == other.len);

        @memcpy(current[0..base.len], base);

        for (0..wrap_count) |_| {
            const wrap = wraps[program.random.uintLessThan(u32, wraps.len)];
            const text = try std.mem.print(other, "{s}{s}{s}", .{
                wrap[0],
                current[0..length],
                wrap[1],
            });

            length = text.len;
            std.mem.swap([]u8, &current, &other);
        }

        assert(length >= base.len);

        return current[0..length];
    }
};

const classes_test =
    \\class A {
    \\    e: B = new B();
    \\    m: Map<string, B> = new Map();
    \\    t: [A, B];
    \\    a(): A { return this; }
    \\    b(): Promise<B> { return null; }
    \\    c(): B[] { return []; }
    \\    get g(): B { return this.e; }
    \\}
    \\class B extends A {
    \\    f(): A | B { return this; }
    \\    static s(): B { return new B(); }
    \\}
    \\
;

const capacity_tables_test: Calls.Capacity = .{
    .edge_count_max = 256,
    .function_count_max = 64,
    .node_count_max = capacity_test.node_count_max,
};

const capacity_test: Front.Capacity = .{
    .diagnostic_count_max = 1 << 6,
    .event_count_max = 1 << 14,
    .node_count_max = 1 << 12,
    .semantic = .{
        .binding_count_max = 1 << 10,
        .fact_count_max = 1 << 8,
        .reference_count_max = 1 << 10,
        .scope_count_max = 1 << 8,
    },
    .tag_count_max = 1 << 8,
    .token_count_max = 1 << 12,
};

const options_test: Front.Options = .{
    .globals = &.{},
    .python_version = .py310,
    .vocabulary = .empty,
};

const returns_test: Calls.Returns = .{
    .nothing_words = &.{},
    .optional_markers = &.{},
    .spelled = true,
};

const link_count: u32 = 12;
const program_bytes_max: u32 = 1 << 13;
const round_count: u32 = 32;
const wrap_count_max: u32 = 12;

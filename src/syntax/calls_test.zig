const std = @import("std");
const assert = std.debug.assert;
const Calls = @import("calls.zig").Calls;
const Front = @import("front.zig").Front;
const FrontCapacity = @import("front.zig").Front.Capacity;
const Language = @import("language.zig").Language;
const Options = @import("front.zig").Front.Options;
const PythonVersion = @import("python.zig").stdlib.PythonVersion;
const Scratch = @import("front.zig").Front.Scratch;
const python_call_targets = @import("front.zig").python_call_targets;

const Built = struct {
    front: Front,
    scratch: Scratch,
    tables: Calls,

    fn init(
        built: *Built,
        language: Language,
        source: []const u8,
        returns: *const Calls.Returns,
    ) !void {
        assert(source.len <= std.math.maxInt(u32));
        assert(returns.nothing_words.len <= std.math.maxInt(u32));

        try built.init_for(language, source, returns, &options_test);
    }

    fn init_for(
        built: *Built,
        language: Language,
        source: []const u8,
        returns: *const Calls.Returns,
        options: *const Options,
    ) !void {
        const gpa = std.testing.allocator;

        assert(source.len <= std.math.maxInt(u32));
        assert(language != .css);

        try built.scratch.init(gpa, &capacity_test, .initOne(language));
        errdefer built.scratch.deinit(gpa);

        try built.front.init(gpa, &capacity_test, language);
        errdefer built.front.deinit(gpa);

        try built.front.parse(&built.scratch, .of(language), source, options);

        try built.tables.init(gpa, capacity_tables_test);
        built.tables.build(&built.front, returns);
    }

    fn deinit(built: *Built) void {
        const gpa = std.testing.allocator;

        assert(built.front.outcome.? == .complete);
        assert(built.tables.rows.count() <= capacity_tables_test.function_count_max);

        built.tables.deinit(gpa);
        built.front.deinit(gpa);
        built.scratch.deinit(gpa);
        built.* = undefined;
    }
};

const Nest = struct {
    depth: u32,
    header: []const u8,
    jump: []const u8,

    fn write(nest: *const Nest, out: *std.Io.Writer, is_function: bool) !void {
        const start: u32 = if (is_function) 1 else 0;

        assert(nest.depth > 0);
        assert(nest.header.len > 0);

        try out.writeAll("def a(n): return n\ndef b(n): return n\ndef c(n): return n\n");

        if (is_function) try out.writeAll("def main(x, y):\n");

        try line_write(out, start, "f = a");
        try line_write(out, start, "try:");
        try line_write(out, start + 1, "f = b");
        try line_write(out, start, "finally:");

        for (0..nest.depth) |level| {
            try line_write(out, start + 1 + @as(u32, @intCast(level)), nest.header);
        }

        try line_write(out, start + 1 + nest.depth, "if y: f = c");
        try line_write(out, start + 1 + nest.depth, nest.jump);
        try line_write(out, start, "for x in [f(1) for z in y]: f = c");
        try line_write(out, start, "f(2)");
    }

    fn line_write(out: *std.Io.Writer, indent: u32, line: []const u8) !void {
        assert(indent < indent_count_max);
        assert(line.len > 0);

        try out.splatByteAll(' ', indent);
        try out.print("{s}\n", .{line});
    }
};

const indent_count_max: u32 = 64;
const nest_length_max: u32 = 1 << 13;

const capacity_test: FrontCapacity = .{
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

const options_test: Options = .{
    .globals = &.{},
    .python_version = .py310,
    .vocabulary = .empty,
};

const returns_test: Calls.Returns = .{
    .nothing_words = &.{"None"},
    .optional_markers = &.{ "Option<", "Result<" },
    .spelled = true,
};

const capacity_tables_test: Calls.Capacity = .{
    .edge_count_max = 256,
    .function_count_max = 64,
    .node_count_max = capacity_test.node_count_max,
};

test "python base class, super, and overload methods resolve" {
    const source = "from typing import overload\n\nclass Base:\n    def ping(self):\n" ++
        "        return 1\n\n    def walk(self):\n        return 2\n\nclass Held(Base):\n" ++
        "    @overload\n    def run(self, x: int) -> int: ...\n\n    def run(self, x):\n" ++
        "        return self.ping()\n\n    def walk(self):\n" ++
        "        return super().walk() + super(Held, self).walk() + self.run(1)\n";

    var built: Built = undefined;
    try built.init(.python, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    const base_ping = tables.method_of(&.{ .held = "Base", .name = "ping" }).?;
    const held_run = tables.method_of(&.{ .held = "Held", .name = "run" }).?;
    const held_walk = tables.method_of(&.{ .held = "Held", .name = "walk" }).?;

    try std.testing.expectEqual(
        base_ping,
        tables.method_of(&.{
            .held = "Held",
            .name = "ping",
        }).?,
    );
    try std.testing.expect(!held_run.overload);
    try std.testing.expect(!held_walk.recursive);
    try expect_edges(tables, source, held_run, &.{.{ "Base", "ping" }});
    try expect_edges(tables, source, held_walk, &.{
        .{ "Base", "walk" },
        .{ "Base", "walk" },
        .{ "Held", "run" },
    });
    try expect_receiver_types(.python, source, &.{
        .{ "self", "Held" },
        .{ "super()", "Base" },
        .{ "super(Held, self)", "Base" },
        .{ "self", "Held" },
    });
}

test "python quoted and optional annotations resolve" {
    const source = "from typing import Annotated, Optional, Union\nimport typing\n\n" ++
        "class Held:\n    def run(self):\n        return 1\n\nclass Box:\n" ++
        "    slot: \"Held\"\n\ndef build() -> \"Optional[Held]\":\n    return Held()\n\n" ++
        "def go(a: \"Held\", b: 'Held', c: \"Held | None\", d: None | Held,\n" ++
        "       e: Optional[Held], f: typing.Optional[\"Held\"],\n" ++
        "       g: Union[None, Held], h: Annotated[Held, 1], box: Box):\n" ++
        "    a.run()\n    b.run()\n    c.run()\n    d.run()\n    e.run()\n" ++
        "    f.run()\n    g.run()\n    h.run()\n    box.slot.run()\n    build().run()\n";

    try expect_receiver_types(.python, source, &.{
        .{ "a", "Held" },
        .{ "b", "Held" },
        .{ "c", "Held" },
        .{ "d", "Held" },
        .{ "e", "Held" },
        .{ "f", "Held" },
        .{ "g", "Held" },
        .{ "h", "Held" },
        .{ "box.slot", "Held" },
        .{ "build()", "Held" },
    });
}

test "python loops, context, walrus, fallback, init fields, and isinstance resolve" {
    const source = "class Held:\n    def run(self):\n        return 1\n\nclass Box:\n" ++
        "    def __init__(self, held: Held):\n        self.held = held\n\n" ++
        "def go(items: list[Held], mapping: dict[str, Held], other, raw, box: Box, a, b):\n" ++
        "    for h in items:\n        h.run()\n    items[0].run()\n" ++
        "    for k, v in mapping.items():\n        v.run()\n" ++
        "    with Held() as w:\n        w.run()\n    if (m := Held()):\n        m.run()\n" ++
        "    chosen = other or Held()\n    chosen.run()\n    box.held.run()\n" ++
        "    if isinstance(raw, Held):\n        raw.run()\n" ++
        "    if isinstance(raw, Held):\n        raw = other\n        raw.run()\n" ++
        "    isinstance(a, Held) and a.run()\n    assert isinstance(b, Held)\n    b.run()\n" ++
        "    if not isinstance(other, Held):\n        return\n    other.run()\n";

    try expect_receiver_types(.python, source, &.{
        .{ "h", "Held" },
        .{ "items[0]", "Held" },
        .{ "mapping", "dict" },
        .{ "v", "Held" },
        .{ "w", "Held" },
        .{ "m", "Held" },
        .{ "chosen", "Held" },
        .{ "box.held", "Held" },
        .{ "raw", "Held" },
        .{ "raw", "null" },
        .{ "a", "Held" },
        .{ "b", "Held" },
        .{ "other", "Held" },
    });
}

test "python class scoping isolates local classes and nested functions" {
    const source = "class Held:\n    def run(self):\n        return 1\n\n" ++
        "def first():\n    class Held:\n        def run(self):\n            return 2\n" ++
        "    h = Held()\n    h.run()\n\ndef second():\n    class Held:\n        pass\n" ++
        "    h = Held()\n    h.run()\n\nclass Base:\n    def run(self):\n        return 3\n\n" ++
        "class Sub(Base):\n    def setup(self):\n        def run():\n" ++
        "            return self.run()\n        return run()\n";

    var built: Built = undefined;
    try built.init(.python, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    const base_run = tables.method_of(&.{ .held = "Base", .name = "run" }).?;

    try std.testing.expectEqual(null, tables.method_of(&.{ .held = "Held", .name = "run" }));
    try expect_edges(tables, source, tables.function_of("first").?, &.{.{ "Held", "run" }});
    try std.testing.expectEqual(0, tables.edges_of(tables.function_of("second").?).len);
    try std.testing.expectEqual(base_run, tables.method_of(&.{ .held = "Sub", .name = "run" }).?);

    var checked = false;

    for (tables.functions()) |*function| {
        if (function.container != null) continue;
        if (!std.mem.eql(u8, function.name.text(source), "run")) continue;

        try std.testing.expect(!function.recursive);
        try expect_edges(tables, source, function, &.{.{ "Base", "run" }});
        checked = true;
    }

    try std.testing.expect(checked);
}

test "python async function returns coroutine until awaited" {
    const source = "class Held:\n    def send(self, x):\n        return x\n\n" ++
        "    def close(self):\n        pass\n\nasync def build() -> Held:\n" ++
        "    return Held()\n\nasync def go():\n    build().send(None)\n" ++
        "    coro = build()\n    coro.close()\n    (await build()).send(None)\n" ++
        "    held = await build()\n    held.send(None)\n";

    try expect_receiver_types(.python, source, &.{
        .{ "build()", "null" },
        .{ "coro", "null" },
        .{ "(await build())", "Held" },
        .{ "held", "Held" },
    });
}

test "zig outer Self and @This member resolve accurately" {
    const source = "const Outer = struct {\n    const Self = " ++ "@This();\n" ++
        "    const Note = struct {\n        pub fn mark(n: *Note) void { _ = n; }\n    };\n" ++
        "    note: ?@This().Note,\n    pub fn flush(o: *Outer) void { _ = o; }\n" ++
        "    pub const Slice = struct {\n        owner: *Self,\n" ++
        "        pub fn poke(s: *Slice) void { s.owner.flush(); }\n    };\n" ++
        "    pub fn ping(o: *Outer) void { o.note.?.mark(); }\n};\n";

    try expect_receiver_types(.zig, source, &.{ .{ "s.owner", "Outer" }, .{ "o.note.?", "Note" } });
}

test "zig duplicate Self generics and nested leaf names keep edges" {
    const source = "fn List(comptime T: type) type {\n    return struct {\n" ++
        "        const Self = " ++ "@This();\n        x: T,\n" ++
        "        pub fn size(self: *Self) u32 { _ = self; return 0; }\n" ++
        "        pub fn reserve(self: *Self) u32 { return self.size(); }\n    };\n}\n" ++
        "fn Map(comptime K: type) type {\n    return struct {\n" ++
        "        const Self = " ++ "@This();\n        k: K,\n" ++
        "        pub fn size(self: *Self) u32 { _ = self; return 0; }\n" ++
        "        pub fn reserve(self: *Self) u32 { return self.size(); }\n    };\n}\n" ++
        "const Node = struct {\n    pub const Index = struct {\n" ++
        "        pub fn id(i: Index) u32 { _ = i; return 0; }\n" ++
        "        pub fn step(i: Index) u32 { return i.id(); }\n    };\n};\n" ++
        "const Edge = struct {\n    pub const Index = struct {\n" ++
        "        pub fn id(i: Index) u32 { _ = i; return 1; }\n" ++
        "        pub fn step(i: Index) u32 { return i.id(); }\n    };\n};\n";

    var built: Built = undefined;
    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    const list_result = tables.method_of(&.{ .held = "List", .name = "reserve" }).?;
    const map_result = tables.method_of(&.{ .held = "Map", .name = "reserve" }).?;
    try expect_edges(tables, source, list_result, &.{.{ "List", "size" }});
    try expect_edges(tables, source, map_result, &.{.{ "Map", "size" }});

    var index_steps: u32 = 0;

    for (tables.functions()) |*function| {
        if (!std.mem.eql(u8, function.name.text(source), "step")) continue;

        const edges = tables.edges_of(function);
        try std.testing.expectEqual(1, edges.len);

        const target = tables.functions()[edges[0].target];
        try std.testing.expectEqual(function.container_node, target.container_node);
        index_steps += 1;
    }

    try std.testing.expectEqual(2, index_steps);
}

test "zig decl literal calls resolve across result locations" {
    const source = "const Node = struct {\n    pub fn init(n: u32) Node {\n" ++
        "        if (n > 0) return .init(n - 1);\n        return .{};\n    }\n};\n" ++
        "const Holder = struct {\n    node: Node = .init(0),\n" ++
        "    pub fn set(h: *Holder, n: Node) void { h.node = n; }\n};\n" ++
        "fn take(n: Node) void { _ = n; }\n" ++
        "fn go(ptr: *Node, h: *Holder) Node {\n    const a: Node = .init(1);\n" ++
        "    ptr.* = .init(2);\n    const b: Holder = .{ .node = .init(3) };\n" ++
        "    take(.init(4));\n    h.set(.init(5));\n    _ = a;\n    _ = b;\n" ++
        "    return .init(6);\n}\n";

    var built: Built = undefined;
    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    try std.testing.expect(tables.method_of(&.{ .held = "Node", .name = "init" }).?.recursive);
    try expect_edges(tables, source, tables.function_of("go").?, &.{
        .{ "Node", "init" },
        .{ "Node", "init" },
        .{ "Node", "init" },
        .{ "", "take" },
        .{ "Node", "init" },
        .{ "Holder", "set" },
        .{ "Node", "init" },
        .{ "Node", "init" },
    });
}

test "zig union captures, branches, allocators, @as, consts, grids, and aliases resolve" {
    const source = "const Pool = struct {\n    count: u32,\n" ++
        "    const empty = Pool{ .count = 0 };\n" ++
        "    pub fn reserve(p: *const Pool) void { _ = p; }\n};\n" ++
        "const Alias = Pool;\nconst Tree = union(enum) { pool: *Pool, none };\n" ++
        "fn go(tree: Tree, f: bool, a: *Pool, b: *Pool, gpa: anytype, raw: anytype,\n" ++
        "      grid: [][]Pool, alias: *Alias) !void {\n" ++
        "    switch (tree) { .pool => |p| p.reserve(), .none => {} }\n" ++
        "    const c1 = if (f) a else b;\n    c1.reserve();\n" ++
        "    const c2 = switch (f) { true => a, false => b };\n    c2.reserve();\n" ++
        "    const c3 = blk: { break :blk a; };\n    c3.reserve();\n" ++
        "    const c4 = try gpa.create(Pool);\n    c4.reserve();\n" ++
        "    const c5 = @as(*Pool, @ptrCast(raw));\n    c5.reserve();\n" ++
        "    Pool.empty.reserve();\n    grid[0][1].reserve();\n    alias.reserve();\n}\n";

    try expect_receiver_types(.zig, source, &.{
        .{ "p", "Pool" },
        .{ "c1", "Pool" },
        .{ "c2", "Pool" },
        .{ "c3", "Pool" },
        .{ "gpa", "null" },
        .{ "c4", "Pool" },
        .{ "c5", "Pool" },
        .{ "Pool.empty", "Pool" },
        .{ "grid[0][1]", "Pool" },
        .{ "alias", "Pool" },
    });
}

test "zig std container elements and iterators resolve" {
    const source = "const std = @import(\"std\");\nconst ArrayList = std.ArrayList;\n" ++
        "const Pool = struct { pub fn reserve(p: *Pool) void { _ = p; } };\n" ++
        "fn go(pools: ArrayList(Pool), map: std.AutoHashMap(u32, *Pool), gpa: anytype) void {\n" ++
        "    pools.items[0].reserve();\n    for (pools.items) |*p| p.reserve();\n" ++
        "    var owned = std.ArrayList(Pool).init(gpa);\n    owned.getLast().reserve();\n" ++
        "    owned.pop().?.reserve();\n    map.get(1).?.reserve();\n" ++
        "    map.getPtr(1).?.reserve();\n    var vit = map.valueIterator();\n" ++
        "    while (vit.next()) |p| p.reserve();\n    var eit = map.iterator();\n" ++
        "    while (eit.next()) |e| e.value_ptr.*.reserve();\n}\n";

    var built: Built = undefined;
    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    const expected: [8][2][]const u8 = @splat(.{ "Pool", "reserve" });
    try expect_edges(tables, source, tables.function_of("go").?, &expected);
}

test "zig quoted identifiers match unquoted method and field lookups" {
    const source = "const Node = struct {\n    @\"next\": ?*Node,\n" ++
        "    pub fn @\"type\"(n: *Node) u32 { _ = n; return 1; }\n" ++
        "    pub fn go(n: *Node) u32 { return n.type() + n.@\"type\"() + n.next.?.type(); }\n};\n";

    var built: Built = undefined;
    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    const by_plain = tables.method_of(&.{ .held = "Node", .name = "type" });
    const by_quoted = tables.method_of(&.{ .held = "Node", .name = "@\"type\"" });
    const expected: [3][2][]const u8 = @splat(.{ "Node", "@\"type\"" });
    try std.testing.expect(by_plain != null);
    try std.testing.expectEqual(by_plain, by_quoted);
    try expect_edges(
        tables,
        source,
        tables.method_of(&.{
            .held = "Node",
            .name = "go",
        }).?,
        &expected,
    );
}

test "qualified nested paths resolve inner type and unknown steps return null" {
    const zig_source = "const Outer = struct {\n" ++
        "    pub fn sign(o: Outer) u32 { _ = o; return 1; }\n" ++
        "    pub const Inner = struct {\n" ++
        "        pub fn init(v: u32) Inner { _ = v; return .{}; }\n" ++
        "        pub fn sign(i: Inner) u32 { _ = i; return 2; }\n    };\n};\n" ++
        "const Inner = Outer.Inner;\nfn go() u32 {\n" ++
        "    const a = Outer.Inner.init(1);\n    const b = Inner.init(2);\n" ++
        "    return a.sign() + b.sign();\n}\n";

    var zig_built: Built = undefined;
    try zig_built.init(.zig, zig_source, &returns_test);
    defer zig_built.deinit();

    try expect_edges(&zig_built.tables, zig_source, zig_built.tables.function_of("go").?, &.{
        .{ "Inner", "init" },
        .{ "Inner", "init" },
        .{ "Inner", "sign" },
        .{ "Inner", "sign" },
    });

    const py_source = "class Outer:\n    def sign(self):\n        return 1\n\n" ++
        "    class Inner:\n        def sign(self):\n            return 2\n\n" ++
        "class Order:\n    def delete(self):\n" ++
        "        orders = Order.objects.filter(parent=self)\n        orders.delete()\n\n" ++
        "def go():\n    inner = Outer.Inner()\n    inner.sign()\n";

    var py_built: Built = undefined;
    try py_built.init(.python, py_source, &returns_test);
    defer py_built.deinit();

    const del = py_built.tables.method_of(&.{ .held = "Order", .name = "delete" }).?;
    const py_go = py_built.tables.function_of("go").?;
    try std.testing.expect(!del.recursive);
    try std.testing.expectEqual(0, py_built.tables.edges_of(del).len);
    try expect_edges(&py_built.tables, py_source, py_go, &.{.{ "Inner", "sign" }});
}

test "a class attribute bound to a function of the module is found as its method" {
    const source =
        \\def stamp(path):
        \\    return path
        \\
        \\
        \\class Storage:
        \\    stamp = stamp
        \\
        \\    def run(self):
        \\        self.stamp()
        \\
    ;

    var built: Built = undefined;

    try built.init(.python, source, &returns_test);
    defer built.deinit();

    const stamp = built.tables.method_of(&.{ .held = "Storage", .name = "stamp" }).?;

    try std.testing.expectEqual(built.tables.function_of("stamp").?, stamp);
    try std.testing.expectEqual(null, stamp.container);
}

test "zig generic struct methods resolve without Self alias" {
    const source = "fn Box(comptime T: type) type {\n    return struct {\n        v: T,\n" ++
        "        pub fn make(v: T) @This() { return .{ .v = v }; }\n" ++
        "        pub fn reset(b: *@This()) void { b.v = 0; }\n    };\n}\n" ++
        "fn Wrap(comptime T: type) type {\n    const Held = struct {\n        v: T,\n" ++
        "        pub fn make(v: T) @This() { return .{ .v = v }; }\n" ++
        "        pub fn reset(h: *@This()) void { h.v = 0; }\n    };\n    return Held;\n}\n" ++
        "const BoxInt = Box(u32);\nconst WrapInt = Wrap(u32);\n" ++
        "fn go(a: *BoxInt, b: *Box(u32), c: *WrapInt) void {\n" ++
        "    var x = BoxInt.make(1);\n    var y = Box(u32).make(2);\n" ++
        "    var z = WrapInt.make(3);\n    a.reset();\n    b.reset();\n    c.reset();\n" ++
        "    x.reset();\n    y.reset();\n    z.reset();\n}\n";

    var built: Built = undefined;
    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    try expect_edges(tables, source, tables.function_of("go").?, &.{
        .{ "", "Box" },
        .{ "Box", "make" },
        .{ "", "Box" },
        .{ "Box", "make" },
        .{ "Held", "make" },
        .{ "Box", "reset" },
        .{ "Box", "reset" },
        .{ "Held", "reset" },
        .{ "Box", "reset" },
        .{ "Box", "reset" },
        .{ "Held", "reset" },
    });
}

test "python calls in defaults, annotations, and lambda defaults belong to the enclosing scope" {
    const source =
        \\def build():
        \\    return make()
        \\
        \\def make(cache=build()):
        \\    return cache
        \\
        \\def ann():
        \\    return int
        \\
        \\def annotated(x: ann()) -> ann():
        \\    pass
        \\
        \\def g():
        \\    return 1
        \\
        \\h = lambda x=g(): x
        \\
        \\def outer():
        \\    def inner(x=outer()):
        \\        return x
        \\    return inner()
        \\
    ;

    var built: Built = undefined;

    try built.init(.python, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    const build = tables.function_of("build").?;
    const make = tables.function_of("make").?;
    const annotated = tables.function_of("annotated").?;
    const h = tables.function_of("h").?;

    try std.testing.expect(!build.recursive);
    try std.testing.expect(!make.recursive);
    try std.testing.expectEqual(0, tables.edges_of(make).len);
    try std.testing.expectEqual(0, tables.edges_of(annotated).len);
    try std.testing.expectEqual(0, tables.edges_of(h).len);

    const outer = tables.function_of("outer").?;
    const inner = tables.function_of("inner").?;

    try std.testing.expect(outer.recursive);
    try std.testing.expect(!inner.recursive);
    try std.testing.expectEqual(0, tables.edges_of(inner).len);
    try expect_edges(tables, source, outer, &.{ .{ "", "outer" }, .{ "", "inner" } });
}

test "python calls through rebound and wrapped function names resolve accurately" {
    const source =
        \\import functools
        \\
        \\def other(n):
        \\    return 0
        \\
        \\def f(n):
        \\    global f
        \\    f = other
        \\    return f(n)
        \\
        \\def rec(n):
        \\    return rec(n - 1) if n else 0
        \\
        \\rec = functools.lru_cache(rec)
        \\h = other
        \\
        \\def via_alias(n):
        \\    return h(n)
        \\
        \\def orig(n):
        \\    return 1
        \\
        \\orig = other
        \\
        \\def via_rebind(n):
        \\    return orig(n)
        \\
        \\def cond(n):
        \\    global cond
        \\    if n == 0:
        \\        cond = other
        \\    return cond(n - 1)
        \\
    ;

    var built: Built = undefined;

    try built.init(.python, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    const f = tables.function_of("f").?;
    const rec = tables.function_of("rec").?;
    const via_alias = tables.function_of("via_alias").?;

    try std.testing.expect(!f.recursive);
    try expect_edges(tables, source, f, &.{.{ "", "other" }});
    try std.testing.expect(rec.recursive);
    try expect_edges(tables, source, rec, &.{.{ "", "rec" }});
    try expect_edges(tables, source, via_alias, &.{.{ "", "other" }});

    const via_rebind = tables.function_of("via_rebind").?;
    const cond = tables.function_of("cond").?;

    try expect_edges(tables, source, via_rebind, &.{.{ "", "other" }});
    try std.testing.expect(cond.recursive);
    try expect_edges(tables, source, cond, &.{ .{ "", "other" }, .{ "", "cond" } });
}

test "python calls through unpacked and global rebindings resolve accurately" {
    const source = "def f1(n):\n    return h1(n)\ndef g1(n):\n    return f1(n - 1)\n" ++
        "h1, k1 = g1, None\ndef f2(n):\n    return h2(n)\ndef g2(n):\n    return f2(n - 1)\n" ++
        "[h2] = [g2]\ndef f3(n):\n    return h3(n)\ndef g3(n):\n    return f3(n - 1)\n" ++
        "(h3) = g3\ndef f4(n):\n    return h4(n)\ndef g4(n):\n    return f4(n - 1)\n" ++
        "_, (a4, [h4]) = 0, (1, [g4])\ndef f5(n):\n    return h5(n)\ndef g5(n):\n" ++
        "    return f5(n - 1)\n*r5, h5 = 1, 2, g5\ndef f6(n):\n    return h6(n)\n" ++
        "h6, _ = lambda n: f6(n - 1), None\ndef fg(n):\n    return gg(n)\ndef inst():\n" ++
        "    global gg\n    gg = fg\ndef gg(n):\n    return n\ndef fa(n):\n    return ga(n)\n" ++
        "def ga(n):\n    return n\ndef insta():\n    global ga\n    ga, _ = fa, None\n" ++
        "def fl(n):\n    return gl(n)\ndef instl():\n    global gl\n" ++
        "    gl = lambda n: fl(n - 1)\ndef gl(n):\n    return n\ndef outer():\n" ++
        "    def fn(n):\n        return gn(n)\n    def gn(n):\n        return n\n" ++
        "    def instn():\n        nonlocal gn\n        gn = fn\n    instn()\n    return fn(3)\n";

    var built: Built = undefined;

    try built.init(.python, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;

    for ([_][2][]const u8{
        .{ "f1", "g1" },
        .{ "f2", "g2" },
        .{ "f3", "g3" },
        .{ "f4", "g4" },
        .{ "f5", "g5" },
        .{ "f6", "h6" },
    }) |pair| {
        try std.testing.expect(tables.function_of(pair[0]).?.recursive);
        try std.testing.expect(tables.function_of(pair[1]).?.recursive);
        try expect_edges(tables, source, tables.function_of(pair[0]).?, &.{.{ "", pair[1] }});
    }

    const fg = tables.function_of("fg").?;
    const fa = tables.function_of("fa").?;

    try std.testing.expect(fg.recursive);
    try expect_edges(tables, source, fg, &.{ .{ "", "fg" }, .{ "", "gg" } });
    try std.testing.expect(fa.recursive);
    try expect_edges(tables, source, fa, &.{ .{ "", "fa" }, .{ "", "ga" } });
    try std.testing.expect(tables.function_of("fl").?.recursive);

    const fn_inner = tables.function_of("fn").?;

    try std.testing.expect(fn_inner.recursive);
    try expect_edges(tables, source, fn_inner, &.{ .{ "", "fn" }, .{ "", "gn" } });
}

test "python calls follow the values that reach them" {
    const source =
        \\def a(n): return n
        \\def b(n): return n
        \\def c(n): return n
        \\def t(n): return n
        \\def loops(rows):
        \\    f = a
        \\    for x in rows:
        \\        f(1)
        \\        f = b
        \\    f(2)
        \\    while t(0):
        \\        f = c
        \\        if t(0): break
        \\        f = a
        \\    else:
        \\        f(3)
        \\    f(4)
        \\    while True:
        \\        f = b
        \\        if t(0): break
        \\    f(5)
        \\def tries():
        \\    f = a
        \\    try:
        \\        t(0)
        \\        f = b
        \\        t(0)
        \\    except ValueError:
        \\        f(6)
        \\        f = c
        \\    else:
        \\        f(7)
        \\    finally:
        \\        f(8)
        \\    f(9)
        \\    try:
        \\        f = a
        \\    finally:
        \\        f = b
        \\    f(10)
        \\def exits(rows):
        \\    f = a
        \\    if rows:
        \\        f = b
        \\        return f(11)
        \\    f(12)
        \\    for x in rows:
        \\        f = c
        \\        continue
        \\    f(14)
        \\    del f
        \\    f(15)
        \\def matches(x):
        \\    f = a
        \\    match x:
        \\        case 1: f = b
        \\        case 2 if (f := c) and t(0): pass
        \\        case _: f(16)
        \\    f(17)
        \\def later():
        \\    f = a
        \\    f = b
        \\    h = lambda x=f(19): x
        \\    g = lambda: f(18)
        \\    f = c
        \\    return g, h
        \\def shared():
        \\    f = a
        \\    def inner():
        \\        nonlocal f
        \\        f(20)
        \\        f = b
        \\    inner()
        \\    f(21)
        \\def choices(n):
        \\    f = a if n else (b)
        \\    f(22)
        \\    g = n and b or c
        \\    g(23)
        \\    [h], *_ = [c], 1
        \\    h(24)
        \\
    ;

    try expect_call_targets(source, .py314, &.{
        .{ "f(1)", "a b" },
        .{ "f(2)", "a b" },
        .{ "f(3)", "a b" },
        .{ "f(4)", "a b c" },
        .{ "f(5)", "b" },
        .{ "f(6)", "a b" },
        .{ "f(7)", "b" },
        .{ "f(8)", "a b c" },
        .{ "f(9)", "b c" },
        .{ "f(10)", "b" },
        .{ "f(11)", "b" },
        .{ "f(12)", "a" },
        .{ "f(14)", "a c" },
        .{ "f(15)", "" },
        .{ "f(16)", "a c" },
        .{ "f(17)", "a b c" },
        .{ "f(18)", "c" },
        .{ "f(19)", "b" },
        .{ "f(20)", "a b" },
        .{ "f(21)", "a b" },
        .{ "f(22)", "a b" },
        .{ "g(23)", "b c" },
        .{ "h(24)", "c" },
    });
}

test "python closures see the values current at the calls between two stores" {
    const source =
        \\def a(n): return n
        \\def b(n): return n
        \\def c(n): return n
        \\def early():
        \\    f = a
        \\    def inner(): return f(1)
        \\    inner()
        \\    f = b
        \\    f = c
        \\    return inner
        \\def before():
        \\    f = a
        \\    f(2)
        \\    f = b
        \\    def inner(): return f(3)
        \\    return inner
        \\def loops(rows):
        \\    for x in rows:
        \\        if x: inner()
        \\        f = b
        \\        def inner(): return f(4)
        \\        f = c
        \\    f = a
        \\    return inner
        \\def argument(run):
        \\    f = a
        \\    run(lambda: f(5))
        \\    f = b
        \\    return 0
        \\def shares():
        \\    f = a
        \\    def inner(): return f(6)
        \\    def store():
        \\        nonlocal f
        \\        f = b
        \\        inner()
        \\        f = c
        \\    inner()
        \\    store()
        \\    return inner
        \\def waits(rows):
        \\    f = a
        \\    def inner(): return f(7)
        \\    yield inner
        \\    f = b
        \\def header(rows):
        \\    for x in later(8):
        \\        def later(n): return n
    ;

    try expect_call_targets(source, .py314, &.{
        .{ "f(1)", "a c" },
        .{ "f(2)", "a" },
        .{ "f(3)", "b" },
        .{ "f(4)", "a c" },
        .{ "f(5)", "a b" },
        .{ "f(6)", "a b c" },
        .{ "f(7)", "a b" },
        .{ "later(8)", "" },
    });
}

test "python jumps in nested blocks leave a module the values a function has" {
    const headers = [_][]const u8{ "for x in y:", "while x:", "with y as x:" };
    const jumps = [_][]const u8{ "return 1", "yield x", "break", "continue", "f = c" };
    const depths = [_]u32{ 1, 2, 20 };

    for (headers) |header| {
        for (jumps) |jump| {
            for (depths) |depth| {
                const nest: Nest = .{ .depth = depth, .header = header, .jump = jump };
                const expected = try nest_targets(&nest, true);
                const found = try nest_targets(&nest, false);

                std.testing.expectEqual(expected, found) catch |err| {
                    std.debug.print("at {s} {s} {d}\n", .{ header, jump, depth });

                    return err;
                };
            }
        }
    }
}

test "python code after a return outside a function still gets a flow" {
    const sources = [_][]const u8{
        "with a as b:\n    return [x for x in y]\n    global x; " ++
            "x = (lambda: [await x for y in z])\n",
        "if f(x for x in (yield)):\n    return\n",
        "async for x in y:\n    class C: return\n    global x; x = ((yield) for i in x)\n",
        "if {(j := 1) for i in lambda: (j := 2)}:\n    return [i for i in (j := y)]\n",
        "async with a:\n    async def f():\n        pass\n    if x:\n        return 1\n" ++
            "        def f(x): pass\n",
    };

    for (sources) |source| {
        var built: Built = undefined;

        try built.init(.python, source, &returns_test);
        defer built.deinit();

        const flow = &built.front.tables.python.flow.?;

        try std.testing.expect(!flow.is_truncated);
        try std.testing.expect(flow.sites.count() > 0);
    }
}

test "a python comprehension without an element still gets a flow" {
    const sources = [_][]const u8{
        "def f():\n    e += [for]\n",
        "def f():\n    e += [for x in y]\n",
        "def f():\n    e += {for x in y}\n",
        "def f():\n    e += (for x in y)\n",
        "def f():\n    e += g(for x in y)\n",
        "def f():\n    e += [async for x in y]\n",
        "def f():\n    e += {**for x in y}\n",
        "def f():\n    e += [(for x in y)]\n",
        "def f():\n    e += lambda: [for x in y]\n",
        "def f():\n    e += f\"{for x in y}\"\n",
        "x = (for)\nx = 1\n",
        "total = 0\ntotal = sum(for x in items)\n",
    };

    for (sources) |source| {
        var built: Built = undefined;

        try built.init(.python, source, &returns_test);
        defer built.deinit();

        try std.testing.expect(built.front.has_diagnostics());
        try std.testing.expect(!built.front.tables.python.flow.?.is_truncated);
    }
}

test "a python match that holds no case still gets a flow" {
    const sources = [_][]const u8{
        "held = 1\nheld = 2\nmatch p:\n    e\n",
        "held = 1\nheld = 2\nmatch p:\n    held = 3\n    match held:\n        e\n",
        "held = 1\nheld = 2\nmatch p:\n    case 1:\n        pass\n    e\n",
        "held = 1\nheld = 2\nmatch p:\n    e\n    case 1:\n        held = 3\n    e()\n",
        "held = 1\nheld = 2\nmatch p:\n    case\n    case 1:\n        held = 3\n",
        "def f(p):\n    p += 1\n    match p:\n        return\n        case 1:\n            p = 2\n",
        "def f(p):\n    while p:\n        match p:\n            break\n            p = [for]\n",
    };

    for (sources) |source| {
        var built: Built = undefined;

        try built.init(.python, source, &returns_test);
        defer built.deinit();

        try std.testing.expect(built.front.has_diagnostics());
        try std.testing.expect(!built.front.tables.python.flow.?.is_truncated);
    }
}

test "python method calls follow aliases bound in the class body" {
    const source =
        \\class A:
        \\    def f(self, n): return self.h(n)
        \\    def g(self, n): return self.f(n - 1)
        \\    h, k = g, None
        \\class B(A):
        \\    def z(self, n): return self.h(n + 1), self.k(n)
        \\class C:
        \\    def f(self, n): return self.first(n), self.last(n), self.other(n)
        \\    def g(self, n): return self.f(n - 1)
        \\    def first(self, n): return n
        \\    first = g
        \\    last = g
        \\    def last(self, n): return n
        \\    [other] = [g]
        \\    other = None
        \\class D:
        \\    def g(self, n): return n
        \\    def p(self, n): return n
        \\    if A: either = g
        \\    else: either = p
        \\    (wrapped) = staticmethod(p)
        \\    held = lambda self, n: self.g(n + 2)
        \\    again = both = held
        \\    def q(self): return self.either(1), self.wrapped(2), self.again(3), self.both(4)
        \\def outer():
        \\    class E:
        \\        def g(self, n): return n
        \\        (h) = g
        \\    return E().h(3)
        \\def top(self, n): return n
        \\class F:
        \\    h = top
        \\    def f(self, n): return self.h(n + 3)
        \\
    ;

    try expect_call_targets(source, .py314, &.{
        .{ "self.h(n)", "A.g" },
        .{ "self.h(n + 1)", "A.g" },
        .{ "self.k(n)", "" },
        .{ "self.first(n)", "C.g" },
        .{ "self.last(n)", "C.last" },
        .{ "self.other(n)", "" },
        .{ "self.g(n + 2)", "D.g" },
        .{ "self.either(1)", "D.g D.p" },
        .{ "self.wrapped(2)", "D.p" },
        .{ "self.again(3)", "D.held" },
        .{ "self.both(4)", "D.held" },
        .{ "E().h(3)", "E.g" },
        .{ "self.h(n + 3)", "top" },
    });
}

test "python method calls take the innermost class and the narrowed receiver" {
    const source =
        \\class Outer:
        \\    class Inner:
        \\        def run(self): return self.stop(1)
        \\        def stop(self, n): return n
        \\    def run(self): return self.stop(2)
        \\    def stop(self, n): return n
        \\class Other:
        \\    def stop(self, n): return n
        \\def narrow(x: Outer, y: Outer):
        \\    if isinstance( (x), Other): x.stop(3)
        \\    if isinstance(y, Other): x.stop(4)
        \\    y.stop(5)
        \\first = second = lambda n: n
        \\def last(): return first(6), second(7)
    ;

    try expect_call_targets(source, .py314, &.{
        .{ "self.stop(1)", "Inner.stop" },
        .{ "self.stop(2)", "Outer.stop" },
        .{ "x.stop(3)", "Other.stop" },
        .{ "x.stop(4)", "Outer.stop" },
        .{ "y.stop(5)", "Outer.stop" },
        .{ "first(6)", "first" },
        .{ "second(7)", "first" },
    });
}

test "python chains carry a type through await and parentheses" {
    const source =
        \\class Held:
        \\    def run(self, x): return 1
        \\    def me(self) -> "Held": return self
        \\class Box:
        \\    held: Held
        \\    items: list[Held]
        \\    def __init__(self): self.own = Held()
        \\    def get(self) -> Held: return Held()
        \\    async def aget(self) -> Held: return Held()
        \\    async def abox(self) -> "Box": return self
        \\    async def alist(self) -> list[Held]: return []
        \\async def build() -> Box: return Box()
        \\async def many() -> list[Box]: return []
        \\def sync() -> Box: return Box()
        \\async def f(c):
        \\    (await build()).held.run(1)
        \\    (await build()).get().run(2)
        \\    (await build()).own.run(3)
        \\    (await build()).items[0].run(4)
        \\    (await (await build()).aget()).run(5)
        \\    (await (await (await build()).abox()).aget()).me().run(6)
        \\    (await many())[0].held.run(7)
        \\    a = (await build()).held
        \\    b = a.me()
        \\    b.run(8)
        \\    d = await build()
        \\    e = d.held
        \\    e.run(9)
        \\    for i in (await build()).items: i.run(10)
        \\    for i in await (await build()).alist(): i.run(11)
        \\    (g := await build()).held.run(12)
        \\    ((sync())).held.run(13)
        \\    j = build()
        \\    (await j).held.run(14)
        \\    build().held.run(20)
        \\    (await sync()).held.run(21)
        \\    (await build()).aget().run(22)
        \\    (sync() == c).held.run(23)
        \\    (not sync()).held.run(24)
        \\    (sync(), c)[0].held.run(25)
        \\    (await build().held).run(26)
        \\
    ;

    try expect_call_targets(source, .py314, &.{
        .{ "(await build()).held.run(1)", "Held.run" },
        .{ "(await build()).get().run(2)", "Held.run" },
        .{ "(await build()).own.run(3)", "Held.run" },
        .{ "(await build()).items[0].run(4)", "Held.run" },
        .{ "(await (await build()).aget()).run(5)", "Held.run" },
        .{ "(await (await (await build()).abox()).aget()).me().run(6)", "Held.run" },
        .{ "(await many())[0].held.run(7)", "Held.run" },
        .{ "b.run(8)", "Held.run" },
        .{ "e.run(9)", "Held.run" },
        .{ "i.run(10)", "Held.run" },
        .{ "i.run(11)", "Held.run" },
        .{ "(g := await build()).held.run(12)", "Held.run" },
        .{ "((sync())).held.run(13)", "Held.run" },
        .{ "(await j).held.run(14)", "Held.run" },
        .{ "build().held.run(20)", "" },
        .{ "(await sync()).held.run(21)", "" },
        .{ "(await build()).aget().run(22)", "" },
        .{ "(sync() == c).held.run(23)", "" },
        .{ "(not sync()).held.run(24)", "" },
        .{ "(sync(), c)[0].held.run(25)", "" },
        .{ "(await build().held).run(26)", "" },
    });
}

test "python attributes that hold an awaitable carry their type through await" {
    const source =
        \\from collections.abc import Awaitable
        \\class Box:
        \\    kept: Awaitable["Box"]
        \\    def __init__(self): self.ready = self.load()
        \\    async def load(self) -> "Box": return self
        \\    def me(self) -> "Box": return self
        \\    def run(self, n: int) -> int: return n
        \\    async def cases(self):
        \\        (await self.ready).run(1)
        \\        self.ready.run(2)
        \\        (await self.kept).run(3)
        \\        self.kept.run(4)
        \\        held = await self.ready
        \\        held.run(5)
        \\        (await self.ready).me().run(6)
        \\        (await self.load()).me().run(7)
        \\        (await self.me().ready).run(8)
        \\        self.me().ready.run(9)
        \\
    ;

    try expect_call_targets(source, .py314, &.{
        .{ "(await self.ready).run(1)", "Box.run" },
        .{ "self.ready.run(2)", "" },
        .{ "(await self.kept).run(3)", "Box.run" },
        .{ "self.kept.run(4)", "" },
        .{ "held.run(5)", "Box.run" },
        .{ "(await self.ready).me().run(6)", "Box.run" },
        .{ "(await self.load()).me().run(7)", "Box.run" },
        .{ "(await self.me().ready).run(8)", "Box.run" },
        .{ "self.me().ready.run(9)", "" },
    });
}

test "python annotations give a call only where the version evaluates them" {
    const source =
        \\def g(n): return n
        \\def outer():
        \\    def one(x: g(1), *y: g(2)) -> g(3): pass
        \\    def two[T: g(4), U = g(5)](x=g(6)): pass
        \\    type X = g(7)
        \\    x: g(8) = 1
        \\    outer.x: g(9) = g(10)
        \\    x[g(11)]: int
        \\    class C:
        \\        x: g(12)
        \\        (y): g(13) = 1
        \\        def m(self, x: g(14)): pass
        \\    @g(15)
        \\    def three(x: [g(16) for _ in X]): pass
        \\
    ;

    try expect_call_targets(source, .py313, &.{
        .{ "g(1)", "g" },
        .{ "g(2)", "g" },
        .{ "g(3)", "g" },
        .{ "g(4)", "" },
        .{ "g(5)", "" },
        .{ "g(6)", "g" },
        .{ "g(7)", "" },
        .{ "g(8)", "" },
        .{ "g(9)", "" },
        .{ "g(10)", "g" },
        .{ "g(11)", "g" },
        .{ "g(12)", "g" },
        .{ "g(13)", "g" },
        .{ "g(14)", "g" },
        .{ "g(15)", "g" },
        .{ "g(16)", "g" },
    });

    try expect_call_targets(source, .py314, &.{
        .{ "g(1)", "" },
        .{ "g(2)", "" },
        .{ "g(3)", "" },
        .{ "g(4)", "" },
        .{ "g(5)", "" },
        .{ "g(6)", "g" },
        .{ "g(7)", "" },
        .{ "g(8)", "" },
        .{ "g(9)", "" },
        .{ "g(10)", "g" },
        .{ "g(11)", "g" },
        .{ "g(12)", "" },
        .{ "g(13)", "" },
        .{ "g(14)", "" },
        .{ "g(15)", "g" },
        .{ "g(16)", "" },
    });

    const future = "from __future__ import annotations\n" ++ source;

    try expect_call_targets(future, .py39, &.{
        .{ "g(1)", "" },
        .{ "g(2)", "" },
        .{ "g(3)", "" },
        .{ "g(4)", "" },
        .{ "g(5)", "" },
        .{ "g(6)", "g" },
        .{ "g(7)", "" },
        .{ "g(8)", "" },
        .{ "g(9)", "" },
        .{ "g(10)", "g" },
        .{ "g(11)", "g" },
        .{ "g(12)", "" },
        .{ "g(13)", "g" },
        .{ "g(14)", "" },
        .{ "g(15)", "g" },
        .{ "g(16)", "" },
    });

    try expect_call_targets(future, .py310, &.{
        .{ "g(1)", "" },
        .{ "g(2)", "" },
        .{ "g(3)", "" },
        .{ "g(4)", "" },
        .{ "g(5)", "" },
        .{ "g(6)", "g" },
        .{ "g(7)", "" },
        .{ "g(8)", "" },
        .{ "g(9)", "" },
        .{ "g(10)", "g" },
        .{ "g(11)", "g" },
        .{ "g(12)", "" },
        .{ "g(13)", "" },
        .{ "g(14)", "" },
        .{ "g(15)", "g" },
        .{ "g(16)", "" },
    });
}

fn expect_call_targets(
    source: []const u8,
    version: PythonVersion,
    expected: []const [2][]const u8,
) !void {
    assert(source.len > 0);
    assert(expected.len > 0);

    var options = options_test;
    var built: Built = undefined;

    options.python_version = version;

    try built.init_for(.python, source, &returns_test, &options);
    defer built.deinit();

    const tables = &built.tables;

    for (expected) |want| {
        var buffer: [128]u8 = undefined;
        var found: std.Io.Writer = .fixed(&buffer);
        const is_present = std.mem.find(u8, source, want[0]) != null;

        try std.testing.expect(is_present);

        for (tables.functions(), 0..) |target, index| {
            if (!is_called(tables, &.{ .call = want[0], .source = source }, @intCast(index))) {
                continue;
            }

            const owner = if (target.container) |span| span.text(source) else "";

            if (found.end > 0) try found.writeByte(' ');
            if (owner.len > 0) try found.print("{s}.", .{owner});

            try found.writeAll(target.name.text(source));
        }

        std.testing.expectEqualStrings(want[1], found.buffered()) catch |err| {
            std.debug.print("at {s}\n", .{want[0]});

            return err;
        };
    }
}

fn nest_targets(nest: *const Nest, is_function: bool) !u32 {
    var buffer: [nest_length_max]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    assert(nest.depth > 0);
    assert(nest.jump.len > 0);

    try nest.write(&out, is_function);

    const source = out.buffered();
    var built: Built = undefined;

    try built.init(.python, source, &returns_test);
    defer built.deinit();

    const semantic = built.front.bindings().python;
    var found: u32 = 0;

    for ([_][]const u8{ "f(1)", "f(2)" }) |call| {
        const offset: u32 = @intCast(std.mem.find(u8, source, call).?);
        const reference = semantic.reference_bound_named(.{ .offset = offset, .length = 1 }).?;
        var targets: [8]u32 = undefined;
        const count = python_call_targets(&built.front, semantic, reference, &targets);

        found <<= 3;

        for (targets[0..count]) |target| {
            const text = built.front.view(target).?.span().text(source);

            found |= @as(u32, 1) << @intCast(text["def ".len] - 'a');
        }
    }

    assert(found < 1 << 6);

    return found;
}

fn is_called(
    tables: *const Calls,
    options: *const struct { call: []const u8, source: []const u8 },
    target: u32,
) bool {
    assert(options.source.len >= options.call.len);
    assert(options.call.len > 0);
    assert(target < tables.functions().len);

    for (tables.functions()) |*caller| {
        for (tables.edges_of(caller)) |edge| {
            if (edge.target != target) continue;
            if (std.mem.eql(u8, edge.call.text(options.source), options.call)) return true;
        }
    }

    return false;
}

fn expect_edges(
    tables: *const Calls,
    source: []const u8,
    caller: *const Calls.Function,
    expected: []const [2][]const u8,
) !void {
    assert(source.len > 0);
    assert(expected.len <= tables.edges.capacity());
    assert(caller.node < std.math.maxInt(u32));

    const edges = tables.edges_of(caller);
    try std.testing.expectEqual(expected.len, edges.len);

    for (edges, expected) |edge, want| {
        const target = tables.functions()[edge.target];
        const owner = if (target.container) |span| span.text(source) else "";

        try std.testing.expectEqualStrings(want[0], owner);
        try std.testing.expectEqualStrings(want[1], target.name.text(source));
    }
}

fn expect_receiver_types(
    language: Language,
    source: []const u8,
    expected: []const [2][]const u8,
) !void {
    assert(language != .css);
    assert(source.len > 0);
    assert(expected.len > 0);

    var built: Built = undefined;

    try built.init(language, source, &returns_test);
    defer built.deinit();

    const front = &built.front;
    var count: u32 = 0;

    assert(front.outcome.? == .complete);

    for (front.nodes_of(.call)) |position| {
        const node = front.view(position) orelse continue;
        const call = node.as_call() orelse continue;
        const receiver = call.receiver() orelse continue;
        const typed = built.tables.receiver_type_of(&.{
            .node = node,
            .receiver = receiver,
        }) orelse "null";

        try std.testing.expect(count < expected.len);
        try std.testing.expectEqualStrings(expected[count][0], receiver.span().text(source));
        try std.testing.expectEqualStrings(expected[count][1], typed);

        count += 1;
    }

    try std.testing.expectEqual(expected.len, count);
}

const returns_js_test: Calls.Returns = .{
    .nothing_words = &.{"undefined"},
    .optional_markers = &.{},
    .spelled = false,
};

fn build_with_capacity(
    built: *Built,
    language: Language,
    source: []const u8,
    returns: *const Calls.Returns,
    tables_capacity: Calls.Capacity,
) !void {
    const gpa = std.testing.allocator;

    assert(source.len <= std.math.maxInt(u32));
    assert(language != .css);
    assert(tables_capacity.edge_count_max > 0);
    assert(tables_capacity.function_count_max > 0);

    try built.scratch.init(gpa, &capacity_test, .initOne(language));
    errdefer built.scratch.deinit(gpa);

    try built.front.init(gpa, &capacity_test, language);
    errdefer built.front.deinit(gpa);

    try built.front.parse(&built.scratch, .of(language), source, &options_test);

    try built.tables.init(gpa, tables_capacity);
    built.tables.build(&built.front, returns);
}

test "javascript arrow expression bodies mark value accurately" {
    const source =
        \\const num = () => 42;
        \\const obj = () => ({ a: 1 });
        \\const nothing = () => undefined;
        \\const paren_undef = () => (undefined);
        \\const voided = () => void 0;
        \\const block = () => {};
        \\const block_ret = () => { return 1; };
        \\const block_undef = () => { return undefined; };
        \\const annotated_void = (): void => 42;
        \\const annotated_num = (): number => 42;
        \\
    ;

    var built: Built = undefined;

    try built.init(.typescript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expect(tables.function_of("num").?.value);
    try std.testing.expect(tables.function_of("obj").?.value);
    try std.testing.expect(!tables.function_of("nothing").?.value);
    try std.testing.expect(!tables.function_of("paren_undef").?.value);
    try std.testing.expect(!tables.function_of("voided").?.value);
    try std.testing.expect(!tables.function_of("block").?.value);
    try std.testing.expect(tables.function_of("block_ret").?.value);
    try std.testing.expect(!tables.function_of("block_undef").?.value);
    try std.testing.expect(!tables.function_of("annotated_void").?.value);
    try std.testing.expect(tables.function_of("annotated_num").?.value);
    try std.testing.expectEqual(true, tables.value_of("num"));
    try std.testing.expectEqual(false, tables.value_of("voided"));
}

test "javascript bound named function expression gets one row and closes self recursion" {
    const source =
        \\export const walk = function inner(n) {
        \\    if (n > 0) inner(n - 1);
        \\};
        \\export const obj = {
        \\    step: function inner_step(n) {
        \\        if (n > 0) inner_step(n - 1);
        \\    },
        \\};
        \\export class Tree {
        \\    climb = function inner_climb(n) {
        \\        if (n > 0) inner_climb(n - 1);
        \\    };
        \\}
        \\run(function standalone(n) {
        \\    if (n > 0) standalone(n - 1);
        \\});
        \\
    ;

    var built: Built = undefined;

    try built.init(.javascript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expectEqual(4, tables.functions().len);
    try std.testing.expectEqual(null, tables.function_of("inner"));
    try std.testing.expectEqual(null, tables.function_of("inner_step"));
    try std.testing.expectEqual(null, tables.function_of("inner_climb"));

    const walk = tables.function_of("walk").?;
    const step = tables.method_of(&.{ .held = "obj", .name = "step" }).?;
    const climb = tables.method_of(&.{ .held = "Tree", .name = "climb" }).?;
    const standalone = tables.function_of("standalone").?;

    try std.testing.expect(walk.recursive);
    try std.testing.expect(step.recursive);
    try std.testing.expect(climb.recursive);
    try std.testing.expect(standalone.recursive);
    try expect_edges(tables, source, walk, &.{.{ "", "walk" }});
    try expect_edges(tables, source, step, &.{.{ "obj", "step" }});
    try expect_edges(tables, source, climb, &.{.{ "Tree", "climb" }});
    try expect_edges(tables, source, standalone, &.{.{ "", "standalone" }});
}

test "javascript wrapped callees resolve while computed subscript indices do not" {
    const source =
        \\type Step = (n: number) => number;
        \\function paren(n: number): number { return n > 0 ? (paren)(n - 1) : 0; }
        \\function cast(n: number): number { return n > 0 ? (cast as Step)(n - 1) : 0; }
        \\function nonnull(n: number): number { return n > 0 ? nonnull!(n - 1) : 0; }
        \\function angle(n: number): number { return n > 0 ? (<Step>angle)(n - 1) : 0; }
        \\function indexed(table: any, n: number): number {
        \\    return n > 0 ? table[indexed](n - 1) : 0;
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.typescript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expect(tables.function_of("paren").?.recursive);
    try std.testing.expect(tables.function_of("cast").?.recursive);
    try std.testing.expect(tables.function_of("nonnull").?.recursive);
    try std.testing.expect(tables.function_of("angle").?.recursive);
    try std.testing.expect(!tables.function_of("indexed").?.recursive);
    try std.testing.expectEqual(0, tables.edges_of(tables.function_of("indexed").?).len);
}

test "javascript call apply and bind emit call edges" {
    const source =
        \\export function via_call(n: number): number {
        \\    return n > 0 ? via_call.call(null, n - 1) : 0;
        \\}
        \\export function via_apply(n: number): number {
        \\    return n > 0 ? via_apply.apply(null, [n - 1]) : 0;
        \\}
        \\export function via_bind(n: number): number {
        \\    return n > 0 ? via_bind.bind(null)(n - 1) : 0;
        \\}
        \\export function via_typed(this: { via_typed(n: number): void }, n: number): void {
        \\    if (n > 0) via_typed.call(this, n - 1);
        \\}
        \\export function uncalled_bind(n: number) {
        \\    return uncalled_bind.bind(null);
        \\}
        \\export class Tree {
        \\    step(n: number): number { return n > 0 ? this.step.call(this, n - 1) : 0; }
        \\    hop(n: number): number { return n > 0 ? this.hop.apply(this, [n - 1]) : 0; }
        \\    leap(n: number): number { return n > 0 ? this.leap.bind(this)(n - 1) : 0; }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.typescript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expect(tables.function_of("via_call").?.recursive);
    try std.testing.expect(tables.function_of("via_apply").?.recursive);
    try std.testing.expect(tables.function_of("via_bind").?.recursive);
    try std.testing.expect(tables.function_of("via_typed").?.recursive);
    try std.testing.expect(!tables.function_of("uncalled_bind").?.recursive);
    try std.testing.expectEqual(0, tables.edges_of(tables.function_of("uncalled_bind").?).len);
    try std.testing.expect(tables.method_of(&.{ .held = "Tree", .name = "step" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Tree", .name = "hop" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Tree", .name = "leap" }).?.recursive);
}

test "javascript calls through an index do not count as forwarded" {
    const source =
        \\const [apply, bind, call] = [0, 1, 2];
        \\function f(n) { return f[call](n) + f[apply](n) + f[bind](n)(n); }
        \\function g(n) { return g.bind(0)[call](n) + g[bind](0).call(n); }
        \\function h(n) { return h.bind(0).bind(1).call(2, n); }
        \\
    ;

    var built: Built = undefined;

    try built.init(.javascript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expectEqual(0, tables.edges_of(tables.function_of("f").?).len);
    try std.testing.expectEqual(0, tables.edges_of(tables.function_of("g").?).len);
    try std.testing.expectEqual(1, tables.edges_of(tables.function_of("h").?).len);
}

test "javascript field pair prototype and member functions get call rows" {
    const source =
        \\export class FieldTree {
        \\    walk = (n) => (n > 0 ? this.walk(n - 1) : 0);
        \\    static climb = (n) => (n > 0 ? FieldTree.climb(n - 1) : 0);
        \\    leaf = (n) => n;
        \\    run(n) { return this.leaf(n); }
        \\}
        \\export const pair_obj = {
        \\    walk: function (n) { if (n > 0) this.walk(n - 1); },
        \\};
        \\export function Proto() {}
        \\Proto.prototype.walk = function (n) { if (n > 0) this.walk(n - 1); };
        \\export const member_obj = {};
        \\member_obj.walk = (n) => { if (n > 0) member_obj.walk(n - 1); };
        \\
    ;

    var built: Built = undefined;

    try built.init(.javascript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expect(tables.method_of(&.{ .held = "FieldTree", .name = "walk" }).?.recursive);
    try std.testing.expect(
        tables.method_of(&.{ .held = "FieldTree", .name = "climb" }).?.recursive,
    );
    try std.testing.expect(
        !tables.method_of(&.{ .held = "FieldTree", .name = "leaf" }).?.recursive,
    );
    try std.testing.expect(!tables.method_of(&.{ .held = "FieldTree", .name = "run" }).?.recursive);
    try expect_edges(
        tables,
        source,
        tables.method_of(&.{ .held = "FieldTree", .name = "run" }).?,
        &.{.{ "FieldTree", "leaf" }},
    );
    try std.testing.expect(tables.method_of(&.{ .held = "pair_obj", .name = "walk" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Proto", .name = "walk" }).?.recursive);
    try std.testing.expect(
        tables.method_of(&.{ .held = "member_obj", .name = "walk" }).?.recursive,
    );
}

test "javascript containers handle objects class expressions namespaces and heritage" {
    const source =
        \\import type { Progress } from "./progress";
        \\export const tree = { walk(n: number) { if (n > 0) tree.walk(n - 1); } };
        \\export const box = { walk(n: number) { if (n > 0) this.walk(n - 1); } };
        \\export const Expr = class { walk(n: number) { if (n > 0) this.walk(n - 1); } };
        \\export namespace Outer {
        \\    export function walk(n: number): number { return n > 0 ? Outer.walk(n - 1) : 0; }
        \\}
        \\export function top_walk(n: number): number { return Outer.walk(n); }
        \\let update: () => void;
        \\class View { constructor() { update = () => this.update(); } }
        \\export function run(progress: Progress): Progress {
        \\    return new class implements Progress {
        \\        report(value: string): void { progress.report(value); }
        \\    };
        \\}
        \\class Host {
        \\    push(): number {
        \\        const inner = { push() { return 1; } };
        \\        return inner.push();
        \\    }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.typescript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expect(tables.method_of(&.{ .held = "tree", .name = "walk" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "box", .name = "walk" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Expr", .name = "walk" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Outer", .name = "walk" }).?.recursive);
    try std.testing.expect(!tables.function_of("top_walk").?.recursive);
    try expect_edges(tables, source, tables.function_of("top_walk").?, &.{.{ "Outer", "walk" }});

    const update = tables.function_of("update").?;
    const report = tables.function_of("report").?;

    try std.testing.expectEqual(null, update.container);
    try std.testing.expect(!update.recursive);
    try std.testing.expectEqual(0, tables.edges_of(update).len);
    try std.testing.expectEqual(null, report.container);
    try std.testing.expect(!report.recursive);
    try std.testing.expectEqual(0, tables.edges_of(report).len);

    const host_push = tables.method_of(&.{ .held = "Host", .name = "push" }).?;

    try std.testing.expect(!host_push.recursive);
    try expect_edges(tables, source, host_push, &.{.{ "inner", "push" }});
}

test "javascript this binding respects function boundaries and static access" {
    const source =
        \\export class NestedExpr {
        \\    walk() { return function () { return this.walk(); }; }
        \\}
        \\export class NestedDecl {
        \\    walk() {
        \\        function inner() { return this.walk(); }
        \\        return inner();
        \\    }
        \\}
        \\export class StaticCross {
        \\    walk() { return StaticCross.run(); }
        \\    static run() { return this.walk(); }
        \\}
        \\export class SameName {
        \\    static walk() { return 1; }
        \\    walk() { return SameName.walk(); }
        \\}
        \\export class ArrowThis {
        \\    walk(n) {
        \\        const go = () => (n > 0 ? this.walk(n - 1) : 0);
        \\        return go();
        \\    }
        \\    static run(n) { return n > 0 ? this.run(n - 1) : 0; }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.javascript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expect(
        !tables.method_of(&.{ .held = "NestedExpr", .name = "walk" }).?.recursive,
    );
    try std.testing.expect(
        !tables.method_of(&.{ .held = "NestedDecl", .name = "walk" }).?.recursive,
    );
    try std.testing.expectEqual(0, tables.edges_of(tables.function_of("inner").?).len);
    try std.testing.expect(
        !tables.method_of(&.{ .held = "StaticCross", .name = "walk" }).?.recursive,
    );
    try std.testing.expect(
        !tables.method_of(&.{ .held = "StaticCross", .name = "run" }).?.recursive,
    );
    try std.testing.expectEqual(
        0,
        tables.edges_of(tables.method_of(&.{ .held = "StaticCross", .name = "run" }).?).len,
    );

    for (tables.functions()) |*function| {
        const owner = if (function.container) |span| span.text(source) else "";
        if (std.mem.eql(u8, owner, "SameName")) try std.testing.expect(!function.recursive);
    }

    try std.testing.expect(tables.method_of(&.{ .held = "ArrowThis", .name = "walk" }).?.recursive);
    try std.testing.expect(tables.function_of("go").?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "ArrowThis", .name = "run" }).?.recursive);
}

test "javascript new constructor super and getter setter accessors emit edges" {
    const source =
        \\export class Node {
        \\    constructor(depth: number) {
        \\        if (depth > 0) this.child = new Node(depth - 1);
        \\    }
        \\}
        \\export class Req {
        \\    private constructor() { Req.from(); }
        \\    static from(): Req { return new Req(); }
        \\}
        \\export class Box {
        \\    get size(): number { return this.size; }
        \\    set size(value: number) { this.size = value; }
        \\    bump() { this.size += 1; }
        \\}
        \\class Base { constructor() {} }
        \\export class Sub extends Base { constructor() { super(); } }
        \\
    ;

    var built: Built = undefined;

    try built.init(.typescript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expect(
        tables.method_of(&.{ .held = "Node", .name = "constructor" }).?.recursive,
    );
    try std.testing.expect(
        tables.method_of(&.{ .held = "Req", .name = "constructor" }).?.recursive,
    );
    try std.testing.expect(tables.method_of(&.{ .held = "Req", .name = "from" }).?.recursive);
    try std.testing.expect(
        !tables.method_of(&.{ .held = "Sub", .name = "constructor" }).?.recursive,
    );
    try expect_edges(
        tables,
        source,
        tables.method_of(&.{ .held = "Sub", .name = "constructor" }).?,
        &.{.{ "Base", "constructor" }},
    );

    var box_accessors: u32 = 0;

    for (tables.functions()) |*function| {
        const owner = if (function.container) |span| span.text(source) else "";
        if (!std.mem.eql(u8, owner, "Box")) continue;
        if (!std.mem.eql(u8, function.name.text(source), "size")) continue;

        try std.testing.expect(function.recursive);
        try std.testing.expectEqual(1, tables.edges_of(function).len);
        box_accessors += 1;
    }

    try std.testing.expectEqual(2, box_accessors);
    try std.testing.expectEqual(
        2,
        tables.edges_of(tables.method_of(&.{ .held = "Box", .name = "bump" }).?).len,
    );
}

test "javascript string number and computed literal methods enter calls" {
    const source =
        \\export class Tree {
        \\    "constructor"(n) { if (n > 0) new Tree(n - 1); }
        \\    "walk"(n) { if (n > 0) this.walk(n - 1); }
        \\    ["step"](n) { if (n > 0) this.step(n - 1); }
        \\    'Browser.enable'() { this['Browser.enable'](); }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.javascript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expect(
        tables.method_of(&.{ .held = "Tree", .name = "constructor" }).?.recursive,
    );
    try std.testing.expect(tables.method_of(&.{ .held = "Tree", .name = "walk" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Tree", .name = "step" }).?.recursive);
    try std.testing.expect(
        tables.method_of(&.{ .held = "Tree", .name = "Browser.enable" }).?.recursive,
    );
}

test "typescript overloaded methods and functions resolve to implementation" {
    const source =
        \\export class Tree {
        \\    walk(n: number): number;
        \\    walk(n: string): string;
        \\    walk(n: number | string): number | string {
        \\        return typeof n === "number" && n > 0 ? this.walk(n - 1) : n;
        \\    }
        \\}
        \\function step(n: number): number;
        \\function step(n: string): string;
        \\function step(n: number | string): number | string {
        \\    return typeof n === "number" && n > 0 ? step(n - 1) : n;
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.typescript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;
    const walk = tables.method_of(&.{ .held = "Tree", .name = "walk" }).?;
    const step = tables.function_of("step").?;

    try std.testing.expect(!walk.overload);
    try std.testing.expect(walk.recursive);
    try std.testing.expect(!step.overload);
    try std.testing.expect(step.recursive);

    var overloads: u32 = 0;

    for (tables.functions()) |*function| {
        if (function.overload) overloads += 1;
    }

    try std.testing.expectEqual(4, overloads);
}

test "javascript extends inheritance and virtual this dispatch resolve" {
    const source =
        \\class Base {
        \\    walk(n) { return n > 0 ? this.step(n) : 0; }
        \\}
        \\export class Tree extends Base {
        \\    step(n) { return this.walk(n - 1); }
        \\}
        \\class QuietBase {
        \\    ping() { return 1; }
        \\}
        \\export class QuietSub extends QuietBase {
        \\    ping() { return super.ping(); }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.javascript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;
    const base_walk = tables.method_of(&.{ .held = "Base", .name = "walk" }).?;
    const tree_step = tables.method_of(&.{ .held = "Tree", .name = "step" }).?;
    const quiet_sub = tables.method_of(&.{ .held = "QuietSub", .name = "ping" }).?;

    try std.testing.expect(base_walk.recursive);
    try std.testing.expect(tree_step.recursive);
    try expect_edges(tables, source, base_walk, &.{.{ "Tree", "step" }});
    try expect_edges(tables, source, tree_step, &.{.{ "Base", "walk" }});
    try std.testing.expect(!quiet_sub.recursive);
    try expect_edges(tables, source, quiet_sub, &.{.{ "QuietBase", "ping" }});
}

test "calls records truncation when function edge or field capacity is exceeded" {
    const many_functions =
        \\function a() { return 1; }
        \\function b() { return 2; }
        \\function c() { return 3; }
        \\function d() { return 4; }
        \\
    ;

    var fn_cap: Built = undefined;

    try build_with_capacity(
        &fn_cap,
        .javascript,
        many_functions,
        &returns_js_test,
        .{
            .edge_count_max = 16,
            .function_count_max = 2,
            .node_count_max = capacity_test.node_count_max,
        },
    );

    defer fn_cap.deinit();

    try std.testing.expect(fn_cap.tables.is_truncated());
    try std.testing.expect(fn_cap.tables.truncated.functions);
    try std.testing.expect(!fn_cap.tables.truncated.edges);

    const many_edges =
        \\function target() { return 1; }
        \\function caller() { return target() + target() + target(); }
        \\
    ;

    var edge_cap: Built = undefined;

    try build_with_capacity(
        &edge_cap,
        .javascript,
        many_edges,
        &returns_js_test,
        .{
            .edge_count_max = 1,
            .function_count_max = 8,
            .node_count_max = capacity_test.node_count_max,
        },
    );

    defer edge_cap.deinit();

    try std.testing.expect(edge_cap.tables.is_truncated());
    try std.testing.expect(!edge_cap.tables.truncated.functions);
    try std.testing.expect(edge_cap.tables.truncated.edges);

    const many_fields =
        \\class Tree {
        \\    a: Tree;
        \\    b: Tree;
        \\    c: Tree;
        \\    walk() { return 0; }
        \\}
        \\
    ;

    var field_cap: Built = undefined;

    try build_with_capacity(
        &field_cap,
        .typescript,
        many_fields,
        &returns_js_test,
        .{
            .edge_count_max = 8,
            .function_count_max = 2,
            .node_count_max = capacity_test.node_count_max,
        },
    );

    defer field_cap.deinit();

    try std.testing.expect(field_cap.tables.is_truncated());
    try std.testing.expect(field_cap.tables.truncated.fields);

    var ok: Built = undefined;

    try ok.init(.javascript, many_edges, &returns_js_test);
    defer ok.deinit();

    try std.testing.expect(!ok.tables.is_truncated());
}

test "typescript parameter properties and access modifier fields enter calls" {
    const source =
        \\class ParamProp {
        \\    constructor(private readonly parent: ParamProp | undefined) {}
        \\    walk(): number { return this.parent ? this.parent.walk() : 0; }
        \\}
        \\class AccessField {
        \\    private parent: AccessField | undefined;
        \\    walk(): number { return this.parent ? this.parent.walk() : 0; }
        \\}
        \\class ReadonlyProp {
        \\    constructor(readonly next: ReadonlyProp | undefined) {}
        \\    walk(): number { return this.next ? this.next.walk() : 0; }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.typescript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expect(tables.method_of(&.{ .held = "ParamProp", .name = "walk" }).?.recursive);
    try std.testing.expect(
        tables.method_of(&.{ .held = "AccessField", .name = "walk" }).?.recursive,
    );
    try std.testing.expect(
        tables.method_of(&.{ .held = "ReadonlyProp", .name = "walk" }).?.recursive,
    );
}

test "javascript ignores self Self and cls as implicit this receivers" {
    const source =
        \\class Doc {
        \\    index(items) {
        \\        for (const cls of items) cls.index();
        \\    }
        \\    walk(self) { return self.walk(null); }
        \\    run(Self) { return Self.run(null); }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.javascript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;
    const index = tables.method_of(&.{ .held = "Doc", .name = "index" }).?;
    const walk = tables.method_of(&.{ .held = "Doc", .name = "walk" }).?;
    const run = tables.method_of(&.{ .held = "Doc", .name = "run" }).?;

    try std.testing.expect(!index.recursive);
    try std.testing.expect(!walk.recursive);
    try std.testing.expect(!run.recursive);
    try std.testing.expectEqual(0, tables.edges_of(index).len);
    try std.testing.expectEqual(0, tables.edges_of(walk).len);
    try std.testing.expectEqual(0, tables.edges_of(run).len);
}

test "typescript resolves receivers through as angle elements instanceof getters and assignments" {
    const source =
        \\class Cast {
        \\    walk(value: unknown): number { return (value as Cast).walk(value); }
        \\}
        \\class Loop {
        \\    children: Loop[] = [];
        \\    walk(): number {
        \\        for (const child of this.children) child.walk();
        \\        return 0;
        \\    }
        \\}
        \\class Index {
        \\    walk(items: Index[]): number { return items[0].walk(items); }
        \\}
        \\class Narrow {
        \\    walk(value: unknown): number {
        \\        return value instanceof Narrow ? value.walk(null) : 0;
        \\    }
        \\    guard(value: unknown): number {
        \\        if (!(value instanceof Narrow)) return 0;
        \\        return value.guard(null);
        \\    }
        \\    reassigned(value: unknown, other: unknown): number {
        \\        if (value instanceof Narrow) {
        \\            value = other;
        \\            return value.reassigned(null, null);
        \\        }
        \\        return 0;
        \\    }
        \\}
        \\class Getter {
        \\    get parent(): Getter | undefined { return undefined; }
        \\    walk(): number { return this.parent ? this.parent.walk() : 0; }
        \\}
        \\class Angle {
        \\    walk(value: unknown): number { return (<Angle>value).walk(value); }
        \\}
        \\let current: Assign | undefined;
        \\class Assign {
        \\    walk(): number {
        \\        const fresh = (current = new Assign());
        \\        return fresh.walk();
        \\    }
        \\}
        \\class Mapped {
        \\    walk(): number {
        \\        const m = new Map<string, Mapped>();
        \\        return m.get("a")!.walk();
        \\    }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.typescript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expect(tables.method_of(&.{ .held = "Cast", .name = "walk" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Loop", .name = "walk" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Index", .name = "walk" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Narrow", .name = "walk" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Narrow", .name = "guard" }).?.recursive);
    try std.testing.expect(
        !tables.method_of(&.{ .held = "Narrow", .name = "reassigned" }).?.recursive,
    );
    try std.testing.expect(tables.method_of(&.{ .held = "Getter", .name = "walk" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Angle", .name = "walk" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Assign", .name = "walk" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Mapped", .name = "walk" }).?.recursive);
}

test "javascript branch assigned lambdas all receive rows and edges" {
    const source =
        \\let step: (n: number) => number;
        \\if (Math.random() > 0.5) {
        \\    step = (n) => walk(n);
        \\} else {
        \\    step = (n) => walk(n + 1);
        \\}
        \\function walk(n: number): number {
        \\    return step(n - 1);
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.typescript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;
    const walk = tables.function_of("walk").?;

    try std.testing.expectEqual(3, tables.functions().len);
    try std.testing.expect(walk.recursive);
    try expect_edges(tables, source, walk, &.{ .{ "", "step" }, .{ "", "step" } });

    var step_count: u32 = 0;

    for (tables.functions()) |*function| {
        if (!std.mem.eql(u8, function.name.text(source), "step")) continue;

        try std.testing.expect(function.recursive);
        try expect_edges(tables, source, function, &.{.{ "", "walk" }});
        step_count += 1;
    }

    try std.testing.expectEqual(2, step_count);
}

test "typescript chains carry a type through await" {
    const source =
        \\class Box {
        \\    me(): Box { return this; }
        \\    async next(): Promise<Box> { return this; }
        \\    held: Box = new Box();
        \\    later: Promise<Box> = this.next();
        \\    many: Box[] = [];
        \\    ready = this.next();
        \\    queued;
        \\    constructor(private kept = Box.make()) { this.queued = this.next(); }
        \\    static async make(): Promise<Box> { return new Box(); }
        \\    async list(): Promise<Box[]> { return []; }
        \\    run(n: number): number { return n; }
        \\    async cases(q: Promise<Box>) {
        \\        (await this.next()).run(1);
        \\        (await this.next()).me().run(2);
        \\        (await this.next()).held.run(3);
        \\        (await (await this.next()).next()).run(4);
        \\        (await this.next()).next().run(5);
        \\        this.next().run(6);
        \\        (await this.list())[0].run(7);
        \\        (await this.later).run(8);
        \\        this.later.run(9);
        \\        (await q).run(10);
        \\        q.run(11);
        \\        const a = (await this.next()).held;
        \\        a.run(12);
        \\        const b = (await this.next()).next();
        \\        b.run(13);
        \\        (await b).run(14);
        \\        (await this.next().held).run(15);
        \\        (await this.me()).run(16);
        \\        const c = await this.next();
        \\        c.run(17);
        \\        for (const d of await this.list()) d.run(18);
        \\        for (const e of (await this.next()).many) e.run(19);
        \\        (await (await this.next()).list())[0].me().run(20);
        \\        this.me().next().run(21);
        \\        (await this.ready).run(22);
        \\        this.ready.run(23);
        \\        const f = await this.ready;
        \\        f.held.run(24);
        \\        (await this.queued).run(25);
        \\        this.queued.run(26);
        \\        (await this.kept).me().run(27);
        \\        this.kept.run(28);
        \\    }
        \\}
        \\
    ;

    try expect_script_targets(.typescript, source, &.{
        .{ 5, 3 },
        .{ 7, 3 },
        .{ 9, 10 },
        .{ 9, 3 },
        .{ 14, 12 },
        .{ 14, 3 },
        .{ 15, 12 },
        .{ 15, 2 },
        .{ 15, 3 },
        .{ 16, 12 },
        .{ 16, 3 },
        .{ 17, 12 },
        .{ 17, 3 },
        .{ 17, 3 },
        .{ 18, 3 },
        .{ 18, 3 },
        .{ 19, 3 },
        .{ 20, 12 },
        .{ 20, 11 },
        .{ 21, 12 },
        .{ 23, 12 },
        .{ 25, 3 },
        .{ 26, 12 },
        .{ 27, 3 },
        .{ 27, 3 },
        .{ 29, 12 },
        .{ 30, 3 },
        .{ 31, 12 },
        .{ 31, 2 },
        .{ 32, 3 },
        .{ 33, 12 },
        .{ 34, 11 },
        .{ 34, 12 },
        .{ 35, 3 },
        .{ 35, 12 },
        .{ 36, 12 },
        .{ 36, 2 },
        .{ 36, 11 },
        .{ 36, 3 },
        .{ 37, 3 },
        .{ 37, 2 },
        .{ 38, 12 },
        .{ 41, 12 },
        .{ 42, 12 },
        .{ 44, 12 },
        .{ 44, 2 },
    });
}

test "typescript anonymous class async await map destructuring branch and alias truncation" {
    const source =
        \\interface IService { register(id: string): void; }
        \\export function make() {
        \\    return new class implements IService {
        \\        register(id: string): void { this.register(id); }
        \\    };
        \\}
        \\abstract class AbsBase {
        \\    parent: AbsBase | undefined;
        \\    abstract step(n: number): number;
        \\    walk(n: number): number { return n > 0 ? this.step(n) : 0; }
        \\}
        \\class AbsSub extends AbsBase {
        \\    step(n: number): number { return this.walk(n - 1); }
        \\    climb(): number { return this.parent ? this.parent.walk(1) : 0; }
        \\}
        \\class AsyncTree {
        \\    async next(): Promise<AsyncTree> { return this; }
        \\    async good() { const t = await this.next(); return t.good(); }
        \\    bad() { return this.next().bad(); }
        \\}
        \\class Inferred {
        \\    children = [new Inferred()];
        \\    constructor() { this.peer = new Inferred(); }
        \\    chain(): this { return this; }
        \\    walk(map: Map<string, Inferred>, rec: Record<string, Inferred>, cond: boolean) {
        \\        for (const c of this.children) c.walk(map, rec, cond);
        \\        for (const [k, v] of map) v.walk(map, rec, cond);
        \\        rec["a"].walk(map, rec, cond);
        \\        const pick = cond ? this.peer : undefined;
        \\        pick!.chain().walk(map, rec, cond);
        \\    }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.typescript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;
    var anon_checked = false;

    for (tables.functions()) |*function| {
        if (function.container != null) continue;
        if (!std.mem.eql(u8, function.name.text(source), "register")) continue;

        try std.testing.expect(function.recursive);
        anon_checked = true;
    }

    try std.testing.expect(anon_checked);
    try std.testing.expect(tables.method_of(&.{ .held = "AbsBase", .name = "walk" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "AbsSub", .name = "step" }).?.recursive);
    try expect_edges(
        tables,
        source,
        tables.method_of(&.{ .held = "AbsSub", .name = "climb" }).?,
        &.{.{ "AbsBase", "walk" }},
    );
    try std.testing.expect(tables.method_of(&.{ .held = "AsyncTree", .name = "good" }).?.recursive);
    try std.testing.expect(!tables.method_of(&.{ .held = "AsyncTree", .name = "bad" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Inferred", .name = "walk" }).?.recursive);
    try std.testing.expectEqual(
        5,
        tables.edges_of(tables.method_of(&.{ .held = "Inferred", .name = "walk" }).?).len,
    );

    const many_aliases = "const a = x;\nconst b = y;\nconst c = z;\n";
    var alias_cap: Built = undefined;

    try build_with_capacity(
        &alias_cap,
        .javascript,
        many_aliases,
        &returns_js_test,
        .{
            .edge_count_max = 8,
            .function_count_max = 1,
            .node_count_max = capacity_test.node_count_max,
        },
    );

    defer alias_cap.deinit();

    try std.testing.expect(alias_cap.tables.is_truncated());
    try std.testing.expect(alias_cap.tables.truncated.aliases);
}

test "javascript calls resolve union aliases, type constraints, this parameters, and skip with" {
    const source =
        \\class Base {
        \\    open(kind: number, parent: number | null) {}
        \\}
        \\class Other {
        \\    open(kind: number, parent: number | null) {}
        \\}
        \\type Either = Base | Other;
        \\function aliased(value: Either) {
        \\    value.open(1, null);
        \\}
        \\function constrained<T extends Base>(value: T) {
        \\    value.open(1, null);
        \\}
        \\function typed(this: Base) {
        \\    this.open(1, null);
        \\}
        \\function mixed(a: Base | Unrelated, b: Unrelated | Base) {
        \\    a.open(1, null);
        \\    b.open(1, null);
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.typescript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;

    try expect_edges(
        tables,
        source,
        tables.function_of("aliased").?,
        &.{ .{ "Base", "open" }, .{ "Other", "open" } },
    );
    try expect_edges(
        tables,
        source,
        tables.function_of("constrained").?,
        &.{.{ "Base", "open" }},
    );
    try expect_edges(
        tables,
        source,
        tables.function_of("typed").?,
        &.{.{ "Base", "open" }},
    );
    try expect_edges(
        tables,
        source,
        tables.function_of("mixed").?,
        &.{ .{ "Base", "open" }, .{ "Base", "open" } },
    );

    const with_source =
        \\function target() {
        \\    with (env) {
        \\        target();
        \\    }
        \\}
        \\
    ;

    var with_built: Built = undefined;

    try with_built.init(.javascript, with_source, &returns_js_test);
    defer with_built.deinit();

    try std.testing.expect(!with_built.tables.function_of("target").?.recursive);
}

test "a javascript call gets no edge in the body of a with statement" {
    const cases = [_]struct { is_recursive: bool, source: []const u8 }{
        .{ .is_recursive = false, .source = "function f() {\n    with (env) f();\n}\n" },
        .{ .is_recursive = false, .source = "function f() {\n    with (env) { f(); }\n}\n" },
        .{ .is_recursive = true, .source = "function f() {\n    with (f()) {}\n}\n" },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init(.javascript, case.source, &returns_js_test);
        defer built.deinit();

        const function = built.tables.function_of("f").?;

        try std.testing.expectEqual(case.is_recursive, function.recursive);
    }
}

test "a javascript name that a with body declares keeps its edges there" {
    const cases = [_]struct { is_recursive: bool, source: []const u8 }{
        .{ .is_recursive = true, .source = "with (env) { const inner = () => { inner(); }; }\n" },
        .{ .is_recursive = true, .source = "with (env) { let inner = () => { inner(); }; }\n" },
        .{ .is_recursive = true, .source = "with (env) { function inner() { inner(); } }\n" },
        .{ .is_recursive = true, .source = "with (env) { (function inner() { inner(); })(); }\n" },
        .{
            .is_recursive = true,
            .source = "function f() { with (env) { function inner() { inner(); } } }\n",
        },
        .{
            .is_recursive = false,
            .source = "with (a) { function inner() { with (b) inner(); } }\n",
        },
        .{
            .is_recursive = true,
            .source = "with (a) { with (b) { const inner = () => { inner(); }; } }\n",
        },
        .{
            .is_recursive = false,
            .source = "with (a) { const inner = () => { with (b) { inner(); } }; }\n",
        },
        .{
            .is_recursive = false,
            .source = "function inner() { with (env) { { const other = 1; } inner(); } }\n",
        },
        .{
            .is_recursive = false,
            .source = "with (env) inner(); { const inner = () => { with (env) inner(); }; }\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}\n", .{case.source});

        var built: Built = undefined;

        try built.init(.javascript, case.source, &returns_js_test);
        defer built.deinit();

        const function = built.tables.function_of("inner").?;

        try std.testing.expectEqual(case.is_recursive, function.recursive);
    }
}

test "javascript calls resolve Set, Map, Iterable, readonly arrays, and collection callbacks" {
    const source =
        \\class Tree {
        \\    children: Tree[] = [];
        \\    readonly frozen: readonly Tree[] = [];
        \\    maybe: Tree[] | undefined = undefined;
        \\    frames = new Set<Tree>();
        \\    lookup = new Map<string, Tree>();
        \\
        \\    get entries(): Iterable<Tree> {
        \\        return this.children;
        \\    }
        \\
        \\    dispose(): void {
        \\        this.children.forEach((child) => child.dispose());
        \\    }
        \\
        \\    toJSON(): object[] {
        \\        return this.children.map((child) => child.toJSON());
        \\    }
        \\
        \\    find(key: string): Tree | undefined {
        \\        return this.lookup.get(key)?.find(key);
        \\    }
        \\
        \\    walk(): void {
        \\        for (const child of this.children) {
        \\            child.walk();
        \\        }
        \\    }
        \\
        \\    walkSet(): void {
        \\        for (const frame of this.frames) {
        \\            frame.walkSet();
        \\        }
        \\    }
        \\
        \\    walkEntries(): void {
        \\        for (const entry of this.entries) {
        \\            entry.walkEntries();
        \\        }
        \\    }
        \\
        \\    walkFrozen(): void {
        \\        for (const item of this.frozen) {
        \\            item.walkFrozen();
        \\        }
        \\    }
        \\
        \\    walkMaybe(): void {
        \\        for (const item of this.maybe!) {
        \\            item.walkMaybe();
        \\        }
        \\    }
        \\
        \\    reduceAll(): number {
        \\        return this.children.reduce((acc, item) => acc + item.reduceAll(), 0);
        \\    }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.typescript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;
    const recursive_methods = [_][]const u8{
        "dispose",
        "toJSON",
        "find",
        "walk",
        "walkSet",
        "walkEntries",
        "walkFrozen",
        "walkMaybe",
        "reduceAll",
    };

    for (recursive_methods) |name| {
        const method = tables.method_of(&.{ .held = "Tree", .name = name }).?;

        try std.testing.expect(method.recursive);
    }
}

test "javascript destructuring and for-in/for-of member writes emit setter edges" {
    const source =
        \\class Box {
        \\    get value() { return this.count; }
        \\    set value(v) { [this.value] = [v]; }
        \\    get label() { return this.count; }
        \\    set label(v) { ({ text: this.label } = v); }
        \\    get item() { return this.count; }
        \\    set item(v) { for (this.item of v) { this.count += 1; } }
        \\    get key() { return this.count; }
        \\    set key(v) { for (this.key in v) { this.count += 1; } }
        \\    get deep() { return this.count; }
        \\    set deep(v) { ({ nested: [this.deep = this.count] } = v); }
        \\    get rest() { return this.count; }
        \\    set rest(v) { [...this.rest] = v; }
        \\    readOnly(v) {
        \\        let x;
        \\        [x] = [this.value];
        \\        ({ [this.label]: x } = v);
        \\        for (const y of this.item) {}
        \\        [x = this.key] = v;
        \\    }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.javascript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;
    var getter_count: u32 = 0;
    var setter_count: u32 = 0;

    for (tables.functions()) |*function| {
        const owner = if (function.container) |span| span.text(source) else "";
        if (!std.mem.eql(u8, owner, "Box")) continue;

        const text = built.front.view(function.node).?.span().text(source);

        if (std.mem.startsWith(u8, text, "set ")) {
            try std.testing.expect(function.recursive);
            try std.testing.expectEqual(1, tables.edges_of(function).len);
            setter_count += 1;
        } else if (std.mem.startsWith(u8, text, "get ")) {
            try std.testing.expect(!function.recursive);
            try std.testing.expectEqual(0, tables.edges_of(function).len);
            getter_count += 1;
        } else {}
    }

    try std.testing.expectEqual(6, getter_count);
    try std.testing.expectEqual(6, setter_count);

    const reader = tables.method_of(&.{ .held = "Box", .name = "readOnly" }).?;
    const edges = tables.edges_of(reader);

    try std.testing.expectEqual(4, edges.len);

    for (edges) |edge| {
        const target = &tables.functions()[edge.target];
        const text = built.front.view(target.node).?.span().text(source);

        try std.testing.expect(std.mem.startsWith(u8, text, "get "));
    }
}

test "javascript bare arrow parameters never resolve to the enclosing arrow" {
    const source =
        \\const g = f => f();
        \\class C { m = f => f(); }
        \\const x = {};
        \\x.y = f => f();
        \\const o = { s: r => r() };
        \\const curried = e => t => e(t);
        \\const wrap = fn => fn.call(this);
        \\const self_ref = n => (n > 0 ? self_ref(n - 1) : 0);
        \\
    ;

    var built: Built = undefined;

    try built.init(.javascript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;
    const quiet = [_][]const u8{ "g", "m", "y", "s", "curried", "wrap" };

    for (quiet) |name| {
        const function = tables.function_of(name).?;

        try std.testing.expect(!function.recursive);
        try std.testing.expectEqual(0, tables.edges_of(function).len);
    }

    const self_ref = tables.function_of("self_ref").?;

    try std.testing.expect(self_ref.recursive);
    try std.testing.expectEqual(1, tables.edges_of(self_ref).len);
}

test "typescript qualified type names only match classes inside local namespaces" {
    const external_source =
        \\import type * as ts from "typescript";
        \\import * as vscode from "vscode";
        \\export class Project {
        \\    private inner: ts.Project;
        \\    private deep: ts.server.Project;
        \\    getSourceFile(name: string) {
        \\        return this.inner.getSourceFile(name) || this.deep.getSourceFile(name);
        \\    }
        \\}
        \\export class Source {
        \\    raw: DebugProtocol.Source;
        \\    get name() { return this.raw.name; }
        \\}
        \\export class Disposable {
        \\    private items: vscode.Disposable[] = [];
        \\    dispose() { for (const d of this.items) d.dispose(); }
        \\}
        \\
    ;

    var extension_built: Built = undefined;

    try extension_built.init(.typescript, external_source, &returns_js_test);
    defer extension_built.deinit();

    const extension = &extension_built.tables;
    const project_get = extension.method_of(&.{ .held = "Project", .name = "getSourceFile" }).?;
    const source_name = extension.method_of(&.{ .held = "Source", .name = "name" }).?;
    const disp_dispose = extension.method_of(&.{ .held = "Disposable", .name = "dispose" }).?;

    try std.testing.expect(!project_get.recursive);
    try std.testing.expectEqual(0, extension.edges_of(project_get).len);
    try std.testing.expect(!source_name.recursive);
    try std.testing.expectEqual(0, extension.edges_of(source_name).len);
    try std.testing.expect(!disp_dispose.recursive);
    try std.testing.expectEqual(0, extension.edges_of(disp_dispose).len);

    const local_source =
        \\export class Source { get name() { return ""; } }
        \\namespace Local {
        \\    export class Project { run() {} }
        \\}
        \\namespace Outer {
        \\    export namespace Inner { export class Item { run() {} } }
        \\}
        \\namespace Dot.Sub {
        \\    export class Leaf { run() {} }
        \\}
        \\function local_ok(a: Local.Project, b: Outer.Inner.Item, c: Dot.Sub.Leaf) {
        \\    a.run();
        \\    b.run();
        \\    c.run();
        \\}
        \\function local_miss(x: Local.Source) { return x.name; }
        \\
    ;

    var local_built: Built = undefined;

    try local_built.init(.typescript, local_source, &returns_js_test);
    defer local_built.deinit();

    const local = &local_built.tables;

    try expect_edges(local, local_source, local.function_of("local_ok").?, &.{
        .{ "Project", "run" },
        .{ "Item", "run" },
        .{ "Leaf", "run" },
    });
    try std.testing.expectEqual(0, local.edges_of(local.function_of("local_miss").?).len);
}

test "javascript class expression names are scoped strictly inside their own body" {
    const ts_source =
        \\class Mock {
        \\    private socket?: WebSocket;
        \\    get binaryType() { return this.socket?.binaryType; }
        \\    send(message: string): void { this.socket?.send(message); }
        \\}
        \\const Replacement = class WebSocket extends Mock {
        \\    relay(other: WebSocket): void { other.send("inner"); }
        \\};
        \\const Plain = class { ping(): void { this.ping(); } };
        \\function use_bound(r: Replacement, p: Plain) {
        \\    r.send("outer");
        \\    p.ping();
        \\}
        \\
    ;

    var ts_built: Built = undefined;

    try ts_built.init(.typescript, ts_source, &returns_js_test);
    defer ts_built.deinit();

    const ts_tables = &ts_built.tables;
    const mock_send = ts_tables.method_of(&.{ .held = "Mock", .name = "send" }).?;
    const mock_bin = ts_tables.method_of(&.{ .held = "Mock", .name = "binaryType" }).?;

    try std.testing.expect(!mock_send.recursive);
    try std.testing.expectEqual(0, ts_tables.edges_of(mock_send).len);
    try std.testing.expect(!mock_bin.recursive);
    try std.testing.expectEqual(0, ts_tables.edges_of(mock_bin).len);
    try expect_edges(
        ts_tables,
        ts_source,
        ts_tables.function_of("relay").?,
        &.{.{ "Mock", "send" }},
    );
    try expect_edges(ts_tables, ts_source, ts_tables.function_of("use_bound").?, &.{
        .{ "Mock", "send" },
        .{ "Plain", "ping" },
    });

    const js_source =
        \\class Host {
        \\    send(socket, message) {
        \\        if (socket instanceof WebSocket) socket.send(message);
        \\    }
        \\}
        \\const Alt = class WebSocket extends Host {};
        \\
    ;

    var js_built: Built = undefined;

    try js_built.init(.javascript, js_source, &returns_js_test);
    defer js_built.deinit();

    const host_send = js_built.tables.method_of(&.{ .held = "Host", .name = "send" }).?;

    try std.testing.expect(!host_send.recursive);
    try std.testing.expectEqual(0, js_built.tables.edges_of(host_send).len);
}

test "javascript resolves function namespaces, chains, this-members, and prototypes" {
    const source =
        \\import { ext } from "./core.js";
        \\ext.Imported = function (s) { return new ext.Imported(s); };
        \\function ns() {}
        \\ns.walk = function (n) { return n > 0 ? ns.walk(n - 1) : 0; };
        \\var jQuery = function () {};
        \\jQuery.Event = function (s) { return new jQuery.Event(s); };
        \\jQuery.event = {
        \\    remove: function (n) { return n > 0 ? jQuery.event.remove(n - 1) : 0; },
        \\};
        \\function root() {}
        \\root.inner.climb = function (n) { return n > 0 ? root.inner.climb(n - 1) : 0; };
        \\function setup() {
        \\    this.findNext = function (n) { return n > 0 ? this.findNext(n - 1) : 0; };
        \\}
        \\var FBL = {};
        \\(function () {
        \\    this.iterate = function (n) { return n > 0 ? this.iterate(n - 1) : 0; };
        \\}).apply(FBL);
        \\function Observer() { this.observe(); }
        \\Observer.prototype.observe = function () { return new Observer(); };
        \\var Watcher = function Watcher() { this.scan(); };
        \\Watcher.prototype.scan = function () { return new Watcher(); };
        \\
    ;

    var built: Built = undefined;

    try built.init(.javascript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;
    const expected_recursive = [_][]const u8{
        "Imported",
        "walk",
        "Event",
        "remove",
        "climb",
        "findNext",
        "iterate",
        "Observer",
        "observe",
        "Watcher",
        "scan",
    };

    for (expected_recursive) |name| {
        const function = tables.function_of(name).?;

        try std.testing.expect(function.recursive);
    }
}

test "typescript resolves 16-member unions and union fields, param props, and arrays" {
    const wide_source =
        \\class E0 { cmp(o: Expr) { return cmp(this, o); } }
        \\class E1 { cmp(o: Expr) { return 1; } }
        \\class E2 { cmp(o: Expr) { return 2; } }
        \\class E3 { cmp(o: Expr) { return 3; } }
        \\class E4 { cmp(o: Expr) { return 4; } }
        \\class E5 { cmp(o: Expr) { return 5; } }
        \\class E6 { cmp(o: Expr) { return 6; } }
        \\class E7 { cmp(o: Expr) { return 7; } }
        \\class E8 { cmp(o: Expr) { return 8; } }
        \\class E9 { cmp(o: Expr) { return 9; } }
        \\class E10 { cmp(o: Expr) { return 10; } }
        \\class E11 { cmp(o: Expr) { return 11; } }
        \\class E12 { cmp(o: Expr) { return 12; } }
        \\class E13 { cmp(o: Expr) { return 13; } }
        \\class E14 { cmp(o: Expr) { return 14; } }
        \\class E15 { cmp(o: Expr) { return 15; } }
        \\type Expr = E0 | E1 | E2 | E3 | E4 | E5 | E6 | E7
        \\    | E8 | E9 | E10 | E11 | E12 | E13 | E14 | E15;
        \\function cmp(a: Expr, b: Expr) { return a.cmp(b); }
        \\class Holder {
        \\    constructor(public readonly list: Expr[]) {}
        \\    evalAll(o: Expr) { return this.list[0].cmp(o); }
        \\}
        \\
    ;

    var wide: Built = undefined;

    try wide.init(.typescript, wide_source, &returns_js_test);
    defer wide.deinit();

    const wide_tables = &wide.tables;
    const comparison_fn = wide_tables.function_of("cmp").?;
    const eval_all = wide_tables.method_of(&.{ .held = "Holder", .name = "evalAll" }).?;

    try std.testing.expect(comparison_fn.recursive);
    try std.testing.expectEqual(16, wide_tables.edges_of(comparison_fn).len);
    try std.testing.expectEqual(16, wide_tables.edges_of(eval_all).len);

    const field_source =
        \\class Base {
        \\    walk(): void {}
        \\    buffer(): void {}
        \\}
        \\class Node {
        \\    parent: Base | Node;
        \\    walk(): void { this.parent.walk(); }
        \\}
        \\class Overlay {
        \\    constructor(private parent: Base | Overlay) {}
        \\    buffer(): void { this.parent.buffer(); }
        \\}
        \\type Either = Base | Node;
        \\class Group {
        \\    children: (Base | Node)[] = [];
        \\    getChild(): Either | null { return null; }
        \\    run(): void {
        \\        for (const c of this.children) c.walk();
        \\        this.children[0].walk();
        \\        this.children.map(c => c.walk());
        \\        const ch = this.getChild();
        \\        if (ch) ch.walk();
        \\    }
        \\}
        \\
    ;

    var fields: Built = undefined;

    try fields.init(.typescript, field_source, &returns_js_test);
    defer fields.deinit();

    const field_tables = &fields.tables;
    const node_walk = field_tables.method_of(&.{ .held = "Node", .name = "walk" }).?;
    const overlay_buffer = field_tables.method_of(&.{ .held = "Overlay", .name = "buffer" }).?;
    const group_run = field_tables.method_of(&.{ .held = "Group", .name = "run" }).?;

    try std.testing.expect(node_walk.recursive);

    try expect_edges(field_tables, field_source, node_walk, &.{
        .{ "Base", "walk" },
        .{ "Node", "walk" },
    });

    try std.testing.expect(overlay_buffer.recursive);
    try expect_edges(field_tables, field_source, overlay_buffer, &.{
        .{ "Base", "buffer" },
        .{ "Overlay", "buffer" },
    });
    try std.testing.expectEqual(9, field_tables.edges_of(group_run).len);
}

test "typescript resolves spread, Array.from, slice copies, and Symbol.iterator" {
    const source =
        \\class Owner {
        \\    private objects = new Map<string, Owner>();
        \\    private items = new Set<Owner>();
        \\    private maybe: Owner[] | undefined;
        \\    private list: Owner[] = [];
        \\    spreadMap(): void {
        \\        for (const o of [...this.objects.values()]) o.spreadMap();
        \\    }
        \\    spreadSet(): void {
        \\        [...this.items].forEach(o => o.spreadSet());
        \\    }
        \\    spreadEntries(): string {
        \\        [...this.objects.entries()].map(([k, o]) => k + o.spreadEntries());
        \\        return "";
        \\    }
        \\    fromMap(): unknown {
        \\        return Array.from(this.objects.values()).map(o => o.fromMap());
        \\    }
        \\    fromList(): void {
        \\        for (const o of Array.from(this.list)) o.fromList();
        \\    }
        \\    sliceOpt(): void {
        \\        this.maybe?.slice().forEach(c => c.sliceOpt());
        \\    }
        \\    sliceCopy(): void {
        \\        const copy = this.maybe.slice();
        \\        copy[0].sliceCopy();
        \\    }
        \\    filterCopy(): void {
        \\        for (const c of this.list.filter(() => true)) c.filterCopy();
        \\    }
        \\    concatCopy(): void {
        \\        for (const c of this.list.concat([])) c.concatCopy();
        \\    }
        \\}
        \\class Case { readonly kind = "case"; }
        \\class Suite { readonly children: Collection; }
        \\class Collection {
        \\    *allTests(): Generator<Case, undefined, void> {
        \\        for (const child of this) yield* child.children.allTests();
        \\    }
        \\    *[Symbol.iterator](): Generator<Suite | Case, undefined, void> {}
        \\}
        \\class Bag implements Iterable<Bag> {
        \\    walk(): void {
        \\        for (const item of this) item.walk();
        \\    }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.typescript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;
    const owner_methods = [_][]const u8{
        "spreadMap",
        "spreadSet",
        "spreadEntries",
        "fromMap",
        "fromList",
        "sliceOpt",
        "sliceCopy",
        "filterCopy",
        "concatCopy",
    };

    for (owner_methods) |name| {
        const method = tables.method_of(&.{ .held = "Owner", .name = name }).?;

        try std.testing.expect(method.recursive);
    }

    const all_tests = tables.method_of(&.{ .held = "Collection", .name = "allTests" }).?;
    const bag_walk = tables.method_of(&.{ .held = "Bag", .name = "walk" }).?;

    try std.testing.expect(all_tests.recursive);
    try std.testing.expect(bag_walk.recursive);
}

test "a go variable bound by a call or a range takes the result or the element type" {
    const source = "package main\n\ntype encoder interface {\n\tEncode(dst []byte)\n}\n\n" ++
        "type multiEncoder []encoder\n\ntype writer struct {\n\tlast byte\n}\n\n" ++
        "type table map[string]*writer\n\nfunc newWriter() *writer {\n\treturn &writer{}\n}\n\n" ++
        "func (w *writer) Flush() {\n\tw.last = 0\n}\n\nfunc (w *writer) again() *writer {\n" ++
        "\treturn w\n}\n\nfunc makeField(v int) (e encoder, err error) {\n\t_ = v\n" ++
        "\treturn nil, nil\n}\n\nfunc (m multiEncoder) Encode(dst []byte) {\n" ++
        "\tfor _, e := range m {\n\t\te.Encode(dst)\n\t}\n}\n\nfunc (t table) Flush() {\n" ++
        "\tfor name, w := range t {\n\t\t_ = name\n\t\tw.Flush()\n\t}\n}\n\nfunc run() {\n" ++
        "\tout := newWriter()\n\tout.Flush()\n\te, err := makeField(1)\n\t_ = err.Error()\n" ++
        "\te.Encode(nil)\n\theld := out.again()\n\theld.Flush()\n}\n\nfunc main() {\n\trun()\n" ++
        "}\n";

    const keyed = "package main\n\ntype id string\n\nfunc (i id) label() string {\n" ++
        "\treturn \"id:\" + string(i)\n}\n\ntype target struct {\n\tname string\n}\n\n" ++
        "func (t target) title() string {\n\treturn t.name\n}\n\ntype list struct {\n" ++
        "\ttargets map[id]target\n}\n\nfunc (l *list) names() []string {\n\tout := []string{}\n" ++
        "\tfor k := range l.targets {\n\t\tout = append(out, k.label())\n\t}\n" ++
        "\tfor k, v := range l.targets {\n\t\tout = append(out, k.label(), v.title())\n\t}\n" ++
        "\treturn out\n}\n\nfunc main() {\n" ++
        "\tl := &list{targets: map[id]target{\"a\": {name: \"x\"}}}\n\tnames := l.names()\n" ++
        "\tif len(names) != 3 {\n\t\tpanic(\"names\")\n\t}\n}\n";

    try expect_receiver_types(.go, source, &.{
        .{ "e", "encoder" },
        .{ "w", "writer" },
        .{ "out", "writer" },
        .{ "err", "error" },
        .{ "e", "encoder" },
        .{ "out", "writer" },
        .{ "held", "writer" },
    });

    try expect_receiver_types(.go, keyed, &.{
        .{ "k", "id" },
        .{ "k", "id" },
        .{ "v", "target" },
        .{ "l", "list" },
    });
}

test "an array sized by a named constant gives its elements the type after the brackets" {
    const source = "const std = @import(\"std\");\n\nconst slot_count = 2;\n\n" ++
        "const Slot = struct {\n    used: bool,\n\n    fn take(slot: *Slot) void {\n" ++
        "        slot.used = true;\n    }\n};\n\n" ++
        "test \"an array sized by a constant types its element\" {\n" ++
        "    var slots: [slot_count]Slot = undefined;\n" ++
        "    var spare = [_]Slot{ .{ .used = false }, .{ .used = false } };\n\n" ++
        "    for (&slots) |*slot| slot.used = false;\n    slots[0].take();\n" ++
        "    spare[1].take();\n\n    try std.testing.expect(slots[0].used);\n" ++
        "    try std.testing.expect(spare[1].used);\n}\n";

    const sized = "package main\n\nconst slotCount = 4\n\ntype Slot struct {\n\tused bool\n}\n" ++
        "\nfunc (slot *Slot) take() {\n\tslot.used = true\n}\n\nfunc main() {\n" ++
        "\tvar slots [slotCount]Slot\n\tspare := [slotCount]Slot{}\n\tslots[0].take()\n" ++
        "\tspare[1].take()\n\tprintln(slots[0].used, spare[1].used)\n}\n";

    try expect_receiver_types(.zig, source, &.{
        .{ "slots[0]", "Slot" },
        .{ "spare[1]", "Slot" },
        .{ "std.testing", "null" },
        .{ "std.testing", "null" },
    });

    try expect_receiver_types(.go, sized, &.{
        .{ "slots[0]", "Slot" },
        .{ "spare[1]", "Slot" },
    });
}

test "a grouped or comptime value and an invoked function literal take the type inside" {
    const source = "package main\n\ntype Suite struct {\n\tname string\n}\n\n" ++
        "func (suite *Suite) run() string {\n\treturn suite.name\n}\n\n" ++
        "var suites = func() []*Suite {\n\treturn []*Suite{{name: \"a\"}}\n}()\n\n" ++
        "func main() {\n\tfor _, testCase := range suites {\n\t\tsuite := testCase\n" ++
        "\t\tprintln(suite.run())\n\t}\n\tfirst := (suites[0])\n\tprintln(first.run())\n}\n";

    const grouped = "const Message = struct {\n    size: u32,\n\n    fn worst() Message {\n" ++
        "        return .{ .size = 1 };\n    }\n\n    fn body(message: *const Message) u32 {\n" ++
        "        return message.size;\n    }\n};\n\ntest \"comptime\" {\n" ++
        "    const message = comptime Message.worst();\n    const fixed = (Message.worst());\n" ++
        "    _ = message.body();\n    _ = fixed.body();\n}\n";

    try expect_receiver_types(.go, source, &.{
        .{ "suite", "Suite" },
        .{ "first", "Suite" },
    });

    try expect_receiver_types(.zig, grouped, &.{
        .{ "Message", "Message" },
        .{ "Message", "Message" },
        .{ "message", "Message" },
        .{ "fixed", "Message" },
    });
}

test "a zig variable bound by a call or a for capture takes the result or the input type" {
    const source = "const Pool = struct {\n    count: u32,\n\n    fn init() !Pool {\n" ++
        "        return .{ .count = 0 };\n    }\n\n    fn reserve(pool: *Pool) ?*Pool {\n" ++
        "        return pool;\n    }\n\n    fn spin(pool: *Pool) void {\n" ++
        "        pool.count += 1;\n    }\n};\n\nfn make() Pool {\n    return .{ .count = 1 };\n" ++
        "}\n\nfn run(items: []Pool) !void {\n    var pool = try Pool.init();\n" ++
        "    const held = pool.reserve() orelse return;\n    held.spin();\n    pool.spin();\n" ++
        "    var made = make();\n    made.spin();\n    for (items, 0..) |*item, index| {\n" ++
        "        item.spin();\n        _ = index;\n    }\n}\n";

    try expect_receiver_types(.zig, source, &.{
        .{ "Pool", "Pool" },
        .{ "pool", "Pool" },
        .{ "held", "Pool" },
        .{ "pool", "Pool" },
        .{ "made", "Pool" },
        .{ "item", "Pool" },
    });
}

test "a zig type function call or its alias types a value by the struct it returns" {
    const source = "const std = @import(\"std\");\n\nfn QueueType(comptime T: type) type {\n" ++
        "    return struct {\n        items: [4]T,\n        count: u32,\n\n" ++
        "        const Queue = @This();\n\n        fn init() Queue {\n" ++
        "            return .{ .items = undefined, .count = 0 };\n        }\n\n" ++
        "        fn push(queue: *Queue, item: T) void {\n" ++
        "            queue.items[queue.count] = item;\n            queue.count += 1;\n" ++
        "        }\n\n        fn peek(queue: *const Queue) ?T {\n" ++
        "            if (queue.count == 0) return null;\n            return queue.items[0];\n" ++
        "        }\n    };\n}\n\nfn PairType(comptime T: type) type {\n    return struct {\n" ++
        "        left: T,\n        right: T,\n\n        fn sum(pair: @This()) T {\n" ++
        "            return pair.left + pair.right;\n        }\n    };\n}\n\ntest \"queue\" {\n" ++
        "    const Queue = QueueType(u32);\n    var queue = Queue.init();\n    queue.push(1);\n" ++
        "    var direct = QueueType(u8).init();\n    direct.push(2);\n" ++
        "    const pair: PairType(u32) = .{ .left = 1, .right = 2 };\n" ++
        "    try std.testing.expectEqual(@as(?u32, 1), queue.peek());\n" ++
        "    try std.testing.expectEqual(@as(?u8, 2), direct.peek());\n" ++
        "    try std.testing.expectEqual(@as(u32, 3), pair.sum());\n}\n";

    try expect_receiver_types(.zig, source, &.{
        .{ "Queue", "Queue" },
        .{ "queue", "Queue" },
        .{ "QueueType(u8)", "Queue" },
        .{ "direct", "Queue" },
        .{ "std.testing", "null" },
        .{ "queue", "Queue" },
        .{ "std.testing", "null" },
        .{ "direct", "Queue" },
        .{ "std.testing", "null" },
        .{ "pair", "PairType" },
    });
}

test "a value read by an index takes the element type and a slice keeps the slice type" {
    const zig_source = "const Node = struct {\n    weight: u32,\n\n" ++
        "    fn visit(node: *Node) void {\n        node.weight += 1;\n    }\n};\n\n" ++
        "const Tree = struct {\n    nodes: []Node,\n};\n\n" ++
        "fn walk(tree: *Tree, index: usize) void {\n    const node = &tree.nodes[index];\n" ++
        "    node.visit();\n    const rest = tree.nodes[1..];\n" ++
        "    for (rest) |*other| other.visit();\n    tree.nodes[0].visit();\n}\n";

    const go_source = "package main\n\ntype instr struct {\n\tindir int\n}\n\n" ++
        "func (i *instr) run() {\n\ti.indir = 0\n}\n\ntype engine struct {\n\tinstrs []instr\n" ++
        "\tnamed  map[string]*instr\n}\n\nfunc encode(e *engine) {\n\tfirst := &e.instrs[0]\n" ++
        "\tfirst.run()\n\trest := e.instrs[1:]\n\trest[0].run()\n\theld, ok := e.named[\"a\"]\n" ++
        "\t_ = ok\n\theld.run()\n}\n\nfunc main() {\n" ++
        "\tencode(&engine{instrs: make([]instr, 2), named: map[string]*instr{\"a\": {}}})\n}\n";

    try expect_receiver_types(.zig, zig_source, &.{
        .{ "node", "Node" },
        .{ "other", "Node" },
        .{ "tree.nodes[0]", "Node" },
    });

    try expect_receiver_types(.go, go_source, &.{
        .{ "first", "instr" },
        .{ "rest[0]", "instr" },
        .{ "held", "instr" },
    });
}

test "a rust variable bound by a method call takes the type the method returns" {
    const source = "struct Server {\n    port: u16,\n}\n\nstruct Connection {\n    open: bool,\n" ++
        "}\n\nimpl Server {\n    fn new() -> Self {\n        Server { port: 1 }\n    }\n\n" ++
        "    fn accept(&self) -> Connection {\n        Connection { open: self.port > 0 }\n" ++
        "    }\n}\n\nimpl Connection {\n    fn close(&mut self) {\n        self.open = false;\n" ++
        "    }\n}\n\nfn main() {\n    let server = Server::new();\n" ++
        "    let mut connection = server.accept();\n    connection.close();\n}\n";

    try expect_receiver_types(.rust, source, &.{
        .{ "server", "Server" },
        .{ "connection", "Connection" },
    });

    const imported = "struct Schedule {\n    ready: bool,\n}\n\nimpl Default for Schedule {\n" ++
        "    fn default() -> Self {\n        Schedule { ready: false }\n    }\n}\n\n" ++
        "impl Schedule {\n    fn initialize(&mut self) -> Result<(), String> {\n" ++
        "        self.ready = true;\n        Ok(())\n    }\n}\n\nmod tests {\n" ++
        "    use super::*;\n\n    pub fn run() -> bool {\n" ++
        "        let mut schedule = Schedule::default();\n" ++
        "        let _ = schedule.initialize();\n        let mut other = Vec::<u8>::new();\n" ++
        "        other.push(1);\n        schedule.ready\n    }\n}\n\nfn main() {\n" ++
        "    assert!(tests::run());\n}\n";

    try expect_receiver_types(.rust, imported, &.{
        .{ "schedule", "Schedule" },
        .{ "other", "Vec" },
    });

    const borrowed = "struct Wheel {\n    elapsed: u64,\n}\n\nimpl Wheel {\n" ++
        "    fn new() -> Wheel {\n        Wheel { elapsed: 0 }\n    }\n\n" ++
        "    fn poll(&mut self, now: u64) -> Option<u64> {\n        self.elapsed = now;\n" ++
        "        None\n    }\n}\n\nfn main() {\n    let wheel = &mut Wheel::new();\n" ++
        "    let _ = wheel.poll(1);\n    assert_eq!(wheel.elapsed, 1);\n}\n";

    try expect_receiver_types(.rust, borrowed, &.{.{ "wheel", "Wheel" }});

    const variant = "enum Shape {\n    Cube,\n    Sphere,\n}\n\nimpl Shape {\n" ++
        "    fn sides(&self) -> u32 {\n        match self {\n            Shape::Cube => 6,\n" ++
        "            Shape::Sphere => 1,\n        }\n    }\n}\n\nfn main() {\n" ++
        "    let shape = Shape::Cube;\n    let round = Shape::Sphere;\n" ++
        "    let sides = shape.sides();\n    let faces = round.sides();\n" ++
        "    assert_eq!(sides + faces, 7);\n}\n";

    try expect_receiver_types(.rust, variant, &.{
        .{ "shape", "Shape" },
        .{ "round", "Shape" },
    });
}

test "a rust variable bound through an unwrap or a field reference takes the type inside" {
    const unwrapped = "mod io {\n    pub type Result<T> = std::result::Result<T, String>;\n}\n\n" ++
        "#[derive(Debug)]\nenum Error {\n    WithLineNumber { line: u64 },\n    Plain,\n}\n\n" ++
        "impl Error {\n    fn line(&self) -> u64 {\n        match self {\n" ++
        "            Error::WithLineNumber { line } => *line,\n            Error::Plain => 0,\n" ++
        "        }\n    }\n}\n\nstruct Config {\n    depth: u32,\n}\n\nimpl Config {\n" ++
        "    fn load() -> Result<Config, Error> {\n        Ok(Config { depth: 1 })\n    }\n\n" ++
        "    fn read() -> io::Result<Config> {\n        Ok(Config { depth: 2 })\n    }\n\n" ++
        "    fn find() -> Option<Config> {\n        Some(Config { depth: 3 })\n    }\n\n" ++
        "    fn depth(&self) -> u32 {\n        self.depth\n    }\n}\n\n" ++
        "fn run() -> Result<u32, Error> {\n    let error = Error::WithLineNumber { line: 7 };\n" ++
        "    let loaded = Config::load()?;\n    let read = Config::read().unwrap();\n" ++
        "    let found = Config::find().expect(\"found\");\n    let plain = Error::Plain;\n" ++
        "    let lines = error.line() + plain.line();\n" ++
        "    Ok(loaded.depth() + read.depth() + found.depth() + lines as u32)\n}\n\n" ++
        "fn main() {\n    let total = run().unwrap();\n    assert_eq!(total, 13);\n}\n";

    try expect_receiver_types(.rust, unwrapped, &.{
        .{ "Config::read()", "Result" },
        .{ "Config::find()", "Option" },
        .{ "error", "Error" },
        .{ "plain", "Error" },
        .{ "loaded", "Config" },
        .{ "read", "Config" },
        .{ "found", "Config" },
        .{ "run()", "Result" },
    });

    const fielded = "struct Inner {\n    n: u32,\n}\n\nimpl Inner {\n" ++
        "    fn get(&self) -> u32 {\n        self.n\n    }\n}\n\nstruct Outer {\n" ++
        "    inner: Inner,\n}\n\nimpl Outer {\n    fn run(&mut self) -> u32 {\n" ++
        "        let held = &self.inner;\n        let first = held.get();\n" ++
        "        let changed = &mut self.inner;\n        changed.n += 1;\n" ++
        "        first + changed.get()\n    }\n}\n\nfn main() {\n" ++
        "    let mut outer = Outer { inner: Inner { n: 1 } };\n    assert_eq!(outer.run(), 3);\n" ++
        "}\n";

    try expect_receiver_types(.rust, fielded, &.{
        .{ "held", "Inner" },
        .{ "changed", "Inner" },
    });
}

test "a rust impl over a generic parameter names the type it implements" {
    const source = "trait Automaton {\n    fn pattern_len(&self) -> usize;\n}\n\nstruct Dense;\n" ++
        "\nimpl Automaton for Dense {\n    fn pattern_len(&self) -> usize {\n        1\n    }\n" ++
        "}\n\nstruct Regex<A> {\n    forward: A,\n}\n\nimpl<A: Automaton> Regex<A> {\n" ++
        "    fn forward(&self) -> &A {\n        &self.forward\n    }\n\n" ++
        "    fn pattern_len(&self) -> usize {\n        self.forward().pattern_len()\n    }\n}\n" ++
        "\nfn main() {\n    let regex = Regex { forward: Dense };\n" ++
        "    let count = regex.pattern_len();\n    assert_eq!(count, 1);\n}\n";

    var built: Built = undefined;

    try built.init(.rust, source, &returns_test);
    defer built.deinit();

    const length = built.tables.method_of(&.{ .held = "Regex", .name = "pattern_len" }).?;

    try std.testing.expect(built.tables.method_of(&.{ .held = "A", .name = "forward" }) == null);
    try std.testing.expect(!length.recursive);

    try expect_receiver_types(.rust, source, &.{
        .{ "self.forward()", "A" },
        .{ "self", "Regex" },
        .{ "regex", "Regex" },
    });
}

test "a rust value takes the type of a literal or a path call and none from a match" {
    const source = "pub struct Bytes {\n    pub data: Vec<u8>,\n}\n\nimpl Bytes {\n" ++
        "    pub fn with_capacity(size: usize) -> Bytes {\n" ++
        "        Bytes { data: Vec::with_capacity(size) }\n    }\n\n" ++
        "    pub fn put(&mut self, byte: u8) {\n        self.data.push(byte);\n    }\n}\n\n" ++
        "struct Level {\n    rank: u8,\n}\n\nimpl Level {\n" ++
        "    fn name(&self) -> &'static str {\n" ++
        "        if self.rank == 0 { \"trace\" } else { \"debug\" }\n    }\n}\n\nfn main() {\n" ++
        "    let level = Level { rank: 0 };\n    let held = &mut Level { rank: 1 };\n" ++
        "    let mut bytes = crate::Bytes::with_capacity(4);\n" ++
        "    let mut other = Vec::<u8>::new();\n    let text = match level.rank {\n" ++
        "        0 => \"zero\",\n        _ => \"many\",\n    };\n" ++
        "    let chosen = if text.is_empty() { level.name() } else { held.name() };\n" ++
        "    let total = text.len() + 1;\n    bytes.put(1);\n    other.push(total as u8);\n" ++
        "    assert_eq!(chosen.len(), 5);\n    assert_eq!(bytes.data.len() + other.len(), 2);\n" ++
        "}\n";

    try expect_receiver_types(.rust, source, &.{
        .{ "self.data", "Vec" },
        .{ "text", "null" },
        .{ "level", "Level" },
        .{ "held", "Level" },
        .{ "text", "null" },
        .{ "bytes", "Bytes" },
        .{ "other", "Vec" },
    });
}

test "a python attribute a method assigns from a constructor types its receiver" {
    const source = "class Headers:\n    def setdefault(self, key, value):\n" ++
        "        self.last = key\n\n\nclass Response:\n    def __init__(self, headers):\n" ++
        "        self.headers = Headers()\n        self.count = headers\n\n" ++
        "    def reset(self):\n        self.headers = Headers()\n\n" ++
        "    def store(self, key, value):\n        self.headers.setdefault(key, value)\n\n\n" ++
        "def make() -> Response:\n    return Response(0)\n\n\ndef save(storage, name):\n" ++
        "    node = storage.lookup(name)\n    handle = node.open(\"w\")\n" ++
        "    handle.write(\"x\")\n\n\ndef run():\n    response = make()\n" ++
        "    response.store(\"a\", 1)\n    other = response\n    other.reset()\n";

    const imported = "from collections import OrderedDict\n\n\nclass Cache:\n" ++
        "    def __init__(self):\n        self.store = OrderedDict()\n\n" ++
        "    def touch(self, key):\n        self.store[key] = 1\n" ++
        "        self.store.move_to_end(key)\n\n\ndef build():\n    table = OrderedDict()\n" ++
        "    table[\"a\"] = 1\n    table.move_to_end(\"a\")\n    cache = Cache()\n" ++
        "    cache.touch(\"b\")\n    return table, cache\n\n\nbuild()\n";

    try expect_receiver_types(.python, source, &.{
        .{ "self.headers", "Headers" },
        .{ "storage", "null" },
        .{ "node", "null" },
        .{ "handle", "null" },
        .{ "response", "Response" },
        .{ "other", "Response" },
    });

    const annotated = "from collections import OrderedDict\n" ++
        "from collections.abc import MutableMapping\n\n\nclass Store:\n" ++
        "    _store: OrderedDict[str, int]\n    adapters: MutableMapping[str, int]\n\n" ++
        "    def __init__(self):\n        self._store = OrderedDict()\n" ++
        "        self.adapters = OrderedDict()\n\n    def touch(self, key):\n" ++
        "        self._store[key] = 1\n        self._store.move_to_end(key)\n" ++
        "        self.adapters.setdefault(key, 0)\n\n\nStore().touch(\"a\")\n";

    try expect_receiver_types(.python, imported, &.{
        .{ "self.store", "OrderedDict" },
        .{ "table", "OrderedDict" },
        .{ "cache", "Cache" },
    });

    try expect_receiver_types(.python, annotated, &.{
        .{ "self._store", "OrderedDict" },
        .{ "self.adapters", "MutableMapping" },
        .{ "Store()", "Store" },
    });
}

test "a method that returns its receiver on every path gives its call the class type" {
    const python = "class Node:\n    def open(self, mode):\n        self.mode = mode\n" ++
        "        return self\n\n    def write(self, chunk):\n        self.chunk = chunk\n\n" ++
        "    def maybe(self, flag):\n        if flag:\n            return self\n\n" ++
        "    def other(self, flag):\n        if flag:\n            return None\n" ++
        "        return self\n\n\ndef save(node: Node, chunk):\n" ++
        "    handle = node.open(\"w\")\n    handle.write(chunk)\n" ++
        "    partial = node.maybe(True)\n    partial.write(chunk)\n" ++
        "    mixed = node.other(True)\n    mixed.write(chunk)\n" ++
        "    node.open(\"r\").write(chunk)\n";

    try expect_receiver_types(.python, python, &.{
        .{ "node", "Node" },
        .{ "handle", "Node" },
        .{ "node", "Node" },
        .{ "partial", "null" },
        .{ "node", "Node" },
        .{ "mixed", "null" },
        .{ "node.open(\"r\")", "Node" },
        .{ "node", "Node" },
    });

    const script = "class Builder {\n    add(part) {\n        this.last = part;\n" ++
        "        return this;\n    }\n\n    build() {\n        return this.last;\n    }\n\n" ++
        "    wrap() {\n        const inner = () => this;\n        return inner();\n    }\n}\n\n" ++
        "function make() {\n    const builder = new Builder();\n" ++
        "    const next = builder.add(\"a\");\n    const wrapped = builder.wrap();\n" ++
        "    return next.build() + wrapped.build();\n}\n";

    const expected_script = [_][2][]const u8{
        .{ "builder", "Builder" },
        .{ "builder", "Builder" },
        .{ "next", "Builder" },
        .{ "wrapped", "null" },
    };

    try expect_receiver_types(.javascript, script, &expected_script);
    try expect_receiver_types(.typescript, script, &expected_script);
}

test "self bound in an outer method resolves to the outer class" {
    const source = "class Outer:\n    def history(self):\n        return \"outer\"\n\n" ++
        "    def instrument(self):\n        prop = self\n\n        class Proxy:\n" ++
        "            def history(self):\n                return prop.history()\n\n" ++
        "        return Proxy\n";

    var built: Built = undefined;

    try built.init(.python, source, &returns_test);
    defer built.deinit();

    const nested = built.tables.method_of(&.{ .held = "Proxy", .name = "history" }).?;
    const outer = built.tables.method_of(&.{ .held = "Outer", .name = "history" }).?;
    const edges = built.tables.edges_of(nested);

    try std.testing.expectEqual(1, edges.len);
    try std.testing.expectEqual(outer, &built.tables.functions()[edges[0].target]);
    try std.testing.expect(!nested.recursive);
}

test "a class method called through this closes a cycle" {
    const source = "class Walker {\n    walk(node) {\n        return this.helper(node);\n" ++
        "    }\n\n    helper(node) {\n        return this.walk(node);\n    }\n}\n";

    var built: Built = undefined;

    try built.init(.javascript, source, &returns_test);
    defer built.deinit();

    for ([_][]const u8{ "walk", "helper" }) |name| {
        try std.testing.expect(built.tables.method_of(&.{
            .held = "Walker",
            .name = name,
        }).?.recursive);
    }
}

test "a lambda bound to a name is a function of that name" {
    const source = "const arrow = (d) => arrow(d - 1);\n\nconst viaConst = function (d) {\n" ++
        "    return viaConst(d - 1);\n};\n\nconst count = 4;\n";

    var built: Built = undefined;

    try built.init(.javascript, source, &returns_test);
    defer built.deinit();

    for ([_][]const u8{ "arrow", "viaConst" }) |name| {
        try std.testing.expect(built.tables.function_of(name).?.recursive);
    }

    try std.testing.expectEqual(null, built.tables.function_of("count"));
}

test "a variable assigned a function literal is a function of that name" {
    const source = "package main\n\nfunc run() int {\n    var inner func(int) int\n" ++
        "    inner = func(d int) int {\n        return inner(d - 1)\n    }\n" ++
        "    return inner(3)\n}\n";

    var built: Built = undefined;

    try built.init(.go, source, &returns_test);
    defer built.deinit();

    const inner = built.tables.function_of("inner").?;
    const run = built.tables.function_of("run").?;

    try std.testing.expect(inner.recursive);
    try std.testing.expect(!run.recursive);
}

test "a call through a local container resolves to its member" {
    const source = "const S = struct {\n    fn step(d: u32) u32 {\n" ++
        "        return viaStruct(d - 1);\n    }\n};\n\n" ++
        "fn viaStruct(d: u32) u32 {\n    return S.step(d);\n}\n";

    var built: Built = undefined;

    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    const outer = built.tables.function_of("viaStruct").?;
    const step = built.tables.method_of(&.{ .held = "S", .name = "step" }).?;

    try std.testing.expect(outer.recursive);
    try std.testing.expect(step.recursive);
}

test "a call through the enclosing class name resolves to its method" {
    const source = "class A:\n    def run(self):\n        return A.run(self)\n\n\n" ++
        "class B:\n    def step(self):\n        return A.run(self)\n";

    var built: Built = undefined;

    try built.init(.python, source, &returns_test);
    defer built.deinit();

    const run = built.tables.method_of(&.{ .held = "A", .name = "run" }).?;
    const step = built.tables.method_of(&.{ .held = "B", .name = "step" }).?;

    try std.testing.expect(run.recursive);
    try std.testing.expect(!step.recursive);
}

test "a call through a this alias resolves to the container member" {
    const source = "pub const Pool = struct {\n    const Self = " ++ "@This();\n\n" ++
        "    pub fn open() u32 {\n        return Self.reserve(1);\n    }\n\n" ++
        "    fn reserve(count: u32) u32 {\n        return count;\n    }\n};\n";

    var built: Built = undefined;

    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    const opened = built.tables.function_of("open").?;
    const reserved = built.tables.function_of("reserve").?;
    const edges = built.tables.edges_of(opened);

    try std.testing.expectEqual(1, edges.len);
    try std.testing.expectEqual(reserved, &built.tables.functions()[edges[0].target]);
}

test "a this alias resolves to the container that declares it" {
    const source = "pub const Table = struct {\n    const Outer = @This();\n\n" ++
        "    pub const Builder = struct {\n        pub fn values(builder: *Builder) u32 {\n" ++
        "            _ = builder;\n            return Outer.values(1);\n        }\n    };\n\n" ++
        "    pub fn values(count: u32) u32 {\n        return count + 41;\n    }\n};\n";

    var built: Built = undefined;

    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    const nested = built.tables.method_of(&.{ .held = "Builder", .name = "values" }).?;
    const outer = built.tables.method_of(&.{ .held = "Table", .name = "values" }).?;
    const edges = built.tables.edges_of(nested);

    try std.testing.expectEqual(1, edges.len);
    try std.testing.expectEqual(outer, &built.tables.functions()[edges[0].target]);
    try std.testing.expect(!nested.recursive);
}

test "a this alias at file level resolves to no nested container" {
    const source = "const Clock = @This();\n\npub fn init(count: u32) u32 {\n" ++
        "    return count + 41;\n}\n\nconst Container = struct {\n" ++
        "    fn init(count: u32) u32 {\n        return Clock.init(count);\n    }\n};\n";

    var built: Built = undefined;

    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    const nested = built.tables.method_of(&.{ .held = "Container", .name = "init" }).?;
    const file = built.tables.method_of(&.{ .held = "Clock", .name = "init" }).?;
    const edges = built.tables.edges_of(nested);

    try std.testing.expectEqual(1, edges.len);
    try std.testing.expectEqual(file, &built.tables.functions()[edges[0].target]);
    try std.testing.expect(!nested.recursive);
}

test "a zig file struct names its functions and fields by its this alias" {
    const source = "const Node = @This();\nconst Same = @This();\n\n" ++
        "next: ?*const Node,\nweight: u32,\n\n" ++
        "fn walk(self: *const Node) u32 {\n    const next = self.next orelse return 0;\n\n" ++
        "    return 1 + next.walk();\n}\n\n" ++
        "fn count(self: *const Same) u32 {\n    return self.spin() + self.weight;\n}\n\n" ++
        "fn spin(self: *const Node) u32 {\n    return self.weight;\n}\n\n" ++
        "fn total(self: *const Node) u32 {\n    return Node.count(self);\n}\n\n" ++
        "const Inner = struct {\n    fn spin(inner: Inner) u32 {\n" ++
        "        _ = inner;\n\n        return 0;\n    }\n};\n";

    var built: Built = undefined;

    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    const functions = tables.functions();
    const walk = tables.method_of(&.{ .held = "Node", .name = "walk" }).?;
    const count = tables.method_of(&.{ .held = "Node", .name = "count" }).?;
    const spin = tables.method_of(&.{ .held = "Node", .name = "spin" }).?;
    const total = tables.method_of(&.{ .held = "Node", .name = "total" }).?;

    try std.testing.expectEqual(1, tables.edges_of(walk).len);
    try std.testing.expectEqual(walk, &functions[tables.edges_of(walk)[0].target]);
    try std.testing.expectEqual(1, tables.edges_of(count).len);
    try std.testing.expectEqual(spin, &functions[tables.edges_of(count)[0].target]);
    try std.testing.expectEqual(1, tables.edges_of(total).len);
    try std.testing.expectEqual(count, &functions[tables.edges_of(total)[0].target]);
    try std.testing.expectEqual(0, tables.edges_of(spin).len);
    try std.testing.expect(walk.recursive);
    try std.testing.expect(!count.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Inner", .name = "spin" }) != null);
    try std.testing.expectEqual(null, tables.method_of(&.{ .held = "Same", .name = "walk" }));
}

test "a file without a this alias and a module give their functions no container" {
    const zig_source = "next: u32,\n\nfn walk(value: u32) u32 {\n    return value;\n}\n";
    const python_source = "Node = 1\n\n\ndef walk(value):\n    return walk(value)\n";
    var zig: Built = undefined;

    try zig.init(.zig, zig_source, &returns_test);
    defer zig.deinit();

    var python: Built = undefined;

    try python.init(.python, python_source, &returns_test);
    defer python.deinit();

    try std.testing.expectEqual(null, zig.tables.function_of("walk").?.container);
    try std.testing.expectEqual(null, python.tables.function_of("walk").?.container);
}

test "a type named through a this alias or a named struct is the nested type" {
    const source = "const Glyph = @This();\n\nwidth: u32,\nsize: Glyph.Size,\n\n" ++
        "pub const Size = struct {\n    width: f64,\n\n    fn half(size: Size) f64 {\n" ++
        "        return size.width / 2;\n    }\n};\n\npub const Outer = struct {\n" ++
        "    pub const Inner = struct {\n        fn half(inner: Inner) u32 {\n" ++
        "            _ = inner;\n            return 1;\n        }\n    };\n\n" ++
        "    fn half(outer: Outer) u32 {\n        _ = outer;\n        return 0;\n    }\n};\n\n" ++
        "fn half(glyph: Glyph) u32 {\n    _ = glyph.size.half();\n    return glyph.width / 2;\n" ++
        "}\n\nfn run(group: Glyph.Size, inner: Outer.Inner) f64 {\n    _ = inner.half();\n" ++
        "    return group.half();\n}\n";

    try expect_receiver_types(.zig, source, &.{
        .{ "glyph.size", "Size" },
        .{ "inner", "Inner" },
        .{ "group", "Size" },
    });

    var built: Built = undefined;

    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    try std.testing.expect(!built.tables.method_of(&.{
        .held = "Glyph",
        .name = "half",
    }).?.recursive);
}

test "a member alias in a qualified type names the type its value names" {
    const source = "const std = @import(\"std\");\n\nfn RecordType(comptime width: u32) type {\n" ++
        "    return struct {\n        bytes: [width]u8,\n\n        const Inner = @This();\n\n" ++
        "        fn first(record: *const Inner) u8 {\n            return record.bytes[0];\n" ++
        "        }\n    };\n}\n\nconst Plain = struct {\n    count: u32,\n\n" ++
        "    fn total(plain: Plain) u32 {\n        return plain.count;\n    }\n};\n\n" ++
        "const Holder = struct {\n    record: Encoder.Record,\n    counted: Encoder.Counted,\n" ++
        "    bytes: Encoder.Bytes,\n\n    fn sum(holder: *const Holder) u32 {\n" ++
        "        const length: u32 = @intCast(holder.bytes.items.len);\n\n" ++
        "        return holder.record.first() + holder.counted.total() + length;\n    }\n};\n\n" ++
        "const Encoder = struct {\n    pub const Record = RecordType(4);\n" ++
        "    pub const Counted = Plain;\n    pub const Bytes = std.ArrayList(u8);\n};\n\n" ++
        "test \"a member alias of a qualified type names the type its value names\" {\n" ++
        "    const holder: Holder = .{\n        .record = .{ .bytes = .{ 1, 2, 3, 4 } },\n" ++
        "        .counted = .{ .count = 2 },\n        .bytes = .empty,\n    };\n\n" ++
        "    try std.testing.expectEqual(@as(u32, 3), holder.sum());\n}\n";

    try expect_receiver_types(.zig, source, &.{
        .{ "holder.record", "Inner" },
        .{ "holder.counted", "Plain" },
        .{ "std", "null" },
        .{ "std.testing", "null" },
        .{ "holder", "Holder" },
    });
}

test "a nested alias of an outside type is not the file type of the same name" {
    const source = "const std = @import(\"std\");\n\nconst Handler = struct {\n    count: u32,\n" ++
        "\n    const Stream = std.ArrayList(u8);\n\n    fn deinit(handler: *Handler) void {\n" ++
        "        handler.count = 0;\n    }\n};\n\nconst Stream = struct {\n" ++
        "    handler: Handler,\n    parser_stream: Handler.Stream,\n\n" ++
        "    fn deinit(self: *Stream, gpa: std.mem.Allocator) void {\n" ++
        "        self.handler.deinit();\n        self.parser_stream.deinit(gpa);\n    }\n};\n\n" ++
        "test \"a nested alias is not the file-level type of the same name\" {\n" ++
        "    var stream: Stream = .{ .handler = .{ .count = 1 }, .parser_stream = .empty };\n\n" ++
        "    try stream.parser_stream.append(std.testing.allocator, 1);\n" ++
        "    stream.deinit(std.testing.allocator);\n" ++
        "    try std.testing.expectEqual(@as(u32, 0), stream.handler.count);\n}\n";

    var built: Built = undefined;

    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    try std.testing.expect(!built.tables.method_of(&.{
        .held = "Stream",
        .name = "deinit",
    }).?.recursive);

    try expect_receiver_types(.zig, source, &.{
        .{ "std", "null" },
        .{ "self.handler", "Handler" },
        .{ "self.parser_stream", "null" },
        .{ "stream.parser_stream", "null" },
        .{ "stream", "Stream" },
        .{ "std.testing", "null" },
    });
}

test "a type path through a nested union names the container it ends in" {
    const source = "const std = @import(\"std\");\n\npub const Type = struct {\n" ++
        "    data: Data,\n\n    pub const Data = union(enum) {\n        parameter: Parameter,\n" ++
        "        other: u32,\n\n        pub const Parameter = struct {\n" ++
        "            type: *const Type,\n            depth: u32,\n        };\n    };\n\n" ++
        "    fn describe(self: Type, budget: u32) u32 {\n        if (budget == 0) return 0;\n\n" ++
        "        return switch (self.data) {\n" ++
        "            .parameter => |parameter| describe_parameter(\n" ++
        "                .{ .info = parameter },\n                budget - 1,\n            ),\n" ++
        "            .other => |value| value,\n        };\n    }\n};\n\n" ++
        "const Options = struct {\n    info: Type.Data.Parameter,\n};\n\n" ++
        "fn describe_parameter(options: Options, budget: u32) u32 {\n" ++
        "    return options.info.type.describe(budget) + options.info.depth;\n}\n\n" ++
        "test \"a three segment type path names the innermost container\" {\n" ++
        "    const leaf: Type = .{ .data = .{ .other = 3 } };\n" ++
        "    const node: Type = .{ .data = .{ .parameter = .{ .type = &leaf, .depth = 1 } } };\n" ++
        "\n    try std.testing.expectEqual(@as(u32, 4), node.describe(4));\n}\n";

    var built: Built = undefined;

    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    try std.testing.expect(built.tables.method_of(&.{
        .held = "Type",
        .name = "describe",
    }).?.recursive);
    try std.testing.expect(built.tables.function_of("describe_parameter").?.recursive);

    try expect_receiver_types(.zig, source, &.{
        .{ "options.info.type", "Type" },
        .{ "std.testing", "null" },
        .{ "node", "Type" },
    });
}

test "a function is found by its node" {
    var built: Built = undefined;

    try built.init(.rust, source_rust_test, &returns_test);
    defer built.deinit();

    const tables = &built.tables;

    for (tables.functions()) |*function| {
        try std.testing.expectEqual(function, tables.function_at(function.node).?);
    }

    const open = tables.function_of("open").?;
    const body = built.front.view(open.node).?.as_function().?.body().?;

    try std.testing.expectEqual(null, tables.function_at(body.index()));
    try std.testing.expectEqual(null, tables.function_at(0));
}

test "every function and method takes a row" {
    var built: Built = undefined;

    try built.init(.rust, source_rust_test, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    const functions = tables.functions();
    const expected = [_][]const u8{ "helper", "open", "other", "quiet", "run" };
    var names: [expected.len][]const u8 = undefined;

    try std.testing.expectEqual(expected.len, functions.len);

    for (functions, 0..) |*function, index| names[index] = function.name.text(source_rust_test);

    std.mem.sort([]const u8, &names, {}, text_less);

    for (expected, names) |wanted, name| try std.testing.expectEqualStrings(wanted, name);

    const open = tables.function_of("open").?;

    try std.testing.expectEqualStrings("Port", open.container.?.text(source_rust_test));
    try std.testing.expect(open.fallible);
    try std.testing.expect(open.value);

    const quiet = tables.function_of("quiet").?;

    try std.testing.expect(!quiet.fallible);
    try std.testing.expect(!quiet.value);
    try std.testing.expectEqual(null, tables.function_of("missing"));
}

test "a call becomes an edge from the caller to the callee" {
    var built: Built = undefined;

    try built.init(.rust, source_rust_test, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    const open = tables.function_of("open").?;
    const edges = tables.edges_of(open);
    const target = tables.functions()[edges[0].target];

    try std.testing.expectEqual(1, edges.len);
    try std.testing.expectEqualStrings("helper", target.name.text(source_rust_test));
    try std.testing.expectEqualStrings("helper()", edges[0].call.text(source_rust_test));
}

test "a method call through a field resolves by the field type" {
    var built: Built = undefined;

    try built.init(.rust, source_rust_test, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    const run = tables.function_of("run").?;
    const edges = tables.edges_of(run);
    const target = tables.functions()[edges[0].target];

    try std.testing.expectEqual(1, edges.len);
    try std.testing.expectEqualStrings("open", target.name.text(source_rust_test));
    try std.testing.expect(tables.method_of(&.{ .held = "Port", .name = "open" }) != null);
    try std.testing.expectEqual(null, tables.method_of(&.{ .held = "Server", .name = "open" }));
}

test "a cycle marks every member recursive" {
    var built: Built = undefined;

    try built.init(.rust, source_rust_test, &returns_test);
    defer built.deinit();

    const tables = &built.tables;

    for ([_][]const u8{ "helper", "other" }) |name| {
        try std.testing.expect(tables.function_of(name).?.recursive);
    }

    for ([_][]const u8{ "open", "run", "quiet" }) |name| {
        try std.testing.expect(!tables.function_of(name).?.recursive);
    }
}

test "value of answers by the spelled return or the returned value" {
    var built: Built = undefined;

    try built.init(.rust, source_rust_test, &returns_test);
    defer built.deinit();

    try std.testing.expectEqual(true, built.tables.value_of("run"));
    try std.testing.expectEqual(false, built.tables.value_of("quiet"));
    try std.testing.expectEqual(null, built.tables.value_of("missing"));

    const unspelled: Calls.Returns = .{
        .nothing_words = &.{"None"},
        .optional_markers = &.{},
        .spelled = false,
    };

    var python: Built = undefined;

    try python.init(.python, source_python_test, &unspelled);
    defer python.deinit();

    try std.testing.expectEqual(true, python.tables.value_of("gives"));
    try std.testing.expectEqual(false, python.tables.value_of("gives_nothing"));
    try std.testing.expectEqual(false, python.tables.value_of("quiet"));
}

test "an alias names the path it stands for" {
    const source = "const held = std.mem;\nconst count = 4;\n\nfn run() void {}\n";
    var built: Built = undefined;

    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    const target = built.tables.alias_of("held").?;

    try std.testing.expectEqualStrings("std.mem", target.text(source));
    try std.testing.expectEqual(null, built.tables.alias_of("count"));
}

fn text_less(context: void, left: []const u8, right: []const u8) bool {
    _ = context;
    assert(left.len <= std.math.maxInt(u32));
    assert(right.len <= std.math.maxInt(u32));

    return std.mem.order(u8, left, right) == .lt;
}

const source_python_test = "def gives():\n    return 1\n\n\ndef gives_nothing():\n" ++
    "    return None\n\n\ndef quiet():\n    pass\n";

const source_rust_test = "struct Server {\n    port: Port,\n}\n\n" ++
    "struct Port {\n    value: u16,\n}\n\n" ++
    "impl Port {\n    fn open(&self) -> Result<(), Error> {\n        helper();\n\n" ++
    "        Ok(())\n    }\n}\n\nfn helper() {\n    other();\n}\n\n" ++
    "fn other() {\n    helper();\n}\n\nfn run(server: &Server) -> u32 {\n" ++
    "    server.port.open();\n\n    1\n}\n\nfn quiet() {}\n";

test "go generic receiver methods bind to the base type" {
    const source =
        \\package main
        \\
        \\type List[T any] struct {
        \\    kids []*List[T]
        \\}
        \\
        \\func (l *List[T]) Self(n int) {
        \\    if n > 0 {
        \\        l.Self(n - 1)
        \\    }
        \\}
        \\
        \\func (l List[T]) Kids() {
        \\    for _, k := range l.kids {
        \\        k.Kids()
        \\    }
        \\}
        \\
        \\func (l *List[_]) Blank(n int) {
        \\    if n > 0 {
        \\        l.Blank(n - 1)
        \\    }
        \\}
        \\
        \\func (l *List[T]) Leaf() {}
        \\
        \\type Pair[K, V any] struct {
        \\    next *Pair[K, V]
        \\}
        \\
        \\func (p *Pair[K, V]) Walk() {
        \\    if p.next != nil {
        \\        p.next.Walk()
        \\    }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.go, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expect(tables.method_of(&.{ .held = "List", .name = "Self" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "List", .name = "Kids" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "List", .name = "Blank" }).?.recursive);
    try std.testing.expect(!tables.method_of(&.{ .held = "List", .name = "Leaf" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Pair", .name = "Walk" }).?.recursive);
    try std.testing.expectEqual(null, tables.method_of(&.{ .held = "T", .name = "Self" }));
    try std.testing.expectEqual(null, tables.method_of(&.{ .held = "V", .name = "Walk" }));
    try std.testing.expectEqual(null, tables.method_of(&.{ .held = "_", .name = "Blank" }));

    try expect_receiver_types(.go, source, &.{
        .{ "l", "List" },
        .{ "k", "List" },
        .{ "l", "List" },
        .{ "p.next", "Pair" },
    });
}

test "go calls through explicit generic instantiations resolve to the function" {
    const source =
        \\package main
        \\
        \\func Explicit[T any](x T, n int) T {
        \\    if n == 0 {
        \\        return x
        \\    }
        \\    return Explicit[T](x, n-1)
        \\}
        \\
        \\func Two[K comparable, V any](m map[K]V, n int) int {
        \\    if n == 0 {
        \\        return len(m)
        \\    }
        \\    return Two[K, V](m, n-1)
        \\}
        \\
        \\func Inferred[T any](x T, n int) T {
        \\    if n == 0 {
        \\        return x
        \\    }
        \\    return Inferred(x, n-1)
        \\}
        \\
        \\func Helper[T any](x T) T {
        \\    return x
        \\}
        \\
        \\func Caller[T any](x T) T {
        \\    return Helper[T](x)
        \\}
        \\
        \\func Dispatch(fns []func(int), x int) {
        \\    fns[0](x)
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.go, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expect(tables.function_of("Explicit").?.recursive);
    try std.testing.expect(tables.function_of("Two").?.recursive);
    try std.testing.expect(tables.function_of("Inferred").?.recursive);
    try std.testing.expect(!tables.function_of("Helper").?.recursive);
    try std.testing.expect(!tables.function_of("Caller").?.recursive);
    try std.testing.expect(!tables.function_of("Dispatch").?.recursive);
    try expect_edges(tables, source, tables.function_of("Caller").?, &.{.{ "", "Helper" }});
    try expect_edges(tables, source, tables.function_of("Dispatch").?, &.{});
}

test "rust module qualified and turbofish path calls resolve to their targets" {
    const source =
        \\trait Runner {
        \\    fn via_trait(&self, n: u32);
        \\}
        \\
        \\fn by_crate(n: u32) -> u32 {
        \\    if n == 0 { return 0; }
        \\    crate::by_crate(n - 1)
        \\}
        \\
        \\fn by_self(n: u32) -> u32 {
        \\    if n == 0 { return 0; }
        \\    self::by_self(n - 1)
        \\}
        \\
        \\fn by_crate_generic<T>(n: u32) -> u32 {
        \\    if n == 0 { return 0; }
        \\    crate::by_crate_generic::<T>(n - 1)
        \\}
        \\
        \\fn qualified() {}
        \\
        \\mod inner {
        \\    pub fn by_super(n: u32) -> u32 {
        \\        if n == 0 { return 0; }
        \\        super::inner::by_super(n - 1)
        \\    }
        \\}
        \\
        \\struct Plain;
        \\
        \\impl Plain {
        \\    fn plain(&self, n: u32) {
        \\        if n > 0 { Self::plain(self, n - 1); }
        \\    }
        \\    fn qualified(&self, n: u32) {
        \\        if n > 0 { <Self>::qualified(self, n - 1); }
        \\    }
        \\    fn turbofish<T>(&self, n: u32) {
        \\        if n > 0 { Self::turbofish::<T>(self, n - 1); }
        \\    }
        \\}
        \\
        \\impl Runner for Plain {
        \\    fn via_trait(&self, n: u32) {
        \\        if n > 0 { <Self as Runner>::via_trait(self, n - 1); }
        \\    }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.rust, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expect(tables.function_of("by_crate").?.recursive);
    try std.testing.expect(tables.function_of("by_self").?.recursive);
    try std.testing.expect(tables.function_of("by_crate_generic").?.recursive);
    try std.testing.expect(tables.function_of("by_super").?.recursive);
    try std.testing.expect(!tables.function_of("qualified").?.recursive);
    const plain_methods = [_][]const u8{ "plain", "qualified", "turbofish", "via_trait" };

    for (plain_methods) |name| {
        try std.testing.expect(tables.method_of(&.{ .held = "Plain", .name = name }).?.recursive);
    }
    try expect_edges(
        tables,
        source,
        tables.method_of(&.{ .held = "Plain", .name = "qualified" }).?,
        &.{.{ "Plain", "qualified" }},
    );
}

test "rust module path calls distinguish modules and ignore roots above crate" {
    const source =
        \\mod a {
        \\    pub fn dup(n: u32) -> u32 {
        \\        if n == 0 { return 0; }
        \\        self::dup(n - 1)
        \\    }
        \\}
        \\
        \\mod b {
        \\    pub fn dup(n: u32) -> u32 {
        \\        super::a::dup(n)
        \\    }
        \\}
        \\
        \\fn top(n: u32) -> u32 {
        \\    super::top(n - 1)
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.rust, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    var recursive_dups: u32 = 0;
    var non_recursive_dups: u32 = 0;

    for (tables.functions()) |*function| {
        const name = function.name.text(source);
        if (!std.mem.eql(u8, name, "dup")) continue;

        if (function.recursive) {
            recursive_dups += 1;
        } else {
            non_recursive_dups += 1;
        }
    }

    try std.testing.expectEqual(1, recursive_dups);
    try std.testing.expectEqual(1, non_recursive_dups);
    try std.testing.expect(!tables.function_of("top").?.recursive);
}

test "rust smart pointer array slice vec and option wrapper types resolve receivers" {
    const source =
        \\struct Plain {
        \\    one: Box<Plain>,
        \\    rc: Rc<Plain>,
        \\    arc: Arc<Plain>,
        \\    pin: Pin<Box<Plain>>,
        \\    cow: Cow<'static, Plain>,
        \\    arr: [Box<Plain>; 2],
        \\    kids: Vec<Plain>,
        \\    boxed_kids: Vec<Box<Plain>>,
        \\    opt: Option<Box<Plain>>,
        \\    cell: RefCell<Plain>,
        \\    mu: Mutex<Box<Plain>>,
        \\    sl: &'static [Plain],
        \\}
        \\
        \\impl Plain {
        \\    fn boxed(&self) { self.one.boxed(); }
        \\    fn rc(&self) { self.rc.rc(); }
        \\    fn arc(&self) { self.arc.arc(); }
        \\    fn pin(&self) { self.pin.pin(); }
        \\    fn cow(&self) { self.cow.cow(); }
        \\    fn arr(&self) { self.arr[0].arr(); }
        \\    fn first(&self) { self.kids[0].first(); }
        \\    fn walk(&self) { for k in &self.kids { k.walk(); } }
        \\    fn walk_iter(&self) { for k in self.kids.iter() { k.walk_iter(); } }
        \\    fn boxed_first(&self) { self.boxed_kids[0].boxed_first(); }
        \\    fn opt_if_let(&self) { if let Some(p) = &self.opt { p.opt_if_let(); } }
        \\    fn opt_match(&self) { match &self.opt { Some(p) => p.opt_match(), None => {} } }
        \\    fn opt_unwrap(&self) { self.opt.as_ref().unwrap().opt_unwrap(); }
        \\    fn opt_for(&self) { for p in &self.opt { p.opt_for(); } }
        \\    fn cell_fn(&self) { self.cell.borrow().cell_fn(); }
        \\    fn mu_fn(&self) { self.mu.lock().unwrap().mu_fn(); }
        \\    fn sl(&self) { self.sl[0].sl(); }
        \\    fn push(&mut self, item: Plain) { self.kids.push(item); }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.rust, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    const recursive_names = [_][]const u8{
        "boxed",
        "rc",
        "arc",
        "pin",
        "cow",
        "arr",
        "first",
        "walk",
        "walk_iter",
        "boxed_first",
        "opt_if_let",
        "opt_match",
        "opt_unwrap",
        "opt_for",
        "cell_fn",
        "mu_fn",
        "sl",
    };

    for (recursive_names) |name| {
        try std.testing.expect(tables.method_of(&.{ .held = "Plain", .name = name }).?.recursive);
    }

    try std.testing.expect(!tables.method_of(&.{ .held = "Plain", .name = "push" }).?.recursive);
}

const RustTargets = struct {
    held: []const u8 = "Plain",
    name: []const u8,
    targets: []const []const u8,
};

fn rust_targets_expect(source: []const u8, cases: []const RustTargets) !void {
    assert(cases.len > 0);
    assert(source.len > 0);

    var built: Built = undefined;

    try built.init(.rust, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;

    for (cases) |case| {
        errdefer std.debug.print("{s}\n", .{case.name});

        const method = tables.method_of(&.{ .held = case.held, .name = case.name }).?;
        const edges = tables.edges_of(method);

        try std.testing.expectEqual(case.targets.len, edges.len);

        for (edges, case.targets) |edge, target| {
            const name = tables.functions()[edge.target].name;

            try std.testing.expectEqualStrings(target, name.text(source));
        }
    }
}

pub fn rust_rows_expect(source: []const u8, targets: []const []const u32) !void {
    assert(source.len > 0);
    assert(targets.len > 0);

    var built: Built = undefined;

    try built.init(.rust, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expectEqual(targets.len, tables.functions().len);

    for (tables.functions(), targets, 0..) |*function, expected, row| {
        errdefer std.debug.print("row {d}\n", .{row});

        const edges = tables.edges_of(function);

        try std.testing.expectEqual(expected.len, edges.len);

        for (edges, expected) |edge, target| try std.testing.expectEqual(target, edge.target);
    }
}

test "a rust method call reaches a wrapper's own method before its target's" {
    const source =
        \\use std::cell::RefCell;
        \\use std::pin::Pin;
        \\use std::rc::Rc;
        \\use std::sync::{Mutex, RwLock};
        \\struct Plain {
        \\    boxed: Box<Plain>, cell: Rc<RefCell<Plain>>, kids: Vec<Rc<Plain>>,
        \\    lock: Mutex<Rc<Plain>>, option: Option<Rc<Plain>>, pinned: Pin<Rc<Plain>>,
        \\    rc: Rc<Plain>, shared: RwLock<Box<Plain>>,
        \\}
        \\impl Plain {
        \\    fn clone(&self) -> u32 { (*self.rc).clone() }
        \\    fn as_mut(&self) -> u32 { self.rc.as_mut() }
        \\    fn as_ref(&self) -> u32 { self.rc.as_ref().as_ref() }
        \\    fn borrow(&self) -> u32 { self.rc.borrow() }
        \\    fn clone_boxed(&self) -> u32 { self.boxed.clone() }
        \\    fn clone_cell(&self) -> u32 { self.cell.borrow().clone() }
        \\    fn clone_chained(&self) -> u32 { self.rc.clone().clone_chained() }
        \\    fn clone_deref(&self) -> u32 {
        \\        match &self.option { Some(s) => (**s).clone(), None => 0 }
        \\    }
        \\    fn clone_kids(&self) { for k in &self.kids { k.clone(); } }
        \\    fn clone_lock(&self) -> Rc<Plain> { self.lock.lock().unwrap().clone() }
        \\    fn clone_option(&self) -> Rc<Plain> { self.option.as_ref().unwrap().clone() }
        \\    fn clone_pinned(&self) -> Pin<Rc<Plain>> { self.pinned.clone() }
        \\    fn clone_rc(&self) -> Rc<Plain> { self.rc.clone() }
        \\    fn clone_receiver(self: Rc<Self>) -> Rc<Plain> { self.clone() }
        \\    fn clone_reference(&self) { let held = &self; held.clone(); }
        \\    fn clone_shared(&self) -> u32 { self.shared.read().unwrap().clone() }
        \\    fn eq(&self) -> u32 { self.rc.eq() }
        \\    fn into(self: Rc<Self>) -> u32 { self.rc.into() }
        \\    fn walk(&self) -> u32 { self.rc.walk() + self.boxed.walk() + self.pinned.walk() }
        \\}
        \\
    ;

    try rust_targets_expect(source, &.{
        .{ .name = "as_mut", .targets = &.{"as_mut"} },
        .{ .name = "as_ref", .targets = &.{"as_ref"} },
        .{ .name = "borrow", .targets = &.{"borrow"} },
        .{ .name = "clone", .targets = &.{"clone"} },
        .{ .name = "clone_boxed", .targets = &.{"clone"} },
        .{ .name = "clone_cell", .targets = &.{"clone"} },
        .{ .name = "clone_chained", .targets = &.{"clone_chained"} },
        .{ .name = "clone_deref", .targets = &.{"clone"} },
        .{ .name = "clone_kids", .targets = &.{} },
        .{ .name = "clone_lock", .targets = &.{} },
        .{ .name = "clone_option", .targets = &.{} },
        .{ .name = "clone_pinned", .targets = &.{} },
        .{ .name = "clone_rc", .targets = &.{} },
        .{ .name = "clone_receiver", .targets = &.{} },
        .{ .name = "clone_reference", .targets = &.{} },
        .{ .name = "clone_shared", .targets = &.{"clone"} },
        .{ .name = "eq", .targets = &.{"eq"} },
        .{ .name = "into", .targets = &.{"into"} },
        .{ .name = "walk", .targets = &.{ "walk", "walk", "walk" } },
    });
}

test "a rust wrapper has a conditional trait only when its target has it" {
    const source =
        \\use std::borrow::Borrow;
        \\use std::fmt;
        \\use std::rc::Rc;
        \\#[derive(Clone)]
        \\struct Copied { boxed: Box<Copied> }
        \\struct Node { boxed: Box<Node>, rc: Rc<Node> }
        \\impl Copied {
        \\    fn copy(&self) -> Box<Copied> { self.boxed.clone() }
        \\}
        \\impl Clone for Node {
        \\    fn clone(&self) -> Node { Node { boxed: self.boxed.clone(), rc: self.rc.clone() } }
        \\}
        \\impl PartialEq for Node { fn eq(&self, other: &Node) -> bool { self.rc.eq(&other.rc) } }
        \\impl fmt::Display for Node {
        \\    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result { f.write_str("node") }
        \\}
        \\impl Node {
        \\    fn borrow(&self) -> &Node { self.rc.borrow() }
        \\    fn to_string(&self) -> String { self.rc.to_string() }
        \\}
        \\
    ;

    try rust_targets_expect(source, &.{
        .{ .held = "Copied", .name = "copy", .targets = &.{} },
        .{ .held = "Node", .name = "borrow", .targets = &.{} },
        .{ .held = "Node", .name = "clone", .targets = &.{} },
        .{ .held = "Node", .name = "eq", .targets = &.{} },
        .{ .held = "Node", .name = "to_string", .targets = &.{} },
    });
}

test "a rust wrapper has a trait without required methods through the impl block" {
    const source =
        \\use std::error::Error;
        \\use std::fmt;
        \\use std::sync::Arc;
        \\#[derive(Debug)]
        \\struct Plain { boxed: Box<Plain>, other: Box<Other>, shared: Arc<Plain> }
        \\#[derive(Debug)]
        \\struct Other { boxed: Box<Other> }
        \\impl Error for Plain {}
        \\impl fmt::Display for Plain {
        \\    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result { f.write_str("plain") }
        \\}
        \\impl Plain {
        \\    fn source(&self) -> u32 { 1 }
        \\    fn source_boxed(&self) -> Option<&(dyn Error + 'static)> { self.boxed.source() }
        \\    fn source_other(&self) -> u32 { self.other.source() }
        \\    fn source_shared(&self) -> Option<&(dyn Error + 'static)> { self.shared.source() }
        \\}
        \\impl Other { fn source(&self) -> u32 { 2 } }
        \\struct Walk { boxed: Box<Walk> }
        \\struct Step { boxed: Box<Step> }
        \\impl Iterator for Walk { type Item = u8; fn next(&mut self) -> Option<u8> { None } }
        \\impl Iterator for Step { type Item = u8; fn next(&mut self) -> Option<u8> { None } }
        \\impl ExactSizeIterator for Walk {}
        \\impl Walk {
        \\    fn len(&self) -> u32 { 0 }
        \\    fn len_boxed(&self) -> usize { self.boxed.len() }
        \\}
        \\impl Step {
        \\    fn len(&self) -> u32 { 0 }
        \\    fn len_boxed(&self) -> u32 { self.boxed.len() }
        \\}
        \\
    ;

    try rust_targets_expect(source, &.{
        .{ .held = "Plain", .name = "source_boxed", .targets = &.{} },
        .{ .held = "Plain", .name = "source_other", .targets = &.{"source"} },
        .{ .held = "Plain", .name = "source_shared", .targets = &.{} },
        .{ .held = "Step", .name = "len_boxed", .targets = &.{"len"} },
        .{ .held = "Walk", .name = "len_boxed", .targets = &.{} },
    });
}

test "a rust impl under an attribute holds its methods" {
    const source =
        \\struct Plain(u8);
        \\#[allow(non_snake_case)]
        \\#[cfg(any(test, for_docs))]
        \\impl Plain { fn own(&self) { self.other() } fn other(&self) {} }
        \\#[cfg(test)]
        \\impl Drop for Plain { fn drop(&mut self) { self.other() } }
        \\impl Plain { fn outer(&self, held: &Plain) { held.own() } }
        \\
    ;

    try rust_targets_expect(source, &.{
        .{ .name = "drop", .targets = &.{"other"} },
        .{ .name = "other", .targets = &.{} },
        .{ .name = "outer", .targets = &.{"own"} },
        .{ .name = "own", .targets = &.{"other"} },
    });
}

test "a rust call through a shared reference reaches the impl for the reference" {
    const source =
        \\use std::io::{Read, Result, Write};
        \\struct File;
        \\impl Write for File {
        \\    fn write(&mut self, bytes: &[u8]) -> Result<usize> { (&*self).write(bytes) }
        \\    fn flush(&mut self) -> Result<()> { (&mut *self).flush() }
        \\}
        \\impl Write for &File {
        \\    fn write(&mut self, bytes: &[u8]) -> Result<usize> { Ok(1) }
        \\    fn flush(&mut self) -> Result<()> { Ok(()) }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{ &.{2}, &.{1}, &.{}, &.{} });
}

test "a rust receiver behind many references reaches the method of its type" {
    const counts = [_]u32{ 1, 126, 127, 128, 200, 254 };

    inline for (counts) |count| {
        const references: [count]u8 = @splat('&');
        const source =
            "struct Plain;\nimpl Plain { fn go(&self) { (" ++ &references ++ "self).go(); } }\n";

        try rust_targets_expect(source, &.{.{ .name = "go", .targets = &.{"go"} }});
    }
}

test "a rust method on a type of another file calls the type's own method" {
    const source =
        \\trait Symbol {
        \\    fn bind(&self) -> u8;
        \\    fn kind(&self, at: u8) -> u8;
        \\    fn walk(&self, at: u8);
        \\}
        \\impl<E: Endian> Symbol for elf::Symbol64<E> {
        \\    fn bind(&self) -> u8 { self.bind() }
        \\    fn kind(&self, at: u8) -> u8 { self.kind(at) + self.bind() }
        \\    fn walk(&self, at: u8) { if at > 0 { self.walk(at - 1) } }
        \\}
        \\impl<T: Symbol> Symbol for crate::rc::UniqueRc<T> {
        \\    fn bind(&self) -> u8 { (**self).bind() }
        \\    fn kind(&self, at: u8) -> u8 { (**self).kind(at) }
        \\    fn walk(&self, at: u8) { (**self).walk(at) }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{ &.{}, &.{}, &.{}, &.{}, &.{3}, &.{5}, &.{}, &.{}, &.{} });
}

test "a rust call of its own name on a type of another file recurs when it can end" {
    const source =
        \\use crate::types::Table;
        \\impl Size for Table {
        \\    fn argument(&self, key: u32) -> u32 { log(self.argument(key)); 1 }
        \\    fn arm(&self, key: u32) -> u32 { match key { 0 => self.arm(key), _ => 1 } }
        \\    fn condition(&self, key: u32) -> u32 { if self.condition(key) > 0 { 1 } else { 2 } }
        \\    fn early_return(&self, key: u32) -> u32 {
        \\        if key == 0 { return 0; }
        \\        self.early_return(key)
        \\    }
        \\    fn early_try(&self, key: u32) -> Option<u32> {
        \\        let _n = check(key)?;
        \\        self.early_try(key)
        \\    }
        \\    fn head(&self, key: u32) -> u32 { for _ in 0..self.head(key) {} 1 }
        \\    fn hidden(&self, key: u32) -> u32 { ensure!(key > 0); self.hidden(key) }
        \\    fn labeled(&self, key: u32) -> u32 {
        \\        'held: { if key == 0 { break 'held 1; } self.labeled(key) }
        \\    }
        \\    fn lazy_and(&self, key: u32) -> bool { key == 0 && self.lazy_and(key) }
        \\    fn lazy_first(&self, key: u32) -> bool { self.lazy_first(key) && key == 0 }
        \\    fn lazy_or(&self, key: u32) -> bool { key == 0 || self.lazy_or(key) }
        \\    fn let_else(&self, key: u32) -> u32 {
        \\        let Some(n) = some(key) else { return self.let_else(key); };
        \\        n
        \\    }
        \\    fn logged(&self, key: u32) -> u32 { assert!(key > 0); self.logged(key) }
        \\    fn other(&self, key: u32) -> u32 { self.other(key + 1) }
        \\    fn plain(&self, key: u32) -> u32 { self.plain(key) }
        \\    fn returned(&self, key: u32) -> u32 { return self.returned(key); }
        \\    fn scrutinee(&self, key: u32) -> u32 { match self.scrutinee(key) { 0 => 1, _ => 2 } }
        \\    fn then(&self, key: u32) -> u32 { if key == 0 { self.then(key) } else { 1 } }
        \\    fn while_body(&self, key: u32) { while key > 0 { self.while_body(key); } }
        \\    fn wrapped(&self, key: u32) -> u32 { unsafe { self.wrapped(key) } }
        \\}
        \\
    ;

    try rust_targets_expect(source, &.{
        .{ .held = "Table", .name = "argument", .targets = &.{} },
        .{ .held = "Table", .name = "arm", .targets = &.{"arm"} },
        .{ .held = "Table", .name = "condition", .targets = &.{} },
        .{ .held = "Table", .name = "early_return", .targets = &.{"early_return"} },
        .{ .held = "Table", .name = "early_try", .targets = &.{"early_try"} },
        .{ .held = "Table", .name = "head", .targets = &.{} },
        .{ .held = "Table", .name = "hidden", .targets = &.{"hidden"} },
        .{ .held = "Table", .name = "labeled", .targets = &.{"labeled"} },
        .{ .held = "Table", .name = "lazy_and", .targets = &.{"lazy_and"} },
        .{ .held = "Table", .name = "lazy_first", .targets = &.{} },
        .{ .held = "Table", .name = "lazy_or", .targets = &.{"lazy_or"} },
        .{ .held = "Table", .name = "let_else", .targets = &.{"let_else"} },
        .{ .held = "Table", .name = "logged", .targets = &.{} },
        .{ .held = "Table", .name = "other", .targets = &.{"other"} },
        .{ .held = "Table", .name = "plain", .targets = &.{} },
        .{ .held = "Table", .name = "returned", .targets = &.{} },
        .{ .held = "Table", .name = "scrutinee", .targets = &.{} },
        .{ .held = "Table", .name = "then", .targets = &.{"then"} },
        .{ .held = "Table", .name = "while_body", .targets = &.{"while_body"} },
        .{ .held = "Table", .name = "wrapped", .targets = &.{} },
    });
}

test "a rust path to its own name on a type of another file recurs when it can end" {
    const source =
        \\pub struct Local;
        \\impl Num for Local {
        \\    fn abs(self) -> Self { Local::abs(self) }
        \\}
        \\impl Num for f32 {
        \\    fn abs(self) -> Self { f32::abs(self) }
        \\    fn is_nan(&self) -> bool { Self::is_nan(*self) }
        \\    fn make(x: u8) -> Self { if x == 0 { Self::make(1) } else { 1.0 } }
        \\    fn max(self, other: Self) -> Self { Self::max(self, other) }
        \\}
        \\impl Len for Vec<u8> {
        \\    fn first(&self) -> Option<&u8> { <Self as Len>::first(self) }
        \\    fn is_empty(&self) -> bool { Vec::<u8>::is_empty(self) }
        \\    fn len(&self) -> usize { Vec::len(&*self) }
        \\}
        \\impl Len for str {
        \\    fn len(&self) -> usize { <str>::len(self) }
        \\}
        \\
    ;

    try rust_targets_expect(source, &.{
        .{ .held = "Local", .name = "abs", .targets = &.{"abs"} },
        .{ .held = "f32", .name = "abs", .targets = &.{} },
        .{ .held = "f32", .name = "is_nan", .targets = &.{} },
        .{ .held = "f32", .name = "make", .targets = &.{"make"} },
        .{ .held = "f32", .name = "max", .targets = &.{} },
        .{ .held = "Vec", .name = "first", .targets = &.{"first"} },
        .{ .held = "Vec", .name = "is_empty", .targets = &.{} },
        .{ .held = "Vec", .name = "len", .targets = &.{} },
        .{ .held = "str", .name = "len", .targets = &.{} },
    });
}

test "a rust call reaches a method with the same number of parameters" {
    const source =
        \\use crate::types::{Event, Foreign, Gauge, Text};
        \\impl Extend<Text> for Foreign {
        \\    fn extend<I: Iterator>(&mut self, items: I) { self.extend(items.map(Event::new)) }
        \\}
        \\impl From<Text> for Foreign {
        \\    fn from(text: Text) -> Self { Foreign::from(text.held) }
        \\}
        \\impl Gauge<'_> for Foreign {
        \\    fn grow(&mut self, by: u32) { if by > 0 { self.grow::<u8>(by - 1) } }
        \\}
        \\impl Steps for Foreign {
        \\    fn missing(&self, text: Text) { self.missing() }
        \\    fn push(&mut self, text: Text, kind: u8) { self.push((text, kind)); }
        \\    fn seen(&self, #[cfg(a)] text: Text) { if self.open() { Self::seen(&self.next) } }
        \\    fn stated(&self) { Self::stated() }
        \\}
        \\
    ;

    try rust_targets_expect(source, &.{
        .{ .held = "Foreign", .name = "extend", .targets = &.{} },
        .{ .held = "Foreign", .name = "from", .targets = &.{} },
        .{ .held = "Foreign", .name = "grow", .targets = &.{"grow"} },
        .{ .held = "Foreign", .name = "missing", .targets = &.{} },
        .{ .held = "Foreign", .name = "push", .targets = &.{} },
        .{ .held = "Foreign", .name = "seen", .targets = &.{"seen"} },
        .{ .held = "Foreign", .name = "stated", .targets = &.{} },
    });
}

test "a rust call skips a conversion from a type other than its argument" {
    const source =
        \\use crate::color::{Hsva, Hwba, Srgba, Xyza as Tone};
        \\pub struct Hsla;
        \\pub type Alias = Hsla;
        \\impl From<Hsla> for Hsva {
        \\    fn from(value: Hsla) -> Self { Hsva }
        \\}
        \\pub struct Paint;
        \\impl Paint {
        \\    fn alias(value: Alias) { Hsva::from(value); }
        \\    fn annotated() { let value: Hwba = held(); Hsva::from(value); }
        \\    fn borrowed(value: &Srgba) { Hsva::from(value.held); }
        \\    fn generic<T>(value: T) { Hsva::from(value); }
        \\    fn other(value: crate::color::Srgba) { Hsva::from(value); }
        \\    fn renamed(value: Tone) { Hsva::from(value); }
        \\    fn same(value: crate::paint::Hsla) { Hsva::from(value); }
        \\    fn unknown() { let value = held(); Hsva::from(value); }
        \\}
        \\
    ;

    try rust_targets_expect(source, &.{
        .{ .held = "Paint", .name = "alias", .targets = &.{"from"} },
        .{ .held = "Paint", .name = "annotated", .targets = &.{} },
        .{ .held = "Paint", .name = "borrowed", .targets = &.{"from"} },
        .{ .held = "Paint", .name = "generic", .targets = &.{} },
        .{ .held = "Paint", .name = "other", .targets = &.{} },
        .{ .held = "Paint", .name = "renamed", .targets = &.{} },
        .{ .held = "Paint", .name = "same", .targets = &.{"from"} },
        .{ .held = "Paint", .name = "unknown", .targets = &.{"from"} },
    });
}

test "a rust call reaches the one function of its name through an alias of a type" {
    const source =
        \\use crate::types::{Real, Scale, Tone};
        \\pub struct Grid;
        \\impl Grid {
        \\    fn halve(&self, step: f64) { let half: Real = step / 2.0; self.halve(half); }
        \\    fn narrow(step: Real) { let half: f64 = step / 2.0; Self::narrow(half); }
        \\}
        \\impl Scale for Tone {
        \\    fn scale(&self, by: f64) { let half: Real = by / 2.0; self.scale(half); }
        \\}
        \\
    ;

    try rust_targets_expect(source, &.{
        .{ .held = "Grid", .name = "halve", .targets = &.{"halve"} },
        .{ .held = "Grid", .name = "narrow", .targets = &.{"narrow"} },
        .{ .held = "Tone", .name = "scale", .targets = &.{"scale"} },
    });
}

test "a rust raw identifier names the function of its plain name" {
    const source =
        \\pub struct r#Held;
        \\impl Held {
        \\    fn r#go(&self) { self.go(); }
        \\    fn walk(&self) { self.r#walk(); r#Held::r#make(self); }
        \\    fn make(held: &r#Held) { held.walk(); r#helper(); }
        \\}
        \\fn helper() {}
        \\
    ;

    try rust_rows_expect(source, &.{ &.{0}, &.{ 1, 2 }, &.{ 1, 3 }, &.{} });
}

test "a rust type is told from the type of its name in another module" {
    const source =
        \\pub struct Held { near: Option<Box<Held>> }
        \\impl Held { pub fn go(&self) { if let Some(held) = &self.near { held.go() } } }
        \\pub mod inner {
        \\    pub struct Held { up: super::Held, near: Option<Box<self::Held>> }
        \\    impl Held { pub fn go(&self) { self.up.go() } }
        \\    impl Held { pub fn near(&self) { if let Some(held) = &self.near { held.go() } } }
        \\    pub mod deep {
        \\        pub struct Held { up: super::super::Held, beside: super::Held }
        \\        impl Held { pub fn go(&self) { self.up.go() } }
        \\        impl Held { pub fn near(&self) { self.beside.near() } }
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{ &.{0}, &.{0}, &.{1}, &.{0}, &.{2} });
}

test "a rust type path that leads out of the file names no type of the file" {
    const source =
        \\use hashbrown::hash_set as base;
        \\pub struct HashSet { base: base::HashSet<u8> }
        \\impl HashSet { fn clear(&mut self) { self.base.clear() } }
        \\impl HashSet { fn make() { <base::HashSet<u8>>::make() } }
        \\impl HashSet { fn own() { if held() { <HashSet>::own() } } }
        \\pub struct Above { far: super::Above, list: Vec<super::Above>, near: Box<self::Above> }
        \\impl Above { fn far(&self) { self.far.far() } }
        \\impl Above { fn item(&self) { self.list[0].item() } }
        \\impl Above { fn near(&self) { if held() { self.near.near() } } }
        \\impl Above { fn root(held: &crate::Above) { if open() { <crate::Above>::root(held) } } }
        \\impl Above { fn global(&self) { <::base::Above>::global(self) } }
        \\
    ;

    try rust_rows_expect(
        source,
        &.{ &.{}, &.{}, &.{2}, &.{}, &.{}, &.{5}, &.{6}, &.{} },
    );
}

test "a rust call with generic arguments yields the result its function declares" {
    const source =
        \\use std::rc::Rc;
        \\pub struct Other;
        \\pub struct Held;
        \\impl Other { fn len(&self) -> usize { 0 } fn take(self) {} }
        \\impl Held { fn len(&self) -> usize { 1 } fn take(self) {} }
        \\impl Held { fn plain<T>() -> Self { Held } fn others<T>() -> Other { Other } }
        \\impl Held { fn seek<T>() -> Option<Self> { None } }
        \\impl Held { fn shared<T>() -> Rc<Self> { Rc::new(Held) } }
        \\impl Held { fn swap<T, const N: usize>(&self) -> &Self { self } }
        \\fn make<T>(held: T) -> Held { Held }
        \\fn plain() { let held = Held::plain::<(u8, u8)>(); held.len(); held.take(); }
        \\fn others() { let held = Held::others::<Vec<Vec<u8>>>(); held.len(); held.take(); }
        \\fn option() { let mut held = Held::seek::<fn(u8) -> u8>(); held.take(); }
        \\fn opened() { let held = Held::seek::<u8>().unwrap(); held.take(); }
        \\fn shared() { let held = Held::shared::<u8>(); held.len(); }
        \\fn chained(held: Held) { held.swap::<u8, 3>().swap::<u16, { 1 + 2 }>().len(); }
        \\fn free() { let held = make::<u8>(1); held.take(); make::<_>(1).len(); }
        \\fn listed() { let held = Vec::<Held>::new(); held.len(); held[0].len(); }
        \\fn less(held: Held) -> bool { let one = held.len() < 3; one == (held.len() > (3)) }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 4, 2, 3 },
        &.{ 5, 0, 1 },
        &.{6},
        &.{ 6, 3 },
        &.{ 7, 2 },
        &.{ 2, 8, 8 },
        &.{ 9, 3, 2, 9 },
        &.{2},
        &.{ 2, 2 },
    });
}

test "a rust call on one type of a generic reaches the impl of that type" {
    const source =
        \\use std::marker::PhantomData;
        \\use std::rc::Rc;
        \\pub struct First;
        \\pub struct Second;
        \\pub struct Writer<'a, T> { held: &'a u8, kind: PhantomData<T> }
        \\impl<'a> Writer<'a, First> { fn write(&self) { self.push(1, 2) } }
        \\impl<'a> Writer<'a, First> { fn push(&self, one: u8, two: u8) {} }
        \\#[allow(unused)]
        \\impl<'a> Writer<'a, Second> { fn write(&self) { self.push(1) } }
        \\#[allow(unused)]
        \\impl<'b> Writer<'b, Second> { fn push(&self, one: u8) {} }
        \\impl<'a> Writer<'a, First> { fn next(self) -> Writer<'a, Second> { todo!() } }
        \\fn both(one: Writer<First>, two: &Writer<Second>) { one.push(1, 2); two.push(1); }
        \\fn chained(first: Writer<'_, First>) { first.next().push(1); }
        \\fn reached(first: Writer<'_, First>) { first.next().write(); }
        \\fn typed(second: &mut Rc<Writer<'_, Second>>) { second.write(); }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{1},
        &.{},
        &.{3},
        &.{},
        &.{},
        &.{ 1, 3 },
        &.{ 3, 4 },
        &.{ 2, 4 },
        &.{2},
    });
}

test "a rust call that yields Self reaches the methods of the implemented type" {
    const source =
        \\use std::rc::Rc;
        \\pub struct Held;
        \\pub trait Raw { fn next(self) -> Self; fn both(self) -> u8; fn size(&self) -> u8; }
        \\impl Raw for *const u8 {
        \\    fn next(self) -> Self { self }
        \\    fn both(self) -> u8 { self.next().next().size() }
        \\    fn size(&self) -> u8 { self.next().size() }
        \\}
        \\pub trait Cut { fn cut(&self) -> &Self; fn size(&self) -> usize; fn go(&self); }
        \\impl Cut for [u8] {
        \\    fn cut(&self) -> &Self { self }
        \\    fn size(&self) -> usize { 1 }
        \\    fn go(&self) { self.cut().size(); self.cut().cut().len(); }
        \\}
        \\pub trait Shared { fn itself(self) -> Self; fn length(&self); fn go(self); }
        \\impl Shared for Rc<Held> {
        \\    fn itself(self) -> Self { self }
        \\    fn length(&self) {}
        \\    fn go(self) { let held = self.itself(); held.length(); held.len(); }
        \\}
        \\impl Held { fn len(&self) {} }
        \\impl Held { fn find() -> Option<Self> { None } }
        \\impl Held { fn found() { Self::find().unwrap().len() } }
        \\impl Held { fn matched() { match Self::find() { Some(held) => held.len(), None => {} } } }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 3, 3, 5 },
        &.{ 3, 5 },
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 9, 10, 9, 9 },
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 15, 16, 18 },
        &.{},
        &.{},
        &.{ 18, 19 },
        &.{ 19, 18 },
    });
}

test "a rust module declared under two conditions prefers its first functions" {
    const source =
        \\#[cfg(not(windows))]
        \\mod system {
        \\    pub struct Lock;
        \\    impl Lock { pub fn open() -> Self { Lock } pub fn close(&self) {} }
        \\    pub fn enter() -> Lock { Lock::open() }
        \\    pub fn only() {}
        \\}
        \\#[cfg(windows)]
        \\mod system {
        \\    pub struct Lock;
        \\    impl Lock { pub fn open() -> Self { Lock } pub fn close(&self) { self.close() } }
        \\    pub fn enter() -> Lock { Lock::open() }
        \\}
        \\pub fn entered() { system::enter(); system::only(); }
        \\pub fn built() { let lock = system::Lock::open(); lock.close(); }
        \\pub fn typed(lock: &system::Lock) { lock.close(); }
        \\pub fn rooted() { crate::system::enter(); self::system::Lock::open().close(); }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{0},
        &.{},
        &.{},
        &.{5},
        &.{4},
        &.{ 2, 3 },
        &.{ 0, 1 },
        &.{1},
        &.{ 2, 0, 1 },
    });
}

test "a rust inherent method comes before a trait method of its name" {
    const source =
        \\use std::rc::Rc;
        \\pub struct X;
        \\pub trait T { fn len(&self) {} fn go(self) where Self: Sized {} fn mix(&self) {} }
        \\impl X { fn len(&self) {} fn go(self) {} fn mix(self) {} }
        \\impl T for X {
        \\    fn len(&self) { self.len() }
        \\    fn go(self) { self.go() }
        \\    fn mix(&self) { self.mix() }
        \\}
        \\impl X { fn paths(&self) { X::len(self); T::len(self); <X as T>::len(self); } }
        \\pub struct Y;
        \\impl T for Y { fn len(&self) { self.len() } fn go(self) { self.go() } fn mix(&self) {} }
        \\impl Y { fn go(&self) {} fn mix(self) {} }
        \\pub fn owned(x: X, y: Y, z: &Y) { x.len(); y.len(); z.mix(); y.mix(); }
        \\pub fn shared(x: Rc<X>, y: Rc<Y>) { x.len(); y.len(); }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{3},
        &.{4},
        &.{8},
        &.{ 3, 6, 6 },
        &.{10},
        &.{11},
        &.{},
        &.{},
        &.{},
        &.{ 3, 10, 12, 14 },
        &.{ 3, 10 },
    });
}

test "a rust value of a type in a module reaches the methods of that type" {
    const source =
        \\pub struct Lock;
        \\impl Lock { pub fn open() -> Self { Lock } pub fn close(&self) {} }
        \\pub mod system {
        \\    pub struct Lock;
        \\    impl Lock { pub fn open() -> Self { Lock } pub fn close(&self) {} }
        \\    impl Lock { pub fn next(self) -> super::Lock { super::Lock } }
        \\    pub mod inner {
        \\        pub struct Lock;
        \\        impl Lock { pub fn open() -> Option<Self> { None } pub fn close(&self) {} }
        \\        impl Lock { fn near() { super::Lock::open().close(); } }
        \\        impl Lock { fn far() { super::super::Lock::open().close(); } }
        \\    }
        \\}
        \\pub struct Held { deep: Box<system::inner::Lock>, list: Vec<system::Lock>, plain: Lock }
        \\pub fn deep(held: &Held) { held.deep.close(); held.list[0].close(); held.plain.close(); }
        \\pub fn typed(lock: &system::Lock, more: &system::inner::Lock) {
        \\    lock.close();
        \\    more.close();
        \\}
        \\pub fn rooted(lock: &crate::system::Lock, more: self::Lock) {
        \\    lock.close();
        \\    more.close();
        \\}
        \\pub fn listed(one: &[system::Lock]) { one[0].close(); for each in one { each.close(); } }
        \\pub fn option(held: Option<system::Lock>) { if let Some(lock) = held { lock.close(); } }
        \\pub fn built() { let lock = system::Lock::open(); lock.close(); }
        \\pub fn chained() { crate::system::Lock::open().next().close(); }
        \\pub fn opened() { let lock = self::system::inner::Lock::open().unwrap(); lock.close(); }
        \\pub fn borrowed() { let lock = &system::Lock::open(); lock.close(); (*lock).close(); }
        \\pub fn outside(held: &std::fmt::Formatter) { held.alternate(); std::rc::Rc::new(1); }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 2, 3 },
        &.{ 0, 1 },
        &.{ 6, 3, 1 },
        &.{ 3, 6 },
        &.{ 3, 1 },
        &.{ 3, 3 },
        &.{3},
        &.{ 2, 3 },
        &.{ 1, 2, 4 },
        &.{ 5, 6 },
        &.{ 2, 3, 3 },
        &.{},
    });
}

test "a rust call through a module yields what the function there returns" {
    const source =
        \\pub struct errno(i32);
        \\impl errno { pub fn last() -> errno { errno(0) } pub fn get(&self) -> i32 { self.0 } }
        \\pub mod system {
        \\    pub struct Lock;
        \\    impl Lock { pub fn open() -> Self { Lock } pub fn close(&self) {} }
        \\    pub fn enter() -> Lock { Lock::open() }
        \\    pub fn opened() -> Option<Lock> { None }
        \\}
        \\pub fn enter() -> errno { errno::last() }
        \\pub fn plain() { let held = errno::last(); held.get(); errno::last().get(); }
        \\pub fn entered() { let held = system::enter(); held.close(); system::enter().close(); }
        \\pub fn option() { if let Some(held) = system::opened() { held.close(); } }
        \\pub fn rooted() { self::enter().get(); crate::system::enter().close(); }
        \\pub mod other {
        \\    pub fn enter() -> super::errno { super::enter() }
        \\    pub fn go() { enter().get(); super::enter().get(); super::system::enter().close(); }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{2},
        &.{},
        &.{0},
        &.{ 0, 1, 0, 1 },
        &.{ 4, 3, 3, 4 },
        &.{ 5, 3 },
        &.{ 1, 6, 3, 4 },
        &.{6},
        &.{ 1, 11, 1, 6, 3, 4 },
    });
}

test "a rust value indexed by a range reaches the impl of its slice" {
    const source =
        \\use std::ops::{Index, RangeFull};
        \\pub struct Held;
        \\pub struct Text { held: String }
        \\pub trait Go { fn go(&self) {} fn cut(&self) -> usize { 0 } }
        \\impl Go for Held { fn go(&self) {} }
        \\impl<const N: usize> Go for [Held; N] {
        \\    fn go(&self) { self[..].go() }
        \\    fn cut(&self) -> usize { if N > 3 { self[1..=2].cut() } else { 0 } }
        \\}
        \\impl Go for [Held] {
        \\    fn go(&self) { if self.len() > 1 { self[1..].go(); self[0].go(); } }
        \\    fn cut(&self) -> usize { if self.len() > 2 { self[..=1].cut() } else { 0 } }
        \\}
        \\impl Go for Vec<Held> { fn go(&self) { if self.len() > 1 { self[..].go() } } }
        \\impl Go for str { fn go(&self) { if self.len() > 1 { self[1..].go() } } }
        \\impl Go for String { fn go(&self) { if self.len() > 1 { self[1..].go() } } }
        \\impl Go for Box<[Held]> { fn go(&self) { if self.len() > 1 { self[1..].go() } } }
        \\impl Index<RangeFull> for Text {
        \\    type Output = str;
        \\    fn index(&self, _: RangeFull) -> &str { "" }
        \\}
        \\impl Text { fn cut(&self) { if self.held.len() > 1 { self[..].cut(); } } }
        \\impl Text { fn go(&self) { if self.held.len() > 1 { (&self[..]).go() } } }
        \\pub fn each(held: &[Held], list: Vec<Held>) {
        \\    for one in &held[1..] { one.go() }
        \\    for one in &list[..=3] { one.go() }
        \\}
        \\pub fn part(held: &[Held], list: Vec<Held>) {
        \\    let part = &list[2..];
        \\    part.go();
        \\    let piece = &held[..];
        \\    piece.go();
        \\    held[1..3].go();
        \\    held[1..][0].go();
        \\    list[1..=3][0].go();
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{5},
        &.{6},
        &.{ 5, 2 },
        &.{6},
        &.{5},
        &.{8},
        &.{8},
        &.{5},
        &.{},
        &.{1},
        &.{8},
        &.{ 2, 2 },
        &.{ 5, 5, 5, 2, 2 },
    });
}

test "a rust name from a glob of a sibling module calls the item it names" {
    const source =
        \\pub struct Lock;
        \\impl Lock { pub fn go(&self) {} }
        \\pub fn free() {}
        \\pub mod system {
        \\    pub struct Lock;
        \\    impl Lock { pub fn new() -> Self { Lock } }
        \\    impl Lock { pub fn go(&self) {} }
        \\    pub struct Only;
        \\    impl Only { pub fn go(&self) {} }
        \\    pub fn free() {}
        \\    pub fn made() -> Lock { Lock }
        \\    pub enum Kind { Free }
        \\    impl Kind { pub fn go(&self) {} }
        \\}
        \\pub mod other {
        \\    use super::system::*;
        \\    pub fn typed(lock: &Lock, only: Only) { lock.go(); only.go(); free(); }
        \\    pub fn built() { Lock::new().go(); made().go(); let held = made(); held.go(); }
        \\    pub fn kind(kind: Kind) { kind.go(); }
        \\}
        \\pub fn shadowed(own: Lock) {
        \\    own.go();
        \\    free();
        \\    {
        \\        use system::*;
        \\        free();
        \\        let lock: Lock = Lock::new();
        \\        lock.go();
        \\        made().go();
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 3, 4, 5 },
        &.{ 2, 3, 3, 6, 6, 3 },
        &.{7},
        &.{ 0, 1, 5, 2, 3, 3, 6 },
    });
}

const ChainProgram = struct {
    bases: []const []const u8,
    foot: []const u8,
    head: []const u8,
    language: Language,
    statement: [3][]const u8,
    wraps: []const [2][]const u8,

    fn write(program: *const ChainProgram, random: std.Random, out: *std.Io.Writer) !void {
        assert(out.end == 0);
        comptime assert(statement_count > 0);

        try out.writeAll(program.head);

        for (0..statement_count) |index| {
            var buffers: [2][expression_bytes_max]u8 = undefined;

            try out.print("{s}{d}{s}{s}{s}", .{
                program.statement[0],
                index % variable_count,
                program.statement[1],
                try program.expression(random, &buffers),
                program.statement[2],
            });
        }

        try out.writeAll(program.foot);
    }

    fn expression(
        program: *const ChainProgram,
        random: std.Random,
        buffers: *[2][expression_bytes_max]u8,
    ) ![]const u8 {
        const base_count: u32 = @intCast(program.bases.len);
        const wrap_count: u32 = @intCast(program.wraps.len);
        var held: []const u8 = program.bases[random.uintLessThan(u32, base_count)];

        assert(held.len < expression_bytes_max);

        for (0..random.uintLessThan(u32, wrap_count_max)) |step| {
            const wrap = program.wraps[random.uintLessThan(u32, wrap_count)];

            held = try std.mem.print(&buffers[step % buffers.len], "{s}{s}{s}", .{
                wrap[0],
                held,
                wrap[1],
            });
        }

        assert(held.len > 0);

        return held;
    }
};

const chain_programs = [_]ChainProgram{
    .{
        .bases = &.{ "A()", "B()", "made()", "self", "self.e", "self.n[0]", "v0", "v1" },
        .foot = "        return None\n",
        .head = python_types_test ++ "class C(A):\n    async def run(self) -> None:\n",
        .language = .python,
        .statement = .{ "        v", " = ", "\n" },
        .wraps = &.{
            .{ "", ".a()" },
            .{ "", ".b()" },
            .{ "", ".c(1)" },
            .{ "", ".c(v0.a().a())" },
            .{ "", ".e" },
            .{ "", ".n" },
            .{ "", ".n[0]" },
            .{ "", ".n[0].a()" },
            .{ "", ".unknown()" },
            .{ "", "[0]" },
            .{ "(", ")" },
            .{ "(await ", ")" },
            .{ "(await ", ".w())" },
        },
    },
    .{
        .bases = &.{
            "A::new()",
            "B::of(1)",
            "crate::m::made()",
            "m::made()",
            "self",
            "self.e",
            "v0",
            "v1",
        },
        .foot = "        None\n    }\n}\n",
        .head = rust_types_test ++ "impl A {\n    pub fn run(&self) -> Option<()> {\n",
        .language = .rust,
        .statement = .{ "        let v", " = ", ";\n" },
        .wraps = &.{
            .{ "", "?" },
            .{ "", "[0]" },
            .{ "", ".a()" },
            .{ "", ".b()" },
            .{ "", ".b()?" },
            .{ "", ".c(1)" },
            .{ "", ".c(v0.a().a())" },
            .{ "", ".c::<u8>(1)" },
            .{ "", ".clone()" },
            .{ "", ".d()" },
            .{ "", ".d().unwrap()" },
            .{ "", ".e" },
            .{ "", ".e()" },
            .{ "", ".n" },
            .{ "", ".n.unwrap()" },
            .{ "", ".unwrap()" },
            .{ "(", ")" },
            .{ "(&", ")" },
            .{ "(*", ")" },
            .{ "Some(", ")" },
            .{ "m::kept(", ")" },
        },
    },
};

const expression_bytes_max: u32 = 1 << 9;
const program_bytes_max: u32 = 1 << 14;
const program_count: u32 = 48;
const questions_max: u32 = 1 << 11;
const statement_count: u32 = 12;
const variable_count: u32 = 3;
const wrap_count_max: u32 = 14;

const python_types_test =
    \\class A:
    \\    b: "B"
    \\    e: "B"
    \\    n: list["B"]
    \\    def a(self) -> "A": return self
    \\    def b(self) -> "B": return B()
    \\    async def w(self) -> "B": return B()
    \\class B(A):
    \\    def a(self) -> A: return A()
    \\    def c(self, x: int) -> A: return A()
    \\    async def w(self) -> A: return A()
    \\def made() -> A: return A()
    \\
;

const rust_types_test =
    \\pub struct A { e: B, n: Option<B> }
    \\pub struct B { a: A }
    \\impl A {
    \\    pub fn new() -> Self { A::new() }
    \\    pub fn a(&self) -> &Self { self }
    \\    pub fn b(&self) -> Result<B, u8> { Err(0) }
    \\    pub fn c<T>(&self, x: T) -> B { B::of(x) }
    \\    pub fn d(&self) -> Option<&A> { None }
    \\}
    \\impl B {
    \\    pub fn of<T>(x: T) -> B { B::of(x) }
    \\    pub fn a(&self) -> &A { &self.a }
    \\    pub fn b(&self) -> Vec<A> { Vec::new() }
    \\    pub fn e(self) -> std::rc::Rc<A> { self.into() }
    \\}
    \\pub mod m {
    \\    pub fn kept<T>(x: T) -> super::B { super::B::of(x) }
    \\    pub fn made() -> super::A { super::A::new() }
    \\}
    \\
;

fn receiver_type_at(built: *const Built, question: u32) ?[]const u8 {
    const positions = built.front.nodes_of(.call);

    assert(question < positions.len * 2);

    const node = built.front.view(positions[@divFloor(question, 2)]).?;

    assert(node.category() == .call);

    const call = node.as_call().?;
    const asks_callee = question % 2 == 1;
    const receiver = (if (asks_callee) call.callee() else call.receiver()) orelse return null;
    return built.tables.receiver_type_of(&.{ .node = node, .receiver = receiver });
}

fn receivers_agree(built: *Built, random: std.Random) !u32 {
    const question_count = built.front.nodes_of(.call).len * 2;
    var order_buffer: [questions_max]u32 = undefined;
    var remembered: [questions_max]?[]const u8 = undefined;

    assert(question_count > 0);
    assert(question_count <= questions_max);

    const order = order_buffer[0..question_count];

    for (order, 0..) |*slot, index| slot.* = @intCast(index);

    switch (random.uintLessThan(u32, 3)) {
        0 => {},
        1 => std.mem.reverse(u32, order),
        else => random.shuffle(u32, order),
    }

    for (order) |question| remembered[question] = receiver_type_at(built, question);

    var typed: u32 = 0;

    for (order) |question| {
        built.tables.trail.clear();

        const walked = receiver_type_at(built, question);

        try std.testing.expectEqual(walked, remembered[question]);

        if (walked != null) typed += 1;
    }

    assert(typed <= order.len);

    return typed;
}

test "a receiver keeps its type whatever was asked before it" {
    var source: std.Random.DefaultPrng = .init(std.testing.random_seed);
    const random = source.random();
    var text: [program_bytes_max]u8 = undefined;

    for (chain_programs) |program| {
        var typed: u32 = 0;

        for (0..program_count) |_| {
            var out: std.Io.Writer = .fixed(&text);

            try program.write(random, &out);

            var built: Built = undefined;
            try built.init(program.language, out.buffered(), &returns_test);
            defer built.deinit();

            typed += receivers_agree(&built, random) catch |err| {
                std.debug.print("{s}\n", .{out.buffered()});

                return err;
            };
        }

        try std.testing.expect(typed > program_count);
    }
}

test "a rust impl on a path to a type belongs to the type at its end" {
    const source =
        \\pub mod a { pub mod b { pub struct Deep; } pub struct Near; }
        \\impl a::b::Deep { pub fn far(&self) {} pub fn build() -> Self { a::b::Deep } }
        \\impl a::Near { pub fn far(&self) {} }
        \\pub fn reach(one: &a::b::Deep) { one.far(); }
        \\pub fn reached(one: &a::Near) { one.far(); }
        \\pub fn held(one: a::Near) { one.far(); }
        \\pub fn made() { let one = a::b::Deep::build(); one.far(); }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{0},
        &.{2},
        &.{2},
        &.{ 1, 0 },
    });
}

test "a rust method of an impl on a path to its type calls itself" {
    const source =
        \\pub struct Held;
        \\pub mod near {
        \\    impl super::Held {
        \\        pub fn clear(&self) { self.clear() }
        \\        pub fn reset(&self) { self.write() }
        \\        pub fn write(&self) {}
        \\    }
        \\}
        \\pub mod far {
        \\    pub struct Held;
        \\    impl crate::Held { pub fn close(&self) { crate::Held::close(self) } }
        \\    impl Held { pub fn close(&self) {} pub fn write(&self) { self.close(); } }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{0},
        &.{2},
        &.{},
        &.{3},
        &.{},
        &.{4},
    });
}

test "a rust type inside a function is no type of its module" {
    const source =
        \\pub mod m {
        \\    pub struct Held;
        \\    impl Held { pub fn go(&self) {} }
        \\    pub fn local() {
        \\        struct Held;
        \\        impl Held { fn go(&self) {} }
        \\        Held.go();
        \\    }
        \\}
        \\pub fn outer(held: &m::Held) { held.go(); }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{2},
        &.{},
        &.{0},
    });
}

test "a rust qualified path calls the method of the type it names" {
    const source =
        \\pub mod m1 { pub struct H; impl H { pub fn go(&self) {} } }
        \\pub mod m2 { pub struct H; impl H { pub fn go(&self) {} } }
        \\pub trait Go {
        \\    fn go(&self);
        \\    fn own(&self) { <Self as Go>::own(self); <Self as Go>::go(self); }
        \\}
        \\impl Go for m1::H { fn go(&self) {} }
        \\impl Go for m2::H { fn go(&self) { <Self as Go>::go(self); <Self>::go(self); } }
        \\pub struct H;
        \\impl H { pub fn go(&self) { <Self>::go(self); <H>::go(self); } }
        \\pub fn f1(h: &m1::H) { <m1::H>::go(h); <m1::H as Go>::go(h); }
        \\pub fn f2(h: &m2::H) { <m2::H>::go(h); <self::m2::H as Go>::go(h); }
        \\pub fn f3(h: &H) { <H>::go(h); <self::H>::go(h); <crate::H>::go(h); }
        \\pub mod other {
        \\    pub struct H;
        \\    impl H {
        \\        pub fn go(&self) { <super::H>::go(&super::H); <crate::m2::H>::go(&crate::m2::H); }
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{ 3, 2 },
        &.{},
        &.{ 5, 1 },
        &.{ 6, 6 },
        &.{ 0, 4 },
        &.{ 1, 5 },
        &.{ 6, 6, 6 },
        &.{ 6, 1 },
    });
}

test "a rust type parameter is no type that shares its name" {
    const source =
        \\pub trait Go { fn go(&self) {} fn new() -> u8; }
        \\pub struct T;
        \\impl T { pub fn go(&self) {} pub fn new() -> u8 { 0 } }
        \\impl<U: Go> Go for &U { fn new() -> u8 { U::new() } }
        \\impl<T: Go> Go for Vec<T> { fn go(&self) { self[0].go() } fn new() -> u8 { T::new() } }
        \\pub fn a<U: Go>(x: &U) { <U as Go>::go(x); U::go(x); U::new(); <U>::new(); }
        \\pub fn b<T: Go>(x: T, y: Vec<T>) {
        \\    T::go(&x);
        \\    T::new();
        \\    x.go();
        \\    y[0].go();
        \\    for z in y { z.go(); }
        \\}
        \\pub fn c(x: T) { T::go(&x); T::new(); x.go(); <T>::go(&x); }
        \\pub trait All { fn all(&self, x: u8); }
        \\impl<V: Go> All for V {
        \\    fn all(&self, x: u8) { if x > 0 { <V as All>::all(self, x - 1); V::all(self, 0); } }
        \\}
        \\pub fn d<V: Go>(x: V) { <V as All>::all(&x, 1); }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{1},
        &.{0},
        &.{1},
        &.{ 0, 0, 1, 1 },
        &.{ 0, 1, 0, 0, 0 },
        &.{ 2, 3, 2, 2 },
        &.{},
        &.{ 11, 11 },
        &.{11},
    });
}

test "a rust Self path reaches the impls on the type it stands for" {
    const source =
        \\pub trait One { fn one() -> u8; }
        \\pub trait Two { fn two() -> u8; }
        \\pub struct Own;
        \\impl One for Own { fn one() -> u8 { <Self as Two>::two() } }
        \\impl Two for Own { fn two() -> u8 { 1 } }
        \\impl One for [Own; 4] { fn one() -> u8 { <Self as Two>::two() } }
        \\impl Two for [Own; 4] { fn two() -> u8 { Own::two() } }
        \\impl One for (Own, u8) { fn one() -> u8 { Self::two() } }
        \\impl Two for (Own, u8) { fn two() -> u8 { <Own as Two>::two() } }
        \\impl One for &Own { fn one() -> u8 { <Self>::two() } }
        \\impl Two for &Own { fn two() -> u8 { <Own>::two() } }
        \\impl<T: Two> One for *const T { fn one() -> u8 { <Self as Two>::two() } }
        \\impl<T: Two> Two for *const T { fn two() -> u8 { T::two() + <T as Two>::two() } }
        \\impl One for u8 { fn one() -> u8 { <Self as Two>::two() } }
        \\impl Two for u8 { fn two() -> u8 { 2 } }
        \\impl One for [u8; 2] { fn one() -> u8 { Self::two() } }
        \\impl Two for [u8; 2] { fn two() -> u8 { <u8 as Two>::two() } }
        \\pub trait Three { fn three() -> u8; }
        \\impl<T: Two> Three for T { fn three() -> u8 { <T as Two>::two() + <Self as Two>::two() } }
        \\pub fn all() -> u8 { Own::one() + Own::two() + <Own>::one() + <Own as Two>::two() }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{3},
        &.{},
        &.{5},
        &.{3},
        &.{7},
        &.{3},
        &.{9},
        &.{3},
        &.{11},
        &.{ 1, 1 },
        &.{13},
        &.{},
        &.{15},
        &.{13},
        &.{},
        &.{ 1, 1 },
        &.{ 2, 3, 2, 3 },
    });
}

test "a rust path on a type parameter calls the method of its bound" {
    const source =
        \\pub trait Typed { fn info() -> u8; }
        \\pub trait Named { fn info() -> u8; }
        \\impl<T: Typed, const N: usize> Typed for [T; N] { fn info() -> u8 { T::info() } }
        \\impl<T: Typed> Named for T {
        \\    fn info() -> u8 { <T as Typed>::info() + <Self as Typed>::info() }
        \\}
        \\pub fn all<T: Typed>() -> u8 {
        \\    T::info() + <T as Named>::info() + <[T; 2] as Named>::info()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{0},
        &.{ 0, 0 },
        &.{ 0, 3, 3 },
    });
}

test "a rust path with a trait calls the impl its arguments name" {
    const source =
        \\#[derive(Clone, Copy, PartialEq)]
        \\pub enum Seen { Yes, No }
        \\impl PartialEq<Seen> for &Seen {
        \\    fn eq(&self, other: &Seen) -> bool { <Seen as PartialEq<Seen>>::eq(*self, other) }
        \\}
        \\impl PartialEq<&Seen> for Seen {
        \\    fn eq(&self, other: &&Seen) -> bool { <Self as PartialEq<Self>>::eq(self, *other) }
        \\}
        \\pub fn mixed(one: Seen, two: &Seen) -> bool { <Seen as PartialEq<&Seen>>::eq(&one, &two) }
        \\pub fn omitted(one: Seen, two: Seen) -> bool { <Seen as PartialEq>::eq(&one, &two) }
        \\pub struct Held(u8);
        \\impl PartialEq<u8> for Held { fn eq(&self, other: &u8) -> bool { self.0 == *other } }
        \\impl PartialEq for Held {
        \\    fn eq(&self, other: &Held) -> bool { <Self as PartialEq<u8>>::eq(self, &other.0) }
        \\}
        \\pub fn both(one: Held, two: Held) -> bool { <Held as PartialEq>::eq(&one, &two) }
        \\pub fn byte(one: Held) -> bool { <Held as PartialEq<u8>>::eq(&one, &1) }
        \\impl From<u8> for Held { fn from(held: u8) -> Self { Held(held) } }
        \\impl<'a> From<&'a u8> for Held {
        \\    fn from(held: &u8) -> Self { <Held as From<u8>>::from(*held) }
        \\}
        \\impl From<std::string::String> for Held { fn from(_: String) -> Self { Held(0) } }
        \\impl<T> From<Vec<T>> for Held { fn from(_: Vec<T>) -> Self { Held(1) } }
        \\pub fn made() -> Held { <Held as From<&u8>>::from(&1) }
        \\pub fn spelled(text: String) -> Held { <Held as From<String>>::from(text) }
        \\pub fn listed(list: Vec<u8>) -> Held { <Held as From<Vec<u8>>>::from(list) }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{1},
        &.{},
        &.{},
        &.{4},
        &.{5},
        &.{4},
        &.{},
        &.{8},
        &.{},
        &.{},
        &.{9},
        &.{10},
        &.{11},
    });
}

test "a rust impl with a higher ranked bound belongs to its own type" {
    const source =
        \\use std::fmt;
        \\pub trait Tag<'a, S>: Sized { fn tag(r: &'a S) -> Self; }
        \\pub struct Held<T>(T);
        \\impl<'a, S, T: for<'s> Tag<'s, S>> Tag<'a, S> for Held<T> {
        \\    fn tag(r: &'a S) -> Self { Held(T::tag(r)) }
        \\}
        \\impl<'a, S, A: for<'s> Tag<'s, S>> Tag<'a, S> for (A,) {
        \\    fn tag(r: &'a S) -> Self { (Tag::tag(r),) }
        \\}
        \\impl<F> Held<F> where F: for<'a> Fn(&'a str) -> bool {
        \\    pub fn run(&self) -> bool { self.once() }
        \\    pub fn once(&self) -> bool { (self.0)("x") }
        \\}
        \\impl<T> fmt::Display for Held<T> where T: for<'a> PartialEq<&'a u8> {
        \\    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result { self.shown(f) }
        \\}
        \\impl<T> Held<T> where for<'a> T: PartialEq<&'a u8> {
        \\    fn shown(&self, _: &mut fmt::Formatter) -> fmt::Result { Ok(()) }
        \\}
        \\pub fn all(one: Held<fn(&str) -> bool>) -> bool { one.run() && one.once() }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{0},
        &.{0},
        &.{4},
        &.{},
        &.{6},
        &.{},
        &.{ 3, 4 },
    });
}

test "a rust call that a derived impl can answer needs an argument of the type" {
    const source =
        \\use std::cmp::Ordering;
        \\#[derive(Clone, Copy, PartialEq, PartialOrd)]
        \\pub struct Held(u8);
        \\impl PartialEq<u8> for Held {
        \\    fn eq(&self, other: &u8) -> bool { self.eq(&Held(*other)) }
        \\}
        \\impl PartialOrd<u8> for Held {
        \\    fn partial_cmp(&self, other: &u8) -> Option<Ordering> {
        \\        Held::partial_cmp(self, &Held(*other))
        \\    }
        \\}
        \\pub fn same(one: Held) -> bool { one.eq(&one) && PartialEq::eq(&one, &one) }
        \\pub struct Other(u8);
        \\#[derive(PartialEq)]
        \\pub struct Mixed(u8);
        \\impl PartialEq<Other> for Mixed {
        \\    fn eq(&self, other: &Other) -> bool { self.0 == other.0 }
        \\}
        \\pub fn known(one: &Mixed, other: &Other) -> bool { one.eq(other) }
        \\pub fn owned(one: Mixed, other: Other) -> bool { one.eq(&other) }
        \\pub fn path(one: Mixed, other: Other) -> bool { Mixed::eq(&one, &other) }
        \\pub fn derived(one: &Mixed, two: &Mixed) -> bool { one.eq(two) }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{3},
        &.{3},
        &.{3},
        &.{},
    });
}

test "a rust closure or nested function is no method of the type around it" {
    const source =
        \\#[derive(Clone)]
        \\struct Pair {
        \\    left: u8,
        \\}
        \\
        \\impl Pair {
        \\    fn grow(&mut self) {
        \\        let push = |held: &mut Self, name: u8| {
        \\            held.push(name, 1);
        \\        };
        \\
        \\        push(self, 1);
        \\        self.push(1, 2);
        \\    }
        \\
        \\    fn push(&mut self, name: u8, more: u8) {
        \\        self.left += name + more;
        \\    }
        \\
        \\    fn nested(&mut self) {
        \\        fn inner(held: &mut Pair) {
        \\            held.inner();
        \\        }
        \\
        \\        inner(self);
        \\        self.inner();
        \\    }
        \\
        \\    fn inner(&mut self) {
        \\        self.left += 2;
        \\    }
        \\}
        \\
        \\impl From<u8> for Pair {
        \\    fn from(left: u8) -> Self {
        \\        let clone = |held: &Self| held.clone();
        \\        let from = |held: u8| Pair { left: held };
        \\        clone(&from(left))
        \\    }
        \\}
        \\
        \\pub fn run(held: &mut Pair) -> Pair {
        \\    held.push(1, 2);
        \\    held.inner();
        \\    held.grow();
        \\    held.nested();
        \\    Pair::from(3)
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{ 1, 2 },
        &.{2},
        &.{},
        &.{ 4, 5 },
        &.{5},
        &.{},
        &.{ 7, 8 },
        &.{},
        &.{},
        &.{ 2, 5, 0, 3, 6 },
    });
}

test "a rust method after a syntax error keeps its type" {
    const source =
        \\struct Probe(u8);
        \\
        \\impl Probe {
        \\    fn broken(&self) {
        \\        let = ;
        \\        if {
        \\    }
        \\
        \\    fn probe(&self) -> u8 {
        \\        self.0
        \\    }
        \\
        \\    pub fn emit(&self) -> u8 {
        \\        let probe = |held: &Self| held.probe();
        \\        probe(self) + self.probe()
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{ 3, 1 },
        &.{1},
    });
}

test "a rust let else binds the value inside the pattern" {
    const source =
        \\use std::rc::Rc;
        \\struct Plain { boxed: Option<Box<Plain>>, option: Option<Rc<Plain>> }
        \\enum Shape { Round(Plain) }
        \\impl Plain {
        \\    fn boxed(&self) { let Some(held) = &self.boxed else { return; }; held.boxed(); }
        \\    fn clone(&self) -> u32 { 1 }
        \\    fn cloned(&self) { let Some(held) = &self.option else { return; }; held.clone(); }
        \\    fn shared(&self) { let Some(held) = &self.option else { return; }; held.shared(); }
        \\    fn typed(&self) {
        \\        let Some(held): &Option<Rc<Plain>> = &self.option else { return; };
        \\        held.typed();
        \\    }
        \\}
        \\impl Shape {
        \\    fn round(&self) { let Shape::Round(held) = self else { return; }; held.round(); }
        \\    fn whole(&self) {
        \\        let whole @ Shape::Round(_) = self else { return; };
        \\        whole.whole();
        \\    }
        \\}
        \\
    ;

    try rust_targets_expect(source, &.{
        .{ .held = "Plain", .name = "boxed", .targets = &.{"boxed"} },
        .{ .held = "Plain", .name = "cloned", .targets = &.{} },
        .{ .held = "Plain", .name = "shared", .targets = &.{"shared"} },
        .{ .held = "Plain", .name = "typed", .targets = &.{"typed"} },
        .{ .held = "Shape", .name = "round", .targets = &.{} },
        .{ .held = "Shape", .name = "whole", .targets = &.{"whole"} },
    });
}

test "a rust raw pointer holds only the methods of its impls" {
    const source =
        \\trait Raw { fn is_nil(self) -> bool; fn first(self) -> bool; }
        \\impl<T: ?Sized> *const T {
        \\    fn is_nil(self) -> bool { self.cast() }
        \\    fn cast(self) -> bool { true }
        \\}
        \\impl<T> *const [T] { fn head(self) -> bool { self.is_nil() } }
        \\impl<T> Shared for *const T { fn one(&self) { self.two() } fn two(&self) {} }
        \\impl<T> Split for [T] {
        \\    fn off<'a>(self: &mut &'a Self) -> usize { self.size() }
        \\    fn size(&self) -> usize { 1 }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{3},
        &.{},
        &.{2},
        &.{6},
        &.{},
        &.{8},
        &.{},
    });
}

test "a rust impl of a std trait for one operand leaves the type's own impl" {
    const source =
        \\use std::cmp::Ordering;
        \\struct Bytes { held: Vec<u8> }
        \\impl Bytes { fn as_slice(&self) -> &[u8] { &self.held } }
        \\impl PartialOrd<Bytes> for [u8] {
        \\    fn partial_cmp(&self, other: &Bytes) -> Option<Ordering> { None }
        \\}
        \\impl PartialOrd<[u8]> for Bytes {
        \\    fn partial_cmp(&self, other: &[u8]) -> Option<Ordering> {
        \\        self.as_slice().partial_cmp(other)
        \\    }
        \\}
        \\
    ;

    try rust_targets_expect(source, &.{
        .{ .held = "Bytes", .name = "partial_cmp", .targets = &.{"as_slice"} },
    });
}

test "a rust call through a dereference leaves the impl that wraps it" {
    const source =
        \\use std::rc::Rc;
        \\trait Walk { fn walk(&self) -> u32; }
        \\struct Plain { rc: Rc<Plain>, own: Ref<Plain> }
        \\struct Ref<T> { held: T }
        \\impl<T: Walk> Walk for Box<T> { fn walk(&self) -> u32 { (**self).walk() } }
        \\impl<T: Walk> Walk for &T { fn walk(&self) -> u32 { (**self).walk() } }
        \\impl<T: Walk> Walk for [T] { fn walk(&self) -> u32 { for x in self { x.walk(); } 0 } }
        \\impl<T: Walk> Walk for Ref<T> { fn walk(&self) -> u32 { self.held.walk() } }
        \\impl Walk for Rc<Plain> { fn walk(&self) -> u32 { (**self).walk() } }
        \\impl Walk for Plain { fn walk(&self) -> u32 { self.rc.walk() + self.own.walk() } }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{0},
        &.{0},
        &.{0},
        &.{0},
        &.{6},
        &.{ 5, 4 },
    });
}

test "javascript member chain and applied this resolution work without recursion" {
    const source =
        \\const root = { sub: {} };
        \\root.sub.step = function () {
        \\    return this.step();
        \\};
        \\function run() {
        \\    return (function invoke() {
        \\        return this.step();
        \\    }).call(root.sub);
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.javascript, source, &returns_js_test);
    defer built.deinit();

    const step = built.tables.function_of("step").?;
    const invoke = built.tables.function_of("invoke").?;

    try std.testing.expect(step.recursive);
    try std.testing.expect(!invoke.recursive);
    try std.testing.expectEqual(1, built.tables.edges_of(invoke).len);
    try std.testing.expectEqual(
        step,
        &built.tables.functions()[built.tables.edges_of(invoke)[0].target],
    );
}

test "zig enum tags take the enum type and tagged union bare fields do not" {
    const source =
        \\const E = enum {
        \\    a,
        \\    b,
        \\
        \\    fn f1(self: E) E {
        \\        return switch (self) {
        \\            .a => E.b.f1(),
        \\            .b => .a,
        \\        };
        \\    }
        \\};
        \\
        \\const Code = enum(u8) {
        \\    ok = 0,
        \\    err = 1,
        \\
        \\    fn retry(self: Code) Code {
        \\        return switch (self) {
        \\            .ok => Code.err.retry(),
        \\            .err => .ok,
        \\        };
        \\    }
        \\};
        \\
        \\const U = union(enum) {
        \\    a: u32,
        \\    b,
        \\
        \\    fn run(self: U) void {
        \\        switch (self) {
        \\            .a => {},
        \\            .b => |x| _ = x,
        \\        }
        \\    }
        \\};
        \\
        \\fn use() E {
        \\    const tag = E.b;
        \\    return tag.f1();
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;

    try std.testing.expect(tables.method_of(&.{ .held = "E", .name = "f1" }).?.recursive);
    try std.testing.expect(tables.method_of(&.{ .held = "Code", .name = "retry" }).?.recursive);
    try std.testing.expect(!tables.method_of(&.{ .held = "U", .name = "run" }).?.recursive);
    try expect_edges(tables, source, tables.function_of("use").?, &.{.{ "E", "f1" }});
    try expect_receiver_types(.zig, source, &.{
        .{ "E.b", "E" },
        .{ "Code.err", "Code" },
        .{ "tag", "E" },
    });
}

test "javascript classes extending a member expression build call tables without cubic blowup" {
    const gpa = std.testing.allocator;
    const class_count: u32 = 800;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "const ns = { Base: class { f() {} } };\n");

    for (0..class_count) |index| {
        try source.print(
            gpa,
            "class C{d} extends ns.Base {{ m{d}() {{ this.f(); }} }}\n",
            .{ index, index },
        );
    }

    const large_front: FrontCapacity = .{
        .diagnostic_count_max = 1 << 8,
        .event_count_max = 1 << 17,
        .node_count_max = 1 << 16,
        .semantic = .{
            .binding_count_max = 1 << 14,
            .fact_count_max = 1 << 12,
            .reference_count_max = 1 << 14,
            .scope_count_max = 1 << 14,
        },
        .tag_count_max = 1 << 8,
        .token_count_max = 1 << 16,
    };
    const large_tables: Calls.Capacity = .{
        .edge_count_max = 1 << 12,
        .function_count_max = 1 << 12,
        .node_count_max = large_front.node_count_max,
    };

    for ([_]Language{ .javascript, .typescript }) |language| {
        var scratch: Scratch = undefined;
        try scratch.init(gpa, &large_front, .initOne(language));
        defer scratch.deinit(gpa);

        var front: Front = undefined;
        try front.init(gpa, &large_front, language);
        defer front.deinit(gpa);

        try front.parse(&scratch, .of(language), source.items, &options_test);
        try std.testing.expectEqual(.complete, front.outcome.?);

        var tables: Calls = undefined;
        try tables.init(gpa, large_tables);
        defer tables.deinit(gpa);

        tables.build(&front, &returns_js_test);

        try std.testing.expect(!tables.truncated.any());
        try std.testing.expectEqual(class_count + 1, tables.functions().len);
    }
}

test "typescript namespace base class dispatches to subclass overrides" {
    const source =
        \\namespace ns {
        \\    export class Base {
        \\        f() {
        \\            return 1;
        \\        }
        \\        run() {
        \\            return this.f();
        \\        }
        \\    }
        \\}
        \\class Sub extends ns.Base {
        \\    f() {
        \\        return 2;
        \\    }
        \\}
        \\class Leaf extends Sub {
        \\    g() {
        \\        return this.f();
        \\    }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.typescript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;
    const run = tables.method_of(&.{ .held = "Base", .name = "run" }).?;
    const g = tables.method_of(&.{ .held = "Leaf", .name = "g" }).?;

    try expect_edges(tables, source, run, &.{
        .{ "Base", "f" },
        .{ "Sub", "f" },
    });
    try expect_edges(tables, source, g, &.{.{ "Sub", "f" }});
}

fn expect_script_targets(
    language: Language,
    source: []const u8,
    expected: []const [2]u32,
) !void {
    assert(source.len > 0);
    assert(expected.len > 0);

    var built: Built = undefined;

    try built.init(language, source, &returns_js_test);
    defer built.deinit();

    const front = &built.front;
    const tables = &built.tables;
    var count: u32 = 0;

    for (front.nodes_of(.call)) |position| {
        const node = front.view(position) orelse continue;
        var held: [Calls.method_targets_max]*const Calls.Function = undefined;

        for (tables.method_targets_of(node, &held)) |method| {
            const found = [2]u32{
                line_of(source, node.span().offset),
                line_of(source, method.name.offset),
            };

            errdefer std.debug.print("call {d} of line {d}\n", .{ count, found[0] });

            try std.testing.expect(count < expected.len);
            try std.testing.expectEqual(expected[count], found);

            if (node.enclosing_function() != null) {
                try std.testing.expect(has_edge(tables, node.span().offset, method));
            }

            count += 1;
        }
    }

    try std.testing.expectEqual(expected.len, count);
}

fn has_edge(tables: *const Calls, call_offset: u32, target: *const Calls.Function) bool {
    assert(tables.functions().len > 0);
    assert(target.name.length > 0);

    for (tables.functions()) |*caller| {
        for (tables.edges_of(caller)) |edge| {
            if (edge.call.offset != call_offset) continue;
            if (&tables.functions()[edge.target] == target) return true;
        }
    }

    return false;
}

fn expect_edge_lines(source: [:0]const u8, expected: []const [2]u32) !void {
    assert(source.len > 0);
    assert(expected.len > 0);

    var built: Built = undefined;

    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    const tables = &built.tables;
    var count: u32 = 0;

    for (tables.functions()) |*caller| {
        for (tables.edges_of(caller)) |edge| {
            const target = tables.functions()[edge.target].name.offset;

            const found = [2]u32{
                line_of(source, edge.call.offset),
                line_of(source, target),
            };

            try std.testing.expect(count < expected.len);
            try std.testing.expectEqual(expected[count], found);

            count += 1;
        }
    }

    try std.testing.expectEqual(expected.len, count);
}

fn expect_method_lines(source: [:0]const u8, expected: []const [2]u32) !void {
    assert(source.len > 0);
    assert(expected.len > 0);

    var built: Built = undefined;

    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    const front = &built.front;
    const tables = &built.tables;
    var count: u32 = 0;

    for (front.nodes_of(.call)) |position| {
        const node = front.view(position) orelse continue;
        const call = node.as_call() orelse continue;
        const receiver = call.receiver() orelse continue;
        const name = call.name_span(source) orelse continue;
        const held = tables.receiver_type_of(&.{ .node = node, .receiver = receiver }).?;
        const method = tables.method_of(&.{ .held = held, .name = name.text(source) }).?;

        const found = [2]u32{
            line_of(source, node.span().offset),
            line_of(source, method.name.offset),
        };

        try std.testing.expect(count < expected.len);
        try std.testing.expectEqual(expected[count], found);

        count += 1;
    }

    try std.testing.expectEqual(expected.len, count);
}

fn line_of(source: []const u8, offset: u32) u32 {
    assert(source.len > 0);
    assert(offset < source.len);

    return @intCast(1 + std.mem.countScalar(u8, source[0..offset], '\n'));
}

const source_edges_path_test =
    \\const First = struct {
    \\    pub const Outer = struct {
    \\        pub const Inner = struct {
    \\            pub fn count(n: u32) u32 {
    \\                return n;
    \\            }
    \\        };
    \\    };
    \\};
    \\const Outer = struct {
    \\    pub const Inner = struct {
    \\        pub fn count(n: u32) u32 {
    \\            if (n == 0) return 0;
    \\            return Outer.Inner.count(n - 1);
    \\        }
    \\    };
    \\};
    \\const Second = struct {
    \\    const Index = struct {
    \\        value: u32,
    \\        fn get(index: *Index) u32 {
    \\            return index.value;
    \\        }
    \\    };
    \\    index: Index,
    \\    fn read(second: *Second) u32 {
    \\        return second.index.get();
    \\    }
    \\};
    \\const Third = struct {
    \\    const Index = struct {
    \\        value: u32,
    \\        fn get(index: *Index) u32 {
    \\            index.value += 1;
    \\            return index.value;
    \\        }
    \\    };
    \\    index: Index,
    \\    fn read(third: *Third) u32 {
    \\        return third.index.get();
    \\    }
    \\};
    \\fn all(second: *Second, third: *Third) u32 {
    \\    const held = second.index.get() + third.index.get();
    \\    return First.Outer.Inner.count(1) + Outer.Inner.count(1) + held;
    \\}
;

const source_edges_literal_test =
    \\const Node = struct {
    \\    value: u32,
    \\    fn make(value: u32) Node {
    \\        return .{ .value = value };
    \\    }
    \\    fn size(node: Node) u32 {
    \\        return node.value;
    \\    }
    \\};
    \\fn first() struct { node: Node } {
    \\    return .{ .node = .make(1) };
    \\}
    \\fn pair() struct { Node, u32 } {
    \\    return .{ .make(2), 3 };
    \\}
    \\fn takes(held: struct { inner: struct { node: Node } }) u32 {
    \\    return held.inner.node.size();
    \\}
    \\fn use() u32 {
    \\    const holder: struct { Node } = .{.make(4)};
    \\    var named: struct { node: Node } = .{ .node = .make(5) };
    \\    named = .{ .node = .make(6) };
    \\    const sizes = holder[0].size() + pair()[0].size() + named.node.size();
    \\    return takes(.{ .inner = .{ .node = .make(7) } }) + sizes;
    \\}
;

const source_edges_capture_test =
    \\const Kind = union(enum) {
    \\    func: Func,
    \\    list: List,
    \\    unit,
    \\    const Func = struct {
    \\        params: []const Type,
    \\        fn arity(func: Func) usize {
    \\            return func.params.len;
    \\        }
    \\    };
    \\    const List = struct {
    \\        child: Type,
    \\        fn arity(list: List) usize {
    \\            return list.child.depth();
    \\        }
    \\    };
    \\    fn arity(kind: Kind) usize {
    \\        return switch (kind) {
    \\            inline else => |payload| if (@TypeOf(payload) == void) 0 else payload.arity(),
    \\        };
    \\    }
    \\};
    \\const Type = struct {
    \\    @"next": ?*const Type,
    \\    held: Kind,
    \\    fn @"type"(held: Type) Kind {
    \\        return held.held;
    \\    }
    \\    fn depth(held: Type) usize {
    \\        switch (held.type()) {
    \\            .func => |func| {
    \\                const params = func.params;
    \\                for (params) |param| _ = param.depth();
    \\                for (func.params) |param| _ = param.@"type"();
    \\                return func.arity();
    \\            },
    \\            inline .list => |list| return list.arity(),
    \\            else => |rest| _ = rest.arity(),
    \\        }
    \\        if (held.next) |next| return next.depth();
    \\        return held.@"next".?.depth();
    \\    }
    \\};
;

const source_edges_constant_test =
    \\const E = enum {
    \\    a,
    \\    b,
    \\    const d = E.b;
    \\    const again = d;
    \\    fn f(self: E) u8 {
    \\        if (self == .a) return E.d.f();
    \\        return E.again.f();
    \\    }
    \\};
    \\const P = struct {
    \\    x: u8,
    \\    const z: P = .{ .x = 1 };
    \\    const w = P.z;
    \\    fn f(self: P) u8 {
    \\        if (self.x == 0) return P.w.f();
    \\        return w.f();
    \\    }
    \\};
;

const source_edges_generic_test =
    \\const std = @import("std");
    \\const Left = struct {
    \\    fn step(left: *Left) void {
    \\        _ = left;
    \\    }
    \\};
    \\const Right = struct {
    \\    fn step(right: *Right) void {
    \\        _ = right;
    \\    }
    \\};
    \\fn Pool(comptime Item: type) type {
    \\    return struct {
    \\        item: Item,
    \\        items: std.ArrayList(Item),
    \\        fn step(pool: *@This()) void {
    \\            pool.item.step();
    \\        }
    \\    };
    \\}
    \\fn run(lefts: *Pool(Left), rights: *Pool(Right), item: ?*Left) !void {
    \\    lefts.item.step();
    \\    rights.item.step();
    \\    lefts.items.items[0].step();
    \\    const held = item orelse return error.Missing;
    \\    held.step();
    \\    const other = item orelse unreachable;
    \\    other.step();
    \\}
;

test "a zig path starts at the container its first name is bound to" {
    try expect_edge_lines(source_edges_path_test, &.{
        .{ 14, 12 },
        .{ 27, 21 },
        .{ 40, 33 },
        .{ 44, 21 },
        .{ 44, 33 },
        .{ 45, 4 },
        .{ 45, 12 },
    });
}

test "a zig method is found in the container its receiver type names" {
    try expect_method_lines(source_edges_path_test, &.{
        .{ 14, 12 },
        .{ 27, 21 },
        .{ 40, 33 },
        .{ 44, 21 },
        .{ 44, 33 },
        .{ 45, 4 },
        .{ 45, 12 },
    });
}

test "a zig declaration literal takes the type its place in an anonymous struct gives it" {
    try expect_edge_lines(source_edges_literal_test, &.{
        .{ 11, 3 },
        .{ 14, 3 },
        .{ 17, 6 },
        .{ 20, 3 },
        .{ 21, 3 },
        .{ 22, 3 },
        .{ 23, 6 },
        .{ 23, 6 },
        .{ 23, 13 },
        .{ 23, 6 },
        .{ 24, 16 },
        .{ 24, 3 },
    });
}

test "a zig switch capture takes the payload type of a quoted method result" {
    try expect_edge_lines(source_edges_capture_test, &.{
        .{ 14, 29 },
        .{ 30, 26 },
        .{ 33, 29 },
        .{ 34, 26 },
        .{ 35, 7 },
        .{ 37, 13 },
        .{ 38, 17 },
        .{ 40, 29 },
        .{ 41, 29 },
    });
}

test "a zig constant set from a field access takes the type of that field" {
    try expect_edge_lines(source_edges_constant_test, &.{
        .{ 7, 6 },
        .{ 8, 6 },
        .{ 16, 15 },
        .{ 17, 15 },
    });
}

test "a zig generic parameter takes the argument of the call that made the type" {
    try expect_edge_lines(source_edges_generic_test, &.{
        .{ 21, 12 },
        .{ 21, 12 },
        .{ 22, 3 },
        .{ 23, 8 },
        .{ 24, 3 },
        .{ 26, 3 },
        .{ 28, 3 },
    });
}

test "javascript calls through the module exports object reach the functions it holds" {
    const source =
        \\exports.walk = function (n) { return exports.walk(n); };
        \\module.exports.step = (n) => module.exports.step(n) + exports.walk(n);
        \\module["exports"].leap = function (n) { return module.exports["step"](n); };
        \\const api = module.exports;
        \\api.run = function (n) { return api.run(n) + exports.leap(n); };
        \\exports.inner = {
        \\    deep(n) { return exports.inner.deep(n); },
        \\};
        \\exports.Tree = class {
        \\    static build(n) { return exports.Tree.build(n); }
        \\    grow() { return new exports.Tree().grow(); }
        \\};
        \\function named(n) { return exports.named(n); }
        \\exports.named = named;
        \\function local(exports) { return exports.walk(1); }
        \\
    ;

    try expect_script_targets(.javascript, source, &.{
        .{ 1, 1 },
        .{ 2, 2 },
        .{ 2, 1 },
        .{ 3, 2 },
        .{ 5, 5 },
        .{ 5, 3 },
        .{ 7, 7 },
        .{ 10, 10 },
        .{ 11, 11 },
        .{ 13, 13 },
    });
}

test "javascript methods of the object assigned to the module exports share its container" {
    const source =
        \\const api = exports = module.exports = {
        \\    run(n) { return module.exports.run(n) + exports.go(n); },
        \\    go: function (n) { return this.run(n) + api.helper(n); },
        \\    nest: {
        \\        deep(n) { return module.exports.nest.deep(n); },
        \\    },
        \\    helper,
        \\};
        \\function helper(n) { return n; }
        \\module.exports.late = function (n) { return api.late(n) + exports.run(n); };
        \\
    ;

    try expect_script_targets(.javascript, source, &.{
        .{ 2, 2 },
        .{ 2, 3 },
        .{ 3, 2 },
        .{ 3, 9 },
        .{ 5, 5 },
        .{ 10, 10 },
        .{ 10, 2 },
    });
}

test "typescript a static and an instance method of one name are two targets" {
    const source =
        \\class Factory {
        \\    static create(kind: number) { return kind; }
        \\    create(kind: number) { return kind; }
        \\}
        \\Factory.create(1);
        \\new Factory().create(1);
        \\const factory = new Factory();
        \\factory.create(2);
        \\export default {
        \\    run() { return this.open(1); },
        \\    open(kind: number) { return kind; },
        \\};
        \\
    ;

    try expect_script_targets(.typescript, source, &.{
        .{ 5, 2 },
        .{ 6, 3 },
        .{ 8, 3 },
        .{ 10, 11 },
    });
}

test "typescript overloaded static and instance methods of one name are two targets" {
    const source =
        \\class Impl {
        \\    static m(a: string, b: null): string;
        \\    static m(a: any, b: any): any { return [a, b]; }
        \\    m(a: string, b: null): string;
        \\    m(a: any, b: any): any { return [a, b]; }
        \\    run() { return this.m("a", null); }
        \\    static start() { return this.m("a", null) + Impl.m("a", null); }
        \\}
        \\class Sub extends Impl {
        \\    go() { return this.m("a", null) + Sub.m("a", null) + super.m("a", null); }
        \\}
        \\
    ;

    try expect_script_targets(.typescript, source, &.{
        .{ 6, 5 },
        .{ 7, 3 },
        .{ 7, 3 },
        .{ 10, 5 },
        .{ 10, 3 },
        .{ 10, 5 },
    });
}

test "javascript method names compare by the value of the property key" {
    const source =
        \\class Tree {
        \\    "w\u0061lk"(n) { return this.walk(n); }
        \\    0x1(n) { return this[1](n) + this["1"](n); }
        \\    1.5(n) { return this["1.5"](n); }
        \\    [`step`](n) { return this.step(n) + this["st\x65p"](n); }
        \\    "1.0"(n) { return this[1](n); }
        \\}
        \\
    ;

    try expect_script_targets(.javascript, source, &.{
        .{ 2, 2 },
        .{ 3, 3 },
        .{ 3, 3 },
        .{ 4, 4 },
        .{ 5, 5 },
        .{ 5, 5 },
        .{ 6, 3 },
    });
}

test "typescript an interface that extends a class reaches the methods of the class" {
    const source =
        \\class Base {
        \\    open(n: number): number { return n; }
        \\}
        \\interface First extends Base { extra: number }
        \\interface Other { more(): void }
        \\interface Second extends Other, First {}
        \\interface Generic<T> extends Base { value: T }
        \\interface Third extends Generic<string> {}
        \\interface Loop extends Back {}
        \\interface Back extends Loop {}
        \\function call(second: Second, third: Third, loop: Loop) {
        \\    second.open(1);
        \\    third.open(1);
        \\    (loop as any).open(1);
        \\}
        \\
    ;

    try expect_script_targets(.typescript, source, &.{
        .{ 12, 2 },
        .{ 13, 2 },
    });
}

test "typescript a name bound by a pattern takes the type of the element it binds" {
    const source =
        \\class A {
        \\    next: A | undefined;
        \\    list: A[] = [];
        \\    walk(n: number): number { return n; }
        \\}
        \\class B {
        \\    walk(n: number): number { return n; }
        \\}
        \\type Pair = [first: A, second?: B];
        \\function patterns(pairs: [string, A][], map: Map<string, B>, pair: Pair, [head]: A[]) {
        \\    head.walk(1);
        \\    for (const [, value] of pairs) value.walk(1);
        \\    for (const [, { next }] of pairs) next!.walk(1);
        \\    for (const [, value] of map) value.walk(1);
        \\    for (const entry of map) entry[1].walk(1);
        \\    pairs.forEach(([, value]) => value.walk(1));
        \\    map.forEach((value) => value.walk(1));
        \\    [...map].forEach(([, value]) => value.walk(1));
        \\    const [left, right] = pair;
        \\    left.walk(1);
        \\    right!.walk(1);
        \\    const { next: renamed, list: [first = head] } = left;
        \\    renamed!.walk(1);
        \\    first.walk(1);
        \\    const [one, two] = [new A(), new B()];
        \\    one.walk(1);
        \\    two.walk(1);
        \\}
        \\
    ;

    try expect_script_targets(.typescript, source, &.{
        .{ 11, 4 },
        .{ 12, 4 },
        .{ 13, 4 },
        .{ 14, 7 },
        .{ 15, 7 },
        .{ 16, 4 },
        .{ 17, 7 },
        .{ 18, 7 },
        .{ 20, 4 },
        .{ 21, 7 },
        .{ 23, 4 },
        .{ 24, 4 },
        .{ 26, 4 },
        .{ 27, 7 },
    });
}

test "typescript a callback parameter takes its annotation before the element it walks" {
    const source =
        \\class A {
        \\    walk(n: number): number { return n; }
        \\}
        \\class B {
        \\    walk(n: number): number { return n; }
        \\}
        \\function callbacks(unknown: any, all: A[]) {
        \\    unknown.list.some((item: B) => item.walk(1) > 0);
        \\    all.forEach((item: B) => item.walk(1));
        \\    all.forEach((item) => item.walk(1));
        \\    unknown.list.forEach((item) => item.walk(1));
        \\}
        \\
    ;

    try expect_script_targets(.typescript, source, &.{
        .{ 8, 5 },
        .{ 9, 5 },
        .{ 10, 2 },
    });
}

test "typescript a constant index takes the element of the array literal at that place" {
    const source =
        \\class A { a(n: number): number { return n; } same(): void {} }
        \\class B { b(n: number): number { return n; } same(): void {} }
        \\function g(bs: B[]) {
        \\  const holes = [, new B()] as const; holes[1].b(1);
        \\  const more = [new A(), , new B(), ] as const; more[2].same(); more[0].same();
        \\  const [, , last] = more; last.same();
        \\  const spread = [new A(), ...bs, new A()] as const; spread[0].same();
        \\  const lead = [...bs]; lead[0].same(); lead[2].b(1);
        \\  const commented = [new A(), /* , */ new B()] as const; commented[1].same();
        \\  const nested = [[new A(), new B()], [new B()]] as const;
        \\  nested[0][1].same(); nested[1][0].same();
        \\  const [x = new B(), { length }] = [new B(), "a"] as const; x.same();
        \\}
        \\
    ;

    try expect_script_targets(.typescript, source, &.{
        .{ 4, 2 },
        .{ 5, 2 },
        .{ 5, 1 },
        .{ 6, 2 },
        .{ 7, 1 },
        .{ 8, 2 },
        .{ 8, 2 },
        .{ 9, 2 },
        .{ 11, 2 },
        .{ 11, 2 },
        .{ 12, 2 },
    });
}

test "javascript string and template subscripts reach accessors" {
    const source =
        \\class Box {
        \\    get size() { return this["size"]; }
        \\    set size(n) { this[`size`] = n; }
        \\    get "wi\u0064th"() { return this.width; }
        \\    get other() { return this["size"] + this[size]; }
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.javascript, source, &returns_js_test);
    defer built.deinit();

    const functions = built.tables.functions();

    try std.testing.expectEqual(4, functions.len);
    try std.testing.expect(functions[0].recursive);
    try std.testing.expect(functions[1].recursive);
    try std.testing.expect(functions[2].recursive);
    try std.testing.expect(!functions[3].recursive);
    try std.testing.expectEqual(1, built.tables.edges_of(&functions[3]).len);
}

test "a zig struct, union, and nested field enters the field table with its type" {
    const source =
        \\const Value = union(enum) {
        \\    flt: f32,
        \\    num: u32,
        \\};
        \\const Box = struct {
        \\    rows: u32,
        \\    values: []const u32,
        \\
        \\    fn count(box: *const Box) u32 {
        \\        return box.rows;
        \\    }
        \\};
        \\
    ;

    const expected = [_]struct { container: []const u8, name: []const u8, spelled: []const u8 }{
        .{ .container = "Value", .name = "flt", .spelled = "f32" },
        .{ .container = "Value", .name = "num", .spelled = "u32" },
        .{ .container = "Box", .name = "rows", .spelled = "u32" },
        .{ .container = "Box", .name = "values", .spelled = "u32" },
    };

    var built: Built = undefined;

    try built.init(.zig, source, &returns_test);
    defer built.deinit();

    const fields = built.tables.fields.const_slice();

    try std.testing.expectEqual(expected.len, fields.len);

    for (expected, fields) |wanted, field| {
        try std.testing.expectEqualStrings(wanted.container, field.container.text(source));
        try std.testing.expectEqualStrings(wanted.name, field.name.text(source));
        try std.testing.expectEqualStrings(wanted.spelled, field.spelled.text(source));
    }
}

test "javascript instanceof narrows by the last guard or assignment before the call" {
    const source =
        \\class A { walk() {} }
        \\class B { walk() {} }
        \\function guards(v) {
        \\    if (!(v instanceof A)) return;
        \\    v.walk();
        \\    if (!(v instanceof B)) return;
        \\    v.walk();
        \\}
        \\function branch(v, other) {
        \\    if (v instanceof A) {
        \\        v.walk();
        \\        v = other;
        \\        v.walk();
        \\    }
        \\}
        \\function inline(v) {
        \\    return v instanceof B ? v.walk() : 0;
        \\}
        \\function untested(v, w) {
        \\    if (!(w instanceof A)) return;
        \\    v.walk();
        \\}
        \\function either(v, w) {
        \\    if (!(v instanceof A) || !(w instanceof B)) return;
        \\    v.walk();
        \\    w.walk();
        \\}
        \\
    ;

    try expect_script_targets(.javascript, source, &.{
        .{ 5, 1 },
        .{ 7, 2 },
        .{ 11, 1 },
        .{ 17, 2 },
        .{ 25, 1 },
        .{ 26, 2 },
    });
}

test "typescript overloads of one name in several functions keep their own implementation" {
    const source =
        \\function first() {
        \\    function run(n: number): number;
        \\    function run(n: any): any { return n ? run(0) : n; }
        \\    return run(1);
        \\}
        \\function second() {
        \\    function run(n: string): string;
        \\    function run(n: any): any { return n; }
        \\    return run("");
        \\}
        \\
    ;

    var built: Built = undefined;

    try built.init(.typescript, source, &returns_js_test);
    defer built.deinit();

    const tables = &built.tables;
    const expected = [_][2]u32{ .{ 1, 3 }, .{ 3, 3 }, .{ 6, 8 } };
    var count: u32 = 0;

    for (tables.functions()) |*caller| {
        for (tables.edges_of(caller)) |edge| {
            const found = [2]u32{
                line_of(source, caller.name.offset),
                line_of(source, tables.functions()[edge.target].name.offset),
            };

            const held = for (expected) |wanted| {
                if (std.mem.eql(u32, &wanted, &found)) break true;
            } else false;

            errdefer std.debug.print("edge from line {d} to line {d}\n", .{ found[0], found[1] });

            try std.testing.expect(held);

            count += 1;
        }
    }

    try std.testing.expectEqual(expected.len, count);
}

test "javascript thousands of uses of one name give one edge each" {
    const gpa = std.testing.allocator;
    const use_count: u32 = 4096;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "class A { walk() {} }\nlet late;\nfunction run(a) {\n");
    try source.appendSlice(gpa, "    if (!(a instanceof A)) return;\n");

    for (0..use_count) |_| try source.appendSlice(gpa, "    late();\n    a.walk();\n");

    try source.appendSlice(gpa, "}\nlate = function () {};\n");

    const front_capacity: FrontCapacity = .{
        .diagnostic_count_max = 1 << 6,
        .event_count_max = 1 << 18,
        .node_count_max = 1 << 16,
        .semantic = .{
            .binding_count_max = 1 << 6,
            .fact_count_max = 1 << 6,
            .reference_count_max = 1 << 14,
            .scope_count_max = 1 << 6,
        },
        .tag_count_max = 1 << 6,
        .token_count_max = 1 << 16,
    };

    var scratch: Scratch = undefined;
    try scratch.init(gpa, &front_capacity, .initOne(.javascript));
    defer scratch.deinit(gpa);

    var front: Front = undefined;
    try front.init(gpa, &front_capacity, .javascript);
    defer front.deinit(gpa);

    try front.parse(&scratch, .of(.javascript), source.items, &options_test);
    try std.testing.expectEqual(.complete, front.outcome.?);

    var tables: Calls = undefined;
    try tables.init(gpa, .{
        .edge_count_max = 1 << 14,
        .function_count_max = 1 << 6,
        .node_count_max = front_capacity.node_count_max,
    });

    defer tables.deinit(gpa);

    tables.build(&front, &returns_js_test);

    const run = tables.function_of("run").?;

    try std.testing.expect(!tables.is_truncated());
    try std.testing.expectEqual(use_count * 2, tables.edges_of(run).len);
}

const Sample = struct {
    field_count: u32,
    language: Language,
    source: []const u8,
};

const samples_with_fields = [_]Sample{
    .{
        .field_count = 7,
        .language = .python,
        .source =
        \\class Held:
        \\    size: int
        \\    kept: Kept
        \\    def __init__(self, first: Kept) -> None:
        \\        self.first: Kept = first
        \\class Kept:
        \\    size: int
        \\    held: Held
        \\class Last(Held):
        \\    size: str
        \\    held: Kept
        \\
        ,
    },
    .{
        .field_count = 6,
        .language = .rust,
        .source =
        \\struct Held { size: u32, kept: Kept }
        \\struct Kept { size: u32, held: Held, sizes: Vec<u32> }
        \\struct Last { size: u64 }
        \\
        ,
    },
    .{
        .field_count = 6,
        .language = .zig,
        .source =
        \\const Held = struct { size: u32, kept: Kept };
        \\const Kept = struct { size: u32, held: *Held };
        \\const Last = struct { size: u64, sizes: []const u32 };
        \\
        ,
    },
};

test "the fields of a name are the ones that a scan of all fields finds" {
    for (&samples_with_fields) |*sample| {
        const source = sample.source;
        var built: Built = undefined;

        try built.init(sample.language, source, &returns_test);
        defer built.deinit();

        const tables = &built.tables;
        const fields = tables.fields.const_slice();

        try std.testing.expectEqual(sample.field_count, fields.len);
        try std.testing.expectEqual(0, tables.fields_named("absent").len);

        for (fields) |*wanted| {
            const name = wanted.name.text(source);
            const held = wanted.container.text(source);
            const named = tables.fields_named(name);
            const owned = tables.fields_held(&.{ .held = held, .name = name });
            const absent = tables.fields_held(&.{ .held = "Absent", .name = name });
            var named_count: u32 = 0;
            var owned_count: u32 = 0;

            for (fields) |*field| {
                if (!std.mem.eql(u8, field.name.text(source), name)) continue;

                try std.testing.expectEqual(field, &named[named_count]);

                named_count += 1;

                if (!std.mem.eql(u8, field.container.text(source), held)) continue;

                try std.testing.expectEqual(field, &owned[owned_count]);

                owned_count += 1;
            }

            try std.testing.expectEqual(named_count, named.len);
            try std.testing.expectEqual(owned_count, owned.len);
            try std.testing.expectEqual(0, absent.len);
        }
    }
}

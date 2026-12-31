const std = @import("std");
const assert = std.debug.assert;
const Clock = @import("../../stdx.zig").timing.Clock;
const Front = @import("../front.zig").Front;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const python_checks_of = @import("../front.zig").python_checks_of;

const Shape = struct {
    declared: []const u8 = "",
    foot: []const u8 = "",
    head: []const u8,
    middle: []const u8 = "",
    name: []const u8,
    row: []const u8,
    version: PythonVersion = .py310,
};

const capacity: Front.Capacity = .{
    .diagnostic_count_max = 1 << 8,
    .event_count_max = 1 << 20,
    .node_count_max = 1 << 18,
    .semantic = .{
        .binding_count_max = 1 << 14,
        .fact_count_max = 1 << 14,
        .reference_count_max = 1 << 16,
        .scope_count_max = 1 << 14,
    },
    .tag_count_max = 1 << 8,
    .token_count_max = 1 << 18,
};

const attempt_count_max: u32 = 64;
const copies_large: u32 = 800;
const copies_small: u32 = 100;
const ratio_max: u32 = 12;
const run_count: u32 = 8;

const shapes = [_]Shape{
    .{
        .head = "def outer(items):\n",
        .name = "returns behind nested functions",
        .row = "    def f#(a):\n        return a\n    return f#\n",
    },
    .{
        .head = "async def outer(items):\n",
        .name = "returns behind nested generators",
        .row = "    def f#(a):\n        yield a\n        return a\n    return f#\n",
    },
    .{
        .head = "async def outer(items):\n",
        .name = "returns behind nested coroutines",
        .row = "    async def f#(a):\n        return [await b for b in a]\n    return f#\n",
    },
    .{
        .head = "def outer(items):\n",
        .name = "returns behind nested classes",
        .row = "    class K#:\n        def g(self):\n            return 1\n    return K#\n",
    },
    .{
        .foot = "0 for held in items]\n",
        .head = "async def outer(items):\n    return [\n",
        .name = "awaits in one comprehension",
        .row = "        await held(#) +\n",
    },
    .{
        .head = "def outer():\n",
        .name = "names declared global behind calls",
        .row = "    f#(a, b, c, d, e, f, g, h)\n    global g#\n",
    },
    .{
        .declared = "    g# = #\n",
        .head = "def outer():\n",
        .middle = "\n    def inner():\n",
        .name = "names declared nonlocal behind calls",
        .row = "        f#(a, b, c, d, e, f, g, h)\n        nonlocal g#\n",
    },
    .{
        .head = "def outer(value):\n    def inner():\n        swept = [a for a in (1,)]\n",
        .name = "reads behind an inlined comprehension",
        .row = "        f(lambda: value)\n",
        .version = .py314,
    },
    .{
        .head = "def outer(value):\n    def inner():\n        swept = [value for value in (1,)]\n",
        .name = "reads of an inlined comprehension variable",
        .row = "        f(lambda: value, [value for a in (1,)])\n",
        .version = .py314,
    },
    .{
        .head = "def outer(value):\n    def inner():\n",
        .name = "inlined comprehensions that bind one name",
        .row = "        f([value for value in (1,)], [value for a in (1,)])\n",
        .version = .py314,
    },
    .{
        .head = "def outer(value):\n    def inner():\n        swept = [value for value in (1,)]\n",
        .name = "stores to an inlined comprehension variable",
        .row = "        def f#():\n            nonlocal value\n            value = #\n",
        .version = .py314,
    },
    .{
        .head = "def outer(value):\n",
        .name = "walruses beside inlined comprehensions",
        .row = "    f([([value for value in (1,)], [(value := #) for a in (1,)]) for b in (1,)])\n",
        .version = .py314,
    },
    .{
        .foot = "    value for a in (1,)] for value in (1,)])\n",
        .head = "f([value for b in (1,) if [\n",
        .name = "reads beside walruses that store to a module variable",
        .row = "    ((value := #), value, value, value, value) and\n",
        .version = .py314,
    },
    .{
        .declared = "        (value := #),\n",
        .foot = "        ) for value in (5,)]) for c in (1,)])\n",
        .head = "def outer(value):\n    f([(tuple((\n",
        .middle = "        ) for a in (1,)), [value for b in (1,) if (\n",
        .name = "reads after walruses that store to a comprehension variable",
        .row = "        value, value, value, value, value, value, value, value,\n",
        .version = .py314,
    },
    .{
        .declared = "    f(value, value, value, value, value, value, value, value)\n",
        .head = "def outer():\n",
        .name = "reads above the assignments to a local variable",
        .row = "    value = #\n",
        .version = .py314,
    },
    .{
        .declared = "value: int\n",
        .head = "",
        .name = "closures below the annotations of a module variable",
        .row = "f(lambda: value, lambda: value, lambda: value, lambda: value)\n",
        .version = .py314,
    },
    .{
        .foot = "    ): pass\n",
        .head = "def outer(value):\n    def inner(\n",
        .name = "parameters annotated with inlined comprehensions",
        .row = "        a#: [value for value in (1,)] = # * 2,\n",
        .version = .py313,
    },
    .{
        .foot = "    def method(self): return __class__\n",
        .head = "class Held:\n",
        .name = "class cells in inlined comprehensions",
        .row = "    a# = [lambda: __class__ for a in (1,)]\n",
        .version = .py313,
    },
    .{
        .head = "class Held:\n    __classdict__ = 1\n    def method(self): return __classdict__\n",
        .name = "type aliases beside a class dictionary",
        .row = "    type A# = int\n",
        .version = .py313,
    },
    .{
        .head = "class Held:\n    value = 1\n",
        .name = "type parameters beside a class variable",
        .row = "    def f#[value](self) -> value: return value\n",
        .version = .py313,
    },
    .{
        .declared = "    global value\n",
        .head = "def outer():\n",
        .name = "reads below repeated global declarations",
        .row = "    f(value, value, value, value)\n",
    },
    .{
        .declared = "    global value\n",
        .head = "def outer():\n",
        .name = "closures below repeated global declarations",
        .row = "    f(lambda: value, lambda: value)\n",
    },
    .{
        .declared = "    global value\n",
        .head = "def outer():\n",
        .name = "string annotations below repeated global declarations",
        .row = "    held#: \"value\" = #\n",
    },
    .{
        .declared = "    global value\n",
        .head = "def outer():\n",
        .name = "type parameters below repeated global declarations",
        .row = "    def f#[T](a): return a\n",
        .version = .py312,
    },
    .{
        .head = "def outer():\n",
        .name = "global declarations between calls",
        .row = "    global value\n    f(other)\n",
    },
    .{
        .declared = "f(other)\n",
        .head = "",
        .name = "global declarations of the conditional annotations below calls",
        .row = "global __conditional_annotations__\n",
        .version = .py314,
    },
    .{
        .declared = "value = #\n",
        .head = "",
        .name = "functions that declare a module variable global below its assignments",
        .row = "def f#():\n    global value\n    value = #\n",
    },
    .{
        .declared = "def f#():\n    global value\n",
        .head = "",
        .name = "walruses that store to a module variable below its global declarations",
        .row = "[(value := a) for a in (#,)]\n",
    },
    .{
        .declared = "        nonlocal value\n",
        .head = "def outer(value):\n    def inner():\n",
        .name = "stores below repeated nonlocal declarations",
        .row = "        value = #\n",
    },
};

fn source_of(gpa: std.mem.Allocator, shape: *const Shape, copies: u32) ![]const u8 {
    assert(copies > 0);
    assert(shape.row.len > 0);

    var source: std.ArrayList(u8) = .empty;
    errdefer source.deinit(gpa);

    try source.appendSlice(gpa, shape.head);
    try rows_append(gpa, &source, &.{ .copies = copies, .row = shape.declared });
    try source.appendSlice(gpa, shape.middle);
    try rows_append(gpa, &source, &.{ .copies = copies, .row = shape.row });
    try source.appendSlice(gpa, shape.foot);

    return source.toOwnedSlice(gpa);
}

fn rows_append(
    gpa: std.mem.Allocator,
    source: *std.ArrayList(u8),
    rows: *const struct { copies: u32, row: []const u8 },
) !void {
    assert(rows.copies > 0);
    assert(rows.row.len <= std.math.maxInt(u32));

    for (0..rows.copies) |copy| {
        for (rows.row) |byte| {
            if (byte == '#') {
                try source.print(gpa, "{d}", .{copy});
            } else {
                try source.append(gpa, byte);
            }
        }
    }
}

fn elapsed_of(
    front: *Front,
    scratch: *Front.Scratch,
    source: []const u8,
    version: PythonVersion,
) !u64 {
    assert(source.len > 0);
    assert(source.len <= std.math.maxInt(u32));

    const clock: Clock = .fine(std.testing.io);

    try front.parse(scratch, .of(.python), source, &.{ .python_version = version });

    const nanoseconds = clock.nanoseconds();

    try std.testing.expectEqual(0, front.diagnostics().len);
    try std.testing.expectEqual(0, python_checks_of(front).len);

    return nanoseconds;
}

test "the python checks run in time that grows with the file" {
    const gpa = std.testing.allocator;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initOne(.python));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity, .python);
    defer front.deinit(gpa);

    for (shapes) |shape| {
        errdefer std.debug.print("{s}\n", .{shape.name});

        const large = try source_of(gpa, &shape, copies_large);
        defer gpa.free(large);

        const small = try source_of(gpa, &shape, copies_small);
        defer gpa.free(small);

        var least: u64 = std.math.maxInt(u64);

        for (0..run_count) |_| {
            least = @min(least, try elapsed_of(&front, &scratch, small, shape.version));
        }

        for (0..attempt_count_max) |_| {
            const elapsed = try elapsed_of(&front, &scratch, large, shape.version);
            if (elapsed <= least * ratio_max) break;
        } else {
            return error.TestUnexpectedGrowth;
        }
    }
}

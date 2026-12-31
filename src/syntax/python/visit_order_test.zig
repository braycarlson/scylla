const std = @import("std");
const assert = std.debug.assert;
const Fixture = @import("parity_test.zig").Fixture;
const PythonVersion = @import("stdlib.zig").PythonVersion;

const Case = struct {
    column: u32,
    first: PythonVersion,
    last: PythonVersion,
    line: u32,
    source: []const u8,
};

const cases = [_]Case{
    .{
        .column = 0,
        .first = .py39,
        .last = .py315,
        .line = 0,
        .source =
        \\"""The module docstring.
        \\
        \\Its second line is indented further than the first.
        \\"""
        \\
        \\
        \\def run():
        \\    """A docstring indented past its own block.
        \\
        \\    The body says more.
        \\    """
        \\    return 1
        \\
        \\
        \\class Held:
        \\    """One line."""
        \\
        \\    def method(self):
        \\        """A docstring whose closing quotes share the last line."""
        \\        return 2
        \\
        ,
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "((lambda: [await x for y in z]) for a in q for x[(yield)] in q)\n",
    },
    .{
        .column = 51,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "((lambda: [await x for y in z]) for a in q for x[(yield)] in q)\n",
    },
    .{
        .column = 13,
        .first = .py39,
        .last = .py39,
        .line = 3,
        .source = "(__debug__ := 1)\nif x:\n    return [(i := 0) for i in y for i in z]\n",
    },
    .{
        .column = 14,
        .first = .py310,
        .last = .py313,
        .line = 3,
        .source = "(__debug__ := 1)\nif x:\n    return [(i := 0) for i in y for i in z]\n",
    },
    .{
        .column = 2,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "(__debug__ := 1)\nif x:\n    return [(i := 0) for i in y for i in z]\n",
    },
    .{
        .column = 2,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "(__debug__ := 1) + q * f(a=1, a=2)\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "(f(a=1, a=2) for a in q for x[q] in (yield))\n",
    },
    .{
        .column = 38,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "(f(a=1, a=2) for a in q for x[q] in (yield))\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "(q for a in f(a=1, a=2) for x[(yield)] in q)\n",
    },
    .{
        .column = 32,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "(q for a in f(a=1, a=2) for x[(yield)] in q)\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "(q for a in q for x[(yield)] in [await x for y in z])\n",
    },
    .{
        .column = 22,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "(q for a in q for x[(yield)] in [await x for y in z])\n",
    },
    .{
        .column = 7,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "(q, [[(j := 0) for j in y]], {[i for i in (k := y)]})\n",
    },
    .{
        .column = 8,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "(q, [[(j := 0) for j in y]], {[i for i in (k := y)]})\n",
    },
    .{
        .column = 2,
        .first = .py39,
        .last = .py313,
        .line = 1,
        .source = "(yield)[[await x for y in z]:q:q]\n",
    },
    .{
        .column = 9,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "(yield)[[await x for y in z]:q:q]\n",
    },
    .{ .column = 1, .first = .py39, .last = .py313, .line = 1, .source = "*(__debug__) = x\n" },
    .{ .column = 3, .first = .py314, .last = .py315, .line = 1, .source = "*(__debug__) = x\n" },
    .{ .column = 1, .first = .py39, .last = .py313, .line = 1, .source = "*__debug__ = x\n" },
    .{ .column = 2, .first = .py314, .last = .py315, .line = 1, .source = "*__debug__ = x\n" },
    .{
        .column = 5,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "*__debug__ = x\nx = ((yield) for i in x) if x else 0\n",
    },
    .{
        .column = 7,
        .first = .py310,
        .last = .py313,
        .line = 2,
        .source = "*__debug__ = x\nx = ((yield) for i in x) if x else 0\n",
    },
    .{
        .column = 2,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "*__debug__ = x\nx = ((yield) for i in x) if x else 0\n",
    },
    .{ .column = 2, .first = .py39, .last = .py315, .line = 1, .source = "*f() = x\n" },
    .{
        .column = 3,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "@[(j := 0) for j in y]\ndef f(*, a) -> q: global a\n",
    },
    .{
        .column = 4,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "@[(j := 0) for j in y]\ndef f(*, a) -> q: global a\n",
    },
    .{
        .column = 3,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "@[(j := 0) for j in y]\ndef f(a, **a): global a\n",
    },
    .{
        .column = 4,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "@[(j := 0) for j in y]\ndef f(a, **a): global a\n",
    },
    .{
        .column = 3,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "@[(j := 0) for j in y]\ndef f(a, c: q, /, *, c) -> q: global a\n",
    },
    .{
        .column = 4,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "@[(j := 0) for j in y]\ndef f(a, c: q, /, *, c) -> q: global a\n",
    },
    .{
        .column = 3,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "@[(j := 0) for j in y]\ndef f(b, *a, c: q, a): global a\n",
    },
    .{
        .column = 4,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "@[(j := 0) for j in y]\ndef f(b, *a, c: q, a): global a\n",
    },
    .{
        .column = 6,
        .first = .py39,
        .last = .py311,
        .line = 2,
        .source = "@[(j := 0) for j in y]\ndef f[T](a=q): (lambda a, a: 0)\n",
    },
    .{
        .column = 4,
        .first = .py312,
        .last = .py315,
        .line = 1,
        .source = "@[(j := 0) for j in y]\ndef f[T](a=q): (lambda a, a: 0)\n",
    },
    .{
        .column = 16,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "@d\ndef f(*, a) -> [(yield) for i in x]: pass\n",
    },
    .{
        .column = 18,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "@d\ndef f(*, a) -> [(yield) for i in x]: pass\n",
    },
    .{
        .column = 24,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "@d\ndef f(*, a: q, **a) -> [(yield) for i in x]: x = q\n",
    },
    .{
        .column = 26,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "@d\ndef f(*, a: q, **a) -> [(yield) for i in x]: x = q\n",
    },
    .{
        .column = 0,
        .first = .py39,
        .last = .py315,
        .line = 0,
        .source = "@d\ndef f(a, *c): pass\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "@d\ndef f(a, b, /, *b, b: q, b: q): global a\n",
    },
    .{
        .column = 20,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "@d\ndef f(a, b, /, *b, b: q, b: q): global a\n",
    },
    .{
        .column = 10,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "@d\ndef f(c: [(yield) for i in x], a, c, *, c, **c): global a\n",
    },
    .{
        .column = 12,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "@d\ndef f(c: [(yield) for i in x], a, c, *, c, **c): global a\n",
    },
    .{
        .column = 2,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "@q\n@[await x for y in z]\nasync def f(a=f(a=1, a=2)): q\n",
    },
    .{
        .column = 42,
        .first = .py39,
        .last = .py313,
        .line = 2,
        .source = "@q\nclass C(q, metaclass=(__debug__ := 1)): (await x)\n",
    },
    .{
        .column = 23,
        .first = .py314,
        .last = .py315,
        .line = 2,
        .source = "@q\nclass C(q, metaclass=(__debug__ := 1)): (await x)\n",
    },
    .{
        .column = 0,
        .first = .py39,
        .last = .py315,
        .line = 0,
        .source =
        \\@simple
        \\def one():
        \\    pass
        \\
        \\
        \\@module.attribute
        \\def two():
        \\    pass
        \\
        \\
        \\@factory(1, key=2)
        \\def three():
        \\    pass
        \\
        \\
        \\@first
        \\@second
        \\@third
        \\def four():
        \\    pass
        \\
        ,
    },
    .{
        .column = 2,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "[(j := 0) for j in y] + (lambda a, a: 0) * q\n",
    },
    .{
        .column = 3,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "[(j := 0) for j in y] + (lambda a, a: 0) * q\n",
    },
    .{ .column = 1, .first = .py39, .last = .py39, .line = 1, .source = "[(yield) for i in x]\n" },
    .{
        .column = 3,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "[(yield) for i in x]\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "[(yield) for i in x]\n[(j := 0) for j in y]\n",
    },
    .{
        .column = 3,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "[(yield) for i in x]\n[(j := 0) for j in y]\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "[(yield) for i in x]\ndef f(a, a): pass\n",
    },
    .{
        .column = 3,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "[(yield) for i in x]\ndef f(a, a): pass\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "[(yield) for i in x]\nnonlocal y\n",
    },
    .{
        .column = 3,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "[(yield) for i in x]\nnonlocal y\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "[(yield) for i in x]\nx = 1\nglobal x\n",
    },
    .{
        .column = 3,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "[(yield) for i in x]\nx = 1\nglobal x\n",
    },
    .{ .column = 9, .first = .py39, .last = .py315, .line = 1, .source = "[a for *None in b]\n" },
    .{
        .column = 8,
        .first = .py39,
        .last = .py313,
        .line = 1,
        .source = "[a for *__debug__ in b]\n",
    },
    .{
        .column = 9,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "[a for *__debug__ in b]\n",
    },
    .{
        .column = 13,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "[i for i in (k := y)] < [(j := 0) for j in y] < q\n",
    },
    .{
        .column = 14,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "[i for i in (k := y)] < [(j := 0) for j in y] < q\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "[i for i in x if (yield)]\nreturn\n",
    },
    .{
        .column = 19,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "[i for i in x if (yield)]\nreturn\n",
    },
    .{
        .column = 1,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "[x async for x in y]\n(__debug__ := 1)\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "__debug__: int\nbreak\nreturn (lambda: [await x for y in z])\n",
    },
    .{
        .column = 0,
        .first = .py39,
        .last = .py315,
        .line = 0,
        .source =
        \\a = 1
        \\b = c = 2
        \\d, e = 3, 4
        \\(f, g) = 5, 6
        \\[h, i] = [7, 8]
        \\j: int = 9
        \\k: int
        \\l += 1
        \\l -= 1
        \\l *= 2
        \\l /= 2
        \\l //= 2
        \\l **= 2
        \\l %= 2
        \\l &= 1
        \\l |= 1
        \\l ^= 1
        \\l <<= 1
        \\l >>= 1
        \\l @= 1
        \\m, *n = [1, 2, 3]
        \\o.p = 1
        \\q[0] = 2
        \\r = s = t = None
        \\u = (v := 10)
        \\
        ,
    },
    .{
        .column = 0,
        .first = .py39,
        .last = .py315,
        .line = 0,
        .source =
        \\a = 1 + 2 * 3 - 4 / 5
        \\b = 2**3**4
        \\c = -a + +b - ~c
        \\d = a < b <= c == d != e >= f > g
        \\e = a and b or not c
        \\f = a if b else c
        \\g = a in b
        \\h = a not in b
        \\i = a is b
        \\j = a is not b
        \\k = (a + b) * (c - d)
        \\l = a | b & c ^ d
        \\m = a << 1 >> 2
        \\n = a // b % c
        \\o = a @ b
        \\p = lambda x: x + 1
        \\q = lambda x, y=1, *z, **w: x
        \\r = [1, 2, 3]
        \\s = (1, 2, 3)
        \\t = {1, 2, 3}
        \\u = {"a": 1, "b": 2}
        \\v = {**u, "c": 3}
        \\w = [*r, 4]
        \\x = ()
        \\y = (1,)
        \\z = a.b.c.d
        \\
        ,
    },
    .{
        .column = 5,
        .first = .py310,
        .last = .py315,
        .line = 7,
        .source =
        \\a = [x for x in y]
        \\b = [x for x in y if x]
        \\c = [x for x in y for z in x]
        \\d = {x for x in y}
        \\e = {x: y for x, y in z}
        \\f = (x for x in y)
        \\g = [x async for x in y]
        \\h = [x for x in y if x if x > 1]
        \\i = [(x, y) for x in a for y in b if x != y]
        \\
        ,
    },
    .{
        .column = 0,
        .first = .py39,
        .last = .py315,
        .line = 0,
        .source =
        \\a = f"plain"
        \\b = f"{value}"
        \\c = f"{value!r}"
        \\d = f"{value:>10}"
        \\e = f"{value!r:>{width}}"
        \\f = f"{a + b}"
        \\g = f"text {a} more {b} end"
        \\h = f"{{literal}}"
        \\i = f"{d['key']}"
        \\j = rf"{raw}"
        \\k = f"""
        \\{multi}
        \\"""
        \\
        ,
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "a, *b, c, *d = x\nclass C: yield\n",
    },
    .{
        .column = 9,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "assert (await x), [await x for y in z]\n",
    },
    .{
        .column = 0,
        .first = .py39,
        .last = .py315,
        .line = 0,
        .source = "assert [(j := 0) for i in y]\n",
    },
    .{
        .column = 8,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source =
        \\assert {(yield): 1 for i in x}
        \\async def f(): yield from x
        \\x = lambda: (yield)
        \\
        ,
    },
    .{
        .column = 10,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source =
        \\assert {(yield): 1 for i in x}
        \\async def f(): yield from x
        \\x = lambda: (yield)
        \\
        ,
    },
    .{
        .column = 16,
        .first = .py39,
        .last = .py313,
        .line = 1,
        .source = "async def f(): return 1; yield\nwith a:\n    def __debug__(): pass\ny = x\n",
    },
    .{
        .column = 5,
        .first = .py314,
        .last = .py315,
        .line = 3,
        .source = "async def f(): return 1; yield\nwith a:\n    def __debug__(): pass\ny = x\n",
    },
    .{
        .column = 16,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "async def f(): return 1; yield\nx = 1\nyield 2\n",
    },
    .{
        .column = 16,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "async def f(): yield from x\n",
    },
    .{
        .column = 16,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "async def f(): yield from x\nassert (1, 2)\n",
    },
    .{ .column = 1, .first = .py39, .last = .py315, .line = 1, .source = "await x\n" },
    .{ .column = 1, .first = .py39, .last = .py315, .line = 1, .source = "break\n" },
    .{ .column = 1, .first = .py39, .last = .py315, .line = 1, .source = "break\nx: int = 1\n" },
    .{
        .column = 10,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "case (a):\n    case {b: c}:\n        pass\n",
    },
    .{
        .column = 9,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "case (a):\n    case {b: c}:\n        pass\n",
    },
    .{
        .column = 10,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "case [a]:\n    case {b: c}:\n        pass\n",
    },
    .{ .column = 10, .first = .py39, .last = .py314, .line = 1, .source = "case [a]:\n    pass\n" },
    .{ .column = 1, .first = .py315, .last = .py315, .line = 1, .source = "case [a]:\n    pass\n" },
    .{
        .column = 10,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "case [a]:\n    x = = 1\n",
    },
    .{ .column = 6, .first = .py39, .last = .py315, .line = 1, .source = "case a:\n    x = = 1\n" },
    .{
        .column = 6,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "class C:\n    [(j := 0) for j in b]\n",
    },
    .{
        .column = 7,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "class C:\n    [(j := 0) for j in b]\n",
    },
    .{
        .column = 22,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "class C:\n    [i for i in a if (j := 0) for j in b]\n",
    },
    .{
        .column = 23,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "class C:\n    [i for i in a if (j := 0) for j in b]\n",
    },
    .{
        .column = 22,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "class C:\n    [i for i in a if (j := f(i)) for x[j] in b]\n",
    },
    .{
        .column = 23,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "class C:\n    [i for i in a if (j := f(i)) for x[j] in b]\n",
    },
    .{
        .column = 14,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "class C:\n    [y for y[(c := a)] in b]\n",
    },
    .{
        .column = 15,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "class C:\n    [y for y[(c := a)] in b]\n",
    },
    .{ .column = 10, .first = .py39, .last = .py315, .line = 1, .source = "class C: return\n" },
    .{
        .column = 6,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source =
        \\class C: yield
        \\with ((yield) for i in x) as b:
        \\    from os import *
        \\global x
        \\
        ,
    },
    .{
        .column = 8,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source =
        \\class C: yield
        \\with ((yield) for i in x) as b:
        \\    from os import *
        \\global x
        \\
        ,
    },
    .{
        .column = 8,
        .first = .py39,
        .last = .py311,
        .line = 1,
        .source = "class C[T: (yield)]((__debug__ := 1)): q\n",
    },
    .{
        .column = 13,
        .first = .py312,
        .last = .py315,
        .line = 1,
        .source = "class C[T: (yield)]((__debug__ := 1)): q\n",
    },
    .{
        .column = 8,
        .first = .py39,
        .last = .py311,
        .line = 1,
        .source = "class C[T: [(yield) for i in x]](q): [i for i in (k := y)]\n",
    },
    .{
        .column = 14,
        .first = .py312,
        .last = .py315,
        .line = 1,
        .source = "class C[T: [(yield) for i in x]](q): [i for i in (k := y)]\n",
    },
    .{
        .column = 0,
        .first = .py39,
        .last = .py315,
        .line = 0,
        .source =
        \\class Empty:
        \\    pass
        \\
        \\
        \\class Simple(Base):
        \\    field = 1
        \\
        \\    def method(self):
        \\        return self.field
        \\
        \\
        \\class Keyworded(Base, metaclass=Meta):
        \\    pass
        \\
        \\
        \\class Multiple(One, Two, Three):
        \\    class Inner:
        \\        pass
        \\
        \\
        \\@decorated
        \\class Decorated:
        \\    pass
        \\
        ,
    },
    .{ .column = 1, .first = .py39, .last = .py315, .line = 1, .source = "continue\n" },
    .{
        .column = 6,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "continue\ny = [[(yield) for i in x], [f(a=1, a=2) for i in x]]\n",
    },
    .{
        .column = 8,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "continue\ny = [[(yield) for i in x], [f(a=1, a=2) for i in x]]\n",
    },
    .{
        .column = 13,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "def f() -> [(j := 0) for j in y]: x = q\n",
    },
    .{
        .column = 14,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "def f() -> [(j := 0) for j in y]: x = q\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py315,
        .line = 5,
        .source = "def f():\n    global x\n    nonlocal x\nx = 1\nglobal x\n",
    },
    .{
        .column = 5,
        .first = .py314,
        .last = .py315,
        .line = 4,
        .source = "def f():\n    global x\n    try: pass\n    except E as __debug__: x: int\n",
    },
    .{
        .column = 28,
        .first = .py310,
        .last = .py313,
        .line = 4,
        .source = "def f():\n    global x\n    try: pass\n    except E as __debug__: x: int\n",
    },
    .{
        .column = 1,
        .first = .py310,
        .last = .py315,
        .line = 4,
        .source = "def f():\n    global x\nnonlocal y\nnonlocal x\n",
    },
    .{
        .column = 5,
        .first = .py310,
        .last = .py315,
        .line = 4,
        .source = "def f():\n    import x\n    nonlocal y\n    nonlocal x\n",
    },
    .{
        .column = 5,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "def f():\n    lambda a, a: 0\n    x: int\n",
    },
    .{
        .column = 15,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "def f():\n    lambda a, a: 0\n    x: int\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 3,
        .source = "def f():\n    nonlocal x\ndef g(a, a): pass\n",
    },
    .{
        .column = 10,
        .first = .py310,
        .last = .py315,
        .line = 3,
        .source = "def f():\n    nonlocal x\ndef g(a, a): pass\n",
    },
    .{
        .column = 13,
        .first = .py39,
        .last = .py39,
        .line = 4,
        .source = "def f():\n    with a:\n        with b:\n            continue\n",
    },
    .{
        .column = 5,
        .first = .py310,
        .last = .py310,
        .line = 4,
        .source = "def f():\n    with a:\n        with b:\n            continue\n",
    },
    .{
        .column = 13,
        .first = .py311,
        .last = .py315,
        .line = 4,
        .source = "def f():\n    with a:\n        with b:\n            continue\n",
    },
    .{
        .column = 15,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "def f(*a) -> [(j := 0) for j in y]: x = [(yield) for i in x]\n",
    },
    .{
        .column = 16,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "def f(*a) -> [(j := 0) for j in y]: x = [(yield) for i in x]\n",
    },
    .{
        .column = 12,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "def f(*b: [(j := 0) for j in y], b, c): pass\n",
    },
    .{
        .column = 13,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "def f(*b: [(j := 0) for j in y], b, c): pass\n",
    },
    .{
        .column = 0,
        .first = .py39,
        .last = .py315,
        .line = 0,
        .source = "def f(*b: q, c): global a\n",
    },
    .{
        .column = 17,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "def f(*c, a) -> [(yield) for i in x]: pass\n",
    },
    .{
        .column = 19,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "def f(*c, a) -> [(yield) for i in x]: pass\n",
    },
    .{
        .column = 7,
        .first = .py312,
        .last = .py315,
        .line = 1,
        .source = "def f(__debug__):\n    del __debug__\n",
    },
    .{
        .column = 1,
        .first = .py310,
        .last = .py311,
        .line = 1,
        .source = "def f(__debug__):\n    del __debug__\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py311,
        .line = 1,
        .source = "def f(__debug__): pass\n",
    },
    .{
        .column = 7,
        .first = .py312,
        .last = .py315,
        .line = 1,
        .source = "def f(__debug__): pass\n",
    },
    .{
        .column = 18,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "def f(c, **c) -> [(yield) for i in x]: pass\n",
    },
    .{
        .column = 20,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "def f(c, **c) -> [(yield) for i in x]: pass\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "def f(c, /, a, c, *c: q, c) -> q: global a\n",
    },
    .{
        .column = 16,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "def f(c, /, a, c, *c: q, c) -> q: global a\n",
    },
    .{
        .column = 17,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "def f(c, c, *a: [(yield) for i in x], a: q): global a\n",
    },
    .{
        .column = 19,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "def f(c, c, *a: [(yield) for i in x], a: q): global a\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "def f(c, c, c, *, b, **c): pass\n",
    },
    .{
        .column = 10,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "def f(c, c, c, *, b, **c): pass\n",
    },
    .{
        .column = 10,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "def f(c: [(yield) for i in x], b, /) -> q: global a\n",
    },
    .{
        .column = 12,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "def f(c: [(yield) for i in x], b, /) -> q: global a\n",
    },
    .{
        .column = 10,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "def f(c: [(yield) for i in x], b, a, *, a, **c) -> q: pass\n",
    },
    .{
        .column = 12,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "def f(c: [(yield) for i in x], b, a, *, a, **c) -> q: pass\n",
    },
    .{
        .column = 11,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "def f(x): nonlocal x\nreturn await x\n",
    },
    .{
        .column = 6,
        .first = .py39,
        .last = .py311,
        .line = 1,
        .source = "def f[T: q](a: (yield) = q) -> q: f(__debug__=1)\n",
    },
    .{
        .column = 17,
        .first = .py312,
        .last = .py315,
        .line = 1,
        .source = "def f[T: q](a: (yield) = q) -> q: f(__debug__=1)\n",
    },
    .{
        .column = 6,
        .first = .py39,
        .last = .py311,
        .line = 1,
        .source = "def f[T: q](a: [(yield) for i in x] = q) -> q: (lambda a, a: 0)\n",
    },
    .{
        .column = 18,
        .first = .py312,
        .last = .py315,
        .line = 1,
        .source = "def f[T: q](a: [(yield) for i in x] = q) -> q: (lambda a, a: 0)\n",
    },
    .{
        .column = 6,
        .first = .py39,
        .last = .py311,
        .line = 1,
        .source = "def f[T: q](a: f(__debug__=1) = (await x)) -> q: q\n",
    },
    .{
        .column = 34,
        .first = .py312,
        .last = .py315,
        .line = 1,
        .source = "def f[T: q](a: f(__debug__=1) = (await x)) -> q: q\n",
    },
    .{
        .column = 6,
        .first = .py39,
        .last = .py311,
        .line = 1,
        .source = "def f[T: q](a: q = (lambda a, a: 0)) -> [(yield) for i in x]: q\n",
    },
    .{
        .column = 31,
        .first = .py312,
        .last = .py315,
        .line = 1,
        .source = "def f[T: q](a: q = (lambda a, a: 0)) -> [(yield) for i in x]: q\n",
    },
    .{
        .column = 5,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "def g():\n    [(yield) for i in x]\ndef f(a, a): pass\n",
    },
    .{
        .column = 7,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "def g():\n    [(yield) for i in x]\ndef f(a, a): pass\n",
    },
    .{
        .column = 6,
        .first = .py39,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    (await x) and q or (yield)\n",
    },
    .{
        .column = 6,
        .first = .py39,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    (await x)[q, (lambda: [await x for y in z])]\n",
    },
    .{
        .column = 13,
        .first = .py39,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    assert (await x), (__debug__ := 1)\n",
    },
    .{
        .column = 13,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "def outer():\n    assert [(j := 0) for j in y], (lambda a, a: 0)\n",
    },
    .{
        .column = 14,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    assert [(j := 0) for j in y], (lambda a, a: 0)\n",
    },
    .{
        .column = 18,
        .first = .py39,
        .last = .py313,
        .line = 2,
        .source = "def outer():\n    del x[f(a=1, a=2)], y[[await x for y in z]]\n",
    },
    .{
        .column = 27,
        .first = .py314,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    del x[f(a=1, a=2)], y[[await x for y in z]]\n",
    },
    .{
        .column = 26,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    f'{(yield):{(lambda: [await x for y in z])}}'\n",
    },
    .{
        .column = 12,
        .first = .py39,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    for x[(await x)] in q: (yield)\n",
    },
    .{
        .column = 10,
        .first = .py39,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    q < (await x) < f(a=1, a=2)\n",
    },
    .{
        .column = 22,
        .first = .py39,
        .last = .py311,
        .line = 2,
        .source = "def outer():\n    q(q, *(yield), k=f(__debug__=1), **q)\n",
    },
    .{
        .column = 24,
        .first = .py312,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    q(q, *(yield), k=f(__debug__=1), **q)\n",
    },
    .{
        .column = 8,
        .first = .py39,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    q[(await x):(__debug__ := 1):q]\n",
    },
    .{
        .column = 7,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "def outer():\n    q[[(yield) for i in x], (lambda a, a: 0)]\n",
    },
    .{
        .column = 9,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    q[[(yield) for i in x], (lambda a, a: 0)]\n",
    },
    .{
        .column = 9,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "def outer():\n    x: (lambda a, a: 0) = [i for i in (k := y)]\n",
    },
    .{
        .column = 19,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    x: (lambda a, a: 0) = [i for i in (k := y)]\n",
    },
    .{
        .column = 8,
        .first = .py39,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    x[(await x)] += (__debug__ := 1)\n",
    },
    .{
        .column = 34,
        .first = .py39,
        .last = .py313,
        .line = 2,
        .source = "def outer():\n    x[q], y[(__debug__ := 1)] = (await x)\n",
    },
    .{
        .column = 14,
        .first = .py314,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    x[q], y[(__debug__ := 1)] = (await x)\n",
    },
    .{
        .column = 5,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "def outer():\n    {(await x): (yield) for a in q if q}\n",
    },
    .{
        .column = 18,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    {(await x): (yield) for a in q if q}\n",
    },
    .{
        .column = 9,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "def outer():\n    {**(lambda a, a: 0), q: [(j := 0) for j in y]}\n",
    },
    .{
        .column = 19,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    {**(lambda a, a: 0), q: [(j := 0) for j in y]}\n",
    },
    .{
        .column = 40,
        .first = .py39,
        .last = .py311,
        .line = 2,
        .source = "def outer():\n    {q: q for a in (await x) if f(a=1, a=2)}\n",
    },
    .{
        .column = 21,
        .first = .py312,
        .last = .py315,
        .line = 2,
        .source = "def outer():\n    {q: q for a in (await x) if f(a=1, a=2)}\n",
    },
    .{
        .column = 0,
        .first = .py39,
        .last = .py315,
        .line = 0,
        .source =
        \\def plain():
        \\    pass
        \\
        \\
        \\def positional(a, b):
        \\    pass
        \\
        \\
        \\def defaulted(a, b=1):
        \\    pass
        \\
        \\
        \\def annotated(a: int, b: str = "x") -> bool:
        \\    return True
        \\
        \\
        \\def starred(a, *rest, key=1, **extra):
        \\    pass
        \\
        \\
        \\def positional_only(a, b, /, c, *, d):
        \\    pass
        \\
        \\
        \\async def asynchronous():
        \\    await other()
        \\
        \\
        \\def nested():
        \\    def inner():
        \\        pass
        \\
        \\    return inner
        \\
        ,
    },
    .{
        .column = 19,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "del __debug__; f([(j := 0) for j in y], (await x for y in z))\n",
    },
    .{
        .column = 20,
        .first = .py310,
        .last = .py313,
        .line = 1,
        .source = "del __debug__; f([(j := 0) for j in y], (await x for y in z))\n",
    },
    .{
        .column = 5,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "del __debug__; f([(j := 0) for j in y], (await x for y in z))\n",
    },
    .{
        .column = 4,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "f'{[(yield) for i in x]:{(lambda a, a: 0)}}'\n",
    },
    .{
        .column = 6,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "f'{[(yield) for i in x]:{(lambda a, a: 0)}}'\n",
    },
    .{
        .column = 0,
        .first = .py39,
        .last = .py315,
        .line = 0,
        .source =
        \\f()
        \\f(1)
        \\f(1, 2)
        \\f(a=1)
        \\f(1, b=2)
        \\f(*args)
        \\f(**kwargs)
        \\f(*args, **kwargs)
        \\f(1, *rest, key=2, **extra)
        \\g(h(i(1)))
        \\obj.method()
        \\obj.attribute.method(1).chained()
        \\f(x for x in y)
        \\
        ,
    },
    .{
        .column = 26,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "f([(j := 0) for i in y], {(yield): 1 for i in x})\ndef f(x): global x\n",
    },
    .{
        .column = 28,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "f([(j := 0) for i in y], {(yield): 1 for i in x})\ndef f(x): global x\n",
    },
    .{
        .column = 4,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "f([(j := 0) for j in y], __debug__=[(yield) for i in x])\n",
    },
    .{
        .column = 5,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "f([(j := 0) for j in y], __debug__=[(yield) for i in x])\n",
    },
    .{
        .column = 4,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "f([(j := 0) for j in y], f(a=1, a=2))\n",
    },
    .{
        .column = 5,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "f([(j := 0) for j in y], f(a=1, a=2))\n",
    },
    .{
        .column = 3,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "f([i for i in a if (j := 0) for j in b], {(yield): 1 for i in x})\nnonlocal x\n",
    },
    .{
        .column = 33,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "f([i for i in a if (j := 0) for j in b], {(yield): 1 for i in x})\nnonlocal x\n",
    },
    .{ .column = 6, .first = .py39, .last = .py315, .line = 1, .source = "for *-x in y: pass\n" },
    .{ .column = 6, .first = .py39, .last = .py315, .line = 1, .source = "for *1 in y: pass\n" },
    .{
        .column = 5,
        .first = .py39,
        .last = .py313,
        .line = 1,
        .source = "for *__debug__ in y: pass\n",
    },
    .{
        .column = 6,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "for *__debug__ in y: pass\n",
    },
    .{ .column = 5, .first = .py39, .last = .py315, .line = 1, .source = "for *x.y in z: pass\n" },
    .{
        .column = 13,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "for x[q] in [(yield) for i in x]: [i for i in (k := y)]\n",
    },
    .{
        .column = 15,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "for x[q] in [(yield) for i in x]: [i for i in (k := y)]\n",
    },
    .{
        .column = 47,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "global x; x = (yield); y = [(__debug__ := 1), {(yield): 1 for i in x}]\n",
    },
    .{
        .column = 49,
        .first = .py310,
        .last = .py313,
        .line = 1,
        .source = "global x; x = (yield); y = [(__debug__ := 1), {(yield): 1 for i in x}]\n",
    },
    .{
        .column = 30,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "global x; x = (yield); y = [(__debug__ := 1), {(yield): 1 for i in x}]\n",
    },
    .{
        .column = 15,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "global x; x = [await x for y in z]\n",
    },
    .{
        .column = 5,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "if (await x):\n    x = yield\n",
    },
    .{
        .column = 4,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "if [(yield) for i in x]:\n    f(__debug__=1)\n",
    },
    .{
        .column = 6,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "if [(yield) for i in x]:\n    f(__debug__=1)\n",
    },
    .{
        .column = 0,
        .first = .py39,
        .last = .py315,
        .line = 0,
        .source =
        \\if a:
        \\    pass
        \\elif b:
        \\    pass
        \\else:
        \\    pass
        \\
        \\while a:
        \\    break
        \\else:
        \\    pass
        \\
        \\for x in y:
        \\    continue
        \\else:
        \\    pass
        \\
        \\for x, y in pairs:
        \\    pass
        \\
        \\while True:
        \\    if a:
        \\        break
        \\
        ,
    },
    .{
        .column = 6,
        .first = .py39,
        .last = .py313,
        .line = 2,
        .source = "if q:\n    (yield)\nelif q:\n    q\nelse:\n    (__debug__ := 1)\n",
    },
    .{
        .column = 6,
        .first = .py314,
        .last = .py315,
        .line = 6,
        .source = "if q:\n    (yield)\nelif q:\n    q\nelse:\n    (__debug__ := 1)\n",
    },
    .{
        .column = 2,
        .first = .py39,
        .last = .py39,
        .line = 4,
        .source =
        \\if x:
        \\    async def f():
        \\        def f(__debug__): pass
        \\[(j := 0) for j in y]
        \\
        ,
    },
    .{
        .column = 3,
        .first = .py310,
        .last = .py313,
        .line = 4,
        .source =
        \\if x:
        \\    async def f():
        \\        def f(__debug__): pass
        \\[(j := 0) for j in y]
        \\
        ,
    },
    .{
        .column = 15,
        .first = .py314,
        .last = .py315,
        .line = 3,
        .source =
        \\if x:
        \\    async def f():
        \\        def f(__debug__): pass
        \\[(j := 0) for j in y]
        \\
        ,
    },
    .{
        .column = 9,
        .first = .py39,
        .last = .py39,
        .line = 4,
        .source = "if x:\n  with a:\n    with b:\n        continue\n",
    },
    .{
        .column = 3,
        .first = .py310,
        .last = .py310,
        .line = 4,
        .source = "if x:\n  with a:\n    with b:\n        continue\n",
    },
    .{
        .column = 9,
        .first = .py311,
        .last = .py315,
        .line = 4,
        .source = "if x:\n  with a:\n    with b:\n        continue\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "import a as __debug__\n[i for i in a if (j := 0) for j in b]\n",
    },
    .{
        .column = 31,
        .first = .py310,
        .last = .py313,
        .line = 2,
        .source = "import a as __debug__\n[i for i in a if (j := 0) for j in b]\n",
    },
    .{
        .column = 8,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "import a as __debug__\n[i for i in a if (j := 0) for j in b]\n",
    },
    .{
        .column = 11,
        .first = .py39,
        .last = .py311,
        .line = 1,
        .source =
        \\import os; from __future__ import annotations
        \\def f():
        \\    x = 1
        \\    global x
        \\
        ,
    },
    .{
        .column = 5,
        .first = .py312,
        .last = .py313,
        .line = 4,
        .source =
        \\import os; from __future__ import annotations
        \\def f():
        \\    x = 1
        \\    global x
        \\
        ,
    },
    .{
        .column = 12,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source =
        \\import os; from __future__ import annotations
        \\def f():
        \\    x = 1
        \\    global x
        \\
        ,
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "lambda *a, b, a, **b: [(j := 0) for j in y]\n",
    },
    .{
        .column = 9,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "lambda *a, b, a, **b: [(j := 0) for j in y]\n",
    },
    .{
        .column = 13,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "lambda *c: [(j := 0) for j in y]\n",
    },
    .{
        .column = 14,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "lambda *c: [(j := 0) for j in y]\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "lambda a, *a, a, a, **a: (yield)\n",
    },
    .{
        .column = 15,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "lambda a, *a, a, a, **a: (yield)\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "lambda a, /, c, a, a, *a, c, b, **a: a / b\n",
    },
    .{
        .column = 17,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "lambda a, /, c, a, a, *a, c, b, **a: a / b\n",
    },
    .{ .column = 1, .first = .py39, .last = .py39, .line = 1, .source = "lambda a, a: 0\n" },
    .{ .column = 11, .first = .py310, .last = .py315, .line = 1, .source = "lambda a, a: 0\n" },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "lambda a, a: 0\ndef f(x): nonlocal x\nnonlocal x\n",
    },
    .{
        .column = 11,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "lambda a, a: 0\ndef f(x): nonlocal x\nnonlocal x\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "lambda a, b, a, *, b: a / b\n",
    },
    .{
        .column = 14,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "lambda a, b, a, *, b: a / b\n",
    },
    .{
        .column = 11,
        .first = .py39,
        .last = .py313,
        .line = 1,
        .source = "lambda a=(yield), *, b=f(__debug__=1): q\n",
    },
    .{
        .column = 26,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "lambda a=(yield), *, b=f(__debug__=1): q\n",
    },
    .{
        .column = 19,
        .first = .py39,
        .last = .py313,
        .line = 1,
        .source = "lambda a=q, *, b=(yield): (await x)\n",
    },
    .{
        .column = 28,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "lambda a=q, *, b=(yield): (await x)\n",
    },
    .{ .column = 0, .first = .py39, .last = .py315, .line = 0, .source = "lambda b, /: a / b\n" },
    .{
        .column = 18,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "lambda b, c, a: [(j := 0) for j in y]\n",
    },
    .{
        .column = 19,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "lambda b, c, a: [(j := 0) for j in y]\n",
    },
    .{ .column = 1, .first = .py39, .last = .py39, .line = 1, .source = "lambda c, *b, c: 0\n" },
    .{ .column = 15, .first = .py310, .last = .py315, .line = 1, .source = "lambda c, *b, c: 0\n" },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "lambda c, c, /, c, b, **a: (yield)\n",
    },
    .{
        .column = 11,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "lambda c, c, /, c, b, **a: (yield)\n",
    },
    .{
        .column = 24,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "match (__debug__ := 1):\n    case \"s\":\n        f(a=1, a=2)\n",
    },
    .{
        .column = 8,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "match (__debug__ := 1):\n    case \"s\":\n        f(a=1, a=2)\n",
    },
    .{ .column = 16, .first = .py39, .last = .py315, .line = 1, .source = "match (x) + 1: pass\n" },
    .{ .column = 15, .first = .py39, .last = .py315, .line = 1, .source = "match (x)(y): pass\n" },
    .{ .column = 12, .first = .py39, .last = .py315, .line = 1, .source = "match (x): pass\n" },
    .{ .column = 15, .first = .py39, .last = .py315, .line = 1, .source = "match (x, y): pass\n" },
    .{
        .column = 8,
        .first = .py39,
        .last = .py313,
        .line = 1,
        .source = "match (yield):\n    case (b):\n        (__debug__ := 1)\n",
    },
    .{
        .column = 10,
        .first = .py314,
        .last = .py315,
        .line = 3,
        .source = "match (yield):\n    case (b):\n        (__debug__ := 1)\n",
    },
    .{
        .column = 8,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "match (yield):\n    case None if q:\n        q\n",
    },
    .{
        .column = 8,
        .first = .py39,
        .last = .py313,
        .line = 1,
        .source = "match (yield):\n    case [*b, \"s\"]:\n        (__debug__ := 1)\n",
    },
    .{
        .column = 10,
        .first = .py314,
        .last = .py315,
        .line = 3,
        .source = "match (yield):\n    case [*b, \"s\"]:\n        (__debug__ := 1)\n",
    },
    .{
        .column = 8,
        .first = .py39,
        .last = .py313,
        .line = 1,
        .source = "match (yield):\n    case c if q:\n        (__debug__ := 1)\n",
    },
    .{
        .column = 10,
        .first = .py314,
        .last = .py315,
        .line = 3,
        .source = "match (yield):\n    case c if q:\n        (__debug__ := 1)\n",
    },
    .{ .column = 8, .first = .py39, .last = .py39, .line = 1, .source = "match (yield): pass\n" },
    .{
        .column = 16,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "match (yield): pass\n",
    },
    .{ .column = 11, .first = .py39, .last = .py315, .line = 1, .source = "match +x: pass\n" },
    .{ .column = 15, .first = .py39, .last = .py315, .line = 1, .source = "match -x + 1: pass\n" },
    .{ .column = 11, .first = .py39, .last = .py315, .line = 1, .source = "match -x: pass\n" },
    .{ .column = 12, .first = .py39, .last = .py315, .line = 1, .source = "match [x]: pass\n" },
    .{
        .column = 7,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "match f(a=1, a=2):\n    case [*b, *a] if q:\n        q\n",
    },
    .{
        .column = 14,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "match f(a=1, a=2):\n    case [*b, *a] if q:\n        q\n",
    },
    .{
        .column = 7,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "match q:\n    case \"s\" if q:\n        (__debug__ := 1)\n",
    },
    .{
        .column = 10,
        .first = .py310,
        .last = .py315,
        .line = 3,
        .source = "match q:\n    case \"s\" if q:\n        (__debug__ := 1)\n",
    },
    .{
        .column = 7,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "match q:\n    case (_ | C(c, c) as b) if q:\n        q\n",
    },
    .{
        .column = 11,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "match q:\n    case (_ | C(c, c) as b) if q:\n        q\n",
    },
    .{
        .column = 7,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "match q:\n    case b if q:\n        q\n",
    },
    .{
        .column = 0,
        .first = .py310,
        .last = .py315,
        .line = 0,
        .source = "match q:\n    case b if q:\n        q\n",
    },
    .{
        .column = 7,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "match q:\n    case b:\n        q\n    case b if q:\n        (yield)\n",
    },
    .{
        .column = 10,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "match q:\n    case b:\n        q\n    case b if q:\n        (yield)\n",
    },
    .{
        .column = 7,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "match q:\n    case c:\n        q\n",
    },
    .{
        .column = 0,
        .first = .py310,
        .last = .py315,
        .line = 0,
        .source = "match q:\n    case c:\n        q\n",
    },
    .{ .column = 7, .first = .py39, .last = .py39, .line = 1, .source = "match x: pass\n" },
    .{ .column = 10, .first = .py310, .last = .py315, .line = 1, .source = "match x: pass\n" },
    .{ .column = 7, .first = .py39, .last = .py39, .line = 1, .source = "match ~x: pass\n" },
    .{ .column = 11, .first = .py310, .last = .py315, .line = 1, .source = "match ~x: pass\n" },
    .{
        .column = 2,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "nonlocal x\n[(j := 0) for j in y]\n",
    },
    .{
        .column = 3,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "nonlocal x\n[(j := 0) for j in y]\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "nonlocal x\ndef f(a, a): pass\n",
    },
    .{
        .column = 10,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "nonlocal x\ndef f(a, a): pass\n",
    },
    .{
        .column = 1,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "nonlocal y\nnonlocal x\ndef f():\n    global x\n",
    },
    .{
        .column = 6,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "q + (await x) * (lambda: [await x for y in z])\n",
    },
    .{
        .column = 4,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "q((await x), *q, k=f(a=1, a=2), **q)\n",
    },
    .{
        .column = 4,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "q([(j := 0) for j in y], *[(yield) for i in x], k=q, **q)\n",
    },
    .{
        .column = 5,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "q([(j := 0) for j in y], *[(yield) for i in x], k=q, **q)\n",
    },
    .{
        .column = 4,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "q([(j := 0) for j in y], *q, k=q, **(lambda a, a: 0))\n",
    },
    .{
        .column = 5,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "q([(j := 0) for j in y], *q, k=q, **(lambda a, a: 0))\n",
    },
    .{
        .column = 8,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "q(q, *(lambda a, a: 0), k=[(yield) for i in x], **q)\n",
    },
    .{
        .column = 18,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "q(q, *(lambda a, a: 0), k=[(yield) for i in x], **q)\n",
    },
    .{
        .column = 8,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "q(q, *[(j := 0) for j in y], k=q, **[(yield) for i in x])\n",
    },
    .{
        .column = 9,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "q(q, *[(j := 0) for j in y], k=q, **[(yield) for i in x])\n",
    },
    .{
        .column = 4,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "q[[(j := 0) for j in y]:[(yield) for i in x]:q]\n",
    },
    .{
        .column = 5,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "q[[(j := 0) for j in y]:[(yield) for i in x]:q]\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py315,
        .line = 2,
        .source = "raise\nreturn (yield)\n",
    },
    .{
        .column = 1,
        .first = .py313,
        .last = .py315,
        .line = 1,
        .source = "return\nclass C:\n    type A = [x for x in y]\n",
    },
    .{
        .column = 14,
        .first = .py312,
        .last = .py312,
        .line = 3,
        .source = "return\nclass C:\n    type A = [x for x in y]\n",
    },
    .{
        .column = 1,
        .first = .py313,
        .last = .py315,
        .line = 1,
        .source = "return\nclass C:\n    type A = lambda: 1\n",
    },
    .{
        .column = 14,
        .first = .py312,
        .last = .py312,
        .line = 3,
        .source = "return\nclass C:\n    type A = lambda: 1\n",
    },
    .{ .column = 1, .first = .py39, .last = .py315, .line = 1, .source = "return (yield)\n" },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 3,
        .source = "return (yield)\nx: (__debug__ := 1) = 1\nlambda a, a: 1\n",
    },
    .{
        .column = 11,
        .first = .py310,
        .last = .py313,
        .line = 3,
        .source = "return (yield)\nx: (__debug__ := 1) = 1\nlambda a, a: 1\n",
    },
    .{
        .column = 5,
        .first = .py314,
        .last = .py315,
        .line = 2,
        .source = "return (yield)\nx: (__debug__ := 1) = 1\nlambda a, a: 1\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "return 1\nfrom os import *\ny = x\n",
    },
    .{
        .column = 7,
        .first = .py39,
        .last = .py310,
        .line = 2,
        .source = "try:\n   break\nfinally:\n   if q:\n      zz\n",
    },
    .{
        .column = 4,
        .first = .py311,
        .last = .py315,
        .line = 2,
        .source = "try:\n   break\nfinally:\n   if q:\n      zz\n",
    },
    .{
        .column = 7,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "try:\n   break\nfinally:\n   with q:\n      zz\n",
    },
    .{
        .column = 4,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "try:\n   break\nfinally:\n   with q:\n      zz\n",
    },
    .{
        .column = 4,
        .first = .py39,
        .last = .py315,
        .line = 4,
        .source = "try:\n  a\nexcept b:\n   break\n",
    },
    .{
        .column = 3,
        .first = .py311,
        .last = .py315,
        .line = 2,
        .source = "try:\n  break\nfinally:\n        z = 1\n        yy\n",
    },
    .{
        .column = 9,
        .first = .py39,
        .last = .py310,
        .line = 3,
        .source = "try:\n  with a:\n     break\nfinally:\n        y\n",
    },
    .{
        .column = 6,
        .first = .py311,
        .last = .py315,
        .line = 3,
        .source = "try:\n  with a:\n     break\nfinally:\n        y\n",
    },
    .{
        .column = 9,
        .first = .py39,
        .last = .py315,
        .line = 3,
        .source = "try:\n pass\nfinally:\n",
    },
    .{
        .column = 5,
        .first = .py39,
        .last = .py39,
        .line = 5,
        .source = "while a:\n    global y\nx = yield\nclass C:\n    def f(a, a): pass\n",
    },
    .{
        .column = 14,
        .first = .py310,
        .last = .py315,
        .line = 5,
        .source = "while a:\n    global y\nx = yield\nclass C:\n    def f(a, a): pass\n",
    },
    .{
        .column = 7,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "with (lambda a, a: 0) as x[q]: [(yield) for i in x]\n",
    },
    .{
        .column = 17,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "with (lambda a, a: 0) as x[q]: [(yield) for i in x]\n",
    },
    .{
        .column = 12,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "with a as (*1): pass\n",
    },
    .{
        .column = 12,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "with a as (*f()): pass\n",
    },
    .{ .column = 12, .first = .py39, .last = .py315, .line = 1, .source = "with a as *-x: pass\n" },
    .{
        .column = 13,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "with a as *1, b: pass\n",
    },
    .{ .column = 13, .first = .py39, .last = .py315, .line = 1, .source = "with a as *1: pass\n" },
    .{
        .column = 16,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "with a as *None: pass\n",
    },
    .{
        .column = 11,
        .first = .py39,
        .last = .py313,
        .line = 1,
        .source = "with a as *__debug__: pass\n",
    },
    .{
        .column = 12,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "with a as *__debug__: pass\n",
    },
    .{
        .column = 15,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "with a as *f(): pass\n",
    },
    .{
        .column = 9,
        .first = .py39,
        .last = .py315,
        .line = 3,
        .source = "with a:\n    class C:\n        break\n",
    },
    .{
        .column = 10,
        .first = .py39,
        .last = .py315,
        .line = 2,
        .source = "with a:\n    x += yield\n",
    },
    .{
        .column = 7,
        .first = .py39,
        .last = .py39,
        .line = 3,
        .source = "with a:\n  if x:\n      break\n  else:\n      pass\n",
    },
    .{
        .column = 1,
        .first = .py310,
        .last = .py310,
        .line = 3,
        .source = "with a:\n  if x:\n      break\n  else:\n      pass\n",
    },
    .{
        .column = 7,
        .first = .py311,
        .last = .py315,
        .line = 3,
        .source = "with a:\n  if x:\n      break\n  else:\n      pass\n",
    },
    .{
        .column = 9,
        .first = .py39,
        .last = .py39,
        .line = 3,
        .source = "with a:\n  try:\n     break\n  finally:\n        y\n",
    },
    .{
        .column = 1,
        .first = .py310,
        .last = .py310,
        .line = 3,
        .source = "with a:\n  try:\n     break\n  finally:\n        y\n",
    },
    .{
        .column = 6,
        .first = .py311,
        .last = .py315,
        .line = 3,
        .source = "with a:\n  try:\n     break\n  finally:\n        y\n",
    },
    .{ .column = 9, .first = .py39, .last = .py39, .line = 1, .source = "with a: break\n" },
    .{ .column = 1, .first = .py310, .last = .py310, .line = 1, .source = "with a: break\n" },
    .{ .column = 9, .first = .py311, .last = .py315, .line = 1, .source = "with a: break\n" },
    .{
        .column = 1,
        .first = .py39,
        .last = .py315,
        .line = 2,
        .source = "x += yield\nglobal x; x = lambda: (yield)\n",
    },
    .{
        .column = 6,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "x = *[(yield) for i in x], (lambda a, a: 0)\n",
    },
    .{
        .column = 8,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "x = *[(yield) for i in x], (lambda a, a: 0)\n",
    },
    .{ .column = 0, .first = .py39, .last = .py315, .line = 0, .source = "x = 1\n" },
    .{
        .column = 7,
        .first = .py39,
        .last = .py311,
        .line = 1,
        .source = "x = 1; from __future__ import annotations\ndef f(a, a): pass\n",
    },
    .{
        .column = 10,
        .first = .py312,
        .last = .py313,
        .line = 2,
        .source = "x = 1; from __future__ import annotations\ndef f(a, a): pass\n",
    },
    .{
        .column = 8,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "x = 1; from __future__ import annotations\ndef f(a, a): pass\n",
    },
    .{
        .column = 7,
        .first = .py39,
        .last = .py311,
        .line = 1,
        .source = "x = 1; from __future__ import annotations\nnonlocal y\n",
    },
    .{
        .column = 1,
        .first = .py312,
        .last = .py313,
        .line = 2,
        .source = "x = 1; from __future__ import annotations\nnonlocal y\n",
    },
    .{
        .column = 8,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "x = 1; from __future__ import annotations\nnonlocal y\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py313,
        .line = 2,
        .source = "x = [x async for x in y]\nnonlocal y\ndef f(x):\n    continue\n",
    },
    .{
        .column = 5,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "x = [x async for x in y]\nnonlocal y\ndef f(x):\n    continue\n",
    },
    .{
        .column = 29,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "x = [x async for x in y] if [i for i in x if (yield)] else 0\n",
    },
    .{
        .column = 47,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "x = [x async for x in y] if [i for i in x if (yield)] else 0\n",
    },
    .{
        .column = 19,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source =
        \\x = f(x for x in (yield))
        \\f(x, [(j := 0) for i in y]); x[lambda: (yield)] = y
        \\
        ,
    },
    .{ .column = 0, .first = .py39, .last = .py315, .line = 0, .source = "x = lambda: (yield)\n" },
    .{
        .column = 7,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "x = yield\ndel x[((yield) for i in x)]\n",
    },
    .{
        .column = 9,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "x = yield\ndel x[((yield) for i in x)]\n",
    },
    .{
        .column = 5,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "x: [(j := 0) for j in y]\n",
    },
    .{
        .column = 6,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "x: [(j := 0) for j in y]\n",
    },
    .{
        .column = 28,
        .first = .py39,
        .last = .py313,
        .line = 1,
        .source = "x: [await x for y in z] = (__debug__ := 1)\n",
    },
    .{
        .column = 4,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "x: [await x for y in z] = (__debug__ := 1)\n",
    },
    .{
        .column = 11,
        .first = .py39,
        .last = .py315,
        .line = 1,
        .source = "x: [i for *i in x] = 1\n",
    },
    .{
        .column = 4,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "x: [y for y[(c := a)] in b]\n",
    },
    .{
        .column = 14,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "x: [y for y[(c := a)] in b]\n",
    },
    .{
        .column = 4,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "x: lambda a, a: 1 = 1\n[[await a for b in c] for d in e]\n",
    },
    .{
        .column = 14,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "x: lambda a, a: 1 = 1\n[[await a for b in c] for d in e]\n",
    },
    .{
        .column = 4,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "x[(lambda a, a: 0)] = [(yield) for i in x]\n",
    },
    .{
        .column = 14,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "x[(lambda a, a: 0)] = [(yield) for i in x]\n",
    },
    .{
        .column = 4,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "x[[(i := 0) for i in y for i in z]] = y\n",
    },
    .{
        .column = 5,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "x[[(i := 0) for i in y for i in z]] = y\n",
    },
    .{
        .column = 3,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "x[[(yield) for i in x]]: [(j := 0) for j in y] = 1\n",
    },
    .{
        .column = 5,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "x[[(yield) for i in x]]: [(j := 0) for j in y] = 1\n",
    },
    .{
        .column = 6,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "y = [[(yield) for i in x], [(i := 0) for i in y for i in z]]\nbreak\n",
    },
    .{
        .column = 8,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "y = [[(yield) for i in x], [(i := 0) for i in y for i in z]]\nbreak\n",
    },
    .{
        .column = 6,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "y = [[y for y[(c := a)] in b], [await x for y in z]]\n",
    },
    .{
        .column = 16,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "y = [[y for y[(c := a)] in b], [await x for y in z]]\n",
    },
    .{
        .column = 6,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "y = [{(yield): 1 for i in x}, [(yield) for i in x]]\n",
    },
    .{
        .column = 8,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "y = [{(yield): 1 for i in x}, [(yield) for i in x]]\n",
    },
    .{
        .column = 6,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "y = x\nwith [i for i in x if (yield)] as b:\n    x: (yield) = 1\n",
    },
    .{
        .column = 24,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "y = x\nwith [i for i in x if (yield)] as b:\n    x: (yield) = 1\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 2,
        .source = "yield 2\n[(yield) for i in x]\n",
    },
    .{
        .column = 3,
        .first = .py310,
        .last = .py315,
        .line = 2,
        .source = "yield 2\n[(yield) for i in x]\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py313,
        .line = 1,
        .source = "yield 2\nclass __debug__: pass\n",
    },
    .{
        .column = 1,
        .first = .py314,
        .last = .py315,
        .line = 2,
        .source = "yield 2\nclass __debug__: pass\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "{(yield) for x[(__debug__ := 1)] in q}\n",
    },
    .{
        .column = 17,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "{(yield) for x[(__debug__ := 1)] in q}\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "{(yield): 1 for i in x}\nf(f(a=1, a=2), (__debug__ := 1))\n",
    },
    .{
        .column = 3,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "{(yield): 1 for i in x}\nf(f(a=1, a=2), (__debug__ := 1))\n",
    },
    .{
        .column = 27,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "{**[(j := 0) for j in y], [(yield) for i in x]: q}\n",
    },
    .{
        .column = 29,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "{**[(j := 0) for j in y], [(yield) for i in x]: q}\n",
    },
    .{
        .column = 37,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "{[i for i in (k := y)] for x[q] in (lambda a, a: 0)}\n",
    },
    .{
        .column = 47,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "{[i for i in (k := y)] for x[q] in (lambda a, a: 0)}\n",
    },
    .{
        .column = 26,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "{[i for i in (k := y)]: (lambda a, a: 0) for a in q if q}\n",
    },
    .{
        .column = 36,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "{[i for i in (k := y)]: (lambda a, a: 0) for a in q if q}\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "{q: (await x) for a in q if (yield)}\n",
    },
    .{
        .column = 30,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "{q: (await x) for a in q if (yield)}\n",
    },
    .{
        .column = 1,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "{q: (yield) for a in q if (lambda: [await x for y in z])}\n",
    },
    .{
        .column = 6,
        .first = .py310,
        .last = .py313,
        .line = 1,
        .source = "{q: (yield) for a in q if (lambda: [await x for y in z])}\n",
    },
    .{
        .column = 36,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "{q: (yield) for a in q if (lambda: [await x for y in z])}\n",
    },
    .{
        .column = 41,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "{q: [(yield) for i in x] for a in q if (lambda a, a: 0)}\n",
    },
    .{
        .column = 51,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "{q: [(yield) for i in x] for a in q if (lambda a, a: 0)}\n",
    },
    .{
        .column = 16,
        .first = .py39,
        .last = .py39,
        .line = 1,
        .source = "{q: q for a in [(yield) for i in x] if [(j := 0) for j in y]}\n",
    },
    .{
        .column = 18,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "{q: q for a in [(yield) for i in x] if [(j := 0) for j in y]}\n",
    },
    .{
        .column = 32,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "def f(a=2 * 3, b: [i for i in (j := 0)] = 1, *c: [i for i in (j := 0)]): pass\n",
    },
    .{
        .column = 42,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source =
        \\def f(a=lambda *d, e: 1, b: [i for i in (j := 0)] = 1, **c: [i for i in (j := 0)]): pass
        \\
        ,
    },
    .{
        .column = 62,
        .first = .py311,
        .last = .py315,
        .line = 1,
        .source = "def f(*a: *(1,), b: [i for i in (j := 0)], **c: [i for i in (j := 0)]): pass\n",
    },
    .{
        .column = 30,
        .first = .py310,
        .last = .py313,
        .line = 1,
        .source = "def f(a: (yield) = 1, /, b: (yield) = 4 / 2): pass\n",
    },
    .{
        .column = 11,
        .first = .py314,
        .last = .py315,
        .line = 1,
        .source = "def f(a: (yield) = 1, /, b: (yield) = 4 / 2): pass\n",
    },
    .{
        .column = 36,
        .first = .py310,
        .last = .py315,
        .line = 1,
        .source = "lambda a=lambda c, *, d: 1, *a, b, b: 1\n",
    },
};

test "the first of several errors is the one cpython 3.9 through 3.15 raises first" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    var mismatches: u32 = 0;

    for (cases) |case| {
        assert(case.last.at_least(case.first));

        const wanted = offset_of(&case);

        for ([_]PythonVersion{ case.first, case.last }) |version| {
            const found: ?u32 = switch (try fixture.reconciled_offset(case.source, version)) {
                .offset => |offset| offset,
                .ok => null,
            };

            if (found == wanted) continue;

            mismatches += 1;

            std.debug.print("MISMATCH {t} {f}: expected {any}, actual {any}\n", .{
                version,
                std.zig.fmtString(case.source),
                wanted,
                found,
            });
        }
    }

    try std.testing.expectEqual(0, mismatches);
}

fn offset_of(case: *const Case) ?u32 {
    assert(case.source.len > 0);
    assert((case.line == 0) == (case.column == 0));

    if (case.line == 0) return null;

    var line: u32 = 1;
    var start: u32 = 0;

    for (case.source, 0..) |byte, index| {
        if (line == case.line) break;

        const is_pair = byte == '\r' and index + 1 < case.source.len and
            case.source[index + 1] == '\n';
        const is_break = byte == '\n' or (byte == '\r' and !is_pair);
        if (!is_break) continue;

        line += 1;
        start = @intCast(index + 1);
    }

    assert(line == case.line);

    const offset = start + case.column - 1;

    assert(offset <= case.source.len);

    return offset;
}

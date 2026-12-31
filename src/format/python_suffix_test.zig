const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a slice behind a held comment breaks the bracket it stands in" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (not  # n\n a + b[c:d])\n",
            .wanted = "x = (\n    not a  # n\n    + b[c:d]\n)\n",
        },
        .{
            .source = "x = (not  # n\n a(e) + b[c:d])\n",
            .wanted = "x = (\n    not a(e)  # n\n    + b[c:d]\n)\n",
        },
        .{
            .source = "x = (not  # n\n b[c:d] + a(e))\n",
            .wanted = "x = (\n    not b[  # n\n        c:d\n    ]\n    + a(e)\n)\n",
        },
        .{
            .source = "x = (not  # n\n b[c:d] + a)\n",
            .wanted = "x = (\n    not b[  # n\n        c:d\n    ]\n    + a\n)\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in a + b[c:d]:\n    pass\n",
            .wanted = "for [a, b] in (  # n\n    a + b[c:d]\n):\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in a(e) + b[c:d]:\n    pass\n",
            .wanted = "for [a, b] in (  # n\n    a(e) + b[c:d]\n):\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in b[c:d]:\n    pass\n",
            .wanted = "for [a, b] in b[  # n\n    c:d\n]:\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in b(e)[c:d]:\n    pass\n",
            .wanted = "for [a, b] in b(  # n\n    e\n)[c:d]:\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in b.e[c:d].f:\n    pass\n",
            .wanted = "for [a, b] in b.e[  # n\n    c:d\n].f:\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in f(b[c:d]):\n    pass\n",
            .wanted = "for [a, b] in f(  # n\n    b[c:d]\n):\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in [b[c:d], e]:\n    pass\n",
            .wanted = "for [a, b] in [  # n\n    b[c:d],\n    e,\n]:\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in b[c:]:\n    pass\n",
            .wanted = "for [a, b] in b[  # n\n    c:\n]:\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in b[:c]:\n    pass\n",
            .wanted = "for [a, b] in b[  # n\n    :c\n]:\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in b[::c]:\n    pass\n",
            .wanted = "for [a, b] in b[::c]:  # n\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in b[::]:\n    pass\n",
            .wanted = "for [a, b] in b[::]:  # n\n    pass\n",
        },
        .{
            .source = "assert ([a, b]  # n\n), b[c:d]\n",
            .wanted = "assert [a, b], (  # n\n    b[c:d]\n)\n",
        },
        .{
            .source = "assert ([a, b]  # n\n), (b[c:d], e)\n",
            .wanted = "assert [a, b], (  # n\n    b[c:d],\n    e,\n)\n",
        },
        .{
            .source = "assert ([a, b]  # n\n), lambda: b[c:d]\n",
            .wanted = "assert [a, b], (  # n\n    lambda: b[c:d]\n)\n",
        },
        .{
            .source = "x = f(not  # n\n b[c:d] + a)\n",
            .wanted = "x = f(\n    not b[  # n\n        c:d\n    ]\n    + a\n)\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in b[c:d] if e else f:\n    pass\n",
            .wanted = "for [a, b] in (  # n\n    b[c:d] if e else f\n):\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in f(a=b[c:d], e=f):\n    pass\n",
            .wanted = "for [a, b] in f(  # n\n    a=b[c:d], e=f\n):\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in f(a)(b)[c:d]:\n    pass\n",
            .wanted = "for [a, b] in f(  # n\n    a\n)(b)[c:d]:\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in f()[c:d]:\n    pass\n",
            .wanted = "for [a, b] in f()[  # n\n    c:d\n]:\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in f(x).g(y).h[c:d]:\n    pass\n",
            .wanted = "for [a, b] in (  # n\n    f(x).g(y).h[c:d]\n):\n    pass\n",
        },
        .{
            .source = "x[(not  # n\n b[c:d])] = 1\n",
            .wanted = "x[\n    (\n        not b[  # n\n            c:d\n        ]\n    )\n] = 1\n",
        },
        .{
            .source = "x = (not  # n\n a and b[c:d])\n",
            .wanted = "x = (\n    not a  # n\n    and b[c:d]\n)\n",
        },
        .{
            .source = "x = (not  # n\n b[c:d].e(f).g(h))\n",
            .wanted = "x = (\n    not b[  # n\n        c:d\n    ]\n    .e(f)\n    .g(h)\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment behind a unary operator ends the line of its operand" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "with (not a  # n\n):\n    pass\n",
            .wanted = "with (\n    not a  # n\n):\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    a):\n    pass\n",
            .wanted = "with not a:  # n\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    a(b)):\n    pass\n",
            .wanted = "with not a(b):  # n\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    a(b)[c]):\n    pass\n",
            .wanted = "with not a(b)[c]:  # n\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    a(b)[c:d]):\n    pass\n",
            .wanted = "with not a(  # n\n    b\n)[c:d]:\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    a[c:d](b)):\n    pass\n",
            .wanted = "with not a[  # n\n    c:d\n](b):\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    a + b):\n    pass\n",
            .wanted = "with (\n    not a + b  # n\n):\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    a(b), c):\n    pass\n",
            .wanted = "with (\n    not a(b),  # n\n    c,\n):\n    pass\n",
        },
        .{
            .source = "if (not  # n\n    a(b)[c:d]):\n    pass\n",
            .wanted = "if not a(  # n\n    b\n)[c:d]:\n    pass\n",
        },
        .{
            .source = "for x in (not  # n\n    a(b)[c:d]):\n    pass\n",
            .wanted = "for x in not a(  # n\n    b\n)[c:d]:\n    pass\n",
        },
        .{
            .source = "def f():\n    return (not  # n\n    a(b)[c:d])\n",
            .wanted = "def f():\n    return not a(  # n\n        b\n    )[c:d]\n",
        },
        .{
            .source = "assert (not  # n\n    a(b)[c:d])\n",
            .wanted = "assert not a(  # n\n    b\n)[c:d]\n",
        },
        .{
            .source = "match a:\n    case b if (not  # n\n    a(b)[c:d]):\n        pass\n",
            .wanted = "match a:\n    case b if (\n        not a(b)[  # n\n            c:d\n     " ++
                "   ]\n    ):\n        pass\n",
        },
        .{
            .source = "raise (not  # n\n    a(b)[c:d])\n",
            .wanted = "raise (\n    not a(b)[  # n\n        c:d\n    ]\n)\n",
        },
        .{
            .source = "try:\n    pass\nexcept (not  # n\n    a(b)[c:d]):\n    pass\n",
            .wanted = "try:\n    pass\nexcept not a(  # n\n    b\n)[c:d]:\n    pass\n",
        },
        .{
            .source = "x = y = (not  # n\n    a(b)[c:d])\n",
            .wanted = "x = y = not a(  # n\n    b\n)[c:d]\n",
        },
        .{
            .source = "x: int = (not  # n\n    a(b)[c:d])\n",
            .wanted = "x: int = not a(  # n\n    b\n)[c:d]\n",
        },
        .{
            .source = "x += (not  # n\n    a(b)[c:d])\n",
            .wanted = "x += not a(  # n\n    b\n)[c:d]\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    a(b)[c:d]):\n    pass\n",
            .wanted = "def f(\n    x,\n) -> not a(  # n\n    b\n)[c:d]:\n    pass\n",
        },
        .{
            .source = "async def f():\n    await (not  # n\n        a(b)[c:d])\n",
            .wanted = "async def f():\n    await (\n        not a(b)[  # n\n            c:d\n   " ++
                "     ]\n    )\n",
        },
        .{
            .source = "def f():\n    x = yield (not  # n\n        a(b)[c:d])\n",
            .wanted = "def f():\n    x = yield (\n        not a(b)[  # n\n            c:d\n     " ++
                "   ]\n    )\n",
        },
        .{
            .source = "with (not  # n\n    (a)):\n    pass\n",
            .wanted = "with not (a):  # n\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    (a + b)):\n    pass\n",
            .wanted = "with not (a + b):  # n\n    pass\n",
        },
        .{
            .source = "with (  # m\n    not  # n\n    a):\n    pass\n",
            .wanted = "with (  # m\n    not a  # n\n):\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    a  # m\n):\n    pass\n",
            .wanted = "with (\n    not a  # n  # m\n):\n    pass\n",
        },
        .{
            .source = "with (not not  # n\n    a):\n    pass\n",
            .wanted = "with (\n    not not a  # n\n):\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    not  # m\n    a):\n    pass\n",
            .wanted = "with (\n    not not a  # n  # m\n):\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    not a):\n    pass\n",
            .wanted = "with not not a:  # n\n    pass\n",
        },
        .{
            .source = "with (f(-  # n\n    b)):\n    pass\n",
            .wanted = "with f(\n    -b  # n\n):\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    # m\n    a):\n    pass\n",
            .wanted = "with (\n    not  # n\n    # m\n    a\n):\n    pass\n",
        },
        .{
            .source = "async def f():\n    with (not  # n\n        await a):\n        pass\n",
            .wanted = "async def f():\n    with not await a:  # n\n        pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment behind a unary operator inside brackets and headers" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (not  # n\n    b[c:d](  # m\n    e))\n",
            .wanted = "x = not b[  # n\n    c:d\n](  # m\n    e\n)\n",
        },
        .{
            .source = "x = (not  # n\n    b[c:d](e,))\n",
            .wanted = "x = not b[  # n\n    c:d\n](\n    e,\n)\n",
        },
        .{
            .source = "x = (not  # n\n    b[c:d](e,)[f:g])\n",
            .wanted = "x = not b[  # n\n    c:d\n](\n    e,\n)[f:g]\n",
        },
        .{
            .source = "x = (not  # n\n    b[c:d][  # m\n    e:f])\n",
            .wanted = "x = (\n    not b[  # n\n        c:d\n    ][  # m\n        e:f\n    ]\n)\n",
        },
        .{
            .source = "x = (not  # n\n    b(c)(  # m\n    e))\n",
            .wanted = "x = not b(c)(  # n  # m\n    e\n)\n",
        },
        .{
            .source = "x = f(**(not  # n\n    b))\n",
            .wanted = "x = f(\n    **(\n        not b  # n\n    )\n)\n",
        },
        .{ .source = "x = a[b, -  # n\n    c]\n", .wanted = "x = a[\n    b,\n    -c,  # n\n]\n" },
        .{ .source = "x = a[-  # n\n    b, c]\n", .wanted = "x = a[\n    -b,  # n\n    c,\n]\n" },
        .{
            .source = "x = (-  # n\n    a).b(c).d(e).f(g)\n",
            .wanted = "x = (\n    (\n        -a  # n\n    )\n    .b(c)\n    .d(e)\n    .f(g)\n)\n",
        },
        .{
            .source = "raise a from (not  # n\n    b)\n",
            .wanted = "raise a from (\n    not b  # n\n)\n",
        },
        .{
            .source = "x = (not  # n\n    a.b  # m\n    .c)\n",
            .wanted = "x = not a.b.c  # n  # m\n",
        },
        .{
            .source = "x = (not  # n\n    a(  # m\n    b))\n",
            .wanted = "x = not a(  # n  # m\n    b\n)\n",
        },
        .{
            .source = "x = (-  # n\n    a -  # m\n    b)\n",
            .wanted = "x = (\n    -a  # n  # m\n    - b\n)\n",
        },
        .{
            .source = "x = (-  # n\n    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' 'b" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb')\n",
            .wanted = "x = (\n    -\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"  # n" ++
                "\n    \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n)\n",
        },
        .{
            .source = "x = f(-  # n\n    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb), c)\n",
            .wanted = "x = f(\n    -aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(  # " ++
                "n\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    ),\n    c,\n)\n",
        },
        .{
            .source = "x = [-  # n\n    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb), c]\n",
            .wanted = "x = [\n    -aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(  # n" ++
                "\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    ),\n    c,\n]\n",
        },
        .{
            .source = "x = {a: -  # n\n    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aa(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb), c: d}\n",
            .wanted = "x = {\n    a: -aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(  " ++
                "# n\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    ),\n    c: d,\n}\n",
        },
        .{
            .source = "x = a and (-  # n\n    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)) and c\n",
            .wanted = "x = (\n    a\n    and (\n        -aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaa(  # n\n            bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n   " ++
                "     )\n    )\n    and c\n)\n",
        },
        .{
            .source = "x = (-  # n\n    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)) + c\n",
            .wanted = "x = (\n    -aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(  # n" ++
                "\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    )\n) + c\n",
        },
        .{
            .source = "x = lambda: (-  # n\n    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaa(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb))\n",
            .wanted = "x = lambda: (\n    -aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aa(  # n\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    )\n)\n",
        },
        .{
            .source = "x = [-  # n\n    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb) for a in b]\n",
            .wanted = "x = [\n    -aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(  # n" ++
                "\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    )\n    for a in b\n]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment behind a unary operator in an except clause or a return annotation" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "try:\n    pass\nexcept a(b)[c:  # n\n    d]:\n    pass\n",
            .wanted = "try:\n    pass\nexcept a(b)[\n    c:  # n\n    d\n]:\n    pass\n",
        },
        .{
            .source = "try:\n    pass\nexcept (not  # n\n    a(b)[c:d]) as e:\n    pass\n",
            .wanted = "try:\n    pass\nexcept not a(  # n\n    b\n)[c:d] as e:\n    pass\n",
        },
        .{
            .source = "try:\n    pass\nexcept (a, not  # n\n    b):\n    pass\n",
            .wanted = "try:\n    pass\nexcept (\n    a,\n    not b,  # n\n):\n    pass\n",
        },
        .{
            .source = "try:\n    pass\nexcept* (not  # n\n    a(b)[c:d]):\n    pass\n",
            .wanted = "try:\n    pass\nexcept* not a(  # n\n    b\n)[c:d]:\n    pass\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    a(b)):\n    pass\n",
            .wanted = "def f(x) -> not a(b):  # n\n    pass\n",
        },
        .{
            .source = "def f(x) -> a(b)[b:  # n\n    c]:\n    pass\n",
            .wanted = "def f(\n    x,\n) -> a(b)[\n    b:  # n\n    c\n]:\n    pass\n",
        },
        .{
            .source = "def f(x) -> (-  # n\n    1):\n    pass\n",
            .wanted = "def f(x) -> -1:  # n\n    pass\n",
        },
        .{
            .source = "def f(x,) -> (not  # n\n    c):\n    pass\n",
            .wanted = "def f(\n    x,\n) -> not c:  # n\n    pass\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    c): ...\n",
            .wanted = "def f(x) -> not c: ...  # n\n",
        },
        .{
            .source = "def f(x) -> (await  # n\n    c):\n    pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    await (  # n\n        c\n    )\n):\n    pass\n",
        },
        .{
            .source = "async def f(x) -> (not  # n\n    c):\n    pass\n",
            .wanted = "async def f(x) -> not c:  # n\n    pass\n",
        },
        .{
            .source = "def f() -> (not  # n\n    ccccccccccccccccccccccccccccccccccccccccccc[ddd" ++
                "ddddddddddddddddddddddddddddddddddddddddddd]):\n    pass\n",
            .wanted = "def f() -> (\n    not ccccccccccccccccccccccccccccccccccccccccccc[  # n\n" ++
                "        dddddddddddddddddddddddddddddddddddddddddddddd\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    a):  # m\n    pass\n",
            .wanted = "def f(x) -> not a:  # n  # m\n    pass\n",
        },
        .{
            .source = "class A:\n    def f(x) -> (not  # n\n        a): ...\n    def g(x): ...\n",
            .wanted = "class A:\n    def f(x) -> not a: ...  # n\n    def g(x): ...\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    a):\n\n    # m\n    pass\n",
            .wanted = "def f(x) -> not a:  # n\n\n    # m\n    pass\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    a):\n    'doc'\n    pass\n",
            .wanted = "def f(x) -> not a:  # n\n    \"doc\"\n    pass\n",
        },
        .{
            .source = "def f[T](x) -> (not  # n\n    b):\n    pass\n",
            .wanted = "def f[T](x) -> not b:  # n\n    pass\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    b[c:d](e,)):\n    pass\n",
            .wanted = "def f(\n    x,\n) -> not b[  # n\n    c:d\n](\n    e,\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    [b, c]):\n    pass\n",
            .wanted = "def f(\n    x,\n) -> not [b, c]:  # n\n    pass\n",
        },
        .{
            .source = "def f(*, x) -> (not  # n\n    a):\n    pass\n",
            .wanted = "def f(*, x) -> not a:  # n\n    pass\n",
        },
        .{
            .source = "def f() -> (not  # n\n    a):\n    pass\n",
            .wanted = "def f() -> (\n    not a  # n\n):\n    pass\n",
        },
        .{
            .source = "def f() -> (not  # n\n    (a)):\n    pass\n",
            .wanted = "def f() -> not (a):  # n\n    pass\n",
        },
        .{
            .source = "def f() -> (not  # n\n    {a: b}):\n    pass\n",
            .wanted = "def f() -> not {a: b}:  # n\n    pass\n",
        },
        .{
            .source = "def f() -> (not  # n\n    -(a)):\n    pass\n",
            .wanted = "def f() -> not -(a):  # n\n    pass\n",
        },
        .{
            .source = "def f() -> (not  # n\n    {  # m\n    a: b}):\n    pass\n",
            .wanted = "def f() -> (\n    not {  # n  # m\n        a: b\n    }\n):\n    pass\n",
        },
        .{
            .source = "def f() -> (not  # n\n    a[b,]):\n    pass\n",
            .wanted = "def f() -> (\n    not a[b,]  # n\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    (a)):\n    pass\n",
            .wanted = "def f(\n    x,\n) -> not (a):  # n\n    pass\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    a.b(c).d(e)):\n    pass\n",
            .wanted = "def f(x) -> not a.b(c).d(e):  # n\n    pass\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    \"s\"):\n    pass\n",
            .wanted = "def f(x) -> not \"s\":  # n\n    pass\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    not a):\n    pass\n",
            .wanted = "def f(x) -> not not a:  # n\n    pass\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    (yield)):\n    pass\n",
            .wanted = "def f(\n    x,\n) -> not (yield):  # n\n    pass\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    a[b,]):\n    pass\n",
            .wanted = "def f(x) -> not a[b,]:  # n\n    pass\n",
        },
        .{
            .source = "def f() -> (~  # n\n    [a, b]): ...\n",
            .wanted = "def f() -> ~[a, b]: ...  # n\n",
        },
        .{
            .source = "def f() -> (~  # n\n    (a).b): ...\n",
            .wanted = "def f() -> ~(a).b: ...  # n\n",
        },
        .{
            .source = "def f() -> (~  # n\n    \"s\" \"t\"): ...\n",
            .wanted = "def f() -> (\n    ~\"st\"  # n\n): ...\n",
        },
        .{
            .source = "def f() -> (~  # n\n    (a, b)): ...\n",
            .wanted = "def f() -> ~(a, b): ...  # n\n",
        },
        .{
            .source = "def f() -> (not a(b).c  # n\n    ):\n    pass\n",
            .wanted = "def f() -> (\n    not a(b).c  # n\n):\n    pass\n",
        },
        .{
            .source = "def f() -> (not a[  # m\n    b]  # n\n    ):\n    pass\n",
            .wanted = "def f() -> (\n    not a[  # m\n        b\n    ]  # n\n):\n    pass\n",
        },
        .{
            .source = "def f(  # o\n    ) -> (-  # n\n    a.b):\n    pass\n",
            .wanted = "def f(  # o\n) -> -a.b:  # n\n    pass\n",
        },
        .{
            .source = "def f(  # o\n    ) -> (-  # n\n    [a, b]):\n    pass\n",
            .wanted = "def f(  # o\n) -> -[a, b]:  # n\n    pass\n",
        },
        .{
            .source = "def f(  # o\n    ) -> (-  # n\n    a(b).c):\n    pass\n",
            .wanted = "def f(  # o\n) -> -a(b).c:  # n\n    pass\n",
        },
        .{
            .source = "def f(  # o\n    ) -> (-  # n\n    a[b].c):\n    pass\n",
            .wanted = "def f(  # o\n) -> -a[b].c:  # n\n    pass\n",
        },
        .{
            .source = "def f(  # o\n    ) -> (-  # n\n    1):\n    pass\n",
            .wanted = "def f(  # o\n) -> -1:  # n\n    pass\n",
        },
        .{
            .source = "def f(  # o\n    ) -> (-  # n\n    [a for a in b]):\n    pass\n",
            .wanted = "def f(  # o\n) -> -[a for a in b]:  # n\n    pass\n",
        },
        .{
            .source = "def f(  # o\n    ) -> (-  # n\n    a(b)  # m\n    .c):\n    pass\n",
            .wanted = "def f(  # o\n) -> -a(b).c:  # n  # m\n    pass\n",
        },
        .{
            .source = "class A:\n    async def f() -> (-  # n\n        a):\n        pass\n",
            .wanted = "class A:\n    async def f() -> (\n        -a  # n\n    ):\n        pass\n",
        },
        .{
            .source = "class A:\n    async def f() -> (-  # n\n        (a)):\n        pass\n",
            .wanted = "class A:\n    async def f() -> -(a):  # n\n        pass\n",
        },
        .{
            .source = "class A:\n    async def f() -> (-  # n\n        a[b:c]):\n        pass\n",
            .wanted = "class A:\n    async def f() -> (\n        -a[  # n\n            b:c\n    " ++
                "    ]\n    ):\n        pass\n",
        },
        .{
            .source = "class A:\n    async def f() -> (-  # n\n        [a for a in b]):\n       " ++
                " pass\n",
            .wanted = "class A:\n    async def f() -> -[a for a in b]:  # n\n        pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment behind a unary operator in an annotated assignment" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x: (not  # n\n    a) = b\n", .wanted = "x: not a = b  # n\n" },
        .{ .source = "x: (not  # n\n    (a)) = b\n", .wanted = "x: not (a) = b  # n\n" },
        .{
            .source = "x: (not  # n\n    a(b)) = b\n",
            .wanted = "x: (\n    not a(b)  # n\n) = b\n",
        },
        .{
            .source = "x: (not  # n\n    a.b(c)) = b\n",
            .wanted = "x: (\n    not a.b(c)  # n\n) = b\n",
        },
        .{
            .source = "x: (not  # n\n    a[b]) = b\n",
            .wanted = "x: (\n    not a[b]  # n\n) = b\n",
        },
        .{
            .source = "x: (not  # n\n    a[b].c) = b\n",
            .wanted = "x: (\n    not a[b].c  # n\n) = b\n",
        },
        .{
            .source = "x: (not  # n\n    -a(b)) = b\n",
            .wanted = "x: (\n    not -a(b)  # n\n) = b\n",
        },
        .{
            .source = "x: (not  # n\n    [a for a in b]) = b\n",
            .wanted = "x: (\n    not [a for a in b]  # n\n) = b\n",
        },
        .{
            .source = "x: (not  # n\n    await a) = b\n",
            .wanted = "x: (\n    not await a  # n\n) = b\n",
        },
        .{
            .source = "x: (not  # n\n    [a,]) = b\n",
            .wanted = "x: (\n    not [  # n\n        a,\n    ]\n) = b\n",
        },
        .{
            .source = "x: (not  # n\n    [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb]) = b\n",
            .wanted = "x: (\n    not [  # n\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "a,\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n    ]\n) = b\n",
        },
        .{ .source = "x: (not  # n\n    a[b].c)\n", .wanted = "x: not a[b].c  # n\n" },
        .{ .source = "x: (not  # n\n    await a(b))\n", .wanted = "x: not await a(b)  # n\n" },
        .{ .source = "x: (not  # n\n    a[b,])\n", .wanted = "x: not a[b,]  # n\n" },
        .{ .source = "x: (~  # n\n    []) = b.c(d)\n", .wanted = "x: ~[] = b.c(d)  # n\n" },
        .{
            .source = "x: (~  # n\n    a(b).c) = b.c(d)\n",
            .wanted = "x: (\n    ~a(b).c  # n\n) = b.c(d)\n",
        },
        .{
            .source = "x: (~  # n\n    a.b(c).d(e)) = b.c(d)\n",
            .wanted = "x: (\n    ~a.b(c).d(e)  # n\n) = b.c(d)\n",
        },
        .{
            .source = "x: (~  # n\n    a[b].c) = b.c(d)\n",
            .wanted = "x: (\n    ~a[b].c  # n\n) = b.c(d)\n",
        },
        .{
            .source = "x: (~  # n\n    \"s\" \"t\") = b.c(d)\n",
            .wanted = "x: (\n    ~\"st\"  # n\n) = b.c(d)\n",
        },
        .{
            .source = "x: (~  # n\n    -a(b)) = b.c(d)\n",
            .wanted = "x: (\n    ~-a(b)  # n\n) = b.c(d)\n",
        },
        .{
            .source = "x: (~  # n\n    await a) = b.c(d)\n",
            .wanted = "x: (\n    ~await a  # n\n) = b.c(d)\n",
        },
        .{
            .source = "x: (~  # n\n    [a,]) = b.c(d)\n",
            .wanted = "x: (\n    ~[  # n\n        a,\n    ]\n) = b.c(d)\n",
        },
        .{
            .source = "x: (~  # n\n    [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb]) = b.c(d)\n",
            .wanted = "x: (\n    ~[  # n\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa," ++
                "\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n    ]\n) = b.c(d)\n",
        },
        .{
            .source = "class A:\n    x: (-  # n\n        [a, b]) = (b)\n",
            .wanted = "class A:\n    x: (\n        -[a, b]  # n\n    ) = b\n",
        },
        .{
            .source = "class A:\n    x: (-  # n\n        []) = (b)\n",
            .wanted = "class A:\n    x: -[] = b  # n\n",
        },
        .{
            .source = "class A:\n    x: (-  # n\n        a(b).c) = (b)\n",
            .wanted = "class A:\n    x: (\n        -a(b).c  # n\n    ) = b\n",
        },
        .{
            .source = "class A:\n    x: (-  # n\n        a.b(c).d(e)) = (b)\n",
            .wanted = "class A:\n    x: (\n        -a.b(c).d(e)  # n\n    ) = b\n",
        },
        .{
            .source = "class A:\n    x: (-  # n\n        a[b:c]) = (b)\n",
            .wanted = "class A:\n    x: (\n        -a[  # n\n            b:c\n        ]\n    ) =" ++
                " b\n",
        },
        .{
            .source = "class A:\n    x: (-  # n\n        -(a)) = (b)\n",
            .wanted = "class A:\n    x: --(a) = b  # n\n",
        },
        .{
            .source = "class A:\n    x: (-  # n\n        (yield)) = (b)\n",
            .wanted = "class A:\n    x: -(yield) = b  # n\n",
        },
        .{
            .source = "class A:\n    x: (-  # n\n        await a(b)) = (b)\n",
            .wanted = "class A:\n    x: (\n        -await a(b)  # n\n    ) = b\n",
        },
        .{
            .source = "class A:\n    x: (-  # n\n        a[b,]) = (b)\n",
            .wanted = "class A:\n    x: (\n        -a[b,]  # n\n    ) = b\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment before an attribute follows the one behind a unary operator" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x: (not  # n\n    a  # m\n    .c) = b\n",
            .wanted = "x: not a.c = b  # n  # m\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    a(b)  # m\n    .c):\n    pass\n",
            .wanted = "def f(x) -> not a(b).c:  # n  # m\n    pass\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    a  # m\n    .c):\n    pass\n",
            .wanted = "def f(x) -> not a.c:  # n  # m\n    pass\n",
        },
        .{
            .source = "def f() -> (not  # n\n    a(b)  # m\n    .c):\n    pass\n",
            .wanted = "def f() -> (\n    not a(b).c  # n  # m\n):\n    pass\n",
        },
        .{ .source = "x: (not  # n\n    a  # m\n    .c)\n", .wanted = "x: not a.c  # n  # m\n" },
        .{ .source = "x = (not  # n\n    a  # m\n    .c)\n", .wanted = "x = not a.c  # n  # m\n" },
        .{
            .source = "x = (not  # n\n    a(b)  # m\n    .c)\n",
            .wanted = "x = not a(b).c  # n  # m\n",
        },
        .{
            .source = "if (not  # n\n    a(b)  # m\n    .c):\n    pass\n",
            .wanted = "if not a(b).c:  # n  # m\n    pass\n",
        },
        .{
            .source = "for x in (not  # n\n    a(b)  # m\n    .c):\n    pass\n",
            .wanted = "for x in not a(b).c:  # n  # m\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    a(b)  # m\n    .c):\n    pass\n",
            .wanted = "with not a(b).c:  # n  # m\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    a(b)  # m\n    .c) as d:\n    pass\n",
            .wanted = "with not a(b).c as d:  # n  # m\n    pass\n",
        },
        .{
            .source = "def f():\n    return (not  # n\n        a(b)  # m\n        .c)\n",
            .wanted = "def f():\n    return not a(b).c  # n  # m\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    a(b)  # m\n    .c  # o\n    .d):\n    pass\n",
            .wanted = "def f(x) -> not a(b).c.d:  # n  # m  # o\n    pass\n",
        },
        .{
            .source = "x: (not  # n\n    a.b  # m\n    ) = e\n",
            .wanted = "x: (\n    not a.b  # n  # m\n) = e\n",
        },
        .{
            .source = "x: (not  # n\n    (a)  # m\n    .b) = e\n",
            .wanted = "x: (\n    not (a)  # n  # m\n    .b\n) = e\n",
        },
        .{
            .source = "x: (not  # n\n    -  # m\n    a) = e\n",
            .wanted = "x: (\n    not -a  # n  # m\n) = e\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    -  # m\n    a):\n    pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    not -a  # n  # m\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    a[  # m\n    b].c):\n    pass\n",
            .wanted = "def f(x) -> not a[  # n  # m\n    b\n].c:\n    pass\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    a  # m\n    .c): ...\n",
            .wanted = "def f(x) -> not a.c: ...  # n  # m\n",
        },
        .{
            .source = "x: (not  # n\n    a  # m\n    .c) = b  # o\n",
            .wanted = "x: not a.c = b  # n  # m  # o\n",
        },
        .{
            .source = "def f(x) -> (not  # n\n    a  # m\n    .c):  # o\n    pass\n",
            .wanted = "def f(x) -> not a.c:  # n  # m  # o\n    pass\n",
        },
        .{
            .source = "def f(x) -> (  # l\n    not  # n\n    a  # m\n    .c):\n    pass\n",
            .wanted = "def f(\n    x,\n) -> (  # l\n    not a.c  # n  # m\n):\n    pass\n",
        },
        .{
            .source = "x: (  # l\n    not  # n\n    a  # m\n    .c) = b\n",
            .wanted = "x: (  # l\n    not a.c  # n  # m\n) = b\n",
        },
        .{
            .source = "x: (not  # n\n    a  # m\n    .c) = (not  # o\n    b)\n",
            .wanted = "x: not a.c = not b  # n  # m  # o\n",
        },
        .{
            .source = "def f(x: (not  # n\n    a  # m\n    .c)) -> (not  # n2\n    a  # m2\n    " ++
                ".c):\n    pass\n",
            .wanted = "def f(\n    x: (\n        not a.c  # n  # m\n    ),\n) -> not a.c:  # n2 " ++
                " # m2\n    pass\n",
        },
        .{
            .source = "def f(x: (not  # n\n    a  # m\n    .c) = b): pass\n",
            .wanted = "def f(\n    x: (\n        not a.c  # n  # m\n    ) = b,\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "adjacent strings stand apart beside a bracket that breaks" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (a[  # n\n    b] + 'x' 'y')\n",
            .wanted = "x = (\n    a[  # n\n        b\n    ]\n    + \"x\"\n    \"y\"\n)\n",
        },
        .{
            .source = "x = (f(  # n\n    b) + 'x' 'y')\n",
            .wanted = "x = (\n    f(  # n\n        b\n    )\n    + \"x\"\n    \"y\"\n)\n",
        },
        .{
            .source = "x = a + f(b,) + 'x' 'y'\n",
            .wanted = "x = (\n    a\n    + f(\n        b,\n    )\n    + \"x\"\n    \"y\"\n)\n",
        },
        .{
            .source = "x = (a[b:  # n\n    c] + 'x' 'y')\n",
            .wanted = "x = (\n    a[\n        b:  # n\n        c\n    ]\n    + \"x\"\n    \"y\"" ++
                "\n)\n",
        },
        .{
            .source = "x = (a + [  # n\n    b] + 'x' 'y')\n",
            .wanted = "x = (\n    a\n    + [  # n\n        b\n    ]\n    + \"x\"\n    \"y\"\n)\n",
        },
        .{ .source = "x = 'x' 'y' + f(b,)\n", .wanted = "x = \"xy\" + f(\n    b,\n)\n" },
        .{
            .source = "x = f(b,) == 'x' 'y'\n",
            .wanted = "x = (\n    f(\n        b,\n    )\n    == \"x\"\n    \"y\"\n)\n",
        },
        .{
            .source = "x = '''a\nb''' + 'x' 'y'\n",
            .wanted = "x = (\n    \"\"\"a\nb\"\"\"\n    + \"x\"\n    \"y\"\n)\n",
        },
        .{ .source = "x = f(b,) + ('x' 'y')\n", .wanted = "x = f(\n    b,\n) + (\"xy\")\n" },
        .{
            .source = "x = (a  # n\n    + 'x' 'y')\n",
            .wanted = "x = (\n    a  # n\n    + \"x\"\n    \"y\"\n)\n",
        },
        .{
            .source = "x = [f(b,) + 'x' 'y']\n",
            .wanted = "x = [\n    f(\n        b,\n    )\n    + \"x\"\n    \"y\"\n]\n",
        },
        .{
            .source = "return_(f(b,) + 'x' 'y')\n",
            .wanted = "return_(\n    f(\n        b,\n    )\n    + \"x\"\n    \"y\"\n)\n",
        },
        .{
            .source = "if f(b,) + 'x' 'y':\n    pass\n",
            .wanted = "if (\n    f(\n        b,\n    )\n    + \"x\"\n    \"y\"\n):\n    pass\n",
        },
        .{
            .source = "x = f(b,), 'x' 'y'\n",
            .wanted = "x = (\n    f(\n        b,\n    ),\n    \"xy\",\n)\n",
        },
        .{
            .source = "x = (\"s\" \"t\" + f(  # n\n    b))\n",
            .wanted = "x = \"st\" + f(  # n\n    b\n)\n",
        },
        .{
            .source = "x = (\"s\" \"t\" + '''a\nb''')\n",
            .wanted = "x = (\n    \"s\"\n    \"t\"\n    + \"\"\"a\nb\"\"\"\n)\n",
        },
        .{
            .source = "f(k=f(lambda: g(b,)) + \"s\" \"t\")\n",
            .wanted = "f(\n    k=f(\n        lambda: g(\n            b,\n        )\n    )\n    +" ++
                " \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "x += f(lambda: g(b,)) + \"s\" \"t\"\n",
            .wanted = "x += (\n    f(\n        lambda: g(\n            b,\n        )\n    )\n   " ++
                " + \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "x = ('''a\nb''' + \"s\" \"t\")\n",
            .wanted = "x = (\n    \"\"\"a\nb\"\"\"\n    + \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "x = (f(b,) == \"s\" \"t\" and d)\n",
            .wanted = "x = (\n    f(\n        b,\n    )\n    == \"st\"\n    and d\n)\n",
        },
        .{
            .source = "x = [[b,] + \"s\" \"t\" for c in d]\n",
            .wanted = "x = [\n    [\n        b,\n    ]\n    + \"s\"\n    \"t\"\n    for c in d\n" ++
                "]\n",
        },
        .{
            .source = "@f(a[  # n\n    b] + \"s\" \"t\")\ndef g(): ...\n",
            .wanted = "@f(\n    a[  # n\n        b\n    ]\n    + \"s\"\n    \"t\"\n)\ndef g(): ." ++
                "..\n",
        },
        .{
            .source = "def g(a=a[  # n\n    b] + \"s\" \"t\"): ...\n",
            .wanted = "def g(\n    a=a[  # n\n        b\n    ]\n    + \"s\"\n    \"t\",\n): ...\n",
        },
        .{
            .source = "for a in f(g(b,)) + \"s\" \"t\":\n    pass\n",
            .wanted = "for a in (\n    f(\n        g(\n            b,\n        )\n    )\n    + " ++
                "\"s\"\n    \"t\"\n):\n    pass\n",
        },
        .{ .source = "x = (\"s\" \"t\" in a[b,])\n", .wanted = "x = \"st\" in a[b,]\n" },
        .{
            .source = "x = (f(g(b,)) in \"s\" \"t\")\n",
            .wanted = "x = (\n    f(\n        g(\n            b,\n        )\n    )\n    in \"s\"" ++
                "\n    \"t\"\n)\n",
        },
        .{
            .source = "x = ['''a\nb''' % \"s\" \"t\"]\n",
            .wanted = "x = [\n    \"\"\"a\nb\"\"\"\n    % \"s\"\n    \"t\"\n]\n",
        },
        .{
            .source = "x = (-f(lambda: g(b,)) + \"s\" \"t\")\n",
            .wanted = "x = (\n    -f(\n        lambda: g(\n            b,\n        )\n    )\n   " ++
                " + \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "x = (f(g(b,)) + (\"s\" \"t\"))\n",
            .wanted = "x = f(\n    g(\n        b,\n    )\n) + (\"st\")\n",
        },
        .{
            .source = "x = (f(  # n\n    b) ** \"s\" \"t\")\n",
            .wanted = "x = (\n    f(  # n\n        b\n    )\n    ** \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "def g() -> f(lambda: g(b,)) + \"s\" \"t\": ...\n",
            .wanted = "def g() -> (\n    f(\n        lambda: g(\n            b,\n        )\n    " ++
                ")\n    + \"s\"\n    \"t\"\n): ...\n",
        },
        .{
            .source = "f(*a[  # n\n    b] + \"s\" \"t\")\n",
            .wanted = "f(\n    *a[  # n\n        b\n    ]\n    + \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "x = d if c else f(  # n\n    b) + \"s\" \"t\"\n",
            .wanted = "x = (\n    d\n    if c\n    else f(  # n\n        b\n    )\n    + \"s\"\n" ++
                "    \"t\"\n)\n",
        },
        .{
            .source = "x = ([b,] + \"s\" \"t\" + \"u\" \"v\")\n",
            .wanted = "x = (\n    [\n        b,\n    ]\n    + \"s\"\n    \"t\" + \"u\"\n    \"v" ++
                "\"\n)\n",
        },
        .{
            .source = "x = (\"s\" \"t\" + f(  # n\n    b).c)\n",
            .wanted = "x = (\n    \"s\"\n    \"t\"\n    + f(  # n\n        b\n    ).c\n)\n",
        },
        .{
            .source = "x: f(  # n\n    b).c + \"s\" \"t\" = c\n",
            .wanted = "x: (\n    f(  # n\n        b\n    ).c\n    + \"s\"\n    \"t\"\n) = c\n",
        },
        .{
            .source = "f(k=[b  # n\n    ] + \"s\" \"t\")\n",
            .wanted = "f(\n    k=[\n        b  # n\n    ]\n    + \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "x += f(a for a in b  # n\n    ) + \"s\" \"t\"\n",
            .wanted = "x += (\n    f(\n        a\n        for a in b  # n\n    )\n    + \"s\"\n " ++
                "   \"t\"\n)\n",
        },
        .{
            .source = "x = (f(b  # n\n    ) + a + \"s\" \"t\")\n",
            .wanted = "x = (\n    f(\n        b  # n\n    )\n    + a\n    + \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "x = ({  # n\n    b: c} == \"s\" \"t\" and d)\n",
            .wanted = "x = {  # n\n    b: c\n} == \"st\" and d\n",
        },
        .{
            .source = "x = [f(a for a in b  # n\n    ) + \"s\" \"t\" for c in d]\n",
            .wanted = "x = [\n    f(\n        a\n        for a in b  # n\n    )\n    + \"s\"\n  " ++
                "  \"t\"\n    for c in d\n]\n",
        },
        .{
            .source = "print(f(  # n\n    b).c + \"s\" \"t\" + f(c,))\n",
            .wanted = "print(\n    f(  # n\n        b\n    ).c\n    + \"s\"\n    \"t\"\n    + f(" ++
                "\n        c,\n    )\n)\n",
        },
        .{
            .source = "x = {\"k\": f(  # n\n    ) + \"s\" \"t\"}\n",
            .wanted = "x = {\n    \"k\": f(  # n\n    )\n    + \"s\"\n    \"t\"\n}\n",
        },
        .{
            .source = "x = (f(b  # n\n    ) + \"s\" f\"t{c}\")\n",
            .wanted = "x = (\n    f(\n        b  # n\n    )\n    + \"s\"\n    f\"t{c}\"\n)\n",
        },
        .{
            .source = "x = (\"s\" \"t\" in f(  # n\n    ))\n",
            .wanted = "x = (\n    \"s\"\n    \"t\"\n    in f(  # n\n    )\n)\n",
        },
        .{
            .source = "x = ((b  # n\n    ) in \"s\" \"t\")\n",
            .wanted = "x = (\n    (\n        b  # n\n    )\n    in \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "x = (a + \"s\" \"t\" + f(a for a in b  # n\n    ))\n",
            .wanted = "x = (\n    a + \"s\"\n    \"t\"\n    + f(\n        a\n        for a in b " ++
                " # n\n    )\n)\n",
        },
        .{
            .source = "x = (-f(\"a\"\n    r\"b\") + \"s\" \"t\")\n",
            .wanted = "x = (\n    -f(\n        \"a\"\n        r\"b\"\n    )\n    + \"s\"\n    \"" ++
                "t\"\n)\n",
        },
        .{
            .source = "x = (([  # n\n    b] + c) + \"s\" \"t\")\n",
            .wanted = "x = (\n    (\n        [  # n\n            b\n        ]\n        + c\n    " ++
                ")\n    + \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "x = ([\n    # n\n    b] + (\"s\" \"t\"))\n",
            .wanted = "x = [\n    # n\n    b\n] + (\"st\")\n",
        },
        .{
            .source = "def g():\n    return f(a for a in b  # n\n    ) + \"s\" \"t\"\n",
            .wanted = "def g():\n    return (\n        f(\n            a\n            for a in b" ++
                "  # n\n        )\n        + \"s\"\n        \"t\"\n    )\n",
        },
        .{
            .source = "f(*f(\n    # n\n    b) + \"s\" \"t\")\n",
            .wanted = "f(\n    *f(\n        # n\n        b\n    )\n    + \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "x = (b  # n\n    ) + \"s\" \"t\" if c else d\n",
            .wanted = "x = (\n    (\n        b  # n\n    )\n    + \"s\"\n    \"t\"\n    if c\n  " ++
                "  else d\n)\n",
        },
        .{
            .source = "x = (f(f\"{a(b,)}\") + \"s\" \"t\" + \"u\" \"v\")\n",
            .wanted = "x = f(f\"{a(b)}\") + \"st\" + \"uv\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a call holding strings on two lines breaks the operators around it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = f(\"a\"\n    r\"b\") + c\n",
            .wanted = "x = (\n    f(\n        \"a\"\n        r\"b\"\n    )\n    + c\n)\n",
        },
        .{
            .source = "x = [f(\"a\"\n    r\"b\") + c]\n",
            .wanted = "x = [\n    f(\n        \"a\"\n        r\"b\"\n    )\n    + c\n]\n",
        },
        .{
            .source = "x = f(\"a\"\n    r\"b\").b.c(d).e(f)\n",
            .wanted = "x = (\n    f(\n        \"a\"\n        r\"b\"\n    )\n    .b.c(d)\n    .e(" ++
                "f)\n)\n",
        },
        .{
            .source = "x = [f(\"a\"\n    r\"b\")]\n",
            .wanted = "x = [\n    f(\n        \"a\"\n        r\"b\"\n    )\n]\n",
        },
        .{
            .source = "x = f(\"a\"\n    r\"b\") + \"s\" \"t\"\n",
            .wanted = "x = (\n    f(\n        \"a\"\n        r\"b\"\n    )\n    + \"s\"\n    \"t" ++
                "\"\n)\n",
        },
        .{
            .source = "def g() -> f(a for a in b  # n\n    ) + c: ...\n",
            .wanted = "def g() -> (\n    f(\n        a\n        for a in b  # n\n    )\n    + c" ++
                "\n): ...\n",
        },
        .{
            .source = "def g() -> f(a for a in b  # n\n    ): ...\n",
            .wanted = "def g() -> f(\n    a\n    for a in b  # n\n): ...\n",
        },
        .{
            .source = "x = lambda: f(b,) + c\n",
            .wanted = "x = lambda: (\n    f(\n        b,\n    )\n    + c\n)\n",
        },
        .{
            .source = "x = lambda: [\n    # n\n    b] + c\n",
            .wanted = "x = lambda: (\n    [\n        # n\n        b\n    ]\n    + c\n)\n",
        },
        .{
            .source = "x = (f(\"a\"\n    r\"b\") + c)\n",
            .wanted = "x = (\n    f(\n        \"a\"\n        r\"b\"\n    )\n    + c\n)\n",
        },
        .{
            .source = "x = (f(\"a\"\n    r\"b\", d) + c)\n",
            .wanted = "x = (\n    f(\n        \"a\"\n        r\"b\",\n        d,\n    )\n    + c" ++
                "\n)\n",
        },
        .{
            .source = "x = (c + f(\"a\"\n    r\"b\") + d)\n",
            .wanted = "x = (\n    c\n    + f(\n        \"a\"\n        r\"b\"\n    )\n    + d\n)\n",
        },
        .{
            .source = "if (f(\"a\"\n    r\"b\") and c):\n    pass\n",
            .wanted = "if (\n    f(\n        \"a\"\n        r\"b\"\n    )\n    and c\n):\n    pa" ++
                "ss\n",
        },
        .{
            .source = "x = (f(\"a\"\n    r\"b\").b.c(d).e(f))\n",
            .wanted = "x = (\n    f(\n        \"a\"\n        r\"b\"\n    )\n    .b.c(d)\n    .e(" ++
                "f)\n)\n",
        },
        .{
            .source = "x = (f(\"a\"\n    r\"b\") if c else d)\n",
            .wanted = "x = (\n    f(\n        \"a\"\n        r\"b\"\n    )\n    if c\n    else d" ++
                "\n)\n",
        },
        .{
            .source = "x = (f(\"a\"\n    r\"b\") + \"s\" \"t\")\n",
            .wanted = "x = (\n    f(\n        \"a\"\n        r\"b\"\n    )\n    + \"s\"\n    \"t" ++
                "\"\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a generator in a return annotation breaks at its clauses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def g() -> f(a for a in b  # n\n    ): ...\n",
            .wanted = "def g() -> f(\n    a\n    for a in b  # n\n): ...\n",
        },
        .{
            .source = "def g(x) -> f(a for a in b  # n\n    ): ...\n",
            .wanted = "def g(x) -> f(\n    a\n    for a in b  # n\n): ...\n",
        },
        .{
            .source = "def g() -> [a for a in b  # n\n    ]: ...\n",
            .wanted = "def g() -> [\n    a\n    for a in b  # n\n]: ...\n",
        },
        .{
            .source = "if f(a for a in b  # n\n    ):\n    pass\n",
            .wanted = "if f(\n    a\n    for a in b  # n\n):\n    pass\n",
        },
        .{
            .source = "def g() -> f(a for a in b  # n\n    ):\n    pass\n",
            .wanted = "def g() -> f(\n    a\n    for a in b  # n\n):\n    pass\n",
        },
        .{
            .source = "def g(x=f(a for a in b  # n\n    )): ...\n",
            .wanted = "def g(\n    x=f(\n        a\n        for a in b  # n\n    ),\n): ...\n",
        },
        .{
            .source = "for a in f(a for a in b  # n\n    ): ...\n",
            .wanted = "for a in f(\n    a\n    for a in b  # n\n):\n    ...\n",
        },
        .{
            .source = "f(a for a in b  # n\n    )\n",
            .wanted = "f(\n    a\n    for a in b  # n\n)\n",
        },
        .{
            .source = "def g() -> f(a for a in b if c  # n\n    ): ...\n",
            .wanted = "def g() -> f(\n    a\n    for a in b\n    if c  # n\n): ...\n",
        },
        .{
            .source = "def g() -> f(a for a in b  # n\n    ).c: ...\n",
            .wanted = "def g() -> f(\n    a\n    for a in b  # n\n).c: ...\n",
        },
        .{
            .source = "def g() -> f(a for a in b  # n\n    )[c]: ...\n",
            .wanted = "def g() -> f(\n    a\n    for a in b  # n\n)[c]: ...\n",
        },
        .{
            .source = "def g() -> f(  # n\n    a for a in b): ...\n",
            .wanted = "def g() -> f(  # n\n    a for a in b\n): ...\n",
        },
        .{
            .source = "def g() -> f(\n    # n\n    a for a in b): ...\n",
            .wanted = "def g() -> f(\n    # n\n    a\n    for a in b\n): ...\n",
        },
        .{
            .source = "def g() -> f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa for " ++
                "a in bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb): ...\n",
            .wanted = "def g() -> f(\n    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "a\n    for a in bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n): ...\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "two comments of one unary expression keep their order" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (not  # n1\n    \"s\"  # n2\n    \"t\")\n",
            .wanted = "x = (\n    not \"s\"  # n1  # n2\n    \"t\"\n)\n",
        },
        .{
            .source = "x = (not  # n1\n    f.c  # n2\n)\n",
            .wanted = "x = (\n    not f.c  # n1  # n2\n)\n",
        },
        .{
            .source = "x = {-  # n1\n    e: d % \"s\"  # n2\n    \"t\"}\n",
            .wanted = "x = {\n    -e: d % \"s\"  # n1  # n2\n    \"t\"\n}\n",
        },
        .{
            .source = "x = (not  # n1\n    a + \"s\"  # n2\n    \"t\")\n",
            .wanted = "x = (\n    not a + \"s\"  # n1  # n2\n    \"t\"\n)\n",
        },
        .{
            .source = "x = (not  # n1\n    f(a) + b  # n2\n    + c)\n",
            .wanted = "x = (\n    not f(a)  # n1\n    + b  # n2\n    + c\n)\n",
        },
        .{
            .source = "x = (not  # n1\n    a  # n2\n    + c)\n",
            .wanted = "x = (\n    not a  # n1  # n2\n    + c\n)\n",
        },
        .{
            .source = "x = (not  # n1\n    a +  # n2\n    c)\n",
            .wanted = "x = (\n    not a  # n1  # n2\n    + c\n)\n",
        },
        .{
            .source = "x = f(not  # n1\n    a  # n2\n    , c)\n",
            .wanted = "x = f(\n    not a,  # n1  # n2\n    c,\n)\n",
        },
        .{
            .source = "x = a[b : c or f(e, g[d])  # n\n]\n",
            .wanted = "x = a[\n    b : c\n    or f(\n        e, g[d]\n    )  # n\n]\n",
        },
        .{
            .source = "x = a[b : f(e, g[d])  # n\n]\n",
            .wanted = "x = a[\n    b : f(\n        e, g[d]\n    )  # n\n]\n",
        },
        .{
            .source = "x = a[b : f(e, d)  # n\n]\n",
            .wanted = "x = a[\n    b : f(\n        e, d\n    )  # n\n]\n",
        },
        .{
            .source = "x = a[b : c + f(e, d)  # n\n]\n",
            .wanted = "x = a[\n    b : c\n    + f(\n        e, d\n    )  # n\n]\n",
        },
        .{
            .source = "x = a[b : c + f(e, [d])  # n\n]\n",
            .wanted = "x = a[\n    b : c\n    + f(\n        e, [d]\n    )  # n\n]\n",
        },
        .{
            .source = "x = a[b : c + f(e, g(d))  # n\n]\n",
            .wanted = "x = a[\n    b : c\n    + f(\n        e, g(d)\n    )  # n\n]\n",
        },
        .{
            .source = "x = a[b : c + f(e, g(d), h)  # n\n]\n",
            .wanted = "x = a[\n    b : c\n    + f(\n        e, g(d), h\n    )  # n\n]\n",
        },
        .{
            .source = "x = a[b : c + f(g(d))  # n\n]\n",
            .wanted = "x = a[\n    b : c\n    + f(\n        g(d)\n    )  # n\n]\n",
        },
        .{
            .source = "x = a[b : f(e, g(h(d)))  # n\n]\n",
            .wanted = "x = a[\n    b : f(\n        e, g(h(d))\n    )  # n\n]\n",
        },
        .{
            .source = "x = a[-(  # n1\n    e):\"s\" \"t\"]\n",
            .wanted = "x = a[\n    -(  # n1\n        e\n    ):\"st\"\n]\n",
        },
        .{
            .source = "x = a[f(  # n1\n    e):\"s\" \"t\"]\n",
            .wanted = "x = a[\n    f(  # n1\n        e\n    ) : \"st\"\n]\n",
        },
        .{
            .source = "x = a[-  # n1\n    (e):\"s\" \"t\"]\n",
            .wanted = "x = a[\n    -(  # n1\n        e\n    ):\"st\"\n]\n",
        },
        .{
            .source = "x = a[-  # n1\n    (e):b]\n",
            .wanted = "x = a[\n    -(  # n1\n        e\n    ):b\n]\n",
        },
        .{
            .source = "x = a[b:-(  # n1\n    e):\"s\" \"t\"]\n",
            .wanted = "x = a[\n    b:-(  # n1\n        e\n    ):\"st\"\n]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented operator behind strings that cannot be joined" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (\"s\" r\"t\" and  # n\n    # o\n    c)\n",
            .wanted = "x = (\n    \"s\" r\"t\"  # n\n    and\n    # o\n    c\n)\n",
        },
        .{
            .source = "x = (\"s\" r\"t\" and  # n\n    -c)\n",
            .wanted = "x = (\n    \"s\" r\"t\"  # n\n    and -c\n)\n",
        },
        .{
            .source = "x = (\"s\" r\"t\" and  # n\n    \"u\" r\"v\")\n",
            .wanted = "x = (\n    \"s\" r\"t\"  # n\n    and \"u\" r\"v\"\n)\n",
        },
        .{
            .source = "x = (\"s\" \"t\" and  # n\n    c)\n",
            .wanted = "x = (\n    \"st\"  # n\n    and c\n)\n",
        },
        .{
            .source = "x = (a + \"s\" r\"t\" and  # n\n    c + d)\n",
            .wanted = "x = (\n    a + \"s\" r\"t\"  # n\n    and c + d\n)\n",
        },
        .{
            .source = "x = (\"s\" r\"t\".b and  # n\n    c)\n",
            .wanted = "x = (\n    \"s\" r\"t\".b  # n\n    and c\n)\n",
        },
        .{
            .source = "x = (-\"s\" r\"t\" and  # n\n    c)\n",
            .wanted = "x = (\n    -\"s\" r\"t\"  # n\n    and c\n)\n",
        },
        .{
            .source = "x = (await \"s\" r\"t\" and  # n\n    c)\n",
            .wanted = "x = (\n    await \"s\" r\"t\"  # n\n    and c\n)\n",
        },
        .{
            .source = "x = (\"s\" r\"t\" and  # n1\n    c and  # n2\n    d)\n",
            .wanted = "x = (\n    \"s\" r\"t\"  # n1\n    and c  # n2\n    and d\n)\n",
        },
        .{
            .source = "x = (\"s\" r\"t\" and c and  # n2\n    d)\n",
            .wanted = "x = (\n    \"s\" r\"t\"\n    and c  # n2\n    and d\n)\n",
        },
        .{
            .source = "x = (a if \"s\" r\"t\" else  # n\n    c)\n",
            .wanted = "x = (\n    a\n    if \"s\" r\"t\"\n    # n\n    else c\n)\n",
        },
        .{
            .source = "x = (a if b or \"s\" r\"t\" else  # n\n    c)\n",
            .wanted = "x = (\n    a\n    if b or \"s\" r\"t\"\n    # n\n    else c\n)\n",
        },
        .{
            .source = "x = [a for b in  # n\n    \"s\" r\"t\"]\n",
            .wanted = "x = [\n    a\n    for b in \"s\" r\"t\"  # n\n]\n",
        },
        .{
            .source = "x = [\"s\" r\"t\" and  # n\n    b]\n",
            .wanted = "x = [\n    \"s\" r\"t\"  # n\n    and b\n]\n",
        },
        .{
            .source = "x = [\"s\" r\"t\" and  # n\n    b, c]\n",
            .wanted = "x = [\n    \"s\" r\"t\"  # n\n    and b,\n    c,\n]\n",
        },
        .{
            .source = "x = {b: \"s\" r\"t\" and  # n\n    c}\n",
            .wanted = "x = {\n    b: \"s\" r\"t\"  # n\n    and c\n}\n",
        },
        .{
            .source = "x = a[\"s\" r\"t\" and  # n\n    b]\n",
            .wanted = "x = a[\n    \"s\" r\"t\"  # n\n    and b\n]\n",
        },
        .{
            .source = "x = a[\"s\" r\"t\" and  # n\n    b : c]\n",
            .wanted = "x = a[\n    \"s\" r\"t\"  # n\n    and b : c\n]\n",
        },
        .{
            .source = "return_ = lambda: (\"s\" r\"t\" and  # n\n    b)\n",
            .wanted = "return_ = lambda: (\n    \"s\" r\"t\"  # n\n    and b\n)\n",
        },
        .{
            .source = "def f(a=\"s\" r\"t\" and  # n\n    b): pass\n",
            .wanted = "def f(\n    a=\"s\" r\"t\"  # n\n    and b,\n):\n    pass\n",
        },
        .{
            .source = "def f(a: \"s\" r\"t\" and  # n\n    b): pass\n",
            .wanted = "def f(\n    a: \"s\" r\"t\"  # n\n    and b,\n):\n    pass\n",
        },
        .{
            .source = "while \"s\" r\"t\" or b and (  # n\n    c): pass\n",
            .wanted = "while (\n    \"s\" r\"t\"\n    or b\n    and (  # n\n        c\n    )\n):" ++
                "\n    pass\n",
        },
        .{
            .source = "with (\"s\" r\"t\" or  # n\n    c) as d: pass\n",
            .wanted = "with (\n    \"s\" r\"t\"  # n\n    or c\n) as d:\n    pass\n",
        },
        .{
            .source = "for a in (\"s\" r\"t\" or  # n\n    c): pass\n",
            .wanted = "for a in (\n    \"s\" r\"t\"  # n\n    or c\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a stub body in parentheses stays on the header line" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "def f(x) -> a: (...)\n" },
        .{
            .source = "def f(self) -> tuple[Any, Any]: (\n    ...\n)  # n\n",
            .wanted = "def f(self) -> tuple[Any, Any]: (...)  # n\n",
        },
        .{ .source = "def f() -> a: (...)\n" },
        .{ .source = "def f(x) -> a: (a + b)\n", .wanted = "def f(x) -> a:\n    (a + b)\n" },
        .{ .source = "def f(x) -> a: f(b)\n", .wanted = "def f(x) -> a:\n    f(b)\n" },
        .{ .source = "def f(x) -> a:\n    (...)\n", .wanted = "def f(x) -> a: (...)\n" },
        .{ .source = "def f(x) -> a | b: (...)\n" },
        .{ .source = "class A:\n    @overload\n    def f(self, a: b) -> c: (...)\n" },
        .{ .source = "def f(x) -> a: \"s\" \"t\"\n", .wanted = "def f(x) -> a:\n    \"st\"\n" },
        .{
            .source = "def f(x) -> a: (  # n\n    ...)\n",
            .wanted = "def f(x) -> a: (  # n\n    ...\n)\n",
        },
        .{ .source = "def f(x,) -> a: (...)\n", .wanted = "def f(\n    x,\n) -> a: (...)\n" },
        .{ .source = "if a: (...)\n", .wanted = "if a:\n    (...)\n" },
        .{ .source = "for a in b: (...)\n", .wanted = "for a in b:\n    (...)\n" },
        .{ .source = "with a as b: (...)\n", .wanted = "with a as b:\n    (...)\n" },
        .{
            .source = "def f(x) -> (-  # n\n    a): (...)\n",
            .wanted = "def f(x) -> -a: (...)  # n\n",
        },
        .{
            .source = "def f(x) -> (-  # n\n    a): f(b[c:d])\n",
            .wanted = "def f(x) -> -a:  # n\n    f(b[c:d])\n",
        },
        .{
            .source = "def f(x) -> (-  # n\n    a): pass\n",
            .wanted = "def f(x) -> -a:  # n\n    pass\n",
        },
        .{ .source = "def f(x) -> (-  # n\n    a): ...\n", .wanted = "def f(x) -> -a: ...  # n\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "the value behind a lambda key breaks at its operators" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = {lambda: a: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + cccc" ++
                "cccccccccccccccccccccccccccccccccccccccccc}\n",
            .wanted = "x = {\n    lambda: a: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "\n    + cccccccccccccccccccccccccccccccccccccccccccccc\n}\n",
        },
        .{
            .source = "x = {lambda: a: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb if ccc" ++
                "ccccccccccccccccccccc else dddddddddddddd}\n",
            .wanted = "x = {\n    lambda: a: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "\n    if cccccccccccccccccccccccc\n    else dddddddddddddd\n}\n",
        },
        .{
            .source = "x = {lambda: a: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.cccccc" ++
                "cccccccccccccccc().dddddddddddddddddddddddd()}\n",
            .wanted = "x = {\n    lambda: (\n        a\n    ): bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb.cccccccccccccccccccccc().dddddddddddddddddddddddd()\n}\n",
        },
        .{
            .source = "x = {lambda: a: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb and cc" ++
                "cccccccccccccccccccccccccccccccccccccccc, d: e}\n",
            .wanted = "x = {\n    lambda: a: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "\n    and cccccccccccccccccccccccccccccccccccccccccc,\n    d: e,\n}\n",
        },
        .{
            .source = "x = {d: e, lambda: a: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb " ++
                "and cccccccccccccccccccccccccccccccccccccccccc}\n",
            .wanted = "x = {\n    d: e,\n    lambda: a: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbb\n    and cccccccccccccccccccccccccccccccccccccccccc,\n}\n",
        },
        .{
            .source = "x = a[lambda: a:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + cccc" ++
                "cccccccccccccccccccccccccccccccccccccccccc]\n",
            .wanted = "x = a[\n    lambda: a : bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "b\n    + cccccccccccccccccccccccccccccccccccccccccccccc\n]\n",
        },
        .{
            .source = "x = a[lambda: a:lambda: b:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbb + cccccccccccccccccccccccccccccccccccc]\n",
            .wanted = "x = a[\n    lambda: a : lambda: b : bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb\n    + cccccccccccccccccccccccccccccccccccc\n]\n",
        },
        .{
            .source = "x = {lambda: lambda: a: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "b + cccccccccccccccccccccccccccccccccccccc}\n",
            .wanted = "x = {\n    lambda: lambda: a: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbb\n    + cccccccccccccccccccccccccccccccccccccc\n}\n",
        },
        .{
            .source = "x = {lambda: a: lambda: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "b + cccccccccccccccccccccccccccccccccccccc}\n",
            .wanted = "x = {\n    lambda: a: lambda: (\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb\n        + cccccccccccccccccccccccccccccccccccccc\n    )\n}\n",
        },
        .{
            .source = "x = {lambda: a: \"ssssssssssssssssssssssssssssssssssssssssss\" \"tttttttt" ++
                "tttttttttttttttttttttttttttttttttttttttttttt\"}\n",
            .wanted = "x = {\n    lambda: a: \"ssssssssssssssssssssssssssssssssssssssssss\"\n   " ++
                " \"tttttttttttttttttttttttttttttttttttttttttttttttttttt\"\n}\n",
        },
        .{
            .source = "x = {lambda: a: \"ssssssssssssssssssssssssssssssssssssssssss\" r\"ttttttt" ++
                "ttttttttttttttttttttttttttttttttttttttttttttt\"}\n",
            .wanted = "x = {\n    lambda: a: \"ssssssssssssssssssssssssssssssssssssssssss\"\n   " ++
                " r\"tttttttttttttttttttttttttttttttttttttttttttttttttttt\"\n}\n",
        },
        .{
            .source = "x = {lambda: a: b + \"ssssssssssssssssssssssssssssssssssssssss\" \"tttttt" ++
                "ttttttttttttttttttttttttttttttttttttttttttt\"}\n",
            .wanted = "x = {\n    lambda: a: b + \"ssssssssssssssssssssssssssssssssssssssss\"\n " ++
                "   \"ttttttttttttttttttttttttttttttttttttttttttttttttt\"\n}\n",
        },
        .{
            .source = "x = {lambda: a: b(c,) for d in e}\n",
            .wanted = "x = {\n    lambda: a: b(\n        c,\n    )\n    for d in e\n}\n",
        },
        .{
            .source = "x = {lambda: a: b +  # n\n    c}\n",
            .wanted = "x = {\n    lambda: a: b  # n\n    + c\n}\n",
        },
        .{
            .source = "x = {lambda: a: b\n    # n\n    + c}\n",
            .wanted = "x = {\n    lambda: a: b\n    # n\n    + c\n}\n",
        },
        .{ .source = "x = f\"{(lambda: a)():>10}\"\n" },
        .{ .source = "x = a[lambda: a:b.c]\n", .wanted = "x = a[lambda: a : b.c]\n" },
        .{ .source = "x = {lambda: a: b if c else d}\n" },
        .{
            .source = "x = {lambda: a: (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + ccc" ++
                "ccccccccccccccccccccccccccccccccccccccccccc)}\n",
            .wanted = "x = {\n    lambda: a: (\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbb\n        + cccccccccccccccccccccccccccccccccccccccccccccc\n    )\n}\n",
        },
        .{
            .source = "x = {b if c else lambda: a: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb + cccccccccccccccccccccccccccccccccccc}\n",
            .wanted = "x = {\n    b if c else lambda: a: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb\n    + cccccccccccccccccccccccccccccccccccc\n}\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a yield value that breaks keeps the parentheses around its operators" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def q():\n    x: a = yield f(b,).c + d\n",
            .wanted = "def q():\n    x: a = (\n        yield f(\n            b,\n        ).c\n  " ++
                "      + d\n    )\n",
        },
        .{
            .source = "def q():\n    x: a = (yield f(b,).c + d)\n",
            .wanted = "def q():\n    x: a = (\n        yield f(\n            b,\n        ).c\n  " ++
                "      + d\n    )\n",
        },
        .{
            .source = "def q():\n    x: a = (yield a.b(b,).c(d).e(g) + d)\n",
            .wanted = "def q():\n    x: a = (\n        yield a.b(\n            b,\n        )\n  " ++
                "      .c(d)\n        .e(g)\n        + d\n    )\n",
        },
        .{
            .source = "def q():\n    x: a = (yield f(b,) + c)\n",
            .wanted = "def q():\n    x: a = (\n        yield f(\n            b,\n        )\n    " ++
                "    + c\n    )\n",
        },
        .{
            .source = "def q():\n    x: a = (yield a[b, c,] + d)\n",
            .wanted = "def q():\n    x: a = (\n        yield a[\n            b,\n            c," ++
                "\n        ]\n        + d\n    )\n",
        },
        .{
            .source = "def q():\n    x = (yield f(b,).c + d)\n",
            .wanted = "def q():\n    x = (\n        yield f(\n            b,\n        ).c\n     " ++
                "   + d\n    )\n",
        },
        .{
            .source = "def q():\n    x = (yield from f(b,) and c)\n",
            .wanted = "def q():\n    x = (\n        yield from f(\n            b,\n        )\n  " ++
                "      and c\n    )\n",
        },
        .{
            .source = "def q():\n    x = yield f(b,) and c\n",
            .wanted = "def q():\n    x = (\n        yield f(\n            b,\n        )\n       " ++
                " and c\n    )\n",
        },
        .{
            .source = "def q():\n    x = (yield from f(b,) == c)\n",
            .wanted = "def q():\n    x = (\n        yield from f(\n            b,\n        )\n  " ++
                "      == c\n    )\n",
        },
        .{
            .source = "def q():\n    x = (yield [b,] + c)\n",
            .wanted = "def q():\n    x = (\n        yield [\n            b,\n        ]\n        " ++
                "+ c\n    )\n",
        },
        .{
            .source = "def q():\n    x = (yield not f(b,))\n",
            .wanted = "def q():\n    x = yield not f(\n        b,\n    )\n",
        },
        .{
            .source = "def q():\n    x = (yield not f(b,) + c)\n",
            .wanted = "def q():\n    x = (\n        yield not f(\n            b,\n        )\n   " ++
                "     + c\n    )\n",
        },
        .{
            .source = "def q():\n    x = yield f(b,) + \"s\" \"t\"\n",
            .wanted = "def q():\n    x = (\n        yield f(\n            b,\n        )\n       " ++
                " + \"s\"\n        \"t\"\n    )\n",
        },
        .{
            .source = "def q():\n    x = (yield a[b, c,] + d)\n",
            .wanted = "def q():\n    x = (\n        yield a[\n            b,\n            c,\n  " ++
                "      ]\n        + d\n    )\n",
        },
        .{
            .source = "def q():\n    x = y = (yield await f(b,) + c)\n",
            .wanted = "def q():\n    x = y = (\n        yield await f(\n            b,\n        " ++
                ")\n        + c\n    )\n",
        },
        .{
            .source = "def q():\n    x = y = (yield f(b,) == c)\n",
            .wanted = "def q():\n    x = y = (\n        yield f(\n            b,\n        )\n   " ++
                "     == c\n    )\n",
        },
        .{
            .source = "def q():\n    x = y = yield f(b,) + c\n",
            .wanted = "def q():\n    x = y = (\n        yield f(\n            b,\n        )\n   " ++
                "     + c\n    )\n",
        },
        .{
            .source = "def q():\n    x = y = (yield not f(b,) + c)\n",
            .wanted = "def q():\n    x = y = (\n        yield not f(\n            b,\n        )" ++
                "\n        + c\n    )\n",
        },
        .{
            .source = "def q():\n    x = y = (yield f(b,) if c else d)\n",
            .wanted = "def q():\n    x = y = (\n        yield f(\n            b,\n        )\n   " ++
                "     if c\n        else d\n    )\n",
        },
        .{
            .source = "def q():\n    x += (yield await f(b,) + c)\n",
            .wanted = "def q():\n    x += (\n        yield await f(\n            b,\n        )\n" ++
                "        + c\n    )\n",
        },
        .{
            .source = "def q():\n    x += yield f(b,) and c\n",
            .wanted = "def q():\n    x += (\n        yield f(\n            b,\n        )\n      " ++
                "  and c\n    )\n",
        },
        .{
            .source = "def q():\n    x += (yield [b,] + c)\n",
            .wanted = "def q():\n    x += (\n        yield [\n            b,\n        ]\n       " ++
                " + c\n    )\n",
        },
        .{
            .source = "def q():\n    x += yield f(b,) + \"s\" \"t\"\n",
            .wanted = "def q():\n    x += (\n        yield f(\n            b,\n        )\n      " ++
                "  + \"s\"\n        \"t\"\n    )\n",
        },
        .{
            .source = "def q():\n    x += (yield f(b,) if c else d)\n",
            .wanted = "def q():\n    x += (\n        yield f(\n            b,\n        )\n      " ++
                "  if c\n        else d\n    )\n",
        },
        .{
            .source = "def q():\n    yield from f(b,) and c\n",
            .wanted = "def q():\n    yield from (\n        f(\n            b,\n        )\n      " ++
                "  and c\n    )\n",
        },
        .{
            .source = "def q():\n    (yield aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbb) + c)\n",
            .wanted = "def q():\n    (\n        yield aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(\n " ++
                "           bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n        )\n        + c\n " ++
                "   )\n",
        },
        .{
            .source = "def q():\n    (yield f(b,) + \"s\" \"t\")\n",
            .wanted = "def q():\n    (\n        yield f(\n            b,\n        )\n        + " ++
                "\"s\"\n        \"t\"\n    )\n",
        },
        .{
            .source = "def q():\n    g((yield f(b,).c + d))\n",
            .wanted = "def q():\n    g(\n        (\n            yield f(\n                b,\n  " ++
                "          ).c\n            + d\n        )\n    )\n",
        },
        .{
            .source = "def q():\n    g((yield from f(b,) if c else d))\n",
            .wanted = "def q():\n    g(\n        (\n            yield from f(\n                b" ++
                ",\n            )\n            if c\n            else d\n        )\n    )\n",
        },
        .{
            .source = "def q():\n    return (yield from f(b,) + \"s\" \"t\")\n",
            .wanted = "def q():\n    return (\n        yield from f(\n            b,\n        )" ++
                "\n        + \"s\"\n        \"t\"\n    )\n",
        },
        .{
            .source = "def q():\n    return (yield \"s\" \"t\" + f(b,))\n",
            .wanted = "def q():\n    return (\n        yield \"s\"\n        \"t\"\n        + f(" ++
                "\n            b,\n        )\n    )\n",
        },
        .{
            .source = "def q():\n    x[0] = (yield await f(b,) + c)\n",
            .wanted = "def q():\n    x[0] = (\n        yield await f(\n            b,\n        )" ++
                "\n        + c\n    )\n",
        },
        .{
            .source = "def q():\n    x[0] = (yield [b,] + c)\n",
            .wanted = "def q():\n    x[0] = (\n        yield [\n            b,\n        ]\n     " ++
                "   + c\n    )\n",
        },
        .{
            .source = "def q():\n    x[0] = yield f(b,) + \"s\" \"t\"\n",
            .wanted = "def q():\n    x[0] = (\n        yield f(\n            b,\n        )\n    " ++
                "    + \"s\"\n        \"t\"\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a held comment takes the layout ruff settles on when its first pass moves" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n    return (not  # n\n    b[c:d])\n",
            .wanted = "def f():\n    return (\n        not b[  # n\n            c:d\n        ]\n" ++
                "    )\n",
        },
        .{
            .source = "x = (-  # n\n b[c:d] ** e)\n",
            .wanted = "x = -(  # n\n    b[c:d] ** e\n)\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in not b[c:d]:\n    pass\n",
            .wanted = "for [a, b] in (\n    not b[  # n\n        c:d\n    ]\n):\n    pass\n",
        },
        .{
            .source = "x = (not  # n\n [b[c:d]])\n",
            .wanted = "x = (\n    not [  # n\n        b[c:d]\n    ]\n)\n",
        },
        .{
            .source = "x = (not  # n\n {b: c[d:e]})\n",
            .wanted = "x = (\n    not {  # n\n        b: c[d:e]\n    }\n)\n",
        },
        .{
            .source = "x = (not  # n\n b[c, d:e])\n",
            .wanted = "x = (\n    not b[  # n\n        c, d:e\n    ]\n)\n",
        },
        .{
            .source = "x = (not  # n\n b[lambda: c, d:e])\n",
            .wanted = "x = (\n    not b[  # n\n        lambda: c, d:e\n    ]\n)\n",
        },
        .{
            .source = "x = (not  # n\n    [a for b in c if d in 'x' 'y'])\n",
            .wanted = "x = (\n    not [  # n\n        a for b in c if d in \"xy\"\n    ]\n)\n",
        },
        .{
            .source = "x = (not  # n\n    [a for b in c in 'x' 'y'])\n",
            .wanted = "x = (\n    not [  # n\n        a for b in c in \"xy\"\n    ]\n)\n",
        },
        .{
            .source = "x = (a and not  # n\n    b)\n",
            .wanted = "x = (\n    a and not b  # n\n)\n",
        },
        .{
            .source = "x = (a if b else not  # n\n    c)\n",
            .wanted = "x = (\n    a if b else not c  # n\n)\n",
        },
        .{ .source = "x = (a ** -  # n\n    b)\n", .wanted = "x = (\n    a**-b  # n\n)\n" },
        .{ .source = "x = (a + -  # n\n    b)\n", .wanted = "x = (\n    a + -b  # n\n)\n" },
        .{
            .source = "x = (-  # n\n    a[-  # m\n    b])\n",
            .wanted = "x = (\n    -a[  # n\n        -b  # m\n    ]\n)\n",
        },
        .{
            .source = "def f(x) -> (a + -  # n\n    b):\n    pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    a + -b  # n\n):\n    pass\n",
        },
        .{
            .source = "def f() -> (not  # n\n    a(  # m\n    b)):\n    pass\n",
            .wanted = "def f() -> not a(  # n  # m\n    b\n):\n    pass\n",
        },
        .{
            .source = "def f() -> (not  # n\n    a(b  # m\n    )):\n    pass\n",
            .wanted = "def f() -> not a(  # n\n    b  # m\n):\n    pass\n",
        },
        .{
            .source = "def f() -> (not  # n\n    [a,]):\n    pass\n",
            .wanted = "def f() -> (\n    not [  # n\n        a,\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f() -> (not  # n\n    [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb]):\n    pass\n",
            .wanted = "def f() -> (\n    not [  # n\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaa,\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n    ]\n)" ++
                ":\n    pass\n",
        },
        .{
            .source = "def f() -> (~  # n\n    [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb]): ...\n",
            .wanted = "def f() -> (\n    ~[  # n\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaa,\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n    ]\n): ." ++
                "..\n",
        },
        .{
            .source = "def f(  # o\n    ) -> (-  # n\n    a[b:c]):\n    pass\n",
            .wanted = "def f(  # o\n) -> (\n    -a[  # n\n        b:c\n    ]\n):\n    pass\n",
        },
        .{
            .source = "x: (not  # n\n    a(  # m\n    b)) = b\n",
            .wanted = "x: not a(  # n  # m\n    b\n) = b\n",
        },
        .{
            .source = "x: (not  # n\n    a(b  # m\n    )) = b\n",
            .wanted = "x: not a(  # n\n    b  # m\n) = b\n",
        },
        .{
            .source = "x: (not  # n\n    [a,])\n",
            .wanted = "x: (\n    not [  # n\n        a,\n    ]\n)\n",
        },
        .{
            .source = "x: (not  # n\n    [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb])\n",
            .wanted = "x: (\n    not [  # n\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "a,\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n    ]\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a held comment near the line limit takes the layout that fits" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "while (not  # n\n    cccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccc):\n    pass\n",
            .wanted = "while not ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccc:  # n\n    pass\n",
        },
        .{
            .source = "while (not  # n\n    cccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccc):\n    pass\n",
            .wanted = "while (\n    not cccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccc  # n\n):\n    pass\n",
        },
        .{
            .source = "while (not  # n\n    cccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccccc):\n    pass\n",
            .wanted = "while (\n    not cccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccc  # n\n):\n    pass\n",
        },
        .{
            .source = "while (not  # n\n    cccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccccccc):\n    pass\n",
            .wanted = "while (\n    not cccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccc\n):  # n\n    pass\n",
        },
        .{
            .source = "xx = (not  # n\n    ccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccc)\n",
            .wanted = "xx = not cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccc  # n\n",
        },
        .{
            .source = "xx = (not  # n\n    ccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccccc)\n",
            .wanted = "xx = (\n    not ccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccc  # n\n)\n",
        },
        .{
            .source = "xx = (not  # n\n    ccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccccc)\n",
            .wanted = "xx = (\n    not ccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccc\n)  # n\n",
        },
        .{
            .source = "x[y] = (not  # n\n    ccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccc)\n",
            .wanted = "x[y] = not cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccc  # n\n",
        },
        .{
            .source = "x[y] = (not  # n\n    ccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccccc)\n",
            .wanted = "x[\n    y\n] = not cccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccc  # n\n",
        },
        .{
            .source = "x[y] = (not  # n\n    ccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccccccc)\n",
            .wanted = "x[\n    y\n] = (\n    not ccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccccccccccc\n)  # n\n",
        },
        .{
            .source = "x = y = (not  # n\n    cccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccc)\n",
            .wanted = "x = y = not ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccc  # n\n",
        },
        .{
            .source = "x = y = (not  # n\n    cccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccccc)\n",
            .wanted = "x = (\n    y\n) = not ccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccc  # n\n",
        },
        .{
            .source = "for x in (not  # n\n    ccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccc):\n    pass\n",
            .wanted = "for x in not cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccc:  # n\n    pass\n",
        },
        .{
            .source = "for x in (not  # n\n    ccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccc):\n    pass\n",
            .wanted = "for (\n    x\n) in not cccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccc:  # n\n    pass\n",
        },
        .{
            .source = "return (not  # n\n    ccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccc)\n",
            .wanted = "return not cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccc  # n\n",
        },
        .{
            .source = "return (not  # n\n    ccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccccc)\n",
            .wanted = "return (\n    not ccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccc  # n\n)\n",
        },
        .{
            .source = "return (not  # n\n    ccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccccccc)\n",
            .wanted = "return (\n    not ccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccc\n)  # n\n",
        },
        .{
            .source = "with (not  # n\n    ccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccc) as e:\n    pass\n",
            .wanted = "with not cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccc as e:  # n\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    ccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccc) as e:\n    pass\n",
            .wanted = "with (\n    not ccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccc  # n\n) as e:\n    pass\n",
        },
        .{
            .source = "with (not  # n\n    ccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccc) as e:\n    pass\n",
            .wanted = "with (\n    not ccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccc  # n\n) as e:\n    pass\n",
        },
        .{
            .source = "return_ = (\n    -ccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccc[  # n\n        d\n    ]\n)\n",
        },
        .{
            .source = "return_ = (\n    -ccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccc[  # n\n        d\n    ]\n)\n",
        },
        .{
            .source = "return_ = (\n    -ccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccccc[  # n\n        d\n    ]\n)\n",
        },
        .{
            .source = "return_ = (\n    -ccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccccc[  # n\n        d\n    ]\n)\n",
        },
        .{
            .source = "for x in (\n    -cccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccc[  # n\n        d\n    ]\n):\n    pass\n",
        },
        .{
            .source = "for x in (\n    -cccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccc[  # n\n        d\n    ]\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

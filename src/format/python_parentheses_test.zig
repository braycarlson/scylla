const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a yield value that splits its own brackets is not parenthesized" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d64: [64]u8 = @splat('d');
    const d72: [72]u8 = @splat('d');
    const d73: [73]u8 = @splat('d');
    const d74: [74]u8 = @splat('d');
    const d76: [76]u8 = @splat('d');
    const d77: [77]u8 = @splat('d');
    const d78: [78]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "def f():\n    yield " ++ d78 ++ "(b)\n",
            .wanted = "def f():\n    yield " ++ d78 ++ "(\n        b\n    )\n",
        },
        .{
            .source = "def f():\n    yield " ++ d78 ++ "[b]\n",
            .wanted = "def f():\n    yield " ++ d78 ++ "[\n        b\n    ]\n",
        },
        .{
            .source = "def f():\n    yield a." ++ d76 ++ "(b)\n",
            .wanted = "def f():\n    yield a." ++ d76 ++ "(\n        b\n    )\n",
        },
        .{
            .source = "def f():\n    yield from " ++ d73 ++ "(b)\n",
            .wanted = "def f():\n    yield from " ++ d73 ++ "(\n        b\n    )\n",
        },
        .{
            .source = "def f():\n    yield from " ++ d73 ++ "[b]\n",
            .wanted = "def f():\n    yield from " ++ d73 ++ "[\n        b\n    ]\n",
        },
        .{
            .source = "async def f():\n    yield await " ++ d72 ++ "(b)\n",
            .wanted = "async def f():\n    yield await (\n        " ++ d72 ++ "(b)\n    )\n",
        },
        .{
            .source = "def f():\n    yield not " ++ d74 ++ "(b)\n",
            .wanted = "def f():\n    yield not " ++ d74 ++ "(\n        b\n    )\n",
        },
        .{
            .source = "def f():\n    yield -" ++ d77 ++ "(b)\n",
            .wanted = "def f():\n    yield -" ++ d77 ++ "(\n        b\n    )\n",
        },
        .{
            .source = "def f():\n    yield a + " ++ d78 ++ "\n",
            .wanted = "def f():\n    yield (\n        a\n        + " ++ d78 ++ "\n    )\n",
        },
        .{
            .source = "def f():\n    yield a.b(c).d(e)." ++ d64 ++ "(f)\n",
            .wanted = "def f():\n    yield (\n        a.b(c).d(e)." ++ d64 ++ "(f)\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a raise value takes its parentheses when a bracketed cause overflows" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d20: [20]u8 = @splat('d');
    const d30: [30]u8 = @splat('d');
    const d32: [32]u8 = @splat('d');
    const d40: [40]u8 = @splat('d');
    const d60: [60]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "def f():\n    raise a + " ++ d40 ++ " from " ++ d30 ++ "(b)\n",
            .wanted = "def f():\n    raise (\n        a + " ++ d40 ++ "\n    ) from " ++ d30 ++
                "(b)\n",
        },
        .{
            .source = "def f():\n    raise a + " ++ d20 ++ " from " ++ d60 ++ "(b)\n",
            .wanted = "def f():\n    raise (\n        a + " ++ d20 ++ "\n    ) from " ++ d60 ++
                "(b)\n",
        },
        .{
            .source = "def f():\n    raise a or " ++ d40 ++ " from " ++ d30 ++ "(b)\n",
            .wanted = "def f():\n    raise (\n        a or " ++ d40 ++ "\n    ) from " ++ d30 ++
                "(b)\n",
        },
        .{
            .source = "def f():\n    raise a < " ++ d40 ++ " from " ++ d30 ++ "(b)\n",
            .wanted = "def f():\n    raise (\n        a < " ++ d40 ++ "\n    ) from " ++ d30 ++
                "(b)\n",
        },
        .{
            .source = "def f():\n    raise a if b else " ++ d32 ++ " from " ++ d30 ++ "(b)\n",
            .wanted = "def f():\n    raise (\n        a if b else " ++ d32 ++ "\n    ) from " ++
                d30 ++ "(b)\n",
        },
        .{ .source = "def f():\n    raise a + " ++ d20 ++ " from " ++ d40 ++ "(b)\n" },
        .{
            .source = "def f():\n    raise a + " ++ d40 ++ " from " ++ d20 ++ "(b)  # comment\n",
            .wanted = "def f():\n    raise a + " ++ d40 ++ " from " ++ d20 ++
                "(\n        b\n    )  # comment\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a raise value takes its parentheses before a cause with trailers" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d26: [26]u8 = @splat('d');
    const d30: [30]u8 = @splat('d');
    const d40: [40]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "def f():\n    raise a + " ++ d40 ++ " from " ++ d26 ++ ".e(f)\n",
            .wanted = "def f():\n    raise (\n        a + " ++ d40 ++ "\n    ) from " ++ d26 ++
                ".e(f)\n",
        },
        .{
            .source = "def f():\n    raise a + " ++ d40 ++ " from " ++ d30 ++ "[b]\n",
            .wanted = "def f():\n    raise (\n        a + " ++ d40 ++ "\n    ) from " ++ d30 ++
                "[b]\n",
        },
        .{
            .source = "def f():\n    raise a.b(c) + d(e) + " ++ d30 ++ " from " ++ d30 ++ "(b)\n",
            .wanted = "def f():\n    raise (\n        a.b(c) + d(e) + " ++ d30 ++
                "\n    ) from " ++ d30 ++ "(b)\n",
        },
        .{
            .source = "def f():\n    raise a + " ++ d40 ++ " from " ++ d30 ++ "(" ++ d40 ++ ")\n",
            .wanted = "def f():\n    raise (\n        a + " ++ d40 ++ "\n    ) from " ++
                d30 ++ "(" ++ d40 ++ ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a raise value takes its parentheses before an awaited or negated cause" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d30: [30]u8 = @splat('d');
    const d36: [36]u8 = @splat('d');
    const d40: [40]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "async def f():\n    raise a + " ++ d36 ++ " from await " ++ d30 ++ "(b)\n",
            .wanted = "async def f():\n    raise (\n        a + " ++ d36 ++
                "\n    ) from await " ++ d30 ++ "(b)\n",
        },
        .{
            .source = "def f():\n    raise a + " ++ d36 ++ " from not " ++ d30 ++ "(b)\n",
            .wanted = "def f():\n    raise (\n        a + " ++ d36 ++ "\n    ) from not " ++ d30 ++
                "(b)\n",
        },
        .{
            .source = "async def f():\n    raise " ++ d30 ++ "(b) from await " ++ d40 ++ "(c)\n",
            .wanted = "async def f():\n    raise " ++ d30 ++ "(\n        b\n    ) from await " ++
                d40 ++ "(c)\n",
        },
        .{
            .source = "async def f():\n    raise a + " ++ d40 ++ " from await " ++ d30 ++ "\n",
            .wanted = "async def f():\n    raise (\n        a + " ++ d40 ++ "\n    ) from await " ++
                d30 ++ "\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a yield over a commented bracket keeps the parentheses ruff keeps" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n    x = (yield b + a[  # c\n    d])\n",
            .wanted = "def f():\n    x = (\n        yield b\n        + a[  # c\n" ++
                "            d\n        ]\n    )\n",
        },
        .{
            .source = "def f():\n    x = (yield x + a\n# c\n[d])\n",
            .wanted = "def f():\n    x = (\n        yield x\n        + a[\n" ++
                "            # c\n            d\n        ]\n    )\n",
        },
        .{
            .source = "def f():\n    x = (yield from b + a[  # c\n    d])\n",
            .wanted = "def f():\n    x = (\n        yield from b\n        + a[  # c\n" ++
                "            d\n        ]\n    )\n",
        },
        .{
            .source = "def f():\n    x += (yield b + a[  # c\n    d])\n",
            .wanted = "def f():\n    x += (\n        yield b\n        + a[  # c\n" ++
                "            d\n        ]\n    )\n",
        },
        .{
            .source = "def f():\n    x: int = (yield b + a[  # c\n    d])\n",
            .wanted = "def f():\n    x: int = (\n        yield b\n        + a[  # c\n" ++
                "            d\n        ]\n    )\n",
        },
        .{
            .source = "def f():\n    x = (yield 's' 't'[  # c\n    d])\n",
            .wanted = "def f():\n    x = yield \"st\"[  # c\n        d\n    ]\n",
        },
        .{
            .source = "def f():\n    x = (yield 's' 't'\n# c\n[d])\n",
            .wanted = "def f():\n    x = yield \"st\"[\n        # c\n        d\n    ]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a yield over a commented call keeps the parentheses only where ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d60: [60]u8 = @splat('d');
    const d76: [76]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "def f():\n    x = (yield a[  # c\n    d] + b)\n",
            .wanted = "def f():\n    x = (\n        yield a[  # c\n            d\n" ++
                "        ]\n        + b\n    )\n",
        },
        .{
            .source = "def f():\n    x = (yield a(  # c\n    d) + b)\n",
            .wanted = "def f():\n    x = (\n        yield a(  # c\n            d\n" ++
                "        )\n        + b\n    )\n",
        },
        .{
            .source = "def f():\n    x = (yield b + e + a(  # c\n    d))\n",
            .wanted = "def f():\n    x = (\n        yield b\n        + e\n" ++
                "        + a(  # c\n            d\n        )\n    )\n",
        },
        .{
            .source = "def f():\n    x = (yield b + a(  # c\n    d).e)\n",
            .wanted = "def f():\n    x = (\n        yield b\n" ++
                "        + a(  # c\n            d\n        ).e\n    )\n",
        },
        .{
            .source = "def f():\n    x = (yield b + a(" ++ d76 ++ "  # c\n    ))\n",
            .wanted = "def f():\n    x = (\n        yield b\n        + a(\n            " ++
                d76 ++ "  # c\n        )\n    )\n",
        },
        .{
            .source = "def f():\n    x = (yield b + a(  # c\n    d))\n",
            .wanted = "def f():\n    x = yield b + a(  # c\n        d\n    )\n",
        },
        .{
            .source = "def f():\n    x = (yield b + a(" ++ d60 ++ "  # c\n    ))\n",
            .wanted = "def f():\n    x = yield b + a(\n        " ++ d60 ++ "  # c\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented operand in parentheses nests the expression as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d68: [68]u8 = @splat('d');
    const d70: [70]u8 = @splat('d');
    const d72: [72]u8 = @splat('d');
    const d78: [78]u8 = @splat('d');
    const d80: [80]u8 = @splat('d');
    const d90: [90]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "x = (a[" ++ d72 ++ "]  # c\n) + d\n",
            .wanted = "x = (\n    (\n        a[" ++ d72 ++ "]  # c\n    )\n    + d\n)\n",
        },
        .{
            .source = "x = (" ++ d80 ++ "  # c\n) + d\n",
            .wanted = "x = (\n    (\n        " ++ d80 ++ "  # c\n    )\n    + d\n)\n",
        },
        .{
            .source = "x = (" ++ d78 ++ "  # c\n) + d\n",
            .wanted = "x = (\n    " ++ d78 ++ "  # c\n) + d\n",
        },
        .{
            .source = "x = (" ++ d70 ++ "  # c\n) if d else e\n",
            .wanted = "x = (\n    (\n        " ++ d70 ++ "  # c\n    )\n    if d\n    else e\n)\n",
        },
        .{
            .source = "(a[b]  # c\n) + d\n",
            .wanted = "(\n    (\n        a[b]  # c\n    )\n    + d\n)\n",
        },
        .{
            .source = "(a[" ++ d90 ++ "]) + d\n",
            .wanted = "(\n    (\n        a[\n            " ++ d90 ++
                "\n        ]\n    )\n    + d\n)\n",
        },
        .{
            .source = "def f():\n    return (a[" ++ d68 ++ "]  # c\n    ) + d\n",
            .wanted = "def f():\n    return (\n        (\n            a[" ++ d68 ++
                "]  # c\n        )\n        + d\n    )\n",
        },
        .{
            .source = "def f():\n    x = (a[" ++ d70 ++ "]  # c\n    ) + d\n",
            .wanted = "def f():\n    x = (\n        (\n            a[\n" ++
                "                " ++ d70 ++
                "\n            ]  # c\n        )\n        + d\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented right operand or a long tail nests the expression as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d40: [40]u8 = @splat('d');
    const d72: [72]u8 = @splat('d');
    const d80: [80]u8 = @splat('d');
    const e86: [86]u8 = @splat('e');

    const cases = [_]Case{
        .{
            .source = "x = d + (a[" ++ d72 ++ "]  # c\n)\n",
            .wanted = "x = (\n    d\n    + (\n        a[" ++ d72 ++ "]  # c\n    )\n)\n",
        },
        .{
            .source = "x = d + (" ++ d80 ++ "  # c\n)\n",
            .wanted = "x = (\n    d\n    + (\n        " ++ d80 ++ "  # c\n    )\n)\n",
        },
        .{
            .source = "x = (" ++ d40 ++ "  # c\n) + " ++ e86 ++ "\n",
            .wanted = "x = (\n    (\n        " ++ d40 ++ "  # c\n    )\n    + " ++ e86 ++ "\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment inside a call keeps the parentheses omitted only when its line fits" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const c70: [70]u8 = @splat('c');
    const c80: [80]u8 = @splat('c');
    const d78: [78]u8 = @splat('d');
    const d80: [80]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "x = e + f(" ++ d80 ++ "  # c\n)\n",
            .wanted = "x = (\n    e\n    + f(\n        " ++ d80 ++ "  # c\n    )\n)\n",
        },
        .{
            .source = "x = f(" ++ d80 ++ "  # c\n) + e\n",
            .wanted = "x = (\n    f(\n        " ++ d80 ++ "  # c\n    )\n    + e\n)\n",
        },
        .{
            .source = "x = [" ++ d80 ++ "  # c\n] + e\n",
            .wanted = "x = (\n    [\n        " ++ d80 ++ "  # c\n    ]\n    + e\n)\n",
        },
        .{
            .source = "x = e + f(  # " ++ c80 ++ "\n    d)\n",
            .wanted = "x = (\n    e\n    + f(  # " ++ c80 ++ "\n        d\n    )\n)\n",
        },
        .{
            .source = "x = e + f(  # " ++ c70 ++ "\n    d)\n",
            .wanted = "x = e + f(  # " ++ c70 ++ "\n    d\n)\n",
        },
        .{
            .source = "x = e + f(a=" ++ d78 ++ "  # c\n)\n",
            .wanted = "x = (\n    e\n    + f(\n        a=" ++ d78 ++ "  # c\n    )\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a long comment inside a bracket nests the expression unless it is a pragma" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const c50: [50]u8 = @splat('c');
    const d40: [40]u8 = @splat('d');
    const d80: [80]u8 = @splat('d');
    const e80: [80]u8 = @splat('e');

    const cases = [_]Case{
        .{
            .source = "x = e + f(" ++ d40 ++ ", " ++ e80 ++ "  # c\n)\n",
            .wanted = "x = (\n    e\n    + f(\n        " ++ d40 ++ ",\n        " ++ e80 ++
                ",  # c\n    )\n)\n",
        },
        .{
            .source = "x = (" ++ d40 ++ "  # " ++ c50 ++ "\n) + d\n",
            .wanted = "x = (\n    (\n        " ++ d40 ++ "  # " ++ c50 ++ "\n    )\n    + d\n)\n",
        },
        .{
            .source = "x = (" ++ d80 ++ "  # noqa: E501\n) + d\n",
            .wanted = "x = (\n    " ++ d80 ++ "  # noqa: E501\n) + d\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an awaited operand in parentheses splits the target before the value" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d72: [72]u8 = @splat('d');
    const d74: [74]u8 = @splat('d');
    const d75: [75]u8 = @splat('d');
    const d76: [76]u8 = @splat('d');
    const d77: [77]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "async def f():\n    x[y] = await (" ++ d77 ++ ")\n",
            .wanted = "async def f():\n    x[\n        y\n    ] = await (\n        " ++ d77 ++
                "\n    )\n",
        },
        .{
            .source = "async def f():\n    x[y] = yield await " ++ d77 ++ "\n",
            .wanted = "async def f():\n    x[\n        y\n    ] = yield await (\n        " ++ d77 ++
                "\n    )\n",
        },
        .{
            .source = "async def f():\n    x = y = yield await " ++ d76 ++ "\n",
            .wanted = "async def f():\n    x = (\n        y\n    ) = yield await (\n" ++
                "        " ++ d76 ++ "\n    )\n",
        },
        .{
            .source = "async def f():\n    x = y = await (" ++ d76 ++ ")\n",
            .wanted = "async def f():\n    x = (\n        y\n    ) = await (\n        " ++ d76 ++
                "\n    )\n",
        },
        .{
            .source = "async def f():\n    x[y] += await (" ++ d76 ++ ")\n",
            .wanted = "async def f():\n    x[\n        y\n    ] += await (\n        " ++ d76 ++
                "\n    )\n",
        },
        .{
            .source = "async def f():\n    x[y]: int = await (" ++ d72 ++ ")\n",
            .wanted = "async def f():\n    x[\n        y\n    ]: int = await (\n        " ++ d72 ++
                "\n    )\n",
        },
        .{
            .source = "async def f():\n    x(y).z = await (" ++ d74 ++ ")\n",
            .wanted = "async def f():\n    x(\n        y\n    ).z = await (\n        " ++ d74 ++
                "\n    )\n",
        },
        .{
            .source = "async def f():\n    x, y = await (" ++ d77 ++ ")\n",
            .wanted = "async def f():\n    (\n        x,\n        y,\n    ) = await (\n" ++
                "        " ++ d77 ++ "\n    )\n",
        },
        .{
            .source = "async def f():\n    [x, y] = await (" ++ d75 ++ ")\n",
            .wanted = "async def f():\n    [\n        x,\n        y,\n    ] = await (\n" ++
                "        " ++ d75 ++ "\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an awaited primary in parentheses splits the target before the value" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d70: [70]u8 = @splat('d');
    const d73: [73]u8 = @splat('d');
    const d75: [75]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "async def f():\n    x[y] = await (a.b." ++ d73 ++ ")\n",
            .wanted = "async def f():\n    x[\n        y\n    ] = await (\n        a.b." ++ d73 ++
                "\n    )\n",
        },
        .{
            .source = "async def f():\n    x[y] = await (\"" ++ d75 ++ "\")\n",
            .wanted = "async def f():\n    x[\n        y\n    ] = await (\n        \"" ++ d75 ++
                "\"\n    )\n",
        },
        .{
            .source = "async def f():\n    x[y] = await ((" ++ d75 ++ "))\n",
            .wanted = "async def f():\n    x[\n        y\n    ] = await (\n        " ++ d75 ++
                "\n    )\n",
        },
        .{
            .source = "async def f():\n    x[y] = await (" ++ d70 ++ ")  # comment\n",
            .wanted = "async def f():\n    x[\n        y\n    ] = await (\n        " ++
                d70 ++ "\n    )  # comment\n",
        },
        .{
            .source = "async def f():\n    x[y] = await (" ++ d70 ++ ")\n",
            .wanted = "async def f():\n    x[y] = await " ++ d70 ++ "\n",
        },
        .{
            .source = "async def f():\n    x[y] = await (" ++ d70 ++ ")(e)\n",
            .wanted = "async def f():\n    x[y] = await (\n        " ++ d70 ++ "\n    )(e)\n",
        },
        .{
            .source = "async def f():\n    x[y] = await (" ++ d70 ++ "  # c\n    )\n",
            .wanted = "async def f():\n    x[y] = await (\n        " ++ d70 ++ "  # c\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an awaited primary drops its parentheses when the split line fits" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d66: [66]u8 = @splat('d');
    const d68: [68]u8 = @splat('d');
    const d70: [70]u8 = @splat('d');
    const d73: [73]u8 = @splat('d');
    const d74: [74]u8 = @splat('d');
    const d75: [75]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "async def f():\n    x[y][z] = await (" ++ d74 ++ ")\n",
            .wanted = "async def f():\n    x[y][\n        z\n    ] = await " ++ d74 ++ "\n",
        },
        .{
            .source = "async def f():\n    x[y][z] = await (" ++ d75 ++ ")\n",
            .wanted = "async def f():\n    x[y][\n        z\n    ] = await (\n        " ++ d75 ++
                "\n    )\n",
        },
        .{
            .source = "async def f():\n    for x, y in await (" ++ d70 ++ "):\n        pass\n",
            .wanted = "async def f():\n    for (\n        x,\n        y,\n    ) in await " ++
                d70 ++ ":\n        pass\n",
        },
        .{
            .source = "async def f():\n    x[y] = await (\"" ++ d66 ++ "\".upper)\n",
            .wanted = "async def f():\n    x[\n        y\n    ] = await \"" ++ d66 ++ "\".upper\n",
        },
        .{
            .source = "async def f():\n    x[y][z] = yield await (" ++ d68 ++ ")\n",
            .wanted = "async def f():\n    x[y][\n        z\n    ] = yield await " ++ d68 ++ "\n",
        },
        .{
            .source = "async def f():\n    x[y][z] = await ((" ++ d74 ++ "))\n",
            .wanted = "async def f():\n    x[y][\n        z\n    ] = await " ++ d74 ++ "\n",
        },
        .{
            .source = "async def f():\n    x = y = await (" ++ d73 ++ ")\n",
            .wanted = "async def f():\n    x = (\n        y\n    ) = await " ++ d73 ++ "\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a delegated lambda takes the parentheses a yielded lambda takes" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d40: [40]u8 = @splat('d');
    const d60: [60]u8 = @splat('d');
    const d66: [66]u8 = @splat('d');
    const d70: [70]u8 = @splat('d');
    const d77: [77]u8 = @splat('d');
    const d97: [97]u8 = @splat('d');

    const cases = [_]Case{
        .{ .source = "def f():\n    yield from lambda: " ++ d60 ++ "\n" },
        .{
            .source = "def f():\n    yield from lambda: " ++ d66 ++ "\n",
            .wanted = "def f():\n    yield from (\n        lambda: " ++ d66 ++ "\n    )\n",
        },
        .{
            .source = "def f():\n    yield from lambda: " ++ d77 ++ "\n",
            .wanted = "def f():\n    yield from (\n        lambda: (\n            " ++ d77 ++
                "\n        )\n    )\n",
        },
        .{
            .source = "def f():\n    yield from lambda: " ++ d97 ++ "\n",
            .wanted = "def f():\n    yield from (\n        lambda: (\n            " ++ d97 ++
                "\n        )\n    )\n",
        },
        .{
            .source = "def f():\n    yield from lambda x, y: " ++ d70 ++ "\n",
            .wanted = "def f():\n    yield from (\n        lambda x, y: (\n            " ++
                d70 ++ "\n        )\n    )\n",
        },
        .{
            .source = "def f():\n    yield from lambda: " ++ d60 ++ "  # comment\n",
            .wanted = "def f():\n    yield from (\n        lambda: " ++ d60 ++
                "\n    )  # comment\n",
        },
        .{
            .source = "def f():\n    yield from lambda: " ++ d40 ++ " + " ++ d40 ++ "\n",
            .wanted = "def f():\n    yield from (\n        lambda: (\n            " ++ d40 ++
                "\n            + " ++ d40 ++ "\n        )\n    )\n",
        },
        .{
            .source = "def f():\n    yield from lambda: f(" ++ d70 ++ ")\n",
            .wanted = "def f():\n    yield from lambda: f(\n        " ++ d70 ++ "\n    )\n",
        },
        .{
            .source = "def f():\n    x = yield from lambda: " ++ d66 ++ "\n",
            .wanted = "def f():\n    x = (\n        yield from lambda: (\n            " ++
                d66 ++ "\n        )\n    )\n",
        },
        .{
            .source = "def f():\n    yield from (lambda: " ++ d70 ++ ")\n",
            .wanted = "def f():\n    yield from (\n        lambda: " ++ d70 ++ "\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a trailing comment stays outside the parentheses a lambda value takes" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d55: [55]u8 = @splat('d');
    const d60: [60]u8 = @splat('d');
    const d64: [64]u8 = @splat('d');
    const d66: [66]u8 = @splat('d');

    const cases = [_]Case{
        .{ .source = "def f():\n    yield lambda: " ++ d55 ++ "  # comment\n" },
        .{
            .source = "def f():\n    yield lambda: " ++ d60 ++ "  # comment\n",
            .wanted = "def f():\n    yield (\n        lambda: " ++ d60 ++ "\n    )  # comment\n",
        },
        .{
            .source = "def f():\n    yield lambda: " ++ d64 ++ "  # comment\n",
            .wanted = "def f():\n    yield (\n        lambda: " ++ d64 ++ "\n    )  # comment\n",
        },
        .{
            .source = "def f():\n    yield from lambda: " ++ d55 ++ "  # comment\n",
            .wanted = "def f():\n    yield from (\n        lambda: " ++ d55 ++
                "\n    )  # comment\n",
        },
        .{
            .source = "def f():\n    raise x from lambda: " ++ d60 ++ "  # comment\n",
            .wanted = "def f():\n    raise x from (\n        lambda: " ++ d60 ++
                "\n    )  # comment\n",
        },
        .{
            .source = "def f():\n    raise x from lambda: " ++ d66 ++ "  # comment\n",
            .wanted = "def f():\n    raise x from (\n        lambda: " ++ d66 ++
                "\n    )  # comment\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "empty class arguments with an end-of-line comment are dropped" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const c90: [90]u8 = @splat('c');

    const cases = [_]Case{
        .{ .source = "class A(  # c\n): pass\n", .wanted = "class A:  # c\n    pass\n" },
        .{
            .source = "def f():\n    class A(  # c\n    ): pass\n",
            .wanted = "def f():\n    class A:  # c\n        pass\n",
        },
        .{ .source = "class A(  # c\n):\n    x = 1\n", .wanted = "class A:  # c\n    x = 1\n" },
        .{
            .source = "class A(  # c\n):  # d\n    pass\n",
            .wanted = "class A:  # c  # d\n    pass\n",
        },
        .{ .source = "@d\nclass A(  # c\n): pass\n", .wanted = "@d\nclass A:  # c\n    pass\n" },
        .{
            .source = "class A(  # " ++ c90 ++ "\n): pass\n",
            .wanted = "class A:  # " ++ c90 ++ "\n    pass\n",
        },
        .{
            .source = "class A(\n    # c\n): pass\n",
            .wanted = "class A(\n    # c\n):\n    pass\n",
        },
        .{
            .source = "class A(  # c\n    # d\n): pass\n",
            .wanted = "class A(  # c\n    # d\n):\n    pass\n",
        },
        .{
            .source = "class A(  # c\n    B\n): pass\n",
            .wanted = "class A(  # c\n    B\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "empty class arguments after type parameters are dropped" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "class A[T](): pass\n", .wanted = "class A[T]:\n    pass\n" },
        .{ .source = "class A[T](  # c\n): pass\n", .wanted = "class A[T]:  # c\n    pass\n" },
        .{ .source = "class A[T](B): pass\n", .wanted = "class A[T](B):\n    pass\n" },
        .{ .source = "class A(): pass\n", .wanted = "class A:\n    pass\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented power under a unary operator keeps its parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "z = (not a  # c\n** y)\n", .wanted = "z = not (\n    a  # c\n    ** y\n)\n" },
        .{ .source = "z = (-a  # c\n** y)\n", .wanted = "z = -(\n    a  # c\n    ** y\n)\n" },
        .{ .source = "z = (~a  # c\n** y)\n", .wanted = "z = ~(\n    a  # c\n    ** y\n)\n" },
        .{ .source = "z = (+a  # c\n** y)\n", .wanted = "z = +(\n    a  # c\n    ** y\n)\n" },
        .{
            .source = "z = (not a\n# c\n** y)\n",
            .wanted = "z = not (\n    a\n    # c\n    ** y\n)\n",
        },
        .{ .source = "z = (-a\n# c\n** y)\n", .wanted = "z = -(\n    a\n    # c\n    ** y\n)\n" },
        .{ .source = "z = (not a **  # c\ny)\n", .wanted = "z = not (\n    a  # c\n    ** y\n)\n" },
        .{
            .source = "z = (not a **\n# c\ny)\n",
            .wanted = "z = not (\n    a\n    **\n    # c\n    y\n)\n",
        },
        .{ .source = "z = (a  # c\n** y)\n", .wanted = "z = (\n    a  # c\n    ** y\n)\n" },
        .{ .source = "x = not (a  # c\n** y)\n", .wanted = "x = not (\n    a  # c\n    ** y\n)\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented power keeps its parentheses under nested unary operators" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "z = (not a  # c\n** y ** w)\n",
            .wanted = "z = not (\n    a  # c\n    ** y\n    ** w\n)\n",
        },
        .{
            .source = "def f():\n    return (not a  # c\n** y)\n",
            .wanted = "def f():\n    return not (\n        a  # c\n        ** y\n    )\n",
        },
        .{
            .source = "if (not a  # c\n** y):\n    pass\n",
            .wanted = "if not (\n    a  # c\n    ** y\n):\n    pass\n",
        },
        .{
            .source = "z = (not a.b  # c\n** y)\n",
            .wanted = "z = not (\n    a.b  # c\n    ** y\n)\n",
        },
        .{
            .source = "z = (not a(b)  # c\n** y)\n",
            .wanted = "z = not (\n    a(b)  # c\n    ** y\n)\n",
        },
        .{ .source = "z = (- -a  # c\n** y)\n", .wanted = "z = --(\n    a  # c\n    ** y\n)\n" },
        .{
            .source = "z = (not -a  # c\n** y)\n",
            .wanted = "z = not -(\n    a  # c\n    ** y\n)\n",
        },
        .{ .source = "z = (not a  # c\n+ y)\n", .wanted = "z = (\n    not a  # c\n    + y\n)\n" },
        .{
            .source = "f(not a  # c\n** y)\n",
            .wanted = "f(\n    not (\n        a  # c\n        ** y\n    )\n)\n",
        },
        .{
            .source = "async def f():\n    z = (await a  # c\n** y)\n",
            .wanted = "async def f():\n    z = (\n        await a  # c\n        ** y\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda body that is a call drops its parentheses for a trailing comment" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = lambda: (\n    foo(d)  # c\n)\n", .wanted = "x = lambda: foo(d)  # c\n" },
        .{
            .source = "x = lambda: (\n    'st'(d)  # c\n)\n",
            .wanted = "x = lambda: \"st\"(d)  # c\n",
        },
        .{
            .source = "x = lambda: ('s' 't'  # c\n(d))\n",
            .wanted = "x = lambda: \"st\"(d)  # c\n",
        },
        .{ .source = "x = lambda: (\n    foo[d]  # c\n)\n", .wanted = "x = lambda: foo[d]  # c\n" },
        .{
            .source = "x = lambda y: (\n    foo(y)  # c\n)\n",
            .wanted = "x = lambda y: foo(y)  # c\n",
        },
        .{
            .source = "x = lambda y=1: (\n    foo(d)  # c\n)\n",
            .wanted = "x = lambda y=1: foo(d)  # c\n",
        },
        .{ .source = "lambda: (\n    foo(d)  # c\n)\n", .wanted = "lambda: foo(d)  # c\n" },
        .{ .source = "x = lambda: (foo(d)  # c\n)\n", .wanted = "x = lambda: foo(d)  # c\n" },
        .{
            .source = "x = lambda: (\n    foo.bar(d)  # c\n)\n",
            .wanted = "x = lambda: foo.bar(d)  # c\n",
        },
        .{
            .source = "x = lambda: (\n    foo(d)(e)  # c\n)\n",
            .wanted = "x = lambda: foo(d)(e)  # c\n",
        },
        .{
            .source = "x = lambda: (\n    (foo)(d)  # c\n)\n",
            .wanted = "x = lambda: (foo)(d)  # c\n",
        },
        .{ .source = "x = lambda: (\n    [d][0]  # c\n)\n", .wanted = "x = lambda: [d][0]  # c\n" },
        .{
            .source = "x = lambda: (\n    a.b(c).d(e)  # c\n)\n",
            .wanted = "x = lambda: a.b(c).d(e)  # c\n",
        },
        .{ .source = "x = lambda: (\n    x[1:2]  # c\n)\n", .wanted = "x = lambda: x[1:2]  # c\n" },
        .{ .source = "x = lambda: (\n    foo()  # c\n)\n", .wanted = "x = lambda: foo()  # c\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda body call carries its trailing comment past the lambda" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d70: [70]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "f(lambda: (\n    foo(d)  # c\n))\n",
            .wanted = "f(\n    lambda: foo(d)  # c\n)\n",
        },
        .{
            .source = "f(key=lambda: (\n    foo(d)  # c\n))\n",
            .wanted = "f(\n    key=lambda: foo(d)  # c\n)\n",
        },
        .{
            .source = "f(lambda: (\n    foo(d)  # c\n), e)\n",
            .wanted = "f(\n    lambda: foo(d),  # c\n    e,\n)\n",
        },
        .{
            .source = "f(e, lambda: (\n    foo(d)  # c\n))\n",
            .wanted = "f(\n    e,\n    lambda: foo(d),  # c\n)\n",
        },
        .{
            .source = "x = lambda: (\n    foo(d)  # c\n), e\n",
            .wanted = "x = (\n    lambda: foo(d),  # c\n    e,\n)\n",
        },
        .{
            .source = "x = {k: lambda: (\n    foo(d)  # c\n)}\n",
            .wanted = "x = {\n    k: lambda: foo(d)  # c\n}\n",
        },
        .{
            .source = "def f():\n    return lambda: (\n        foo(d)  # c\n    )\n",
            .wanted = "def f():\n    return lambda: foo(d)  # c\n",
        },
        .{
            .source = "def f(x=lambda: (\n    foo(d)  # c\n)): pass\n",
            .wanted = "def f(\n    x=lambda: foo(d),  # c\n):\n    pass\n",
        },
        .{
            .source = "x = lambda: (\n    foo(" ++ d70 ++ ")  # c\n)\n",
            .wanted = "x = lambda: foo(\n    " ++ d70 ++ "\n)  # c\n",
        },
        .{
            .source = "x = lambda: (\n    foo(d,)  # c\n)\n",
            .wanted = "x = lambda: foo(\n    d,\n)  # c\n",
        },
        .{
            .source = "x = lambda: (\n    foo(  # a\n        d\n    )  # c\n)\n",
            .wanted = "x = lambda: foo(  # a\n    d\n)  # c\n",
        },
        .{
            .source = "x = lambda: (\n    foo(\n        # a\n        d\n    )  # c\n)\n",
            .wanted = "x = lambda: foo(\n    # a\n    d\n)  # c\n",
        },
        .{
            .source = "def f(x) -> lambda: (\n    a(b)  # c\n): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: a(b)  # c\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda body keeps its parentheses for a trailing comment unless it is a call" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d80: [80]u8 = @splat('d');

    const cases = [_]Case{
        .{ .source = "x = lambda: (\n    foo  # c\n)\n" },
        .{ .source = "x = lambda: (\n    foo.bar  # c\n)\n" },
        .{ .source = "x = lambda: (\n    foo(d).bar  # c\n)\n" },
        .{ .source = "x = lambda: (\n    a + foo(d)  # c\n)\n" },
        .{ .source = "x = lambda: (\n    -foo(d)  # c\n)\n" },
        .{ .source = "x = lambda: (\n    [d]  # c\n)\n" },
        .{ .source = "x = lambda: (\n    foo(d)\n    # c\n)\n" },
        .{ .source = "x = lambda: (  # c\n    foo(d)\n)\n" },
        .{ .source = "x = lambda: (  # a\n    foo(d)  # c\n)\n" },
        .{ .source = "x = lambda: (\n    foo(d)  # c\n    # e\n)\n" },
        .{ .source = "x = lambda: (foo(d))  # c\n", .wanted = "x = lambda: foo(d)  # c\n" },
        .{
            .source = "x = lambda: (\n    foo_" ++ d80 ++ "(d)  # c\n)\n",
            .wanted = "x = lambda: (\n    foo_" ++ d80 ++ "(\n        d\n    )  # c\n)\n",
        },
        .{
            .source = "x = lambda: (\n    (d)  # c\n)\n",
            .wanted = "x = lambda: (\n    d  # c\n)\n",
        },
        .{
            .source = "x = lambda: (\n    (y := foo(d))  # c\n)\n",
            .wanted = "x = lambda: (\n    y := foo(d)  # c\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda takes parentheses when the comment of its call body overflows the line" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d76: [76]u8 = @splat('d');
    const d79: [79]u8 = @splat('d');
    const d80: [80]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "x = lambda: (\n    foo(d)  # " ++ d80 ++ "\n)\n",
            .wanted = "x = (\n    lambda: foo(\n        d\n    )  # " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = lambda: (\n    foo(d)  # " ++ d79 ++ "\n)\n",
            .wanted = "x = lambda: foo(\n    d\n)  # " ++ d79 ++ "\n",
        },
        .{
            .source = "def f():\n    return lambda: (\n        foo(d)  # " ++ d76 ++ "\n    )\n",
            .wanted = "def f():\n    return (\n        lambda: foo(\n            d\n" ++
                "        )  # " ++ d76 ++ "\n    )\n",
        },
        .{
            .source = "if lambda: (\n    foo(d)  # " ++ d80 ++ "\n):\n    pass\n",
            .wanted = "if (\n    lambda: foo(\n        d\n    )  # " ++ d80 ++ "\n):\n    pass\n",
        },
        .{
            .source = "@lambda f: (\n    foo(f)  # " ++ d80 ++ "\n)\ndef g():\n    pass\n",
            .wanted = "@(\n    lambda f: foo(\n        f\n    )  # " ++ d80 ++
                "\n)\ndef g():\n    pass\n",
        },
        .{
            .source = "x = a if b else lambda: (\n    foo(d)  # " ++ d80 ++ "\n)\n",
            .wanted = "x = (\n    a\n    if b\n    else lambda: foo(\n        d\n    )  # " ++
                d80 ++ "\n)\n",
        },
        .{
            .source = "lambda: (\n    foo(d)  # " ++ d80 ++ "\n)\n",
            .wanted = "lambda: foo(\n    d\n)  # " ++ d80 ++ "\n",
        },
        .{
            .source = "f(lambda: (\n    foo(d)  # " ++ d80 ++ "\n))\n",
            .wanted = "f(\n    lambda: foo(\n        d\n    )  # " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = lambda: (\n    foo(d)  # type: ignore " ++ d80 ++ "\n)\n",
            .wanted = "x = lambda: foo(d)  # type: ignore " ++ d80 ++ "\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda takes parentheses when the comment of its kept body overflows the line" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d67: [67]u8 = @splat('d');
    const d74: [74]u8 = @splat('d');
    const d76: [76]u8 = @splat('d');
    const d77: [77]u8 = @splat('d');
    const d78: [78]u8 = @splat('d');
    const d80: [80]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "x = lambda: (\n    foo  # " ++ d80 ++ "\n)\n",
            .wanted = "x = (\n    lambda: (\n        foo  # " ++ d80 ++ "\n    )\n)\n",
        },
        .{ .source = "x = (\n    lambda: (\n        foo  # " ++ d80 ++ "\n    )\n)\n" },
        .{
            .source = "x = (\n    lambda: (\n        foo  # " ++ d77 ++ "\n    )\n)\n",
            .wanted = "x = lambda: (\n    foo  # " ++ d77 ++ "\n)\n",
        },
        .{
            .source = "x = lambda: (\n    foo()  # " ++ d76 ++ "\n)\n",
            .wanted = "x = (\n    lambda: (\n        foo()  # " ++ d76 ++ "\n    )\n)\n",
        },
        .{ .source = "x = lambda: (\n    foo()  # " ++ d74 ++ "\n)\n" },
        .{
            .source = "x = lambda: (\n    foo()  # " ++ d67 ++ "\n)\n",
            .wanted = "x = lambda: foo()  # " ++ d67 ++ "\n",
        },
        .{
            .source = "x = lambda: (\n    a + b  # " ++ d78 ++ "\n)\n",
            .wanted = "x = (\n    lambda: (\n        a\n        + b  # " ++ d78 ++ "\n    )\n)\n",
        },
        .{
            .source = "x = lambda: lambda: (\n    foo(d)  # " ++ d80 ++ "\n)\n",
            .wanted = "x = (\n    lambda: (\n        lambda: foo(\n            d\n" ++
                "        )  # " ++ d80 ++ "\n    )\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda body with a commented concatenated callee drops its parentheses as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d70: [70]u8 = @splat('d');
    const d76: [76]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "x = lambda: ('s' 't'  # c\n(d))\n",
            .wanted = "x = lambda: \"st\"(d)  # c\n",
        },
        .{
            .source = "x = lambda: ('s' 't'  # c\n[d])\n",
            .wanted = "x = lambda: \"st\"[d]  # c\n",
        },
        .{ .source = "x = lambda: ('s' 't'  # c\n())\n", .wanted = "x = lambda: \"st\"()  # c\n" },
        .{
            .source = "x = lambda: ('s' 't'  # c\n(" ++ d70 ++ "))\n",
            .wanted = "x = lambda: \"st\"(\n    " ++ d70 ++ "\n)  # c\n",
        },
        .{
            .source = "x = lambda: ('s' 't'  # c\n(" ++ d76 ++ "))\n",
            .wanted = "x = lambda: \"st\"(  # c\n    " ++ d76 ++ "\n)\n",
        },
        .{
            .source = "x = lambda: ('s' 't'  # c\n[" ++ d76 ++ "])\n",
            .wanted = "x = lambda: \"st\"[  # c\n    " ++ d76 ++ "\n]\n",
        },
        .{
            .source = "x = lambda: ('s' 't'  # c\n(d,))\n",
            .wanted = "x = lambda: \"st\"(  # c\n    d,\n)\n",
        },
        .{
            .source = "f(lambda: ('s' 't'  # c\n(d)))\n",
            .wanted = "f(\n    lambda: \"st\"(d)  # c\n)\n",
        },
        .{
            .source = "f(lambda: ('s' 't'  # c\n(d)), e)\n",
            .wanted = "f(\n    lambda: \"st\"(d),  # c\n    e,\n)\n",
        },
        .{
            .source = "x = {k: lambda: ('s' 't'  # c\n(d))}\n",
            .wanted = "x = {\n    k: lambda: \"st\"(d)  # c\n}\n",
        },
        .{
            .source = "def f(x) -> lambda: ('s' 't'  # c\n(d)): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: \"st\"(d)  # c\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: (\n    a[b]  # c\n): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: a[b]  # c\n):\n    pass\n",
        },
        .{
            .source = "x = lambda: ('s' 't'  # c\n.upper())\n",
            .wanted = "x = lambda: \"st\".upper()  # c\n",
        },
        .{
            .source = "f(lambda: ('s' 't'  # c\n(" ++ d76 ++ ")))\n",
            .wanted = "f(\n    lambda: \"st\"(  # c\n        " ++ d76 ++ "\n    )\n)\n",
        },
        .{
            .source = "def f(x) -> lambda: ('s' 't'  # c\n(" ++ d76 ++ ")): pass\n",
            .wanted = "def f(x) -> lambda: \"st\"(  # c\n    " ++ d76 ++ "\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "parentheses nested around a commented value keep the one pair ruff keeps" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "z = (\n    (a**b)  # c\n)\n", .wanted = "z = (\n    a**b  # c\n)\n" },
        .{ .source = "z = ((a + b)  # c\n)\n", .wanted = "z = (\n    a + b  # c\n)\n" },
        .{ .source = "z = ((a(b))  # c\n)\n", .wanted = "z = (\n    a(b)  # c\n)\n" },
        .{ .source = "z = ((a)  # c\n)\n", .wanted = "z = a  # c\n" },
        .{ .source = "z = (([a])  # c\n)\n", .wanted = "z = [a]  # c\n" },
        .{
            .source = "z = (((a + b)  # c\n)  # d\n)\n",
            .wanted = "z = (\n    a + b  # c  # d\n)\n",
        },
        .{ .source = "z = (  # c\n    (a + b)\n)\n", .wanted = "z = (  # c\n    a + b\n)\n" },
        .{
            .source = "z = (\n    (a + b)\n    # c\n)\n",
            .wanted = "z = (\n    a + b\n    # c\n)\n",
        },
        .{
            .source = "if ((a and b)  # c\n):\n    pass\n",
            .wanted = "if (\n    a and b  # c\n):\n    pass\n",
        },
        .{ .source = "f((a + b)  # c\n)\n", .wanted = "f(\n    (\n        a + b  # c\n    )\n)\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after the parentheses joins the comment their last line leaves" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "z = (a  # c\n)  # d\n", .wanted = "z = a  # c  # d\n" },
        .{ .source = "z = ((a)  # c\n)  # d\n", .wanted = "z = a  # c  # d\n" },
        .{ .source = "z = (((a)  # c\n)  # d\n)  # e\n", .wanted = "z = a  # c  # d  # e\n" },
        .{ .source = "z = ('a' 'b'  # c\n)  # d\n", .wanted = "z = \"ab\"  # c  # d\n" },
        .{
            .source = "def f():\n    return ((a)  # c\n    )  # d\n",
            .wanted = "def f():\n    return a  # c  # d\n",
        },
        .{ .source = "y = z = (a  # c\n)  # d\n", .wanted = "y = z = a  # c  # d\n" },
        .{ .source = "z = ((a)  # c\n); y = 1  # d\n", .wanted = "z = a  # c\ny = 1  # d\n" },
        .{ .source = "z = ((a + b)  # c\n)  # d\n", .wanted = "z = (\n    a + b  # c\n)  # d\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a docstring loses its commented parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "('a'  # c\n)\nx = 1\n", .wanted = "\"a\"  # c\n\nx = 1\n" },
        .{
            .source = "def f():\n    (('a')  # c\n    )\n    x = 1\n",
            .wanted = "def f():\n    \"a\"  # c\n    x = 1\n",
        },
        .{
            .source = "class A:\n    (  # b\n        'a'  # c\n    )\n    x = 1\n",
            .wanted = "class A:\n    # b\n    \"a\"  # c\n\n    x = 1\n",
        },
        .{
            .source = "def f():\n    ('a'\n    # c\n    )\n",
            .wanted = "def f():\n    \"a\"\n    # c\n",
        },
        .{
            .source = "def f():\n    ('a'\n    'b'  # c\n    )\n",
            .wanted = "def f():\n    \"ab\"  # c\n",
        },
        .{
            .source = "def f(): ('a'  # c\n    ); x = 1\n",
            .wanted = "def f():\n    \"a\"  # c\n    x = 1\n",
        },
        .{
            .source = "def f():\n    ('a'  # b\n     'b'  # c\n    )\n",
            .wanted = "def f():\n    (\n        \"a\"  # b\n        \"b\"  # c\n    )\n",
        },
        .{ .source = "x\n('a'  # c\n)\n", .wanted = "x\n(\n    \"a\"  # c\n)\n" },
        .{ .source = "(f'a'  # c\n)\n", .wanted = "(\n    f\"a\"  # c\n)\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an operator over a string with a line break loses its commented parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "z = (-\"\"\"a\nb\"\"\"  # c\n)\n", .wanted = "z = -\"\"\"a\nb\"\"\"  # c\n" },
        .{ .source = "return (~'''a\nb'''  # c\n)\n", .wanted = "return ~\"\"\"a\nb\"\"\"  # c\n" },
        .{
            .source = "if (not \"\"\"a\nb\"\"\"  # c\n):\n    pass\n",
            .wanted = "if not \"\"\"a\nb\"\"\":  # c\n    pass\n",
        },
        .{
            .source = "z += (- -\"\"\"a\nb\"\"\"  # c\n)\n",
            .wanted = "z += --\"\"\"a\nb\"\"\"  # c\n",
        },
        .{
            .source = "z: a = (await \"\"\"a\nb\"\"\"  # c\n)\n",
            .wanted = "z: a = await \"\"\"a\nb\"\"\"  # c\n",
        },
        .{
            .source = "while (-f\"\"\"a\n{b}\"\"\"  # c\n):\n    pass\n",
            .wanted = "while -f\"\"\"a\n{b}\"\"\":  # c\n    pass\n",
        },
        .{
            .source = "assert (-b\"\"\"a\nb\"\"\"  # c\n)\n",
            .wanted = "assert -b\"\"\"a\nb\"\"\"  # c\n",
        },
        .{
            .source = "for a in (-\"\"\"a\nb\"\"\"  # c\n):\n    pass\n",
            .wanted = "for a in -\"\"\"a\nb\"\"\":  # c\n    pass\n",
        },
        .{
            .source = "z = (\"\"\"a\nb\"\"\" % (c, d)  # c\n)\n",
            .wanted = "z = \"\"\"a\nb\"\"\" % (c, d)  # c\n",
        },
        .{
            .source = "z = (\"\"\"a\nb\"\"\" in [c, d]  # c\n)\n",
            .wanted = "z = \"\"\"a\nb\"\"\" in [c, d]  # c\n",
        },
        .{
            .source = "def f():\n    z = (-\"\"\"a\nb\"\"\"  # c\n    ); y = 1\n",
            .wanted = "def f():\n    z = -\"\"\"a\nb\"\"\"  # c\n    y = 1\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an operator over a string keeps its commented parentheses where ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "z = (-\"\"\"a\"\"\"  # c\n)\n",
            .wanted = "z = (\n    -\"\"\"a\"\"\"  # c\n)\n",
        },
        .{
            .source = "z = (-\"\"\"a\nb\"\"\"\n# c\n)\n",
            .wanted = "z = (\n    -\"\"\"a\nb\"\"\"\n    # c\n)\n",
        },
        .{
            .source = "z = (  # c\n-\"\"\"a\nb\"\"\")\n",
            .wanted = "z = (  # c\n    -\"\"\"a\nb\"\"\"\n)\n",
        },
        .{
            .source = "z = (\"\"\"a\nb\"\"\" + c  # c\n)\n",
            .wanted = "z = (\n    \"\"\"a\nb\"\"\"\n    + c  # c\n)\n",
        },
        .{
            .source = "raise (-\"\"\"a\nb\"\"\"  # c\n)\n",
            .wanted = "raise (\n    -\"\"\"a\nb\"\"\"  # c\n)\n",
        },
        .{
            .source = "(-\"\"\"a\nb\"\"\"  # c\n)\n",
            .wanted = "(\n    -\"\"\"a\nb\"\"\"  # c\n)\n",
        },
        .{
            .source = "z = [(-\"\"\"a\nb\"\"\"  # c\n)]\n",
            .wanted = "z = [\n    (\n        -\"\"\"a\nb\"\"\"  # c\n    )\n]\n",
        },
        .{
            .source = "z = (-\"\"\"a\nb\"\"\"  # c\n) + d\n",
            .wanted = "z = (\n    -\"\"\"a\nb\"\"\"  # c\n) + d\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after an operator's own parentheses drops the pair around them" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "z = (\n    -(a + b)  # c\n)\n", .wanted = "z = -(a + b)  # c\n" },
        .{ .source = "z = (\n    -(a**b)  # c\n)\n", .wanted = "z = -(a**b)  # c\n" },
        .{ .source = "z = (\n    not (a)  # c\n)\n", .wanted = "z = not (a)  # c\n" },
        .{ .source = "z = (\n    - -(a + b)  # c\n)\n", .wanted = "z = --(a + b)  # c\n" },
        .{ .source = "return (\n    ~(a and b)  # c\n)\n", .wanted = "return ~(a and b)  # c\n" },
        .{
            .source = "if (\n    not (a or b)  # c\n):\n    pass\n",
            .wanted = "if not (a or b):  # c\n    pass\n",
        },
        .{
            .source = "assert (\n    not (a or b)  # c\n), d\n",
            .wanted = "assert not (a or b), d  # c\n",
        },
        .{ .source = "y = z = (\n    -(a + b)  # c\n)\n", .wanted = "y = z = -(a + b)  # c\n" },
        .{
            .source = "def f():\n    z = (\n        (-(a + b))  # c\n    )\n",
            .wanted = "def f():\n    z = -(a + b)  # c\n",
        },
        .{ .source = "z = (\n    -a**b  # c\n)\n", .wanted = "z = -(a**b)  # c\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an operator's own parentheses leave the outer pair where ruff keeps it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "z = (\n    -(a + b)\n    # c\n)\n" },
        .{ .source = "z = (\n    # c\n    -(a + b)\n)\n" },
        .{ .source = "z = (\n    -a  # c\n)\n" },
        .{ .source = "raise (\n    -(a + b)  # c\n)\n" },
        .{ .source = "z = [\n    (\n        -(a + b)  # c\n    )\n]\n" },
        .{ .source = "(\n    -(a + b)  # c\n)\n" },
        .{ .source = "z = (\n    -(a + b)  # c\n) + d\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "the parentheses an await does not need go" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "f(await (a))\n", .wanted = "f(await a)\n" },
        .{
            .source = "z = [await (a.b(c)), await ([d])]\n",
            .wanted = "z = [await a.b(c), await [d]]\n",
        },
        .{ .source = "z = await (a) + b\n", .wanted = "z = await a + b\n" },
        .{ .source = "raise await (a) from await (b)\n", .wanted = "raise await a from await b\n" },
        .{ .source = "z = {await(a): await(b)}\n", .wanted = "z = {await a: await b}\n" },
        .{ .source = "z = (await (\n    a\n)) + b\n", .wanted = "z = (await a) + b\n" },
        .{ .source = "f(await ((a + b)))\n", .wanted = "f(await (a + b))\n" },
        .{ .source = "f(await (await (a)))\n", .wanted = "f(await (await a))\n" },
        .{ .source = "f(await (a + b), await (-a), await (a := b), await (lambda: a))\n" },
        .{ .source = "f(await (a for a in b))\n", .wanted = "f(await ((a for a in b)))\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented await keeps only the parentheses ruff keeps" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "z = (\n    await (a)  # c\n)\n", .wanted = "z = await a  # c\n" },
        .{ .source = "f(await (a  # c\n))\n", .wanted = "f(\n    await a  # c\n)\n" },
        .{ .source = "z = await (a  # c\n.b)\n", .wanted = "z = await a.b  # c\n" },
        .{ .source = "z = await (a  # c\n)\n", .wanted = "z = await (\n    a  # c\n)\n" },
        .{ .source = "z = await ([a]  # c\n)\n", .wanted = "z = await [a]  # c\n" },
        .{
            .source = "z = await (a  # c\n) + b\n",
            .wanted = "z = (\n    await a  # c\n    + b\n)\n",
        },
        .{
            .source = "return await (a  # c\n), b\n",
            .wanted = "return (\n    await a,  # c\n    b,\n)\n",
        },
        .{
            .source = "if await (a(b)  # c\n) and b:\n    pass\n",
            .wanted = "if (\n    await a(b)  # c\n    and b\n):\n    pass\n",
        },
        .{
            .source = "z = [await (a  # c\n), b]\n",
            .wanted = "z = [\n    await a,  # c\n    b,\n]\n",
        },
        .{ .source = "await (a  # c\n(b))\n", .wanted = "await a(b)  # c\n" },
        .{
            .source = "f(await (a + b  # c\n))\n",
            .wanted = "f(\n    await (\n        a + b  # c\n    )\n)\n",
        },
        .{
            .source = "f(await (a\n# c\n))\n",
            .wanted = "f(\n    await (\n        a\n        # c\n    )\n)\n",
        },
        .{
            .source = "z = await (await (b  # c\n))\n",
            .wanted = "z = await (\n    await b  # c\n)\n",
        },
        .{ .source = "z = -(await (a  # c\n))\n", .wanted = "z = -(\n    await a  # c\n)\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "the parentheses ruff keeps around a lambda body or default stay" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = lambda a: (lambda b: (  # c\n    c\n))\n",
            .wanted = "x = lambda a: (\n    lambda b: (  # c\n        c\n    )\n)\n",
        },
        .{
            .source = "x = lambda a: lambda b: (  # c\n c)\n",
            .wanted = "x = lambda a: (\n    lambda b: (  # c\n        c\n    )\n)\n",
        },
        .{
            .source = "x = lambda a: (lambda b: [  # c\n c])\n",
            .wanted = "x = lambda a: (\n    lambda b: [  # c\n        c\n    ]\n)\n",
        },
        .{
            .source = "f(lambda a: (lambda b: f(x,  # c\n y)))\n",
            .wanted = "f(\n    lambda a: (\n        lambda b: f(\n            x,  # c\n" ++
                "            y,\n        )\n    )\n)\n",
        },
        .{ .source = "x = lambda a: (lambda b: c)\n", .wanted = "x = lambda a: lambda b: c\n" },
        .{
            .source = "x = lambda a: (lambda b: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)\n",
            .wanted = "x = lambda a: (\n    lambda b: (\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb\n" ++
                "    )\n)\n",
        },
        .{ .source = "x = lambda a=(b): c\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "redundant parentheses around with items go" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "with (a), b:\n    pass\n", .wanted = "with a, b:\n    pass\n" },
        .{ .source = "with (a), (b):\n    pass\n", .wanted = "with a, b:\n    pass\n" },
        .{ .source = "with a, (b) as c:\n    pass\n", .wanted = "with a, b as c:\n    pass\n" },
        .{
            .source = "with (a) as b, (c) as d:\n    pass\n",
            .wanted = "with a as b, c as d:\n    pass\n",
        },
        .{ .source = "with ((a), b):\n    pass\n", .wanted = "with a, b:\n    pass\n" },
        .{ .source = "with ((a)), ((b)):\n    pass\n", .wanted = "with a, b:\n    pass\n" },
        .{
            .source = "async def f():\n    async with (a), (b):\n        pass\n",
            .wanted = "async def f():\n    async with a, b:\n        pass\n",
        },
        .{ .source = "with (a)[b], (c):\n    pass\n", .wanted = "with (a)[b], c:\n    pass\n" },
        .{
            .source = "with (a), lambda b, c: d:\n    pass\n",
            .wanted = "with a, lambda b, c: d:\n    pass\n",
        },
        .{
            .source = "with (ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddddd), g:\n    pass\n",
            .wanted = "with (\n    (\n" ++
                "        ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddd" ++
                "ddddd\n    ),\n    g,\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "with items keep the parentheses ruff keeps" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "with (a, b) as c, d:\n    pass\n" },
        .{ .source = "with (a,), b:\n    pass\n" },
        .{ .source = "with ((a, b)), c:\n    pass\n", .wanted = "with (a, b), c:\n    pass\n" },
        .{ .source = "with (a := b), c:\n    pass\n" },
        .{ .source = "def f():\n    with (yield a), c:\n        pass\n" },
        .{ .source = "with (a for a in b), c:\n    pass\n" },
        .{
            .source = "with (ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddddddddddddd), g:\n    pass\n",
            .wanted = "with (\n    (\n" ++
                "        ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddd" ++
                "dddddd\n    ),\n    g,\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented with item takes the parentheses ruff gives it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "with (-ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddd  # c\n) as f, g:\n    pass\n",
            .wanted = "with (\n    (\n" ++
                "        -dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "  # c\n" ++
                "    ) as f,\n    g,\n):\n    pass\n",
        },
        .{
            .source = "with ((a)  # c\nas b, c):\n    pass\n",
            .wanted = "with (\n    (\n        a  # c\n    ) as b,\n    c,\n):\n    pass\n",
        },
        .{
            .source = "with (\n    (a),  # c\n    b,\n):\n    pass\n",
            .wanted = "with (\n    a,  # c\n    b,\n):\n    pass\n",
        },
        .{
            .source = "with (a  # c\n), (b):\n    pass\n",
            .wanted = "with (\n    (\n        a  # c\n    ),\n    b,\n):\n    pass\n",
        },
        .{ .source = "with (\n    -a[  # c\n        b\n    ]\n):\n    pass\n" },
        .{
            .source = "with a(  # c\n) as d:\n    pass\n",
            .wanted = "with (\n    a(  # c\n    ) as d\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a long raise value or cause is parenthesized" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d70: [70]u8 = @splat('d');
    const d72: [72]u8 = @splat('d');
    const d80: [80]u8 = @splat('d');

    const cases = [_]Case{
        .{ .source = "raise a + " ++ d80 ++ "\n", .wanted = "raise (\n    a + " ++ d80 ++ "\n)\n" },
        .{
            .source = "def f():\n    raise a + " ++ d80 ++ "\n",
            .wanted = "def f():\n    raise (\n        a\n        + " ++ d80 ++ "\n    )\n",
        },
        .{
            .source = "raise a + " ++ d80 ++ " from err\n",
            .wanted = "raise (\n    a + " ++ d80 ++ "\n) from err\n",
        },
        .{
            .source = "raise a + b from c + " ++ d80 ++ "\n",
            .wanted = "raise a + b from (\n    c + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "raise a + " ++ d70 ++ " from c + " ++ d70 ++ "\n",
            .wanted = "raise a + " ++ d70 ++ " from (\n    c + " ++ d70 ++ "\n)\n",
        },
        .{
            .source = "raise a + " ++ d72 ++ " from c + " ++ d72 ++ "\n",
            .wanted = "raise (\n    a + " ++ d72 ++ "\n) from c + " ++ d72 ++ "\n",
        },
        .{
            .source = "raise lambda: " ++ d80 ++ "\n",
            .wanted = "raise (\n    lambda: (\n        " ++ d80 ++ "\n    )\n)\n",
        },
        .{
            .source = "async def f():\n    raise await " ++ d80 ++ "\n",
            .wanted = "async def f():\n    raise await (\n        " ++ d80 ++ "\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a long await operand is parenthesized across expressions" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d70: [70]u8 = @splat('d');
    const d75: [75]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "async def f():\n    x = yield await " ++ d70 ++ "\n",
            .wanted = "async def f():\n    x = yield await (\n        " ++ d70 ++ "\n    )\n",
        },
        .{
            .source = "async def f():\n    x = yield from await " ++ d70 ++ "\n",
            .wanted = "async def f():\n    x = yield from await (\n        " ++ d70 ++ "\n    )\n",
        },
        .{
            .source = "async def f():\n    await " ++ d70 ++ " if a else b\n",
            .wanted = "async def f():\n    await (\n        " ++ d70 ++ "\n    ) if a else b\n",
        },
        .{
            .source = "async def f():\n    await a and " ++ d75 ++ "\n",
            .wanted = "async def f():\n    await (\n        a\n    ) and " ++ d75 ++ "\n",
        },
        .{ .source = "async def f():\n    x = await " ++ d75 ++ "\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda body that is a lambda parenthesizes like ruff" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a45: [45]u8 = @splat('a');
    const b45: [45]u8 = @splat('b');
    const d70: [70]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "x = lambda a: lambda b: f(x, y,)\n",
            .wanted = "x = lambda a: (\n    lambda b: f(\n        x,\n        y,\n    )\n)\n",
        },
        .{
            .source = "x = lambda: lambda: " ++ a45 ++ " + " ++ b45 ++ "\n",
            .wanted = "x = lambda: (\n    lambda: (\n        " ++ a45 ++ "\n        + " ++ b45 ++
                "\n    )\n)\n",
        },
        .{
            .source = "x = lambda a=1: lambda b=2: lambda c=3: lambda d=4: lambda e=5: " ++
                "lambda f=6: lambda g=7: lambda h=8: 0\n",
            .wanted = "x = lambda a=1: (\n    lambda b=2: (\n        lambda c=3: lambda d=4: " ++
                "lambda e=5: lambda f=6: lambda g=7: lambda h=8: 0\n    )\n)\n",
        },
        .{
            .source = "x = lambda: lambda: lambda: " ++ d70 ++ "\n",
            .wanted = "x = lambda: (\n    lambda: (\n        lambda: " ++ d70 ++ "\n    )\n)\n",
        },
        .{
            .source = "a[lambda: lambda: b: c  # c\n]\n",
            .wanted = "a[\n    lambda: (\n        lambda: b\n    ) : c  # c\n]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a long lambda in a header, yield, or bare tuple formats idempotently" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a70: [70]u8 = @splat('a');
    const d67: [67]u8 = @splat('d');
    const d73: [73]u8 = @splat('d');
    const d75: [75]u8 = @splat('d');
    const d77: [77]u8 = @splat('d');
    const d80: [80]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "if lambda: " ++ d77 ++ ":\n    pass\n",
            .wanted = "if (\n    lambda: (\n        " ++ d77 ++ "\n    )\n):\n    pass\n",
        },
        .{
            .source = "with lambda: " ++ d75 ++ ":\n    pass\n",
            .wanted = "with (\n    lambda: " ++ d75 ++ "\n):\n    pass\n",
        },
        .{
            .source = "def f():\n    with lambda: " ++ d73 ++ ":\n        pass\n",
            .wanted = "def f():\n    with (\n        lambda: (\n            " ++ d73 ++
                "\n        )\n    ):\n        pass\n",
        },
        .{
            .source = "with lambda: " ++ d73 ++ " as x:\n    pass\n",
            .wanted = "with (\n    lambda: (\n        " ++ d73 ++ "\n    ) as x\n):\n    pass\n",
        },
        .{
            .source = "def f():\n    x = yield lambda: " ++ d67 ++ "\n",
            .wanted = "def f():\n    x = (\n        yield lambda: (\n            " ++ d67 ++
                "\n        )\n    )\n",
        },
        .{
            .source = "def f():\n    return lambda: " ++ a70 ++ ", A\n",
            .wanted = "def f():\n    return (\n        lambda: " ++ a70 ++ ",\n        A,\n    )\n",
        },
        .{
            .source = "def f():\n    x = lambda: " ++ a70 ++ ", A\n",
            .wanted = "def f():\n    x = (\n        lambda: " ++ a70 ++ ",\n        A,\n    )\n",
        },
        .{
            .source = "def f():\n    return lambda: " ++ d80 ++ ", A\n",
            .wanted = "def f():\n    return (\n        lambda: (\n            " ++ d80 ++
                "\n        ),\n        A,\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after a parenthesized await operand keeps its trailer as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d64: [64]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "async def f():\n    x = await ((a)  # c\n(d))\n",
            .wanted = "async def f():\n    x = await (a)(d)  # c\n",
        },
        .{
            .source = "async def f():\n    x = await ((a)  # c\n[d])\n",
            .wanted = "async def f():\n    x = await (a)[d]  # c\n",
        },
        .{
            .source = "async def f():\n    x = await ((a)  # c\n(d)(e))\n",
            .wanted = "async def f():\n    x = await (a)(d)(e)  # c\n",
        },
        .{
            .source = "async def f():\n    x = await ((a)  # c\n[d][e])\n",
            .wanted = "async def f():\n    x = await (a)[d][e]  # c\n",
        },
        .{
            .source = "async def f():\n    x = await ((a)  # c\n(" ++ d64 ++ "))\n",
            .wanted = "async def f():\n    x = await (a)(" ++ d64 ++ ")  # c\n",
        },
        .{
            .source = "async def f():\n    await ((a)  # c\n(d))\n",
            .wanted = "async def f():\n    await (a)(d)  # c\n",
        },
        .{
            .source = "async def f():\n    x = await (((a))  # c\n(d))\n",
            .wanted = "async def f():\n    x = await (a)(d)  # c\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an await in a header test or an assigned value keeps its operand bare" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d66: [66]u8 = @splat('d');
    const d68: [68]u8 = @splat('d');
    const d69: [69]u8 = @splat('d');
    const d75: [75]u8 = @splat('d');
    const d76: [76]u8 = @splat('d');
    const d77: [77]u8 = @splat('d');
    const d78: [78]u8 = @splat('d');
    const d79: [79]u8 = @splat('d');

    const cases = [_]Case{
        .{ .source = "async def f():\n    if await " ++ d77 ++ ":\n        pass\n" },
        .{
            .source = "async def f():\n    if a:\n        pass\n    elif await " ++ d75 ++
                ":\n        pass\n",
        },
        .{ .source = "async def f():\n    while await " ++ d75 ++ ":\n        pass\n" },
        .{ .source = "async def f():\n    with await " ++ d75 ++ ":\n        pass\n" },
        .{ .source = "async def f():\n    assert await " ++ d75 ++ "\n" },
        .{
            .source = "async def f():\n    for x[y] in await " ++ d68 ++ ":\n        pass\n",
            .wanted = "async def f():\n    for x[\n        y\n    ] in await " ++ d68 ++
                ":\n        pass\n",
        },
        .{
            .source = "async def f():\n    for (x) in await " ++ d69 ++ ":\n        pass\n",
            .wanted = "async def f():\n    for (\n        x\n    ) in await " ++ d69 ++
                ":\n        pass\n",
        },
        .{
            .source = "async def f():\n    for (x, y) in await " ++ d66 ++ ":\n        pass\n",
            .wanted = "async def f():\n    for (\n        x,\n" ++
                "        y,\n    ) in await " ++ d66 ++ ":\n        pass\n",
        },
        .{ .source = "async def f():\n    x = not await " ++ d76 ++ "\n" },
        .{
            .source = "async def f():\n    x = (await " ++ d78 ++ ")\n",
            .wanted = "async def f():\n    x = await " ++ d78 ++ "\n",
        },
        .{
            .source = "async def f():\n    return (await " ++ d78 ++ ")\n",
            .wanted = "async def f():\n    return await " ++ d78 ++ "\n",
        },
        .{
            .source = "async def f():\n    match await " ++ d79 ++
                ":\n        case 1:\n            pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a parenthesized yield await in an assignment parenthesizes the operand" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d76: [76]u8 = @splat('d');
    const d78: [78]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "async def f():\n    x = (yield await " ++ d78 ++ ")\n",
            .wanted = "async def f():\n    x = yield await (\n        " ++ d78 ++ "\n    )\n",
        },
        .{
            .source = "async def f():\n    x = (yield from await " ++ d76 ++ ")\n",
            .wanted = "async def f():\n    x = yield from await (\n        " ++ d76 ++ "\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a parenthesized await operand needs its closing line to fit" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d60: [60]u8 = @splat('d');
    const d64: [64]u8 = @splat('d');
    const d70: [70]u8 = @splat('d');
    const d72: [72]u8 = @splat('d');
    const d73: [73]u8 = @splat('d');
    const d84: [84]u8 = @splat('d');
    const d86: [86]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "async def f():\n    await a if b else " ++ d72 ++ "\n",
            .wanted = "async def f():\n    await (\n        a\n    ) if b else " ++ d72 ++ "\n",
        },
        .{ .source = "async def f():\n    await a if b else " ++ d73 ++ "\n" },
        .{ .source = "async def f():\n    await a and " ++ d84 ++ "\n" },
        .{ .source = "async def f():\n    await a < " ++ d86 ++ "\n" },
        .{ .source = "async def f():\n    await a if b else " ++ d60 ++ "  # cccccccccc\n" },
        .{
            .source = "async def f():\n    await a if b else " ++ d72 ++ "  # noqa: E501\n",
            .wanted = "async def f():\n    await (\n        a\n    ) if b else " ++ d72 ++
                "  # noqa: E501\n",
        },
        .{ .source = "async def f():\n    await a if b else c() + " ++ d70 ++ "\n" },
        .{
            .source = "async def f():\n    await a if b else c() + " ++ d64 ++ "\n",
            .wanted = "async def f():\n    await (\n        a\n    ) if b else c() + " ++ d64 ++
                "\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a raise value that splits its own brackets is not parenthesized" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d40: [40]u8 = @splat('d');
    const d70: [70]u8 = @splat('d');
    const d72: [72]u8 = @splat('d');
    const d76: [76]u8 = @splat('d');
    const d78: [78]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "def f():\n    raise " ++ d78 ++ "(b)\n",
            .wanted = "def f():\n    raise " ++ d78 ++ "(\n        b\n    )\n",
        },
        .{
            .source = "def f():\n    raise " ++ d78 ++ "[b]\n",
            .wanted = "def f():\n    raise " ++ d78 ++ "[\n        b\n    ]\n",
        },
        .{
            .source = "def f():\n    raise x from " ++ d78 ++ "(b)\n",
            .wanted = "def f():\n    raise x from " ++ d78 ++ "(\n        b\n    )\n",
        },
        .{
            .source = "def f():\n    raise a." ++ d76 ++ "(b)\n",
            .wanted = "def f():\n    raise a." ++ d76 ++ "(\n        b\n    )\n",
        },
        .{
            .source = "def f():\n    raise -" ++ d78 ++ "(b)\n",
            .wanted = "def f():\n    raise -" ++ d78 ++ "(\n        b\n    )\n",
        },
        .{
            .source = "async def f():\n    raise await " ++ d72 ++ "(b)\n",
            .wanted = "async def f():\n    raise await (\n        " ++ d72 ++ "(b)\n    )\n",
        },
        .{
            .source = "def f():\n    raise a.b(c).d(e).f(" ++ d70 ++ ")\n",
            .wanted = "def f():\n    raise (\n        a.b(c)\n        .d(e)\n        .f(" ++ d70 ++
                ")\n    )\n",
        },
        .{
            .source = "def f():\n    raise \"" ++ d40 ++ "\" \"" ++ d40 ++ "\"\n",
            .wanted = "def f():\n    raise (\n        \"" ++ d40 ++ "\"\n        \"" ++ d40 ++
                "\"\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a statement after a bare return keeps its parentheses and blank line" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n    if x:\n        return\n    ((self.test)())\n",
            .wanted = "def f():\n    if x:\n        return\n    ((self.test)())\n",
        },
        .{ .source = "def f():\n    return\n    (x)\n" },
        .{
            .source = "def f():\n    return; (x)\n",
            .wanted = "def f():\n    return\n    (x)\n",
        },
        .{ .source = "def f():\n    return  # c\n    (x)\n" },
        .{ .source = "def f():\n    if x:\n        return\n\n    (a)\n" },
        .{
            .source = "def f():\n    return \\\n        (x)\n",
            .wanted = "def f():\n    return x\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a bracketed lambda body keeps its parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "f = lambda: ([1, 2])\n" },
        .{ .source = "f = lambda: ((1, 2))\n" },
        .{ .source = "f = lambda: (())\n" },
        .{ .source = "f = lambda: ({})\n" },
        .{ .source = "f = lambda: ({1})\n" },
        .{ .source = "f = lambda: ([x for x in y])\n" },
        .{ .source = "f = lambda: ((x for x in y))\n" },
        .{ .source = "f = lambda: (([1, 2]))\n", .wanted = "f = lambda: ([1, 2])\n" },
        .{ .source = "f = lambda: (x)\n", .wanted = "f = lambda: x\n" },
        .{ .source = "f = lambda: ((x))\n", .wanted = "f = lambda: x\n" },
        .{ .source = "f = lambda: ([1, 2][0])\n", .wanted = "f = lambda: [1, 2][0]\n" },
        .{ .source = "f = lambda: ([1] + [2])\n", .wanted = "f = lambda: [1] + [2]\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment between doubled binary parentheses drops the outer pair" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = a or (\n    # c\n    (b and c)\n)\n",
            .wanted = "x = (\n    a\n    or\n    # c\n    (b and c)\n)\n",
        },
        .{
            .source = "x = a or (  # c\n    (b and c)\n)\n",
            .wanted = "x = (\n    a\n    or\n    # c\n    (b and c)\n)\n",
        },
        .{
            .source = "if a and (\n    (b != c)  # c\n):\n    pass\n",
            .wanted = "if (\n    a and (b != c)  # c\n):\n    pass\n",
        },
        .{
            .source = "if a and (\n    (b != c)\n    # c\n):\n    pass\n",
            .wanted = "if (\n    a and (b != c)\n    # c\n):\n    pass\n",
        },
        .{
            .source = "def f():\n    return a and (\n        (b != c)  # c\n    )\n",
            .wanted = "def f():\n    return (\n        a and (b != c)  # c\n    )\n",
        },
        .{
            .source = "x = (\n    # c\n    (b and c)\n) or d\n",
            .wanted = "x = (\n    # c\n    (b and c) or d\n)\n",
        },
        .{
            .source = "f(\n    a\n    or (\n        # c\n        (b and c)\n    )\n)\n",
            .wanted = "f(\n    a\n    or\n    # c\n    (b and c)\n)\n",
        },
        .{
            .source = "x = (\n    # c\n    (b and c)\n)\n",
            .wanted = "x = (\n    # c\n    b and c\n)\n",
        },
        .{
            .source = "x = a or (\n    # c\n    (b, c)\n)\n",
            .wanted = "x = a or (\n    # c\n    (b, c)\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "parenthesized multi-parameter lambdas and comprehension bodies drop redundant pairs" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = (lambda a, b: 1)\n", .wanted = "x = lambda a, b: 1\n" },
        .{ .source = "x = (lambda *args: 1)\n", .wanted = "x = lambda *args: 1\n" },
        .{ .source = "x = (lambda **kw: 1)\n", .wanted = "x = lambda **kw: 1\n" },
        .{ .source = "x = (lambda *, a: 1)\n", .wanted = "x = lambda *, a: 1\n" },
        .{
            .source = "def f():\n    if x:\n        return (lambda value, expression, " ++
                "connection: (None) if value is None else Decimal(value))\n",
            .wanted = "def f():\n    if x:\n        return lambda value, expression, " ++
                "connection: (\n            (None) if value is None else Decimal(value)\n" ++
                "        )\n",
        },
        .{
            .source = "f(\n    ((lambda s, User: (s.query)(User))),\n    (lambda s: s),\n)\n",
            .wanted = "f(\n    (lambda s, User: (s.query)(User)),\n    (lambda s: s),\n)\n",
        },
        .{
            .source = "x = [lambda: (None) for _ in y]\n",
            .wanted = "x = [lambda: None for _ in y]\n",
        },
        .{
            .source = "async def f():\n    return [lambda a: (a) async for a in y]\n",
            .wanted = "async def f():\n    return [lambda a: a async for a in y]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "doubled parentheses on for targets, assert messages, and expressions collapse in one pass" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a23: [23]u8 = @splat('a');
    const b20: [20]u8 = @splat('b');
    const a40: [40]u8 = @splat('a');
    const b41: [41]u8 = @splat('b');
    const m86: [86]u8 = @splat('M');

    const cases = [_]Case{
        .{
            .source = "for ((x, y)) in data:\n    pass\n",
            .wanted = "for x, y in data:\n    pass\n",
        },
        .{
            .source = "for ((x)) in data:\n    pass\n",
            .wanted = "for x in data:\n    pass\n",
        },
        .{
            .source = "assert x, ((\"" ++ m86 ++ "\"))\n",
            .wanted = "assert x, (\n    \"" ++ m86 ++ "\"\n)\n",
        },
        .{
            .source = "assert x, (((\"" ++ m86 ++ "\")))\n",
            .wanted = "assert x, (\n    \"" ++ m86 ++ "\"\n)\n",
        },
        .{
            .source = "x = (" ++ a23 ++ " if " ++ b20 ++
                " else (cccccccc + ((dddd - eeee)) / ff))\n",
            .wanted = "x = " ++ a23 ++ " if " ++ b20 ++
                " else (cccccccc + (dddd - eeee) / ff)\n",
        },
        .{
            .source = "x = ((" ++ a40 ++ " + " ++ b41 ++ "))\n",
            .wanted = "x = " ++ a40 ++ " + " ++ b41 ++ "\n",
        },
        .{
            .source = "f(\n    x,\n    lambda self, kw: ((wrapped_again_aaaaaaaaaaaaaaaaaaaaaa " ++
                "if to_translate is stmt else to_translate)),\n)\n",
            .wanted = "f(\n    x,\n    lambda self, kw: (\n" ++
                "        wrapped_again_aaaaaaaaaaaaaaaaaaaaaa " ++
                "if to_translate is stmt else to_translate\n    ),\n)\n",
        },
        .{
            .source = "x = {\n    \"table\": lambda t: (\n" ++
                "        (f'Table(\"{t.name}\", '\n" ++
                "        f\"entity={t.e}aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\")\n" ++
                "    ),\n}\n",
            .wanted = "x = {\n    \"table\": lambda t: (\n" ++
                "        f'Table(\"{t.name}\", entity={t.e}" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'\n    ),\n}\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after a parenthesized atom inlines or drops when headers overflow" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a68: [68]u8 = @splat('a');
    const a69: [69]u8 = @splat('a');
    const a71: [71]u8 = @splat('a');
    const a72: [72]u8 = @splat('a');
    const c60: [60]u8 = @splat('c');
    const c82: [82]u8 = @splat('c');
    const c83: [83]u8 = @splat('c');
    const c84: [84]u8 = @splat('c');

    const cases = [_]Case{
        .{
            .source = "def f():\n    return (" ++ a68 ++ ")  # 12345\n",
            .wanted = "def f():\n    return " ++ a68 ++ "  # 12345\n",
        },
        .{
            .source = "def f():\n    return (" ++ a69 ++ ")  # 12345\n",
            .wanted = "def f():\n    return (\n        " ++ a69 ++ "  # 12345\n    )\n",
        },
        .{
            .source = "def f():\n    return ((" ++ a71 ++ "))  # 12345\n",
            .wanted = "def f():\n    return (\n        " ++ a71 ++ "  # 12345\n    )\n",
        },
        .{
            .source = "def f():\n    return (" ++ a72 ++ ")  # 12345\n",
            .wanted = "def f():\n    return " ++ a72 ++ "  # 12345\n",
        },
        .{
            .source = "XXXXXXXXXXXXXXXXXXXXXXXXXXX = (name)  # " ++ c60 ++ "\n",
            .wanted = "XXXXXXXXXXXXXXXXXXXXXXXXXXX = (\n    name  # " ++ c60 ++ "\n)\n",
        },
        .{
            .source = "if (var_kw):  # " ++ c82 ++ "\n    pass\n",
            .wanted = "if (\n    var_kw\n):  # " ++ c82 ++ "\n    pass\n",
        },
        .{
            .source = "if (var_kw):  # " ++ c83 ++ "\n    pass\n",
            .wanted = "if var_kw:  # " ++ c83 ++ "\n    pass\n",
        },
        .{
            .source = "assert (var_kw)  # " ++ c84 ++ "\n",
            .wanted = "assert var_kw  # " ++ c84 ++ "\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a head bracket past the width keeps optional parentheses instead of overflowing" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a78: [78]u8 = @splat('a');
    const a79: [79]u8 = @splat('a');
    const a83: [83]u8 = @splat('a');
    const a76: [76]u8 = @splat('a');
    const b80: [80]u8 = @splat('b');
    const b82: [82]u8 = @splat('b');
    const ind20 = "if a:\n    if b:\n        if c:\n            if d:\n                if e:\n";
    const ind16 = "if a:\n    if b:\n        if c:\n            if d:\n";

    const call = "primary_key_columns = connection.introspection.get_primary_key_columns(" ++
        "cursor, table_name)";

    const cases = [_]Case{
        .{
            .source = "msg = " ++ a78 ++ " % (join)(x)\n",
            .wanted = "msg = " ++ a78 ++ " % (\n    join\n)(x)\n",
        },
        .{
            .source = "msg = " ++ a79 ++ " % (join)(x)\n",
            .wanted = "msg = (\n    " ++ a79 ++ "\n    % (join)(x)\n)\n",
        },
        .{
            .source = "if " ++ a83 ++ " % (join)(x):\n    pass\n",
            .wanted = "if (\n    " ++ a83 ++ "\n    % (join)(x)\n):\n    pass\n",
        },
        .{
            .source = "def f():\n    return " ++ a76 ++ " % (join)(x)\n",
            .wanted = "def f():\n    return (\n        " ++ a76 ++
                "\n        % (join)(x)\n    )\n",
        },
        .{
            .source = "msg = f(a) + " ++ b80 ++ " % (join)(x)\n",
            .wanted = "msg = f(\n    a\n) + " ++ b80 ++ " % (\n    join\n)(x)\n",
        },
        .{
            .source = "msg = f(a) + " ++ b82 ++ " % (join)(x)\n",
            .wanted = "msg = (\n    f(a)\n    + " ++ b82 ++ "\n    % (join)(x)\n)\n",
        },
        .{
            .source = ind20 ++ "                    " ++ call ++ " or [1]\n",
            .wanted = ind20 ++ "                    primary_key_columns = (\n" ++
                "                        connection.introspection.get_primary_key_columns(\n" ++
                "                            cursor, table_name\n" ++
                "                        )\n" ++
                "                        or [1]\n" ++
                "                    )\n",
        },
        .{
            .source = ind20 ++ "                    " ++ call ++ " or (x)\n",
            .wanted = ind20 ++ "                    primary_key_columns = (\n" ++
                "                        connection.introspection.get_primary_key_columns(\n" ++
                "                            cursor, table_name\n" ++
                "                        )\n" ++
                "                        or (x)\n" ++
                "                    )\n",
        },
        .{
            .source = ind16 ++ "                " ++ call ++ " or [1]\n",
            .wanted = ind16 ++ "                primary_key_columns = " ++
                "connection.introspection.get_primary_key_columns(\n" ++
                "                    cursor, table_name\n" ++
                "                ) or [1]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a call on a bracketed callee keeps optional parentheses when its tail overflows" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a81: [81]u8 = @splat('a');
    const a82: [82]u8 = @splat('a');
    const a85: [85]u8 = @splat('a');
    const a50: [50]u8 = @splat('a');
    const b50: [50]u8 = @splat('b');

    const cases = [_]Case{
        .{
            .source = "assert (repr)(r) == \"" ++ a81 ++ "\"\n",
            .wanted = "assert (repr)(\n    r\n) == \"" ++ a81 ++ "\"\n",
        },
        .{
            .source = "assert (repr)(r) == \"" ++ a82 ++ "\"\n",
            .wanted = "assert (\n    (repr)(r)\n    == \"" ++ a82 ++ "\"\n)\n",
        },
        .{
            .source = "x = (repr)(r) == \"" ++ a85 ++ "\"\n",
            .wanted = "x = (\n    (repr)(r)\n    == \"" ++ a85 ++ "\"\n)\n",
        },
        .{
            .source = "assert (repr)(r)(s) == \"" ++ a85 ++ "\"\n",
            .wanted = "assert (\n    (repr)(r)(s)\n    == \"" ++ a85 ++ "\"\n)\n",
        },
        .{
            .source = "assert (repr)(r) == (\"" ++ a50 ++ "\" \"" ++ b50 ++ "\")\n",
            .wanted = "assert (repr)(r) == (\n    \"" ++ a50 ++ "\"\n    \"" ++ b50 ++ "\"\n)\n",
        },
        .{
            .source = "assert (repr)(r) == f(\"" ++ a85 ++ "\")\n",
            .wanted = "assert (repr)(r) == f(\n    \"" ++ a85 ++ "\"\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "nested yield lambda bodies and loop iterables match ruff" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a40: [40]u8 = @splat('a');
    const b40: [40]u8 = @splat('b');
    const d40: [40]u8 = @splat('d');
    const d50: [50]u8 = @splat('d');
    const d60: [60]u8 = @splat('d');
    const d67: [67]u8 = @splat('d');

    const deep_source = "def f():\n    x = yield " ++
        "lambda: lambda: lambda: lambda: lambda: lambda: " ++
        "lambda: lambda: lambda: lambda: lambda: lambda: foo(" ++ d40 ++ ")\n";

    const deep_wanted = "def f():\n    x = (\n" ++
        "        yield lambda: (\n" ++
        "            lambda: (\n" ++
        "                lambda: (\n" ++
        "                    lambda: (\n" ++
        "                        lambda: (\n" ++
        "                            lambda: (\n" ++
        "                                lambda: (\n" ++
        "                                    lambda: (\n" ++
        "                                        lambda: (\n" ++
        "                                            lambda: (\n" ++
        "                                                lambda: (\n" ++
        "                                                    lambda: foo(\n" ++
        "                                                        " ++ d40 ++ "\n" ++
        "                                                    )\n" ++
        "                                                )\n" ++
        "                                            )\n" ++
        "                                        )\n" ++
        "                                    )\n" ++
        "                                )\n" ++
        "                            )\n" ++
        "                        )\n" ++
        "                    )\n" ++
        "                )\n" ++
        "            )\n" ++
        "        )\n" ++
        "    )\n";

    const cases = [_]Case{
        .{
            .source = "def f():\n    x = yield lambda: ((((foo(" ++ d50 ++ ")))))\n",
            .wanted = "def f():\n    x = yield lambda: foo(" ++ d50 ++ ")\n",
        },
        .{
            .source = "def f():\n    x = yield from lambda: ((((foo(" ++ d50 ++ ")))))\n",
            .wanted = "def f():\n    x = yield from lambda: foo(" ++ d50 ++ ")\n",
        },
        .{
            .source = "def f():\n    x = yield lambda: ((((((((((((((((foo(" ++ d67 ++
                ")))))))))))))))))\n",
            .wanted = "def f():\n    x = yield lambda: foo(\n        " ++ d67 ++ "\n    )\n",
        },
        .{
            .source = "def f():\n    x = yield from lambda: foo(" ++ d60 ++ ")\n",
            .wanted = "def f():\n    x = yield from lambda: foo(\n        " ++ d60 ++
                "\n    )\n",
        },
        .{
            .source = "def f():\n    x = yield lambda: (yield lambda: (yield lambda: foo(" ++
                d50 ++ ")))\n",
            .wanted = "def f():\n    x = yield lambda: (\n        yield lambda: (\n" ++
                "            yield lambda: foo(" ++ d50 ++ ")\n        )\n    )\n",
        },
        .{ .source = deep_source, .wanted = deep_wanted },
        .{
            .source = "def f():\n    for " ++ a40 ++ " in (yield lambda: foo(" ++ b40 ++
                ")):\n        pass\n",
            .wanted = "def f():\n    for " ++ a40 ++ " in (\n        yield lambda: foo(" ++
                b40 ++ ")\n    ):\n        pass\n",
        },
        .{
            .source = "def f():\n    for (" ++ a40 ++ ") in (yield lambda: (foo(" ++ b40 ++
                "))):\n        pass\n",
            .wanted = "def f():\n    for " ++ a40 ++ " in (\n        yield lambda: foo(" ++
                b40 ++ ")\n    ):\n        pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "raise from clauses wrap expression and cause as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a30: [30]u8 = @splat('a');
    const a40: [40]u8 = @splat('a');
    const b30: [30]u8 = @splat('b');
    const b40: [40]u8 = @splat('b');
    const b60: [60]u8 = @splat('b');
    const c30: [30]u8 = @splat('c');
    const c40: [40]u8 = @splat('c');
    const d30: [30]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "raise ValueError(" ++ a40 ++ ") from RuntimeError(" ++ b40 ++ ")\n",
            .wanted = "raise ValueError(" ++ a40 ++ ") from RuntimeError(\n    " ++ b40 ++
                "\n)\n",
        },
        .{
            .source = "raise " ++ a30 ++ " + " ++ b30 ++ " from " ++ c30 ++ " + " ++ d30 ++ "\n",
            .wanted = "raise " ++ a30 ++ " + " ++ b30 ++ " from (\n    " ++ c30 ++ " + " ++
                d30 ++ "\n)\n",
        },
        .{
            .source = "raise err + other from " ++ b40 ++ " + " ++ c40 ++ "\n",
            .wanted = "raise err + other from (\n    " ++ b40 ++ " + " ++ c40 ++ "\n)\n",
        },
        .{
            .source = "raise err + other from func(" ++ b60 ++ ")\n",
            .wanted = "raise err + other from func(\n    " ++ b60 ++ "\n)\n",
        },
        .{
            .source = "raise " ++ a40 ++ " + " ++ a40 ++ " from " ++ b40 ++ " + " ++ b40 ++ "\n",
            .wanted = "raise (\n    " ++ a40 ++ " + " ++ a40 ++ "\n) from (\n    " ++ b40 ++
                " + " ++ b40 ++ "\n)\n",
        },
        .{
            .source = "raise (" ++ a40 ++ " + " ++ a40 ++ ") from (" ++ b40 ++ " + " ++ b40 ++
                ")\n",
            .wanted = "raise (\n    " ++ a40 ++ " + " ++ a40 ++ "\n) from (\n    " ++ b40 ++
                " + " ++ b40 ++ "\n)\n",
        },
        .{
            .source = "raise " ++ a40 ++ " + " ++ a40 ++ " from lambda: " ++ b40 ++ " + " ++
                b40 ++ "\n",
            .wanted = "raise (\n    " ++ a40 ++ " + " ++ a40 ++ "\n) from (\n    lambda: (\n" ++
                "        " ++ b40 ++ "\n        + " ++ b40 ++ "\n    )\n)\n",
        },
        .{
            .source = "raise " ++ a40 ++ " + " ++ a40 ++ " from lambda: (lambda: (lambda: " ++
                b40 ++ " + " ++ b40 ++ "))\n",
            .wanted = "raise (\n    " ++ a40 ++ " + " ++ a40 ++ "\n) from (\n    lambda: (\n" ++
                "        lambda: (\n            lambda: (\n                " ++ b40 ++ "\n" ++
                "                + " ++ b40 ++ "\n            )\n        )\n    )\n)\n",
        },
        .{
            .source = "async def f():\n    raise " ++ a40 ++ " + " ++ a40 ++
                " from await foo(" ++ b40 ++ ")\n",
            .wanted = "async def f():\n    raise (\n        " ++ a40 ++ "\n        + " ++ a40 ++
                "\n    ) from await foo(" ++ b40 ++ ")\n",
        },
        .{
            .source = "raise " ++ a40 ++ " + " ++ a40 ++ " from " ++ b40 ++ ".attr.other(" ++
                a40 ++ ")\n",
            .wanted = "raise (\n    " ++ a40 ++ " + " ++ a40 ++ "\n) from " ++ b40 ++
                ".attr.other(\n    " ++ a40 ++ "\n)\n",
        },
        .{
            .source = "def f():\n    raise ValueError(" ++ a40 ++ ") from " ++ b40 ++ " + " ++
                b40 ++ "\n",
            .wanted = "def f():\n    raise ValueError(" ++ a40 ++ ") from (\n        " ++ b40 ++
                "\n        + " ++ b40 ++ "\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "parentheses around an attribute of a value with a trailing comment stay" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = (\n    (\n        a  # a\n    ).real  # b\n)\n" },
        .{
            .source = "def f():\n    return (\n        (\n" ++
                "            a  # a\n        ).real  # b\n    )\n",
        },
        .{ .source = "x += (\n    (\n        a  # a\n    ).real  # b\n)\n" },
        .{
            .source = "for x in (\n    (\n        a  # a\n" ++
                "    ).real  # b\n):\n    pass\n",
        },
        .{ .source = "x = (\n    not (\n        a  # a\n    ).real  # b\n)\n" },
        .{
            .source = "async def f():\n    x = (\n        await (\n" ++
                "            a  # a\n        ).real  # b\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a trailing comment inside the value of an attribute keeps the outer parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = (\n    (\n        a  # a\n    ).b.c  # b\n)\n" },
        .{ .source = "x = (\n    (\n        a(b)  # a\n    ).c()  # b\n)\n" },
        .{ .source = "x = (\n    (\n        a  # a\n    ).b[c]  # b\n)\n" },
        .{
            .source = "x = (\n    ((\n        a  # a\n    )).real  # b\n)\n",
            .wanted = "x = (\n    (\n        a  # a\n    ).real  # b\n)\n",
        },
        .{ .source = "x = (\n    (\n        a  # a\n" ++ "        # c\n    ).real  # b\n)\n" },
        .{
            .source = "x = (\n    1  # a\n    .real  # b\n)\n",
            .wanted = "x = (\n    (\n        1  # a\n    ).real  # b\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an attribute of a value with a trailing comment takes parentheses when it is long" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const tail = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{
            .source = "x = (\n    a  # a\n)." ++ tail ++ "\n",
            .wanted = "x = (\n    (\n        a  # a\n    )." ++ tail ++ "\n)\n",
        },
        .{
            .source = "x = (\n    a  # a\n)." ++ tail ++ "(b)\n",
            .wanted = "x = (\n    (\n        a  # a\n    )." ++ tail ++
                "(\n        b\n    )\n)\n",
        },
        .{
            .source = "x = ((\n    a  # a\n)." ++ tail ++ ")\n",
            .wanted = "x = (\n    (\n        a  # a\n    )." ++ tail ++ "\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "parentheses around a value with an own line or nested comment still go" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (\n    (\n        a\n        # a\n    ).real  # b\n)\n",
            .wanted = "x = (\n    a\n    # a\n).real  # b\n",
        },
        .{
            .source = "x = (\n    (\n        a(\n            b  # a\n" ++
                "        )\n    ).real  # b\n)\n",
            .wanted = "x = (\n    a(\n        b  # a\n    )\n).real  # b\n",
        },
        .{
            .source = "x = (\n    (\n        a  # a\n    )[b].c  # b\n)\n",
            .wanted = "x = (\n    a  # a\n)[b].c  # b\n",
        },
        .{
            .source = "x = (\n    (\n        a  # a\n    )(b)  # b\n)\n",
            .wanted = "x = (\n    a  # a\n)(b)  # b\n",
        },
        .{
            .source = "x = (\n    (\n        a  # a\n    ).real\n)\n",
            .wanted = "x = (\n    a  # a\n).real\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented value before a long attribute takes parentheses in other statements" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const tail = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{
            .source = "x += (\n    a  # a\n)." ++ tail ++ "\n",
            .wanted = "x += (\n    (\n        a  # a\n    )." ++ tail ++ "\n)\n",
        },
        .{
            .source = "x: int = (\n    a  # a\n)." ++ tail ++ "\n",
            .wanted = "x: int = (\n    (\n        a  # a\n    )." ++ tail ++ "\n)\n",
        },
        .{
            .source = "for x in (\n    a  # a\n)." ++ tail ++ ":\n    pass\n",
            .wanted = "for x in (\n    (\n        a  # a\n    )." ++ tail ++
                "\n):\n    pass\n",
        },
        .{
            .source = "x = not (\n    a  # a\n)." ++ tail ++ "\n",
            .wanted = "x = (\n    not (\n        a  # a\n    )." ++ tail ++ "\n)\n",
        },
        .{
            .source = "async def f():\n    x = await (\n        a  # a\n    )." ++ tail ++
                "\n",
            .wanted = "async def f():\n    x = (\n        await (\n" ++
                "            a  # a\n        )." ++ tail ++ "\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented value before a long attribute takes parentheses in a raise" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const tail = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{
            .source = "raise (\n    a  # a\n)." ++ tail ++ "\n",
            .wanted = "raise (\n    (\n        a  # a\n    )." ++ tail ++ "\n)\n",
        },
        .{
            .source = "raise a from (\n    b  # b\n)." ++ tail ++ "\n",
            .wanted = "raise a from (\n    (\n        b  # b\n    )." ++ tail ++ "\n)\n",
        },
        .{
            .source = "raise -(\n    a  # a\n)." ++ tail ++ "\n",
            .wanted = "raise (\n    -(\n        a  # a\n    )." ++ tail ++ "\n)\n",
        },
        .{
            .source = "raise (\n    a  # a\n)." ++ tail ++ "(b)\n",
            .wanted = "raise (\n    (\n        a  # a\n    )." ++ tail ++
                "(\n        b\n    )\n)\n",
        },
        .{ .source = "raise (\n    a  # a\n).b\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented value before a long attribute takes parentheses in a yield" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const tail = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{
            .source = "def f():\n    x = yield (\n        a  # a\n    )." ++ tail ++ "\n",
            .wanted = "def f():\n    x = (\n        yield (\n" ++
                "            a  # a\n        )." ++ tail ++ "\n    )\n",
        },
        .{
            .source = "def f():\n    yield (\n        a  # a\n    )." ++ tail ++ "\n",
            .wanted = "def f():\n    yield (\n        (\n            a  # a\n        )." ++
                tail ++ "\n    )\n",
        },
        .{
            .source = "def f():\n    x = yield from (\n        a  # a\n    )." ++ tail ++
                "\n",
            .wanted = "def f():\n    x = (\n        yield from (\n" ++
                "            a  # a\n        )." ++ tail ++ "\n    )\n",
        },
        .{
            .source = "def f():\n    x += yield (\n        a  # a\n    )." ++ tail ++ "\n",
            .wanted = "def f():\n    x += (\n        yield (\n" ++
                "            a  # a\n        )." ++ tail ++ "\n    )\n",
        },
        .{ .source = "def f():\n    x = yield (\n        a  # a\n    ).b\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented value before a long attribute takes parentheses in more assignments" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const tail = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{
            .source = "type X = (\n    a  # a\n)." ++ tail ++ "\n",
            .wanted = "type X = (\n    (\n        a  # a\n    )." ++ tail ++ "\n)\n",
        },
        .{
            .source = "x = y = (\n    a  # a\n)." ++ tail ++ "\n",
            .wanted = "x = y = (\n    (\n        a  # a\n    )." ++ tail ++ "\n)\n",
        },
        .{
            .source = "x[0] = (\n    a  # a\n)." ++ tail ++ "\n",
            .wanted = "x[0] = (\n    (\n        a  # a\n    )." ++ tail ++ "\n)\n",
        },
        .{
            .source = "async def f():\n    async for x in (\n        a  # a\n    )." ++ tail ++
                ":\n        pass\n",
            .wanted = "async def f():\n    async for x in (\n" ++
                "        (\n            a  # a\n        )." ++ tail ++ "\n    ):\n        pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "any value with a trailing comment before a long attribute takes parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const tail = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{
            .source = "x = ((\n    a  # a\n))." ++ tail ++ "\n",
            .wanted = "x = (\n    (\n        a  # a\n    )." ++ tail ++ "\n)\n",
        },
        .{
            .source = "x = (\n    1  # a\n)." ++ tail ++ "\n",
            .wanted = "x = (\n    (\n        1  # a\n    )." ++ tail ++ "\n)\n",
        },
        .{
            .source = "x = (\n    'a'  # a\n)." ++ tail ++ "\n",
            .wanted = "x = (\n    (\n        \"a\"  # a\n    )." ++ tail ++ "\n)\n",
        },
        .{
            .source = "x = (\n    a(b)  # a\n)." ++ tail ++ "\n",
            .wanted = "x = (\n    (\n        a(b)  # a\n    )." ++ tail ++ "\n)\n",
        },
        .{
            .source = "x = (\n    a  # type: ignore\n)." ++ tail ++ "\n",
            .wanted = "x = (\n    (\n        a  # type: ignore\n    )." ++ tail ++ "\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "the attribute of a parenthesized value without a comment never takes parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const tail = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{
            .source = "x = ((\n    a\n)." ++ tail ++ ")\n",
            .wanted = "x = (\n    a\n)." ++ tail ++ "\n",
        },
        .{ .source = "def f():\n    return (\n        a\n    )." ++ tail ++ "\n" },
        .{ .source = "if (\n    a\n)." ++ tail ++ ":\n    pass\n" },
        .{ .source = "x = ((a)." ++ tail ++ ")\n", .wanted = "x = (\n    a\n)." ++ tail ++ "\n" },
        .{ .source = "x = [a]." ++ tail ++ "\n", .wanted = "x = [\n    a\n]." ++ tail ++ "\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented value before a long attribute takes parentheses in a return annotation" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const tail = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{
            .source = "def f(x) -> (\n    a  # a\n)." ++ tail ++ ": ...\n",
            .wanted = "def f(\n    x,\n) -> (\n    (\n        a  # a\n    )." ++ tail ++
                "\n): ...\n",
        },
        .{ .source = "def f(x) -> (\n    a  # a\n).b: ...\n" },
        .{
            .source = "def f() -> (\n    a  # a\n)." ++ tail ++ ": ...\n",
            .wanted = "def f() -> (\n    (\n        a  # a\n    )." ++ tail ++ "\n): ...\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "the width after a commented value counts the trailing comment" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const tail = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const name = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{ .source = "x = (\n    a  # a\n)." ++ tail ++ "\n" },
        .{
            .source = "x = (\n    a  # a\n)." ++ tail ++ "n\n",
            .wanted = "x = (\n    (\n        a  # a\n    )." ++ tail ++ "n\n)\n",
        },
        .{
            .source = "x = (\n    a  # a\n)." ++ name ++ "  # bbbbbbbbbb\n",
            .wanted = "x = (\n    (\n        a  # a\n    )." ++ name ++
                "\n)  # bbbbbbbbbb\n",
        },
        .{ .source = "x = (\n    a  # a\n)." ++ name ++ "  # type: ignore\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

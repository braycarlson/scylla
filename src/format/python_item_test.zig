const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a with target breaks before the expression it names" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "with llllllllllllllllllllllllllllllllllllllll(mmmmmmmmmmmmmmmmmmmm) as (l" ++
                "lllllllllllllllllllllllllllllllllllllll, mmmmmmmmmmmmmmmmmmmm):\n    pass\n",
            .wanted = "with llllllllllllllllllllllllllllllllllllllll(mmmmmmmmmmmmmmmmmmmm) as (" ++
                "\n    llllllllllllllllllllllllllllllllllllllll,\n    mmmmmmmmmmmmmmmmmmmm,\n):" ++
                "\n    pass\n",
        },
        .{
            .source = "with llllllllllllllllllllllllllllllllllllllll as llllllllllllllllllllllll" ++
                "llllllllllllllll[mmmmmmmmmmmmmmmmmmmm]:\n    pass\n",
            .wanted = "with (\n    llllllllllllllllllllllllllllllllllllllll as lllllllllllllllll" ++
                "lllllllllllllllllllllll[\n        mmmmmmmmmmmmmmmmmmmm\n    ]\n):\n    pass\n",
        },
        .{
            .source = "with (a) as (llllllllllllllllllllllllllllllllllllllll, llllllllllllllllll" ++
                "llllllllllllllllllllll):\n    pass\n",
            .wanted = "with (\n    a as (\n        llllllllllllllllllllllllllllllllllllllll,\n  " ++
                "      llllllllllllllllllllllllllllllllllllllll,\n    )\n):\n    pass\n",
        },
        .{
            .source = "with (a.b(c)) as (llllllllllllllllllllllllllllllllllllllll, lllllllllllll" ++
                "lllllllllllllllllllllllllll):\n    pass\n",
            .wanted = "with a.b(c) as (\n    llllllllllllllllllllllllllllllllllllllll,\n    llll" ++
                "llllllllllllllllllllllllllllllllllll,\n):\n    pass\n",
        },
        .{
            .source = "with a or b as (llllllllllllllllllllllllllllllllllllllll, lllllllllllllll" ++
                "lllllllllllllllllllllllll):\n    pass\n",
            .wanted = "with (\n    a or b as (\n        llllllllllllllllllllllllllllllllllllllll" ++
                ",\n        llllllllllllllllllllllllllllllllllllllll,\n    )\n):\n    pass\n",
        },
        .{
            .source = "with (a or b) as (llllllllllllllllllllllllllllllllllllllll, lllllllllllll" ++
                "lllllllllllllllllllllllllll):\n    pass\n",
            .wanted = "with (\n    a or b as (\n        llllllllllllllllllllllllllllllllllllllll" ++
                ",\n        llllllllllllllllllllllllllllllllllllllll,\n    )\n):\n    pass\n",
        },
        .{
            .source = "with llllllllllllllllllllllllllllllllllllllll.mmmmmmmmmmmmmmmmmmmm(llllll" ++
                "llllllllllllllllllllllllllllllllll) as x:\n    pass\n",
            .wanted = "with llllllllllllllllllllllllllllllllllllllll.mmmmmmmmmmmmmmmmmmmm(\n    " ++
                "llllllllllllllllllllllllllllllllllllllll\n) as x:\n    pass\n",
        },
        .{
            .source = "with (llllllllllllllllllllllllllllllllllllllll.mmmmmmmmmmmmmmmmmmmm(lllll" ++
                "lllllllllllllllllllllllllllllllllll) as x):\n    pass\n",
            .wanted = "with llllllllllllllllllllllllllllllllllllllll.mmmmmmmmmmmmmmmmmmmm(\n    " ++
                "llllllllllllllllllllllllllllllllllllllll\n) as x:\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a with item keeps the pair around its expression only while it breaks" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "with (llllllllllllllllllllllllllllllllllllllll or mmmmmmmmmmmmmmmmmmmmmmm" ++
                "mmmmmmmmmmmmmmmmm) as a:\n    pass\n",
            .wanted = "with (\n    llllllllllllllllllllllllllllllllllllllll or mmmmmmmmmmmmmmmmm" ++
                "mmmmmmmmmmmmmmmmmmmmmmm\n) as a:\n    pass\n",
        },
        .{
            .source = "with ((llllllllllllllllllllllllllllllllllllllll or mmmmmmmmmmmmmmmmmmmmmm" ++
                "mmmmmmmmmmmmmmmmmm) as a):\n    pass\n",
            .wanted = "with (\n    llllllllllllllllllllllllllllllllllllllll or mmmmmmmmmmmmmmmmm" ++
                "mmmmmmmmmmmmmmmmmmmmmmm\n) as a:\n    pass\n",
        },
        .{
            .source = "with ((llllllllllllllllllllllllllllllllllllllll or mmmmmmmmmmmmmmmmmmmmmm" ++
                "mmmmmmmmmmmmmmmmmm) as a, b):\n    pass\n",
            .wanted = "with (\n    (\n        llllllllllllllllllllllllllllllllllllllll\n        " ++
                "or mmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmm\n    ) as a,\n    b,\n):\n    pass\n",
        },
        .{
            .source = "with (llllllllllllllllllll or mmmmmmmmmmmmmmmmmmmm) as a:\n    pass\n",
            .wanted = "with llllllllllllllllllll or mmmmmmmmmmmmmmmmmmmm as a:\n    pass\n",
        },
        .{
            .source = "with ((llllllllllllllllllll or mmmmmmmmmmmmmmmmmmmm) as a, b as c):\n    " ++
                "pass\n",
            .wanted = "with llllllllllllllllllll or mmmmmmmmmmmmmmmmmmmm as a, b as c:\n    pass\n",
        },
        .{
            .source = "with (llllllllllllllllllll | mmmmmmmmmmmmmmmmmmmm) as [\n    a,\n]:\n    " ++
                "pass\n",
            .wanted = "with (\n    llllllllllllllllllll | mmmmmmmmmmmmmmmmmmmm as [\n        a," ++
                "\n    ]\n):\n    pass\n",
        },
        .{
            .source = "with ((yield) as a):\n    pass\n",
            .wanted = "with (yield) as a:\n    pass\n",
        },
        .{
            .source = "with (\"s\") as a, (b) as (c, d):\n    pass\n",
            .wanted = "with \"s\" as a, b as (c, d):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a tuple as a with item keeps the pair that makes it one item" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "with ((a, b)):\n    pass\n" },
        .{ .source = "with ((a, b)) as c:\n    pass\n", .wanted = "with (a, b) as c:\n    pass\n" },
        .{ .source = "with (a, b):\n    pass\n", .wanted = "with a, b:\n    pass\n" },
        .{ .source = "with ((a, b), c):\n    pass\n", .wanted = "with (a, b), c:\n    pass\n" },
        .{ .source = "with ((a, b) as c):\n    pass\n", .wanted = "with (a, b) as c:\n    pass\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment between a with item and its target moves behind the colon" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "with ((a)  # n\n as b):\n    pass\n",
            .wanted = "with a as b:  # n\n    pass\n",
        },
        .{
            .source = "with ((a(b))  # n\n as c):  # m\n    pass\n",
            .wanted = "with a(b) as c:  # n  # m\n    pass\n",
        },
        .{
            .source = "with ((a(b))\n# n\n as c):  # m\n    pass\n",
            .wanted = "with a(b) as c:\n    # n  # m\n    pass\n",
        },
        .{
            .source = "with ((a(b))  # n\n# o\n as c):\n    pass\n",
            .wanted = "with a(b) as c:  # n\n    # o\n    pass\n",
        },
        .{
            .source = "with ((a(b))  # n\n as c): pass\n",
            .wanted = "with a(b) as c:  # n\n    pass\n",
        },
        .{
            .source = "with ((a(b))  # n\n as c, d):\n    pass\n",
            .wanted = "with (\n    (\n        a(b)  # n\n    ) as c,\n    d,\n):\n    pass\n",
        },
        .{
            .source = "with ((a or b)  # n\n as c):\n    pass\n",
            .wanted = "with (\n    a or b  # n\n) as c:\n    pass\n",
        },
        .{
            .source = "with ((a or b)\n# n\n as c):\n    pass\n",
            .wanted = "with a or b as c:\n    # n\n    pass\n",
        },
        .{
            .source = "with ((a(b)) as c  # n\n):\n    pass\n",
            .wanted = "with (\n    a(b) as c  # n\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment ahead of a with item opens the items below the parenthesis" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "with (\n# n\n(aa | b.c) as [d,], e):\n    pass\n",
            .wanted = "with (\n    # n\n    aa | b.c as [\n        d,\n    ],\n    e,\n):\n    p" ++
                "ass\n",
        },
        .{
            .source = "with (  # n\na as b):\n    pass\n",
            .wanted = "with (  # n\n    a as b\n):\n    pass\n",
        },
        .{
            .source = "with (  # n\na, b as c):\n    pass\n",
            .wanted = "with (  # n\n    a,\n    b as c,\n):\n    pass\n",
        },
        .{
            .source = "with (a(  # n\n) | b) as c:\n    pass\n",
            .wanted = "with (\n    a(  # n\n    )\n    | b\n) as c:\n    pass\n",
        },
        .{
            .source = "with (a | b(\n# n\n)) as c:\n    pass\n",
            .wanted = "with (\n    a\n    | b(\n        # n\n    )\n) as c:\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

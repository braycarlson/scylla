const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a python 3.8 target formats the grammar of every later version" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    runner.held.defaults.python_version = .py38;

    const cases = [_]Case{
        .{
            .source = "x = f'{a('b')}'\n",
            .wanted = "x = f\"{a('b')}\"\n",
        },
        .{
            .source = "x = f\"{a[\"b\"]}\"\n",
            .wanted = "x = f\"{a['b']}\"\n",
        },
        .{
            .source = "x = f'{\"\\n\".join(a)}'\n",
            .wanted = "x = f\"{'\\n'.join(a)}\"\n",
        },
        .{
            .source = "x = f\"{f\"{f\"{a}\"}\"}\"\n",
            .wanted = "x = f\"{f'{f\"{a}\"}'}\"\n",
        },
        .{
            .source = "x = f\"{a  # b\n}\"\n",
            .wanted = "x = f\"{\n    a  # b\n}\"\n",
        },
        .{
            .source = "x = t\"hello {name}\"\n",
        },
        .{
            .source = "lazy   from a import b\n",
            .wanted = "lazy from a import b\n",
        },
        .{
            .source = "x = [*y   for y in z]\n",
            .wanted = "x = [*y for y in z]\n",
        },
        .{
            .source = "def f[T   = int](*args: *Ts): pass\n",
            .wanted = "def f[T = int](*args: *Ts):\n    pass\n",
        },
        .{
            .source = "try:\n    pass\nexcept* (A, B):\n    pass\n",
        },
        .{
            .source = "try:\n    pass\nexcept A, B:\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a python 3.12 target keeps the quotes a nested string can reuse" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    runner.held.defaults.python_version = .py312;

    const cases = [_]Case{
        .{
            .source = "x = f'{a('b')}'\n",
            .wanted = "x = f\"{a('b')}\"\n",
        },
        .{
            .source = "x = f\"{a[\"b\"]}\"\n",
            .wanted = "x = f\"{a['b']}\"\n",
        },
        .{
            .source = "x = f'{\"\\n\".join(a)}'\n",
            .wanted = "x = f\"{'\\n'.join(a)}\"\n",
        },
        .{
            .source = "x = f\"{f\"{f\"{a}\"}\"}\"\n",
            .wanted = "x = f\"{f'{f\"{a}\"}'}\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a python 3.8 target drops the parentheses of with items that fit" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    runner.held.defaults.python_version = .py38;

    const cases = [_]Case{
        .{
            .source = "with (a, b):\n    pass\n",
            .wanted = "with a, b:\n    pass\n",
        },
        .{
            .source = "with (a as b, c as d): pass\n",
            .wanted = "with a as b, c as d:\n    pass\n",
        },
        .{
            .source = "with ((a, b) as c, d): pass\n",
            .wanted = "with (a, b) as c, d:\n    pass\n",
        },
        .{
            .source = "with (a as b): pass\n",
            .wanted = "with a as b:\n    pass\n",
        },
        .{
            .source = "with (a as b,): pass\n",
            .wanted = "with (\n    a as b,\n):\n    pass\n",
        },
        .{
            .source = "async def f():\n" ++
                "    async with (a as b, c as d): pass\n" ++
                "    async with (a as b): pass\n",
            .wanted = "async def f():\n" ++
                "    async with a as b, c as d:\n" ++
                "        pass\n" ++
                "    async with a as b:\n" ++
                "        pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a python 3.8 target splits the context expression of a sole with item" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    runner.held.defaults.python_version = .py38;

    const cases = [_]Case{
        .{
            .source = "with (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa as cccccccccccccccccccc" ++
                "cccccccccccccccc):\n" ++
                "    pass\n",
            .wanted = "with aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa as ccccccccccccccccccccc" ++
                "ccccccccccccccc:\n" ++
                "    pass\n",
        },
        .{
            .source = "with (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa as cccccccccccccccccccc" ++
                "ccccccccccccccccc):\n" ++
                "    pass\n",
            .wanted = "with aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa as ccccccccccccccccccccc" ++
                "cccccccccccccccc:\n" ++
                "    pass\n",
        },
        .{
            .source = "with aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa as ccccccccccccccccccccc" ++
                "ccccccccccccccc:\n" ++
                "    pass\n",
        },
        .{
            .source = "with aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa as ccccccccccccccccccccc" ++
                "cccccccccccccccc:\n" ++
                "    pass\n",
        },
        .{
            .source = "with (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(dddddddddd) as cccccccc" ++
                "cccccccccccccccc):\n" ++
                "    pass\n",
            .wanted = "with aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(dddddddddd) as ccccccccc" ++
                "ccccccccccccccc:\n" ++
                "    pass\n",
        },
        .{
            .source = "with (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(dddddddddd) as cccccccc" ++
                "ccccccccccccccccc):\n" ++
                "    pass\n",
            .wanted = "with aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(dddddddddd) as ccccccccc" ++
                "cccccccccccccccc:\n" ++
                "    pass\n",
        },
        .{
            .source = "with (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa as b, ccccccccccccccccc" ++
                "ccccccccccccccccc as d):\n" ++
                "    pass\n",
            .wanted = "with (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa as b,\n" ++
                "    cccccccccccccccccccccccccccccccccc as d,\n" ++
                "):\n" ++
                "    pass\n",
        },
        .{
            .source = "with (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa as b, ccccccccccccccccc" ++
                "cccccccccccccccccc as d):\n" ++
                "    pass\n",
            .wanted = "with (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa as b,\n" ++
                "    ccccccccccccccccccccccccccccccccccc as d,\n" ++
                "):\n" ++
                "    pass\n",
        },
        .{
            .source = "with (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa as b, ccccccccccccccccc" ++
                "ccccccccccccccccccc as d):\n" ++
                "    pass\n",
            .wanted = "with (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa as b,\n" ++
                "    cccccccccccccccccccccccccccccccccccc as d,\n" ++
                "):\n" ++
                "    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

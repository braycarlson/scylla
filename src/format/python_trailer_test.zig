const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "an own-line comment before a trailer splits the operators around it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (x + a\n# c\n(d) if d else e)\n",
            .wanted = "x = (\n    x\n    + a\n    # c\n    (d)\n    if d\n    else e\n)\n",
        },
        .{
            .source = "x = (x + a\n# c\n.d if d else e)\n",
            .wanted = "x = (\n    x\n    + a\n    # c\n    .d\n    if d\n    else e\n)\n",
        },
        .{
            .source = "x = (x + a\n# c\n.d(e) if d else e)\n",
            .wanted = "x = (\n    x\n    + a\n    # c\n    .d(e)\n    if d\n    else e\n)\n",
        },
        .{
            .source = "x = (x + a\n# c\n(d)(e) if d else e)\n",
            .wanted = "x = (\n    x\n    + a\n    # c\n    (d)(e)\n    if d\n    else e\n)\n",
        },
        .{
            .source = "x = (x + a\n# c\n.d.e if d else e)\n",
            .wanted = "x = (\n    x\n    + a\n    # c\n    .d.e\n    if d\n    else e\n)\n",
        },
        .{
            .source = "x = (x + a\n# c\n.d().e() if d else e)\n",
            .wanted = "x = (\n    x\n    + a\n    # c\n    .d().e()\n    if d\n    else e\n)\n",
        },
        .{
            .source = "x = (x + a\n# c\n[d] if d else e)\n",
            .wanted = "x = (\n    x\n    + a[\n        # c\n        d\n    ]\n    if d\n    else" ++
                " e\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an own-line comment before a trailer splits each enclosing operator" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (b if x + a\n# c\n(d) else e)\n",
            .wanted = "x = (\n    b\n    if x\n    + a\n    # c\n    (d)\n    else e\n)\n",
        },
        .{
            .source = "x = (b if d else x + a\n# c\n(d))\n",
            .wanted = "x = (\n    b\n    if d\n    else x\n    + a\n    # c\n    (d)\n)\n",
        },
        .{
            .source = "x = (x and a\n# c\n(d) if d else e)\n",
            .wanted = "x = (\n    x\n    and a\n    # c\n    (d)\n    if d\n    else e\n)\n",
        },
        .{
            .source = "x = (x + y + a\n# c\n(d) if d else e)\n",
            .wanted = "x = (\n    x\n    + y\n    + a\n    # c\n    (d)\n    if d\n    else e\n)\n",
        },
        .{
            .source = "def f():\n    return (x + a\n# c\n(d) if d else e)\n",
            .wanted = "def f():\n    return (\n        x\n        + a\n        # c\n" ++
                "        (d)\n        if d\n        else e\n    )\n",
        },
        .{
            .source = "foo(x + a\n# c\n(d) if d else e)\n",
            .wanted = "foo(\n    x\n    + a\n    # c\n    (d)\n    if d\n    else e\n)\n",
        },
        .{
            .source = "x = [x + a\n# c\n(d) if d else e]\n",
            .wanted = "x = [\n    x\n    + a\n    # c\n    (d)\n    if d\n    else e\n]\n",
        },
        .{
            .source = "x = (a\n# c\n(d) + x if d else e)\n",
            .wanted = "x = (\n    a\n    # c\n    (d)\n    + x\n    if d\n    else e\n)\n",
        },
        .{
            .source = "x = (x < a\n# c\n(d) if d else e)\n",
            .wanted = "x = (\n    x\n    < a\n    # c\n    (d)\n    if d\n    else e\n)\n",
        },
        .{
            .source = "x = [x + a\n# c\n(d) for d in e]\n",
            .wanted = "x = [\n    x\n    + a\n    # c\n    (d)\n    for d in e\n]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment beside a trailer keeps the operators it does not interrupt" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (not a\n# c\n(d) if d else e)\n",
            .wanted = "x = (\n    not a\n    # c\n    (d)\n    if d\n    else e\n)\n",
        },
        .{
            .source = "x = (x + a[  # c\n    d] if d else e)\n",
            .wanted = "x = (\n    x\n    + a[  # c\n        d\n    ]\n    if d\n    else e\n)\n",
        },
        .{
            .source = "x = (x + a[\n# c\nd] if d else e)\n",
            .wanted = "x = (\n    x\n    + a[\n        # c\n        d\n    ]\n    if d\n    else" ++
                " e\n)\n",
        },
        .{
            .source = "x = (x +\n# c\na if d else e)\n",
            .wanted = "x = (\n    x\n    +\n    # c\n    a\n    if d\n    else e\n)\n",
        },
        .{
            .source = "x = (x\n# c\n+ a if d else e)\n",
            .wanted = "x = (\n    x\n    # c\n    + a\n    if d\n    else e\n)\n",
        },
        .{
            .source = "x = (lambda: x + a\n# c\n(d))\n",
            .wanted = "x = lambda: (\n    x\n    + a\n    # c\n    (d)\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment riding a breaking trailer drops the parentheses of an assert message" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d66: [66]u8 = @splat('d');
    const d76: [76]u8 = @splat('d');
    const d80: [80]u8 = @splat('d');
    const d82: [82]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "assert d, (foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "assert d, foo(  # c\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n[" ++ d80 ++ "])\n",
            .wanted = "assert d, foo[  # c\n    " ++ d80 ++ "\n]\n",
        },
        .{
            .source = "assert d, (a.foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "assert d, a.foo(  # c\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "assert d, (foo(e)  # c\n(" ++ d80 ++ "))\n",
            .wanted = "assert d, foo(e)(  # c\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "assert d, (-foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "assert d, -foo(  # c\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "assert d, (not foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "assert d, not foo(  # c\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "assert d, ((foo  # c\n(" ++ d80 ++ ")))\n",
            .wanted = "assert d, foo(  # c\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(" ++ d76 ++ ", e))\n",
            .wanted = "assert d, foo(  # c\n    " ++ d76 ++ ", e\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(" ++ d82 ++ "))\n",
            .wanted = "assert d, foo(  # c\n    " ++ d82 ++ "\n)\n",
        },
        .{ .source = "assert d, (foo  # c\n(d))\n", .wanted = "assert d, (\n    foo(d)  # c\n)\n" },
        .{ .source = "assert d, (foo  # c\n[d])\n", .wanted = "assert d, (\n    foo[d]  # c\n)\n" },
        .{
            .source = "assert (foo  # c\n(" ++ d80 ++ ")), d\n",
            .wanted = "assert foo(  # c\n    " ++ d80 ++ "\n), d\n",
        },
        .{
            .source = "assert d, ('s' 't'  # c\n(" ++ d76 ++ "))\n",
            .wanted = "assert d, \"st\"(  # c\n    " ++ d76 ++ "\n)\n",
        },
        .{
            .source = "def f():\n    x = y = ('s' 't'  # c\n    (" ++ d66 ++ ", e))\n",
            .wanted = "def f():\n    x = y = \"st\"(\n        " ++ d66 ++ ", e\n    )  # c\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment riding a breaking trailer drops the parentheses of a bare return annotation" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d70: [70]u8 = @splat('d');
    const d76: [76]u8 = @splat('d');
    const d80: [80]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "def f() -> (foo  # c\n(" ++ d76 ++ ", e)): pass\n",
            .wanted = "def f() -> foo(  # c\n    " ++ d76 ++ ", e\n):\n    pass\n",
        },
        .{
            .source = "def f() -> (foo  # c\n[" ++ d80 ++ "]): pass\n",
            .wanted = "def f() -> foo[  # c\n    " ++ d80 ++ "\n]:\n    pass\n",
        },
        .{
            .source = "def f() -> (foo  # c\n(d)): pass\n",
            .wanted = "def f() -> (\n    foo(d)  # c\n):\n    pass\n",
        },
        .{
            .source = "def f() -> (foo  # c\n(" ++ d70 ++ ", e)): pass\n",
            .wanted = "def f() -> (\n    foo(" ++ d70 ++ ", e)  # c\n):\n    pass\n",
        },
        .{
            .source = "def f(a) -> (foo  # c\n(" ++ d80 ++ ")): pass\n",
            .wanted = "def f(a) -> foo(  # c\n    " ++ d80 ++ "\n):\n    pass\n",
        },
        .{
            .source = "def f(a) -> (foo  # c\n(d)): pass\n",
            .wanted = "def f(a) -> foo(d):  # c\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment riding the breaking trailer of the last operand drops the parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d80: [80]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "x = (d + foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "x = d + foo(  # c\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = (d and foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "x = d and foo(  # c\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = (d == foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "x = d == foo(  # c\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = (d ** foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "x = d ** foo(  # c\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = (d + a.foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "x = d + a.foo(  # c\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x += (d + foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "x += d + foo(  # c\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "def f():\n    return (d + foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "def f():\n    return d + foo(  # c\n        " ++ d80 ++ "\n    )\n",
        },
        .{
            .source = "if (d + foo  # c\n(" ++ d80 ++ ")):\n    pass\n",
            .wanted = "if d + foo(  # c\n    " ++ d80 ++ "\n):\n    pass\n",
        },
        .{
            .source = "assert d, (e + foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "assert d, e + foo(  # c\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "def f() -> (e + foo  # c\n(" ++ d80 ++ ")): pass\n",
            .wanted = "def f() -> e + foo(  # c\n    " ++ d80 ++ "\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment riding a trailer keeps the parentheses when the trailer does not end them" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d60: [60]u8 = @splat('d');
    const d80: [80]u8 = @splat('d');

    const cases = [_]Case{
        .{ .source = "x = (d + foo  # c\n(e))\n", .wanted = "x = (\n    d + foo(e)  # c\n)\n" },
        .{
            .source = "x = (d + foo  # c\n(" ++ d60 ++ "))\n",
            .wanted = "x = (\n    d + foo(" ++ d60 ++ ")  # c\n)\n",
        },
        .{
            .source = "x = (foo  # c\n(" ++ d80 ++ ") + d)\n",
            .wanted = "x = (\n    foo(  # c\n        " ++ d80 ++ "\n    )\n    + d\n)\n",
        },
        .{
            .source = "x = (d + foo  # c\n(" ++ d80 ++ ") + e)\n",
            .wanted = "x = (\n    d\n    + foo(  # c\n        " ++ d80 ++ "\n    )\n    + e\n)\n",
        },
        .{
            .source = "x = (a if b else foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "x = (\n    a\n    if b\n    else foo(  # c\n        " ++ d80 ++
                "\n    )\n)\n",
        },
        .{
            .source = "x = (d + foo  # c\n[" ++ d80 ++ "])\n",
            .wanted = "x = (\n    d\n    + foo[  # c\n        " ++ d80 ++ "\n    ]\n)\n",
        },
        .{
            .source = "f(d + foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "f(\n    d\n    + foo(  # c\n        " ++ d80 ++ "\n    )\n)\n",
        },
        .{
            .source = "x = (not foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "x = not foo(  # c\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = (d  # a\n+ foo  # c\n(" ++ d80 ++ "))\n",
            .wanted = "x = (\n    d  # a\n    + foo(  # c\n        " ++ d80 ++ "\n    )\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment riding a breaking trailer adds the trailing comma of ruff's first pass" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d74: [74]u8 = @splat('d');
    const d76: [76]u8 = @splat('d');
    const d78: [78]u8 = @splat('d');
    const d80: [80]u8 = @splat('d');
    const d84: [84]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "assert d, (foo  # c\n(" ++ d78 ++ ", e))\n",
            .wanted = "assert d, foo(  # c\n    " ++ d78 ++ ",\n    e,\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(" ++ d84 ++ ", e))\n",
            .wanted = "assert d, foo(  # c\n    " ++ d84 ++ ",\n    e,\n)\n",
        },
        .{
            .source = "x = (d + foo  # c\n(" ++ d78 ++ ", e))\n",
            .wanted = "x = d + foo(  # c\n    " ++ d78 ++ ",\n    e,\n)\n",
        },
        .{
            .source = "def f() -> (foo  # c\n(" ++ d80 ++ ", e)): pass\n",
            .wanted = "def f() -> foo(  # c\n    " ++ d80 ++ ",\n    e,\n):\n    pass\n",
        },
        .{
            .source = "assert d, (foo  # c\n[" ++ d78 ++ ", e])\n",
            .wanted = "assert d, foo[  # c\n    " ++ d78 ++ ",\n    e,\n]\n",
        },
        .{
            .source = "assert d, (foo  # c\n(" ++ d76 ++ ", e=1))\n",
            .wanted = "assert d, foo(  # c\n    " ++ d76 ++ ",\n    e=1,\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(bar(" ++ d78 ++ "), e))\n",
            .wanted = "assert d, foo(  # c\n    bar(" ++ d78 ++ "),\n    e,\n)\n",
        },
        .{
            .source = "x = (d and foo  # c\n(" ++ d78 ++ ", e))\n",
            .wanted = "x = d and foo(  # c\n    " ++ d78 ++ ",\n    e,\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(" ++ d74 ++ ", e, gg))\n",
            .wanted = "assert d, foo(  # c\n    " ++ d74 ++ ",\n    e,\n    gg,\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(bar(" ++ d76 ++ ", e)))\n",
            .wanted = "assert d, foo(  # c\n    bar(\n        " ++ d76 ++
                ",\n        e,\n    )\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n([a, " ++ d76 ++ "], e))\n",
            .wanted = "assert d, foo(  # c\n    [\n        a,\n        " ++ d76 ++
                ",\n    ],\n    e,\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment riding a trailer settles in one pass whatever the trailer holds" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a30: [30]u8 = @splat('a');
    const b30: [30]u8 = @splat('b');
    const d76: [76]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "assert d, (foo  # c\n(  # e\n" ++ d76 ++ "))\n",
            .wanted = "assert d, foo(  # c  # e\n    " ++ d76 ++ "\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(" ++ d76 ++ "  # e\n))\n",
            .wanted = "assert d, foo(  # c\n    " ++ d76 ++ "  # e\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(" ++ d76 ++ ",\n# e\nb))\n",
            .wanted = "assert d, foo(  # c\n    " ++ d76 ++ ",\n    # e\n    b,\n)\n",
        },
        .{
            .source = "x = (d + foo  # c\n(  # e\n" ++ d76 ++ "))\n",
            .wanted = "x = d + foo(  # c  # e\n    " ++ d76 ++ "\n)\n",
        },
        .{
            .source = "def f() -> (foo  # c\n(  # e\n" ++ d76 ++ ")): pass\n",
            .wanted = "def f() -> foo(  # c  # e\n    " ++ d76 ++ "\n):\n    pass\n",
        },
        .{
            .source = "assert d, ('s' 't'  # c\n(  # e\n" ++ d76 ++ "))\n",
            .wanted = "assert d, \"st\"(  # c  # e\n    " ++ d76 ++ "\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n[  # e\n" ++ d76 ++ "])\n",
            .wanted = "assert d, foo[  # c  # e\n    " ++ d76 ++ "\n]\n",
        },
        .{
            .source = "assert d, (foo  # c\n([a, b,], c))\n",
            .wanted = "assert d, foo(  # c\n    [\n        a,\n        b,\n    ],\n    c,\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n([" ++ a30 ++ " for " ++ b30 ++
                ", c in cccccccccc]))\n",
            .wanted = "assert d, foo(  # c\n    [" ++ a30 ++ " for " ++ b30 ++
                ", c in cccccccccc]\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(bar(" ++ a30 ++ " for " ++ b30 ++
                ", c in cccccccccc)))\n",
            .wanted = "assert d, foo(  # c\n    bar(\n        " ++ a30 ++ "\n        for " ++ b30 ++
                ", c in cccccccccc\n    )\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(lambda " ++ a30 ++ ", " ++ b30 ++
                ": cccccccccccccccccc))\n",
            .wanted = "assert d, foo(  # c\n    lambda " ++ a30 ++ ", " ++ b30 ++
                ": (\n        cccccccccccccccccc\n    )\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n({\"k\": bar(" ++ a30 ++ ", " ++ b30 ++
                ", ccccc), \"l\": 1}))\n",
            .wanted = "assert d, foo(  # c\n    {\n        \"k\": bar(" ++ a30 ++ ", " ++ b30 ++
                ", ccccc),\n        \"l\": 1,\n    }\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(" ++ a30 ++ " + bar(" ++ b30 ++
                ", cccccccccccccccccc), 1))\n",
            .wanted = "assert d, foo(  # c\n    " ++ a30 ++ "\n    + bar(" ++ b30 ++
                ", cccccccccccccccccc),\n    1,\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(" ++ a30 ++ ".bar(" ++ b30 ++
                ").baz(ccccccc, dddddddd), 1))\n",
            .wanted = "assert d, foo(  # c\n    " ++ a30 ++ ".bar(" ++ b30 ++
                ").baz(\n        ccccccc, dddddddd\n    ),\n    1,\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(bar(  # e\n    " ++ d76 ++ "), [a, b,]))\n",
            .wanted = "assert d, foo(  # c\n    bar(  # e\n        " ++ d76 ++
                "\n    ),\n    [\n        a,\n        b,\n    ],\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(bar  # e\n(" ++ d76 ++ "), e))\n",
            .wanted = "assert d, foo(  # c\n    bar(  # e\n        " ++ d76 ++
                "\n    ),\n    e,\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment riding a trailer that fits its first pass line adds no comma" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d72: [72]u8 = @splat('d');
    const d76: [76]u8 = @splat('d');
    const d78: [78]u8 = @splat('d');
    const d82: [82]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "assert d, (foo  # c\n(" ++ d76 ++ ", e))\n",
            .wanted = "assert d, foo(  # c\n    " ++ d76 ++ ", e\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(*" ++ d76 ++ ", e))\n",
            .wanted = "assert d, foo(  # c\n    *" ++ d76 ++ ", e\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(bar(x), " ++ d72 ++ "))\n",
            .wanted = "assert d, foo(  # c\n    bar(x), " ++ d72 ++ "\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(x for x in " ++ d72 ++ "))\n",
            .wanted = "assert d, foo(  # c\n    x for x in " ++ d72 ++ "\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(bar(), " ++ d72 ++ "))\n",
            .wanted = "assert d, foo(  # c\n    bar(), " ++ d72 ++ "\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n({a: b}, " ++ d72 ++ "))\n",
            .wanted = "assert d, foo(  # c\n    {a: b}, " ++ d72 ++ "\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(" ++ d78 ++ ",))\n",
            .wanted = "assert d, foo(  # c\n    " ++ d78 ++ ",\n)\n",
        },
        .{
            .source = "assert d, (foo  # c\n(" ++ d82 ++ "))\n",
            .wanted = "assert d, foo(  # c\n    " ++ d82 ++ "\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a concatenated callee in a chained or subscripted assignment lands its comment as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d60: [60]u8 = @splat('d');
    const d62: [62]u8 = @splat('d');
    const d66: [66]u8 = @splat('d');
    const d67: [67]u8 = @splat('d');

    const cases = [_]Case{
        .{
            .source = "def f():\n    x = y = ('s' 't'  # c\n    (" ++ d66 ++ ", e))\n",
            .wanted = "def f():\n    x = y = \"st\"(\n        " ++ d66 ++ ", e\n    )  # c\n",
        },
        .{
            .source = "def f():\n    x = y = ('s' 't'  # c\n    (" ++ d67 ++ ", e))\n",
            .wanted = "def f():\n    x = y = \"st\"(  # c\n        " ++ d67 ++ ", e\n    )\n",
        },
        .{
            .source = "def f():\n    x = y = ('s' 't'  # c\n    [" ++ d66 ++ ", e])\n",
            .wanted = "def f():\n    x = y = \"st\"[\n        " ++ d66 ++ ", e\n    ]  # c\n",
        },
        .{
            .source = "def f():\n    x[0] += ('s' 't'  # c\n    (" ++ d66 ++ ", e))\n",
            .wanted = "def f():\n    x[0] += \"st\"(\n        " ++ d66 ++ ", e\n    )  # c\n",
        },
        .{
            .source = "def f():\n    x: list[int] = ('s' 't'  # c\n    (" ++ d62 ++ ", e))\n",
            .wanted = "def f():\n    x: list[int] = \"st\"(\n        " ++ d62 ++
                ", e\n    )  # c\n",
        },
        .{
            .source = "def f():\n    x = y = ('s' 't'  # c\n    (" ++ d60 ++ ").foo(e))\n",
            .wanted = "def f():\n    x = y = \"st\"(" ++ d60 ++ ").foo(\n        e\n    )  # c\n",
        },
        .{
            .source = "def f():\n    x = y = ('s' 't'  # c\n    (d,))\n",
            .wanted = "def f():\n    x = y = \"st\"(  # c\n        d,\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented trailer loses its parentheses where ruff splits the target last" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "y = z = (a.b  # c\n)\n", .wanted = "y = z = a.b  # c\n" },
        .{ .source = "z[a] = ((a.b)  # c\n)\n", .wanted = "z[a] = a.b  # c\n" },
        .{ .source = "y, z = (a(b)  # c\n)\n", .wanted = "y, z = a(b)  # c\n" },
        .{ .source = "z[a] += (a[b]  # c\n)\n", .wanted = "z[a] += a[b]  # c\n" },
        .{ .source = "y: z[a] = (a.b  # c\n)\n", .wanted = "y: z[a] = a.b  # c\n" },
        .{ .source = "type y[T] = (a.b  # c\n)\n", .wanted = "type y[T] = a.b  # c\n" },
        .{ .source = "z = (a.b  # c\n)\n", .wanted = "z = (\n    a.b  # c\n)\n" },
        .{ .source = "y: z = (a.b  # c\n)\n", .wanted = "y: z = (\n    a.b  # c\n)\n" },
        .{ .source = "y = z = (-a  # c\n)\n", .wanted = "y = z = (\n    -a  # c\n)\n" },
        .{
            .source = "y = z = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbb)  # c\n" ++
                ")\n",
            .wanted = "y = z = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                ")  # c\n",
        },
        .{
            .source = "y = z = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbb  # cccc\n" ++
                ")\n",
            .wanted = "y = z = (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb" ++
                "b  # cccc\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment inside a slice holds its part and colon as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = a[b  # c\n    :c + d]\n",
            .wanted = "x = a[\n    b  # c\n     : c + d\n]\n",
        },
        .{
            .source = "x = a[b(1)  # c\n    :d]\n",
            .wanted = "x = a[\n    b(\n        1\n    )  # c\n     : d\n]\n",
        },
        .{
            .source = "x = a[b + c\n# c\n:d]\n",
            .wanted = "x = a[\n    b\n    + c\n    # c\n     : d\n]\n",
        },
        .{ .source = "x = a[b:  # c\nc + d]\n", .wanted = "x = a[\n    b :   # c\n    c + d\n]\n" },
        .{
            .source = "x = a[b:\n# c\nc + d]\n",
            .wanted = "x = a[\n    b : \n    # c\n    c + d\n]\n",
        },
        .{
            .source = "x = a[b:c:  # c\ne(1)]\n",
            .wanted = "x = a[\n    b : c :   # c\n    e(1)\n]\n",
        },
        .{ .source = "x = a[b:c + d  # c\n]\n", .wanted = "x = a[\n    b : c\n    + d  # c\n]\n" },
        .{
            .source = "x = a[b:(  # c\nc)]\n",
            .wanted = "x = a[\n    b:  (  # c\n        c\n    )\n]\n",
        },
        .{
            .source = "x = a[b:(\n# c\nc)]\n",
            .wanted = "x = a[\n    b:\n    (\n        # c\n        c\n    )\n]\n",
        },
        .{
            .source = "x = a[b:\"c\" \"d\"  # c\n]\n",
            .wanted = "x = a[\n    b:\"c\"\n    \"d\"  # c\n]\n",
        },
        .{
            .source = "x = a[b:c().d().e  # c\n]\n",
            .wanted = "x = a[\n    b : c()\n    .d()\n    .e  # c\n]\n",
        },
        .{
            .source = "x = a[b(1):c()  # c\n]\n",
            .wanted = "x = a[\n    b(\n        1\n    ) : c()  # c\n]\n",
        },
        .{ .source = "x = a[b:  # c\n]\n", .wanted = "x = a[\n    b:  # c\n]\n" },
        .{
            .source = "def f():\n    x = a[b(1)  # c\n    :c + d]\n",
            .wanted = "def f():\n    x = a[\n        b(\n            1\n        )  # c\n" ++
                "         : c + d\n    ]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment inside a sliced tuple subscript holds as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = a[z, :c + d  # c\n:]\n",
            .wanted = "x = a[\n    z,\n    : c\n    + d  # c\n     :,\n]\n",
        },
        .{
            .source = "x = a[z, b + c  # c\n:d]\n",
            .wanted = "x = a[\n    z,\n    b\n    + c  # c\n     : d,\n]\n",
        },
        .{ .source = "x = a[z, b:c  # c\n]\n", .wanted = "x = a[\n    z, b:c  # c\n]\n" },
        .{ .source = "x = a[b:c  # c\n, z]\n", .wanted = "x = a[\n    b:c,  # c\n    z,\n]\n" },
        .{ .source = "x = a[z,\n# c\n:c]\n", .wanted = "x = a[\n    z,\n    # c\n    :c,\n]\n" },
        .{
            .source = "x = a[z, b:  # c\nc + d]\n",
            .wanted = "x = a[\n    z,\n    b :   # c\n    c + d,\n]\n",
        },
        .{
            .source = "x = a[z, b(1):\"c\" \"d\"  # c\n]\n",
            .wanted = "x = a[\n    z, b(1) : \"cd\"  # c\n]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda slice part before a slice comment takes the parentheses ruff gives it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = a[lambda: x  # c\n:d]\n",
            .wanted = "x = a[\n    lambda: (\n        x\n    )  # c\n     : d\n]\n",
        },
        .{
            .source = "x = a[lambda: x\n# c\n:d]\n",
            .wanted = "x = a[\n    lambda: (\n        x\n    )\n    # c\n     : d\n]\n",
        },
        .{
            .source = "x = a[b:lambda: x + y  # c\n]\n",
            .wanted = "x = a[\n    b : lambda: (\n        x + y\n    )  # c\n]\n",
        },
        .{
            .source = "x = a[lambda: x(1)  # c\n:d]\n",
            .wanted = "x = a[\n    lambda: x(\n        1\n    )  # c\n     : d\n]\n",
        },
        .{
            .source = "x = a[lambda: x()  # c\n:d]\n",
            .wanted = "x = a[\n    lambda: (\n        x()\n    )  # c\n     : d\n]\n",
        },
        .{
            .source = "x = a[lambda: [1]  # c\n:d]\n",
            .wanted = "x = a[\n    lambda: [\n        1\n    ]  # c\n     : d\n]\n",
        },
        .{
            .source = "x = a[lambda: a + b(1):d  # c\n]\n",
            .wanted = "x = a[\n    lambda: (\n        a + b(1)\n    ) : d  # c\n]\n",
        },
        .{
            .source = "x = a[b + c:lambda: []  # c\n]\n",
            .wanted = "x = a[\n    b\n    + c : lambda: []  # c\n]\n",
        },
        .{
            .source = "x = a[lambda: (x)  # c\n:d]\n",
            .wanted = "x = a[\n    lambda: (\n        x\n    )  # c\n     : d\n]\n",
        },
        .{
            .source = "x = a[z, lambda x, y: x  # c\n:d]\n",
            .wanted = "x = a[\n    z,\n    lambda x, y: (\n        x\n    )  # c\n" ++
                "     : d,\n]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment between a callee and its arguments stays with the call as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const wide = "dddddddddddddddddddddddddddddddddddddddd";
    const callee_long_argumentument = wide ++ wide;

    const cases = [_]Case{
        .{
            .source = "foo(a  # c\n(" ++ callee_long_argumentument ++ "))\n",
            .wanted = "foo(\n    a(  # c\n        " ++ callee_long_argumentument ++ "\n    )\n)\n",
        },
        .{ .source = "foo(a  # c\n(e))\n", .wanted = "foo(\n    a(e)  # c\n)\n" },
        .{ .source = "x = (a  # c\n(e))\n", .wanted = "x = a(e)  # c\n" },
        .{ .source = "x = [a  # c\n(e), b]\n", .wanted = "x = [\n    a(e),  # c\n    b,\n]\n" },
        .{ .source = "x = (a  # c\n(b)(c)[d:e])\n", .wanted = "x = a(  # c\n    b\n)(c)[d:e]\n" },
        .{
            .source = "foo(a  # c\n().d().e)\n",
            .wanted = "foo(\n    a()  # c\n    .d()\n    .e\n)\n",
        },
        .{ .source = "x = ((a)  # c\n.d)\n", .wanted = "x = (\n    (a)  # c\n    .d\n)\n" },
        .{ .source = "x = ((a)  # c\n())\n", .wanted = "x = (a)()  # c\n" },
        .{ .source = "del (a  # c\n[e])\n", .wanted = "del a[e]  # c\n" },
        .{ .source = "x = (x + a  # c\n(e))\n", .wanted = "x = (\n    x + a(e)  # c\n)\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment between a sliced callee and its arguments rides the bracket as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = a[b  # c\n(d):e]\n",
            .wanted = "x = a[\n    b(  # c\n        d\n    ) : e\n]\n",
        },
        .{
            .source = "x = a[b:c  # c\n(1):e]\n",
            .wanted = "x = a[\n    b : c(  # c\n        1\n    ) : e\n]\n",
        },
        .{
            .source = "x = a[b  # c\n[c]:]\n",
            .wanted = "x = a[\n    b[  # c\n        c\n    ] :\n]\n",
        },
        .{
            .source = "x = a[(b):c  # c\n.d]\n",
            .wanted = "x = a[\n    (\n        b\n    ) : c.d  # c\n]\n",
        },
        .{
            .source = "x = a[a  # c\n(d)(e):d]\n",
            .wanted = "x = a[\n    a(d)(  # c\n        e\n    ) : d\n]\n",
        },
        .{
            .source = "x = a[lambda: x  # c\n.y(1):d]\n",
            .wanted = "x = a[\n    lambda: x.y(  # c\n        1\n    ) : d\n]\n",
        },
        .{
            .source = "x = a[lambda: x  # c\n(1):d]\n",
            .wanted = "x = a[\n    lambda: x(  # c\n        1\n    ) : d\n]\n",
        },
        .{
            .source = "x = a[lambda: x  # c\n():d]\n",
            .wanted = "x = a[\n    lambda: (\n        x()  # c\n    ) : d\n]\n",
        },
        .{
            .source = "x = a[b:lambda: x  # c\n()]\n",
            .wanted = "x = a[\n    b : lambda: (\n        x()  # c\n    )\n]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment between a callee and its arguments keeps the parentheses ruff keeps" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f() -> (b  # c\n.d): pass\n",
            .wanted = "def f() -> (\n    b.d  # c\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (b  # c\n.d): pass\n",
            .wanted = "def f(x) -> b.d:  # c\n    pass\n",
        },
        .{
            .source = "def f(x) -> (b  # c\n[d]): pass\n",
            .wanted = "def f(\n    x,\n) -> b[d]:  # c\n    pass\n",
        },
        .{ .source = "assert d, (a  # c\n(d))\n", .wanted = "assert d, (\n    a(d)  # c\n)\n" },
        .{ .source = "assert d, ((a)  # c\n(d))\n", .wanted = "assert d, (a)(d)  # c\n" },
        .{ .source = "x = lambda: (a  # c\n.d)\n", .wanted = "x = lambda: (\n    a.d  # c\n)\n" },
        .{ .source = "x = lambda: (a  # c\n(d))\n", .wanted = "x = lambda: a(d)  # c\n" },
        .{
            .source = "with (x + a  # c\n.d):\n    pass\n",
            .wanted = "with (\n    x + a.d  # c\n):\n    pass\n",
        },
        .{
            .source = "match x:\n    case y if ((a)  # c\n    (d)):\n        pass\n",
            .wanted = "match x:\n    case y if (a)(d):  # c\n        pass\n",
        },
        .{
            .source = "def f():\n    z = (-a  # c\n    ())\n",
            .wanted = "def f():\n    z = -a()  # c\n",
        },
        .{
            .source = "def f():\n    x = (yield a  # c\n    .b)\n",
            .wanted = "def f():\n    x = yield a.b  # c\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a slice bound breaks before its dots only for its own calls" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = t[alphabetic_orders.f(beginning_columns).character_lengths : dimen" ++
                "sion_offsets.f(electrical_fields).foundation_widths]\n",
            .wanted = "x = t[\n" ++
                "    alphabetic_orders.f(beginning_columns).character_lengths : dimensi" ++
                "on_offsets.f(\n" ++
                "        electrical_fields\n" ++
                "    ).foundation_widths\n" ++
                "]\n",
        },
        .{
            .source = "x = t[alphabetic_orders.f(beginning_columns).character_lengths : dimen" ++
                "sion_offsets[electrical_fields].foundation_widths]\n",
            .wanted = "x = t[\n" ++
                "    alphabetic_orders.f(beginning_columns).character_lengths : dimensi" ++
                "on_offsets[\n" ++
                "        electrical_fields\n" ++
                "    ].foundation_widths\n" ++
                "]\n",
        },
        .{
            .source = "x = t[alphabetic_orders.f(beginning_columns).g(character_lengths) : di" ++
                "mension_offsets.f(electrical_fields).g(foundation_widths)]\n",
            .wanted = "x = t[\n" ++
                "    alphabetic_orders.f(beginning_columns).g(character_lengths) : dime" ++
                "nsion_offsets.f(\n" ++
                "        electrical_fields\n" ++
                "    ).g(foundation_widths)\n" ++
                "]\n",
        },
        .{
            .source = "x = t[alphabetic_orders.f(beginning_columns).g(character_lengths) : f(" ++
                "dimension_offsets).g(electrical_fields)]\n",
            .wanted = "x = t[\n" ++
                "    alphabetic_orders.f(beginning_columns).g(character_lengths) : f(\n" ++
                "        dimension_offsets\n" ++
                "    ).g(electrical_fields)\n" ++
                "]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

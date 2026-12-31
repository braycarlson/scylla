const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a comment behind a parenthesis in a ternary leads its branch" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = [a if b else (  # n\nc)]\n",
            .wanted = "x = [\n    a\n    if b\n    # n\n    else (c)\n]\n",
        },
        .{
            .source = "x = [a if (\n# n\nb) else c]\n",
            .wanted = "x = [\n    a\n    # n\n    if (b)\n    else c\n]\n",
        },
        .{
            .source = "x = a if (  # n\nb) else c\n",
            .wanted = "x = (\n    a\n    # n\n    if (b)\n    else c\n)\n",
        },
        .{
            .source = "x = a if (  # n\nb and c) else d\n",
            .wanted = "x = (\n    a\n    # n\n    if (b and c)\n    else d\n)\n",
        },
        .{
            .source = "x = a if (  # n\nb) else (  # m\nd)\n",
            .wanted = "x = (\n    a\n    # n\n    if (b)\n    # m\n    else (d)\n)\n",
        },
        .{
            .source = "x = a if (  # n\nb) else c if (  # m\nd) else e\n",
            .wanted = "x = (\n    a\n    # n\n    if (b)\n    else c\n    # m\n    if (d)\n    e" ++
                "lse e\n)\n",
        },
        .{
            .source = "if a if (  # n\nb) else c:\n    pass\n",
            .wanted = "if (\n    a\n    # n\n    if (b)\n    else c\n):\n    pass\n",
        },
        .{
            .source = "x = a[b if (  # n\nc) else d]\n",
            .wanted = "x = a[\n    b\n    # n\n    if (c)\n    else d\n]\n",
        },
        .{
            .source = "x = a if (  # n\nb(  # m\nc)) else d\n",
            .wanted = "x = (\n    a\n    # n\n    if (\n        b(  # m\n            c\n        " ++
                ")\n    )\n    else d\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment in an empty bracket of an operand breaks the operands apart" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = a(  # n\n) | b\n", .wanted = "x = (\n    a(  # n\n    )\n    | b\n)\n" },
        .{
            .source = "if a(\n# n\n) or b:\n    pass\n",
            .wanted = "if (\n    a(\n        # n\n    )\n    or b\n):\n    pass\n",
        },
        .{
            .source = "x = a and b[  # n\n1]\n",
            .wanted = "x = (\n    a\n    and b[  # n\n        1\n    ]\n)\n",
        },
        .{
            .source = "return_(a(  # n\n) + b)\n",
            .wanted = "return_(\n    a(  # n\n    )\n    + b\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented bracket in a one line body opens at the depth of the body" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "if a: b(\n# n\nc)\n",
            .wanted = "if a:\n    b(\n        # n\n        c\n    )\n",
        },
        .{ .source = "if a: b(  # n\nc)\n", .wanted = "if a:\n    b(  # n\n        c\n    )\n" },
        .{
            .source = "if a: b = [c,\n# n\nd]\n",
            .wanted = "if a:\n    b = [\n        c,\n        # n\n        d,\n    ]\n",
        },
        .{
            .source = "if a: b = [\n            # n\n    d]\n",
            .wanted = "if a:\n    b = [\n        # n\n        d\n    ]\n",
        },
        .{
            .source = "if a: b(c,\n# n\nd); e()\n",
            .wanted = "if a:\n    b(\n        c,\n        # n\n        d,\n    )\n    e()\n",
        },
        .{
            .source = "class A: b = [\n# n\nd]\n",
            .wanted = "class A:\n    b = [\n        # n\n        d\n    ]\n",
        },
        .{
            .source = "def f(): return [\n# n\nd]\n",
            .wanted = "def f():\n    return [\n        # n\n        d\n    ]\n",
        },
        .{
            .source = "for a in b: c(\n# n\nd)\n",
            .wanted = "for a in b:\n    c(\n        # n\n        d\n    )\n",
        },
        .{
            .source = "while a: b(\n# n\nc)\n",
            .wanted = "while a:\n    b(\n        # n\n        c\n    )\n",
        },
        .{
            .source = "with a: b(\n# n\nc)\n",
            .wanted = "with a:\n    b(\n        # n\n        c\n    )\n",
        },
        .{
            .source = "try: b(\n# n\nc)\nexcept E: d(\n# m\ne)\nfinally: g(\n# o\nh)\n",
            .wanted = "try:\n    b(\n        # n\n        c\n    )\nexcept E:\n    d(\n        #" ++
                " m\n        e\n    )\nfinally:\n    g(\n        # o\n        h\n    )\n",
        },
        .{
            .source = "if a:\n    if b: c(\n  # n\nd)\n    else: e(\n# m\nf)\n",
            .wanted = "if a:\n    if b:\n        c(\n            # n\n            d\n        )\n" ++
                "    else:\n        e(\n            # m\n            f\n        )\n",
        },
        .{
            .source = "match a:\n    case b: c(\n# n\nd)\n",
            .wanted = "match a:\n    case b:\n        c(\n            # n\n            d\n      " ++
                "  )\n",
        },
        .{ .source = "if a: b(\n# n\n)\n", .wanted = "if a:\n    b(\n        # n\n    )\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a subscript of one tuple keeps a single pair around it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x[(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccc" ++
                "cccccccccccccccccccccccc)]\n",
            .wanted = "x[\n    (\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n        bbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb,\n        cccccccccccccccccccccccccccccc,\n    )\n]\n",
        },
        .{
            .source = "x[((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccc" ++
                "ccccccccccccccccccccccccc))]\n",
            .wanted = "x[\n    (\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n        bbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb,\n        cccccccccccccccccccccccccccccc,\n    )\n]\n",
        },
        .{ .source = "x[((a, b))]\n", .wanted = "x[(a, b)]\n" },
        .{ .source = "x[(a, b), c]\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a call that holds only a comment takes a pair in a message, a guard, or an annotation" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "assert f, ddd(\n# n\n)\n",
            .wanted = "assert f, (\n    ddd(\n        # n\n    )\n)\n",
        },
        .{
            .source = "assert f, ddd.eee(\n# n\n).fff\n",
            .wanted = "assert f, (\n    ddd.eee(\n        # n\n    ).fff\n)\n",
        },
        .{
            .source = "assert f, not ddd(\n# n\n)\n",
            .wanted = "assert f, (\n    not ddd(\n        # n\n    )\n)\n",
        },
        .{
            .source = "assert f, ddd(  # n\n)\n",
            .wanted = "assert f, (\n    ddd(  # n\n    )\n)\n",
        },
        .{
            .source = "assert f, (ddd(\n# n\n), b)\n",
            .wanted = "assert f, (\n    ddd(\n        # n\n    ),\n    b,\n)\n",
        },
        .{ .source = "assert f, [\n# n\n]\n", .wanted = "assert f, [\n    # n\n]\n" },
        .{ .source = "assert ddd(\n# n\n)\n", .wanted = "assert ddd(\n    # n\n)\n" },
        .{
            .source = "match a:\n    case b if ddd(\n    # n\n    ):\n        pass\n",
            .wanted = "match a:\n    case b if (\n        ddd(\n            # n\n        )\n    " ++
                "):\n        pass\n",
        },
        .{
            .source = "match a:\n    case b if [\n    # n\n    ]:\n        pass\n",
            .wanted = "match a:\n    case b if [\n        # n\n    ]:\n        pass\n",
        },
        .{
            .source = "def f() -> ddd(\n# n\n):\n    pass\n",
            .wanted = "def f() -> (\n    ddd(\n        # n\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(a) -> ddd(\n# n\n):\n    pass\n",
            .wanted = "def f(a) -> ddd(\n    # n\n):\n    pass\n",
        },
        .{
            .source = "def f(a) -> a | ddd(\n# n\n):\n    pass\n",
            .wanted = "def f(\n    a,\n) -> (\n    a\n    | ddd(\n        # n\n    )\n):\n    pa" ++
                "ss\n",
        },
        .{
            .source = "def f(a) -> a | ddd(\n# n\nb):\n    pass\n",
            .wanted = "def f(a) -> a | ddd(\n    # n\n    b\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment line behind a lambda keeps the pair around it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "a = (lambda: b\n# n\n)\n", .wanted = "a = (\n    lambda: b\n    # n\n)\n" },
        .{
            .source = "a[b] = (lambda: b if c else d\n# n\n)\n",
            .wanted = "a[b] = (\n    lambda: b if c else d\n    # n\n)\n",
        },
        .{
            .source = "a[b] += (lambda: b  # m\n# n\n)\n",
            .wanted = "a[b] += (\n    lambda: b  # m\n    # n\n)\n",
        },
        .{
            .source = "a: int = (lambda: b\n# n\n)\n",
            .wanted = "a: int = (\n    lambda: b\n    # n\n)\n",
        },
        .{
            .source = "a = b = ((lambda: c)\n# n\n)\n",
            .wanted = "a = b = (\n    lambda: c\n    # n\n)\n",
        },
        .{ .source = "a[b] = (lambda: b  # n\n)\n", .wanted = "a[b] = (\n    lambda: b  # n\n)\n" },
        .{
            .source = "type A = (lambda: b\n# n\n)\n",
            .wanted = "type A = (\n    lambda: b\n    # n\n)\n",
        },
        .{
            .source = "def f():\n    return (lambda: b\n    # n\n    )\n",
            .wanted = "def f():\n    return (\n        lambda: b\n        # n\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment behind a chained target keeps the pair around it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = ([a, b]  # n\n) = y\n", .wanted = "x = (\n    [a, b]  # n\n) = y\n" },
        .{
            .source = "x = ([a, b]\n    # n\n) = y\n",
            .wanted = "x = (\n    [a, b]\n    # n\n) = y\n",
        },
        .{ .source = "x = ((a, b)  # n\n) = y\n", .wanted = "x = (\n    (a, b)  # n\n) = y\n" },
        .{ .source = "x = (a  # n\n) = y\n", .wanted = "x = (\n    a  # n\n) = y\n" },
        .{ .source = "x = (a.b  # n\n) = y\n", .wanted = "x = (\n    a.b  # n\n) = y\n" },
        .{ .source = "x = (a[b]  # n\n) = y\n", .wanted = "x = (\n    a[b]  # n\n) = y\n" },
        .{ .source = "x = (f(a).b  # n\n) = y\n", .wanted = "x = (\n    f(a).b  # n\n) = y\n" },
        .{ .source = "x = ([]  # n\n) = y\n", .wanted = "x = (\n    []  # n\n) = y\n" },
        .{ .source = "x = (*a, b  # n\n) = y\n", .wanted = "x = (\n    *a,\n    b,  # n\n) = y\n" },
        .{ .source = "x = (  # n\n    [a, b]\n) = y\n" },
        .{ .source = "x = (\n    # n\n    [a, b]\n) = y\n" },
        .{
            .source = "x = ([a, b]  # n\n    # m\n) = y\n",
            .wanted = "x = (\n    [a, b]  # n\n    # m\n) = y\n",
        },
        .{ .source = "x = (([a, b]  # n\n)) = y\n", .wanted = "x = (\n    [a, b]  # n\n) = y\n" },
        .{
            .source = "x = ([a, b]  # n\n) = z = y\n",
            .wanted = "x = (\n    [a, b]  # n\n) = z = y\n",
        },
        .{ .source = "([a]  # n\n) = x = y\n", .wanted = "(\n    [a]  # n\n) = x = y\n" },
        .{
            .source = "([a]  # n\n) = ([b]  # m\n) = y\n",
            .wanted = "(\n    [a]  # n\n) = (\n    [b]  # m\n) = y\n",
        },
        .{
            .source = "x = ([a]  # n\n) = ([b]  # m\n) = (y  # o\n)\n",
            .wanted = "x = (\n    [a]  # n\n) = (\n    [b]  # m\n) = y  # o\n",
        },
        .{
            .source = "x = ([a, b]  # n\n) = z = ccccccccccccccccccccccccccccccccccccccccccc + d" ++
                "dddddddddddddddddddddddddddddddddddddd\n",
            .wanted = "x = (\n    [a, b]  # n\n) = z = (\n    cccccccccccccccccccccccccccccccccc" ++
                "ccccccccc\n    + ddddddddddddddddddddddddddddddddddddddd\n)\n",
        },
        .{
            .source = "x = ([a, b]  # n\n) = c(ccccccccccccccccccccccccccccccccccccccccccc, dddd" ++
                "ddddddddddddddddddddddddddddddddddd)\n",
            .wanted = "x = (\n    [a, b]  # n\n) = c(\n    ccccccccccccccccccccccccccccccccccccc" ++
                "cccccc, ddddddddddddddddddddddddddddddddddddddd\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment behind an annotation keeps the pair when a value follows" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x: (b  # n\n) = c\n", .wanted = "x: (\n    b  # n\n) = c\n" },
        .{ .source = "x: (b  # n\n)\n", .wanted = "x: b  # n\n" },
        .{ .source = "x: (b.c  # n\n) = c\n", .wanted = "x: (\n    b.c  # n\n) = c\n" },
        .{ .source = "x: (b[c]  # n\n) = c\n", .wanted = "x: (\n    b[c]  # n\n) = c\n" },
        .{ .source = "x: (b[c]  # n\n)\n", .wanted = "x: (\n    b[c]  # n\n)\n" },
        .{ .source = "x: ([b]  # n\n) = c\n", .wanted = "x: (\n    [b]  # n\n) = c\n" },
        .{ .source = "x: (b | c  # n\n) = c\n", .wanted = "x: (\n    b | c  # n\n) = c\n" },
        .{ .source = "x: (\"b\"  # n\n) = c\n", .wanted = "x: (\n    \"b\"  # n\n) = c\n" },
        .{ .source = "x: (None  # n\n) = c\n", .wanted = "x: (\n    None  # n\n) = c\n" },
        .{ .source = "x: (b  # n\n) = (c  # m\n)\n", .wanted = "x: (\n    b  # n\n) = c  # m\n" },
        .{ .source = "x: (b  # n\n) = c  # m\n", .wanted = "x: (\n    b  # n\n) = c  # m\n" },
        .{ .source = "x: (b\n    # n\n) = c\n", .wanted = "x: (\n    b\n    # n\n) = c\n" },
        .{ .source = "x.y: (b  # n\n) = c\n", .wanted = "x.y: (\n    b  # n\n) = c\n" },
        .{
            .source = "x: (b[c]  # n\n) = ccccccccccccccccccccccccccccccccccccccccccc + dddddddd" ++
                "ddddddddddddddddddddddddddddddd\n",
            .wanted = "x: (\n    b[c]  # n\n) = (\n    ccccccccccccccccccccccccccccccccccccccccc" ++
                "cc\n    + ddddddddddddddddddddddddddddddddddddddd\n)\n",
        },
        .{
            .source = "class A:\n    x: (b  # n\n    ) = c\n",
            .wanted = "class A:\n    x: (\n        b  # n\n    ) = c\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment behind a dropped pair lands at the first break of its line" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "for ([a, b]  # n\n) in c:\n    pass\n",
            .wanted = "for [a, b] in c:  # n\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in ccccccccccccccccccccccccccccccccccccccccccc + dddd" ++
                "ddddddddddddddddddddddddddddddddddd:\n    pass\n",
            .wanted = "for [a, b] in (  # n\n    ccccccccccccccccccccccccccccccccccccccccccc\n  " ++
                "  + ddddddddddddddddddddddddddddddddddddddd\n):\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in c(ccccccccccccccccccccccccccccccccccccccccccc, ddd" ++
                "dddddddddddddddddddddddddddddddddddd):\n    pass\n",
            .wanted = "for [a, b] in c(  # n\n    ccccccccccccccccccccccccccccccccccccccccccc, d" ++
                "dddddddddddddddddddddddddddddddddddddd\n):\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in [ccccccccccccccccccccccccccccccccccccccccccc, dddd" ++
                "ddddddddddddddddddddddddddddddddddd]:\n    pass\n",
            .wanted = "for [a, b] in [  # n\n    ccccccccccccccccccccccccccccccccccccccccccc,\n " ++
                "   ddddddddddddddddddddddddddddddddddddddd,\n]:\n    pass\n",
        },
        .{
            .source = "for ((a, b)  # n\n) in not ccccccccccccccccccccccccccccccccccccccccccc + " ++
                "ddddddddddddddddddddddddddddddddddddddd:\n    pass\n",
            .wanted = "for a, b in (  # n\n    not ccccccccccccccccccccccccccccccccccccccccccc\n" ++
                "    + ddddddddddddddddddddddddddddddddddddddd\n):\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in ccccccccccccccccccccccccccccccccccccccccccc[dddddd" ++
                "ddddddddddddddddddddddddddddddddd]:\n    pass\n",
            .wanted = "for [a, b] in ccccccccccccccccccccccccccccccccccccccccccc[  # n\n    dddd" ++
                "ddddddddddddddddddddddddddddddddddd\n]:\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in ccccccccccccccccccccccccccccccccccccccccccc.b(dddd" ++
                "ddddddddddddddddddddddddddddddddddd).c().d():\n    pass\n",
            .wanted = "for [a, b] in (  # n\n    ccccccccccccccccccccccccccccccccccccccccccc.b(" ++
                "\n        ddddddddddddddddddddddddddddddddddddddd\n    )\n    .c()\n    .d()\n)" ++
                ":\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in ccccccccccccccccccccccccccccccccccccccccccc + dddd" ++
                "ddddddddddddddddddddddddddddddddddd:  # m\n    pass\n",
            .wanted = "for [a, b] in (  # n\n    ccccccccccccccccccccccccccccccccccccccccccc\n  " ++
                "  + ddddddddddddddddddddddddddddddddddddddd\n):  # m\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # n\n) in cccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccccccccccccccccc:  # m\n    pass\n",
            .wanted = "for [\n    a,\n    b,\n] in ccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccccccccccccccccccccccc:  # n  # m\n    pass\n",
        },
        .{
            .source = "for ([a, b]  # type: ignore\n) in ccccccccccccccccccccccccccccccccccccccc" ++
                "cccc + ddddddddddddddddddddddddddddddddddddddd:\n    pass\n",
            .wanted = "for [a, b] in (  # type: ignore\n    cccccccccccccccccccccccccccccccccccc" ++
                "ccccccc\n    + ddddddddddddddddddddddddddddddddddddddd\n):\n    pass\n",
        },
        .{
            .source = "assert ([a, b]  # n\n), ccccccccccccccccccccccccccccccccccccccccccc + ddd" ++
                "dddddddddddddddddddddddddddddddddddd\n",
            .wanted = "assert [a, b], (  # n\n    ccccccccccccccccccccccccccccccccccccccccccc\n " ++
                "   + ddddddddddddddddddddddddddddddddddddddd\n)\n",
        },
        .{
            .source = "assert ([a, b]  # n\n), ccccccccccccccccccccccccccccccccccccccccccc + ddd" ++
                "dddddddddddddddddddddddddddddddddddd  # m\n",
            .wanted = "assert [a, b], (  # n\n    ccccccccccccccccccccccccccccccccccccccccccc\n " ++
                "   + ddddddddddddddddddddddddddddddddddddddd\n)  # m\n",
        },
        .{
            .source = "assert ([a, b]  # n\n), ccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccccccccccccccccccc  # m\n",
            .wanted = "assert [a, b], (  # n\n    cccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccccccccccccccccccccccc\n)  # m\n",
        },
        .{
            .source = "assert ({a: b}  # n\n), ccccccccccccccccccccccccccccccccccccccccccc.ddddd" ++
                "dddddddddddddddddddddddddddddddddd\n",
            .wanted = "assert {a: b}, (  # n\n    ccccccccccccccccccccccccccccccccccccccccccc.dd" ++
                "ddddddddddddddddddddddddddddddddddddd\n)\n",
        },
        .{
            .source = "assert ([a, b]  # n\n), lambda: ccccccccccccccccccccccccccccccccccccccccc" ++
                "cc + ddddddddddddddddddddddddddddddddddddddd\n",
            .wanted = "assert [a, b], (  # n\n    lambda: (\n        ccccccccccccccccccccccccccc" ++
                "cccccccccccccccc\n        + ddddddddddddddddddddddddddddddddddddddd\n    )\n)\n",
        },
        .{
            .source = "assert ([ccccccccccccccccccccccccccccccccccccccccccc, ddddddddddddddddddd" ++
                "dddddddddddddddddddd]  # n\n), ccccccccccccccccccccccccccccccccccccccccccc + dd" ++
                "ddddddddddddddddddddddddddddddddddddd\n",
            .wanted = "assert [\n    ccccccccccccccccccccccccccccccccccccccccccc,\n    ddddddddd" ++
                "dddddddddddddddddddddddddddddd,\n], (  # n\n    ccccccccccccccccccccccccccccccc" ++
                "cccccccccccc\n    + ddddddddddddddddddddddddddddddddddddddd\n)\n",
        },
        .{
            .source = "assert (a.b  # n\n), ccccccccccccccccccccccccccccccccccccccccccc + dddddd" ++
                "ddddddddddddddddddddddddddddddddd\n",
            .wanted = "assert (\n    a.b  # n\n), ccccccccccccccccccccccccccccccccccccccccccc + " ++
                "ddddddddddddddddddddddddddddddddddddddd\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

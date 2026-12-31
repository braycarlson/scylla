const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a long return annotation call keeps the parameters flat" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const wide = "dddddddddddddddddddddddddddddddddddddddd" ++
        "dddddddddddddddddddddddddddddddddddddddd";

    const narrow = "ddddddddddddddddddddddddddddddddddddd" ++
        "ddddddddddddddddddddddddddddddddddddd";

    const parameter = "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx";

    const attribute = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{
            .source = "def f(x) -> a(" ++ wide ++ "): pass\n",
            .wanted = "def f(x) -> a(\n    " ++ wide ++ "\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> a.b(" ++ wide ++ "): pass\n",
            .wanted = "def f(x) -> a.b(\n    " ++ wide ++ "\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> a | b(" ++ wide ++ "): pass\n",
            .wanted = "def f(x) -> a | b(\n    " ++ wide ++ "\n):\n    pass\n",
        },
        .{
            .source = "class A:\n    def f(self, x) -> a(" ++ wide ++ "): pass\n",
            .wanted = "class A:\n    def f(self, x) -> a(\n        " ++ wide ++
                "\n    ):\n        pass\n",
        },
        .{
            .source = "def f(" ++ parameter ++ ") -> a.b(dddd): pass\n",
            .wanted = "def f(" ++ parameter ++ ") -> a.b(\n    dddd\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> a(b)." ++ attribute ++ ": pass\n",
            .wanted = "def f(x) -> a(\n    b\n)." ++ attribute ++ ":\n    pass\n",
        },
        .{
            .source = "def f(x) -> -a(" ++ wide ++ "): pass\n",
            .wanted = "def f(x) -> -a(\n    " ++ wide ++ "\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> not a[" ++ narrow ++ "]: pass\n",
            .wanted = "def f(x) -> not a[\n    " ++ narrow ++ "\n]:\n    pass\n",
        },
        .{
            .source = "def f(x) -> \"a\".b(" ++ narrow ++ "): pass\n",
            .wanted = "def f(x) -> \"a\".b(\n    " ++ narrow ++ "\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: a(" ++ wide ++ "): pass\n",
            .wanted = "def f(x) -> lambda: a(\n    " ++ wide ++ "\n):\n    pass\n",
        },
        .{
            .source = "async def f(x) -> a(" ++ wide ++ "): pass\n",
            .wanted = "async def f(x) -> a(\n    " ++ wide ++ "\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> a(" ++ wide ++ "):  # comment\n    pass\n",
            .wanted = "def f(x) -> a(\n    " ++ wide ++ "\n):  # comment\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a return annotation that cannot hug its brackets breaks the parameters" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const wide = "dddddddddddddddddddddddddddddddddddddddd" ++
        "dddddddddddddddddddddddddddddddddddddddd";

    const narrow = "ddddddddddddddddddddddddddddddddddddd" ++
        "ddddddddddddddddddddddddddddddddddddd";

    const parameter = "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx";

    const attribute = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{
            .source = "def f(" ++ parameter ++ "x) -> a.b(dddd): pass\n",
            .wanted = "def f(\n    " ++ parameter ++ "x,\n) -> a.b(dddd):\n    pass\n",
        },
        .{
            .source = "def f(x) -> a(b)." ++ attribute ++ "n: pass\n",
            .wanted = "def f(\n    x,\n) -> a(\n    b\n)." ++ attribute ++ "n:\n    pass\n",
        },
        .{
            .source = "def f(x) -> (" ++ wide ++ "): pass\n",
            .wanted = "def f(\n    x,\n) -> " ++ wide ++ ":\n    pass\n",
        },
        .{
            .source = "def f(x) -> a(b).c(d).e(" ++ narrow ++ "): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    a(b)\n    .c(d)\n    .e(" ++ narrow ++
                ")\n):\n    pass\n",
        },
        .{
            .source = "def f() -> a.b(c).d(e).f(" ++ narrow ++ "): pass\n",
            .wanted = "def f() -> (\n    a.b(c)\n    .d(e)\n    .f(" ++ narrow ++
                ")\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> [a].b(" ++ wide ++ "): pass\n",
            .wanted = "def f(\n    x,\n) -> [a].b(\n    " ++ wide ++ "\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment in a return annotation breaks the parameters only outside a bracket" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const narrow = "ddddddddddddddddddddddddddddddddddddd" ++
        "ddddddddddddddddddddddddddddddddddddd";

    const cases = [_]Case{
        .{
            .source = "def f(x) -> (a  # c\n(" ++ narrow ++ ")): pass\n",
            .wanted = "def f(x) -> a(  # c\n    " ++ narrow ++ "\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (a  # c\n.b(" ++ narrow ++ ")): pass\n",
            .wanted = "def f(x) -> a.b(  # c\n    " ++ narrow ++ "\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (a\n# c\n(d)): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    a\n" ++ "    # c\n    (d)\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (\n    # c\n    a(b)\n): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    # c\n    a(b)\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (a[0]  # c\n.d().e()): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    a[0]  # c\n" ++
                "    .d()\n    .e()\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a long return annotation breaks its last bracket first" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const wide = "dddddddddddddddddddddddddddddddddddddddd" ++
        "dddddddddddddddddddddddddddddddddddddddd";

    const cases = [_]Case{
        .{
            .source = "def f() -> (a)(" ++ wide ++ "): pass\n",
            .wanted = "def f() -> (a)(\n    " ++ wide ++ "\n):\n    pass\n",
        },
        .{
            .source = "def f() -> a.b(c)[" ++ wide ++ "]: pass\n",
            .wanted = "def f() -> a.b(c)[\n    " ++ wide ++ "\n]:\n    pass\n",
        },
        .{
            .source = "def f(x) -> a(b)(" ++ wide ++ "): pass\n",
            .wanted = "def f(x) -> a(b)(\n    " ++ wide ++ "\n):\n    pass\n",
        },
        .{
            .source = "def f() -> (a)(" ++ wide ++ ").b: pass\n",
            .wanted = "def f() -> (a)(\n    " ++ wide ++ "\n).b:\n    pass\n",
        },
        .{
            .source = "def f() -> (a)(" ++ wide ++ ") | b: pass\n",
            .wanted = "def f() -> (a)(\n    " ++ wide ++ "\n) | b:\n    pass\n",
        },
        .{
            .source = "def f() -> ((a)\n# c\n[d]): pass\n",
            .wanted = "def f() -> (a)[\n    # c\n    d\n]:\n    pass\n",
        },
        .{
            .source = "def f(x) -> a(bbbbbb)[" ++ wide ++ "]: pass\n",
            .wanted = "def f(\n    x,\n) -> a(bbbbbb)[\n    " ++ wide ++ "\n]:\n    pass\n",
        },
        .{
            .source = "def f() -> a(" ++ wide ++ ")(b): pass\n",
            .wanted = "def f() -> a(\n    " ++ wide ++ "\n)(b):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a broken return annotation bracket before an attribute stays unwrapped" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const wide = "dddddddddddddddddddddddddddddddddddddddd" ++
        "dddddddddddddddddddddddddddddddddddddddd";

    const attribute = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{
            .source = "def f() -> a[e, " ++ wide ++ "].f: pass\n",
            .wanted = "def f() -> a[\n    e, " ++ wide ++ "\n].f:\n    pass\n",
        },
        .{
            .source = "def f() -> a[\n    e,  # c\n    d].f: pass\n",
            .wanted = "def f() -> a[\n    e,  # c\n    d,\n].f:\n    pass\n",
        },
        .{
            .source = "def f() -> a(e, " ++ wide ++ ").f.g: pass\n",
            .wanted = "def f() -> a(\n    e, " ++ wide ++ "\n).f.g:\n    pass\n",
        },
        .{
            .source = "class A:\n    def f() -> a[e, " ++ wide ++ "].f: pass\n",
            .wanted = "class A:\n    def f() -> a[\n        e,\n        " ++ wide ++
                ",\n    ].f:\n        pass\n",
        },
        .{
            .source = "def f(x) -> a[e, " ++ wide ++ "].f: pass\n",
            .wanted = "def f(x) -> a[\n    e, " ++ wide ++ "\n].f:\n    pass\n",
        },
        .{
            .source = "def f() -> " ++ wide ++ ": pass\n",
            .wanted = "def f() -> (\n    " ++ wide ++ "\n):\n    pass\n",
        },
        .{
            .source = "def f() -> a[" ++ wide ++ "]: pass\n",
            .wanted = "def f() -> a[\n    " ++ wide ++ "\n]:\n    pass\n",
        },
        .{
            .source = "def f() -> " ++ attribute ++ "(b): pass\n",
            .wanted = "def f() -> (\n    " ++ attribute ++
                "(\n        b\n    )\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after a stub body counts toward the header unless it is a pragma" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const annotation = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";

    const cases = [_]Case{
        .{
            .source = "class A:\n    def f(self, x: int, y: str) -> " ++ annotation ++
                ": ...  # type: ignore[override]\n",
        },
        .{
            .source = "class A:\n    def f(self, x: int, y: str) -> " ++ annotation ++
                ": ...  # c\n",
            .wanted = "class A:\n    def f(\n        self, x: int, y: str\n    ) -> " ++
                annotation ++ ": ...  # c\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment inside a bracket keeps the parentheses of a return annotation beside parameters" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f(x) -> (x + a\n# c\n[d]): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    x\n    + a[\n" ++
                "        # c\n        d\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (x + a\n# c\n[d][e]): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    x\n    + a[\n" ++
                "        # c\n        d\n    ][e]\n):\n    pass\n",
        },
        .{
            .source = "def f(x, y) -> (x + a\n# c\n[d]): pass\n",
            .wanted = "def f(\n    x, y\n) -> (\n    x\n    + a[\n" ++
                "        # c\n        d\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (x + a[  # c\n    d\n]): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    x\n" ++
                "    + a[  # c\n        d\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (x < a\n# c\n[d]): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    x\n    < a[\n" ++
                "        # c\n        d\n    ]\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a bracketed comment keeps the parentheses of any expanding return annotation" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f(x) -> (x[  # c\n    d\n] + a): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    x[  # c\n" ++
                "        d\n    ]\n    + a\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (x ** a[  # c\n    d\n]): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    x\n    ** a[  # c\n" ++
                "        d\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (x if y else a[  # c\n    d\n]): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    x\n    if y\n" ++
                "    else a[  # c\n        d\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (x + y + a[  # c\n    d\n]): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    x\n    + y\n" ++
                "    + a[  # c\n        d\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (x + a(\n    # c\n    d\n)): pass\n",
            .wanted = "def f(x) -> x + a(\n    # c\n    d\n):\n    pass\n",
        },
        .{
            .source = "def f() -> (x + a\n# c\n[d]): pass\n",
            .wanted = "def f() -> (\n    x\n    + a[\n" ++
                "        # c\n        d\n    ]\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a magic comma, a fluent chain or a union keeps the parentheses of a return annotation" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f(x) -> (x + a[d, e,]): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    x\n    + a[\n" ++
                "        d,\n        e,\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (a.b(c).d(  # c\n    e\n).f(g)): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    a.b(c)\n    .d(  # c\n" ++
                "        e\n    )\n    .f(g)\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (a.b(c).d(\n    # c\n    e\n).f(g)): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    a.b(c)\n    .d(\n" ++
                "        # c\n        e\n    )\n    .f(g)\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (x | a[  # c\n    d\n]): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    x\n" ++
                "    | a[  # c\n        d\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> ('s' 't' + a[  # c\n    d\n]): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    \"s\"\n    \"t\"\n" ++
                "    + a[  # c\n        d\n    ]\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a joined concatenation before a trailer drops the parentheses of a return annotation" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f(x,) -> ('s' 't'\n# c\n[d]): pass\n",
            .wanted = "def f(\n    x,\n) -> \"st\"[\n    # c\n    d\n]:\n    pass\n",
        },
        .{
            .source = "def f(x,) -> ('s' 't'[  # c\n    d\n]): pass\n",
            .wanted = "def f(\n    x,\n) -> \"st\"[  # c\n    d\n]:\n    pass\n",
        },
        .{
            .source = "def f(x,) -> ('s' 't'[d][  # c\n    e\n]): pass\n",
            .wanted = "def f(\n    x,\n) -> \"st\"[d][  # c\n    e\n]:\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment riding the subscript of a unary operand breaks the parameters" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f(x) -> -a[  # c\n    d\n]: pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    -a[  # c\n" ++
                "        d\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (~a[  # c\n    d\n]): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    ~a[  # c\n" ++
                "        d\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> not a.b[  # c\n    d\n]: pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    not a.b[  # c\n" ++
                "        d\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> -a[d][  # c\n    e\n]: pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    -a[d][  # c\n" ++
                "        e\n    ]\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a unary operand keeps the parameters flat when no comment rides its last subscript" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f(x) -> -a[\n    # c\n    d\n]: pass\n",
            .wanted = "def f(x) -> -a[\n    # c\n    d\n]:\n    pass\n",
        },
        .{
            .source = "def f(x) -> -a[  # c\n    d\n][e]: pass\n",
            .wanted = "def f(x) -> -a[  # c\n    d\n][e]:\n    pass\n",
        },
        .{
            .source = "def f(x) -> -a(  # c\n    d\n): pass\n",
            .wanted = "def f(x) -> -a(  # c\n    d\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda body with its own group breaks the parameters" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f(x) -> lambda: x + a(  # c\n    d\n): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: (\n        x\n" ++
                "        + a(  # c\n            d\n        )\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (lambda: x + a(  # c\n    d\n)): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: (\n        x\n" ++
                "        + a(  # c\n            d\n        )\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: x + a[d, e,]: pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: (\n        x\n        + a[\n" ++
                "            d,\n            e,\n        ]\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: x if a(  # c\n    d\n) else y: pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: (\n" ++
                "        x\n        if a(  # c\n            d\n        )\n" ++
                "        else y\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: a(  # c\n    d\n).c: pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: (\n        a(  # c\n" ++
                "            d\n        ).c\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: a(  # c\n    d\n): pass\n",
            .wanted = "def f(x) -> lambda: a(  # c\n    d\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a multiline string outside a call breaks the parameters" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f(x) -> '''d\ne''': pass\n",
            .wanted = "def f(\n    x,\n) -> \"\"\"d\ne\"\"\":\n    pass\n",
        },
        .{
            .source = "def f(x) -> a['''d\ne''']: pass\n",
            .wanted = "def f(\n    x,\n) -> a[\n    \"\"\"d\ne\"\"\"\n]:\n    pass\n",
        },
        .{
            .source = "def f(x) -> '''d\ne'''.join(x): pass\n",
            .wanted = "def f(\n    x,\n) -> \"\"\"d\ne\"\"\".join(x):\n    pass\n",
        },
        .{
            .source = "def f(x) -> not '''d\ne''': pass\n",
            .wanted = "def f(\n    x,\n) -> not \"\"\"d\ne\"\"\":\n    pass\n",
        },
        .{
            .source = "def f(x) -> '''d\ne''' + a(b): pass\n",
            .wanted = "def f(\n    x,\n) -> \"\"\"d\ne\"\"\" + a(b):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: '''d\ne''': pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: (\n" ++
                "        \"\"\"d\ne\"\"\"\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> a[x, '''d\ne''']: pass\n",
            .wanted = "def f(\n    x,\n) -> a[\n    x,\n    \"\"\"d\ne\"\"\",\n]:\n    pass\n",
        },
        .{
            .source = "def f(x) -> a('''d\ne'''): pass\n",
            .wanted = "def f(x) -> a(\"\"\"d\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> x + a('''d\ne'''): pass\n",
            .wanted = "def f(x) -> x + a(\"\"\"d\ne\"\"\"):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a multiline string head drops the parentheses of a return annotation" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f(x) -> '''d\ne''' + x[a]: pass\n",
            .wanted = "def f(\n    x,\n) -> \"\"\"d\ne\"\"\" + x[a]:\n    pass\n",
        },
        .{
            .source = "def f(x) -> ('''d\ne''' + x[a]): pass\n",
            .wanted = "def f(\n    x,\n) -> \"\"\"d\ne\"\"\" + x[a]:\n    pass\n",
        },
        .{
            .source = "def f() -> '''d\ne''' + x[a]: pass\n",
            .wanted = "def f() -> \"\"\"d\ne\"\"\" + x[a]:\n    pass\n",
        },
        .{
            .source = "def f() -> ('''d\ne''' < x[a]): pass\n",
            .wanted = "def f() -> \"\"\"d\ne\"\"\" < x[a]:\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a long lambda return annotation takes the parentheses of ruff" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const long = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";

    const cases = [_]Case{
        .{
            .source = "def f() -> lambda: x + a(" ++ long ++ "): pass\n",
            .wanted = "def f() -> (\n    lambda: (\n        x + a(" ++ long ++
                ")\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: x + a(" ++ long ++ "): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: (\n        x + a(" ++ long ++
                ")\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (lambda: x + a(" ++ long ++ ")): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: (\n        x + a(" ++ long ++
                ")\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (lambda y: x + a(" ++ long ++ ")): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda y: (\n        x + a(" ++ long ++
                ")\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: x if " ++ long ++ " else y: pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: (\n        x\n        if " ++ long ++
                "\n        else y\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f() -> lambda: a.b(c).d(" ++ long ++ ").e(f): pass\n",
            .wanted = "def f() -> (\n    lambda: (\n        a.b(c)\n        .d(" ++ long ++
                ")\n        .e(f)\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f() -> lambda: " ++ long ++ ": pass\n",
            .wanted = "def f() -> (\n    lambda: " ++ long ++ "\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: '" ++ long ++ "'.join(x): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: (\n        \"" ++ long ++
                "\".join(x)\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f() -> lambda: a(" ++ long ++ ").c: pass\n",
            .wanted = "def f() -> (\n    lambda: a(" ++ long ++ ").c\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda return annotation drops the parentheses that ruff drops" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const long = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";

    const cases = [_]Case{
        .{
            .source = "def f(x) -> (lambda: " ++ long ++ "): pass\n",
            .wanted = "def f(\n    x,\n) -> lambda: " ++ long ++ ":\n    pass\n",
        },
        .{
            .source = "def f(x) -> (lambda y: " ++ long ++ "): pass\n",
            .wanted = "def f(\n    x,\n) -> lambda y: " ++ long ++ ":\n    pass\n",
        },
        .{
            .source = "def f(x) -> (lambda: -" ++ long ++ "): pass\n",
            .wanted = "def f(\n    x,\n) -> lambda: -" ++ long ++ ":\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: (x + " ++ long ++ "): pass\n",
            .wanted = "def f(\n    x,\n) -> lambda: x + " ++ long ++ ":\n    pass\n",
        },
        .{
            .source = "def f(x) -> (lambda: (x + " ++ long ++ ")): pass\n",
            .wanted = "def f(\n    x,\n) -> lambda: x + " ++ long ++ ":\n    pass\n",
        },
        .{
            .source = "def f() -> lambda: ((x + " ++ long ++ ")): pass\n",
            .wanted = "def f() -> (\n    lambda: x + " ++ long ++ "\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (lambda: a(" ++ long ++ ")): pass\n",
            .wanted = "def f(x) -> lambda: a(\n    " ++ long ++ "\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: (a(" ++ long ++ ")): pass\n",
            .wanted = "def f(x) -> lambda: a(\n    " ++ long ++ "\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an end-of-line comment in a lambda body breaks the parameters" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f(x) -> lambda: (\n    x  # c\n): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: (\n" ++
                "        x  # c\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f() -> lambda: (\n    x + y  # c\n): pass\n",
            .wanted = "def f() -> (\n    lambda: (\n        x + y  # c\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: (\n    x  # c\n    + y\n): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: (\n" ++
                "        x  # c\n        + y\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: ((\n    x  # c\n)): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: (\n" ++
                "        x  # c\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (lambda y: (x  # c\n)): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda y: (\n" ++
                "        x  # c\n    )\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda body keeps the parameters flat beside a riding or own line comment" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f(x) -> lambda: (  # c\n    x\n): pass\n",
            .wanted = "def f(x) -> lambda: (  # c\n    x\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: (\n    # c\n    x\n): pass\n",
            .wanted = "def f(x) -> lambda: (\n    # c\n    x\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: (\n    x\n    # c\n): pass\n",
            .wanted = "def f(x) -> lambda: (\n    x\n    # c\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: (\n    a, b  # c\n): pass\n",
            .wanted = "def f(x) -> lambda: (\n    a,\n    b,  # c\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: (\n    x for x in y  # c\n): pass\n",
            .wanted = "def f(x) -> lambda: (\n    x\n    for x in y  # c\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a fluent chain after a joined concatenation keeps the parentheses of a return annotation" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f(x) -> ('s' 't'.b(c).d(  # c\n    e\n).f(g)): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    \"st\".b(c)\n    .d(  # c\n" ++
                "        e\n    )\n    .f(g)\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> ('s' 't'.b[c].d[  # c\n    e\n].f[g]): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    \"st\".b[c]\n    .d[  # c\n" ++
                "        e\n    ]\n    .f[g]\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> ('s' 't'.b(c).d(e).f(  # c\n    g\n)): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    \"st\".b(c)\n    .d(e)\n" ++
                "    .f(  # c\n        g\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x, y) -> ('s' 't'.b(c).d(e, f,).g(h)): pass\n",
            .wanted = "def f(\n    x, y\n) -> (\n    \"st\".b(c)\n    .d(\n" ++
                "        e,\n        f,\n    )\n    .g(h)\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a multiline string in an unwidened return annotation does not count its first line" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const b70 = "BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB";
    const b71 = b70 ++ "B";
    const b72 = b71 ++ "B";
    const b73 = b72 ++ "B";
    const b74 = b73 ++ "B";
    const b65 = "BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB";
    const b66 = b65 ++ "B";
    const d20 = "dddddddddddddddddddd";

    const cases = [_]Case{
        .{
            .source = "def f(x) -> x." ++ b73 ++ "('''d\ne'''): pass\n",
            .wanted = "def f(x) -> x." ++ b73 ++ "(\"\"\"d\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> x." ++ b74 ++ "('''d\ne'''): pass\n",
            .wanted = "def f(\n    x,\n) -> x." ++ b74 ++ "(\"\"\"d\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> x." ++ b73 ++ "(\"\"\"" ++ d20 ++ "\ne\"\"\"): pass\n",
            .wanted = "def f(x) -> x." ++ b73 ++ "(\"\"\"" ++ d20 ++ "\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> x." ++ b73 ++ "(b'''d\ne'''): pass\n",
            .wanted = "def f(x) -> x." ++ b73 ++ "(b\"\"\"d\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> x." ++ b73 ++ "(r'''d\ne'''): pass\n",
            .wanted = "def f(x) -> x." ++ b73 ++ "(r\"\"\"d\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> " ++ b71 ++ " + a('''d\ne'''): pass\n",
            .wanted = "def f(x) -> " ++ b71 ++ " + a(\"\"\"d\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> " ++ b72 ++ " + a('''d\ne'''): pass\n",
            .wanted = "def f(\n    x,\n) -> " ++ b72 ++
                " + a(\"\"\"d\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: x." ++ b65 ++ "('''d\ne'''): pass\n",
            .wanted = "def f(x) -> lambda: x." ++ b65 ++
                "(\"\"\"d\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: x." ++ b66 ++ "('''d\ne'''): pass\n",
            .wanted = "def f(\n    x,\n) -> lambda: x." ++ b66 ++
                "(\"\"\"d\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: x." ++ b72 ++ "('''d\ne'''): pass\n",
            .wanted = "def f(\n    x,\n) -> lambda: x." ++ b72 ++
                "(\"\"\"d\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: x." ++ b73 ++ "('''d\ne'''): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: (\n        x." ++ b73 ++
                "(\"\"\"d\ne\"\"\")\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> x." ++ b70 ++ "('''" ++ d20 ++ "\ne''').foo(): pass\n",
            .wanted = "def f(x) -> x." ++ b70 ++ "(\"\"\"" ++ d20 ++
                "\ne\"\"\").foo():\n    pass\n",
        },
        .{
            .source = "def f(x) -> x." ++ b73 ++ "(a='''d\ne'''): pass\n",
            .wanted = "def f(x) -> x." ++ b73 ++ "(\n    a=\"\"\"d\ne\"\"\"\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a multiline f-string in an unwidened return annotation does not count its first line" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const b73 = "BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB";
    const b74 = b73 ++ "B";
    const y20 = "yyyyyyyyyyyyyyyyyyyy";

    const cases = [_]Case{
        .{
            .source = "def f(x) -> x." ++ b73 ++ "(f'''d\ne'''): pass\n",
            .wanted = "def f(x) -> x." ++ b73 ++ "(f\"\"\"d\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> x." ++ b74 ++ "(f'''d\ne'''): pass\n",
            .wanted = "def f(\n    x,\n) -> x." ++ b74 ++ "(f\"\"\"d\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> x." ++ b73 ++ "(f'''{" ++ y20 ++ "}\ne'''): pass\n",
            .wanted = "def f(x) -> x." ++ b73 ++ "(f\"\"\"{" ++ y20 ++
                "}\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> x." ++ b73 ++ "(f'''{(\n    y\n)}\ne'''): pass\n",
            .wanted = "def f(x) -> x." ++ b73 ++ "(f\"\"\"{\n    (y)\n}\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> x." ++ b73 ++ "(f'''{(\n    y  # c\n)}'''): pass\n",
            .wanted = "def f(x) -> x." ++ b73 ++
                "(f\"\"\"{\n    (\n        y  # c\n    )\n}\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> x." ++ b73 ++ "(f'''{a=\n}'''): pass\n",
            .wanted = "def f(x) -> x." ++ b73 ++ "(f\"\"\"{a=\n}\"\"\"):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a multiline string still breaks wide headers and trailing calls past the line width" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const b50 = "BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB";
    const b63 = b50 ++ "BBBBBBBBBBBBB";
    const b64 = b63 ++ "B";
    const b71 = b64 ++ "BBBBBBB";
    const b72 = b71 ++ "B";
    const b73 = b72 ++ "B";
    const b74 = b73 ++ "B";
    const b75 = b74 ++ "B";
    const b78 = b75 ++ "BBB";
    const b79 = b78 ++ "B";
    const b69 = b64 ++ "BBBBB";
    const b70 = b69 ++ "B";

    const cases = [_]Case{
        .{
            .source = "def f(x) -> '''d\ne''': pass\n",
            .wanted = "def f(\n    x,\n) -> \"\"\"d\ne\"\"\":\n    pass\n",
        },
        .{
            .source = "def f(x) -> x." ++ b50 ++ "['''d\ne''']: pass\n",
            .wanted = "def f(\n    x,\n) -> x." ++ b50 ++
                "[\n    \"\"\"d\ne\"\"\"\n]:\n    pass\n",
        },
        .{
            .source = "def f(x) -> a('''d\ne''') + b: pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    a(\"\"\"d\ne\"\"\")\n" ++
                "    + b\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> [a('''d\ne''')]: pass\n",
            .wanted = "def f(\n    x,\n) -> [\n    a(\"\"\"d\ne\"\"\")\n]:\n    pass\n",
        },
        .{
            .source = "def f(x) -> lambda: '''d\ne''': pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: (\n" ++
                "        \"\"\"d\ne\"\"\"\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f(x='''d\ne''') -> a(b): pass\n",
            .wanted = "def f(\n    x=\"\"\"d\ne\"\"\",\n) -> a(b):\n    pass\n",
        },
        .{
            .source = "def f(x) -> '''d\ne''': pass\ndef g(x) -> x." ++ b73 ++
                "('''d\ne'''): pass\n",
            .wanted = "def f(\n    x,\n) -> \"\"\"d\ne\"\"\":\n    pass\n\n\n" ++
                "def g(x) -> x." ++ b73 ++ "(\"\"\"d\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> a(b, c) + x." ++ b63 ++ "('''d\ne'''): pass\n",
            .wanted = "def f(x) -> a(b, c) + x." ++ b63 ++
                "(\"\"\"d\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "def f(x) -> a(b, c) + x." ++ b64 ++ "('''d\ne'''): pass\n",
            .wanted = "def f(x) -> a(\n    b, c\n) + x." ++ b64 ++
                "(\"\"\"d\ne\"\"\"):\n    pass\n",
        },
        .{
            .source = "x = a(b, c) + y." ++ b71 ++ "('''d\ne''')\n",
            .wanted = "x = a(b, c) + y." ++ b71 ++ "(\"\"\"d\ne\"\"\")\n",
        },
        .{
            .source = "x = a(b, c) + y." ++ b72 ++ "('''d\ne''')\n",
            .wanted = "x = a(\n    b, c\n) + y." ++ b72 ++ "(\"\"\"d\ne\"\"\")\n",
        },
        .{
            .source = "x = a(b)." ++ b78 ++ "('''d\ne''')\n",
            .wanted = "x = a(b)." ++ b78 ++ "(\"\"\"d\ne\"\"\")\n",
        },
        .{
            .source = "x = a(b)." ++ b79 ++ "('''d\ne''')\n",
            .wanted = "x = a(\n    b\n)." ++ b79 ++ "(\"\"\"d\ne\"\"\")\n",
        },
        .{
            .source = "x = \"a\" \"b\" + y." ++ b74 ++ "('''d\ne''')\n",
            .wanted = "x = \"ab\" + y." ++ b74 ++ "(\"\"\"d\ne\"\"\")\n",
        },
        .{
            .source = "x = \"a\" \"b\" + y." ++ b75 ++ "('''d\ne''')\n",
            .wanted = "x = (\n    \"a\"\n    \"b\"\n    + y." ++ b75 ++
                "(\"\"\"d\ne\"\"\")\n)\n",
        },
        .{
            .source = "y = lambda: x." ++ b69 ++ "('''d\ne''')\n",
            .wanted = "y = lambda: x." ++ b69 ++ "(\"\"\"d\ne\"\"\")\n",
        },
        .{
            .source = "y = lambda: x." ++ b70 ++ "('''d\ne''')\n",
            .wanted = "y = lambda: (\n    x." ++ b70 ++
                "(\"\"\"d\ne\"\"\")\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an await annotation always keeps its parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a45: [45]u8 = @splat('a');
    const b45: [45]u8 = @splat('b');

    const cases = [_]Case{
        .{ .source = "z: await (a) = b\n", .wanted = "z: (await a) = b\n" },
        .{ .source = "z: await a = b\n", .wanted = "z: (await a) = b\n" },
        .{ .source = "z: await a\n", .wanted = "z: (await a)\n" },
        .{ .source = "z: await (a + b) = c\n", .wanted = "z: (await (a + b)) = c\n" },
        .{ .source = "z: await a + b = c\n" },
        .{
            .source = "async def f() -> await (b):\n    pass\n",
            .wanted = "async def f() -> (await b):\n    pass\n",
        },
        .{
            .source = "async def f() -> await b:\n    pass\n",
            .wanted = "async def f() -> (await b):\n    pass\n",
        },
        .{
            .source = "async def f(x: await (a) = b):\n    pass\n",
            .wanted = "async def f(x: await a = b):\n    pass\n",
        },
        .{
            .source = "z: await " ++ a45 ++ " = " ++ b45 ++ "\n",
            .wanted = "z: (\n    await " ++ a45 ++ "\n) = " ++ b45 ++ "\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "annotation parentheses split before an annotated value or drop when fully enclosed" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a40: [40]u8 = @splat('A');
    const b35: [35]u8 = @splat('B');
    const b39: [39]u8 = @splat('B');
    const b42: [42]u8 = @splat('B');
    const v10: [10]u8 = @splat('v');
    const v20: [20]u8 = @splat('v');
    const v40: [40]u8 = @splat('v');
    const tail = " = getattr(v, \"a very very very very very very very very very long name\", " ++
        "None)\n";
    const broken_tail = " = getattr(\n" ++
        "    v, \"a very very very very very very very very very long name\", None\n)\n";

    const cases = [_]Case{
        .{
            .source = "x: (A) | None" ++ tail,
            .wanted = "x: (\n    A\n) | None" ++ tail,
        },
        .{
            .source = "x: ((A)) | None" ++ tail,
            .wanted = "x: (\n    A\n) | None" ++ tail,
        },
        .{
            .source = "x: (A | B) | None" ++ tail,
            .wanted = "x: (\n    A | B\n) | None" ++ tail,
        },
        .{
            .source = "x: (A[B]) | None" ++ tail,
            .wanted = "x: (A[B]) | None" ++ broken_tail,
        },
        .{
            .source = "x: (A | None)" ++ tail,
            .wanted = "x: A | None" ++ broken_tail,
        },
        .{
            .source = "x: ((A | None))" ++ tail,
            .wanted = "x: A | None" ++ broken_tail,
        },
        .{
            .source = "x: None | (" ++ a40 ++ ") = " ++ v40 ++ "\n",
            .wanted = "x: None | (\n    " ++ a40 ++ "\n) = " ++ v40 ++ "\n",
        },
        .{
            .source = "x: (" ++ a40 ++ " | " ++ b35 ++ ") = " ++ v20 ++ "\n",
            .wanted = "x: " ++ a40 ++ " | " ++ b35 ++ " = (\n    " ++ v20 ++ "\n)\n",
        },
        .{
            .source = "x: (" ++ a40 ++ " | " ++ b39 ++ ") = " ++ v10 ++ "\n",
            .wanted = "x: (\n    " ++ a40 ++ " | " ++ b39 ++ "\n) = " ++ v10 ++ "\n",
        },
        .{
            .source = "x: (" ++ a40 ++ " | " ++ b42 ++ ") = f(a, b)\n",
            .wanted = "x: (\n    " ++ a40 ++ "\n    | " ++ b42 ++ "\n) = f(a, b)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

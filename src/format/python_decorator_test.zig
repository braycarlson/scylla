const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a long decorator expression takes parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const tail = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{
            .source = "@a + " ++ tail ++ "\ndef f():\n    pass\n",
            .wanted = "@(\n    a\n    + " ++ tail ++ "\n)\ndef f():\n    pass\n",
        },
        .{
            .source = "@a < b < " ++ tail ++ "\ndef f():\n    pass\n",
            .wanted = "@(\n    a\n    < b\n    < " ++ tail ++ "\n)\ndef f():\n    pass\n",
        },
        .{
            .source = "@a @ " ++ tail ++ "\ndef f():\n    pass\n",
            .wanted = "@(\n    a\n    @ " ++ tail ++ "\n)\ndef f():\n    pass\n",
        },
        .{
            .source = "@a or " ++ tail ++ "\ndef f():\n    pass\n",
            .wanted = "@(\n    a\n    or " ++ tail ++ "\n)\ndef f():\n    pass\n",
        },
        .{
            .source = "@a if b else " ++ tail ++ "\ndef f():\n    pass\n",
            .wanted = "@(\n    a\n    if b\n    else " ++ tail ++ "\n)\ndef f():\n    pass\n",
        },
        .{
            .source = "@x := " ++ tail ++ "\ndef f():\n    pass\n",
            .wanted = "@(\n    x\n    := " ++ tail ++ "\n)\ndef f():\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a long decorator chain, lambda or commented value takes parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const tail = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{
            .source = "@a.b(c).d(e)." ++ tail ++ "\ndef f():\n    pass\n",
            .wanted = "@(\n    a.b(c)\n    .d(e)\n    ." ++ tail ++ "\n)\ndef f():\n    pass\n",
        },
        .{
            .source = "@lambda x: " ++ tail ++ "\ndef f():\n    pass\n",
            .wanted = "@(\n    lambda x: (\n        " ++ tail ++
                "\n    )\n)\ndef f():\n    pass\n",
        },
        .{
            .source = "@(\n    a  # a\n) + " ++ tail ++ "\ndef f():\n    pass\n",
            .wanted = "@(\n    (\n        a  # a\n    )\n    + " ++ tail ++
                "\n)\ndef f():\n    pass\n",
        },
        .{
            .source = "@(\n    a  # a\n)." ++ tail ++ "\nclass A:\n    pass\n",
            .wanted = "@(\n    (\n        a  # a\n    )." ++ tail ++
                "\n)\nclass A:\n    pass\n",
        },
        .{
            .source = "@a + " ++ tail ++ "\nasync def f():\n    pass\n",
            .wanted = "@(\n    a\n    + " ++ tail ++ "\n)\nasync def f():\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a decorator takes parentheses only past the line width" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const operand = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const wide = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const tail = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{ .source = "@a + " ++ operand ++ "\ndef f():\n    pass\n" },
        .{
            .source = "@a + " ++ operand ++ "n\ndef f():\n    pass\n",
            .wanted = "@(\n    a\n    + " ++ operand ++ "n\n)\ndef f():\n    pass\n",
        },
        .{
            .source = "class A:\n    @a + " ++ operand ++
                "n\n    def f(self):\n        pass\n",
            .wanted = "class A:\n    @(\n        a\n        + " ++ operand ++
                "n\n    )\n    def f(self):\n        pass\n",
        },
        .{
            .source = "@a + " ++ wide ++ "  # bbbbbbbbbb\ndef f():\n    pass\n",
            .wanted = "@(\n    a + " ++ wide ++ "\n)  # bbbbbbbbbb\ndef f():\n    pass\n",
        },
        .{ .source = "@a + " ++ wide ++ "  # type: ignore\ndef f():\n    pass\n" },
        .{ .source = "@a." ++ tail ++ "\ndef f():\n    pass\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "comments between a decorator and its definition keep ruff blank lines" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "@d\n\n# c\ndef f():\n    pass\n" },
        .{ .source = "@d\n# c\n\ndef f():\n    pass\n" },
        .{ .source = "@d\n# c1\n\n# c2\ndef f():\n    pass\n" },
        .{ .source = "class A:\n    @d\n\n    # c\n\n    def f(self):\n        pass\n" },
        .{
            .source = "@d\n\n\n# c\n\n\ndef f():\n    pass\n",
            .wanted = "@d\n\n# c\n\n\ndef f():\n    pass\n",
        },
        .{
            .source = "@d1\n\n# c\n\n@d2\ndef f():\n    pass\n",
            .wanted = "@d1\n# c\n\n@d2\ndef f():\n    pass\n",
        },
        .{
            .source = "@d1\n\n@d2\ndef f():\n    pass\n",
            .wanted = "@d1\n@d2\ndef f():\n    pass\n",
        },
        .{ .source = "@d\n\n# c\n\ndef f(): ...\n", .stub = true },
        .{
            .source = "@overload\n# c\n\ndef f(a: int) -> int: ...\n" ++
                "@overload\ndef f(a: str) -> str: ...\n",
            .stub = true,
        },
        .{
            .source = "class A:\n    @d\n    # c\n\n    def f(self): ...\n",
            .stub = true,
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        runner.held.stub = case.stub;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "fmt off and on comments only take effect at statement level" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "if x:\n    pass\n# fmt: off\nelif  y:\n    pass\n",
            .wanted = "if x:\n    pass\n# fmt: off\nelif y:\n    pass\n",
        },
        .{
            .source = "if x:\n    pass\n# fmt: off\nelse:\n    x  =  1\n",
            .wanted = "if x:\n    pass\n# fmt: off\nelse:\n    x = 1\n",
        },
        .{
            .source = "try:\n    pass\n# fmt: off\nexcept  Exception:\n    pass\n",
            .wanted = "try:\n    pass\n# fmt: off\nexcept Exception:\n    pass\n",
        },
        .{
            .source = "try:\n    pass\n# fmt: off\nfinally:\n    x  =  1\n",
            .wanted = "try:\n    pass\n# fmt: off\nfinally:\n    x = 1\n",
        },
        .{
            .source = "match x:\n    case 1:\n        pass\n    # fmt: off\n    case  2:\n" ++
                "        pass\n",
            .wanted = "match x:\n    case 1:\n        pass\n    # fmt: off\n    case 2:\n" ++
                "        pass\n",
        },
        .{
            .source = "# fmt: off\n@decorator(  a  )\n# fmt: on\ndef f(): pass\nx  =  1\n",
        },
        .{
            .source = "@decorator(  a  )\n# fmt: off\ndef f(): pass\nx  =  1\n",
            .wanted = "@decorator(a)\n# fmt: off\ndef f():\n    pass\n\n\nx = 1\n",
        },
        .{
            .source = "# fmt: off\n@dec1(  a  )\n# fmt: on\n@dec2(  b  )\ndef f(): pass\n" ++
                "x  =  1\n",
        },
        .{
            .source = "# fmt: off\nif  x:\n    pass\n# fmt: on\nelif  y:\n    pass\nz  =  1\n",
        },
        .{
            .source = "if x:\n    pass\n# fmt: off\ncase  =  1\n# fmt: on\ny  =  2\n",
            .wanted = "if x:\n    pass\n# fmt: off\ncase  =  1\n# fmt: on\ny = 2\n",
        },
        .{
            .source = "# fmt: off\nx = (\n    1  +  2\n# fmt: on\n)\ny  =  1\n",
        },
        .{
            .source = "x = (\n    # fmt: off\n    1  +  2\n    # fmt: on\n)\n",
            .wanted = "x = (\n    # fmt: off\n    1 + 2\n    # fmt: on\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "yapf disable and enable comments suppress formatting like fmt off and on" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "# yapf: disable\nx = [1,2,\n  3]\n# yapf: enable\ny = [1,2,\n  3]\n",
            .wanted = "# yapf: disable\nx = [1,2,\n  3]\n# yapf: enable\ny = [1, 2, 3]\n",
        },
        .{
            .source = "# yapf:disable\nx = [1,2]\n# yapf:enable\ny = [1,2]\n",
            .wanted = "# yapf:disable\nx = [1,2]\n# yapf:enable\ny = [1, 2]\n",
        },
        .{
            .source = "# fmt: off\nx = [1,2]\n# yapf: enable\ny = [1,2]\n",
            .wanted = "# fmt: off\nx = [1,2]\n# yapf: enable\ny = [1, 2]\n",
        },
        .{
            .source = "# yapf: disable\nx = [1,2]\n# fmt: on\ny = [1,2]\n",
            .wanted = "# yapf: disable\nx = [1,2]\n# fmt: on\ny = [1, 2]\n",
        },
        .{ .source = "x = [1,2]  # yapf: disable\n" },
        .{
            .source = "x = [1,2]  # yapf: disable reason\n",
            .wanted = "x = [1, 2]  # yapf: disable reason\n",
        },
        .{
            .source = "# YAPF: disable\nx = [1,2]\n",
            .wanted = "# YAPF: disable\nx = [1, 2]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment touching a parameter separator attaches to the preceding parameter" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f(\n    a, /# c\n): ...\n",
            .wanted = "def f(\n    a,  # c\n    /,\n): ...\n",
        },
        .{
            .source = "def f(\n    a, / # c\n): ...\n",
            .wanted = "def f(\n    a,\n    /,  # c\n): ...\n",
        },
        .{
            .source = "def f(\n    a, /,# c\n): ...\n",
            .wanted = "def f(\n    a,\n    /,  # c\n): ...\n",
        },
        .{
            .source = "def f(\n    a, *# c\n    , b\n): ...\n",
            .wanted = "def f(\n    a,  # c\n    *,\n    b,\n): ...\n",
        },
        .{
            .source = "def f(\n    a, * # c\n    , b\n): ...\n",
            .wanted = "def f(\n    a,\n    *,  # c\n    b,\n): ...\n",
        },
        .{
            .source = "def f(\n    a, /# c\n    , b\n): ...\n",
            .wanted = "def f(\n    a,  # c\n    /,\n    b,\n): ...\n",
        },
        .{
            .source = "def f(\n    a=1, /# c\n): ...\n",
            .wanted = "def f(\n    a=1,  # c\n    /,\n): ...\n",
        },
        .{
            .source = "def f(\n    *# c\n    , b\n): ...\n",
            .wanted = "def f(\n    *,\n    # c\n    b,\n): ...\n",
        },
        .{
            .source = "def f(\n    a,  # existing\n    /# c\n): ...\n",
            .wanted = "def f(\n    a,  # existing  # c\n    /,\n): ...\n",
        },
        .{
            .source = "def f(\n    a, /# c\n    # c2\n): ...\n",
            .wanted = "def f(\n    a,  # c\n    # c2\n    /,\n): ...\n",
        },
        .{
            .source = "def f(\n    a, /# c\n) -> None: ...\n",
            .stub = true,
            .wanted = "def f(\n    a,  # c\n    /,\n) -> None: ...\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        runner.held.stub = case.stub;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

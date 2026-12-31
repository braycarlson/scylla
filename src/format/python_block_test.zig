const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a comment after a nested body keeps the level its column names" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "class A:\n    def g(self): return y\n# c\nx = 1\n",
            .wanted = "class A:\n    def g(self):\n        return y\n\n\n# c\nx = 1\n",
        },
        .{
            .source = "class A:\n" ++
                "    def g(self): return y\n" ++
                "        # c\n" ++
                "      # d\n" ++
                "    # e\n" ++
                "  # f\n" ++
                "# g\n" ++
                "x = 1\n",
            .wanted = "class A:\n" ++
                "    def g(self):\n" ++
                "        return y\n" ++
                "        # c\n" ++
                "        # d\n" ++
                "\n" ++
                "    # e\n" ++
                "\n" ++
                "\n" ++
                "# f\n" ++
                "# g\n" ++
                "x = 1\n",
        },
        .{
            .source = "class A:\n" ++
                "    if a:\n" ++
                "        if b:\n" ++
                "            c\n" ++
                "          # c\n" ++
                "        # c\n" ++
                "      # d\n" ++
                "    # e\n" ++
                "  # f\n" ++
                "# g\n" ++
                "x = 1\n",
            .wanted = "class A:\n" ++
                "    if a:\n" ++
                "        if b:\n" ++
                "            c\n" ++
                "        # c\n" ++
                "        # c\n" ++
                "    # d\n" ++
                "    # e\n" ++
                "\n" ++
                "\n" ++
                "# f\n" ++
                "# g\n" ++
                "x = 1\n",
        },
        .{
            .source = "try:\n" ++
                "    if a:\n" ++
                "        if b:\n" ++
                "            c\n" ++
                "# c\n" ++
                "        # c\n" ++
                "      # d\n" ++
                "    # e\n" ++
                "  # f\n" ++
                "# g\n" ++
                "except E:\n" ++
                "    x = 1\n",
            .wanted = "try:\n" ++
                "    if a:\n" ++
                "        if b:\n" ++
                "            c\n" ++
                "# c\n" ++
                "# c\n" ++
                "# d\n" ++
                "# e\n" ++
                "# f\n" ++
                "# g\n" ++
                "except E:\n" ++
                "    x = 1\n",
        },
        .{
            .source = "try:\n" ++
                "    pass\n" ++
                "except E:\n" ++
                "    if a:\n" ++
                "        if b:\n" ++
                "            c\n" ++
                "          # c\n" ++
                "        # c\n" ++
                "      # d\n" ++
                "    # e\n" ++
                "  # f\n" ++
                "# g\n" ++
                "except E:\n" ++
                "    x = 1\n",
            .wanted = "try:\n" ++
                "    pass\n" ++
                "except E:\n" ++
                "    if a:\n" ++
                "        if b:\n" ++
                "            c\n" ++
                "        # c\n" ++
                "        # c\n" ++
                "    # d\n" ++
                "    # e\n" ++
                "# f\n" ++
                "# g\n" ++
                "except E:\n" ++
                "    x = 1\n",
        },
        .{
            .source = "if a:\n" ++
                "    pass\n" ++
                "elif E:\n" ++
                "    if a:\n" ++
                "        if b:\n" ++
                "            c\n" ++
                "          # c\n" ++
                "        # c\n" ++
                "      # d\n" ++
                "    # e\n" ++
                "  # f\n" ++
                "# g\n" ++
                "else:\n" ++
                "    x = 1\n",
            .wanted = "if a:\n" ++
                "    pass\n" ++
                "elif E:\n" ++
                "    if a:\n" ++
                "        if b:\n" ++
                "            c\n" ++
                "        # c\n" ++
                "        # c\n" ++
                "    # d\n" ++
                "    # e\n" ++
                "# f\n" ++
                "# g\n" ++
                "else:\n" ++
                "    x = 1\n",
        },
        .{
            .source = "if a: pass\n" ++
                "elif E: pass\n" ++
                "    # c\n" ++
                "elif f: pass\n" ++
                "  # d\n" ++
                "else:\n" ++
                "    x = 1\n",
            .wanted = "if a:\n" ++
                "    pass\n" ++
                "elif E:\n" ++
                "    pass\n" ++
                "    # c\n" ++
                "elif f:\n" ++
                "    pass\n" ++
                "    # d\n" ++
                "else:\n" ++
                "    x = 1\n",
        },
        .{
            .source = "match x:\n" ++
                "    case 1:\n" ++
                "        a; b\n" ++
                "        # c\n" ++
                "    # d\n" ++
                "    case 2: a; b\n" ++
                "        # c\n" ++
                "    # d\n" ++
                "    case _: a\n" ++
                "        # c\n" ++
                "    # d\n" ++
                "  # e\n" ++
                "# f\n" ++
                "x\n",
            .wanted = "match x:\n" ++
                "    case 1:\n" ++
                "        a\n" ++
                "        b\n" ++
                "        # c\n" ++
                "    # d\n" ++
                "    case 2:\n" ++
                "        a\n" ++
                "        b\n" ++
                "        # c\n" ++
                "    # d\n" ++
                "    case _:\n" ++
                "        a\n" ++
                "        # c\n" ++
                "    # d\n" ++
                "# e\n" ++
                "# f\n" ++
                "x\n",
        },
        .{
            .source = "def f():\n    with a: b; c\n        # d\n    # e\n      # f\n    x\n",
            .wanted = "def f():\n" ++
                "    with a:\n" ++
                "        b\n" ++
                "        c\n" ++
                "        # d\n" ++
                "    # e\n" ++
                "    # f\n" ++
                "    x\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after an inline body stays in the outer body" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "class A:\n" ++
                "    if x: y\n" ++
                "\n" ++
                "        # c\n" ++
                "        # d\n" ++
                "\n" ++
                "    # e\n" ++
                "    def f(self): pass\n",
            .wanted = "class A:\n" ++
                "    if x:\n" ++
                "        y\n" ++
                "\n" ++
                "        # c\n" ++
                "        # d\n" ++
                "\n" ++
                "    # e\n" ++
                "    def f(self):\n" ++
                "        pass\n",
        },
        .{
            .source = "class A:\n" ++
                "    def g(self): return y\n" ++
                "        # c\n" ++
                "    # e\n" ++
                "    def f(self): pass\n",
            .wanted = "class A:\n" ++
                "    def g(self):\n" ++
                "        return y\n" ++
                "        # c\n" ++
                "\n" ++
                "    # e\n" ++
                "    def f(self):\n" ++
                "        pass\n",
        },
        .{
            .source = "class A:\n" ++
                "    def g(self): return y\n" ++
                "    # c\n" ++
                "    # e\n" ++
                "    def f(self): pass\n",
            .wanted = "class A:\n" ++
                "    def g(self):\n" ++
                "        return y\n" ++
                "\n" ++
                "    # c\n" ++
                "    # e\n" ++
                "    def f(self):\n" ++
                "        pass\n",
        },
        .{
            .source = "class A:\n    def g(self): return y\n        # c\n    # e\n    x = 1\n",
            .wanted = "class A:\n" ++
                "    def g(self):\n" ++
                "        return y\n" ++
                "        # c\n" ++
                "\n" ++
                "    # e\n" ++
                "    x = 1\n",
        },
        .{
            .source = "class A:\n" ++
                "    def g(self): return y\n" ++
                "        # c\n" ++
                "    # e\n" ++
                "\n" ++
                "    x = 1\n",
            .wanted = "class A:\n" ++
                "    def g(self):\n" ++
                "        return y\n" ++
                "        # c\n" ++
                "\n" ++
                "    # e\n" ++
                "\n" ++
                "    x = 1\n",
        },
        .{
            .source = "async def f():\n" ++
                "    async with a: b\n" ++
                "        # d\n" ++
                "    async for x in y: b; c\n" ++
                "        # d\n" ++
                "    else: b\n" ++
                "        # c\n",
            .wanted = "async def f():\n" ++
                "    async with a:\n" ++
                "        b\n" ++
                "        # d\n" ++
                "    async for x in y:\n" ++
                "        b\n" ++
                "        c\n" ++
                "    # d\n" ++
                "    else:\n" ++
                "        b\n" ++
                "        # c\n",
        },
        .{
            .source = "if a:\n    if b:\n        c; d\n  #\n    e = 1\n",
            .wanted = "if a:\n    if b:\n        c\n        d\n        #\n    e = 1\n",
        },
        .{
            .source = "if a:\n    if b:\n        c; d\n#\n",
            .wanted = "if a:\n    if b:\n        c\n        d\n#\n",
        },
        .{
            .source = "if a:\n    if b:\n        c\n#\n    e = 1\n",
            .wanted = "if a:\n    if b:\n        c\n    #\n    e = 1\n",
        },
        .{
            .source = "if a:\n    if b:\n        x = (1,\n2); d\n    # c\n    e = 1\n",
            .wanted = "if a:\n    if b:\n        x = (1, 2)\n        d\n    # c\n    e = 1\n",
        },
        .{
            .source = "if a:\n    if b:\n        x = (1,\n2); d\n    # c\nelse:\n    e = 1\n",
            .wanted = "if a:\n" ++
                "    if b:\n" ++
                "        x = (1, 2)\n" ++
                "        d\n" ++
                "    # c\n" ++
                "else:\n" ++
                "    e = 1\n",
        },
        .{
            .source = "if a:\n    if b:\n        d; x = (1,\n2)\n    # c\nelse:\n    e = 1\n",
            .wanted = "if a:\n" ++
                "    if b:\n" ++
                "        d\n" ++
                "        x = (1, 2)\n" ++
                "    # c\n" ++
                "else:\n" ++
                "    e = 1\n",
        },
        .{
            .source = "if a:\n    if b:\n        x = (1,\n2)\n    # c\nelse:\n    e = 1\n",
            .wanted = "if a:\n    if b:\n        x = (1, 2)\n    # c\nelse:\n    e = 1\n",
        },
        .{
            .source = "if a:\n" ++
                "    if b:\n" ++
                "        x = \"\"\"\n" ++
                "b\"\"\"\n" ++
                "    # c\n" ++
                "else:\n" ++
                "    e = 1\n",
        },
        .{
            .source = "def f():\n    if (a and\nb): pass\n    # c\n    x = 1\n",
            .wanted = "def f():\n    if a and b:\n        pass\n    # c\n    x = 1\n",
        },
        .{
            .source = "def f(): ...\n    # c\ndef g(): ...\n",
            .wanted = "def f():\n    ...\n    # c\n\n\ndef g(): ...\n",
        },
        .{
            .source = "class A:\n    def f(self): ...\n        # c\n    def g(self): ...\n",
            .wanted = "class A:\n" ++
                "    def f(self):\n" ++
                "        ...\n" ++
                "        # c\n" ++
                "\n" ++
                "    def g(self): ...\n",
        },
        .{
            .source = "while x: y\n    # c\nclass B:\n    pass\n",
            .wanted = "while x:\n    y\n    # c\n\n\nclass B:\n    pass\n",
        },
        .{
            .source = "if x:\n    if y:\n        a; b\n    # c\nelse:\n    pass\n",
            .wanted = "if x:\n    if y:\n        a\n        b\n    # c\nelse:\n    pass\n",
        },
        .{
            .source = "try:\n    for i in y:\n        a; b\n    # c\nexcept E:\n    pass\n",
            .wanted = "try:\n" ++
                "    for i in y:\n" ++
                "        a\n" ++
                "        b\n" ++
                "    # c\n" ++
                "except E:\n" ++
                "    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after a trailing semicolon leaves the suite" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "if x:\n    a;\n    # c\nelif y:\n    pass\n",
            .wanted = "if x:\n    a\n# c\nelif y:\n    pass\n",
        },
        .{
            .source = "try:\n    a;\n    # c\nexcept E:\n    pass\n",
            .wanted = "try:\n    a\n# c\nexcept E:\n    pass\n",
        },
        .{
            .source = "if x:\n    a;\n    # c\nb = 1\n",
            .wanted = "if x:\n    a\n# c\nb = 1\n",
        },
        .{
            .source = "if x:\n    a;\n    # c\n\nb = 1\n",
            .wanted = "if x:\n    a\n# c\n\nb = 1\n",
        },
        .{
            .source = "if x:\n    a;\n\n    # c\nb = 1\n",
            .wanted = "if x:\n    a\n\n# c\nb = 1\n",
        },
        .{
            .source = "if x:\n    a;\n    # c\ndef f(): pass\n",
            .wanted = "if x:\n    a\n\n\n# c\ndef f():\n    pass\n",
        },
        .{
            .source = "def g():\n    a;\n    # c\ndef f(): pass\n",
            .wanted = "def g():\n    a\n\n\n# c\ndef f():\n    pass\n",
        },
        .{
            .source = "def g():\n    a;\n    # c\n",
            .wanted = "def g():\n    a\n\n\n# c\n",
        },
        .{
            .source = "def g():\n    if x:\n        a;\n        # c\n    else:\n        b\n",
            .wanted = "def g():\n    if x:\n        a\n    # c\n    else:\n        b\n",
        },
        .{
            .source = "def g():\n    if x:\n        a;\n        # c\n    b\n",
            .wanted = "def g():\n    if x:\n        a\n    # c\n    b\n",
        },
        .{
            .source = "if x:\n    a; b;\n    # c\nelse:\n    b\n",
            .wanted = "if x:\n    a\n    b\n# c\nelse:\n    b\n",
        },
        .{
            .source = "if x:\n    if y:\n        a; b;\n    # c\nelse:\n    b\n",
            .wanted = "if x:\n    if y:\n        a\n        b\n# c\nelse:\n    b\n",
        },
        .{
            .source = "if x:\n    a; b;  # d\n    # c\nelse:\n    b\n",
            .wanted = "if x:\n    a\n    b  # d\n# c\nelse:\n    b\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a blank line follows a region closed at the end of a suite" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "if x:\n    # fmt: off\n    y  = 1\n    # fmt: on\ndef g():\n    pass\n",
            .wanted = "if x:\n" ++
                "    # fmt: off\n" ++
                "    y  = 1\n" ++
                "    # fmt: on\n" ++
                "\n" ++
                "\n" ++
                "def g():\n" ++
                "    pass\n",
        },
        .{
            .source = "class A:\n" ++
                "    if x:\n" ++
                "        # fmt: off\n" ++
                "        y  = 1\n" ++
                "        # fmt: on\n" ++
                "    def g(self):\n" ++
                "        pass\n",
            .wanted = "class A:\n" ++
                "    if x:\n" ++
                "        # fmt: off\n" ++
                "        y  = 1\n" ++
                "        # fmt: on\n" ++
                "\n" ++
                "    def g(self):\n" ++
                "        pass\n",
        },
        .{
            .source = "try:\n" ++
                "    pass\n" ++
                "except E:\n" ++
                "    # fmt: off\n" ++
                "    y  = 1\n" ++
                "    # fmt: on\n" ++
                "@d\n" ++
                "class B:\n" ++
                "    pass\n",
            .wanted = "try:\n" ++
                "    pass\n" ++
                "except E:\n" ++
                "    # fmt: off\n" ++
                "    y  = 1\n" ++
                "    # fmt: on\n" ++
                "\n" ++
                "\n" ++
                "@d\n" ++
                "class B:\n" ++
                "    pass\n",
        },
        .{
            .source = "if x:\n    # fmt: off\n    y  = 1\n    # fmt: on\nz = 1\n",
        },
        .{
            .source = "def f():\n    # fmt: off\n    y  = 1\n    # fmt: on\nz = 1\n",
            .wanted = "def f():\n    # fmt: off\n    y  = 1\n    # fmt: on\n\n\nz = 1\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a definition that ends a suite is parted from the comment below it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "if a:\n\n    def f():\n        return 1\n\n# c\nif x:\n    pass\n",
            .wanted = "if a:\n\n    def f():\n        return 1\n\n\n# c\nif x:\n    pass\n",
        },
        .{
            .source = "for x in y:\n    def f():\n        pass\n# c\nz = 1\n",
            .wanted = "for x in y:\n\n    def f():\n        pass\n\n\n# c\nz = 1\n",
        },
        .{
            .source = "class A:\n    class B:\n        x = 1\n    # c\n    y = 1\n",
            .wanted = "class A:\n    class B:\n        x = 1\n\n    # c\n    y = 1\n",
        },
        .{
            .source = "if a:\n    def f():\n        return 1\n    # c\n\nx = 1\n",
            .wanted = "if a:\n\n    def f():\n        return 1\n\n    # c\n\nx = 1\n",
        },
        .{
            .source = "if a:\n    def f():\n        return 1\n    # c\nx = 1\n",
            .wanted = "if a:\n\n    def f():\n        return 1\n\n    # c\nx = 1\n",
        },
        .{
            .source = "if a:\n    def f():\n        return 1\n        # c\n# d\nx = 1\n",
            .wanted = "if a:\n\n    def f():\n        return 1\n        # c\n\n\n# d\nx = 1\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment around a docstring keeps the blank lines of its own block" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "if x:\n    class A:\n        \"\"\"d\"\"\"\n# c\n",
            .wanted = "if x:\n\n    class A:\n        \"\"\"d\"\"\"\n# c\n",
        },
        .{
            .source = "if x:\n    class A:\n        \"\"\"d\"\"\"\n# c\ny\n",
            .wanted = "if x:\n\n    class A:\n        \"\"\"d\"\"\"\n\n\n# c\ny\n",
        },
        .{
            .source = "if x:\n    class A:\n        \"\"\"d\"\"\"\n    # c\ny\n",
            .wanted = "if x:\n\n    class A:\n        \"\"\"d\"\"\"\n\n    # c\ny\n",
        },
        .{
            .source = "class A:\n    class B:\n        \"\"\"d\"\"\"\n# c\n",
            .wanted = "class A:\n    class B:\n        \"\"\"d\"\"\"\n\n\n# c\n",
        },
        .{
            .source = "class A:\n    class B:\n        \"\"\"d\"\"\"\n# c\ny\n",
            .wanted = "class A:\n    class B:\n        \"\"\"d\"\"\"\n\n\n# c\ny\n",
        },
        .{
            .source = "class A:\n    class B:\n        \"\"\"d\"\"\"\n    # c\n    y\n",
            .wanted = "class A:\n    class B:\n        \"\"\"d\"\"\"\n\n    # c\n    y\n",
        },
        .{
            .source = "class A:\n    class B:\n        \"\"\"d\"\"\"\n        # c\n    y\n",
            .wanted = "class A:\n" ++
                "    class B:\n" ++
                "        \"\"\"d\"\"\"\n" ++
                "\n" ++
                "        # c\n" ++
                "\n" ++
                "    y\n",
        },
        .{
            .source = "class A:\n    \"\"\"d\"\"\"\n# c\ny\n",
            .wanted = "class A:\n    \"\"\"d\"\"\"\n\n\n# c\ny\n",
        },
        .{
            .source = "class A:\n    \"\"\"d\"\"\"\n# c\n",
            .wanted = "class A:\n    \"\"\"d\"\"\"\n\n\n# c\n",
        },
        .{
            .source = "class A:\n    \"\"\"d\"\"\"\n    # c\n",
            .wanted = "class A:\n    \"\"\"d\"\"\"\n\n    # c\n",
        },
        .{
            .source = "class A:\n    \"\"\"d\"\"\"\n    # c\n    y\n",
            .wanted = "class A:\n    \"\"\"d\"\"\"\n\n    # c\n    y\n",
        },
        .{
            .source = "def f():\n\n    # c\n    \"\"\"d\"\"\"\n",
            .wanted = "def f():\n    # c\n    \"\"\"d\"\"\"\n",
        },
        .{
            .source = "def f():\n\n    # c\n\n    # d\n    \"\"\"d\"\"\"\n",
            .wanted = "def f():\n    # c\n\n    # d\n    \"\"\"d\"\"\"\n",
        },
        .{
            .source = "def f():\n\n    # c\n\n    \"\"\"d\"\"\"\n",
            .wanted = "def f():\n    # c\n\n    \"\"\"d\"\"\"\n",
        },
        .{
            .source = "def f():\n\n    # c\n    y\n",
        },
        .{
            .source = "class A:\n\n    # c\n    \"\"\"d\"\"\"\n",
            .wanted = "class A:\n    # c\n    \"\"\"d\"\"\"\n",
        },
        .{
            .source = "if x:\n" ++
                "    class A:\n" ++
                "        a = 1\n" ++
                "        class C:\n" ++
                "            \"\"\"d\"\"\"\n" ++
                "    # c\n" ++
                "y\n",
            .wanted = "if x:\n" ++
                "\n" ++
                "    class A:\n" ++
                "        a = 1\n" ++
                "\n" ++
                "        class C:\n" ++
                "            \"\"\"d\"\"\"\n" ++
                "\n" ++
                "    # c\n" ++
                "y\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment before a clause compares its column with the body and the clause" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "if a:\n    if b:\n        x\n    # c\n    else:\n        y\nz\n",
        },
        .{
            .source = "if a:\n    if b:\n        x\n    elif c:\n        y\n# c\n    d\n",
            .wanted = "if a:\n    if b:\n        x\n    elif c:\n        y\n    # c\n    d\n",
        },
        .{
            .source = "if a:\n    if b:\n        x\n    else:\n        y\n      # c\n    d\n",
            .wanted = "if a:\n    if b:\n        x\n    else:\n        y\n    # c\n    d\n",
        },
        .{
            .source = "try:\n    a\nexcept E:\n    b\n  # c\nexcept F:\n    c\n",
            .wanted = "try:\n    a\nexcept E:\n    b\n# c\nexcept F:\n    c\n",
        },
        .{
            .source = "try:\n    a\nexcept E:\n    b\n# c\nelse:\n    c\n",
        },
        .{
            .source = "try:\n    a\nexcept E:\n    b\n# c\nfinally:\n    c\n",
        },
        .{
            .source = "while x:\n    def f(): ...\n   # c\n\n    x; y\n",
            .wanted = "while x:\n\n    def f():\n        ...\n        # c\n\n    x\n    y\n",
        },
        .{
            .source = "while x:\n    def f(): ...\n  # c\n\n    x\n",
            .wanted = "while x:\n\n    def f():\n        ...\n        # c\n\n    x\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment in a stub file is spaced by the level it prints at" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    runner.held.stub = true;

    const cases = [_]Case{
        .{
            .source = "class A:\n    \"\"\"d\"\"\"\n    # c\n\n\n\n    a = 1\n",
            .wanted = "class A:\n    \"\"\"d\"\"\"\n\n    # c\n\n    a = 1\n",
        },
        .{
            .source = "class A:\n    \"\"\"d\"\"\"\n    # c\n    a = 1\n",
            .wanted = "class A:\n    \"\"\"d\"\"\"\n\n    # c\n    a = 1\n",
        },
        .{
            .source = "class A:\n    \"\"\"d\"\"\"\n    # c\n",
            .wanted = "class A:\n    \"\"\"d\"\"\"\n\n    # c\n",
        },
        .{
            .source = "import os\n    # c\na\n# d\n",
            .wanted = "import os\n\n# c\na\n# d\n",
        },
        .{
            .source = "def f(a): a\n# c\n    # d\n",
            .wanted = "def f(a):\n    a\n\n# c\n# d\n",
        },
        .{
            .source = "...\nb = 1\n\n   # c\n@dec\ndef f(): (...)\n",
            .wanted = "...\nb = 1\n\n# c\n@dec\ndef f(): (...)\n",
        },
        .{
            .source = "\"\"\"d\"\"\"\n    # c\n# d\n@dec\ndef f(): ...\n",
            .wanted = "\"\"\"d\"\"\"\n\n# c\n# d\n@dec\ndef f(): ...\n",
        },
        .{
            .source = "def f(a):\n    @dec\n    def f():\n        x\n# c\n\n\n    f(a)\n# d\n",
            .wanted = "def f(a):\n" ++
                "    @dec\n" ++
                "    def f():\n" ++
                "        x\n" ++
                "    # c\n" ++
                "\n" ++
                "    f(a)\n" ++
                "\n" ++
                "# d\n",
        },
        .{
            .source = "with a:\n    def f(a): x = 1\n\n# c\n    class A: (...)\n\n# d\n",
            .wanted = "with a:\n" ++
                "    def f(a):\n" ++
                "        x = 1\n" ++
                "\n" ++
                "        # c\n" ++
                "\n" ++
                "    class A: (...)\n" ++
                "\n" ++
                "# d\n",
        },
        .{
            .source = "def f():\n" ++
                "    def f():\n" ++
                "        import os\n" ++
                "\n" ++
                "           # c\n" ++
                "     # d\n" ++
                "\n" ++
                "\n" ++
                "    async def f(): pass\n" ++
                "# e\n",
            .wanted = "def f():\n" ++
                "    def f():\n" ++
                "        import os\n" ++
                "\n" ++
                "        # c\n" ++
                "    # d\n" ++
                "\n" ++
                "    async def f():\n" ++
                "        pass\n" ++
                "\n" ++
                "# e\n",
        },
        .{
            .source = "if x:\n    class A:\n        \"\"\"d\"\"\"\n    # c\ny\n",
            .wanted = "if x:\n    class A:\n        \"\"\"d\"\"\"\n\n    # c\ny\n",
        },
        .{
            .source = "class A:\n    \"\"\"d\"\"\"\n# c\n",
            .wanted = "class A:\n    \"\"\"d\"\"\"\n\n# c\n",
        },
        .{
            .source = "class A:\n    x = 1;\n\n    def f(self): pass\n",
            .wanted = "class A:\n    x = 1\n    def f(self):\n        pass\n",
        },
        .{
            .source = "class A:\n    x = 1;  # c\n\n    def f(self): pass\n",
            .wanted = "class A:\n    x = 1  # c\n    def f(self):\n        pass\n",
        },
        .{
            .source = "class A:\n    x = 1;\n    # c\n\n    def f(self): pass\n",
            .wanted = "class A:\n    x = 1\n    # c\n    def f(self):\n        pass\n",
        },
        .{
            .source = "class A:\n    x = 1;\n\n    # c\n    def f(self): pass\n",
            .wanted = "class A:\n    x = 1\n    # c\n    def f(self):\n        pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

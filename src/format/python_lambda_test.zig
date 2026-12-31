const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a lambda body drops its pair when a comment moves out of its callee" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "f(lambda m: m.g  # c\n(1).h())\n",
            .wanted = "f(\n    lambda m: m.g(1).h()  # c\n)\n",
        },
        .{
            .source = "x = (lambda: foo  # c\n(d).e())\n",
            .wanted = "x = lambda: foo(d).e()  # c\n",
        },
        .{
            .source = "f(a, k=lambda m: m  # c\n.g(1).h())\n",
            .wanted = "f(\n    a,\n    k=lambda m: m.g(1).h(),  # c\n)\n",
        },
        .{
            .source = "f(lambda m: m.g()  # c\n.b())\n",
            .wanted = "f(\n    lambda m: m.g().b()  # c\n)\n",
        },
        .{
            .source = "x = lambda: (\n    foo(d)  # c\n)\n",
            .wanted = "x = lambda: foo(d)  # c\n",
        },
        .{
            .source = "x = lambda: (\n    a[b]  # c\n)\n",
            .wanted = "x = lambda: a[b]  # c\n",
        },
        .{
            .source = "def f(x) -> lambda: (\n    a(b)  # c\n): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    lambda: a(b)  # c\n):\n    pass\n",
        },
        .{
            .source = "x = a[lambda: x  # c\n(): d]\n",
            .wanted = "x = a[\n    lambda: (\n        x()  # c\n    ) : d\n]\n",
        },
        .{
            .source = "x = a[lambda: x  # c\n()]\n",
            .wanted = "x = a[\n    lambda: x()  # c\n]\n",
        },
        .{
            .source = "f(lambda m: m.g()  # c\n" ++
                ".aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "a(b))\n",
            .wanted = "f(\n" ++
                "    lambda m: (\n" ++
                "        m.g().aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa(  # c\n" ++
                "            b\n" ++
                "        )\n" ++
                "    )\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda body keeps the pair of a commented base before a dot" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "f(lambda: (m)  # c\n.b.c(1))\n",
            .wanted = "f(\n    lambda: (\n        (m)  # c\n        .b.c(1)\n    )\n)\n",
        },
        .{
            .source = "f(lambda: (m + a)  # c\n.b.c(1))\n",
            .wanted = "f(\n    lambda: (\n        (m + a)  # c\n        .b.c(1)\n    )\n)\n",
        },
        .{
            .source = "return (lambda m: a + (m)  # c\n.b.c())\n",
            .wanted = "return lambda m: (\n    a\n    + (m)  # c\n    .b.c()\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda body in doubled parentheses is measured without them" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "f(\n" ++
                "    key=(lambda: (((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "a == b)) & ((c == d))))\n" ++
                ")\n",
            .wanted = "f(key=(lambda: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ==" ++
                " b) & (c == d)))\n",
        },
        .{
            .source = "f(\n" ++
                "    key=(lambda: (((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aa == b)) & ((c == d))))\n" ++
                ")\n",
            .wanted = "f(key=(lambda: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa =" ++
                "= b) & (c == d)))\n",
        },
        .{
            .source = "f(\n" ++
                "    key=(lambda: (((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaa == b)) & ((c == d))))\n" ++
                ")\n",
            .wanted = "f(key=(lambda: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
                "== b) & (c == d)))\n",
        },
        .{
            .source = "f(\n" ++
                "    key=(lambda: (((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaa == b)) & ((c == d))))\n" ++
                ")\n",
            .wanted = "f(\n" ++
                "    key=(\n" ++
                "        lambda: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "a == b) & (c == d)\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "f(\n" ++
                "    key=(lambda: (((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa == b)) & ((c == d))))\n" ++
                ")\n",
            .wanted = "f(\n" ++
                "    key=(\n" ++
                "        lambda: (\n" ++
                "            (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa =" ++
                "= b) & (c == d)\n" ++
                "        )\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "f(\n" ++
                "    key=(lambda: (((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaa == b)) & ((c == d))))\n" ++
                ")\n",
            .wanted = "f(\n" ++
                "    key=(\n" ++
                "        lambda: (\n" ++
                "            (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
                "== b) & (c == d)\n" ++
                "        )\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "f(\n" ++
                "    key=(lambda: (((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaa == b)) & ((c == d))))\n" ++
                ")\n",
            .wanted = "f(\n" ++
                "    key=(\n" ++
                "        lambda: (\n" ++
                "            (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                " == b) & (c == d)\n" ++
                "        )\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "f(\n" ++
                "    (lambda: (((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
                "== b)) & ((c == d))))\n" ++
                ")\n",
            .wanted = "f((lambda: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa == b" ++
                ") & (c == d)))\n",
        },
        .{
            .source = "f(\n" ++
                "    (lambda: (((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                " == b)) & ((c == d))))\n" ++
                ")\n",
            .wanted = "f((lambda: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa == " ++
                "b) & (c == d)))\n",
        },
        .{
            .source = "f(\n" ++
                "    (lambda: (((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "a == b)) & ((c == d))))\n" ++
                ")\n",
            .wanted = "f((lambda: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ==" ++
                " b) & (c == d)))\n",
        },
        .{
            .source = "f(\n" ++
                "    (lambda: (((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aa == b)) & ((c == d))))\n" ++
                ")\n",
            .wanted = "f((lambda: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa =" ++
                "= b) & (c == d)))\n",
        },
        .{
            .source = "f(\n" ++
                "    (lambda: (((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaa == b)) & ((c == d))))\n" ++
                ")\n",
            .wanted = "f((lambda: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
                "== b) & (c == d)))\n",
        },
        .{
            .source = "x = f(\n" ++
                "    k=(lambda: (((aaaaaaaaa.id == (B.a_id)))\n" ++
                "    & (((B).status == (bindparam)(\"b_status\")))))\n" ++
                ")\n",
            .wanted = "x = f(k=(lambda: (aaaaaaaaa.id == (B.a_id)) & ((B).status == (bindpara" ++
                "m)(\"b_status\"))))\n",
        },
        .{
            .source = "x = f(\n" ++
                "    k=(lambda: (((aaaaaaaaaa.id == (B.a_id)))\n" ++
                "    & (((B).status == (bindparam)(\"b_status\")))))\n" ++
                ")\n",
            .wanted = "x = f(k=(lambda: (aaaaaaaaaa.id == (B.a_id)) & ((B).status == (bindpar" ++
                "am)(\"b_status\"))))\n",
        },
        .{
            .source = "x = f(\n" ++
                "    k=(lambda: (((aaaaaaaaaaa.id == (B.a_id)))\n" ++
                "    & (((B).status == (bindparam)(\"b_status\")))))\n" ++
                ")\n",
            .wanted = "x = f(\n" ++
                "    k=(lambda: (aaaaaaaaaaa.id == (B.a_id)) & ((B).status == (bindpara" ++
                "m)(\"b_status\")))\n" ++
                ")\n",
        },
        .{
            .source = "x = f(\n" ++
                "    k=(lambda: (((aaaaaaaaaaaa.id == (B.a_id)))\n" ++
                "    & (((B).status == (bindparam)(\"b_status\")))))\n" ++
                ")\n",
            .wanted = "x = f(\n" ++
                "    k=(lambda: (aaaaaaaaaaaa.id == (B.a_id)) & ((B).status == (bindpar" ++
                "am)(\"b_status\")))\n" ++
                ")\n",
        },
        .{
            .source = "x = f(\n" ++
                "    k=(lambda: (((aaaaaaaaaaaaa.id == (B.a_id)))\n" ++
                "    & (((B).status == (bindparam)(\"b_status\")))))\n" ++
                ")\n",
            .wanted = "x = f(\n" ++
                "    k=(lambda: (aaaaaaaaaaaaa.id == (B.a_id)) & ((B).status == (bindpa" ++
                "ram)(\"b_status\")))\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda body after else loses its pair in a broken conditional" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "class A:\n" ++
                "    class B:\n" ++
                "        class C:\n" ++
                "            class D:\n" ++
                "                getter = (operator.itemgetter(*(model_fields))) if mod" ++
                "el_fields else lambda _: (None)\n",
            .wanted = "class A:\n" ++
                "    class B:\n" ++
                "        class C:\n" ++
                "            class D:\n" ++
                "                getter = (\n" ++
                "                    (operator.itemgetter(*(model_fields)))\n" ++
                "                    if model_fields\n" ++
                "                    else lambda _: None\n" ++
                "                )\n",
        },
        .{
            .source = "class A:\n" ++
                "    class B:\n" ++
                "        getter = (operator.itemgetter(*(model_fields))) if model_field" ++
                "s else lambda _: (None)\n",
            .wanted = "class A:\n" ++
                "    class B:\n" ++
                "        getter = (\n" ++
                "            (operator.itemgetter(*(model_fields))) if model_fields els" ++
                "e lambda _: None\n" ++
                "        )\n",
        },
        .{
            .source = "getter = (operator.itemgetter(*(model_fields))) if model_fields else l" ++
                "ambda _: (None)\n",
            .wanted = "getter = (operator.itemgetter(*(model_fields))) if model_fields else l" ++
                "ambda _: None\n",
        },
        .{
            .source = "x = a if b else lambda ggggggggggggggggggggggggggggggggggggggggggggggg" ++
                "gggg, bbbbbbb1: d(bbb.cc if d else g[654021])\n",
            .wanted = "x = (\n" ++
                "    a\n" ++
                "    if b\n" ++
                "    else lambda ggggggggggggggggggggggggggggggggggggggggggggggggggg, b" ++
                "bbbbbb1: d(\n" ++
                "        bbb.cc if d else g[654021]\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = a if b else lambda ggggggggggggggggggggggggggggggggggggggggggggggg" ++
                "ggggg, bbbbbbb1: d(bbb.cc if d else g[654021])\n",
            .wanted = "x = (\n" ++
                "    a\n" ++
                "    if b\n" ++
                "    else lambda gggggggggggggggggggggggggggggggggggggggggggggggggggg, " ++
                "bbbbbbb1: d(\n" ++
                "        bbb.cc if d else g[654021]\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = a if b else lambda ggggggggggggggggggggggggggggggggggggggggggggggg" ++
                "gggggg, bbbbbbb1: d(bbb.cc if d else g[654021])\n",
            .wanted = "x = (\n" ++
                "    a\n" ++
                "    if b\n" ++
                "    else lambda ggggggggggggggggggggggggggggggggggggggggggggggggggggg," ++
                " bbbbbbb1: d(\n" ++
                "        bbb.cc if d else g[654021]\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = a if b else lambda ggggggggggggggggggggggggggggggggggggggggggggggg" ++
                "ggggggg, bbbbbbb1: d(bbb.cc if d else g[654021])\n",
            .wanted = "x = (\n" ++
                "    a\n" ++
                "    if b\n" ++
                "    else lambda gggggggggggggggggggggggggggggggggggggggggggggggggggggg" ++
                ", bbbbbbb1: d(\n" ++
                "        bbb.cc if d else g[654021]\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = a if b else lambda ggggggggggggggggggggggggggggggggggggggggggggggg" ++
                "gggggggg, bbbbbbb1: d(bbb.cc if d else g[654021])\n",
            .wanted = "x = (\n" ++
                "    a\n" ++
                "    if b\n" ++
                "    else lambda gggggggggggggggggggggggggggggggggggggggggggggggggggggg" ++
                "g, bbbbbbb1: d(\n" ++
                "        bbb.cc if d else g[654021]\n" ++
                "    )\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an own line comment does not widen the lambda body after it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = f(\n" ++
                "    # ccccccccccccccccccccccccccccccccccccccccccccccccc\n" ++
                "    (lambda config: (not config.db))\n" ++
                ")\n",
            .wanted = "x = f(\n" ++
                "    (\n" ++
                "        # ccccccccccccccccccccccccccccccccccccccccccccccccc\n" ++
                "        lambda config: not config.db\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = f(\n" ++
                "    # cccccccccccccccccccccccccccccccccccccccccccccccccc\n" ++
                "    (lambda config: (not config.db))\n" ++
                ")\n",
            .wanted = "x = f(\n" ++
                "    (\n" ++
                "        # cccccccccccccccccccccccccccccccccccccccccccccccccc\n" ++
                "        lambda config: not config.db\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = f(\n" ++
                "    # ccccccccccccccccccccccccccccccccccccccccccccccccccc\n" ++
                "    (lambda config: (not config.db))\n" ++
                ")\n",
            .wanted = "x = f(\n" ++
                "    (\n" ++
                "        # ccccccccccccccccccccccccccccccccccccccccccccccccccc\n" ++
                "        lambda config: not config.db\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = f(\n" ++
                "    # cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccc\n" ++
                "    cls_ref=lambda: (\"\"),\n" ++
                ")\n",
            .wanted = "x = f(\n" ++
                "    # cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccc\n" ++
                "    cls_ref=lambda: \"\",\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda whose header overflows takes parentheses outside its body" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = lambda argument_0, argument_1, argument_2, argument_3, argument_4," ++
                " argument_5, argument_6: 0\n",
            .wanted = "x = (\n" ++
                "    lambda argument_0, argument_1, argument_2, argument_3, argument_4," ++
                " argument_5, argument_6: (\n" ++
                "        0\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = lambda argument_0=1, argument_1=1, argument_2=2, argument_3=3, arg" ++
                "ument_4=4, argument_5=5, argument_6=6: 0\n",
            .wanted = "x = (\n" ++
                "    lambda argument_0=1, argument_1=1, argument_2=2, argument_3=3, arg" ++
                "ument_4=4, argument_5=5, argument_6=6: (\n" ++
                "        0\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = lambda argument_0, argument_1, argument_2, argument_3, argument_4," ++
                " argument_5, argument_6: some_function(argument_0)\n",
            .wanted = "x = (\n" ++
                "    lambda argument_0, argument_1, argument_2, argument_3, argument_4," ++
                " argument_5, argument_6: (\n" ++
                "        some_function(argument_0)\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "def f():\n" ++
                "    return lambda argument_0, argument_1, argument_2, argument_3, argu" ++
                "ment_4, argument_5, argument_6: 0\n",
            .wanted = "def f():\n" ++
                "    return (\n" ++
                "        lambda argument_0, argument_1, argument_2, argument_3, argumen" ++
                "t_4, argument_5, argument_6: (\n" ++
                "            0\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "f(lambda argument_0, argument_1, argument_2, argument_3, argument_4, a" ++
                "rgument_5, argument_6: 0)\n",
            .wanted = "f(\n" ++
                "    lambda argument_0, argument_1, argument_2, argument_3, argument_4," ++
                " argument_5, argument_6: (\n" ++
                "        0\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = lambda aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaa, b: 0\n",
        },
        .{
            .source = "x = lambda aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaa, b: 0\n",
        },
        .{
            .source = "x = lambda aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaa, b: 0\n",
        },
        .{
            .source = "x = lambda aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaa, b: 0\n",
            .wanted = "x = lambda aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaa, b: (\n" ++
                "    0\n" ++
                ")\n",
        },
        .{
            .source = "x = lambda aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa, b: 0\n",
            .wanted = "x = (\n" ++
                "    lambda aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa, b: (\n" ++
                "        0\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = lambda a, b={ccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccc: d}: 0\n",
            .wanted = "x = (\n" ++
                "    lambda a, b={ccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccc: d}: (\n" ++
                "        0\n" ++
                "    )\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an assigned yield of a lambda takes parentheses outside the yield" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n" ++
                "    x = yield lambda: (a if dddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddddddddd else c)\n",
            .wanted = "def f():\n" ++
                "    x = (\n" ++
                "        yield lambda: (\n" ++
                "            a if ddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddd else c\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "def f():\n" ++
                "    x = yield lambda: (a if dddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddd else c)\n",
            .wanted = "def f():\n" ++
                "    x = (\n" ++
                "        yield lambda: (\n" ++
                "            a if ddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddd else c\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "def f():\n" ++
                "    x = yield lambda: (a if dddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddddddddddd else c)\n",
            .wanted = "def f():\n" ++
                "    x = (\n" ++
                "        yield lambda: (\n" ++
                "            a if ddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddd else c\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "def f():\n" ++
                "    x = yield lambda: lambda: lambda: foo(dddddddddddddddddddddddddddd" ++
                "dddddddddddddddddddddddddddddddd)\n",
            .wanted = "def f():\n" ++
                "    x = (\n" ++
                "        yield lambda: (\n" ++
                "            lambda: (\n" ++
                "                lambda: foo(\n" ++
                "                    dddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddd\n" ++
                "                )\n" ++
                "            )\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "def f():\n" ++
                "    x = yield lambda: foo(dddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddddddddddddddddddd)\n",
            .wanted = "def f():\n" ++
                "    x = yield lambda: foo(\n" ++
                "        dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddd\n" ++
                "    )\n",
        },
        .{
            .source = "def f():\n" ++
                "    yield lambda: (a if dddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddddddd else c)\n",
            .wanted = "def f():\n" ++
                "    yield (\n" ++
                "        lambda: a if ddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddd else c\n" ++
                "    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment inside a lambda decides its outer parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (lambda: (foo  # ddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddddddddddddddddd\n" ++
                "))\n",
            .wanted = "x = (\n" ++
                "    lambda: (\n" ++
                "        foo  # ddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddddddddddd\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = (lambda: (foo  # dddddddddddddddddddddddddddddd\n))\n",
            .wanted = "x = lambda: (\n    foo  # dddddddddddddddddddddddddddddd\n)\n",
        },
        .{
            .source = "x = (lambda a=f(b  # c\n): 1)\n",
            .wanted = "x = (\n    lambda a=f(\n        b  # c\n    ): 1\n)\n",
        },
        .{
            .source = "assert lambda: (yield  # c\n)\n",
            .wanted = "assert lambda: (\n    yield  # c\n)\n",
        },
        .{
            .source = "assert lambda: (foo  # c\n)\n",
            .wanted = "assert (\n    lambda: (\n        foo  # c\n    )\n)\n",
        },
        .{
            .source = "if lambda: f(  # c\na): pass\n",
            .wanted = "if lambda: f(  # c\n    a\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a tuple of one lambda keeps its parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (lambda: a,)\n",
        },
        .{
            .source = "x = yield (lambda: a,)\n",
        },
        .{
            .source = "return (lambda: a,)\n",
        },
        .{
            .source = "if (lambda: a,): pass\n",
            .wanted = "if (lambda: a,):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda in a with item keeps its parentheses only with a target" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "with (lambda: a): pass\n",
            .wanted = "with lambda: a:\n    pass\n",
        },
        .{
            .source = "with (lambda: a) as b: pass\n",
            .wanted = "with lambda: a as b:\n    pass\n",
        },
        .{
            .source = "with (lambda: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaa): pass\n",
            .wanted = "with (\n" ++
                "    lambda: (\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaa\n" ++
                "    )\n" ++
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

test "a generator whose element is a lambda keeps its parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (lambda: None for _ in y)\n",
        },
        .{
            .source = "x = (lambda a: a for a in y if a)\n",
        },
        .{
            .source = "x = (lambda: None async for _ in y)\n",
        },
        .{
            .source = "x: int = (lambda: None for _ in y)\n",
        },
        .{
            .source = "def f():\n    return (lambda: None for _ in y)\n",
        },
        .{
            .source = "def f():\n    x = yield (lambda: None for _ in y)\n",
        },
        .{
            .source = "x = ((lambda: None for _ in y))\n",
            .wanted = "x = (lambda: None for _ in y)\n",
        },
        .{
            .source = "x = (lambda: (a for a in y))\n",
            .wanted = "x = lambda: (a for a in y)\n",
        },
        .{
            .source = "x = (lambda: a, b)\n",
        },
        .{
            .source = "x = ((lambda: None) for _ in y)\n",
        },
        .{
            .source = "x = (lambda: lambda: None for _ in y)\n",
        },
        .{
            .source = "for x in (lambda: None for _ in y): pass\n",
            .wanted = "for x in (lambda: None for _ in y):\n    pass\n",
        },
        .{
            .source = "assert a, (lambda: None for _ in y)\n",
        },
        .{
            .source = "x = (not a for a in y)\n",
        },
        .{
            .source = "x = (lambda: None if a else b for _ in y)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

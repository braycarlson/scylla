const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a message is measured from the end of the test it follows" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "assert aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb), lambda b: c if d else e\n",
            .wanted = "assert aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(\n    bbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n), lambda b: c if d else e\n",
        },
        .{
            .source = "assert aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb), (lambda b: c if d else e)\n",
            .wanted = "assert aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(\n    bbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n), lambda b: c if d else e\n",
        },
        .{
            .source = "assert aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb), (c + d)\n",
            .wanted = "assert aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(\n    bbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n), c + d\n",
        },
        .{
            .source = "assert aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb), await_(cccccccccccccccccccc, dddddddddddddddddddd)\n",
            .wanted = "assert aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(\n    bbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n), await_(cccccccccccccccccccc, dddddddddddddd" ++
                "dddddd)\n",
        },
        .{
            .source = "assert aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb), lambda b: cccccccccccccccccccc(dddddddddddddddddddd" ++
                ", eeeeeeeeeeeeeeeeeeee, ffffffffffffffffffff)\n",
            .wanted = "assert aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(\n    bbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n), lambda b: cccccccccccccccccccc(\n    dddddd" ++
                "dddddddddddddd, eeeeeeeeeeeeeeeeeeee, ffffffffffffffffffff\n)\n",
        },
        .{ .source = "assert a(b,), (c + d)\n", .wanted = "assert a(\n    b,\n), c + d\n" },
        .{
            .source = "assert a(b,)(c), dddddddddddddddddddddddddddddddddddddddd + eeeeeeeeeeeee" ++
                "eeeeeeeeeeeeeeeeeeeeeeeeeee\n",
            .wanted = "assert a(\n    b,\n)(c), (\n    dddddddddddddddddddddddddddddddddddddddd " ++
                "+ eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\n)\n",
        },
        .{
            .source = "assert (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb + cccccccccccccccccccc), (d + e)\n",
            .wanted = "assert (\n    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n    + bbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    + cccccccccccccccccccc\n), d + e\n",
        },
        .{
            .source = "assert (lambda aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: \"bbbbbbbbbbbbbb" ++
                "bbbbbb\"), lambda: c() if d() else \"e\"\n",
            .wanted = "assert lambda aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: \"bbbbbbbbbbbbbbb" ++
                "bbbbb\", (\n    lambda: c() if d() else \"e\"\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an iterable is measured from the end of the target it follows" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "for aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb).c in (d + e):\n    pass\n",
            .wanted = "for aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(\n    bbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb\n).c in d + e:\n    pass\n",
        },
        .{
            .source = "for aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa[bbbbbbbbbbbbbbbbbbbb] in (cc" ++
                "cccccccccccccccccc.dddddddddddddddddddd):\n    pass\n",
            .wanted = "for aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa[\n    bbbbbbbbbbbbbbbbbbbb\n" ++
                "] in cccccccccccccccccccc.dddddddddddddddddddd:\n    pass\n",
        },
        .{
            .source = "for aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa[bbbbbbbbbbbbbbbbbbbb] in ccc" ++
                "ccccccccccccccccc.dddddddddddddddddddd(eeeeeeeeeeeeeeeeeeee):\n    pass\n",
            .wanted = "for aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa[\n    bbbbbbbbbbbbbbbbbbbb\n" ++
                "] in cccccccccccccccccccc.dddddddddddddddddddd(eeeeeeeeeeeeeeeeeeee):\n    pass\n",
        },
        .{
            .source = "for (aaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbb,) in (c + d):\n    pass\n",
            .wanted = "for (\n    aaaaaaaaaaaaaaaaaaaa,\n    bbbbbbbbbbbbbbbbbbbb,\n) in c + d:" ++
                "\n    pass\n",
        },
        .{
            .source = "for (aaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbb,) in (lambda c: d[e]):\n " ++
                "   pass\n",
            .wanted = "for (\n    aaaaaaaaaaaaaaaaaaaa,\n    bbbbbbbbbbbbbbbbbbbb,\n) in lambda " ++
                "c: d[e]:\n    pass\n",
        },
        .{
            .source = "for ((a, bbbbbbbbbbbbbbbbbbbb,), c) in lambda c: d if e() else (f):\n    " ++
                "pass\n",
            .wanted = "for (\n    a,\n    bbbbbbbbbbbbbbbbbbbb,\n), c in lambda c: d if e() else" ++
                " (f):\n    pass\n",
        },
        .{
            .source = "for (a, b  # n\n) in (c + d):\n    pass\n",
            .wanted = "for (\n    a,\n    b,  # n\n) in c + d:\n    pass\n",
        },
        .{
            .source = "for a[b] in (lambda cccccccccccccccccccccccccccccccccccccccc: \"ddddddddd" ++
                "ddddddddddddddddddddd\"):\n    pass\n",
            .wanted = "for a[b] in (\n    lambda cccccccccccccccccccccccccccccccccccccccc: \"ddd" ++
                "ddddddddddddddddddddddddddd\"\n):\n    pass\n",
        },
        .{
            .source = "for (a, [b, c]) in (lambda d, e: (ffffffffffffffffffff, ggggggggggggggggg" ++
                "ggggggggggggg()) + h):\n    pass\n",
            .wanted = "for a, [b, c] in (\n    lambda d, e: (ffffffffffffffffffff, ggggggggggggg" ++
                "ggggggggggggggggg()) + h\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a value is measured from the end of the target it follows" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "a[bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccccccccccccccc" ++
                "ccccccccccc] = d or (e - ffffffffffffffffffffffffffffffffffffffff.g - hhhhhhhhh" ++
                "hhhhhhhhhhhhhhhhhhhhh.i)\n",
            .wanted = "a[\n    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccccccccc" ++
                "ccccccccccccccccc\n] = d or (\n    e - ffffffffffffffffffffffffffffffffffffffff" ++
                ".g - hhhhhhhhhhhhhhhhhhhhhhhhhhhhhh.i\n)\n",
        },
        .{
            .source = "a[bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccccccccccccccc" ++
                "ccccccccccc].d = (e or [f, gggggggggggggggggggggggggggggggggggggggg.h, iiiiiiii" ++
                "iiiiiiiiiiiiiiiiiiiiii])\n",
            .wanted = "a[\n    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccccccccc" ++
                "ccccccccccccccccc\n].d = e or [\n    f,\n    gggggggggggggggggggggggggggggggggg" ++
                "gggggg.h,\n    iiiiiiiiiiiiiiiiiiiiiiiiiiiiii,\n]\n",
        },
        .{
            .source = "a(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccccccccccccccc" ++
                "ccccccccccc).d = e(f) or g(h, iiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiii.j, kkkkk" ++
                "kkkkkkkkkkkkkkkkkkkkkkkkk)\n",
            .wanted = "a(\n    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccccccccc" ++
                "ccccccccccccccccc\n).d = e(f) or g(\n    h, iiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiii" ++
                "iiiii.j, kkkkkkkkkkkkkkkkkkkkkkkkkkkkkk\n)\n",
        },
        .{
            .source = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(b).ccccccccccccccccccccccccccccc" ++
                "ccccccccccc = lambda: d(e, (f[gggggggggggggggggggggggggggggggggggggggg]))\n",
            .wanted = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(b).ccccccccccccccccccccccccccccc" ++
                "ccccccccccc = (\n    lambda: d(e, (f[gggggggggggggggggggggggggggggggggggggggg])" ++
                ")\n)\n",
        },
        .{
            .source = "aaaaaaaaaaaaaaaaaaaa[(lambda b, cccccccccccccccccccccccccccccccccccccccc:" ++
                " d())] = lambda f: gggggggggggggggggggg[hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh" ++
                "h | i]\n",
            .wanted = "aaaaaaaaaaaaaaaaaaaa[(lambda b, cccccccccccccccccccccccccccccccccccccccc:" ++
                " d())] = (\n    lambda f: gggggggggggggggggggg[hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh" ++
                "hhhhhhhh | i]\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda body behind await takes a pair once it breaks" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "a(lambda b: await cccccccccccccccccccccccccccccccccccccccc(dddddddddddddd" ++
                "dddddddddddddddddddddddddd, eeeeeeeeeeeeeeeeeeee))\n",
            .wanted = "a(\n    lambda b: (\n        await cccccccccccccccccccccccccccccccccccccc" ++
                "cc(\n            dddddddddddddddddddddddddddddddddddddddd, eeeeeeeeeeeeeeeeeeee" ++
                "\n        )\n    )\n)\n",
        },
        .{
            .source = "a = lambda b: await cccccccccccccccccccccccccccccccccccccccc(dddddddddddd" ++
                "dddddddddddddddddddddddddddd, eeeeeeeeeeeeeeeeeeee)\n",
            .wanted = "a = lambda b: (\n    await cccccccccccccccccccccccccccccccccccccccc(\n   " ++
                "     dddddddddddddddddddddddddddddddddddddddd, eeeeeeeeeeeeeeeeeeee\n    )\n)\n",
        },
        .{ .source = "a = lambda b: await c(d)\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a message is measured from the end of a commented test" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "assert (  # n\nc if a else c), lambda hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh" ++
                "hhhhhhhhhh: \"s\"\n",
            .wanted = "assert (  # n\n    c if a else c\n), lambda hhhhhhhhhhhhhhhhhhhhhhhhhhhhh" ++
                "hhhhhhhhhhhhhhhh: \"s\"\n",
        },
        .{
            .source = "assert (a()  # n\n), lambda c, gggggggggggggggggggg: dddddddddddddddddddd" ++
                "dddddddddddddddddddddddddddddd\n",
            .wanted = "assert (\n    a()  # n\n), lambda c, gggggggggggggggggggg: dddddddddddddd" ++
                "dddddddddddddddddddddddddddddddddddd\n",
        },
        .{
            .source = "assert bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.f(  # n\n), lambda aaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n",
        },
        .{
            .source = "assert ddddddddddddddddddddddddddddddddddddddddddddd.b if c(aaa.bbbbbb) e" ++
                "lse g(), (  # n\n[bbb[e], e.f])\n",
            .wanted = "assert ddddddddddddddddddddddddddddddddddddddddddddd.b if c(aaa.bbbbbb) e" ++
                "lse g(), (  # n\n    [bbb[e], e.f]\n)\n",
        },
        .{
            .source = "assert ([ddd(cccccccccccccccccccc), eeeeee.g(ddd), c.g(  # n\nf, ffffffff" ++
                "ffff)], b), lambda aaaaaa: g()\n",
            .wanted = "assert (\n    [\n        ddd(cccccccccccccccccccc),\n        eeeeee.g(ddd" ++
                "),\n        c.g(  # n\n            f, ffffffffffff\n        ),\n    ],\n    b," ++
                "\n), lambda aaaaaa: g()\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda behind yield keeps the layout of its statement" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n    for x in (yield lambda: ffffff(aaaaaaaaaaaa, bbbbbbbbbbbbbb" ++
                "b)):\n        pass\n",
        },
        .{ .source = "def f():\n    a[b] = yield lambda: ffffff(aaaaaaaaaaaa, bbbbbbbbbbbbbbb)\n" },
        .{
            .source = "def f():\n    a[bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccc" ++
                "ccccccccccccccccccccccccccccccc] = yield lambda: ffffff(aaaaaaaaaaaa, bbbbbbbbb" ++
                "bbbbbb)\n",
            .wanted = "def f():\n    a[\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb," ++
                "\n        ccccccccccccccccccccccccccccccccccccccccc,\n    ] = yield lambda: fff" ++
                "fff(aaaaaaaaaaaa, bbbbbbbbbbbbbbb)\n",
        },
        .{
            .source = "def f():\n    for a[bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccc" ++
                "ccccccccccccccccccccccccccccccccccc] in (yield lambda: d(aaaaaaaaaaaa)):\n     " ++
                "   pass\n",
            .wanted = "def f():\n    for a[\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bb,\n        ccccccccccccccccccccccccccccccccccccccccc,\n    ] in (yield lambda" ++
                ": d(aaaaaaaaaaaa)):\n        pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment in a target keeps the pair its value needs" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "a[\n    # n\n    b\n] = (\n    cccccccccccccccccccccccccccccc\n    if ddd" ++
                "ddd[dddddddddddddddddddd]\n    else hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh" ++
                "hh\n)\n",
        },
        .{
            .source = "a[\n    b,\n] = (\n    cccccccccccccccccccccccccccccc\n    if dddddd[dddd" ++
                "dddddddddddddddd]\n    else hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh\n)\n",
            .wanted = "a[b,] = (\n    cccccccccccccccccccccccccccccc\n    if dddddd[dddddddddddd" ++
                "dddddddd]\n    else hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh\n)\n",
        },
        .{
            .source = "gggggggggggggggggggggggggggggg[\n    # n\n    gggggggggggggggggggg()\n   " ++
                " if aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa[h]\n    else \"bbb\"\n] = ccc" ++
                "ccccccccccccccccccccccccccc if dddddd[dddddddddddddddddddd] else hhhhhhhhhhhhhh" ++
                "hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh\n",
            .wanted = "gggggggggggggggggggggggggggggg[\n    # n\n    gggggggggggggggggggg()\n   " ++
                " if aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa[h]\n    else \"bbb\"\n] = (\n" ++
                "    cccccccccccccccccccccccccccccc\n    if dddddd[dddddddddddddddddddd]\n    el" ++
                "se hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda with an await body behind a broken target is wrapped whole" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "for a[bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccccccccccccc" ++
                "ccccccccccccccccccccc] in (lambda: await d(eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ++
                "eeeeeeeeeeeeee, ffffffffffffffffffffffffffffff)):\n    pass\n",
            .wanted = "for a[\n    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n    ccccccccc" ++
                "cccccccccccccccccccccccccccccccc,\n] in (\n    lambda: (\n        await d(\n   " ++
                "         eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee,\n            fffff" ++
                "fffffffffffffffffffffffff,\n        )\n    )\n):\n    pass\n",
        },
        .{
            .source = "for a[bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccccccccccccc" ++
                "ccccccccccccccccccccc] in (lambda: await d(e)):\n    pass\n",
            .wanted = "for a[\n    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n    ccccccccc" ++
                "cccccccccccccccccccccccccccccccc,\n] in lambda: await d(e):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment behind an opening bracket counts in the width of a lambda" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "a.tttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttt = " ++
                "lambda: (  # n\nb or c)\n",
            .wanted = "a.tttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttt = " ++
                "lambda: (  # n\n    b or c\n)\n",
        },
        .{
            .source = "a.ttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttt =" ++
                " lambda: (  # n\nb or c)\n",
            .wanted = "a.ttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttt =" ++
                " lambda: (  # n\n    b or c\n)\n",
        },
        .{
            .source = "a.ttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttt =" ++
                " lambda: [  # n\nb]\n",
            .wanted = "a.ttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttt =" ++
                " lambda: [  # n\n    b\n]\n",
        },
        .{
            .source = "return lambda ttttttttttttttttttttttttttttttttttttttttttttttttttttttttttt" ++
                "ttttttt: (  # n\nb or c)\n",
            .wanted = "return lambda ttttttttttttttttttttttttttttttttttttttttttttttttttttttttttt" ++
                "ttttttt: (  # n\n    b or c\n)\n",
        },
        .{
            .source = "return lambda ttttttttttttttttttttttttttttttttttttttttttttttttttttttttttt" ++
                "tttttttt: (  # n\nb or c)\n",
            .wanted = "return (\n    lambda tttttttttttttttttttttttttttttttttttttttttttttttttttt" ++
                "ttttttttttttttt: (  # n\n        b or c\n    )\n)\n",
        },
        .{
            .source = "assert lambda ttttttttttttttttttttttttttttttttttttttttttttttttttttttttttt" ++
                "ttttt: b, (  # n\nc)\n",
            .wanted = "assert (\n    lambda tttttttttttttttttttttttttttttttttttttttttttttttttttt" ++
                "tttttttttttt: b\n), (  # n\n    c\n)\n",
        },
        .{
            .source = "assert lambda ttttttttttttttttttttttttttttttttttttttttttttttttttttttttttt" ++
                "ttttttt: b, (  # n\nc)\n",
            .wanted = "assert (\n    lambda tttttttttttttttttttttttttttttttttttttttttttttttttttt" ++
                "tttttttttttttt: b\n), (  # n\n    c\n)\n",
        },
        .{
            .source = "assert tttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttt" ++
                "ttt or b, [  # n\nc]\n",
            .wanted = "assert (\n    ttttttttttttttttttttttttttttttttttttttttttttttttttttttttttt" ++
                "tttttttttt or b\n), [  # n\n    c\n]\n",
        },
        .{
            .source = "assert tttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttt" ++
                "ttttt or b, [  # n\nc]\n",
            .wanted = "assert (\n    ttttttttttttttttttttttttttttttttttttttttttttttttttttttttttt" ++
                "tttttttttttt or b\n), [  # n\n    c\n]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

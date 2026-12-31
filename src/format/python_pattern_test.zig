const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a case pattern keeps at most one redundant pair of parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "match x:\n    case c | ((a, b)) as d:\n        pass\n" },
        .{ .source = "match x:\n    case c | ((a, b)):\n        pass\n" },
        .{ .source = "match x:\n    case c, ((a, b)) as d:\n        pass\n" },
        .{ .source = "match x:\n    case c, ((a, b)):\n        pass\n" },
        .{ .source = "match x:\n    case ((a, b)) as d, c:\n        pass\n" },
        .{ .source = "match x:\n    case [((a, b)) as d]:\n        pass\n" },
        .{
            .source = "match x:\n    case [((a)) as d]:\n        pass\n",
            .wanted = "match x:\n    case [(a) as d]:\n        pass\n",
        },
        .{ .source = "match x:\n    case A(((a, b)) as d):\n        pass\n" },
        .{ .source = "match x:\n    case ((a, b)) | c:\n        pass\n" },
        .{
            .source = "match x:\n    case ((a)) | c:\n        pass\n",
            .wanted = "match x:\n    case (a) | c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((a)) | c as d:\n        pass\n",
            .wanted = "match x:\n    case (a) | c as d:\n        pass\n",
        },
        .{ .source = "match x:\n    case ((a, b)) | c as d:\n        pass\n" },
        .{
            .source = "match x:\n    case (((a, b)) as d):\n        pass\n",
            .wanted = "match x:\n    case ((a, b)) as d:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (((a)) as d) | e:\n        pass\n",
            .wanted = "match x:\n    case ((a) as d) | e:\n        pass\n",
        },
        .{ .source = "match x:\n    case ((a, b)) as d if e:\n        pass\n" },
        .{
            .source = "match x:\n    case (((a))) as d:\n        pass\n",
            .wanted = "match x:\n    case (a) as d:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (((a, b))) as d:\n        pass\n",
            .wanted = "match x:\n    case ((a, b)) as d:\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((a.b)) as d:\n        pass\n",
            .wanted = "match x:\n    case (a.b) as d:\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((\"a\")) as d:\n        pass\n",
            .wanted = "match x:\n    case (\"a\") as d:\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((a | b)) as d:\n        pass\n",
            .wanted = "match x:\n    case (a | b) as d:\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((a as b)) as d:\n        pass\n",
            .wanted = "match x:\n    case (a as b) as d:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (([a])), c:\n        pass\n",
            .wanted = "match x:\n    case (([a]), c):\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((a, b)),:\n        pass\n",
            .wanted = "match x:\n    case (((a, b)),):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (()),:\n        pass\n",
            .wanted = "match x:\n    case ((()),):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (),:\n        pass\n",
            .wanted = "match x:\n    case ((),):\n        pass\n",
        },
        .{ .source = "match x:\n    case () as d:\n        pass\n" },
        .{ .source = "match x:\n    case (()) as d:\n        pass\n" },
        .{ .source = "match x:\n    case (()) | d:\n        pass\n" },
        .{ .source = "match x:\n    case {\"a\": ((a, b)) as d}:\n        pass\n" },
        .{
            .source = "match x:\n    case (a, (b)),c:\n        pass\n",
            .wanted = "match x:\n    case (a, (b)), c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a), (b):\n        pass\n",
            .wanted = "match x:\n    case ((a), (b)):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a), (b) as d:\n        pass\n",
            .wanted = "match x:\n    case ((a), (b) as d):\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((a) as d), c:\n        pass\n",
            .wanted = "match x:\n    case (((a) as d), c):\n        pass\n",
        },
        .{ .source = "match x:\n    case (a) | b, c:\n        pass\n" },
        .{
            .source = "match x:\n    case (a)|(b):\n        pass\n",
            .wanted = "match x:\n    case (a) | (b):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a | (b)):\n        pass\n",
            .wanted = "match x:\n    case a | (b):\n        pass\n",
        },
        .{ .source = "match x:\n    case (str() | int()) as y:\n        pass\n" },
        .{ .source = "match x:\n    case (\"a\" | \"b\") as y if y:\n        pass\n" },
        .{
            .source = "match x:\n    case b,:\n        pass\n",
            .wanted = "match x:\n    case (b,):\n        pass\n",
        },
        .{
            .source = "match x:\n    case [b],:\n        pass\n",
            .wanted = "match x:\n    case ([b],):\n        pass\n",
        },
        .{
            .source = "match x:\n    case [a],:\n        pass\n",
            .wanted = "match x:\n    case ([a],):\n        pass\n",
        },
        .{
            .source = "match x:\n    case A(b),:\n        pass\n",
            .wanted = "match x:\n    case (A(b),):\n        pass\n",
        },
        .{
            .source = "match x:\n    case {},:\n        pass\n",
            .wanted = "match x:\n    case ({},):\n        pass\n",
        },
        .{
            .source = "match x:\n    case *a,:\n        pass\n",
            .wanted = "match x:\n    case (*a,):\n        pass\n",
        },
        .{
            .source = "match x:\n    case a as b,:\n        pass\n",
            .wanted = "match x:\n    case (a as b,):\n        pass\n",
        },
        .{
            .source = "match x:\n    case a | b,:\n        pass\n",
            .wanted = "match x:\n    case (a | b,):\n        pass\n",
        },
        .{
            .source = "match x:\n    case [],:\n        pass\n",
            .wanted = "match x:\n    case ([],):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a, b),:\n        pass\n",
            .wanted = "match x:\n    case ((a, b),):\n        pass\n",
        },
        .{
            .source = "match x:\n    case [a, b],:\n        pass\n",
            .wanted = "match x:\n    case ([a, b],):\n        pass\n",
        },
        .{
            .source = "match x:\n    case {\"a\": b},:\n        pass\n",
            .wanted = "match x:\n    case ({\"a\": b},):\n        pass\n",
        },
        .{
            .source = "match x:\n    case a.b,:\n        pass\n",
            .wanted = "match x:\n    case (a.b,):\n        pass\n",
        },
        .{
            .source = "match x:\n    case \"a\",:\n        pass\n",
            .wanted = "match x:\n    case (\"a\",):\n        pass\n",
        },
        .{
            .source = "match x:\n    case -1,:\n        pass\n",
            .wanted = "match x:\n    case (-1,):\n        pass\n",
        },
        .{
            .source = "match x:\n    case 1,:\n        pass\n",
            .wanted = "match x:\n    case (1,):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a | b),:\n        pass\n",
            .wanted = "match x:\n    case ((a | b),):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a) as b,:\n        pass\n",
            .wanted = "match x:\n    case ((a) as b,):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a) | b,:\n        pass\n",
            .wanted = "match x:\n    case ((a) | b,):\n        pass\n",
        },
        .{ .source = "match x:\n    case (a, b):\n        pass\n" },
        .{ .source = "match x:\n    case (a, b), c:\n        pass\n" },
        .{ .source = "match x:\n    case [a, b], c:\n        pass\n" },
        .{ .source = "match x:\n    case c, (a, b):\n        pass\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented alternative of a case pattern keeps its comment with its operand" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "match x:\n    case (\n        \"a\" |  # first\n        \"b\" |  # second" ++
                "\n        \"c\"\n    ):\n        pass\n",
            .wanted = "match x:\n    case (\n        \"a\"  # first\n        | \"b\"  # second\n" ++
                "        | \"c\"\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n        \"a\" |\n        # own\n        \"b\"\n    " ++
                "):\n        pass\n",
            .wanted = "match x:\n    case (\n        \"a\"\n        # own\n        | \"b\"\n    " ++
                "):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n        \"a\"  # first\n        |\n        \"b\"\n " ++
                "   ):\n        pass\n",
            .wanted = "match x:\n    case (\n        \"a\"  # first\n        | \"b\"\n    ):\n  " ++
                "      pass\n",
        },
        .{
            .source = "match x:\n    case (\n        \"a\" |  # first\n        # own\n        \"" ++
                "b\"\n    ):\n        pass\n",
            .wanted = "match x:\n    case (\n        \"a\"  # first\n        # own\n        | \"" ++
                "b\"\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n        \"a\"\n        # own\n        | \"b\"\n    " ++
                "):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n        A(1) |  # first\n        B(2)\n    ):\n    " ++
                "    pass\n",
            .wanted = "match x:\n    case (\n        A(1)  # first\n        | B(2)\n    ):\n    " ++
                "    pass\n",
        },
        .{
            .source = "match x:\n    case [\n        \"a\" |  # first\n        \"b\",\n        c" ++
                ",\n    ]:\n        pass\n",
            .wanted = "match x:\n    case [\n        \"a\"  # first\n        | \"b\",\n        c" ++
                ",\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [\n        \"a\" |\n        # own\n        \"b\",\n   " ++
                "     c,\n    ]:\n        pass\n",
            .wanted = "match x:\n    case [\n        \"a\"\n        # own\n        | \"b\",\n   " ++
                "     c,\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n        (\"a\" | \"d\") |  # first\n        (\"b\")" ++
                "\n    ):\n        pass\n",
            .wanted = "match x:\n    case (\n        \"a\" | \"d\"  # first\n    ) | (\"b\"):\n " ++
                "       pass\n",
        },
        .{
            .source = "match x:\n    case (\n        \"a\" |  # first\n        \"b\"\n    ) as z" ++
                ":\n        pass\n",
            .wanted = "match x:\n    case (\n        \"a\"  # first\n        | \"b\"\n    ) as z" ++
                ":\n        pass\n",
        },
        .{
            .source = "match x:\n    case A(1,  # c\n        2) | 1:\n        pass\n",
            .wanted = "match x:\n    case (\n        A(\n            1,  # c\n            2,\n  " ++
                "      )\n        | 1\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case A(1,  # c\n        2) | [1]:\n        pass\n",
            .wanted = "match x:\n    case A(\n        1,  # c\n        2,\n    ) | [1]:\n       " ++
                " pass\n",
        },
        .{
            .source = "match x:\n    case A(1,  # c\n        2) | B(3):\n        pass\n",
            .wanted = "match x:\n    case A(\n        1,  # c\n        2,\n    ) | B(3):\n      " ++
                "  pass\n",
        },
        .{
            .source = "match x:\n    case [1,  # c\n        2] | 1:\n        pass\n",
            .wanted = "match x:\n    case [\n        1,  # c\n        2,\n    ] | 1:\n        pa" ++
                "ss\n",
        },
        .{
            .source = "match x:\n    case aaa.A(1111111111111111111111111111111111111, 222222222" ++
                "222222222222222222222222222222) | None:\n        pass\n",
            .wanted = "match x:\n    case (\n        aaa.A(\n            11111111111111111111111" ++
                "11111111111111,\n            222222222222222222222222222222222222222,\n        " ++
                ")\n        | None\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n        (\"a\") |  # first\n        # own\n        " ++
                "\"b\"\n    ):\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            \"a\"  # first\n        )\n " ++
                "       # own\n        | \"b\"\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n        (\"a\")  # zero\n        |  # first\n      " ++
                "  # own\n        \"b\"\n    ):\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            \"a\"  # zero  # first\n    " ++
                "    )\n        # own\n        | \"b\"\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n        \"a\" |\n        # own\n        # two\n    " ++
                "    (\"b\")\n    ):\n        pass\n",
            .wanted = "match x:\n    case (\n        \"a\"\n        # own\n        # two\n      " ++
                "  | (\"b\")\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n        \"a\" |  # first\n        # own\n        ( " ++
                " # in\n        \"b\")\n    ):\n        pass\n",
            .wanted = "match x:\n    case (\n        \"a\"  # first\n        # own\n        # in" ++
                "\n        | (\"b\")\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case [\n        \"a\" |  # first\n        # own\n        \"" ++
                "b\" | \"c\",\n        d]:\n        pass\n",
            .wanted = "match x:\n    case [\n        \"a\"  # first\n        # own\n        | \"" ++
                "b\"\n        | \"c\",\n        d,\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [c | (  # n\na)]:\n        pass\n",
            .wanted = "match x:\n    case [\n        c\n        # n\n        | (a)\n    ]:\n    " ++
                "    pass\n",
        },
        .{
            .source = "match x:\n    case A(c | (  # n\na)):\n        pass\n",
            .wanted = "match x:\n    case A(\n        c\n        # n\n        | (a)\n    ):\n   " ++
                "     pass\n",
        },
        .{
            .source = "match x:\n    case (c | (  # n\na)) as d:\n        pass\n",
            .wanted = "match x:\n    case (\n        c\n        # n\n        | (a)\n    ) as d:" ++
                "\n        pass\n",
        },
        .{
            .source = "match x:\n    case c | (  # n\na):\n        pass\n",
            .wanted = "match x:\n    case (\n        c\n        # n\n        | (a)\n    ):\n    " ++
                "    pass\n",
        },
        .{
            .source = "match x:\n    case c | (\n# n\na):\n        pass\n",
            .wanted = "match x:\n    case (\n        c\n        # n\n        | (a)\n    ):\n    " ++
                "    pass\n",
        },
        .{
            .source = "match x:\n    case c | (  # n\na) | d:\n        pass\n",
            .wanted = "match x:\n    case (\n        c\n        # n\n        | (a)\n        | d" ++
                "\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case c | (  # n\na  # m\n):\n        pass\n",
            .wanted = "match x:\n    case (\n        c\n        # n\n        | (\n            a " ++
                " # m\n        )\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case c | (  # n\na), d:\n        pass\n",
            .wanted = "match x:\n    case (\n        c\n        # n\n        | (a),\n        d," ++
                "\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case d, c | (\n# n\na):\n        pass\n",
            .wanted = "match x:\n    case (\n        d,\n        c\n        # n\n        | (a)," ++
                "\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case c | (  # n\na) as d:\n        pass\n",
            .wanted = "match x:\n    case (\n        c\n        # n\n        | (a) as d\n    ):" ++
                "\n        pass\n",
        },
        .{
            .source = "match x:\n    case {\"a\": c | (  # n\nb)}:\n        pass\n",
            .wanted = "match x:\n    case {\n        \"a\": c\n        # n\n        | (b)\n    }" ++
                ":\n        pass\n",
        },
        .{
            .source = "match x:\n    case A(b=c | (  # n\na)):\n        pass\n",
            .wanted = "match x:\n    case A(\n        b=c\n        # n\n        | (a)\n    ):\n " ++
                "       pass\n",
        },
        .{
            .source = "match x:\n    case c | (  # n\n[a]):\n        pass\n",
            .wanted = "match x:\n    case (\n        c\n        # n\n        | ([a])\n    ):\n  " ++
                "      pass\n",
        },
        .{
            .source = "match x:\n    case c | (  # n\n# m\na):\n        pass\n",
            .wanted = "match x:\n    case (\n        c\n        # n\n        # m\n        | (a)" ++
                "\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case c | (([a]  # n\n)):\n        pass\n",
            .wanted = "match x:\n    case c | (\n        [a]  # n\n    ):\n        pass\n",
        },
        .{ .source = "match x:\n    case (a) as c:\n        pass\n" },
        .{ .source = "match x:\n    case ([a]) as c:\n        pass\n" },
        .{ .source = "match x:\n    case (a.b) as c:\n        pass\n" },
        .{ .source = "match x:\n    case ((a, b)) as c:\n        pass\n" },
        .{ .source = "match x:\n    case (a) as b if c:\n        pass\n" },
        .{ .source = "match x:\n    case (a) as b, c:\n        pass\n" },
        .{ .source = "match x:\n    case (a) | b as c:\n        pass\n" },
        .{
            .source = "match x:\n    case ((a | b)) as c:\n        pass\n",
            .wanted = "match x:\n    case (a | b) as c:\n        pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented case pattern takes the parentheses its layout needs" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "match x:\n    case c, (a  # n\n):\n        pass\n",
            .wanted = "match x:\n    case c, (\n        a  # n\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case c, (  # n\na):\n        pass\n",
            .wanted = "match x:\n    case c, (  # n\n        a\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case c, (a  # n\n) | d:\n        pass\n",
            .wanted = "match x:\n    case c, (\n        a  # n\n    ) | d:\n        pass\n",
        },
        .{
            .source = "match x:\n    case c, (  # n\na) | d:\n        pass\n",
            .wanted = "match x:\n    case c, (  # n\n        a\n    ) | d:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a  # n\n) | d, c:\n        pass\n",
            .wanted = "match x:\n    case (\n        a  # n\n    ) | d, c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (  # n\na) | d, c:\n        pass\n",
            .wanted = "match x:\n    case (  # n\n        a\n    ) | d, c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a  # n\n) as d, c:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            a  # n\n        )\n        a" ++
                "s d,\n        c,\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case c, [a,  # n\n b]:\n        pass\n",
            .wanted = "match x:\n    case c, [\n        a,  # n\n        b,\n    ]:\n        pas" ++
                "s\n",
        },
        .{
            .source = "match x:\n    case c, (a, # n\n b):\n        pass\n",
            .wanted = "match x:\n    case c, (\n        a,  # n\n        b,\n    ):\n        pas" ++
                "s\n",
        },
        .{
            .source = "match x:\n    case c, A(b  # n\n):\n        pass\n",
            .wanted = "match x:\n    case c, A(\n        b  # n\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case c, {\"a\": b  # n\n}:\n        pass\n",
            .wanted = "match x:\n    case c, {\n        \"a\": b  # n\n    }:\n        pass\n",
        },
        .{
            .source = "match x:\n    case c, d | (a  # n\n):\n        pass\n",
            .wanted = "match x:\n    case c, d | (\n        a  # n\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case c, d | (  # n\na):\n        pass\n",
            .wanted = "match x:\n    case (\n        c,\n        d\n        # n\n        | (a)," ++
                "\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a  # n\n | b), c:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            a  # n\n            | b\n   " ++
                "     ),\n        c,\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a | b  # n\n), c:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            a | b  # n\n        ),\n    " ++
                "    c,\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n# n\na) | b, c:\n        pass\n",
            .wanted = "match x:\n    case (\n        # n\n        a\n    ) | b, c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case c, (\n# n\na) | b:\n        pass\n",
            .wanted = "match x:\n    case c, (\n        # n\n        a\n    ) | b:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a  # n\n),:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            a  # n\n        ),\n    ):\n" ++
                "        pass\n",
        },
        .{
            .source = "match x:\n    case (  # n\na),:\n        pass\n",
            .wanted = "match x:\n    case (  # n\n        (a),\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (  # n\n(a)),:\n        pass\n",
            .wanted = "match x:\n    case (  # n\n        (a),\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (([a])  # n\n),:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            [a]  # n\n        ),\n    ):" ++
                "\n        pass\n",
        },
        .{
            .source = "match x:\n    case (  # n\n[a]), c:\n        pass\n",
            .wanted = "match x:\n    case (  # n\n        ([a]),\n        c,\n    ):\n        pa" ++
                "ss\n",
        },
        .{
            .source = "match x:\n    case (  # n\na, b), c:\n        pass\n",
            .wanted = "match x:\n    case (  # n\n        a,\n        b,\n    ), c:\n        pas" ++
                "s\n",
        },
        .{
            .source = "match x:\n    case (  # n\na, b),:\n        pass\n",
            .wanted = "match x:\n    case (\n        (  # n\n            a,\n            b,\n   " ++
                "     ),\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((  # n\na, b)), c:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            (  # n\n                a,\n" ++
                "                b,\n            )\n        ),\n        c,\n    ):\n        pass" ++
                "\n",
        },
        .{
            .source = "match x:\n    case (a), c:\n        pass\n",
            .wanted = "match x:\n    case ((a), c):\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([a]), c:\n        pass\n",
            .wanted = "match x:\n    case (([a]), c):\n        pass\n",
        },
        .{
            .source = "match x:\n    case [([a]  # n\n) as c, d]:\n        pass\n",
            .wanted = "match x:\n    case [\n        (\n            [a]  # n\n        )\n       " ++
                " as c,\n        d,\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case A(([a]  # n\n) as c):\n        pass\n",
            .wanted = "match x:\n    case A(\n        (\n            [a]  # n\n        )\n      " ++
                "  as c\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([a]  # n\n) as c, d:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            [a]  # n\n        )\n       " ++
                " as c,\n        d,\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case d, ([a]  # n\n) as c:\n        pass\n",
            .wanted = "match x:\n    case (\n        d,\n        (\n            [a]  # n\n      " ++
                "  )\n        as c,\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (([a]  # n\n) as c) | d:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            [a]  # n\n        )\n       " ++
                " as c\n    ) | d:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (([a]  # n\n) as c):\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            [a]  # n\n        )\n       " ++
                " as c\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (([a]  # n\n) as c  # m\n):\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            [a]  # n\n        )\n       " ++
                " as c  # m\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([a]  # n\n) as c if d:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            [a]  # n\n        )\n       " ++
                " as c\n    ) if d:\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([a]  # n\n) | d as c:\n        pass\n",
            .wanted = "match x:\n    case (\n        [a]  # n\n    ) | d as c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case d | ([a]  # n\n) as c:\n        pass\n",
            .wanted = "match x:\n    case d | (\n        [a]  # n\n    ) as c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a | b  # n\n):\n        pass\n",
            .wanted = "match x:\n    case (\n        a | b  # n\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a as b  # n\n):\n        pass\n",
            .wanted = "match x:\n    case (\n        a as b  # n\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a as b  # n\n) if c:\n        pass\n",
            .wanted = "match x:\n    case (\n        a as b  # n\n    ) if c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a | b  # n\n) if c:\n        pass\n",
            .wanted = "match x:\n    case (\n        a | b  # n\n    ) if c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a  # n\n) if c:\n        pass\n",
            .wanted = "match x:\n    case (\n        a  # n\n    ) if c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((a, b)  # n\n):\n        pass\n",
            .wanted = "match x:\n    case (a, b):  # n\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((a, b)  # n\n) if c:\n        pass\n",
            .wanted = "match x:\n    case (a, b) if c:  # n\n        pass\n",
        },
        .{
            .source = "match x:\n    case ({\"a\": b}  # n\n):\n        pass\n",
            .wanted = "match x:\n    case {\"a\": b}:  # n\n        pass\n",
        },
        .{
            .source = "match x:\n    case (A(b)  # n\n) if c:  # m\n        pass\n",
            .wanted = "match x:\n    case A(b) if c:  # n  # m\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([a]  # n\n):  # m\n        pass\n",
            .wanted = "match x:\n    case [a]:  # n  # m\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([a]  # n\n):\n        # own\n        pass\n",
            .wanted = "match x:\n    case [a]:  # n\n        # own\n        pass\n",
        },
        .{
            .source = "match x:\n    case (*a, b  # n\n):\n        pass\n",
            .wanted = "match x:\n    case (\n        *a,\n        b,  # n\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a, b  # n\n):\n        pass\n",
            .wanted = "match x:\n    case (\n        a,\n        b,  # n\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a, b,  # n\n):\n        pass\n",
            .wanted = "match x:\n    case (\n        a,\n        b,  # n\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([a, b,]  # n\n):\n        pass\n",
            .wanted = "match x:\n    case [\n        a,\n        b,\n    ]:  # n\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccc]  # n\n):\n        pass\n",
            .wanted = "match x:\n    case [\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n     " ++
                "   bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n        ccccccccccccccc,\n    ]:  #" ++
                " n\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb]  # n\n) if ccccccccccccccc:\n        pass\n",
            .wanted = "match x:\n    case [\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n     " ++
                "   bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n    ] if ccccccccccccccc:  # n\n        " ++
                "pass\n",
        },
        .{
            .source = "match x:\n    case ([aaaaaaaaaaaaaaaaaaaaaaaa]  # n\n) if f(ccccccccccccc" ++
                "cccccccccccccccccccccccc, ddddddddddddddddddddddddddddd):\n        pass\n",
            .wanted = "match x:\n    case [aaaaaaaaaaaaaaaaaaaaaaaa] if f(  # n\n        ccccccc" ++
                "cccccccccccccccccccccccccccccc, ddddddddddddddddddddddddddddd\n    ):\n        " ++
                "pass\n",
        },
        .{
            .source = "match x:\n    case ([a]  # n\n) if f(c,):\n        pass\n",
            .wanted = "match x:\n    case [a] if f(  # n\n        c,\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([  # o\na]  # n\n):\n        pass\n",
            .wanted = "match x:\n    case [  # o\n        a\n    ]:  # n\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([a  # o\n]  # n\n):\n        pass\n",
            .wanted = "match x:\n    case [\n        a  # o\n    ]:  # n\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([a]  # n\n) if (  # g\n c):\n        pass\n",
            .wanted = "match x:\n    case [a] if (  # n  # g\n        c\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([a]  # n\n) if (c  # g\n):\n        pass\n",
            .wanted = "match x:\n    case [a] if (  # n\n        c  # g\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([a]  # n\n) if (c # g\n + d):\n        pass\n",
            .wanted = "match x:\n    case [a] if (  # n\n        c  # g\n        + d\n    ):\n  " ++
                "      pass\n",
        },
        .{
            .source = "match x:\n    case {\"a\": ([a]  # n\n)}:\n        pass\n",
            .wanted = "match x:\n    case {\n        \"a\": (\n            [a]  # n\n        )\n" ++
                "    }:\n        pass\n",
        },
        .{
            .source = "match x:\n    case {\"a\": ([a]  # n\n) as c}:\n        pass\n",
            .wanted = "match x:\n    case {\n        \"a\": (\n            [a]  # n\n        )\n" ++
                "        as c\n    }:\n        pass\n",
        },
        .{
            .source = "match x:\n    case A(b=([a]  # n\n) as c):\n        pass\n",
            .wanted = "match x:\n    case A(\n        b=(\n            [a]  # n\n        )\n    " ++
                "    as c\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (  # o\n[a]) if c:\n        pass\n",
            .wanted = "match x:\n    case (  # o\n        [a]\n    ) if c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n# o\n[a]  # n\n):\n        pass\n",
            .wanted = "match x:\n    case (\n        # o\n        [a]  # n\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\"a\"  # n\n\"b\"):\n        pass\n",
            .wanted = "match x:\n    case (\n        \"a\"  # n\n        \"b\"\n    ):\n        " ++
                "pass\n",
        },
        .{
            .source = "match x:\n    case (\"a\" \"b\"  # n\n) as c:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            \"ab\"  # n\n        )\n    " ++
                "    as c\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a.b  # n\n) as c:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            a.b  # n\n        )\n       " ++
                " as c\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (-1  # n\n) as c, d:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            -1  # n\n        )\n        " ++
                "as c,\n        d,\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a  # n\n) as c, (b  # m\n) as d:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            a  # n\n        )\n        a" ++
                "s c,\n        (\n            b  # m\n        )\n        as d,\n    ):\n        " ++
                "pass\n",
        },
        .{
            .source = "match x:\n    case (  # n\n# m\na), c:\n        pass\n",
            .wanted = "match x:\n    case (  # n\n        (\n            # m\n            a\n   " ++
                "     ),\n        c,\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (  # n\na  # o\n), c:\n        pass\n",
            .wanted = "match x:\n    case (  # n\n        (\n            a  # o\n        ),\n   " ++
                "     c,\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n# n\na), c:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            # n\n            a\n        " ++
                "),\n        c,\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (  # n\na | b), c:\n        pass\n",
            .wanted = "match x:\n    case (  # n\n        (a | b),\n        c,\n    ):\n        " ++
                "pass\n",
        },
        .{
            .source = "match x:\n    case (  # n\na) as d, c:\n        pass\n",
            .wanted = "match x:\n    case (  # n\n        a\n    ) as d, c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((  # n\na)), c:\n        pass\n",
            .wanted = "match x:\n    case (\n        (  # n\n            a\n        ),\n        " ++
                "c,\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a, b  # n\n), c:\n        pass\n",
            .wanted = "match x:\n    case (\n        a,\n        b,  # n\n    ), c:\n        pas" ++
                "s\n",
        },
        .{
            .source = "match x:\n    case (a, b,  # n\n), c:\n        pass\n",
            .wanted = "match x:\n    case (\n        a,\n        b,  # n\n    ), c:\n        pas" ++
                "s\n",
        },
        .{
            .source = "match x:\n    case ((a, b)  # n\n), c:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            (a, b)  # n\n        ),\n   " ++
                "     c,\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case d, (a  # n\n | b):\n        pass\n",
            .wanted = "match x:\n    case d, (\n        a  # n\n        | b\n    ):\n        pas" ++
                "s\n",
        },
        .{
            .source = "match x:\n    case d, [a,  # n\n b]:\n        pass\n",
            .wanted = "match x:\n    case d, [\n        a,  # n\n        b,\n    ]:\n        pas" ++
                "s\n",
        },
        .{
            .source = "match x:\n    case [a,  # n\n b], d:\n        pass\n",
            .wanted = "match x:\n    case [\n        a,  # n\n        b,\n    ], d:\n        pas" ++
                "s\n",
        },
        .{
            .source = "match x:\n    case (a, # n\n b), d:\n        pass\n",
            .wanted = "match x:\n    case (\n        a,  # n\n        b,\n    ), d:\n        pas" ++
                "s\n",
        },
        .{
            .source = "match x:\n    case d, (a, # n\n b):\n        pass\n",
            .wanted = "match x:\n    case d, (\n        a,  # n\n        b,\n    ):\n        pas" ++
                "s\n",
        },
        .{
            .source = "match x:\n    case d, A(b  # n\n):\n        pass\n",
            .wanted = "match x:\n    case d, A(\n        b  # n\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case A(b  # n\n), d:\n        pass\n",
            .wanted = "match x:\n    case A(\n        b  # n\n    ), d:\n        pass\n",
        },
        .{
            .source = "match x:\n    case d, (A(b  # n\n)):\n        pass\n",
            .wanted = "match x:\n    case d, (\n        A(\n            b  # n\n        )\n    )" ++
                ":\n        pass\n",
        },
        .{
            .source = "match x:\n    case d, ([a, # n\n b]):\n        pass\n",
            .wanted = "match x:\n    case d, (\n        [\n            a,  # n\n            b,\n" ++
                "        ]\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case d, (a  # n\n | b) as c:\n        pass\n",
            .wanted = "match x:\n    case d, (\n        a  # n\n        | b\n    ) as c:\n      " ++
                "  pass\n",
        },
        .{
            .source = "match x:\n    case d | ([a, # n\n b]), c:\n        pass\n",
            .wanted = "match x:\n    case d | (\n        [\n            a,  # n\n            b," ++
                "\n        ]\n    ), c:\n        pass\n",
        },
        .{ .source = "match x:\n    case ((a, b)) as c:\n        pass\n" },
        .{
            .source = "match x:\n    case ((a, b)), c:\n        pass\n",
            .wanted = "match x:\n    case (((a, b)), c):\n        pass\n",
        },
        .{ .source = "match x:\n    case c, ((a, b)):\n        pass\n" },
        .{ .source = "match x:\n    case ((a, b)) | c:\n        pass\n" },
        .{ .source = "match x:\n    case [((a, b))]:\n        pass\n" },
        .{ .source = "match x:\n    case A(((a, b))):\n        pass\n" },
        .{
            .source = "match x:\n    case (((a, b))):\n        pass\n",
            .wanted = "match x:\n    case (a, b):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (([a])) as c:\n        pass\n",
            .wanted = "match x:\n    case ([a]) as c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((a)) as c:\n        pass\n",
            .wanted = "match x:\n    case (a) as c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((a)), c:\n        pass\n",
            .wanted = "match x:\n    case ((a), c):\n        pass\n",
        },
        .{
            .source = "match x:\n    case [((a))]:\n        pass\n",
            .wanted = "match x:\n    case [(a)]:\n        pass\n",
        },
        .{ .source = "match x:\n    case A((a)):\n        pass\n" },
        .{
            .source = "match x:\n    case A(((a))):\n        pass\n",
            .wanted = "match x:\n    case A((a)):\n        pass\n",
        },
        .{
            .source = "match x:\n    case A(b=((a))):\n        pass\n",
            .wanted = "match x:\n    case A(b=(a)):\n        pass\n",
        },
        .{
            .source = "match x:\n    case {\"a\": ((a))}:\n        pass\n",
            .wanted = "match x:\n    case {\"a\": (a)}:\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((A(b))) | c:\n        pass\n",
            .wanted = "match x:\n    case (A(b)) | c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a):\n        pass\n",
            .wanted = "match x:\n    case a:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a | b):\n        pass\n",
            .wanted = "match x:\n    case a | b:\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((a | b)) | c:\n        pass\n",
            .wanted = "match x:\n    case (a | b) | c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a | b), c:\n        pass\n",
            .wanted = "match x:\n    case ((a | b), c):\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((a | b) as c), d:\n        pass\n",
            .wanted = "match x:\n    case (((a | b) as c), d):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (((a, b)) as c):\n        pass\n",
            .wanted = "match x:\n    case ((a, b)) as c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (((a, b)) as c) if d:\n        pass\n",
            .wanted = "match x:\n    case ((a, b)) as c if d:\n        pass\n",
        },
        .{ .source = "match x:\n    case ((a, b)) as c if d:\n        pass\n" },
        .{ .source = "match x:\n    case ((a, b),):\n        pass\n" },
        .{ .source = "match x:\n    case (((a, b)),):\n        pass\n" },
        .{
            .source = "match x:\n    case ((a, b)),:\n        pass\n",
            .wanted = "match x:\n    case (((a, b)),):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a),:\n        pass\n",
            .wanted = "match x:\n    case ((a),):\n        pass\n",
        },
        .{ .source = "match x:\n    case ((a),):\n        pass\n" },
        .{
            .source = "match x:\n    case (),:\n        pass\n",
            .wanted = "match x:\n    case ((),):\n        pass\n",
        },
        .{ .source = "match x:\n    case ((), a):\n        pass\n" },
        .{
            .source = "match x:\n    case (()), a:\n        pass\n",
            .wanted = "match x:\n    case ((()), a):\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((a, b  # n\n)) as c:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            a,\n            b,  # n\n   " ++
                "     )\n    ) as c:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (((a, b  # n\n))):\n        pass\n",
            .wanted = "match x:\n    case (\n        a,\n        b,  # n\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case [((a, b  # n\n))]:\n        pass\n",
            .wanted = "match x:\n    case [\n        (\n            (\n                a,\n     " ++
                "           b,  # n\n            )\n        )\n    ]:\n        pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment beside a grouped case pattern moves inside its parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "match x:\n    case [\n        # lead\n        (1 | 2),\n        a,\n    ]" ++
                ":\n        pass\n",
            .wanted = "match x:\n    case [\n        (\n            # lead\n            1 | 2\n " ++
                "       ),\n        a,\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [  # open\n        (1 | 2),\n        a,\n    ]:\n     " ++
                "   pass\n",
        },
        .{
            .source = "match x:\n    case [a,  # behind a\n        (1 | 2)]:\n        pass\n",
            .wanted = "match x:\n    case [\n        a,  # behind a\n        (1 | 2),\n    ]:\n " ++
                "       pass\n",
        },
        .{
            .source = "match x:\n    case [a,\n        # one\n        # two\n        (1 | 2),  #" ++
                " three\n        # four\n        b]:\n        pass\n",
            .wanted = "match x:\n    case [\n        a,\n        (\n            # one\n         " ++
                "   # two\n            1 | 2  # three\n        ),\n        # four\n        b,\n " ++
                "   ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [a, (1 | 2)  # three\n        , b]:\n        pass\n",
            .wanted = "match x:\n    case [\n        a,\n        (\n            1 | 2  # three\n" ++
                "        ),\n        b,\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [a, (1 | 2)\n        # three\n        , b]:\n        p" ++
                "ass\n",
            .wanted = "match x:\n    case [\n        a,\n        (1 | 2),\n        # three\n    " ++
                "    b,\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [a, (1 | 2),\n        # three\n        ]:\n        pas" ++
                "s\n",
            .wanted = "match x:\n    case [\n        a,\n        (\n            1 | 2\n         " ++
                "   # three\n        ),\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [(a),  # c\n        (b)]:\n        pass\n",
            .wanted = "match x:\n    case [\n        (\n            a  # c\n        ),\n        " ++
                "(b),\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [((a, b)),  # c\n        (b)]:\n        pass\n",
            .wanted = "match x:\n    case [\n        (\n            (a, b)  # c\n        ),\n   " ++
                "     (b),\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [([a, b]),  # c\n        (b)]:\n        pass\n",
            .wanted = "match x:\n    case [\n        (\n            [a, b]  # c\n        ),\n   " ++
                "     (b),\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [(a, b),  # c\n        (b)]:\n        pass\n",
            .wanted = "match x:\n    case [\n        (a, b),  # c\n        (b),\n    ]:\n       " ++
                " pass\n",
        },
        .{
            .source = "match x:\n    case [(  # d\n        a),  # c\n        (b)]:\n        pass\n",
            .wanted = "match x:\n    case [\n        (  # d\n            a  # c\n        ),\n   " ++
                "     (b),\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [(a  # d\n        ),  # c\n        (b)]:\n        pass\n",
            .wanted = "match x:\n    case [\n        (\n            a  # d  # c\n        ),\n   " ++
                "     (b),\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [(a\n        # d\n        ),  # c\n        (b)]:\n    " ++
                "    pass\n",
            .wanted = "match x:\n    case [\n        (\n            a\n            # d\n        " ++
                "    # c\n        ),\n        (b),\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case {\"k\": (a),\n        # c\n        \"m\": (b)}:\n     " ++
                "   pass\n",
            .wanted = "match x:\n    case {\n        \"k\": (a),\n        # c\n        \"m\": (b" ++
                "),\n    }:\n        pass\n",
        },
        .{
            .source = "match x:\n    case {\"k\": (a),\n        # c\n        **rest}:\n        p" ++
                "ass\n",
            .wanted = "match x:\n    case {\n        \"k\": (a),\n        # c\n        **rest,\n" ++
                "    }:\n        pass\n",
        },
        .{
            .source = "match x:\n    case Point(1,\n        # c\n        (2)):\n        pass\n",
            .wanted = "match x:\n    case Point(\n        1,\n        (\n            # c\n      " ++
                "      2\n        ),\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case Point(x=1,\n        # c\n        y=(2)):\n        pass\n",
            .wanted = "match x:\n    case Point(\n        x=1,\n        # c\n        y=(2),\n   " ++
                " ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case Point((1),\n        # c\n        y=(2)):\n        pass\n",
            .wanted = "match x:\n    case Point(\n        (1),\n        # c\n        y=(2),\n   " ++
                " ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((a),  # c\n        (b)):\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            a  # c\n        ),\n        " ++
                "(b),\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((a),  # c\n        (b),  # d\n        ):\n        pas" ++
                "s\n",
            .wanted = "match x:\n    case (\n        (\n            a  # c\n        ),\n        " ++
                "(\n            b  # d\n        ),\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case ((((a))),  # c\n        (b)):\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            a  # c\n        ),\n        " ++
                "(b),\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case [\n        (\"north\" | \"south\"),  # vertical\n     " ++
                "   (\"east\" | \"west\"),  # horizontal\n    ]:\n        pass\n",
            .wanted = "match x:\n    case [\n        (\n            \"north\" | \"south\"  # ver" ++
                "tical\n        ),\n        (\n            \"east\" | \"west\"  # horizontal\n  " ++
                "      ),\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [\n        (\"north\" | \"south\"),\n        # horizon" ++
                "tal\n        (\"east\" | \"west\"),\n    ]:\n        pass\n",
            .wanted = "match x:\n    case [\n        (\"north\" | \"south\"),\n        (\n      " ++
                "      # horizontal\n            \"east\" | \"west\"\n        ),\n    ]:\n      " ++
                "  pass\n",
        },
        .{
            .source = "match x:\n    case [\n        (\"north\" | \"south\") as d,  # vertical\n" ++
                "        n,\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case {\n        \"a\": (1 | 2),  # one or two\n        \"b" ++
                "\": b,\n    }:\n        pass\n",
            .wanted = "match x:\n    case {\n        \"a\": (\n            1 | 2  # one or two\n" ++
                "        ),\n        \"b\": b,\n    }:\n        pass\n",
        },
        .{
            .source = "match x:\n    case Point(\n        x=(1 | 2),  # one or two\n        y=0," ++
                "  # zero\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case Point(\n        (1 | 2),  # one or two\n        0,\n  " ++
                "  ):\n        pass\n",
            .wanted = "match x:\n    case Point(\n        (\n            1 | 2  # one or two\n  " ++
                "      ),\n        0,\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case [\n        (1 | 2)  # last\n    ]:\n        pass\n",
            .wanted = "match x:\n    case [\n        (\n            1 | 2  # last\n        )\n  " ++
                "  ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [\n        (1 | 2),  # last\n    ]:\n        pass\n",
            .wanted = "match x:\n    case [\n        (\n            1 | 2  # last\n        ),\n " ++
                "   ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [\n        (1 | 2)\n        # last\n    ]:\n        pa" ++
                "ss\n",
            .wanted = "match x:\n    case [\n        (\n            1 | 2\n            # last\n " ++
                "       )\n    ]:\n        pass\n",
        },
        .{ .source = "match x:\n    case [\n        a,\n        # last\n    ]:\n        pass\n" },
        .{
            .source = "match x:\n    case (\n        1  # one\n        | 2  # two\n        | 3  " ++
                "# three\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n        # one\n        1\n        # two\n        | " ++
                "2\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n        Foo(x=1)  # one\n        | Bar(y=2)  # two" ++
                "\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n        Foo(x=1)  # one\n        | Bar(y=2)  # two" ++
                "\n    ) as z:\n        pass\n",
            .wanted = "match x:\n    case (\n        (\n            Foo(x=1)  # one\n           " ++
                " | Bar(y=2)  # two\n        )\n        as z\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case Foo(\n        x=1,  # one\n        y=2,  # two\n    ) " ++
                "| Bar(y=2):\n        pass\n",
            .wanted = "match x:\n    case (\n        Foo(\n            x=1,  # one\n            " ++
                "y=2,  # two\n        )\n        | Bar(y=2)\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case Foo(\n        x=1,  # one\n        y=2,  # two\n    ) " ++
                "as z:\n        pass\n",
            .wanted = "match x:\n    case (\n        Foo(\n            x=1,  # one\n            " ++
                "y=2,  # two\n        ) as z\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case Foo(\n        1,  # one\n        2,  # two\n    ) as z" ++
                ":\n        pass\n",
        },
        .{
            .source = "match x:\n    case [\n        1,  # one\n        2,  # two\n    ] as z:\n" ++
                "        pass\n",
        },
        .{
            .source = "match x:\n    case [1,  # one\n        2] | None:\n        pass\n",
            .wanted = "match x:\n    case [\n        1,  # one\n        2,\n    ] | None:\n     " ++
                "   pass\n",
        },
        .{
            .source = "match x:\n    case {\"a\": 1,  # one\n        \"b\": 2} | None:\n        " ++
                "pass\n",
            .wanted = "match x:\n    case {\n        \"a\": 1,  # one\n        \"b\": 2,\n    } " ++
                "| None:\n        pass\n",
        },
        .{
            .source = "match x:\n    case None | {\"a\": 1,  # one\n        \"b\": 2}:\n        " ++
                "pass\n",
            .wanted = "match x:\n    case None | {\n        \"a\": 1,  # one\n        \"b\": 2," ++
                "\n    }:\n        pass\n",
        },
        .{
            .source = "match x:\n    case None | True | {\"a\": 1,  # one\n        \"b\": 2}:\n " ++
                "       pass\n",
            .wanted = "match x:\n    case (\n        None\n        | True\n        | {\n        " ++
                "    \"a\": 1,  # one\n            \"b\": 2,\n        }\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n        # note\n        Foo()\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n        Foo()\n        # note\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (\n        Foo()  # note\n    ):\n        pass\n",
            .wanted = "match x:\n    case Foo():  # note\n        pass\n",
        },
        .{ .source = "match x:\n    case (  # note\n        Foo()\n    ):\n        pass\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a long case pattern breaks at its brackets before it takes parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "match x:\n    case (TokenKind.NAME as kind, Token(value=\"aaaaaaaaaaaaaaa" ++
                "aaaaaa\") | Token(value=\"bbbbbbbbbbbbbbb\")):\n        pass\n",
            .wanted = "match x:\n    case (\n        TokenKind.NAME as kind,\n        Token(valu" ++
                "e=\"aaaaaaaaaaaaaaaaaaaaa\") | Token(value=\"bbbbbbbbbbbbbbb\"),\n    ):\n     " ++
                "   pass\n",
        },
        .{
            .source = "match x:\n    case Token(value=\"aaaaaaaaaaaaaaaaaaaaa\") | Token(value=" ++
                "\"bbbbbbbbbbbbbbb\"), TokenKind.NAME as kind:\n        pass\n",
            .wanted = "match x:\n    case Token(value=\"aaaaaaaaaaaaaaaaaaaaa\") | Token(\n     " ++
                "   value=\"bbbbbbbbbbbbbbb\"\n    ), TokenKind.NAME as kind:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [a,] if (g):\n        pass\n",
            .wanted = "match x:\n    case [\n        a,\n    ] if g:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [a, b,] | c if (g):\n        pass\n",
            .wanted = "match x:\n    case [\n        a,\n        b,\n    ] | c if g:\n        pa" ++
                "ss\n",
        },
        .{
            .source = "match x:\n    case A(1111111111111111111111111111111111111111, 2222222222" ++
                "222222222222222222222222222222) as c if (g):\n        pass\n",
            .wanted = "match x:\n    case A(\n        1111111111111111111111111111111111111111," ++
                "\n        2222222222222222222222222222222222222222,\n    ) as c if g:\n        " ++
                "pass\n",
        },
        .{
            .source = "match x:\n    case A(1), B(1111111111111111111111111111111111111, 2222222" ++
                "222222222222222222222222) | c if (g):\n        pass\n",
            .wanted = "match x:\n    case A(1), B(\n        111111111111111111111111111111111111" ++
                "1, 2222222222222222222222222222222\n    ) | c if g:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a, b) if (g and hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh" ++
                "hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh):\n        pass\n",
            .wanted = "match x:\n    case (a, b) if (\n        g and hhhhhhhhhhhhhhhhhhhhhhhhhhh" ++
                "hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (a,) if (g and hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh" ++
                "hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh):\n        pass\n",
            .wanted = "match x:\n    case (a,) if (\n        g and hhhhhhhhhhhhhhhhhhhhhhhhhhhhh" ++
                "hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case a | b | A(1), if (g and hhhhhhhhhhhhhhhhhhhhhhhhhhhhhh" ++
                "hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh):\n        pass\n",
            .wanted = "match x:\n    case (a | b | A(1),) if (\n        g and hhhhhhhhhhhhhhhhhh" ++
                "hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case Foooooooooooooooooooo(x=1, y=2), Baaaaaaaaaaaaaaaaaaaa" ++
                "aaaar(z=3, w=4), Caaaaaaaaaaaaaaaaaaaaz(5):\n        pass\n",
            .wanted = "match x:\n    case Foooooooooooooooooooo(x=1, y=2), Baaaaaaaaaaaaaaaaaaaa" ++
                "aaaar(\n        z=3, w=4\n    ), Caaaaaaaaaaaaaaaaaaaaz(5):\n        pass\n",
        },
        .{
            .source = "match x:\n    case Foooooooooooooooooooo(x=1, y=2), Baaaaaaaaaaaaaaaaaaaa" ++
                "aaaar(z=3, w=4):\n        pass\n",
        },
        .{
            .source = "match x:\n    case Fooooooooooooooooooooooooooooooooooo(x=1, y=2), Baaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaar(z=3, w=4):\n        pass\n",
            .wanted = "match x:\n    case Fooooooooooooooooooooooooooooooooooo(\n        x=1, y=" ++
                "2\n    ), Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaar(z=3, w=4):\n        pass\n",
        },
        .{
            .source = "match x:\n    case Foooooooooooooooooooo(x=1, y=2), name_aaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:\n        pass\n",
            .wanted = "match x:\n    case Foooooooooooooooooooo(\n        x=1, y=2\n    ), name_" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:\n        pass\n",
        },
        .{
            .source = "match x:\n    case name_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaa, Fooooooooooooooooooo(x=1, y=2):\n        pass\n",
            .wanted = "match x:\n    case (\n        name_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaa,\n        Fooooooooooooooooooo(x=1, y=2),\n    ):\n     " ++
                "   pass\n",
        },
        .{
            .source = "match x:\n    case name_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaa, Fooooooooooooooooooo(x=1, y=2):\n        pass\n",
            .wanted = "match x:\n    case (\n        name_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n        Fooooooooooooooooooo(x=1, y=2),\n  " ++
                "  ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb, ccccccccccccccccccccc], d:\n        pass\n",
            .wanted = "match x:\n    case [\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n   " ++
                "     bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n        ccccccccccccccccccccc,\n    ], d" ++
                ":\n        pass\n",
        },
        .{
            .source = "match x:\n    case a, {\"kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk\": bbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbb, \"mmmmmmmmm\": ccccccccccccccccccccc}:\n        pass\n",
            .wanted = "match x:\n    case a, {\n        \"kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk\":" ++
                " bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n        \"mmmmmmmmm\": ccccccccccccccccccccc" ++
                ",\n    }:\n        pass\n",
        },
        .{
            .source = "match x:\n    case Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(), Bbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbb(), Cccccccccccccccccccc():\n        pass\n",
            .wanted = "match x:\n    case (\n        Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(),\n  " ++
                "      Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb(),\n        Cccccccccccccccccccc(),\n" ++
                "    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(1), Bbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbb(), Cccccccccccccccccccc():\n        pass\n",
            .wanted = "match x:\n    case Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(\n        1\n    " ++
                "), Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb(), Cccccccccccccccccccc():\n        pass" ++
                "\n",
        },
        .{
            .source = "match x:\n    case aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccc:\n        pass\n",
            .wanted = "match x:\n    case (\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "a,\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n        cccccccccc" ++
                "c,\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case Foooooooooooooooooooo(x=1, y=2), Baaaaaaaaaaaaaaaaaaaa" ++
                "aaaar(z=3, w=4), Caaaaaaaaaaaaaaaaaaaaz(5) if ok:\n        pass\n",
            .wanted = "match x:\n    case Foooooooooooooooooooo(x=1, y=2), Baaaaaaaaaaaaaaaaaaaa" ++
                "aaaar(\n        z=3, w=4\n    ), Caaaaaaaaaaaaaaaaaaaaz(5) if ok:\n        pass" ++
                "\n",
        },
        .{
            .source = "match x:\n    case Foooooooooooooooooooo(x=1, y=2), Baaaaaaaaaaaaaaaaaaaa" ++
                "aaaar(z=3, w=4) if some_long_condition_name(aaaa):\n        pass\n",
            .wanted = "match x:\n    case Foooooooooooooooooooo(x=1, y=2), Baaaaaaaaaaaaaaaaaaaa" ++
                "aaaar(z=3, w=4) if (\n        some_long_condition_name(aaaa)\n    ):\n        p" ++
                "ass\n",
        },
        .{
            .source = "match x:\n    case A(1) | B(2), Baaaaaaaaaaaaaaaaaaaaaaaar(z=3, w=4) | Ca" ++
                "aaaaaaaaaaaaaaaaaaaz(5) | Ddddddddddddddddd(66):\n        pass\n",
            .wanted = "match x:\n    case A(1) | B(2), Baaaaaaaaaaaaaaaaaaaaaaaar(z=3, w=4) | Ca" ++
                "aaaaaaaaaaaaaaaaaaaz(\n        5\n    ) | Ddddddddddddddddd(66):\n        pass" ++
                "\n",
        },
        .{
            .source = "match x:\n    case Foooooooooooooooooooo(x=1, y=2,), Baaaaaaaaaaaaaaaaaaa" ++
                "aaaaar(z=3, w=4):\n        pass\n",
            .wanted = "match x:\n    case Foooooooooooooooooooo(\n        x=1,\n        y=2,\n  " ++
                "  ), Baaaaaaaaaaaaaaaaaaaaaaaar(z=3, w=4):\n        pass\n",
        },
        .{
            .source = "match x:\n    case Fooooooo(x=1, y=2,), Baaaaar(z=3, w=4):\n        pass\n",
            .wanted = "match x:\n    case Fooooooo(\n        x=1,\n        y=2,\n    ), Baaaaar(" ++
                "z=3, w=4):\n        pass\n",
        },
        .{
            .source = "match x:\n    case Fooooooo(x=1, y=2), Baaaaar(z=3, w=4,):\n        pass\n",
            .wanted = "match x:\n    case Fooooooo(x=1, y=2), Baaaaar(\n        z=3,\n        w=" ++
                "4,\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case b.C(k0=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, k1=bbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbb, k2=ccccccccccccccccccc) as n3:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=aaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaa,\n            k1=bbbbbbbbbbbbbbbbbbbbbbbbbb,\n            k2=cccc" ++
                "ccccccccccccccc,\n        ) as n3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case b.C(k0=1 | 2, k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa, k2=ccccccccccccccccccc) as n3:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=1 | 2,\n            k1" ++
                "=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n            k2=ccccccccc" ++
                "cccccccccc,\n        ) as n3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case b.C(k0=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaa, k2=ccccccccccccccccccc | 1) as n3:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=aaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n            k2=ccccccccccccccccccc" ++
                " | 1,\n        ) as n3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case b.C(k0=(1, 2), k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaa, k2=ccccccccccccccccccc) as n3:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=(1, 2),\n            k" ++
                "1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n            k2=cccccccc" ++
                "ccccccccccc,\n        ) as n3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case b.C(k0=(1), k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaa, k2=cccccccccccccccccccccc) as n3:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=(1),\n            k1=a" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n            k2=ccccccccccc" ++
                "ccccccccccc,\n        ) as n3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case b.C(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaa as x, k2=ccccccccccccccccccc) as n3:\n        pass\n",
            .wanted = "match x:\n    case b.C(\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaa as x,\n        k2=ccccccccccccccccccc,\n    ) as n3:\n      " ++
                "  pass\n",
        },
        .{
            .source = "match x:\n    case b.C(1 | 2, aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaa, ccccccccccccccccccc) as n3:\n        pass\n",
            .wanted = "match x:\n    case b.C(\n        1 | 2,\n        aaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n        ccccccccccccccccccc,\n    ) as " ++
                "n3:\n        pass\n",
        },
        .{
            .source = "match x:\n    case b.C(k0=A(1), k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa, k2=cccccccccccccccccc) as n3:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=A(1),\n            k1=" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n            k2=ccccccccc" ++
                "ccccccccc,\n        ) as n3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case b.C(k0=A((1)), k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaa, k2=cccccccccccccccccc) as n3:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=A((1)),\n            k" ++
                "1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n            k2=ccccccc" ++
                "ccccccccccc,\n        ) as n3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case b.C(k0=A((1)) as n1, k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaa, k2=ccccccccccccc) as n3:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=A((1)) as n1,\n       " ++
                "     k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n            k2=c" ++
                "cccccccccccc,\n        ) as n3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case b.C(k0=(1) as n1, k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaa, k2=ccccccccccccccc) as n3:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=(1) as n1,\n          " ++
                "  k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n            k2=cccc" ++
                "ccccccccccc,\n        ) as n3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case b.C(k0=[1] as n1, k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaa, k2=ccccccccccccccc) as n3:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=[1] as n1,\n          " ++
                "  k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n            k2=cccc" ++
                "ccccccccccc,\n        ) as n3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case b.C([1] as n1, k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaa, k2=cccccccccccccccccc) as n3:\n        pass\n",
            .wanted = "match x:\n    case b.C(\n        [1] as n1,\n        k1=aaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n        k2=cccccccccccccccccc,\n    ) as " ++
                "n3:\n        pass\n",
        },
        .{
            .source = "match x:\n    case b.C(k0=((1, 2)), k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaa, k2=cccccccccccccccccc) as n3:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=((1, 2)),\n           " ++
                " k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n            k2=cccccc" ++
                "cccccccccccc,\n        ) as n3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, 1" ++
                " | 2, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb] as n3:\n        pass\n",
            .wanted = "match x:\n    case [\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaa,\n        1 | 2,\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n    ] as " ++
                "n3:\n        pass\n",
        },
        .{
            .source = "match x:\n    case b.C(k0=A((1)) as n1, k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaa, k2=ccccccccccccc):\n        pass\n",
            .wanted = "match x:\n    case b.C(\n        k0=A((1)) as n1,\n        k1=aaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n        k2=ccccccccccccc,\n    ):\n" ++
                "        pass\n",
        },
        .{
            .source = "match x:\n    case b.C(k0=(1) | 2, k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaa, k2=cccccccccccccccccc) as n3:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=(1) | 2,\n            " ++
                "k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n            k2=cccccc" ++
                "cccccccccccc,\n        ) as n3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case b.C(k0=1 | (2), k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaa, k2=cccccccccccccccccc) as n3:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=1 | (2),\n            " ++
                "k1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n            k2=cccccc" ++
                "cccccccccccc,\n        ) as n3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (b.C(k0=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, k1=bbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb, k2=ccccccccccccccccccc) as n3):\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=aaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaa,\n            k1=bbbbbbbbbbbbbbbbbbbbbbbbbb,\n            k2=cccc" ++
                "ccccccccccccccc,\n        ) as n3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (b.C(k0=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, k1=bbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb, k2=ccccccccccccccccccc) as n3) if g:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=aaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaa,\n            k1=bbbbbbbbbbbbbbbbbbbbbbbbbb,\n            k2=cccc" ++
                "ccccccccccccccc,\n        ) as n3\n    ) if g:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (b.C(k0=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, k1=(1) | " ++
                "2, k2=cccccccccccccccccccccccccccccccccccc) as n3) if g:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=aaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaa,\n            k1=(1) | 2,\n            k2=ccccccccccccccccccccccc" ++
                "ccccccccccccc,\n        ) as n3\n    ) if g:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (b.C(k0=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, k1=1 | b." ++
                "C(2), k2=cccccccccccccccccccccccccccccccc) as n3) if g:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=aaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaa,\n            k1=1 | b.C(2),\n            k2=cccccccccccccccccccc" ++
                "cccccccccccc,\n        ) as n3\n    ) if g:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (b.C(k0=1 | b.C(2), k1=ccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccccccccccccccccccccccc) as n3) if g:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=1 | b.C(2),\n         " ++
                "   k1=cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc," ++
                "\n        ) as n3\n    ) if g:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (b.C(k0=1 | A((1)), k1=ccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccccccccccccccccccccccc) as n3) if g:\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=1 | A((1)),\n         " ++
                "   k1=cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc," ++
                "\n        ) as n3\n    ) if g:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (b.C(k0=((None)) | 1, k1=ccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccccccccccccccccccccccccc) as n3):\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=(None) | 1,\n         " ++
                "   k1=cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc," ++
                "\n        ) as n3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (b.C(k0=A(1), k1=ccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccccccccccccccccc) as nnnnn3):\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=A(1),\n            k1=" ++
                "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc,\n    " ++
                "    ) as nnnnn3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (b.C(k0=1, k1=([1, 2]) | \"s\" as n1, k2=ccccccccccccc" ++
                "cccccccccccccccccccccccccccccccccccccccccc) as nnnnn3):\n        pass\n",
            .wanted = "match x:\n    case (\n        b.C(\n            k0=1,\n            k1=([1" ++
                ", 2]) | \"s\" as n1,\n            k2=cccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccc,\n        ) as nnnnn3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (Dddddddddd(k0=1 | b.C(([1, 2]) | ((1, 2)) | (q.r), k0" ++
                "=((None)) | ((1, 2))), k1=([1, 2]) | \"s\" as n1) as n2) if g:\n        pass\n",
            .wanted = "match x:\n    case (\n        Dddddddddd(\n            k0=1 | b.C(([1, 2]" ++
                ") | ((1, 2)) | (q.r), k0=(None) | ((1, 2))),\n            k1=([1, 2]) | \"s\" a" ++
                "s n1,\n        ) as n2\n    ) if g:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (Dddddddddd(k0=1 | b.C(([1, 2]) | ((1, 2)) | (q.r), k0" ++
                "=(None) | ((1, 2))), k1=([1, 2]) | \"s\" as n1) as n2) if g:\n        pass\n",
            .wanted = "match x:\n    case (\n        Dddddddddd(\n            k0=1 | b.C(([1, 2]" ++
                ") | ((1, 2)) | (q.r), k0=(None) | ((1, 2))),\n            k1=([1, 2]) | \"s\" a" ++
                "s n1,\n        ) as n2\n    ) if g:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (Dddddddddd(k0=1 | b.C([1, 2] | (1, 2) | (q.r), k0=(No" ++
                "ne) | (1, 2)), k1=[1, 2] | \"s\" as n1, k2=333333333) as n2) if g:\n        pas" ++
                "s\n",
            .wanted = "match x:\n    case (\n        Dddddddddd(\n            k0=1 | b.C([1, 2] " ++
                "| (1, 2) | (q.r), k0=(None) | (1, 2)),\n            k1=[1, 2] | \"s\" as n1,\n " ++
                "           k2=333333333,\n        ) as n2\n    ) if g:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (Dddddddddd(k0=1 | b.C([1, 2] | (1, 2) | (q.r), k0=(No" ++
                "ne) | (1, 2)), k1=[1, 2] | \"s\" as n1, k2=333333333) as n2):\n        pass\n",
            .wanted = "match x:\n    case (\n        Dddddddddd(\n            k0=1 | b.C([1, 2] " ++
                "| (1, 2) | (q.r), k0=(None) | (1, 2)),\n            k1=[1, 2] | \"s\" as n1,\n " ++
                "           k2=333333333,\n        ) as n2\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (Dddddddddd(k0=1 | b.C(1, k0=2), k1=[1, 2], k2=3333333" ++
                "33333333333333333333333333333333333333333) as n2):\n        pass\n",
            .wanted = "match x:\n    case (\n        Dddddddddd(\n            k0=1 | b.C(1, k0=2" ++
                "),\n            k1=[1, 2],\n            k2=333333333333333333333333333333333333" ++
                "333333333333,\n        ) as n2\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (Dddddddddd(k0=1, k1=[1,]) as n2):\n        pass\n",
            .wanted = "match x:\n    case (\n        Dddddddddd(\n            k0=1,\n           " ++
                " k1=[\n                1,\n            ],\n        ) as n2\n    ):\n        pas" ++
                "s\n",
        },
        .{
            .source = "match x:\n    case Dddddddddd(k0=1, k1=[1,]) as n2:\n        pass\n",
            .wanted = "match x:\n    case (\n        Dddddddddd(\n            k0=1,\n           " ++
                " k1=[\n                1,\n            ],\n        ) as n2\n    ):\n        pas" ++
                "s\n",
        },
        .{
            .source = "match x:\n    case (Dddddddddd(k0=1, k1=[1,])):\n        pass\n",
            .wanted = "match x:\n    case Dddddddddd(\n        k0=1,\n        k1=[\n            " ++
                "1,\n        ],\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case (Dddddddddd(1, k1=[1,]) as n2):\n        pass\n",
            .wanted = "match x:\n    case Dddddddddd(\n        1,\n        k1=[\n            1," ++
                "\n        ],\n    ) as n2:\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([1, 2,] as n2):\n        pass\n",
            .wanted = "match x:\n    case [\n        1,\n        2,\n    ] as n2:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [1, 2,] as n2:\n        pass\n",
            .wanted = "match x:\n    case [\n        1,\n        2,\n    ] as n2:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (A(k=[1, 2,]) | 3):\n        pass\n",
            .wanted = "match x:\n    case (\n        A(\n            k=[\n                1,\n  " ++
                "              2,\n            ]\n        )\n        | 3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case A(k=[1, 2,]) | 3:\n        pass\n",
            .wanted = "match x:\n    case (\n        A(\n            k=[\n                1,\n  " ++
                "              2,\n            ]\n        )\n        | 3\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case 3 | A(k=[1, 2,]):\n        pass\n",
            .wanted = "match x:\n    case (\n        3\n        | A(\n            k=[\n         " ++
                "       1,\n                2,\n            ]\n        )\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n    case 3 | [1, 2,]:\n        pass\n",
            .wanted = "match x:\n    case 3 | [\n        1,\n        2,\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case (3 | [1, 2,]):\n        pass\n",
            .wanted = "match x:\n    case 3 | [\n        1,\n        2,\n    ]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [1, 2,] | [3, 4,] | 5:\n        pass\n",
            .wanted = "match x:\n    case (\n        [\n            1,\n            2,\n        " ++
                "]\n        | [\n            3,\n            4,\n        ]\n        | 5\n    ):" ++
                "\n        pass\n",
        },
        .{
            .source = "match x:\n    case ([1, 2,] | [3, 4,] | 5):\n        pass\n",
            .wanted = "match x:\n    case (\n        [\n            1,\n            2,\n        " ++
                "]\n        | [\n            3,\n            4,\n        ]\n        | 5\n    ):" ++
                "\n        pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

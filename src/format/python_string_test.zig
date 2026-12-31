const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a comment in a nested specification moves to the last field of a slice bound" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = a[b:f\"{d:{e  # c1\n}}{g}\"]\n",
            .wanted = "x = a[\n    b : f\"{d:{e}}{  # c1\n        g\n    }\"\n]\n",
        },
        .{
            .source = "x = a[f\"{d:{e  # c1\n}}{g}\":b]\n",
            .wanted = "x = a[\n    f\"{d:{e}}{  # c1\n        g\n    }\" : b\n]\n",
        },
        .{
            .source = "x = a[f\"{d:{e  # c1\n}}{g}\"]\n",
            .wanted = "x = a[\n    f\"{d:{e}}{g}\"  # c1\n]\n",
        },
        .{
            .source = "x = a[b:f\"{d:{e  # c1\n}} t {g}\"]\n",
            .wanted = "x = a[\n    b : f\"{d:{e}} t {  # c1\n        g\n    }\"\n]\n",
        },
        .{
            .source = "x = a[b:f\"{d:{e  # c1\n}}{g:{h  # c2\n}}{i}\"]\n",
            .wanted = "x = a[\n" ++
                "    b : f\"{d:{e}}{  # c1\n" ++
                "        g:{h}}{  # c2\n" ++
                "        i\n" ++
                "    }\"\n" ++
                "]\n",
        },
        .{
            .source = "x = a[c, b:f\"{d:{e  # c1\n}}{g}\"]\n",
            .wanted = "x = a[\n    c,\n    b : f\"{d:{e}}{  # c1\n        g\n    }\",\n]\n",
        },
        .{
            .source = "x = a[b:f\"{d:{e}}{g}\", # c\nc]\n",
            .wanted = "x = a[\n    b : f\"{d:{e}}{g}\",  # c\n    c,\n]\n",
        },
        .{
            .source = "x = f(f\"{d:{e  # c1\n}}{g}\", c)\n",
            .wanted = "x = f(\n    f\"{d:{e}}{g}\",  # c1\n    c,\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "fields that follow a verbatim field or a dictionary colon gain no space" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = f'{x:{y=}{z=}}'\n",
            .wanted = "x = f\"{x:{y=}{z=}}\"\n",
        },
        .{
            .source = "x = f'{x:{y=}{z}}'\n",
            .wanted = "x = f\"{x:{y=}{z}}\"\n",
        },
        .{
            .source = "x = f'{ {1: {y}} }'\n",
            .wanted = "x = f\"{ {1: {y}} }\"\n",
        },
        .{
            .source = "x = f'{ {1: lambda:{y}} }'\n",
            .wanted = "x = f\"{ {1: lambda: {y}} }\"\n",
        },
        .{
            .source = "x = f'{ {1:{2:{3}}} }'\n",
            .wanted = "x = f\"{ {1: {2: {3}}} }\"\n",
        },
        .{
            .source = "x = f'{x:{y=}{ {1} }}'\n",
            .wanted = "x = f\"{x:{y=}{ {1} }}\"\n",
        },
        .{
            .source = "x = f\"{f'a\\\nb'}\"\n",
            .wanted = "x = f\"{\n    f'a\\\nb'\n}\"\n",
        },
        .{
            .source = "f(f\"{f'''a\nb'''} and\", a)\n",
            .wanted = "f(\n    f\"{\n        f'''a\nb'''\n    } and\",\n    a,\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a concatenation under a sign and a power joins when its own group fits" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "-\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbb\" ** 2 == ddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddddddddddd\n",
            .wanted = "-(\n" ++
                "    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bb\" ** 2\n" ++
                ") == ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddd\n",
        },
        .{
            .source = "-\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb\" ** 2 == ddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddddddddddddddddddddd\n",
            .wanted = "-(\n" ++
                "    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb\" ** 2\n" ++
                ") == ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddd\n",
        },
        .{
            .source = "-\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" ** 2 == ddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddd\n",
            .wanted = "-(\n" ++
                "    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n" ++
                "    \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" ** 2\n" ++
                ") == ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddd\n",
        },
        .{
            .source = "x = -\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb\" ** 2 == ddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddddddddddddddddddddddd\n",
            .wanted = "x = (\n" ++
                "    -(\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb\" ** 2)\n" ++
                "    == ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddd\n" ++
                ")\n",
        },
        .{
            .source = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddd == -\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" ** 2\n",
            .wanted = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddd == -(\n" ++
                "    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n" ++
                "    \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" ** 2\n" ++
                ")\n",
        },
        .{
            .source = "-c ** \"a\" \"b\" ** 2 == dddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddddddddddddddddddddddddddddd\n",
            .wanted = "-(\n" ++
                "    c ** \"ab\" ** 2\n" ++
                ") == ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddd\n",
        },
        .{
            .source = "x = [a, -\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb\" ** 2 == ddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddddddddddddddddddddddd]\n",
            .wanted = "x = [\n" ++
                "    a,\n" ++
                "    -(\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb\" ** 2)\n" ++
                "    == ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddd,\n" ++
                "]\n",
        },
        .{
            .source = "x = [a + -\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" ** 2 == dddddddddddddddddddddd" ++
                "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddd]\n",
            .wanted = "x = [\n" ++
                "    a\n" ++
                "    + -(\n" ++
                "        \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n" ++
                "        \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" ** 2\n" ++
                "    )\n" ++
                "    == ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddd\n" ++
                "]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a sign that starts a later statement opens its power" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = 1\n" ++
                "-c ** 2 ** 2 == dddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddddddddddddddddddd\n",
            .wanted = "x = 1\n" ++
                "-(\n" ++
                "    c**2**2\n" ++
                ") == ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddd\n",
        },
        .{
            .source = "x = 1\n" ++
                "-\"a\" \"b\" ** 2 == ddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddddddddddddddddd\n",
            .wanted = "x = 1\n" ++
                "-(\n" ++
                "    \"ab\" ** 2\n" ++
                ") == ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddd\n",
        },
        .{
            .source = "x\n~c ** 2\n",
            .wanted = "x\n~(c**2)\n",
        },
        .{
            .source = "if a:\n    x\n    -c ** 2\n",
            .wanted = "if a:\n    x\n    -(c**2)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an operator stays on the line of a concatenation before an own-line comment" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (\"aaa\"  # c1\n" ++
                "    \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb\" +  # c2\n" ++
                "    # c3\n" ++
                "    foo)\n",
            .wanted = "x = (\n" ++
                "    \"aaa\"  # c1\n" ++
                "    \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb\" +  # c2\n" ++
                "    # c3\n" ++
                "    foo\n" ++
                ")\n",
        },
        .{
            .source = "x = (\"aaa\" \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" +\n" ++
                "    # c3\n" ++
                "    foo)\n",
            .wanted = "x = (\n" ++
                "    \"aaa\"\n" ++
                "    \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb\" +\n" ++
                "    # c3\n" ++
                "    foo\n" ++
                ")\n",
        },
        .{
            .source = "x = (\"aaa\" \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" not in\n" ++
                "    # c3\n" ++
                "    foo)\n",
            .wanted = "x = (\n" ++
                "    \"aaa\"\n" ++
                "    \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb\" not in\n" ++
                "    # c3\n" ++
                "    foo\n" ++
                ")\n",
        },
        .{
            .source = "x = (\"aaa\" \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" + foo +\n" ++
                "    # c3\n" ++
                "    c)\n",
            .wanted = "x = (\n" ++
                "    \"aaa\"\n" ++
                "    \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    + foo\n" ++
                "    +\n" ++
                "    # c3\n" ++
                "    c\n" ++
                ")\n",
        },
        .{
            .source = "x = (\"aaa\" \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" and\n" ++
                "    # c3\n" ++
                "    foo)\n",
            .wanted = "x = (\n" ++
                "    \"aaa\"\n" ++
                "    \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    and\n" ++
                "    # c3\n" ++
                "    foo\n" ++
                ")\n",
        },
        .{
            .source = "x = (a and \"aaa\" \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" ==\n" ++
                "    # c3\n" ++
                "    foo)\n",
            .wanted = "x = (\n" ++
                "    a\n" ++
                "    and \"aaa\"\n" ++
                "    \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    ==\n" ++
                "    # c3\n" ++
                "    foo\n" ++
                ")\n",
        },
        .{
            .source = "x = (a + \"aaa\"\n    \"bbb\" +  # c2\n    # c3\n    foo)\n",
            .wanted = "x = (\n" ++
                "    a + \"aaa\"\n" ++
                "    \"bbb\"  # c2\n" ++
                "     +\n" ++
                "    # c3\n" ++
                "    foo\n" ++
                ")\n",
        },
        .{
            .source = "x = (a + \"aaa\"  # c1\n    \"bbb\" +  # c2\n    # c3\n    foo)\n",
            .wanted = "x = (\n" ++
                "    a + \"aaa\"  # c1\n" ++
                "    \"bbb\"  # c2\n" ++
                "     +\n" ++
                "    # c3\n" ++
                "    foo\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after a keyword of a conditional keeps the keyword of a string" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (a if foo else\n    # c3\n    \"aaa\" \"bbb\")\n",
            .wanted = "x = (\n    a\n    if foo\n    # c3\n    else \"aaabbb\"\n)\n",
        },
        .{
            .source = "x = (a if foo else  # c3\n    \"aaa\" \"bbb\")\n",
            .wanted = "x = (\n    a\n    if foo\n    # c3\n    else \"aaabbb\"\n)\n",
        },
        .{
            .source = "x = (a if\n    # c3\n    \"aaa\" \"bbb\" else c)\n",
            .wanted = "x = (\n    a\n    # c3\n    if \"aaabbb\"\n    else c\n)\n",
        },
        .{
            .source = "x = (a if foo else\n    # c3\n    \"aaa\" \"bbb\" + c)\n",
            .wanted = "x = (\n    a\n    if foo\n    # c3\n    else \"aaabbb\" + c\n)\n",
        },
        .{
            .source = "x = (a if foo else\n    # c3\n    f\"aaa{b}\" \"bbb\")\n",
            .wanted = "x = (\n    a\n    if foo\n    # c3\n    else f\"aaa{b}bbb\"\n)\n",
        },
        .{
            .source = "x = (a if foo else\n    # c3\n    f\"aaa{b}\".join(c) + d)\n",
            .wanted = "x = (\n" ++
                "    a\n" ++
                "    if foo\n" ++
                "    # c3\n" ++
                "    else f\"aaa{b}\".join(c) + d\n" ++
                ")\n",
        },
        .{
            .source = "x = [a if\n" ++
                "    # c3\n" ++
                "    a == f\"aaa{b}\" f\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" else d, d]\n",
            .wanted = "x = [\n" ++
                "    a\n" ++
                "    # c3\n" ++
                "    if a == f\"aaa{b}\"\n" ++
                "    f\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb\"\n" ++
                "    else d,\n" ++
                "    d,\n" ++
                "]\n",
        },
        .{
            .source = "x = (a if b else\n" ++
                "    # c3\n" ++
                "    -\"aaa\" \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb\" ** 2)\n",
            .wanted = "x = (\n" ++
                "    a\n" ++
                "    if b\n" ++
                "    # c3\n" ++
                "    else -(\"aaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb\" ** 2)\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a boolean operator before a concatenation parts its operands" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (a and -b ** 2 + \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" \"t" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" + c)\n",
            .wanted = "x = (\n" ++
                "    a\n" ++
                "    and -(b**2)\n" ++
                "    + \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    \"tbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    + c\n" ++
                ")\n",
        },
        .{
            .source = "x = (a is not \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" \"tbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" + c and d)\n",
            .wanted = "x = (\n" ++
                "    a\n" ++
                "    is not \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    \"tbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    + c\n" ++
                "    and d\n" ++
                ")\n",
        },
        .{
            .source = "x = (a and not \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" \"tbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" + c)\n",
            .wanted = "x = (\n" ++
                "    a\n" ++
                "    and not \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    \"tbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" + c\n" ++
                ")\n",
        },
        .{
            .source = "x = (f(a and b) + \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" \"tbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" + c)\n",
            .wanted = "x = (\n" ++
                "    f(a and b) + \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    \"tbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" + c\n" ++
                ")\n",
        },
        .{
            .source = "x = [a and \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" \"tbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" + c, \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb\" \"tbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" + c]\n",
            .wanted = "x = [\n" ++
                "    a\n" ++
                "    and \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    \"tbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    + c,\n" ++
                "    \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    \"tbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" + c,\n" ++
                "]\n",
        },
        .{
            .source = "x = f(\"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" \"tbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb\" + g(a and \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb\" \"tbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" + c) + \"s" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" \"tbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb\", c)\n",
            .wanted = "x = f(\n" ++
                "    \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    \"tbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    + g(\n" ++
                "        a\n" ++
                "        and \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "        \"tbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "        + c\n" ++
                "    )\n" ++
                "    + \"sbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    \"tbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\n" ++
                "    c,\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "comments on both sides of an operator follow the left operand in order" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (a  # c1\n    ==  # c2\n    b)\n",
            .wanted = "x = (\n    a  # c1  # c2\n    == b\n)\n",
        },
        .{
            .source = "x = (a  # c1\n    + # c2\n    b)\n",
            .wanted = "x = (\n    a  # c1\n    +  # c2\n    b\n)\n",
        },
        .{
            .source = "x = (a\n    # c1\n    ==  # c2\n    b)\n",
            .wanted = "x = (\n    a\n    # c1\n    # c2\n    == b\n)\n",
        },
        .{
            .source = "x = (a\n    # c1\n    +  # c2\n    b)\n",
            .wanted = "x = (\n    a\n    # c1\n    +  # c2\n    b\n)\n",
        },
        .{
            .source = "x = (a  # c1\n    and  # c2\n    # c3\n    b)\n",
            .wanted = "x = (\n    a  # c1  # c2\n    and\n    # c3\n    b\n)\n",
        },
        .{
            .source = "x = (a  # c1\n    if  # c2\n    b else c)\n",
            .wanted = "x = (\n    a  # c1\n    # c2\n    if b\n    else c\n)\n",
        },
        .{
            .source = "x = (a  # c1\n    is not  # c2\n    b)\n",
            .wanted = "x = (\n    a  # c1  # c2\n    is not b\n)\n",
        },
        .{
            .source = "x = (a  # c1\n    not  # c2\n    in  # c3\n    b)\n",
            .wanted = "x = (\n    a  # c1  # c2  # c3\n    not in b\n)\n",
        },
        .{
            .source = "x = (a  # c1\n    # c2\n    ==  # c3\n    b)\n",
            .wanted = "x = (\n    a  # c1\n    # c2\n    # c3\n    == b\n)\n",
        },
        .{
            .source = "x = (\"a\" \"b\"  # c1\n    +  # c2\n    b)\n",
            .wanted = "x = (\n    \"a\"\n    \"b\"  # c1\n    +  # c2\n    b\n)\n",
        },
        .{
            .source = "x = f(a\n    is not  # c3\n    b)\n",
            .wanted = "x = f(\n    a  # c3\n    is not b\n)\n",
        },
        .{
            .source = "x = f(a\n    is  # c2\n    not\n    # c3\n    b)\n",
            .wanted = "x = f(\n    a  # c2\n    is not\n    # c3\n    b\n)\n",
        },
        .{
            .source = "x = f(a  # c1\n    is not  # c3\n    b)\n",
            .wanted = "x = f(\n    a  # c1  # c3\n    is not b\n)\n",
        },
        .{
            .source = "x = f(a  # c1\n    is\n    # c2\n    not  # c3\n    b)\n",
            .wanted = "x = f(\n    a  # c1  # c3\n    is not\n    # c2\n    b\n)\n",
        },
        .{
            .source = "x = f(a\n    # c1\n    is not  # c3\n    b)\n",
            .wanted = "x = f(\n    a\n    # c1\n    # c3\n    is not b\n)\n",
        },
        .{
            .source = "x = f(a\n    # c1\n    is  # c2\n    not\n    # c3\n    b)\n",
            .wanted = "x = f(\n    a\n    # c1\n    # c2\n    is not\n    # c3\n    b\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment before a concatenation breaks the operators around it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = [a |\n" ++
                "    # c1\n" ++
                "    r\"ddddddddddddddddddddddddd\" \"aaaaaaaaaa\"]\n",
            .wanted = "x = [\n" ++
                "    a |\n" ++
                "    # c1\n" ++
                "    r\"ddddddddddddddddddddddddd\"\n" ++
                "    \"aaaaaaaaaa\"\n" ++
                "]\n",
        },
        .{
            .source = "x = f(a |\n" ++
                "    # c1\n" ++
                "    r\"ddddddddddddddddddddddddd\" \"aaaaaaaaaa\")\n",
            .wanted = "x = f(\n" ++
                "    a |\n" ++
                "    # c1\n" ++
                "    r\"ddddddddddddddddddddddddd\"\n" ++
                "    \"aaaaaaaaaa\"\n" ++
                ")\n",
        },
        .{
            .source = "x = {k: a |\n" ++
                "    # c1\n" ++
                "    r\"ddddddddddddddddddddddddd\" \"aaaaaaaaaa\"}\n",
            .wanted = "x = {\n" ++
                "    k: a |\n" ++
                "    # c1\n" ++
                "    r\"ddddddddddddddddddddddddd\"\n" ++
                "    \"aaaaaaaaaa\"\n" ++
                "}\n",
        },
        .{
            .source = "x = f(a in\n" ++
                "    # c1\n" ++
                "    r\"ddddddddddddddddddddddddd\" \"aaaaaaaaaa\" is b)\n",
            .wanted = "x = f(\n" ++
                "    a in\n" ++
                "    # c1\n" ++
                "    r\"ddddddddddddddddddddddddd\"\n" ++
                "    \"aaaaaaaaaa\" is b\n" ++
                ")\n",
        },
        .{
            .source = "x = f(a + b in\n" ++
                "    # c1\n" ++
                "    r\"ddddddddddddddddddddddddd\" \"aaaaaaaaaa\" is b)\n",
            .wanted = "x = f(\n" ++
                "    a + b in\n" ++
                "    # c1\n" ++
                "    r\"ddddddddddddddddddddddddd\"\n" ++
                "    \"aaaaaaaaaa\" is b\n" ++
                ")\n",
        },
        .{
            .source = "x = f(nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn + bbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb in\n" ++
                "    # c1\n" ++
                "    r\"ddddddddddddddddddddddddd\" \"aaaaaaaaaa\" is b)\n",
            .wanted = "x = f(\n" ++
                "    nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn\n" ++
                "    + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    in\n" ++
                "    # c1\n" ++
                "    r\"ddddddddddddddddddddddddd\"\n" ++
                "    \"aaaaaaaaaa\" is b\n" ++
                ")\n",
        },
        .{
            .source = "x = f(\"a\" r\"b\" +\n" ++
                "    # c1\n" ++
                "    r\"ddddddddddddddddddddddddd\" \"aaaaaaaaaa\")\n",
            .wanted = "x = f(\n" ++
                "    \"a\"\n" ++
                "    r\"b\" +\n" ++
                "    # c1\n" ++
                "    r\"ddddddddddddddddddddddddd\"\n" ++
                "    \"aaaaaaaaaa\"\n" ++
                ")\n",
        },
        .{
            .source = "x = {k: b +\n    # c2\n    \"bb\" \"aa\" and \"ccc\"}\n",
            .wanted = "x = {\n    k: b\n    +\n    # c2\n    \"bbaa\"\n    and \"ccc\"\n}\n",
        },
        .{
            .source = "x = {k: b +\n    # c2\n    \"bb\" \"aa\" and c}\n",
            .wanted = "x = {\n    k: b\n    +\n    # c2\n    \"bbaa\"\n    and c\n}\n",
        },
        .{
            .source = "x = {k: b and\n    # c2\n    \"bb\" \"aa\" or c}\n",
            .wanted = "x = {\n    k: b\n    and\n    # c2\n    \"bbaa\"\n    or c\n}\n",
        },
        .{
            .source = "x = {k: b +\n    # c2\n    \"bb\" \"aa\" if c else d}\n",
            .wanted = "x = {\n" ++
                "    k: b +\n" ++
                "    # c2\n" ++
                "    \"bb\"\n" ++
                "    \"aa\"\n" ++
                "    if c\n" ++
                "    else d\n" ++
                "}\n",
        },
        .{
            .source = "x = [-\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    # c2\n" ++
                "    \"ddd\" ** foo + \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbb\" + c]\n",
            .wanted = "x = [\n" ++
                "    -(\n" ++
                "        \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "        # c2\n" ++
                "        \"ddd\" ** foo\n" ++
                "    )\n" ++
                "    + \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    + c\n" ++
                "]\n",
        },
        .{
            .source = "x = [-\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    # c2\n" ++
                "    \"ddd\" ** foo not in b.c not in \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"]\n",
            .wanted = "x = [\n" ++
                "    -(\n" ++
                "        \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "        # c2\n" ++
                "        \"ddd\" ** foo\n" ++
                "    )\n" ++
                "    not in b.c\n" ++
                "    not in \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaa\"\n" ++
                "]\n",
        },
        .{
            .source = "x = f(\"a\" and\n    # c1\n    r\"dddd\" r\"c\")\n",
            .wanted = "x = f(\n    \"a\"\n    and\n    # c1\n    r\"dddd\" r\"c\"\n)\n",
        },
        .{
            .source = "x = f(\"a\" \"b\"\n    # c1\n    and\n    r\"dddd\" r\"c\")\n",
            .wanted = "x = f(\n    \"ab\"\n    # c1\n    and r\"dddd\" r\"c\"\n)\n",
        },
        .{
            .source = "x = f(b and\n    # c1\n    r\"dddd\" r\"c\")\n",
            .wanted = "x = f(\n    b\n    and\n    # c1\n    r\"dddd\" r\"c\"\n)\n",
        },
        .{
            .source = "x = f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa is not\n" ++
                "    # c1\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + ccccccccccccccccccccccc" ++
                "ccccccccccccccccc)\n",
            .wanted = "x = f(\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "    is not\n" ++
                "    # c1\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + ccccccccccccccccccccccc" ++
                "ccccccccccccccccc\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment between a boolean operator or a keyword and a string keeps both" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (\"a\" \"c\" == a if a  # c2\n    else  # c3\n    f\"a\" \"b\")\n",
            .wanted = "x = (\n" ++
                "    \"ac\" == a\n" ++
                "    if a  # c2\n" ++
                "    # c3\n" ++
                "    else f\"ab\"\n" ++
                ")\n",
        },
        .{
            .source = "x = (b if a  # c2\n    else\n    \"a\" \"b\")\n",
            .wanted = "x = (\n    b\n    if a  # c2\n    else \"ab\"\n)\n",
        },
        .{
            .source = "x = [a in \"dbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" \"c\" or  # c1" ++
                "\n" ++
                "    \"cbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" " ++
                "\"abbbbbbbbbbbbbbbbbbbb\" if \"aaa\" else b]\n",
            .wanted = "x = [\n" ++
                "    a in \"dbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbc\"  # c1\n" ++
                "    or \"cbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "\"\n" ++
                "    \"abbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    if \"aaa\"\n" ++
                "    else b\n" ++
                "]\n",
        },
        .{
            .source = "x = [a in b or  # c1\n" ++
                "    \"cbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" " ++
                "\"abbbbbbbbbbbbbbbbbbbb\"]\n",
            .wanted = "x = [\n" ++
                "    a in b  # c1\n" ++
                "    or \"cbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "\"\n" ++
                "    \"abbbbbbbbbbbbbbbbbbbb\"\n" ++
                "]\n",
        },
        .{
            .source = "x = [a in b or\n" ++
                "    # c1\n" ++
                "    \"cbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" " ++
                "\"abbbbbbbbbbbbbbbbbbbb\" if \"aaa\" else b]\n",
            .wanted = "x = [\n" ++
                "    a in b\n" ++
                "    or\n" ++
                "    # c1\n" ++
                "    \"cbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbabb" ++
                "bbbbbbbbbbbbbbbbbb\"\n" ++
                "    if \"aaa\"\n" ++
                "    else b\n" ++
                "]\n",
        },
        .{
            .source = "x = [a if # c1\n" ++
                "    \"cbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" " ++
                "\"abbbbbbbbbbbbbbbbbbbb\" == b else b, c]\n",
            .wanted = "x = [\n" ++
                "    a\n" ++
                "    # c1\n" ++
                "    if \"cbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "\"\n" ++
                "    \"abbbbbbbbbbbbbbbbbbbb\" == b\n" ++
                "    else b,\n" ++
                "    c,\n" ++
                "]\n",
        },
        .{
            .source = "x = [a if b # c0\n" ++
                "    else  # c1\n" ++
                "    \"cbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" " ++
                "\"abbbbbbbbbbbbbbbbbbbb\" , c]\n",
            .wanted = "x = [\n" ++
                "    a\n" ++
                "    if b  # c0\n" ++
                "    # c1\n" ++
                "    else \"cbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bb\"\n" ++
                "    \"abbbbbbbbbbbbbbbbbbbb\",\n" ++
                "    c,\n" ++
                "]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a segment between concatenations ends at a keyword of a conditional or a loop" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = [{\n" ++
                "            q: not foo | \"bbb\" \"dddddddddd\" * foo + nnnnn if \"aaa" ++
                "aaaaaaa\" f\"cccccccccccccccccccccccccccccccccccccccc{x}\" else r\"aaa" ++
                "\"}]\n",
            .wanted = "x = [\n" ++
                "    {\n" ++
                "        q: not foo | \"bbbdddddddddd\" * foo + nnnnn\n" ++
                "        if f\"aaaaaaaaaacccccccccccccccccccccccccccccccccccccccc{x}\"" ++
                "\n" ++
                "        else r\"aaa\"\n" ++
                "    }\n" ++
                "]\n",
        },
        .{
            .source = "x = [not foo + \"bbb\" \"ddd\" if nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
                "nnnnnnnnnnnnnn else cccccccccccccccccccccccccccccccccccccccc]\n",
            .wanted = "x = [\n" ++
                "    not foo + \"bbbddd\"\n" ++
                "    if nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn\n" ++
                "    else cccccccccccccccccccccccccccccccccccccccc\n" ++
                "]\n",
        },
        .{
            .source = "x = f(k=not a in \"dddddddddd\" \"a\" \"bbb\" + nnnnnnnnnnnnnnnnnnnn i" ++
                "f bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb else cccccccccccc" ++
                "cccccccccccccccccccccccccccc)\n",
            .wanted = "x = f(\n" ++
                "    k=not a in \"ddddddddddabbb\" + nnnnnnnnnnnnnnnnnnnn\n" ++
                "    if bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    else cccccccccccccccccccccccccccccccccccccccc\n" ++
                ")\n",
        },
        .{
            .source = "x = [not foo and \"bbb\" \"ddd\" if nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
                "nnnnnnnnnnnnnnnn else cccccccccccccccccccccccccccccccccccccccc]\n",
            .wanted = "x = [\n" ++
                "    not foo and \"bbbddd\"\n" ++
                "    if nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn\n" ++
                "    else cccccccccccccccccccccccccccccccccccccccc\n" ++
                "]\n",
        },
        .{
            .source = "x = [not foo + \"bbb\" \"ddd\" for foo in nnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
                "nnnnnnnnnnnnnnnnnnnnnn if cccccccccccccccccccccccccccccccccccccccc]\n",
            .wanted = "x = [\n" ++
                "    not foo + \"bbbddd\"\n" ++
                "    for foo in nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn\n" ++
                "    if cccccccccccccccccccccccccccccccccccccccc\n" ++
                "]\n",
        },
        .{
            .source = "if ({q: b.c + f\"ccc{x}\" f\"ccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccc{x}\" \"b\"} * b.c if \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaa\" else foo): pass\n",
            .wanted = "if (\n" ++
                "    {q: b.c + f\"ccc{x}ccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccc{x}b\"} * b.c\n" ++
                "    if \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "\"\n" ++
                "    else foo\n" ++
                "):\n" ++
                "    pass\n",
        },
        .{
            .source = "if ({q: b.c + f\"ccc{x}\" f\"ccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccc{x}\" \"b\"} * b.c + \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaa\"): pass\n",
            .wanted = "if {\n" ++
                "    q: b.c + f\"ccc{x}cccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cc{x}b\"\n" ++
                "} * b.c + \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aa\":\n" ++
                "    pass\n",
        },
        .{
            .source = "x = f(a + \"ddd\" \"bbb\" + n if bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb else cccccccccccccccccccccccccccccccccccccccc)\n",
            .wanted = "x = f(\n" ++
                "    a + \"dddbbb\" + n\n" ++
                "    if bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    else cccccccccccccccccccccccccccccccccccccccc\n" ++
                ")\n",
        },
        .{
            .source = "x = f(\"ddd\" \"bbb\" + n if bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbb else cccccccccccccccccccccccccccccccccccccccc)\n",
            .wanted = "x = f(\n" ++
                "    \"dddbbb\" + n\n" ++
                "    if bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    else cccccccccccccccccccccccccccccccccccccccc\n" ++
                ")\n",
        },
        .{
            .source = "x = f(n if a + \"ddd\" \"bbb\" + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb else cccccccccccccccccccccccccccccccccccccccc)\n",
            .wanted = "x = f(\n" ++
                "    n\n" ++
                "    if a + \"dddbbb\" + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbb\n" ++
                "    else cccccccccccccccccccccccccccccccccccccccc\n" ++
                ")\n",
        },
        .{
            .source = "x = f(a + \"ddd\" \"bbb\" + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb for x in nnnnnnnnnnnnnnnnnnnn)\n",
            .wanted = "x = f(\n" ++
                "    a + \"dddbbb\" + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb\n" ++
                "    for x in nnnnnnnnnnnnnnnnnnnn\n" ++
                ")\n",
        },
        .{
            .source = "x = f(a + \"ddd\" \"bbb\" + n and bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb or cccccccccccccccccccccccccccccccccccccccc)\n",
            .wanted = "x = f(\n" ++
                "    a + \"dddbbb\" + n\n" ++
                "    and bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    or cccccccccccccccccccccccccccccccccccccccc\n" ++
                ")\n",
        },
        .{
            .source = "x = f(b or a + \"ddd\" \"bbb\" + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb if bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb else cccccccccccccccccccccccccccccccccccccccc)\n",
            .wanted = "x = f(\n" ++
                "    b\n" ++
                "    or a\n" ++
                "    + \"dddbbb\"\n" ++
                "    + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbb\n" ++
                "    if bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    else cccccccccccccccccccccccccccccccccccccccc\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a trailing comment does not count against a joined string twice" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = {k: foo and \"cccccccccccccccccccccccccccccccccccccccc\" f\"bbbbbb" ++
                "bbbbbbbbbbbbbbbbbbb{x}\"  # c1\n" ++
                "    + \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"" ++
                "}\n",
            .wanted = "x = {\n" ++
                "    k: foo\n" ++
                "    and f\"ccccccccccccccccccccccccccccccccccccccccbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbb{x}\"  # c1\n" ++
                "    + \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"" ++
                "\n" ++
                "}\n",
        },
        .{
            .source = "x = [a not in \"cccccccccccccccccccccccccccccccccccccccc\" f\"bbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb\"  # c1\n" ++
                "    == b or b.c]\n",
            .wanted = "x = [\n" ++
                "    a\n" ++
                "    not in f\"ccccccccccccccccccccccccccccccccccccccccbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbb\"  # c1\n" ++
                "    == b\n" ++
                "    or b.c\n" ++
                "]\n",
        },
        .{
            .source = "x = [d and a not in \"cccccccccccccccccccccccccccccccccccccccc\" f\"bb" ++
                "bbbbbbbbbbbbbbbbbbbbbbb\"  # c1\n" ++
                "    == b or b.c]\n",
            .wanted = "x = [\n" ++
                "    d\n" ++
                "    and a\n" ++
                "    not in f\"ccccccccccccccccccccccccccccccccccccccccbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbb\"  # c1\n" ++
                "    == b\n" ++
                "    or b.c\n" ++
                "]\n",
        },
        .{
            .source = "x = f(k=cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc i" ++
                "f b\n" ++
                "    # c1\n" ++
                "    else r\"c\" \"bbbbbbbbbb\", z=1)\n",
            .wanted = "x = f(\n" ++
                "    k=cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\n" ++
                "    if b\n" ++
                "    # c1\n" ++
                "    else r\"c\" \"bbbbbbbbbb\",\n" ++
                "    z=1,\n" ++
                ")\n",
        },
        .{
            .source = "x = f(k=cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc i" ++
                "f \"b\" \"ddd\" else\n" ++
                "    # c1\n" ++
                "    c, z=1)\n",
            .wanted = "x = f(\n" ++
                "    k=cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\n" ++
                "    if \"bddd\"\n" ++
                "    # c1\n" ++
                "    else c,\n" ++
                "    z=1,\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a signed power around a concatenation leaves the outer operators their own group" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = [-\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    r\"ddd\" ** foo + \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbb\" + c]\n",
            .wanted = "x = [\n" ++
                "    -(\n" ++
                "        \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "        r\"ddd\" ** foo\n" ++
                "    )\n" ++
                "    + \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    + c\n" ++
                "]\n",
        },
        .{
            .source = "x = [-\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" ** foo + " ++
                "\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" + c]\n",
            .wanted = "x = [\n" ++
                "    -(\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" ** foo)\n" ++
                "    + \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    + c\n" ++
                "]\n",
        },
        .{
            .source = "x = [-\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" ** foo\n" ++
                "    # c\n" ++
                "    + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + c]\n",
            .wanted = "x = [\n" ++
                "    -(\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" ** foo)\n" ++
                "    # c\n" ++
                "    + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    + c\n" ++
                "]\n",
        },
        .{
            .source = "x = [-\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    # c\n" ++
                "    \"a\" ** foo + b + c]\n",
            .wanted = "x = [\n" ++
                "    -(\n" ++
                "        \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "        # c\n" ++
                "        \"a\" ** foo\n" ++
                "    )\n" ++
                "    + b\n" ++
                "    + c\n" ++
                "]\n",
        },
        .{
            .source = "x = [-\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "    # c\n" ++
                "    \"a\" ** foo * b]\n",
            .wanted = "x = [\n" ++
                "    -(\n" ++
                "        \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                "        # c\n" ++
                "        \"a\" ** foo\n" ++
                "    )\n" ++
                "    * b\n" ++
                "]\n",
        },
        .{
            .source = "x = [- \"a\" \"b\" ** ff(\n    # c\n    \"a\") * b]\n",
            .wanted = "x = [\n" ++
                "    -(\n" ++
                "        \"a\"\n" ++
                "        \"b\"\n" ++
                "        ** ff(\n" ++
                "            # c\n" ++
                "            \"a\"\n" ++
                "        )\n" ++
                "    )\n" ++
                "    * b\n" ++
                "]\n",
        },
        .{
            .source = "x = [i for i in y if not \"ddd\"\n" ++
                "    \"dddddddddddddddddddddddddddddddddddddddd\" f\"d\" is not\n" ++
                "    # c2\n" ++
                "    \"aaaaaaaaaaaaaaaaaaaaaaaaa\" \"c\"]\n",
            .wanted = "x = [\n" ++
                "    i\n" ++
                "    for i in y\n" ++
                "    if not \"ddd\"\n" ++
                "    \"dddddddddddddddddddddddddddddddddddddddd\"\n" ++
                "    f\"d\" is not\n" ++
                "    # c2\n" ++
                "    \"aaaaaaaaaaaaaaaaaaaaaaaaa\"\n" ++
                "    \"c\"\n" ++
                "]\n",
        },
        .{
            .source = "x = [not \"ddd\"\n" ++
                "    \"dddddddddddddddddddddddddddddddddddddddd\" f\"d\" ==\n" ++
                "    # c2\n" ++
                "    \"aaaaaaaaaaaaaaaaaaaaaaaaa\" \"c\"]\n",
            .wanted = "x = [\n" ++
                "    not \"ddd\"\n" ++
                "    \"dddddddddddddddddddddddddddddddddddddddd\"\n" ++
                "    f\"d\" ==\n" ++
                "    # c2\n" ++
                "    \"aaaaaaaaaaaaaaaaaaaaaaaaa\"\n" ++
                "    \"c\"\n" ++
                "]\n",
        },
        .{
            .source = "x = f(a, f\"b{x}\" r\"ddddddddddddddddddddddddd\" f\"ccccccccccccccccc" ++
                "cccccccc{x}\"  # c1\n" ++
                "    ** nnnnn, b)\n",
            .wanted = "x = f(\n" ++
                "    a,\n" ++
                "    f\"b{x}\"\n" ++
                "    r\"ddddddddddddddddddddddddd\"\n" ++
                "    f\"ccccccccccccccccccccccccc{x}\" ** nnnnn,  # c1\n" ++
                "    b,\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment before a string or slice boundary keeps the outer parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = g(a  # c1\n     + \"aa\" r\"aa\" + a)\n",
            .wanted = "x = g(\n    a  # c1\n    + \"aa\"\n    r\"aa\" + a\n)\n",
        },
        .{
            .source = "return_ = b.g().h(a,  # c1\n     a + \"aa\" r\"aa\" + a)\n",
            .wanted = "return_ = b.g().h(\n    a,  # c1\n    a + \"aa\" r\"aa\" + a,\n)\n",
        },
        .{
            .source = "return_ = b + g(a,  # c1\n     a + \"aa\" r\"aa\" + a)\n",
            .wanted = "return_ = (\n" ++
                "    b\n" ++
                "    + g(\n" ++
                "        a,  # c1\n" ++
                "        a + \"aa\" r\"aa\" + a,\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "return_ = b + g(\n     # c1\n     a, a + \"aa\" r\"aa\" + a)\n",
            .wanted = "return_ = b + g(\n    # c1\n    a,\n    a + \"aa\" r\"aa\" + a,\n)\n",
        },
        .{
            .source = "return_ = b + g(  # c1\n     (\"aa\"  # c2\n     r\"aa\")\n     )\n",
            .wanted = "return_ = b + g(  # c1\n" ++
                "    (\n" ++
                "        \"aa\"  # c2\n" ++
                "        r\"aa\"\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "return_ = b + [  # c1\n     a[b + c : d.e]]\n",
            .wanted = "return_ = (\n    b\n    + [  # c1\n        a[b + c : d.e]\n    ]\n)\n",
        },
        .{
            .source = "if b in [  # c1\n     a + \"aa\" r\"aa\"]: pass\n",
            .wanted = "if (\n" ++
                "    b\n" ++
                "    in [  # c1\n" ++
                "        a + \"aa\" r\"aa\"\n" ++
                "    ]\n" ++
                "):\n" ++
                "    pass\n",
        },
        .{
            .source = "while b in [  # c1\n     a + \"aa\" r\"aa\"]: pass\n",
            .wanted = "while (\n" ++
                "    b\n" ++
                "    in [  # c1\n" ++
                "        a + \"aa\" r\"aa\"\n" ++
                "    ]\n" ++
                "):\n" ++
                "    pass\n",
        },
        .{
            .source = "def f(): return b + g(  # c1\n     a + \"aa\" r\"aa\" + a)\n",
            .wanted = "def f():\n" ++
                "    return (\n" ++
                "        b\n" ++
                "        + g(  # c1\n" ++
                "            a + \"aa\" r\"aa\" + a\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "assert b + g(  # c1\n     a + \"aa\" r\"aa\" + a)\n",
            .wanted = "assert (\n" ++
                "    b\n" ++
                "    + g(  # c1\n" ++
                "        a + \"aa\" r\"aa\" + a\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "return_ = b + g(\n     \"aa\" r\"aa\"  # c1\n     + b, f(2))\n",
            .wanted = "return_ = b + g(\n    \"aa\"\n    r\"aa\" + b,  # c1\n    f(2),\n)\n",
        },
        .{
            .source = "x = b in g(k=a\n    # c1\n    and b[c + d : e])\n",
            .wanted = "x = (\n" ++
                "    b\n" ++
                "    in g(\n" ++
                "        k=a\n" ++
                "        # c1\n" ++
                "        and b[c + d : e]\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = b in g(k=a\n    # c1\n    + b[c + d : e])\n",
            .wanted = "x = (\n" ++
                "    b\n" ++
                "    in g(\n" ++
                "        k=a\n" ++
                "        # c1\n" ++
                "        + b[c + d : e]\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = b in g(k=a if b\n    # c1\n    else b[c + d : e])\n",
            .wanted = "x = b in g(\n    k=a\n    if b\n    # c1\n    else b[c + d : e]\n)\n",
        },
        .{
            .source = "x = b in g(k=a + # c1\n    b[c + d : e])\n",
            .wanted = "x = (\n" ++
                "    b\n" ++
                "    in g(\n" ++
                "        k=a  # c1\n" ++
                "        + b[c + d : e]\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = f(r\"b\" r\"d\"  # c1\n    + nnnnn)\n",
            .wanted = "x = f(\n    r\"b\"\n    r\"d\" + nnnnn  # c1\n)\n",
        },
        .{
            .source = "x = f(a and r\"b\" r\"d\"  # c1\n    + nnnnn)\n",
            .wanted = "x = f(\n    a\n    and r\"b\" r\"d\"  # c1\n    + nnnnn\n)\n",
        },
        .{
            .source = "x = f(-r\"b\" r\"d\"  # c1\n    ** nnnnn)\n",
            .wanted = "x = f(\n" ++
                "    -(\n" ++
                "        r\"b\"\n" ++
                "        r\"d\" ** nnnnn  # c1\n" ++
                "    )\n" ++
                ")\n",
        },
        .{
            .source = "x = (r\"b\" r\"d\"  # c1\n    + nnnnn)\n",
            .wanted = "x = (\n    r\"b\"\n    r\"d\" + nnnnn  # c1\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

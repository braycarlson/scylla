const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a trailing comment counts against the width after a parenthesized head" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const wide = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{
            .source = "x = (a) + " ++ wide ++ "  # bbbbbbbbbb\n",
            .wanted = "x = (\n    (a)\n    + " ++ wide ++ "\n)  # bbbbbbbbbb\n",
        },
        .{
            .source = "x = ((a) + " ++ wide ++ ")  # bbbbbbbbbb\n",
            .wanted = "x = (\n    (a)\n    + " ++ wide ++ "\n)  # bbbbbbbbbb\n",
        },
        .{
            .source = "(a) + " ++ wide ++ "  # bbbbbbbbbb\n",
            .wanted = "(\n    (a)\n    + " ++ wide ++ "\n)  # bbbbbbbbbb\n",
        },
        .{
            .source = "def f():\n    return (a) + " ++ wide ++ "  # bbbbbbbbbb\n",
            .wanted = "def f():\n    return (\n        (a)\n        + " ++ wide ++
                "\n    )  # bbbbbbbbbb\n",
        },
        .{
            .source = "if (a) + " ++ wide ++ ":  # bbbbbbbbbb\n    pass\n",
            .wanted = "if (\n    (a)\n    + " ++ wide ++ "\n):  # bbbbbbbbbb\n    pass\n",
        },
        .{
            .source = "while (a) + " ++ wide ++ ":  # bbbbbbbbbb\n    pass\n",
            .wanted = "while (\n    (a)\n    + " ++ wide ++ "\n):  # bbbbbbbbbb\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a pragma comment or a short tail breaks the parenthesized head instead" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const wide = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";
    const name = "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn";

    const cases = [_]Case{
        .{
            .source = "x = (a) + " ++ wide ++ "  # type: ignore\n",
            .wanted = "x = (\n    a\n) + " ++ wide ++ "  # type: ignore\n",
        },
        .{
            .source = "x = (a) + " ++ name ++ "  # bbbbbbbbbb\n",
            .wanted = "x = (\n    a\n) + " ++ name ++ "  # bbbbbbbbbb\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a target broken by a nested magic comma is measured from its closing line" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const wide: [81]u8 = @splat('H');
    const a26: [26]u8 = @splat('a');
    const b38: [38]u8 = @splat('b');
    const f12: [12]u8 = @splat('f');

    const cases = [_]Case{
        .{
            .source = "c[e(l,)] = " ++ wide ++ "(a,)\n",
            .wanted = "c[\n    e(\n        l,\n    )\n] = " ++ wide ++ "(\n    a,\n)\n",
        },
        .{
            .source = "c: A[[B,], C] = " ++ wide ++ "(a,)\n",
            .wanted = "c: A[\n    [\n        B,\n    ],\n    C,\n] = " ++ wide ++
                "(\n    a,\n)\n",
        },
        .{
            .source = "c[e(l,)], d = " ++ wide ++ "(a,)\n",
            .wanted = "(\n    c[\n        e(\n            l,\n        )\n    ],\n    d,\n) = " ++
                wide ++ "(\n    a,\n)\n",
        },
        .{
            .source = "(" ++ a26 ++ ", _), (" ++ b38 ++ ", _,) = " ++ f12 ++ "(x,)\n",
            .wanted = "(\n    (" ++ a26 ++ ", _),\n    (\n        " ++ b38 ++
                ",\n        _,\n    ),\n) = " ++ f12 ++ "(\n    x,\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a body on a header line does not count toward the header width" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const b60: [60]u8 = @splat('b');

    const cases = [_]Case{
        .{
            .source = "if isinstance(aaaa, cccc): x = " ++ b60 ++ "\n",
            .wanted = "if isinstance(aaaa, cccc):\n    x = " ++ b60 ++ "\n",
        },
        .{
            .source = "while isinstance(aaaa, cccc): x = " ++ b60 ++ "\n",
            .wanted = "while isinstance(aaaa, cccc):\n    x = " ++ b60 ++ "\n",
        },
        .{
            .source = "if True:\n    if True:\n        if True:\n            if True:\n" ++
                "                if True:\n                    if (\n" ++
                "                        include_names is not None\n" ++
                "                        and t_key[1] not in include_names\n" ++
                "                    ): continue\n",
            .wanted = "if True:\n    if True:\n        if True:\n            if True:\n" ++
                "                if True:\n" ++
                "                    if include_names is not None and " ++
                "t_key[1] not in include_names:\n" ++
                "                        continue\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a relative import counts spaces around its dots" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const c72: [72]u8 = @splat('c');
    const c73: [73]u8 = @splat('c');
    const c74: [74]u8 = @splat('c');

    const cases = [_]Case{
        .{
            .source = "from .a import (" ++ c72 ++ ", d)\n",
            .wanted = "from .a import (\n    " ++ c72 ++ ",\n    d,\n)\n",
        },
        .{
            .source = "from . import (" ++ c73 ++ ", d)\n",
            .wanted = "from . import (\n    " ++ c73 ++ ",\n    d,\n)\n",
        },
        .{
            .source = "from . import (" ++ c74 ++ ", d)\n",
            .wanted = "from . import (\n    " ++ c74 ++ ",\n    d,\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a long for target keeps parentheses when its iterable holds a comment" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "for (\n    expected_default_params_list,\n" ++
                "    expected_test_params_dict,\n    expected_test_params_list\n) in [\n" ++
                "    a,  # c\n]:\n    pass\n",
            .wanted = "for (\n    expected_default_params_list,\n" ++
                "    expected_test_params_dict,\n    expected_test_params_list,\n) in [\n" ++
                "    a,  # c\n]:\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a bracketed target stays flat before an implicit string concatenation" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a73: [73]u8 = @splat('a');
    const a74: [74]u8 = @splat('a');
    const a78: [78]u8 = @splat('a');
    const a79: [79]u8 = @splat('a');
    const a81: [81]u8 = @splat('a');
    const a82: [82]u8 = @splat('a');
    const b58: [58]u8 = @splat('b');
    const c39: [39]u8 = @splat('c');

    const long1 = "\"Using None as the right-hand side of an exact lookup on JSONField is " ++
        "invalid \"";
    const long2 = "\"in this version\"";
    const join1 = "\"Using None as the right-hand side of an exact lookup on JSONField is now \"";
    const join2 = "\"invalid\"";
    const joined = "\"Using None as the right-hand side of an exact lookup on JSONField is now " ++
        "invalid\"";

    const cases = [_]Case{
        .{
            .source = "(cls).msg = (" ++ long1 ++ " " ++ long2 ++ ")\n",
            .wanted = "(cls).msg = (\n    " ++ long1 ++ "\n    " ++ long2 ++ "\n)\n",
        },
        .{
            .source = "f(x).msg = (" ++ long1 ++ " " ++ long2 ++ ")\n",
            .wanted = "f(x).msg = (\n    " ++ long1 ++ "\n    " ++ long2 ++ "\n)\n",
        },
        .{
            .source = "a[\"b\"].msg = (" ++ long1 ++ " " ++ long2 ++ ")\n",
            .wanted = "a[\"b\"].msg = (\n    " ++ long1 ++ "\n    " ++ long2 ++ "\n)\n",
        },
        .{
            .source = "a[x] = b = (" ++ long1 ++ " " ++ long2 ++ ")\n",
            .wanted = "a[x] = b = (\n    " ++ long1 ++ "\n    " ++ long2 ++ "\n)\n",
        },
        .{
            .source = "(cls).msg += (" ++ long1 ++ " " ++ long2 ++ ")\n",
            .wanted = "(cls).msg += (\n    " ++ long1 ++ "\n    " ++ long2 ++ "\n)\n",
        },
        .{
            .source = "f(x).msg: str = (" ++ long1 ++ " " ++ long2 ++ ")\n",
            .wanted = "f(x).msg: str = (\n    " ++ long1 ++ "\n    " ++ long2 ++ "\n)\n",
        },
        .{
            .source = "a[\"b\"].msg: str = (" ++ long1 ++ " " ++ long2 ++ ")\n",
            .wanted = "a[\"b\"].msg: str = (\n    " ++ long1 ++ "\n    " ++ long2 ++ "\n)\n",
        },
        .{
            .source = "(a.b).__doc__ = f\"" ++ b58 ++ "\" f\"" ++ c39 ++ "\"\n",
            .wanted = "(a.b).__doc__ = (\n    f\"" ++ b58 ++ "\"\n    f\"" ++ c39 ++ "\"\n)\n",
        },
        .{
            .source = "(" ++ a78 ++ ").msg = (\"" ++ b58 ++ " \" \"" ++ c39 ++ "\")\n",
            .wanted = "(" ++ a78 ++ ").msg = (\n    \"" ++ b58 ++ " \"\n    \"" ++ c39 ++ "\"\n)\n",
        },
        .{
            .source = "(" ++ a79 ++ ").msg = (\"" ++ b58 ++ " \" \"" ++ c39 ++ "\")\n",
            .wanted = "(\n    " ++ a79 ++ "\n).msg = (\n    \"" ++ b58 ++ " \"\n    \"" ++ c39 ++
                "\"\n)\n",
        },
        .{
            .source = "a[" ++ a81 ++ "] = (\"" ++ b58 ++ " \" \"" ++ c39 ++ "\")\n",
            .wanted = "a[" ++ a81 ++ "] = (\n    \"" ++ b58 ++ " \"\n    \"" ++ c39 ++ "\"\n)\n",
        },
        .{
            .source = "a[" ++ a82 ++ "] = (\"aaa\" \"bbb\")\n",
            .wanted = "a[\n    " ++ a82 ++ "\n] = \"aaabbb\"\n",
        },
        .{
            .source = "for (cls).msg in (\"" ++ b58 ++ "\" \"" ++ c39 ++ "\"):\n    pass\n",
            .wanted = "for (cls).msg in (\n    \"" ++ b58 ++ "\"\n    \"" ++ c39 ++ "\"\n):\n" ++
                "    pass\n",
        },
        .{
            .source = "for (" ++ a73 ++ ").msg in (\"" ++ b58 ++ "\" \"" ++ c39 ++
                "\"):\n    pass\n",
            .wanted = "for (" ++ a73 ++ ").msg in (\n    \"" ++ b58 ++ "\"\n    \"" ++ c39 ++
                "\"\n):\n    pass\n",
        },
        .{
            .source = "for (" ++ a74 ++ ").msg in (\"" ++ b58 ++ "\" \"" ++ c39 ++
                "\"):\n    pass\n",
            .wanted = "for (\n    " ++ a74 ++ "\n).msg in (\n    \"" ++ b58 ++ "\"\n    \"" ++
                c39 ++ "\"\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }

    const joinable = "(cls).msg = (" ++ join1 ++ " " ++ join2 ++ ")\n";
    const pass_one = "(cls).msg = (\n    " ++ joined ++ "\n)\n";
    const pass_two = "(\n    cls\n).msg = (\n    " ++ joined ++ "\n)\n";

    try std.testing.expectEqualStrings(pass_one, try runner.format(joinable));
    try std.testing.expectEqualStrings(pass_two, try runner.format(pass_one));
    try std.testing.expectEqualStrings(pass_two, try runner.format(pass_two));
}

test "a byte order mark keeps a first line comment attached to its definition" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const bom = "\xef\xbb\xbf";

    const cases = [_]Case{
        .{
            .source = bom ++ "# comment\ndef f():\n    pass\n",
            .wanted = "# comment\ndef f():\n    pass\n",
        },
        .{
            .source = bom ++ "  # comment\ndef f():\n    pass\n",
            .wanted = "# comment\ndef f():\n    pass\n",
        },
        .{
            .source = bom ++ "# comment\n\n\ndef f():\n    pass\n",
            .wanted = "# comment\n\n\ndef f():\n    pass\n",
        },
        .{
            .source = bom ++ "# comment\nclass C:\n    pass\n",
            .wanted = "# comment\nclass C:\n    pass\n",
        },
        .{
            .source = bom ++ "# comment\n\nx = 1\n",
            .wanted = "# comment\n\nx = 1\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a line holding only a backslash does not add blank lines" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = 1\n\\\ny = 2\n", .wanted = "x = 1\ny = 2\n" },
        .{ .source = "x = 1\n\\\n\n\ny = 2\n", .wanted = "x = 1\ny = 2\n" },
        .{ .source = "x = 1\n\n\\\ny = 2\n", .wanted = "x = 1\n\ny = 2\n" },
        .{ .source = "x = 1\n\n\n\\\ny = 2\n", .wanted = "x = 1\n\n\ny = 2\n" },
        .{
            .source = "def f():\n    x = 1\n    \\\n    y = 2\n",
            .wanted = "def f():\n    x = 1\n    y = 2\n",
        },
        .{
            .source = "def f():\n    x = 1\n\n    \\\n    y = 2\n",
            .wanted = "def f():\n    x = 1\n\n    y = 2\n",
        },
        .{
            .source = "# c\n\\\ndef f():\n    pass\n",
            .wanted = "# c\ndef f():\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a relative import of four or more dots keeps the space before import" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "from .... import x\n" },
        .{ .source = "from ..... import x\n" },
        .{ .source = "from ....... import x\n" },
        .{ .source = "from ... . import x\n", .wanted = "from .... import x\n" },
        .{ .source = "from .. .. import x\n", .wanted = "from .... import x\n" },
        .{ .source = "from . ... import x\n", .wanted = "from .... import x\n" },
        .{ .source = "from ... ... import x\n", .wanted = "from ...... import x\n" },
        .{ .source = "from ....a import x\n" },
        .{ .source = "x = ... .__class__\n", .wanted = "x = ....__class__\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a file without statements keeps trailing blank lines as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "", .wanted = "" },
        .{ .source = "   ", .wanted = "" },
        .{ .source = "\n", .wanted = "\n" },
        .{ .source = "\n\n\n", .wanted = "\n" },
        .{ .source = "   \n\n", .wanted = "\n" },
        .{ .source = "\xef\xbb\xbf\n\n", .wanted = "" },
        .{ .source = "# c", .wanted = "# c\n" },
        .{ .source = "# c\n", .wanted = "# c\n" },
        .{ .source = "# c\n\n", .wanted = "# c\n\n" },
        .{ .source = "# c\n\n\n", .wanted = "# c\n\n\n" },
        .{ .source = "# c\n\n\n\n", .wanted = "# c\n\n\n" },
        .{ .source = "#!/usr/bin/env python\n\n\n\n", .wanted = "#!/usr/bin/env python\n\n\n" },
        .{ .source = "\n\n# c\n\n\n\n", .wanted = "# c\n\n\n" },
        .{ .source = "# c\n\n\n", .stub = true, .wanted = "# c\n\n" },
        .{ .source = "# c\n\n", .stub = true, .wanted = "# c\n\n" },
        .{ .source = "\n\n\n", .stub = true, .wanted = "\n" },
        .{ .source = "x = 1\n# c\n\n\n\n", .wanted = "x = 1\n# c\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        runner.held.stub = case.stub;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

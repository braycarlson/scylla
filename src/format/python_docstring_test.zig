const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a docstring keeps the smallest indentation it was written with" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n" ++
                "    \"\"\"Doc.\n" ++
                "\n" ++
                "\tTab line.\n" ++
                "        Eight spaces.\n" ++
                "    \"\"\"\n",
            .wanted = "def f():\n" ++
                "    \"\"\"Doc.\n" ++
                "\n" ++
                "    Tab line.\n" ++
                "           Eight spaces.\n" ++
                "    \"\"\"\n",
        },
        .{
            .source = "def f():\n" ++
                "    \"\"\"Doc.\n" ++
                "\n" ++
                "\tTab line.\n" ++
                "            Twelve spaces.\n" ++
                "    \"\"\"\n",
            .wanted = "def f():\n" ++
                "    \"\"\"Doc.\n" ++
                "\n" ++
                "    Tab line.\n" ++
                "               Twelve spaces.\n" ++
                "    \"\"\"\n",
        },
        .{
            .source = "class A:\n" ++
                "    def f(self):\n" ++
                "        \"\"\"Doc.\n" ++
                "\n" ++
                "\tTab only.\n" ++
                "        Eight spaces.\n" ++
                "        \"\"\"\n",
            .wanted = "class A:\n" ++
                "    def f(self):\n" ++
                "        \"\"\"Doc.\n" ++
                "\n" ++
                "        Tab only.\n" ++
                "               Eight spaces.\n" ++
                "        \"\"\"\n",
        },
        .{
            .source = "def f():\n" ++
                "    \"\"\"Doc.\n" ++
                "\n" ++
                "        Eight spaces.\n" ++
                "\tTab line.\n" ++
                "    \"\"\"\n",
            .wanted = "def f():\n" ++
                "    \"\"\"Doc.\n" ++
                "\n" ++
                "    Eight spaces.\n" ++
                "    Tab line.\n" ++
                "    \"\"\"\n",
        },
        .{
            .source = "def f():\n" ++
                "    \"\"\"Doc.\n" ++
                "\n" ++
                "    \tTabbed.\n" ++
                "    Four spaces.\n" ++
                "    \"\"\"\n",
            .wanted = "def f():\n" ++
                "    \"\"\"Doc.\n" ++
                "\n" ++
                "        Tabbed.\n" ++
                "    Four spaces.\n" ++
                "    \"\"\"\n",
        },
        .{
            .source = "def f():\n" ++
                "    \"\"\"Doc.\n" ++
                "\n" ++
                "  \tTwo spaces and a tab.\n" ++
                "\t  Tab and two spaces.\n" ++
                "    \"\"\"\n",
            .wanted = "def f():\n" ++
                "    \"\"\"Doc.\n" ++
                "\n" ++
                "    Two spaces and a tab.\n" ++
                "      Tab and two spaces.\n" ++
                "    \"\"\"\n",
        },
        .{
            .source = "def f():\n" ++
                "    \"\"\"Doc.\n" ++
                " \x0c" ++
                " Form feed.\n" ++
                "    Four spaces.\n" ++
                "    \"\"\"\n",
            .wanted = "def f():\n" ++
                "    \"\"\"Doc.\n" ++
                "    Form feed.\n" ++
                "       Four spaces.\n" ++
                "    \"\"\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a docstring is normalized before it is indented" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n    'It\\'s \"one\".'\n",
        },
        .{
            .source = "def f():\n    'It\\'s one.'\n",
            .wanted = "def f():\n    \"It's one.\"\n",
        },
        .{
            .source = "def f():\n    '''A \\xAB \\u00E9 \"x\"'''\n",
            .wanted = "def f():\n    '''A \\xab \\u00e9 \"x\"'''\n",
        },
        .{
            .source = "def f():\n    U'''Doc.'''\n",
            .wanted = "def f():\n    \"\"\"Doc.\"\"\"\n",
        },
        .{
            .source = "def f():\n    '''Ends in a quote\"'''\n",
        },
        .{
            .source = "def f():\n    '''Ends in a backslash\\\\'''\n",
            .wanted = "def f():\n    \"\"\"Ends in a backslash\\\\\"\"\"\n",
        },
        .{
            .source = "def f():\n    '''\"Quoted\" at both ends \"of the text\"'''\n",
        },
        .{
            .source = "def f():\n    \"\"\"  \"\"\"\n",
            .wanted = "def f():\n    \"\"\" \"\"\"\n",
        },
        .{
            .source = "def f():\n    \"\"\"\n\n    Doc.   \n\n    \"\"\"\n",
            .wanted = "def f():\n    \"\"\"\n\n    Doc.\n\n    \"\"\"\n",
        },
        .{
            .source = "def f():\n    \"\"\"\u{a0}Doc.\u{3000}\"\"\"\n",
            .wanted = "def f():\n    \"\"\"Doc.\"\"\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a concatenated docstring is trimmed at both ends" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n    '  one ' ' two  '\n",
            .wanted = "def f():\n    \"one  two\"\n",
        },
        .{
            .source = "class A:\n    ('  one ' ' two  ')\n    x = 1\n",
            .wanted = "class A:\n    \"one  two\"\n\n    x = 1\n",
        },
        .{
            .source = "def f():\n    ('one \\\\' 'two\\\\')\n",
            .wanted = "def f():\n    \"one \\\\two\\\\\"\n",
        },
        .{
            .source = "def f():\n    ('one'  # c\n     'two')\n",
            .wanted = "def f():\n    (\n        \"one\"  # c\n        \"two\"\n    )\n",
        },
        .{
            .source = "class A:\n    r'one ' 'two '\n    x = 1\n",
            .wanted = "class A:\n    r\"one \" \"two \"\n\n    x = 1\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "parts that cannot be joined into a docstring are parenthesized once they break" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n    \"\"\"one\n    two\"\"\" \"three\"\n",
            .wanted = "def f():\n" ++
                "    (\n" ++
                "        \"\"\"one\n" ++
                "    two\"\"\"\n" ++
                "        \"three\"\n" ++
                "    )\n",
        },
        .{
            .source = "def f():\n    r\"one\" \\\n        \"two\"\n",
            .wanted = "def f():\n    (\n        r\"one\"\n        \"two\"\n    )\n",
        },
        .{
            .source = "x = 1\nr\"one\" \\\n    \"two\"\n",
            .wanted = "x = 1\nr\"one\" \"two\"\n",
        },
        .{
            .source = "def f():\n" ++
                "    r\"one\" \"two aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaa\"\n",
        },
        .{
            .source = "def f():\n" ++
                "    r\"one\" \"two aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaa\"\n",
        },
        .{
            .source = "def f():\n" ++
                "    r\"one\" \"two aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"  # bbbbb" ++
                "bbbbbbbbbbbbbbbbbb\n",
        },
        .{
            .source = "def f():\n" ++
                "    r\"one\" \"two aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"  # bbbbb" ++
                "bbbbbbbbbbbbbbbbbbb\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a tab in a string is as wide as an indentation level" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = \"a\taaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaa\"\n",
        },
        .{
            .source = "x = \"a\taaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaa\"\n",
        },
        .{
            .source = "x = f(\"\taaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "\", bbbbbbbbbbbbbbbbb, c)\n",
            .wanted = "x = f(\n" ++
                "    \"\taaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"" ++
                ",\n" ++
                "    bbbbbbbbbbbbbbbbb,\n" ++
                "    c,\n" ++
                ")\n",
        },
        .{
            .source = "x = f(\"\taaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "\", bbbbbbbbbbbbbbbbbb, c)\n",
            .wanted = "x = f(\n" ++
                "    \"\taaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"" ++
                ",\n" ++
                "    bbbbbbbbbbbbbbbbbb,\n" ++
                "    c,\n" ++
                ")\n",
        },
        .{
            .source = "x = [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, \"" ++
                "\x1f\x1f\u{2630}\", bbbbbbbbbbb]\n",
        },
        .{
            .source = "x = [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, \"" ++
                "\x1f\x1f\u{2630}\", bbbbbbbbbbbb]\n",
        },
        .{
            .source = "x = [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, \"" ++
                "\x1f\x1f\u{2630}\", bbbbbbbbbbbbb]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

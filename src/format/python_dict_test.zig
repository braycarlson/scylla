const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a concatenated dict key joins only when the value's opening bracket fits" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaa\": {\"a\"},\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaa\": {\"a\"},\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaaa\": {\"a\"},\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaaaa\": {\"a\"},\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaa\": f(\"a\"),\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaa\": f(\"a\"),\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaaa\": f(\"a\"),\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaaaa\": f(\"a\"),\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaa\": [\"a\", \"b\"],\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaaa\": [\"a\", \"b\"],\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaaaa\": [\"a\", \"b\"],\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaa\": (\"a\", \"b\"),\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaaa\": (\"a\", \"b\"),\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaaaa\": (\"a\", \"b\"),\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaaa\": [m] for m in y\n" ++
                "}\n",
            .wanted = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaaa\": [m]\n" ++
                "    for m in y\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaaa\": a if b else c\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaaaa\": v,\n" ++
                "}\n",
        },
        .{
            .source = "skips = {\n" ++
                "    \"MySQL doesn't support functional indexes on a function that \"\n" ++
                "    \"returns aaaaaaaaaaaaaa\" + b: {\"a\"},\n" ++
                "}\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment before a dict key leaves the key's operators on one line" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = {\n    1: 2,  # c\n    a + b: [m],\n}\n",
        },
        .{
            .source = "x = {\n    # c\n    a + b: (m),\n}\n",
        },
        .{
            .source = "x = {  # c\n    a + b: [m],\n}\n",
        },
        .{
            .source = "x = {\n    \"a\": 1,  # first\n    \"b\" + c: [d],\n}\n",
        },
        .{
            .source = "x = {\n    # c\n    \"%s\" % name: [value],\n}\n",
        },
        .{
            .source = "x = {\n    # c\n    a + b: [m]\n    for m in y\n}\n",
        },
        .{
            .source = "x = {\n" ++
                "    1: 2,  # c\n" ++
                "    a + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb: [m],\n" ++
                "}\n",
            .wanted = "x = {\n" ++
                "    1: 2,  # c\n" ++
                "    a + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb: [\n" ++
                "        m\n" ++
                "    ],\n" ++
                "}\n",
        },
        .{
            .source = "x = {\n" ++
                "    1: 2,  # c\n" ++
                "    a + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb: [m],\n" ++
                "}\n",
            .wanted = "x = {\n" ++
                "    1: 2,  # c\n" ++
                "    a + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbb: [\n" ++
                "        m\n" ++
                "    ],\n" ++
                "}\n",
        },
        .{
            .source = "x = {\n" ++
                "    1: 2,  # c\n" ++
                "    a + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb: [m],\n" ++
                "}\n",
            .wanted = "x = {\n" ++
                "    1: 2,  # c\n" ++
                "    a\n" ++
                "    + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb: [\n" ++
                "        m\n" ++
                "    ],\n" ++
                "}\n",
        },
        .{
            .source = "x = {\n    1: 2,  # c\n    a + b: [m],  # d\n    c - d: {m: 1},\n}\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a forced break inside a dict key still splits the key's operators" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = {\n    # c\n    f(a,) + g(b): [m],\n}\n",
            .wanted = "x = {\n    # c\n    f(\n        a,\n    )\n    + g(b): [m],\n}\n",
        },
        .{
            .source = "x = {\n    f(  # c\na) + g(b): [m],\n}\n",
            .wanted = "x = {\n    f(  # c\n        a\n    )\n    + g(b): [m],\n}\n",
        },
        .{
            .source = "x = {  # c\n    \"\"\"a\n    b\"\"\" + c: [d]\n}\n",
            .wanted = "x = {  # c\n    \"\"\"a\n    b\"\"\"\n    + c: [d]\n}\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

const std = @import("std");
const Case = @import("python_test.zig").Case;
const Kind = @import("../syntax.zig").python.Kind;
const Runner = @import("python_test.zig").Runner;
const Token = @import("../syntax.zig").Token;
const python = @import("python.zig");

test "a commented slice trailer splits earlier brackets in parenthesized clauses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = a[b:c][d:e  # c\n]\n",
            .wanted = "x = a[\n    b:c\n][\n    d:e  # c\n]\n",
        },
        .{ .source = "x = a(b)[d:e  # c\n]\n", .wanted = "x = a(\n    b\n)[\n    d:e  # c\n]\n" },
        .{
            .source = "x = a[b][d][f:g  # c\n]\n",
            .wanted = "x = a[\n    b\n][\n    d\n][\n    f:g  # c\n]\n",
        },
        .{
            .source = "def f():\n    return a(b)[d:e  # c\n    ]\n",
            .wanted = "def f():\n    return a(\n        b\n    )[\n        d:e  # c\n    ]\n",
        },
        .{
            .source = "for y in a(b)[d:e  # c\n]:\n    pass\n",
            .wanted = "for y in a(\n    b\n)[\n    d:e  # c\n]:\n    pass\n",
        },
        .{ .source = "a(b)[d:e  # c\n]\n", .wanted = "a(b)[\n    d:e  # c\n]\n" },
        .{ .source = "x = y = a(b)[d:e  # c\n]\n", .wanted = "x = y = a(b)[\n    d:e  # c\n]\n" },
        .{
            .source = "f(a(b)[d:e  # c\n])\n",
            .wanted = "f(\n    a(b)[\n        d:e  # c\n    ]\n)\n",
        },
        .{ .source = "x = a(b)[d:e:f  # c\n]\n", .wanted = "x = a(b)[\n    d:e:f  # c\n]\n" },
        .{ .source = "x = a(b)[d:  # c\ne]\n", .wanted = "x = a(b)[\n    d:  # c\n    e\n]\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a concatenated operand followed by a comment joins across logical and binary operators" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a40 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const b40 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";

    const cases = [_]Case{
        .{
            .source = "z = (\"a\" \"b\" # c\n and b)\n",
            .wanted = "z = (\n    \"ab\"  # c\n    and b\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\"  # c\n and \"d\" \"e\")\n",
            .wanted = "z = (\n    \"ab\"  # c\n    and \"de\"\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\"  # c\n + b)\n",
            .wanted = "z = (\n    \"ab\" + b  # c\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\"  # c\n + y + z)\n",
            .wanted = "z = (\n    \"ab\" + y + z  # c\n)\n",
        },
        .{
            .source = "z = (\"" ++ a40 ++ "\" \"" ++ b40 ++ "\"  # c\n + b)\n",
            .wanted = "z = (\n    \"" ++ a40 ++ "\"\n    \"" ++ b40 ++ "\" + b  # c\n)\n",
        },
        .{
            .source = "z = (\"" ++ a40 ++ "\" \"" ++ b40 ++ "\"  # cccccc\n and b)\n",
            .wanted = "z = (\n    \"" ++ a40 ++ "\"\n    \"" ++ b40 ++
                "\"  # cccccc\n    and b\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a concatenated value with a comment picks the first layout that fits" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const b58 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
    const b60 = b58 ++ "bb";
    const b63 = b60 ++ "bbb";
    const d73 = "ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd";
    const d75 = d73 ++ "dd";
    const b80 = b60 ++ "bbbbbbbbbbbbbbbbbbbb";
    const c12 = "cccccccccccc";
    const in_wanted = "z: int = (\n    \"aaaa" ++ b60 ++ "\"  # " ++ c12 ++ "\n)\n";

    const cases = [_]Case{
        .{
            .source = "z: int = \"aaaa\" \"" ++ b60 ++ "\"  # " ++ c12 ++ "\n",
            .wanted = in_wanted,
        },
        .{
            .source = "z: int = (\"aaaa\" \"" ++ b60 ++ "\")  # " ++ c12 ++ "\n",
            .wanted = in_wanted,
        },
        .{
            .source = "z: int = (\"aaaa\" \"" ++ b60 ++ "\"  # " ++ c12 ++ "\n)\n",
            .wanted = in_wanted,
        },
        .{
            .source = "z: int = \"aaaa\" \"" ++ b63 ++ "\"  # " ++ c12 ++ "\n",
            .wanted = "z: int = (\n    \"aaaa\"\n    \"" ++ b63 ++ "\"\n)  # " ++ c12 ++ "\n",
        },
        .{
            .source = "def f():\n    x = 'a' '" ++ d73 ++ "'  # c\n",
            .wanted = "def f():\n    x = (\n        \"a\"\n        \"" ++ d73 ++
                "\"\n    )  # c\n",
        },
        .{
            .source = "def f():\n    return \"aaaa\" \"" ++ b58 ++ "\"  # " ++ c12 ++ "\n",
            .wanted = "def f():\n    return (\n        \"aaaa" ++ b58 ++
                "\"  # " ++ c12 ++ "\n    )\n",
        },
        .{
            .source = "def f():\n    \"\"\"doc\"\"\"\n    \"a\" \"" ++ d75 ++
                "\"  # cccccccccc\n",
            .wanted = "def f():\n    \"\"\"doc\"\"\"\n    \"a" ++ d75 ++ "\"  # cccccccccc\n",
        },
        .{
            .source = "z: int = \"aaaa\" \"" ++ b80 ++ "\"\n",
            .wanted = "z: int = (\n    \"aaaa\"\n    \"" ++ b80 ++ "\"\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after a concatenated callee rides the call as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d74 = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd";
    const d78 = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd";
    const d80 = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd";

    const cases = [_]Case{
        .{
            .source = "x = ('s' 't'  # c\n(" ++ d80 ++ "))\n",
            .wanted = "x = \"st\"(  # c\n    " ++ d80 ++ "\n)\n",
        },
        .{ .source = "x = ('s' 't'  # c\n(d))\n", .wanted = "x = (\n    \"st\"(d)  # c\n)\n" },
        .{ .source = "x = ('s' 't'\n# c\n[d])\n", .wanted = "x = \"st\"[\n    # c\n    d\n]\n" },
        .{
            .source = "x = a['s' 't'  # c\n(d):d]\n",
            .wanted = "x = a[\n    \"st\"(  # c\n        d\n    ) : d\n]\n",
        },
        .{ .source = "f(a='s' 't'  # c\n(d))\n", .wanted = "f(\n    a=\"st\"(d)  # c\n)\n" },
        .{
            .source = "def f():\n    yield ('s' 't'  # c\n    (d))\n",
            .wanted = "def f():\n    yield (\n        \"st\"(d)  # c\n    )\n",
        },
        .{
            .source = "with ('s' 't'\n# c\n[d]) as c:\n    pass\n",
            .wanted = "with \"st\"[\n    # c\n    d\n] as c:\n    pass\n",
        },
        .{
            .source = "async def f():\n    x = await ('s' 't'\n    # c\n    [d])\n",
            .wanted = "async def f():\n    x = await \"st\"[\n        # c\n        d\n    ]\n",
        },
        .{
            .source = "x = ('s' 't'  # c\n(" ++ d78 ++ ", e))\n",
            .wanted = "x = \"st\"(  # c\n    " ++ d78 ++ ",\n    e,\n)\n",
        },
        .{
            .source = "def f():\n    return ('s' 't'  # c\n    (" ++ d74 ++ ", e))\n",
            .wanted = "def f():\n    return \"st\"(  # c\n        " ++ d74 ++
                ",\n        e,\n    )\n",
        },
        .{
            .source = "x = ('s' 't'  # c\n[" ++ d78 ++ ", e])\n",
            .wanted = "x = \"st\"[  # c\n    " ++ d78 ++ ",\n    e,\n]\n",
        },
        .{
            .source = "x = ('s' 't'  # c\n(d, e))\n",
            .wanted = "x = (\n    \"st\"(d, e)  # c\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a joined concatenation with a trailer is not a split" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a30 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const a50 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const b30 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
    const b50 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
    const d26 = "dddddddddddddddddddddddddd";

    const cases = [_]Case{
        .{ .source = "x = 's' 't'[  # c\n    d]\n", .wanted = "x = \"st\"[  # c\n    d\n]\n" },
        .{
            .source = "x = a + 's' 't'[  # c\n    d]\n",
            .wanted = "x = (\n    a\n    + \"st\"[  # c\n        d\n    ]\n)\n",
        },
        .{
            .source = "def f():\n    yield a and 's' 't'[  # c\n        d]\n",
            .wanted = "def f():\n    yield (\n        a\n" ++
                "        and \"st\"[  # c\n            d\n        ]\n" ++ "    )\n",
        },
        .{
            .source = "x = e + '" ++ a50 ++ "' '" ++ b50 ++ "'[d]\n",
            .wanted = "x = (\n    e\n    + \"" ++ a50 ++ "\"\n    \"" ++ b50 ++ "\"[d]\n)\n",
        },
        .{
            .source = "x = '" ++ a50 ++ "' '" ++ b50 ++ "'[d] + e\n",
            .wanted = "x = (\n    \"" ++ a50 ++ "\"\n    \"" ++ b50 ++ "\"[d]\n    + e\n)\n",
        },
        .{
            .source = "def f() -> ('s' 't'\n# c\n[d]): pass\n",
            .wanted = "def f() -> \"st\"[\n    # c\n    d\n]:\n    pass\n",
        },
        .{
            .source = "with ('s' 't'\n# c\n[d]) as c:\n    pass\n",
            .wanted = "with \"st\"[\n    # c\n    d\n] as c:\n    pass\n",
        },
        .{
            .source = "return_value = '" ++ a30 ++ "' '" ++ b30 ++ "12345678'[" ++ d26 ++
                "]\n",
            .wanted = "return_value = \"" ++ a30 ++ b30 ++ "12345678\"[\n    " ++ d26 ++
                "\n]\n",
        },
        .{
            .source = "def f() -> ('" ++ a30 ++ "' '" ++ b30 ++
                "12345678901234'\n# c\n[d]): pass\n",
            .wanted = "def f() -> \"" ++ a30 ++ b30 ++
                "12345678901234\"[\n    # c\n    d\n]:\n    pass\n",
        },
        .{
            .source = "if '" ++ a30 ++ "' '" ++ b30 ++ "12345678901234567890'[d]: pass\n",
            .wanted = "if \"" ++ a30 ++ b30 ++ "12345678901234567890\"[\n    d\n]:\n    pass\n",
        },
        .{
            .source = "return_value = '" ++ a30 ++ "' '" ++ b30 ++ "1234567'." ++ d26 ++
                "()\n",
            .wanted = "return_value = (\n    \"" ++ a30 ++ "\"\n    \"" ++ b30 ++
                "1234567\"." ++ d26 ++ "()\n)\n",
        },
        .{
            .source = "def f():\n    if v:\n        if v:\n            if v:\n" ++
                "                raise E(\"Expected RFC2231 char/lang encoding \"\n" ++
                "                    \"delimiter, but found {}\".format(value))\n",
            .wanted = "def f():\n    if v:\n        if v:\n            if v:\n" ++
                "                raise E(\n" ++
                "                    \"Expected RFC2231 char/lang encoding \"\n" ++
                "                    \"delimiter, but found {}\".format(value)\n" ++
                "                )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented concatenation before an operator floats its comment as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "z = (\"a\" \"b\"\n# c\n+ y)\n",
            .wanted = "z = (\n    \"ab\" + y\n    # c\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\"  # c\n# d\n+ y)\n",
            .wanted = "z = (\n    \"ab\" + y  # c\n    # d\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\"\n# c\n+ \"d\" \"e\")\n",
            .wanted = "z = (\n    \"a\"\n    \"b\" + \"d\"\n    # c\n    \"e\"\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\"\n# c\n+ y, b)\n",
            .wanted = "z = (\n    \"ab\" + y,\n    # c\n    b,\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\"\n# c\n+ y if c else d)\n",
            .wanted = "z = (\n    \"ab\" + y\n    # c\n    if c\n    else d\n)\n",
        },
        .{
            .source = "z = (not \"a\" \"b\"\n# c\n+ y)\n",
            .wanted = "z = (\n    not \"ab\" + y\n    # c\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\"\n# c\n== y)\n",
            .wanted = "z = (\n    \"ab\" == y\n    # c\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\"\n# c\n** y)\n",
            .wanted = "z = (\n    \"ab\" ** y\n    # c\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\" and  # c\ny)\n",
            .wanted = "z = (\n    \"ab\"  # c\n    and y\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\" +\n# c\ny)\n",
            .wanted = "z = (\n    \"a\"\n    \"b\" +\n    # c\n    y\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\" +  # c\n# d\ny, b)\n",
            .wanted = "z = (\n    \"a\"\n    \"b\" +  # c\n    # d\n    y,\n    b,\n)\n",
        },
        .{
            .source = "z = (-\"a\" \"b\" +  # c\ny)\n",
            .wanted = "z = (\n    -\"ab\"  # c\n    + y\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented concatenation after an operator flushes its comment as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const y80 = "yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy";

    const cases = [_]Case{
        .{
            .source = "z = (x + \"a\" \"b\"  # c\n+ y)\n",
            .wanted = "z = (\n    x + \"a\"\n    \"b\"  # c\n     + y\n)\n",
        },
        .{
            .source = "z = (x + \"a\" \"b\"\n# c\n+ y)\n",
            .wanted = "z = (\n    x + \"a\"\n    \"b\"\n    # c\n     + y\n)\n",
        },
        .{
            .source = "z = (x + \"a\" \"b\"  # c\n# d\n+ y)\n",
            .wanted = "z = (\n    x + \"a\"\n    \"b\"  # c\n    # d\n     + y\n)\n",
        },
        .{
            .source = "z = (x + \"a\" \"b\" +  # c\ny)\n",
            .wanted = "z = (\n    x + \"a\"\n    \"b\"  # c\n     + y\n)\n",
        },
        .{
            .source = "z = (x + \"a\" \"b\"  # c\n+\n# d\ny)\n",
            .wanted = "z = (\n    x + \"a\"\n    \"b\"  # c\n     +\n    # d\n    y\n)\n",
        },
        .{
            .source = "z = (x + \"a\" \"b\" +  # c\n# d\ny)\n",
            .wanted = "z = (\n    x + \"a\"\n    \"b\"  # c\n     +\n    # d\n    y\n)\n",
        },
        .{
            .source = "z = (x + \"a\" \"b\"  # c\n+ " ++ y80 ++ ")\n",
            .wanted = "z = (\n    x + \"a\"\n    \"b\"  # c\n     + " ++ y80 ++ "\n)\n",
        },
        .{
            .source = "z = (x == \"a\" \"b\"  # c\n+ y)\n",
            .wanted = "z = (\n    x == \"a\"\n    \"b\"  # c\n     + y\n)\n",
        },
        .{
            .source = "z = (x not in \"a\" \"b\"  # c\nnot in y)\n",
            .wanted = "z = (\n    x not in \"a\"\n    \"b\"  # c\n     not in y\n)\n",
        },
        .{
            .source = "z = (x ** \"a\" \"b\"  # c\n** y)\n",
            .wanted = "z = (\n    x ** \"a\"\n    \"b\"  # c\n     ** y\n)\n",
        },
        .{
            .source = "z = (x + \"a\" \"b\"  # c\n+ y == w)\n",
            .wanted = "z = (\n    x + \"a\"\n    \"b\"  # c\n     + y == w\n)\n",
        },
        .{
            .source = "z = (x + \"a\" \"b\"  # c\n+  # d\ny)\n",
            .wanted = "z = (\n    x + \"a\"\n    \"b\"  # c\n    +  # d\n    y\n)\n",
        },
        .{
            .source = "f(x + \"a\" \"b\"  # c\n+ y)\n",
            .wanted = "f(\n    x + \"a\"\n    \"b\"  # c\n     + y\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented concatenation in a logical chain joins in its own group" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d34 = "dddddddddddddddddddddddddddddddddd";

    const cases = [_]Case{
        .{
            .source = "z = (x and \"a\" \"b\"\n# c\n+ y)\n",
            .wanted = "z = (\n    x\n    and \"ab\"\n    # c\n    + y\n)\n",
        },
        .{
            .source = "z = (x or \"a\" \"b\"  # c\n+ y)\n",
            .wanted = "z = (\n    x\n    or \"ab\"  # c\n    + y\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\"\n# c\n+ y and z)\n",
            .wanted = "z = (\n    \"ab\"\n    # c\n    + y\n    and z\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\"  # c\n+ y or z)\n",
            .wanted = "z = (\n    \"ab\"  # c\n    + y\n    or z\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\" +\n# c\ny and z)\n",
            .wanted = "z = (\n    \"ab\"\n    +\n    # c\n    y\n    and z\n)\n",
        },
        .{
            .source = "z = (x or \"a\" \"b\" +  # c\ny)\n",
            .wanted = "z = (\n    x\n    or \"ab\"  # c\n    + y\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\" +  # c\ny or w)\n",
            .wanted = "z = (\n    \"ab\"  # c\n    + y\n    or w\n)\n",
        },
        .{
            .source = "f(x or \"" ++ d34 ++ "\" \"" ++ d34 ++ "\"  # cccccc\nor y)\n",
            .wanted = "f(\n    x\n    or \"" ++ d34 ++ d34 ++ "\"  # cccccc\n    or y\n)\n",
        },
        .{
            .source = "z = (~\"a\" \"b\" +\n# c\ny)\n",
            .wanted = "z = (\n    ~\"ab\"\n    +\n    # c\n    y\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\" not in  # c\n# d\ny, b)\n",
            .wanted = "z = (\n    \"a\"\n    \"b\" not in  # c\n    # d\n    y,\n    b,\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\" is not\n# c\ny)\n",
            .wanted = "z = (\n    \"a\"\n    \"b\" is not\n    # c\n    y\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented slice nested in a later trailer or under a prefix splits earlier brackets" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = a(b)[d[f:g  # c\n]]\n",
            .wanted = "x = a(\n    b\n)[\n    d[\n        f:g  # c\n    ]\n]\n",
        },
        .{
            .source = "x = a(b)[d[f:g\n# c\n]]\n",
            .wanted = "x = a(\n    b\n)[\n    d[\n        f:g\n        # c\n    ]\n]\n",
        },
        .{
            .source = "x = a(b)[d, f[g:h  # c\n]]\n",
            .wanted = "x = a(\n    b\n)[\n    d,\n    f[\n        g:h  # c\n    ],\n]\n",
        },
        .{
            .source = "x = a(b)(d[f:g  # c\n])\n",
            .wanted = "x = a(\n    b\n)(\n    d[\n        f:g  # c\n    ]\n)\n",
        },
        .{
            .source = "x = a(b).e(d[f:g  # c\n])\n",
            .wanted = "x = a(\n    b\n).e(\n    d[\n        f:g  # c\n    ]\n)\n",
        },
        .{
            .source = "x = a(b)[d[f  # c\n:g]]\n",
            .wanted = "x = a(\n    b\n)[\n    d[\n        f  # c\n        :g\n    ]\n]\n",
        },
        .{
            .source = "x = a(b)[d[  # c\nf:g]]\n",
            .wanted = "x = a(\n    b\n)[\n    d[  # c\n        f:g\n    ]\n]\n",
        },
        .{
            .source = "def f():\n    return a(b)[d[f:g  # c\n    ]]\n",
            .wanted = "def f():\n    return a(\n        b\n    )[\n        d[\n" ++
                "            f:g  # c\n        ]\n    ]\n",
        },
        .{
            .source = "x = a(b)[d[f:  # c\ng]]\n",
            .wanted = "x = a(b)[\n    d[\n        f:  # c\n        g\n    ]\n]\n",
        },
        .{
            .source = "x = a(b)[d[e  # c\n]]\n",
            .wanted = "x = a(b)[\n    d[\n        e  # c\n    ]\n]\n",
        },
        .{
            .source = "f(a(b)[d[f:g  # c\n]])\n",
            .wanted = "f(\n    a(b)[\n        d[\n            f:g  # c\n        ]\n    ]\n)\n",
        },
        .{
            .source = "x = y = -a(b)[d:e  # c\n]\n",
            .wanted = "x = y = -a(\n    b\n)[\n    d:e  # c\n]\n",
        },
        .{
            .source = "x = y = not a(b)[d:e\n# c\n]\n",
            .wanted = "x = y = not a(\n    b\n)[\n    d:e\n    # c\n]\n",
        },
        .{ .source = "x = y = a(b)[d:e  # c\n]\n", .wanted = "x = y = a(b)[\n    d:e  # c\n]\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment pending at a slice bound parenthesizes a message or a with target as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "assert m, a[d:e  # c\n]\n",
            .wanted = "assert m, (\n    a[\n        d:e  # c\n    ]\n)\n",
        },
        .{
            .source = "assert m, a(b  # c\n)[d:e]\n",
            .wanted = "assert m, (\n    a(\n        b  # c\n    )[d:e]\n)\n",
        },
        .{
            .source = "assert m, a[d:e\n# c\n]\n",
            .wanted = "assert m, (\n    a[\n        d:e\n        # c\n    ]\n)\n",
        },
        .{
            .source = "assert m, a[d\n# c\n:e]\n",
            .wanted = "assert m, (\n    a[\n        d\n        # c\n        :e\n    ]\n)\n",
        },
        .{
            .source = "assert m, a[  # c\n:e]\n",
            .wanted = "assert m, (\n    a[  # c\n        :e\n    ]\n)\n",
        },
        .{
            .source = "assert m, f(x=a[d:e  # c\n])\n",
            .wanted = "assert m, (\n    f(\n        x=a[\n" ++
                "            d:e  # c\n        ]\n    )\n)\n",
        },
        .{
            .source = "assert m, not a(b)[d:e  # c\n]\n",
            .wanted = "assert m, (\n    not a(b)[\n        d:e  # c\n    ]\n)\n",
        },
        .{
            .source = "with a[d:e  # c\n] as y:\n    pass\n",
            .wanted = "with (\n    a[\n        d:e  # c\n    ] as y\n):\n    pass\n",
        },
        .{ .source = "assert m, a[d  # c\n]\n", .wanted = "assert m, a[\n    d  # c\n]\n" },
        .{
            .source = "assert m, a[d:e](b  # c\n)\n",
            .wanted = "assert m, a[d:e](\n    b  # c\n)\n",
        },
        .{
            .source = "assert m, a[d:  # c\ne]\n",
            .wanted = "assert m, a[\n    d:  # c\n    e\n]\n",
        },
        .{ .source = "assert m, a[d::e  # c\n]\n", .wanted = "assert m, a[\n    d::e  # c\n]\n" },
        .{
            .source = "assert m, a[b, d:e  # c\n]\n",
            .wanted = "assert m, a[\n    b, d:e  # c\n]\n",
        },
        .{
            .source = "assert m, a(\n# c\nb)[d:e]\n",
            .wanted = "assert m, a(\n    # c\n    b\n)[d:e]\n",
        },
        .{
            .source = "assert m, (a)(b)[d:e  # c\n]\n",
            .wanted = "assert m, (a)(b)[\n    d:e  # c\n]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment pending at a slice bound parenthesizes a lambda, an annotation or an operand" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = lambda: a[d:e  # c\n]\n",
            .wanted = "x = (\n    lambda: a[\n        d:e  # c\n    ]\n)\n",
        },
        .{
            .source = "x = lambda: 1 + a[d:e  # c\n]\n",
            .wanted = "x = (\n    lambda: (\n        1\n        + a[\n" ++
                "            d:e  # c\n        ]\n    )\n)\n",
        },
        .{
            .source = "def f():\n    return lambda: a(b  # c\n    )[d:e]\n",
            .wanted = "def f():\n    return (\n        lambda: a(\n" ++
                "            b  # c\n        )[d:e]\n    )\n",
        },
        .{
            .source = "x += lambda: a[d:e  # c\n]\n",
            .wanted = "x += (\n    lambda: a[\n        d:e  # c\n    ]\n)\n",
        },
        .{
            .source = "def f() -> a(b)[d:e  # c\n](g): pass\n",
            .wanted = "def f() -> (\n    a(b)[\n        d:e  # c\n    ](g)\n):\n    pass\n",
        },
        .{
            .source = "x = 1 + a(b)[d:e  # c\n](g)\n",
            .wanted = "x = (\n    1\n    + a(b)[\n        d:e  # c\n    ](g)\n)\n",
        },
        .{
            .source = "x = (a)(b)[d:e  # c\n] + 1\n",
            .wanted = "x = (\n    (a)(b)[\n        d:e  # c\n    ]\n    + 1\n)\n",
        },
        .{ .source = "x = lambda: a[d  # c\n]\n", .wanted = "x = lambda: a[\n    d  # c\n]\n" },
        .{ .source = "x = 1 + a(d  # c\n)\n", .wanted = "x = 1 + a(\n    d  # c\n)\n" },
        .{ .source = "x = a(b  # c\n)[d:e]\n", .wanted = "x = a(\n    b  # c\n)[d:e]\n" },
        .{
            .source = "def f(x) -> a[d:e  # c\n]: pass\n",
            .wanted = "def f(\n    x,\n) -> a[\n    d:e  # c\n]:\n    pass\n",
        },
        .{
            .source = "f(x=lambda: a[d:e  # c\n])\n",
            .wanted = "f(\n    x=lambda: a[\n        d:e  # c\n    ]\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after an operand in a collection element is measured with it as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a38 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const b38 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
    const d38 = "dddddddddddddddddddddddddddddddddddddd";

    const cases = [_]Case{
        .{
            .source = "z = (" ++ a38 ++ " + " ++ b38 ++ "  # cccccc\nand y, b)\n",
            .wanted = "z = (\n    " ++ a38 ++ "\n    + " ++ b38 ++
                "  # cccccc\n    and y,\n    b,\n)\n",
        },
        .{
            .source = "z = (" ++ a38 ++ " + " ++ b38 ++ "  # cccccc\nif y else w, b)\n",
            .wanted = "z = (\n    " ++ a38 ++ "\n    + " ++ b38 ++
                "  # cccccc\n    if y\n    else w,\n    b,\n)\n",
        },
        .{
            .source = "z = [" ++ a38 ++ " + " ++ b38 ++ "  # cccccc\nand y, b]\n",
            .wanted = "z = [\n    " ++ a38 ++ "\n    + " ++ b38 ++
                "  # cccccc\n    and y,\n    b,\n]\n",
        },
        .{
            .source = "f(" ++ a38 ++ " + " ++ b38 ++ "  # cccccc\nand y, b)\n",
            .wanted = "f(\n    " ++ a38 ++ "\n    + " ++ b38 ++
                "  # cccccc\n    and y,\n    b,\n)\n",
        },
        .{
            .source = "z = (\"" ++ d38 ++ "\" \"" ++ d38 ++ "\"  # cccccc\nand y, b)\n",
            .wanted = "z = (\n    \"" ++ d38 ++ "\"\n    \"" ++ d38 ++
                "\"  # cccccc\n    and y,\n    b,\n)\n",
        },
        .{
            .source = "z = (\"" ++ d38 ++ "\" \"" ++ d38 ++ "\"  # cccccc\nif y else w, b)\n",
            .wanted = "z = (\n    \"" ++ d38 ++ "\"\n    \"" ++ d38 ++
                "\"  # cccccc\n    if y\n    else w,\n    b,\n)\n",
        },
        .{
            .source = "z = (y and " ++ a38 ++ " + " ++ b38 ++ "  # cccccc\nand w, b)\n",
            .wanted = "z = (\n    y\n    and " ++ a38 ++ "\n    + " ++ b38 ++
                "  # cccccc\n    and w,\n    b,\n)\n",
        },
        .{
            .source = "z = (not " ++ a38 ++ " + " ++ b38 ++ "  # cccccc\nand y, b)\n",
            .wanted = "z = (\n    not " ++ a38 ++ "\n    + " ++ b38 ++
                "  # cccccc\n    and y,\n    b,\n)\n",
        },
        .{
            .source = "z = (" ++ a38 ++ "(" ++ b38 ++ ")  # cccccc\nand y, b)\n",
            .wanted = "z = (\n    " ++ a38 ++ "(\n        " ++ b38 ++
                "\n    )  # cccccc\n    and y,\n    b,\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after an operand in a value, a return or a call is measured with it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a38 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const b38 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";

    const cases = [_]Case{
        .{
            .source = "z = {k: " ++ a38 ++ " + " ++ b38 ++ "  # cccccc\nand y, j: b}\n",
            .wanted = "z = {\n    k: " ++ a38 ++ "\n    + " ++ b38 ++
                "  # cccccc\n    and y,\n    j: b,\n}\n",
        },
        .{
            .source = "z = (" ++ a38 ++ " * " ++ b38 ++ "  # cccccc\n+ y, b)\n",
            .wanted = "z = (\n    " ++ a38 ++ "\n    * " ++ b38 ++
                "  # cccccc\n    + y,\n    b,\n)\n",
        },
        .{
            .source = "z = (" ++ a38 ++ " + " ++ b38 ++ "  # cccccc\n< y, b)\n",
            .wanted = "z = (\n    " ++ a38 ++ "\n    + " ++ b38 ++
                "  # cccccc\n    < y,\n    b,\n)\n",
        },
        .{
            .source = "z = (" ++ a38 ++ " + " ++ b38 ++ " + x  # cccccc\nand y, b)\n",
            .wanted = "z = (\n    " ++ a38 ++ "\n    + " ++ b38 ++
                "\n    + x  # cccccc\n    and y,\n    b,\n)\n",
        },
        .{
            .source = "def f():\n    return (" ++ a38 ++ " + " ++ b38 ++
                "  # cccccc\n    and y, b)\n",
            .wanted = "def f():\n    return (\n        " ++ a38 ++ "\n        + " ++ b38 ++
                "  # cccccc\n        and y,\n        b,\n    )\n",
        },
        .{
            .source = "z = (a + b  # c\nand y, b)\n",
            .wanted = "z = (\n    a + b  # c\n    and y,\n    b,\n)\n",
        },
        .{
            .source = "z = (x, " ++ a38 ++ " + " ++ b38 ++ "  # cccccc\n)\n",
            .wanted = "z = (\n    x,\n    " ++ a38 ++ "\n    + " ++ b38 ++ ",  # cccccc\n)\n",
        },
        .{
            .source = "z = (x + \"a\" \"b\"  # c\n+ y, b)\n",
            .wanted = "z = (\n    x + \"a\"\n    \"b\"  # c\n     + y,\n    b,\n)\n",
        },
        .{
            .source = "z = (" ++ a38 ++ " + " ++ b38 ++ "  # cccccc\nor y)\n",
            .wanted = "z = (\n    " ++ a38 ++ "\n    + " ++ b38 ++ "  # cccccc\n    or y\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after an operator that starts its line stays on that line as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "z = (x\n+ # c\ny)\n", .wanted = "z = (\n    x\n    +  # c\n    y\n)\n" },
        .{
            .source = "z = (x + y  # c\n+  # d\nw)\n",
            .wanted = "z = (\n    x\n    + y  # c\n    +  # d\n    w\n)\n",
        },
        .{
            .source = "z = (x\n+  # c\ny, b)\n",
            .wanted = "z = (\n    x\n    +  # c\n    y,\n    b,\n)\n",
        },
        .{ .source = "f(x\n+  # c\ny)\n", .wanted = "f(\n    x\n    +  # c\n    y\n)\n" },
        .{
            .source = "z = (x\n*  # c\ny + w)\n",
            .wanted = "z = (\n    x\n    *  # c\n    y\n    + w\n)\n",
        },
        .{
            .source = "z = (x\n+  # c\n# d\ny)\n",
            .wanted = "z = (\n    x\n    +  # c\n    # d\n    y\n)\n",
        },
        .{ .source = "z = (x\n**  # c\ny)\n", .wanted = "z = (\n    x\n    **  # c\n    y\n)\n" },
        .{ .source = "x = (\n    a\n    +  # c\n    b\n)\n" },
        .{
            .source = "z = (x  # e\n+  # c\ny)\n",
            .wanted = "z = (\n    x  # e\n    +  # c\n    y\n)\n",
        },
        .{
            .source = "z = (lambda: x\n+  # c\ny)\n",
            .wanted = "z = lambda: (\n    x\n    +  # c\n    y\n)\n",
        },
        .{ .source = "z = (x\nand  # c\ny)\n", .wanted = "z = (\n    x  # c\n    and y\n)\n" },
        .{ .source = "z = (x\n==  # c\ny)\n", .wanted = "z = (\n    x  # c\n    == y\n)\n" },
        .{ .source = "z = (x +  # c\ny)\n", .wanted = "z = (\n    x  # c\n    + y\n)\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after an operator stays with it past parentheses and concatenations" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "z = ((x\n) +  # c\ny)\n",
            .wanted = "z = (\n    (x)\n    +  # c\n    y\n)\n",
        },
        .{
            .source = "z = ((x\n)\n+  # c\ny)\n",
            .wanted = "z = (\n    (x)\n    +  # c\n    y\n)\n",
        },
        .{
            .source = "z = (a ** (x\n) **  # c\ny)\n",
            .wanted = "z = (\n    a\n    ** (x)\n    **  # c\n    y\n)\n",
        },
        .{
            .source = "z = (not (x\n) +  # c\ny)\n",
            .wanted = "z = (\n    not (x)\n    +  # c\n    y\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\"\n+  # c\ny)\n",
            .wanted = "z = (\n    \"a\"\n    \"b\"\n    +  # c\n    y\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\"\n+  # c\ny * w)\n",
            .wanted = "z = (\n    \"a\"\n    \"b\"\n    +  # c\n    y\n    * w\n)\n",
        },
        .{
            .source = "z = (x + \"a\" \"b\"\n+  # c\ny)\n",
            .wanted = "z = (\n    x + \"a\"\n    \"b\"\n    +  # c\n    y\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\" +\n# d\ny * w)\n",
            .wanted = "z = (\n    \"a\"\n    \"b\" +\n    # d\n    y\n    * w\n)\n",
        },
        .{
            .source = "z = (w * (x\n) +  # c\ny)\n",
            .wanted = "z = (\n    w * (x)  # c\n    + y\n)\n",
        },
        .{ .source = "z = (f(x\n) +  # c\ny)\n", .wanted = "z = (\n    f(x)  # c\n    + y\n)\n" },
        .{
            .source = "z = (\"a\" \"b\"\n+  # c\n# d\ny)\n",
            .wanted = "z = (\n    \"a\"\n    \"b\" +  # c\n    # d\n    y\n)\n",
        },
        .{
            .source = "z = (\"a\" \"b\"\n+  # c\ny * w + v)\n",
            .wanted = "z = (\n    \"a\"\n    \"b\"\n    +  # c\n    y * w\n    + v\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "prior_token_before and part_before return token zero" {
    const tokens = [_]Token{
        .{ .kind = .identifier, .length = 1, .offset = 0 },
        .{ .kind = .{ .punctuation = .star }, .length = 1, .offset = 2 },
        .{ .kind = .string, .length = 3, .offset = 4 },
    };

    const raw = [_]Kind{ .identifier, .star, .string_plain };
    var emitter: python.Emitter = undefined;

    emitter.raw = &raw;
    emitter.tokens = &tokens;

    try std.testing.expectEqual(@as(?u32, 0), emitter.prior_token_before(1));
    try std.testing.expectEqual(@as(?u32, 0), emitter.part_before(1));
    try std.testing.expectEqual(@as(?u32, null), emitter.prior_token(.{ .end = 1, .start = 0 }));
    try std.testing.expectEqual(@as(?u32, null), emitter.prior_token_before(0));
}

test "an implicit concatenation stops at a statement boundary before a string statement" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = \"a\" \"b\"\n\"c\"\n", .wanted = "x = \"ab\"\n\"c\"\n" },
        .{ .source = "x = a + \"a\" \"b\"\n\"c\"\n", .wanted = "x = a + \"ab\"\n\"c\"\n" },
        .{ .source = "x = a + \"a\" f\"{b}\"\n\"c\"\n", .wanted = "x = a + f\"a{b}\"\n\"c\"\n" },
        .{ .source = "x = a + \"{\" \"b\"\n\"c\"\n", .wanted = "x = a + \"{b\"\n\"c\"\n" },
        .{ .source = "x = \"a\" + \"b\"\n\"c\" \"d\"\n", .wanted = "x = \"a\" + \"b\"\n\"cd\"\n" },
        .{ .source = "x = a + \"a\"\nf\"{b}\" \"c\"\n", .wanted = "x = a + \"a\"\nf\"{b}c\"\n" },
        .{ .source = "x = a + \"a\"\n\"b\"\n" },
        .{ .source = "x = \"a\" \"b\"  # c\n\"c\"\n", .wanted = "x = \"ab\"  # c\n\"c\"\n" },
        .{ .source = "x = \"a\" \"b\"\n# c\n\"c\"\n", .wanted = "x = \"ab\"\n# c\n\"c\"\n" },
        .{ .source = "x = \"a\"  # c\n\"b\" \"c\"\n", .wanted = "x = \"a\"  # c\n\"bc\"\n" },
        .{ .source = "x = \"a\"\n# c\n\"b\" \"c\"\n", .wanted = "x = \"a\"\n# c\n\"bc\"\n" },
        .{ .source = "x = \"a\" \\\n    \"b\"\n\"c\"\n", .wanted = "x = \"ab\"\n\"c\"\n" },
        .{ .source = "\"a\" \"b\"\n\"c\" \"d\"\n", .wanted = "\"ab\"\n\n\"cd\"\n" },
        .{
            .source = "def f():\n    \"doc\"\n    \"a\" \"b\"\n",
            .wanted = "def f():\n    \"doc\"\n    \"ab\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a concatenation under a logical chain or prefix joins before its operator" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d80 = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd";

    const cases = [_]Case{
        .{
            .source = "x = e and \"a\" \"b\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    e\n    and \"ab\"\n    + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = e or \"a\" \"b\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    e\n    or \"ab\"\n    + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = -\"a\" \"b\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    -\"ab\"\n    + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = +\"a\" \"b\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    +\"ab\"\n    + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = ~\"a\" \"b\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    ~\"ab\"\n    + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "async def f():\n    x = await \"a\" \"b\" + " ++ d80 ++ "\n",
            .wanted = "async def f():\n    x = (\n        await \"ab\"\n        + " ++ d80 ++
                "\n    )\n",
        },
        .{
            .source = "async def f():\n    x = await \"a\" \"b\" ** " ++ d80 ++ "\n",
            .wanted = "async def f():\n    x = (\n        await \"ab\"\n        ** " ++ d80 ++
                "\n    )\n",
        },
        .{
            .source = "x = -\"a\" \"b\" ** " ++ d80 ++ "\n",
            .wanted = "x = -(\n    \"a\"\n    \"b\"\n    ** " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = e and -\"a\" \"b\" ** " ++ d80 ++ "\n",
            .wanted = "x = e and -(\n    \"a\"\n    \"b\"\n    ** " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = e and -" ++ d80 ++ " ** \"a\" \"b\"\n",
            .wanted = "x = e and -(\n    " ++ d80 ++ "\n    ** \"a\"\n    \"b\"\n)\n",
        },
        .{
            .source = "x = not \"a\" \"b\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    not \"a\"\n    \"b\"\n    + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = e and not \"a\" \"b\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    e\n    and not \"a\"\n    \"b\"\n    + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = not \"a\" \"b\" + " ++ d80 ++ " and e\n",
            .wanted = "x = (\n    not \"a\"\n    \"b\"\n    + " ++ d80 ++ "\n    and e\n)\n",
        },
        .{
            .source = "x = not e and \"a\" \"b\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    not e\n    and \"ab\"\n    + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "e and f\nx = \"a\" \"b\" + " ++ d80 ++ "\n",
            .wanted = "e and f\nx = (\n    \"a\"\n    \"b\"\n    + " ++ d80 ++ "\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a logical or prefixed concatenation respects widths, raw parts and statements" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a37 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const a38 = a37 ++ "a";
    const a39 = a38 ++ "a";
    const a40 = a39 ++ "a";
    const a41 = a40 ++ "a";
    const a42 = a41 ++ "a";
    const a45 = a42 ++ "aaa";
    const b37 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
    const b38 = b37 ++ "b";
    const b39 = b38 ++ "b";
    const b40 = b39 ++ "b";
    const b45 = b40 ++ "bbbbb";
    const d80 = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd";

    const cases = [_]Case{
        .{
            .source = "x = e and \"" ++ a39 ++ "\" \"" ++ b39 ++ "\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    e\n    and \"" ++ a39 ++ b39 ++ "\"\n    + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = e and \"" ++ a40 ++ "\" \"" ++ b39 ++ "\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    e\n    and \"" ++ a40 ++ "\"\n    \"" ++ b39 ++
                "\"\n    + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = -\"" ++ a41 ++ "\" \"" ++ b40 ++ "\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    -\"" ++ a41 ++ b40 ++ "\"\n    + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = -\"" ++ a42 ++ "\" \"" ++ b40 ++ "\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    -\"" ++ a42 ++ "\"\n    \"" ++ b40 ++ "\"\n    + " ++ d80 ++
                "\n)\n",
        },
        .{
            .source = "x = e and r\"" ++ a37 ++ "\" \"" ++ b37 ++ "\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    e\n    and r\"" ++ a37 ++ "\" \"" ++ b37 ++ "\"\n    + " ++
                d80 ++ "\n)\n",
        },
        .{
            .source = "x = e and r\"" ++ a38 ++ "\" \"" ++ b37 ++ "\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    e\n    and r\"" ++ a38 ++ "\"\n    \"" ++ b37 ++
                "\"\n    + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = -r\"" ++ a40 ++ "\" \"" ++ b37 ++ "\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    -r\"" ++ a40 ++ "\" \"" ++ b37 ++ "\"\n    + " ++ d80 ++
                "\n)\n",
        },
        .{
            .source = "x = -r\"" ++ a40 ++ "\" \"" ++ b38 ++ "\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    -r\"" ++ a40 ++ "\"\n    \"" ++ b38 ++ "\"\n    + " ++ d80 ++
                "\n)\n",
        },
        .{
            .source = "x = " ++ d80 ++ " + -\"a\" \"b\"\n",
            .wanted = "x = (\n    " ++ d80 ++ "\n    + -\"ab\"\n)\n",
        },
        .{
            .source = "x = \"a\" \"b\" + -\"c\" \"d\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    \"a\"\n    \"b\"\n    + -\"cd\"\n    + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = e and \"a\" \"b\" * c + " ++ d80 ++ "\n",
            .wanted = "x = (\n    e\n    and \"ab\" * c\n    + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = e and f + \"a\" \"b\" + " ++ d80 ++ "\n",
            .wanted = "x = (\n    e\n    and f\n    + \"ab\"\n    + " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = \"a\" \"b\" + " ++ d80 ++ " and e\n",
            .wanted = "x = (\n    \"ab\"\n    + " ++ d80 ++ "\n    and e\n)\n",
        },
        .{
            .source = "e and \"a\" \"b\" == " ++ d80 ++ "\n",
            .wanted = "e and \"ab\" == " ++ d80 ++ "\n",
        },
        .{ .source = "-\"a\" \"b\" == " ++ d80 ++ "\n", .wanted = "-\"ab\" == " ++ d80 ++ "\n" },
        .{ .source = "not \"a\" \"b\" == " ++ d80 ++ "\n" },
        .{
            .source = "e and \"" ++ a45 ++ "\" \"" ++ b45 ++ "\" == " ++ d80 ++ "\n",
            .wanted = "e and \"" ++ a45 ++ b45 ++ "\" == " ++ d80 ++ "\n",
        },
        .{ .source = "e and r\"a\" \"b\" == " ++ d80 ++ "\n" },
        .{
            .source = "x = (e and \"a\"  # c\n\"b\" + c)\n",
            .wanted = "x = (\n    e\n    and \"a\"  # c\n    \"b\"\n    + c\n)\n",
        },
        .{
            .source = "x = (e and \"a\"  # c\n\"b\" * c + d)\n",
            .wanted = "x = (\n    e\n    and \"a\"  # c\n    \"b\"\n    * c\n    + d\n)\n",
        },
        .{
            .source = "x = (e and \"a\"  # c\n\"b\" + c * d)\n",
            .wanted = "x = (\n    e\n    and \"a\"  # c\n    \"b\"\n    + c * d\n)\n",
        },
        .{
            .source = "x = (-\"a\"  # c\n\"b\" + c)\n",
            .wanted = "x = (\n    -\"a\"  # c\n    \"b\"\n    + c\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a raw or triple-quoted concatenation before a trailer stays together" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a36 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const a37 = a36 ++ "a";
    const a39 = a37 ++ "aa";
    const a40 = a39 ++ "a";
    const b36 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
    const b38 = b36 ++ "bb";
    const b39 = b38 ++ "b";
    const b40 = b39 ++ "b";
    const d80 = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd";

    const cases = [_]Case{
        .{
            .source = "x = r's' 't'[  # c\n    d\n]\n",
            .wanted = "x = r\"s\" \"t\"[  # c\n    d\n]\n",
        },
        .{
            .source = "x = '''s''' 't'[  # c\n    d\n]\n",
            .wanted = "x = \"\"\"s\"\"\" \"t\"[  # c\n    d\n]\n",
        },
        .{ .source = "x = r's' 't'[d,]\n", .wanted = "x = r\"s\" \"t\"[d,]\n" },
        .{
            .source = "x = rf's{a}' 't'[  # c\n    d\n]\n",
            .wanted = "x = rf\"s{a}\" \"t\"[  # c\n    d\n]\n",
        },
        .{
            .source = "x = 's' r't'[  # c\n    d\n]\n",
            .wanted = "x = \"s\" r\"t\"[  # c\n    d\n]\n",
        },
        .{
            .source = "x = r'" ++ a39 ++ "' '" ++ b38 ++ "'(" ++ d80 ++ ")\n",
            .wanted = "x = r\"" ++ a39 ++ "\" \"" ++ b38 ++ "\"(\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "x = r'" ++ a39 ++ "' '" ++ b39 ++ "'(" ++ d80 ++ ")\n",
            .wanted = "x = (\n    r\"" ++ a39 ++ "\"\n    \"" ++ b39 ++ "\"(\n        " ++
                d80 ++ "\n    )\n)\n",
        },
        .{
            .source = "x = r'" ++ a36 ++ "' '" ++ b36 ++ "'[  # c\n    d\n]\n",
            .wanted = "x = r\"" ++ a36 ++ "\" \"" ++ b36 ++ "\"[  # c\n    d\n]\n",
        },
        .{
            .source = "x = r'" ++ a37 ++ "' '" ++ b36 ++ "'[  # c\n    d\n]\n",
            .wanted = "x = (\n    r\"" ++ a37 ++ "\"\n    \"" ++ b36 ++
                "\"[  # c\n        d\n    ]\n)\n",
        },
        .{
            .source = "f(r'" ++ a36 ++ "' '" ++ b36 ++ "'[  # c\n    d\n])\n",
            .wanted = "f(\n    r\"" ++ a36 ++ "\" \"" ++ b36 ++
                "\"[  # c\n        d\n    ]\n)\n",
        },
        .{
            .source = "f(r'" ++ a37 ++ "' '" ++ b36 ++ "'[  # c\n    d\n])\n",
            .wanted = "f(\n    r\"" ++ a37 ++ "\"\n    \"" ++ b36 ++
                "\"[  # c\n        d\n    ]\n)\n",
        },
        .{
            .source = "x = '''a\nb''' 'c'[  # c\n    d\n]\n",
            .wanted = "x = (\n    \"\"\"a\nb\"\"\"\n    \"c\"[  # c\n        d\n    ]\n)\n",
        },
        .{
            .source = "x = a + r's' 't'[  # c\n    d\n]\n",
            .wanted = "x = (\n    a\n    + r\"s\" \"t\"[  # c\n        d\n    ]\n)\n",
        },
        .{
            .source = "x = a + r'" ++ a40 ++ "' '" ++ b40 ++ "'[d]\n",
            .wanted = "x = (\n    a\n    + r\"" ++ a40 ++ "\"\n    \"" ++ b40 ++ "\"[d]\n)\n",
        },
        .{
            .source = "x = r's' 't'(d) ** " ++ d80 ++ "\n",
            .wanted = "x = (\n    r\"s\" \"t\"(d)\n    ** " ++ d80 ++ "\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a raw or triple-quoted concatenation formats return annotations and fluent chains" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a35 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const a36 = a35 ++ "a";
    const a37 = a36 ++ "a";
    const a38 = a37 ++ "a";
    const b35 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
    const b36 = b35 ++ "b";
    const b38 = b36 ++ "bb";
    const d80 = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd";

    const cases = [_]Case{
        .{
            .source = "def f(x) -> r's' 't'[  # c\n    d\n]: pass\n",
            .wanted = "def f(x) -> r\"s\" \"t\"[  # c\n    d\n]:\n    pass\n",
        },
        .{
            .source = "def f(x) -> r'" ++ a36 ++ "' '" ++ b35 ++ "'[  # c\n    d\n]: pass\n",
            .wanted = "def f(\n    x,\n) -> r\"" ++ a36 ++ "\" \"" ++ b35 ++
                "\"[  # c\n    d\n]:\n    pass\n",
        },
        .{
            .source = "def f(x) -> r'" ++ a36 ++ "' '" ++ b36 ++ "'[  # c\n    d\n]: pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    r\"" ++ a36 ++ "\" \"" ++ b36 ++
                "\"[  # c\n        d\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> r'" ++ a37 ++ "' '" ++ b36 ++ "'[  # c\n    d\n]: pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    r\"" ++ a37 ++ "\"\n    \"" ++ b36 ++
                "\"[  # c\n        d\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> (r's' 't'.b(c).d(  # c\n    e\n).f(g)): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    r\"s\" \"t\".b(c)\n    .d(  # c\n" ++
                "        e\n    )\n    .f(g)\n):\n    pass\n",
        },
        .{
            .source = "def f(x) -> ('''s''' 't'.b(c).d(  # c\n    e\n).f(g)): pass\n",
            .wanted = "def f(\n    x,\n) -> (\n    \"\"\"s\"\"\" \"t\".b(c)\n" ++
                "    .d(  # c\n        e\n    )\n    .f(g)\n):\n    pass\n",
        },
        .{
            .source = "x = r'" ++ a35 ++ "' '" ++ b35 ++ "'.b(c).d(  # c\n    e\n).f(g)\n",
            .wanted = "x = (\n    r\"" ++ a35 ++ "\" \"" ++ b35 ++
                "\".b(c)\n    .d(  # c\n        e\n    )\n    .f(g)\n)\n",
        },
        .{
            .source = "x = r'" ++ a38 ++ "' '" ++ b38 ++ "'.b(c).d(  # c\n    e\n).f(g)\n",
            .wanted = "x = (\n    r\"" ++ a38 ++ "\"\n    \"" ++ b38 ++
                "\".b(c)\n    .d(  # c\n        e\n    )\n    .f(g)\n)\n",
        },
        .{
            .source = "x = (r's' 't'  # a\n[d])\n",
            .wanted = "x = (\n    r\"s\" \"t\"[d]  # a\n)\n",
        },
        .{
            .source = "x = (r's' 't'  # a\n[" ++ d80 ++ "])\n",
            .wanted = "x = r\"s\" \"t\"[  # a\n    " ++ d80 ++ "\n]\n",
        },
        .{
            .source = "x = (r's' 't'\n# a\n[d])\n",
            .wanted = "x = r\"s\" \"t\"[\n    # a\n    d\n]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an await over an implicit concatenation parenthesizes past the line width" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a40 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const b42 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
    const b43 = b42 ++ "b";
    const d70 = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd";
    const d74 = d70 ++ "dddd";
    const d79 = d74 ++ "ddddd";
    const d80 = d79 ++ "d";
    const d83 = d80 ++ "ddd";
    const d84 = d83 ++ "d";
    const join_over_want = "await \"ab\" == " ++ d84 ++ "\n";

    const cases = [_]Case{
        .{ .source = "await \"a\" \"b\" == " ++ d84 ++ "\n", .wanted = join_over_want },
        .{ .source = "await (\n    \"ab\"\n) == " ++ d84 ++ "\n", .wanted = join_over_want },
        .{
            .source = "await \"a\" \"b\" == " ++ d83 ++ "\n",
            .wanted = "await (\n    \"ab\"\n) == " ++ d83 ++ "\n",
        },
        .{
            .source = "async def f():\n    await \"a\" \"b\" == " ++ d80 ++ "\n",
            .wanted = "async def f():\n    await \"ab\" == " ++ d80 ++ "\n",
        },
        .{
            .source = "async def f():\n    await \"a\" \"b\" == " ++ d79 ++ "\n",
            .wanted = "async def f():\n    await (\n        \"ab\"\n    ) == " ++ d79 ++ "\n",
        },
        .{
            .source = "await r\"a\" \"b\" == " ++ d84 ++ "\n",
            .wanted = "await (\n    r\"a\" \"b\"\n) == " ++ d84 ++ "\n",
        },
        .{
            .source = "async def f():\n    await r\"a\" \"b\" == " ++ d80 ++ "\n",
            .wanted = "async def f():\n    await (\n        r\"a\" \"b\"\n    ) == " ++
                d80 ++ "\n",
        },
        .{ .source = "await r\"a\" \"b\" == " ++ d70 ++ "\n" },
        .{
            .source = "await r\"a\" \"b\" == " ++ d74 ++ "\n",
            .wanted = "await (\n    r\"a\" \"b\"\n) == " ++ d74 ++ "\n",
        },
        .{
            .source = "await \"\"\"a\"\"\" \"b\" == " ++ d84 ++ "\n",
            .wanted = "await (\n    \"\"\"a\"\"\" \"b\"\n) == " ++ d84 ++ "\n",
        },
        .{
            .source = "await \"" ++ a40 ++ "\" \"" ++ b42 ++ "\" == " ++ d84 ++ "\n",
            .wanted = "await \"" ++ a40 ++ b42 ++ "\" == " ++ d84 ++ "\n",
        },
        .{
            .source = "await \"" ++ a40 ++ "\" \"" ++ b43 ++ "\" == " ++ d84 ++ "\n",
            .wanted = "await (\n    \"" ++ a40 ++ "\"\n    \"" ++ b43 ++ "\"\n) == " ++
                d84 ++ "\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an await over a trailed concatenation parenthesizes when its closing line overflows" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const d80 = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd";
    const d83 = d80 ++ "ddd";
    const d84 = d83 ++ "d";

    const cases = [_]Case{
        .{
            .source = "await r\"a\" \"b\"(c) == " ++ d84 ++ "\n",
            .wanted = "await (\n    r\"a\" \"b\"(c)\n) == " ++ d84 ++ "\n",
        },
        .{
            .source = "await r\"a\" \"b\"(c) == " ++ d83 ++ "\n",
            .wanted = "await r\"a\" \"b\"(\n    c\n) == " ++ d83 ++ "\n",
        },
        .{
            .source = "await r\"a\" \"b\".upper() == " ++ d84 ++ "\n",
            .wanted = "await (\n    r\"a\" \"b\".upper()\n) == " ++ d84 ++ "\n",
        },
        .{
            .source = "await (r\"a\" \"b\"(" ++ d80 ++ "))\n",
            .wanted = "await r\"a\" \"b\"(\n    " ++ d80 ++ "\n)\n",
        },
        .{
            .source = "async def f():\n    await (a) and " ++ d84 ++ "\n",
            .wanted = "async def f():\n    await a and " ++ d84 ++ "\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an unjoinable multiline concatenation keeps its parentheses across statement contexts" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = (\n    r\"\\d\"\n    \"\\n\"\n)\n" },
        .{ .source = "x = (\n    \"a\"\n    r\"\\d\"\n)\n" },
        .{ .source = "x = (\n    \"\"\"a\"\"\"\n    \"b\"\n)\n" },
        .{ .source = "x = (\n    \"a\"\n    \"\"\"b\"\"\"\n)\n" },
        .{ .source = "x += (\n    r\"\\d\"\n    \"\\n\"\n)\n" },
        .{ .source = "x: (\n    r\"\\d\"\n    \"\\n\"\n) = 1\n" },
        .{ .source = "def f() -> (\n    r\"\\d\"\n    \"\\n\"\n):\n    pass\n" },
        .{ .source = "def f():\n    return (\n        r\"\\d\"\n        \"\\n\"\n    )\n" },
        .{ .source = "for x in (\n    \"\"\"a\"\"\"\n    \"b\"\n):\n    pass\n" },
        .{ .source = "with (\n    r\"\\d\"\n    \"\\n\"\n):\n    pass\n" },
        .{
            .source = "with (\n    a,\n    (\n        r\"\\d\"\n        \"\\n\"\n    ),\n" ++
                "):\n    pass\n",
        },
        .{ .source = "while (\n    r\"\\d\"\n    \"\\n\"\n):\n    pass\n" },
        .{ .source = "if (\n    r\"\\d\"\n    \"\\n\"\n):\n    pass\n" },
        .{ .source = "async def f():\n    await (\n        r\"\\d\"\n        \"\\n\"\n    )\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an unjoinable multiline concatenation keeps parens in expressions, docstrings, and yields" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "(\n    r\"\\d\"\n    \"\\n\"\n)\n" },
        .{ .source = "def f():\n    (\n        r\"\\d\"\n        \"\\n\"\n    )\n" },
        .{ .source = "def f():\n    (\n        \"\"\"a\"\"\"\n        \"b\"\n    )\n" },
        .{
            .source = "def f():\n    ((\n        r\"\\d\"\n        \"\\n\"\n    ))\n",
            .wanted = "def f():\n    (\n        r\"\\d\"\n        \"\\n\"\n    )\n",
        },
        .{
            .source = "x = ((\n    r\"\\d\"\n    \"\\n\"\n))\n",
            .wanted = "x = (\n    r\"\\d\"\n    \"\\n\"\n)\n",
        },
        .{ .source = "x = (\n    rf\"{a}\"\n    \"b\"\n)\n" },
        .{ .source = "x = (\n    rb\"\\d\"\n    b\"\\n\"\n)\n" },
        .{ .source = "def f():\n    x = (\n        yield r\"\\d\"\n        \"\\n\"\n    )\n" },
        .{ .source = "x = (r\"\\d\" \"\\n\")\n", .wanted = "x = r\"\\d\" \"\\n\"\n" },
        .{ .source = "x = (\"\"\"a\"\"\" \"b\")\n", .wanted = "x = \"\"\"a\"\"\" \"b\"\n" },
        .{ .source = "x = (\n    \"a\"\n    \"b\"\n)\n", .wanted = "x = \"ab\"\n" },
        .{
            .source = "x = (f(\n    \"a\"\n    r\"b\"\n))\n",
            .wanted = "x = f(\n    \"a\"\n    r\"b\"\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "triple quotes, commented concatenations, trailing commas and hugged strings match ruff" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a71 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const a70 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";

    const cases = [_]Case{
        .{
            .source = "def f():\n    '''a \\\" b'''\n",
            .wanted = "def f():\n    \"\"\"a \\\" b\"\"\"\n",
        },
        .{
            .source = "x = '''a \"b\\\"'''\n",
            .wanted = "x = \"\"\"a \"b\\\"\"\"\"\n",
        },
        .{
            .source = "def f():\n    '''a \"b\" '''\n",
            .wanted = "def f():\n    \"\"\"a \"b\" \"\"\"\n",
        },
        .{ .source = "x = '''a \"'''\n" },
        .{ .source = "x = '''a \\\\\"'''\n" },
        .{
            .source = "x = '''a \\\\\\\"'''\n",
            .wanted = "x = \"\"\"a \\\\\\\"\"\"\"\n",
        },
        .{
            .source = "x = [\n    \"a\" \"b\"  # c\n    \"d\",\n]\n",
            .wanted = "x = [\n    \"a\"\n    \"b\"  # c\n    \"d\",\n]\n",
        },
        .{
            .source = "f(\n    \"a\" \"b\"\n    # c\n    \"d\",\n    x,\n)\n",
            .wanted = "f(\n    \"a\"\n    \"b\"\n    # c\n    \"d\",\n    x,\n)\n",
        },
        .{
            .source = "f(\n    a,\n    \"" ++ a71 ++ " \"\n    \"bbb\" % text\n)\n",
            .wanted = "f(\n    a,\n    \"" ++ a71 ++ " \"\n    \"bbb\" % text,\n)\n",
        },
        .{
            .source = "f(\n    a,\n    \"" ++ a70 ++ " \"\n    \"bbb\" % text\n)\n",
            .wanted = "f(\n    a,\n    \"" ++ a70 ++ " bbb\" % text,\n)\n",
        },
        .{
            .source = "content = f((\"\"\"a\nb\"\"\"))\n",
            .wanted = "content = f(\n    (\n        \"\"\"a\nb\"\"\"\n    )\n)\n",
        },
        .{
            .source = "content = f(\n    (\"\"\"a\nb\"\"\")\n)\n",
            .wanted = "content = f(\n    (\n        \"\"\"a\nb\"\"\"\n    )\n)\n",
        },
        .{
            .source = "content = obj.f((f\"\"\"a\n{b}\"\"\"))\n",
            .wanted = "content = obj.f(\n    (\n        f\"\"\"a\n{b}\"\"\"\n    )\n)\n",
        },
        .{
            .source = "content = f(((\"\"\"a\nb\"\"\")))\n",
            .wanted = "content = f(\n    (\n        \"\"\"a\nb\"\"\"\n    )\n)\n",
        },
        .{ .source = "content = f(\n    (\n        \"\"\"a\nb\"\"\"\n    )\n)\n" },
        .{
            .source = "content = f((\n    \"\"\"a\nb\"\"\"\n))\n",
            .wanted = "content = f(\n    (\n        \"\"\"a\nb\"\"\"\n    )\n)\n",
        },
        .{
            .source = "content = f(\n\"\"\"a\nb\"\"\")\n",
            .wanted = "content = f(\n    \"\"\"a\nb\"\"\"\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an operator comment after an implicit string concatenation moves before the operator" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const a70: [70]u8 = @splat('a');
    const a71: [71]u8 = @splat('a');
    const rhs = "long_call_name_here(aaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbb, ccccccccccccccccc)";

    const cases = [_]Case{
        .{
            .source = "x = (\"aaa\"  # c1\n    \"bbb\" +  # c2\n    " ++ rhs ++ ")\n",
            .wanted = "x = (\n    \"aaa\"  # c1\n    \"bbb\"  # c2\n    + " ++ rhs ++ "\n)\n",
        },
        .{
            .source = "x = (\"aaa\"\n    \"bbb\" +  # c2\n    " ++ rhs ++ ")\n",
            .wanted = "x = (\n    \"aaa\"\n    \"bbb\"  # c2\n    + " ++ rhs ++ "\n)\n",
        },
        .{
            .source = "x = (\"aaa\"  # c1\n    \"bbb\" %  # c2\n    " ++ rhs ++ ")\n",
            .wanted = "x = (\n    \"aaa\"  # c1\n    \"bbb\"  # c2\n    % " ++ rhs ++ "\n)\n",
        },
        .{
            .source = "x = (\"aaa\"  # c1\n    \"bbb\" ==  # c2\n    " ++ rhs ++ ")\n",
            .wanted = "x = (\n    \"aaa\"  # c1\n    \"bbb\"  # c2\n    == " ++ rhs ++ "\n)\n",
        },
        .{
            .source = "x = (\"aaa\"  # c1\n    \"bbb\" if  # c2\n    " ++ rhs ++ " else \"ccc\")\n",
            .wanted = "x = (\n    \"aaa\"  # c1\n    \"bbb\"\n    # c2\n    if " ++ rhs ++
                "\n    else \"ccc\"\n)\n",
        },
        .{
            .source = "f(\"aaa\"  # c1\n    \"bbb\" +  # c2\n    " ++ rhs ++ ")\n",
            .wanted = "f(\n    \"aaa\"  # c1\n    \"bbb\"  # c2\n    + " ++ rhs ++ "\n)\n",
        },
        .{
            .source = "x = (\"aaa\"  # c1\n    \"bbb\" +  # c2\n    " ++ a70 ++ ")\n",
            .wanted = "x = (\n    \"aaa\"  # c1\n    \"bbb\" + " ++ a70 ++ "  # c2\n)\n",
        },
        .{
            .source = "x = (\"aaa\"  # c1\n    \"bbb\" +  # c2\n    " ++ a71 ++ ")\n",
            .wanted = "x = (\n    \"aaa\"  # c1\n    \"bbb\"  # c2\n    + " ++ a71 ++ "\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a long implicit string concatenation formats cleanly and idempotently" {
    const gpa = std.testing.allocator;
    var runner: Runner = undefined;

    try runner.init(gpa);
    defer runner.deinit(gpa);

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var wanted: std.ArrayList(u8) = .empty;
    defer wanted.deinit(gpa);

    try source.appendSlice(gpa, "x = (");
    try wanted.appendSlice(gpa, "x = (\n");

    for (0..250) |index| {
        if (index > 0) try source.append(gpa, ' ');

        try source.print(gpa, "'s{d}'", .{index});
        try wanted.print(gpa, "    \"s{d}\"\n", .{index});
    }

    try source.appendSlice(gpa, ")\n");
    try wanted.appendSlice(gpa, ")\n");

    try std.testing.expectEqualStrings(wanted.items, try runner.format(source.items));
    try std.testing.expectEqualStrings(wanted.items, try runner.format(wanted.items));
}

test "adjacent strings in an assert test stand beside a parenthesized message" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "assert (a(\"s\" \"t\")), (c)\n", .wanted = "assert a(\"st\"), c\n" },
        .{ .source = "assert a(\"s\" \"t\"), (c)\n", .wanted = "assert a(\"st\"), c\n" },
        .{ .source = "assert \"s\" \"t\" in b, (c)\n", .wanted = "assert \"st\" in b, c\n" },
        .{ .source = "assert (x == \"s\" \"t\"), (c)\n", .wanted = "assert x == \"st\", c\n" },
        .{ .source = "assert a([\"s\" \"t\"]), (c)\n", .wanted = "assert a([\"st\"]), c\n" },
        .{
            .source = "assert a(\"s\" \"t\"), (\"m\" \"n\")\n",
            .wanted = "assert a(\"st\"), \"mn\"\n",
        },
        .{
            .source = "assert a(\"s\" \"t\") == 1, (f\"m {n}\")\n",
            .wanted = "assert a(\"st\") == 1, f\"m {n}\"\n",
        },
        .{
            .source = "assert aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(\"s\" \"t\"), (cc" ++
                "cccccccccccccccccccccccccccccccccccccccc)\n",
            .wanted = "assert aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(\"st\"), (\n    c" ++
                "ccccccccccccccccccccccccccccccccccccccccc\n)\n",
        },
        .{
            .source = "assert \"ssssssssssssssssssssssssssssssssssssssss\" \"ttttttttttttttttttt" ++
                "ttttttttttttttttttttttttttttttt\" in b, (c)\n",
            .wanted = "assert (\n    \"ssssssssssssssssssssssssssssssssssssssss\"\n    \"ttttttt" ++
                "ttttttttttttttttttttttttttttttttttttttttttt\" in b\n), c\n",
        },
        .{ .source = "assert (not a(\"s\" \"t\")), (c)\n", .wanted = "assert not a(\"st\"), c\n" },
        .{
            .source = "assert \"s\" \"t\" in b, (c)  # n\n",
            .wanted = "assert \"st\" in b, c  # n\n",
        },
        .{
            .source = "assert \"s\" \"t\" in b, (  # n\n    c)\n",
            .wanted = "assert \"st\" in b, (  # n\n    c\n)\n",
        },
        .{ .source = "assert \"s\" \"t\", (\"m\" \"n\")\n", .wanted = "assert \"st\", \"mn\"\n" },
        .{
            .source = "assert a and \"s\" \"t\" in b, (f(c))\n",
            .wanted = "assert a and \"st\" in b, f(c)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "adjacent strings in a dictionary key join whatever the value holds" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = {\"s\" \"t\": u  # n\n}\n", .wanted = "x = {\n    \"st\": u  # n\n}\n" },
        .{
            .source = "x = {\"s\" \"t\": \"u\"\nr\"v\"}\n",
            .wanted = "x = {\n    \"st\": \"u\"\n    r\"v\"\n}\n",
        },
        .{
            .source = "x = {\"s\" \"t\": \"u\"  # n\n\"v\"}\n",
            .wanted = "x = {\n    \"st\": \"u\"  # n\n    \"v\"\n}\n",
        },
        .{
            .source = "x = {\"s\": \"s\" \"t\", \"s\" \"t\": \"u\"  # n\n\"v\"}\n",
            .wanted = "x = {\n    \"s\": \"st\",\n    \"st\": \"u\"  # n\n    \"v\",\n}\n",
        },
        .{
            .source = "x = {a + \"s\" \"t\": \"u\"  # n\n\"v\"}\n",
            .wanted = "x = {\n    a + \"st\": \"u\"  # n\n    \"v\"\n}\n",
        },
        .{
            .source = "x = {\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb\": \"uuuuuuuu\"  # n\n\"v\"}\n",
            .wanted = "x = {\n    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n    \"bbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb\": \"uuuuuuuu\"  # n\n    \"v\"\n}\n",
        },
        .{
            .source = "x = {\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb\": \"uuuuuuuu\"\nr\"v\"}\n",
            .wanted = "x = {\n    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbb\": \"uuuuuuuu\"\n    r\"v\"\n}\n",
        },
        .{
            .source = "x = {\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb\": \"uuuuuuuu\"\nr\"v\"}\n",
            .wanted = "x = {\n    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n    \"bbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbb\": \"uuuuuuuu\"\n    r\"v\"\n}\n",
        },
        .{
            .source = "x = {\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb\": (uuuuuuuu.aaaa  # n\n.v)}\n",
            .wanted = "x = {\n    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb\": (\n        uuuuuuuu.aaaa.v  # n\n    )\n}\n",
        },
        .{
            .source = "x = {\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb\": lambda: \"u\"  # n\n\"v\"}\n",
            .wanted = "x = {\n    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n    \"bbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbb\": lambda: (\n        \"u\"  # n\n        \"v\"\n    )\n" ++
                "}\n",
        },
        .{
            .source = "x = {\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb\": f(uuuuuuuu, r\"v\" \"s\"\nr\"z\")}\n",
            .wanted = "x = {\n    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbb\": f(\n        uuuuuuuu,\n        r\"v\"\n        \"s\"\n        r\"z" ++
                "\",\n    )\n}\n",
        },
        .{
            .source = "x = {b + \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb\": f(uuuuuuuu, r\"v\" \"s\"\nr\"z\")}\n",
            .wanted = "x = {\n    b + \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb\": f(\n        uuuuuuuu,\n        r\"v\"\n        \"s\"\n        " ++
                "r\"z\",\n    )\n}\n",
        },
        .{
            .source = "x = {b + \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbb\": f(uuuuuuuu, r\"v\" \"s\"\nr\"z\")}\n",
            .wanted = "x = {\n    b + \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n  " ++
                "  \"bbbbbbbbbbbbbbbbbbbbbbbbbb\": f(\n        uuuuuuuu,\n        r\"v\"\n      " ++
                "  \"s\"\n        r\"z\",\n    )\n}\n",
        },
        .{
            .source = "x = {b + \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\": f(uuuuuuuu)}\n",
            .wanted = "x = {\n    b + \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n  " ++
                "  \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\": f(uuuuuuuu)\n}\n",
        },
        .{
            .source = "x = {b + \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb\" + c: f(uuuuuuuu), d: \"a\" \"b\" + e}\n",
            .wanted = "x = {\n    b + \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbb\" + c: f(\n        uuuuuuuu\n    ),\n    d: \"ab\" + e,\n}\n",
        },
        .{
            .source = "x = {b + \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" \"bbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb\" + c, d + \"a\" \"b\" + e, f + \"a\" \"b\", *g}\n",
            .wanted = "x = {\n    b + \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbb\" + c,\n    d + \"ab\" + e,\n    f + \"ab\",\n    *g,\n}\n",
        },
        .{
            .source = "x = {\"s\" \"t\": u.aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(b).ccccccccccccccc" ++
                "ccccccccccccccccc(d).eeeeeeeeeeeeee(f)}\n",
            .wanted = "x = {\n    \"st\": u.aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(b)\n    .cccccccc" ++
                "cccccccccccccccccccccccc(d)\n    .eeeeeeeeeeeeee(f)\n}\n",
        },
        .{
            .source = "x = {a + \"s\" \"t\": u.aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(b).ccccccccccc" ++
                "ccccccccccccccccccccc(d).eeeeeeeeeeeeee(f)}\n",
            .wanted = "x = {\n    a + \"st\": u.aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(b)\n    .cccc" ++
                "cccccccccccccccccccccccccccc(d)\n    .eeeeeeeeeeeeee(f)\n}\n",
        },
        .{
            .source = "x = {not \"s\" \"t\": \"s\"  # n2\n\"t\"}\n",
            .wanted = "x = {\n    not \"st\": \"s\"  # n2\n    \"t\"\n}\n",
        },
        .{
            .source = "x = {\"s\" \"t\": \"s\"  # n2\n\"t\"}\n",
            .wanted = "x = {\n    \"st\": \"s\"  # n2\n    \"t\"\n}\n",
        },
        .{
            .source = "x = {a + \"s\" \"t\": \"s\"  # n2\n\"t\"}\n",
            .wanted = "x = {\n    a + \"st\": \"s\"  # n2\n    \"t\"\n}\n",
        },
        .{
            .source = "x = {a + \"s\" \"t\": d(a,)}\n",
            .wanted = "x = {\n    a + \"st\": d(\n        a,\n    )\n}\n",
        },
        .{
            .source = "x = {(a, b) + \"s\" \"t\": d(a,)}\n",
            .wanted = "x = {\n    (a, b) + \"st\": d(\n        a,\n    )\n}\n",
        },
        .{
            .source = "x = {(a, b) + (lambda: c) + \"s\" \"t\": d(a,)}\n",
            .wanted = "x = {\n    (a, b) + (lambda: c) + \"st\": d(\n        a,\n    )\n}\n",
        },
        .{
            .source = "x = {(lambda: c) + \"s\" \"t\": d(a,)}\n",
            .wanted = "x = {\n    (lambda: c) + \"st\": d(\n        a,\n    )\n}\n",
        },
        .{
            .source = "x = {(lambda: c)() + \"s\" \"t\": d(a,)}\n",
            .wanted = "x = {\n    (lambda: c)() + \"st\": d(\n        a,\n    )\n}\n",
        },
        .{
            .source = "x = {(\"s\" \"t\", b) + \"s\" \"t\": d(a,)}\n",
            .wanted = "x = {\n    (\"st\", b) + \"st\": d(\n        a,\n    )\n}\n",
        },
        .{
            .source = "x = {(\"s\" \"t\", b) + (c, \"s\"\n\"t\") + \"s\" \"t\": d(a,)}\n",
            .wanted = "x = {\n    (\"st\", b) + (c, \"st\") + \"st\": d(\n        a,\n    )\n}\n",
        },
        .{
            .source = "x = {b + (c, \"s\"\n\"t\") + \"s\" \"t\": d(a,)}\n",
            .wanted = "x = {\n    b + (c, \"st\") + \"st\": d(\n        a,\n    )\n}\n",
        },
        .{
            .source = "x = {a + \"s\" \"t\": [b,]}\n",
            .wanted = "x = {\n    a + \"st\": [\n        b,\n    ]\n}\n",
        },
        .{
            .source = "x = {a + \"s\" \"t\": \"u\"\nr\"v\"}\n",
            .wanted = "x = {\n    a + \"st\": \"u\"\n    r\"v\"\n}\n",
        },
        .{
            .source = "x = {a + \"s\" \"t\": lambda: d(a,)}\n",
            .wanted = "x = {\n    a + \"st\": lambda: d(\n        a,\n    )\n}\n",
        },
        .{
            .source = "x = {a + \"s\" \"t\": d(a  # n\n)}\n",
            .wanted = "x = {\n    a + \"st\": d(\n        a  # n\n    )\n}\n",
        },
        .{
            .source = "x = {a + \"s\" \"t\": b for b in d(a,)}\n",
            .wanted = "x = {\n    a + \"st\": b\n    for b in d(\n        a,\n    )\n}\n",
        },
        .{
            .source = "x = {not a + \"s\" \"t\": d(a,)}\n",
            .wanted = "x = {\n    not a + \"st\": d(\n        a,\n    )\n}\n",
        },
        .{
            .source = "x = {a if b + \"s\" \"t\" else c: d(a,)}\n",
            .wanted = "x = {\n    a if b + \"st\" else c: d(\n        a,\n    )\n}\n",
        },
        .{
            .source = "x = {a + \"s\" \"t\" if b else c: d(a,)}\n",
            .wanted = "x = {\n    a + \"st\" if b else c: d(\n        a,\n    )\n}\n",
        },
        .{
            .source = "x = {a if b else c + \"s\" \"t\": d(a,)}\n",
            .wanted = "x = {\n    a if b else c + \"st\": d(\n        a,\n    )\n}\n",
        },
        .{
            .source = "x = {not \"ggggg\" \"f\": lambda: \"ee\" \"ccccc\", q(): \"bb\" \"h\" % (" ++
                "not p) % \"bbbbb\" \"hhhhh\" \"aa\"}\n",
            .wanted = "x = {not \"gggggf\": lambda: \"eeccccc\", q(): \"bbh\" % (not p) % \"bbbb" ++
                "bhhhhhaa\"}\n",
        },
        .{
            .source = "x = {(not \"dd\" \"bb\") * \"ddddddddddddddddddddddddddddddddddddd\" \"gg" ++
                "ggg\": \"a\" \"c\" \"aaaaa\" * q.q(q),}\n",
            .wanted = "x = {\n    (not \"ddbb\") * \"dddddddddddddddddddddddddddddddddddddggggg" ++
                "\": \"acaaaaa\" * q.q(q),\n}\n",
        },
        .{
            .source = "x = {not [not ppppppppppp, ooooooooo]: \"a\" \"aa\" % \"ddddd\" \"ccccc\"" ++
                " % \"ggggg\" \"e\" \"ff\", q + \"cc\": not \"b\" \"ccccc\",}\n",
            .wanted = "x = {\n    not [not ppppppppppp, ooooooooo]: \"aaa\" % \"dddddccccc\" % " ++
                "\"gggggeff\",\n    q + \"cc\": not \"bccccc\",\n}\n",
        },
        .{
            .source = "x = {\"eeeee\": \"bbbbbbbbbbbbbbbb\" \"aaaaaa\" == llllllll(k and kkk, \"" ++
                "c\" or \"bbbbbbbbbb\" \"ddddd\" \"hh\") == \"ggggggggggg\",}\n",
            .wanted = "x = {\n    \"eeeee\": \"bbbbbbbbbbbbbbbb\"\n    \"aaaaaa\" == llllllll(k " ++
                "and kkk, \"c\" or \"bbbbbbbbbbdddddhh\") == \"ggggggggggg\",\n}\n",
        },
        .{
            .source = "x = {\"gggggggggggggggggg\" if qq else [lllllll * nnn * \"eeeeeeeeeeeeeee" ++
                "eeee\" \"aaaaaaa\", mmm]: \"cc\" \"eeeee\" % \"b\" \"ee\",}\n",
            .wanted = "x = {\n    \"gggggggggggggggggg\"\n    if qq\n    else [lllllll * nnn * " ++
                "\"eeeeeeeeeeeeeeeeeeeaaaaaaa\", mmm]: \"cceeeee\" % \"bee\",\n}\n",
        },
        .{
            .source = "x = {q(\"gg\" \"a\",) if n else \"hhhhh\" \"gg\": \"ccccc\" \"eeeee\", nn" ++
                "nnnnnnnn: \"aa\" == (k % mmmmmmmmmmm % n)}\n",
            .wanted = "x = {\n    q(\n        \"gga\",\n    )\n    if n\n    else \"hhhhhgg\": " ++
                "\"ccccceeeee\",\n    nnnnnnnnnn: \"aa\" == (k % mmmmmmmmmmm % n),\n}\n",
        },
        .{ .source = "x = {p: mmm}\n" },
        .{
            .source = "x = {\"ddddd\" * \"ffffff\" \"cccccc\": not \"a\"}\n",
            .wanted = "x = {\"ddddd\" * \"ffffffcccccc\": not \"a\"}\n",
        },
        .{
            .source = "x = {oo.llllll(q): \"aaaaaa\" \"e\"}\n",
            .wanted = "x = {oo.llllll(q): \"aaaaaae\"}\n",
        },
        .{
            .source = "x = {not \"aa\" \"d\": lambda: \"g\" \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbb\" \"cc\",}\n",
            .wanted = "x = {\n    not \"aad\": lambda: \"gbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbc" ++
                "c\",\n}\n",
        },
        .{
            .source = "x = {k: n * \"ccccc\" \"a\" * qqq(), qqqqqqqq(m, kkkkkkkkk): \"bbbbb\" \"" ++
                "ggggg\", \"aaaaa\" \"f\" \"ddddd\" if nnn else \"a\" \"aaaaa\": ooo() + p.lll(o" ++
                ") + \"cc\"}\n",
            .wanted = "x = {\n    k: n * \"ccccca\" * qqq(),\n    qqqqqqqq(m, kkkkkkkkk): \"bbbb" ++
                "bggggg\",\n    \"aaaaafddddd\" if nnn else \"aaaaaa\": ooo() + p.lll(o) + \"cc" ++
                "\",\n}\n",
        },
        .{
            .source = "x = {p + qqqqqqqq(q + mmm, \"gggggg\",) + o(\"hh\" \"ee\"): lambda: m, oo" ++
                "o: \"gg\" \"ggggg\" % \"ccccc\" \"dddddd\",}\n",
            .wanted = "x = {\n    p\n    + qqqqqqqq(\n        q + mmm,\n        \"gggggg\",\n   " ++
                " )\n    + o(\"hhee\"): lambda: m,\n    ooo: \"ggggggg\" % \"cccccdddddd\",\n}\n",
        },
        .{
            .source = "x = {not \"aa\" \"ccccc\": \"ccccc\" \"b\" \"e\" * \"dd\" \"b\" \"aaaaa\"" ++
                " * (\"c\" \"gg\")}\n",
            .wanted = "x = {not \"aaccccc\": \"cccccbe\" * \"ddbaaaaa\" * (\"cgg\")}\n",
        },
        .{
            .source = "x = {q() == [k or lll, lllll]: lambda: (qqqqqqqqqqq) + \"bbbbbbbbbbbbbbbb" ++
                "bbbbbbb\" \"aa\" + (nnnnnnnnnnn), \"bb\" \"aa\": \"a\",}\n",
            .wanted = "x = {\n    q() == [k or lll, lllll]: lambda: (\n        (qqqqqqqqqqq) + " ++
                "\"bbbbbbbbbbbbbbbbbbbbbbbaa\" + (nnnnnnnnnnn)\n    ),\n    \"bbaa\": \"a\",\n}" ++
                "\n",
        },
        .{
            .source = "x = {ooo: mmm[\"cc\" \"ggggg\" and \"ggggg\" \"ggggg\" \"h\"],}\n",
            .wanted = "x = {\n    ooo: mmm[\"ccggggg\" and \"ggggggggggh\"],\n}\n",
        },
        .{
            .source = "x = {\"hh\" \"bbbbb\": \"bb\" \"ggggg\",}\n",
            .wanted = "x = {\n    \"hhbbbbb\": \"bbggggg\",\n}\n",
        },
        .{
            .source = "x = {\"b\" \"bb\" % nnn(): ooo if n else \"c\", \"ggggg\" \"b\": \"fffff" ++
                "\" \"hh\" + mmm(),}\n",
            .wanted = "x = {\n    \"bbb\" % nnn(): ooo if n else \"c\",\n    \"gggggb\": \"fffff" ++
                "hh\" + mmm(),\n}\n",
        },
        .{ .source = "x = {not [k % k, pppp]: k[not m]}\n" },
        .{
            .source = "x = {k: (\"hhhhh\" \"eeeeeeeeeeeeeeeee\" + m + \"ddddd\" \"b\") or \"bbbb" ++
                "bbbbbbbbbbbbbbbb\" \"h\", n + lllll: m}\n",
            .wanted = "x = {\n    k: (\"hhhhheeeeeeeeeeeeeeeee\" + m + \"dddddb\") or \"bbbbbbbb" ++
                "bbbbbbbbbbbbh\",\n    n + lllll: m,\n}\n",
        },
        .{
            .source = "x = {\"h\" \"ggggg\" \"a\": not mm.qqq(ooo).ppppp(n).nnn(m), \"bbbbb\" \"" ++
                "b\": lambda: m.oooo(m).kkkkkkkk(llll)}\n",
            .wanted = "x = {\n    \"hggggga\": not mm.qqq(ooo).ppppp(n).nnn(m),\n    \"bbbbbb\":" ++
                " lambda: m.oooo(m).kkkkkkkk(llll),\n}\n",
        },
        .{
            .source = "x = {nnnnnnnnnnn % \"aaaaa\" \"ggggggggggggggggggggggggggg\" \"eeeeeee\":" ++
                " not o.l(m).n(ooo)}\n",
            .wanted = "x = {nnnnnnnnnnn % \"aaaaagggggggggggggggggggggggggggeeeeeee\": not o.l(m" ++
                ").n(ooo)}\n",
        },
        .{
            .source = "x = {\"bb\" + kkk + kkk(qqqqqqqqqqq and \"c\", \"aa\" \"d\"): o.k(ooooo)}\n",
            .wanted = "x = {\"bb\" + kkk + kkk(qqqqqqqqqqq and \"c\", \"aad\"): o.k(ooooo)}\n",
        },
        .{
            .source = "x = {\"f\" \"hhhhh\" == ppp.ppp(p) == \"c\": lambda: \"eeeeeeeeeeeeeeeee" ++
                "\" \"g\" == \"bb\" \"cccccccccccc\" == mmmmmmmmmmm.ooo(k).o(k),}\n",
            .wanted = "x = {\n    \"fhhhhh\" == ppp.ppp(p) == \"c\": lambda: (\n        \"eeeeee" ++
                "eeeeeeeeeeeg\" == \"bbcccccccccccc\" == mmmmmmmmmmm.ooo(k).o(k)\n    ),\n}\n",
        },
        .{
            .source = "x = {\"gg\" \"ggggg\": pppp + ooooooooooo[llllllllll], mmm: mmmmmmmmmm, n" ++
                "(not \"gggggg\" \"ee\", q + o): lambda: \"g\" \"g\"}\n",
            .wanted = "x = {\n    \"ggggggg\": pppp + ooooooooooo[llllllllll],\n    mmm: mmmmmmm" ++
                "mmm,\n    n(not \"ggggggee\", q + o): lambda: \"gg\",\n}\n",
        },
        .{
            .source = "x = {m: \"cc\" \"cc\" == ppp, m: [\"bb\" \"ee\" \"ff\" * p * nn, lll] * k" ++
                ".ooo(nnn) * \"d\", \"e\" + \"gg\" \"fffff\": \"d\" \"b\" * \"eeeeee\" * \"fffff" ++
                "\" \"c\"}\n",
            .wanted = "x = {\n    m: \"cccc\" == ppp,\n    m: [\"bbeeff\" * p * nn, lll] * k.ooo" ++
                "(nnn) * \"d\",\n    \"e\" + \"ggfffff\": \"db\" * \"eeeeee\" * \"fffffc\",\n}\n",
        },
        .{
            .source = "x = {l: \"ggggg\" \"e\" \"ff\",}\n",
            .wanted = "x = {\n    l: \"gggggeff\",\n}\n",
        },
        .{
            .source = "x = {nnnnnnnnnnn: \"e\" \"b\" \"ff\", ooo: \"e\"}\n",
            .wanted = "x = {nnnnnnnnnnn: \"ebff\", ooo: \"e\"}\n",
        },
        .{
            .source = "x = {\"hh\" \"g\" if p else qqqqqqqqqq: [q, o], l + o() + \"fffff\" \"eee" ++
                "eee\" \"e\": \"ffffff\" \"aaaaa\",}\n",
            .wanted = "x = {\n    \"hhg\" if p else qqqqqqqqqq: [q, o],\n    l + o() + \"fffffee" ++
                "eeeee\": \"ffffffaaaaa\",\n}\n",
        },
        .{
            .source = "x = {llllllllllll.pp(k): \"ee\" \"ggggg\" \"e\",}\n",
            .wanted = "x = {\n    llllllllllll.pp(k): \"eeggggge\",\n}\n",
        },
        .{
            .source = "x = {\"ggggg\" \"hhhhhhhhhhhhhhhhhhhhh\" \"gg\": lambda: k(\"gg\" \"bbbbb" ++
                "\" + \"ee\" \"bb\" + m), o: p(n and p,)}\n",
            .wanted = "x = {\n    \"ggggghhhhhhhhhhhhhhhhhhhhhgg\": lambda: k(\"ggbbbbb\" + \"ee" ++
                "bb\" + m),\n    o: p(\n        n and p,\n    ),\n}\n",
        },
        .{
            .source = "x = {\"eeeeeeeeee\" \"gg\": ooo, \"aa\" == \"hh\" \"dddddddddddd\": lll, " ++
                "\"bbbbb\" \"ff\" \"hhhhhhhhhh\" % p() % \"aaaaaaaaaaaa\" \"e\" \"ccccc\": q}\n",
            .wanted = "x = {\n    \"eeeeeeeeeegg\": ooo,\n    \"aa\" == \"hhdddddddddddd\": lll," ++
                "\n    \"bbbbbffhhhhhhhhhh\" % p() % \"aaaaaaaaaaaaeccccc\": q,\n}\n",
        },
        .{
            .source = "x = {[\"ddddddddddd\" \"aa\", qqq]: \"eeeeeeeeee\" \"hhhhhhhhhhhhhhhh\" =" ++
                "= nnnnn, not [\"e\" \"eeeee\", qqqqqqqqqq]: \"e\" \"aa\"}\n",
            .wanted = "x = {\n    [\"dddddddddddaa\", qqq]: \"eeeeeeeeeehhhhhhhhhhhhhhhh\" == nn" ++
                "nnn,\n    not [\"eeeeee\", qqqqqqqqqq]: \"eaa\",\n}\n",
        },
        .{
            .source = "x = {ppp.lll(o) + \"ccccc\" \"e\" + l(): \"bb\" \"dddddddddddd\"}\n",
            .wanted = "x = {ppp.lll(o) + \"ccccce\" + l(): \"bbdddddddddddd\"}\n",
        },
        .{
            .source = "x = {k + \"dddddd\" \"e\" \"bbbbb\" + ppp(o, k if nnn else \"ccccc\" \"ff" ++
                "\" \"ffffff\"): lambda: \"aaaaa\" \"ff\",}\n",
            .wanted = "x = {\n    k + \"ddddddebbbbb\" + ppp(o, k if nnn else \"cccccffffffff\")" ++
                ": lambda: \"aaaaaff\",\n}\n",
        },
        .{ .source = "x = {ooo.o(ooo): p.n(n).p(qqq).kkk(ppppppp)}\n" },
        .{ .source = "x = {ll if l else k: \"ffffff\"}\n" },
        .{
            .source = "x = {o: lambda: (mmm if mmmm else \"gg\"), \"b\" \"ff\" % kkk: \"eeeee\" " ++
                "if kkk else (p or \"eeeee\" \"ggggg\")}\n",
            .wanted = "x = {\n    o: lambda: mmm if mmmm else \"gg\",\n    \"bff\" % kkk: \"eeee" ++
                "e\" if kkk else (p or \"eeeeeggggg\"),\n}\n",
        },
        .{
            .source = "x = {\"aaaaaa\" \"e\": \"eeeee\" \"cccccc\" == p(\"bbbbb\" \"c\", \"ccccc" ++
                "\" \"fffff\" or \"bbbbbb\" \"cccccc\"),}\n",
            .wanted = "x = {\n    \"aaaaaae\": \"eeeeecccccc\" == p(\"bbbbbc\", \"cccccfffff\" o" ++
                "r \"bbbbbbcccccc\"),\n}\n",
        },
        .{
            .source = "x = {ppp.o(m).q(mmm): \"ee\" \"hh\" \"bbbbb\" * kkk[not ll], \"hhhhhhhhhh" ++
                "hhhhhhhhhhhhhhhhhhhh\" \"aaaaaa\" \"c\" if q else \"b\": qqqqqqqqqqq * k,}\n",
            .wanted = "x = {\n    ppp.o(m).q(mmm): \"eehhbbbbb\" * kkk[not ll],\n    \"hhhhhhhhh" ++
                "hhhhhhhhhhhhhhhhhhhhhaaaaaac\" if q else \"b\": qqqqqqqqqqq * k,\n}\n",
        },
        .{
            .source = "x = {\"b\" \"eeeeeeeeeeeeeeeeeeee\" \"hh\" % \"e\" \"bbbbb\": nnn, o.n(oo" ++
                "ooo).ooo(o).m(qqqqqqqqqqq): \"bbbbbbbbb\"}\n",
            .wanted = "x = {\n    \"beeeeeeeeeeeeeeeeeeeehh\" % \"ebbbbb\": nnn,\n    o.n(ooooo)" ++
                ".ooo(o).m(qqqqqqqqqqq): \"bbbbbbbbb\",\n}\n",
        },
        .{
            .source = "x = {\"gg\" \"ffffffffffffff\" * \"c\": \"cc\" if k else pppppppppppp()}\n",
            .wanted = "x = {\"ggffffffffffffff\" * \"c\": \"cc\" if k else pppppppppppp()}\n",
        },
        .{
            .source = "x = {\"aaaaa\" \"hhhhh\": \"ccccc\" \"c\" \"h\" + \"aa\" + \"ggggg\" \"dd" ++
                "dddd\", \"eeeeee\" \"fffff\" if q else [ooo % p, kkkkkkkkkk]: (\"fffff\" % \"bb" ++
                "\" \"aa\" \"cc\"),}\n",
            .wanted = "x = {\n    \"aaaaahhhhh\": \"cccccch\" + \"aa\" + \"gggggdddddd\",\n    " ++
                "\"eeeeeefffff\" if q else [ooo % p, kkkkkkkkkk]: (\"fffff\" % \"bbaacc\"),\n}\n",
        },
        .{ .source = "x = {not o: mmm}\n" },
        .{ .source = "x = {\"eeeee\" \"c\": p}\n", .wanted = "x = {\"eeeeec\": p}\n" },
        .{
            .source = "x = {pppp() * \"aaaaaa\" \"ee\": mmm.m(k).k(n) == \"h\" \"aaaaa\"}\n",
            .wanted = "x = {pppp() * \"aaaaaaee\": mmm.m(k).k(n) == \"haaaaa\"}\n",
        },
        .{ .source = "x = {n: \"bb\" \"aaaaa\"}\n", .wanted = "x = {n: \"bbaaaaa\"}\n" },
        .{ .source = "x = {m: lambda: nnn[\"ggggggggggggggg\"]}\n" },
        .{
            .source = "x = {\"aa\" \"h\": \"ddddd\" \"ddddd\" % [\"ccccc\" \"fffff\" or \"c\" \"" ++
                "e\", k]}\n",
            .wanted = "x = {\"aah\": \"dddddddddd\" % [\"cccccfffff\" or \"ce\", k]}\n",
        },
        .{
            .source = "x = {l: lambda: \"eeeeee\" % \"bbbbbb\" \"f\", \"aaaaa\" \"gg\" \"ff\": " ++
                "\"ddddd\" \"eeeee\", lllll.n(qqq).lll(kkk): kkkkk}\n",
            .wanted = "x = {\n    l: lambda: \"eeeeee\" % \"bbbbbbf\",\n    \"aaaaaggff\": \"ddd" ++
                "ddeeeee\",\n    lllll.n(qqq).lll(kkk): kkkkk,\n}\n",
        },
        .{
            .source = "x = {\"b\" \"hh\" \"aaaaa\": \"h\" \"bbbbbbbbbbbbbbb\" \"f\", (mmmmm and " ++
                "n) + (n) + nnn: \"ddddd\" \"aaaaa\" \"hhhhhhh\",}\n",
            .wanted = "x = {\n    \"bhhaaaaa\": \"hbbbbbbbbbbbbbbbf\",\n    (mmmmm and n) + (n) " ++
                "+ nnn: \"dddddaaaaahhhhhhh\",\n}\n",
        },
        .{ .source = "x = {ppp == (m if q else q) == m: lambda: not (l)}\n" },
        .{
            .source = "x = {(\"ddddd\" \"fffff\" \"bbbbb\") if p else l: q, (k * \"eeeee\" \"gg" ++
                "\" \"bbbbb\" * q): kkk(\"a\", \"cc\" \"hh\",), not kkk: \"gg\" \"ggggg\"}\n",
            .wanted = "x = {\n    (\"dddddfffffbbbbb\") if p else l: q,\n    (k * \"eeeeeggbbbbb" ++
                "\" * q): kkk(\n        \"a\",\n        \"cchh\",\n    ),\n    not kkk: \"gggggg" ++
                "g\",\n}\n",
        },
        .{
            .source = "x = {\"e\" \"ddddd\": \"bbbbb\" * \"d\" \"bb\" \"fffff\" * p, qqq if n el" ++
                "se (m == mmm == nnnnnnnn): \"cccccc\" \"ggggg\" \"aaaaaa\" + (ppp)}\n",
            .wanted = "x = {\n    \"eddddd\": \"bbbbb\" * \"dbbfffff\" * p,\n    qqq if n else (" ++
                "m == mmm == nnnnnnnn): \"ccccccgggggaaaaaa\" + (ppp),\n}\n",
        },
        .{
            .source = "x = {p: \"hhhhh\", \"aa\" \"fffff\" \"dd\": not (\"e\" * m * \"bb\")}\n",
            .wanted = "x = {p: \"hhhhh\", \"aafffffdd\": not (\"e\" * m * \"bb\")}\n",
        },
        .{
            .source = "x = {\"ccccccccccccccccc\" \"hhhhhh\" \"bb\" if o else (m): o + nnnnnnnnn" ++
                "n[m] + \"gg\" \"ddddddddddddddddddddddddddddddddddddddd\"}\n",
            .wanted = "x = {\n    \"ccccccccccccccccchhhhhhbb\" if o else (m): o + nnnnnnnnnn[m]" ++
                " + \"gg\"\n    \"ddddddddddddddddddddddddddddddddddddddd\"\n}\n",
        },
        .{
            .source = "x = {\"ddddd\": \"cccccc\" \"ddddd\" + \"cc\" \"b\", \"cccccc\" \"ccccc\"" ++
                " \"hhhhh\" if kkk else [q, p]: \"aa\" if qqq else l(), l: qqq}\n",
            .wanted = "x = {\n    \"ddddd\": \"ccccccddddd\" + \"ccb\",\n    \"ccccccccccchhhhh" ++
                "\" if kkk else [q, p]: \"aa\" if qqq else l(),\n    l: qqq,\n}\n",
        },
        .{
            .source = "x = {\"eeeeeeeeeeeeee\" \"fffff\" * \"ee\" \"a\" * o: ppp, qqq: lambda: " ++
                "\"cc\" \"fffff\" \"dd\",}\n",
            .wanted = "x = {\n    \"eeeeeeeeeeeeeefffff\" * \"eea\" * o: ppp,\n    qqq: lambda: " ++
                "\"ccfffffdd\",\n}\n",
        },
        .{
            .source = "x = {p * \"bb\" \"fffff\" * \"b\" \"d\" \"ddddd\": \"h\" \"b\" \"hh\", p(" ++
                "): \"dddddddddddddddddd\" \"ee\" == k,}\n",
            .wanted = "x = {\n    p * \"bbfffff\" * \"bdddddd\": \"hbhh\",\n    p(): \"ddddddddd" ++
                "dddddddddee\" == k,\n}\n",
        },
        .{ .source = "x = {k: lll,}\n", .wanted = "x = {\n    k: lll,\n}\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "adjacent strings part when their target leaves no room for a parenthesis" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccc = \"s\" \"t\"\n",
            .wanted = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccc = (\n    \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccc = \"s\" \"t\"  # n\n",
            .wanted = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccc = (\n    \"s\"\n    \"t\"\n)  # n\n",
        },
        .{
            .source = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccc = b\"s\" b\"t\" b\"u\"\n",
            .wanted = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccc = (\n    b\"stu\"\n)\n",
        },
        .{
            .source = "b: cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccc = \"s\" \"t\"\n",
            .wanted = "b: cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccc = (\n    \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccc += \"s\" \"t\"\n",
            .wanted = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccc += (\n    \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "if a:\n    cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccc = \"s\" \"t\"\n",
            .wanted = "if a:\n    cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccc = (\n        \"s\"\n        \"t\"\n    )\n",
        },
        .{
            .source = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccc = (\"s\" \"t\")\n",
            .wanted = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccc = (\n    \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccc = \"s\" \"t\"\n",
            .wanted = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccc = (\n    \"st\"\n)\n",
        },
        .{
            .source = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccc = \"s\" \"t\"  # n\n",
            .wanted = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccc = (\n    \"st\"  # n\n)\n",
        },
        .{
            .source = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccc.a = \"s\" \"t\"\n",
            .wanted = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccc.a = (\n    \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccc = \"s\" \"t\" + a\n",
            .wanted = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccc = (\n    \"st\" + a\n)\n",
        },
        .{
            .source = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccc = b = \"s\" \"t\"\n",
            .wanted = "ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccc = (\n    b\n) = \"st\"\n",
        },
        .{
            .source = "b = ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccc = \"s\" \"t\"\n",
            .wanted = "b = (\n    cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccc\n) = \"st\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "adjacent strings part behind a target with a commented slice" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "g[g[a:b\n# o1\n]] = \"s\" \"t\"\n",
            .wanted = "g[\n    g[\n        a:b\n        # o1\n    ]\n] = (\n    \"s\"\n" ++
                "    \"t\"\n)\n",
        },
        .{
            .source = "g[g[not a:b\n# o1\n]] = \"s\" \"t\"\n",
            .wanted = "g[\n    g[\n        not a : b\n        # o1\n    ]\n] = (\n" ++
                "    \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "g[a:b\n# o1\n] = \"s\" \"t\"\n",
            .wanted = "g[\n    a:b\n    # o1\n] = (\n    \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "g[a:b  # o1\n] = \"s\" \"t\"\n",
            .wanted = "g[\n    a:b  # o1\n] = (\n    \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "g[a:f(b\n# o1\n)] = \"s\" \"t\"\n",
            .wanted = "g[\n    a : f(\n        b\n        # o1\n    )\n] = (\n    \"s\"\n" ++
                "    \"t\"\n)\n",
        },
        .{
            .source = "g[a:b  # o1\n] += \"s\" \"t\"\n",
            .wanted = "g[\n    a:b  # o1\n] += (\n    \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "x = g[a:b  # o1\n] = \"s\" \"t\"\n",
            .wanted = "x = g[\n    a:b  # o1\n] = (\n    \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "g[c,  # o1\n a:b] = \"s\" \"t\"\n",
            .wanted = "g[\n    c,  # o1\n    a:b,\n] = (\n    \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "g[a  # o1\n:b] = \"s\" \"t\"\n",
            .wanted = "g[\n    a  # o1\n    :b\n] = (\n    \"s\"\n    \"t\"\n)\n",
        },
        .{
            .source = "g[  # o1\na:b] = \"s\" \"t\"\n",
            .wanted = "g[  # o1\n    a:b\n] = (\n    \"s\"\n    \"t\"\n)\n",
        },
        .{ .source = "g[a:b  # o1\n] = \"s\"\n", .wanted = "g[\n    a:b  # o1\n] = \"s\"\n" },
        .{ .source = "g[a  # o1\n] = \"s\" \"t\"\n", .wanted = "g[\n    a  # o1\n] = \"st\"\n" },
        .{
            .source = "g[f(c, d),  # o1\ne] = \"s\" \"t\"\n",
            .wanted = "g[\n    f(c, d),  # o1\n    e,\n] = \"st\"\n",
        },
        .{
            .source = "g[c, a:b  # o1\n] = \"s\" \"t\"\n",
            .wanted = "g[\n    c, a:b  # o1\n] = \"st\"\n",
        },
        .{
            .source = "g[a:  # o1\nb] = \"s\" \"t\"\n",
            .wanted = "g[\n    a:  # o1\n    b\n] = \"st\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "adjacent strings stay apart when a comment holds a slice bound behind them" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (\"s\" r\"t\" +  # n1\n (h[\"u\":] + f, g))\n",
            .wanted = "x = (\n    \"s\"\n    r\"t\"  # n1\n    + (h[\"u\":] + f, g)\n)\n",
        },
        .{
            .source = "x = (\"s\" \"t\" *  # n1\n a[  # n2\nh:])\n",
            .wanted = "x = (\n    \"s\"\n    \"t\"  # n1\n    * a[  # n2\n        h:\n" ++
                "    ]\n)\n",
        },
        .{
            .source = "x = (\"s\" \"t\" *  # n1\n a[  # n2\nh:], b)\n",
            .wanted = "x = (\n    \"s\"\n    \"t\"  # n1\n    * a[  # n2\n        h:\n" ++
                "    ],\n    b,\n)\n",
        },
        .{
            .source = "x = a[not  # n1\n b, \"s\" \"t\" +  # n2\n [d]:]\n",
            .wanted = "x = a[\n    not b,  # n1\n    \"s\"\n    \"t\"  # n2\n    + [d] :,\n" ++
                "]\n",
        },
        .{
            .source = "x = a[\"s\" \"t\" +  # n2\n [d]:]\n",
            .wanted = "x = a[\n    \"s\"\n    \"t\"  # n2\n    + [d] :\n]\n",
        },
        .{
            .source = "x = a[\"s\" \"t\" +  # n2\n d:]\n",
            .wanted = "x = a[\n    \"s\"\n    \"t\"  # n2\n    + d :\n]\n",
        },
        .{
            .source = "x = a[\"s\" \"t\" +  # n2\n d:e]\n",
            .wanted = "x = a[\n    \"s\"\n    \"t\"  # n2\n    + d : e\n]\n",
        },
        .{
            .source = "x = a[f:\"s\" \"t\" +  # n2\n d]\n",
            .wanted = "x = a[\n    f : \"s\"\n    \"t\"  # n2\n    + d\n]\n",
        },
        .{
            .source = "x = a(b\n# o1\n)[f:\"s\" \"t\" +  # n2\n d]\n",
            .wanted = "x = a(\n    b\n    # o1\n)[\n    f : \"s\"\n    \"t\"  # n2\n" ++
                "    + d\n]\n",
        },
        .{
            .source = "class A(a[f:\"s\" \"t\" +  # n2\n d]):\n    pass\n",
            .wanted = "class A(\n    a[\n        f : \"s\"\n        \"t\"  # n2\n" ++
                "        + d\n    ]\n):\n    pass\n",
        },
        .{
            .source = "x = a[c, f:\"s\" \"t\" +  # n2\n d]\n",
            .wanted = "x = a[\n    c,\n    f : \"s\"\n    \"t\"  # n2\n    + d,\n]\n",
        },
        .{
            .source = "x = f(\"s\" \"t\"  # n\n+ d[e:f])\n",
            .wanted = "x = f(\n    \"s\"\n    \"t\"  # n\n    + d[e:f]\n)\n",
        },
        .{
            .source = "x = a[\"s\"  # n\n+ d:]\n",
            .wanted = "x = a[\n    \"s\"  # n\n    + d :\n]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment before a slice bound splits the call in front of the subscript" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "assert f(h())[\"u\", d  # n1\n:]\n",
            .wanted = "assert f(\n    h()\n)[\n    \"u\",\n    d  # n1\n    :,\n]\n",
        },
        .{ .source = "d: (a(b)[c:d  # o1\n])\n", .wanted = "d: a(\n    b\n)[\n    c:d  # o1\n]\n" },
        .{
            .source = "x = a(b)[c, not  # o1\nd:]\n",
            .wanted = "x = a(\n    b\n)[\n    c,\n    not d  # o1\n     :,\n]\n",
        },
        .{
            .source = "assert a(b)[c, not  # o1\nd:]\n",
            .wanted = "assert a(\n    b\n)[\n    c,\n    not d  # o1\n     :,\n]\n",
        },
        .{
            .source = "if a(b)[c, not  # o1\nd:]: pass\n",
            .wanted = "if a(\n    b\n)[\n    c,\n    not d  # o1\n     :,\n]:\n    pass\n",
        },
        .{
            .source = "x: a(b)[c, not  # o1\nd:]\n",
            .wanted = "x: a(\n    b\n)[\n    c,\n    not d  # o1\n     :,\n]\n",
        },
        .{
            .source = "x = a(b)[c, d  # o1\n:]\n",
            .wanted = "x = a(\n    b\n)[\n    c,\n    d  # o1\n    :,\n]\n",
        },
        .{
            .source = "x = a(b)[c, d:e  # o1\n:f]\n",
            .wanted = "x = a(\n    b\n)[\n    c,\n    d:e  # o1\n    :f,\n]\n",
        },
        .{
            .source = "x = a(b)[c,  # o1\nf(g[h:i])]\n",
            .wanted = "x = a(\n    b\n)[\n    c,  # o1\n    f(g[h:i]),\n]\n",
        },
        .{
            .source = "x = a(b)[  # o1\nc, d:e]\n",
            .wanted = "x = a(\n    b\n)[  # o1\n    c, d:e\n]\n",
        },
        .{
            .source = "x = a(b)[c, d:  # o1\ne]\n",
            .wanted = "x = a(b)[\n    c,\n    d:  # o1\n    e,\n]\n",
        },
        .{
            .source = "x = a(b)[c, d:e  # o1\n, f]\n",
            .wanted = "x = a(b)[\n    c,\n    d:e,  # o1\n    f,\n]\n",
        },
        .{
            .source = "x = a(b)[c,\n# o1\nf:g]\n",
            .wanted = "x = a(b)[\n    c,\n    # o1\n    f:g,\n]\n",
        },
        .{ .source = "x = a(b)(c,  # o1\nd)\n", .wanted = "x = a(b)(\n    c,  # o1\n    d,\n)\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

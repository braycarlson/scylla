const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a comment in a nested format spec field floats or breaks as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = f\"{a:{b  # c\n}}\"\n", .wanted = "x = f\"{a:{b}}\"  # c\n" },
        .{
            .source = "x = f\"{\ne:{b  # c\n}}\"\n",
            .wanted = "x = f\"{\n    e:{\n        b  # c\n    }}\"\n",
        },
        .{
            .source = "x = f\"{a:{\n# c\nb}}\"\n",
            .wanted = "x = f\"{\n    a:{  # c\n        b\n    }}\"\n",
        },
        .{ .source = "x = f\"{a:{b\n# c\n}}\"\n", .wanted = "x = f\"{a:{b}}\"\n# c\n" },
        .{
            .source = "x = f\"{\ne:{\n# c\nb}}\"\n",
            .wanted = "x = f\"{\n    e:{\n        # c\n        b\n    }}\"\n",
        },
        .{
            .source = "x = f\"\"\"{a:{b  # c\n}}\"\"\"\n",
            .wanted = "x = f\"\"\"{\n    a:{\n        b  # c\n    }}\"\"\"\n",
        },
        .{ .source = "x = f\"{a=:{b  # c\n}}\"\n" },
        .{ .source = "x = f\"{a:{b=  # c\n}}\"\n", .wanted = "x = f\"{\n    a:{b=  # c\n}}\"\n" },
        .{ .source = "x = f\"{a:{b:{c  # d\n}}}\"\n", .wanted = "x = f\"{a:{b:{c}}}\"  # d\n" },
        .{ .source = "x = f\"{a:{{b: 1}  # c\n}}\"\n", .wanted = "x = f\"{a:{ {b: 1} }}\"  # c\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a floated nested format spec comment keeps enclosing layout and indentation" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "f(f\"{a:{b  # c\n}}\", y)\n",
            .wanted = "f(\n    f\"{a:{b}}\",  # c\n    y,\n)\n",
        },
        .{
            .source = "f(f\"{a:{b\n# c\n}}\", y)\n",
            .wanted = "f(\n    f\"{a:{b}}\",\n    # c\n    y,\n)\n",
        },
        .{
            .source = "x = f\"{a:{b  # c\n}}\" + y\n",
            .wanted = "x = (\n    f\"{a:{b}}\"  # c\n    + y\n)\n",
        },
        .{
            .source = "def f():\n    if cond:\n        x = f\"{a:{b\n# c\n}}\"\n    y = 1\n",
            .wanted = "def f():\n    if cond:\n        x = f\"{a:{b}}\"\n        # c\n    y = 1\n",
        },
        .{ .source = "x = f\"{a:{b,  # c\n}}\"\n", .wanted = "x = f\"{a:{(b,)}}\"  # c\n" },
        .{ .source = "x = f\"{a:{b, c,  # d\n}}\"\n", .wanted = "x = f\"{a:{b, c}}\"  # d\n" },
        .{
            .source = "def f():\n    x = f\"\"\"hi\n{a  # c\n}\"\"\"\n",
            .wanted = "def f():\n    x = f\"\"\"hi\n{\n        a  # c\n    }\"\"\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a floated nested format spec comment lands where ruff puts it on the second pass" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = f\"{a:{b  # c0\n}}{d  # c1\n}\"\n",
            .wanted = "x = f\"{a:{b}}{  # c0\n    d  # c1\n}\"\n",
        },
        .{
            .source = "x = f\"{a:{b\n# c0\n}}{d  # c1\n}\"\n",
            .wanted = "x = f\"{a:{b}}{\n    # c0\n    d  # c1\n}\"\n",
        },
        .{
            .source = "x = f\"{a:{b  # c0\n}}{  # c1\nd}\"\n",
            .wanted = "x = f\"{a:{b}}{  # c0  # c1\n    d\n}\"\n",
        },
        .{
            .source = "x = f\"{a:{b  # c0\n}}{a:{b  # c1\n}}{a:{b  # c2\n}}\"\n",
            .wanted = "x = f\"{a:{b}}{  # c0\n    a:{b}}{  # c1\n    a:{b}}\"  # c2\n",
        },
        .{
            .source = "x = f\"{f'{a:{b  # c\n}}'}\"\n",
            .wanted = "x = f\"{\n    f'{a:{b}}'  # c\n}\"\n",
        },
        .{
            .source = "x = f\"{f'{a:{b  # c\n}}' + d}\"\n",
            .wanted = "x = f\"{\n    f'{a:{b}}'  # c\n    + d\n}\"\n",
        },
        .{
            .source = "x = f\"{f'{a:{b  # c\n}}':>{w}}\"\n",
            .wanted = "x = f\"{f'{a:{b}}':>{w}}\"  # c\n",
        },
        .{ .source = "x = f\"{\na:{b:{c  # d\n}}}\"\n", .wanted = "x = f\"{a:{b:{c}}}\"  # d\n" },
        .{ .source = "x = f\"{a:{b, # c0\nd}}\"\n", .wanted = "x = f\"{a:{b, d}}\"  # c0\n" },
        .{ .source = "x = f\"{a:{b  # c0\n, d}}\"\n", .wanted = "x = f\"{a:{b, d}}\"  # c0\n" },
        .{ .source = "x = f\"{a:{*b, # c0\nd}}\"\n", .wanted = "x = f\"{a:{*b, d}}\"  # c0\n" },
        .{
            .source = "x = {f\"{a:{b  # c1\n}}\": f\"{a:{b  # c2\n}}\"}\n",
            .wanted = "x = {\n    f\"{a:{b}}\": f\"{  # c1\n        a:{b}}\"  # c2\n}\n",
        },
        .{
            .source = "x: f\"{a:{b  # c1\n}}\" = f\"{d:{e  # c2\n}}\"\n",
            .wanted = "x: f\"{a:{b}}\" = f\"{  # c1\n    d:{e}}\"  # c2\n",
        },
        .{
            .source = "foo(f\"{a:{b  # c0\n}}\", f\"{d  # c1\n}\")\n",
            .wanted = "foo(\n    f\"{a:{b}}\",  # c0\n    f\"{\n        d  # c1\n    }\",\n)\n",
        },
        .{
            .source = "x = {f\"{a:{b  # c1\n}}\": 1, 2: f\"{d:{e  # c2\n}}\"}\n",
            .wanted = "x = {\n    f\"{a:{b}}\": 1,  # c1\n    2: f\"{d:{e}}\",  # c2\n}\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented slice bound breaks the last field of a multiline f-string as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = a[b:f\"{d:{e  # c1\n}}\"]\n",
            .wanted = "x = a[\n    b : f\"{\n        d:{\n            e\n        }}\"  # c1\n]\n",
        },
        .{
            .source = "x = a[f\"{a:{b  # c0\n}}\":f\"{d:{e  # c1\n}}\"]\n",
            .wanted = "x = a[\n    f\"{\n        a:{\n            b\n        }}\"  # c0\n     : " ++
                "f\"{\n    " ++
                "    d:{\n            e\n        }}\"  # c1\n]\n",
        },
        .{
            .source = "x = a[f\"{d:{e  # c1\n}}\":b]\n",
            .wanted = "x = a[\n    f\"{\n        d:{\n            e\n        }}\"  # c1\n     : " ++
                "b\n]\n",
        },
        .{
            .source = "x = a[b:f\"{\n    d}\"  # c1\n]\n",
            .wanted = "x = a[\n    b : f\"{\n        d\n    }\"  # c1\n]\n",
        },
        .{
            .source = "x = a[f\"{\n    d}\":b  # c1\n]\n",
            .wanted = "x = a[\n    f\"{\n        d\n    }\" : b  # c1\n]\n",
        },
        .{
            .source = "x = a[:f\"{\n    d}\"  # c1\n]\n",
            .wanted = "x = a[\n    : f\"{\n        d\n    }\"  # c1\n]\n",
        },
        .{
            .source = "x = a[b:f\"{\n    d}{e}\"  # c1\n]\n",
            .wanted = "x = a[\n    b : f\"{d}{\n        e\n    }\"  # c1\n]\n",
        },
        .{
            .source = "x = a[b:f\"{\n    d} and {e:{g}}\"  # c1\n]\n",
            .wanted = "x = a[\n    b : f\"{d} and {\n        e:{\n            g\n        }}\"  #" ++
                " c1\n]\n",
        },
        .{
            .source = "x = a[b:f\"{\n    d:{e}{g}}\"  # c1\n]\n",
            .wanted = "x = a[\n    b : f\"{\n        d:{e}{\n            g\n        }}\"  # c1\n" ++
                "]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented slice bound breaks nested and trailed f-string fields where ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = a[b:f\"{\n    f'{\n        c}'}\"  # c1\n]\n",
            .wanted = "x = a[\n    b : f\"{\n        f'{c}'\n    }\"  # c1\n]\n",
        },
        .{
            .source = "x = a[b:f\"{\n    f'{\n        c}':>10}\"  # c1\n]\n",
            .wanted = "x = a[\n    b : f\"{\n        f'{\n            c\n        }':>10}\"  # c1" ++
                "\n]\n",
        },
        .{
            .source = "x = a[b:f\"\"\"{\n    d}\"\"\"  # c1\n]\n",
            .wanted = "x = a[\n    b : f\"\"\"{\n        d\n    }\"\"\"  # c1\n]\n",
        },
        .{
            .source = "x = a[b:f\"{\n    d!r:>{e}}\"  # c1\n]\n",
            .wanted = "x = a[\n    b : f\"{\n        d!r:>{\n            e\n        }}\"  # c1\n" ++
                "]\n",
        },
        .{
            .source = "x = a[b:f\"{\n    d}\".g  # c1\n]\n",
            .wanted = "x = a[\n    b : f\"{\n        d\n    }\".g  # c1\n]\n",
        },
        .{
            .source = "x = a[b:f\"\"\"{\n    d}\nx{e}\"\"\"  # c1\n]\n",
            .wanted = "x = a[\n    b : f\"\"\"{d}\nx{\n        e\n    }\"\"\"  # c1\n]\n",
        },
        .{
            .source = "x = a[b:c:f\"{\n    d}\"  # c1\n]\n",
            .wanted = "x = a[\n    b : c : f\"{d}\"  # c1\n]\n",
        },
        .{
            .source = "x = a[b:f\"{\n    d}\"  # c1\n, c]\n",
            .wanted = "x = a[\n    b : f\"{d}\",  # c1\n    c,\n]\n",
        },
        .{
            .source = "x = a[f\"{\n    d}\":  # c1\n]\n",
            .wanted = "x = a[\n    f\"{d}\" :  # c1\n]\n",
        },
        .{
            .source = "x = a[b:f\"{\n    d}\".g(h)  # c1\n]\n",
            .wanted = "x = a[\n    b : f\"{d}\".g(\n        h\n    )  # c1\n]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an implicit concatenation in an f-string field joins as ruff joins it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = f\"{'s' 't'}\"\n", .wanted = "x = f\"{'st'}\"\n" },
        .{ .source = "x = f\"{'s' 't'(d)}\"\n", .wanted = "x = f\"{'st'(d)}\"\n" },
        .{ .source = "x = f\"{'s' 't'  # c\n}\"\n", .wanted = "x = f\"{\n    'st'  # c\n}\"\n" },
        .{ .source = "x = f'{\"s\" \"t\"}'\n", .wanted = "x = f\"{'st'}\"\n" },
        .{ .source = "x = f\"{b's' b't'}\"\n", .wanted = "x = f\"{b'st'}\"\n" },
        .{ .source = "x = f\"{u'a' 'b'}\"\n", .wanted = "x = f\"{'ab'}\"\n" },
        .{ .source = "x = f\"{'s' f'{t}'}\"\n", .wanted = "x = f\"{f's{t}'}\"\n" },
        .{ .source = "x = f\"{f'{a}' f'{b}'}\"\n", .wanted = "x = f\"{f'{a}{b}'}\"\n" },
        .{ .source = "x = f\"{'{' f'{t}'}\"\n", .wanted = "x = f\"{f'{{{t}'}\"\n" },
        .{ .source = "x = f\"\"\"{'s' 't'}\"\"\"\n", .wanted = "x = f\"\"\"{\"st\"}\"\"\"\n" },
        .{ .source = "x = f\"{a:{'s' 't'}}\"\n", .wanted = "x = f\"{a:{'st'}}\"\n" },
        .{ .source = "x = f\"{'s' 't':>10}\"\n", .wanted = "x = f\"{'st':>10}\"\n" },
        .{ .source = "x = f\"{'a' r'b'}\"\n" },
        .{ .source = "x = f\"{'a' '''b'''}\"\n" },
        .{ .source = "x = f\"{'s'\n't'}\"\n", .wanted = "x = f\"{'st'}\"\n" },
        .{ .source = "x = f\"{-x ** 'a' 'b'}\"\n", .wanted = "x = f\"{-(x ** 'ab')}\"\n" },
        .{ .source = "x = f\"{x['a' 'b']['c' 'd']}\"\n", .wanted = "x = f\"{x['ab']['cd']}\"\n" },
        .{ .source = "x = f\"{'s' 't'=}\"\n" },
        .{ .source = "x = f\"{x:{'a' 'b'=}}\"\n" },
        .{ .source = "x = f\"{x:{y = }}\"\n" },
        .{ .source = "x = f'{a}' f'{\"b\"=}'\n", .wanted = "x = f'{a}{\"b\"=}'\n" },
        .{
            .source = "x = f\"{'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' 'bbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbb'}\"\n",
            .wanted = "x = f\"{'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb'}\"\n",
        },
        .{
            .source = "x = f\"{'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' 'bbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbb'  # c\n}\"\n",
            .wanted = "x = f\"{\n    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'\n    'bbbbbbbbbb" ++
                "bbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'  # c\n}\"\n",
        },
        .{ .source = "x = f\"{'s' 't'}\" f\"{'u' 'v'}\"\n", .wanted = "x = f\"{'st'}{'uv'}\"\n" },
        .{ .source = "x = f\"{('s' 't')}\"\n", .wanted = "x = f\"{('st')}\"\n" },
        .{ .source = "x = f\"\"\"{'a\"' 'b'}\"\"\"\n", .wanted = "x = f\"\"\"{'a\"b'}\"\"\"\n" },
        .{ .source = "x = f\"\"\"{'a\\'' 'b'}\"\"\"\n", .wanted = "x = f\"\"\"{\"a'b\"}\"\"\"\n" },
        .{ .source = "x = f\"{'a' f'{b:{c}}' 'd'}\"\n", .wanted = "x = f\"{f'a{b:{c}}d'}\"\n" },
        .{ .source = "x = f\"{'' ''}\"\n", .wanted = "x = f\"{''}\"\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a string in a nested format spec field takes the quote ruff gives it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = f'{a:{\"x\"}}'\n", .wanted = "x = f\"{a:{'x'}}\"\n" },
        .{ .source = "x = f'{a.real:{\"x\"}}'\n", .wanted = "x = f\"{a.real:{'x'}}\"\n" },
        .{ .source = "x = f'{a:>{\"x\"}}'\n", .wanted = "x = f\"{a:>{'x'}}\"\n" },
        .{ .source = "x = f'{a:{b[\"x\"]}}'\n", .wanted = "x = f\"{a:{b['x']}}\"\n" },
        .{ .source = "x = f'{a:{\"x\"=}}'\n", .wanted = "x = f\"{a:{\"x\"=}}\"\n" },
        .{ .source = "x = f'{a:{\"x\"!r}}'\n", .wanted = "x = f\"{a:{'x'!r}}\"\n" },
        .{ .source = "x = f'{a:{\"x\":>{\"y\"}}}'\n", .wanted = "x = f\"{a:{'x':>{'y'}}}\"\n" },
        .{ .source = "x = f'{a:{b\"x\"}}'\n", .wanted = "x = f\"{a:{b'x'}}\"\n" },
        .{ .source = "x = rf'{a:{\"x\"}}'\n", .wanted = "x = rf\"{a:{'x'}}\"\n" },
        .{ .source = "x = f'{a:{\"\"\"x\"\"\"}}'\n", .wanted = "x = f\"{a:{'''x'''}}\"\n" },
        .{ .source = "x = f'{a:{\"x\"}}' 'y'\n", .wanted = "x = f\"{a:{'x'}}y\"\n" },
        .{ .source = "x = f'{\"x\"}{a:{\"y\"}}'\n", .wanted = "x = f\"{'x'}{a:{'y'}}\"\n" },
        .{
            .source = "x = f'{a:{(lambda: \"x\")()}}'\n",
            .wanted = "x = f\"{a:{(lambda: 'x')()}}\"\n",
        },
        .{ .source = "x = f'{a:{ \"x\" }}'\n", .wanted = "x = f\"{a:{'x'}}\"\n" },
        .{ .source = "x = f'{a:{\"x\",}}'\n", .wanted = "x = f\"{a:{('x',)}}\"\n" },
        .{ .source = "x = f'{a:{\"x\", \"y\"}}'\n", .wanted = "x = f\"{a:{'x', 'y'}}\"\n" },
        .{ .source = "x = f'{a:{x[\"y\"]:{\"z\"}}}'\n", .wanted = "x = f\"{a:{x['y']:{'z'}}}\"\n" },
        .{ .source = "x = f'{a:{b, c,}}'\n", .wanted = "x = f\"{a:{b, c}}\"\n" },
        .{ .source = "x = f'{a:{b,}}'\n", .wanted = "x = f\"{a:{(b,)}}\"\n" },
        .{ .source = "x = f'{a:{b,}>{c,}}'\n", .wanted = "x = f\"{a:{(b,)}>{(c,)}}\"\n" },
        .{ .source = "x = f'{a:{f(b,)}}'\n", .wanted = "x = f\"{a:{f(b)}}\"\n" },
        .{ .source = "x = f'{a:{[b,]}}'\n", .wanted = "x = f\"{a:{[b]}}\"\n" },
        .{ .source = "x = f'{a:{b:{c,}}}'\n", .wanted = "x = f\"{a:{b:{(c,)}}}\"\n" },
        .{ .source = "x = f'{a:{b,!r}}'\n", .wanted = "x = f\"{a:{(b,)!r}}\"\n" },
        .{ .source = "x = f'{a:{b,:>}}'\n", .wanted = "x = f\"{a:{(b,):>}}\"\n" },
        .{ .source = "x = f'{a!r:{b,}}'\n", .wanted = "x = f\"{a!r:{(b,)}}\"\n" },
        .{ .source = "x = f'{a:{f\"{b}\"}}'\n", .wanted = "x = f\"{a:{f'{b}'}}\"\n" },
        .{ .source = "x = f'{a:{f\"{b:{c}}\"}}'\n", .wanted = "x = f\"{a:{f'{b:{c}}'}}\"\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a string in a nested or triple quoted f-string takes the quote ruff gives it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = f\"{f'{'s'}'}\"\n" },
        .{ .source = "x = f'{f\"{'s'}\"}'\n", .wanted = "x = f\"{f'{'s'}'}\"\n" },
        .{ .source = "x = f\"{f'{a:{\"s\"}}'}\"\n" },
        .{ .source = "x = f\"\"\"{f'''{'s'}'''}\"\"\"\n" },
        .{
            .source = "x = f'''{f\"\"\"{'s'}\"\"\"}'''\n",
            .wanted = "x = f\"\"\"{f'''{'s'}'''}\"\"\"\n",
        },
        .{ .source = "x = f\"\"\"{'''s'''}\"\"\"\n" },
        .{ .source = "x = f'''{\"\"\"s\"\"\"}'''\n", .wanted = "x = f\"\"\"{'''s'''}\"\"\"\n" },
        .{ .source = "x = f'''{\"s\"}'''\n", .wanted = "x = f\"\"\"{\"s\"}\"\"\"\n" },
        .{ .source = "x = f\"\"\"{'s'}\"\"\"\n", .wanted = "x = f\"\"\"{\"s\"}\"\"\"\n" },
        .{ .source = "x = f'''{'s\"'}'''\n", .wanted = "x = f\"\"\"{'s\"'}\"\"\"\n" },
        .{ .source = "x = f'''{a:{'s'}}'''\n", .wanted = "x = f\"\"\"{a:{\"s\"}}\"\"\"\n" },
        .{
            .source = "x = f'''{a:{\"\"\"s\"\"\"}}'''\n",
            .wanted = "x = f\"\"\"{a:{'''s'''}}\"\"\"\n",
        },
        .{
            .source = "x = f\"\"\"{a:{f'{\"s\"}'}}\"\"\"\n",
            .wanted = "x = f\"\"\"{a:{f\"{\"s\"}\"}}\"\"\"\n",
        },
        .{
            .source = "x = f\"\"\"{f'{\"s\"}'}\"\"\"\n",
            .wanted = "x = f\"\"\"{f\"{\"s\"}\"}\"\"\"\n",
        },
        .{ .source = "x = F'''{a}'''\n", .wanted = "x = f\"\"\"{a}\"\"\"\n" },
        .{ .source = "x = rf'''{a}'''\n", .wanted = "x = rf\"\"\"{a}\"\"\"\n" },
        .{
            .source = "x = f'''{a} \\N{bullet}'''\n",
            .wanted = "x = f\"\"\"{a} \\N{BULLET}\"\"\"\n",
        },
        .{ .source = "x = f'''a\"{b}'''\n" },
        .{ .source = "x = f'''{b}a\"'''\n" },
        .{ .source = "x = f'''{a:\"}'''\n" },
        .{ .source = "x = f'''{\"a\"=}'''\n", .wanted = "x = f\"\"\"{\"a\"=}\"\"\"\n" },
        .{ .source = "x = f'''{\"\"\"a\"\"\"=}'''\n" },
        .{ .source = "x = f'''a{'s'}'''\n", .wanted = "x = f\"\"\"a{\"s\"}\"\"\"\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an f-string keeps the quotes ruff keeps for its debug and triple quoted parts" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = f'{\"\"\"a \" \"\"\"}'\n" },
        .{ .source = "x = f'{\"\"\"a \"\"\"}'\n", .wanted = "x = f\"{'''a '''}\"\n" },
        .{ .source = "x = f\"{'''a ' '''}\"\n" },
        .{ .source = "x = f'{f\"\"\"a \" \"\"\"}'\n" },
        .{ .source = "x = f'{f\"\"\"a {b} \" \"\"\"}'\n" },
        .{ .source = "x = f'{\"\"\"a \" \"\"\":{b}}'\n" },
        .{ .source = "x = f'{a:{\"\"\"b \" \"\"\"}}'\n" },
        .{ .source = "x = f'''{\"\"\"a \" \"\"\"}'''\n" },
        .{ .source = "x = F'{\"\"\"a \" \"\"\"}'\n", .wanted = "x = f'{\"\"\"a \" \"\"\"}'\n" },
        .{
            .source = "x = f'{\"\"\"a \" \"\"\"}' 'b'\n",
            .wanted = "x = f'{\"\"\"a \" \"\"\"}b'\n",
        },
        .{
            .source = "x = 'b' f'{\"\"\"a \" \"\"\"}'\n",
            .wanted = "x = f'b{\"\"\"a \" \"\"\"}'\n",
        },
        .{ .source = "x = f\"{'''a ' '''}\" f'{\"\"\"b \" \"\"\"}'\n" },
        .{
            .source = "x = f'{a}' f'{\"\"\"b \" \"\"\"}'\n",
            .wanted = "x = f'{a}{\"\"\"b \" \"\"\"}'\n",
        },
        .{ .source = "x = F'{\"a\"=}'\n", .wanted = "x = f'{\"a\"=}'\n" },
        .{ .source = "x = f'{\"a\"=} \\\"'\n", .wanted = "x = f'{\"a\"=} \"'\n" },
        .{ .source = "x = f'{\"a\"=} \\N{bullet}'\n", .wanted = "x = f'{\"a\"=} \\N{BULLET}'\n" },
        .{ .source = "x = f'{a=!r:\"}'\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a flat field in a multiline f-string ignores a magic trailing comma as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = f\"{f(b,)}{c  # d\n}\"\n",
            .wanted = "x = f\"{f(b)}{\n    c  # d\n}\"\n",
        },
        .{
            .source = "x = f\"{a:{f(b,)}}{c  # d\n}\"\n",
            .wanted = "x = f\"{a:{f(b)}}{\n    c  # d\n}\"\n",
        },
        .{
            .source = "x = f\"{a:{[b,]}}{c  # d\n}\"\n",
            .wanted = "x = f\"{a:{[b]}}{\n    c  # d\n}\"\n",
        },
        .{
            .source = "x = f\"{a:{f(b, c,)}}{d  # e\n}\"\n",
            .wanted = "x = f\"{a:{f(b, c)}}{\n    d  # e\n}\"\n",
        },
        .{
            .source = "x = f\"{a:{b:{f(c,)}}}{d  # e\n}\"\n",
            .wanted = "x = f\"{a:{b:{f(c)}}}{\n    d  # e\n}\"\n",
        },
        .{
            .source = "x = f\"{a!r:{f(b,)}}{c  # d\n}\"\n",
            .wanted = "x = f\"{a!r:{f(b)}}{\n    c  # d\n}\"\n",
        },
        .{
            .source = "x = f\"{a:>{f(b,)}}{c  # d\n}\"\n",
            .wanted = "x = f\"{a:>{f(b)}}{\n    c  # d\n}\"\n",
        },
        .{
            .source = "x = f\"{a:{b}>{f(c,)}}{d  # e\n}\"\n",
            .wanted = "x = f\"{a:{b}>{f(c)}}{\n    d  # e\n}\"\n",
        },
        .{
            .source = "x = f\"{[a,]:{b}}{c  # d\n}\"\n",
            .wanted = "x = f\"{[a]:{b}}{\n    c  # d\n}\"\n",
        },
        .{
            .source = "x = f\"{a:{ {b,} }}{c  # d\n}\"\n",
            .wanted = "x = f\"{a:{ {b} }}{\n    c  # d\n}\"\n",
        },
        .{
            .source = "x = f\"{a:{ {b: c,} }}{d  # e\n}\"\n",
            .wanted = "x = f\"{a:{ {b: c} }}{\n    d  # e\n}\"\n",
        },
        .{
            .source = "x = f\"{(a, b,)}{c  # d\n}\"\n",
            .wanted = "x = f\"{(a, b)}{\n    c  # d\n}\"\n",
        },
        .{
            .source = "x = f\"{a, b,}{c  # d\n}\"\n",
            .wanted = "x = f\"{a, b}{\n    c  # d\n}\"\n",
        },
        .{
            .source = "x = f\"{[a, b,]}{c  # d\n}\"\n",
            .wanted = "x = f\"{[a, b]}{\n    c  # d\n}\"\n",
        },
        .{
            .source = "x = f\"{ {a: b,} }{c  # d\n}\"\n",
            .wanted = "x = f\"{ {a: b} }{\n    c  # d\n}\"\n",
        },
        .{
            .source = "x = f\"{f(b,)!r}{c  # d\n}\"\n",
            .wanted = "x = f\"{f(b)!r}{\n    c  # d\n}\"\n",
        },
        .{
            .source = "x = f\"{f(b,):>10}{c  # d\n}\"\n",
            .wanted = "x = f\"{f(b):>10}{\n    c  # d\n}\"\n",
        },
        .{ .source = "x = f\"{f(b,)}{c\n}\"\n", .wanted = "x = f\"{f(b)}{c}\"\n" },
        .{ .source = "x = f\"{c\n}{f(b,)}\"\n", .wanted = "x = f\"{c}{f(b)}\"\n" },
        .{
            .source = "x = f\"{f(g(b,),)}{c  # d\n}\"\n",
            .wanted = "x = f\"{f(g(b))}{\n    c  # d\n}\"\n",
        },
        .{
            .source = "x = f\"{aaaaaaaaaaaaaaaaaaaaaaaaaaaa[bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bb, c" ++
                "ccccccccccccccccccccccccccccccccccccccc,]}{c  # d\n}\"\n",
            .wanted = "x = f\"{\n    aaaaaaaaaaaaaaaaaaaaaaaaaaaa[\n        bbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb" ++
                "bbbbbbbbbbbbb, cccccccccccccccccccccccccccccccccccccccc\n    ]\n}{\n    c  # d" ++
                "\n}\"\n",
        },
        .{ .source = "x = f\"{a:{f(b,)}}{c\n}\"\n", .wanted = "x = f\"{a:{f(b)}}{c}\"\n" },
        .{ .source = "x = f\"{a\n:{f(b,)}}{c}\"\n", .wanted = "x = f\"{a:{f(b)}}{c}\"\n" },
        .{
            .source = "x = f\"\"\"{f(b,)}{c  # d\n}\"\"\"\n",
            .wanted = "x = f\"\"\"{\n    f(\n        b,\n    )\n}{\n    c  # d\n}\"\"\"\n",
        },
        .{
            .source = "x = f\"{f(b,)\n}{c}\"\n",
            .wanted = "x = f\"{\n    f(\n        b,\n    )\n}{c}\"\n",
        },
        .{ .source = "x = f\"{(a,)}{c  # d\n}\"\n", .wanted = "x = f\"{(a,)}{\n    c  # d\n}\"\n" },
        .{
            .source = "x = f\"{a[b,]}{c  # d\n}\"\n",
            .wanted = "x = f\"{a[b,]}{\n    c  # d\n}\"\n",
        },
        .{
            .source = "x = f\"{f(b,)=}{c  # d\n}\"\n",
            .wanted = "x = f\"{f(b,)=}{\n    c  # d\n}\"\n",
        },
        .{
            .source = "x = f\"{f(b,)!r:>{g(c,)}}{d  # e\n}\"\n",
            .wanted = "x = f\"{f(b)!r:>{g(c)}}{\n    d  # e\n}\"\n",
        },
        .{
            .source = "x = f\"{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb" ++
                "bbbbbbbbbbbbb, ccccccccccccccccccccccccc,}{d  # e\n}\"\n",
            .wanted = "x = f\"{\n    (\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n        " ++
                "bbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n        ccccccccccccccccccccccccc,\n" ++
                "    )\n}{\n    d  # e\n}\"\n",
        },
        .{
            .source = "x = f\"{[aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb" ++
                ", cccccccccccccccccccccccccccccccccc]}{d  # e\n}\"\n",
            .wanted = "x = f\"{\n    [\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n        bbbbbb" ++
                "bbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb,\n        cccccccccccccccccccccccccccccccccc,\n    ]" ++
                "\n}{\n    d  # e\n}\"\n",
        },
        .{
            .source = "print(f\"{f(b,)}{c  # d\n}\")\n",
            .wanted = "print(\n    f\"{f(b)}{\n        c  # d\n    }\"\n)\n",
        },
        .{ .source = "x = f\"{a:{f(b,\n)}}\"\n", .wanted = "x = f\"{a:{f(b)}}\"\n" },
        .{
            .source = "x = f\"{f'{g(b,)}'}{c  # d\n}\"\n",
            .wanted = "x = f\"{f'{g(b)}'}{\n    c  # d\n}\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a plain part holding a brace joins into an f-string with the brace doubled" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = '{' f'{t}'\n", .wanted = "x = f\"{{{t}\"\n" },
        .{ .source = "x = f'a' '{'\n", .wanted = "x = f\"a{{\"\n" },
        .{ .source = "x = f'{a}' '}'\n", .wanted = "x = f\"{a}}}\"\n" },
        .{ .source = "x = 'a{b}c' f'{t}' '}'\n", .wanted = "x = f\"a{{b}}c{t}}}\"\n" },
        .{ .source = "x = '{\"' f'{t}'\n", .wanted = "x = f'{{\"{t}'\n" },
        .{ .source = "x = '\\N{bullet}{' f'{t}'\n", .wanted = "x = f\"\\N{BULLET}{{{t}\"\n" },
        .{ .source = "x = \"\\{\" f\"{a}\"\n", .wanted = "x = f\"\\{{{a}\"\n" },
        .{ .source = "x = \"\\\\{\" f\"{a}\"\n", .wanted = "x = f\"\\\\{{{a}\"\n" },
        .{ .source = "x = f\"{'\\{' f'{t}'}\"\n", .wanted = "x = f\"{f'\\{{{t}'}\"\n" },
        .{
            .source = "x = f\"{'\\}' f'{t}'  # c\n}\"\n",
            .wanted = "x = f\"{\n    f'\\}}{t}'  # c\n}\"\n",
        },
        .{
            .source = "x = f\"{'{' f'{t}'  # c\n}\"\n",
            .wanted = "x = f\"{\n    f'{{{t}'  # c\n}\"\n",
        },
        .{
            .source = "print(\"{\" f\"{a}\", \"}\" f\"{b}\")\n",
            .wanted = "print(f\"{{{a}\", f\"}}{b}\")\n",
        },
        .{
            .source = "x = \"{\" f\"{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa" ++
                "aaaaaaaaaaaaa}\"\n",
            .wanted = "x = f\"{{{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa" ++
                "aaaaaaaaa}\"\n",
        },
        .{
            .source = "x = \"{\" f\"{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa" ++
                "aaaaaaaaaaaaaa}\"\n",
            .wanted = "x = (\n    \"{\"\n    f\"{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaa}\"\n)\n",
        },
        .{
            .source = "x = (\"{\" f\"{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa" ++
                "aaaaaaaaaaaaaa}\")\n",
            .wanted = "x = f\"{{{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa" ++
                "aaaaaaaaa}\"\n",
        },
        .{
            .source = "x = (\"{\" f\"{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa" ++
                "aaaaaaaaaaaaaaa}\")\n",
            .wanted = "x = (\n    \"{\"\n    f\"{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaa}\"\n)\n",
        },
        .{
            .source = "x = [\n    \"{\" f\"{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa" ++
                "aaaaaaaaaaaaa}\" + \"{\",\n]\n",
            .wanted = "x = [\n    f\"{{{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa" ++
                "aaaaaaaaa}\" + \"{\",\n]\n",
        },
        .{
            .source = "x = [\n    \"{\" f\"{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa" ++
                "aaaaaaaaaaaaaa}\" + \"{\",\n]\n",
            .wanted = "x = [\n    \"{\"\n    f\"{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa" ++
                "aaaaaaaaaaaaaaaaaaa}\" + \"{\",\n]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "implicit concatenations in an operator chain join or break together as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = \"a\" f\"{b}\" + \"c\" f\"{dddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddddddddddddddd}\"\n",
            .wanted = "x = (\n    \"a\"\n    f\"{b}\" + \"c\"\n    f\"{ddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddddddddddddddddddddd}\"\n)\n",
        },
        .{
            .source = "x = \"x\" f\"{ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddd}\" + \"y\" f\"{b}\"\n",
            .wanted = "x = (\n    \"x\"\n    f\"{ddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddd}\" + \"y\"\n    f\"{b}\"\n)\n",
        },
        .{
            .source = "def f():\n    return \"a\" f\"{b}\" + \"c\" f\"{ddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddddddddddddddddddddd}\"\n",
            .wanted = "def f():\n    return (\n        \"a\"\n        f\"{b}\" + \"c\"\n        " ++
                "f\"{d" ++
                "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "d}\"\n    )\n",
        },
        .{
            .source = "if \"a\" f\"{b}\" + \"c\" f\"{ddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddd}\":\n    pass\n",
            .wanted = "if (\n    \"a\"\n    f\"{b}\" + \"c\"\n    f\"{dddddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddd}\"\n):\n    pass\n",
        },
        .{
            .source = "assert x, \"a\" f\"{b}\" + \"c\" f\"{dddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddddddddddddddddddddd}\"\n",
            .wanted = "assert x, (\n    \"a\"\n    f\"{b}\" + \"c\"\n    f\"{ddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddddddddddddddddddddddddddd}\"\n)\n",
        },
        .{
            .source = "x += \"a\" f\"{b}\" + \"c\" f\"{ddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddddd}\"\n",
            .wanted = "x += (\n    \"a\"\n    f\"{b}\" + \"c\"\n    f\"{dddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddd}\"\n)\n",
        },
        .{
            .source = "x: int = \"a\" f\"{b}\" + \"c\" f\"{ddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddddddddd}\"\n",
            .wanted = "x: int = (\n    \"a\"\n    f\"{b}\" + \"c\"\n    f\"{dddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddddddd}\"\n)\n",
        },
        .{
            .source = "\"a\" f\"{b}\" + \"c\" f\"{dddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddddddddddd}\"\n",
            .wanted = "(\n    \"a\"\n    f\"{b}\" + \"c\"\n    f\"{ddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddddddddddddddddd}\"\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "implicit concatenations in a chain of mixed operators and operands join as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = \"a\" f\"{b}\" == \"c\" f\"{ddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddddd}\"\n",
            .wanted = "x = (\n    \"a\"\n    f\"{b}\" == \"c\"\n    f\"{dddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddd}\"\n)\n",
        },
        .{
            .source = "x = \"a\" \"b\" + \"c\" \"d\" + foo(ddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddddddddd)\n",
            .wanted = "x = (\n    \"a\"\n    \"b\" + \"c\"\n    \"d\"\n    + foo(\n        ddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\n    )" ++
                "\n)\n",
        },
        .{
            .source = "x = \"a\" f\"{b}\" + \"c\" f\"{d}\" % (dddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddddddddddddddddddddddd)\n",
            .wanted = "x = f\"a{b}\" + f\"c{d}\" % (\n    dddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddddddddddddddddddd\n)\n",
        },
        .{
            .source = "x = \"a\" \"b\" \"c\" + foo(ddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddd)\n",
            .wanted = "x = \"abc\" + foo(\n    ddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddd\n)\n",
        },
        .{
            .source = "x = a + \"c\" f\"{d}\" + foo(dddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddd)\n",
            .wanted = "x = (\n    a + \"c\"\n    f\"{d}\" + foo(dddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddddddddddddddd)\n)\n",
        },
        .{
            .source = "x = -\"a\" f\"{b}\" + \"c\" f\"{ddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddddd}\"\n",
            .wanted = "x = (\n    -f\"a{b}\" + \"c\"\n    f\"{dddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddddddddddddddddddddddd}\"\n)\n",
        },
        .{
            .source = "x = not \"a\" f\"{b}\" + \"c\" f\"{dddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddddddddddddddddddd}\"\n",
            .wanted = "x = (\n    not \"a\"\n    f\"{b}\" + \"c\"\n    f\"{ddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddddddddddddddddddddddddd}\"\n)\n",
        },
        .{
            .source = "x = c if d else \"a\" \"b\" + \"c\" \"d\" + foo(ddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddd)\n",
            .wanted = "x = (\n    c\n    if d\n    else \"a\"\n    \"b\" + \"c\"\n    \"d\" + fo" ++
                "o(ddd" ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd)\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "implicit concatenations in a walrus, dict, with, or await chain join as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (y := \"a\" \"b\" + \"c\" \"d\" + foo(ddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddd))\n",
            .wanted = "x = (\n    y := \"a\"\n    \"b\" + \"c\"\n    \"d\" + foo(ddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddddddddddddd)\n)\n",
        },
        .{
            .source = "x = {\"k\": \"a\" \"b\" + \"c\" \"d\" + foo(ddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddd)}\n",
            .wanted = "x = {\n    \"k\": \"a\"\n    \"b\" + \"c\"\n    \"d\" + foo(ddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddddddddddddddd)\n}\n",
        },
        .{
            .source = "with a + \"c\" f\"{d}\" + foo(ddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddd) as f:\n    pass\n",
            .wanted = "with (\n    a + \"c\"\n    f\"{d}\" + foo(ddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddd) as f\n):\n    pass\n",
        },
        .{
            .source = "with \"a\" \"b\" \"c\" + foo(dddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddd) as f:\n    pass\n",
            .wanted = "with \"abc\" + foo(\n    dddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddd\n) as f:\n    pass\n",
        },
        .{
            .source = "async def f():\n    await a + \"c\" f\"{d}\" + foo(dddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddddddddddddddddd)\n",
            .wanted = "async def f():\n    (\n        await a + \"c\"\n        f\"{d}\" + foo(dd" ++
                "ddddd" ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddddddd)\n    )\n",
        },
        .{
            .source = "async def f():\n    await \"a\" \"b\" \"c\" + foo(ddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddddddddddddd)\n",
            .wanted = "async def f():\n    await \"abc\" + foo(\n        ddddddddddddddddddddddd" ++
                "ddddd" ++
                "dddddddddddddddddddddddddddddddddddddddddd\n    )\n",
        },
        .{ .source = "x = a + \"a\"\n\"b\"\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a bare expression statement joins chain concatenations only where ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "a * \"b\" \"c\"\n" },
        .{ .source = "\"a\" \"b\" == c\n" },
        .{ .source = "not a + \"b\" \"c\"\n" },
        .{ .source = "a if b * \"c\" \"d\" else e\n" },
        .{ .source = "-\"b\" \"c\"\n", .wanted = "-\"bc\"\n" },
        .{
            .source = "def f():\n    a * \"c\" f\"{d}\" * foo(dddddddddddddddddddddddddddddddddd" ++
                "ddddd" ++
                "ddddddddddddddddddddddd)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment inside an f-string replacement field breaks the field as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = f\"{a  # c\n}\"\n", .wanted = "x = f\"{\n    a  # c\n}\"\n" },
        .{ .source = "x = f\"{a\n# c\n}\"\n", .wanted = "x = f\"{\n    a\n    # c\n}\"\n" },
        .{ .source = "x = f\"{\n# c\na}\"\n", .wanted = "x = f\"{\n    # c\n    a\n}\"\n" },
        .{ .source = "x = f\"{a + b\n# c\n}\"\n", .wanted = "x = f\"{\n    a + b\n    # c\n}\"\n" },
        .{ .source = "x = f'{a  # c\n}'\n", .wanted = "x = f\"{\n    a  # c\n}\"\n" },
        .{ .source = "x = f'{a[\"b\"]  # c\n}'\n", .wanted = "x = f\"{\n    a['b']  # c\n}\"\n" },
        .{ .source = "x = f'''{a  # c\n}'''\n", .wanted = "x = f\"\"\"{\n    a  # c\n}\"\"\"\n" },
        .{ .source = "x = f\"{f'{a}'  # c\n}\"\n", .wanted = "x = f\"{\n    f'{a}'  # c\n}\"\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment before a conversion or a format spec keeps the conversion on the expression" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = f\"{a  # c\n!r}\"\n", .wanted = "x = f\"{\n    a!r  # c\n}\"\n" },
        .{ .source = "x = f\"{a  # c\n!r:b}\"\n", .wanted = "x = f\"{\n    a!r  # c\n    :b}\"\n" },
        .{
            .source = "x = f\"{a\n# c\n!r:b}\"\n",
            .wanted = "x = f\"{\n    a!r\n    # c\n    :b}\"\n",
        },
        .{ .source = "x = f\"{a!r  # c\n:b}\"\n", .wanted = "x = f\"{\n    a!r  # c\n    :b}\"\n" },
        .{ .source = "x = f\"{a!r\n:b}\"\n", .wanted = "x = f\"{a!r:b}\"\n" },
        .{ .source = "x = f\"{a:{\nb}}\"\n", .wanted = "x = f\"{a:{b}}\"\n" },
        .{
            .source = "x = f\"\"\"{a + b  # c\n!r:c}\"\"\"\n",
            .wanted = "x = f\"\"\"{\n    a + b!r  # c\n    :c}\"\"\"\n",
        },
        .{
            .source = "x = f\"{a + b  # c\n:>10}\"\n",
            .wanted = "x = f\"{\n    a + b  # c\n    :>10}\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a tuple in a broken f-string field takes the parentheses ruff gives it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = f\"{\n# c\na, b}\"\n", .wanted = "x = f\"{\n    # c\n    a, b\n}\"\n" },
        .{ .source = "x = f\"{a, b  # c\n}\"\n", .wanted = "x = f\"{\n    a, b  # c\n}\"\n" },
        .{
            .source = "x = f\"{a  # c\n, b}\"\n",
            .wanted = "x = f\"{\n    (\n        a,  # c\n        b,\n    )\n}\"\n",
        },
        .{
            .source = "x = f\"{a, b,\n}\"\n",
            .wanted = "x = f\"{\n    (\n        a,\n        b,\n    )\n}\"\n",
        },
        .{ .source = "x = f\"{\n# c\na,}\"\n", .wanted = "x = f\"{\n    # c\n    (a,)\n}\"\n" },
        .{
            .source = "x = f\"{a  # c\n,}\"\n",
            .wanted = "x = f\"{\n    (\n        a,  # c\n    )\n}\"\n",
        },
        .{
            .source = "x = f\"{\nfoo(a, b,)}\"\n",
            .wanted = "x = f\"{\n    foo(\n        a,\n        b,\n    )\n}\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a callee comment in an f-string field or after a string stays with the call as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const wide = "dddddddddddddddddddddddddddddddddddddddd";
    const field_long_argumentument = wide ++ wide ++ "dddd";
    const fstring_raised_argumentument = wide ++ "dddddddddddddddddddddddddddddddd";

    const cases = [_]Case{
        .{ .source = "x = f\"{a  # c\n(b)}\"\n", .wanted = "x = f\"{\n    a(b)  # c\n}\"\n" },
        .{
            .source = "x = f\"{a  # c\n(" ++ field_long_argumentument ++ ")}\"\n",
            .wanted = "x = f\"{\n    a(  # c\n        " ++ field_long_argumentument ++
                "\n    )\n}\"\n",
        },
        .{ .source = "x = f\"{a  # c\n(b):>10}\"\n", .wanted = "x = f\"{a(b):>10}\"  # c\n" },
        .{ .source = "x = (f\"t{a}\"  # c\n.join(b))\n", .wanted = "x = f\"t{a}\".join(b)  # c\n" },
        .{
            .source = "raise (f'{a}'  # c\n(" ++ fstring_raised_argumentument ++ "))\n",
            .wanted = "raise (\n    f\"{a}\"(  # c\n        " ++ fstring_raised_argumentument ++
                "\n    )\n)\n",
        },
        .{
            .source = "x = lambda: (f'{a}'  # c\n(d))\n",
            .wanted = "x = lambda: f\"{a}\"(d)  # c\n",
        },
        .{
            .source = "x = (\"s\" \"t\"  # c\n.join(b))\n",
            .wanted = "x = (\n    \"st\".join(b)  # c\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a one line f string field drops a trailing comma except single tuples" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = f\"{foo(a, b,)}\"\n", .wanted = "x = f\"{foo(a, b)}\"\n" },
        .{ .source = "x = f\"{foo(a,)}\"\n", .wanted = "x = f\"{foo(a)}\"\n" },
        .{ .source = "x = f\"{[a, b,]}\"\n", .wanted = "x = f\"{[a, b]}\"\n" },
        .{ .source = "x = f\"{ {a: 1,} }\"\n", .wanted = "x = f\"{ {a: 1} }\"\n" },
        .{ .source = "x = f\"{a, b,}\"\n", .wanted = "x = f\"{a, b}\"\n" },
        .{ .source = "x = f\"{a, b,:s}\"\n", .wanted = "x = f\"{a, b:s}\"\n" },
        .{ .source = "x = f\"{a, b,!r}\"\n", .wanted = "x = f\"{a, b!r}\"\n" },
        .{ .source = "x = f\"{a,}\"\n", .wanted = "x = f\"{(a,)}\"\n" },
        .{ .source = "x = f\"{(*a,)}\"\n" },
        .{ .source = "x = f\"{a[b,]}\"\n" },
        .{ .source = "x = f\"{a[b, c,]}\"\n", .wanted = "x = f\"{a[b, c]}\"\n" },
        .{ .source = "x = f\"{(lambda x,: x)}\"\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

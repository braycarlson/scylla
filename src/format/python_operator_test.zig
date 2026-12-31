const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a matrix multiplication operator that starts a line in brackets keeps its space" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "z = (x\n# c\n@ y)\n", .wanted = "z = (\n    x\n    # c\n    @ y\n)\n" },
        .{ .source = "z = (x  # c\n@ y)\n", .wanted = "z = (\n    x  # c\n    @ y\n)\n" },
        .{ .source = "z = ((x)\n# c\n@ y)\n", .wanted = "z = (\n    (x)\n    # c\n    @ y\n)\n" },
        .{ .source = "z = (x.a\n# c\n@ y)\n", .wanted = "z = (\n    x.a\n    # c\n    @ y\n)\n" },
        .{ .source = "f(x\n# c\n@ y)\n", .wanted = "f(\n    x\n    # c\n    @ y\n)\n" },
        .{ .source = "(x\n# c\n@ y)\n", .wanted = "(\n    x\n    # c\n    @ y\n)\n" },
        .{ .source = "z @= (x\n# c\n@ y)\n", .wanted = "z @= (\n    x\n    # c\n    @ y\n)\n" },
        .{
            .source = "z = (x\n# c\n@ y\n# d\n@ w)\n",
            .wanted = "z = (\n    x\n    # c\n    @ y\n    # d\n    @ w\n)\n",
        },
        .{
            .source = "def f():\n    return (x\n# c\n@ y)\n",
            .wanted = "def f():\n    return (\n        x\n        # c\n        @ y\n    )\n",
        },
        .{ .source = "z = (x\n@ y)\n", .wanted = "z = x @ y\n" },
        .{ .source = "z = (x @\n# c\ny)\n", .wanted = "z = (\n    x\n    @\n    # c\n    y\n)\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a decorator keeps its at sign against the expression" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "@d\ndef f():\n    pass\n" },
        .{ .source = "@ d\ndef f():\n    pass\n", .wanted = "@d\ndef f():\n    pass\n" },
        .{ .source = "# c\n@d\ndef f():\n    pass\n" },
        .{
            .source = "class A:\n    x = 1\n    @d\n    def f(self):\n        pass\n",
            .wanted = "class A:\n    x = 1\n\n    @d\n    def f(self):\n        pass\n",
        },
        .{ .source = "@(d)\ndef f():\n    pass\n" },
        .{
            .source = "x = 1\n@d.e(f)\ndef f():\n    pass\n",
            .wanted = "x = 1\n\n\n@d.e(f)\ndef f():\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a bare tuple with a broken item parenthesizes outside a two-item return" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = f(a,), 1\n",
            .wanted = "x = (\n    f(\n        a,\n    ),\n    1,\n)\n",
        },
        .{
            .source = "x += f(a,), 1\n",
            .wanted = "x += (\n    f(\n        a,\n    ),\n    1,\n)\n",
        },
        .{
            .source = "x: T = f(a,), 1\n",
            .wanted = "x: T = (\n    f(\n        a,\n    ),\n    1,\n)\n",
        },
        .{
            .source = "x = a, b = f(c,), 1\n",
            .wanted = "x = a, b = (\n    f(\n        c,\n    ),\n    1,\n)\n",
        },
        .{
            .source = "for x in 1, [a, b,]:\n    pass\n",
            .wanted = "for x in (\n    1,\n    [\n        a,\n        b,\n    ],\n):\n    pass\n",
        },
        .{
            .source = "x = 1, lambda: f(a,)\n",
            .wanted = "x = (\n    1,\n    lambda: f(\n        a,\n    ),\n)\n",
        },
        .{
            .source = "f(a,), 1, 2\n",
            .wanted = "(\n    f(\n        a,\n    ),\n    1,\n    2,\n)\n",
        },
        .{
            .source = "def f():\n    return g(a,), 1\n",
            .wanted = "def f():\n    return g(\n        a,\n    ), 1\n",
        },
        .{
            .source = "def f():\n    return g(a,), 1, 2\n",
            .wanted = "def f():\n    return (\n        g(\n            a,\n        ),\n" ++
                "        1,\n        2,\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a dict key break does not split its value operators" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = {f(a,): v + w}\n",
            .wanted = "x = {\n    f(\n        a,\n    ): v + w\n}\n",
        },
        .{
            .source = "x = {f(a,): v + w for a in y}\n",
            .wanted = "x = {\n    f(\n        a,\n    ): v + w\n    for a in y\n}\n",
        },
        .{
            .source = "x = {f(a,): v if c else w}\n",
            .wanted = "x = {\n    f(\n        a,\n    ): v if c else w\n}\n",
        },
        .{
            .source = "x = {f(  # c\n    a): v + w}\n",
            .wanted = "x = {\n    f(  # c\n        a\n    ): v + w\n}\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a dict key with a forced break splits its own operators" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = {f(a,) + g(b): [c,]}\n",
            .wanted = "x = {\n    f(\n        a,\n    )\n    + g(b): [\n        c,\n    ]\n}\n",
        },
        .{
            .source = "x = {f(a,) + g(b): 1 for k in y}\n",
            .wanted = "x = {\n    f(\n        a,\n    )\n    + g(b): 1\n    for k in y\n}\n",
        },
        .{
            .source = "x = {\"%s\" % (a, b,): 1 for k in y}\n",
            .wanted = "x = {\n    \"%s\"\n    % (\n        a,\n        b,\n    ): 1\n" ++
                "    for k in y\n}\n",
        },
        .{
            .source = "x = {f(  # c\n    a) + g(b): [c]}\n",
            .wanted = "x = {\n    f(  # c\n        a\n    )\n    + g(b): [c]\n}\n",
        },
        .{
            .source = "x = {min(a,).lstrip(\"-\",).replace(\"-\", \"_\",): s for s in y}\n",
            .wanted = "x = {\n    min(\n        a,\n    )\n    .lstrip(\n        \"-\",\n" ++
                "    )\n    .replace(\n        \"-\",\n        \"_\",\n    ): s\n" ++
                "    for s in y\n}\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented last item of a subscript tuple gets a trailing comma" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = d[\n    1,  # c\n    2  # d\n]\n",
            .wanted = "x = d[\n    1,  # c\n    2,  # d\n]\n",
        },
        .{
            .source = "def f() -> tuple[\n    int,  # c\n    str  # d\n]:\n    pass\n",
            .wanted = "def f() -> tuple[\n    int,  # c\n    str,  # d\n]:\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "many keyword arguments and parameter defaults format in linear time" {
    const gpa = std.testing.allocator;
    const count: u32 = 10_000;
    var runner: Runner = undefined;

    try runner.init(gpa);
    defer runner.deinit(gpa);

    var call_source: std.ArrayList(u8) = .empty;
    defer call_source.deinit(gpa);

    var call_wanted: std.ArrayList(u8) = .empty;
    defer call_wanted.deinit(gpa);

    try call_source.appendSlice(gpa, "f(");
    try call_wanted.appendSlice(gpa, "f(\n");

    for (0..count) |index| {
        var piece_buffer: [32]u8 = undefined;
        const piece = try std.mem.print(&piece_buffer, "a{d}=b{d}", .{ index, index });

        if (index > 0) try call_source.appendSlice(gpa, ", ");

        try call_source.appendSlice(gpa, piece);
        try call_wanted.appendSlice(gpa, "    ");
        try call_wanted.appendSlice(gpa, piece);
        try call_wanted.appendSlice(gpa, ",\n");
    }

    try call_source.appendSlice(gpa, ")\n");
    try call_wanted.appendSlice(gpa, ")\n");

    const call_formatted = try runner.format(call_source.items);

    try std.testing.expectEqualStrings(call_wanted.items, call_formatted);

    var def_source: std.ArrayList(u8) = .empty;
    defer def_source.deinit(gpa);

    var def_wanted: std.ArrayList(u8) = .empty;
    defer def_wanted.deinit(gpa);

    try def_source.appendSlice(gpa, "def f(");
    try def_wanted.appendSlice(gpa, "def f(\n");

    for (0..count) |index| {
        var piece_buffer: [32]u8 = undefined;
        const piece = try std.mem.print(&piece_buffer, "a{d}=b{d}", .{ index, index });

        if (index > 0) try def_source.appendSlice(gpa, ", ");

        try def_source.appendSlice(gpa, piece);
        try def_wanted.appendSlice(gpa, "    ");
        try def_wanted.appendSlice(gpa, piece);
        try def_wanted.appendSlice(gpa, ",\n");
    }

    try def_source.appendSlice(gpa, "):\n    pass\n");
    try def_wanted.appendSlice(gpa, "):\n    pass\n");

    const def_formatted = try runner.format(def_source.items);

    try std.testing.expectEqualStrings(def_wanted.items, def_formatted);
}

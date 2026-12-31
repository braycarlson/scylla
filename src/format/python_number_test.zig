const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "a decimal literal before an attribute takes the parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const integer_wanted = "x = (1).real\n";

    const long_name = "dddddddddddddddddddddddddddddddddddddddd" ++
        "dddddddddddddddddddddddddddddddddddddddd";

    const cases = [_]Case{
        .{ .source = "x = 1 .real\n", .wanted = integer_wanted },
        .{ .source = "x = 1 .bit_length()\n", .wanted = "x = (1).bit_length()\n" },
        .{ .source = "x = 1.5 .real\n", .wanted = "x = (1.5).real\n" },
        .{ .source = "x = 1..real\n", .wanted = "x = (1.0).real\n" },
        .{ .source = "x = 1e5.real\n", .wanted = "x = (1e5).real\n" },
        .{ .source = "x = -1 .real\n", .wanted = "x = -(1).real\n" },
        .{ .source = "@1 .real\ndef f(): pass\n", .wanted = "@(1).real\ndef f():\n    pass\n" },
        .{ .source = "x = 1 \\\n.real\n", .wanted = integer_wanted },
        .{
            .source = "x = 1 .real.imag(" ++ long_name ++ ")\n",
            .wanted = "x = (1).real.imag(\n    " ++ long_name ++ "\n)\n",
        },
        .{ .source = "x = 0x1 .real\n", .wanted = "x = 0x1.real\n" },
        .{ .source = "x = 1j.real\n" },
        .{ .source = "x = 1 .real  # fmt: skip\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a decimal literal before an attribute in a format field takes the parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = f\"{1 .real}\"\n", .wanted = "x = f\"{(1).real}\"\n" },
        .{ .source = "x = f\"{x:{1 .real}}\"\n", .wanted = "x = f\"{x:{(1).real}}\"\n" },
        .{
            .source = "x = f\"{\n1 .real  # c\n}\"\n",
            .wanted = "x = f\"{\n    (1).real  # c\n}\"\n",
        },
        .{ .source = "x = f\"{1 .real=}\"\n" },
        .{ .source = "x = f\"{x=:{1 .real}}\"\n" },
        .{ .source = "x = f\"{f'{x=}' + 1 .real=}\"\n" },
        .{
            .source = "x = f\"{1 .real=} {1 .real}\"\n",
            .wanted = "x = f\"{1 .real=} {(1).real}\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after a decimal literal before an attribute stays with the literal" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = (1  # c\n.real)\n", .wanted = "x = (\n    1  # c\n).real\n" },
        .{ .source = "x = (1\n# c\n.real)\n", .wanted = "x = (\n    (1)\n    # c\n    .real\n)\n" },
        .{
            .source = "x = (1  # a\n# b\n.real)\n",
            .wanted = "x = (\n    (\n        1  # a\n    )\n    # b\n    .real\n)\n",
        },
        .{ .source = "x = (\n    1  # a\n    .real\n)\n", .wanted = "x = (\n    1  # a\n).real\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a power hugs an operand whose parenthesized part is simple" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = 1 .real ** 2\n", .wanted = "x = (1).real**2\n" },
        .{ .source = "x = 2 ** -1 .real\n", .wanted = "x = 2**-(1).real\n" },
        .{ .source = "x = (a).b ** 2\n", .wanted = "x = (a).b**2\n" },
        .{ .source = "x = 2 ** -(x)\n", .wanted = "x = 2**-(x)\n" },
        .{ .source = "x = \"a\".b ** 2\n" },
        .{ .source = "x = {a}.b ** 2\n" },
        .{ .source = "x = (a) ** 2\n" },
        .{ .source = "x = f(x).y ** 2\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "redundant parentheses around a commented decimal literal attribute are dropped" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = (\n    1 .real  # c\n)\n", .wanted = "x = (1).real  # c\n" },
        .{ .source = "x = (1 .real  # c\n)\n", .wanted = "x = (1).real  # c\n" },
        .{
            .source = "x = (\n    1 .bit_length()  # c\n)\n",
            .wanted = "x = (1).bit_length()  # c\n",
        },
        .{ .source = "x = (\n    1.5 .real  # c\n)\n", .wanted = "x = (1.5).real  # c\n" },
        .{ .source = "x = (\n    1 .real.imag  # c\n)\n", .wanted = "x = (1).real.imag  # c\n" },
        .{ .source = "x = (\n    1 .real[0]  # c\n)\n", .wanted = "x = (1).real[0]  # c\n" },
        .{
            .source = "def f():\n    return (\n        1 .real  # c\n    )\n",
            .wanted = "def f():\n    return (1).real  # c\n",
        },
        .{ .source = "x += (\n    1 .real  # c\n)\n", .wanted = "x += (1).real  # c\n" },
        .{ .source = "x: int = (\n    1 .real  # c\n)\n", .wanted = "x: int = (1).real  # c\n" },
        .{
            .source = "if (\n    1 .real  # c\n):\n    pass\n",
            .wanted = "if (1).real:  # c\n    pass\n",
        },
        .{ .source = "x = ((\n    1 .real  # c\n))\n", .wanted = "x = (1).real  # c\n" },
        .{ .source = "x = (\n    -1 .real  # c\n)\n", .wanted = "x = -(1).real  # c\n" },
        .{ .source = "x = (\n    not 1 .real  # c\n)\n", .wanted = "x = not (1).real  # c\n" },
        .{
            .source = "for x in (\n    1 .real  # c\n):\n    pass\n",
            .wanted = "for x in (1).real:  # c\n    pass\n",
        },
        .{ .source = "assert (\n    1 .real  # c\n)\n", .wanted = "assert (1).real  # c\n" },
        .{ .source = "del (\n    1 .real  # c\n)\n", .wanted = "del (1).real  # c\n" },
        .{
            .source = "if (\n    1  # c\n    .real\n):\n    pass\n",
            .wanted = "if (\n    1  # c\n).real:\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

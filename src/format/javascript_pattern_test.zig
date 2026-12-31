const std = @import("std");
const expect_javascript = @import("javascript_test.zig").expect_formatted;
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "a nested pattern does not keep the line break of the source" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const { a: {\n b,\n d }, } = c;\n",
            .wanted =
            \\const {
            \\    a: { b, d },
            \\} = c;
            \\
            ,
        },
        .{
            .source = "function f({ a: {\n b,\n d } }) {}\n",
            .wanted =
            \\function f({ a: { b, d } }) {}
            \\
            ,
        },
        .{
            .source = "const [{\n a,\n b }] = c;\n",
            .wanted =
            \\const [{ a, b }] = c;
            \\
            ,
        },
        .{
            .source = "({ a: {\n b } } = c);\n",
            .wanted =
            \\({
            \\    a: { b },
            \\} = c);
            \\
            ,
        },
        .{
            .source = "for (const { a: {\n b } } of c) {}\n",
            .wanted =
            \\for (const {
            \\    a: { b },
            \\} of c) {
            \\}
            \\
            ,
        },
        .{
            .source = "(({ a: {\n b } }) => b)(c);\n",
            .wanted =
            \\(({ a: { b } }) => b)(c);
            \\
            ,
        },
        .{
            .source = "try {} catch ({ a: {\n b } }) {}\n",
            .wanted =
            \\try {
            \\} catch ({ a: { b } }) {}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a default in a pattern keeps its blank line and nothing else of the source" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const { a = [q,\n\n r] } = c;\n",
            .wanted =
            \\const {
            \\    a = [
            \\        q,
            \\
            \\        r,
            \\    ],
            \\} = c;
            \\
            ,
        },
        .{
            .source = "const { a = { q,\n\n r } } = c;\n",
            .wanted =
            \\const {
            \\    a = {
            \\        q,
            \\
            \\        r,
            \\    },
            \\} = c;
            \\
            ,
        },
        .{
            .source = "const { a = f(q,\n\n r) } = c;\n",
            .wanted =
            \\const {
            \\    a = f(
            \\        q,
            \\
            \\        r,
            \\    ),
            \\} = c;
            \\
            ,
        },
        .{
            .source = "function f({ a = [q,\n\n r] }) {}\n",
            .wanted =
            \\function f({
            \\    a = [
            \\        q,
            \\
            \\        r,
            \\    ],
            \\}) {}
            \\
            ,
        },
        .{
            .source = "({ a = { q,\n\n r } } = c);\n",
            .wanted =
            \\({
            \\    a = {
            \\        q,
            \\
            \\        r,
            \\    },
            \\} = c);
            \\
            ,
        },
        .{
            .source = "const { a = { q,\n r } } = c;\n",
            .wanted =
            \\const { a = { q, r } } = c;
            \\
            ,
        },
        .{
            .source = "function f({ a = { q,\n r } }) {}\n",
            .wanted =
            \\function f({ a = { q, r } }) {}
            \\
            ,
        },
        .{
            .source = "const { a = [q,\n r] } = c;\n",
            .wanted =
            \\const { a = [q, r] } = c;
            \\
            ,
        },
        .{
            .source = "const { a = {\n q,\n r } } = c;\n",
            .wanted =
            \\const {
            \\    a = {
            \\        q,
            \\        r,
            \\    },
            \\} = c;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a pattern of three entries with a rename or a default breaks before a broken value" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const { a: b, c, d } = f({\n x: 1 });\n",
            .wanted =
            \\const {
            \\    a: b,
            \\    c,
            \\    d,
            \\} = f({
            \\    x: 1,
            \\});
            \\
            ,
        },
        .{
            .source = "const { a = 1, c, d } = {\n x: 1 };\n",
            .wanted =
            \\const {
            \\    a = 1,
            \\    c,
            \\    d,
            \\} = {
            \\    x: 1,
            \\};
            \\
            ,
        },
        .{
            .source = "const { a: b, c, ...d } = f(() => { a; });\n",
            .wanted =
            \\const {
            \\    a: b,
            \\    c,
            \\    ...d
            \\} = f(() => {
            \\    a;
            \\});
            \\
            ,
        },
        .{
            .source = "({ a: b, c, d } = f({\n x: 1 }));\n",
            .wanted =
            \\({
            \\    a: b,
            \\    c,
            \\    d,
            \\} = f({
            \\    x: 1,
            \\}));
            \\
            ,
        },
        .{
            .source = "let x = 1, { a: b, c, d } = `\n`;\n",
            .wanted =
            \\let x = 1,
            \\    {
            \\        a: b,
            \\        c,
            \\        d,
            \\    } = `
            \\`;
            \\
            ,
        },
        .{
            .source = "const { a: b, c, d } = [[1, 2], [3, 4]];\n",
            .wanted =
            \\const {
            \\    a: b,
            \\    c,
            \\    d,
            \\} = [
            \\    [1, 2],
            \\    [3, 4],
            \\];
            \\
            ,
        },
        .{
            .source = "const { a: b, c } = f({\n x: 1 });\n",
            .wanted =
            \\const { a: b, c } = f({
            \\    x: 1,
            \\});
            \\
            ,
        },
        .{
            .source = "const { a, b, c } = f({\n x: 1 });\n",
            .wanted =
            \\const { a, b, c } = f({
            \\    x: 1,
            \\});
            \\
            ,
        },
        .{
            .source = "const { a: b, c, d } = f([\n1]);\n",
            .wanted =
            \\const { a: b, c, d } = f([1]);
            \\
            ,
        },
        .{
            .source = "const { a: b, c, d } = f(() => {});\n",
            .wanted =
            \\const { a: b, c, d } = f(() => {});
            \\
            ,
        },
        .{
            .source = "for (const { a: b, c, d } of f({\n x: 1 })) {}\n",
            .wanted =
            \\for (const { a: b, c, d } of f({
            \\    x: 1,
            \\})) {
            \\}
            \\
            ,
        },
        .{
            .source = "const { a: b, c, d } = e, g = f({\n x: 1 });\n",
            .wanted =
            \\const { a: b, c, d } = e,
            \\    g = f({
            \\        x: 1,
            \\    });
            \\
            ,
        },
        .{
            .source = "const { a: b, c, d } = f({\n x: 1 }), g = e;\n",
            .wanted =
            \\const {
            \\        a: b,
            \\        c,
            \\        d,
            \\    } = f({
            \\        x: 1,
            \\    }),
            \\    g = e;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

const std = @import("std");
const Held = @import("typescript_test.zig").Held;
const expect_javascript = @import("javascript_test.zig").expect_formatted;
const expect_linear_runs = @import("javascript_test.zig").expect_linear_runs;
const expect_tsx = @import("typescript_test.zig").expect_formatted_tsx;
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "a binary operand behind a function in a template hole settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = `a ${a || function () { return 3; }} b`;\n",
            .wanted =
            \\x = `a ${
            \\    a ||
            \\    function () {
            \\        return 3;
            \\    }
            \\} b`;
            \\
            ,
        },
        .{
            .source = "x = `a ${`c ${1 + (function () { return 3; })() + 3} d`} b`;\n",
            .wanted =
            \\x = `a ${`c ${
            \\    1 +
            \\    (function () {
            \\        return 3;
            \\    })() +
            \\    3
            \\} d`} b`;
            \\
            ,
        },
        .{
            .source = "x = `a ${`c ${1 + (function () { return 3; })() + 3} d` + 1} b`;\n",
            .wanted =
            \\x = `a ${
            \\    `c ${
            \\        1 +
            \\        (function () {
            \\            return 3;
            \\        })() +
            \\        3
            \\    } d` + 1
            \\} b`;
            \\
            ,
        },
        .{
            .source = "f(`a ${1 + (function () { return 3; })() + 3} b`);\n",
            .wanted =
            \\f(
            \\    `a ${
            \\        1 +
            \\        (function () {
            \\            return 3;
            \\        })() +
            \\        3
            \\    } b`,
            \\);
            \\
            ,
        },
        .{
            .source = "f(function () { return `a ${1 + (function () { return 3; }" ++
                ")() + 3} b`; });\n",
            .wanted =
            \\f(function () {
            \\    return `a ${
            \\        1 +
            \\        (function () {
            \\            return 3;
            \\        })() +
            \\        3
            \\    } b`;
            \\});
            \\
            ,
        },
        .{
            .source = "x = { a: [`a ${1 + (function () { return { a, b: () => { c" ++
                "; } }; })() + 3} b`] };\n",
            .wanted =
            \\x = {
            \\    a: [
            \\        `a ${
            \\            1 +
            \\            (function () {
            \\                return {
            \\                    a,
            \\                    b: () => {
            \\                        c;
            \\                    },
            \\                };
            \\            })() +
            \\            3
            \\        } b`,
            \\    ],
            \\};
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a block comment in the arguments of a chain settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = chatMarks.map((/** t */ m) => m.n).join(\", \");\n",
            .wanted = "x = chatMarks.map((/** t */ m) => m.n).join(\", \");\n",
        },
        .{
            .source = "x = chatMarks.map((/** t */ m) => m.split(\"/\").slice(-1)" ++
                "[0]).join(\", \");\n",
            .wanted = "x = chatMarks.map((/** t */ m) => m.split(\"/\").slice(-1)" ++
                "[0]).join(\", \");\n",
        },
        .{
            .source = "x = `${chatMarks.map((/** t */ m) => m.n).join(\", \").f()}`;\n",
            .wanted =
            \\x = `${chatMarks
            \\    .map((/** t */ m) => m.n)
            \\    .join(", ")
            \\    .f()}`;
            \\
            ,
        },
        .{
            .source = "x = a.map((m) => m.n /* c */).join(\", \");\n",
            .wanted = "x = a.map((m) => m.n /* c */).join(\", \");\n",
        },
        .{
            .source = "x = a.map((m) => /* c */ m.n).join(\", \");\n",
            .wanted = "x = a.map((m) => /* c */ m.n).join(\", \");\n",
        },
        .{
            .source = "x = a.map((m) => m.n, /* c */).join(\", \");\n",
            .wanted = "x = a.map((m) => m.n /* c */).join(\", \");\n",
        },
        .{
            .source = "x = a.map(b, /* c */ 1).c(d).join(\", \");\n",
            .wanted = "x = a.map(b, /* c */ 1).c(d).join(\", \");\n",
        },
        .{
            .source = "await a.b(/* c */ 1).c(2);\n",
            .wanted = "await a.b(/* c */ 1).c(2);\n",
        },
        .{
            .source = "x = a.map(/* c */).c(d).join(\", \");\n",
            .wanted = "x = a.map(/* c */).c(d).join(\", \");\n",
        },
        .{
            .source = "x = a.map([]).c(d /* c */).join(\", \");\n",
            .wanted = "x = a.map([]).c(d /* c */).join(\", \");\n",
        },
        .{
            .source = "x = a.map(d(/* c */ e)).c(d).join(\", \");\n",
            .wanted = "x = a.map(d(/* c */ e)).c(d).join(\", \");\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a body behind a tuple or an object return type settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { f(): [any?] { if (a) { b; } const c = d; } g() { } }\n",
            .wanted =
            \\class A {
            \\    f(): [any?] {
            \\        if (a) {
            \\            b;
            \\        }
            \\        const c = d;
            \\    }
            \\    g() {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { f(): [any?, any?] | c { b; c; } g() { } }\n",
            .wanted =
            \\class A {
            \\    f(): [any?, any?] | c {
            \\        b;
            \\        c;
            \\    }
            \\    g() {}
            \\}
            \\
            ,
        },
        .{
            .source = "export declare const enum A {} b();\n",
            .wanted =
            \\export declare const enum A {}
            \\b();
            \\
            ,
        },
        .{
            .source = "function f(): [a: b, c?: d, ...e: f[]] { b; c; }\n",
            .wanted =
            \\function f(): [a: b, c?: d, ...e: f[]] {
            \\    b;
            \\    c;
            \\}
            \\
            ,
        },
        .{
            .source = "/* c */ x && assertEqual(true, \"Invalid defer block id fo" ++
                "und in a comment node.\", bbbbbbbb, cccccc);\n",
            .wanted =
            \\/* c */ x &&
            \\    assertEqual(
            \\        true,
            \\        "Invalid defer block id found in a comment node.",
            \\        bbbbbbbb,
            \\        cccccc,
            \\    );
            \\
            ,
        },
        .{
            .source = "function f(): { elements?: channels.A[]; options?: SelectO" ++
                "ption[] } {} async function g(a: B) { b; }\n",
            .wanted =
            \\function f(): { elements?: channels.A[]; options?: SelectOption[] } {}
            \\async function g(a: B) {
            \\    b;
            \\}
            \\
            ,
        },
        .{
            .source = "if (\n// c\n(isHydrating = oldVNode._flags & MODE_HYDRATE," ++
                " tmp = oldVNode._component._excess)) { a; }\n",
            .wanted =
            \\if (
            \\    // c
            \\    ((isHydrating = oldVNode._flags & MODE_HYDRATE),
            \\    (tmp = oldVNode._component._excess))
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "x = node.position.start.line === node.position.end.line ? " ++
                "\"\" : options.originalText.slice(node.position.start.offs" ++
                "et, node.position.end.offset)\n// c\n.match(b)[1];\n",
            .wanted =
            \\x =
            \\    node.position.start.line === node.position.end.line
            \\        ? ""
            \\        : options.originalText
            \\              .slice(node.position.start.offset, node.position.end.offset)
            \\              // c
            \\              .match(b)[1];
            \\
            ,
        },
        .{
            .source = "function f(): { a: b } {} g();\n",
            .wanted =
            \\function f(): { a: b } {}
            \\g();
            \\
            ,
        },
        .{
            .source = "if (a) {} else {} g();\n",
            .wanted =
            \\if (a) {
            \\} else {
            \\}
            \\g();
            \\
            ,
        },
        .{
            .source = "class A { f(): T extends B ? C<D> : null { a; } g() {} }\n",
            .wanted =
            \\class A {
            \\    f(): T extends B ? C<D> : null {
            \\        a;
            \\    }
            \\    g() {}
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a call in an operand of a comparison settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "if (a && (c || ff(ff(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaa * aaaaaaaaaa) + ff(bbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbb * c)) > b)) {}\n",
            .wanted =
            \\if (
            \\    a &&
            \\    (c ||
            \\        ff(
            \\            ff(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa * aaaaaaaaaa) +
            \\                ff(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb * c),
            \\        ) > b)
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "if (a && (c || ff(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb) > -1)) {}\n",
            .wanted =
            \\if (
            \\    a &&
            \\    (c ||
            \\        ff(
            \\            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +
            \\                bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        ) > -1)
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "if ((c || ff(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                ") > -1) && a) {}\n",
            .wanted =
            \\if (
            \\    (c ||
            \\        ff(
            \\            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +
            \\                bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        ) > -1) &&
            \\    a
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "x = a && (c || ff(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb) > -1);\n",
            .wanted =
            \\x =
            \\    a &&
            \\    (c ||
            \\        ff(
            \\            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +
            \\                bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        ) > -1);
            \\
            ,
        },
        .{
            .source = "if (a && (c || ff(ff(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaa) + ff(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)" ++
                ") > -1)) {}\n",
            .wanted =
            \\if (
            \\    a &&
            \\    (c ||
            \\        ff(
            \\            ff(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) +
            \\                ff(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb),
            \\        ) > -1)
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "if (a && (c || ff(ff(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaa * aaaaaaaaaa) + ff(bbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbb * c)) + 1)) {}\n",
            .wanted =
            \\if (
            \\    a &&
            \\    (c ||
            \\        ff(
            \\            ff(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa * aaaaaaaaaa) +
            \\                ff(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb * c),
            \\        ) + 1)
            \\) {
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a cast comment around a function or an object settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "a = /** @type {T} */ (function () { a; });\n",
            .wanted =
            \\a = /** @type {T} */ (
            \\    function () {
            \\        a;
            \\    }
            \\);
            \\
            ,
        },
        .{
            .source = "x = ((a) => (b) => c)(d);\n",
            .wanted =
            \\x = (
            \\    (a) => (b) =>
            \\        c
            \\)(d);
            \\
            ,
        },
        .{
            .source = "x = (\n (a) => (b) => longlonglonglonglonglonglonglong(lon" ++
                "glonglonglonglonglonglonglong, longlonglong))(d);\n",
            .wanted = "x = (\n" ++
                "    (a) => (b) =>\n" ++
                "        longlonglonglonglonglonglonglong(longlonglonglongl" ++
                "onglonglonglong, longlonglong)\n" ++
                ")(d);\n",
        },
        .{
            .source = "a = /** @type {T} */ (b ? c : () => { d; });\n",
            .wanted =
            \\a = /** @type {T} */ (
            \\    b
            \\        ? c
            \\        : () => {
            \\              d;
            \\          }
            \\);
            \\
            ,
        },
        .{
            .source = "a = /** @type {T} */ (async b => { d; });\n",
            .wanted =
            \\a = /** @type {T} */ (
            \\    async (b) => {
            \\        d;
            \\    }
            \\);
            \\
            ,
        },
        .{
            .source = "/** @type {T} */ (() => { a; })();\n",
            .wanted =
            \\/** @type {T} */ (
            \\    () => {
            \\        a;
            \\    }
            \\)();
            \\
            ,
        },
        .{
            .source = "x = () => /** @type {T} */ (function () { a; });\n",
            .wanted =
            \\x = () =>
            \\    /** @type {T} */ (
            \\        function () {
            \\            a;
            \\        }
            \\    );
            \\
            ,
        },
        .{
            .source = "x = ((a) => async (b) => c)(d);\n",
            .wanted =
            \\x = (
            \\    (a) => async (b) =>
            \\        c
            \\)(d);
            \\
            ,
        },
        .{
            .source = "f(((a) => (b) => c)(d));\n",
            .wanted =
            \\f(
            \\    (
            \\        (a) => (b) =>
            \\            c
            \\    )(d),
            \\);
            \\
            ,
        },
        .{
            .source = "x = ((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) => (bbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb) => (cccccccccccccccccccc) => c)(d);\n",
            .wanted =
            \\x = (
            \\    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) =>
            \\    (bbbbbbbbbbbbbbbbbbbbbbbbbbbbb) =>
            \\    (cccccccccccccccccccc) =>
            \\        c
            \\)(d);
            \\
            ,
        },
        .{
            .source = "x = ((a) => (b) => `c`)(d);\n",
            .wanted =
            \\x = (
            \\    (a) => (b) =>
            \\        `c`
            \\)(d);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a cast comment in front of a conditional settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const fooooba3 = /** @type {Array.<fooo.barr.baaaaaaz>} */" ++
                " (fooobaarbazzItems || foo) ? foo : bar;\n",
            .wanted =
            \\const fooooba3 = /** @type {Array.<fooo.barr.baaaaaaz>} */ (fooobaarbazzItems || foo)
            \\    ? foo
            \\    : bar;
            \\
            ,
        },
        .{
            .source = "x = /** @type {Array.<fooo.barr.baaaaaaz>} */ (fooobaarbaz" ++
                "zItemsrrrrrrrrrrrrrrrrr || foo) ? foo : bar;\n",
            .wanted =
            \\x = /** @type {Array.<fooo.barr.baaaaaaz>} */ (
            \\    fooobaarbazzItemsrrrrrrrrrrrrrrrrr || foo
            \\)
            \\    ? foo
            \\    : bar;
            \\
            ,
        },
        .{
            .source = "if (a && (c || ff(ff(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaa * aaaaaaaaaa) + ff(bbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbb * c)) > -1)) {}\n",
            .wanted =
            \\if (
            \\    a &&
            \\    (c ||
            \\        ff(
            \\            ff(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa * aaaaaaaaaa) +
            \\                ff(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb * c),
            \\        ) > -1)
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "x = `a ${1 + 2 + (function () { return 3; })() + 3} b`;\n",
            .wanted =
            \\x = `a ${
            \\    1 +
            \\    2 +
            \\    (function () {
            \\        return 3;
            \\    })() +
            \\    3
            \\} b`;
            \\
            ,
        },
        .{
            .source = "x = `a ${1 + 2 + (function () { return 3; })() + 3 + 4} b`;\n",
            .wanted =
            \\x = `a ${
            \\    1 +
            \\    2 +
            \\    (function () {
            \\        return 3;
            \\    })() +
            \\    3 +
            \\    4
            \\} b`;
            \\
            ,
        },
        .{
            .source = "x = `a ${(function () { return 3; })() + 3 + 4} b`;\n",
            .wanted =
            \\x = `a ${
            \\    (function () {
            \\        return 3;
            \\    })() +
            \\    3 +
            \\    4
            \\} b`;
            \\
            ,
        },
        .{
            .source = "{ x = `a ${1 + 2 + (function () { return 3; })() + 3 + 4} b`; }\n",
            .wanted =
            \\{
            \\    x = `a ${
            \\        1 +
            \\        2 +
            \\        (function () {
            \\            return 3;
            \\        })() +
            \\        3 +
            \\        4
            \\    } b`;
            \\}
            \\
            ,
        },
        .{
            .source = "x = { a: `a ${1 + 2 + (function () { return 3; })() + 3 + 4} b` };\n",
            .wanted =
            \\x = {
            \\    a: `a ${
            \\        1 +
            \\        2 +
            \\        (function () {
            \\            return 3;
            \\        })() +
            \\        3 +
            \\        4
            \\    } b`,
            \\};
            \\
            ,
        },
        .{
            .source = "x = /** @type {T} */ (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                " || bbbbbbbbbbbbbbbbbbbbbb) ? foo : bar;\n",
            .wanted =
            \\x = /** @type {T} */ (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || bbbbbbbbbbbbbbbbbbbbbb)
            \\    ? foo
            \\    : bar;
            \\
            ,
        },
        .{
            .source = "x = /** @type {T} */ (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaa || bbbbbbbbbbbbbbbbbbbbbb) ? foo : bar;\n",
            .wanted =
            \\x = /** @type {T} */ (
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || bbbbbbbbbbbbbbbbbbbbbb
            \\)
            \\    ? foo
            \\    : bar;
            \\
            ,
        },
        .{
            .source = "class A { a = /** @type {T} */ (aaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaa || bbbbbbbbbbbbbbbbb) ? foo : bar; }\n",
            .wanted =
            \\class A {
            \\    a = /** @type {T} */ (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || bbbbbbbbbbbbbbbbb)
            \\        ? foo
            \\        : bar;
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a cast comment on a line of its own behind an equals sign settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x =\n    /** @type {T} */ (aa || b) ? foo : bar;\n",
            .wanted = "x = /** @type {T} */ (aa || b) ? foo : bar;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a class expression in an operand or a test settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = class { a = 1 } ? b : c;\n",
            .wanted =
            \\x = class {
            \\    a = 1;
            \\}
            \\    ? b
            \\    : c;
            \\
            ,
        },
        .{
            .source = "x = function () { a } ? b : c;\n",
            .wanted =
            \\x = function () {
            \\    a;
            \\}
            \\    ? b
            \\    : c;
            \\
            ,
        },
        .{
            .source = "x = (class A { a = 1 }) ? b : c;\n",
            .wanted =
            \\x = class A {
            \\    a = 1;
            \\}
            \\    ? b
            \\    : c;
            \\
            ,
        },
        .{
            .source = "f(class { a = 1 } ? b : c);\n",
            .wanted =
            \\f(
            \\    class {
            \\        a = 1;
            \\    }
            \\        ? b
            \\        : c,
            \\);
            \\
            ,
        },
        .{
            .source = "const { a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb) } = c;\n",
            .wanted =
            \\const {
            \\    a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb),
            \\} = c;
            \\
            ,
        },
        .{
            .source = "x = `${a + /* c */  c}`;\n",
            .wanted = "x = `${a + /* c */ c}`;\n",
        },
        .{
            .source = "x = `${/* c */  c}`;\n",
            .wanted = "x = `${/* c */ c}`;\n",
        },
        .{
            .source = "setTimeout(() => /* c */ { a; }, b);\n",
            .wanted =
            \\setTimeout(() => /* c */ {
            \\    a;
            \\}, b);
            \\
            ,
        },
        .{
            .source = "void 0 instanceof d;\n",
            .wanted = "(void 0) instanceof d;\n",
        },
        .{
            .source = "!a in b;\n",
            .wanted = "(!a) in b;\n",
        },
        .{
            .source = "-a in b;\n",
            .wanted = "(-a) in b;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a class whose heritage is a long chain settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "module.exports = class A extends longlonglonglonglonglongl" ++
                "onglong(longlonglonglonglonglonglonglong, longlonglong) {" ++
                "\n d() {} };\n",
            .wanted =
            \\module.exports = class A extends (
            \\    longlonglonglonglonglonglonglong(longlonglonglonglonglonglonglong, longlonglong)
            \\) {
            \\    d() {}
            \\};
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment around an arrow body settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "setTimeout(() => /* c */ { a; }, b);\n",
            .wanted =
            \\setTimeout(() => /* c */ {
            \\    a;
            \\}, b);
            \\
            ,
        },
        .{
            .source = "setTimeout(() /* c */ => { a; }, b);\n",
            .wanted =
            \\setTimeout(
            \\    () /* c */ => {
            \\        a;
            \\    },
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "setTimeout(() => { a; }, /* c */ b);\n",
            .wanted =
            \\setTimeout(() => {
            \\    a;
            \\}, /* c */ b);
            \\
            ,
        },
        .{
            .source = "switch (a) { case b => c => { d }: x; }\n",
            .wanted =
            \\switch (a) {
            \\    case (b) => (c) => {
            \\        d;
            \\    }:
            \\        x;
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment around an assignment operator settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a // c\n.b + c;\n",
            .wanted = "x = a.b + c; // c\n",
        },
        .{
            .source = "x = a // c\n.b && c;\n",
            .wanted = "x = a.b && c; // c\n",
        },
        .{
            .source = "if (a // c\n.b && c) {}\n",
            .wanted =
            \\if (
            \\    a.b && // c
            \\    c
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "for (const x of a // c\n.b) d;\n",
            .wanted =
            \\for (const x of a.b) // c
            \\    d;
            \\
            ,
        },
        .{
            .source = "`${a.b // c\n}`;\n",
            .wanted =
            \\`${
            \\    a.b // c
            \\}`;
            \\
            ,
        },
        .{
            .source = "x = a // c\n.b ? c : d;\n",
            .wanted =
            \\x = a.b // c
            \\    ? c
            \\    : d;
            \\
            ,
        },
        .{
            .source = "(a // c\n.b).c();\n",
            .wanted =
            \\a.b // c
            \\    .c();
            \\
            ,
        },
        .{
            .source = "a // c\n.b++;\n",
            .wanted = "a.b++; // c\n",
        },
        .{
            .source = "x = a // c\n.b as c;\n",
            .wanted = "x = a.b as c; // c\n",
        },
        .{
            .source = "((a // c\n.b)).c;\n",
            .wanted = "a.b.c; // c\n",
        },
        .{
            .source = "f((a // c\n.b));\n",
            .wanted =
            \\f(
            \\    a.b, // c
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment behind an operand in parentheses settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "foo((\n  a = 1 + f({\n    a,\n\n    b\n  })\n) => {});\n",
            .wanted =
            \\foo(
            \\    (
            \\        a = 1 +
            \\            f({
            \\                a,
            \\
            \\                b,
            \\            }),
            \\    ) => {},
            \\);
            \\
            ,
        },
        .{
            .source = "foo((\n  a =\n    1 +\n    f({\n        a,\n\n        b,\n" ++
                "    }),\n) => {},\n);\n",
            .wanted =
            \\foo(
            \\    (
            \\        a = 1 +
            \\            f({
            \\                a,
            \\
            \\                b,
            \\            }),
            \\    ) => {},
            \\);
            \\
            ,
        },
        .{
            .source = "!(\n  x\n  /* foo */\n);\n",
            .wanted =
            \\!(
            \\    x
            \\    /* foo */
            \\);
            \\
            ,
        },
        .{
            .source = "!(\n  x + y\n  /* foo */\n);\n",
            .wanted =
            \\!(
            \\    (x + y)
            \\    /* foo */
            \\);
            \\
            ,
        },
        .{
            .source = "!(\n  x\n  /* foo */\n  /* bar */\n);\n",
            .wanted =
            \\!(
            \\    x
            \\    /* foo */
            \\    /* bar */
            \\);
            \\
            ,
        },
        .{
            .source = "!(\n  x /* foo */\n  /* bar */\n);\n",
            .wanted =
            \\!(
            \\    x /* foo */
            \\    /* bar */
            \\);
            \\
            ,
        },
        .{
            .source = "!(\n  x\n  // foo\n  /* bar */\n);\n",
            .wanted =
            \\!(
            \\    x
            \\    // foo
            \\    /* bar */
            \\);
            \\
            ,
        },
        .{
            .source = "!(\n  x\n\n  /* foo */\n);\n",
            .wanted =
            \\!(
            \\    x
            \\
            \\    /* foo */
            \\);
            \\
            ,
        },
        .{
            .source = "!(\n  x\n  // foo\n);\n",
            .wanted =
            \\!(
            \\    x
            \\    // foo
            \\);
            \\
            ,
        },
        .{
            .source = "x = !(\n  function () {}\n  /* foo */\n);\n",
            .wanted =
            \\x = !(
            \\    function () {}
            \\    /* foo */
            \\);
            \\
            ,
        },
        .{
            .source = "typeof (\n  f()\n  /* foo */\n);\n",
            .wanted =
            \\typeof (
            \\    f()
            \\    /* foo */
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment in a class head settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class a2 extends b implements /* foo */ Foo, /* bar */ Bar" ++
                ", /* baz */ Baz___________________________________________" ++
                "_______ {}\n",
            .wanted =
            \\class a2
            \\    extends b
            \\    /* foo */
            \\    implements
            \\        Foo,
            \\        /* bar */ Bar,
            \\        /* baz */ Baz__________________________________________________ {}
            \\
            ,
        },
        .{
            .source = "type A1 = /* comment */ | A | /* A comment long enough to " ++
                "make the union type break into multiple lines */ B;\n",
            .wanted = "type A1 =\n" ++
                "    /* comment */\n" ++
                "    A | /* A comment long enough to make the union type br" ++
                "eak into multiple lines */ B;\n",
        },
        .{
            .source = "function f() {\n            const enableFileLinks: ITermin" ++
                "alConfiguration['enableFileLinks'] | boolean = this._confi" ++
                "gurationService.getValue<ITerminalConfiguration>(TERMINAL_" ++
                "CONFIG_SECTION).enableFileLinks as ITerminalConfiguration[" ++
                "'enableFileLinks'] | boolean;\n}\n",
            .wanted =
            \\function f() {
            \\    const enableFileLinks: ITerminalConfiguration["enableFileLinks"] | boolean =
            \\        this._configurationService.getValue<ITerminalConfiguration>(
            \\            TERMINAL_CONFIG_SECTION,
            \\        ).enableFileLinks as ITerminalConfiguration["enableFileLinks"] | boolean;
            \\}
            \\
            ,
        },
        .{
            .source = "const enableFileLinks = this._configurationService.getValu" ++
                "e<ITerminalConfiguration>(TERMINAL_CONFIG_SECTION).enableF" ++
                "ileLinks as ITerminalConfiguration['enableFileLinks'] | bo" ++
                "olean;\n",
            .wanted =
            \\const enableFileLinks = this._configurationService.getValue<ITerminalConfiguration>(
            \\    TERMINAL_CONFIG_SECTION,
            \\).enableFileLinks as ITerminalConfiguration["enableFileLinks"] | boolean;
            \\
            ,
        },
        .{
            .source = "class a2 extends b implements /* foo */ Foo, Baz__________" ++
                "__________________________________________________________" ++
                " {}\n",
            .wanted =
            \\class a2
            \\    extends b
            \\    /* foo */
            \\    implements
            \\        Foo,
            \\        Baz____________________________________________________________________ {}
            \\
            ,
        },
        .{
            .source = "class a2 implements /* foo */ Foo, Baz____________________" ++
                "________________________________________________ {}\n",
            .wanted =
            \\class a2
            \\    /* foo */
            \\    implements
            \\        Foo,
            \\        Baz____________________________________________________________________ {}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment in a template hole settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = `${a + /* c */  c}`;\n",
            .wanted = "x = `${a + /* c */ c}`;\n",
        },
        .{
            .source = "x = `${a  +  c /* d */}`;\n",
            .wanted = "x = `${a + c /* d */}`;\n",
        },
        .{
            .source = "x = `${  /* c */ a}`;\n",
            .wanted = "x = `${/* c */ a}`;\n",
        },
        .{
            .source = "x = `${a /* c */ .b}`;\n",
            .wanted = "x = `${a /* c */.b}`;\n",
        },
        .{
            .source = "x = `${a // c\n}`;\n",
            .wanted =
            \\x = `${
            \\    a // c
            \\}`;
            \\
            ,
        },
        .{
            .source = "x = `${f(a, /* c */  b)}`;\n",
            .wanted = "x = `${f(a, /* c */ b)}`;\n",
        },
        .{
            .source = "x = `${a + /* c */  c}\n`;\n",
            .wanted =
            \\x = `${a + /* c */ c}
            \\`;
            \\
            ,
        },
        .{
            .source = "x = `a ${/* c */ a} b ${c} d ${/* e */ `${ f /* g */ }`}`;\n",
            .wanted = "x = `a ${/* c */ a} b ${c} d ${/* e */ `${f /* g */}`}`;\n",
        },
        .{
            .source = "x = `${() => { /* c */ }}`;\n",
            .wanted =
            \\x = `${() => {
            \\    /* c */
            \\}}`;
            \\
            ,
        },
        .{
            .source = "x = `${() => { a; /* c */ }}`;\n",
            .wanted =
            \\x = `${() => {
            \\    a; /* c */
            \\}}`;
            \\
            ,
        },
        .{
            .source = "x = `  [trace] chatMarks (${chatMarks.length}): ${chatMark" ++
                "s.map((m /* c */) => m.name.split(\"/\").slice(-1)[0]).joi" ++
                "n(\", \").foooooooooooooooooooooooooo()}`;\n",
            .wanted =
            \\x = `  [trace] chatMarks (${chatMarks.length}): ${chatMarks
            \\    .map((m /* c */) => m.name.split("/").slice(-1)[0])
            \\    .join(", ")
            \\    .foooooooooooooooooooooooooo()}`;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment in curried arrows settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a => b => // c\n d;\n",
            .wanted =
            \\x =
            \\    (a) =>
            \\    (
            \\        b, // c
            \\    ) =>
            \\        d;
            \\
            ,
        },
        .{
            .source = "export default (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) => (bbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb) => { d };\n",
            .wanted =
            \\export default (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) =>
            \\    (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb) => {
            \\        d;
            \\    };
            \\
            ,
        },
        .{
            .source = "export const x = (block) =>\n// c\n(element) => block + el" ++
                "ement;\n",
            .wanted =
            \\export const x =
            \\    (block) =>
            \\    // c
            \\    (element) =>
            \\        block + element;
            \\
            ,
        },
        .{
            .source = "x = (a, // c\n) => (b) => c;\n",
            .wanted =
            \\x =
            \\    (
            \\        a, // c
            \\    ) =>
            \\    (b) =>
            \\        c;
            \\
            ,
        },
        .{
            .source = "f(a => b => // c\n d);\n",
            .wanted =
            \\f(
            \\    (a) =>
            \\        (
            \\            b, // c
            \\        ) =>
            \\            d,
            \\);
            \\
            ,
        },
        .{
            .source = "f(a => b => // c\n { d });\n",
            .wanted =
            \\f(
            \\    (a) =>
            \\        (
            \\            b, // c
            \\        ) => {
            \\            d;
            \\        },
            \\);
            \\
            ,
        },
        .{
            .source = "function f() { return (/** aaaaaaaaaaaaaaaaaaaaaaaaaaaaa *" ++
                "/ type) => (/** bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb */ event) " ++
                "=> (c) => { a; }; }\n",
            .wanted =
            \\function f() {
            \\    return (/** aaaaaaaaaaaaaaaaaaaaaaaaaaaaa */ type) =>
            \\        (/** bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb */ event) =>
            \\        (c) => {
            \\            a;
            \\        };
            \\}
            \\
            ,
        },
        .{
            .source = "x = (/* a */ b = 1) => (/* c */ d) => { a; };\n",
            .wanted =
            \\x =
            \\    (/* a */ b = 1) =>
            \\    (/* c */ d) => {
            \\        a;
            \\    };
            \\
            ,
        },
        .{
            .source = "x = (/* a */ ...b) => (d) => { a; };\n",
            .wanted =
            \\x =
            \\    (/* a */ ...b) =>
            \\    (d) => {
            \\        a;
            \\    };
            \\
            ,
        },
        .{
            .source = "x = (\n// a\nb) => (c) => { a; };\n",
            .wanted =
            \\x =
            \\    (
            \\        // a
            \\        b,
            \\    ) =>
            \\    (c) => {
            \\        a;
            \\    };
            \\
            ,
        },
        .{
            .source = "x = (b // a\n) => (c) => { a; };\n",
            .wanted =
            \\x =
            \\    (
            \\        b, // a
            \\    ) =>
            \\    (c) => {
            \\        a;
            \\    };
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment in front of a non-null mark settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a[b] /* c */!<T>(c, d);\n",
            .wanted = "x = a[b] /* c */!<T>(c, d);\n",
        },
        .{
            .source = "x = a() /* c */!<T>(c, d);\n",
            .wanted = "x = a() /* c */!<T>(c, d);\n",
        },
        .{
            .source = "x = a.b /* c */!<T>(c, d);\n",
            .wanted = "x = a.b /* c */!<T>(c, d);\n",
        },
        .{
            .source = "x = a /* c */!(c, d);\n",
            .wanted = "x = a /* c */!(c, d);\n",
        },
        .{
            .source = "x = a[b] /* c */!(c, d);\n",
            .wanted = "x = a[b] /* c */!(c, d);\n",
        },
        .{
            .source = "x = a[b] /* c */!.d;\n",
            .wanted = "x = a[b] /* c */!.d;\n",
        },
        .{
            .source = "x = (a, b) /* c */!<T>(c);\n",
            .wanted = "x = (a, b) /* c */!<T>(c);\n",
        },
        .{
            .source = "x = a[b] /* c */![d];\n",
            .wanted = "x = a[b] /* c */![d];\n",
        },
        .{
            .source = "x = a! /* c */!<T>(c);\n",
            .wanted = "x = a! /* c */!<T>(c);\n",
        },
        .{
            .source = "x = this /* c */!!<T>(c);\n",
            .wanted = "x = this /* c */!!<T>(c);\n",
        },
        .{
            .source = "x = a /* c */!!<T>(c);\n",
            .wanted = "x = a /* c */!!<T>(c);\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment in front of type parameters settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A // c\n<T> { }\n",
            .wanted = "class A<T> {} // c\n",
        },
        .{
            .source = "class A /* c */<T> { a; }\n",
            .wanted =
            \\class A /* c */<T> {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "type A /* c */ <T> = B;\n",
            .wanted = "type A /* c */<T> = B;\n",
        },
        .{
            .source = "f /* c */ <T>(a);\n",
            .wanted = "f /* c */<T>(a);\n",
        },
        .{
            .source = "value /* c */ !<T>(a);\n",
            .wanted = "value /* c */!<T>(a);\n",
        },
        .{
            .source = "x = value /* c */![a];\n",
            .wanted = "x = value /* c */![a];\n",
        },
        .{
            .source = "class A { f(a: string): { offset: number; templateName: st" ++
                "ring; isDirective: boolean; overrideKind?: string } | null" ++
                " { a; } }\n",
            .wanted =
            \\class A {
            \\    f(a: string): {
            \\        offset: number;
            \\        templateName: string;
            \\        isDirective: boolean;
            \\        overrideKind?: string;
            \\    } | null {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "function f(a: string): A & { offset: number; templateName:" ++
                " string; isDirective: boolean; overrideKind?: string } { a" ++
                "; }\n",
            .wanted =
            \\function f(a: string): A & {
            \\    offset: number;
            \\    templateName: string;
            \\    isDirective: boolean;
            \\    overrideKind?: string;
            \\} {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "class A { m // c\n<T>() { a; } }\n",
            .wanted =
            \\class A {
            \\    m<T>() {
            \\        // c
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A extends B // c\n<T> { a; }\n",
            .wanted =
            \\class A extends B<T> {
            \\    // c
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "interface A // c\n<T> extends B { a; }\n",
            .wanted =
            \\interface A<T> // c
            \\    extends B {
            \\    a;
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment inside a member chain settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a // c\n.b();\n",
            .wanted =
            \\x =
            \\    a // c
            \\        .b();
            \\
            ,
        },
        .{
            .source = "if (a // c\n.b) {}\n",
            .wanted =
            \\if (
            \\    a.b // c
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "f(a // c\n.b());\n",
            .wanted =
            \\f(
            \\    a // c
            \\        .b(),
            \\);
            \\
            ,
        },
        .{
            .source = "x = [a // c\n.b()];\n",
            .wanted =
            \\x = [
            \\    a // c
            \\        .b(),
            \\];
            \\
            ,
        },
        .{
            .source = "for (const x of a // c\n.b) {}\n",
            .wanted =
            \\for (const x of a.b) {
            \\    // c
            \\}
            \\
            ,
        },
        .{
            .source = "throw_(a // c\n.b(function () { d; }));\n",
            .wanted =
            \\throw_(
            \\    a // c
            \\        .b(function () {
            \\            d;
            \\        }),
            \\);
            \\
            ,
        },
        .{
            .source = "a\n/* d */ .b.e();\n",
            .wanted =
            \\a /* d */.b
            \\    .e();
            \\
            ,
        },
        .{
            .source = "x = `a\n ${a // c\n} b`;\n",
            .wanted =
            \\x = `a
            \\ ${
            \\     a // c
            \\ } b`;
            \\
            ,
        },
        .{
            .source = "x = a ? \"\" : b.c\n// c\n.match(b)[1];\n",
            .wanted =
            \\x = a
            \\    ? ""
            \\    : b.c
            \\          // c
            \\          .match(b)[1];
            \\
            ,
        },
        .{
            .source = "f(a === b ? \"\" : c.d(e)\n// c\n.match(b)[1]);\n",
            .wanted =
            \\f(
            \\    a === b
            \\        ? ""
            \\        : c
            \\              .d(e)
            \\              // c
            \\              .match(b)[1],
            \\);
            \\
            ,
        },
        .{
            .source = "x = a // c\n .b();\n",
            .wanted =
            \\x =
            \\    a // c
            \\        .b();
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comparison of two operations as the whole test of a header settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = { I() { if (a) { b; } else if ((kkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) != (d | 0)) { c; } } };" ++
                "\n",
            .wanted =
            \\x = {
            \\    I() {
            \\        if (a) {
            \\            b;
            \\        } else if (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0)
            \\        ) {
            \\            c;
            \\        }
            \\    },
            \\};
            \\
            ,
        },
        .{
            .source = "x = { I() { while ((kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkkkkkkkkkk | 0) != (d | 0)) { a; } } };\n",
            .wanted =
            \\x = {
            \\    I() {
            \\        while (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0)
            \\        ) {
            \\            a;
            \\        }
            \\    },
            \\};
            \\
            ,
        },
        .{
            .source = "f({ I() { if (a) { b; } else if ((kkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkkkkkkkkkkkkkkkkkkkk | 0) != (d | 0)) { c; } } });\n",
            .wanted =
            \\f({
            \\    I() {
            \\        if (a) {
            \\            b;
            \\        } else if (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0)
            \\        ) {
            \\            c;
            \\        }
            \\    },
            \\});
            \\
            ,
        },
        .{
            .source = "f({ I() { if ((kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkkkkkkkk | 0) != (d | 0)) { } } });\n",
            .wanted =
            \\f({
            \\    I() {
            \\        if (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0)
            \\        ) {
            \\        }
            \\    },
            \\});
            \\
            ,
        },
        .{
            .source = "x = { I: function () { { while ((kkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkkkkkkkkkkkkkkkkkkk | 0) != (d | 0)) { a; } } } };\n",
            .wanted =
            \\x = {
            \\    I: function () {
            \\        {
            \\            while (
            \\                (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\                (d | 0)
            \\            ) {
            \\                a;
            \\            }
            \\        }
            \\    },
            \\};
            \\
            ,
        },
        .{
            .source = "x = { I() { switch (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkkkkkk + ddddddddd - (a * b)) { } } };\n",
            .wanted =
            \\x = {
            \\    I() {
            \\        switch (
            \\            kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk +
            \\            ddddddddd -
            \\            a * b
            \\        ) {
            \\        }
            \\    },
            \\};
            \\
            ,
        },
        .{
            .source = "x = { I() { if ((kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkkk | 0) != (d | 0) /* c */) { } } };\n",
            .wanted =
            \\x = {
            \\    I() {
            \\        if (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0) /* c */
            \\        ) {
            \\        }
            \\    },
            \\};
            \\
            ,
        },
        .{
            .source = "x = { I() { if (/* c */ kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkkkkkkkkkkkkkkkk != (d | 0)) { } } };\n",
            .wanted =
            \\x = {
            \\    I() {
            \\        if (
            \\            /* c */ kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk !=
            \\            (d | 0)
            \\        ) {
            \\        }
            \\    },
            \\};
            \\
            ,
        },
        .{
            .source = "x = { I() { if ((kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkkkkkkkkkkkkkkkkk | 0) != d) { } } };\n",
            .wanted =
            \\x = {
            \\    I() {
            \\        if (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            d
            \\        ) {
            \\        }
            \\    },
            \\};
            \\
            ,
        },
        .{
            .source = "x = { I() { if (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkkkkkkkkkkkkkkkk in (d | 0)) { } } };\n",
            .wanted =
            \\x = {
            \\    I() {
            \\        if (
            \\            kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk in
            \\            (d | 0)
            \\        ) {
            \\        }
            \\    },
            \\};
            \\
            ,
        },
        .{
            .source = "{{ if ((kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                " | 0) != (d | 0) /* c */) { } }}\n",
            .wanted =
            \\{
            \\    {
            \\        if (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0) /* c */
            \\        ) {
            \\        }
            \\    }
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a conditional type whose test starts with an object settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "module \"svelte\" { class SvelteComponent< Slots = any > {" ++
                " } function hydrate< Props extends Record<string, any>, > " ++
                "( component: ComponentType<SvelteComponent<Props>> | Compo" ++
                "nent<Props, Exports, any>, options: {} extends Props ? { }" ++
                " : { transformError?: (error: unknown) => unknown; } ): Ex" ++
                "ports; \n/** */\ninterface ActionReturn< > { <Node extends" ++
                " Element>( ): void } }\n",
            .wanted =
            \\module "svelte" {
            \\    class SvelteComponent<Slots = any> {}
            \\    function hydrate<Props extends Record<string, any>>(
            \\        component:
            \\            | ComponentType<SvelteComponent<Props>>
            \\            | Component<Props, Exports, any>,
            \\        options: {} extends Props
            \\            ? {}
            \\            : { transformError?: (error: unknown) => unknown },
            \\    ): Exports;
            \\    /** */
            \\    interface ActionReturn<> {
            \\        <Node extends Element>(): void;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "module \"svelte\" { class SvelteComponent< Slots = any > {" ++
                " } function hydrate< Props extends Record<string, any>, > " ++
                "( component: ComponentType<SvelteComponent<Props>> | Compo" ++
                "nent<Props, Exports, any>, options: {} extends Props ? { }" ++
                " : { transformError?: (error: unknown) => unknown; } ): Ex" ++
                "ports;  }\n",
            .wanted =
            \\module "svelte" {
            \\    class SvelteComponent<Slots = any> {}
            \\    function hydrate<Props extends Record<string, any>>(
            \\        component:
            \\            | ComponentType<SvelteComponent<Props>>
            \\            | Component<Props, Exports, any>,
            \\        options: {} extends Props
            \\            ? {}
            \\            : { transformError?: (error: unknown) => unknown },
            \\    ): Exports;
            \\}
            \\
            ,
        },
        .{
            .source = "module \"svelte\" {  function hydrate< Props extends Recor" ++
                "d<string, any>, > ( component: ComponentType<SvelteCompone" ++
                "nt<Props>> | Component<Props, Exports, any>, options: {} e" ++
                "xtends Props ? { } : { transformError?: (error: unknown) =" ++
                "> unknown; } ): Exports;  }\n",
            .wanted =
            \\module "svelte" {
            \\    function hydrate<Props extends Record<string, any>>(
            \\        component:
            \\            | ComponentType<SvelteComponent<Props>>
            \\            | Component<Props, Exports, any>,
            \\        options: {} extends Props
            \\            ? {}
            \\            : { transformError?: (error: unknown) => unknown },
            \\    ): Exports;
            \\}
            \\
            ,
        },
        .{
            .source = "interface A { hydrate<Props>(component: ComponentType<Svel" ++
                "teComponent<Props>> | Component<Props, Exports, any>, opti" ++
                "ons: {} extends Props ? { }: { transformError?: (error: un" ++
                "known) => unknown; }): Exports }\n",
            .wanted =
            \\interface A {
            \\    hydrate<Props>(
            \\        component:
            \\            | ComponentType<SvelteComponent<Props>>
            \\            | Component<Props, Exports, any>,
            \\        options: {} extends Props
            \\            ? {}
            \\            : { transformError?: (error: unknown) => unknown },
            \\    ): Exports;
            \\}
            \\
            ,
        },
        .{
            .source = "class A { hydrate(component: ComponentType<SvelteComponent" ++
                "<Props>> | Component<Props, Exports, any>, options: {} ext" ++
                "ends Props ? { }: { transformError?: (error: unknown) => u" ++
                "nknown; }) { a; } }\n",
            .wanted =
            \\class A {
            \\    hydrate(
            \\        component:
            \\            | ComponentType<SvelteComponent<Props>>
            \\            | Component<Props, Exports, any>,
            \\        options: {} extends Props
            \\            ? {}
            \\            : { transformError?: (error: unknown) => unknown },
            \\    ) {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "interface A { hydrate<Props>(component: ComponentType<Svel" ++
                "teComponent<Props>> | Component<Props, Exports, any>, opti" ++
                "ons: { a: b } extends Props ? { }: { transformError?: (err" ++
                "or: unknown) => unknown; }): Exports }\n",
            .wanted =
            \\interface A {
            \\    hydrate<Props>(
            \\        component:
            \\            | ComponentType<SvelteComponent<Props>>
            \\            | Component<Props, Exports, any>,
            \\        options: { a: b } extends Props
            \\            ? {}
            \\            : { transformError?: (error: unknown) => unknown },
            \\    ): Exports;
            \\}
            \\
            ,
        },
        .{
            .source = "interface A { hydrate<Props>(component: ComponentType<Svel" ++
                "teComponent<Props>> | Component<Props, Exports, any>, opti" ++
                "ons: { } extends Props ? { } : { } extends Exports ? { a: " ++
                "b }: { transformError?: (error: unknown) => unknown; }): E" ++
                "xports }\n",
            .wanted =
            \\interface A {
            \\    hydrate<Props>(
            \\        component:
            \\            | ComponentType<SvelteComponent<Props>>
            \\            | Component<Props, Exports, any>,
            \\        options: {} extends Props
            \\            ? {}
            \\            : {} extends Exports
            \\              ? { a: b }
            \\              : { transformError?: (error: unknown) => unknown },
            \\    ): Exports;
            \\}
            \\
            ,
        },
        .{
            .source = "class A { hydrate(component: ComponentType<SvelteComponent" ++
                "<Props>> | Component<Props, Exports, any>, options: { } ex" ++
                "tends Props ? { } : { } extends Exports ? { a: b }: { tran" ++
                "sformError?: (error: unknown) => unknown; }) { a; } }\n",
            .wanted =
            \\class A {
            \\    hydrate(
            \\        component:
            \\            | ComponentType<SvelteComponent<Props>>
            \\            | Component<Props, Exports, any>,
            \\        options: {} extends Props
            \\            ? {}
            \\            : {} extends Exports
            \\              ? { a: b }
            \\              : { transformError?: (error: unknown) => unknown },
            \\    ) {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{ a; } f(function () { aaaaaaaaaaaaaaaaa; }, { a } satisfi" ++
                "es bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ? ccccccccccccccc" ++
                "cccccccccccccc : ddddddddddddd);\n",
            .wanted =
            \\{
            \\    a;
            \\}
            \\f(
            \\    function () {
            \\        aaaaaaaaaaaaaaaaa;
            \\    },
            \\    ({ a } satisfies bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)
            \\        ? ccccccccccccccccccccccccccccc
            \\        : ddddddddddddd,
            \\);
            \\
            ,
        },
        .{
            .source = "{ a; } f(function () { aaaaaaaaaaaaaaaaa; }, { a } as bbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ? cccccccccccccccccccccc" ++
                "ccccccc : ddddddddddddd);\n",
            .wanted =
            \\{
            \\    a;
            \\}
            \\f(
            \\    function () {
            \\        aaaaaaaaaaaaaaaaa;
            \\    },
            \\    ({ a } as bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)
            \\        ? ccccccccccccccccccccccccccccc
            \\        : ddddddddddddd,
            \\);
            \\
            ,
        },
        .{
            .source = "{ a; } f(function () { aaaaaaaaaaaaaaaaa; }, { a } instanc" ++
                "eof bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ? cccccccccccccc" ++
                "ccccccccccccccc : ddddddddddddd);\n",
            .wanted =
            \\{
            \\    a;
            \\}
            \\f(
            \\    function () {
            \\        aaaaaaaaaaaaaaaaa;
            \\    },
            \\    { a } instanceof bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\        ? ccccccccccccccccccccccccccccc
            \\        : ddddddddddddd,
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a conditional whose branch is a chain settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a === b ? \"\" : c.d(e).match(b)[1] // c\n.f(g);\n",
            .wanted =
            \\x =
            \\    a === b
            \\        ? ""
            \\        : c
            \\              .d(e)
            \\              .match(b)[1] // c
            \\              .f(g);
            \\
            ,
        },
        .{
            .source = "x = a === b ? \"\" : c.d(e) // c\n.f(g).h(i);\n",
            .wanted =
            \\x =
            \\    a === b
            \\        ? ""
            \\        : c
            \\              .d(e) // c
            \\              .f(g)
            \\              .h(i);
            \\
            ,
        },
        .{
            .source = "x = (a) => a === b ? \"\" : c // c\n.f(g).h(i);\n",
            .wanted =
            \\x = (a) =>
            \\    a === b
            \\        ? ""
            \\        : c // c
            \\              .f(g)
            \\              .h(i);
            \\
            ,
        },
        .{
            .source = "x = (a) => a ? \"\" : c.f(g) // c\n.f(g).h(i);\n",
            .wanted =
            \\x = (a) =>
            \\    a
            \\        ? ""
            \\        : c
            \\              .f(g) // c
            \\              .f(g)
            \\              .h(i);
            \\
            ,
        },
        .{
            .source = "x = a === b ? \"\" // c\n : c.d(e).match(bbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb).match(cccccccccccccccccccccccccccccc" ++
                ");\n",
            .wanted =
            \\x =
            \\    a === b
            \\        ? "" // c
            \\        : c
            \\              .d(e)
            \\              .match(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)
            \\              .match(cccccccccccccccccccccccccccccc);
            \\
            ,
        },
        .{
            .source = "x = (a) => a ? \"\" // c\n : c.d(e).match(bbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbb).match(ccccccccccccccccccccccccccccc" ++
                "c);\n",
            .wanted =
            \\x = (a) =>
            \\    a
            \\        ? "" // c
            \\        : c
            \\              .d(e)
            \\              .match(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)
            \\              .match(cccccccccccccccccccccccccccccc);
            \\
            ,
        },
        .{
            .source = "const x = isCat() ? someReallyLargeExpression.thatWouldCau" ++
                "seALineBreak().willCauseAnIndentButNotParens() : isDog() ?" ++
                " bark() : silent();\n",
            .wanted =
            \\const x = isCat()
            \\    ? someReallyLargeExpression
            \\          .thatWouldCauseALineBreak()
            \\          .willCauseAnIndentButNotParens()
            \\    : isDog()
            \\      ? bark()
            \\      : silent();
            \\
            ,
        },
        .{
            .source = "const x = isCat() ? someReallyLargeExpression.thatWouldCau" ++
                "seALineBreak().willCauseAnIndentButNotParens() : isDog() ?" ++
                " bark() : isDog() ? dogggggg() : silent();\n",
            .wanted =
            \\const x = isCat()
            \\    ? someReallyLargeExpression
            \\          .thatWouldCauseALineBreak()
            \\          .willCauseAnIndentButNotParens()
            \\    : isDog()
            \\      ? bark()
            \\      : isDog()
            \\        ? dogggggg()
            \\        : silent();
            \\
            ,
        },
        .{
            .source = "x = isCat() ? someReallyLargeExpression.thatWouldCauseALin" ++
                "eBreak((m) => m).willCauseAnIndentButNotParens((n) => n) :" ++
                " isDog() ? bark() : silent();\n",
            .wanted =
            \\x = isCat()
            \\    ? someReallyLargeExpression
            \\          .thatWouldCauseALineBreak((m) => m)
            \\          .willCauseAnIndentButNotParens((n) => n)
            \\    : isDog()
            \\      ? bark()
            \\      : silent();
            \\
            ,
        },
        .{
            .source = "x.y =\n\n a;\n",
            .wanted = "x.y = a;\n",
        },
        .{
            .source = "const a = \n\n b;\n",
            .wanted = "const a = b;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a default value past the width settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f(a = 1 + f({\n    a,\n\n    b\n  })) {}\n",
            .wanted =
            \\function f(
            \\    a = 1 +
            \\        f({
            \\            a,
            \\
            \\            b,
            \\        }),
            \\) {}
            \\
            ,
        },
        .{
            .source = "foo((a = 1 + f({\n    a,\n\n    b\n  }), c) => {});\n",
            .wanted =
            \\foo(
            \\    (
            \\        a = 1 +
            \\            f({
            \\                a,
            \\
            \\                b,
            \\            }),
            \\        c,
            \\    ) => {},
            \\);
            \\
            ,
        },
        .{
            .source = "[ a = 1 + f({\n    a,\n\n    b\n  }) ] = b;\n",
            .wanted =
            \\[
            \\    a = 1 +
            \\        f({
            \\            a,
            \\
            \\            b,
            \\        }),
            \\] = b;
            \\
            ,
        },
        .{
            .source = "foo((a = 1 + (d && f({\n    a,\n\n    b\n  }))) => {});\n",
            .wanted =
            \\foo(
            \\    (
            \\        a = 1 +
            \\            (d &&
            \\                f({
            \\                    a,
            \\
            \\                    b,
            \\                })),
            \\    ) => {},
            \\);
            \\
            ,
        },
        .{
            .source = "const { d, a: g = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb " ++
                "+ c, e } = b;\n",
            .wanted =
            \\const {
            \\    d,
            \\    a: g = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb +
            \\        c,
            \\    e,
            \\} = b;
            \\
            ,
        },
        .{
            .source = "x = ({ a = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                " + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + c }) " ++
                "=> {};\n",
            .wanted =
            \\x = ({
            \\    a = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb +
            \\        c,
            \\}) => {};
            \\
            ,
        },
        .{
            .source = "x = async (a = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + c" ++
                ") => {};\n",
            .wanted =
            \\x = async (
            \\    a = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb +
            \\        c,
            \\) => {};
            \\
            ,
        },
        .{
            .source = "const { a = 1 + f({\na, b }) } = c;\n",
            .wanted =
            \\const {
            \\    a = 1 +
            \\        f({
            \\            a,
            \\            b,
            \\        }),
            \\} = c;
            \\
            ,
        },
        .{
            .source = "const { a: b = {\na, b } } = c;\n",
            .wanted =
            \\const {
            \\    a: b = {
            \\        a,
            \\        b,
            \\    },
            \\} = c;
            \\
            ,
        },
        .{
            .source = "x = ({ a = {\na, b } }) => {};\n",
            .wanted =
            \\x = ({
            \\    a = {
            \\        a,
            \\        b,
            \\    },
            \\}) => {};
            \\
            ,
        },
        .{
            .source = "function f({ a = {\na, b } } = {}) {}\n",
            .wanted =
            \\function f({
            \\    a = {
            \\        a,
            \\        b,
            \\    },
            \\} = {}) {}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a header whose empty body holds its braces on one line settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "{{ while ((kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkk | 0) != (d | 0)) { } }}\n",
            .wanted =
            \\{
            \\    {
            \\        while (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0)
            \\        ) {}
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{ switch ((kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkk | 0) != (d | 0)) { } }}\n",
            .wanted =
            \\{
            \\    {
            \\        switch (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0)
            \\        ) {
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{ while ((kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkk | 0) != (d | 0)) { ; } }}\n",
            .wanted =
            \\{
            \\    {
            \\        while (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0)
            \\        ) {}
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{ switch ((kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkk | 0) != (d | 0)) { } }}\n",
            .wanted =
            \\{
            \\    {
            \\        switch (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0)
            \\        ) {
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{ switch ((kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkkk | 0) != (d | 0)) { } }}\n",
            .wanted =
            \\{
            \\    {
            \\        switch (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0)
            \\        ) {
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{ switch ((kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkkkk | 0) != (d | 0)) { } }}\n",
            .wanted =
            \\{
            \\    {
            \\        switch (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0)
            \\        ) {
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{ switch ((kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkkkkk | 0) != (d | 0)) { } }}\n",
            .wanted =
            \\{
            \\    {
            \\        switch (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0)
            \\        ) {
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{ switch ((kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkkkkkk | 0) != (d | 0)) { } }}\n",
            .wanted =
            \\{
            \\    {
            \\        switch (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0)
            \\        ) {
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{ switch ((kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkkkkkkkkk | 0) != (d | 0)) { } }}\n",
            .wanted =
            \\{
            \\    {
            \\        switch (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0)
            \\        ) {
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{ while ((kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk" ++
                "kkkkkk | 0) != (d | 0)) { ;; ; } }}\n",
            .wanted =
            \\{
            \\    {
            \\        while (
            \\            (kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk | 0) !=
            \\            (d | 0)
            \\        ) {}
            \\    }
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a label and its block settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "label: {}\n",
            .wanted =
            \\label: {
            \\}
            \\
            ,
        },
        .{
            .source = "label: {} g();\n",
            .wanted =
            \\label: {
            \\}
            \\g();
            \\
            ,
        },
        .{
            .source = "class A { \"h\"() {} 1() {} }\n",
            .wanted =
            \\class A {
            \\    h() {}
            \\    1() {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { \"h\"() {} g() {} }\n",
            .wanted =
            \\class A {
            \\    h() {}
            \\    g() {}
            \\}
            \\
            ,
        },
        .{
            .source = "if (a) {} else {} g();\n",
            .wanted =
            \\if (a) {
            \\} else {
            \\}
            \\g();
            \\
            ,
        },
        .{
            .source = "if (a) {} else if (c) {} else {} g();\n",
            .wanted =
            \\if (a) {
            \\} else if (c) {
            \\} else {
            \\}
            \\g();
            \\
            ,
        },
        .{
            .source = "x = { \"h\"() {}, g() {} };\n",
            .wanted = "x = { h() {}, g() {} };\n",
        },
        .{
            .source = "class A { get \"h\"() {} static \"i\"() {} async \"j\"() {" ++
                "} *\"k\"() {} static async *\"l\"() {} \"m\"<T>() {} \"1\"" ++
                "() {} \"constructor\"() {} }\n",
            .wanted =
            \\class A {
            \\    get h() {}
            \\    static i() {}
            \\    async j() {}
            \\    *k() {}
            \\    static async *l() {}
            \\    m<T>() {}
            \\    "1"() {}
            \\    constructor() {}
            \\}
            \\
            ,
        },
        .{
            .source = "type A = { \"h\"(): b };\n",
            .wanted = "type A = { h(): b };\n",
        },
        .{
            .source = "class A { \"constructor\"() {} \"h-i\"() {} }\n",
            .wanted =
            \\class A {
            \\    constructor() {}
            \\    "h-i"() {}
            \\}
            \\
            ,
        },
        .{
            .source = "x = { get \"h-k\"() { a; }, async \"g\"() {}, *\"i\"() {}," ++
                " set \"j\"(a) {} };\n",
            .wanted =
            \\x = {
            \\    get "h-k"() {
            \\        a;
            \\    },
            \\    async g() {},
            \\    *i() {},
            \\    set j(a) {},
            \\};
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a line comment at the end of a callee settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "(0, b // c\n)(function () { a; });\n",
            .wanted =
            \\(0, b)(function () {
            \\    // c
            \\    a;
            \\});
            \\
            ,
        },
        .{
            .source = "(0, b // c\n)(() => { a; });\n",
            .wanted =
            \\(0, b)(() => {
            \\    // c
            \\    a;
            \\});
            \\
            ,
        },
        .{
            .source = "(a || b // c\n)(function () { a; });\n",
            .wanted =
            \\(a || b)(function () {
            \\    // c
            \\    a;
            \\});
            \\
            ,
        },
        .{
            .source = "(a // c\n)(function () { a; });\n",
            .wanted =
            \\a(function () {
            \\    // c
            \\    a;
            \\});
            \\
            ,
        },
        .{
            .source = "x = (0, b // c\n)(function () { a; });\n",
            .wanted =
            \\x = (0, b)(function () {
            \\    // c
            \\    a;
            \\});
            \\
            ,
        },
        .{
            .source = "(z || a // c\n.b)(d);\n",
            .wanted = "(z || a.b)(d); // c\n",
        },
        .{
            .source = "(z || a // c\n.b)(function () { a; });\n",
            .wanted =
            \\(z || a.b)(function () {
            \\    // c
            \\    a;
            \\});
            \\
            ,
        },
        .{
            .source = "(z || a // c\n.b).e;\n",
            .wanted = "(z || a.b).e; // c\n",
        },
        .{
            .source = "(0, b // c\n)(d, () => { a; });\n",
            .wanted =
            \\(0, b)(d, () => {
            \\    // c
            \\    a;
            \\});
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a line comment behind a callee as wide as the line settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "(0, aaa.nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
                "nnnnnnnn // c\n)(function () {\n a;\n});\n",
            .wanted =
            \\(0, aaa.nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn)(function () {
            \\    // c
            \\    a;
            \\});
            \\
            ,
        },
        .{
            .source = "(0, nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
                "nnnn // c\n)(function () { a; });\n",
            .wanted =
            \\(0, nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn)(function () {
            \\    // c
            \\    a;
            \\});
            \\
            ,
        },
        .{
            .source = "(zzzzz || nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
                "nnnnnnnnnn // c\n)((a) => { a; });\n",
            .wanted =
            \\(zzzzz || nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn)((a) => {
            \\    // c
            \\    a;
            \\});
            \\
            ,
        },
        .{
            .source = "(0, nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
                "nnnnnnnnnnnnn // c\n)(function () { a; });\n",
            .wanted =
            \\(0, nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn)(function () {
            \\    // c
            \\    a;
            \\});
            \\
            ,
        },
        .{
            .source = "(zzzzz || nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
                "nnnnnnnnnnnnnnnnnnn // c\n)((a) => { a; });\n",
            .wanted = "(zzzzz || nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
                "nnnnnnnnnnnnnnnnnnn)((a) => {\n" ++
                "    // c\n" ++
                "    a;\n" ++
                "});\n",
        },
        .{
            .source = "(zzzzz || nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
                "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnn // c\n)((a) => { a; });\n",
            .wanted =
            \\(
            \\    zzzzz ||
            \\    nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn
            \\)((a) => {
            \\    // c
            \\    a;
            \\});
            \\
            ,
        },
        .{
            .source = "(0, aaa.nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
                "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn // c\n)(function " ++
                "() {\n  a;\n});\n",
            .wanted = "(0,\n" ++
                "aaa.nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
                "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn)(\n" ++
                "    // c\n" ++
                "    function () {\n" ++
                "        a;\n" ++
                "    },\n" ++
                ");\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a logical chain in a nested conditional settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "\"object\" == typeof module && \"object\" == typeof module" ++
                ".exports\n ? (module.exports = e.document\n ? t(e, !0)\n :" ++
                " function (e) { b; })\n : t(e);\n",
            .wanted =
            \\"object" == typeof module && "object" == typeof module.exports
            \\    ? (module.exports = e.document
            \\          ? t(e, !0)
            \\          : function (e) {
            \\                b;
            \\            })
            \\    : t(e);
            \\
            ,
        },
        .{
            .source = "\"object\" == typeof module && \"object\" == typeof module" ++
                "\n ? (module.exports = e.document\n ? t(e, !0)\n : functio" ++
                "n (e) { b; })\n : t(e);\n",
            .wanted =
            \\"object" == typeof module && "object" == typeof module
            \\    ? (module.exports = e.document
            \\          ? t(e, !0)
            \\          : function (e) {
            \\                b;
            \\            })
            \\    : t(e);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a mapped type with a union key settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A = { [K in longlonglonglonglonglonglonglong | longlo" ++
                "nglonglonglonglonglonglong | longlonglonglonglonglonglongl" ++
                "ong]: a };\n",
            .wanted =
            \\type A = {
            \\    [K in
            \\        | longlonglonglonglonglonglonglong
            \\        | longlonglonglonglonglonglonglong
            \\        | longlonglonglonglonglonglonglong]: a;
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { readonly [K in longlonglonglonglonglonglonglong" ++
                " | longlonglonglonglonglonglonglong | longlonglonglonglong" ++
                "longlonglong]?: a };\n",
            .wanted =
            \\type A = {
            \\    readonly [K in
            \\        | longlonglonglonglonglonglonglong
            \\        | longlonglonglonglonglonglonglong
            \\        | longlonglonglonglonglonglonglong]?: a;
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { [K in longlonglonglonglonglonglonglong | longlo" ++
                "nglonglonglonglonglonglong | longlonglonglonglonglonglongl" ++
                "ong as B]: a };\n",
            .wanted =
            \\type A = {
            \\    [K in
            \\        | longlonglonglonglonglonglonglong
            \\        | longlonglonglonglonglonglonglong
            \\        | longlonglonglonglonglonglonglong as B]: a;
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { [K in longlonglonglonglonglonglonglong & longlo" ++
                "nglonglonglonglonglonglong & longlonglonglonglonglonglongl" ++
                "ong]: a };\n",
            .wanted =
            \\type A = {
            \\    [K in longlonglonglonglonglonglonglong &
            \\        longlonglonglonglonglonglonglong &
            \\        longlonglonglonglonglonglonglong]: a;
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { [K in | \"a\" | \"b\"]: a };\n",
            .wanted = "type A = { [K in \"a\" | \"b\"]: a };\n",
        },
        .{
            .source = "type A = B<{ [K in longlonglonglonglonglonglonglong | long" ++
                "longlonglonglonglonglonglong | longlonglonglonglonglonglon" ++
                "glong]: a }>;\n",
            .wanted =
            \\type A = B<{
            \\    [K in
            \\        | longlonglonglonglonglonglonglong
            \\        | longlonglonglonglonglonglonglong
            \\        | longlonglonglonglonglonglonglong]: a;
            \\}>;
            \\
            ,
        },
        .{
            .source = "let a: { [K in longlonglonglonglonglonglonglong | longlong" ++
                "longlonglonglonglonglong | longlonglonglonglonglonglonglon" ++
                "g]: a };\n",
            .wanted =
            \\let a: {
            \\    [K in
            \\        | longlonglonglonglonglonglonglong
            \\        | longlonglonglonglonglonglonglong
            \\        | longlonglonglonglonglonglonglong]: a;
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { [K in longlonglonglonglonglonglonglong | longlo" ++
                "nglonglonglonglonglonglong]: aaaaaaaaaaaaaaaaaaaaaaaaaa };" ++
                "\n",
            .wanted =
            \\type A = {
            \\    [K in
            \\        | longlonglonglonglonglonglonglong
            \\        | longlonglonglonglonglonglonglong]: aaaaaaaaaaaaaaaaaaaaaaaaaa;
            \\};
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a member access behind extends settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class Aaaaaaaaaaaaaaaaaaaaa extends _base_js__WEBPACK_IMPO" ++
                "RTED_MODULE_0__aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.Base {" ++
                "}\n",
            .wanted = "class Aaaaaaaaaaaaaaaaaaaaa extends _base_js__WEBPACK_IMPO" ++
                "RTED_MODULE_0__aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.Base {" ++
                "}\n",
        },
        .{
            .source = "class Aaaaaaaaaaaaaaaaaaaaa extends _base_js__WEBPACK_IMPO" ++
                "RTED_MODULE_0__aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa {}\n",
            .wanted = "class Aaaaaaaaaaaaaaaaaaaaa extends _base_js__WEBPACK_IMPO" ++
                "RTED_MODULE_0__aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa {}\n",
        },
        .{
            .source = "class Aaaaaaaaaaaaaaaaaaaaa extends _base_js__WEBPACK_IMPO" ++
                "RTED_MODULE_0__aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.a.b() " ++
                "{}\n",
            .wanted = "class Aaaaaaaaaaaaaaaaaaaaa extends _base_js__WEBPACK_IMPO" ++
                "RTED_MODULE_0__aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.a.b() " ++
                "{}\n",
        },
        .{
            .source = "x = class extends f(_base_js__WEBPACK_IMPORTED_MODULE_0__a" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).Base {};\n",
            .wanted =
            \\x = class extends (
            \\    f(_base_js__WEBPACK_IMPORTED_MODULE_0__aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).Base
            \\) {};
            \\
            ,
        },
        .{
            .source = "x = class extends _base_js__WEBPACK_IMPORTED_MODULE_0__aaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.a().b {};\n",
            .wanted =
            \\x = class extends (
            \\    _base_js__WEBPACK_IMPORTED_MODULE_0__aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.a().b
            \\) {};
            \\
            ,
        },
        .{
            .source = "x = class Aaaaaaaaaaaaaaa extends _base_js__WEBPACK_IMPORT" ++
                "ED_MODULE_0__aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.Base(a, " ++
                "b) {};\n",
            .wanted = "x = class Aaaaaaaaaaaaaaa extends (\n" ++
                "    _base_js__WEBPACK_IMPORTED_MODULE_0__aaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaa.Base(a, b)\n" ++
                ") {};\n",
        },
        .{
            .source = "x = class Aaaaaaaaaaaaaaa extends _base_js__WEBPACK_IMPORT" ++
                "ED_MODULE_0__aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.Baseeeee" ++
                "eeeeeeeeeeeeeeeeeeeeeeeeeee {};\n",
            .wanted = "x = class Aaaaaaaaaaaaaaa extends (\n" ++
                "    _base_js__WEBPACK_IMPORTED_MODULE_0__aaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaa.Baseeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\n" ++
                ") {};\n",
        },
        .{
            .source = "module.exports = class A extends _base_js__WEBPACK_IMPORTE" ++
                "D_MODULE_0__aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.Base() {}" ++
                ";\n",
            .wanted =
            \\module.exports = class A extends (
            \\    _base_js__WEBPACK_IMPORTED_MODULE_0__aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.Base()
            \\) {};
            \\
            ,
        },
        .{
            .source = "module.exports = class A extends this._base_js__WEBPACK_IM" ++
                "PORTED_MODULE_0__aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.Base" ++
                " {};\n",
            .wanted = "module.exports = class A extends (\n" ++
                "    this._base_js__WEBPACK_IMPORTED_MODULE_0__aaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaa.Base\n" ++
                ") {};\n",
        },
        .{
            .source = "f(class A extends _base_js__WEBPACK_IMPORTED_MODULE_0__aaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.Base.C {});\n",
            .wanted = "f(\n" ++
                "    class A extends _base_js__WEBPACK_IMPORTED_MODULE_0__a" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "        .Base.C {},\n" ++
                ");\n",
        },
        .{
            .source = "f(class A extends _base_js__WEBPACK_IMPORTED_MODULE_0__aaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa[a] {});\n",
            .wanted = "f(\n" ++
                "    class A extends _base_js__WEBPACK_IMPORTED_MODULE_0__a" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa[\n" ++
                "        a\n" ++
                "    ] {},\n" ++
                ");\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a member chain behind a key as wide as the line settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: b.c(d).e(f).g(h) };" ++
                "\n",
            .wanted = "x = {\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:\n" ++
                "        b.c(d).e(f).g(h),\n" ++
                "};\n",
        },
        .{
            .source = "x = { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: b.c(d).e(f).g(h) };\n",
            .wanted = "x = {\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaa:\n" ++
                "        b.c(d).e(f).g(h),\n" ++
                "};\n",
        },
        .{
            .source = "x = { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: b.c(d).e(f).g(h) };\n",
            .wanted = "x = {\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:\n" ++
                "        b.c(d).e(f).g(h),\n" ++
                "};\n",
        },
        .{
            .source = "x = { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: b.c(d).e(f).g(h) };\n",
            .wanted = "x = {\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:\n" ++
                "        b.c(d).e(f).g(h),\n" ++
                "};\n",
        },
        .{
            .source = "x = { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: b.c(d).e(f).g(h) }" ++
                ";\n",
            .wanted = "x = {\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:\n" ++
                "        b.c(d).e(f).g(h),\n" ++
                "};\n",
        },
        .{
            .source = "x = { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaa: bbbbbbbbbb.cccccccccc(ddddddddddd" ++
                "dddd).eeeeeeeeeeeeee(ffffffffffffff).gggg(h) };\n",
            .wanted =
            \\x = {
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:
            \\        bbbbbbbbbb.cccccccccc(ddddddddddddddd).eeeeeeeeeeeeee(ffffffffffffff).gggg(h),
            \\};
            \\
            ,
        },
        .{
            .source = "x = { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: bbbbbbbbbb.cccccccccc(dd" ++
                "ddddddddddddd).eeeeeeeeeeeeee(ffffffffffffff).gggg(h) };\n",
            .wanted = "x = {\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:\n" ++
                "        bbbbbbbbbb.cccccccccc(ddddddddddddddd).eeeeeeeeeee" ++
                "eee(ffffffffffffff).gggg(h),\n" ++
                "};\n",
        },
        .{
            .source = "x = { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: bbbbbbbbbb.ccccccc" ++
                "ccc(ddddddddddddddd).eeeeeeeeeeeeee(ffffffffffffff).gggg(h" ++
                ") };\n",
            .wanted = "x = {\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:\n" ++
                "        bbbbbbbbbb.cccccccccc(ddddddddddddddd).eeeeeeeeeee" ++
                "eee(ffffffffffffff).gggg(h),\n" ++
                "};\n",
        },
        .{
            .source = "x = { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: bbbbbbbbbb.cccccccccc(" ++
                "ddddddddddddddd).eeeeeeeeeeeeee(ffffffffffffff).gggggggggg" ++
                "gggggggggg(h) };\n",
            .wanted = "x = {\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:\n" ++
                "        bbbbbbbbbb\n" ++
                "            .cccccccccc(ddddddddddddddd)\n" ++
                "            .eeeeeeeeeeeeee(ffffffffffffff)\n" ++
                "            .gggggggggggggggggggg(h),\n" ++
                "};\n",
        },
        .{
            .source = "x = { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: b.c((d) => { e; }).e(f" ++
                ").g(h) };\n",
            .wanted = "x = {\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:\n" ++
                "        b\n" ++
                "            .c((d) => {\n" ++
                "                e;\n" ++
                "            })\n" ++
                "            .e(f)\n" ++
                "            .g(h),\n" ++
                "};\n",
        },
        .{
            .source = "x = { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: b.c(d).e(f) };\n",
            .wanted = "x = {\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaa:\n" ++
                "        b.c(d).e(f),\n" ++
                "};\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a member chain behind extends in a class expression settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = class extends aaaaaaaa.bbbbbbbb.cccccccc.dddddddd.eeee" ++
                "eeee.ffffffff.gggggggg1.aaaaaaaaaaaaaaaaaaaaaaaaa {};\n",
            .wanted =
            \\x = class extends (
            \\    aaaaaaaa.bbbbbbbb.cccccccc.dddddddd.eeeeeeee.ffffffff.gggggggg1
            \\        .aaaaaaaaaaaaaaaaaaaaaaaaa
            \\) {};
            \\
            ,
        },
        .{
            .source = "x = (class extends (aaaaaaaa.bbbbbbbb.cccccccc.dddddddd.ee" ++
                "eeeeee.ffffffff.gggggggg1.aaaaaaaaaaaaaaaaaaaaaaaaa) {});" ++
                "\n",
            .wanted =
            \\x = class extends (
            \\    aaaaaaaa.bbbbbbbb.cccccccc.dddddddd.eeeeeeee.ffffffff.gggggggg1
            \\        .aaaaaaaaaaaaaaaaaaaaaaaaa
            \\) {};
            \\
            ,
        },
        .{
            .source = "class A extends (aaaaaaaa.bbbbbbbb.cccccccc.dddddddd.eeeee" ++
                "eee.ffffffff.gggggggg1.aaaaaaaaaaaaaaaaaaaaaaaaa) {}\n",
            .wanted =
            \\class A extends aaaaaaaa.bbbbbbbb.cccccccc.dddddddd.eeeeeeee.ffffffff.gggggggg1
            \\    .aaaaaaaaaaaaaaaaaaaaaaaaa {}
            \\
            ,
        },
        .{
            .source = "x = class extends (aaaaaaaa.bbbbbbbb.cccccccc.dddddddd.eee" ++
                "eeeee.ffffffff.gggggggg1.aaaaaaaaaaaaa) {}\n",
            .wanted =
            \\x = class extends (
            \\    aaaaaaaa.bbbbbbbb.cccccccc.dddddddd.eeeeeeee.ffffffff.gggggggg1.aaaaaaaaaaaaa
            \\) {};
            \\
            ,
        },
        .{
            .source = "x = class extends (\n aaaaaaaa.bbbbbbbb.cccccccc.dddddddd." ++
                "eeeeeeee.ffffffff.gggggggg1.aaaaaaaaaaaaaaaaaaaaaaaaa) {};" ++
                "\n",
            .wanted =
            \\x = class extends (
            \\    aaaaaaaa.bbbbbbbb.cccccccc.dddddddd.eeeeeeee.ffffffff.gggggggg1
            \\        .aaaaaaaaaaaaaaaaaaaaaaaaa
            \\) {};
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a return type with an object that breaks settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export function toAstNode<T>(\n node: T,\n fn: (node: T) =" ++
                "> Omit<IAstNode, 'children' | 'range'> & { range: OffsetRa" ++
                "nge; children?: readonly T[] }\n): IAstNode { a; }\n",
            .wanted =
            \\export function toAstNode<T>(
            \\    node: T,
            \\    fn: (node: T) => Omit<IAstNode, "children" | "range"> & {
            \\        range: OffsetRange;
            \\        children?: readonly T[];
            \\    },
            \\): IAstNode {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "x = (node: T): Omit<IAstNode, \"children\" | \"range\"> & " ++
                "{ range: OffsetRange; children?: readonly T[] } => { a; };" ++
                "\n",
            .wanted =
            \\x = (
            \\    node: T,
            \\): Omit<IAstNode, "children" | "range"> & {
            \\    range: OffsetRange;
            \\    children?: readonly T[];
            \\} => {
            \\    a;
            \\};
            \\
            ,
        },
        .{
            .source = "x = (node: T): { a: string; bbbbbbbbbbbbbbbbbbbb: number; " ++
                "ccccccccccccccccc: string } & Dddddddddd => { a; };\n",
            .wanted =
            \\x = (
            \\    node: T,
            \\): {
            \\    a: string;
            \\    bbbbbbbbbbbbbbbbbbbb: number;
            \\    ccccccccccccccccc: string;
            \\} & Dddddddddd => {
            \\    a;
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { ffffffffff: (node: T, b: c) => Promise<{ a: str" ++
                "ing; bbbbbbbbbbbbbbbbbbbb: number; ccccccccccccccccc: stri" ++
                "ng }> };\n",
            .wanted =
            \\type A = {
            \\    ffffffffff: (
            \\        node: T,
            \\        b: c,
            \\    ) => Promise<{
            \\        a: string;
            \\        bbbbbbbbbbbbbbbbbbbb: number;
            \\        ccccccccccccccccc: string;
            \\    }>;
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { ffffffffff: (node: T, b: c) => [Aaaaaaaaaaa, { " ++
                "a: string; bbbbbbbbbbbbbbbbbbbb: number; ccccccccccccccccc" ++
                ": string }] };\n",
            .wanted =
            \\type A = {
            \\    ffffffffff: (
            \\        node: T,
            \\        b: c,
            \\    ) => [
            \\        Aaaaaaaaaaa,
            \\        { a: string; bbbbbbbbbbbbbbbbbbbb: number; ccccccccccccccccc: string },
            \\    ];
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { ffffffffff: (node: T, b: c) => Aaaaaaaaaaaaaaaa" ++
                "aaaaaaaa | Bbbbbbbbbbbbbbbbbbbbbbbbb | Ccccccccccccccccccc" ++
                "ccccc | Ddddddddd };\n",
            .wanted =
            \\type A = {
            \\    ffffffffff: (
            \\        node: T,
            \\        b: c,
            \\    ) =>
            \\        | Aaaaaaaaaaaaaaaaaaaaaaaa
            \\        | Bbbbbbbbbbbbbbbbbbbbbbbbb
            \\        | Cccccccccccccccccccccccc
            \\        | Ddddddddd;
            \\};
            \\
            ,
        },
        .{
            .source = "class A { ggggggggg(providerId: string, b: c): { a: string" ++
                "; bbbbbbbbbbbbbbbbbbbb: number; ccccccccccccccccc: string " ++
                "} | { d: string; eeeeeeeeeeeeeee: ffffffffffffffff } | nul" ++
                "l { a; } }\n",
            .wanted =
            \\class A {
            \\    ggggggggg(
            \\        providerId: string,
            \\        b: c,
            \\    ):
            \\        | { a: string; bbbbbbbbbbbbbbbbbbbb: number; ccccccccccccccccc: string }
            \\        | { d: string; eeeeeeeeeeeeeee: ffffffffffffffff }
            \\        | null {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { ggggggggg(providerId: string, b: c): A & { a: st" ++
                "ring; bbbbbbbbbbbbbbbbbbbb: number } & { c: string; dddddd" ++
                "ddddddddd: number } { a; } }\n",
            .wanted =
            \\class A {
            \\    ggggggggg(
            \\        providerId: string,
            \\        b: c,
            \\    ): A & { a: string; bbbbbbbbbbbbbbbbbbbb: number } & {
            \\        c: string;
            \\        ddddddddddddddd: number;
            \\    } {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { ggggggggg(providerId: string, b: c): Array<{ a: " ++
                "string; b: { c: string; ddddddddddddddd: number }; eeeeeee" ++
                "eeeeeeeeeeeee: f }>[] { a; } }\n",
            .wanted =
            \\class A {
            \\    ggggggggg(
            \\        providerId: string,
            \\        b: c,
            \\    ): Array<{
            \\        a: string;
            \\        b: { c: string; ddddddddddddddd: number };
            \\        eeeeeeeeeeeeeeeeeeee: f;
            \\    }>[] {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "x = (node: T): Promise<{ a: string; bbbbbbbbbbbbbbbbbbbb: " ++
                "number; ccccccccccccccccc: string }> => { a; };\n",
            .wanted = "x = (\n" ++
                "    node: T,\n" ++
                "): Promise<{ a: string; bbbbbbbbbbbbbbbbbbbb: number; cccc" ++
                "ccccccccccccc: string }> => {\n" ++
                "    a;\n" ++
                "};\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a sequence behind an empty block settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "a,\n    function () {\n        function a() {\n           " ++
                " {\n                switch (l) {\n                    case" ++
                " \"\":\n                        if (a) {\n                " ++
                "            if (\n                                f == y |" ++
                "|\n                                \"\" == y ||\n         " ++
                "                       \"\\\\\" == y ||\n                 " ++
                "               \"?\" == y ||\n                            " ++
                "    \"#\" == y\n                            ) {\n         " ++
                "                   }\n                            a\n     " ++
                "                           ? (\"[\" == y ? (g = !0) : \"]" ++
                "\" == y && (g = !1), (d += y))\n                          " ++
                "      : a;\n                        }\n                }\n" ++
                "            }\n        }\n    };\n",
            .wanted = "a,\n" ++
                "    function () {\n" ++
                "        function a() {\n" ++
                "            {\n" ++
                "                switch (l) {\n" ++
                "                    case \"\":\n" ++
                "                        if (a) {\n" ++
                "                            if (\n" ++
                "                                f == y ||\n" ++
                "                                \"\" == y ||\n" ++
                "                                \"\\\\\" == y ||\n" ++
                "                                \"?\" == y ||\n" ++
                "                                \"#\" == y\n" ++
                "                            ) {\n" ++
                "                            }\n" ++
                "                            a\n" ++
                "                                ? (\"[\" == y ? (g = !0) :" ++
                " \"]\" == y && (g = !1), (d += y))\n" ++
                "                                : a;\n" ++
                "                        }\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    };\n",
        },
        .{
            .source = "function a() {\n    {\n        {\n            while (a) {" ++
                "\n                switch (1) {\n                    case 1" ++
                ":\n                        if (g) {\n                     " ++
                "       z;\n                            \"\\t\" != y && \"" ++
                "\\n\" != y && \"\\r\" != y\n                              " ++
                "  ? (\"[\" == y ? (g = !0) : \"]\" == y && (g = !1), (d +=" ++
                " y))\n                                : c(\"Invalid code p" ++
                "oint in host/hostname: \" + y);\n                        }" ++
                "\n                }\n            }\n        }\n    }\n}\n",
            .wanted = "function a() {\n" ++
                "    {\n" ++
                "        {\n" ++
                "            while (a) {\n" ++
                "                switch (1) {\n" ++
                "                    case 1:\n" ++
                "                        if (g) {\n" ++
                "                            z;\n" ++
                "                            \"\\t\" != y && \"\\n\" != y &" ++
                "& \"\\r\" != y\n" ++
                "                                ? (\"[\" == y ? (g = !0) :" ++
                " \"]\" == y && (g = !1), (d += y))\n" ++
                "                                : c(\"Invalid code point i" ++
                "n host/hostname: \" + y);\n" ++
                "                        }\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a sequence in parentheses settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = (a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaa, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)) => {};\n",
            .wanted =
            \\x = (
            \\    a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb),
            \\) => {};
            \\
            ,
        },
        .{
            .source = "[a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa," ++
                " bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)] = b;\n",
            .wanted =
            \\[
            \\    a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb),
            \\] = b;
            \\
            ,
        },
        .{
            .source = "x = oldVNode._flags & MODE_SUSPENDEDDDDDDDDDDDDDD && ((isH" ++
                "ydrating = oldVNode._flags & MODE_HYDRATE), (tmp = oldVNod" ++
                "e._component.eeeeee));\n",
            .wanted =
            \\x =
            \\    oldVNode._flags & MODE_SUSPENDEDDDDDDDDDDDDDD &&
            \\    ((isHydrating = oldVNode._flags & MODE_HYDRATE),
            \\    (tmp = oldVNode._component.eeeeee));
            \\
            ,
        },
        .{
            .source = "if (oldVNode._flags & MODE_SUSPENDED && ((isHydrating = ol" ++
                "dVNode._flags & MODE_HYDRATE), (tmp = oldVNode._component." ++
                "eeeeeeee))) { a; }\n",
            .wanted =
            \\if (
            \\    oldVNode._flags & MODE_SUSPENDED &&
            \\    ((isHydrating = oldVNode._flags & MODE_HYDRATE),
            \\    (tmp = oldVNode._component.eeeeeeee))
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "if (oldVNode._flags & MODE_SUSPENDED && ((isHydrating = ol" ++
                "dVNode._flags & MODE_HYDRATE), (tmp = oldVNode._component." ++
                "eeeeeeeee))) { a; }\n",
            .wanted =
            \\if (
            \\    oldVNode._flags & MODE_SUSPENDED &&
            \\    ((isHydrating = oldVNode._flags & MODE_HYDRATE),
            \\    (tmp = oldVNode._component.eeeeeeeee))
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { var x = oldVNode._flags & MODE_SUSPENDEDDDD" ++
                "DDD && ((isHydrating = oldVNode._flags & MODE_HYDRATE), (t" ++
                "mp = oldVNode._component.eee)); }\n",
            .wanted =
            \\function f() {
            \\    var x =
            \\        oldVNode._flags & MODE_SUSPENDEDDDDDDD &&
            \\        ((isHydrating = oldVNode._flags & MODE_HYDRATE),
            \\        (tmp = oldVNode._component.eee));
            \\}
            \\
            ,
        },
        .{
            .source = "while (oldVNode._flags & MODE_SUSPENDED || ((isHydrating =" ++
                " oldVNode._flags & MODE_HYDRATE), (tmp = oldVNode._compone" ++
                "nt.eeee)) || c) { a; }\n",
            .wanted =
            \\while (
            \\    oldVNode._flags & MODE_SUSPENDED ||
            \\    ((isHydrating = oldVNode._flags & MODE_HYDRATE),
            \\    (tmp = oldVNode._component.eeee)) ||
            \\    c
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "while (oldVNode._flags & MODE_SUSPENDED || ((isHydrating =" ++
                " oldVNode._flags & MODE_HYDRATE), (tmp = oldVNode._compone" ++
                "nt.eeeee)) || c) { a; }\n",
            .wanted =
            \\while (
            \\    oldVNode._flags & MODE_SUSPENDED ||
            \\    ((isHydrating = oldVNode._flags & MODE_HYDRATE),
            \\    (tmp = oldVNode._component.eeeee)) ||
            \\    c
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "x = abcdefg && MODE_SUSPENDEDDDDDDDDDDDDDDD && ((isHydrati" ++
                "ng = oldVNode._flags & MODE_HYDRATE), (tmp = oldVNode._com" ++
                "ponent.eeeeee)) && ff;\n",
            .wanted =
            \\x =
            \\    abcdefg &&
            \\    MODE_SUSPENDEDDDDDDDDDDDDDDD &&
            \\    ((isHydrating = oldVNode._flags & MODE_HYDRATE),
            \\    (tmp = oldVNode._component.eeeeee)) &&
            \\    ff;
            \\
            ,
        },
        .{
            .source = "while (oldVNode._flags & MODE_SUSPENDED || ((isHydrating =" ++
                " oldVNode._flags & MODE_HYDRATE), (tmp = oldVNode._compone" ++
                "nt.eeeeeee)) || c) { a; }\n",
            .wanted =
            \\while (
            \\    oldVNode._flags & MODE_SUSPENDED ||
            \\    ((isHydrating = oldVNode._flags & MODE_HYDRATE),
            \\    (tmp = oldVNode._component.eeeeeee)) ||
            \\    c
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "x = abcdefg && MODE_SUSPENDEDDDDDDDDDDDDDDD && ((isHydrati" ++
                "ng = oldVNode._flags & MODE_HYDRATE), (tmp = oldVNode._com" ++
                "ponent.eeeeeeeee)) && ff;\n",
            .wanted =
            \\x =
            \\    abcdefg &&
            \\    MODE_SUSPENDEDDDDDDDDDDDDDDD &&
            \\    ((isHydrating = oldVNode._flags & MODE_HYDRATE),
            \\    (tmp = oldVNode._component.eeeeeeeee)) &&
            \\    ff;
            \\
            ,
        },
        .{
            .source = "x = - -a;\n",
            .wanted = "x = -(-a);\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a statement behind an enum settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { f(a: [any, any?]): [any, any?] { if (a) {\n}\nco" ++
                "nst b = c(); }\nprivate async g() { } }\n",
            .wanted =
            \\class A {
            \\    f(a: [any, any?]): [any, any?] {
            \\        if (a) {
            \\        }
            \\        const b = c();
            \\    }
            \\    private async g() {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { f(): [any, any?] { if (a) {\n}\nconst b = c(); }" ++
                "\nprivate async g() { } }\n",
            .wanted =
            \\class A {
            \\    f(): [any, any?] {
            \\        if (a) {
            \\        }
            \\        const b = c();
            \\    }
            \\    private async g() {}
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a type assertion in front of an operator settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <T>(() => { a; }) ? b : c;\n",
            .wanted =
            \\x = <T>(() => {
            \\    a;
            \\}) ? b : c;
            \\
            ,
        },
        .{
            .source = "x = !!(<T>(() => { a; })) ? b : c;\n",
            .wanted =
            \\x = !!(<T>(() => {
            \\    a;
            \\})) ? b : c;
            \\
            ,
        },
        .{
            .source = "<T>(() => { a; }) + 1;\n",
            .wanted =
            \\<T>(() => {
            \\    a;
            \\}) + 1;
            \\
            ,
        },
        .{
            .source = "<T>(() => { a; }) ? b : c;\n",
            .wanted =
            \\<T>(() => {
            \\    a;
            \\}) ? b : c;
            \\
            ,
        },
        .{
            .source = "x = <T>{\n a: b } ? c : d;\n",
            .wanted =
            \\x = <T>{
            \\    a: b,
            \\}
            \\    ? c
            \\    : d;
            \\
            ,
        },
        .{
            .source = "x = (<T>(() => { a; })).b ? b : c;\n",
            .wanted =
            \\x = (<T>(() => {
            \\    a;
            \\})).b ? b : c;
            \\
            ,
        },
        .{
            .source = "x = (<T>(() => { a; })) as T ? b : c;\n",
            .wanted =
            \\x = ((<T>(() => {
            \\    a;
            \\})) as T) ? b : c;
            \\
            ,
        },
        .{
            .source = "x = <T>(() => { a; }) ? longlonglonglonglonglonglonglonglo" ++
                "nglonglong : longlonglonglonglonglonglonglonglonglonglong;" ++
                "\n",
            .wanted = "x = <T>(() => {\n" ++
                "    a;\n" ++
                "}) ? longlonglonglonglonglonglonglonglonglonglong : longlo" ++
                "nglonglonglonglonglonglonglonglonglong;\n",
        },
        .{
            .source = "x = class { a = b } ? c : d;\n",
            .wanted =
            \\x = class {
            \\    a = b;
            \\}
            \\    ? c
            \\    : d;
            \\
            ,
        },
        .{
            .source = "<T>(() => { a; }) && b;\n",
            .wanted =
            \\<T>(() => {
            \\    a;
            \\}) && b;
            \\
            ,
        },
        .{
            .source = "<T>f(() => { a; }) + 1;\n",
            .wanted =
            \\<T>f(() => {
            \\    a;
            \\}) + 1;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a union with a leading bar in a declaration settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "declare module \"a\" { export const b: | c | (() => d[]); }\n",
            .wanted =
            \\declare module "a" {
            \\    export const b: c | (() => d[]);
            \\}
            \\
            ,
        },
        .{
            .source = "declare module \"a\" { export const bbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb: | cccccccccccccccccccccccccccc | (() => ddd" ++
                "dddddddddddddddd[]); }\n",
            .wanted =
            \\declare module "a" {
            \\    export const bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:
            \\        | cccccccccccccccccccccccccccc
            \\        | (() => ddddddddddddddddddd[]);
            \\}
            \\
            ,
        },
        .{
            .source = "declare module \"a\" { export const bbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb: cccccccccccccccccccccccccccc | (() => ddddd" ++
                "dddddddddddddd[]); }\n",
            .wanted =
            \\declare module "a" {
            \\    export const bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:
            \\        | cccccccccccccccccccccccccccc
            \\        | (() => ddddddddddddddddddd[]);
            \\}
            \\
            ,
        },
        .{
            .source = "declare module \"a\" { export const bbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb: undefined | ((path: string, extensions: rea" ++
                "donly string[] | undefined, excludes: string) => string[])" ++
                "; }\n",
            .wanted =
            \\declare module "a" {
            \\    export const bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:
            \\        | undefined
            \\        | ((
            \\              path: string,
            \\              extensions: readonly string[] | undefined,
            \\              excludes: string,
            \\          ) => string[]);
            \\}
            \\
            ,
        },
        .{
            .source = "let a: Readonly<\n// c\nBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB & " ++
                "(IsAny<E[\"Variables\"]> extends true ? Record<string, any" ++
                "> : E[\"Variables\"])>;\n",
            .wanted =
            \\let a: Readonly<
            \\    // c
            \\    BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB &
            \\        (IsAny<E["Variables"]> extends true ? Record<string, any> : E["Variables"])
            \\>;
            \\
            ,
        },
        .{
            .source = "export declare const b: | c | (() => d[]);\n",
            .wanted = "export declare const b: c | (() => d[]);\n",
        },
        .{
            .source = "export declare const b: | c | d;\n",
            .wanted = "export declare const b: c | d;\n",
        },
        .{
            .source = "declare module \"a\" { export let b: | c | d; }\n",
            .wanted =
            \\declare module "a" {
            \\    export let b: c | d;
            \\}
            \\
            ,
        },
        .{
            .source = "declare module \"a\" { export let b: | c | (d); }\n",
            .wanted =
            \\declare module "a" {
            \\    export let b: c | d;
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an element in a hole of markup settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <a>text {<X aaaa=\"longlonglonglonglonglonglonglong\" " ++
                "bbbb=\"longlonglonglonglonglonglonglong\"/>} more text</a>" ++
                ";\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        text{" "}
            \\        {
            \\            <X
            \\                aaaa="longlonglonglonglonglonglonglong"
            \\                bbbb="longlonglonglonglonglonglonglong"
            \\            />
            \\        }{" "}
            \\        more text
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>{(() => <X/>)()}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {(() => (
            \\            <X />
            \\        ))()}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>{(() => <X/>)()} b</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {(() => (
            \\            <X />
            \\        ))()}{" "}
            \\        b
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>b {<X><c/><d/></X>} d</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        b{" "}
            \\        {
            \\            <X>
            \\                <c />
            \\                <d />
            \\            </X>
            \\        }{" "}
            \\        d
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>{<X aaaa=\"longlonglonglonglonglonglonglong\" bbbb=" ++
                "\"longlonglonglonglonglonglonglong\"/>} b</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {
            \\            <X
            \\                aaaa="longlonglonglonglonglonglonglong"
            \\                bbbb="longlonglonglonglonglonglonglong"
            \\            />
            \\        }{" "}
            \\        b
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>b {aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.cccccc} d</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        b{" "}
            \\        {
            \\            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\                .bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.cccccc
            \\        }{" "}
            \\        d
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>b {aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa} d</a>;\n",
            .wanted = "x = (\n" ++
                "    <a>\n" ++
                "        b{\" \"}\n" ++
                "        {\n" ++
                "            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "        }{\" \"}\n" ++
                "        d\n" ++
                "    </a>\n" ++
                ");\n",
        },
        .{
            .source = "x = <a>b {aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbb" ++
                "bbbbb[bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb]} d</a" ++
                ">;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        b{" "}
            \\        {
            \\            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbb[
            \\                bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\            ]
            \\        }{" "}
            \\        d
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>b {aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbb" ++
                "bbbbb.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb!} d</a" ++
                ">;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        b{" "}
            \\        {
            \\            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbb
            \\                .bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb!
            \\        }{" "}
            \\        d
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>b {await aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "a.bbbbbbbbb.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb(ccccccccc)} d<" ++
                "/a>;\n",
            .wanted = "x = (\n" ++
                "    <a>\n" ++
                "        b{\" \"}\n" ++
                "        {\n" ++
                "            await aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaa.bbbbbbbbb.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb(\n" ++
                "                ccccccccc,\n" ++
                "            )\n" ++
                "        }{\" \"}\n" ++
                "        d\n" ++
                "    </a>\n" ++
                ");\n",
        },
        .{
            .source = "function f() { return <a><b><c>{aaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa}{\" \"}\nand m" ++
                "ore text here to continue the line</c></b></a>; }\n",
            .wanted = "function f() {\n" ++
                "    return (\n" ++
                "        <a>\n" ++
                "            <b>\n" ++
                "                <c>\n" ++
                "                    {\n" ++
                "                        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "                    }{\" \"}\n" ++
                "                    and more text here to continue the lin" ++
                "e\n" ++
                "                </c>\n" ++
                "            </b>\n" ++
                "        </a>\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_tsx(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an intersection behind a comment settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "let a: Readonly<\n// c\nBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB & " ++
                "(IsAny<E[\"Variables\"]> extends true ? Record<string, any" ++
                "> : E[\"Variables\"])>;\n",
            .wanted =
            \\let a: Readonly<
            \\    // c
            \\    BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB &
            \\        (IsAny<E["Variables"]> extends true ? Record<string, any> : E["Variables"])
            \\>;
            \\
            ,
        },
        .{
            .source = "let a: Readonly<\n/* c */\nBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB" ++
                " & (IsAny<E[\"Variables\"]> extends true ? Record<string, " ++
                "any> : E[\"Variables\"])>;\n",
            .wanted =
            \\let a: Readonly<
            \\    /* c */
            \\    BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB &
            \\        (IsAny<E["Variables"]> extends true ? Record<string, any> : E["Variables"])
            \\>;
            \\
            ,
        },
        .{
            .source = "let a: Readonly<a,\n// c\nBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB " ++
                "& (IsAny<E[\"Variables\"]> | Record<string, any> | E[\"Var" ++
                "iables\"]) & ccccccccc>;\n",
            .wanted =
            \\let a: Readonly<
            \\    a,
            \\    // c
            \\    BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB &
            \\        (IsAny<E["Variables"]> | Record<string, any> | E["Variables"]) &
            \\        ccccccccc
            \\>;
            \\
            ,
        },
        .{
            .source = "let a: [\n// c\nBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB & BBBBBBBB" ++
                "BBBBBBBBBBBBBBBBBBBBBBB & CCCCCCCCCCCCCCCCCCCCCC];\n",
            .wanted =
            \\let a: [
            \\    // c
            \\    BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB &
            \\        BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB &
            \\        CCCCCCCCCCCCCCCCCCCCCC,
            \\];
            \\
            ,
        },
        .{
            .source = "let a: [B,\n// c\nBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB & BBBBBB" ++
                "BBBBBBBBBBBBBBBBBBBBBBBBB & CCCCCCCCCCCCCCCCCCCCCC];\n",
            .wanted =
            \\let a: [
            \\    B,
            \\    // c
            \\    BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB &
            \\        BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB &
            \\        CCCCCCCCCCCCCCCCCCCCCC,
            \\];
            \\
            ,
        },
        .{
            .source = "let a: [\n/* c */ BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB & BBBBBB" ++
                "BBBBBBBBBBBBBBBBBBBBBBBBB & CCCCCCCCCCCCCCCCCCCCCC];\n",
            .wanted =
            \\let a: [
            \\    /* c */ BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB &
            \\        BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB &
            \\        CCCCCCCCCCCCCCCCCCCCCC,
            \\];
            \\
            ,
        },
        .{
            .source = "type A = B &\n {\n a: B; } & C;\n",
            .wanted =
            \\type A = B & {
            \\    a: B;
            \\} & C;
            \\
            ,
        },
        .{
            .source = "let a: B &\n {\n a: B; };\n",
            .wanted =
            \\let a: B & {
            \\    a: B;
            \\};
            \\
            ,
        },
        .{
            .source = "type A = {\n a: B; } &\n C;\n",
            .wanted =
            \\type A = {
            \\    a: B;
            \\} & C;
            \\
            ,
        },
        .{
            .source = "interface A { a: B &\n {\n a: B; } }\n",
            .wanted =
            \\interface A {
            \\    a: B & {
            \\        a: B;
            \\    };
            \\}
            \\
            ,
        },
        .{
            .source = "type A = {\n a: B; } &\n Ddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddddd<Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa>;" ++
                "\n",
            .wanted = "type A = {\n" ++
                "    a: B;\n" ++
                "} & Dddddddddddddddddddddddddddddddddddddddddddddddddddd<A" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa>;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an object in a union as the return type settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f(a: string): Promise<{ offset: number; templateN" ++
                "ame: string; isDirective: boolean; overrideKind?: string }" ++
                " | null> {}\n",
            .wanted =
            \\function f(a: string): Promise<{
            \\    offset: number;
            \\    templateName: string;
            \\    isDirective: boolean;
            \\    overrideKind?: string;
            \\} | null> {}
            \\
            ,
        },
        .{
            .source = "function f(a: string): Promise<{ offset: number; templateN" ++
                "ame: string; isDirective: boolean; overrideKind?: string }" ++
                "[]> {}\n",
            .wanted =
            \\function f(a: string): Promise<
            \\    {
            \\        offset: number;
            \\        templateName: string;
            \\        isDirective: boolean;
            \\        overrideKind?: string;
            \\    }[]
            \\> {}
            \\
            ,
        },
        .{
            .source = "function f(a: string): A & { offset: number; templateName:" ++
                " string; isDirective: boolean; overrideKind?: string } {}" ++
                "\n",
            .wanted =
            \\function f(a: string): A & {
            \\    offset: number;
            \\    templateName: string;
            \\    isDirective: boolean;
            \\    overrideKind?: string;
            \\} {}
            \\
            ,
        },
        .{
            .source = "function f(a: string): null | { offset: number; templateNa" ++
                "me: string; isDirective: boolean; overrideKind?: string } " ++
                "{}\n",
            .wanted =
            \\function f(a: string): null | {
            \\    offset: number;
            \\    templateName: string;
            \\    isDirective: boolean;
            \\    overrideKind?: string;
            \\} {}
            \\
            ,
        },
        .{
            .source = "interface A { f(a: string): { offset: number; templateName" ++
                ": string; isDirective: boolean; overrideKind?: string } | " ++
                "null }\n",
            .wanted =
            \\interface A {
            \\    f(a: string): {
            \\        offset: number;
            \\        templateName: string;
            \\        isDirective: boolean;
            \\        overrideKind?: string;
            \\    } | null;
            \\}
            \\
            ,
        },
        .{
            .source = "function f(a: string): { offset: number; templateName: str" ++
                "ing; isDirective: boolean; overrideKinddd?: string }[] {}" ++
                "\n",
            .wanted =
            \\function f(a: string): {
            \\    offset: number;
            \\    templateName: string;
            \\    isDirective: boolean;
            \\    overrideKinddd?: string;
            \\}[] {}
            \\
            ,
        },
        .{
            .source = "function f(a: string): { offset: number; templateName: str" ++
                "ing; isDirective: boolean; overrideKind?: string }[] | nul" ++
                "l {}\n",
            .wanted =
            \\function f(a: string):
            \\    | {
            \\          offset: number;
            \\          templateName: string;
            \\          isDirective: boolean;
            \\          overrideKind?: string;
            \\      }[]
            \\    | null {}
            \\
            ,
        },
        .{
            .source = "function f(a: string): IQuickPickItemmmmmmmmmmmmmmmmmmmm &" ++
                " { canceledAuthentication: boolean; aaaaaaaa: bbbbbbbbbbbb" ++
                "bb } {}\n",
            .wanted =
            \\function f(a: string): IQuickPickItemmmmmmmmmmmmmmmmmmmm & {
            \\    canceledAuthentication: boolean;
            \\    aaaaaaaa: bbbbbbbbbbbbbb;
            \\} {}
            \\
            ,
        },
        .{
            .source = "function f(): (ExistingSessionItem | AuthenticationProvide" ++
                "rOption | IQuickPickSeparator | (IQuickPickItem & { cancel" ++
                "edAuthentication: boolean }))[] {}\n",
            .wanted =
            \\function f(): (
            \\    | ExistingSessionItem
            \\    | AuthenticationProviderOption
            \\    | IQuickPickSeparator
            \\    | (IQuickPickItem & { canceledAuthentication: boolean })
            \\)[] {}
            \\
            ,
        },
        .{
            .source = "function f(a: string): { offset: number; templateName: str" ++
                "ing; isDirective: boolean; overrideKind?: string } | null " ++
                "{ a; }\n",
            .wanted =
            \\function f(a: string): {
            \\    offset: number;
            \\    templateName: string;
            \\    isDirective: boolean;
            \\    overrideKind?: string;
            \\} | null {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "class A extends B /* c */ <T> {\n    a;\n}\n",
            .wanted =
            \\class A extends B /* c */<T> {
            \\    a;
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an object or an array behind a logical operator settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "f(d && e + {\n a: b }, c);\n",
            .wanted =
            \\f(
            \\    d &&
            \\        e +
            \\            {
            \\                a: b,
            \\            },
            \\    c,
            \\);
            \\
            ,
        },
        .{
            .source = "if (d && ({\n a: b }).c) {}\n",
            .wanted =
            \\if (
            \\    d &&
            \\    {
            \\        a: b,
            \\    }.c
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "if (d ?? {\n a: b }) {}\n",
            .wanted =
            \\if (
            \\    d ?? {
            \\        a: b,
            \\    }
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "if (d && {\n a: b }) e;\n",
            .wanted =
            \\if (
            \\    d && {
            \\        a: b,
            \\    }
            \\)
            \\    e;
            \\
            ,
        },
        .{
            .source = "if (d && {\n a: b } && c) {}\n",
            .wanted =
            \\if (
            \\    d && {
            \\        a: b,
            \\    } &&
            \\    c
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "if (d && ({\n a: b } && c)) {}\n",
            .wanted =
            \\if (
            \\    d && {
            \\        a: b,
            \\    } &&
            \\    c
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "if (!{\n a: b }) b;\n",
            .wanted =
            \\if (
            \\    !{
            \\        a: b,
            \\    }
            \\)
            \\    b;
            \\
            ,
        },
        .{
            .source = "while (d && {\n a: b }) b;\n",
            .wanted =
            \\while (
            \\    d && {
            \\        a: b,
            \\    }
            \\)
            \\    b;
            \\
            ,
        },
        .{
            .source = "function f() { return d && {\n a: b } && c; }\n",
            .wanted =
            \\function f() {
            \\    return (
            \\        d && {
            \\            a: b,
            \\        } &&
            \\        c
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "f(d && [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb] && c);\n",
            .wanted =
            \\f(
            \\    d && [
            \\            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\            bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        ] &&
            \\        c,
            \\);
            \\
            ,
        },
        .{
            .source = "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||" ++
                " bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb || [a] || c;\n",
            .wanted =
            \\x =
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb || [a] ||
            \\    c;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an object type as the return type settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f(\n a: string,\n): {\n b: c } | null { a; }\n",
            .wanted =
            \\function f(a: string): {
            \\    b: c;
            \\} | null {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "function f(\n a: string,\n): {\n b: c }[] { a; }\n",
            .wanted =
            \\function f(a: string): {
            \\    b: c;
            \\}[] {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "function f(\n a: string,\n): Promise<{\n b: c }> { a; }\n",
            .wanted =
            \\function f(a: string): Promise<{
            \\    b: c;
            \\}> {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "class A { f(\n a: string,\n): {\n b: c } | null { a; } }\n",
            .wanted =
            \\class A {
            \\    f(a: string): {
            \\        b: c;
            \\    } | null {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "function f(\n a: string): {\n b: c } | null { a; }\n",
            .wanted =
            \\function f(a: string): {
            \\    b: c;
            \\} | null {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "function f(\n a: string,): {\n b: c } | null { a; }\n",
            .wanted =
            \\function f(a: string): {
            \\    b: c;
            \\} | null {
            \\    a;
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an object type behind the arrow of a function type settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A<T> = T extends new (a: longlonglonglonglonglonglong" ++
                "long) => { a: longlonglonglonglonglonglonglong; b: Bbbbbbb" ++
                "b } ? R : never;\n",
            .wanted =
            \\type A<T> = T extends new (
            \\    a: longlonglonglonglonglonglonglong,
            \\) => { a: longlonglonglonglonglonglonglong; b: Bbbbbbbb }
            \\    ? R
            \\    : never;
            \\
            ,
        },
        .{
            .source = "type A<T> = T extends (a: longlonglonglonglonglonglonglong" ++
                ") => { a: longlonglonglonglonglonglonglong; b: Bbbbbbbb } " ++
                "? R : never;\n",
            .wanted =
            \\type A<T> = T extends (a: longlonglonglonglonglonglonglong) => {
            \\    a: longlonglonglonglonglonglonglong;
            \\    b: Bbbbbbbb;
            \\}
            \\    ? R
            \\    : never;
            \\
            ,
        },
        .{
            .source = "type A<T> = T extends (a: longlonglonglonglonglonglonglong" ++
                ") => {\n a: longlonglonglonglonglonglonglong; b: Bbbbbbbb " ++
                "} ? R : never;\n",
            .wanted =
            \\type A<T> = T extends (a: longlonglonglonglonglonglonglong) => {
            \\    a: longlonglonglonglonglonglonglong;
            \\    b: Bbbbbbbb;
            \\}
            \\    ? R
            \\    : never;
            \\
            ,
        },
        .{
            .source = "type A<T> = T extends (a: long) => { a: longlonglonglonglo" ++
                "nglonglonglong; b: longlonglonglonglonglonglonglong; bbbbb" ++
                "bbbb } ? R : never;\n",
            .wanted =
            \\type A<T> = T extends (a: long) => {
            \\    a: longlonglonglonglonglonglonglong;
            \\    b: longlonglonglonglonglonglonglong;
            \\    bbbbbbbbb;
            \\}
            \\    ? R
            \\    : never;
            \\
            ,
        },
        .{
            .source = "type A<T> = T extends () => { a: longlonglonglonglonglongl" ++
                "onglong; b: longlonglonglonglonglonglonglong; bbbbbbbbb } " ++
                "? R : never;\n",
            .wanted =
            \\type A<T> = T extends () => {
            \\    a: longlonglonglonglonglonglonglong;
            \\    b: longlonglonglonglonglonglonglong;
            \\    bbbbbbbbb;
            \\}
            \\    ? R
            \\    : never;
            \\
            ,
        },
        .{
            .source = "type A = B extends new (a: longlonglonglonglonglonglonglon" ++
                "g) => { a: longlonglonglonglonglonglonglong } ? R : never;" ++
                "\n",
            .wanted =
            \\type A = B extends new (
            \\    a: longlonglonglonglonglonglonglong,
            \\) => { a: longlonglonglonglonglonglonglong }
            \\    ? R
            \\    : never;
            \\
            ,
        },
        .{
            .source = "type A = B extends new (a: longlonglonglonglonglonglonglon" ++
                "g) => { a: longlonglonglonglonglonglonglong; bbbbbbbb } ? " ++
                "R : never;\n",
            .wanted =
            \\type A = B extends new (
            \\    a: longlonglonglonglonglonglonglong,
            \\) => { a: longlonglonglonglonglonglonglong; bbbbbbbb }
            \\    ? R
            \\    : never;
            \\
            ,
        },
        .{
            .source = "type A = B extends new (a: longlonglonglonglonglonglonglon" ++
                "g) => { a: longlonglonglonglonglonglonglong; bbbbbbbb: lon" ++
                "glonglonglonglonglonglonglong; bbbbbbbbb } ? R : never;\n",
            .wanted =
            \\type A = B extends new (
            \\    a: longlonglonglonglonglonglonglong,
            \\) => {
            \\    a: longlonglonglonglonglonglonglong;
            \\    bbbbbbbb: longlonglonglonglonglonglonglong;
            \\    bbbbbbbbb;
            \\}
            \\    ? R
            \\    : never;
            \\
            ,
        },
        .{
            .source = "type A = B extends new (...a: any) => { a: longlonglonglon" ++
                "glonglonglonglong; bbbbbbbb: longlonglonglonglonglonglongl" ++
                "ong; bbbbbbbbb } ? R : never;\n",
            .wanted =
            \\type A = B extends new (
            \\    ...a: any
            \\) => {
            \\    a: longlonglonglonglonglonglonglong;
            \\    bbbbbbbb: longlonglonglonglonglonglonglong;
            \\    bbbbbbbbb;
            \\}
            \\    ? R
            \\    : never;
            \\
            ,
        },
        .{
            .source = "type A = B extends new (a: longlonglonglonglonglonglonglon" ++
                "g) => {\n a: longlonglonglonglonglonglonglong } ? R : neve" ++
                "r;\n",
            .wanted =
            \\type A = B extends new (
            \\    a: longlonglonglonglonglonglonglong,
            \\) => {
            \\    a: longlonglonglonglonglonglonglong;
            \\}
            \\    ? R
            \\    : never;
            \\
            ,
        },
        .{
            .source = "type A = B extends new () => { a: longlonglonglonglonglong" ++
                "longlong; bbbbbbbb: longlonglonglonglonglonglonglong; bbbb" ++
                "bbbbb } ? R : never;\n",
            .wanted =
            \\type A = B extends new () => {
            \\    a: longlonglonglonglonglonglonglong;
            \\    bbbbbbbb: longlonglonglonglonglonglonglong;
            \\    bbbbbbbbb;
            \\}
            \\    ? R
            \\    : never;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an operand that breaks behind its operator settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = astUtils.getPrecedence(node) < astUtils.getPrecedence(" ++
                "{\n type: \"UnaryExpression\", operator: \"void\" }) && c;" ++
                "\n",
            .wanted =
            \\x =
            \\    astUtils.getPrecedence(node) <
            \\        astUtils.getPrecedence({
            \\            type: "UnaryExpression",
            \\            operator: "void",
            \\        }) && c;
            \\
            ,
        },
        .{
            .source = "function f() { return astUtils.getPrecedence(node) + astUt" ++
                "ils.getPrecedence({\n type: \"UnaryExpression\", operator:" ++
                " \"void\" }) && c; }\n",
            .wanted =
            \\function f() {
            \\    return (
            \\        astUtils.getPrecedence(node) +
            \\            astUtils.getPrecedence({
            \\                type: "UnaryExpression",
            \\                operator: "void",
            \\            }) && c
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { return a < {\n type: \"UnaryExpression\", o" ++
                "perator: \"void\" } && c; }\n",
            .wanted =
            \\function f() {
            \\    return (
            \\        a <
            \\            {
            \\                type: "UnaryExpression",
            \\                operator: "void",
            \\            } && c
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "f(a + b((c) => { d; }) < e);\n",
            .wanted =
            \\f(
            \\    a +
            \\        b((c) => {
            \\            d;
            \\        }) <
            \\        e,
            \\);
            \\
            ,
        },
        .{
            .source = "function f() { return a.b(node) <\n a.b({\n type: \"UnaryE" ++
                "xpression\", operator: \"voi\" }) &&\n c; }\n",
            .wanted =
            \\function f() {
            \\    return (
            \\        a.b(node) <
            \\            a.b({
            \\                type: "UnaryExpression",
            \\                operator: "voi",
            \\            }) && c
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "const r =\n // prep\n a.b(node) <\n a.b({\n type: \"UnaryE" ++
                "xpression\", operator: \"voi\" }) &&\n // c\n !c(d, e);\n",
            .wanted =
            \\const r =
            \\    // prep
            \\    a.b(node) <
            \\        a.b({
            \\            type: "UnaryExpression",
            \\            operator: "voi",
            \\        }) &&
            \\    // c
            \\    !c(d, e);
            \\
            ,
        },
        .{
            .source = "const r = a.b(node) <\n a.b({\n type: \"UnaryExpression\"," ++
                " operator: \"voi\" }) &&\n !c(d, e);\n",
            .wanted =
            \\const r =
            \\    a.b(node) <
            \\        a.b({
            \\            type: "UnaryExpression",
            \\            operator: "voi",
            \\        }) && !c(d, e);
            \\
            ,
        },
        .{
            .source = "const r =\n a.b(node) <\n a.b((c) => { d; }) &&\n // c\n !" ++
                "c(d, e);\n",
            .wanted =
            \\const r =
            \\    a.b(node) <
            \\        a.b((c) => {
            \\            d;
            \\        }) &&
            \\    // c
            \\    !c(d, e);
            \\
            ,
        },
        .{
            .source = "if (a.b(node) <\n a.b({\n d }) ||\n // c\n !c(d, e) ||\n /" ++
                "/ d\n e) {}\n",
            .wanted =
            \\if (
            \\    a.b(node) <
            \\        a.b({
            \\            d,
            \\        }) ||
            \\    // c
            \\    !c(d, e) ||
            \\    // d
            \\    e
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "function f() {\n const r =\n // prep\n a.b(node) <\n a.b({" ++
                "\n type: \"UnaryExpression\", operator: \"voi\" }) &&\n !c" ++
                "(d, e); }\n",
            .wanted =
            \\function f() {
            \\    const r =
            \\        // prep
            \\        a.b(node) <
            \\            a.b({
            \\                type: "UnaryExpression",
            \\                operator: "voi",
            \\            }) && !c(d, e);
            \\}
            \\
            ,
        },
        .{
            .source = "function f() {\n const r =\n a.b(node) <\n a.b({\n type: " ++
                "\"UnaryExpression\", operator: \"voi\" }) &&\n // c\n !c(d" ++
                ", e); }\n",
            .wanted =
            \\function f() {
            \\    const r =
            \\        a.b(node) <
            \\            a.b({
            \\                type: "UnaryExpression",
            \\                operator: "voi",
            \\            }) &&
            \\        // c
            \\        !c(d, e);
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an optional chain compared with a literal settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "if (a) { const supportsWorktree = this._x.getSessionTypes(" ++
                "folderUri).find((sessionType) => sessionType.id === sessio" ++
                "nTypeId)?.supportsWorktreeConfiguration === true; }\n",
            .wanted =
            \\if (a) {
            \\    const supportsWorktree =
            \\        this._x
            \\            .getSessionTypes(folderUri)
            \\            .find((sessionType) => sessionType.id === sessionTypeId)
            \\            ?.supportsWorktreeConfiguration === true;
            \\}
            \\
            ,
        },
        .{
            .source = "const supportsWorktree = this._x.getSessionTypes(folderUri" ++
                ").find((sessionType) => sessionType.id === sessionTypeId)?" ++
                ".supportsWorktreeConfiguration ?? item.pluginnnnnnnn;\n",
            .wanted =
            \\const supportsWorktree =
            \\    this._x
            \\        .getSessionTypes(folderUri)
            \\        .find((sessionType) => sessionType.id === sessionTypeId)
            \\        ?.supportsWorktreeConfiguration ?? item.pluginnnnnnnn;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an optional chain in parentheses with a non-null mark settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "a // c\n.b();\n",
            .wanted = "a.b(); // c\n",
        },
        .{
            .source = "(0, aaa.nnnnnnn // c\n)(function () {\n  a;\n});\n",
            .wanted =
            \\(0, aaa.nnnnnnn)(function () {
            \\    // c
            \\    a;
            \\});
            \\
            ,
        },
        .{
            .source = "a /* c */ // d\n.b();\n",
            .wanted = "a /* c */.b(); // d\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "blank lines behind an operator settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "let a =\n\n b,\n\n c = d;\n",
            .wanted =
            \\let a = b,
            \\    c = d;
            \\
            ,
        },
        .{
            .source = "type A =\n\n {\n a: B; };\n",
            .wanted =
            \\type A = {
            \\    a: B;
            \\};
            \\
            ,
        },
        .{
            .source = "x = a,\n\n b;\n",
            .wanted = "(x = a), b;\n",
        },
        .{
            .source = "let a\n\n : B;\n",
            .wanted = "let a: B;\n",
        },
        .{
            .source = "x +=\n\n b;\n",
            .wanted = "x += b;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "clauses of a for header settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "for (; { a: function () { b; } };) {}\n",
            .wanted =
            \\for (
            \\    ;
            \\    {
            \\        a: function () {
            \\            b;
            \\        },
            \\    };
            \\) {}
            \\
            ,
        },
        .{
            .source = "for (; { a: function () { b; } }; ) {}\n",
            .wanted =
            \\for (
            \\    ;
            \\    {
            \\        a: function () {
            \\            b;
            \\        },
            \\    };
            \\) {}
            \\
            ,
        },
        .{
            .source = "for (;; { a: function () { b; } }) {}\n",
            .wanted =
            \\for (
            \\    ;
            \\    ;
            \\    {
            \\        a: function () {
            \\            b;
            \\        },
            \\    }
            \\) {}
            \\
            ,
        },
        .{
            .source = "for (; {\n a: b };) {}\n",
            .wanted =
            \\for (
            \\    ;
            \\    {
            \\        a: b,
            \\    };
            \\) {}
            \\
            ,
        },
        .{
            .source = "if (d && { aaaaaaaaaaaaaaaaaaaaaaaaaaa: bbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbb, ccccccccccccccccccc: dddddddddddddd }) {}\n",
            .wanted =
            \\if (
            \\    d && {
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaa: bbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        ccccccccccccccccccc: dddddddddddddd,
            \\    }
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "if (d && {\n a: b }) {}\n",
            .wanted =
            \\if (
            \\    d && {
            \\        a: b,
            \\    }
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "if (d && [\n aaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbb, cccccccccccc]) {}\n",
            .wanted =
            \\if (
            \\    d && [
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        cccccccccccc,
            \\    ]
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "while (d && { aaaaaaaaaaaaaaaaaaaaaaaaaaa: bbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb, ccccccccccccccccccc: dddddddddddddd }) {}\n",
            .wanted =
            \\while (
            \\    d && {
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaa: bbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        ccccccccccccccccccc: dddddddddddddd,
            \\    }
            \\) {}
            \\
            ,
        },
        .{
            .source = "if (d + {\n a: b }) {}\n",
            .wanted =
            \\if (
            \\    d +
            \\    {
            \\        a: b,
            \\    }
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "if (d && e && {\n a: b }) {}\n",
            .wanted =
            \\if (
            \\    d &&
            \\    e && {
            \\        a: b,
            \\    }
            \\) {
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "comments between the links of a chain behind an equals sign settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a // c\n.b();\n",
            .wanted =
            \\x =
            \\    a // c
            \\        .b();
            \\
            ,
        },
        .{
            .source = "x = a /* d */ // c\n.b();\n",
            .wanted =
            \\x =
            \\    a /* d */ // c
            \\        .b();
            \\
            ,
        },
        .{
            .source = "x = a.c // c\n.b();\n",
            .wanted =
            \\x =
            \\    a.c // c
            \\        .b();
            \\
            ,
        },
        .{
            .source = "x = a // c\n.b\n/* e */ .c();\n",
            .wanted =
            \\x = a.b // c
            \\    /* e */ .c();
            \\
            ,
        },
        .{
            .source = "x = a.b // c\n./* f */c();\n",
            .wanted =
            \\x =
            \\    a.b // c
            \\        ./* f */ c();
            \\
            ,
        },
        .{
            .source = "x = a // c\n./* d\n*/ b();\n",
            .wanted =
            \\x =
            \\    a // c
            \\        ./* d
            \\         */ b();
            \\
            ,
        },
        .{
            .source = "x = a // c\n/* d */ .b();\n",
            .wanted =
            \\x = a // c
            \\    /* d */ .b();
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "comments in an empty import or export clause settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "import {/* comment */} from \"a\";\n",
            .wanted = "import {/* comment */} from \"a\";\n",
        },
        .{
            .source = "import /* comment */ {/* comment */} /* comment */ from /*" ++
                " comment */ \"a\";\n",
            .wanted = "import /* comment */ {/* comment */} /* comment */ from /*" ++
                " comment */ \"a\";\n",
        },
        .{
            .source = "export {/* comment */} from \"a\";\n",
            .wanted = "export {} from /* comment */ \"a\";\n",
        },
        .{
            .source = "import {a} from /* c */ // comment\n\"a\";\n",
            .wanted =
            \\import {
            \\    a /* c */, // comment
            \\} from "a";
            \\
            ,
        },
        .{
            .source = "import * as a from // comment\n\"a\";\n",
            .wanted = "import * as a from \"a\"; // comment\n",
        },
        .{
            .source = "import a, {/* a */} from \"a\";\n",
            .wanted = "import a, {/* a */} from \"a\";\n",
        },
        .{
            .source = "export {\n// a\n} from \"a\";\n",
            .wanted =
            \\export {} from // a
            \\"a";
            \\
            ,
        },
        .{
            .source = "export type {/* a */} from \"a\";\n",
            .wanted = "export type {} from /* a */ \"a\";\n",
        },
        .{
            .source = "import {} // c\nfrom \"a\";\n",
            .wanted = "import {} from \"a\"; // c\n",
        },
        .{
            .source = "import {} from\n/* comment */\n\"a\";\n",
            .wanted =
            \\import {} from /* comment */
            \\"a";
            \\
            ,
        },
        .{
            .source = "let {/* a */} = b;\n",
            .wanted = "let {/* a */} = b;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "curried arrows with return types settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export default (a: A): B => (b: C): D => { d };\n",
            .wanted =
            \\export default (a: A): B =>
            \\    (b: C): D => {
            \\        d;
            \\    };
            \\
            ,
        },
        .{
            .source = "export default (a: A): B => (b: C) => { d };\n",
            .wanted =
            \\export default (a: A): B =>
            \\    (b: C) => {
            \\        d;
            \\    };
            \\
            ,
        },
        .{
            .source = "export default (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: A): B => (" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbb: C): D => { d };\n",
            .wanted =
            \\export default (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: A): B =>
            \\    (bbbbbbbbbbbbbbbbbbbbbbbbbbbbb: C): D => {
            \\        d;
            \\    };
            \\
            ,
        },
        .{
            .source = "function f() { return (a: A): B => (b: C): D => { d }; }\n",
            .wanted =
            \\function f() {
            \\    return (a: A): B =>
            \\        (b: C): D => {
            \\            d;
            \\        };
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { return (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) => " ++
                "(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb) => { d }; }\n",
            .wanted =
            \\function f() {
            \\    return (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) =>
            \\        (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb) => {
            \\            d;
            \\        };
            \\}
            \\
            ,
        },
        .{
            .source = "x = a || ((a: A): B => (b: C): D => { d });\n",
            .wanted =
            \\x =
            \\    a ||
            \\    ((a: A): B =>
            \\        (b: C): D => {
            \\            d;
            \\        });
            \\
            ,
        },
        .{
            .source = "x = { a: (a: A): B => (b: C): D => { d } };\n",
            .wanted =
            \\x = {
            \\    a:
            \\        (a: A): B =>
            \\        (b: C): D => {
            \\            d;
            \\        },
            \\};
            \\
            ,
        },
        .{
            .source = "x = a ? c : (a: A): B => (b: C): D => { d };\n",
            .wanted =
            \\x = a
            \\    ? c
            \\    : (a: A): B =>
            \\          (b: C): D => {
            \\              d;
            \\          };
            \\
            ,
        },
        .{
            .source = "x = a ? (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) => (bbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbb) => d : c;\n",
            .wanted = "x = a\n" ++
                "    ? (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) => (bbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbb) => d\n" ++
                "    : c;\n",
        },
        .{
            .source = "x = a ? (b: B): B => (c) => dddddddddddddddddddddddddddddd" ++
                "ddddd(eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee, fffffffffffff" ++
                "fff) : c;\n",
            .wanted =
            \\x = a
            \\    ? (b: B): B =>
            \\          (c) =>
            \\              ddddddddddddddddddddddddddddddddddd(
            \\                  eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee,
            \\                  ffffffffffffffff,
            \\              )
            \\    : c;
            \\
            ,
        },
        .{
            .source = "f(a ? (b: B): B => (c) => d : (b: B): B => (c) => d);\n",
            .wanted =
            \\f(
            \\    a
            \\        ? (b: B): B =>
            \\              (c) =>
            \\                  d
            \\        : (b: B): B =>
            \\              (c) =>
            \\                  d,
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "line breaks in an import clause settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "import a /* c */ /* d */, * as b from \"c\";\n",
            .wanted = "import a /* c */ /* d */, * as b from \"c\";\n",
        },
        .{
            .source = "export * as b // c\n/* d */ from \"a\";\n",
            .wanted = "export * as b from /* d */ \"a\"; // c\n",
        },
        .{
            .source = "import * as b // c\n/* d */ from \"a\";\n",
            .wanted = "import * as b from /* d */ \"a\"; // c\n",
        },
        .{
            .source = "import b\n/* c */\nfrom \"a\";\n",
            .wanted = "import b /* c */ from \"a\";\n",
        },
        .{
            .source = "import { b }\n// c\nfrom \"a\";\n",
            .wanted =
            \\import {
            \\    b, // c
            \\} from "a";
            \\
            ,
        },
        .{
            .source = "import {} // c\nfrom \"a\";\n",
            .wanted = "import {} from \"a\"; // c\n",
        },
        .{
            .source = "import { b as d } // c\nfrom \"a\";\n",
            .wanted =
            \\import {
            \\    b as d, // c
            \\} from "a";
            \\
            ,
        },
        .{
            .source = "import b from\n// c\n\"a\";\n",
            .wanted = "import b from \"a\"; // c\n",
        },
        .{
            .source = "export * as b\n// c\nfrom \"a\";\n",
            .wanted = "export * as b from \"a\"; // c\n",
        },
        .{
            .source = "export { a }\n/* c */ from \"a\";\n",
            .wanted = "export { a } from /* c */ \"a\";\n",
        },
        .{
            .source = "export { a as b, // d\n} // c\nfrom \"a\";\n",
            .wanted =
            \\export {
            \\    a as b, // d // c
            \\} from "a";
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "line breaks inside grouping parentheses settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const x = a.b ?? ((c = \"abcdefghijklmnopqrstuvwxyzabcdefg" ++
                "hijklmnopqrstuvwxyzabcdef\", d = \"abcdefghijklmnopqrstuvw" ++
                "xyzabcdefghijklmnopqrstuvwxyzabcdef\") => (e) => 0);\n",
            .wanted =
            \\const x =
            \\    a.b ??
            \\    ((
            \\        c = "abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdef",
            \\        d = "abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdef",
            \\    ) =>
            \\        (e) =>
            \\            0);
            \\
            ,
        },
        .{
            .source = "x = a ?? (\n (b, c) => (d) => e\n );\n",
            .wanted = "x = a ?? ((b, c) => (d) => e);\n",
        },
        .{
            .source = "x = (\n function () {}\n )();\n",
            .wanted = "x = (function () {})();\n",
        },
        .{
            .source = "x = (\n {\n a }\n ).b;\n",
            .wanted =
            \\x = {
            \\    a,
            \\}.b;
            \\
            ,
        },
        .{
            .source = "x = a ?? (\n (c = \"abcdefghijklmnopqrstuvwxyzabcdefghijkl" ++
                "mnopqrstuvwxyzabcdef\", d = \"abcdefghijklmnopqrstuvwxyzab" ++
                "cdefghijklmnopqrstuvwxyzabcdef\") => 0\n );\n",
            .wanted =
            \\x =
            \\    a ??
            \\    ((
            \\        c = "abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdef",
            \\        d = "abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdef",
            \\    ) => 0);
            \\
            ,
        },
        .{
            .source = "x = a ?? (\n (b): C => c\n );\n",
            .wanted = "x = a ?? ((b): C => c);\n",
        },
        .{
            .source = "(\n function () { a; }\n )();\n",
            .wanted =
            \\(function () {
            \\    a;
            \\})();
            \\
            ,
        },
        .{
            .source = "x = (new A()\n ).b;\n",
            .wanted = "x = new A().b;\n",
        },
        .{
            .source = "x = (\n new A\n ).b();\n",
            .wanted = "x = new A().b();\n",
        },
        .{
            .source = "x = (\n a[1]\n )[2];\n",
            .wanted = "x = a[1][2];\n",
        },
        .{
            .source = "if (a) { (\n b.c()\n ).d; }\n",
            .wanted =
            \\if (a) {
            \\    b.c().d;
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "line breaks of the source that carry no meaning settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "let a\n: b;\n",
            .wanted = "let a: b;\n",
        },
        .{
            .source = "type A\n<T> = B;\n",
            .wanted = "type A<T> = B;\n",
        },
        .{
            .source = "async function f() { for\nawait (const a of b) {} }\n",
            .wanted =
            \\async function f() {
            \\    for await (const a of b) {
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "export *\nas a from \"c\";\n",
            .wanted = "export * as a from \"c\";\n",
        },
        .{
            .source = "switch (a) { case a\n: b; }\n",
            .wanted =
            \\switch (a) {
            \\    case a:
            \\        b;
            \\}
            \\
            ,
        },
        .{
            .source = "import a =\n require(\"c\");\n",
            .wanted = "import a = require(\"c\");\n",
        },
        .{
            .source = "x +=\n\n b;\n",
            .wanted = "x += b;\n",
        },
        .{
            .source = "let a =\n\n b.c(d),\n c = d;\n",
            .wanted =
            \\let a = b.c(d),
            \\    c = d;
            \\
            ,
        },
        .{
            .source = "x = y =\n\n {\n a };\n",
            .wanted =
            \\x = y = {
            \\    a,
            \\};
            \\
            ,
        },
        .{
            .source = "x.y =\n\n await A(b);\n",
            .wanted = "x.y = await A(b);\n",
        },
        .{
            .source = "for (let a =\n\n b; ;) {}\n",
            .wanted = "for (let a = b; ; ) {}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "spaces around type parameters settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f <T>() {}\n",
            .wanted = "function f<T>() {}\n",
        },
        .{
            .source = "class A <T> {}\n",
            .wanted = "class A<T> {}\n",
        },
        .{
            .source = "interface A <T> {}\n",
            .wanted = "interface A<T> {}\n",
        },
        .{
            .source = "type A <T> = B;\n",
            .wanted = "type A<T> = B;\n",
        },
        .{
            .source = "class A { @ foo a; }\n",
            .wanted =
            \\class A {
            \\    @foo a;
            \\}
            \\
            ,
        },
        .{
            .source = "let a: B <C>;\n",
            .wanted = "let a: B<C>;\n",
        },
        .{
            .source = "new A <T>();\n",
            .wanted = "new A<T>();\n",
        },
        .{
            .source = "x = a !;\n",
            .wanted = "x = a!;\n",
        },
        .{
            .source = "x = class <T> {};\n",
            .wanted = "x = class<T> {};\n",
        },
        .{
            .source = "x = a < b > (c);\n",
            .wanted = "x = a<b>(c);\n",
        },
        .{
            .source = "x = a ! = b;\n",
            .wanted = "x = a! = b;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the operand of a member access that is a conditional settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "bifornCringerMoshedPerplexSawder = askTrovenaBeenaDependsR" ++
                "owans + (glimseGlyphsHazardNoopsTieTie === 0 ? averredBath" ++
                "ersBoxroomBuggyNurl : anodyneCondosMalateOverateRetinol)[A" ++
                "nnularCooeedSplicesWalksWayWay];\n",
            .wanted =
            \\bifornCringerMoshedPerplexSawder =
            \\    askTrovenaBeenaDependsRowans +
            \\    (glimseGlyphsHazardNoopsTieTie === 0
            \\        ? averredBathersBoxroomBuggyNurl
            \\        : anodyneCondosMalateOverateRetinol)[AnnularCooeedSplicesWalksWayWay];
            \\
            ,
        },
        .{
            .source = "x = c + (glimseGlyphsHazardNoopsTieTie === 0 ? averredBath" ++
                "ersBoxroomBuggyNurl : anodyneCondosMalateOverateRetinol)[d" ++
                "d];\n",
            .wanted =
            \\x =
            \\    c +
            \\    (glimseGlyphsHazardNoopsTieTie === 0
            \\        ? averredBathersBoxroomBuggyNurl
            \\        : anodyneCondosMalateOverateRetinol)[dd];
            \\
            ,
        },
        .{
            .source = "x = c + (glimseGlyphsHazardNoopsTieTie === 0 ? averredBath" ++
                "ersBoxroomBuggyNurl : anodyneCondosMalateOverateRetinol).d" ++
                " as T;\n",
            .wanted =
            \\x = (c +
            \\    (glimseGlyphsHazardNoopsTieTie === 0
            \\        ? averredBathersBoxroomBuggyNurl
            \\        : anodyneCondosMalateOverateRetinol
            \\    ).d) as T;
            \\
            ,
        },
        .{
            .source = "x = typeof (glimseGlyphsHazardNoopsTieTie === 0 ? averredB" ++
                "athersBoxroomBuggyNurl : anodyneCondosMalateOverateRetinol" ++
                ") as T;\n",
            .wanted =
            \\x = typeof (glimseGlyphsHazardNoopsTieTie === 0
            \\    ? averredBathersBoxroomBuggyNurl
            \\    : anodyneCondosMalateOverateRetinol) as T;
            \\
            ,
        },
        .{
            .source = "x = typeof (glimseGlyphsHazardNoopsTieTie === 0 ? averredB" ++
                "athersBoxroomBuggyNurl : anodyneCondosMalateOverateRetinol" ++
                ").d! + c;\n",
            .wanted =
            \\x =
            \\    typeof (
            \\        glimseGlyphsHazardNoopsTieTie === 0
            \\            ? averredBathersBoxroomBuggyNurl
            \\            : anodyneCondosMalateOverateRetinol
            \\    ).d! + c;
            \\
            ,
        },
        .{
            .source = "x = !(glimseGlyphsHazardNoopsTieTie === 0 ? averredBathers" ++
                "BoxroomBuggyNurl : anodyneCondosMalateOverateRetinol).d! &" ++
                "& c;\n",
            .wanted =
            \\x =
            \\    !(
            \\        glimseGlyphsHazardNoopsTieTie === 0
            \\            ? averredBathersBoxroomBuggyNurl
            \\            : anodyneCondosMalateOverateRetinol
            \\    ).d! && c;
            \\
            ,
        },
        .{
            .source = "x = delete (glimseGlyphsHazardNoopsTieTie === 0 ? averredB" ++
                "athersBoxroomBuggyNurl : anodyneCondosMalateOverateRetinol" ++
                ").d! ? a : b;\n",
            .wanted =
            \\x = delete (
            \\    glimseGlyphsHazardNoopsTieTie === 0
            \\        ? averredBathersBoxroomBuggyNurl
            \\        : anodyneCondosMalateOverateRetinol
            \\).d!
            \\    ? a
            \\    : b;
            \\
            ,
        },
        .{
            .source = "x = new (glimseGlyphsHazardNoopsTieTie === 0 ? averredBath" ++
                "ersBoxroomBuggyNurl : anodyneCondosMalateOverateRetinol) s" ++
                "atisfies T;\n",
            .wanted =
            \\x = new (glimseGlyphsHazardNoopsTieTie === 0
            \\    ? averredBathersBoxroomBuggyNurl
            \\    : anodyneCondosMalateOverateRetinol)() satisfies T;
            \\
            ,
        },
        .{
            .source = "x = new (glimseGlyphsHazardNoopsTieTie === 0 ? averredBath" ++
                "ersBoxroomBuggyNurl : anodyneCondosMalateOverateRetinol)(a" ++
                ").b\n",
            .wanted =
            \\x = new (glimseGlyphsHazardNoopsTieTie === 0
            \\    ? averredBathersBoxroomBuggyNurl
            \\    : anodyneCondosMalateOverateRetinol)(a).b;
            \\
            ,
        },
        .{
            .source = "x = typeof new (glimseGlyphsHazardNoopsTieTie === 0 ? aver" ++
                "redBathersBoxroomBuggyNurl : anodyneCondosMalateOverateRet" ++
                "inol)(a).b\n",
            .wanted =
            \\x = typeof new (glimseGlyphsHazardNoopsTieTie === 0
            \\    ? averredBathersBoxroomBuggyNurl
            \\    : anodyneCondosMalateOverateRetinol)(a).b;
            \\
            ,
        },
        .{
            .source = "function *f() { yield new (glimseGlyphsHazardNoopsTieTie =" ++
                "== 0 ? averredBathersBoxroomBuggyNurl : anodyneCondosMalat" ++
                "eOverateRetinol)(a).b }\n",
            .wanted =
            \\function* f() {
            \\    yield new (glimseGlyphsHazardNoopsTieTie === 0
            \\        ? averredBathersBoxroomBuggyNurl
            \\        : anodyneCondosMalateOverateRetinol)(a).b;
            \\}
            \\
            ,
        },
        .{
            .source = "x = c + (glimseGlyphsHazardNoopsTieTie === 0 ? averredBath" ++
                "ersBoxroomBuggyNurl : anodyneCondosMalateOverateRetinol)!;" ++
                "\n",
            .wanted =
            \\x =
            \\    c +
            \\    (glimseGlyphsHazardNoopsTieTie === 0
            \\        ? averredBathersBoxroomBuggyNurl
            \\        : anodyneCondosMalateOverateRetinol)!;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the operand of a relational operator settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "void 0 in d;\n",
            .wanted = "(void 0) in d;\n",
        },
        .{
            .source = "void 0 instanceof d;\n",
            .wanted = "(void 0) instanceof d;\n",
        },
        .{
            .source = "!a in b;\n",
            .wanted = "(!a) in b;\n",
        },
        .{
            .source = "-a in b;\n",
            .wanted = "(-a) in b;\n",
        },
        .{
            .source = "x = !a in b && c;\n",
            .wanted = "x = (!a) in b && c;\n",
        },
        .{
            .source = "if (!a in b) {}\n",
            .wanted =
            \\if ((!a) in b) {
            \\}
            \\
            ,
        },
        .{
            .source = "a in !b;\n",
            .wanted = "a in (!b);\n",
        },
        .{
            .source = "a in typeof b;\n",
            .wanted = "a in (typeof b);\n",
        },
        .{
            .source = "- -a;\n",
            .wanted = "-(-a);\n",
        },
        .{
            .source = "- - -a;\n",
            .wanted = "-(-(-a));\n",
        },
        .{
            .source = "+ +a;\n",
            .wanted = "+(+a);\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the return type of an arrow in a header settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "{{{{{{ x = function (node): node is Required<ITreeItemmmmm" ++
                "mmmmmmmmmmmmmmmmmmmmmm & { children: ITreeItem[] }> {} }}}" ++
                "}}}\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            {
            \\                {
            \\                    {
            \\                        x = function (node): node is Required<
            \\                            ITreeItemmmmmmmmmmmmmmmmmmmmmmmmmmm & {
            \\                                children: ITreeItem[];
            \\                            }
            \\                        > {};
            \\                    }
            \\                }
            \\            }
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{{{{{ x = function (node): Required<ITreeItemmmmmmmmmmmmm" ++
                "mmmmmmmmmmmmmmmmmmmm & { children: ITreeItem[] }> {} }}}}}" ++
                "}\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            {
            \\                {
            \\                    {
            \\                        x = function (node): Required<
            \\                            ITreeItemmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmm & {
            \\                                children: ITreeItem[];
            \\                            }
            \\                        > {};
            \\                    }
            \\                }
            \\            }
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{{{{ if (nodes?.every((node): node is Required<ITreeItem " ++
                "& { children: ITreeItem[] }> => !!node.children)) {} }}}}}" ++
                "\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            {
            \\                {
            \\                    if (
            \\                        nodes?.every(
            \\                            (
            \\                                node,
            \\                            ): node is Required<
            \\                                ITreeItem & { children: ITreeItem[] }
            \\                            > => !!node.children,
            \\                        )
            \\                    ) {
            \\                    }
            \\                }
            \\            }
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{{{{ if (nodes.every((node): node is Required<ITreeItem &" ++
                " { children: ITreeItem[] }> => !!node.children)) {} }}}}}" ++
                "\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            {
            \\                {
            \\                    if (
            \\                        nodes.every(
            \\                            (
            \\                                node,
            \\                            ): node is Required<
            \\                                ITreeItem & { children: ITreeItem[] }
            \\                            > => !!node.children,
            \\                        )
            \\                    ) {
            \\                    }
            \\                }
            \\            }
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{{{{ if (nodes && nodes.every((node): node is Required<IT" ++
                "reeItem & { children: ITreeItem[] }> => !!node.children)) " ++
                "{} }}}}}\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            {
            \\                {
            \\                    if (
            \\                        nodes &&
            \\                        nodes.every(
            \\                            (
            \\                                node,
            \\                            ): node is Required<
            \\                                ITreeItem & { children: ITreeItem[] }
            \\                            > => !!node.children,
            \\                        )
            \\                    ) {
            \\                    }
            \\                }
            \\            }
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{{{ if (nodes || b.c(nodes.every((node): node is Required" ++
                "<ITreeItem & { children: ITreeItem[] }> => !!node.children" ++
                "))) {} }}}}\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            {
            \\                if (
            \\                    nodes ||
            \\                    b.c(
            \\                        nodes.every(
            \\                            (
            \\                                node,
            \\                            ): node is Required<
            \\                                ITreeItem & { children: ITreeItem[] }
            \\                            > => !!node.children,
            \\                        ),
            \\                    )
            \\                ) {
            \\                }
            \\            }
            \\        }
            \\    }
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the width of a cast to a union settles in one pass" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "let x; x = rawTokenPrices.defaultttttttttttttttttttttttt s" ++
                "atisfies unknownnnnnnnnnnnnnnnnn | Rec<a> | undef;\n",
            .wanted =
            \\let x;
            \\x = rawTokenPrices.defaultttttttttttttttttttttttt satisfies
            \\    | unknownnnnnnnnnnnnnnnnn
            \\    | Rec<a>
            \\    | undef;
            \\
            ,
        },
        .{
            .source = "const defaultTierrrrrrrrrrrrr = rawTokenPrices.defaulf sat" ++
                "isfies Reco<string_un, know> | undefineddd;\n",
            .wanted =
            \\const defaultTierrrrrrrrrrrrr = rawTokenPrices.defaulf satisfies
            \\    | Reco<string_un, know>
            \\    | undefineddd;
            \\
            ,
        },
        .{
            .source = "const a = { dddddddddddddddddddddddddddddddddddddddd: 1, e" ++
                "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee: 2 } as A | B;\n",
            .wanted =
            \\const a = {
            \\    dddddddddddddddddddddddddddddddddddddddd: 1,
            \\    eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee: 2,
            \\} as A | B;
            \\
            ,
        },
        .{
            .source = "const enableFileLinks = this._configurationService.getValu" ++
                "e<ITerminalConfiguration>(TERMINAL_CONFIG_SECTION).enableF" ++
                "ileLinks as A[\"enableFileLinks\"] | B;\n",
            .wanted =
            \\const enableFileLinks = this._configurationService.getValue<ITerminalConfiguration>(
            \\    TERMINAL_CONFIG_SECTION,
            \\).enableFileLinks as A["enableFileLinks"] | B;
            \\
            ,
        },
        .{
            .source = "const enableFileLinks = _configurationService(ITerminalCon" ++
                "figurationaa, TERMINAL_CONFIG_SECTIONNNNNN).enableFileLink" ++
                "s as A[\"a\"] | B;\n",
            .wanted =
            \\const enableFileLinks = _configurationService(
            \\    ITerminalConfigurationaa,
            \\    TERMINAL_CONFIG_SECTIONNNNNN,
            \\).enableFileLinks as A["a"] | B;
            \\
            ,
        },
        .{
            .source = "const enableFileLinks = [\n a, bbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbb, cccccccccccccccccccccccccccccccc] as A | B;\n",
            .wanted =
            \\const enableFileLinks = [
            \\    a,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    cccccccccccccccccccccccccccccccc,
            \\] as A | B;
            \\
            ,
        },
        .{
            .source = "const enableFileLinks = _configurationService(ITerminalCon" ++
                "figurationaa, TERMINAL_CONFIG_SECTIONNNNNN).enableFileLink" ++
                "s as A[a] | B;\n",
            .wanted =
            \\const enableFileLinks = _configurationService(
            \\    ITerminalConfigurationaa,
            \\    TERMINAL_CONFIG_SECTIONNNNNN,
            \\).enableFileLinks as A[a] | B;
            \\
            ,
        },
        .{
            .source = "const enableFileLinks = _configurationService(ITerminalCon" ++
                "figurationaa, TERMINAL_CONFIG_SECTIONNNNNN).enableFileLink" ++
                "s as B | A[a];\n",
            .wanted =
            \\const enableFileLinks = _configurationService(
            \\    ITerminalConfigurationaa,
            \\    TERMINAL_CONFIG_SECTIONNNNNN,
            \\).enableFileLinks as B | A[a];
            \\
            ,
        },
        .{
            .source = "const enableFileLinks = _configurationService(ITerminalCon" ++
                "figurationaa, TERMINAL_CONFIG_SECTIONNNNNN).enableFileLink" ++
                "s as B | A[];\n",
            .wanted =
            \\const enableFileLinks = _configurationService(
            \\    ITerminalConfigurationaa,
            \\    TERMINAL_CONFIG_SECTIONNNNNN,
            \\).enableFileLinks as B | A[];
            \\
            ,
        },
        .{
            .source = "const enableFileLinks = _configurationService(ITerminalCon" ++
                "figurationaa, TERMINAL_CONFIG_SECTIONNNNNN).enableFileLink" ++
                "s as B | [A];\n",
            .wanted =
            \\const enableFileLinks = _configurationService(
            \\    ITerminalConfigurationaa,
            \\    TERMINAL_CONFIG_SECTIONNNNNN,
            \\).enableFileLinks as B | [A];
            \\
            ,
        },
        .{
            .source = "const enableFileLinks = _configurationService(ITerminalCon" ++
                "figurationaa, TERMINAL_CONFIG_SECTIONNNNNN).enableFileLink" ++
                "s as B | (() => A);\n",
            .wanted =
            \\const enableFileLinks = _configurationService(
            \\    ITerminalConfigurationaa,
            \\    TERMINAL_CONFIG_SECTIONNNNNN,
            \\).enableFileLinks as B | (() => A);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a long run of functions with a union as the return type formats in linear time" {
    const separator = "\n";

    try expect_linear_runs(Held, &.{
        .{
            .around = .{ "", "" },
            .count = 3000,
            .item = .{ "function f", "(): {} | null {}" },
            .separator = separator,
        },
        .{
            .around = .{ "", "" },
            .count = 3000,
            .item = .{ "function f", "(): { a } | A {}" },
            .separator = separator,
        },
    });
}

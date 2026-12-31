const std = @import("std");
const expect_javascript = @import("javascript_test.zig").expect_formatted;
const expect_tsx = @import("typescript_test.zig").expect_formatted_tsx;
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "a comment beside an ampersand or a bar in a nested type" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A = [B /* c */ & C]\n",
            .wanted = "type A = [B /* c */ & C];\n",
        },
        .{
            .source = "type A = [B\n/* c */ & C]\n",
            .wanted = "type A = [B & /* c */ C];\n",
        },
        .{
            .source = "type A = [B\n/* c */\n& C]\n",
            .wanted =
            \\type A = [
            \\    B &
            \\        /* c */
            \\        C,
            \\];
            \\
            ,
        },
        .{
            .source = "type A = [\n/* c */ & B\n& C]\n",
            .wanted = "type A = [/* c */ B & C];\n",
        },
        .{
            .source = "type A = [B & /* c */ C]\n",
            .wanted = "type A = [B & /* c */ C];\n",
        },
        .{
            .source = "type A = [B\n/* c */ & C\n/* d */ & D]\n",
            .wanted = "type A = [B & /* c */ C & /* d */ D];\n",
        },
        .{
            .source = "type A = X<B /* c */ & C>\n",
            .wanted = "type A = X<B /* c */ & C>;\n",
        },
        .{
            .source = "type A = X<B\n/* c */ & C>\n",
            .wanted = "type A = X<B & /* c */ C>;\n",
        },
        .{
            .source = "type A = X<B\n/* c */\n& C>\n",
            .wanted =
            \\type A = X<
            \\    B &
            \\        /* c */
            \\        C
            \\>;
            \\
            ,
        },
        .{
            .source = "type A = X<\n/* c */ & B\n& C>\n",
            .wanted = "type A = X</* c */ B & C>;\n",
        },
        .{
            .source = "type A = X<B & /* c */ C>\n",
            .wanted = "type A = X<B & /* c */ C>;\n",
        },
        .{
            .source = "type A = X<B\n/* c */ & C\n/* d */ & D>\n",
            .wanted = "type A = X<B & /* c */ C & /* d */ D>;\n",
        },
        .{
            .source = "type A = [k: \n/* c */ & B\n& C]\n",
            .wanted = "type A = [k: /* c */ B & C];\n",
        },
        .{
            .source = "type A = (a: B /* c */ & C) => b\n",
            .wanted = "type A = (a: B /* c */ & C) => b;\n",
        },
        .{
            .source = "type A = (a: B\n/* c */ & C) => b\n",
            .wanted = "type A = (a: B & /* c */ C) => b;\n",
        },
        .{
            .source = "type A = (a: B\n/* c */\n& C) => b\n",
            .wanted =
            \\type A = (
            \\    a: B &
            \\        /* c */
            \\        C,
            \\) => b;
            \\
            ,
        },
        .{
            .source = "type A = (a: \n/* c */ & B\n& C) => b\n",
            .wanted = "type A = (a: /* c */ B & C) => b;\n",
        },
        .{
            .source = "type A = (a: B & /* c */ C) => b\n",
            .wanted = "type A = (a: B & /* c */ C) => b;\n",
        },
        .{
            .source = "type A = (a: B\n/* c */ & C\n/* d */ & D) => b\n",
            .wanted = "type A = (a: B & /* c */ C & /* d */ D) => b;\n",
        },
        .{
            .source = "type A = [B /* c */ | C]\n",
            .wanted = "type A = [B /* c */ | C];\n",
        },
        .{
            .source = "type A = [B\n/* c */ | C]\n",
            .wanted =
            \\type A = [
            \\    | B
            \\    /* c */
            \\    | C,
            \\];
            \\
            ,
        },
        .{
            .source = "type A = [B\n/* c */\n| C]\n",
            .wanted =
            \\type A = [
            \\    | B
            \\    /* c */
            \\    | C,
            \\];
            \\
            ,
        },
        .{
            .source = "type A = [\n/* c */ | B\n| C]\n",
            .wanted = "type A = [/* c */ B | C];\n",
        },
        .{
            .source = "type A = [B | /* c */ C]\n",
            .wanted = "type A = [B | /* c */ C];\n",
        },
        .{
            .source = "type A = [B\n/* c */ | C\n/* d */ | D]\n",
            .wanted =
            \\type A = [
            \\    | B
            \\    /* c */
            \\    | C
            \\    /* d */
            \\    | D,
            \\];
            \\
            ,
        },
        .{
            .source = "type A = X<B\n/* c */\n| C>\n",
            .wanted =
            \\type A = X<
            \\    | B
            \\    /* c */
            \\    | C
            \\>;
            \\
            ,
        },
        .{
            .source = "type A = X<\n/* c */ | B\n| C>\n",
            .wanted = "type A = X</* c */ B | C>;\n",
        },
        .{
            .source = "type A = [k: \n/* c */ | B\n| C]\n",
            .wanted = "type A = [k: /* c */ B | C];\n",
        },
        .{
            .source = "type A = (a: B\n/* c */ | C\n/* d */ | D) => b\n",
            .wanted =
            \\type A = (
            \\    a:
            \\        | B
            \\        /* c */
            \\        | C
            \\        /* d */
            \\        | D,
            \\) => b;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment between type parameters and parameters" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A = { f: <T> // c\n(a, b) => c };\n",
            .wanted =
            \\type A = {
            \\    f: <T>(
            \\        // c
            \\        a,
            \\        b,
            \\    ) => c;
            \\};
            \\
            ,
        },
        .{
            .source = "f(<T>\n/* c */\n(a, b) => c);\n",
            .wanted = "f(<T> /* c */(a, b) => c);\n",
        },
        .{
            .source = "f(<T> /* c */ (a, b) => c);\n",
            .wanted = "f(<T> /* c */(a, b) => c);\n",
        },
        .{
            .source = "f(<T> // c\n(a, b) => c);\n",
            .wanted =
            \\f(
            \\    <T>// c
            \\    (
            \\        a,
            \\        b,
            \\    ) => c,
            \\);
            \\
            ,
        },
        .{
            .source = "f(<T>\n// c\n(a, b) => c);\n",
            .wanted =
            \\f(
            \\    <T>// c
            \\    (
            \\        a,
            \\        b,
            \\    ) => c,
            \\);
            \\
            ,
        },
        .{
            .source = "const x = <T>\n/* c */\n(a, b) => c;\n",
            .wanted = "const x = <T> /* c */(a, b) => c;\n",
        },
        .{
            .source = "const x = <T> /* c */ (a, b) => c;\n",
            .wanted = "const x = <T> /* c */(a, b) => c;\n",
        },
        .{
            .source = "const x = <T> // c\n(a, b) => c;\n",
            .wanted =
            \\const x = <T>// c
            \\(
            \\    a,
            \\    b,
            \\) => c;
            \\
            ,
        },
        .{
            .source = "const x = <T>\n// c\n(a, b) => c;\n",
            .wanted =
            \\const x = <T>// c
            \\(
            \\    a,
            \\    b,
            \\) => c;
            \\
            ,
        },
        .{
            .source = "class A { a<T>\n/* c */\n(a, b) {} }\n",
            .wanted =
            \\class A {
            \\    a<T> /* c */(a, b) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { a<T> /* c */ (a, b) {} }\n",
            .wanted =
            \\class A {
            \\    a<T> /* c */(a, b) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { a<T> // c\n(a, b) {} }\n",
            .wanted =
            \\class A {
            \\    a<T>(a, b) {} // c
            \\}
            \\
            ,
        },
        .{
            .source = "class A { a<T>\n// c\n(a, b) {} }\n",
            .wanted =
            \\class A {
            \\    a<T>(a, b) {} // c
            \\}
            \\
            ,
        },
        .{
            .source = "function f<T>\n/* c */\n(a, b) {}\n",
            .wanted = "function f<T> /* c */(a, b) {}\n",
        },
        .{
            .source = "function f<T> /* c */ (a, b) {}\n",
            .wanted = "function f<T> /* c */(a, b) {}\n",
        },
        .{
            .source = "function f<T> // c\n(a, b) {}\n",
            .wanted = "function f<T>(a, b) {} // c\n",
        },
        .{
            .source = "function f<T>\n// c\n(a, b) {}\n",
            .wanted = "function f<T>(a, b) {} // c\n",
        },
        .{
            .source = "type A = <T>\n/* c */\n(a, b) => c;\n",
            .wanted = "type A = <T> /* c */(a, b) => c;\n",
        },
        .{
            .source = "interface A { <T>\n/* c */\n(a, b): c }\n",
            .wanted =
            \\interface A {
            \\    <T> /* c */(a, b): c;
            \\}
            \\
            ,
        },
        .{
            .source = "interface A { <T> /* c */ (a, b): c }\n",
            .wanted =
            \\interface A {
            \\    <T> /* c */(a, b): c;
            \\}
            \\
            ,
        },
        .{
            .source = "interface A { <T> // c\n(a, b): c }\n",
            .wanted =
            \\interface A {
            \\    <T>(
            \\        // c
            \\        a,
            \\        b,
            \\    ): c;
            \\}
            \\
            ,
        },
        .{
            .source = "interface A { <T>\n// c\n(a, b): c }\n",
            .wanted =
            \\interface A {
            \\    <T>(
            \\        // c
            \\        a,
            \\        b,
            \\    ): c;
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

test "a trailing comma of type parameters in front of a comment" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <T,>/* c */(a, b) => c;\n",
            .wanted = "x = <T,> /* c */(a, b) => c;\n",
        },
        .{
            .source = "x = <T,>// c\n(a, b) => c;\n",
            .wanted =
            \\x = <T,>// c
            \\(
            \\    a,
            \\    b,
            \\) => c;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_tsx(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "type parameters of an unnamed function keep a space in front in TypeScript" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = function<T>(a) {};\n",
            .wanted = "x = function <T>(a) {};\n",
        },
        .{
            .source = "export default function<T>(a: T) {}\n",
            .wanted = "export default function <T>(a: T) {}\n",
        },
        .{
            .source = "x = function<T> // c\n(a, b) {};\n",
            .wanted = "x = function <T>(a, b) {}; // c\n",
        },
        .{
            .source = "type A = new<T>(a: T) => b;\n",
            .wanted = "type A = new <T>(a: T) => b;\n",
        },
        .{
            .source = "interface A { new<T>(a: T): b }\n",
            .wanted =
            \\interface A {
            \\    new <T>(a: T): b;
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

test "type parameters of an unnamed function keep a space in front in JavaScript" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = function(a) {};\n",
            .wanted = "x = function (a) {};\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment behind the type of an assertion" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <T>\n/* c */\n(a, b);\n",
            .wanted = "x = <T /* c */>(a, b);\n",
        },
        .{
            .source = "x = <T> /* c */ (a, b);\n",
            .wanted = "x = <T>/* c */ (a, b);\n",
        },
        .{
            .source = "x = <T> // c\n(a, b);\n",
            .wanted =
            \\x = <
            \\    T // c
            \\>(a, b);
            \\
            ,
        },
        .{
            .source = "x = <T>\n/* c */\n(a);\n",
            .wanted = "x = <T /* c */>a;\n",
        },
        .{
            .source = "x = <T>\n/* c */\na;\n",
            .wanted = "x = <T /* c */>a;\n",
        },
        .{
            .source = "x = <any>(\n    /* todo remove when microsoft/vscode-langu" ++
                "ageserver-node#700 fixed */ runSafe(\n        runtime,\n  " ++
                "  )\n);\n",
            .wanted =
            \\x = <any>(
            \\    /* todo remove when microsoft/vscode-languageserver-node#700 fixed */ runSafe(
            \\        runtime,
            \\    )
            \\);
            \\
            ,
        },
        .{
            .source = "x = <any>(\n    /* c */ a);\n",
            .wanted = "x = <any>/* c */ a;\n",
        },
        .{
            .source = "x = <any>(\n/* c */\nf(a));\n",
            .wanted = "x = <any /* c */>f(a);\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment in an index signature" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A = { [k: // b\nB | C]: d };\n",
            .wanted =
            \\type A = {
            \\    [
            \\        k: // b
            \\        B | C
            \\    ]: d;
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { [k: // b\nB]: d };\n",
            .wanted =
            \\type A = {
            \\    [
            \\        k: // b
            \\        B
            \\    ]: d;
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { [k: /* b */ B]: d };\n",
            .wanted = "type A = { [k: /* b */ B]: d };\n",
        },
        .{
            .source = "type A = { [k // b\n: B]: d };\n",
            .wanted =
            \\type A = {
            \\    [
            \\        k: B // b
            \\    ]: d;
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { [k: B // b\n]: d };\n",
            .wanted =
            \\type A = {
            \\    [
            \\        k: B // b
            \\    ]: d;
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { [k: // b\nB]: d // e\n };\n",
            .wanted =
            \\type A = {
            \\    [
            \\        k: // b
            \\        B
            \\    ]: d; // e
            \\};
            \\
            ,
        },
        .{
            .source = "interface A { [k: // b\nB | C]: d; b: c }\n",
            .wanted =
            \\interface A {
            \\    [
            \\        k: // b
            \\        B | C
            \\    ]: d;
            \\    b: c;
            \\}
            \\
            ,
        },
        .{
            .source = "interface A { [k: // b\nB]: d; b: c }\n",
            .wanted =
            \\interface A {
            \\    [
            \\        k: // b
            \\        B
            \\    ]: d;
            \\    b: c;
            \\}
            \\
            ,
        },
        .{
            .source = "interface A { [k: /* b */ B]: d; b: c }\n",
            .wanted =
            \\interface A {
            \\    [k: /* b */ B]: d;
            \\    b: c;
            \\}
            \\
            ,
        },
        .{
            .source = "interface A { [k // b\n: B]: d; b: c }\n",
            .wanted =
            \\interface A {
            \\    [
            \\        k: B // b
            \\    ]: d;
            \\    b: c;
            \\}
            \\
            ,
        },
        .{
            .source = "interface A { [k: B // b\n]: d; b: c }\n",
            .wanted =
            \\interface A {
            \\    [
            \\        k: B // b
            \\    ]: d;
            \\    b: c;
            \\}
            \\
            ,
        },
        .{
            .source = "interface A { [k: // b\nB]: d // e\n; b: c }\n",
            .wanted =
            \\interface A {
            \\    [
            \\        k: // b
            \\        B
            \\    ]: d; // e
            \\    b: c;
            \\}
            \\
            ,
        },
        .{
            .source = "class A { [k: // b\nB | C]: d; }\n",
            .wanted =
            \\class A {
            \\    [k: // b
            \\    B | C]: d;
            \\}
            \\
            ,
        },
        .{
            .source = "class A { [k: // b\nB]: d; }\n",
            .wanted =
            \\class A {
            \\    [k: // b
            \\    B]: d;
            \\}
            \\
            ,
        },
        .{
            .source = "class A { [k: /* b */ B]: d; }\n",
            .wanted =
            \\class A {
            \\    [k: /* b */ B]: d;
            \\}
            \\
            ,
        },
        .{
            .source = "class A { [k // b\n: B]: d; }\n",
            .wanted =
            \\class A {
            \\    [k: B]: d; // b
            \\}
            \\
            ,
        },
        .{
            .source = "class A { [k: B // b\n]: d; }\n",
            .wanted =
            \\class A {
            \\    [k: B]: d; // b
            \\}
            \\
            ,
        },
        .{
            .source = "class A { [k: // b\nB]: d // e\n; }\n",
            .wanted =
            \\class A {
            \\    [k: // b
            \\    B]: d; // e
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

test "an index signature past the width" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A = { [kkkkkkkkkkkkkkkkkkkkkkkkkkk: Aaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaa | LLLLLLLLLLLLLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLL]: d };\n",
            .wanted =
            \\type A = {
            \\    [
            \\        kkkkkkkkkkkkkkkkkkkkkkkkkkk:
            \\            | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\            | LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL
            \\    ]: d;
            \\};
            \\
            ,
        },
        .{
            .source = "interface A { [kkkkkkkkkkkkkkkkkkkkkkkkkkk: Aaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | LLLLLLLLLLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLL]: d }\n",
            .wanted =
            \\interface A {
            \\    [
            \\        kkkkkkkkkkkkkkkkkkkkkkkkkkk:
            \\            | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\            | LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL
            \\    ]: d;
            \\}
            \\
            ,
        },
        .{
            .source = "class A { [kkkkkkkkkkkkkkkkkkkkkkkkkkk: Aaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaa | LLLLLLLLLLLLLLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLL]: d; }\n",
            .wanted =
            \\class A {
            \\    [kkkkkkkkkkkkkkkkkkkkkkkkkkk:
            \\        | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\        | LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL]: d;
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

test "a comment behind the colon of a labeled tuple member" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A = [k: // b\nB | C];\n",
            .wanted =
            \\type A = [
            \\    k: B | C, // b
            \\];
            \\
            ,
        },
        .{
            .source = "type A = [k: // b\nB];\n",
            .wanted =
            \\type A = [
            \\    k: B, // b
            \\];
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "comments on both sides of a comma" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "f(a\n// c\n, /* d */ b);\n",
            .wanted =
            \\f(
            \\    a,
            \\    // c
            \\    /* d */ b,
            \\);
            \\
            ,
        },
        .{
            .source = "f(a\n// c\n, /* d */ b, e);\n",
            .wanted =
            \\f(
            \\    a,
            \\    // c
            \\    /* d */ b,
            \\    e,
            \\);
            \\
            ,
        },
        .{
            .source = "x = [a\n// c\n, /* d */ b];\n",
            .wanted =
            \\x = [
            \\    a,
            \\    // c
            \\    /* d */ b,
            \\];
            \\
            ,
        },
        .{
            .source = "x = {a\n// c\n, /* d */ b};\n",
            .wanted =
            \\x = {
            \\    a,
            \\    // c
            \\    /* d */ b,
            \\};
            \\
            ,
        },
        .{
            .source = "f(a // c\n, /* d */ b);\n",
            .wanted =
            \\f(
            \\    a, // c
            \\    /* d */ b,
            \\);
            \\
            ,
        },
        .{
            .source = "function f(a\n// c\n, /* d */ b) {}\n",
            .wanted =
            \\function f(
            \\    a,
            \\    // c
            \\    /* d */ b,
            \\) {}
            \\
            ,
        },
        .{
            .source = "new F(a\n// c\n, /* d */ b);\n",
            .wanted =
            \\new F(
            \\    a,
            \\    // c
            \\    /* d */ b,
            \\);
            \\
            ,
        },
        .{
            .source = "f(a /* c */, /* d */ b);\n",
            .wanted = "f(a /* c */, /* d */ b);\n",
        },
        .{
            .source = "f(a\n, /* d */ b);\n",
            .wanted = "f(a, /* d */ b);\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "comments in front of the only parameter" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = (// c\n/* d */ a) => b;\n",
            .wanted =
            \\x = (
            \\    // c
            \\    /* d */ a,
            \\) => b;
            \\
            ,
        },
        .{
            .source = "x = (// c\n/* d */ a, e) => b;\n",
            .wanted =
            \\x = (
            \\    // c
            \\    /* d */ a,
            \\    e,
            \\) => b;
            \\
            ,
        },
        .{
            .source = "x = (\n// c\n/* d */ a) => b;\n",
            .wanted =
            \\x = (
            \\    // c
            \\    /* d */ a,
            \\) => b;
            \\
            ,
        },
        .{
            .source = "x = (// c\n// d\na) => b;\n",
            .wanted =
            \\x = (
            \\    // c
            \\    // d
            \\    a,
            \\) => b;
            \\
            ,
        },
        .{
            .source = "x = (/* c */ /* d */ a) => b;\n",
            .wanted = "x = (/* c */ /* d */ a) => b;\n",
        },
        .{
            .source = "function f(// c\n/* d */ a) {}\n",
            .wanted =
            \\function f(
            \\    // c
            \\    /* d */ a,
            \\) {}
            \\
            ,
        },
        .{
            .source = "g((// c\n/* d */ a) => b);\n",
            .wanted =
            \\g(
            \\    (
            \\        // c
            \\        /* d */ a,
            \\    ) => b,
            \\);
            \\
            ,
        },
        .{
            .source = "x = (// c\na) => b;\n",
            .wanted =
            \\x = (
            \\    // c
            \\    a,
            \\) => b;
            \\
            ,
        },
        .{
            .source = "x = async (// c\n/* d */ a) => b;\n",
            .wanted =
            \\x = async (
            \\    // c
            \\    /* d */ a,
            \\) => b;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "comments in front of a member" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "a // c\n/* d */ .b();\n",
            .wanted =
            \\a // c
            \\    /* d */ .b();
            \\
            ,
        },
        .{
            .source = "a // c\n/* d */ .b().e();\n",
            .wanted =
            \\a // c
            \\    /* d */ .b()
            \\    .e();
            \\
            ,
        },
        .{
            .source = "a // c\n/* d */ .b;\n",
            .wanted = "/* d */ a.b; // c\n",
        },
        .{
            .source = "x = a.b() // c\n/* d */ .c().d();\n",
            .wanted =
            \\x = a
            \\    .b() // c
            \\    /* d */ .c()
            \\    .d();
            \\
            ,
        },
        .{
            .source = "a /* d */ .b();\n",
            .wanted = "a /* d */.b();\n",
        },
        .{
            .source = "a // c\n/* d */\n.b();\n",
            .wanted =
            \\a // c
            \\    /* d */
            \\    .b();
            \\
            ,
        },
        .{
            .source = "a // c\n.b;\n",
            .wanted = "a.b; // c\n",
        },
        .{
            .source = "a /* d */ .b;\n",
            .wanted = "a /* d */.b;\n",
        },
        .{
            .source = "a // c\n/* d */\n.b;\n",
            .wanted =
            \\/* d */
            \\a.b; // c
            \\
            ,
        },
        .{
            .source = "a /* d */\n.b;\n",
            .wanted = "a /* d */.b;\n",
        },
        .{
            .source = "a\n/* d */ .b;\n",
            .wanted = "/* d */ a.b;\n",
        },
        .{
            .source = "a // c\n.b.e;\n",
            .wanted = "a.b.e; // c\n",
        },
        .{
            .source = "a.b // c\n/* d */ .e;\n",
            .wanted = "/* d */ a.b.e; // c\n",
        },
        .{
            .source = "a /* d */\n.b();\n",
            .wanted = "a /* d */.b();\n",
        },
        .{
            .source = "a\n/* d */ .b();\n",
            .wanted =
            \\a
            \\    /* d */ .b();
            \\
            ,
        },
        .{
            .source = "a /* d */ .b().e();\n",
            .wanted =
            \\a /* d */.b()
            \\    .e();
            \\
            ,
        },
        .{
            .source = "a /* d */ .b().e().g();\n",
            .wanted =
            \\a /* d */.b()
            \\    .e()
            \\    .g();
            \\
            ,
        },
        .{
            .source = "a.b() /* d */ .e();\n",
            .wanted =
            \\a.b() /* d */
            \\    .e();
            \\
            ,
        },
        .{
            .source = "a\n/* d */ .b().e();\n",
            .wanted =
            \\a
            \\    /* d */ .b()
            \\    .e();
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "comments in import and export clauses" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export * // c\n/* d */ from \"a\";\n",
            .wanted =
            \\export * from // c
            \\/* d */ "a";
            \\
            ,
        },
        .{
            .source = "export * /* d */ from \"a\";\n",
            .wanted = "export * from /* d */ \"a\";\n",
        },
        .{
            .source = "export * // c\n/* d */ as b from \"a\";\n",
            .wanted =
            \\export * // c
            \\/* d */ as b from "a";
            \\
            ,
        },
        .{
            .source = "export * // c\nfrom \"a\";\n",
            .wanted =
            \\export * from // c
            \\"a";
            \\
            ,
        },
        .{
            .source = "import a // c\n/* d */, { b } from \"a\";\n",
            .wanted = "import a, /* d */ { b } from \"a\"; // c\n",
        },
        .{
            .source = "import a // c\n, { b } from \"a\";\n",
            .wanted = "import a, { b } from \"a\"; // c\n",
        },
        .{
            .source = "import a /* d */, { b } from \"a\";\n",
            .wanted = "import a /* d */, { b } from \"a\";\n",
        },
        .{
            .source = "import a, // c\n/* d */ { b } from \"a\";\n",
            .wanted = "import a, /* d */ { b } from \"a\"; // c\n",
        },
        .{
            .source = "import a // c\n/* d */, * as b from \"a\";\n",
            .wanted = "import a, /* d */ * as b from \"a\"; // c\n",
        },
        .{
            .source = "import { a as // c\n/* d */ b } from \"a\";\n",
            .wanted =
            \\import {
            \\    // c
            \\    /* d */ a as b,
            \\} from "a";
            \\
            ,
        },
        .{
            .source = "import { a as // c\nb } from \"a\";\n",
            .wanted =
            \\import {
            \\    // c
            \\    a as b,
            \\} from "a";
            \\
            ,
        },
        .{
            .source = "import { a // c\n/* d */ as b } from \"a\";\n",
            .wanted =
            \\import {
            \\    // c
            \\    /* d */ a as b,
            \\} from "a";
            \\
            ,
        },
        .{
            .source = "import { a as /* d */ b } from \"a\";\n",
            .wanted = "import { a as /* d */ b } from \"a\";\n",
        },
        .{
            .source = "export { a as // c\n/* d */ b } from \"a\";\n",
            .wanted =
            \\export {
            \\    // c
            \\    /* d */ a as b,
            \\} from "a";
            \\
            ,
        },
        .{
            .source = "import {\n      /*\n         c\n       */\n  a,\n  b } fro" ++
                "m \"a\";\n",
            .wanted =
            \\import {
            \\    /*
            \\         c
            \\       */
            \\    a,
            \\    b,
            \\} from "a";
            \\
            ,
        },
        .{
            .source = "import {\n      /**\n         * c\n         */\n  a,\n  b " ++
                "} from \"a\";\n",
            .wanted =
            \\import {
            \\    /**
            \\     * c
            \\     */
            \\    a,
            \\    b,
            \\} from "a";
            \\
            ,
        },
        .{
            .source = "import {\n  a, /*\n         c\n       */\n  b } from \"a\"" ++
                ";\n",
            .wanted =
            \\import {
            \\    a /*
            \\         c
            \\       */,
            \\    b,
            \\} from "a";
            \\
            ,
        },
        .{
            .source = "import { a /*\n   c\n */, b } from \"a\";\n",
            .wanted =
            \\import {
            \\    a /*
            \\   c
            \\ */,
            \\    b,
            \\} from "a";
            \\
            ,
        },
        .{
            .source = "import {\n  a,\n      /**\n         * c\n         */\n  b " ++
                "} from \"a\";\n",
            .wanted =
            \\import {
            \\    a,
            \\    /**
            \\     * c
            \\     */
            \\    b,
            \\} from "a";
            \\
            ,
        },
        .{
            .source = "let a, b;\nexport { a as // c\n/* d */ b1 };\n",
            .wanted =
            \\let a, b;
            \\export {
            \\    // c
            \\    /* d */ a as b1,
            \\};
            \\
            ,
        },
        .{
            .source = "let a, b;\nexport {\n      /**\n         * c\n         */" ++
                "\n  a,\n  b };\n",
            .wanted =
            \\let a, b;
            \\export {
            \\    /**
            \\     * c
            \\     */
            \\    a,
            \\    b,
            \\};
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a sole call argument of type arguments" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const a = foo.bar<X<LLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL>>(b);\n",
            .wanted = "const a = foo.bar<X<LLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL>>(b);\n",
        },
        .{
            .source = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLL>, B>(b);\n",
            .wanted = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLL>, B>(b);\n",
        },
        .{
            .source = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL>>(b);\n",
            .wanted = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL>>(b);\n",
        },
        .{
            .source = "const a = foo.bar<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLL>>(b);\n",
            .wanted = "const a = foo.bar<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLL>>(b);\n",
        },
        .{
            .source = "x = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLL>>(b);\n",
            .wanted = "x = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLL>>(b);\n",
        },
        .{
            .source = "const a = new F<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLL>>(b);\n",
            .wanted = "const a = new F<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLL>>(b);\n",
        },
        .{
            .source = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL>>();\n",
            .wanted = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL>>();\n",
        },
        .{
            .source = "return_(f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLL>>(b));\n",
            .wanted = "return_(f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLL>>(b));\n",
        },
        .{
            .source = "const a = await f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLL>>(b, (c) => { d; });\n",
            .wanted =
            \\const a = await f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL>>(
            \\    b,
            \\    (c) => {
            \\        d;
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "const a = f<X<Y<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLL>>>(b);\n",
            .wanted = "const a = f<X<Y<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLL>>>(b);\n",
        },
        .{
            .source = "const a = f<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLL[]>(b);\n",
            .wanted = "const a = f<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLL[]>(b);\n",
        },
        .{
            .source = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL>, B>(b);\n",
            .wanted = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL>, B>(b);\n",
        },
        .{
            .source = "const a: C = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLL>>(b);\n",
            .wanted = "const a: C = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLL>>(b);\n",
        },
        .{
            .source = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLL>>(b);\n",
            .wanted = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLL>>(b);\n",
        },
        .{
            .source = "x = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL>>(b);\n",
            .wanted = "x = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL>>(b);\n",
        },
        .{
            .source = "const a = new F<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLL>>(b);\n",
            .wanted =
            \\const a = new F<
            \\    X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL>
            \\>(b);
            \\
            ,
        },
        .{
            .source = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLL>>();\n",
            .wanted = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLL>>();\n",
        },
        .{
            .source = "return_(f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLL>>(b));\n",
            .wanted = "return_(f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLL>>(b));\n",
        },
        .{
            .source = "const a = await f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL>>(b, (c) => { d; });\n",
            .wanted =
            \\const a = await f<
            \\    X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL>
            \\>(b, (c) => {
            \\    d;
            \\});
            \\
            ,
        },
        .{
            .source = "const a = f<X<Y<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLL>>>(b);\n",
            .wanted =
            \\const a =
            \\    f<X<Y<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL>>>(b);
            \\
            ,
        },
        .{
            .source = "const a = f<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLL[]>(b);\n",
            .wanted = "const a = f<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLL[]>(b);\n",
        },
        .{
            .source = "const a: C = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLL>>(b);\n",
            .wanted =
            \\const a: C =
            \\    f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL>>(b);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "type arguments in front of a template" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL>>`b`;\n",
            .wanted = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL>>`b`;\n",
        },
        .{
            .source = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLL>>`b`;\n",
            .wanted = "const a = f<X<LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLL>>`b`;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a default of a type parameter that joins types" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f<T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLL>() {}\n",
            .wanted = "function f<T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLL>() {}\n",
        },
        .{
            .source = "function f<T extends LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLL>() {}\n",
            .wanted =
            \\function f<
            \\    T extends LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\>() {}
            \\
            ,
        },
        .{
            .source = "type A<T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLL> = b;\n",
            .wanted = "type A<T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLL> = b;\n",
        },
        .{
            .source = "class A<T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLL> {}\n",
            .wanted = "class A<T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLL> {}\n",
        },
        .{
            .source = "function f<T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLL, U = B>() {}\n",
            .wanted =
            \\function f<
            \\    T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\    U = B,
            \\>() {}
            \\
            ,
        },
        .{
            .source = "function f<T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL | LLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLL>() {}\n",
            .wanted = "function f<T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL | LLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLL>() {}\n",
        },
        .{
            .source = "const f = <T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLL,>() => a;\n",
            .wanted = "const f = <T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLL>() => a;\n",
        },
        .{
            .source = "function f<T extends LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLL = B>(a: T) {}\n",
            .wanted =
            \\function f<
            \\    T extends LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL = B,
            \\>(a: T) {}
            \\
            ,
        },
        .{
            .source = "function f<T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL>() {}\n",
            .wanted =
            \\function f<
            \\    T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\>() {}
            \\
            ,
        },
        .{
            .source = "function f<T extends LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL " ++
                "& LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL>() {}\n",
            .wanted =
            \\function f<
            \\    T extends LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL &
            \\        LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\>() {}
            \\
            ,
        },
        .{
            .source = "type A<T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLL> = b;\n",
            .wanted =
            \\type A<
            \\    T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\> = b;
            \\
            ,
        },
        .{
            .source = "class A<T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLL> {}\n",
            .wanted =
            \\class A<
            \\    T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\> {}
            \\
            ,
        },
        .{
            .source = "function f<T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, U = B>() {}\n",
            .wanted =
            \\function f<
            \\    T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\    U = B,
            \\>() {}
            \\
            ,
        },
        .{
            .source = "function f<T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL | LLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL>() {}\n",
            .wanted =
            \\function f<
            \\    T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL | LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\>() {}
            \\
            ,
        },
        .{
            .source = "const f = <T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,>() => a;\n",
            .wanted =
            \\const f = <
            \\    T = LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL & LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\>() => a;
            \\
            ,
        },
        .{
            .source = "function f<T extends LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL " ++
                "& LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL = B>(a: T) {}\n",
            .wanted =
            \\function f<
            \\    T extends LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL &
            \\        LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL = B,
            \\>(a: T) {}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the test of a statement that is an array or an object" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "if ([LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLL]) {}\n",
            .wanted =
            \\if ([LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL]) {
            \\}
            \\
            ,
        },
        .{
            .source = "if ([LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLL]) {}\n",
            .wanted =
            \\if (
            \\    [LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL]
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "while ([LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, c]) {}\n",
            .wanted =
            \\while (
            \\    [
            \\        LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\        LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\        c,
            \\    ]
            \\) {}
            \\
            ,
        },
        .{
            .source = "if ({ a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, b: LLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL }) {}\n",
            .wanted =
            \\if (
            \\    {
            \\        a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\        b: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\    }
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "switch ([LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL]) {}\n",
            .wanted =
            \\switch (
            \\    [LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL]
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "if ([LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLL].includes(a)) {}\n",
            .wanted =
            \\if (
            \\    [
            \\        LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\        LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\    ].includes(a)
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "if (a) {} else if ([LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL" ++
                "L, LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL]) {}\n",
            .wanted =
            \\if (a) {
            \\} else if (
            \\    [LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL]
            \\) {
            \\}
            \\
            ,
        },
        .{
            .source = "if (c === { a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, b:" ++
                " LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL }) {}\n",
            .wanted =
            \\if (
            \\    c ===
            \\    {
            \\        a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\        b: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\    }
            \\) {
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

test "an object behind an operator" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = c === [LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLL];\n",
            .wanted = "x = c === [LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLL];\n",
        },
        .{
            .source = "x = !{ a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, b: LLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL };\n",
            .wanted =
            \\x = !{
            \\    a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\    b: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\};
            \\
            ,
        },
        .{
            .source = "void { a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, b: LLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL };\n",
            .wanted =
            \\void {
            \\    a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\    b: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\};
            \\
            ,
        },
        .{
            .source = "x = { a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, b: LLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL } === c;\n",
            .wanted =
            \\x =
            \\    {
            \\        a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\        b: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\    } === c;
            \\
            ,
        },
        .{
            .source = "x = c === { a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, b:" ++
                " LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL };\n",
            .wanted =
            \\x =
            \\    c ===
            \\    {
            \\        a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\        b: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\    };
            \\
            ,
        },
        .{
            .source = "x = typeof { a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, b" ++
                ": LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL };\n",
            .wanted =
            \\x = typeof {
            \\    a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\    b: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\};
            \\
            ,
        },
        .{
            .source = "x = ![LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLL, c];\n",
            .wanted =
            \\x = ![
            \\    LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\    LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\    c,
            \\];
            \\
            ,
        },
        .{
            .source = "f(!{ a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, b: LLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL });\n",
            .wanted =
            \\f(
            \\    !{
            \\        a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\        b: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "x = !{\na: 1 };\n",
            .wanted =
            \\x = !{
            \\    a: 1,
            \\};
            \\
            ,
        },
        .{
            .source = "void {\na: 1 };\n",
            .wanted =
            \\void {
            \\    a: 1,
            \\};
            \\
            ,
        },
        .{
            .source = "x = a === {\nb: 1 };\n",
            .wanted =
            \\x =
            \\    a ===
            \\    {
            \\        b: 1,
            \\    };
            \\
            ,
        },
        .{
            .source = "x = {\nb: 1 } === a;\n",
            .wanted =
            \\x =
            \\    {
            \\        b: 1,
            \\    } === a;
            \\
            ,
        },
        .{
            .source = "x = !{ a: function () { b; } };\n",
            .wanted =
            \\x = !{
            \\    a: function () {
            \\        b;
            \\    },
            \\};
            \\
            ,
        },
        .{
            .source = "x = -{ a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, b: LLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL };\n",
            .wanted =
            \\x = -{
            \\    a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\    b: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\};
            \\
            ,
        },
        .{
            .source = "x = c + { a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, b: L" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL };\n",
            .wanted =
            \\x =
            \\    c +
            \\    {
            \\        a: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\        b: LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\    };
            \\
            ,
        },
        .{
            .source = "return_(c === [LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL, LL" ++
                "LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL]);\n",
            .wanted =
            \\return_(
            \\    c ===
            \\        [
            \\            LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\            LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\        ],
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an arrow body in parentheses that starts with an object" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = () => (({ a }).a ? b : c);\n",
            .wanted = "x = () => ({ a }).a ? b : c;\n",
        },
        .{
            .source = "x = () => (({ a }).a);\n",
            .wanted = "x = () => ({ a }).a;\n",
        },
        .{
            .source = "x = () => (({ a }).a && b);\n",
            .wanted = "x = () => ({ a }).a && b;\n",
        },
        .{
            .source = "x = () => (({ a }) ? b : c);\n",
            .wanted = "x = () => ({ a }) ? b : c;\n",
        },
        .{
            .source = "x = () => ({ a } ? b : c);\n",
            .wanted = "x = () => ({ a }) ? b : c;\n",
        },
        .{
            .source = "f(() => (({ a }).a ? b : c));\n",
            .wanted = "f(() => ({ a }).a ? b : c);\n",
        },
        .{
            .source = "x = () => (({ a }).a ? longlonglonglonglonglonglonglonglon" ++
                "glonglonglong : longlonglonglonglonglonglonglonglonglonglo" ++
                "nglong);\n",
            .wanted =
            \\x = () =>
            \\    ({ a }).a
            \\        ? longlonglonglonglonglonglonglonglonglonglonglong
            \\        : longlonglonglonglonglonglonglonglonglonglonglong;
            \\
            ,
        },
        .{
            .source = "x = () => (({ a })[b] ? c : d);\n",
            .wanted = "x = () => ({ a })[b] ? c : d;\n",
        },
        .{
            .source = "x = () => (({ a }).a() ? c : d);\n",
            .wanted = "x = () => ({ a }).a() ? c : d;\n",
        },
        .{
            .source = "x = () => (({ a }) + b ? c : d);\n",
            .wanted = "x = () => ({ a }) + b ? c : d;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment between a label and its block" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "a: // c\n{ x; }\n",
            .wanted =
            \\// c
            \\a: {
            \\    x;
            \\}
            \\
            ,
        },
        .{
            .source = "switch (a) { case b: // c\n{ x; } }\n",
            .wanted =
            \\switch (a) {
            \\    case b: {
            \\        // c
            \\        x;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "switch (a) { default: // c\n{ x; } }\n",
            .wanted =
            \\switch (a) {
            \\    default: {
            \\        // c
            \\        x;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "a: // c\nfor (;;) {}\n",
            .wanted =
            \\// c
            \\a: for (;;) {}
            \\
            ,
        },
        .{
            .source = "a: /* c */ { x; }\n",
            .wanted =
            \\a /* c */: {
            \\    x;
            \\}
            \\
            ,
        },
        .{
            .source = "a:\n// c\n{ x; }\n",
            .wanted =
            \\// c
            \\a: {
            \\    x;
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

test "a hole with an awaited call or a cast" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "y = <a>{await a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaa" ++
                "aaaaaaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddddd" ++
                "dddddddd\" />)}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {
            \\            await a.map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            ))
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={await a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaa" ++
                "aaaaaaaaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddd" ++
                "dddddddddd\" />)} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={
            \\            await a.map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            ))
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{await a.map((b) => <X />)}</a>;\n",
            .wanted = "y = <a>{await a.map((b) => <X />)}</a>;\n",
        },
        .{
            .source = "y = <a b={await a.map((b) => <X />)} />;\n",
            .wanted = "y = <a b={await a.map((b) => <X />)} />;\n",
        },
        .{
            .source = "y = <a>{a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaaaaa" ++
                "aaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddddddddddd" ++
                "dd\" />).length}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {
            \\            a.map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            )).length
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaaa" ++
                "aaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddddddddd" ++
                "dddd\" />).length} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={
            \\            a.map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            )).length
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{a.map((b) => <X />).length}</a>;\n",
            .wanted = "y = <a>{a.map((b) => <X />).length}</a>;\n",
        },
        .{
            .source = "y = <a b={a.map((b) => <X />).length} />;\n",
            .wanted = "y = <a b={a.map((b) => <X />).length} />;\n",
        },
        .{
            .source = "y = <a>{a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaaaaa" ++
                "aaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddddddddddd" ++
                "dd\" />) as any}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {
            \\            a.map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            )) as any
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaaa" ++
                "aaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddddddddd" ++
                "dddd\" />) as any} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={
            \\            a.map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            )) as any
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{a.map((b) => <X />) as any}</a>;\n",
            .wanted = "y = <a>{a.map((b) => <X />) as any}</a>;\n",
        },
        .{
            .source = "y = <a b={a.map((b) => <X />) as any} />;\n",
            .wanted = "y = <a b={a.map((b) => <X />) as any} />;\n",
        },
        .{
            .source = "y = <a>{a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaaaaa" ++
                "aaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddddddddddd" ++
                "dd\" />)!}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {
            \\            a.map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            ))!
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaaa" ++
                "aaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddddddddd" ++
                "dddd\" />)!} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={
            \\            a.map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            ))!
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{a.map((b) => <X />)!}</a>;\n",
            .wanted = "y = <a>{a.map((b) => <X />)!}</a>;\n",
        },
        .{
            .source = "y = <a b={a.map((b) => <X />)!} />;\n",
            .wanted = "y = <a b={a.map((b) => <X />)!} />;\n",
        },
        .{
            .source = "y = <a>{a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaaaaa" ++
                "aaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddddddddddd" ++
                "dd\" />) satisfies any}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {
            \\            a.map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            )) satisfies any
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaaa" ++
                "aaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddddddddd" ++
                "dddd\" />) satisfies any} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={
            \\            a.map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            )) satisfies any
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{a.map((b) => <X />) satisfies any}</a>;\n",
            .wanted = "y = <a>{a.map((b) => <X />) satisfies any}</a>;\n",
        },
        .{
            .source = "y = <a b={a.map((b) => <X />) satisfies any} />;\n",
            .wanted = "y = <a b={a.map((b) => <X />) satisfies any} />;\n",
        },
        .{
            .source = "y = <a>{a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaaaaa" ++
                "aaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddddddddddd" ++
                "dd\" />)}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {a.map((b) => (
            \\            <Xxxxxxxxxxxxxxxxxxxxxx
            \\                aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                cccccccccccc="ddddddddddddddd"
            \\            />
            \\        ))}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaaa" ++
                "aaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddddddddd" ++
                "dddd\" />)} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={a.map((b) => (
            \\            <Xxxxxxxxxxxxxxxxxxxxxx
            \\                aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                cccccccccccc="ddddddddddddddd"
            \\            />
            \\        ))}
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{a.map((b) => <X />)}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {a.map((b) => (
            \\            <X />
            \\        ))}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={a.map((b) => <X />)} />;\n",
            .wanted = "y = <a b={a.map((b) => <X />)} />;\n",
        },
        .{
            .source = "y = <a>{a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaaaaa" ++
                "aaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddddddddddd" ++
                "dd\" />).slice(1)}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {a
            \\            .map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            ))
            \\            .slice(1)}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaaa" ++
                "aaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddddddddd" ++
                "dddd\" />).slice(1)} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={a
            \\            .map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            ))
            \\            .slice(1)}
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{a.map((b) => <X />).slice(1)}</a>;\n",
            .wanted = "y = <a>{a.map((b) => <X />).slice(1)}</a>;\n",
        },
        .{
            .source = "y = <a b={a.map((b) => <X />).slice(1)} />;\n",
            .wanted = "y = <a b={a.map((b) => <X />).slice(1)} />;\n",
        },
        .{
            .source = "y = <a>{c && a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaa" ++
                "aaaaaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"dddddddd" ++
                "ddddddd\" />)}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {c &&
            \\            a.map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            ))}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={c && a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaa" ++
                "aaaaaaaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"dddddd" ++
                "ddddddddd\" />)} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={
            \\            c &&
            \\            a.map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            ))
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{c && a.map((b) => <X />)}</a>;\n",
            .wanted = "y = <a>{c && a.map((b) => <X />)}</a>;\n",
        },
        .{
            .source = "y = <a b={c && a.map((b) => <X />)} />;\n",
            .wanted = "y = <a b={c && a.map((b) => <X />)} />;\n",
        },
        .{
            .source = "y = <a>{await Promise.all(a.map((b) => <Xxxxxxxxxxxxxxxxxx" ++
                "xxxx aaaaaaaaaaaaaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccc" ++
                "cc=\"ddddddddddddddd\" />))}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {
            \\            await Promise.all(
            \\                a.map((b) => (
            \\                    <Xxxxxxxxxxxxxxxxxxxxxx
            \\                        aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                        cccccccccccc="ddddddddddddddd"
            \\                    />
            \\                )),
            \\            )
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={await Promise.all(a.map((b) => <Xxxxxxxxxxxxxxxx" ++
                "xxxxxx aaaaaaaaaaaaaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccc" ++
                "cccc=\"ddddddddddddddd\" />))} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={
            \\            await Promise.all(
            \\                a.map((b) => (
            \\                    <Xxxxxxxxxxxxxxxxxxxxxx
            \\                        aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                        cccccccccccc="ddddddddddddddd"
            \\                    />
            \\                )),
            \\            )
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{await Promise.all(a.map((b) => <X />))}</a>;\n",
            .wanted = "y = <a>{await Promise.all(a.map((b) => <X />))}</a>;\n",
        },
        .{
            .source = "y = <a b={await Promise.all(a.map((b) => <X />))} />;\n",
            .wanted = "y = <a b={await Promise.all(a.map((b) => <X />))} />;\n",
        },
        .{
            .source = "y = <a>{await a.map((b) => { return <Xxxxxxxxxxxxxxxxxxxxx" ++
                "x aaaaaaaaaaaaaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=" ++
                "\"ddddddddddddddd\" />; })}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {
            \\            await a.map((b) => {
            \\                return (
            \\                    <Xxxxxxxxxxxxxxxxxxxxxx
            \\                        aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                        cccccccccccc="ddddddddddddddd"
            \\                    />
            \\                );
            \\            })
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={await a.map((b) => { return <Xxxxxxxxxxxxxxxxxxx" ++
                "xxx aaaaaaaaaaaaaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" ccccccccccc" ++
                "c=\"ddddddddddddddd\" />; })} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={
            \\            await a.map((b) => {
            \\                return (
            \\                    <Xxxxxxxxxxxxxxxxxxxxxx
            \\                        aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                        cccccccccccc="ddddddddddddddd"
            \\                    />
            \\                );
            \\            })
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{await a.map((b) => { return <X />; })}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {
            \\            await a.map((b) => {
            \\                return <X />;
            \\            })
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={await a.map((b) => { return <X />; })} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={
            \\            await a.map((b) => {
            \\                return <X />;
            \\            })
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{a.map((b) => { c; }).length}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {
            \\            a.map((b) => {
            \\                c;
            \\            }).length
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={a.map((b) => { c; }).length} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={
            \\            a.map((b) => {
            \\                c;
            \\            }).length
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{await a.map((b) => { c; })}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {
            \\            await a.map((b) => {
            \\                c;
            \\            })
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={await a.map((b) => { c; })} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={
            \\            await a.map((b) => {
            \\                c;
            \\            })
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{a.map((b) => { c; }) as any}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {
            \\            a.map((b) => {
            \\                c;
            \\            }) as any
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={a.map((b) => { c; }) as any} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={
            \\            a.map((b) => {
            \\                c;
            \\            }) as any
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{a.map((b) => { c; })!}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {
            \\            a.map((b) => {
            \\                c;
            \\            })!
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={a.map((b) => { c; })!} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={
            \\            a.map((b) => {
            \\                c;
            \\            })!
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaaaaa" ++
                "aaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddddddddddd" ++
                "dd\" />)[0]}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {
            \\            a.map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            ))[0]
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={a.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaaa" ++
                "aaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"ddddddddddd" ++
                "dddd\" />)[0]} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={
            \\            a.map((b) => (
            \\                <Xxxxxxxxxxxxxxxxxxxxxx
            \\                    aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                    cccccccccccc="ddddddddddddddd"
            \\                />
            \\            ))[0]
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{a.map((b) => <X />)[0]}</a>;\n",
            .wanted = "y = <a>{a.map((b) => <X />)[0]}</a>;\n",
        },
        .{
            .source = "y = <a b={a.map((b) => <X />)[0]} />;\n",
            .wanted = "y = <a b={a.map((b) => <X />)[0]} />;\n",
        },
        .{
            .source = "y = <a>{a?.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaaaa" ++
                "aaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"dddddddddddd" ++
                "ddd\" />)}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {a?.map((b) => (
            \\            <Xxxxxxxxxxxxxxxxxxxxxx
            \\                aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                cccccccccccc="ddddddddddddddd"
            \\            />
            \\        ))}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={a?.map((b) => <Xxxxxxxxxxxxxxxxxxxxxx aaaaaaaaaa" ++
                "aaaaaaa=\"bbbbbbbbbbbbbbbbbbbb\" cccccccccccc=\"dddddddddd" ++
                "ddddd\" />)} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={a?.map((b) => (
            \\            <Xxxxxxxxxxxxxxxxxxxxxx
            \\                aaaaaaaaaaaaaaaaa="bbbbbbbbbbbbbbbbbbbb"
            \\                cccccccccccc="ddddddddddddddd"
            \\            />
            \\        ))}
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a>{a?.map((b) => <X />)}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {a?.map((b) => (
            \\            <X />
            \\        ))}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={a?.map((b) => <X />)} />;\n",
            .wanted = "y = <a b={a?.map((b) => <X />)} />;\n",
        },
        .{
            .source = "y = <a>{!a.map((b) => { c; })}</a>;\n",
            .wanted =
            \\y = (
            \\    <a>
            \\        {
            \\            !a.map((b) => {
            \\                c;
            \\            })
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "y = <a b={!a.map((b) => { c; })} />;\n",
            .wanted =
            \\y = (
            \\    <a
            \\        b={
            \\            !a.map((b) => {
            \\                c;
            \\            })
            \\        }
            \\    />
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_tsx(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an arrow with an object type for its parameter and its return type" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const x = (items: { aaaaaaaaaaaaaa: bbbbbbbbbbbb; cccccccc" ++
                "cccc: dddddddddddd }): { aaaaaaaaaaaa: bbbbbb } => { a };" ++
                "\n",
            .wanted =
            \\const x = (items: {
            \\    aaaaaaaaaaaaaa: bbbbbbbbbbbb;
            \\    cccccccccccc: dddddddddddd;
            \\}): { aaaaaaaaaaaa: bbbbbb } => {
            \\    a;
            \\};
            \\
            ,
        },
        .{
            .source = "const x = (items: { aaaaaaaaaaaaaa: bbbbbbbbbbbb }): { aaa" ++
                "aaaaaaaaaaaaaaaaa: bbbbbbbbbbbbbb } => { a };\n",
            .wanted =
            \\const x = (items: {
            \\    aaaaaaaaaaaaaa: bbbbbbbbbbbb;
            \\}): { aaaaaaaaaaaaaaaaaaaa: bbbbbbbbbbbbbb } => {
            \\    a;
            \\};
            \\
            ,
        },
        .{
            .source = "const x = (items: { a: b }): { aaaaaaaaaaaaaaaaaaaa: bbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbb; cccccccccccccc: d } => { a };\n",
            .wanted =
            \\const x = (items: {
            \\    a: b;
            \\}): { aaaaaaaaaaaaaaaaaaaa: bbbbbbbbbbbbbbbbbbbbbbbbbb; cccccccccccccc: d } => {
            \\    a;
            \\};
            \\
            ,
        },
        .{
            .source = "const x = ({ aaaaaaaaaaa, bbbbbbbbbb }: { aaaaaaaaaaaaaa: " ++
                "bbbbbbbbbbbb }): { aaaaaaaaaaaaa: bbbbbbbbbb } => { a };\n",
            .wanted =
            \\const x = ({
            \\    aaaaaaaaaaa,
            \\    bbbbbbbbbb,
            \\}: {
            \\    aaaaaaaaaaaaaa: bbbbbbbbbbbb;
            \\}): { aaaaaaaaaaaaa: bbbbbbbbbb } => {
            \\    a;
            \\};
            \\
            ,
        },
        .{
            .source = "const x = (items: { aaaaaaaaaaaaaa: bbbbbbbbbbbb; cccccccc" ++
                "cccc: dddddddddddd }): { aaaaaaaaaaaa: bbbbbb } => a;\n",
            .wanted =
            \\const x = (items: {
            \\    aaaaaaaaaaaaaa: bbbbbbbbbbbb;
            \\    cccccccccccc: dddddddddddd;
            \\}): { aaaaaaaaaaaa: bbbbbb } => a;
            \\
            ,
        },
        .{
            .source = "foo((items: { aaaaaaaaaaaaaa: bbbbbbbbbbbb; cccccccccccc: " ++
                "dddddddddddd }): { aaaaaaaaaaaa: bbbbbb } => { a });\n",
            .wanted =
            \\foo(
            \\    (items: {
            \\        aaaaaaaaaaaaaa: bbbbbbbbbbbb;
            \\        cccccccccccc: dddddddddddd;
            \\    }): { aaaaaaaaaaaa: bbbbbb } => {
            \\        a;
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "function x(items: { aaaaaaaaaaaaaa: bbbbbbbbbbbb; cccccccc" ++
                "cccc: dddddddddddd }): { aaaaaaaaaaaa: bbbbbb } { a }\n",
            .wanted =
            \\function x(items: { aaaaaaaaaaaaaa: bbbbbbbbbbbb; cccccccccccc: dddddddddddd }): {
            \\    aaaaaaaaaaaa: bbbbbb;
            \\} {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "class A { x(items: { aaaaaaaaaaaaaa: bbbbbbbbbbbb; ccccccc" ++
                "ccccc: dddddddddd }): { aaaaaaaaaaaa: bbbbbb } { a } }\n",
            .wanted =
            \\class A {
            \\    x(items: { aaaaaaaaaaaaaa: bbbbbbbbbbbb; cccccccccccc: dddddddddd }): {
            \\        aaaaaaaaaaaa: bbbbbb;
            \\    } {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "const x = async (items: { aaaaaaaaaaaaaa: bbbbbbbbbbbb; cc" ++
                "cccccccccc: dddddddddddd }): Promise<{ aaaaaa: bbb }> => {" ++
                " a };\n",
            .wanted =
            \\const x = async (items: {
            \\    aaaaaaaaaaaaaa: bbbbbbbbbbbb;
            \\    cccccccccccc: dddddddddddd;
            \\}): Promise<{ aaaaaa: bbb }> => {
            \\    a;
            \\};
            \\
            ,
        },
        .{
            .source = "register(longFunctionNameHereExtraLong, ({ buffer, context" ++
                " }): Promise<{ a: string }> => { return 1; });\n",
            .wanted =
            \\register(
            \\    longFunctionNameHereExtraLong,
            \\    ({ buffer, context }): Promise<{ a: string }> => {
            \\        return 1;
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "const CopyToClipboardContainer: React.FunctionComponent<Co" ++
                "pyToClipboardContainerProps> = ({ children, value }): { a:" ++
                " b } => { return null; };\n",
            .wanted =
            \\const CopyToClipboardContainer: React.FunctionComponent<
            \\    CopyToClipboardContainerProps
            \\> = ({ children, value }): { a: b } => {
            \\    return null;
            \\};
            \\
            ,
        },
        .{
            .source = "class A { x = async (items: { aaaaaaaaaaaaaa: bbbbbbbbbbbb" ++
                "; cccccccccccc: dddddddd }): Promise<{ aaaaaaaa: bbbbbb }>" ++
                " => { a; }; }\n",
            .wanted =
            \\class A {
            \\    x = async (items: {
            \\        aaaaaaaaaaaaaa: bbbbbbbbbbbb;
            \\        cccccccccccc: dddddddd;
            \\    }): Promise<{ aaaaaaaa: bbbbbb }> => {
            \\        a;
            \\    };
            \\}
            \\
            ,
        },
        .{
            .source = "const x = (a) => ({ a }: { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:" ++
                " b, cccccccccccccccc: d }): { aaaaaaaaaaaa: bbbbbbbbb } =>" ++
                " ({ a });\n",
            .wanted =
            \\const x =
            \\    (a) =>
            \\    ({
            \\        a,
            \\    }: {
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: b;
            \\        cccccccccccccccc: d;
            \\    }): { aaaaaaaaaaaa: bbbbbbbbb } => ({ a });
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment behind the last argument of a test" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "test(\"a\", () => { a; } // d\n);\n",
            .wanted =
            \\test("a", () => {
            \\    a;
            \\}); // d
            \\
            ,
        },
        .{
            .source = "it(\"a\", async () => { a; } // d\n);\n",
            .wanted =
            \\it("a", async () => {
            \\    a;
            \\}); // d
            \\
            ,
        },
        .{
            .source = "test(\"a\", () => { a; }\n// d\n);\n",
            .wanted =
            \\test("a", () => {
            \\    a;
            \\});
            \\// d
            \\
            ,
        },
        .{
            .source = "test(\"a\", () => { a; }, // d\n);\n",
            .wanted =
            \\test("a", () => {
            \\    a;
            \\}); // d
            \\
            ,
        },
        .{
            .source = "x(1, test(\"a\", () => { a; } // d\n));\n",
            .wanted =
            \\x(
            \\    1,
            \\    test("a", () => {
            \\        a;
            \\    }), // d
            \\);
            \\
            ,
        },
        .{
            .source = "test(\"a\", () => { a; } // d\n).b();\n",
            .wanted =
            \\test("a", () => {
            \\    a;
            \\}).b(); // d
            \\
            ,
        },
        .{
            .source = "test(\"a\", () => { a; }, 2000 // d\n);\n",
            .wanted =
            \\test("a", () => {
            \\    a;
            \\}, 2000); // d
            \\
            ,
        },
        .{
            .source = "describe.only(\"a\", function () { a; } // d\n);\n",
            .wanted =
            \\describe.only("a", function () {
            \\    a;
            \\}); // d
            \\
            ,
        },
        .{
            .source = "foo(\"a\", () => { a; } // d\n);\n",
            .wanted =
            \\foo(
            \\    "a",
            \\    () => {
            \\        a;
            \\    }, // d
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment inside a meta property" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "foo(import. // c\nmeta);\n",
            .wanted =
            \\foo(
            \\    import.meta,
            \\    // c
            \\);
            \\
            ,
        },
        .{
            .source = "x = import. // c\nmeta;\n",
            .wanted =
            \\x = import.meta;
            \\// c
            \\
            ,
        },
        .{
            .source = "function f() { foo(new. // c\ntarget, b); }\n",
            .wanted =
            \\function f() {
            \\    foo(
            \\        new.target,
            \\        // c
            \\        b,
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "x = import. /* c */ meta;\n",
            .wanted = "x = import.meta /* c */;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment on its own line that ends the test of a conditional" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = (a = b\n// c\n) ? 1 : 2;\n",
            .wanted =
            \\x = (a = b)
            \\    ? // c
            \\      1
            \\    : 2;
            \\
            ,
        },
        .{
            .source = "x = (a = b = c\n// c\n// d\n) ? 1 : 2;\n",
            .wanted =
            \\x = (a = b = c)
            \\    ? // c
            \\      // d
            \\      1
            \\    : 2;
            \\
            ,
        },
        .{
            .source = "x = (a || b\n// c\n) ? 1 : 2;\n",
            .wanted =
            \\x =
            \\    a || b
            \\        ? // c
            \\          1
            \\        : 2;
            \\
            ,
        },
        .{
            .source = "x = (a = b // c\n) ? 1 : 2;\n",
            .wanted =
            \\x = (a = b) // c
            \\    ? 1
            \\    : 2;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a sequence behind a type assertion" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <T>(longlonglonglonglonglonga, longlonglonglonglonglon" ++
                "gb, longlonglonglonglonglongc, longlonglonglonglonglongd);" ++
                "\n",
            .wanted =
            \\x = <T>(
            \\    (longlonglonglonglonglonga,
            \\    longlonglonglonglonglongb,
            \\    longlonglonglonglonglongc,
            \\    longlonglonglonglonglongd)
            \\);
            \\
            ,
        },
        .{
            .source = "interface A { <T>(a, b); new <T>(a, b); }\n",
            .wanted =
            \\interface A {
            \\    <T>(a, b);
            \\    new <T>(a, b);
            \\}
            \\
            ,
        },
        .{
            .source = "x = <T>(a, b);\n",
            .wanted = "x = <T>(a, b);\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a call behind a new expression in a hole" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <a b={new Date(dateValue as any, LLLLLLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL).toISOString()} />;\n",
            .wanted =
            \\x = (
            \\    <a
            \\        b={new Date(
            \\            dateValue as any,
            \\            LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\        ).toISOString()}
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a b={new Date(dateValue as any, LLLLLLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL)} />;\n",
            .wanted = "x = <a b={new Date(dateValue as any, LLLLLLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL)} />;\n",
        },
        .{
            .source = "x = <a b={new Date(dateValue as any, LLLLLLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL).a} />;\n",
            .wanted = "x = <a b={new Date(dateValue as any, LLLLLLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLL).a} />;\n",
        },
        .{
            .source = "x = <a b={new (foo(a))(dateValue as any, LLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLL)} />;\n",
            .wanted = "x = <a b={new (foo(a))(dateValue as any, LLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLLLLLLLL)} />;\n",
        },
        .{
            .source = "x = <a>{new Date(dateValue as any, LLLLLLLLLLLLLLLLLLLLLLL" ++
                "LLLLLLLLLLLLLLLL).toISOString()}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {new Date(
            \\            dateValue as any,
            \\            LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL,
            \\        ).toISOString()}
            \\    </a>
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_tsx(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an index signature in a return type" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export function takeCounters(counters: { [key: string]: nu" ++
                "mber }): { [key: string]: number } | undefined { a; }\n",
            .wanted =
            \\export function takeCounters(counters: {
            \\    [key: string]: number;
            \\}): { [key: string]: number } | undefined {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "export function takeCounters(counters: { [key: string]: nu" ++
                "mber }): { [key: string]: number } { aaaaaaaaaaaa; }\n",
            .wanted =
            \\export function takeCounters(counters: { [key: string]: number }): {
            \\    [key: string]: number;
            \\} {
            \\    aaaaaaaaaaaa;
            \\}
            \\
            ,
        },
        .{
            .source = "interface A { findLeaderForPartitions(topic: string, parti" ++
                "tions: number[]): { [leader: string]: number[] } }\n",
            .wanted =
            \\interface A {
            \\    findLeaderForPartitions(
            \\        topic: string,
            \\        partitions: number[],
            \\    ): { [leader: string]: number[] };
            \\}
            \\
            ,
        },
        .{
            .source = "function f(counters: { [key: string]: number }): Map<{ [ke" ++
                "y: string]: number }, aaaaaaaaaaaaaaaaaa> { a; }\n",
            .wanted =
            \\function f(counters: {
            \\    [key: string]: number;
            \\}): Map<{ [key: string]: number }, aaaaaaaaaaaaaaaaaa> {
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

test "type arguments of an optional call" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "service.publicLog2?.<TaskToolEvent, TaskToolClassification" ++
                ">(\"copilotChat.runTaskTool.createAndRunTask\", { taskId: " ++
                "a, bufferLength: r.output.length ?? 0 });\n",
            .wanted =
            \\service.publicLog2?.<TaskToolEvent, TaskToolClassification>(
            \\    "copilotChat.runTaskTool.createAndRunTask",
            \\    { taskId: a, bufferLength: r.output.length ?? 0 },
            \\);
            \\
            ,
        },
        .{
            .source = "b?.<Taaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, Tb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb>(a, b);\n",
            .wanted =
            \\b?.<
            \\    Taaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    Tbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\>(a, b);
            \\
            ,
        },
        .{
            .source = "b?.<T, U>(a, b);\n",
            .wanted = "b?.<T, U>(a, b);\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment between call signatures without semicolons" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "interface A { b: {\n<K extends keyof ExtraContext>(name: K" ++
                "): TestAPI<ExtraContext>\n// c\n(fixtures: Partial<Fixture" ++
                "s<ExtraContext>>): TestAPI<ExtraContext>\n} }\n",
            .wanted =
            \\interface A {
            \\    b: {
            \\        <K extends keyof ExtraContext>(name: K): TestAPI<ExtraContext>;
            \\        // c
            \\        (fixtures: Partial<Fixtures<ExtraContext>>): TestAPI<ExtraContext>;
            \\    };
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

test "a type assertion keeps the parentheses of its operand" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = !!<T>(() => { a; }) ? b : c;\n",
            .wanted =
            \\x = !!(<T>(() => {
            \\    a;
            \\})) ? b : c;
            \\
            ,
        },
        .{
            .source = "!!<T>(() => { a; }) ? b : c;\n",
            .wanted =
            \\!!(<T>(() => {
            \\    a;
            \\})) ? b : c;
            \\
            ,
        },
        .{
            .source = "x = !<T>(() => { a; }) ? b : c;\n",
            .wanted =
            \\x = !(<T>(() => {
            \\    a;
            \\})) ? b : c;
            \\
            ,
        },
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
            .source = "x = <T // c\n>(longlonglonglonglonglonga, longlonglonglong" ++
                "longlongb, longlonglonglonglonglongc, longlonglonglonglong" ++
                "longd);\n",
            .wanted =
            \\x = <
            \\    T // c
            \\>(
            \\    (longlonglonglonglonglonga,
            \\    longlonglonglonglonglongb,
            \\    longlonglonglonglonglongc,
            \\    longlonglonglonglonglongd)
            \\);
            \\
            ,
        },
        .{
            .source = "x = < // c\nT>(longlonglonglonglonglonga, longlonglonglong" ++
                "longlongb, longlonglonglonglonglongc, longlonglonglonglong" ++
                "longd);\n",
            .wanted =
            \\x = <
            \\    // c
            \\    T
            \\>(
            \\    (longlonglonglonglonglonga,
            \\    longlonglonglonglonglongb,
            \\    longlonglonglonglonglongc,
            \\    longlonglonglonglonglongd)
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

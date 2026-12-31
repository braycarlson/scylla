const std = @import("std");
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "a test table is aligned by the width of its cells" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "test.each`\n  a | b\n  ${1} | ${2222}\n  ${33} | ${4}\n`(\"a\", () => " ++
                "{ c; });\n",
            .wanted =
            \\test.each`
            \\    a     | b
            \\    ${1}  | ${2222}
            \\    ${33} | ${4}
            \\`("a", () => {
            \\    c;
            \\});
            \\
            ,
        },
        .{
            .source = "test.each`\n  name | b // note\n  ${\"日本\"} | ${2222}\n`(\"a\", ()" ++
                " => { c; });\n",
            .wanted =
            \\test.each`
            \\    name      | b // note
            \\    ${"日本"} | ${2222}
            \\`("a", () => {
            \\    c;
            \\});
            \\
            ,
        },
        .{
            .source = "test.each<X>`\n  a | b\n  ${1} | ${1} \n`(\"a\", ({ a, b }) => { c; })" ++
                ";\n",
            .wanted =
            \\test.each<X>`
            \\    a    | b
            \\    ${1} | ${1}
            \\`("a", ({ a, b }) => {
            \\    c;
            \\});
            \\
            ,
        },
        .{
            .source = "test.each<{ a: string; b: number }>`\n  a | b\n  ${1} | ${1} \n`(\"a\"" ++
                ", ({ a, b }) => { c; });\n",
            .wanted =
            \\test.each<{ a: string; b: number }>`
            \\    a    | b
            \\    ${1} | ${1}
            \\`("a", ({ a, b }) => {
            \\    c;
            \\});
            \\
            ,
        },
        .{
            .source = "const x = test.each`\n  a | b\n  ${1} | ${1} \n`(\"a\", ({ a, b }) => " ++
                "{ c; });\n",
            .wanted =
            \\const x = test.each`
            \\    a    | b
            \\    ${1} | ${1}
            \\`("a", ({ a, b }) => {
            \\    c;
            \\});
            \\
            ,
        },
        .{
            .source = "x = () => test.each`\n  a | b\n  ${1} | ${1} \n`(\"a\", ({ a, b }) => " ++
                "{ c; });\n",
            .wanted =
            \\x = () =>
            \\    test.each`
            \\        a    | b
            \\        ${1} | ${1}
            \\    `("a", ({ a, b }) => {
            \\        c;
            \\    });
            \\
            ,
        },
        .{
            .source = "if (a) test.each`\n  a\n  ${1}\n\n  ${133333}`(\"a\", () => { c; });\n",
            .wanted =
            \\if (a)
            \\    test.each`
            \\        a
            \\        ${1}
            \\        ${133333}
            \\    `("a", () => {
            \\        c;
            \\    });
            \\
            ,
        },
        .{
            .source = "x = `a\n  ${test.each`\n  a | b\n  ${1} | ${2222}\n\n  ${133333} | ${3" ++
                "}`}`;\n",
            .wanted =
            \\x = `a
            \\  ${test.each`
            \\      a         | b
            \\      ${1}      | ${2222}
            \\      ${133333} | ${3}
            \\  `}`;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a malformed test table keeps its text" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "test.each`\n  a | b\n  ${1} | ${2} | ${3}\n  ${11}\n`(\"a\", () => { c" ++
                "; });\n",
            .wanted =
            \\test.each`
            \\  a | b
            \\  ${1} | ${2} | ${3}
            \\  ${11}
            \\`("a", () => {
            \\    c;
            \\});
            \\
            ,
        },
        .{
            .source = "test.each`\n  a | b\n  ${1} text | ${2}\n`(\"a\", () => { c; });\n",
            .wanted =
            \\test.each`
            \\  a | b
            \\  ${1} text | ${2}
            \\`("a", () => {
            \\    c;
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

test "a call on a tagged template breaks its arguments" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "it.each`\n  foo  | bar\n  ${1} | ${2}\n`(\"it.each should work with ta" ++
                "ble as a tagged template literal with done\", ({ foo, bar }, done)" ++
                " => { a; });\n",
            .wanted =
            \\it.each`
            \\    foo  | bar
            \\    ${1} | ${2}
            \\`(
            \\    "it.each should work with table as a tagged template literal with done",
            \\    ({ foo, bar }, done) => {
            \\        a;
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "it.each`\n  foo  | bar\n  ${1} | ${2}\n`(\"it.each should work with ta" ++
                "ble as a tagged template literal with\", ({ foo, bar }) => { a; })" ++
                ";\n",
            .wanted =
            \\it.each`
            \\    foo  | bar
            \\    ${1} | ${2}
            \\`(
            \\    "it.each should work with table as a tagged template literal with",
            \\    ({ foo, bar }) => {
            \\        a;
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "it.each`\n  foo  | bar\n  ${1} | ${2}\n`(\"it.each should work with ta" ++
                "ble as a tagged template literal witaaaaaaaaah\", ({ foo, bar }) =" ++
                "> { a; });\n",
            .wanted =
            \\it.each`
            \\    foo  | bar
            \\    ${1} | ${2}
            \\`(
            \\    "it.each should work with table as a tagged template literal witaaaaaaaaah",
            \\    ({ foo, bar }) => {
            \\        a;
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "it.each`\n  foo  | bar\n  ${1} | ${2}\n`(\"it.each should work with ta" ++
                "ble as a tagged template literal witaaaaaaaaahit.each should work" ++
                "\", () => { a; });\n",
            .wanted = "it.each`\n    foo  | bar\n    ${1} | ${2}\n`(\n    \"it.each should wo" ++
                "rk with table as a tagged template literal witaaaaaaaaahit.each sh" ++
                "ould work\",\n    () => {\n        a;\n    },\n);\n",
        },
        .{
            .source = "it.each([1])(\"it.each should work with table as a tagged template lit" ++
                "eral witaaaaaaaaah\", ({ foo, bar }) => { a; });\n",
            .wanted =
            \\it.each([
            \\    1,
            \\])("it.each should work with table as a tagged template literal witaaaaaaaaah", ({
            \\    foo,
            \\    bar,
            \\}) => {
            \\    a;
            \\});
            \\
            ,
        },
        .{
            .source = "foo`foo ${a}`(\"it.each should work with table as a tagged template li" ++
                "teral witaaaaaaaaahit.each should work\", () => { a; });\n",
            .wanted = "foo`foo ${a}`(\n    \"it.each should work with table as a tagged templ" ++
                "ate literal witaaaaaaaaahit.each should work\",\n    () => {\n    " ++
                "    a;\n    },\n);\n",
        },
        .{
            .source = "foo`foo ${a}`(\"it.each should work with table as a tagged template li" ++
                "teral witaaaaaaaaah\", ({ a, b }) => { a; });\n",
            .wanted =
            \\foo`foo ${a}`(
            \\    "it.each should work with table as a tagged template literal witaaaaaaaaah",
            \\    ({ a, b }) => {
            \\        a;
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "foo`foo ${a}`(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, aaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, b);\n",
            .wanted =
            \\foo`foo ${a}`(
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    b,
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

test "a call around a lined template breaks after its equals sign" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const allRows = this._sessionStore.executeReadOnlyFallback(\n         " ++
                "       `SELECT s.id, s.repository, s.created_at,\n\t\t\tLIMIT 500`" ++
                ");\n",
            .wanted = "const allRows = this._sessionStore.executeReadOnlyFallback(\n    `SELE" ++
                "CT s.id, s.repository, s.created_at,\n\t\t\tLIMIT 500`,\n);\n",
        },
        .{
            .source = "const allRows = this._sessionStore.executeReadOnlyFallback(\n         " ++
                "       `SELECT s.id, s.repository, s.created_at,\n\t\t\tLIMIT 500`" ++
                ") as Foo;\n",
            .wanted = "const allRows = this._sessionStore.executeReadOnlyFallback(\n    `SELE" ++
                "CT s.id, s.repository, s.created_at,\n\t\t\tLIMIT 500`,\n) as Foo;" ++
                "\n",
        },
        .{
            .source = "const allRows = foo_sessionStore.executeReadOnlyFallback(\n           " ++
                "     `SELECT s.id, s.repository, s.created_at,\n\t\t\tLIMIT 500`)." ++
                "foo();\n",
            .wanted = "const allRows = foo_sessionStore\n    .executeReadOnlyFallback(\n     " ++
                "   `SELECT s.id, s.repository, s.created_at,\n\t\t\tLIMIT 500`,\n " ++
                "   )\n    .foo();\n",
        },
        .{
            .source = "a = {\n  allRows: foo_sessionStore.executeReadOnlyFallback(\n         " ++
                "       `SELECT s.id, s.repository, s.created_at,\n\t\t\tLIMIT 500`" ++
                ") as Foo,\n  allRows: foo_sessionStore.executeReadOnlyFallback(\n " ++
                "               `SELECT s.id, s.repository, s.created_at,\n\t\t\tLI" ++
                "MIT 500`),\n  allRows: foo_sessionStore.executeReadOnlyFallback(\n" ++
                "                `SELECT s.id, s.repository, s.created_at,\n\t\t\tL" ++
                "IMIT 500`).foo,\n  allRows: foo_sessionStore.executeReadOnlyFallba" ++
                "ck(\n                `SELECT s.id, s.repository, s.created_at,\n\t" ++
                "\t\tLIMIT 500`) || b,\n};\n",
            .wanted = "a = {\n    allRows: foo_sessionStore.executeReadOnlyFallback(\n       " ++
                " `SELECT s.id, s.repository, s.created_at,\n\t\t\tLIMIT 500`,\n   " ++
                " ) as Foo,\n    allRows: foo_sessionStore.executeReadOnlyFallback(" ++
                "\n        `SELECT s.id, s.repository, s.created_at,\n\t\t\tLIMIT 5" ++
                "00`,\n    ),\n    allRows: foo_sessionStore.executeReadOnlyFallbac" ++
                "k(\n        `SELECT s.id, s.repository, s.created_at,\n\t\t\tLIMIT" ++
                " 500`,\n    ).foo,\n    allRows:\n        foo_sessionStore.execute" ++
                "ReadOnlyFallback(\n            `SELECT s.id, s.repository, s.creat" ++
                "ed_at,\n\t\t\tLIMIT 500`,\n        ) || b,\n};\n",
        },
        .{
            .source = "const allRows = this._sessionStore.executeReadOnlyFallback(`SELECT s.i" ++
                "d, s.repository, s.created_at,\n\t\t\tLIMIT 500`);\n",
            .wanted = "const allRows =\n    this._sessionStore.executeReadOnlyFallback(`SELEC" ++
                "T s.id, s.repository, s.created_at,\n\t\t\tLIMIT 500`);\n",
        },
        .{
            .source = "const allRows = this._sessionStore.executeReadOnlyFallback(`SELECT s.i" ++
                "d, s.repository, s.created_at,\n\t\t\tLIMIT 500`) as Foo;\n",
            .wanted = "const allRows =\n    this._sessionStore.executeReadOnlyFallback(`SELEC" ++
                "T s.id, s.repository, s.created_at,\n\t\t\tLIMIT 500`) as Foo;\n",
        },
        .{
            .source = "const allRows = foo_sessionStore_executeReadOnlyFallback(`SELECT s.id," ++
                " s.repository, s.created_at,\n\t\t\tLIMIT 500`);\n",
            .wanted = "const allRows =\n    foo_sessionStore_executeReadOnlyFallback(`SELECT " ++
                "s.id, s.repository, s.created_at,\n\t\t\tLIMIT 500`);\n",
        },
        .{
            .source = "const allRows = foo_sessionStore.executeReadOnlyFallback(`SELECT s.id," ++
                " s.repository, s.created_at,\n\t\t\tLIMIT 500`).foo();\n",
            .wanted = "const allRows = foo_sessionStore\n    .executeReadOnlyFallback(`SELECT" ++
                " s.id, s.repository, s.created_at,\n\t\t\tLIMIT 500`)\n    .foo();" ++
                "\n",
        },
        .{
            .source = "const allRows = foo_sessionStore.abcdefgh.executeReadOnlyFallback(`SEL" ++
                "ECT s.id, s.repository, s.created_at,\n\t\t\tLIMIT 500`);\n",
            .wanted = "const allRows =\n    foo_sessionStore.abcdefgh.executeReadOnlyFallback" ++
                "(`SELECT s.id, s.repository, s.created_at,\n\t\t\tLIMIT 500`);\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a template hole led by a comment breaks after its brace" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = `Failed to load test-cases at aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: ${\n  // c\n  a.b.cccccccccccc()} aaaaaaaaaaaaaa`;" ++
                "\n",
            .wanted = "x = `Failed to load test-cases at aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: ${\n    // c\n    a.b.cccccccccccc()\n} aaaaaaaaaa" ++
                "aaaa`;\n",
        },
        .{
            .source = "x = `Failed to load test-cases at: ${\n  // c\n  // d\n  (Math.a(b/c) " ++
                "/ 100).toFixed(2)} aaaaaaaaaaaaaa`;\n",
            .wanted =
            \\x = `Failed to load test-cases at: ${
            \\    // c
            \\    // d
            \\    (Math.a(b / c) / 100).toFixed(2)
            \\} aaaaaaaaaaaaaa`;
            \\
            ,
        },
        .{
            .source = "x = `Failed to load test-cases at: ${\n  /* c */\n  (Math.a(b/c) / 100" ++
                ").toFixed(2)} aaaaaaaaaaaaaa`;\n",
            .wanted =
            \\x = `Failed to load test-cases at: ${
            \\    /* c */
            \\    (Math.a(b / c) / 100).toFixed(2)
            \\} aaaaaaaaaaaaaa`;
            \\
            ,
        },
        .{
            .source = "x = `Failed: ${\n  /* c */ f(a, b)} aaaaaaaaaaa`;\n",
            .wanted =
            \\x = `Failed: ${/* c */ f(a, b)} aaaaaaaaaaa`;
            \\
            ,
        },
        .{
            .source = "x = `Failed: ${ // c\n  f(a, b)} aaaaaaaaaaa`;\n",
            .wanted =
            \\x = `Failed: ${
            \\    // c
            \\    f(a, b)
            \\} aaaaaaaaaaa`;
            \\
            ,
        },
        .{
            .source = "x = `Failed: ${\n  f(a, b)\n  // c\n} aaaaaaaaaaa`;\n",
            .wanted =
            \\x = `Failed: ${
            \\    f(a, b)
            \\    // c
            \\} aaaaaaaaaaa`;
            \\
            ,
        },
        .{
            .source = "x = `Failed: ${\n  // c\n  (a) => { return 1; }} aaaaaaaaaaa`;\n",
            .wanted =
            \\x = `Failed: ${
            \\    // c
            \\    (a) => {
            \\        return 1;
            \\    }
            \\} aaaaaaaaaaa`;
            \\
            ,
        },
        .{
            .source = "x = `ab\n  ${\n  // NOTE\n  a === \"b\" ? `'cccccccccccccccccccccccccc" ++
                "cccccccccccccccccccccccccccccccccccccc'` : // e\n   d }`;\n",
            .wanted =
            \\x = `ab
            \\  ${
            \\      // NOTE
            \\      a === "b"
            \\          ? `'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc'`
            \\          : // e
            \\            d
            \\  }`;
            \\
            ,
        },
        .{
            .source = "x = `ab\n ${\n  // NOTE\n  a.b }`;\n",
            .wanted =
            \\x = `ab
            \\ ${
            \\     // NOTE
            \\     a.b
            \\ }`;
            \\
            ,
        },
        .{
            .source = "x = `ab\n ${\n  // NOTE\n  a === \"b\" ? c : d }`;\n",
            .wanted =
            \\x = `ab
            \\ ${
            \\     // NOTE
            \\     a === "b" ? c : d
            \\ }`;
            \\
            ,
        },
        .{
            .source = "x = `ab\n    ${\n  // NOTE\n  // OTHER\n  a === \"b\" ? c : d }`;\n",
            .wanted =
            \\x = `ab
            \\    ${
            \\        // NOTE
            \\        // OTHER
            \\        a === "b" ? c : d
            \\    }`;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a template hole that ends in a member breaks around its expression" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = `Failed to load test-cases at aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: ${\n  (e as Error).message}`;\n",
            .wanted = "x = `Failed to load test-cases at aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: ${\n    (e as Error).message\n}`;\n",
        },
        .{
            .source = "x = `Failed to load test-cases at aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: ${\n  (e as Error).message ?? err}`;\n",
            .wanted = "x = `Failed to load test-cases at aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: ${\n    (e as Error).message ?? err\n}`;\n",
        },
        .{
            .source = "x = `Failed to load test-cases at aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: ${\n  (e as Error)?.message ?? err} aaaaaaa`;\n",
            .wanted = "x = `Failed to load test-cases at aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: ${\n    (e as Error)?.message ?? err\n} aaaaaaa`;" ++
                "\n",
        },
        .{
            .source = "x = `Failed to load test-cases at aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: ${\n  (e as Error<A>).message.a.b} aaaaaaaaaaaaaa`" ++
                ";\n",
            .wanted = "x = `Failed to load test-cases at aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: ${\n    (e as Error<A>).message.a.b\n} aaaaaaaaaaa" ++
                "aaa`;\n",
        },
        .{
            .source = "x = `Failed to load test-cases at aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: ${\n  (e || a).message.a} aaaaaaaaaaaaaa`;\n",
            .wanted = "x = `Failed to load test-cases at aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: ${\n    (e || a).message.a\n} aaaaaaaaaaaaaa`;\n",
        },
        .{
            .source = "x = `Failed to load test-cases at aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: ${\n  [\"a\", \"b\", \"\"][a.exec(b)[1]]} aaaaaaaa" ++
                "aaaaaa`;\n",
            .wanted = "x = `Failed to load test-cases at aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: ${\n    [\"a\", \"b\", \"\"][a.exec(b)[1]]\n} aaaa" ++
                "aaaaaaaaaa`;\n",
        },
        .{
            .source = "x = `Failed: ${[\n  1,2,3][x]} aaaaaaaaaaa`;\n",
            .wanted =
            \\x = `Failed: ${[1, 2, 3][x]} aaaaaaaaaaa`;
            \\
            ,
        },
        .{
            .source = "x = `Failed: ${\n  { a: 1 }.b} aaaaaaaaaaa`;\n",
            .wanted =
            \\x = `Failed: ${{ a: 1 }.b} aaaaaaaaaaa`;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "strings and templates joined across the width keep one line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "a = {\n            code: \"// This commented line has precisely 51 cha" ++
                "racters.\\n\" + \"var x = 'This line also has exactly 51 character" ++
                "s';\",\n};\n",
            .wanted =
            \\a = {
            \\    code:
            \\        "// This commented line has precisely 51 characters.\n" +
            \\        "var x = 'This line also has exactly 51 characters';",
            \\};
            \\
            ,
        },
        .{
            .source = "function f() { return `xx This${a.map((n) => b(`\"${n}\"`)).join(\" &&" ++
                " \")} commented line has \\n` + `var x = 'This line also has exact" ++
                "ly 51 characters`; }\n",
            .wanted =
            \\function f() {
            \\    return (
            \\        `xx This${a.map((n) => b(`"${n}"`)).join(" && ")} commented line has \n` +
            \\        `var x = 'This line also has exactly 51 characters`
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { return `xx This${a.map((n) => b(`\"${n}\"`)).join(\", " ++
                "\")} commented line has \\n` + `var x = 'This line also has exactl" ++
                "y 51 characters`; }\n",
            .wanted =
            \\function f() {
            \\    return (
            \\        `xx This${a.map((n) => b(`"${n}"`)).join(", ")} commented line has \n` +
            \\        `var x = 'This line also has exactly 51 characters`
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { return (`aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaa ${c.map((name) => 1)}` + `bbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb bbb`); }\n",
            .wanted = "function f() {\n    return (\n        `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ${c.map((name) => 1)}` +\n      " ++
                "  `bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb bbb`\n    );\n}\n",
        },
        .{
            .source = "function f() { return (`aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaa ${c.map((name) => ` ${name} `)}` + `bbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbb bbb`); }\n",
            .wanted = "function f() {\n    return (\n        `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ${c.map((name) => ` ${name} `)}`" ++
                " +\n        `bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb bbb`\n    );\n}\n",
        },
        .{
            .source = "function f() { return (`aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaa ${a.b(` ${name} `).c()}` + `bbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb bbb`); }\n",
            .wanted = "function f() {\n    return (\n        `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ${a.b(` ${name} `).c()}` +\n    " ++
                "    `bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb bbb`\n    );\n}\n",
        },
        .{
            .source = "const a = [\n        // \"foo\",339.12-341.789\n        `(?::|#| |['\"" ++
                "],|, )${r()}([:.]${c()}(?:-(?:${re()}\\\\.)?${ce()})?)?aaaa` + eol" ++
                "Suffix,\n        // c\n        b,\n];\n",
            .wanted = "const a = [\n    // \"foo\",339.12-341.789\n    `(?::|#| |['\"],|, )${" ++
                "r()}([:.]${c()}(?:-(?:${re()}\\\\.)?${ce()})?)?aaaa` + eolSuffix," ++
                "\n    // c\n    b,\n];\n",
        },
        .{
            .source = "const a = [\n        `(?::|#| |['\"],|, )${r()}([:.]${c()}(?:-(?:${re(" ++
                ")}\\\\.)?${ce()})?)?aaaa` + eolSuffix,\n        b,\n];\n",
            .wanted = "const a = [\n    `(?::|#| |['\"],|, )${r()}([:.]${c()}(?:-(?:${re()}\\" ++
                "\\.)?${ce()})?)?aaaa` + eolSuffix,\n    b,\n];\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

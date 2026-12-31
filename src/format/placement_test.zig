const expect_javascript = @import("javascript_test.zig").expect_formatted;
const expect_tsx = @import("typescript_test.zig").expect_formatted_tsx;
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "a comment that opens a statement argument keeps the argument in parentheses" {
    const source_a = "x = !( // c\n" ++
        "a || b);\n" ++
        "x = typeof ( // c\n" ++
        "a);\n" ++
        "x = -( // c\n" ++
        "a);\n" ++
        "x = void ( // c\n" ++
        "a);\n" ++
        "function f() { throw (\n" ++
        "// c\n" ++
        "a, b\n" ++
        "); }\n" ++
        "x = (\n" ++
        "// c\n" ++
        "a, b\n" ++
        ");\n" ++
        "function f() { throw (\n" ++
        "// c\n" ++
        "a\n" ++
        "); }\n" ++
        "function f() { throw (\n" ++
        "// c\n" ++
        "a || b\n" ++
        "); }\n" ++
        "function f() { throw (\n" ++
        "/* c */\n" ++
        "a, b\n" ++
        "); }\n" ++
        "foo((\n" ++
        "// c\n" ++
        "a, b\n" ++
        "));\n" ++
        "function f() { return (\n" ++
        "// c\n" ++
        "a, b\n" ++
        "); }\n" ++
        "x = +( // c\n" ++
        "a);\n" ++
        "x = ~( // c\n" ++
        "a);\n" ++
        "delete ( // c\n" ++
        "a.b);\n" ++
        "async function f() { await (\n" ++
        "// c\n" ++
        "a, b\n" ++
        "); }\n" ++
        "function* g() { yield* (\n" ++
        "// c\n" ++
        "a, b\n" ++
        "); }\n" ++
        "function f() { throw (\n" ++
        "// c\n" ++
        "// d\n" ++
        "a, b\n" ++
        "); }\n" ++
        "x = !( // c\n" ++
        "a);\n" ++
        "function f() { throw (\n" ++
        "    a, // c\n" ++
        "    b\n" ++
        "); }\n" ++
        "y = (\n" ++
        "// c\n" ++
        "a, b\n" ++
        ") + 1;\n" ++
        "function f() { throw (\n" ++
        "// c\n" ++
        "a, b, c\n" ++
        "); }\n" ++
        "x = !(\n" ++
        "    // c\n" ++
        "    (a || b)\n" ++
        ");\n" ++
        "function f() {\n" ++
        "  return (\n" ++
        "    // Reason for 42\n" ++
        "    42\n" ++
        "  ) * 3 ? 1 : 2;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "  return (\n" ++
        "    // Reason for a\n" ++
        "    a\n" ++
        "  )();\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return ((\n" ++
        "        // c\n" ++
        "        a\n" ++
        "    )());\n" ++
        "}\n" ++
        "function f() {\n" ++
        "  throw (\n" ++
        "    // c\n" ++
        "    a\n" ++
        "  )();\n" ++
        "}\n" ++
        "function f() {\n" ++
        "  return (\n" ++
        "    // c\n" ++
        "    a\n" ++
        "  ).b;\n" ++
        "}\n";

    const wanted_a = "x = !(\n" ++
        "    // c\n" ++
        "    (a || b)\n" ++
        ");\n" ++
        "x = typeof (\n" ++
        "    // c\n" ++
        "    a\n" ++
        ");\n" ++
        "x = -(\n" ++
        "    // c\n" ++
        "    a\n" ++
        ");\n" ++
        "x = void (\n" ++
        "    // c\n" ++
        "    a\n" ++
        ");\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        (a, b)\n" ++
        "    );\n" ++
        "}\n" ++
        "x =\n" ++
        "    // c\n" ++
        "    (a, b);\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        a\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        a || b\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        /* c */\n" ++
        "        (a, b)\n" ++
        "    );\n" ++
        "}\n" ++
        "foo(\n" ++
        "    // c\n" ++
        "    (a, b),\n" ++
        ");\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        // c\n" ++
        "        a, b\n" ++
        "    );\n" ++
        "}\n" ++
        "x = +(\n" ++
        "    // c\n" ++
        "    a\n" ++
        ");\n" ++
        "x = ~(\n" ++
        "    // c\n" ++
        "    a\n" ++
        ");\n" ++
        "delete (\n" ++
        "    // c\n" ++
        "    a.b\n" ++
        ");\n" ++
        "async function f() {\n" ++
        "    await // c\n" ++
        "    (a, b);\n" ++
        "}\n" ++
        "function* g() {\n" ++
        "    yield* // c\n" ++
        "    (a, b);\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        // d\n" ++
        "        (a, b)\n" ++
        "    );\n" ++
        "}\n" ++
        "x = !(\n" ++
        "    // c\n" ++
        "    a\n" ++
        ");\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        (a, // c\n" ++
        "        b)\n" ++
        "    );\n" ++
        "}\n" ++
        "y =\n" ++
        "    // c\n" ++
        "    (a, b) + 1;\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        (a, b, c)\n" ++
        "    );\n" ++
        "}\n" ++
        "x = !(\n" ++
        "    // c\n" ++
        "    (a || b)\n" ++
        ");\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        // Reason for 42\n" ++
        "        42 * 3 ? 1 : 2\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        // Reason for a\n" ++
        "        a()\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        // c\n" ++
        "        a()\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        a()\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        // c\n" ++
        "        a.b\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "type T = keyof ( // c\n" ++
        "A);\n" ++
        "type T = keyof ( // c\n" ++
        "A | B);\n";

    const wanted_b = "type T = keyof // c\n" ++
        "A;\n" ++
        "type T = keyof // c\n" ++
        "(A | B);\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "async function g() {\n" ++
        "    x = await /* c */ (\n" ++
        "        a\n" ++
        "    );\n" ++
        "}\n" ++
        "async function g() {\n" ++
        "    await /* c */ (a);\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (/* c */\n" ++
        "        a\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (/* c */ a, b);\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (/* c */\n" ++
        "        a || b\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (/* c */\n" ++
        "        a, b\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (/* c */\n" ++
        "        a ? b : c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (/* c */\n" ++
        "        a, b\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return ( // c\n" ++
        "        a, b\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return /* c */ (a);\n" ++
        "}\n" ++
        "x = typeof /* c */ (\n" ++
        "    a\n" ++
        ");\n" ++
        "x = typeof /* c */ (a);\n" ++
        "x = void /* c */ (\n" ++
        "    a\n" ++
        ");\n" ++
        "async function g() {\n" ++
        "    await /* c */ (\n" ++
        "        a\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return /* c */ (\n" ++
        "        a ? b : c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return /* c */ (\n" ++
        "        a.b.c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return /* c */\n" ++
        "    a;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return /* c */ /* d */ (\n" ++
        "        a\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return /* c */ (\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    );\n" ++
        "}\n";

    const wanted_c = "async function g() {\n" ++
        "    x = await /* c */ a;\n" ++
        "}\n" ++
        "async function g() {\n" ++
        "    await /* c */ a;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        /* c */\n" ++
        "        a\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return /* c */ a, b;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        /* c */\n" ++
        "        a || b\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        /* c */\n" ++
        "        a, b\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        /* c */\n" ++
        "        a ? b : c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        /* c */\n" ++
        "        (a, b)\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        // c\n" ++
        "        a, b\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return /* c */ a;\n" ++
        "}\n" ++
        "x = typeof (/* c */ a);\n" ++
        "x = typeof (/* c */ a);\n" ++
        "x = void (/* c */ a);\n" ++
        "async function g() {\n" ++
        "    await /* c */ a;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return /* c */ a ? b : c;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return /* c */ a.b.c;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return; /* c */\n" ++
        "    a;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return /* c */ /* d */ a;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        /* c */ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "function f() {\n" ++
        "    return /* c */ (\n" ++
        "        <div />\n" ++
        "    );\n" ++
        "}\n";

    const wanted_d = "function f() {\n" ++
        "    return /* c */ <div />;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "function f() {\n" ++
        "    return /* c */ (\n" ++
        "        f(a)\n" ++
        "    );\n" ++
        "}\n";

    const wanted_e = "function f() {\n" ++
        "    return /* c */ f(a);\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_e, .wanted = wanted_e });
}

test "a JSX element with a comment keeps the parentheses its position needs" {
    const source_a = "x = (<div />) < 5;\n";

    try expect_javascript(&.{ .source = source_a, .wanted = source_a });

    const source_b = "x = (<div />) < 5;\n" ++
        "(<div />)();\n" ++
        "new (<div />)();\n" ++
        "x = (<div />).props;\n" ++
        "x = (<div />)[0];\n" ++
        "(<div />)`x`;\n" ++
        "x = (<div />) > 5;\n" ++
        "x = 5 < (<div />);\n" ++
        "x = (<></>) < 5;\n" ++
        "x = (<a></a>) < 5;\n" ++
        "function g() {\n" ++
        "    return (<div />);\n" ++
        "}\n" ++
        "x = (<div />);\n" ++
        "f((<div />));\n" ++
        "x = (<div />) + 1;\n" ++
        "x = (<div />) ? 1 : 0;\n" ++
        "x = (<div />)?.();\n" ++
        "class A extends (<div />) {}\n" ++
        "x = (<div />) <= 5;\n" ++
        "x = (<div>a</div>).props.children;\n" ++
        "x = [(<div />), (<span />)];\n" ++
        "x = a && (<div />);\n" ++
        "x = (<div />) && a;\n" ++
        "x = (<div />) instanceof A;\n" ++
        "x = (<div />)\n" ++
        "    .props;\n" ++
        "x = (<div />)();\n" ++
        "x = new (<div />);\n" ++
        "x = (/* c */ <div />) < 5;\n";

    const wanted_b = "x = (<div />) < 5;\n" ++
        "(<div />)();\n" ++
        "new (<div />)();\n" ++
        "x = (<div />).props;\n" ++
        "x = (<div />)[0];\n" ++
        "(<div />)`x`;\n" ++
        "x = <div /> > 5;\n" ++
        "x = 5 < <div />;\n" ++
        "x = (<></>) < 5;\n" ++
        "x = (<a></a>) < 5;\n" ++
        "function g() {\n" ++
        "    return <div />;\n" ++
        "}\n" ++
        "x = <div />;\n" ++
        "f(<div />);\n" ++
        "x = <div /> + 1;\n" ++
        "x = <div /> ? 1 : 0;\n" ++
        "x = (<div />)?.();\n" ++
        "class A extends (<div />) {}\n" ++
        "x = <div /> <= 5;\n" ++
        "x = (<div>a</div>).props.children;\n" ++
        "x = [<div />, <span />];\n" ++
        "x = a && <div />;\n" ++
        "x = <div /> && a;\n" ++
        "x = <div /> instanceof A;\n" ++
        "x = (<div />).props;\n" ++
        "x = (<div />)();\n" ++
        "x = new (<div />)();\n" ++
        "x = /* c */ (<div />) < 5;\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "class A extends (/* c */ <div />) {}\n";

    try expect_javascript(&.{ .source = source_c, .wanted = source_c });

    const source_d = "class A extends (<div />) {}\n" ++
        "x = (<div />)?.props;\n" ++
        "x = (<div />)!;\n" ++
        "x = (<div />) as any;\n" ++
        "(<div />)();\n" ++
        "new (<div />)();\n";

    try expect_tsx(&.{ .source = source_d, .wanted = source_d });

    const source_e = "class A extends (/* c */ <div />) {}\n" ++
        "x = (/* c */ <div />)?.props;\n";

    const wanted_e = "class A extends (/* c */ <div />) {}\n" ++
        "x = /* c */ (<div />)?.props;\n";

    try expect_tsx(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "class A extends (// c\n" ++
        "<div />) {}\n" ++
        "x = new (/* c */ <div />)();\n" ++
        "x = (/* c */ <div />)();\n";

    const wanted_f = "class A // c\n" ++
        "    extends (<div />) {}\n" ++
        "x = new (/* c */ <div />)();\n" ++
        "x = /* c */ (<div />)();\n";

    try expect_tsx(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "class A extends (/* c */ <></>) {}\n";

    try expect_tsx(&.{ .source = source_g, .wanted = source_g });
}

test "a comment in an import type stays inside its parentheses" {
    const source_a = "function f(a: import( // c\n" ++
        "\"a\").B) {}\n";

    const wanted_a = "function f(\n" ++
        "    a: import(// c\n" ++
        "    \"a\").B,\n" ++
        ") {}\n";

    try expect_typescript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "function f(a: typeof import( // c\n" ++
        "\"a\")) {}\n" ++
        "let x: { a: typeof import( // c\n" ++
        "\"a\") };\n";

    const wanted_b = "function f(\n" ++
        "    a: typeof import(// c\n" ++
        "    \"a\"),\n" ++
        ") {}\n" ++
        "let x: {\n" ++
        "    a: typeof import(// c\n" ++
        "    \"a\");\n" ++
        "};\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "function f(a: string, b: number, c: import( // c\n" ++
        "\"a\").B) {}\n";

    const wanted_c = "function f(\n" ++
        "    a: string,\n" ++
        "    b: number,\n" ++
        "    c: import(// c\n" ++
        "    \"a\").B,\n" ++
        ") {}\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "function f(a: import( // c\n" ++
        "\"a\")) {}\n" ++
        "type T = import( // c\n" ++
        "\"a\");\n" ++
        "type T = typeof import( // c\n" ++
        "\"a\");\n" ++
        "type T = import( // c\n" ++
        "\"a\").B;\n" ++
        "let x: typeof import( // c\n" ++
        "\"a\");\n";

    const wanted_d = "function f(\n" ++
        "    a: import(// c\n" ++
        "    \"a\"),\n" ++
        ") {}\n" ++
        "type T = import(// c\n" ++
        "\"a\");\n" ++
        "type T = typeof import(// c\n" ++
        "\"a\");\n" ++
        "type T = import(// c\n" ++
        "\"a\").B;\n" ++
        "let x: typeof import(// c\n" ++
        "\"a\");\n";

    try expect_typescript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "const x = import( // c\n" ++
        "\"a\");\n" ++
        "namespace N {\n" ++
        "    type T = import( // c\n" ++
        "    \"a\");\n" ++
        "}\n" ++
        "interface I {\n" ++
        "    a: import( // c\n" ++
        "    \"a\").B;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    let x: typeof import( // c\n" ++
        "    \"a\");\n" ++
        "}\n";

    const wanted_e = "const x = import(\n" ++
        "    // c\n" ++
        "    \"a\"\n" ++
        ");\n" ++
        "namespace N {\n" ++
        "    type T = import(// c\n" ++
        "    \"a\");\n" ++
        "}\n" ++
        "interface I {\n" ++
        "    a: import(// c\n" ++
        "    \"a\").B;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    let x: typeof import(// c\n" ++
        "    \"a\");\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "function f(a: import(\"a\").B, b: import( // c\n" ++
        "\"b\").C) {}\n" ++
        "type T = import( // c\n" ++
        "\"a\")<X>;\n" ++
        "let y: Array<import( // c\n" ++
        "\"a\").B>;\n";

    const wanted_f = "function f(\n" ++
        "    a: import(\"a\").B,\n" ++
        "    b: import(// c\n" ++
        "    \"b\").C,\n" ++
        ") {}\n" ++
        "type T = import(// c\n" ++
        "\"a\")<X>;\n" ++
        "let y: Array<\n" ++
        "    import(// c\n" ++
        "    \"a\").B\n" ++
        ">;\n";

    try expect_typescript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "function f(\n" ++
        "    a: import(// c\n" ++
        "    \"a\").B,\n" ++
        ") {}\n";

    try expect_typescript(&.{ .source = source_g, .wanted = source_g });

    const source_h = "function f() {\n" ++
        "    const x = import( // c\n" ++
        "    \"a\");\n" ++
        "}\n";

    const wanted_h = "function f() {\n" ++
        "    const x = import(\n" ++
        "        // c\n" ++
        "        \"a\"\n" ++
        "    );\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_h, .wanted = wanted_h });

    const source_i = "function f(a = import( // c\n" ++
        "\"a\")) {}\n";

    const wanted_i = "function f(\n" ++
        "    a = import(\n" ++
        "        // c\n" ++
        "        \"a\"\n" ++
        "    ),\n" ++
        ") {}\n";

    try expect_typescript(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "function f(a = g( // c\n" ++
        "\"a\")) {}\n" ++
        "let x: { a: import( // c\n" ++
        "\"a\").B };\n";

    const wanted_j = "function f(\n" ++
        "    a = g(\n" ++
        "        // c\n" ++
        "        \"a\",\n" ++
        "    ),\n" ++
        ") {}\n" ++
        "let x: {\n" ++
        "    a: import(// c\n" ++
        "    \"a\").B;\n" ++
        "};\n";

    try expect_typescript(&.{ .source = source_j, .wanted = wanted_j });

    const source_k = "function f(): import( // c\n" ++
        "\"a\").B {}\n" ++
        "let x: [import( // c\n" ++
        "\"a\").B];\n" ++
        "type T = import(/* c */ \"a\");\n" ++
        "type T = import(\n" ++
        "    // c\n" ++
        "    \"a\"\n" ++
        ");\n" ++
        "type U = import(/* 15 */\"a\"\n" ++
        ");\n";

    const wanted_k = "function f(): import(// c\n" ++
        "\"a\").B {}\n" ++
        "let x: [\n" ++
        "    import(// c\n" ++
        "    \"a\").B,\n" ++
        "];\n" ++
        "type T = import(/* c */ \"a\");\n" ++
        "type T = import(// c\n" ++
        "\"a\");\n" ++
        "type U = import(/* 15 */ \"a\");\n";

    try expect_typescript(&.{ .source = source_k, .wanted = wanted_k });
}

test "a comment in a loop header moves to where the header stays on one line" {
    const source_a = "for (x of\n" ++
        "y) {}\n" ++
        "for (\n" ++
        "const x of y) {}\n" ++
        "for (const x in\n" ++
        "y) {}\n" ++
        "async function f() {\n" ++
        "    for await (const x of\n" ++
        "y) {}\n" ++
        "}\n" ++
        "for (\n" ++
        "// c\n" ++
        "const x of y) {}\n" ++
        "for (const [aaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbb] of " ++
        "Object.entries(ccccccccccccccccccccccccc)) {}\n" ++
        "for (const x of\n" ++
        "y) {\n" ++
        "    z();\n" ++
        "}\n" ++
        "for (const x\n" ++
        "of y) {}\n" ++
        "for (const x of y\n" ++
        ") {}\n" ++
        "for (x /* c */ of\n" ++
        "y) {}\n" ++
        "for (;\n" ++
        ";) {}\n" ++
        "label: for (const x of\n" ++
        "y) {}\n" ++
        "for (const x of\n" ++
        "y) z();\n" ++
        "async function f() {\n" ++
        "    for await (\n" ++
        "        const x of y\n" ++
        "    ) {\n" ++
        "        z();\n" ++
        "    }\n" ++
        "}\n" ++
        "for (const { aaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbbb } of " ++
        "cccccccccccccccccccccccccccc) {}\n" ++
        "for (x in\n" ++
        "// c\n" ++
        "y);\n" ++
        "for (x of\n" ++
        "// c\n" ++
        "y);\n" ++
        "for (x in /* c */\n" ++
        "y) {}\n" ++
        "for (const x in\n" ++
        "    y) { // c\n" ++
        "}\n" ++
        "for (i = 0;\n" ++
        "// c\n" ++
        "i < n; i++);\n" ++
        "for (x in /*2a*/ //2b\n" ++
        "y); //2c\n" ++
        "for (const k in\n" ++
        "    obj) {\n" ++
        "    b(k);\n" ++
        "}\n" ++
        "for (x of\n" ++
        "    // c\n" ++
        "    y);\n" ++
        "for (x in /* c */ y) {\n" ++
        "}\n" ++
        "for (const x in y) {\n" ++
        "    // c\n" ++
        "}\n" ++
        "for (\n" ++
        "    i = 0;\n" ++
        "    // c\n" ++
        "    i < n;\n" ++
        "    i++\n" ++
        ");\n" ++
        "for (const k in obj) {\n" ++
        "    b(k);\n" ++
        "}\n";

    const wanted_a = "for (x of y) {\n" ++
        "}\n" ++
        "for (const x of y) {\n" ++
        "}\n" ++
        "for (const x in y) {\n" ++
        "}\n" ++
        "async function f() {\n" ++
        "    for await (const x of y) {\n" ++
        "    }\n" ++
        "}\n" ++
        "// c\n" ++
        "for (const x of y) {\n" ++
        "}\n" ++
        "for (const [aaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbb] of Object.entries(\n" ++
        "    ccccccccccccccccccccccccc,\n" ++
        ")) {\n" ++
        "}\n" ++
        "for (const x of y) {\n" ++
        "    z();\n" ++
        "}\n" ++
        "for (const x of y) {\n" ++
        "}\n" ++
        "for (const x of y) {\n" ++
        "}\n" ++
        "for (x /* c */ of y) {\n" ++
        "}\n" ++
        "for (;;) {}\n" ++
        "label: for (const x of y) {\n" ++
        "}\n" ++
        "for (const x of y) z();\n" ++
        "async function f() {\n" ++
        "    for await (const x of y) {\n" ++
        "        z();\n" ++
        "    }\n" ++
        "}\n" ++
        "for (const {\n" ++
        "    aaaaaaaaaaaaaaaaaaaa,\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "} of cccccccccccccccccccccccccccc) {\n" ++
        "}\n" ++
        "// c\n" ++
        "for (x in y);\n" ++
        "// c\n" ++
        "for (x of y);\n" ++
        "for (x /* c */ in y) {\n" ++
        "}\n" ++
        "for (const x in y) {\n" ++
        "    // c\n" ++
        "}\n" ++
        "for (\n" ++
        "    i = 0;\n" ++
        "    // c\n" ++
        "    i < n;\n" ++
        "    i++\n" ++
        ");\n" ++
        "for (x /*2a*/ in y); //2b //2c\n" ++
        "for (const k in obj) {\n" ++
        "    b(k);\n" ++
        "}\n" ++
        "// c\n" ++
        "for (x of y);\n" ++
        "for (x in /* c */ y) {\n" ++
        "}\n" ++
        "for (const x in y) {\n" ++
        "    // c\n" ++
        "}\n" ++
        "for (\n" ++
        "    i = 0;\n" ++
        "    // c\n" ++
        "    i < n;\n" ++
        "    i++\n" ++
        ");\n" ++
        "for (const k in obj) {\n" ++
        "    b(k);\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "for (const x of\n" ++
        "y as any[]) {}\n";

    const wanted_b = "for (const x of y as any[]) {\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a comment before the brace of a body moves into the body" {
    const source_a = "if (a) // c\n" ++
        "{\n" ++
        "    b();\n" ++
        "}\n" ++
        "while (a) // c\n" ++
        "{\n" ++
        "    b();\n" ++
        "}\n" ++
        "function f() // c\n" ++
        "{\n" ++
        "    b();\n" ++
        "}\n" ++
        "class A // c\n" ++
        "{\n" ++
        "    m() {}\n" ++
        "}\n" ++
        "x = function () // c\n" ++
        "{\n" ++
        "    b();\n" ++
        "};\n" ++
        "if (a) {\n" ++
        "    b();\n" ++
        "} else // c\n" ++
        "{\n" ++
        "    d();\n" ++
        "}\n" ++
        "try // c\n" ++
        "{\n" ++
        "    b();\n" ++
        "} catch (e) {}\n" ++
        "for (;;) // c\n" ++
        "{\n" ++
        "    b();\n" ++
        "}\n" ++
        "do // c\n" ++
        "{\n" ++
        "    b();\n" ++
        "} while (a);\n" ++
        "switch (a) // c\n" ++
        "{\n" ++
        "    case 1:\n" ++
        "        b();\n" ++
        "}\n" ++
        "try {\n" ++
        "    b();\n" ++
        "} catch (e) // c\n" ++
        "{\n" ++
        "    d();\n" ++
        "}\n" ++
        "try {\n" ++
        "    b();\n" ++
        "} finally // c\n" ++
        "{\n" ++
        "    d();\n" ++
        "}\n" ++
        "x = () => // c\n" ++
        "{\n" ++
        "    b();\n" ++
        "};\n";

    const wanted_a = "if (a) {\n" ++
        "    // c\n" ++
        "    b();\n" ++
        "}\n" ++
        "while (a) {\n" ++
        "    // c\n" ++
        "    b();\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    // c\n" ++
        "    b();\n" ++
        "}\n" ++
        "class A {\n" ++
        "    // c\n" ++
        "    m() {}\n" ++
        "}\n" ++
        "x = function () {\n" ++
        "    // c\n" ++
        "    b();\n" ++
        "};\n" ++
        "if (a) {\n" ++
        "    b();\n" ++
        "} // c\n" ++
        "else {\n" ++
        "    d();\n" ++
        "}\n" ++
        "try {\n" ++
        "    // c\n" ++
        "    b();\n" ++
        "} catch (e) {}\n" ++
        "for (;;) // c\n" ++
        "{\n" ++
        "    b();\n" ++
        "}\n" ++
        "do // c\n" ++
        "{\n" ++
        "    b();\n" ++
        "} while (a);\n" ++
        "switch (\n" ++
        "    a // c\n" ++
        ") {\n" ++
        "    case 1:\n" ++
        "        b();\n" ++
        "}\n" ++
        "try {\n" ++
        "    b();\n" ++
        "} catch (e) {\n" ++
        "    // c\n" ++
        "    d();\n" ++
        "}\n" ++
        "try {\n" ++
        "    b();\n" ++
        "} finally {\n" ++
        "    // c\n" ++
        "    d();\n" ++
        "}\n" ++
        "x = () =>\n" ++
        "    // c\n" ++
        "    {\n" ++
        "        b();\n" ++
        "    };\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class A {\n" ++
        "    m() // c\n" ++
        "    {\n" ++
        "        b();\n" ++
        "    }\n" ++
        "}\n" ++
        "if (a) /* c */\n" ++
        "{\n" ++
        "    b();\n" ++
        "}\n" ++
        "if (a) // c\n" ++
        "// d\n" ++
        "{\n" ++
        "    b();\n" ++
        "}\n" ++
        "if (a) // c\n" ++
        "{}\n" ++
        "if (a) // c\n" ++
        "    b();\n" ++
        "if (a) // c\n" ++
        "{\n" ++
        "    // d\n" ++
        "    b();\n" ++
        "}\n" ++
        "if (a) {\n" ++
        "} else if (b) // c\n" ++
        "{\n" ++
        "    d();\n" ++
        "}\n" ++
        "if (a) // c\n" ++
        "{\n" ++
        "    b();\n" ++
        "} else {\n" ++
        "    d();\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    if (a) // c\n" ++
        "    {\n" ++
        "        b();\n" ++
        "    }\n" ++
        "}\n" ++
        "x = { m() // c\n" ++
        "{\n" ++
        "    b();\n" ++
        "} };\n" ++
        "label: // c\n" ++
        "{\n" ++
        "    b();\n" ++
        "}\n" ++
        "for (var i = 0; i < n; i++) // Read DOM\n" ++
        "{\n" ++
        "    b(i);\n" ++
        "}\n" ++
        "for (var i = 0; i < n; i++) // Read DOM\n" ++
        "  { b(i); }\n" ++
        "while (i < n) // c\n" ++
        "  { b(i); }\n" ++
        "if (a) // c\n" ++
        "  { b(); }\n";

    const wanted_b = "class A {\n" ++
        "    m() {\n" ++
        "        // c\n" ++
        "        b();\n" ++
        "    }\n" ++
        "}\n" ++
        "if (a) {\n" ++
        "    /* c */\n" ++
        "    b();\n" ++
        "}\n" ++
        "if (a) {\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "    b();\n" ++
        "}\n" ++
        "if (a) {\n" ++
        "    // c\n" ++
        "}\n" ++
        "if (a)\n" ++
        "    // c\n" ++
        "    b();\n" ++
        "if (a) {\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "    b();\n" ++
        "}\n" ++
        "if (a) {\n" ++
        "} else if (b) {\n" ++
        "    // c\n" ++
        "    d();\n" ++
        "}\n" ++
        "if (a) {\n" ++
        "    // c\n" ++
        "    b();\n" ++
        "} else {\n" ++
        "    d();\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    if (a) {\n" ++
        "        // c\n" ++
        "        b();\n" ++
        "    }\n" ++
        "}\n" ++
        "x = {\n" ++
        "    m() {\n" ++
        "        // c\n" ++
        "        b();\n" ++
        "    },\n" ++
        "};\n" ++
        "// c\n" ++
        "label: {\n" ++
        "    b();\n" ++
        "}\n" ++
        "for (\n" ++
        "    var i = 0;\n" ++
        "    i < n;\n" ++
        "    i++ // Read DOM\n" ++
        ") {\n" ++
        "    b(i);\n" ++
        "}\n" ++
        "for (\n" ++
        "    var i = 0;\n" ++
        "    i < n;\n" ++
        "    i++ // Read DOM\n" ++
        ") {\n" ++
        "    b(i);\n" ++
        "}\n" ++
        "while (i < n) {\n" ++
        "    // c\n" ++
        "    b(i);\n" ++
        "}\n" ++
        "if (a) {\n" ++
        "    // c\n" ++
        "    b();\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "function f(): void // c\n" ++
        "{\n" ++
        "    b();\n" ++
        "}\n";

    const wanted_c = "function f(): void {\n" ++
        "    // c\n" ++
        "    b();\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });
}

test "a comment before a pattern parameter breaks the parameters" {
    const source_a = "const g = (\n" ++
        "{ node } = {}) => a;\n";

    const wanted_a = "const g = ({ node } = {}) => a;\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "function g(\n" ++
        "{ node } = {} /* , options */) { return a; }\n" ++
        "f((\n" ++
        "{ node } /* , options */) => a);\n";

    const wanted_b = "function g({ node } = {} /* , options */) {\n" ++
        "    return a;\n" ++
        "}\n" ++
        "f(({ node } /* , options */) => a);\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "const g = (\n" ++
        "{ node } /* , options */) => a;\n" ++
        "f((\n" ++
        "{ node } = {} /* , options */) => a);\n";

    const wanted_c = "const g = ({ node } /* , options */) => a;\n" ++
        "f(({ node } = {} /* , options */) => a);\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "const g = (\n" ++
        "{ node } = {} /* , options */) => a;\n";

    const wanted_d = "const g = ({ node } = {} /* , options */) => a;\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "const g = (\n" ++
        "{ node }: Props = {} /* , options */) => a;\n";

    const wanted_e = "const g = ({ node }: Props = {} /* , options */) => a;\n";

    try expect_typescript(&.{ .source = source_e, .wanted = wanted_e });
}

test "a comment in the arguments of require follows the statement" {
    const source = "x = require(\n" ++
        "    \"a\",\n" ++
        "    // c\n" ++
        ");\n" ++
        "x = require(\n" ++
        "    \"a\", // c\n" ++
        ");\n" ++
        "x = require(\n" ++
        "    // c\n" ++
        "    \"a\",\n" ++
        ");\n" ++
        "const m = require(\n" ++
        "    \"./module\", // why\n" ++
        ");\n" ++
        "x = require(\n" ++
        "// c\n" ++
        "\"a\");\n" ++
        "x = require(\"a\"\n" ++
        "// c\n" ++
        ");\n";

    const wanted = "x = require(\"a\");\n" ++
        "// c\n" ++
        "x = require(\"a\"); // c\n" ++
        "x = require(// c\n" ++
        "\"a\");\n" ++
        "const m = require(\"./module\"); // why\n" ++
        "x = require(// c\n" ++
        "\"a\");\n" ++
        "x = require(\"a\");\n" ++
        "// c\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a block comment that ends a line after an operator joins the operand" {
    const source_a = "x = [a, /* c */\n" ++
        "b];\n" ++
        "f = () => /* c */\n" ++
        "b;\n" ++
        "x = /* c */\n" ++
        "b;\n" ++
        "f(a, /* c */\n" ++
        "b);\n" ++
        "x = a ? b : /* c */\n" ++
        "c;\n" ++
        "x = a ? /* c */ b : c;\n" ++
        "x = { a: /* c */\n" ++
        "b };\n" ++
        "x = !/* c */\n" ++
        "b;\n" ++
        "const f = () => a || /* c */\n" ++
        "b;\n" ++
        "x = a || /* c */\n" ++
        "f(b);\n" ++
        "class A {\n" ++
        "    x = a || /* c */\n" ++
        "    b;\n" ++
        "}\n" ++
        "x = a ? /* c */\n" ++
        "b : c;\n" ++
        "x = a || /** c */\n" ++
        "b;\n" ++
        "x = a < /* c */\n" ++
        "b;\n" ++
        "x = a || /* c\n" ++
        "d */\n" ++
        "b;\n" ++
        "x = `${a || /* c */\n" ++
        "b}`;\n";

    const wanted_a = "x = [a /* c */, b];\n" ++
        "f = () => /* c */ b;\n" ++
        "x = /* c */ b;\n" ++
        "f(a /* c */, b);\n" ++
        "x = a ? b : /* c */ c;\n" ++
        "x = a ? /* c */ b : c;\n" ++
        "x = { a /* c */: b };\n" ++
        "x = !(/* c */ b);\n" ++
        "const f = () => a /* c */ || b;\n" ++
        "x = a /* c */ || f(b);\n" ++
        "class A {\n" ++
        "    x = a /* c */ || b;\n" ++
        "}\n" ++
        "x = a ? /* c */ b : c;\n" ++
        "x = a /** c */ || b;\n" ++
        "x = a /* c */ < b;\n" ++
        "x =\n" ++
        "    a /* c\n" ++
        "d */ || b;\n" ++
        "x = `${a /* c */ || b}`;\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "const x: number = a || /* c */\n" ++
        "b;\n";

    const wanted_b = "const x: number = a /* c */ || b;\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a comment that opens an arrow body in parentheses stays above the body" {
    const source_a = "x.then(() => (\n" ++
        "// c\n" ++
        "a = b\n" ++
        "));\n" ++
        "const f = () => (\n" ++
        "/* c */\n" ++
        "a = b\n" ++
        ");\n";

    const wanted_a = "x.then(\n" ++
        "    () =>\n" ++
        "        // c\n" ++
        "        (a = b),\n" ++
        ");\n" ++
        "const f = () =>\n" ++
        "    /* c */\n" ++
        "    (a = b);\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "const f = () => (\n" ++
        "// c\n" ++
        "a = b\n" ++
        ");\n";

    const wanted_b = "const f = () =>\n" ++
        "    // c\n" ++
        "    (a = b);\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "const f = () => (\n" ++
        "// c\n" ++
        "a ? b : c\n" ++
        ");\n";

    const wanted_c = "const f = () =>\n" ++
        "    // c\n" ++
        "    a ? b : c;\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "const f = () => (\n" ++
        "// c\n" ++
        "a, b\n" ++
        ");\n";

    const wanted_d = "const f = () =>\n" ++
        "    (\n" ++
        "        // c\n" ++
        "        a, b\n" ++
        "    );\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });
}

test "a comment before the operand of a unary operator stays with the operand" {
    const source_a = "function f() {\n" ++
        "    return (\n" ++
        "        // c\n" ++
        "        a, (b as number)\n" ++
        "    );\n" ++
        "}\n";

    const wanted_a = "function f() {\n" ++
        "    return (\n" ++
        "        // c\n" ++
        "        a, b as number\n" ++
        "    );\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "function f() {\n" ++
        "    return (\n" ++
        "        // c\n" ++
        "        a, b\n" ++
        "    );\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = source_b });

    const source_c = "function f(): number {\n" ++
        "    return (\n" ++
        "        a, b as number\n" ++
        "    );\n" ++
        "}\n";

    const wanted_c = "function f(): number {\n" ++
        "    return a, b as number;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "function f() {\n" ++
        "    return (\n" ++
        "        // c\n" ++
        "        a, b as number\n" ++
        "    );\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_d, .wanted = source_d });
}

test "a block comment that ends a condition counts toward its width" {
    const source_a = "if (\n" ++
        "    key.value === clauseName &&\n" ++
        "    typeof value.value === \"string\" /* careful: `.value` MUST be a string 1) " ++
        "because a when clause is string */\n" ++
        ") {\n" ++
        "    f();\n" ++
        "}\n" ++
        "if (\n" ++
        "    key.value === clauseName &&\n" ++
        "    typeof value.value === \"string\" /* c1 */ /* careful: `.value` MUST be a " ++
        "string 1) because */\n" ++
        ") {\n" ++
        "    f();\n" ++
        "}\n" ++
        "f(\n" ++
        "    key.value === clauseName &&\n" ++
        "        typeof value.value === \"string\" /* careful: `.value` MUST be a string 1) " ++
        "because a when clause is string */,\n" ++
        ");\n" ++
        "if (\n" ++
        "    key.value === clauseName &&\n" ++
        "    typeof value.value === \"string\" // careful: `.value` MUST be a string 1) " ++
        "because a when clause is string\n" ++
        ") {\n" ++
        "    f();\n" ++
        "}\n" ++
        "x = key.value === clauseName && typeof value.value === \"string\" /* careful: " ++
        "`.value` MUST be a string 1) because a when clause is string */;\n" ++
        "if (typeof value.value === \"string\" /* careful: `.value` MUST be a string 1) " ++
        "because a when clause is string */) {\n" ++
        "    f();\n" ++
        "}\n" ++
        "if (\n" ++
        "    key.value === clauseName &&\n" ++
        "    typeof value.value === \"string\" /* careful: `.value` MUST be a string 1) " ++
        "because a when clause is string */ &&\n" ++
        "    b\n" ++
        ") {\n" ++
        "    f();\n" ++
        "}\n" ++
        "if (\n" ++
        "    key.value === clauseName &&\n" ++
        "    typeof value.value === " ++
        "\"strinxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxg\" /* c */\n" ++
        ") {\n" ++
        "    f();\n" ++
        "}\n" ++
        "while (\n" ++
        "    key.value === clauseName &&\n" ++
        "    typeof value.value === \"string\" /* careful: `.value` MUST be a string 1) " ++
        "because a when clause is string */\n" ++
        ") {\n" ++
        "    f();\n" ++
        "}\n";

    const wanted_a = "if (\n" ++
        "    key.value === clauseName &&\n" ++
        "    typeof value.value ===\n" ++
        "        \"string\" /* careful: `.value` MUST be a string 1) because a when clause " ++
        "is string */\n" ++
        ") {\n" ++
        "    f();\n" ++
        "}\n" ++
        "if (\n" ++
        "    key.value === clauseName &&\n" ++
        "    typeof value.value ===\n" ++
        "        \"string\" /* c1 */ /* careful: `.value` MUST be a string 1) because */\n" ++
        ") {\n" ++
        "    f();\n" ++
        "}\n" ++
        "f(\n" ++
        "    key.value === clauseName &&\n" ++
        "        typeof value.value ===\n" ++
        "            \"string\" /* careful: `.value` MUST be a string 1) because a when " ++
        "clause is string */,\n" ++
        ");\n" ++
        "if (\n" ++
        "    key.value === clauseName &&\n" ++
        "    typeof value.value === \"string\" // careful: `.value` MUST be a string 1) " ++
        "because a when clause is string\n" ++
        ") {\n" ++
        "    f();\n" ++
        "}\n" ++
        "x =\n" ++
        "    key.value === clauseName &&\n" ++
        "    typeof value.value ===\n" ++
        "        \"string\" /* careful: `.value` MUST be a string 1) because a when clause " ++
        "is string */;\n" ++
        "if (\n" ++
        "    typeof value.value ===\n" ++
        "    \"string\" /* careful: `.value` MUST be a string 1) because a when clause is " ++
        "string */\n" ++
        ") {\n" ++
        "    f();\n" ++
        "}\n" ++
        "if (\n" ++
        "    key.value === clauseName &&\n" ++
        "    typeof value.value ===\n" ++
        "        \"string\" /* careful: `.value` MUST be a string 1) because a when clause " ++
        "is string */ &&\n" ++
        "    b\n" ++
        ") {\n" ++
        "    f();\n" ++
        "}\n" ++
        "if (\n" ++
        "    key.value === clauseName &&\n" ++
        "    typeof value.value ===\n" ++
        "        \"strinxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxg\" /* c " ++
        "*/\n" ++
        ") {\n" ++
        "    f();\n" ++
        "}\n" ++
        "while (\n" ++
        "    key.value === clauseName &&\n" ++
        "    typeof value.value ===\n" ++
        "        \"string\" /* careful: `.value` MUST be a string 1) because a when clause " ++
        "is string */\n" ++
        ") {\n" ++
        "    f();\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "function g() {\n" ++
        "    return (\n" ++
        "        key.value === clauseName &&\n" ++
        "        typeof value.value === \"string\" /* careful: `.value` MUST be a string 1) " ++
        "because a when clause is string */\n" ++
        "    );\n" ++
        "}\n" ++
        "x =\n" ++
        "    key.value === clauseName &&\n" ++
        "    typeof value.value === \"string\" /* careful: `.value` MUST be a string 1) " ++
        "because a when clause is string */ &&\n" ++
        "    b;\n";

    const wanted_b = "function g() {\n" ++
        "    return (\n" ++
        "        key.value === clauseName &&\n" ++
        "        typeof value.value ===\n" ++
        "            \"string\" /* careful: `.value` MUST be a string 1) because a when " ++
        "clause is string */\n" ++
        "    );\n" ++
        "}\n" ++
        "x =\n" ++
        "    key.value === clauseName &&\n" ++
        "    typeof value.value ===\n" ++
        "        \"string\" /* careful: `.value` MUST be a string 1) because a when clause " ++
        "is string */ &&\n" ++
        "    b;\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a block comment that opens a header joins the header" {
    const source_a = "const a = [ /*rim*/\n" ++
        "    1, 2, 3,\n" ++
        "];\n" ++
        "x = a[\n" ++
        "b /* c */\n" ++
        "];\n" ++
        "const o = { /* c */\n" ++
        "    a: 1 };\n" ++
        "f(a /* c */\n" ++
        ");\n";

    const wanted_a = "const a = [/*rim*/ 1, 2, 3];\n" ++
        "x = a[b /* c */];\n" ++
        "const o = {\n" ++
        "    /* c */\n" ++
        "    a: 1,\n" ++
        "};\n" ++
        "f(a /* c */);\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "const a = [ /* c */\n" ++
        "    x, y,\n" ++
        "];\n" ++
        "if (/* c */\n" ++
        "    a) {\n" ++
        "    f();\n" ++
        "}\n" ++
        "while (/* c */\n" ++
        "    a) {\n" ++
        "    f();\n" ++
        "}\n" ++
        "try {\n" ++
        "} catch (/* c */\n" ++
        "    err) {}\n" ++
        "switch (/* c */\n" ++
        "    a) {\n" ++
        "}\n" ++
        "f(/* c */\n" ++
        "    a);\n" ++
        "if (a /* c */\n" ++
        ") {\n" ++
        "    f();\n" ++
        "}\n";

    const wanted_b = "const a = [/* c */ x, y];\n" ++
        "if (/* c */ a) {\n" ++
        "    f();\n" ++
        "}\n" ++
        "while (/* c */ a) {\n" ++
        "    f();\n" ++
        "}\n" ++
        "try {\n" ++
        "} catch (\n" ++
        "    /* c */\n" ++
        "    err\n" ++
        ") {}\n" ++
        "switch (/* c */ a) {\n" ++
        "}\n" ++
        "f(/* c */ a);\n" ++
        "if (a /* c */) {\n" ++
        "    f();\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a block comment that opens a one line mapped type stays inside it" {
    const source_a = "const o = { /* c */ [key]: 1 };\n";

    try expect_javascript(&.{ .source = source_a, .wanted = source_a });

    const source_b = "type M<T> = { /* c */ [K in keyof T]: T[K] };\n" ++
        "type M<T> = {\n" ++
        "    /* c */ [K in keyof T]: T[K];\n" ++
        "};\n" ++
        "type M<T> = { /* c */ readonly [K in keyof T]: T[K] };\n" ++
        "interface I { /* c */ [k: string]: number }\n";

    const wanted_b = "type M<T> = { [/* c */ K in keyof T]: T[K] };\n" ++
        "type M<T> = {\n" ++
        "    /* c */ [K in keyof T]: T[K];\n" ++
        "};\n" ++
        "type M<T> = { /* c */ readonly [K in keyof T]: T[K] };\n" ++
        "interface I {\n" ++
        "    /* c */ [k: string]: number;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a block comment before an element leaves the element its own layout" {
    const source_a = "const a = [[1, 2], [3, 4]];\n";

    const wanted_a = "const a = [\n" ++
        "    [1, 2],\n" ++
        "    [3, 4],\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "const a = [/* c */ [1, 2], [3, 4]];\n";

    const wanted_b = "const a = [\n" ++
        "    /* c */ [1, 2],\n" ++
        "    [3, 4],\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "const a = [/* c */ 1, 2];\n";

    try expect_javascript(&.{ .source = source_c, .wanted = source_c });

    const source_d = "const a = [x, /* c */ y];\n" ++
        "f(/* c */ [1, 2], [3, 4]);\n" ++
        "const o = { /* c */ a: [1, 2], b: 1 };\n";

    try expect_javascript(&.{ .source = source_d, .wanted = source_d });

    const source_e = "const a = [/* c */ { a: 1 }, { b: 2 }];\n";

    try expect_javascript(&.{ .source = source_e, .wanted = source_e });

    const source_f = "const a = [/* c */ \"x\", \"y\"];\n";

    try expect_javascript(&.{ .source = source_f, .wanted = source_f });

    const source_g = "const a = [[1, 2], /* c */ [3, 4]];\n";

    const wanted_g = "const a = [\n" ++
        "    [1, 2],\n" ++
        "    /* c */ [3, 4],\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "const a = [{ a: 1, b: 2 }, /* c */ { a: 3, b: 4 }];\n";

    const wanted_h = "const a = [\n" ++
        "    { a: 1, b: 2 },\n" ++
        "    /* c */ { a: 3, b: 4 },\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_h, .wanted = wanted_h });
}

test "a line comment inside brackets goes where biome attaches it" {
    const source_a = "const o = { [\n" ++
        "key\n" ++
        "]: 1 };\n" ++
        "class C {\n" ++
        "    [\n" ++
        "        Symbol.iterator\n" ++
        "    ]() {}\n" ++
        "}\n" ++
        "const { [\n" ++
        "key\n" ++
        "]: v } = o;\n";

    const wanted_a = "const o = { [key]: 1 };\n" ++
        "class C {\n" ++
        "    [Symbol.iterator]() {}\n" ++
        "}\n" ++
        "const { [key]: v } = o;\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "const o = { [\n" ++
        "a + b\n" ++
        "]: 1 };\n";

    const wanted_b = "const o = { [a + b]: 1 };\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "const o = { [\n" ++
        "\"x\"\n" ++
        "]() {} };\n" ++
        "class C {\n" ++
        "    get [\n" ++
        "        k\n" ++
        "    ]() {\n" ++
        "        return 1;\n" ++
        "    }\n" ++
        "}\n";

    const wanted_c = "const o = { [\"x\"]() {} };\n" ++
        "class C {\n" ++
        "    get [k]() {\n" ++
        "        return 1;\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "class C {\n" ++
        "    [\n" ++
        "        k\n" ++
        "    ] = 1;\n" ++
        "}\n" ++
        "const o = {\n" ++
        "    [\n" ++
        "        // c\n" ++
        "        key\n" ++
        "    ]: 1,\n" ++
        "};\n";

    const wanted_d = "class C {\n" ++
        "    [k] = 1;\n" ++
        "}\n" ++
        "const o = {\n" ++
        "    [// c\n" ++
        "    key]: 1,\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "const o = { [someVeryLongFunctionName(argumentNumberOne, " ++
        "argumentNumberTwo, argumentThree)]: valueExpression };\n" ++
        "x = [\n" ++
        "    1,\n" ++
        "    2\n" ++
        "];\n" ++
        "const [\n" ++
        "a\n" ++
        "] = b;\n" ++
        "y = [\n" ++
        "    // c\n" ++
        "    a\n" ++
        "];\n";

    const wanted_e = "const o = {\n" ++
        "    [someVeryLongFunctionName(argumentNumberOne, argumentNumberTwo, " ++
        "argumentThree)]:\n" ++
        "        valueExpression,\n" ++
        "};\n" ++
        "x = [1, 2];\n" ++
        "const [a] = b;\n" ++
        "y = [\n" ++
        "    // c\n" ++
        "    a,\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "const o = {\n" ++
        "    a: 1,\n" ++
        "    [\n" ++
        "        b\n" ++
        "    ]: 2,\n" ++
        "};\n" ++
        "x = { [\n" ++
        "key\n" ++
        "]: 1, y: [\n" ++
        "1,\n" ++
        "2\n" ++
        "] };\n" ++
        "class C {\n" ++
        "    [\n" ++
        "        key\n" ++
        "    ] = 1;\n" ++
        "}\n";

    const wanted_f = "const o = {\n" ++
        "    a: 1,\n" ++
        "    [b]: 2,\n" ++
        "};\n" ++
        "x = { [key]: 1, y: [1, 2] };\n" ++
        "class C {\n" ++
        "    [key] = 1;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "const o = {\n" ++
        "    get [\n" ++
        "        key\n" ++
        "    ]() {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        "};\n" ++
        "function f({ [\n" ++
        "    k\n" ++
        "]: v }) {}\n";

    const wanted_g = "const o = {\n" ++
        "    get [key]() {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        "};\n" ++
        "function f({ [k]: v }) {}\n";

    try expect_javascript(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "const o = { [aVeryLongFunctionNameForTheKey(argumentNumberOne, " ++
        "argumentNumberTwo, argumentThree)]: 1 };\n";

    const wanted_h = "const o = {\n" ++
        "    [aVeryLongFunctionNameForTheKey(\n" ++
        "        argumentNumberOne,\n" ++
        "        argumentNumberTwo,\n" ++
        "        argumentThree,\n" ++
        "    )]: 1,\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_h, .wanted = wanted_h });

    const source_i = "const o = { k: [\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "    cccccccccccccccccccccccccccccccccc,\n" ++
        "] };\n" ++
        "const { [\n" ++
        "    k\n" ++
        "]: v } = o;\n" ++
        "x = {\n" ++
        "    [\n" ++
        "        a\n" ++
        "    ]: 1,\n" ++
        "    [\n" ++
        "        b\n" ++
        "    ]: 2,\n" ++
        "};\n" ++
        "f(a[0\n" ++
        "]);\n" ++
        "f(a[\n" ++
        "0]);\n" ++
        "expect(x).toContain(y[\n" ++
        "2]);\n" ++
        "ids.add(String(row[\n" ++
        "0]));\n" ++
        "f(a[\n" ++
        "1n]);\n" ++
        "x = a[\n" ++
        "b\n" ++
        "];\n" ++
        "x = a[b\n" ++
        "];\n" ++
        "x = a?.[\n" ++
        "b\n" ++
        "];\n" ++
        "f(a[\n" ++
        "b\n" ++
        "]);\n" ++
        "a[\n" ++
        "b\n" ++
        "] = 1;\n" ++
        "x = a[\n" ++
        "\"k\"\n" ++
        "];\n" ++
        "x = a[\n" ++
        "b.c\n" ++
        "];\n" ++
        "x = a[\n" ++
        "f(b)\n" ++
        "];\n" ++
        "x = a[\n" ++
        "-1\n" ++
        "];\n" ++
        "x = a[\n" ++
        "0\n" ++
        "][\n" ++
        "1\n" ++
        "];\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxx = aaaaaaaaaaaaaaaaaaaa[bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb " ++
        "+ cccccccccccccccccccccc];\n" ++
        "x = a[\n" ++
        "// c\n" ++
        "b\n" ++
        "];\n";

    const wanted_i = "const o = {\n" ++
        "    k: [\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "        cccccccccccccccccccccccccccccccccc,\n" ++
        "    ],\n" ++
        "};\n" ++
        "const { [k]: v } = o;\n" ++
        "x = {\n" ++
        "    [a]: 1,\n" ++
        "    [b]: 2,\n" ++
        "};\n" ++
        "f(a[0]);\n" ++
        "f(a[0]);\n" ++
        "expect(x).toContain(y[2]);\n" ++
        "ids.add(String(row[0]));\n" ++
        "f(a[1n]);\n" ++
        "x = a[b];\n" ++
        "x = a[b];\n" ++
        "x = a?.[b];\n" ++
        "f(a[b]);\n" ++
        "a[b] = 1;\n" ++
        "x = a[\"k\"];\n" ++
        "x = a[b.c];\n" ++
        "x = a[f(b)];\n" ++
        "x = a[-1];\n" ++
        "x = a[0][1];\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxx =\n" ++
        "    aaaaaaaaaaaaaaaaaaaa[bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + " ++
        "cccccccccccccccccccccc];\n" ++
        "x =\n" ++
        "    // c\n" ++
        "    a[b];\n";

    try expect_javascript(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "const v = obj[\n" ++
        "key\n" ++
        "];\n" ++
        "f(a[\n" ++
        "0\n" ++
        "], b);\n" ++
        "x = a[\n" ++
        "0.5\n" ++
        "];\n" ++
        "g = () => a[\n" ++
        "b\n" ++
        "];\n" ++
        "f(a[\n" ++
        "2n\n" ++
        "]);\n" ++
        "x = a[\n" ++
        "b\n" ++
        "].c;\n" ++
        "x = a?.[\n" ++
        "0\n" ++
        "];\n" ++
        "x = [\n" ++
        "a\n" ++
        "];\n";

    const wanted_j = "const v = obj[key];\n" ++
        "f(a[0], b);\n" ++
        "x = a[0.5];\n" ++
        "g = () => a[b];\n" ++
        "f(a[2n]);\n" ++
        "x = a[b].c;\n" ++
        "x = a?.[0];\n" ++
        "x = [a];\n";

    try expect_javascript(&.{ .source = source_j, .wanted = wanted_j });

    const source_k = "x = <a></ /* c */ a>;\n" ++
        "x = <a></a /* c */>;\n" ++
        "x = <></ /* c */>;\n" ++
        "x = <a.b></ /* c */ a.b>;\n" ++
        "x = <a></ // c\n" ++
        "a>;\n" ++
        "x = <a></a // c\n" ++
        ">;\n" ++
        "x = <a:b></ /* c */ a:b>;\n" ++
        "x = <a /* c */></a>;\n" ++
        "x = <a>text</ /* c */ a>;\n" ++
        "x = <a></a/* c */ >;\n" ++
        "x = <a></ /* c */ /* d */ a>;\n" ++
        "x = <a.b></a.b /* c */>;\n" ++
        "x = <></ // c\n" ++
        ">;\n" ++
        "x = <a b=\"1\">\n" ++
        "    <c />\n" ++
        "</ /* c */ a>;\n";

    const wanted_k = "x = <a></ /* c */ a>;\n" ++
        "x = <a></a /* c */>;\n" ++
        "x = <></ /* c */>;\n" ++
        "x = <a.b></ /* c */ a.b>;\n" ++
        "x = (\n" ++
        "    <a></\n" ++
        "        // c\n" ++
        "        a\n" ++
        "    >\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a></a // c\n" ++
        "    >\n" ++
        ");\n" ++
        "x = <a:b></ /* c */ a:b>;\n" ++
        "x = <a /* c */></a>;\n" ++
        "x = <a>text</ /* c */ a>;\n" ++
        "x = <a></a /* c */>;\n" ++
        "x = <a></ /* c */ /* d */ a>;\n" ++
        "x = <a.b></a.b /* c */>;\n" ++
        "x = (\n" ++
        "    <></\n" ++
        "        // c\n" ++
        "    >\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a b=\"1\">\n" ++
        "        <c />\n" ++
        "    </ /* c */ a>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_k, .wanted = wanted_k });

    const source_l = "interface I {\n" ++
        "    [\n" ++
        "        k: string\n" ++
        "    ]: number;\n" ++
        "}\n" ++
        "type M<T> = {\n" ++
        "    // c\n" ++
        "    [\n" ++
        "        K in keyof T\n" ++
        "    ]: T[K];\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    [\n" ++
        "        k: string\n" ++
        "    ]: number;\n" ++
        "};\n" ++
        "type M<T> = {\n" ++
        "    /* c */\n" ++
        "    [\n" ++
        "        K in keyof T\n" ++
        "    ]: T[K];\n" ++
        "};\n" ++
        "type M<T> = {\n" ++
        "    readonly [\n" ++
        "        K in keyof T\n" ++
        "    ]?: T[K];\n" ++
        "};\n" ++
        "class C {\n" ++
        "    [\n" ++
        "        k: string\n" ++
        "    ]: number;\n" ++
        "}\n" ++
        "type M<T> = {\n" ++
        "    // c\n" ++
        "    [K in keyof T]: T[K];\n" ++
        "};\n" ++
        "type M<T> = {\n" ++
        "    // c\n" ++
        "    [\n" ++
        "        K in keyof T as `get${K & string}`\n" ++
        "    ]: T[K];\n" ++
        "};\n" ++
        "interface I {\n" ++
        "    [\n" ++
        "        Symbol.iterator\n" ++
        "    ](): void;\n" ++
        "}\n" ++
        "type M<T> = {\n" ++
        "    // c\n" ++
        "    readonly [K in keyof T]?: T[K];\n" ++
        "};\n" ++
        "type M<T> = { /* c */ [\n" ++
        "    K in keyof T as `get${string & K}`\n" ++
        "]: T[K] };\n" ++
        "type T = A[\n" ++
        "B\n" ++
        "];\n" ++
        "type T = A[\n" ++
        "\"k\"\n" ++
        "];\n" ++
        "let v: A[\n" ++
        "B\n" ++
        "] = x;\n";

    const wanted_l = "interface I {\n" ++
        "    [k: string]: number;\n" ++
        "}\n" ++
        "type M<T> = {\n" ++
        "    // c\n" ++
        "    [K in keyof T]: T[K];\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    [k: string]: number;\n" ++
        "};\n" ++
        "type M<T> = {\n" ++
        "    /* c */\n" ++
        "    [K in keyof T]: T[K];\n" ++
        "};\n" ++
        "type M<T> = {\n" ++
        "    readonly [K in keyof T]?: T[K];\n" ++
        "};\n" ++
        "class C {\n" ++
        "    [k: string]: number;\n" ++
        "}\n" ++
        "type M<T> = {\n" ++
        "    // c\n" ++
        "    [K in keyof T]: T[K];\n" ++
        "};\n" ++
        "type M<T> = {\n" ++
        "    // c\n" ++
        "    [K in keyof T as `get${K & string}`]: T[K];\n" ++
        "};\n" ++
        "interface I {\n" ++
        "    [Symbol.iterator](): void;\n" ++
        "}\n" ++
        "type M<T> = {\n" ++
        "    // c\n" ++
        "    readonly [K in keyof T]?: T[K];\n" ++
        "};\n" ++
        "type M<T> = {\n" ++
        "    [/* c */ K in keyof T as `get${string & K}`]: T[K];\n" ++
        "};\n" ++
        "type T = A[B];\n" ++
        "type T = A[\"k\"];\n" ++
        "let v: A[B] = x;\n";

    try expect_typescript(&.{ .source = source_l, .wanted = wanted_l });

    const source_m = "x = <a></ /* c */ a>;\n";

    try expect_tsx(&.{ .source = source_m, .wanted = source_m });
}

test "a line break between a statement keyword and its parenthesis is dropped" {
    const source = "try {\n" ++
        "} catch\n" ++
        "(err) {}\n" ++
        "if\n" ++
        "(a) {\n" ++
        "    f();\n" ++
        "}\n" ++
        "while\n" ++
        "(a) {\n" ++
        "    f();\n" ++
        "}\n" ++
        "for\n" ++
        "(const x of y) {\n" ++
        "}\n" ++
        "switch\n" ++
        "(a) {\n" ++
        "}\n" ++
        "f\n" ++
        "(a);\n";

    const wanted = "try {\n" ++
        "} catch (err) {}\n" ++
        "if (a) {\n" ++
        "    f();\n" ++
        "}\n" ++
        "while (a) {\n" ++
        "    f();\n" ++
        "}\n" ++
        "for (const x of y) {\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "}\n" ++
        "f(a);\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a line comment after an arrow or an array hole goes where biome attaches it" {
    const source = "const notDegenerate = (vtx1, vtx2, vtx3) => // if any vertex matches, " ++
        "return false\n" ++
        "    !(vertices[vtx1 * 3] === vertices[vtx2 * 3]);\n";

    const wanted = "const notDegenerate = (\n" ++
        "    vtx1,\n" ++
        "    vtx2,\n" ++
        "    vtx3, // if any vertex matches, return false\n" ++
        ") => !(vertices[vtx1 * 3] === vertices[vtx2 * 3]);\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a comment in a class head goes where biome attaches it" {
    const source_aa = "class A extends /* c */ b {}\n";

    try expect_javascript(&.{ .source = source_aa, .wanted = source_aa });

    const source_ab = "class A extends ( /* c */ b ) {}\n";
    const wanted_ab = "class A extends /* c */ b {}\n";

    try expect_javascript(&.{ .source = source_ab, .wanted = wanted_ab });

    const source_ac = "class A extends (b /* c */) {}\n";
    const wanted_ac = "class A extends b /* c */ {}\n";

    try expect_javascript(&.{ .source = source_ac, .wanted = wanted_ac });

    const source_ad = "class A extends // c\n" ++
        "b {}\n";

    const wanted_ad = "class A // c\n" ++
        "    extends b {}\n";

    try expect_javascript(&.{ .source = source_ad, .wanted = wanted_ad });

    const source_ae = "class A extends\n" ++
        "// c\n" ++
        "b {}\n";

    const wanted_ae = "class A\n" ++
        "    // c\n" ++
        "    extends b {}\n";

    try expect_javascript(&.{ .source = source_ae, .wanted = wanted_ae });

    const source_af = "class A extends (// c\n" ++
        "b) {}\n";

    const wanted_af = "class A // c\n" ++
        "    extends b {}\n";

    try expect_javascript(&.{ .source = source_af, .wanted = wanted_af });

    const source_ag = "class A // c\n" ++
        "extends b {}\n";

    const wanted_ag = "class A // c\n" ++
        "    extends b {}\n";

    try expect_javascript(&.{ .source = source_ag, .wanted = wanted_ag });

    const source_ah = "class A\n" ++
        "// c\n" ++
        "extends b {}\n";

    const wanted_ah = "class A\n" ++
        "    // c\n" ++
        "    extends b {}\n";

    try expect_javascript(&.{ .source = source_ah, .wanted = wanted_ah });

    const source_ai = "class A extends b /* c */ {}\n";

    try expect_javascript(&.{ .source = source_ai, .wanted = source_ai });

    const source_aj = "class A extends b // c\n" ++
        "{}\n";

    const wanted_aj = "class A extends b {\n" ++
        "    // c\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_aj, .wanted = wanted_aj });

    const source_ak = "class A extends b // c\n" ++
        "{ a() {} }\n" ++
        "x = class A extends // c\n" ++
        "b {}\n";

    const wanted_ak = "class A extends b {\n" ++
        "    // c\n" ++
        "    a() {}\n" ++
        "}\n" ++
        "x = class A // c\n" ++
        "    extends b {};\n";

    try expect_javascript(&.{ .source = source_ak, .wanted = wanted_ak });

    const source_al = "class A extends (b) {}\n" ++
        "x = class extends (b) {};\n" ++
        "x = class B extends (b) { a() {} };\n";

    const wanted_al = "class A extends b {}\n" ++
        "x = class extends b {};\n" ++
        "x = class B extends b {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_al, .wanted = wanted_al });

    const source_am = "class A extends (b.c) {}\n" ++
        "x = class extends (b.c) {};\n" ++
        "x = class B extends (b.c) { a() {} };\n";

    const wanted_am = "class A extends b.c {}\n" ++
        "x = class extends b.c {};\n" ++
        "x = class B extends b.c {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_am, .wanted = wanted_am });

    const source_an = "class A extends (b()) {}\n" ++
        "x = class extends (b()) {};\n" ++
        "x = class B extends (b()) { a() {} };\n";

    const wanted_an = "class A extends b() {}\n" ++
        "x = class extends b() {};\n" ++
        "x = class B extends b() {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_an, .wanted = wanted_an });

    const source_ao = "class A extends (b[0]) {}\n" ++
        "x = class extends (b[0]) {};\n" ++
        "x = class B extends (b[0]) { a() {} };\n";

    const wanted_ao = "class A extends b[0] {}\n" ++
        "x = class extends b[0] {};\n" ++
        "x = class B extends b[0] {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_ao, .wanted = wanted_ao });

    const source_ap = "class A extends ({}) {}\n" ++
        "x = class extends ({}) {};\n" ++
        "x = class B extends ({}) { a() {} };\n";

    const wanted_ap = "class A extends ({}) {}\n" ++
        "x = class extends ({}) {};\n" ++
        "x = class B extends ({}) {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_ap, .wanted = wanted_ap });

    const source_aq = "class A extends ([]) {}\n" ++
        "x = class extends ([]) {};\n" ++
        "x = class B extends ([]) { a() {} };\n";

    const wanted_aq = "class A extends [] {}\n" ++
        "x = class extends [] {};\n" ++
        "x = class B extends [] {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_aq, .wanted = wanted_aq });

    const source_ar = "class A extends (`a`) {}\n" ++
        "x = class extends (`a`) {};\n" ++
        "x = class B extends (`a`) { a() {} };\n";

    const wanted_ar = "class A extends `a` {}\n" ++
        "x = class extends `a` {};\n" ++
        "x = class B extends `a` {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_ar, .wanted = wanted_ar });

    const source_as = "class A extends (a ? b : c) {}\n" ++
        "x = class extends (a ? b : c) {};\n" ++
        "x = class B extends (a ? b : c) { a() {} };\n";

    const wanted_as = "class A extends (a ? b : c) {}\n" ++
        "x = class extends (a ? b : c) {};\n" ++
        "x = class B extends (a ? b : c) {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_as, .wanted = wanted_as });

    const source_at = "class A extends (a, b) {}\n" ++
        "x = class extends (a, b) {};\n" ++
        "x = class B extends (a, b) { a() {} };\n";

    const wanted_at = "class A extends (a, b) {}\n" ++
        "x = class extends (a, b) {};\n" ++
        "x = class B extends (a, b) {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_at, .wanted = wanted_at });

    const source_au = "class A extends (a = b) {}\n" ++
        "x = class extends (a = b) {};\n" ++
        "x = class B extends (a = b) { a() {} };\n";

    const wanted_au = "class A extends (a = b) {}\n" ++
        "x = class extends (a = b) {};\n" ++
        "x = class B extends (a = b) {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_au, .wanted = wanted_au });

    const source_av = "class A extends (a || b) {}\n" ++
        "x = class extends (a || b) {};\n" ++
        "x = class B extends (a || b) { a() {} };\n";

    const wanted_av = "class A extends (a || b) {}\n" ++
        "x = class extends (a || b) {};\n" ++
        "x = class B extends (a || b) {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_av, .wanted = wanted_av });

    const source_aw = "class A extends (new A()) {}\n" ++
        "x = class extends (new A()) {};\n" ++
        "x = class B extends (new A()) { a() {} };\n";

    const wanted_aw = "class A extends (new A()) {}\n" ++
        "x = class extends (new A()) {};\n" ++
        "x = class B extends (new A()) {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_aw, .wanted = wanted_aw });

    const source_ax = "class A extends (() => a) {}\n" ++
        "x = class extends (() => a) {};\n" ++
        "x = class B extends (() => a) { a() {} };\n";

    const wanted_ax = "class A extends (() => a) {}\n" ++
        "x = class extends (() => a) {};\n" ++
        "x = class B extends (() => a) {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_ax, .wanted = wanted_ax });

    const source_ay = "class A extends (import(\"a\")) {}\n" ++
        "x = class extends (import(\"a\")) {};\n" ++
        "x = class B extends (import(\"a\")) { a() {} };\n";

    const wanted_ay = "class A extends import(\"a\") {}\n" ++
        "x = class extends import(\"a\") {};\n" ++
        "x = class B extends import(\"a\") {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_ay, .wanted = wanted_ay });

    const source_az = "class A extends (null) {}\n" ++
        "x = class extends (null) {};\n" ++
        "x = class B extends (null) { a() {} };\n";

    const wanted_az = "class A extends null {}\n" ++
        "x = class extends null {};\n" ++
        "x = class B extends null {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_az, .wanted = wanted_az });

    const source_ba = "class A extends ((b)) {}\n" ++
        "x = class extends ((b)) {};\n" ++
        "x = class B extends ((b)) { a() {} };\n";

    const wanted_ba = "class A extends b {}\n" ++
        "x = class extends b {};\n" ++
        "x = class B extends b {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_ba, .wanted = wanted_ba });

    const source_bb = "class A extends (this) {}\n" ++
        "x = class extends (this) {};\n" ++
        "x = class B extends (this) { a() {} };\n";

    const wanted_bb = "class A extends this {}\n" ++
        "x = class extends this {};\n" ++
        "x = class B extends this {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_bb, .wanted = wanted_bb });

    const source_bc = "class A extends (a.b()).c {}\n" ++
        "x = class extends (a.b()).c {};\n" ++
        "x = class B extends (a.b()).c { a() {} };\n";

    const wanted_bc = "class A extends a.b().c {}\n" ++
        "x = class extends a.b().c {};\n" ++
        "x = class B extends a.b().c {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_bc, .wanted = wanted_bc });

    const source_bd = "class A extends (a`b`) {}\n" ++
        "x = class extends (a`b`) {};\n" ++
        "x = class B extends (a`b`) { a() {} };\n";

    const wanted_bd = "class A extends a`b` {}\n" ++
        "x = class extends a`b` {};\n" ++
        "x = class B extends a`b` {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_bd, .wanted = wanted_bd });

    const source_be = "class A extends (!a) {}\n" ++
        "x = class extends (!a) {};\n" ++
        "x = class B extends (!a) { a() {} };\n";

    const wanted_be = "class A extends (!a) {}\n" ++
        "x = class extends (!a) {};\n" ++
        "x = class B extends (!a) {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_be, .wanted = wanted_be });

    const source_bf = "class A extends (typeof a) {}\n" ++
        "x = class extends (typeof a) {};\n" ++
        "x = class B extends (typeof a) { a() {} };\n";

    const wanted_bf = "class A extends (typeof a) {}\n" ++
        "x = class extends (typeof a) {};\n" ++
        "x = class B extends (typeof a) {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_bf, .wanted = wanted_bf });

    const source_bg = "class A extends (\"a\") {}\n" ++
        "x = class extends (\"a\") {};\n" ++
        "x = class B extends (\"a\") { a() {} };\n";

    const wanted_bg = "class A extends \"a\" {}\n" ++
        "x = class extends \"a\" {};\n" ++
        "x = class B extends \"a\" {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_bg, .wanted = wanted_bg });

    const source_bh = "class A extends (/a/) {}\n" ++
        "x = class extends (/a/) {};\n" ++
        "x = class B extends (/a/) { a() {} };\n";

    const wanted_bh = "class A extends /a/ {}\n" ++
        "x = class extends /a/ {};\n" ++
        "x = class B extends /a/ {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_bh, .wanted = wanted_bh });

    const source_bi = "class A extends (a++) {}\n" ++
        "x = class extends (a++) {};\n" ++
        "x = class B extends (a++) { a() {} };\n";

    const wanted_bi = "class A extends (a++) {}\n" ++
        "x = class extends (a++) {};\n" ++
        "x = class B extends (a++) {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_bi, .wanted = wanted_bi });

    const source_bj = "class A extends (async () => {}) {}\n" ++
        "x = class extends (async () => {}) {};\n" ++
        "x = class B extends (async () => {}) { a() {} };\n";

    const wanted_bj = "class A extends (async () => {}) {}\n" ++
        "x = class extends (async () => {}) {};\n" ++
        "x = class B extends (async () => {}) {\n" ++
        "    a() {}\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_bj, .wanted = wanted_bj });

    const source_bk = "class A extends ( // c\n" ++
        "<div />) {}\n";

    const wanted_bk = "class A // c\n" ++
        "    extends (<div />) {}\n";

    try expect_javascript(&.{ .source = source_bk, .wanted = wanted_bk });

    const source_bl = "class A extends /* c */ b {}\n";

    try expect_typescript(&.{ .source = source_bl, .wanted = source_bl });

    const source_bm = "class A extends b<c> /* c */ {}\n";

    try expect_typescript(&.{ .source = source_bm, .wanted = source_bm });

    const source_bn = "class A extends b /* c */ implements c {}\n";

    try expect_typescript(&.{ .source = source_bn, .wanted = source_bn });

    const source_bo = "class A extends b implements /* c */ c {}\n";

    try expect_typescript(&.{ .source = source_bo, .wanted = source_bo });

    const source_bp = "class A extends b implements // c\n" ++
        "c {}\n";

    const wanted_bp = "class A\n" ++
        "    extends b // c\n" ++
        "    implements c {}\n";

    try expect_typescript(&.{ .source = source_bp, .wanted = wanted_bp });

    const source_bq = "class A extends b // c\n" ++
        "implements c {}\n";

    const wanted_bq = "class A\n" ++
        "    extends b // c\n" ++
        "    implements c {}\n";

    try expect_typescript(&.{ .source = source_bq, .wanted = wanted_bq });

    const source_br = "class A implements c, // c\n" ++
        "d {}\n";

    const wanted_br = "class A\n" ++
        "    implements\n" ++
        "        c, // c\n" ++
        "        d {}\n";

    try expect_typescript(&.{ .source = source_br, .wanted = wanted_br });

    const source_bs = "class A implements c /* c */, d {}\n" ++
        "interface A extends /* c */ b {}\n" ++
        "interface A extends // c\n" ++
        "b {}\n" ++
        "interface A // c\n" ++
        "extends b {}\n";

    const wanted_bs = "class A implements c /* c */, d {}\n" ++
        "interface A extends /* c */ b {}\n" ++
        "interface A // c\n" ++
        "    extends b {}\n" ++
        "interface A // c\n" ++
        "    extends b {}\n";

    try expect_typescript(&.{ .source = source_bs, .wanted = wanted_bs });

    const source_bt = "class A<T> extends // c\n" ++
        "b {}\n";

    const wanted_bt = "class A<T> // c\n" ++
        "    extends b {}\n";

    try expect_typescript(&.{ .source = source_bt, .wanted = wanted_bt });

    const source_bu = "class A extends (/* c */ a as b) {}\n";
    const wanted_bu = "class A extends /* c */ (a as b) {}\n";

    try expect_typescript(&.{ .source = source_bu, .wanted = wanted_bu });

    const source_bv = "class A extends (a as b /* c */) {}\n";
    const wanted_bv = "class A extends (a as b) /* c */ {}\n";

    try expect_typescript(&.{ .source = source_bv, .wanted = wanted_bv });

    const source_bw = "class A extends (b<c>) {}\n" ++
        "x = class extends (b<c>) {};\n";

    const wanted_bw = "class A extends b<c> {}\n" ++
        "x = class extends b<c> {};\n";

    try expect_typescript(&.{ .source = source_bw, .wanted = wanted_bw });

    const source_bx = "class A extends (b as c) {}\n" ++
        "x = class extends (b as c) {};\n";

    try expect_typescript(&.{ .source = source_bx, .wanted = source_bx });

    const source_by = "class A extends (b!) {}\n" ++
        "x = class extends (b!) {};\n";

    try expect_typescript(&.{ .source = source_by, .wanted = source_by });

    const source_bz = "class A extends (b satisfies c) {}\n" ++
        "x = class extends (b satisfies c) {};\n";

    try expect_typescript(&.{ .source = source_bz, .wanted = source_bz });

    const source_ca = "class A extends (b)<c> {}\n" ++
        "x = class extends (b)<c> {};\n";

    const wanted_ca = "class A extends b<c> {}\n" ++
        "x = class extends b<c> {};\n";

    try expect_typescript(&.{ .source = source_ca, .wanted = wanted_ca });

    const source_callback = "class A extends (b.c)<d> {}\n" ++
        "x = class extends (b.c)<d> {};\n";

    const wanted_callback = "class A extends b.c<d> {}\n" ++
        "x = class extends b.c<d> {};\n";

    try expect_typescript(&.{ .source = source_callback, .wanted = wanted_callback });

    const source_cc = "class A extends (<any>b) {}\n" ++
        "x = class extends (<any>b) {};\n";

    try expect_typescript(&.{ .source = source_cc, .wanted = source_cc });
}

test "a comment inside a tag closes with the tag" {
    const source_a = "x = <a / >;\n" ++
        "x = <a /* c */ / >;\n" ++
        "x = <a /\n" ++
        ">;\n" ++
        "x = <a>< /a>;\n" ++
        "x = <a><// c\n" ++
        "/a>;\n" ++
        "x = <a.b c=\"1\" / >;\n" ++
        "x = <a>< / a>;\n" ++
        "x = <a>< /* c */ /a>;\n" ++
        "x = <>< />;\n" ++
        "x = <a><b / ></a>;\n" ++
        "x = <a>{1}< /a>;\n" ++
        "x = <a:b / >;\n" ++
        "x = <a>text< /a >;\n" ++
        "x = <a></a>;\n" ++
        "y = <b />;\n" ++
        "x = <a></ a>;\n";

    const wanted_a = "x = <a />;\n" ++
        "x = <a /* c */ />;\n" ++
        "x = <a />;\n" ++
        "x = <a></a>;\n" ++
        "x = (\n" ++
        "    <a></\n" ++
        "        // c\n" ++
        "        a\n" ++
        "    >\n" ++
        ");\n" ++
        "x = <a.b c=\"1\" />;\n" ++
        "x = <a></a>;\n" ++
        "x = <a></ /* c */ a>;\n" ++
        "x = <></>;\n" ++
        "x = (\n" ++
        "    <a>\n" ++
        "        <b />\n" ++
        "    </a>\n" ++
        ");\n" ++
        "x = <a>{1}</a>;\n" ++
        "x = <a:b />;\n" ++
        "x = <a>text</a>;\n" ++
        "x = <a></a>;\n" ++
        "y = <b />;\n" ++
        "x = <a></a>;\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = <a>\n" ++
        "    <b>< /b>\n" ++
        "</a>;\n";

    const wanted_b = "x = (\n" ++
        "    <a>\n" ++
        "        <b></b>\n" ++
        "    </a>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "x = <a / >;\n" ++
        "x = <a /* c */ / >;\n" ++
        "x = <a /\n" ++
        ">;\n" ++
        "x = <a.b / >;\n" ++
        "x = <a b={1} /\n" ++
        ">;\n";

    const wanted_c = "x = <a />;\n" ++
        "x = <a /* c */ />;\n" ++
        "x = <a />;\n" ++
        "x = <a.b />;\n" ++
        "x = <a b={1} />;\n";

    try expect_tsx(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "<a></ // line\n" ++
        "a>;\n" ++
        "<a><// line\n" ++
        "/a>;\n" ++
        "<></ // line\n" ++
        ">;\n" ++
        "<></* b */ />;\n" ++
        "< // o\n" ++
        ">a</>;\n" ++
        "<a></a // t\n" ++
        ">;\n" ++
        "<a><//1\n" ++
        "//2\n" ++
        "/a>;\n" ++
        "<a.b></ // c\n" ++
        "a.b>;\n" ++
        "x = <a / /* c */ >;\n" ++
        "x = <a / // c\n" ++
        ">;\n" ++
        "x = <a / >;\n" ++
        "x = <a /\n" ++
        ">;\n" ++
        "x = <a>b< /a>;\n" ++
        "x = <a>b< / a>;\n" ++
        "x = <a>b< /* c */ / a>;\n" ++
        "x = <a>b</ a>;\n" ++
        "x = <a>b</a >;\n" ++
        "x = <>b< />;\n" ++
        "x = <>b</ >;\n" ++
        "x = <a b / >;\n" ++
        "x = <\n" ++
        "a />;\n" ++
        "x = < a />;\n" ++
        "x = < a b=\"c\" />;\n";

    const wanted_d = "<a></\n" ++
        "    // line\n" ++
        "    a\n" ++
        ">;\n" ++
        "<a></\n" ++
        "    // line\n" ++
        "    a\n" ++
        ">;\n" ++
        "<></\n" ++
        "    // line\n" ++
        ">;\n" ++
        "<></ /* b */>;\n" ++
        "<\n" ++
        "    // o\n" ++
        ">\n" ++
        "    a\n" ++
        "</>;\n" ++
        "<a></a // t\n" ++
        ">;\n" ++
        "<a></\n" ++
        "    //1\n" ++
        "    //2\n" ++
        "    a\n" ++
        ">;\n" ++
        "<a.b></\n" ++
        "    // c\n" ++
        "    a.b\n" ++
        ">;\n" ++
        "x = <a /* c */ />;\n" ++
        "x = (\n" ++
        "    <a // c\n" ++
        "    />\n" ++
        ");\n" ++
        "x = <a />;\n" ++
        "x = <a />;\n" ++
        "x = <a>b</a>;\n" ++
        "x = <a>b</a>;\n" ++
        "x = <a>b</ /* c */ a>;\n" ++
        "x = <a>b</a>;\n" ++
        "x = <a>b</a>;\n" ++
        "x = <>b</>;\n" ++
        "x = <>b</>;\n" ++
        "x = <a b />;\n" ++
        "x = <a />;\n" ++
        "x = <a />;\n" ++
        "x = <a b=\"c\" />;\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });
}

test "a comment in an empty loop header goes before the body" {
    const source_a = "for (/* c */;;) {}\n";
    const wanted_a = "for (;;) /* c */ {}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "for (;; // c\n" ++
        ") {}\n";

    const wanted_b = "for (;;) // c\n" ++
        "{}\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "for (let i = 0; i < 1; i++ // c\n" ++
        ") {}\n";

    const wanted_c = "for (\n" ++
        "    let i = 0;\n" ++
        "    i < 1;\n" ++
        "    i++ // c\n" ++
        ") {}\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "for (x of y) // c\n" ++
        "b;\n";

    const wanted_d = "for (x of y) // c\n" ++
        "    b;\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "do /* c */ {} while (a);\n";

    try expect_javascript(&.{ .source = source_e, .wanted = source_e });

    const source_f = "do {} while (a /* c */);\n";

    try expect_javascript(&.{ .source = source_f, .wanted = source_f });
}

test "a block comment before an assigned value breaks the line only when the value does not fit" {
    const source_a = "x = /* c */\n" ++
        "    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccc) => d;\n" ++
        "x = /* c */\n" ++
        "    [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccccccc];\n" ++
        "x = /* c */\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + " ++
        "cccccccccccccccccc;\n" ++
        "x = /* c */\n" ++
        "    foo(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
        "cccccccccccccccc);\n" ++
        "x = /* c */\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbb(11111111).cccccccccccccccccccccc(2222222).dd" ++
        "ddddddddddddddddddd(3);\n" ++
        "x = /* c */\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : ccccccccccccc;\n" ++
        "x = /* c */\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.c" ++
        "ccccccccccccccc;\n" ++
        "x = /* c */\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaa;\n" ++
        "x = /* c */\n" ++
        "    { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: 1, " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: 2, cccccccccc: 3 };\n" ++
        "x = /* c */\n" ++
        "    " ++
        "\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaa\";\n" ++
        "x = /* c */ (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccc) => d;\n" ++
        "x = /* c */ [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccccccc];\n";

    const wanted_a = "x =\n" ++
        "    /* c */\n" ++
        "    (\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "        cccccccccc,\n" ++
        "    ) => d;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    [\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "        cccccccccccccc,\n" ++
        "    ];\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb +\n" ++
        "    cccccccccccccccccc;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    foo(\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "        cccccccccccccccc,\n" ++
        "    );\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    aaaaaaaaaaaaaaaa\n" ++
        "        .bbbbbbbbbbbbbbbbbbbbb(11111111)\n" ++
        "        .cccccccccccccccccccccc(2222222)\n" ++
        "        .ddddddddddddddddddddd(3);\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        ? bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        : ccccccccccccc;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        .cccccccccccccccc;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaa;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    {\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: 1,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: 2,\n" ++
        "        cccccccccc: 3,\n" ++
        "    };\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    " ++
        "\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaa\";\n" ++
        "x = /* c */ (\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "    cccccccccc,\n" ++
        ") => d;\n" ++
        "x = /* c */ [\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "    cccccccccccccc,\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = /* c */ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + cccccccccccccccccc;\n" ++
        "x = /* c */ foo(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccccccccc);\n" ++
        "x = /* c */ " ++
        "aaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbb(11111111).cccccccccccccccccccccc(2222222).dd" ++
        "ddddddddddddddddddd(3);\n" ++
        "x = /* c */ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : ccccccccccccc;\n" ++
        "x = /* c */ " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.c" ++
        "ccccccccccccccc;\n" ++
        "x = /* c */ " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaa;\n" ++
        "x = /* c */ { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: 1, " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: 2, cccccccccc: 3 };\n" ++
        "x = /* c */ " ++
        "\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaa\";\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    [1, 2];\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    (a) => b;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccc) => d;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccccccc];\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    !a;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    a + b;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + " ++
        "cccccccccccccccccc;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    foo(1, 2);\n";

    const wanted_b = "x =\n" ++
        "    /* c */ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb +\n" ++
        "    cccccccccccccccccc;\n" ++
        "x = /* c */ foo(\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "    cccccccccccccccc,\n" ++
        ");\n" ++
        "x = /* c */ aaaaaaaaaaaaaaaa\n" ++
        "    .bbbbbbbbbbbbbbbbbbbbb(11111111)\n" ++
        "    .cccccccccccccccccccccc(2222222)\n" ++
        "    .ddddddddddddddddddddd(3);\n" ++
        "x = /* c */ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    : ccccccccccccc;\n" ++
        "x =\n" ++
        "    /* c */ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        .bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.cccccccccccccccc;\n" ++
        "x =\n" ++
        "    /* c */ " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaa;\n" ++
        "x = /* c */ {\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: 1,\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: 2,\n" ++
        "    cccccccccc: 3,\n" ++
        "};\n" ++
        "x =\n" ++
        "    /* c */ " ++
        "\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaa\";\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    [1, 2];\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    (a) => b;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    (\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "        cccccccccc,\n" ++
        "    ) => d;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    [\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "        cccccccccccccc,\n" ++
        "    ];\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    !a;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    a + b;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb +\n" ++
        "    cccccccccccccccccc;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    foo(1, 2);\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "x =\n" ++
        "    /* c */\n" ++
        "    foo(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
        "cccccccccccccccc);\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    a.b(1).c(2).d(3);\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbb(11111111).cccccccccccccccccccccc(2222222).dd" ++
        "ddddddddddddddddddd(3);\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    class {\n" ++
        "    b() {}\n" ++
        "};\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    a ? b : c;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : ccccccccccccc;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    function () {\n" ++
        "    b();\n" ++
        "};\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    a.b.c;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.c" ++
        "ccccccccccccccc;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    a;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaa;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    new A();\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    1;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    { a: 1 };\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: 1, " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: 2, cccccccccc: 3 };\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    \"a\";\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    " ++
        "\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaa\";\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    `a`;\n" ++
        "x = {\n" ++
        "    a: /* c */\n" ++
        "    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccc) => d,\n" ++
        "};\n";

    const wanted_c = "x =\n" ++
        "    /* c */\n" ++
        "    foo(\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "        cccccccccccccccc,\n" ++
        "    );\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    a.b(1).c(2).d(3);\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    aaaaaaaaaaaaaaaa\n" ++
        "        .bbbbbbbbbbbbbbbbbbbbb(11111111)\n" ++
        "        .cccccccccccccccccccccc(2222222)\n" ++
        "        .ddddddddddddddddddddd(3);\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    class {\n" ++
        "        b() {}\n" ++
        "    };\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    a ? b : c;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        ? bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        : ccccccccccccc;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    function () {\n" ++
        "        b();\n" ++
        "    };\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    a.b.c;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        .cccccccccccccccc;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    a;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaa;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    new A();\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    1;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    { a: 1 };\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    {\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: 1,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: 2,\n" ++
        "        cccccccccc: 3,\n" ++
        "    };\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    \"a\";\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    " ++
        "\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaa\";\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    `a`;\n" ++
        "x = {\n" ++
        "    a /* c */: (\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "        cccccccccc,\n" ++
        "    ) => d,\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "x = {\n" ++
        "    a: /* c */\n" ++
        "    [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccccccc],\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: /* c */\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + " ++
        "cccccccccccccccccc,\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: /* c */\n" ++
        "    foo(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
        "cccccccccccccccc),\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: /* c */\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbb(11111111).cccccccccccccccccccccc(2222222).dd" ++
        "ddddddddddddddddddd(3),\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: /* c */\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : ccccccccccccc,\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: /* c */\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.c" ++
        "ccccccccccccccc,\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: /* c */\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaa,\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: /* c */\n" ++
        "    { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: 1, " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: 2, cccccccccc: 3 },\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: /* c */\n" ++
        "    " ++
        "\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaa\",\n" ++
        "};\n";

    const wanted_d = "x = {\n" ++
        "    a /* c */: [\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "        cccccccccccccc,\n" ++
        "    ],\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a /* c */:\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb +\n" ++
        "        cccccccccccccccccc,\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a /* c */: foo(\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "        cccccccccccccccc,\n" ++
        "    ),\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a /* c */: aaaaaaaaaaaaaaaa\n" ++
        "        .bbbbbbbbbbbbbbbbbbbbb(11111111)\n" ++
        "        .cccccccccccccccccccccc(2222222)\n" ++
        "        .ddddddddddddddddddddd(3),\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a /* c */: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        ? bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        : ccccccccccccc,\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a /* c */: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        .bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.cccccccccccccccc,\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a /* c */: " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaa,\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a /* c */: {\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: 1,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: 2,\n" ++
        "        cccccccccc: 3,\n" ++
        "    },\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a /* c */: " ++
        "\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaa\",\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "f = () => (a /* c */\n" ++
        "= b);\n" ++
        "f = () => (a = /* c */\n" ++
        "b);\n" ++
        "x.then(() => (a = /* c */\n" ++
        "b));\n" ++
        "x = (a = /* c */\n" ++
        "b);\n" ++
        "g((a = /* c */\n" ++
        "b));\n" ++
        "if ((a = /* c */\n" ++
        "b)) c;\n" ++
        "x = (a = /* c */\n" ++
        "b), c;\n" ++
        "x = { a: (b = /* c */\n" ++
        "c) };\n" ++
        "x = y ? (a = /* c */\n" ++
        "b) : c;\n" ++
        "x = [(a = /* c */\n" ++
        "b)];\n" ++
        "return_(a, b = /* c */\n" ++
        "c);\n" ++
        "a = b = /* c */\n" ++
        "c;\n" ++
        "a = /* c */\n" ++
        "b = c;\n" ++
        "const x = /* c */\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + " ++
        "cccccccccccccccccc;\n" ++
        "class A {\n" ++
        "    x = /** c */\n" ++
        "    foo(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
        "cccccccccccccccc);\n" ++
        "}\n";

    const wanted_e = "f = () => (a = /* c */ b);\n" ++
        "f = () => (a = /* c */ b);\n" ++
        "x.then(() => (a = /* c */ b));\n" ++
        "x = a = /* c */ b;\n" ++
        "g((a = /* c */ b));\n" ++
        "if ((a = /* c */ b)) c;\n" ++
        "(x = a = /* c */ b), c;\n" ++
        "x = { a: (b = /* c */ c) };\n" ++
        "x = y ? (a = /* c */ b) : c;\n" ++
        "x = [(a = /* c */ b)];\n" ++
        "return_(a, (b = /* c */ c));\n" ++
        "a = b = /* c */ c;\n" ++
        "a = /* c */ b = c;\n" ++
        "const x =\n" ++
        "    /* c */\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb +\n" ++
        "    cccccccccccccccccc;\n" ++
        "class A {\n" ++
        "    x =\n" ++
        "        /** c */\n" ++
        "        foo(\n" ++
        "            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "            bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "            cccccccccccccccc,\n" ++
        "        );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "const x = /*\n" ++
        " c */\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : ccccccccccccc;\n" ++
        "class A {\n" ++
        "    x = /* c */\n" ++
        "\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbb(11111111).cccccccccccccccccccccc(2222222).dd" ++
        "ddddddddddddddddddd(3);\n" ++
        "}\n";

    const wanted_f = "const x =\n" ++
        "    /*\n" ++
        " c */\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        ? bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        : ccccccccccccc;\n" ++
        "class A {\n" ++
        "    x =\n" ++
        "        /* c */\n" ++
        "\n" ++
        "        aaaaaaaaaaaaaaaa\n" ++
        "            .bbbbbbbbbbbbbbbbbbbbb(11111111)\n" ++
        "            .cccccccccccccccccccccc(2222222)\n" ++
        "            .ddddddddddddddddddddd(3);\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_f, .wanted = wanted_f });
}

test "a block comment before an aliased type breaks the line only when the type does not fit" {
    const source_a = "type A0 = /* comment */\n" ++
        "    | B\n" ++
        "    | C;\n" ++
        "type A1 = /* comment */ | B\n" ++
        "    | C;\n" ++
        "type A2 = /* comment */ B\n" ++
        "    | C;\n" ++
        "type A6 =\n" ++
        "    /* c */\n" ++
        "    | B\n" ++
        "    | C;\n" ++
        "type A7 =\n" ++
        "    /* c */ | B\n" ++
        "    | C;\n" ++
        "type A8 =\n" ++
        "    /* c */ B | C;\n" ++
        "type A9 = /* c */ /* d */\n" ++
        "    | B\n" ++
        "    | C;\n" ++
        "type Aa = /* c */\n" ++
        "    /* d */\n" ++
        "    | B\n" ++
        "    | C;\n" ++
        "type Ab = /*\n" ++
        "    c */\n" ++
        "    | B\n" ++
        "    | C;\n" ++
        "type Ac =\n" ++
        "    /*\n" ++
        "    c */\n" ++
        "    | B\n" ++
        "    | C;\n" ++
        "type Ad = | /* c */ B\n" ++
        "    | C;\n" ++
        "type Ae = | /* c */\n" ++
        "     B\n" ++
        "    | C;\n" ++
        "type Af = /* c */ { a: 1 } | B;\n" ++
        "type Ag = /* c */\n" ++
        "    | { a: 1 }\n" ++
        "    | B;\n" ++
        "type Ah = /* c */\n" ++
        "    | {\n" ++
        "          a: 1 }\n" ++
        "    | B;\n" ++
        "type Ai = /* c */\n" ++
        "    | \"a\"\n" ++
        "    | /* d */ \"b\";\n" ++
        "type Aj = /* c */\n" ++
        "    | \"a\" // d\n" ++
        "    | \"b\";\n" ++
        "type Ak = /* c */\n" ++
        "    | \"a\"\n" ++
        "    // d\n" ++
        "    | \"b\";\n";

    const wanted_a = "type A0 = /* comment */ B | C;\n" ++
        "type A1 = /* comment */ B | C;\n" ++
        "type A2 = /* comment */ B | C;\n" ++
        "type A6 =\n" ++
        "    /* c */\n" ++
        "    B | C;\n" ++
        "type A7 = /* c */ B | C;\n" ++
        "type A8 = /* c */ B | C;\n" ++
        "type A9 = /* c */ /* d */ B | C;\n" ++
        "type Aa =\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "    B | C;\n" ++
        "type Ab =\n" ++
        "    /*\n" ++
        "    c */\n" ++
        "    B | C;\n" ++
        "type Ac =\n" ++
        "    /*\n" ++
        "    c */\n" ++
        "    B | C;\n" ++
        "type Ad = /* c */ B | C;\n" ++
        "type Ae = /* c */ B | C;\n" ++
        "type Af = /* c */ { a: 1 } | B;\n" ++
        "type Ag = /* c */ { a: 1 } | B;\n" ++
        "type Ah =\n" ++
        "    /* c */\n" ++
        "    | {\n" ++
        "          a: 1;\n" ++
        "      }\n" ++
        "    | B;\n" ++
        "type Ai = /* c */ \"a\" | /* d */ \"b\";\n" ++
        "type Aj =\n" ++
        "    /* c */\n" ++
        "    | \"a\" // d\n" ++
        "    | \"b\";\n" ++
        "type Ak =\n" ++
        "    /* c */\n" ++
        "    | \"a\"\n" ++
        "    // d\n" ++
        "    | \"b\";\n";

    try expect_typescript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "type A0 = /* comment */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type A1 = /* comment */ | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type A2 = /* comment */ Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type A6 =\n" ++
        "    /* c */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type A7 =\n" ++
        "    /* c */ | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type A9 = /* c */ /* d */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Aa = /* c */\n" ++
        "    /* d */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Ab = /*\n" ++
        "    c */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Ad = | /* c */ Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Ag = /* c */\n" ++
        "    | { a: 1; bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx: 2; c: 3 }\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Ah = /** doc */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Ai = /* cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Aj = /* cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx */\n" ++
        "    Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Ak = /* cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx */ " ++
        "Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Al = /* c */\n" ++
        "    Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx<Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx, " ++
        "Dxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx>;\n" ++
        "type Am = /* c */\n" ++
        "    (a: Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx, b: Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx) => " ++
        "Dxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n";

    const wanted_b = "type A0 =\n" ++
        "    /* comment */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type A1 =\n" ++
        "    /* comment */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type A2 =\n" ++
        "    /* comment */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type A6 =\n" ++
        "    /* c */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type A7 =\n" ++
        "    /* c */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type A9 =\n" ++
        "    /* c */ /* d */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Aa =\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Ab =\n" ++
        "    /*\n" ++
        "    c */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Ad =\n" ++
        "    | /* c */ Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Ag =\n" ++
        "    /* c */\n" ++
        "    | { a: 1; bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx: 2; c: 3 }\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Ah =\n" ++
        "    /** doc */\n" ++
        "    | Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Ai =\n" ++
        "    /* cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx */\n" ++
        "    Bxxxxxxxxxxxxxxxxxxxxxxxxxx | Cxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Aj =\n" ++
        "    /* cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx */\n" ++
        "    Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Ak =\n" ++
        "    /* cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx */ " ++
        "Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n" ++
        "type Al =\n" ++
        "    /* c */\n" ++
        "    Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx<\n" ++
        "        Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx,\n" ++
        "        Dxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    >;\n" ++
        "type Am =\n" ++
        "    /* c */\n" ++
        "    (\n" ++
        "        a: Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx,\n" ++
        "        b: Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx,\n" ++
        "    ) => Dxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a comment before the operand of a unary operator takes parentheses" {
    const source = "x = ! /* c */ a;\n" ++
        "x = !(/* c */ a);\n" ++
        "x = !(a /* c */);\n" ++
        "x = !a /* c */;\n" ++
        "x = !/* c */ a.b();\n" ++
        "x = !/* c */ (a && b);\n" ++
        "x = !(/* c */ a && b);\n" ++
        "x = typeof /* c */ a;\n" ++
        "x = -/* c */ a;\n" ++
        "x = !(/* c */ a).b;\n" ++
        "x = !!/* c */ a;\n" ++
        "x = !/* c */ !a;\n" ++
        "if (!/* c */ a) b;\n" ++
        "x = !/* c */ a && b;\n" ++
        "x = void /* c */ 0;\n" ++
        "delete /* c */ a.b;\n" ++
        "x = !( // c\n" ++
        "  a);\n" ++
        "x = ~/* c */ (a | b);\n" ++
        "if (!(/* c */ a)) b;\n" ++
        "if (!(/* c */ a.b)) b;\n" ++
        "if (!(// c\n" ++
        "a)) b;\n" ++
        "x = !(// c\n" ++
        "a);\n" ++
        "x = !(// c\n" ++
        "a && b);\n" ++
        "x = !(/* c */ a && b);\n" ++
        "x = !(/* c */ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb);\n" ++
        "x = !(\n" ++
        "/* c */ a);\n" ++
        "x = !(\n" ++
        "/* c */\n" ++
        "a);\n" ++
        "x = !(/* c */\n" ++
        "a);\n" ++
        "x = !(/* c */\n" ++
        "a && b);\n" ++
        "x = typeof (/* c */ a);\n" ++
        "x = -(/* c */ a);\n" ++
        "x = -(/** c */ a);\n" ++
        "x = !(/* c */ !a);\n" ++
        "x = !(/* c */ -a);\n" ++
        "x = !(/* c */ -(/* d */ a));\n" ++
        "x = !(a /* c */);\n" ++
        "x = !(a // c\n" ++
        ");\n" ++
        "x = !(!a /* c */);\n" ++
        "x = !(\n" ++
        "// c\n" ++
        "!a);\n" ++
        "delete (/* c */ a.b);\n" ++
        "void (/* c */ a.b());\n" ++
        "if (!(/* c */ a)) b;\n" ++
        "if (!(/* c */ a.b)) b;\n" ++
        "if (!(/* c */ a) && c) b;\n" ++
        "while (!(/* c */ a)) b;\n" ++
        "if (/* c */ a) b;\n" ++
        "if (a(/* c */ b)) b;\n" ++
        "if (!((/* c */ a))) b;\n" ++
        "delete a\n" ++
        "/* c */.b;\n" ++
        "delete a\n" ++
        "/* c */\n" ++
        ".b;\n" ++
        "delete a\n" ++
        "// c\n" ++
        ".b;\n" ++
        "!a\n" ++
        "// c\n" ++
        ".b;\n";

    const wanted = "x = !(/* c */ a);\n" ++
        "x = !(/* c */ a);\n" ++
        "x = !(a /* c */);\n" ++
        "x = !a /* c */;\n" ++
        "x = !(/* c */ a.b());\n" ++
        "x = !(/* c */ (a && b));\n" ++
        "x = !(/* c */ (a && b));\n" ++
        "x = typeof (/* c */ a);\n" ++
        "x = -(/* c */ a);\n" ++
        "x = !(/* c */ a.b);\n" ++
        "x = !!(/* c */ a);\n" ++
        "x = !(/* c */ !a);\n" ++
        "if (!(/* c */ a)) b;\n" ++
        "x = !(/* c */ a) && b;\n" ++
        "x = void (/* c */ 0);\n" ++
        "delete (/* c */ a.b);\n" ++
        "x = !(\n" ++
        "    // c\n" ++
        "    a\n" ++
        ");\n" ++
        "x = ~(/* c */ (a | b));\n" ++
        "if (!(/* c */ a)) b;\n" ++
        "if (!(/* c */ a.b)) b;\n" ++
        "if (\n" ++
        "    !(\n" ++
        "        // c\n" ++
        "        a\n" ++
        "    )\n" ++
        ")\n" ++
        "    b;\n" ++
        "x = !(\n" ++
        "    // c\n" ++
        "    a\n" ++
        ");\n" ++
        "x = !(\n" ++
        "    // c\n" ++
        "    (a && b)\n" ++
        ");\n" ++
        "x = !(/* c */ (a && b));\n" ++
        "x = !(\n" ++
        "    /* c */ (\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    )\n" ++
        ");\n" ++
        "x = !(/* c */ a);\n" ++
        "x = !(\n" ++
        "    /* c */\n" ++
        "    a\n" ++
        ");\n" ++
        "x = !(/* c */ a);\n" ++
        "x = !(/* c */ (a && b));\n" ++
        "x = typeof (/* c */ a);\n" ++
        "x = -(/* c */ a);\n" ++
        "x = -(/** c */ a);\n" ++
        "x = !(/* c */ !a);\n" ++
        "x = !(/* c */ -a);\n" ++
        "x = !(/* c */ -(/* d */ a));\n" ++
        "x = !(a /* c */);\n" ++
        "x = !(\n" ++
        "    a // c\n" ++
        ");\n" ++
        "x = !(!a /* c */);\n" ++
        "x = !(\n" ++
        "    // c\n" ++
        "    !a\n" ++
        ");\n" ++
        "delete (/* c */ a.b);\n" ++
        "void (/* c */ a.b());\n" ++
        "if (!(/* c */ a)) b;\n" ++
        "if (!(/* c */ a.b)) b;\n" ++
        "if (!(/* c */ a) && c) b;\n" ++
        "while (!(/* c */ a)) b;\n" ++
        "if (/* c */ a) b;\n" ++
        "if (a(/* c */ b)) b;\n" ++
        "if (!(/* c */ a)) b;\n" ++
        "delete (/* c */ a.b);\n" ++
        "delete (\n" ++
        "    /* c */\n" ++
        "    a.b\n" ++
        ");\n" ++
        "delete (\n" ++
        "    // c\n" ++
        "    a.b\n" ++
        ");\n" ++
        "!(\n" ++
        "    // c\n" ++
        "    a.b\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "comments that move keep their order" {
    const source = "if (node.child !== null && ( // If we use mutation\n" ++
        "// If we don't use mutation\n" ++
        "node.tag !== HostPortal)) {\n" ++
        "    a;\n" ++
        "}\n" ++
        "if ((executionContext & DiscreteEventContext) !== NoContext && ( // Only\n" ++
        "// discrete, even inside a discrete event.\n" ++
        "priorityLevel === UserBlockingPriority$1 || priorityLevel === ImmediatePriority)) {\n" ++
        "    b;\n" ++
        "}\n" ++
        "x = a + ( // c\n" ++
        "// d\n" ++
        "b);\n" ++
        "f(a, ( // c\n" ++
        "// d\n" ++
        "b));\n" ++
        "return_ = ( // c\n" ++
        "// d\n" ++
        "b);\n";

    const wanted = "if (\n" ++
        "    node.child !== null && // If we use mutation\n" ++
        "    // If we don't use mutation\n" ++
        "    node.tag !== HostPortal\n" ++
        ") {\n" ++
        "    a;\n" ++
        "}\n" ++
        "if (\n" ++
        "    (executionContext & DiscreteEventContext) !== NoContext && // Only\n" ++
        "    // discrete, even inside a discrete event.\n" ++
        "    (priorityLevel === UserBlockingPriority$1 || priorityLevel === " ++
        "ImmediatePriority)\n" ++
        ") {\n" ++
        "    b;\n" ++
        "}\n" ++
        "x =\n" ++
        "    a + // c\n" ++
        "    // d\n" ++
        "    b;\n" ++
        "f(\n" ++
        "    a, // c\n" ++
        "    // d\n" ++
        "    b,\n" ++
        ");\n" ++
        "return_ = // c\n" ++
        "    // d\n" ++
        "    b;\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a comment in a condition leaves the indentation of its operands" {
    const source_a = "function f() {\n" ++
        "    if (\n" ++
        "        previousToken &&\n" ++
        "        !astUtils.isCommaToken(previousToken) && // ignore spacing between two " ++
        "commas\n" ++
        "        /*\n" ++
        "         * `commaTokensToIgnore`\n" ++
        "         */\n" ++
        "        !commaTokensToIgnore.includes(token) &&\n" ++
        "        astUtils.isTokenOnSameLine(previousToken, " ++
        "tokennnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn) &&\n" ++
        "        options.before !==\n" ++
        "            sourceCode.isSpaceBetween(previousToken, " ++
        "tokennnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn)\n" ++
        "    ) {\n" ++
        "        report(token, \"before\", previousToken);\n" ++
        "    }\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    /*\n" ++
        "     * b\n" ++
        "     */\n" ++
        "    b &&\n" ++
        "    options.before !==\n" ++
        "        sourceCode.isSpaceBetween(previousToken, " ++
        "tokennnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn)\n" ++
        ") {\n" ++
        "    c();\n" ++
        "}\n";

    const wanted_a = "function f() {\n" ++
        "    if (\n" ++
        "        previousToken &&\n" ++
        "        !astUtils.isCommaToken(previousToken) && // ignore spacing between two " ++
        "commas\n" ++
        "        /*\n" ++
        "         * `commaTokensToIgnore`\n" ++
        "         */\n" ++
        "        !commaTokensToIgnore.includes(token) &&\n" ++
        "        astUtils.isTokenOnSameLine(\n" ++
        "            previousToken,\n" ++
        "            tokennnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn,\n" ++
        "        ) &&\n" ++
        "        options.before !==\n" ++
        "            sourceCode.isSpaceBetween(\n" ++
        "                previousToken,\n" ++
        "                tokennnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn,\n" ++
        "            )\n" ++
        "    ) {\n" ++
        "        report(token, \"before\", previousToken);\n" ++
        "    }\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    /*\n" ++
        "     * b\n" ++
        "     */\n" ++
        "    b &&\n" ++
        "    options.before !==\n" ++
        "        sourceCode.isSpaceBetween(\n" ++
        "            previousToken,\n" ++
        "            tokennnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn,\n" ++
        "        )\n" ++
        ") {\n" ++
        "    c();\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "if (\n" ++
        "    a && b &&\n" ++
        "    /* c */\n" ++
        "    d\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    // c\n" ++
        "    b && d\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    b && d\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    b // e\n" ++
        "    && d\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    /* c */\n" ++
        "    b && options.before !== sourceCode.isSpaceBetween(previousToken, " ++
        "tokennnnnnnnnnnnnnnnnnnnnnnnnn)\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    // c\n" ++
        "    b && options.before !== sourceCode.isSpaceBetween(previousToken, " ++
        "tokennnnnnnnnnnnnnnnnnnnnnnnnn)\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    // c\n" ++
        "    b &&\n" ++
        "    options.before !==\n" ++
        "        sourceCode.isSpaceBetween(previousToken, tokennnnnnnnnnnnnnnnnnnnnnnnnn)\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "while (\n" ++
        "    a &&\n" ++
        "    /* c */\n" ++
        "    b &&\n" ++
        "    options.before !== sourceCode.isSpaceBetween(previousToken, " ++
        "tokennnnnnnnnnnnnnnnnnnnnnnnnn) && c\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    /* c */\n" ++
        "    a && b\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a && b\n" ++
        "    /* c */\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    // c\n" ++
        "    a && b\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a && b\n" ++
        "    // c\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a && b // c\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a && /* c */ b\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a /* c */ && b\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    (b ||\n" ++
        "      /* c */\n" ++
        "      d)\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    // c\n" ++
        "    (b || ccccccccccccccccccccccccccccccccccccccccccccccccccc || " ++
        "dddddddddddddddddddddddddddddddddddddddd)\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    // c\n" ++
        "    a === b\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    /* c */\n" ++
        "    a\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    // c\n" ++
        "    a.b(cccccccccccccccccccccccccccccccccccccccccc, " ++
        "ddddddddddddddddddddddddddddddddddddddddddddd)\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    // c\n" ++
        "    !a.b(cccccccccccccccccccccccccccccccccccccccccc, " ++
        "ddddddddddddddddddddddddddddddddddddddddddddd)\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n";

    const wanted_b = "if (\n" ++
        "    a &&\n" ++
        "    b &&\n" ++
        "    /* c */\n" ++
        "    d\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    // c\n" ++
        "    b &&\n" ++
        "    d\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    b &&\n" ++
        "    d\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    b && // e\n" ++
        "    d\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    /* c */\n" ++
        "    b &&\n" ++
        "    options.before !==\n" ++
        "        sourceCode.isSpaceBetween(previousToken, tokennnnnnnnnnnnnnnnnnnnnnnnnn)\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    // c\n" ++
        "    b &&\n" ++
        "    options.before !==\n" ++
        "        sourceCode.isSpaceBetween(previousToken, tokennnnnnnnnnnnnnnnnnnnnnnnnn)\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    // c\n" ++
        "    b &&\n" ++
        "    options.before !==\n" ++
        "        sourceCode.isSpaceBetween(previousToken, tokennnnnnnnnnnnnnnnnnnnnnnnnn)\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "while (\n" ++
        "    a &&\n" ++
        "    /* c */\n" ++
        "    b &&\n" ++
        "    options.before !==\n" ++
        "        sourceCode.isSpaceBetween(previousToken, tokennnnnnnnnnnnnnnnnnnnnnnnnn) &&\n" ++
        "    c\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    /* c */\n" ++
        "    a &&\n" ++
        "    b\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    b\n" ++
        "    /* c */\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    // c\n" ++
        "    a &&\n" ++
        "    b\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    b\n" ++
        "    // c\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    b // c\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (a && /* c */ b) {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (a /* c */ && b) {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    (b ||\n" ++
        "        /* c */\n" ++
        "        d)\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    // c\n" ++
        "    (b ||\n" ++
        "        ccccccccccccccccccccccccccccccccccccccccccccccccccc ||\n" ++
        "        dddddddddddddddddddddddddddddddddddddddd)\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    // c\n" ++
        "    a === b\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    /* c */\n" ++
        "    a\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    // c\n" ++
        "    a.b(\n" ++
        "        cccccccccccccccccccccccccccccccccccccccccc,\n" ++
        "        ddddddddddddddddddddddddddddddddddddddddddddd,\n" ++
        "    )\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n" ++
        "if (\n" ++
        "    // c\n" ++
        "    !a.b(\n" ++
        "        cccccccccccccccccccccccccccccccccccccccccc,\n" ++
        "        ddddddddddddddddddddddddddddddddddddddddddddd,\n" ++
        "    )\n" ++
        ") {\n" ++
        "    x();\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a block comment that spans lines breaks the lists around it" {
    const source_a = "x = a && /*\n" ++
        " * c\n" ++
        " */\n" ++
        "b;\n" ++
        "[/*\n" ++
        " * c\n" ++
        " */\n" ++
        "a];\n" ++
        "x = () => /*\n" ++
        " * c\n" ++
        " */\n" ++
        "a;\n" ++
        "x = /*\n" ++
        " * c\n" ++
        " */\n" ++
        "a;\n" ++
        "async () => { await /*\n" ++
        " * c\n" ++
        " */\n" ++
        "a; };\n" ++
        "f(/*\n" ++
        " * c\n" ++
        " */\n" ++
        "a);\n" ++
        "f(a, /*\n" ++
        " * c\n" ++
        " */\n" ++
        "b);\n" ++
        "x = a ? /*\n" ++
        " * c\n" ++
        " */\n" ++
        "b : c;\n" ++
        "x = a ? b : /*\n" ++
        " * c\n" ++
        " */\n" ++
        "c;\n" ++
        "const x = /*\n" ++
        " * c\n" ++
        " */\n" ++
        "a;\n";

    const wanted_a = "x =\n" ++
        "    a /*\n" ++
        "     * c\n" ++
        "     */ && b;\n" ++
        "[\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    a,\n" ++
        "];\n" ++
        "x = () =>\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    a;\n" ++
        "x =\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    a;\n" ++
        "async () => {\n" ++
        "    await /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    a;\n" ++
        "};\n" ++
        "f(\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    a,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a /*\n" ++
        "     * c\n" ++
        "     */,\n" ++
        "    b,\n" ++
        ");\n" ++
        "x = a\n" ++
        "    ? /*\n" ++
        "       * c\n" ++
        "       */\n" ++
        "      b\n" ++
        "    : c;\n" ++
        "x = a\n" ++
        "    ? b\n" ++
        "    : /*\n" ++
        "       * c\n" ++
        "       */\n" ++
        "      c;\n" ++
        "const x =\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    a;\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "const x = /*\n" ++
        " * c\n" ++
        " */\n" ++
        "f(a, b);\n" ++
        "function f(a = /*\n" ++
        " * c\n" ++
        " */\n" ++
        "1) {}\n" ++
        "class A {\n" ++
        "    b = /*\n" ++
        " * c\n" ++
        " */\n" ++
        "a;\n" ++
        "}\n" ++
        "if (/*\n" ++
        " * c\n" ++
        " */\n" ++
        "a) b;\n" ++
        "x = { /*\n" ++
        " * c\n" ++
        " */\n" ++
        "a };\n" ++
        "new A(/*\n" ++
        " * c\n" ++
        " */\n" ++
        "a);\n" ++
        "x = !/*\n" ++
        " * c\n" ++
        " */\n" ++
        "a;\n" ++
        "function f(/*\n" ++
        " * c\n" ++
        " */\n" ++
        "a) {}\n" ++
        "(/*\n" ++
        " * c\n" ++
        " */\n" ++
        "a || b).c();\n" ++
        "x = a + /*\n" ++
        " * c\n" ++
        " */\n" ++
        "b;\n" ++
        "x = { a: /*\n" ++
        " * c\n" ++
        " */\n" ++
        "b };\n" ++
        "function f() {\n" ++
        "    return (/*\n" ++
        " * c\n" ++
        " */\n" ++
        "a);\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (/*\n" ++
        " * c\n" ++
        " */\n" ++
        "a);\n" ++
        "}\n" ++
        "x = `${/*\n" ++
        " * c\n" ++
        " */\n" ++
        "a}`;\n" ++
        "x = a && /*\n" ++
        "c */ b;\n" ++
        "[/*\n" ++
        "c */ a];\n" ++
        "x = () => /*\n" ++
        "c */ a;\n" ++
        "x = /*\n" ++
        "c */ a;\n" ++
        "async () => { await /*\n" ++
        "c */ a; };\n" ++
        "f(/*\n" ++
        "c */ a);\n" ++
        "f(a, /*\n" ++
        "c */ b);\n" ++
        "x = a ? /*\n" ++
        "c */ b : c;\n" ++
        "x = a ? b : /*\n" ++
        "c */ c;\n";

    const wanted_b = "const x =\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    f(a, b);\n" ++
        "function f(\n" ++
        "    a /*\n" ++
        "     * c\n" ++
        "     */ = 1,\n" ++
        ") {}\n" ++
        "class A {\n" ++
        "    b =\n" ++
        "        /*\n" ++
        "         * c\n" ++
        "         */\n" ++
        "        a;\n" ++
        "}\n" ++
        "if (\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    a\n" ++
        ")\n" ++
        "    b;\n" ++
        "x = {\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    a,\n" ++
        "};\n" ++
        "new A(\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    a,\n" ++
        ");\n" ++
        "x = !(\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    a\n" ++
        ");\n" ++
        "function f(\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    a,\n" ++
        ") {}\n" ++
        "/*\n" ++
        " * c\n" ++
        " */\n" ++
        "(a || b).c();\n" ++
        "x =\n" ++
        "    a /*\n" ++
        "     * c\n" ++
        "     */ + b;\n" ++
        "x = {\n" ++
        "    a /*\n" ++
        "     * c\n" ++
        "     */: b,\n" ++
        "};\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        /*\n" ++
        "         * c\n" ++
        "         */\n" ++
        "        a\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        /*\n" ++
        "         * c\n" ++
        "         */\n" ++
        "        a\n" ++
        "    );\n" ++
        "}\n" ++
        "x = `${\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    a\n" ++
        "}`;\n" ++
        "x =\n" ++
        "    a &&\n" ++
        "    /*\n" ++
        "c */ b;\n" ++
        "[\n" ++
        "    /*\n" ++
        "c */ a,\n" ++
        "];\n" ++
        "x = () =>\n" ++
        "    /*\n" ++
        "c */ a;\n" ++
        "x = /*\n" ++
        "c */ a;\n" ++
        "async () => {\n" ++
        "    await /*\n" ++
        "c */ a;\n" ++
        "};\n" ++
        "f(\n" ++
        "    /*\n" ++
        "c */ a,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a,\n" ++
        "    /*\n" ++
        "c */ b,\n" ++
        ");\n" ++
        "x = a\n" ++
        "    ? /*\n" ++
        "c */ b\n" ++
        "    : c;\n" ++
        "x = a\n" ++
        "    ? b\n" ++
        "    : /*\n" ++
        "c */ c;\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "const x = /*\n" ++
        "c */ a;\n";

    try expect_javascript(&.{ .source = source_c, .wanted = source_c });

    const source_d = "const x = /*\n" ++
        "c */ f(a, b);\n" ++
        "function f(a = /*\n" ++
        "c */ 1) {}\n" ++
        "class A {\n" ++
        "    b = /*\n" ++
        "c */ a;\n" ++
        "}\n" ++
        "x = { /*\n" ++
        "c */ a };\n" ++
        "new A(/*\n" ++
        "c */ a);\n" ++
        "x = !/*\n" ++
        "c */ a;\n" ++
        "function f(/*\n" ++
        "c */ a) {}\n" ++
        "(/*\n" ++
        "c */ a || b).c();\n" ++
        "x = a + /*\n" ++
        "c */ b;\n" ++
        "x = { a: /*\n" ++
        "c */ b };\n" ++
        "function f() {\n" ++
        "    return (/*\n" ++
        "c */ a);\n" ++
        "}\n" ++
        "f(.../*\n" ++
        "c */ a);\n" ++
        "function f() {\n" ++
        "    throw (/*\n" ++
        "c */ a);\n" ++
        "}\n" ++
        "x = `${/*\n" ++
        "c */ a}`;\n";

    const wanted_d = "const x = /*\n" ++
        "c */ f(a, b);\n" ++
        "function f(\n" ++
        "    a = /*\n" ++
        "c */ 1,\n" ++
        ") {}\n" ++
        "class A {\n" ++
        "    b = /*\n" ++
        "c */ a;\n" ++
        "}\n" ++
        "x = {\n" ++
        "    /*\n" ++
        "c */ a,\n" ++
        "};\n" ++
        "new A(\n" ++
        "    /*\n" ++
        "c */ a,\n" ++
        ");\n" ++
        "x = !(\n" ++
        "    /*\n" ++
        "c */ a\n" ++
        ");\n" ++
        "function f(\n" ++
        "    /*\n" ++
        "c */ a,\n" ++
        ") {}\n" ++
        "/*\n" ++
        "c */ (a || b).c();\n" ++
        "x =\n" ++
        "    a +\n" ++
        "    /*\n" ++
        "c */ b;\n" ++
        "x = {\n" ++
        "    a: /*\n" ++
        "c */ b,\n" ++
        "};\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        /*\n" ++
        "c */ a\n" ++
        "    );\n" ++
        "}\n" ++
        "f(\n" ++
        "    .../*\n" ++
        "c */ a,\n" ++
        ");\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        /*\n" ++
        "c */ a\n" ++
        "    );\n" ++
        "}\n" ++
        "x = `${\n" ++
        "    /*\n" ++
        "c */ a\n" ++
        "}`;\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "type A = /*\n" ++
        " * c\n" ++
        " */\n" ++
        "B;\n" ++
        "type A<T extends /*\n" ++
        " * c\n" ++
        " */\n" ++
        "B> = T;\n" ++
        "interface A {\n" ++
        "    b: /*\n" ++
        " * c\n" ++
        " */\n" ++
        "C;\n" ++
        "}\n" ++
        "type A = [/*\n" ++
        " * c\n" ++
        " */\n" ++
        "B];\n" ++
        "type A = /*\n" ++
        "c */ B;\n" ++
        "let a: /*\n" ++
        "c */ B = c;\n" ++
        "type A<T extends /*\n" ++
        "c */ B> = T;\n" ++
        "interface A {\n" ++
        "    b: /*\n" ++
        "c */ C;\n" ++
        "}\n" ++
        "function f(): /*\n" ++
        "c */ A {}\n" ++
        "type A = [/*\n" ++
        "c */ B];\n";

    const wanted_e = "type A =\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    B;\n" ++
        "type A<\n" ++
        "    T extends /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    B,\n" ++
        "> = T;\n" ++
        "interface A {\n" ++
        "    b: /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    C;\n" ++
        "}\n" ++
        "type A = [\n" ++
        "    /*\n" ++
        "     * c\n" ++
        "     */\n" ++
        "    B,\n" ++
        "];\n" ++
        "type A = /*\n" ++
        "c */ B;\n" ++
        "let a: /*\n" ++
        "c */ B = c;\n" ++
        "type A<\n" ++
        "    T extends /*\n" ++
        "c */ B,\n" ++
        "> = T;\n" ++
        "interface A {\n" ++
        "    b: /*\n" ++
        "c */ C;\n" ++
        "}\n" ++
        "function f(): /*\n" ++
        "c */ A {}\n" ++
        "type A = [\n" ++
        "    /*\n" ++
        "c */ B,\n" ++
        "];\n";

    try expect_typescript(&.{ .source = source_e, .wanted = wanted_e });
}

test "a comment before the while of a do loop goes into its parentheses" {
    const source = "do {\n" ++
        "    b();\n" ++
        "}\n" ++
        "\n" ++
        "while (a);\n" ++
        "do {\n" ++
        "    b();\n" ++
        "}\n" ++
        "// note\n" ++
        "\n" ++
        "while (a);\n" ++
        "do {\n" ++
        "    b();\n" ++
        "}\n" ++
        "\n" ++
        "// note\n" ++
        "while (a);\n" ++
        "do {\n" ++
        "    b();\n" ++
        "}\n" ++
        "\n" ++
        "// note\n" ++
        "\n" ++
        "while (a);\n" ++
        "do { b(); }\n" ++
        "// note\n" ++
        "while (a);\n" ++
        "do { b(); }\n" ++
        "/* note */\n" ++
        "while (a);\n" ++
        "do { b(); } // note\n" ++
        "while (a);\n" ++
        "do { b(); } /* note */ while (a);\n" ++
        "do { b(); }\n" ++
        "\n" ++
        "// note\n" ++
        "\n" ++
        "while (a && b);\n" ++
        "do b();\n" ++
        "// note\n" ++
        "while (a);\n" ++
        "do { b(); }\n" ++
        "// one\n" ++
        "// two\n" ++
        "while (a);\n" ++
        "do { b(); }\n" ++
        "/* one */\n" ++
        "// two\n" ++
        "while (a);\n";

    const wanted = "do {\n" ++
        "    b();\n" ++
        "} while (a);\n" ++
        "do {\n" ++
        "    b();\n" ++
        "} while (\n" ++
        "    // note\n" ++
        "    a\n" ++
        ");\n" ++
        "do {\n" ++
        "    b();\n" ++
        "} while (\n" ++
        "    // note\n" ++
        "    a\n" ++
        ");\n" ++
        "do {\n" ++
        "    b();\n" ++
        "} while (\n" ++
        "    // note\n" ++
        "    a\n" ++
        ");\n" ++
        "do {\n" ++
        "    b();\n" ++
        "} while (\n" ++
        "    // note\n" ++
        "    a\n" ++
        ");\n" ++
        "do {\n" ++
        "    b();\n" ++
        "} while (/* note */ a);\n" ++
        "do {\n" ++
        "    b();\n" ++
        "} while (a); // note\n" ++
        "do {\n" ++
        "    b();\n" ++
        "} /* note */ while (a);\n" ++
        "do {\n" ++
        "    b();\n" ++
        "} while (\n" ++
        "    // note\n" ++
        "    a &&\n" ++
        "    b\n" ++
        ");\n" ++
        "do b();\n" ++
        "while (\n" ++
        "    // note\n" ++
        "    a\n" ++
        ");\n" ++
        "do {\n" ++
        "    b();\n" ++
        "} while (\n" ++
        "    // one\n" ++
        "    // two\n" ++
        "    a\n" ++
        ");\n" ++
        "do {\n" ++
        "    b();\n" ++
        "} while (\n" ++
        "    /* one */\n" ++
        "    // two\n" ++
        "    a\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a comment in an import attribute goes above the attribute" {
    const source = "import a22 from \"./a.json\" with {\n" ++
        "type: // comment\n" ++
        "\"json\"\n" ++
        "};\n" ++
        "import a32 from \"./a.json\" with{\n" ++
        "type:\n" ++
        "/* comment */\n" ++
        "\"json\"\n" ++
        "};\n" ++
        "import a33 from \"./a.json\" with{\n" ++
        "type /* comment */ : \"json\"\n" ++
        "};\n" ++
        "import a34 from \"./a.json\" with{\n" ++
        "type // comment\n" ++
        ": \"json\"\n" ++
        "};\n" ++
        "import a35 from \"./a.json\" with{\n" ++
        "type: /* comment */ \"json\"\n" ++
        "};\n" ++
        "import a36 from \"./a.json\" with{\n" ++
        "// comment\n" ++
        "type: \"json\", // d\n" ++
        "b: \"c\" // e\n" ++
        "};\n" ++
        "import a37 from \"./a.json\" with{ type: \"json\", b: /* comment */ \"json\" };\n" ++
        "import a38 from \"./a.json\" with{ type: \"json\", b: // comment\n" ++
        "\"json\" };\n" ++
        "import a41 from \"./a.json\" /* c */ with { type: \"json\", b: \"json\" };\n";

    const wanted = "import a22 from \"./a.json\" with {\n" ++
        "    // comment\n" ++
        "    type: \"json\",\n" ++
        "};\n" ++
        "import a32 from \"./a.json\" with {\n" ++
        "    /* comment */\n" ++
        "    type: \"json\",\n" ++
        "};\n" ++
        "import a33 from \"./a.json\" with { type: /* comment */ \"json\" };\n" ++
        "import a34 from \"./a.json\" with {\n" ++
        "    // comment\n" ++
        "    type: \"json\",\n" ++
        "};\n" ++
        "import a35 from \"./a.json\" with { type: /* comment */ \"json\" };\n" ++
        "import a36 from \"./a.json\" with {\n" ++
        "    // comment\n" ++
        "    type: \"json\", // d\n" ++
        "    b: \"c\", // e\n" ++
        "};\n" ++
        "import a37 from \"./a.json\" with { type: \"json\", b: /* comment */ \"json\" };\n" ++
        "import a38 from \"./a.json\" with {\n" ++
        "    type: \"json\",\n" ++
        "    // comment\n" ++
        "    b: \"json\",\n" ++
        "};\n" ++
        "import a41 from \"./a.json\" /* c */ with { type: \"json\", b: \"json\" };\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a comment behind the leading bar of a union keeps the bar" {
    const source_a = "class A {\n" ++
        "  set oncurrententrychange(\n" ++
        "    handler:\n" ++
        "      | // tslint:disable-next-line:no-any\n" ++
        "        ((this: Navigation, ev: NavigationCurrentEntryChangeEvent) => any)\n" ++
        "      | null,\n" ++
        "  ) {\n" ++
        "    a;\n" ++
        "  }\n" ++
        "}\n";

    const wanted_a = "class A {\n" ++
        "    set oncurrententrychange(handler:\n" ++
        "        | // tslint:disable-next-line:no-any\n" ++
        "        ((this: Navigation, ev: NavigationCurrentEntryChangeEvent) => any)\n" ++
        "        | null,) {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class A {\n" ++
        "  set x(\n" ++
        "    handler:\n" ++
        "      | // tslint\n" ++
        "        ((this: Navigation) => any)\n" ++
        "      | null,\n" ++
        "  ) {\n" ++
        "    a;\n" ++
        "  }\n" ++
        "}\n";

    const wanted_b = "class A {\n" ++
        "    set x(handler:\n" ++
        "        | // tslint\n" ++
        "        ((this: Navigation) => any)\n" ++
        "        | null,) {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "class A {\n" ++
        "  set x(\n" ++
        "    handler:\n" ++
        "      | // tslint\n" ++
        "        B\n" ++
        "      | null\n" ++
        "  ) {\n" ++
        "    a;\n" ++
        "  }\n" ++
        "}\n";

    const wanted_c = "class A {\n" ++
        "    set x(handler:\n" ++
        "        | // tslint\n" ++
        "        B\n" ++
        "        | null) {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "class A {\n" ++
        "  get x():\n" ++
        "      | // tslint\n" ++
        "        B\n" ++
        "      | null {\n" ++
        "    a;\n" ++
        "  }\n" ++
        "}\n" ++
        "function f(\n" ++
        "    handler:\n" ++
        "      | // tslint\n" ++
        "        B\n" ++
        "      | null\n" ++
        "  ) {\n" ++
        "    a;\n" ++
        "  }\n" ++
        "let handler:\n" ++
        "      | // tslint\n" ++
        "        B\n" ++
        "      | null;\n" ++
        "type handler =\n" ++
        "      | // tslint\n" ++
        "        B\n" ++
        "      | null;\n" ++
        "type handler =\n" ++
        "      | // tslint\n" ++
        "        ((this: Navigation) => any)\n" ++
        "      | null;\n" ++
        "interface A {\n" ++
        "    b:\n" ++
        "      | // tslint\n" ++
        "        ((this: Navigation) => any)\n" ++
        "      | null;\n" ++
        "}\n";

    const wanted_d = "class A {\n" ++
        "    get x():\n" ++
        "        | // tslint\n" ++
        "        B\n" ++
        "        | null {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n" ++
        "function f(\n" ++
        "    handler:\n" ++
        "        | // tslint\n" ++
        "        B\n" ++
        "        | null,\n" ++
        ") {\n" ++
        "    a;\n" ++
        "}\n" ++
        "let handler:\n" ++
        "    | // tslint\n" ++
        "    B\n" ++
        "    | null;\n" ++
        "type handler =\n" ++
        "    | // tslint\n" ++
        "    B\n" ++
        "    | null;\n" ++
        "type handler =\n" ++
        "    | // tslint\n" ++
        "    ((this: Navigation) => any)\n" ++
        "    | null;\n" ++
        "interface A {\n" ++
        "    b:\n" ++
        "        | // tslint\n" ++
        "        ((this: Navigation) => any)\n" ++
        "        | null;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "class A {\n" ++
        "    b:\n" ++
        "      | // tslint\n" ++
        "        ((this: Navigation) => any)\n" ++
        "      | null;\n" ++
        "}\n" ++
        "type A =\n" ++
        "    | A\n" ++
        "    | // c\n" ++
        "      B\n" ++
        "    | C;\n" ++
        "type A =\n" ++
        "    | /* c */ A\n" ++
        "    | /* d */ B\n" ++
        "    | C // e\n" ++
        "    ;\n" ++
        "type A =\n" ++
        "    | // c\n" ++
        "      A\n" ++
        "    | // d\n" ++
        "      B\n" ++
        "    | // e\n" ++
        "      C;\n" ++
        "type A = | // c\n" ++
        "    A | B;\n" ++
        "type A =\n" ++
        "    // b\n" ++
        "    | // c\n" ++
        "    A | B;\n" ++
        "let a: X< | // c\n" ++
        "    A | B>;\n" ++
        "type A = { a: | // c\n" ++
        "    A | B };\n" ++
        "type A = ( | // c\n" ++
        "    A | B)[];\n" ++
        "function f(): | // c\n" ++
        "    A | B {}\n" ++
        "type A =\n" ++
        "    | /* c\n" ++
        "    */\n" ++
        "    A | B;\n" ++
        "type A =\n" ++
        "    | /* c */\n" ++
        "    A | B;\n" ++
        "type A =\n" ++
        "    | /* c */ A\n" ++
        "    | B;\n" ++
        "type A =\n" ++
        "    /* c */ | A\n" ++
        "    | B;\n" ++
        "type A =\n" ++
        "    | A /* c */\n" ++
        "    | B;\n" ++
        "type A =\n" ++
        "    | A\n" ++
        "    | /* c */ B;\n" ++
        "type A =\n" ++
        "    | A\n" ++
        "    | B /* c */;\n" ++
        "type A =\n" ++
        "    | A\n" ++
        "    | B; /* c */\n" ++
        "type A = A | B // c\n" ++
        "    ;\n" ++
        "type A =\n" ++
        "    | /* c */ A\n" ++
        "    | B\n" ++
        "    | " ++
        "Ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
        "ccccccccccc;\n" ++
        "type A = /* c */ Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | " ++
        "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb;\n";

    const wanted_e = "class A {\n" ++
        "    b:\n" ++
        "        | // tslint\n" ++
        "        ((this: Navigation) => any)\n" ++
        "        | null;\n" ++
        "}\n" ++
        "type A =\n" ++
        "    | A // c\n" ++
        "    | B\n" ++
        "    | C;\n" ++
        "type A = /* c */ A | /* d */ B | C; // e\n" ++
        "type A =\n" ++
        "    | // c\n" ++
        "    A // d\n" ++
        "    | B // e\n" ++
        "    | C;\n" ++
        "type A =\n" ++
        "    | // c\n" ++
        "    A\n" ++
        "    | B;\n" ++
        "type A =\n" ++
        "    // b\n" ++
        "    | // c\n" ++
        "    A\n" ++
        "    | B;\n" ++
        "let a: X<\n" ++
        "    | // c\n" ++
        "    A\n" ++
        "    | B\n" ++
        ">;\n" ++
        "type A = {\n" ++
        "    a:\n" ++
        "        | // c\n" ++
        "        A\n" ++
        "        | B;\n" ++
        "};\n" ++
        "type A = (\n" ++
        "    | // c\n" ++
        "    A\n" ++
        "    | B\n" ++
        ")[];\n" ++
        "function f():\n" ++
        "    | // c\n" ++
        "    A\n" ++
        "    | B {}\n" ++
        "type A =\n" ++
        "    | /* c\n" ++
        "     */\n" ++
        "    A\n" ++
        "    | B;\n" ++
        "type A = /* c */ A | B;\n" ++
        "type A = /* c */ A | B;\n" ++
        "type A = /* c */ A | B;\n" ++
        "type A = A /* c */ | B;\n" ++
        "type A = A | /* c */ B;\n" ++
        "type A = A | B /* c */;\n" ++
        "type A = A | B; /* c */\n" ++
        "type A = A | B; // c\n" ++
        "type A =\n" ++
        "    | /* c */ A\n" ++
        "    | B\n" ++
        "    | " ++
        "Ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
        "ccccccccccc;\n" ++
        "type A =\n" ++
        "    /* c */\n" ++
        "    | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb;\n";

    try expect_typescript(&.{ .source = source_e, .wanted = wanted_e });
}

test "a comment behind a later bar of a union trails the member before it" {
    const source = "type A =\n" ++
        "    | A\n" ++
        "    // c\n" ++
        "    | B\n" ++
        "    | C;\n" ++
        "type A =\n" ++
        "    | A\n" ++
        "    |\n" ++
        "    // c\n" ++
        "    B\n" ++
        "    | C;\n" ++
        "type A =\n" ++
        "    | A\n" ++
        "    /* c */\n" ++
        "    | B\n" ++
        "    | C;\n" ++
        "type A =\n" ++
        "    | A\n" ++
        "    | /* c */\n" ++
        "    B\n" ++
        "    | C;\n" ++
        "type A =\n" ++
        "    | A\n" ++
        "    | /* c */ B\n" ++
        "    | " ++
        "Cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc;\n" ++
        "type A =\n" ++
        "    | A /* c */\n" ++
        "    | B\n" ++
        "    | " ++
        "Cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc;\n" ++
        "type A =\n" ++
        "    | A /* c */ | B\n" ++
        "    | " ++
        "Cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc;\n" ++
        "type A =\n" ++
        "    | // a\n" ++
        "    // b\n" ++
        "    A\n" ++
        "    | // c\n" ++
        "    // d\n" ++
        "    B;\n" ++
        "let a: A | // c\n" ++
        "    B;\n" ++
        "function f(a: | A | // c\n" ++
        "    B, b: C) {}\n" ++
        "type A =\n" ++
        "    & A\n" ++
        "    & // c\n" ++
        "    B\n" ++
        "    & C;\n" ++
        "type A =\n" ++
        "    | {\n" ++
        "        a: 1;\n" ++
        "      }\n" ++
        "    | // c\n" ++
        "      {\n" ++
        "        b: 1;\n" ++
        "      };\n" ++
        "type A =\n" ++
        "    | // c\n" ++
        "      {\n" ++
        "        a: 1;\n" ++
        "      }\n" ++
        "    | {\n" ++
        "        b: 1;\n" ++
        "      };\n" ++
        "type A =\n" ++
        "    | // c\n" ++
        "      {\n" ++
        "        a: 1;\n" ++
        "      }\n" ++
        "    | null;\n";

    const wanted = "type A =\n" ++
        "    | A\n" ++
        "    // c\n" ++
        "    | B\n" ++
        "    | C;\n" ++
        "type A =\n" ++
        "    | A\n" ++
        "    // c\n" ++
        "    | B\n" ++
        "    | C;\n" ++
        "type A =\n" ++
        "    | A\n" ++
        "    /* c */\n" ++
        "    | B\n" ++
        "    | C;\n" ++
        "type A = A /* c */ | B | C;\n" ++
        "type A =\n" ++
        "    | A\n" ++
        "    | /* c */ B\n" ++
        "    | " ++
        "Cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc;\n" ++
        "type A =\n" ++
        "    | A /* c */\n" ++
        "    | B\n" ++
        "    | " ++
        "Cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc;\n" ++
        "type A =\n" ++
        "    | A /* c */\n" ++
        "    | B\n" ++
        "    | " ++
        "Cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc;\n" ++
        "type A =\n" ++
        "    | // a\n" ++
        "    // b\n" ++
        "    A // c\n" ++
        "    // d\n" ++
        "    | B;\n" ++
        "let a:\n" ++
        "    | A // c\n" ++
        "    | B;\n" ++
        "function f(\n" ++
        "    a:\n" ++
        "        | A // c\n" ++
        "        | B,\n" ++
        "    b: C,\n" ++
        ") {}\n" ++
        "type A = A & // c\n" ++
        "    B &\n" ++
        "    C;\n" ++
        "type A =\n" ++
        "    | {\n" ++
        "          a: 1;\n" ++
        "      } // c\n" ++
        "    | {\n" ++
        "          b: 1;\n" ++
        "      };\n" ++
        "type A =\n" ++
        "    | // c\n" ++
        "    {\n" ++
        "          a: 1;\n" ++
        "      }\n" ++
        "    | {\n" ++
        "          b: 1;\n" ++
        "      };\n" ++
        "type A =\n" ++
        "    | // c\n" ++
        "    {\n" ++
        "          a: 1;\n" ++
        "      }\n" ++
        "    | null;\n";

    try expect_typescript(&.{ .source = source, .wanted = wanted });
}

test "a comment before a broken union goes above the union" {
    const source_a = "type A6 = /*1*/ A\n" ++
        "          // A comment to force break\n" ++
        "          | B;\n" ++
        "let a: /*1*/ | A\n" ++
        "          // A comment to force break\n" ++
        "          | B;\n";

    const wanted_a = "type A6 =\n" ++
        "    /*1*/\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B;\n" ++
        "let a: /*1*/\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B;\n";

    try expect_typescript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "let a: /*1*/ A\n" ++
        "          // A comment to force break\n" ++
        "          | B = c;\n" ++
        "class I { a: /*1*/ | A\n" ++
        "          // A comment to force break\n" ++
        "          | B; }\n" ++
        "function f(a: /*1*/ | A\n" ++
        "          // A comment to force break\n" ++
        "          | B) {}\n";

    const wanted_b = "let a: /*1*/\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B = c;\n" ++
        "class I {\n" ++
        "    a: /*1*/\n" ++
        "        | A\n" ++
        "        // A comment to force break\n" ++
        "        | B;\n" ++
        "}\n" ++
        "function f(\n" ++
        "    a: /*1*/\n" ++
        "        | A\n" ++
        "        // A comment to force break\n" ++
        "        | B,\n" ++
        ") {}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "function f(): /*1*/ | A\n" ++
        "          // A comment to force break\n" ++
        "          | B {}\n" ++
        "type A = /*1*/ | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | " ++
        "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccc;\n" ++
        "type A = /*1*/ Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | " ++
        "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccc;\n" ++
        "type A =\n" ++
        "    /*1*/ | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | " ++
        "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccc;\n" ++
        "type A =\n" ++
        "    /*1*/\n" ++
        "    | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | " ++
        "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccc;\n" ++
        "type A = /*1*/\n" ++
        "    | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | " ++
        "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccc;\n" ++
        "let a: /*1*/ | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | " ++
        "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccc;\n" ++
        "interface I { a: /*1*/ | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | " ++
        "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccc; }\n";

    const wanted_c = "function f(): /*1*/\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B {}\n" ++
        "type A =\n" ++
        "    /*1*/\n" ++
        "    | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    | Cccccccc;\n" ++
        "type A =\n" ++
        "    /*1*/\n" ++
        "    | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    | Cccccccc;\n" ++
        "type A =\n" ++
        "    /*1*/\n" ++
        "    | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    | Cccccccc;\n" ++
        "type A =\n" ++
        "    /*1*/\n" ++
        "    | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    | Cccccccc;\n" ++
        "type A =\n" ++
        "    /*1*/\n" ++
        "    | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    | Cccccccc;\n" ++
        "let a: /*1*/\n" ++
        "    | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    | Cccccccc;\n" ++
        "interface I {\n" ++
        "    a: /*1*/\n" ++
        "        | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        | Cccccccc;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "function f(a: /*1*/ | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | " ++
        "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccc) {}\n" ++
        "type A = /*1*/ | { a: 1 } | {\n" ++
        "    b: 2 };\n";

    const wanted_d = "function f(\n" ++
        "    a: /*1*/\n" ++
        "        | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        | Cccccccc,\n" ++
        ") {}\n" ++
        "type A =\n" ++
        "    /*1*/\n" ++
        "    | { a: 1 }\n" ++
        "    | {\n" ++
        "          b: 2;\n" ++
        "      };\n";

    try expect_typescript(&.{ .source = source_d, .wanted = wanted_d });
}

test "a block comment before an annotation joins it when the member fits" {
    const source_a = "class A {\n" ++
        "    b: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "        \"reject\" = d;\n" ++
        "}\n";

    const wanted_a = "class A {\n" ++
        "    b: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "    \"reject\" = d;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class A {\n" ++
        "    b: /** c */\n" ++
        "        \"reject\" = d;\n" ++
        "}\n";

    const wanted_b = "class A {\n" ++
        "    b: /** c */ \"reject\" = d;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "class A {\n" ++
        "    b: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "        \"reject\";\n" ++
        "}\n";

    const wanted_c = "class A {\n" ++
        "    b: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "    \"reject\";\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "class A {\n" ++
        "    b: /** c */\n" ++
        "        \"reject\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "        (a: b) => c;\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b: /** c */\n" ++
        "        (a: b) => c;\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "        \"reject\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b: /** c */\n" ++
        "        \"reject\";\n" ++
        "}\n" ++
        "let b: /** c */\n" ++
        "    \"reject\";\n";

    const wanted_d = "class A {\n" ++
        "    b: /** c */\n" ++
        "    \"reject\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "    (a: b) => c;\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b: /** c */ (a: b) => c;\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "    \"reject\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b: /** c */ \"reject\";\n" ++
        "}\n" ++
        "let b: /** c */ \"reject\";\n";

    try expect_typescript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "let b: /** c */\n" ++
        "    \"reject\" = d;\n" ++
        "interface A {\n" ++
        "    b: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "        { a: b };\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b: /** c */\n" ++
        "        { a: b };\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b?: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "        \"reject\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b?: /** c */\n" ++
        "        \"reject\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b:\n" ++
        "        /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "        \"reject\";\n" ++
        "}\n" ++
        "function f(b: /** c */\n" ++
        "    \"reject\") {}\n";

    const wanted_e = "let b: /** c */ \"reject\" = d;\n" ++
        "interface A {\n" ++
        "    b: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "    { a: b };\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b: /** c */ { a: b };\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b?: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "    \"reject\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b?: /** c */ \"reject\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "    \"reject\";\n" ++
        "}\n" ++
        "function f(b: /** c */ \"reject\") {}\n";

    try expect_typescript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "function f(b: /** c */\n" ++
        "    \"reject\", d: e) {}\n";

    const wanted_f = "function f(b: /** c */ \"reject\", d: e) {}\n";

    try expect_typescript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "function f(): /** c */\n" ++
        "    \"reject\" {}\n" ++
        "type A = {\n" ++
        "    b: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "        \"reject\";\n" ++
        "};\n" ++
        "type A = {\n" ++
        "    b: /** c */\n" ++
        "        \"reject\";\n" ++
        "};\n" ++
        "interface A {\n" ++
        "    b: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "        \"reject\" | \"accept\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b: /** c */\n" ++
        "        \"reject\" | \"accept\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    rejectionMethod: /** User explicitly rejected/undid the suggestion or pressed " ++
        "Escape (when feature is) */\n" ++
        "    \"reject\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    rejectionMethod: /** User explicitly */\n" ++
        "    \"reject\";\n" ++
        "}\n" ++
        "export interface IEditTelemetryCodeRejectedData extends IEditTelemetryBaseData {\n" ++
        "\trejectionMethod: /** User */\n" ++
        "\t'reject';\n" ++
        "}\n" ++
        "interface A {\n" ++
        "\trejectionMethod: /** User */\n" ++
        "\t'reject';\n" ++
        "}\n" ++
        "interface A {\n" ++
        "\trejectionMethod: /** User */\n" ++
        "\tB;\n" ++
        "}\n" ++
        "interface A {\n" ++
        "\trejectionMethod: /** User explicitly rejected/undid the suggestion or pressed " ++
        "Escape (when feature is) */\n" ++
        "\tB;\n" ++
        "}\n";

    const wanted_g = "function f(): /** c */ \"reject\" {}\n" ++
        "type A = {\n" ++
        "    b: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "    \"reject\";\n" ++
        "};\n" ++
        "type A = {\n" ++
        "    b: /** c */ \"reject\";\n" ++
        "};\n" ++
        "interface A {\n" ++
        "    b: /** cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc " ++
        "*/\n" ++
        "    \"reject\" | \"accept\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    b: /** c */ \"reject\" | \"accept\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    rejectionMethod: /** User explicitly rejected/undid the suggestion or pressed " ++
        "Escape (when feature is) */\n" ++
        "    \"reject\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    rejectionMethod: /** User explicitly */ \"reject\";\n" ++
        "}\n" ++
        "export interface IEditTelemetryCodeRejectedData extends IEditTelemetryBaseData {\n" ++
        "    rejectionMethod: /** User */ \"reject\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    rejectionMethod: /** User */ \"reject\";\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    rejectionMethod: /** User */ B;\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    rejectionMethod: /** User explicitly rejected/undid the suggestion or pressed " ++
        "Escape (when feature is) */\n" ++
        "    B;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_g, .wanted = wanted_g });
}

test "a comment in front of the block of a loop keeps the header on its line" {
    const source_a = "for /*1*/ (const b of x) {}\n" ++
        "for /*1*/ (const b of x);\n" ++
        "for /*1*/ (const b in x) c;\n" ++
        "for /*1*/ (let a = 1; a < 2; a++) {}\n" ++
        "for /*1*/ (;;) {}\n" ++
        "async function f() { for await /*1*/ (const b of x) {} }\n" ++
        "async function f() { for /*1*/ await (const b of x) {} }\n" ++
        "for (const b of x) /*1*/ ;\n" ++
        "for (const b of x /*1*/) ;\n" ++
        "for (const b of x) /*1*/ c;\n" ++
        "for (const b of x /*1*/) {}\n" ++
        "for /*1*/ (b of x) {}\n" ++
        "for (const /*1*/ b of x) {}\n" ++
        "for (const /*1*/ b /*2*/ of /*3*/ x /*4*/) {}\n" ++
        "for (\n" ++
        "/*1*/ const b of x) {}\n" ++
        "for (\n" ++
        "/*1*/\n" ++
        "const b of x) {}\n" ++
        "for (const aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa /* 1 */ of " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb /* 2 */) {}\n" ++
        "for (const aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa of " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb) {}\n" ++
        "for (/* 1 */ const aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa of " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb) {}\n" ++
        "for (const b of x) // 1\n" ++
        ";\n" ++
        "for (let i = 0; i < 1; /* 1 */) {}\n" ++
        "for (let i = 0; /* 1 */;) {}\n" ++
        "for (/* 1 */;;) {}\n" ++
        "for (;/* 1 */;) {}\n" ++
        "for (;;/* 1 */) {}\n" ++
        "for (let i = 0; /* 1 */; i++) {}\n" ++
        "for (let i = 0;; /* 1 */ i++) {}\n" ++
        "for (; i < 1; /* 1 */) {}\n" ++
        "for (/* 1 */; i < 1;) {}\n" ++
        "for (/* 1 */;; i++) {}\n" ++
        "for (;/* 1 */; i++) {}\n";

    const wanted_a = "for (/*1*/ const b of x) {\n" ++
        "}\n" ++
        "for (/*1*/ const b of x);\n" ++
        "for (/*1*/ const b in x) c;\n" ++
        "for (/*1*/ let a = 1; a < 2; a++) {}\n" ++
        "for (;;) /*1*/ {}\n" ++
        "async function f() {\n" ++
        "    for await (/*1*/ const b of x) {\n" ++
        "    }\n" ++
        "}\n" ++
        "async function f() {\n" ++
        "    for await (/*1*/ const b of x) {\n" ++
        "    }\n" ++
        "}\n" ++
        "for (const b of x /*1*/);\n" ++
        "for (const b of x /*1*/);\n" ++
        "for (const b of x) /*1*/ c;\n" ++
        "for (const b of x /*1*/) {\n" ++
        "}\n" ++
        "for (/*1*/ b of x) {\n" ++
        "}\n" ++
        "for (const /*1*/ b of x) {\n" ++
        "}\n" ++
        "for (const /*1*/ b /*2*/ of /*3*/ x /*4*/) {\n" ++
        "}\n" ++
        "/*1*/ for (const b of x) {\n" ++
        "}\n" ++
        "/*1*/\n" ++
        "for (const b of x) {\n" ++
        "}\n" ++
        "for (const aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa /* 1 */ of " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb /* 2 */) {\n" ++
        "}\n" ++
        "for (const aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa of " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb) {\n" ++
        "}\n" ++
        "for (/* 1 */ const aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa of " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb) {\n" ++
        "}\n" ++
        "for (const b of x); // 1\n" ++
        "for (let i = 0; i < 1; ) /* 1 */ {}\n" ++
        "for (let i = 0; ; ) /* 1 */ {}\n" ++
        "for (;;) /* 1 */ {}\n" ++
        "for (;;) /* 1 */ {}\n" ++
        "for (;;) /* 1 */ {}\n" ++
        "for (let i = 0; ; /* 1 */ i++) {}\n" ++
        "for (let i = 0; ; /* 1 */ i++) {}\n" ++
        "for (; i < 1; ) /* 1 */ {}\n" ++
        "for (; /* 1 */ i < 1; ) {}\n" ++
        "for (; ; /* 1 */ i++) {}\n" ++
        "for (; ; /* 1 */ i++) {}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class A {\n" ++
        "    b() {\n" ++
        "        for (const id of a) {\n" ++
        "        }\n" ++
        "        const c = d.map(part => {\n" ++
        "            for (let i = 0; i < 1; /* m */) {\n" ++
        "            }\n" ++
        "            return part;\n" ++
        "        });\n" ++
        "    }\n" ++
        "}\n";

    const wanted_b = "class A {\n" ++
        "    b() {\n" ++
        "        for (const id of a) {\n" ++
        "        }\n" ++
        "        const c = d.map((part) => {\n" ++
        "            for (let i = 0; i < 1; ) /* m */ {}\n" ++
        "            return part;\n" ++
        "        });\n" ++
        "    }\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "class A {\n" ++
        "    b() {\n" ++
        "        const c = d.map(part => {\n" ++
        "            for (let i = 0; i < 1; /* m */) {\n" ++
        "            }\n" ++
        "            return part;\n" ++
        "        });\n" ++
        "    }\n" ++
        "}\n";

    const wanted_c = "class A {\n" ++
        "    b() {\n" ++
        "        const c = d.map((part) => {\n" ++
        "            for (let i = 0; i < 1; ) /* m */ {}\n" ++
        "            return part;\n" ++
        "        });\n" ++
        "    }\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "class A {\n" ++
        "    b() {\n" ++
        "        const c = d.map((part) => {\n" ++
        "            for (let i = 0; i < 1; i++) /* m */ {\n" ++
        "            }\n" ++
        "            return part;\n" ++
        "        });\n" ++
        "    }\n" ++
        "}\n" ++
        "function b() {\n" ++
        "        const c = d.map((part) => {\n" ++
        "            for (let i = 0; i < 1; i++) /* m */ {\n" ++
        "            }\n" ++
        "            return part;\n" ++
        "        });\n" ++
        "}\n";

    const wanted_d = "class A {\n" ++
        "    b() {\n" ++
        "        const c = d.map((part) => {\n" ++
        "            for (let i = 0; i < 1; i++) /* m */ {}\n" ++
        "            return part;\n" ++
        "        });\n" ++
        "    }\n" ++
        "}\n" ++
        "function b() {\n" ++
        "    const c = d.map((part) => {\n" ++
        "        for (let i = 0; i < 1; i++) /* m */ {}\n" ++
        "        return part;\n" ++
        "    });\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "class A {\n" ++
        "    b() {\n" ++
        "        const c = d.map((part) => {\n" ++
        "            for (let i = 0; i < 1; i++) /* m */ {\n" ++
        "                a();\n" ++
        "            }\n" ++
        "        });\n" ++
        "    }\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_e, .wanted = source_e });

    const source_f = "class A {\n" ++
        "    b() {\n" ++
        "        for (const id of a) {\n" ++
        "        }\n" ++
        "        const c = d.map((part) => {\n" ++
        "            for (let i = 0; i < 1; i++) /* m */ {\n" ++
        "                a();\n" ++
        "            }\n" ++
        "        });\n" ++
        "        if (a) {\n" ++
        "            try {\n" ++
        "            } catch (err) {\n" ++
        "            }\n" ++
        "        }\n" ++
        "        this.a<B>(\n" ++
        "        );\n" ++
        "    }\n" ++
        "}\n";

    const wanted_f = "class A {\n" ++
        "    b() {\n" ++
        "        for (const id of a) {\n" ++
        "        }\n" ++
        "        const c = d.map((part) => {\n" ++
        "            for (let i = 0; i < 1; i++) /* m */ {\n" ++
        "                a();\n" ++
        "            }\n" ++
        "        });\n" ++
        "        if (a) {\n" ++
        "            try {\n" ++
        "            } catch (err) {}\n" ++
        "        }\n" ++
        "        this.a<B>();\n" ++
        "    }\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "class A {\n" ++
        "    b() {\n" ++
        "        for (const id of a) {\n" ++
        "        }\n" ++
        "        const c = d.map((part) => {\n" ++
        "            for (let i = 0; i < 1; i++) /* m */ {\n" ++
        "                a();\n" ++
        "            }\n" ++
        "        });\n" ++
        "        this.a<B>(\n" ++
        "        );\n" ++
        "    }\n" ++
        "}\n";

    const wanted_g = "class A {\n" ++
        "    b() {\n" ++
        "        for (const id of a) {\n" ++
        "        }\n" ++
        "        const c = d.map((part) => {\n" ++
        "            for (let i = 0; i < 1; i++) /* m */ {\n" ++
        "                a();\n" ++
        "            }\n" ++
        "        });\n" ++
        "        this.a<B>();\n" ++
        "    }\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "class A {\n" ++
        "    b() {\n" ++
        "        for (const id of a) {\n" ++
        "        }\n" ++
        "        const c = d.map((part) => {\n" ++
        "            for (let i = 0; i < 1; i++) /* m */ {\n" ++
        "                a();\n" ++
        "            }\n" ++
        "        });\n" ++
        "        a < b;\n" ++
        "    }\n" ++
        "}\n" ++
        "for (const id of a) {\n" ++
        "}\n" ++
        "const c = d.map((part) => {\n" ++
        "    for (let i = 0; i < 1; i++) /* m */ {\n" ++
        "        a();\n" ++
        "    }\n" ++
        "});\n" ++
        "a > (b);\n";

    const wanted_h = "class A {\n" ++
        "    b() {\n" ++
        "        for (const id of a) {\n" ++
        "        }\n" ++
        "        const c = d.map((part) => {\n" ++
        "            for (let i = 0; i < 1; i++) /* m */ {\n" ++
        "                a();\n" ++
        "            }\n" ++
        "        });\n" ++
        "        a < b;\n" ++
        "    }\n" ++
        "}\n" ++
        "for (const id of a) {\n" ++
        "}\n" ++
        "const c = d.map((part) => {\n" ++
        "    for (let i = 0; i < 1; i++) /* m */ {\n" ++
        "        a();\n" ++
        "    }\n" ++
        "});\n" ++
        "a > b;\n";

    try expect_typescript(&.{ .source = source_h, .wanted = wanted_h });
}

test "a comment before an array hole leads the element after the holes" {
    const source = "x = [/* 0 */ , b];\n" ++
        "x = [\n" ++
        "/* 0 */\n" ++
        ", b];\n" ++
        "x = [\n" ++
        "// 0\n" ++
        ", b];\n" ++
        "x = [a, /* 0 */ , b];\n" ++
        "x = [a, /* 0 */\n" ++
        " , b];\n" ++
        "x = [a,\n" ++
        "/* 0 */\n" ++
        " , b];\n" ++
        "x = [a, , /* 0 */ b];\n" ++
        "x = [a,\n" ++
        "/* 0 */\n" ++
        "/* 1 */ , b];\n" ++
        "x = [a,\n" ++
        "/* 0 */\n" ++
        "/* 1 */\n" ++
        ", b];\n" ++
        "x = [\n" ++
        "/* 0 */\n" ++
        "/* 1 */ , b];\n" ++
        "x = [\n" ++
        "/* 0 */ , function () { a; }];\n" ++
        "x = [a,\n" ++
        "/* 0 */ , function () { a; }];\n";

    const wanted = "x = [/* 0 */ , b];\n" ++
        "x = [\n" ++
        "    ,\n" ++
        "    /* 0 */\n" ++
        "    b,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    ,\n" ++
        "    // 0\n" ++
        "    b,\n" ++
        "];\n" ++
        "x = [a, /* 0 */ , b];\n" ++
        "x = [a, /* 0 */ , b];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    /* 0 */\n" ++
        "    b,\n" ++
        "];\n" ++
        "x = [a, /* 0 */ , b];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    /* 0 */\n" ++
        "    /* 1 */ b,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    /* 0 */\n" ++
        "    /* 1 */\n" ++
        "    b,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    ,\n" ++
        "    /* 0 */\n" ++
        "    /* 1 */ b,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    ,\n" ++
        "    /* 0 */ function () {\n" ++
        "        a;\n" ++
        "    },\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    /* 0 */ function () {\n" ++
        "        a;\n" ++
        "    },\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a comment behind a dropped empty statement follows the statement before it" {
    const source_a = "a; // 1\n" ++
        "; // 2\n" ++
        "b;\n" ++
        "a; /* 1 */\n" ++
        "; /* 2 */\n" ++
        "b;\n" ++
        "a;\n" ++
        "// 1\n" ++
        ";\n" ++
        "b;\n" ++
        "a;\n" ++
        "/* 1 */ ;\n" ++
        "b;\n" ++
        "a; ;/* 1 */\n" ++
        "b;\n" ++
        "a; ;// 1\n" ++
        "b;\n" ++
        "function f() {}; // 1\n" ++
        "b;\n" ++
        "function f() {} // 1\n" ++
        "; // 2\n" ++
        "b;\n";

    const wanted_a = "a; // 1 // 2\n" ++
        "b;\n" ++
        "a; /* 1 */ /* 2 */\n" ++
        "b;\n" ++
        "a;\n" ++
        "// 1\n" ++
        "b;\n" ++
        "a;\n" ++
        "/* 1 */\n" ++
        "b;\n" ++
        "a; /* 1 */\n" ++
        "b;\n" ++
        "a; // 1\n" ++
        "b;\n" ++
        "function f() {} // 1\n" ++
        "b;\n" ++
        "function f() {} // 1 // 2\n" ++
        "b;\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "; // 1\n" ++
        "b;\n" ++
        "function f() {\n" ++
        "    ; // 1\n" ++
        "    b;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    b;\n" ++
        "    ; // 1\n" ++
        "}\n" ++
        "a;\n" ++
        ";\n" ++
        "// 1\n" ++
        "b;\n" ++
        "a;\n" ++
        "; // 1\n" ++
        "// 2\n" ++
        "b;\n" ++
        "class A {\n" ++
        "    a; // 1\n" ++
        "    ; // 2\n" ++
        "    b;\n" ++
        "}\n" ++
        "a; // 1\n" ++
        "/* 2 */ ; // 3\n" ++
        "b;\n" ++
        "a; /* 1 */ ; // 2\n" ++
        "b;\n" ++
        "a; ; // 1\n" ++
        "\n" ++
        "b;\n" ++
        "a;\n" ++
        "; /* 1 */\n" ++
        "\n" ++
        "b;\n" ++
        "a; // 1\n" ++
        "\n" ++
        "; // 2\n" ++
        "\n" ++
        "b;\n" ++
        "switch (a) {\n" ++
        "    default:\n" ++
        "        a; // 1\n" ++
        "        ; // 2\n" ++
        "        b;\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "        a; // 1\n" ++
        "        ; // 2\n" ++
        "        b;\n" ++
        "}\n" ++
        "do;\n" ++
        "// 11\n" ++
        "while (1);\n" ++
        "do; // 11\n" ++
        "while (1);\n" ++
        "do {} // 11\n" ++
        "while (1);\n" ++
        "do {}\n" ++
        "// 11\n" ++
        "while (1);\n";

    const wanted_b = "// 1\n" ++
        "b;\n" ++
        "function f() {\n" ++
        "    // 1\n" ++
        "    b;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    b; // 1\n" ++
        "}\n" ++
        "a;\n" ++
        "// 1\n" ++
        "b;\n" ++
        "a; // 1\n" ++
        "// 2\n" ++
        "b;\n" ++
        "class A {\n" ++
        "    a; // 1\n" ++
        "    // 2\n" ++
        "    b;\n" ++
        "}\n" ++
        "a; // 1\n" ++
        "/* 2 */ // 3\n" ++
        "b;\n" ++
        "a; /* 1 */ // 2\n" ++
        "b;\n" ++
        "a; // 1\n" ++
        "\n" ++
        "b;\n" ++
        "a; /* 1 */\n" ++
        "\n" ++
        "b;\n" ++
        "a; // 1 // 2\n" ++
        "\n" ++
        "b;\n" ++
        "switch (a) {\n" ++
        "    default:\n" ++
        "        a; // 1 // 2\n" ++
        "        b;\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "        a; // 1 // 2\n" ++
        "        b;\n" ++
        "}\n" ++
        "do;\n" ++
        "while (\n" ++
        "    // 11\n" ++
        "    1\n" ++
        ");\n" ++
        "do; // 11\n" ++
        "while (1);\n" ++
        "do {} while (1); // 11\n" ++
        "do {} while (\n" ++
        "    // 11\n" ++
        "    1\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a comment behind a removed parenthesis stays on its line" {
    const source_a = "x = (\n" ++
        "    a && b\n" ++
        ") /* c */ || d;\n" ++
        "x = (\n" ++
        "    a || b\n" ++
        ") /* c */ && d;\n" ++
        "x = (\n" ++
        "    a, b\n" ++
        ") /* c */;\n" ++
        "(\n" ++
        "    function () {}\n" ++
        ") /* c */ ();\n" ++
        "f((\n" ++
        "    a\n" ++
        ") /* c */, b);\n" ++
        "x = [(\n" ++
        "    a\n" ++
        ") /* c */, b];\n" ++
        "x = ( // d\n" ++
        "    a\n" ++
        ") /* c */;\n" ++
        "x = (\n" ++
        "    a // d\n" ++
        ") /* c */;\n" ++
        "x = ((\n" ++
        "    a\n" ++
        ") /* d */ ) /* c */;\n" ++
        "x = (\n" ++
        "    a\n" ++
        ") // c\n" ++
        "    + b;\n" ++
        "return_ = (\n" ++
        "    a\n" ++
        ")\n" ++
        "// c\n" ++
        "    + b;\n" ++
        "x = (\n" ++
        "    a = b\n" ++
        ") /* c */;\n" ++
        "x = (\n" ++
        "    a ? b : c\n" ++
        ") /* c */ ? d : e;\n" ++
        "if ((\n" ++
        "    a\n" ++
        ") /* c */) b;\n" ++
        "x = (\n" ++
        "    a\n" ++
        ") /* c */ .b;\n" ++
        "x = {\n" ++
        "    a: (\n" ++
        "        b\n" ++
        "    ) /* c */,\n" ++
        "};\n";

    const wanted_a = "x = (a && b) /* c */ || d;\n" ++
        "x = (a || b) /* c */ && d;\n" ++
        "x = (a, b) /* c */;\n" ++
        "(function () {})(/* c */);\n" ++
        "f(a /* c */, b);\n" ++
        "x = [a /* c */, b];\n" ++
        "x = // d\n" ++
        "    a /* c */;\n" ++
        "x = a /* c */; // d\n" ++
        "x = a /* d */ /* c */;\n" ++
        "x =\n" ++
        "    a + // c\n" ++
        "    b;\n" ++
        "return_ =\n" ++
        "    a +\n" ++
        "    // c\n" ++
        "    b;\n" ++
        "x = a = b /* c */;\n" ++
        "x = (a ? b : c) /* c */ ? d : e;\n" ++
        "if (a /* c */) b;\n" ++
        "x = a /* c */.b;\n" ++
        "x = {\n" ++
        "    a: b /* c */,\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = /* 0 */ (\n" ++
        "    /* 1 */ a);\n" ++
        "x = /* 0 */ (\n" ++
        "    // 1\n" ++
        "    a + b) * c;\n" ++
        "x = [a, , /* 0 */ , , ];\n";

    const wanted_b = "x = /* 0 */ /* 1 */ a;\n" ++
        "x =\n" ++
        "    /* 0 */\n" ++
        "    // 1\n" ++
        "    (a + b) * c;\n" ++
        "x = [a, , /* 0 */ , ,];\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "type A1 =\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ /* 4 */ {\n" ++
        "        key: string;\n" ++
        "    };\n" ++
        "type A1 =\n" ++
        "    /* 1 */ /* 2 */ {\n" ++
        "        key: string;\n" ++
        "    };\n" ++
        "type A1 =\n" ++
        "    /* 1 */\n" ++
        "    /* 3 */ {\n" ++
        "        key: string;\n" ++
        "    };\n" ++
        "const a1 =\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ /* 4 */ {\n" ++
        "        key: string,\n" ++
        "    };\n";

    const wanted_c = "type A1 =\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ /* 4 */ {\n" ++
        "        key: string;\n" ++
        "    };\n" ++
        "type A1 = /* 1 */ /* 2 */ {\n" ++
        "    key: string;\n" ++
        "};\n" ++
        "type A1 =\n" ++
        "    /* 1 */\n" ++
        "    /* 3 */ {\n" ++
        "        key: string;\n" ++
        "    };\n" ++
        "const a1 =\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ /* 4 */ {\n" ++
        "        key: string,\n" ++
        "    };\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "const a1 =\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ /* 4 */ function () {\n" ++
        "        key;\n" ++
        "    };\n";

    try expect_typescript(&.{ .source = source_d, .wanted = source_d });

    const source_e = "const a1 =\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ /* 4 */ // 5\n" ++
        "    /* 6 */ key;\n" ++
        "type A1 = /* 1 */ | /* 2 */ B;\n" ++
        "type A1 =\n" ++
        "    // 1\n" ++
        "    | /* 2 */ B;\n" ++
        "type A1 = & /* 1 */ B;\n" ++
        "type A1 = | (/* 1 */\n" ++
        "    B);\n";

    const wanted_e = "const a1 =\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ /* 4 */ // 5\n" ++
        "    /* 6 */ key;\n" ++
        "type A1 = /* 1 */ /* 2 */ B;\n" ++
        "type A1 =\n" ++
        "    // 1\n" ++
        "    /* 2 */ B;\n" ++
        "type A1 = /* 1 */ B;\n" ++
        "type A1 = /* 1 */ B;\n";

    try expect_typescript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "x =\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ b;\n" ++
        "x = /* 1 */ /* 2 */\n" ++
        "    /* 3 */ b;\n" ++
        "const x =\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ { a: 1 };\n";

    const wanted_f = "x = /* 1 */ /* 2 */ /* 3 */ b;\n" ++
        "x = /* 1 */ /* 2 */ /* 3 */ b;\n" ++
        "const x = /* 1 */ /* 2 */ /* 3 */ { a: 1 };\n";

    try expect_javascript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "const x =\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ function () {};\n" ++
        "f(\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ b, c);\n" ++
        "f(/* 1 */ /* 2 */\n" ++
        "    /* 3 */ b, c);\n" ++
        "x = {\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ b: 1 };\n" ++
        "x = [\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ b ];\n" ++
        "x = a ||\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ b;\n" ++
        "x = a ?\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ b : c;\n" ++
        "x = { a:\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ b };\n" ++
        "x = () =>\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ b;\n" ++
        "if (\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ b) c;\n" ++
        "/* 1 */ /* 2 */\n" ++
        "/* 3 */ b;\n" ++
        "x = \n" ++
        "    /* 1 */ // 2\n" ++
        "    /* 3 */ b;\n" ++
        "x = \n" ++
        "    /* 1 */ /* 2 */ b;\n";

    const wanted_g = "const x = /* 1 */ /* 2 */ /* 3 */ function () {};\n" ++
        "f(/* 1 */ /* 2 */ /* 3 */ b, c);\n" ++
        "f(/* 1 */ /* 2 */ /* 3 */ b, c);\n" ++
        "x = {\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ b: 1,\n" ++
        "};\n" ++
        "x = [/* 1 */ /* 2 */ /* 3 */ b];\n" ++
        "x = a || /* 1 */ /* 2 */ /* 3 */ b;\n" ++
        "x = a ? /* 1 */ /* 2 */ /* 3 */ b : c;\n" ++
        "x = { a: /* 1 */ /* 2 */ /* 3 */ b };\n" ++
        "x = () => /* 1 */ /* 2 */ /* 3 */ b;\n" ++
        "if (/* 1 */ /* 2 */ /* 3 */ b) c;\n" ++
        "/* 1 */ /* 2 */\n" ++
        "/* 3 */ b;\n" ++
        "x =\n" ++
        "    /* 1 */ // 2\n" ++
        "    /* 3 */ b;\n" ++
        "x = /* 1 */ /* 2 */ b;\n";

    try expect_javascript(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "type A2 = (| Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | " ++
        "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc)[];\n" ++
        "type A2 = (Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | " ++
        "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc)[];\n" ++
        "type A2 = (| A | B)[];\n" ++
        "let x: (| A | B)[] = 1;\n" ++
        "type A = B<| A | B>;\n" ++
        "type A = { a: | A | B; b: (| A | B)[] };\n" ++
        "type A = (| A | B) & C;\n" ++
        "type A = (& A & B) | C;\n" ++
        "type A = (& A & B)[];\n" ++
        "type A = | B;\n" ++
        "type A = & B;\n" ++
        "type A = [| B, | A | B];\n";

    const wanted_h = "type A2 = (\n" ++
        "    | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    | Cccccccccccccccccccc\n" ++
        ")[];\n" ++
        "type A2 = (\n" ++
        "    | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    | Cccccccccccccccccccc\n" ++
        ")[];\n" ++
        "type A2 = (A | B)[];\n" ++
        "let x: (A | B)[] = 1;\n" ++
        "type A = B<A | B>;\n" ++
        "type A = { a: A | B; b: (A | B)[] };\n" ++
        "type A = (A | B) & C;\n" ++
        "type A = (A & B) | C;\n" ++
        "type A = (A & B)[];\n" ++
        "type A = B;\n" ++
        "type A = B;\n" ++
        "type A = [B, A | B];\n";

    try expect_typescript(&.{ .source = source_h, .wanted = wanted_h });

    const source_i = "let x: | B;\n" ++
        "type A = | /* c */ B;\n" ++
        "type A = /* c */ | B;\n" ++
        "type A = \n" ++
        "    // c\n" ++
        "    | B;\n" ++
        "type A = | { a: 1 };\n" ++
        "type A = |\n" ++
        "{\n" ++
        "    a: 1\n" ++
        "};\n" ++
        "type A = | A extends B ? C : D;\n" ++
        "type A = & (| A | B);\n" ++
        "type A = & (& A & B);\n" ++
        "type A = | (& A & B);\n" ++
        "type A = (| (| (| A | B)));\n" ++
        "type A = (| (| (| A | B)))[];\n" ++
        "type A = | (| A | B)[];\n" ++
        "type A1 =\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ B;\n" ++
        "type A1 = /* 1 */ /* 2 */\n" ++
        "    /* 3 */ B;\n" ++
        "type A1 =\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ | B | C;\n" ++
        "type A1 =\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /* 3 */ { a: 1 };\n";

    const wanted_i = "let x: B;\n" ++
        "type A = /* c */ B;\n" ++
        "type A = /* c */ B;\n" ++
        "type A =\n" ++
        "    // c\n" ++
        "    B;\n" ++
        "type A = { a: 1 };\n" ++
        "type A = {\n" ++
        "    a: 1;\n" ++
        "};\n" ++
        "type A = A extends B ? C : D;\n" ++
        "type A = A | B;\n" ++
        "type A = A & B;\n" ++
        "type A = A & B;\n" ++
        "type A = A | B;\n" ++
        "type A = (A | B)[];\n" ++
        "type A = (A | B)[];\n" ++
        "type A1 = /* 1 */ /* 2 */ /* 3 */ B;\n" ++
        "type A1 = /* 1 */ /* 2 */ /* 3 */ B;\n" ++
        "type A1 = /* 1 */ /* 2 */ /* 3 */ B | C;\n" ++
        "type A1 = /* 1 */ /* 2 */ /* 3 */ { a: 1 };\n";

    try expect_typescript(&.{ .source = source_i, .wanted = wanted_i });
}

test "a comment in a clause list breaks the list" {
    const source_a = "class a implements z, // c\n" ++
        "    y {}\n";

    const wanted_a = "class a\n" ++
        "    implements\n" ++
        "        z, // c\n" ++
        "        y {}\n";

    try expect_typescript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class a implements z,\n" ++
        "    // c\n" ++
        "    y {}\n";

    const wanted_b = "class a\n" ++
        "    implements\n" ++
        "        z,\n" ++
        "        // c\n" ++
        "        y {}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "class a extends b implements z, // c\n" ++
        "    y {}\n" ++
        "interface a extends z, // c\n" ++
        "    y {}\n" ++
        "interface a extends z, y // c\n" ++
        "    {}\n";

    const wanted_c = "class a\n" ++
        "    extends b\n" ++
        "    implements\n" ++
        "        z, // c\n" ++
        "        y {}\n" ++
        "interface a\n" ++
        "    extends z, // c\n" ++
        "        y {}\n" ++
        "interface a extends z, y {\n" ++
        "    // c\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "class a implements z, y // c\n" ++
        "    { b; }\n";

    const wanted_d = "class a implements z, y {\n" ++
        "    // c\n" ++
        "    b;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "class a implements Zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz, " ++
        "Yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy {}\n";

    const wanted_e = "class a\n" ++
        "    implements\n" ++
        "        Zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz,\n" ++
        "        Yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy {}\n";

    try expect_typescript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "class a extends b implements " ++
        "Zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz, " ++
        "Yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy {}\n";

    const wanted_f = "class a\n" ++
        "    extends b\n" ++
        "    implements\n" ++
        "        Zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz,\n" ++
        "        Yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy {}\n";

    try expect_typescript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "class a implements z, /* c */ y {}\n";

    try expect_typescript(&.{ .source = source_g, .wanted = source_g });

    const source_h = "class a implements z /* c */, y {}\n";

    try expect_typescript(&.{ .source = source_h, .wanted = source_h });

    const source_i = "class a implements z // c\n" ++
        ", y {}\n";

    const wanted_i = "class a\n" ++
        "    implements\n" ++
        "        z, // c\n" ++
        "        y {}\n";

    try expect_typescript(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "class a implements z,\n" ++
        "/* c */\n" ++
        "y {}\n";

    const wanted_j = "class a\n" ++
        "    implements\n" ++
        "        z,\n" ++
        "        /* c */\n" ++
        "        y {}\n";

    try expect_typescript(&.{ .source = source_j, .wanted = wanted_j });

    const source_k = "class a implements z, /* c */\n" ++
        "y {}\n" ++
        "interface a extends z,\n" ++
        "// c\n" ++
        "y, w { b: c }\n";

    const wanted_k = "class a implements z /* c */, y {}\n" ++
        "interface a\n" ++
        "    extends z,\n" ++
        "        // c\n" ++
        "        y,\n" ++
        "        w {\n" ++
        "    b: c;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_k, .wanted = wanted_k });

    const source_l = "class a implements // c\n" ++
        "y, w { b; }\n";

    const wanted_l = "class a // c\n" ++
        "    implements y, w\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_l, .wanted = wanted_l });

    const source_m = "class a implements y, w // c\n" ++
        "{}\n";

    const wanted_m = "class a implements y, w {\n" ++
        "    // c\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_m, .wanted = wanted_m });

    const source_n = "class a implements y, w /* c */ {}\n";

    try expect_typescript(&.{ .source = source_n, .wanted = source_n });

    const source_o = "class a implements y /* c */\n" ++
        ", w {}\n";

    const wanted_o = "class a implements y /* c */, w {}\n";

    try expect_typescript(&.{ .source = source_o, .wanted = wanted_o });
}

test "comments before and behind implements keep their order" {
    const source_a = "class a9 extends\n" ++
        "// comment-b1\n" ++
        "b // comment-b2\n" ++
        "// comment-b3\n" ++
        " implements\n" ++
        "// comment-z1\n" ++
        "    z, // comment-z2\n" ++
        "    // comment-y1\n" ++
        "    y // comment-y2\n" ++
        "    {\n" ++
        "  constructor() {}\n" ++
        "}\n";

    const wanted_a = "class a9\n" ++
        "    // comment-b1\n" ++
        "    extends b // comment-b2\n" ++
        "    // comment-b3\n" ++
        "    // comment-z1\n" ++
        "    implements\n" ++
        "        z, // comment-z2\n" ++
        "        // comment-y1\n" ++
        "        y\n" ++
        "{\n" ++
        "    // comment-y2\n" ++
        "    constructor() {}\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class a9 extends b\n" ++
        "// comment-b3\n" ++
        " implements\n" ++
        "// comment-z1\n" ++
        "    z {\n" ++
        "  constructor() {}\n" ++
        "}\n";

    const wanted_b = "class a9\n" ++
        "    extends b\n" ++
        "    // comment-b3\n" ++
        "    // comment-z1\n" ++
        "    implements z\n" ++
        "{\n" ++
        "    constructor() {}\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "class a9 extends b\n" ++
        "// comment-b3\n" ++
        " implements\n" ++
        "    z {\n" ++
        "  constructor() {}\n" ++
        "}\n";

    const wanted_c = "class a9\n" ++
        "    extends b\n" ++
        "    // comment-b3\n" ++
        "    implements z\n" ++
        "{\n" ++
        "    constructor() {}\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "class a9 extends b // comment-b2\n" ++
        "// comment-b3\n" ++
        " implements z // comment-z1\n" ++
        " {\n" ++
        "  constructor() {}\n" ++
        "}\n";

    const wanted_d = "class a9\n" ++
        "    extends b // comment-b2\n" ++
        "    // comment-b3\n" ++
        "    implements z\n" ++
        "{\n" ++
        "    // comment-z1\n" ++
        "    constructor() {}\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "class a9 extends b\n" ++
        "// comment-b3\n" ++
        " implements // comment-z1\n" ++
        "    z {\n" ++
        "  constructor() {}\n" ++
        "}\n";

    const wanted_e = "class a9\n" ++
        "    extends b\n" ++
        "    // comment-b3\n" ++
        "    // comment-z1\n" ++
        "    implements z\n" ++
        "{\n" ++
        "    constructor() {}\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "class a9\n" ++
        "// comment-b3\n" ++
        " implements\n" ++
        "// comment-z1\n" ++
        "    z {\n" ++
        "  constructor() {}\n" ++
        "}\n";

    const wanted_f = "class a9\n" ++
        "    // comment-b3\n" ++
        "    // comment-z1\n" ++
        "    implements z\n" ++
        "{\n" ++
        "    constructor() {}\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_f, .wanted = wanted_f });
}

test "a comment in a for header goes to its clause or to the body" {
    const source_a = "for /* c */ (;;) { b }\n" ++
        "for (/* c */;;) { b }\n" ++
        "for (/* c */ a;;) { b }\n" ++
        "for /* c */ (a;;) { b }\n" ++
        "for (a of b /* c */);\n" ++
        "for (a of b) /* c */;\n" ++
        "for (/* c */;;);\n" ++
        "for (;/* c */;);\n" ++
        "for (;;/* c */);\n" ++
        "for (;;/* c */) { b }\n" ++
        "for /* c */ (;;);\n" ++
        "if (a) for (;;) /* c */;\n" ++
        "{ for (;;) /* c */; }\n" ++
        "for (let a = 0, b = 1 /* c */; a < b; a++) { d }\n" ++
        "for (let a = 0; a < b /* c */; a++) { d }\n" ++
        "for (let a = 0; a < b; a++ /* c */) { d }\n" ++
        "for (let a = 0; /* c */ a < b; a++) { d }\n" ++
        "for (let a = 0; a < b; /* c */ a++) { d }\n" ++
        "for (let a = 0; a < b; /* c */) { d }\n" ++
        "for (let a = 0; /* c */; a++) { d }\n" ++
        "for (let a = 0; // c\n" ++
        "a < b; a++) { d }\n" ++
        "for (let a = 0;\n" ++
        "// c\n" ++
        "a < b; a++) { d }\n" ++
        "for (\n" ++
        "// c\n" ++
        "let a = 0;\n" ++
        "a < b; a++) { d }\n" ++
        "for ( // c\n" ++
        "let a = 0;\n" ++
        "a < b; a++) { d }\n" ++
        "for (let a = 0;\n" ++
        "a < b;\n" ++
        "// c\n" ++
        "a++) { d }\n" ++
        "for (let a = 0;\n" ++
        "a < b;\n" ++
        "/* c */\n" ++
        "a++) { d }\n" ++
        "for (let a = 0; /* c */\n" ++
        "a < b;\n" ++
        "a++) { d }\n" ++
        "for (\n" ++
        "/* c */\n" ++
        "let a = 0;\n" ++
        "a < b;\n" ++
        "a++) { d }\n" ++
        "for (let a = 0;\n" ++
        "a < b;\n" ++
        "a++\n" ++
        ") // c\n" ++
        "d;\n" ++
        "for (let a = 0;\n" ++
        "a < b;\n" ++
        "a++\n" ++
        ")\n" ++
        "// c\n" ++
        "d;\n" ++
        "for (;;) /* c */\n" ++
        "{ }\n" ++
        "for (;;)\n" ++
        "/* c */\n" ++
        "{\n" ++
        "// d\n" ++
        "}\n";

    const wanted_a = "for (;;) /* c */ {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) /* c */ {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (/* c */ a; ; ) {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (/* c */ a; ; ) {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (a of b /* c */);\n" ++
        "for (a of b /* c */);\n" ++
        "/* c */\n" ++
        "for (;;);\n" ++
        "/* c */\n" ++
        "for (;;);\n" ++
        "/* c */\n" ++
        "for (;;);\n" ++
        "for (;;) /* c */ {\n" ++
        "    b;\n" ++
        "}\n" ++
        "/* c */\n" ++
        "for (;;);\n" ++
        "if (a) /* c */ for (;;);\n" ++
        "{\n" ++
        "    /* c */\n" ++
        "    for (;;);\n" ++
        "}\n" ++
        "for (let a = 0, b = 1 /* c */; a < b; a++) {\n" ++
        "    d;\n" ++
        "}\n" ++
        "for (let a = 0; a < b /* c */; a++) {\n" ++
        "    d;\n" ++
        "}\n" ++
        "for (let a = 0; a < b; a++ /* c */) {\n" ++
        "    d;\n" ++
        "}\n" ++
        "for (let a = 0; /* c */ a < b; a++) {\n" ++
        "    d;\n" ++
        "}\n" ++
        "for (let a = 0; a < b; /* c */ a++) {\n" ++
        "    d;\n" ++
        "}\n" ++
        "for (let a = 0; a < b; ) /* c */ {\n" ++
        "    d;\n" ++
        "}\n" ++
        "for (let a = 0; ; /* c */ a++) {\n" ++
        "    d;\n" ++
        "}\n" ++
        "for (\n" ++
        "    let a = 0; // c\n" ++
        "    a < b;\n" ++
        "    a++\n" ++
        ") {\n" ++
        "    d;\n" ++
        "}\n" ++
        "for (\n" ++
        "    let a = 0;\n" ++
        "    // c\n" ++
        "    a < b;\n" ++
        "    a++\n" ++
        ") {\n" ++
        "    d;\n" ++
        "}\n" ++
        "for (\n" ++
        "    // c\n" ++
        "    let a = 0;\n" ++
        "    a < b;\n" ++
        "    a++\n" ++
        ") {\n" ++
        "    d;\n" ++
        "}\n" ++
        "for (\n" ++
        "    // c\n" ++
        "    let a = 0;\n" ++
        "    a < b;\n" ++
        "    a++\n" ++
        ") {\n" ++
        "    d;\n" ++
        "}\n" ++
        "for (\n" ++
        "    let a = 0;\n" ++
        "    a < b;\n" ++
        "    // c\n" ++
        "    a++\n" ++
        ") {\n" ++
        "    d;\n" ++
        "}\n" ++
        "for (\n" ++
        "    let a = 0;\n" ++
        "    a < b;\n" ++
        "    /* c */\n" ++
        "    a++\n" ++
        ") {\n" ++
        "    d;\n" ++
        "}\n" ++
        "for (let a = 0 /* c */; a < b; a++) {\n" ++
        "    d;\n" ++
        "}\n" ++
        "for (\n" ++
        "    /* c */\n" ++
        "    let a = 0;\n" ++
        "    a < b;\n" ++
        "    a++\n" ++
        ") {\n" ++
        "    d;\n" ++
        "}\n" ++
        "for (\n" ++
        "    let a = 0;\n" ++
        "    a < b;\n" ++
        "    a++ // c\n" ++
        ")\n" ++
        "    d;\n" ++
        "for (let a = 0; a < b; a++)\n" ++
        "    // c\n" ++
        "    d;\n" ++
        "for (;;) /* c */ {}\n" ++
        "for (;;) /* c */\n" ++
        "{\n" ++
        "    // d\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "for ( ; ; )\n" ++
        "// c\n" ++
        "{ break ; }\n" ++
        "for (;;)\n" ++
        "/* c */\n" ++
        "{ break ; }\n" ++
        "for (;;) // c\n" ++
        "{ break ; }\n" ++
        "for (;;)\n" ++
        "// c\n" ++
        "break;\n" ++
        "for (;;)\n" ++
        "// c\n" ++
        "{ }\n" ++
        "for (;;)\n" ++
        "// c\n" ++
        ";\n" ++
        "for (;;)\n" ++
        "// c\n" ++
        "// d\n" ++
        "{ break ; }\n" ++
        "for (;;) /* c */\n" ++
        "{ break; }\n" ++
        "for (;;) // c\n" ++
        ";\n" ++
        "for (;;) /* c */;\n" ++
        "for (a;;)\n" ++
        "// c\n" ++
        ";\n" ++
        "for (a;b;c)\n" ++
        "// c\n" ++
        ";\n" ++
        "for (a;b;c) // c\n" ++
        ";\n" ++
        "for (;;) /* c */\n" ++
        "/* d */\n" ++
        "{ }\n" ++
        "for (;;) /* c */\n" ++
        "a;\n" ++
        "for (;;)\n" ++
        "/* c */\n" ++
        "a;\n" ++
        "for (a;;) /* c */\n" ++
        "{ b }\n" ++
        "for (a;;) // c\n" ++
        "{ b }\n" ++
        "for (;;) /* c */ { b }\n" ++
        "for (;;) // c\n" ++
        "// d\n" ++
        "{ b }\n" ++
        "for (;;)\n" ++
        "\n" ++
        "\n" ++
        "// c\n" ++
        "\n" ++
        "{ b }\n" ++
        "for (;;)\n" ++
        "/* c */\n" ++
        "\n" ++
        "{ b }\n" ++
        "b: for (;;)\n" ++
        "/* c */\n" ++
        "{ b }\n";

    const wanted_b = "for (;;) // c\n" ++
        "{\n" ++
        "    break;\n" ++
        "}\n" ++
        "for (;;) /* c */\n" ++
        "{\n" ++
        "    break;\n" ++
        "}\n" ++
        "for (;;) // c\n" ++
        "{\n" ++
        "    break;\n" ++
        "}\n" ++
        "for (;;)\n" ++
        "    // c\n" ++
        "    break;\n" ++
        "for (;;) // c\n" ++
        "{}\n" ++
        "// c\n" ++
        "for (;;);\n" ++
        "for (;;) // c\n" ++
        "// d\n" ++
        "{\n" ++
        "    break;\n" ++
        "}\n" ++
        "for (;;) /* c */\n" ++
        "{\n" ++
        "    break;\n" ++
        "}\n" ++
        "// c\n" ++
        "for (;;);\n" ++
        "/* c */\n" ++
        "for (;;);\n" ++
        "for (\n" ++
        "    a;\n" ++
        "    // c\n" ++
        "    ;\n" ++
        ");\n" ++
        "for (\n" ++
        "    a;\n" ++
        "    b;\n" ++
        "    c\n" ++
        "    // c\n" ++
        ");\n" ++
        "for (\n" ++
        "    a;\n" ++
        "    b;\n" ++
        "    c // c\n" ++
        ");\n" ++
        "for (;;) /* c */\n" ++
        "/* d */\n" ++
        "{}\n" ++
        "for (;;) /* c */ a;\n" ++
        "for (;;)\n" ++
        "    /* c */\n" ++
        "    a;\n" ++
        "for (a /* c */; ; ) {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (\n" ++
        "    a; // c\n" ++
        "    ;\n" ++
        ") {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) /* c */ {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) // c\n" ++
        "// d\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) // c\n" ++
        "\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) /* c */\n" ++
        "\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "b: for (;;) /* c */\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a block comment in an empty for header keeps the lines biome counts" {
    const source = "for (\n" ++
        "/* c */;;\n" ++
        ") { b; }\n" ++
        "for (\n" ++
        "/* c */;;\n" ++
        ") b;\n" ++
        "for (\n" ++
        "/* c */;;) { b; }\n" ++
        "for (\n" ++
        "/* c */;;) b;\n" ++
        "for (\n" ++
        "/* c */;;) {}\n" ++
        "for (/* c */;;\n" ++
        ") { b; }\n" ++
        "for (/* c */;;\n" ++
        ") b;\n" ++
        "for (/* c */;;\n" ++
        ") {}\n" ++
        "for (;;\n" ++
        "/* c */\n" ++
        ") { b; }\n" ++
        "for (;;\n" ++
        "/* c */\n" ++
        ") b;\n" ++
        "for (;;\n" ++
        "/* c */) { b; }\n" ++
        "for (;;\n" ++
        "/* c */) b;\n" ++
        "for (;;\n" ++
        "/* c */) {}\n" ++
        "for (;\n" ++
        "/* c */\n" ++
        ";) { b; }\n" ++
        "for (;\n" ++
        "/* c */\n" ++
        ";) b;\n" ++
        "for (;\n" ++
        "/* c */\n" ++
        ";) {}\n" ++
        "for (;\n" ++
        "/* c */\n" ++
        ";\n" ++
        ") { b; }\n" ++
        "for (;\n" ++
        "/* c */\n" ++
        ";\n" ++
        ") b;\n" ++
        "for (/* c */\n" ++
        ";;) { b; }\n" ++
        "for (/* c */\n" ++
        ";;) b;\n" ++
        "for (/* c */\n" ++
        ";;) {}\n" ++
        "for (/* c */\n" ++
        ";\n" ++
        ";) { b; }\n" ++
        "for (/* c */\n" ++
        ";\n" ++
        ";) b;\n" ++
        "for (/* c */\n" ++
        ";\n" ++
        ";) {}\n" ++
        "for (;/* c */\n" ++
        ";) { b; }\n" ++
        "for (;/* c */\n" ++
        ";) b;\n" ++
        "for (;/* c */\n" ++
        ";) {}\n" ++
        "for (;;/* c */\n" ++
        ") { b; }\n" ++
        "for (;;/* c */\n" ++
        ") b;\n" ++
        "for (;;/* c */\n" ++
        ") {}\n" ++
        "for (\n" ++
        "/* c */\n" ++
        "\n" ++
        ";;\n" ++
        "\n" ++
        ") { b; }\n" ++
        "for (\n" ++
        "/* c */\n" ++
        "\n" ++
        ";;\n" ++
        "\n" ++
        ") b;\n" ++
        "for (\n" ++
        "/* c */\n" ++
        "\n" ++
        ";;\n" ++
        "\n" ++
        ") {}\n" ++
        "for (;;) /* c */\n" ++
        " { b; }\n" ++
        "for (;;) /* c */\n" ++
        " b;\n" ++
        "for (;;) /* c */\n" ++
        " {}\n" ++
        "for (;;)\n" ++
        "/* c */\n" ++
        " { b; }\n" ++
        "for (;;)\n" ++
        "/* c */\n" ++
        " b;\n" ++
        "for (;;)\n" ++
        "/* c */ { b; }\n" ++
        "for (;;)\n" ++
        "/* c */ b;\n" ++
        "for (;;)\n" ++
        "/* c */ {}\n" ++
        "for (;;)\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        "{}\n" ++
        "for (;;) /* c */\n" ++
        "/* d */\n" ++
        "{}\n" ++
        "for (;;) /* c */ /* d */\n" ++
        "{}\n" ++
        "for (;;/* c */\n" ++
        "/* d */\n" ++
        ") {}\n" ++
        "for (\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        ";;\n" ++
        ") {}\n" ++
        "for (\n" ++
        "/* c */;\n" ++
        "/* d */;\n" ++
        ") { b; }\n" ++
        "for (/* c */\n" ++
        ";/* d */;\n" ++
        ") { b; }\n" ++
        "for (\n" ++
        "// c\n" ++
        ";;) { b; }\n" ++
        "for (;;\n" ++
        "// c\n" ++
        ") { b; }\n";

    const wanted = "for (;;) /* c */\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;)\n" ++
        "    /* c */\n" ++
        "    b;\n" ++
        "for (;;) /* c */ {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) /* c */ b;\n" ++
        "for (;;) /* c */ {}\n" ++
        "for (;;) /* c */\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) /* c */ b;\n" ++
        "for (;;) /* c */ {}\n" ++
        "for (;;) /* c */\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;)\n" ++
        "    /* c */\n" ++
        "    b;\n" ++
        "for (;;) /* c */ {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) /* c */ b;\n" ++
        "for (;;) /* c */ {}\n" ++
        "for (;;) /* c */ {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) /* c */ b;\n" ++
        "for (;;) /* c */ {}\n" ++
        "for (;;) /* c */\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;)\n" ++
        "    /* c */\n" ++
        "    b;\n" ++
        "for (;;) /* c */ {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) /* c */ b;\n" ++
        "for (;;) /* c */ {}\n" ++
        "for (;;) /* c */ {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) /* c */ b;\n" ++
        "for (;;) /* c */ {}\n" ++
        "for (;;) /* c */ {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) /* c */ b;\n" ++
        "for (;;) /* c */ {}\n" ++
        "for (;;) /* c */\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) /* c */ b;\n" ++
        "for (;;) /* c */ {}\n" ++
        "for (;;) /* c */\n" ++
        "\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;)\n" ++
        "    /* c */\n" ++
        "\n" ++
        "    b;\n" ++
        "for (;;) /* c */\n" ++
        "\n" ++
        "{}\n" ++
        "for (;;) /* c */\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) /* c */ b;\n" ++
        "for (;;) /* c */ {}\n" ++
        "for (;;) /* c */\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;)\n" ++
        "    /* c */\n" ++
        "    b;\n" ++
        "for (;;) /* c */ {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) /* c */ b;\n" ++
        "for (;;) /* c */ {}\n" ++
        "for (;;) /* c */\n" ++
        "/* d */\n" ++
        "{}\n" ++
        "for (;;) /* c */\n" ++
        "/* d */\n" ++
        "{}\n" ++
        "for (;;) /* c */ /* d */ {}\n" ++
        "for (;;) /* c */\n" ++
        "/* d */\n" ++
        "{}\n" ++
        "for (;;) /* c */\n" ++
        "/* d */\n" ++
        "{}\n" ++
        "for (;;) /* c */\n" ++
        "/* d */\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) /* c */ /* d */\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) // c\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) // c\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a semicolon behind a comment in a for header is kept" {
    const source = "for (a; // c\n" ++
        ";) { b }\n" ++
        "for (a; /* c */ ;) { b }\n" ++
        "for (; // c\n" ++
        ";) { b }\n" ++
        "for (; /* c */ ;) { b }\n" ++
        "for (a // c\n" ++
        ";;) { b }\n" ++
        "for (;; // c\n" ++
        ") { b }\n" ++
        "for (;;\n" ++
        "// c\n" ++
        ") { b }\n" ++
        "for (; // c\n" ++
        "; a) { b }\n";

    const wanted = "for (\n" ++
        "    a; // c\n" ++
        "    ;\n" ++
        ") {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (a; ; ) /* c */ {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) // c\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) /* c */ {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (\n" ++
        "    a; // c\n" ++
        "    ;\n" ++
        ") {\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) // c\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (;;) // c\n" ++
        "{\n" ++
        "    b;\n" ++
        "}\n" ++
        "for (\n" ++
        "    ;\n" ++
        "    ;\n" ++
        "    // c\n" ++
        "    a\n" ++
        ") {\n" ++
        "    b;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a comment behind the parameter of a setter goes into the body" {
    const source_a = "class A {\n" ++
        "    set foo(value /* c */) { a; }\n" ++
        "}\n";

    const wanted_a = "class A {\n" ++
        "    set foo(value /* c */) {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class A {\n" ++
        "    set foo(/* c */ value) { a; }\n" ++
        "}\n";

    const wanted_b = "class A {\n" ++
        "    set foo(/* c */ value) {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "class A {\n" ++
        "    set foo(value) /* c */ { a; }\n" ++
        "}\n";

    const wanted_c = "class A {\n" ++
        "    set foo(value) /* c */ {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "class A {\n" ++
        "    set foo(value) // c\n" ++
        "    { a; }\n" ++
        "}\n";

    const wanted_d = "class A {\n" ++
        "    set foo(value) {\n" ++
        "        // c\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "class A {\n" ++
        "    set /* c */ foo(value) { a; }\n" ++
        "}\n";

    const wanted_e = "class A {\n" ++
        "    set /* c */ foo(value) {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "class A {\n" ++
        "    set // c\n" ++
        "    foo(value) { a; }\n" ++
        "}\n";

    const wanted_f = "class A {\n" ++
        "    set // c\n" ++
        "    foo(value) {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "class A {\n" ++
        "    set foo(\n" ++
        "        value\n" ++
        "        // c\n" ++
        "        ) { a; }\n" ++
        "}\n";

    const wanted_g = "class A {\n" ++
        "    set foo(value) {\n" ++
        "        // c\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "class A {\n" ++
        "    set foo(\n" ++
        "        value\n" ++
        "        // c\n" ++
        "        ) { }\n" ++
        "}\n" ++
        "a = {\n" ++
        "    set foo(value // c\n" ++
        "        ) { }\n" ++
        "}\n" ++
        "a = {\n" ++
        "    set [foo](value /* c */) { }\n" ++
        "}\n";

    const wanted_h = "class A {\n" ++
        "    set foo(value) {\n" ++
        "        // c\n" ++
        "    }\n" ++
        "}\n" ++
        "a = {\n" ++
        "    set foo(value) {\n" ++
        "        // c\n" ++
        "    },\n" ++
        "};\n" ++
        "a = {\n" ++
        "    set [foo](value /* c */) {},\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_h, .wanted = wanted_h });

    const source_i = "class A {\n" ++
        "    set foo(value,// c\n" ++
        "    ) { a; }\n" ++
        "}\n";

    const wanted_i = "class A {\n" ++
        "    set foo(value,) {\n" ++
        "        // c\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "class A {\n" ++
        "    set(// c\n" ++
        "    value) { a; }\n" ++
        "}\n";

    const wanted_j = "class A {\n" ++
        "    set(\n" ++
        "        // c\n" ++
        "        value,\n" ++
        "    ) {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_j, .wanted = wanted_j });

    const source_k = "class A {\n" ++
        "    set foo(value = 1 // c\n" ++
        "    ) { a; }\n" ++
        "}\n";

    const wanted_k = "class A {\n" ++
        "    set foo(value = 1) {\n" ++
        "        // c\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_k, .wanted = wanted_k });

    const source_l = "class A {\n" ++
        "    set foo(value: string // c\n" ++
        "        ) {}\n" ++
        "}\n";

    const wanted_l = "class A {\n" ++
        "    set foo(value: string) {\n" ++
        "        // c\n" ++
        "    }\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_l, .wanted = wanted_l });

    const source_m = "class A {\n" ++
        "    set foo(value: string // c\n" ++
        "        ) { a; }\n" ++
        "}\n";

    const wanted_m = "class A {\n" ++
        "    set foo(value: string) {\n" ++
        "        // c\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_m, .wanted = wanted_m });
}

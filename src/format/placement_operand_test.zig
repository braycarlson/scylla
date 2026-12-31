const expect_javascript = @import("javascript_test.zig").expect_formatted;
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "a comment behind a return argument stays in its parentheses" {
    const source_a = "function f() { return (a || b // c\n" ++
        ") }\n" ++
        "function f() { return (a || b) // c\n" ++
        "; }\n" ++
        "function f() { return ((a || b)) // c\n" ++
        "; }\n" ++
        "function f() { return (a || b) /* c */\n" ++
        "; }\n" ++
        "function f() { return (a || b)\n" ++
        "/* c */\n" ++
        "; }\n" ++
        "function f() { return a || b\n" ++
        "// c\n" ++
        "; }\n" ++
        "function f() { return a || b\n" ++
        "/* c */\n" ++
        "; }\n" ++
        "function f() { return a || b // c\n" ++
        "// d\n" ++
        "; }\n" ++
        "function f() { return a || b /* c */ // d\n" ++
        "; }\n" ++
        "function f() { return (a || b // c\n" ++
        "// d\n" ++
        "); }\n" ++
        "function f() { return ( // c\n" ++
        "a || b // d\n" ++
        "); }\n" ++
        "function f() { return ( // c\n" ++
        "a || b) // d\n" ++
        "; }\n" ++
        "function f() { return a // c\n" ++
        "|| b // d\n" ++
        "; }\n" ++
        "function f() { return !(a || b // c\n" ++
        "); }\n" ++
        "function f() { return a + b // c\n" ++
        "; // d\n" ++
        "}\n" ++
        "function f() { return a || function () {} // c\n" ++
        "; }\n" ++
        "function f() { return a in b || c instanceof d // c\n" ++
        "; }\n" ++
        "function f() { return a ? b : c // c\n" ++
        "; }\n" ++
        "function f() { return a = b // c\n" ++
        "; }\n" ++
        "function f() { return a = b || c // c\n" ++
        "; }\n" ++
        "function f() { return a || (b = c) // c\n" ++
        "; }\n" ++
        "function f() { return a || (b ? c : d) // c\n" ++
        "; }\n" ++
        "function f() { return a || (() => b) // c\n" ++
        "; }\n" ++
        "function f() { return (a, b) // c\n" ++
        "; }\n" ++
        "function f() { return a, (b || c) // c\n" ++
        "; }\n" ++
        "function f() { return aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb || ccccccccccccc // c\n" ++
        "; }\n" ++
        "function* f() { yield a || b // c\n" ++
        "; }\n" ++
        "a || b // c\n" ++
        ";\n" ++
        "const a = () => { return a || b // c\n" ++
        "; };\n" ++
        "function f() { return a || b // c\n" ++
        ";\n" ++
        "return c;\n" ++
        "}\n" ++
        "function f() { return a || b /* c\n" ++
        "d */\n" ++
        "; }\n";

    const wanted_a = "function f() {\n" ++
        "    return (\n" ++
        "        a || b // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || b // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || b // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return a || b /* c */;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || b\n" ++
        "        /* c */\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || b\n" ++
        "        // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || b\n" ++
        "        /* c */\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || b // c\n" ++
        "        // d\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || b /* c */ // d\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || b // c\n" ++
        "        // d\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        // c\n" ++
        "        a || b // d\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        // c\n" ++
        "        a || b // d\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || // c\n" ++
        "        b // d\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return !(\n" ++
        "        (a || b) // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a + b // c\n" ++
        "    ); // d\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || function () {} // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a in b || c instanceof d // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return a ? b : c; // c\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (a = b); // c\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (a = b || c); // c\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || (b = c) // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || (b ? c : d) // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || (() => b) // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a, b // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a, b || c // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ||\n" ++
        "        ccccccccccccc // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function* f() {\n" ++
        "    yield a || b; // c\n" ++
        "}\n" ++
        "a || b; // c\n" ++
        "const a = () => {\n" ++
        "    return (\n" ++
        "        a || b // c\n" ++
        "    );\n" ++
        "};\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || b // c\n" ++
        "    );\n" ++
        "    return c;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || b /* c\n" ++
        "d */\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "function f() { return a || b /* c\n" ++
        "d */; }\n" ++
        "function f() { return (a || b /* c\n" ++
        "d */); }\n" ++
        "function f() { return (a || b /* c */); }\n" ++
        "function f() { return a || b /* c */; }\n" ++
        "function f() { return a || <b /> // c\n" ++
        "; }\n";

    const wanted_b = "function f() {\n" ++
        "    return (\n" ++
        "        a || b /* c\n" ++
        "d */\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || b /* c\n" ++
        "d */\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return a || b /* c */;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return a || b /* c */;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || <b /> // c\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a comment behind a throw argument stays in its parentheses" {
    const source = "function f() { throw (a || b // c\n" ++
        "); }\n" ++
        "function f() { throw (// c\n" ++
        "a || b); }\n" ++
        "function f() { throw (// c\n" ++
        "a); }\n" ++
        "function f() { throw (\n" ++
        "// c\n" ++
        "a); }\n" ++
        "function f() { throw (a // c\n" ++
        "); }\n" ++
        "function f() { throw (/* c */ a); }\n" ++
        "function f() { throw (/* c */\n" ++
        "a); }\n" ++
        "function f() { throw (a /* c */); }\n" ++
        "function f() { throw (a\n" ++
        "/* c */\n" ++
        "); }\n" ++
        "function f() { throw (a\n" ++
        "// c\n" ++
        "); }\n" ++
        "function f() { throw (new A(b) // c\n" ++
        "); }\n" ++
        "function f() { throw (// c\n" ++
        "new A(b)); }\n" ++
        "function f() { throw (// c\n" ++
        "a ? b : c); }\n" ++
        "function f() { throw (a ? b : c // c\n" ++
        "); }\n" ++
        "function f() { throw (// c\n" ++
        "a, b); }\n" ++
        "function f() { throw (// c\n" ++
        "<b />); }\n" ++
        "function f() { throw ((// c\n" ++
        "a) || b); }\n" ++
        "function f() { throw (// c\n" ++
        "a).b; }\n" ++
        "function f() { throw (// c\n" ++
        "a)(b); }\n" ++
        "function f() { throw (/* c */ a || b); }\n" ++
        "function f() { throw (/* c */\n" ++
        "a || b); }\n" ++
        "function f() { throw (// c\n" ++
        "function () {}); }\n" ++
        "function f() { throw (// c\n" ++
        "{ a: b }); }\n" ++
        "function f() { throw (// c\n" ++
        "[a]); }\n" ++
        "function f() { throw (// c\n" ++
        "!a); }\n" ++
        "function f() { throw !(// c\n" ++
        "a); }\n" ++
        "function f() { throw (// c\n" ++
        "a = b); }\n" ++
        "function f() { throw (// c\n" ++
        "() => b); }\n";

    const wanted = "function f() {\n" ++
        "    throw (\n" ++
        "        a || b // c\n" ++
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
        "        // c\n" ++
        "        a\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        a\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw a; // c\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw /* c */ a;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        /* c */\n" ++
        "        a\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw a /* c */;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw a;\n" ++
        "    /* c */\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw a;\n" ++
        "    // c\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw new A(b); // c\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        new A(b)\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        a ? b : c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw a ? b : c; // c\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        (a, b)\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        <b />\n" ++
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
        "        // c\n" ++
        "        a.b\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        a(b)\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw /* c */ a || b;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        /* c */\n" ++
        "        a || b\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        function () {}\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        { a: b }\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        [a]\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        !a\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw !(\n" ++
        "        // c\n" ++
        "        a\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        (a = b)\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        () => b\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a comment between the members of an intersection keeps its place" {
    const source_a = "type A = { a: b } & /* c */ { c: d };\n" ++
        "type A = B // c\n" ++
        "& C;\n" ++
        "type A = B\n" ++
        "// c\n" ++
        "& C;\n" ++
        "type A = B\n" ++
        "/* c */\n" ++
        "& C;\n" ++
        "type A = B /* c */ & C;\n" ++
        "type A = B /* c */\n" ++
        "& C;\n" ++
        "type A = B &\n" ++
        "// c\n" ++
        "// d\n" ++
        "C;\n" ++
        "type A = B & // c\n" ++
        "// d\n" ++
        "C;\n" ++
        "type A = // c\n" ++
        "  B & C;\n" ++
        "type A = \n" ++
        "  // c\n" ++
        "  & B & C;\n" ++
        "interface A { a: C & // c\n" ++
        "D }\n" ++
        "interface A { a: C &\n" ++
        "// c\n" ++
        "D }\n" ++
        "let a: C &\n" ++
        "// c\n" ++
        "D;\n";

    const wanted_a = "type A = { a: b } & /* c */ { c: d };\n" ++
        "type A = B & // c\n" ++
        "    C;\n" ++
        "type A = B &\n" ++
        "    // c\n" ++
        "    C;\n" ++
        "type A = B &\n" ++
        "    /* c */\n" ++
        "    C;\n" ++
        "type A = B /* c */ & C;\n" ++
        "type A = B /* c */ & C;\n" ++
        "type A = B &\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "    C;\n" ++
        "type A = B & // c\n" ++
        "    // d\n" ++
        "    C;\n" ++
        "type A = // c\n" ++
        "    B & C;\n" ++
        "type A =\n" ++
        "    // c\n" ++
        "    B & C;\n" ++
        "interface A {\n" ++
        "    a: C & // c\n" ++
        "        D;\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    a: C &\n" ++
        "        // c\n" ++
        "        D;\n" ++
        "}\n" ++
        "let a: C &\n" ++
        "    // c\n" ++
        "    D;\n";

    try expect_typescript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "let a: C &\n" ++
        "// c\n" ++
        "D = 1;\n" ++
        "type A = (B &\n" ++
        "// c\n" ++
        "C)[];\n" ++
        "type A = (B & // c\n" ++
        "C)[];\n" ++
        "type A = B &\n" ++
        "/* c\n" ++
        "d */\n" ++
        "C;\n" ++
        "type A = B extends C ? D & // c\n" ++
        "E : F;\n" ++
        "type A = (a: B) => C & // c\n" ++
        "D;\n" ++
        "type A = B &\n" ++
        "// c\n" ++
        "\n" ++
        "C;\n" ++
        "type A = B &\n" ++
        "\n" ++
        "// c\n" ++
        "C;\n";

    const wanted_b = "let a: C &\n" ++
        "    // c\n" ++
        "    D = 1;\n" ++
        "type A = (B &\n" ++
        "    // c\n" ++
        "    C)[];\n" ++
        "type A = (B & // c\n" ++
        "    C)[];\n" ++
        "type A = B &\n" ++
        "    /* c\n" ++
        "d */\n" ++
        "    C;\n" ++
        "type A = B extends C\n" ++
        "    ? D & // c\n" ++
        "          E\n" ++
        "    : F;\n" ++
        "type A = (a: B) => C & // c\n" ++
        "    D;\n" ++
        "type A = B &\n" ++
        "    // c\n" ++
        "\n" ++
        "    C;\n" ++
        "type A = B &\n" ++
        "    // c\n" ++
        "    C;\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a comment behind nested parentheses moves behind the outermost pair" {
    const source = "x = a ?? (b && (c || d) /* e */);\n" ++
        "x = (a = b // c\n" ++
        ") || c;\n" ++
        "x = a ?? !(c || d // c\n" ++
        ");\n";

    const wanted = "x = a ?? (b && (c || d)) /* e */;\n" ++
        "x =\n" ++
        "    (a = b) || // c\n" ++
        "    c;\n" ++
        "x =\n" ++
        "    a ??\n" ++
        "    !(\n" ++
        "        (c || d) // c\n" ++
        "    );\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a comment that leaves a template hole takes its blank along" {
    const source_a = "if (a && b && ( // c\n" ++
        "    d)) e;\n" ++
        "if (a && b && ( // c\n" ++
        "    d || e)) f;\n" ++
        "if (a && b && ( // c\n" ++
        "    // d\n" ++
        "    (e & f) === g && !h)) i;\n" ++
        "if (a && b && ( // c\n" ++
        "    // d\n" ++
        "    e)) i;\n" ++
        "if (a && b && // c\n" ++
        "    d) e;\n" ++
        "if (a && b && // c\n" ++
        "    // d\n" ++
        "    e) e;\n" ++
        "x = a && b && ( // c\n" ++
        "    d);\n" ++
        "x = a && b && ( // c\n" ++
        "    d || e);\n" ++
        "x = a || ( // c\n" ++
        "    d && e);\n" ++
        "x = a && ( // c\n" ++
        "    d === e);\n" ++
        "x = a && ( // c\n" ++
        "    // d\n" ++
        "    d === e);\n" ++
        "return_(a && ( // c\n" ++
        "    d === e));\n" ++
        "function f() { return a && ( // c\n" ++
        "    d === e); }\n" ++
        "function f() { return a && ( // c\n" ++
        "    // d\n" ++
        "    d && e); }\n" ++
        "if (a && ( // c\n" ++
        "    // d\n" ++
        "    d && e)) f;\n" ++
        "if (a && ( /* c */\n" ++
        "    d && e)) f;\n" ++
        "if (a && (\n" ++
        "    // c\n" ++
        "    d && e)) f;\n" ++
        "if (a && (\n" ++
        "    // c\n" ++
        "    d || e)) f;\n" ++
        "if (a && (\n" ++
        "    // c\n" ++
        "    d)) f;\n" ++
        "x = a + ( // c\n" ++
        "    d);\n" ++
        "x = a + ( // c\n" ++
        "    d + e);\n" ++
        "x = a * ( // c\n" ++
        "    d + e);\n" ++
        "x = a ?? ( // c\n" ++
        "    d || e);\n" ++
        "function f() { return a || b // c\n" ++
        "; }\n" ++
        "function f() { return (a || b // c\n" ++
        "); }\n" ++
        "function f() { return (a // c\n" ++
        "); }\n" ++
        "function f() { return a // c\n" ++
        "; }\n" ++
        "function f() { throw a || b // c\n" ++
        "; }\n" ++
        "function f() { return a, b // c\n" ++
        "; }\n" ++
        "function f() { return (a, b // c\n" ++
        "); }\n" ++
        "function f() { return a.b(c) // c\n" ++
        "; }\n" ++
        "function f() { return (a || b\n" ++
        "// c\n" ++
        "); }\n" ++
        "function f() { return (a\n" ++
        "// c\n" ++
        "); }\n" ++
        "function f() { return (a || b\n" ++
        "/* c */\n" ++
        "); }\n" ++
        "x = a || b // c\n" ++
        ";\n" ++
        "f(a || b // c\n" ++
        ");\n" ++
        "f((a || b // c\n" ++
        "), d);\n" ++
        "x = a ? (b || c // c\n" ++
        ") : d;\n" ++
        "x = [(b || c // c\n" ++
        ")];\n" ++
        "function f() { return a === b // c\n" ++
        "; }\n";

    const wanted_a = "if (\n" ++
        "    a &&\n" ++
        "    b && // c\n" ++
        "    d\n" ++
        ")\n" ++
        "    e;\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    b && // c\n" ++
        "    (d || e)\n" ++
        ")\n" ++
        "    f;\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    b && // c\n" ++
        "    // d\n" ++
        "    (e & f) === g &&\n" ++
        "    !h\n" ++
        ")\n" ++
        "    i;\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    b && // c\n" ++
        "    // d\n" ++
        "    e\n" ++
        ")\n" ++
        "    i;\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    b && // c\n" ++
        "    d\n" ++
        ")\n" ++
        "    e;\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    b && // c\n" ++
        "    // d\n" ++
        "    e\n" ++
        ")\n" ++
        "    e;\n" ++
        "x =\n" ++
        "    a &&\n" ++
        "    b && // c\n" ++
        "    d;\n" ++
        "x =\n" ++
        "    a &&\n" ++
        "    b && // c\n" ++
        "    (d || e);\n" ++
        "x =\n" ++
        "    a || // c\n" ++
        "    (d && e);\n" ++
        "x =\n" ++
        "    a && // c\n" ++
        "    d === e;\n" ++
        "x =\n" ++
        "    a && // c\n" ++
        "    // d\n" ++
        "    d === e;\n" ++
        "return_(\n" ++
        "    a && // c\n" ++
        "        d === e,\n" ++
        ");\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a && // c\n" ++
        "        d === e\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a && // c\n" ++
        "        // d\n" ++
        "        d &&\n" ++
        "        e\n" ++
        "    );\n" ++
        "}\n" ++
        "if (\n" ++
        "    a && // c\n" ++
        "    // d\n" ++
        "    d &&\n" ++
        "    e\n" ++
        ")\n" ++
        "    f;\n" ++
        "if (a /* c */ && d && e) f;\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    // c\n" ++
        "    d &&\n" ++
        "    e\n" ++
        ")\n" ++
        "    f;\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    // c\n" ++
        "    (d || e)\n" ++
        ")\n" ++
        "    f;\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    // c\n" ++
        "    d\n" ++
        ")\n" ++
        "    f;\n" ++
        "x =\n" ++
        "    a + // c\n" ++
        "    d;\n" ++
        "x =\n" ++
        "    a + // c\n" ++
        "    (d + e);\n" ++
        "x =\n" ++
        "    a * // c\n" ++
        "    (d + e);\n" ++
        "x =\n" ++
        "    a ?? // c\n" ++
        "    (d || e);\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || b // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || b // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return a; // c\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return a; // c\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    throw (\n" ++
        "        a || b // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a, b // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a, b // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return a.b(c); // c\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || b\n" ++
        "        // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return a;\n" ++
        "    // c\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a || b\n" ++
        "        /* c */\n" ++
        "    );\n" ++
        "}\n" ++
        "x = a || b; // c\n" ++
        "f(\n" ++
        "    a || b, // c\n" ++
        ");\n" ++
        "f(\n" ++
        "    a || b, // c\n" ++
        "    d,\n" ++
        ");\n" ++
        "x = a\n" ++
        "    ? b || c // c\n" ++
        "    : d;\n" ++
        "x = [\n" ++
        "    b || c, // c\n" ++
        "];\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a === b // c\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "function f() { return a + b // c\n" ++
        "; }\n" ++
        "function f() { return (a || b // c\n" ++
        ") || d; }\n" ++
        "function f() { return a in b // c\n" ++
        "; }\n" ++
        "x = `${a[(b /* c */)]}`;\n" ++
        "x = `${f((b /* c */))}`;\n" ++
        "x = `${f({ a: (b /* c */) })}`;\n" ++
        "x = `${(a /* b */).c}`;\n" ++
        "x = `${(/* b */ a).c}`;\n" ++
        "x = `${!(/* b */ a)}`;\n" ++
        "x = `${!(a /* b */)}`;\n" ++
        "x = `${(a /* b */) ? c : d}`;\n" ++
        "x = `${a ? (c /* b */) : d}`;\n" ++
        "x = `${a ? c : (d /* b */)}`;\n" ++
        "x = `${(a /* b */) + /* c */ (d)}`;\n" ++
        "x = `${(a /* b */ /* c */)}`;\n" ++
        "x = `${((a /* b */) /* c */)}`;\n" ++
        "x = `${(() => a /* b */)}`;\n" ++
        "x = `${typeof (a /* b */)}`;\n";

    const wanted_b = "function f() {\n" ++
        "    return (\n" ++
        "        a + b // c\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a ||\n" ++
        "        b || // c\n" ++
        "        d\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a in b // c\n" ++
        "    );\n" ++
        "}\n" ++
        "x = `${a[b /* c */]}`;\n" ++
        "x = `${f(b /* c */)}`;\n" ++
        "x = `${f({ a: b /* c */ })}`;\n" ++
        "x = `${a /* b */.c}`;\n" ++
        "x = `${/* b */ a.c}`;\n" ++
        "x = `${!(/* b */ a)}`;\n" ++
        "x = `${!(a /* b */)}`;\n" ++
        "x = `${a /* b */ ? c : d}`;\n" ++
        "x = `${a ? c /* b */ : d}`;\n" ++
        "x = `${a ? c : d /* b */}`;\n" ++
        "x = `${a /* b */ + /* c */ d}`;\n" ++
        "x = `${a /* b */ /* c */}`;\n" ++
        "x = `${a /* b */ /* c */}`;\n" ++
        "x = `${() => a /* b */}`;\n" ++
        "x = `${typeof (a /* b */)}`;\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "x = `a ${(this.viewState?.left ?? 0.5 /* center */) - width / 2}px`;\n" ++
        "x = `a ${(b ?? 0.5 /* c */) - (d /* e */)}px ${/* f */ (g)} ${h /* i */} ${(j /* k " ++
        "*/)}`;\n";

    const wanted_c = "x = `a ${(this.viewState?.left ?? 0.5) /* center */ - width / 2}px`;\n" ++
        "x = `a ${(b ?? 0.5) /* c */ - d /* e */}px ${/* f */ g} ${h /* i */} ${j /* k */}`;\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });
}

test "a comment behind the colon of a member leads the type" {
    const source_a = "type A<U, V> =\n" ++
        "  // c\n" ++
        "  keyof U & keyof V extends never ? U & V : W;\n" ++
        "type A<U, V> =\n" ++
        "  // c\n" ++
        "  keyof U & keyof V;\n" ++
        "type A<U, V> =\n" ++
        "  // c\n" ++
        "  // d\n" ++
        "  keyof U & keyof V;\n" ++
        "type A<U, V> = keyof U & // c\n" ++
        "  keyof V;\n" ++
        "type A<U, V> = keyof U &\n" ++
        "  // c\n" ++
        "  keyof V;\n" ++
        "type A<U, V> = keyof U // c\n" ++
        "  & keyof V;\n" ++
        "type A<U, V> = U & V & /* c */\n" ++
        "  W;\n" ++
        "type A<U, V> = U & V & /* c */ W;\n" ++
        "type A<U, V> = U & V &\n" ++
        "/* c */ W & X;\n" ++
        "type A<U, V> = U & V &\n" ++
        "/* c */\n" ++
        "W & X;\n" ++
        "type A<U, V> = U & { a: b; // c\n" ++
        "c: d } & W & X;\n" ++
        "type A<U, V> = U & { a: b; // c\n" ++
        "c: d } & W;\n" ++
        "let x: U & V & // c\n" ++
        "W = 1;\n" ++
        "type Type<T> = {\n" ++
        "  [K in keyof T]: /** Comment */\n" ++
        "    B;\n" ++
        "};\n" ++
        "type Type<T> = { [K in keyof T]: /** Comment */\n" ++
        "    B;\n" ++
        "};\n" ++
        "type Type<T> = {\n" ++
        "  [K in keyof T]: // c\n" ++
        "    B;\n" ++
        "};\n" ++
        "type Type<T> = {\n" ++
        "  [K in keyof T]:\n" ++
        "  /* c */\n" ++
        "    B;\n" ++
        "};\n" ++
        "type Type<T> = {\n" ++
        "  [K in keyof T]?: /* c */\n" ++
        "    B | C;\n" ++
        "};\n" ++
        "type Type<T> = {\n" ++
        "  readonly [K in keyof T]-?: /* c */\n" ++
        "    { a: b };\n" ++
        "};\n" ++
        "type Type<T> = {\n" ++
        "  [K in keyof T as D]: /* c */\n" ++
        "    B;\n" ++
        "};\n" ++
        "type Type<T> = {\n" ++
        "  [K in keyof T]: /* c */ B;\n" ++
        "};\n" ++
        "type A1 = (\n" ++
        "    A | B // comment 1\n" ++
        "  ) & (\n" ++
        "    // comment2\n" ++
        "    A | B\n" ++
        "  );\n" ++
        "type A1 = C & (\n" ++
        "    // comment2\n" ++
        "    A | B\n" ++
        "  );\n" ++
        "type A1 = C & (\n" ++
        "    /* comment2 */\n" ++
        "    A | B\n" ++
        "  );\n" ++
        "type A1 = C & (/* comment2 */ A | B);\n" ++
        "type A1 = (/* comment2 */ A | B) & C;\n" ++
        "type A1 = (// comment2\n" ++
        "A | B) & C;\n" ++
        "type A1 = (// comment2\n" ++
        "A | B)[];\n" ++
        "type A1 = (/* comment2 */\n" ++
        "A | B)[];\n";

    const wanted_a = "type A<U, V> =\n" ++
        "    // c\n" ++
        "    keyof U & keyof V extends never ? U & V : W;\n" ++
        "type A<U, V> =\n" ++
        "    // c\n" ++
        "    keyof U & keyof V;\n" ++
        "type A<U, V> =\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "    keyof U & keyof V;\n" ++
        "type A<U, V> = keyof U & // c\n" ++
        "    keyof V;\n" ++
        "type A<U, V> = keyof U &\n" ++
        "    // c\n" ++
        "    keyof V;\n" ++
        "type A<U, V> = keyof U & // c\n" ++
        "    keyof V;\n" ++
        "type A<U, V> = U & V /* c */ & W;\n" ++
        "type A<U, V> = U & V & /* c */ W;\n" ++
        "type A<U, V> = U & V & /* c */ W & X;\n" ++
        "type A<U, V> = U &\n" ++
        "    V &\n" ++
        "    /* c */\n" ++
        "    W &\n" ++
        "    X;\n" ++
        "type A<U, V> = U & {\n" ++
        "    a: b; // c\n" ++
        "    c: d;\n" ++
        "} & W &\n" ++
        "    X;\n" ++
        "type A<U, V> = U & {\n" ++
        "    a: b; // c\n" ++
        "    c: d;\n" ++
        "} & W;\n" ++
        "let x: U &\n" ++
        "    V & // c\n" ++
        "    W = 1;\n" ++
        "type Type<T> = {\n" ++
        "    [K in keyof T]: /** Comment */\n" ++
        "    B;\n" ++
        "};\n" ++
        "type Type<T> = { [K in keyof T]: /** Comment */ B };\n" ++
        "type Type<T> = {\n" ++
        "    [K in keyof T]: // c\n" ++
        "    B;\n" ++
        "};\n" ++
        "type Type<T> = {\n" ++
        "    [K in keyof T]: /* c */\n" ++
        "    B;\n" ++
        "};\n" ++
        "type Type<T> = {\n" ++
        "    [K in keyof T]?: /* c */\n" ++
        "    B | C;\n" ++
        "};\n" ++
        "type Type<T> = {\n" ++
        "    readonly [K in keyof T]-?: /* c */\n" ++
        "    { a: b };\n" ++
        "};\n" ++
        "type Type<T> = {\n" ++
        "    [K in keyof T as D]: /* c */\n" ++
        "    B;\n" ++
        "};\n" ++
        "type Type<T> = {\n" ++
        "    [K in keyof T]: /* c */ B;\n" ++
        "};\n" ++
        "type A1 = (\n" ++
        "    | A\n" ++
        "    | B // comment 1\n" ++
        ") &\n" ++
        "    // comment2\n" ++
        "    (A | B);\n" ++
        "type A1 = C &\n" ++
        "    // comment2\n" ++
        "    (A | B);\n" ++
        "type A1 = C &\n" ++
        "    /* comment2 */\n" ++
        "    (A | B);\n" ++
        "type A1 = C & /* comment2 */ (A | B);\n" ++
        "type A1 = /* comment2 */ (A | B) & C;\n" ++
        "type A1 = // comment2\n" ++
        "    (A | B) & C;\n" ++
        "type A1 = // comment2\n" ++
        "    (A | B)[];\n" ++
        "type A1 = /* comment2 */ (A | B)[];\n";

    try expect_typescript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "type A1 = C & (// comment2\n" ++
        "A extends B ? C : D);\n" ++
        "type A1 = C & (// comment2\n" ++
        "() => void);\n" ++
        "type A1 = C & (// comment2\n" ++
        "A);\n" ++
        "type A1 = C | (// comment2\n" ++
        "() => void);\n" ++
        "type A1 = C & (// comment2\n" ++
        "A | B) & D;\n" ++
        "type T = {\n" ++
        "  a: /* c */\n" ++
        "    B;\n" ++
        "};\n" ++
        "type T = { a: /* c */\n" ++
        "    B };\n" ++
        "interface T {\n" ++
        "  a: /* c */\n" ++
        "    B;\n" ++
        "}\n" ++
        "interface T { a: /* c */\n" ++
        "    B }\n" ++
        "let x: {\n" ++
        "  a: /* c */\n" ++
        "    B;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "  a?: /* c */\n" ++
        "    B;\n" ++
        "  b: C;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "  a(b: /* c */\n" ++
        "    B): C;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "  a: /* c */\n" ++
        "    B | C;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "  a: /* c */\n" ++
        "    { b: c };\n" ++
        "};\n" ++
        "type T = {\n" ++
        "  a: // c\n" ++
        "    B;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "  [a: string]: /* c */\n" ++
        "    B;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "  [K in A]: /* c */\n" ++
        "    { b: c };\n" ++
        "};\n" ++
        "type T = {\n" ++
        "  [K in A]: /* c */\n" ++
        "    () => void;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "  [K in A]: /* c */\n" ++
        "    B extends C ? D : E;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "  [K in A]: /* c\n" ++
        "  d */\n" ++
        "    B;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "  -readonly [K in A]+?: /* c */\n" ++
        "    B;\n" ++
        "};\n" ++
        "class T {\n" ++
        "  a: /* c */\n" ++
        "    B;\n" ++
        "}\n";

    const wanted_b = "type A1 = C & // comment2\n" ++
        "    (A extends B ? C : D);\n" ++
        "type A1 = C & // comment2\n" ++
        "    (() => void);\n" ++
        "type A1 = C & // comment2\n" ++
        "    A;\n" ++
        "type A1 =\n" ++
        "    | C // comment2\n" ++
        "    | (() => void);\n" ++
        "type A1 = C & // comment2\n" ++
        "    (A | B) &\n" ++
        "    D;\n" ++
        "type T = {\n" ++
        "    a: /* c */ B;\n" ++
        "};\n" ++
        "type T = { a: /* c */ B };\n" ++
        "interface T {\n" ++
        "    a: /* c */ B;\n" ++
        "}\n" ++
        "interface T {\n" ++
        "    a: /* c */ B;\n" ++
        "}\n" ++
        "let x: {\n" ++
        "    a: /* c */ B;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    a?: /* c */ B;\n" ++
        "    b: C;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    a(b: /* c */ B): C;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    a: /* c */ B | C;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    a: /* c */ { b: c };\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    a: // c\n" ++
        "    B;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    [a: string]: /* c */ B;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    [K in A]: /* c */\n" ++
        "    { b: c };\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    [K in A]: /* c */\n" ++
        "    () => void;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    [K in A]: /* c */\n" ++
        "    B extends C ? D : E;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    [K in A]: /* c\n" ++
        "  d */\n" ++
        "    B;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    -readonly [K in A]+?: /* c */\n" ++
        "    B;\n" ++
        "};\n" ++
        "class T {\n" ++
        "    a: /* c */\n" ++
        "    B;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "class T {\n" ++
        "  a: /* c */\n" ++
        "    B = 1;\n" ++
        "}\n";

    const wanted_c = "class T {\n" ++
        "    a: /* c */ B = 1;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });
}

test "a block comment before a branch mark leads the branch" {
    const source_aa = "const a = b && !c\n" ++
        "  /* d */\n" ++
        "  ? await this.eeeeeeeeeeeeeeeee(ffffffffffffffffffffff, " ++
        "ffffffffffffffffffffff.gggggggggggg, hhhhhhh)\n" ++
        "  : i;\n";

    const wanted_aa = "const a =\n" ++
        "    b && !c\n" ++
        "        ? /* d */\n" ++
        "          await this.eeeeeeeeeeeeeeeee(\n" ++
        "              ffffffffffffffffffffff,\n" ++
        "              ffffffffffffffffffffff.gggggggggggg,\n" ++
        "              hhhhhhh,\n" ++
        "          )\n" ++
        "        : i;\n";

    try expect_typescript(&.{ .source = source_aa, .wanted = wanted_aa });

    const source_ab = "const a = b\n" ++
        "  ? /* d */\n" ++
        "  " ++
        "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee(ffffffffffffffffffffffffffffffffffffff, " ++
        "ggggggggggggggg)\n" ++
        "  : i;\n";

    const wanted_ab = "const a = b\n" ++
        "    ? /* d */\n" ++
        "      eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee(\n" ++
        "          ffffffffffffffffffffffffffffffffffffff,\n" ++
        "          ggggggggggggggg,\n" ++
        "      )\n" ++
        "    : i;\n";

    try expect_typescript(&.{ .source = source_ab, .wanted = wanted_ab });

    const source_ac = "const a = b\n" ++
        "  ? c\n" ++
        "  : /* d */\n" ++
        "  " ++
        "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee(ffffffffffffffffffffffffffffffffffffff, " ++
        "ggggggggggggggg);\n";

    const wanted_ac = "const a = b\n" ++
        "    ? c\n" ++
        "    : /* d */\n" ++
        "      eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee(\n" ++
        "          ffffffffffffffffffffffffffffffffffffff,\n" ++
        "          ggggggggggggggg,\n" ++
        "      );\n";

    try expect_typescript(&.{ .source = source_ac, .wanted = wanted_ac });

    const source_ad = "const a = b\n" ++
        "  ? c\n" ++
        "  /* d */\n" ++
        "  : " ++
        "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee(ffffffffffffffffffffffffffffffffffffff, " ++
        "ggggggggggggggg);\n";

    const wanted_ad = "const a = b\n" ++
        "    ? c\n" ++
        "    : /* d */\n" ++
        "      eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee(\n" ++
        "          ffffffffffffffffffffffffffffffffffffff,\n" ++
        "          ggggggggggggggg,\n" ++
        "      );\n";

    try expect_typescript(&.{ .source = source_ad, .wanted = wanted_ad });

    const source_ae = "const a = b\n" ++
        "  // d\n" ++
        "  ? " ++
        "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee(ffffffffffffffffffffffffffffffffffffff, " ++
        "ggggggggggggggg)\n" ++
        "  : i;\n";

    const wanted_ae = "const a = b\n" ++
        "    ? // d\n" ++
        "      eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee(\n" ++
        "          ffffffffffffffffffffffffffffffffffffff,\n" ++
        "          ggggggggggggggg,\n" ++
        "      )\n" ++
        "    : i;\n";

    try expect_typescript(&.{ .source = source_ae, .wanted = wanted_ae });

    const source_af = "const a = b\n" ++
        "  // d\n" ++
        "  ? " ++
        "eeeeeeeeeeeeeeeeeeeeeeeeeeeeee.ffffffffffffffffffffffffffff().ggggggggggggggggggggg" ++
        "gggggg().hhhhhhhhhhhhhhhhhhhhhhh()\n" ++
        "  : i;\n";

    const wanted_af = "const a = b\n" ++
        "    ? // d\n" ++
        "      eeeeeeeeeeeeeeeeeeeeeeeeeeeeee\n" ++
        "          .ffffffffffffffffffffffffffff()\n" ++
        "          .ggggggggggggggggggggggggggg()\n" ++
        "          .hhhhhhhhhhhhhhhhhhhhhhh()\n" ++
        "    : i;\n";

    try expect_typescript(&.{ .source = source_af, .wanted = wanted_af });

    const source_ag = "const a = b\n" ++
        "  // d\n" ++
        "  ? { eeeeeeeeeeeeeeeeeeeeeeeeeeeeee: ffffffffffffffffffffffffffff, " ++
        "ggggggggggggggggggggggggggg: hhhhhhhhhhhhhhhhhhhhhhh }\n" ++
        "  : i;\n";

    const wanted_ag = "const a = b\n" ++
        "    ? // d\n" ++
        "      {\n" ++
        "          eeeeeeeeeeeeeeeeeeeeeeeeeeeeee: ffffffffffffffffffffffffffff,\n" ++
        "          ggggggggggggggggggggggggggg: hhhhhhhhhhhhhhhhhhhhhhh,\n" ++
        "      }\n" ++
        "    : i;\n";

    try expect_typescript(&.{ .source = source_ag, .wanted = wanted_ag });

    const source_ah = "const a = b\n" ++
        "  // d\n" ++
        "  ? eeeeeeeeeeeeeeeeeeeeeeeeeeeeee + ffffffffffffffffffffffffffffffff + " ++
        "ggggggggggggggggggggggggggg + hhhhhhhhhhhhhhhhhhhhhhh\n" ++
        "  : i;\n";

    const wanted_ah = "const a = b\n" ++
        "    ? // d\n" ++
        "      eeeeeeeeeeeeeeeeeeeeeeeeeeeeee +\n" ++
        "      ffffffffffffffffffffffffffffffff +\n" ++
        "      ggggggggggggggggggggggggggg +\n" ++
        "      hhhhhhhhhhhhhhhhhhhhhhh\n" ++
        "    : i;\n";

    try expect_typescript(&.{ .source = source_ah, .wanted = wanted_ah });

    const source_ai = "const a = b\n" ++
        "  // d\n" ++
        "  ? (eeeeeeeeeeeeeeeeeeeeeeeeeeeeee) => { fffffffffffffff; }\n" ++
        "  : i;\n";

    const wanted_ai = "const a = b\n" ++
        "    ? // d\n" ++
        "      (eeeeeeeeeeeeeeeeeeeeeeeeeeeeee) => {\n" ++
        "          fffffffffffffff;\n" ++
        "      }\n" ++
        "    : i;\n";

    try expect_typescript(&.{ .source = source_ai, .wanted = wanted_ai });

    const source_aj = "const a = b\n" ++
        "  // d\n" ++
        "  ? [eeeeeeeeeeeeeeeeeeeeeeeeeeeeee, ffffffffffffffffffffffffffffffff, " ++
        "ggggggggggggggggggggggggggg, hhhhhhhhhhhhh]\n" ++
        "  : i;\n";

    const wanted_aj = "const a = b\n" ++
        "    ? // d\n" ++
        "      [\n" ++
        "          eeeeeeeeeeeeeeeeeeeeeeeeeeeeee,\n" ++
        "          ffffffffffffffffffffffffffffffff,\n" ++
        "          ggggggggggggggggggggggggggg,\n" ++
        "          hhhhhhhhhhhhh,\n" ++
        "      ]\n" ++
        "    : i;\n";

    try expect_typescript(&.{ .source = source_aj, .wanted = wanted_aj });

    const source_ak = "const a = b\n" ++
        "  // d\n" ++
        "  ? c\n" ++
        "  // e\n" ++
        "  : [eeeeeeeeeeeeeeeeeeeeeeeeeeeeee, ffffffffffffffffffffffffffffffff, " ++
        "ggggggggggggggggggggggggggg, hhhhhhhhhhhhh];\n";

    const wanted_ak = "const a = b\n" ++
        "    ? // d\n" ++
        "      c\n" ++
        "    : // e\n" ++
        "      [\n" ++
        "          eeeeeeeeeeeeeeeeeeeeeeeeeeeeee,\n" ++
        "          ffffffffffffffffffffffffffffffff,\n" ++
        "          ggggggggggggggggggggggggggg,\n" ++
        "          hhhhhhhhhhhhh,\n" ++
        "      ];\n";

    try expect_typescript(&.{ .source = source_ak, .wanted = wanted_ak });

    const source_al = "const a = b\n" ++
        "  // d\n" ++
        "  ? await this.eeeeeeeeeeeeeeeee(ffffffffffffffffffffff, " ++
        "ffffffffffffffffffffff.gggggggggggg, hhhhhhh)\n" ++
        "  : i;\n";

    const wanted_al = "const a = b\n" ++
        "    ? // d\n" ++
        "      await this.eeeeeeeeeeeeeeeee(\n" ++
        "          ffffffffffffffffffffff,\n" ++
        "          ffffffffffffffffffffff.gggggggggggg,\n" ++
        "          hhhhhhh,\n" ++
        "      )\n" ++
        "    : i;\n";

    try expect_typescript(&.{ .source = source_al, .wanted = wanted_al });

    const source_am = "const a = b\n" ++
        "  // d\n" ++
        "  ? new eeeeeeeeeeeeeeeeee(ffffffffffffffffffffff, " ++
        "ffffffffffffffffffffff.gggggggggggg, hhhhhhhhhhhhhhh)\n" ++
        "  : i;\n";

    const wanted_am = "const a = b\n" ++
        "    ? // d\n" ++
        "      new eeeeeeeeeeeeeeeeee(\n" ++
        "          ffffffffffffffffffffff,\n" ++
        "          ffffffffffffffffffffff.gggggggggggg,\n" ++
        "          hhhhhhhhhhhhhhh,\n" ++
        "      )\n" ++
        "    : i;\n";

    try expect_typescript(&.{ .source = source_am, .wanted = wanted_am });

    const source_an = "const a = b\n" ++
        "  // d\n" ++
        "  ? !eeeeeeeeeeeeeeeeee(ffffffffffffffffffffff, " ++
        "ffffffffffffffffffffff.gggggggggggg, hhhhhhhhhhhhhhhhhh)\n" ++
        "  : i;\n";

    const wanted_an = "const a = b\n" ++
        "    ? // d\n" ++
        "      !eeeeeeeeeeeeeeeeee(\n" ++
        "          ffffffffffffffffffffff,\n" ++
        "          ffffffffffffffffffffff.gggggggggggg,\n" ++
        "          hhhhhhhhhhhhhhhhhh,\n" ++
        "      )\n" ++
        "    : i;\n";

    try expect_typescript(&.{ .source = source_an, .wanted = wanted_an });

    const source_ao = "const a = b\n" ++
        "  // d\n" ++
        "  ? eeeeeeeeeeeeeeeeee(ffffffffffffffffffffff, " ++
        "ffffffffffffffffffffff.gggggggggggg, hhhhhhhhhhhhhhhhhh) as j\n" ++
        "  : i;\n";

    const wanted_ao = "const a = b\n" ++
        "    ? // d\n" ++
        "      (eeeeeeeeeeeeeeeeee(\n" ++
        "          ffffffffffffffffffffff,\n" ++
        "          ffffffffffffffffffffff.gggggggggggg,\n" ++
        "          hhhhhhhhhhhhhhhhhh,\n" ++
        "      ) as j)\n" ++
        "    : i;\n";

    try expect_typescript(&.{ .source = source_ao, .wanted = wanted_ao });

    const source_ap = "const a = b\n" ++
        "  // d\n" ++
        "  ? `eeeeeeeeeeeeeeeee ${ffffffffffffffffff(ffffffffffffffffffffff.gggggggggggg, " ++
        "hhhhhhhhhhhhhhhhhh)} jjj`\n" ++
        "  : i;\n";

    const wanted_ap = "const a = b\n" ++
        "    ? // d\n" ++
        "      `eeeeeeeeeeeeeeeee ${ffffffffffffffffff(ffffffffffffffffffffff.gggggggggggg, " ++
        "hhhhhhhhhhhhhhhhhh)} jjj`\n" ++
        "    : i;\n";

    try expect_typescript(&.{ .source = source_ap, .wanted = wanted_ap });

    const source_aq = "const a = b\n" ++
        "  // d\n" ++
        "  ? await " ++
        "eeeeeeeeeeeeeeeeeeeeeeeeeeeeee.ffffffffffffffffffffffffffff().ggggggggggggggggggggg" ++
        "gggggg().hhhhhhhhhhhhhhhhhhhhhhh()\n" ++
        "  : i;\n";

    const wanted_aq = "const a = b\n" ++
        "    ? // d\n" ++
        "      await eeeeeeeeeeeeeeeeeeeeeeeeeeeeee\n" ++
        "          .ffffffffffffffffffffffffffff()\n" ++
        "          .ggggggggggggggggggggggggggg()\n" ++
        "          .hhhhhhhhhhhhhhhhhhhhhhh()\n" ++
        "    : i;\n";

    try expect_typescript(&.{ .source = source_aq, .wanted = wanted_aq });

    const source_ar = "const a = b\n" ++
        "  // d\n" ++
        "  ? await " ++
        "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee.fffffffffffffffffffffffffffffffffffffff" ++
        "ffffffffffffffffff\n" ++
        "  : i;\n";

    const wanted_ar = "const a = b\n" ++
        "    ? // d\n" ++
        "      await " ++
        "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee.fffffffffffffffffffffffffffffffffffffff" ++
        "ffffffffffffffffff\n" ++
        "    : i;\n";

    try expect_typescript(&.{ .source = source_ar, .wanted = wanted_ar });

    const source_as = "const a = b\n" ++
        "  // d\n" ++
        "  ? " ++
        "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee.fffffffffffffffffffffffffffffffffffffff" ++
        "ffffffffffffffffffffff\n" ++
        "  : i;\n";

    const wanted_as = "const a = b\n" ++
        "    ? // d\n" ++
        "      " ++
        "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee.fffffffffffffffffffffffffffffffffffffff" ++
        "ffffffffffffffffffffff\n" ++
        "    : i;\n";

    try expect_typescript(&.{ .source = source_as, .wanted = wanted_as });

    const source_at = "const a = b && !c /* d */ ? await " ++
        "this.eeeeeeeeeeeeeeeee(ffffffffffffff) : i;\n";

    try expect_typescript(&.{ .source = source_at, .wanted = source_at });

    const source_au = "const a = b && !c /* d */\n" ++
        "? await this.eeeeeeeeeeeeeeeee(ffffffffffffff) : i;\n";

    const wanted_au = "const a = b && !c /* d */ ? await " ++
        "this.eeeeeeeeeeeeeeeee(ffffffffffffff) : i;\n";

    try expect_typescript(&.{ .source = source_au, .wanted = wanted_au });

    const source_av = "const a = b && !c\n" ++
        "  /* d */\n" ++
        "  /* e */\n" ++
        "  ? await this.eeeeeeeeeeeeeeeee(ffffffffffffff)\n" ++
        "  : i;\n";

    const wanted_av = "const a =\n" ++
        "    b && !c\n" ++
        "        ? /* d */\n" ++
        "          /* e */\n" ++
        "          await this.eeeeeeeeeeeeeeeee(ffffffffffffff)\n" ++
        "        : i;\n";

    try expect_typescript(&.{ .source = source_av, .wanted = wanted_av });

    const source_aw = "const a = b && !c\n" ++
        "  /* d */\n" ++
        "  // e\n" ++
        "  ? await this.eeeeeeeeeeeeeeeee(ffffffffffffff)\n" ++
        "  : i;\n";

    const wanted_aw = "const a =\n" ++
        "    b && !c\n" ++
        "        ? /* d */\n" ++
        "          // e\n" ++
        "          await this.eeeeeeeeeeeeeeeee(ffffffffffffff)\n" ++
        "        : i;\n";

    try expect_typescript(&.{ .source = source_aw, .wanted = wanted_aw });

    const source_ax = "const a = b && !c\n" ++
        "  /* d */ ? await this.eeeeeeeeeeeeeeeee(ffffffffffffff)\n" ++
        "  /* e */ : i;\n" ++
        "type A = B extends C\n" ++
        "  ? /* d */\n" ++
        "  D\n" ++
        "  : /* e */\n" ++
        "  E;\n" ++
        "type A = B extends C\n" ++
        "  // d\n" ++
        "  ? D\n" ++
        "  // e\n" ++
        "  : E;\n";

    const wanted_ax = "const a = b && !c ? /* d */ await " ++
        "this.eeeeeeeeeeeeeeeee(ffffffffffffff) : /* e */ i;\n" ++
        "type A = B extends C ? /* d */ D : /* e */ E;\n" ++
        "type A = B extends C\n" ++
        "    ? // d\n" ++
        "      D\n" ++
        "    : // e\n" ++
        "      E;\n";

    try expect_typescript(&.{ .source = source_ax, .wanted = wanted_ax });

    const source_ay = "const a = b ?\n" ++
        "  // d\n" ++
        "  c :\n" ++
        "  // e\n" ++
        "  f;\n" ++
        "f(a ? // d\n" ++
        "b : c);\n" ++
        "f(a ? /* d */ b : c);\n" ++
        "f(a\n" ++
        "  // d\n" ++
        "  ? b\n" ++
        "  // e\n" ++
        "  : c);\n" ++
        "f(a, b\n" ++
        "  // d\n" ++
        "  ? b\n" ++
        "  // e\n" ++
        "  : c);\n" ++
        "[a\n" ++
        "  // d\n" ++
        "  ? b\n" ++
        "  // e\n" ++
        "  : c];\n" ++
        "x = (a\n" ++
        "  // d\n" ++
        "  ? b\n" ++
        "  // e\n" ++
        "  : c);\n" ++
        "x = { d: a\n" ++
        "  // d\n" ++
        "  ? b\n" ++
        "  // e\n" ++
        "  : c };\n" ++
        "f(a\n" ++
        "  /* d */ ? b\n" ++
        "  /* e */ : c);\n" ++
        "f(a\n" ++
        "  /* d */\n" ++
        "  || b);\n";

    const wanted_ay = "const a = b\n" ++
        "    ? // d\n" ++
        "      c\n" ++
        "    : // e\n" ++
        "      f;\n" ++
        "f(\n" ++
        "    a\n" ++
        "        ? // d\n" ++
        "          b\n" ++
        "        : c,\n" ++
        ");\n" ++
        "f(a ? /* d */ b : c);\n" ++
        "f(\n" ++
        "    a\n" ++
        "        ? // d\n" ++
        "          b\n" ++
        "        : // e\n" ++
        "          c,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a,\n" ++
        "    b\n" ++
        "        ? // d\n" ++
        "          b\n" ++
        "        : // e\n" ++
        "          c,\n" ++
        ");\n" ++
        "[\n" ++
        "    a\n" ++
        "        ? // d\n" ++
        "          b\n" ++
        "        : // e\n" ++
        "          c,\n" ++
        "];\n" ++
        "x = a\n" ++
        "    ? // d\n" ++
        "      b\n" ++
        "    : // e\n" ++
        "      c;\n" ++
        "x = {\n" ++
        "    d: a\n" ++
        "        ? // d\n" ++
        "          b\n" ++
        "        : // e\n" ++
        "          c,\n" ++
        "};\n" ++
        "f(a ? /* d */ b : /* e */ c);\n" ++
        "f(\n" ++
        "    a ||\n" ++
        "        /* d */\n" ++
        "        b,\n" ++
        ");\n";

    try expect_typescript(&.{ .source = source_ay, .wanted = wanted_ay });

    const source_az = "const a = b\n" ++
        "  /* d */\n" ++
        "  /* e */\n" ++
        "  /* f */\n" ++
        "  ? c\n" ++
        "  /* g */\n" ++
        "  // h\n" ++
        "  /* i */\n" ++
        "  : d;\n";

    const wanted_az = "const a = b\n" ++
        "    ? /* d */\n" ++
        "      /* e */\n" ++
        "      /* f */\n" ++
        "      c\n" ++
        "    : /* g */\n" ++
        "      // h\n" ++
        "      /* i */\n" ++
        "      d;\n";

    try expect_typescript(&.{ .source = source_az, .wanted = wanted_az });

    const source_ba = "const a = b\n" ++
        "  // d\n" ++
        "  // e\n" ++
        "  ? c\n" ++
        "  // f\n" ++
        "  // g\n" ++
        "  : d;\n";

    const wanted_ba = "const a = b\n" ++
        "    ? // d\n" ++
        "      // e\n" ++
        "      c\n" ++
        "    : // f\n" ++
        "      // g\n" ++
        "      d;\n";

    try expect_typescript(&.{ .source = source_ba, .wanted = wanted_ba });

    const source_bb = "const a = b\n" ++
        "  // d\n" ++
        "  // e\n" ++
        "  ? { c: d, ...e }\n" ++
        "  // f\n" ++
        "  // g\n" ++
        "  : [d, e];\n" ++
        "f(a ? /* d */\n" ++
        "  b : c);\n" ++
        "f({ a: /* c */\n" ++
        "  b });\n" ++
        "f((a?: /* c */\n" ++
        "  b) => c);\n" ++
        "fffffffffffffffffffffffffffffffffffffffffff(aaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "  /* d */\n" ++
        "  ? bbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "  /* e */\n" ++
        "  : ccccccccccccccccccccccccccccccccccccc);\n";

    const wanted_bb = "const a = b\n" ++
        "    ? // d\n" ++
        "      // e\n" ++
        "      { c: d, ...e }\n" ++
        "    : // f\n" ++
        "      // g\n" ++
        "      [d, e];\n" ++
        "f(a ? /* d */ b : c);\n" ++
        "f({ a /* c */: b });\n" ++
        "f((a?: /* c */ b) => c);\n" ++
        "fffffffffffffffffffffffffffffffffffffffffff(\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        ? /* d */\n" ++
        "          bbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        : /* e */\n" ++
        "          ccccccccccccccccccccccccccccccccccccc,\n" ++
        ");\n";

    try expect_typescript(&.{ .source = source_bb, .wanted = wanted_bb });
}

test "a block comment behind an operator keeps the operand indented" {
    const source_a = "{\n" ++
        "  `${a}`;\n" ++
        "  `${function () { let a = 1, b = 2; }}`;\n" ++
        "  `${{ a, b }}`;\n" ++
        "  f`${a}`;\n" ++
        "}\n";

    const wanted_a = "{\n" ++
        "    `${a}`;\n" ++
        "    `${function () {\n" ++
        "        let a = 1,\n" ++
        "            b = 2;\n" ++
        "    }}`;\n" ++
        "    `${{ a, b }}`;\n" ++
        "    f`${a}`;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "f(a ||\n" ++
        "  /* d */\n" ++
        "  b);\n" ++
        "f(a, b +\n" ++
        "  /* d */\n" ++
        "  c);\n" ++
        "f(a, b +\n" ++
        "  /* d */\n" ++
        "  c, d);\n" ++
        "f(a && b ||\n" ++
        "  /* d */\n" ++
        "  c && d);\n" ++
        "new F(a &&\n" ++
        "  /* d */\n" ++
        "  /* e */\n" ++
        "  c);\n" ++
        "f(a ||\n" ++
        "  /* d\n" ++
        "     e */\n" ++
        "  b);\n" ++
        "[a ||\n" ++
        "  /* d */\n" ++
        "  b];\n" ++
        "f((a ||\n" ++
        "  /* d */\n" ++
        "  b) && c);\n" ++
        "f(!(a ||\n" ++
        "  /* d */\n" ++
        "  b));\n" ++
        "f(a ||\n" ++
        "  /* d */\n" ++
        "  b ||\n" ++
        "  // e\n" ++
        "  c);\n" ++
        "f(\n" ++
        "  /* d */\n" ++
        "  a || b);\n" ++
        "f(a || b\n" ++
        "  /* d */\n" ++
        ");\n" ++
        "f(a || b\n" ++
        "  // d\n" ++
        ");\n" ++
        "f(a || b, /* c */\n" ++
        "  d);\n" ++
        "f({ a: b ||\n" ++
        "  /* c */\n" ++
        "  d });\n" ++
        "f(() => a ||\n" ++
        "  /* c */\n" ++
        "  d);\n" ++
        "f(a == /* c */\n" ++
        "  d);\n" ++
        "if (a ||\n" ++
        "  /* c */\n" ++
        "  d) {}\n" ++
        "f(`${a ||\n" ++
        "  /* c */\n" ++
        "  d}`);\n" ++
        "[a ||\n" ++
        "  // d\n" ++
        "  b];\n" ++
        "[a || // d\n" ++
        "  b];\n" ++
        "[a\n" ++
        "  // d\n" ++
        "  || b, c];\n" ++
        "[a // d\n" ++
        "  || b, c];\n" ++
        "[c, a.b(c)\n" ++
        "  // d\n" ++
        "  || b, { c }];\n" ++
        "[[a &&\n" ++
        "  // d\n" ++
        "  b], c];\n" ++
        "x = !(a ||\n" ++
        "  /* d */\n" ++
        "  b);\n" ++
        "x = (a ||\n" ++
        "  /* d */\n" ++
        "  b).c;\n" ++
        "x = (a ||\n" ++
        "  /* d */\n" ++
        "  b) ? c : d;\n" ++
        "if (!(a ||\n" ++
        "  /* d */\n" ++
        "  b)) {}\n" ++
        "x = (a ||\n" ++
        "  /* d */\n" ++
        "  b) && (c ||\n" ++
        "  /* e */\n" ++
        "  f);\n" ++
        "x = typeof (a ||\n" ++
        "  /* d */\n" ++
        "  b);\n";

    const wanted_b = "f(\n" ++
        "    a ||\n" ++
        "        /* d */\n" ++
        "        b,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a,\n" ++
        "    b +\n" ++
        "        /* d */\n" ++
        "        c,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a,\n" ++
        "    b +\n" ++
        "        /* d */\n" ++
        "        c,\n" ++
        "    d,\n" ++
        ");\n" ++
        "f(\n" ++
        "    (a && b) ||\n" ++
        "        /* d */\n" ++
        "        (c && d),\n" ++
        ");\n" ++
        "new F(\n" ++
        "    a &&\n" ++
        "        /* d */\n" ++
        "        /* e */\n" ++
        "        c,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a ||\n" ++
        "        /* d\n" ++
        "     e */\n" ++
        "        b,\n" ++
        ");\n" ++
        "[\n" ++
        "    a ||\n" ++
        "        /* d */\n" ++
        "        b,\n" ++
        "];\n" ++
        "f(\n" ++
        "    (a ||\n" ++
        "        /* d */\n" ++
        "        b) &&\n" ++
        "        c,\n" ++
        ");\n" ++
        "f(\n" ++
        "    !(\n" ++
        "        a ||\n" ++
        "        /* d */\n" ++
        "        b\n" ++
        "    ),\n" ++
        ");\n" ++
        "f(\n" ++
        "    a ||\n" ++
        "        /* d */\n" ++
        "        b ||\n" ++
        "        // e\n" ++
        "        c,\n" ++
        ");\n" ++
        "f(\n" ++
        "    /* d */\n" ++
        "    a || b,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a || b,\n" ++
        "    /* d */\n" ++
        ");\n" ++
        "f(\n" ++
        "    a || b,\n" ++
        "    // d\n" ++
        ");\n" ++
        "f(a || b /* c */, d);\n" ++
        "f({\n" ++
        "    a:\n" ++
        "        b ||\n" ++
        "        /* c */\n" ++
        "        d,\n" ++
        "});\n" ++
        "f(\n" ++
        "    () =>\n" ++
        "        a ||\n" ++
        "        /* c */\n" ++
        "        d,\n" ++
        ");\n" ++
        "f(a /* c */ == d);\n" ++
        "if (\n" ++
        "    a ||\n" ++
        "    /* c */\n" ++
        "    d\n" ++
        ") {\n" ++
        "}\n" ++
        "f(\n" ++
        "    `${\n" ++
        "        a ||\n" ++
        "        /* c */\n" ++
        "        d\n" ++
        "    }`,\n" ++
        ");\n" ++
        "[\n" ++
        "    a ||\n" ++
        "        // d\n" ++
        "        b,\n" ++
        "];\n" ++
        "[\n" ++
        "    a || // d\n" ++
        "        b,\n" ++
        "];\n" ++
        "[\n" ++
        "    a ||\n" ++
        "        // d\n" ++
        "        b,\n" ++
        "    c,\n" ++
        "];\n" ++
        "[\n" ++
        "    a || // d\n" ++
        "        b,\n" ++
        "    c,\n" ++
        "];\n" ++
        "[\n" ++
        "    c,\n" ++
        "    a.b(c) ||\n" ++
        "        // d\n" ++
        "        b,\n" ++
        "    { c },\n" ++
        "];\n" ++
        "[\n" ++
        "    [\n" ++
        "        a &&\n" ++
        "            // d\n" ++
        "            b,\n" ++
        "    ],\n" ++
        "    c,\n" ++
        "];\n" ++
        "x = !(\n" ++
        "    a ||\n" ++
        "    /* d */\n" ++
        "    b\n" ++
        ");\n" ++
        "x = (\n" ++
        "    a ||\n" ++
        "    /* d */\n" ++
        "    b\n" ++
        ").c;\n" ++
        "x =\n" ++
        "    a ||\n" ++
        "    /* d */\n" ++
        "    b\n" ++
        "        ? c\n" ++
        "        : d;\n" ++
        "if (\n" ++
        "    !(\n" ++
        "        a ||\n" ++
        "        /* d */\n" ++
        "        b\n" ++
        "    )\n" ++
        ") {\n" ++
        "}\n" ++
        "x =\n" ++
        "    (a ||\n" ++
        "        /* d */\n" ++
        "        b) &&\n" ++
        "    (c ||\n" ++
        "        /* e */\n" ++
        "        f);\n" ++
        "x = typeof (\n" ++
        "    a ||\n" ++
        "    /* d */\n" ++
        "    b\n" ++
        ");\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a line comment in the brackets of a cast stays behind the type" {
    const source = "x = < A // c\n" ++
        "> b ;\n" ++
        "x = <{ a: b\n" ++
        "// c\n" ++
        "}>b ;\n";

    const wanted = "x = <\n" ++
        "    A // c\n" ++
        ">b;\n" ++
        "x = <\n" ++
        "    {\n" ++
        "        a: b;\n" ++
        "        // c\n" ++
        "    }\n" ++
        ">b;\n";

    try expect_typescript(&.{ .source = source, .wanted = wanted });
}

test "a block comment that ends the line of a branch mark joins the branch" {
    const source_a = "x = a ? /* c */\n" ++
        "b : c;\n" ++
        "x = a ? b : /* c */\n" ++
        "c;\n" ++
        "x = a ? /* c */\n" ++
        "b : /* d */\n" ++
        "c;\n" ++
        "x = a ? /* c */\n" ++
        "{ b } : /* d */\n" ++
        "{ c };\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */\n" ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : /* d */\n" ++
        "ccccccccccccccccccccccccc;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */\n" ++
        "{ bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb } : /* d */\n" ++
        "function () { ccccccccccccccccccccccccc; };\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */\n" ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.bbbbbbbbbbbbbbbbbbbbbbbbbbbbb(ddddddddddddddd," ++
        " ddddddddddddddddd) : /* d */\n" ++
        "new CCCCCCCCCCCCCCCCCCCCCCC(cccccccccccccccccccccccccccccc, " ++
        "cccccccccccccccccccccccccccccc, ccccccc);\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */\n" ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.bbbbbbbbbbbbbbbbbbbbbbbbbbbbb().dddddddddddddd" ++
        "d().ddddddddddddddddd() : /* d */\n" ++
        "ccccccccccccccccccccccccccccccccccccccccccccc + cccccccccccccccccccccccccccccc + " ++
        "ccccccccccccccccccccc;\n" ++
        "f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */\n" ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : /* d */\n" ++
        "ccccccccccccccccccccccccc);\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */\n" ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : dddddddddddddddddd ? /* d */\n" ++
        "ccccccccccccccccccccccccc : /* e */\n" ++
        "eeeeeeeeeeeeeeee;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */\n" ++
        "() => { b(); } : /* d */\n" ++
        "(eeeeeeeeeeeeee) => { c(); };\n";

    const wanted_a = "x = a ? /* c */ b : c;\n" ++
        "x = a ? b : /* c */ c;\n" ++
        "x = a ? /* c */ b : /* d */ c;\n" ++
        "x = a ? /* c */ { b } : /* d */ { c };\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? /* c */\n" ++
        "      bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    : /* d */\n" ++
        "      ccccccccccccccccccccccccc;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? /* c */\n" ++
        "      { bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb }\n" ++
        "    : /* d */\n" ++
        "      function () {\n" ++
        "          ccccccccccccccccccccccccc;\n" ++
        "      };\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? /* c */\n" ++
        "      bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.bbbbbbbbbbbbbbbbbbbbbbbbbbbbb(\n" ++
        "          ddddddddddddddd,\n" ++
        "          ddddddddddddddddd,\n" ++
        "      )\n" ++
        "    : /* d */\n" ++
        "      new CCCCCCCCCCCCCCCCCCCCCCC(\n" ++
        "          cccccccccccccccccccccccccccccc,\n" ++
        "          cccccccccccccccccccccccccccccc,\n" ++
        "          ccccccc,\n" ++
        "      );\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? /* c */\n" ++
        "      bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "          .bbbbbbbbbbbbbbbbbbbbbbbbbbbbb()\n" ++
        "          .ddddddddddddddd()\n" ++
        "          .ddddddddddddddddd()\n" ++
        "    : /* d */\n" ++
        "      ccccccccccccccccccccccccccccccccccccccccccccc +\n" ++
        "      cccccccccccccccccccccccccccccc +\n" ++
        "      ccccccccccccccccccccc;\n" ++
        "f(\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        ? /* c */\n" ++
        "          bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        : /* d */\n" ++
        "          ccccccccccccccccccccccccc,\n" ++
        ");\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? /* c */\n" ++
        "      bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    : dddddddddddddddddd\n" ++
        "      ? /* d */\n" ++
        "        ccccccccccccccccccccccccc\n" ++
        "      : /* e */\n" ++
        "        eeeeeeeeeeeeeeee;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? /* c */\n" ++
        "      () => {\n" ++
        "          b();\n" ++
        "      }\n" ++
        "    : /* d */\n" ++
        "      (eeeeeeeeeeeeee) => {\n" ++
        "          c();\n" ++
        "      };\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */\n" ++
        "`aa\n" ++
        "bb` : /* d */\n" ++
        "[cccccccccccccccccccccccccccccccccc, cccccccccccccccccccccccccccccccccc, " ++
        "cccccccccccccccc, cccc];\n" ++
        "function f() { return aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */\n" ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : /* d */\n" ++
        "ccccccccccccccccccccccccc; }\n" ++
        "x = { y: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */\n" ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : /* d */\n" ++
        "ccccccccccccccccccccccccc };\n" ++
        "x = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */\n" ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : /* d */\n" ++
        "ccccccccccccccccccccccccc).e;\n" ++
        "x = () => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */\n" ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : /* d */\n" ++
        "ccccccccccccccccccccccccc;\n" ++
        "x = a ? /* c\n" ++
        "c */\n" ++
        "b : c;\n" ++
        "x = a ? /* c */ /* d */\n" ++
        "b : c;\n" ++
        "x = a ? /* c */\n" ++
        "/* d */\n" ++
        "b : c;\n" ++
        "x = a ? /* c */ // d\n" ++
        "b : c;\n" ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */\n" ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb() : /* d */\n" ++
        "ccccccccccccccccccccccccc();\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && bbbbbbbbbbbbbbbbbbbb ? /* c */\n" ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : /* d */\n" ++
        "ccccccccccccccccccccccccc;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */\n" ++
        "(b, c) : /* d */\n" ++
        "async (ccccccccccccccccccccccccc) => await " ++
        "ccccccccccccccccccccccccc.ddddddddddddddddddd(eeeeeeee);\n";

    const wanted_b = "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? /* c */\n" ++
        "      `aa\n" ++
        "bb`\n" ++
        "    : /* d */\n" ++
        "      [\n" ++
        "          cccccccccccccccccccccccccccccccccc,\n" ++
        "          cccccccccccccccccccccccccccccccccc,\n" ++
        "          cccccccccccccccc,\n" ++
        "          cccc,\n" ++
        "      ];\n" ++
        "function f() {\n" ++
        "    return aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        ? /* c */\n" ++
        "          bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        : /* d */\n" ++
        "          ccccccccccccccccccccccccc;\n" ++
        "}\n" ++
        "x = {\n" ++
        "    y: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        ? /* c */\n" ++
        "          bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        : /* d */\n" ++
        "          ccccccccccccccccccccccccc,\n" ++
        "};\n" ++
        "x = (\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        ? /* c */\n" ++
        "          bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        : /* d */\n" ++
        "          ccccccccccccccccccccccccc\n" ++
        ").e;\n" ++
        "x = () =>\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        ? /* c */\n" ++
        "          bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        : /* d */\n" ++
        "          ccccccccccccccccccccccccc;\n" ++
        "x = a\n" ++
        "    ? /* c\n" ++
        "c */\n" ++
        "      b\n" ++
        "    : c;\n" ++
        "x = a ? /* c */ /* d */ b : c;\n" ++
        "x = a\n" ++
        "    ? /* c */\n" ++
        "      /* d */\n" ++
        "      b\n" ++
        "    : c;\n" ++
        "x = a\n" ++
        "    ? /* c */ // d\n" ++
        "      b\n" ++
        "    : c;\n" ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? /* c */\n" ++
        "      bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb()\n" ++
        "    : /* d */\n" ++
        "      ccccccccccccccccccccccccc();\n" ++
        "x =\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && bbbbbbbbbbbbbbbbbbbb\n" ++
        "        ? /* c */\n" ++
        "          bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        : /* d */\n" ++
        "          ccccccccccccccccccccccccc;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? /* c */\n" ++
        "      (b, c)\n" ++
        "    : /* d */\n" ++
        "      async (ccccccccccccccccccccccccc) =>\n" ++
        "          await ccccccccccccccccccccccccc.ddddddddddddddddddd(eeeeeeee);\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "x = a ? /* c */\n" ++
        "<b>\n" ++
        "  c\n" ++
        "</b> : /* d */\n" ++
        "<e />;\n";

    const wanted_c = "x = a ? /* c */ <b>c</b> : /* d */ <e />;\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "type A = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa extends " ++
        "bbbbbbbbbbbbbbbbbbbbbbb ? /* c */\n" ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : /* d */\n" ++
        "ccccccccccccccccccccccccc;\n" ++
        "type A = a extends b ? /* c */\n" ++
        "c : /* d */\n" ++
        "d;\n";

    const wanted_d = "type A = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa extends " ++
        "bbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    ? /* c */\n" ++
        "      bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    : /* d */\n" ++
        "      ccccccccccccccccccccccccc;\n" ++
        "type A = a extends b ? /* c */ c : /* d */ d;\n";

    try expect_typescript(&.{ .source = source_d, .wanted = wanted_d });
}

test "a call chain or an arrow behind a branch comment breaks like one without it" {
    const source_a = "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.bbbbbbbbbbbbbbbbbbbbbbbbbbbbb().d" ++
        "dddddddddddddd().ddddddddddddddddd() : c;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */ " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.bbbbbbbbbbbbbbbbbbbbbbbbbbbbb().dddddddddddddd" ++
        "d().ddddddddddddddddd() : c;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? // c\n" ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.bbbbbbbbbbbbbbbbbbbbbbbbbbbbb().dddddddddddddd" ++
        "d().ddddddddddddddddd() : c;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? c : /* c */ " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.bbbbbbbbbbbbbbbbbbbbbbbbbbbbb().dddddddddddddd" ++
        "d().ddddddddddddddddd();\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? c : async (ccccccccccccccccccccccccc) " ++
        "=> await ccccccccccccccccccccccccc.ddddddddddddddddddd(eeeeeeee);\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? c : /* d */ async " ++
        "(ccccccccccccccccccccccccc) => await " ++
        "ccccccccccccccccccccccccc.ddddddddddddddddddd(eeeeeeee);\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? c : // d\n" ++
        "async (ccccccccccccccccccccccccc) => await " ++
        "ccccccccccccccccccccccccc.ddddddddddddddddddd(eeeeeeee);\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */ " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb(bbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
        "ddddddddddddddd, ddddddddddddddddd) : c;\n";

    const wanted_a = "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "          .bbbbbbbbbbbbbbbbbbbbbbbbbbbbb()\n" ++
        "          .ddddddddddddddd()\n" ++
        "          .ddddddddddddddddd()\n" ++
        "    : c;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? /* c */ bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "          .bbbbbbbbbbbbbbbbbbbbbbbbbbbbb()\n" ++
        "          .ddddddddddddddd()\n" ++
        "          .ddddddddddddddddd()\n" ++
        "    : c;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? // c\n" ++
        "      bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "          .bbbbbbbbbbbbbbbbbbbbbbbbbbbbb()\n" ++
        "          .ddddddddddddddd()\n" ++
        "          .ddddddddddddddddd()\n" ++
        "    : c;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? c\n" ++
        "    : /* c */ bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "          .bbbbbbbbbbbbbbbbbbbbbbbbbbbbb()\n" ++
        "          .ddddddddddddddd()\n" ++
        "          .ddddddddddddddddd();\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? c\n" ++
        "    : async (ccccccccccccccccccccccccc) =>\n" ++
        "          await ccccccccccccccccccccccccc.ddddddddddddddddddd(eeeeeeee);\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? c\n" ++
        "    : /* d */ async (ccccccccccccccccccccccccc) =>\n" ++
        "          await ccccccccccccccccccccccccc.ddddddddddddddddddd(eeeeeeee);\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? c\n" ++
        "    : // d\n" ++
        "      async (ccccccccccccccccccccccccc) =>\n" ++
        "          await ccccccccccccccccccccccccc.ddddddddddddddddddd(eeeeeeee);\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? /* c */ bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb(\n" ++
        "          bbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "          ddddddddddddddd,\n" ++
        "          ddddddddddddddddd,\n" ++
        "      )\n" ++
        "    : c;\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */ " ++
        "[bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, bbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
        "ddddddddddddddd] : c;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? /* c */ " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + bbbbbbbbbbbbbbbbbbbbbbbbbbbbb + " ++
        "ddddddddddddddd : c;\n";

    const wanted_b = "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? /* c */ [\n" ++
        "          bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "          bbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "          ddddddddddddddd,\n" ++
        "      ]\n" ++
        "    : c;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? /* c */ bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb +\n" ++
        "      bbbbbbbbbbbbbbbbbbbbbbbbbbbbb +\n" ++
        "      ddddddddddddddd\n" ++
        "    : c;\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a block comment in front of a JSX element stands on its line or inside the parentheses" {
    const source_a = "x = /* c */\n" ++
        "<b>c</b>;\n" ++
        "x = /* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n" ++
        "x = /* c */ <b>c</b>;\n" ++
        "x = /* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n" ++
        "x = \n" ++
        "/* c */\n" ++
        "<b>c</b>;\n" ++
        "x = \n" ++
        "/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n" ++
        "x = \n" ++
        "/* c */ <b>c</b>;\n" ++
        "x = \n" ++
        "/* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n";

    const wanted_a = "x = /* c */ <b>c</b>;\n" ++
        "x = (\n" ++
        "    /* c */\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n" ++
        "x = /* c */ <b>c</b>;\n" ++
        "x = (\n" ++
        "    /* c */ <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n" ++
        "x = (\n" ++
        "    /* c */\n" ++
        "    <b>c</b>\n" ++
        ");\n" ++
        "x = (\n" ++
        "    /* c */\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n" ++
        "x = /* c */ <b>c</b>;\n" ++
        "x = (\n" ++
        "    /* c */ <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = a && /* c */\n" ++
        "<b>c</b>;\n" ++
        "x = a && /* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n" ++
        "x = a && /* c */ <b>c</b>;\n" ++
        "x = a && /* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n" ++
        "x = a && \n" ++
        "/* c */\n" ++
        "<b>c</b>;\n" ++
        "x = a && \n" ++
        "/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n" ++
        "x = a && \n" ++
        "/* c */ <b>c</b>;\n" ++
        "x = a && \n" ++
        "/* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n";

    const wanted_b = "x = a /* c */ && <b>c</b>;\n" ++
        "x = a /* c */ && (\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n" ++
        "x = a && /* c */ <b>c</b>;\n" ++
        "x = a && (\n" ++
        "    /* c */ <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n" ++
        "x = a && (\n" ++
        "    /* c */\n" ++
        "    <b>c</b>\n" ++
        ");\n" ++
        "x = a && (\n" ++
        "    /* c */\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n" ++
        "x = a && /* c */ <b>c</b>;\n" ++
        "x = a && (\n" ++
        "    /* c */ <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "x = a ? /* c */\n" ++
        "<b>c</b> : b;\n" ++
        "x = a ? /* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b> : b;\n" ++
        "x = a ? /* c */ <b>c</b> : b;\n" ++
        "x = a ? /* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b> : b;\n" ++
        "x = a ? \n" ++
        "/* c */\n" ++
        "<b>c</b> : b;\n" ++
        "x = a ? \n" ++
        "/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b> : b;\n" ++
        "x = a ? \n" ++
        "/* c */ <b>c</b> : b;\n" ++
        "x = a ? \n" ++
        "/* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b> : b;\n";

    const wanted_c = "x = a ? /* c */ <b>c</b> : b;\n" ++
        "x = a ? (\n" ++
        "    /* c */\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ") : (\n" ++
        "    b\n" ++
        ");\n" ++
        "x = a ? /* c */ <b>c</b> : b;\n" ++
        "x = a ? (\n" ++
        "    /* c */ <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ") : (\n" ++
        "    b\n" ++
        ");\n" ++
        "x = a ? (\n" ++
        "    /* c */\n" ++
        "    <b>c</b>\n" ++
        ") : (\n" ++
        "    b\n" ++
        ");\n" ++
        "x = a ? (\n" ++
        "    /* c */\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ") : (\n" ++
        "    b\n" ++
        ");\n" ++
        "x = a ? /* c */ <b>c</b> : b;\n" ++
        "x = a ? (\n" ++
        "    /* c */ <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ") : (\n" ++
        "    b\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "x = a ? b : /* c */\n" ++
        "<b>c</b>;\n" ++
        "x = a ? b : /* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n" ++
        "x = a ? b : /* c */ <b>c</b>;\n" ++
        "x = a ? b : /* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n" ++
        "x = a ? b : \n" ++
        "/* c */\n" ++
        "<b>c</b>;\n" ++
        "x = a ? b : \n" ++
        "/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n" ++
        "x = a ? b : \n" ++
        "/* c */ <b>c</b>;\n" ++
        "x = a ? b : \n" ++
        "/* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n";

    const wanted_d = "x = a ? b : /* c */ <b>c</b>;\n" ++
        "x = a ? (\n" ++
        "    b\n" ++
        ") : (\n" ++
        "    /* c */\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n" ++
        "x = a ? b : /* c */ <b>c</b>;\n" ++
        "x = a ? (\n" ++
        "    b\n" ++
        ") : (\n" ++
        "    /* c */ <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n" ++
        "x = a ? (\n" ++
        "    b\n" ++
        ") : (\n" ++
        "    /* c */\n" ++
        "    <b>c</b>\n" ++
        ");\n" ++
        "x = a ? (\n" ++
        "    b\n" ++
        ") : (\n" ++
        "    /* c */\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n" ++
        "x = a ? b : /* c */ <b>c</b>;\n" ++
        "x = a ? (\n" ++
        "    b\n" ++
        ") : (\n" ++
        "    /* c */ <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "x = () => /* c */\n" ++
        "<b>c</b>;\n" ++
        "x = () => /* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n" ++
        "x = () => /* c */ <b>c</b>;\n" ++
        "x = () => /* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n" ++
        "x = () => \n" ++
        "/* c */\n" ++
        "<b>c</b>;\n" ++
        "x = () => \n" ++
        "/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n" ++
        "x = () => \n" ++
        "/* c */ <b>c</b>;\n" ++
        "x = () => \n" ++
        "/* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n";

    const wanted_e = "x = () => /* c */ <b>c</b>;\n" ++
        "x = () => (\n" ++
        "    /* c */\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n" ++
        "x = () => /* c */ <b>c</b>;\n" ++
        "x = () => (\n" ++
        "    /* c */ <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n" ++
        "x = () => (\n" ++
        "    /* c */\n" ++
        "    <b>c</b>\n" ++
        ");\n" ++
        "x = () => (\n" ++
        "    /* c */\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n" ++
        "x = () => /* c */ <b>c</b>;\n" ++
        "x = () => (\n" ++
        "    /* c */ <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "function f() { return /* c */ <b>c</b>; }\n" ++
        "function f() { return /* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>; }\n";

    const wanted_f = "function f() {\n" ++
        "    return /* c */ <b>c</b>;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        /* c */ <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "x = { a: /* c */\n" ++
        "<b>c</b> };\n" ++
        "x = { a: /* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b> };\n" ++
        "x = { a: /* c */ <b>c</b> };\n" ++
        "x = { a: /* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b> };\n" ++
        "x = { a: \n" ++
        "/* c */\n" ++
        "<b>c</b> };\n" ++
        "x = { a: \n" ++
        "/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b> };\n" ++
        "x = { a: \n" ++
        "/* c */ <b>c</b> };\n" ++
        "x = { a: \n" ++
        "/* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b> };\n";

    const wanted_g = "x = { a /* c */: <b>c</b> };\n" ++
        "x = {\n" ++
        "    a /* c */: (\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        "};\n" ++
        "x = { a: /* c */ <b>c</b> };\n" ++
        "x = {\n" ++
        "    a: (\n" ++
        "        /* c */ <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: (\n" ++
        "        /* c */\n" ++
        "        <b>c</b>\n" ++
        "    ),\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: (\n" ++
        "        /* c */\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        "};\n" ++
        "x = { a: /* c */ <b>c</b> };\n" ++
        "x = {\n" ++
        "    a: (\n" ++
        "        /* c */ <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "class A { b = /* c */\n" ++
        "<b>c</b>; }\n";

    const wanted_h = "class A {\n" ++
        "    b = /* c */ <b>c</b>;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_h, .wanted = wanted_h });

    const source_i = "class A { b = /* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>; }\n";

    const wanted_i = "class A {\n" ++
        "    b = (\n" ++
        "        /* c */\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "class A { b = /* c */ <b>c</b>; }\n";

    const wanted_j = "class A {\n" ++
        "    b = /* c */ <b>c</b>;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_j, .wanted = wanted_j });

    const source_k = "class A { b = /* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>; }\n";

    const wanted_k = "class A {\n" ++
        "    b = (\n" ++
        "        /* c */ <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_k, .wanted = wanted_k });

    const source_l = "class A { b = \n" ++
        "/* c */\n" ++
        "<b>c</b>; }\n";

    const wanted_l = "class A {\n" ++
        "    b = (\n" ++
        "        /* c */\n" ++
        "        <b>c</b>\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_l, .wanted = wanted_l });

    const source_m = "class A { b = \n" ++
        "/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>; }\n";

    const wanted_m = "class A {\n" ++
        "    b = (\n" ++
        "        /* c */\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_m, .wanted = wanted_m });

    const source_n = "class A { b = \n" ++
        "/* c */ <b>c</b>; }\n";

    const wanted_n = "class A {\n" ++
        "    b = /* c */ <b>c</b>;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_n, .wanted = wanted_n });

    const source_o = "class A { b = \n" ++
        "/* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>; }\n";

    const wanted_o = "class A {\n" ++
        "    b = (\n" ++
        "        /* c */ <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_o, .wanted = wanted_o });
}

test "a line comment in front of a JSX element opens its parentheses" {
    const source_a = "x = \n" ++
        "// c\n" ++
        "<b>c</b>;\n" ++
        "x = \n" ++
        "// c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n";

    const wanted_a = "x = (\n" ++
        "    // c\n" ++
        "    <b>c</b>\n" ++
        ");\n" ++
        "x = (\n" ++
        "    // c\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = a && // c\n" ++
        "<b>c</b>;\n" ++
        "x = a && // c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n" ++
        "x = a && (// c\n" ++
        "<b>c</b>);\n" ++
        "x = a && (// c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>);\n";

    const wanted_b = "x = a && ( // c\n" ++
        "    <b>c</b>\n" ++
        ");\n" ++
        "x = a && ( // c\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n" ++
        "x = a && ( // c\n" ++
        "    <b>c</b>\n" ++
        ");\n" ++
        "x = a && ( // c\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "x = () => // c\n" ++
        "<b>c</b>;\n" ++
        "x = () => // c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n";

    const wanted_c = "x = () => (\n" ++
        "    // c\n" ++
        "    <b>c</b>\n" ++
        ");\n" ++
        "x = () => (\n" ++
        "    // c\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "function f() { return (// c\n" ++
        "<b>c</b>); }\n" ++
        "function f() { return (// c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>); }\n";

    const wanted_d = "function f() {\n" ++
        "    return (\n" ++
        "        // c\n" ++
        "        <b>c</b>\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        // c\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "function f() { throw (// c\n" ++
        "<b>c</b>); }\n";

    const wanted_e = "function f() {\n" ++
        "    throw (\n" ++
        "        // c\n" ++
        "        <b>c</b>\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "export default // c\n" ++
        "<b>c</b>;\n";

    const wanted_f = "export default (\n" ++
        "    // c\n" ++
        "    <b>c</b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "export default // c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>;\n";

    const wanted_g = "export default (\n" ++
        "    // c\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "x = { b = // c\n" ++
        "<b>c</b> } = c;\n" ++
        "x = { b = // c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b> } = c;\n";

    const wanted_h = "x = {\n" ++
        "    b = (\n" ++
        "        // c\n" ++
        "        <b>c</b>\n" ++
        "    ),\n" ++
        "} = c;\n" ++
        "x = {\n" ++
        "    b = (\n" ++
        "        // c\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        "} = c;\n";

    try expect_javascript(&.{ .source = source_h, .wanted = wanted_h });

    const source_i = "x = a ? // c\n" ++
        "<b>c</b> : b;\n" ++
        "x = a ? // c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b> : b;\n";

    const wanted_i = "x = a ? (\n" ++
        "    // c\n" ++
        "    <b>c</b>\n" ++
        ") : (\n" ++
        "    b\n" ++
        ");\n" ++
        "x = a ? (\n" ++
        "    // c\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        ") : (\n" ++
        "    b\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "x = a ? b : // c\n" ++
        "<b>c</b>;\n";

    const wanted_j = "x = a ? (\n" ++
        "    b\n" ++
        ") : (\n" ++
        "    // c\n" ++
        "    <b>c</b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_j, .wanted = wanted_j });
}

test "a comment in front of the JSX body of an arrow stays in its parentheses" {
    const source_a = "const x = (d) => (/* c */\n" ++
        "<b>c</b>);\n";

    const wanted_a = "const x = (d /* c */) => <b>c</b>;\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "const x = (d) => (/* c */ <b>c</b>);\n";
    const wanted_b = "const x = (d) => /* c */ <b>c</b>;\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "const x = (d) => (\n" ++
        "// c\n" ++
        "<b>c</b>\n" ++
        ");\n";

    const wanted_c = "const x = (d) => (\n" ++
        "    // c\n" ++
        "    <b>c</b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "const x = (d) => (\n" ++
        "/* c */\n" ++
        "<b>c</b>\n" ++
        ");\n";

    const wanted_d = "const x = (d) => (\n" ++
        "    /* c */\n" ++
        "    <b>c</b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "const x = (d) => ( // c\n" ++
        "<b>c</b>);\n";

    const wanted_e = "const x = (\n" ++
        "    d, // c\n" ++
        ") => <b>c</b>;\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "const x = (d) => (\n" ++
        "/* c */\n" ++
        "// d\n" ++
        "<b>c</b>\n" ++
        ");\n";

    const wanted_f = "const x = (d) => (\n" ++
        "    /* c */\n" ++
        "    // d\n" ++
        "    <b>c</b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "f((d) => (/* c */\n" ++
        "<b>c</b>));\n" ++
        "f((d) => (/* c */ <b>c</b>));\n" ++
        "f((d) => (\n" ++
        "// c\n" ++
        "<b>c</b>\n" ++
        "));\n" ++
        "f((d) => (\n" ++
        "/* c */\n" ++
        "<b>c</b>\n" ++
        "));\n" ++
        "f((d) => ( // c\n" ++
        "<b>c</b>));\n" ++
        "f((d) => (\n" ++
        "/* c */\n" ++
        "// d\n" ++
        "<b>c</b>\n" ++
        "));\n";

    const wanted_g = "f((d /* c */) => <b>c</b>);\n" ++
        "f((d) => /* c */ <b>c</b>);\n" ++
        "f((d) => (\n" ++
        "    // c\n" ++
        "    <b>c</b>\n" ++
        "));\n" ++
        "f((d) => (\n" ++
        "    /* c */\n" ++
        "    <b>c</b>\n" ++
        "));\n" ++
        "f(\n" ++
        "    (\n" ++
        "        d, // c\n" ++
        "    ) => <b>c</b>,\n" ++
        ");\n" ++
        "f((d) => (\n" ++
        "    /* c */\n" ++
        "    // d\n" ++
        "    <b>c</b>\n" ++
        "));\n";

    try expect_javascript(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "f(a, (d) => (/* c */\n" ++
        "<b>c</b>));\n" ++
        "f(a, (d) => (/* c */ <b>c</b>));\n" ++
        "f(a, (d) => (\n" ++
        "// c\n" ++
        "<b>c</b>\n" ++
        "));\n" ++
        "f(a, (d) => (\n" ++
        "/* c */\n" ++
        "<b>c</b>\n" ++
        "));\n" ++
        "f(a, (d) => ( // c\n" ++
        "<b>c</b>));\n" ++
        "f(a, (d) => (\n" ++
        "/* c */\n" ++
        "// d\n" ++
        "<b>c</b>\n" ++
        "));\n";

    const wanted_h = "f(a, (d /* c */) => <b>c</b>);\n" ++
        "f(a, (d) => /* c */ <b>c</b>);\n" ++
        "f(a, (d) => (\n" ++
        "    // c\n" ++
        "    <b>c</b>\n" ++
        "));\n" ++
        "f(a, (d) => (\n" ++
        "    /* c */\n" ++
        "    <b>c</b>\n" ++
        "));\n" ++
        "f(\n" ++
        "    a,\n" ++
        "    (\n" ++
        "        d, // c\n" ++
        "    ) => <b>c</b>,\n" ++
        ");\n" ++
        "f(a, (d) => (\n" ++
        "    /* c */\n" ++
        "    // d\n" ++
        "    <b>c</b>\n" ++
        "));\n";

    try expect_javascript(&.{ .source = source_h, .wanted = wanted_h });

    const source_i = "x = <a>{items.map((d) => (/* c */\n" ++
        "<b>c</b>))}</a>;\n" ++
        "x = <a>{items.map((d) => (/* c */ <b>c</b>))}</a>;\n" ++
        "x = <a>{items.map((d) => (\n" ++
        "// c\n" ++
        "<b>c</b>\n" ++
        "))}</a>;\n" ++
        "x = <a>{items.map((d) => (\n" ++
        "/* c */\n" ++
        "<b>c</b>\n" ++
        "))}</a>;\n" ++
        "x = <a>{items.map((d) => ( // c\n" ++
        "<b>c</b>))}</a>;\n" ++
        "x = <a>{items.map((d) => (\n" ++
        "/* c */\n" ++
        "// d\n" ++
        "<b>c</b>\n" ++
        "))}</a>;\n";

    const wanted_i = "x = (\n" ++
        "    <a>\n" ++
        "        {items.map((d /* c */) => (\n" ++
        "            <b>c</b>\n" ++
        "        ))}\n" ++
        "    </a>\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a>\n" ++
        "        {items.map((d) => (\n" ++
        "            /* c */ <b>c</b>\n" ++
        "        ))}\n" ++
        "    </a>\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a>\n" ++
        "        {items.map((d) => (\n" ++
        "            // c\n" ++
        "            <b>c</b>\n" ++
        "        ))}\n" ++
        "    </a>\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a>\n" ++
        "        {items.map((d) => (\n" ++
        "            /* c */\n" ++
        "            <b>c</b>\n" ++
        "        ))}\n" ++
        "    </a>\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a>\n" ++
        "        {items.map(\n" ++
        "            (\n" ++
        "                d, // c\n" ++
        "            ) => (\n" ++
        "                <b>c</b>\n" ++
        "            ),\n" ++
        "        )}\n" ++
        "    </a>\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a>\n" ++
        "        {items.map((d) => (\n" ++
        "            /* c */\n" ++
        "            // d\n" ++
        "            <b>c</b>\n" ++
        "        ))}\n" ++
        "    </a>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "x = <a b={(d) => (/* c */\n" ++
        "<b>c</b>)} />;\n" ++
        "x = <a b={(d) => (/* c */ <b>c</b>)} />;\n" ++
        "x = <a b={(d) => (\n" ++
        "// c\n" ++
        "<b>c</b>\n" ++
        ")} />;\n" ++
        "x = <a b={(d) => (\n" ++
        "/* c */\n" ++
        "<b>c</b>\n" ++
        ")} />;\n" ++
        "x = <a b={(d) => ( // c\n" ++
        "<b>c</b>)} />;\n" ++
        "x = <a b={(d) => (\n" ++
        "/* c */\n" ++
        "// d\n" ++
        "<b>c</b>\n" ++
        ")} />;\n";

    const wanted_j = "x = <a b={(d /* c */) => <b>c</b>} />;\n" ++
        "x = <a b={(d) => /* c */ <b>c</b>} />;\n" ++
        "x = (\n" ++
        "    <a\n" ++
        "        b={(d) => (\n" ++
        "            // c\n" ++
        "            <b>c</b>\n" ++
        "        )}\n" ++
        "    />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a\n" ++
        "        b={(d) => (\n" ++
        "            /* c */\n" ++
        "            <b>c</b>\n" ++
        "        )}\n" ++
        "    />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a\n" ++
        "        b={(\n" ++
        "            d, // c\n" ++
        "        ) => <b>c</b>}\n" ++
        "    />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a\n" ++
        "        b={(d) => (\n" ++
        "            /* c */\n" ++
        "            // d\n" ++
        "            <b>c</b>\n" ++
        "        )}\n" ++
        "    />\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_j, .wanted = wanted_j });

    const source_k = "x = { a: (d) => (/* c */\n" ++
        "<b>c</b>) };\n" ++
        "x = { a: (d) => (/* c */ <b>c</b>) };\n" ++
        "x = { a: (d) => (\n" ++
        "// c\n" ++
        "<b>c</b>\n" ++
        ") };\n" ++
        "x = { a: (d) => (\n" ++
        "/* c */\n" ++
        "<b>c</b>\n" ++
        ") };\n" ++
        "x = { a: (d) => ( // c\n" ++
        "<b>c</b>) };\n" ++
        "x = { a: (d) => (\n" ++
        "/* c */\n" ++
        "// d\n" ++
        "<b>c</b>\n" ++
        ") };\n";

    const wanted_k = "x = { a: (d /* c */) => <b>c</b> };\n" ++
        "x = { a: (d) => /* c */ <b>c</b> };\n" ++
        "x = {\n" ++
        "    a: (d) => (\n" ++
        "        // c\n" ++
        "        <b>c</b>\n" ++
        "    ),\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: (d) => (\n" ++
        "        /* c */\n" ++
        "        <b>c</b>\n" ++
        "    ),\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: (\n" ++
        "        d, // c\n" ++
        "    ) => <b>c</b>,\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: (d) => (\n" ++
        "        /* c */\n" ++
        "        // d\n" ++
        "        <b>c</b>\n" ++
        "    ),\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_k, .wanted = wanted_k });

    const source_l = "x = a ? (d) => (/* c */\n" ++
        "<b>c</b>) : b;\n" ++
        "x = a ? (d) => (/* c */ <b>c</b>) : b;\n" ++
        "x = a ? (d) => (\n" ++
        "// c\n" ++
        "<b>c</b>\n" ++
        ") : b;\n" ++
        "x = a ? (d) => (\n" ++
        "/* c */\n" ++
        "<b>c</b>\n" ++
        ") : b;\n" ++
        "x = a ? (d) => ( // c\n" ++
        "<b>c</b>) : b;\n" ++
        "x = a ? (d) => (\n" ++
        "/* c */\n" ++
        "// d\n" ++
        "<b>c</b>\n" ++
        ") : b;\n";

    const wanted_l = "x = a ? (d /* c */) => <b>c</b> : b;\n" ++
        "x = a ? (d) => /* c */ <b>c</b> : b;\n" ++
        "x = a\n" ++
        "    ? (d) => (\n" ++
        "          // c\n" ++
        "          <b>c</b>\n" ++
        "      )\n" ++
        "    : b;\n" ++
        "x = a\n" ++
        "    ? (d) => (\n" ++
        "          /* c */\n" ++
        "          <b>c</b>\n" ++
        "      )\n" ++
        "    : b;\n" ++
        "x = a\n" ++
        "    ? (\n" ++
        "          d, // c\n" ++
        "      ) => <b>c</b>\n" ++
        "    : b;\n" ++
        "x = a\n" ++
        "    ? (d) => (\n" ++
        "          /* c */\n" ++
        "          // d\n" ++
        "          <b>c</b>\n" ++
        "      )\n" ++
        "    : b;\n";

    try expect_javascript(&.{ .source = source_l, .wanted = wanted_l });

    const source_m = "f(() => (/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>));\n" ++
        "f(() => (/* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>));\n" ++
        "f(() => (\n" ++
        "// c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>\n" ++
        "));\n" ++
        "f(() => (\n" ++
        "/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>\n" ++
        "));\n" ++
        "f(() => ( // c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>));\n" ++
        "f(() => (/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>), a);\n" ++
        "f(() => (/* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>), a);\n" ++
        "f(() => (\n" ++
        "// c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>\n" ++
        "), a);\n" ++
        "f(() => (\n" ++
        "/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>\n" ++
        "), a);\n";

    const wanted_m = "f(() => (\n" ++
        "    /* c */\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        "));\n" ++
        "f(() => (\n" ++
        "    /* c */ <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        "));\n" ++
        "f(() => (\n" ++
        "    // c\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        "));\n" ++
        "f(() => (\n" ++
        "    /* c */\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        "));\n" ++
        "f(() => (\n" ++
        "    // c\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        "));\n" ++
        "f(\n" ++
        "    () => (\n" ++
        "        /* c */\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        "    a,\n" ++
        ");\n" ++
        "f(\n" ++
        "    () => (\n" ++
        "        /* c */ <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        "    a,\n" ++
        ");\n" ++
        "f(\n" ++
        "    () => (\n" ++
        "        // c\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        "    a,\n" ++
        ");\n" ++
        "f(\n" ++
        "    () => (\n" ++
        "        /* c */\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        "    a,\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_m, .wanted = wanted_m });

    const source_n = "f(() => ( // c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>), a);\n" ++
        "x = <a b={() => (/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>)} />;\n" ++
        "x = <a b={() => (/* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>)} />;\n" ++
        "x = <a b={() => (\n" ++
        "// c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>\n" ++
        ")} />;\n" ++
        "x = <a b={() => (\n" ++
        "/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>\n" ++
        ")} />;\n" ++
        "x = <a b={() => ( // c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>)} />;\n" ++
        "x = [() => (/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>)];\n" ++
        "x = [() => (/* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>)];\n" ++
        "x = [() => (\n" ++
        "// c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>\n" ++
        ")];\n";

    const wanted_n = "f(\n" ++
        "    () => (\n" ++
        "        // c\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        "    a,\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a\n" ++
        "        b={() => (\n" ++
        "            /* c */\n" ++
        "            <b>\n" ++
        "                <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "                <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "                <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            </b>\n" ++
        "        )}\n" ++
        "    />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a\n" ++
        "        b={() => (\n" ++
        "            /* c */ <b>\n" ++
        "                <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "                <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "                <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            </b>\n" ++
        "        )}\n" ++
        "    />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a\n" ++
        "        b={() => (\n" ++
        "            // c\n" ++
        "            <b>\n" ++
        "                <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "                <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "                <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            </b>\n" ++
        "        )}\n" ++
        "    />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a\n" ++
        "        b={() => (\n" ++
        "            /* c */\n" ++
        "            <b>\n" ++
        "                <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "                <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "                <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            </b>\n" ++
        "        )}\n" ++
        "    />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a\n" ++
        "        b={() => (\n" ++
        "            // c\n" ++
        "            <b>\n" ++
        "                <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "                <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "                <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            </b>\n" ++
        "        )}\n" ++
        "    />\n" ++
        ");\n" ++
        "x = [\n" ++
        "    () => (\n" ++
        "        /* c */\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        "];\n" ++
        "x = [\n" ++
        "    () => (\n" ++
        "        /* c */ <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        "];\n" ++
        "x = [\n" ++
        "    () => (\n" ++
        "        // c\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_n, .wanted = wanted_n });

    const source_o = "x = [() => (\n" ++
        "/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>\n" ++
        ")];\n" ++
        "x = [() => ( // c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>)];\n" ++
        "const X = memo(() => (/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>));\n";

    const wanted_o = "x = [\n" ++
        "    () => (\n" ++
        "        /* c */\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        "];\n" ++
        "x = [\n" ++
        "    () => (\n" ++
        "        // c\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        "];\n" ++
        "const X = memo(() => (\n" ++
        "    /* c */\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        "));\n";

    try expect_javascript(&.{ .source = source_o, .wanted = wanted_o });

    const source_p = "const X = memo(() => (/* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>));\n";

    const wanted_p = "const X = memo(() => (\n" ++
        "    /* c */ <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        "));\n";

    try expect_javascript(&.{ .source = source_p, .wanted = wanted_p });

    const source_q = "const X = memo(() => (\n" ++
        "// c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>\n" ++
        "));\n";

    const wanted_q = "const X = memo(() => (\n" ++
        "    // c\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        "));\n";

    try expect_javascript(&.{ .source = source_q, .wanted = wanted_q });

    const source_r = "const X = memo(() => (\n" ++
        "/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>\n" ++
        "));\n";

    const wanted_r = "const X = memo(() => (\n" ++
        "    /* c */\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        "));\n";

    try expect_javascript(&.{ .source = source_r, .wanted = wanted_r });

    const source_s = "const X = memo(() => ( // c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>));\n" ++
        "class A { b = () => (/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>); }\n";

    const wanted_s = "const X = memo(() => (\n" ++
        "    // c\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        "));\n" ++
        "class A {\n" ++
        "    b = () => (\n" ++
        "        /* c */\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_s, .wanted = wanted_s });

    const source_t = "class A { b = () => (/* c */ <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>); }\n";

    const wanted_t = "class A {\n" ++
        "    b = () => (\n" ++
        "        /* c */ <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_t, .wanted = wanted_t });

    const source_u = "class A { b = () => (\n" ++
        "// c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>\n" ++
        "); }\n";

    const wanted_u = "class A {\n" ++
        "    b = () => (\n" ++
        "        // c\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_u, .wanted = wanted_u });

    const source_v = "class A { b = () => (\n" ++
        "/* c */\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>\n" ++
        "); }\n";

    const wanted_v = "class A {\n" ++
        "    b = () => (\n" ++
        "        /* c */\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_v, .wanted = wanted_v });

    const source_w = "class A { b = () => ( // c\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>); }\n";

    const wanted_w = "class A {\n" ++
        "    b = () => (\n" ++
        "        // c\n" ++
        "        <b>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "            <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_w, .wanted = wanted_w });
}

test "a block comment behind a dropped parenthesis trails the value before it" {
    const source_a = "f(a, (/* c */\n" ++
        "b));\n" ++
        "f(a, (// c\n" ++
        "b));\n" ++
        "f(a, /* c */\n" ++
        "b);\n" ++
        "x = a ? (/* c */\n" ++
        "b) : d;\n" ++
        "x = a ? /* c */\n" ++
        "b : d;\n" ++
        "x = a && (/* c */\n" ++
        "b);\n" ++
        "x = [a, (/* c */\n" ++
        "b)];\n" ++
        "x = { a: (/* c */\n" ++
        "b) };\n" ++
        "f((/* c */\n" ++
        "b), a);\n" ++
        "x = (/* c */\n" ++
        "b);\n";

    const wanted_a = "f(a /* c */, b);\n" ++
        "f(\n" ++
        "    a, // c\n" ++
        "    b,\n" ++
        ");\n" ++
        "f(a /* c */, b);\n" ++
        "x = a /* c */ ? b : d;\n" ++
        "x = a ? /* c */ b : d;\n" ++
        "x = a /* c */ && b;\n" ++
        "x = [a /* c */, b];\n" ++
        "x = { a /* c */: b };\n" ++
        "f(/* c */ b, a);\n" ++
        "x = /* c */ b;\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = a ? (/* c */\n" ++
        "<b>c</b>) : d;\n" ++
        "f(a, /* c */\n" ++
        "<b>c</b>);\n" ++
        "f(a, (/* c */\n" ++
        "<b>c</b>));\n";

    const wanted_b = "x = a /* c */ ? <b>c</b> : d;\n" ++
        "f(a /* c */, <b>c</b>);\n" ++
        "f(a /* c */, <b>c</b>);\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a line comment behind the mark of a default value leads the JSX element" {
    const source = "function f({ a = // c\n" ++
        "<b>c</b> }) {}\n" ++
        "x = ({ a = // c\n" ++
        "<b>c</b> }) => a;\n" ++
        "const { a = // c\n" ++
        "<b>c</b>, d } = e;\n" ++
        "x = { a, b: { c = // c\n" ++
        "<b>c</b> } } = d;\n" ++
        "function f([a = // c\n" ++
        "<b>c</b>]) {}\n" ++
        "function f(a = /* c */\n" ++
        "<b>c</b>) {}\n" ++
        "function f(a =\n" ++
        "/* c */\n" ++
        "<b>c</b>) {}\n";

    const wanted = "function f({\n" ++
        "    a = (\n" ++
        "        // c\n" ++
        "        <b>c</b>\n" ++
        "    ),\n" ++
        "}) {}\n" ++
        "x = ({\n" ++
        "    a = (\n" ++
        "        // c\n" ++
        "        <b>c</b>\n" ++
        "    ),\n" ++
        "}) => a;\n" ++
        "const {\n" ++
        "    a = (\n" ++
        "        // c\n" ++
        "        <b>c</b>\n" ++
        "    ),\n" ++
        "    d,\n" ++
        "} = e;\n" ++
        "x = {\n" ++
        "    a,\n" ++
        "    b: {\n" ++
        "        c = (\n" ++
        "            // c\n" ++
        "            <b>c</b>\n" ++
        "        ),\n" ++
        "    },\n" ++
        "} = d;\n" ++
        "function f([\n" ++
        "    a = (\n" ++
        "        // c\n" ++
        "        <b>c</b>\n" ++
        "    ),\n" ++
        "]) {}\n" ++
        "function f(a /* c */ = <b>c</b>) {}\n" ++
        "function f(\n" ++
        "    /* c */\n" ++
        "    a = <b>c</b>,\n" ++
        ") {}\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a template that spans lines breaks the line behind a comment and element text does not" {
    const source_a = "x = /* c */\n" ++
        "`a ${b}\n" ++
        "c`;\n" ++
        "x = /* c */\n" ++
        "`a\n" ++
        "${b} c`;\n" ++
        "f(/* c */\n" ++
        "`a ${b}\n" ++
        "c`);\n" ++
        "x = [/* c */\n" ++
        "`a ${b}\n" ++
        "c`];\n" ++
        "f(/* c */\n" ++
        "`a\n" ++
        "${b} c`);\n" ++
        "f(/* c */\n" ++
        "`a\n" ++
        "c`);\n" ++
        "f(/* c */\n" ++
        "a);\n" ++
        "f(/* c */\n" ++
        "[a, b, \"a\\\n" ++
        "c\"]);\n";

    const wanted_a = "x =\n" ++
        "    /* c */\n" ++
        "    `a ${b}\n" ++
        "c`;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    `a\n" ++
        "${b} c`;\n" ++
        "f(\n" ++
        "    /* c */\n" ++
        "    `a ${b}\n" ++
        "c`,\n" ++
        ");\n" ++
        "x = [\n" ++
        "    /* c */\n" ++
        "    `a ${b}\n" ++
        "c`,\n" ++
        "];\n" ++
        "f(\n" ++
        "    /* c */\n" ++
        "    `a\n" ++
        "${b} c`,\n" ++
        ");\n" ++
        "f(\n" ++
        "    /* c */\n" ++
        "    `a\n" ++
        "c`,\n" ++
        ");\n" ++
        "f(/* c */ a);\n" ++
        "f(\n" ++
        "    /* c */\n" ++
        "    [\n" ++
        "        a,\n" ++
        "        b,\n" ++
        "        \"a\\\n" ++
        "c\",\n" ++
        "    ],\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = /* c */\n" ++
        "<b>\n" ++
        "a\n" ++
        "</b>;\n" ++
        "x = /* c */\n" ++
        "<b>\n" ++
        "a {b}\n" ++
        "c\n" ++
        "</b>;\n" ++
        "x = /* c */\n" ++
        "<b>\n" ++
        "a $\n" ++
        "{b}\n" ++
        "c\n" ++
        "</b>;\n" ++
        "x = /* c */\n" ++
        "<b>\"a\n" ++
        "b\"</b>;\n" ++
        "f(/* c */\n" ++
        "<b>\n" ++
        "a\n" ++
        "</b>);\n";

    const wanted_b = "x = /* c */ <b>a</b>;\n" ++
        "x = /* c */ <b>a {b}c</b>;\n" ++
        "x = /* c */ <b>a ${b}c</b>;\n" ++
        "x = /* c */ <b>\"a b\"</b>;\n" ++
        "f(/* c */ <b>a</b>);\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a comment stays outside the parentheses that a JSX element needs for its suffix" {
    const source = "x = /* c */ (<div />) < 5;\n" ++
        "x = (/* c */ <div />) < 5;\n" ++
        "x = /* c */ (<div />).props;\n" ++
        "x = (/* c */ <div />).props;\n" ++
        "x = (\n" ++
        "/* c */\n" ++
        "<div />).props;\n" ++
        "x = (\n" ++
        "// c\n" ++
        "<div />).props;\n" ++
        "x = (/* c */ <div />)();\n" ++
        "x = a && (/* c */ <div />).props;\n" ++
        "x = a ? (/* c */ <div />).props : b;\n" ++
        "f(/* c */ (<div />).props);\n" ++
        "x = { a: /* c */ (<div />).props };\n" ++
        "function f() { return /* c */ (<div />).props; }\n" ++
        "x = () => /* c */ (<div />).props;\n" ++
        "x = /* c */ (<b>\n" ++
        "<c /><d />\n" ++
        "</b>).props;\n" ++
        "x =\n" ++
        "/* c */\n" ++
        "<div />.props;\n" ++
        "const x =\n" ++
        "/* c */\n" ++
        "<div />.props;\n" ++
        "x =\n" ++
        "/* c */\n" ++
        "a.props;\n" ++
        "x = () =>\n" ++
        "/* c */\n" ++
        "<div />.props;\n" ++
        "function f() { return (\n" ++
        "/* c */\n" ++
        "<div />.props); }\n" ++
        "x =\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        "<div />.props;\n" ++
        "x = [/* c */ <div />.props];\n" ++
        "f(/* c */ <div />.props);\n" ++
        "x = { a: /* c */ <div />.props };\n" ++
        "x = () => /* c */ <div />.props;\n" ++
        "x = <a>{/* c */ <div />.props}</a>;\n" ++
        "x = <a>{\n" ++
        "// c\n" ++
        "<div />.props}</a>;\n" ++
        "x = a || /* c */ <div />.props;\n" ++
        "x = a ||\n" ++
        "// c\n" ++
        "<div />.props;\n" ++
        "/* c */\n" ++
        "<div />.props;\n" ++
        "// c\n" ++
        "<div />.props;\n" ++
        "x = <div /> /* c */.props;\n" ++
        "x = new (/* c */ <div />)();\n" ++
        "x = new (/* c */ <div />).props();\n" ++
        "x = new /* c */ (<div />)();\n" ++
        "x = new (\n" ++
        "// c\n" ++
        "<div />)();\n" ++
        "x = new (/* c */ <div />);\n" ++
        "x = typeof (/* c */ <div />).props;\n";

    const wanted = "x = /* c */ (<div />) < 5;\n" ++
        "x = /* c */ (<div />) < 5;\n" ++
        "x = /* c */ (<div />).props;\n" ++
        "x = /* c */ (<div />).props;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    (<div />).props;\n" ++
        "x =\n" ++
        "    // c\n" ++
        "    (<div />).props;\n" ++
        "x = /* c */ (<div />)();\n" ++
        "x = a && /* c */ (<div />).props;\n" ++
        "x = a ? /* c */ (<div />).props : b;\n" ++
        "f(/* c */ (<div />).props);\n" ++
        "x = { a: /* c */ (<div />).props };\n" ++
        "function f() {\n" ++
        "    return /* c */ (<div />).props;\n" ++
        "}\n" ++
        "x = () => /* c */ (<div />).props;\n" ++
        "x = /* c */ (\n" ++
        "    <b>\n" ++
        "        <c />\n" ++
        "        <d />\n" ++
        "    </b>\n" ++
        ").props;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    (<div />).props;\n" ++
        "const x =\n" ++
        "    /* c */\n" ++
        "    (<div />).props;\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    a.props;\n" ++
        "x = () =>\n" ++
        "    /* c */\n" ++
        "    (<div />).props;\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        /* c */\n" ++
        "        (<div />).props\n" ++
        "    );\n" ++
        "}\n" ++
        "x =\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "    (<div />).props;\n" ++
        "x = [/* c */ (<div />).props];\n" ++
        "f(/* c */ (<div />).props);\n" ++
        "x = { a: /* c */ (<div />).props };\n" ++
        "x = () => /* c */ (<div />).props;\n" ++
        "x = <a>{/* c */ (<div />).props}</a>;\n" ++
        "x = (\n" ++
        "    <a>\n" ++
        "        {\n" ++
        "            // c\n" ++
        "            (<div />).props\n" ++
        "        }\n" ++
        "    </a>\n" ++
        ");\n" ++
        "x = a || /* c */ (<div />).props;\n" ++
        "x =\n" ++
        "    a ||\n" ++
        "    // c\n" ++
        "    (<div />).props;\n" ++
        "/* c */\n" ++
        "(<div />).props;\n" ++
        "// c\n" ++
        "(<div />).props;\n" ++
        "x = (<div /> /* c */).props;\n" ++
        "x = new (/* c */ <div />)();\n" ++
        "x = new /* c */ (<div />).props();\n" ++
        "x = new (/* c */ <div />)();\n" ++
        "x = new (\n" ++
        "    // c\n" ++
        "    <div />\n" ++
        ")();\n" ++
        "x = new (/* c */ <div />)();\n" ++
        "x = typeof (/* c */ (<div />).props);\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a blank line between a comment and a JSX element is kept" {
    const source_a = "x = (\n" ++
        "\n" ++
        "// c\n" ++
        "\n" ++
        "<b />\n" ++
        "\n" ++
        ");\n" ++
        "x = (\n" ++
        "/* c */\n" ++
        "\n" ++
        "<b />\n" ++
        ");\n" ++
        "x = (\n" ++
        "/* c */\n" ++
        "\n" ++
        "/* d */\n" ++
        "\n" ++
        "<b />\n" ++
        ");\n" ++
        "x = () => (\n" ++
        "// c\n" ++
        "\n" ++
        "<b><c /><d /></b>\n" ++
        ");\n" ++
        "x = items.map((d) => (\n" ++
        "// c\n" ++
        "\n" ++
        "\n" ++
        "// d\n" ++
        "\n" ++
        "<b>{d}</b>\n" ++
        "));\n" ++
        "function f() {\n" ++
        "return (\n" ++
        "// c\n" ++
        "\n" ++
        "<b>{d}</b>\n" ++
        ");\n" ++
        "}\n" ++
        "function f() {\n" ++
        "return (\n" ++
        "/* c */\n" ++
        "\n" ++
        "<b>{d}</b>\n" ++
        ");\n" ++
        "}\n" ++
        "x = { a: (\n" ++
        "// c\n" ++
        "\n" ++
        "<b>{d}</b>\n" ++
        ") };\n" ++
        "x = [\n" ++
        "// c\n" ++
        "\n" ++
        "<b>{d}</b>\n" ++
        "];\n" ++
        "x = a && (\n" ++
        "// c\n" ++
        "\n" ++
        "<b>{d}</b>\n" ++
        ");\n" ++
        "x = <a>{b && (\n" ++
        "// c\n" ++
        "\n" ++
        "<b>{d}</b>\n" ++
        ")}</a>;\n" ++
        "x = a ? (\n" ++
        "// c\n" ++
        "\n" ++
        "<b>{d}</b>\n" ++
        ") : (\n" ++
        "/* c */\n" ++
        "\n" ++
        "<b>{d}</b>\n" ++
        ");\n";

    const wanted_a = "x = (\n" ++
        "    // c\n" ++
        "\n" ++
        "    <b />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    /* c */\n" ++
        "\n" ++
        "    <b />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    /* c */\n" ++
        "\n" ++
        "    /* d */\n" ++
        "\n" ++
        "    <b />\n" ++
        ");\n" ++
        "x = () => (\n" ++
        "    // c\n" ++
        "\n" ++
        "    <b>\n" ++
        "        <c />\n" ++
        "        <d />\n" ++
        "    </b>\n" ++
        ");\n" ++
        "x = items.map((d) => (\n" ++
        "    // c\n" ++
        "\n" ++
        "    // d\n" ++
        "\n" ++
        "    <b>{d}</b>\n" ++
        "));\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        // c\n" ++
        "\n" ++
        "        <b>{d}</b>\n" ++
        "    );\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        /* c */\n" ++
        "\n" ++
        "        <b>{d}</b>\n" ++
        "    );\n" ++
        "}\n" ++
        "x = {\n" ++
        "    a: (\n" ++
        "        // c\n" ++
        "\n" ++
        "        <b>{d}</b>\n" ++
        "    ),\n" ++
        "};\n" ++
        "x = [\n" ++
        "    // c\n" ++
        "\n" ++
        "    <b>{d}</b>,\n" ++
        "];\n" ++
        "x = a && (\n" ++
        "    // c\n" ++
        "\n" ++
        "    <b>{d}</b>\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a>\n" ++
        "        {b && (\n" ++
        "            // c\n" ++
        "\n" ++
        "            <b>{d}</b>\n" ++
        "        )}\n" ++
        "    </a>\n" ++
        ");\n" ++
        "x = a ? (\n" ++
        "    // c\n" ++
        "\n" ++
        "    <b>{d}</b>\n" ++
        ") : (\n" ++
        "    /* c */\n" ++
        "\n" ++
        "    <b>{d}</b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "export default (\n" ++
        "// c\n" ++
        "\n" ++
        "<b>{d}</b>\n" ++
        ");\n" ++
        "x = () => (\n" ++
        "/* c */ /* d */\n" ++
        "\n" ++
        "<b><c /><d /></b>\n" ++
        ");\n";

    const wanted_b = "export default (\n" ++
        "    // c\n" ++
        "\n" ++
        "    <b>{d}</b>\n" ++
        ");\n" ++
        "x = () => (\n" ++
        "    /* c */ /* d */\n" ++
        "\n" ++
        "    <b>\n" ++
        "        <c />\n" ++
        "        <d />\n" ++
        "    </b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });
}

test "comments in front of the elements of a component stay in place" {
    const source_a = "function A() {\n" ++
        "return (\n" ++
        "    <div>\n" ++
        "        {/* comment */}\n" ++
        "        {a && (\n" ++
        "            // comment\n" ++
        "            <b />\n" ++
        "        )}\n" ++
        "        {a ? (\n" ++
        "            // comment\n" ++
        "            <b />\n" ++
        "        ) : (\n" ++
        "            /* comment */\n" ++
        "            <c />\n" ++
        "        )}\n" ++
        "        {list.map((item) => (\n" ++
        "            // eslint-disable-next-line\n" ++
        "            <li key={item}>{item}</li>\n" ++
        "        ))}\n" ++
        "        {list.map((item) => {\n" ++
        "            // comment\n" ++
        "            return <li key={item} />;\n" ++
        "        })}\n" ++
        "    </div>\n" ++
        ");\n" ++
        "}\n";

    const wanted_a = "function A() {\n" ++
        "    return (\n" ++
        "        <div>\n" ++
        "            {/* comment */}\n" ++
        "            {a && (\n" ++
        "                // comment\n" ++
        "                <b />\n" ++
        "            )}\n" ++
        "            {a ? (\n" ++
        "                // comment\n" ++
        "                <b />\n" ++
        "            ) : (\n" ++
        "                /* comment */\n" ++
        "                <c />\n" ++
        "            )}\n" ++
        "            {list.map((item) => (\n" ++
        "                // eslint-disable-next-line\n" ++
        "                <li key={item}>{item}</li>\n" ++
        "            ))}\n" ++
        "            {list.map((item) => {\n" ++
        "                // comment\n" ++
        "                return <li key={item} />;\n" ++
        "            })}\n" ++
        "        </div>\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "const x = useMemo(() => (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        "), []);\n" ++
        "const y = useMemo(\n" ++
        "    () => (\n" ++
        "        /* c */\n" ++
        "        <b />\n" ++
        "    ),\n" ++
        "    [a, b],\n" ++
        ");\n";

    const wanted_b = "const x = useMemo(\n" ++
        "    () => (\n" ++
        "        // c\n" ++
        "        <b />\n" ++
        "    ),\n" ++
        "    [],\n" ++
        ");\n" ++
        "const y = useMemo(\n" ++
        "    () => (\n" ++
        "        /* c */\n" ++
        "        <b />\n" ++
        "    ),\n" ++
        "    [a, b],\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "<A\n" ++
        "    render={() => (\n" ++
        "        // c\n" ++
        "        <b />\n" ++
        "    )}\n" ++
        "    icon={\n" ++
        "        // c\n" ++
        "        <Icon />\n" ++
        "    }\n" ++
        "    other={/* c */ <Icon />}\n" ++
        "    last={a ? /* c */ <b /> : <d />}\n" ++
        "/>;\n";

    try expect_javascript(&.{ .source = source_c, .wanted = source_c });

    const source_d = "const x = (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n" ++
        "const y = (\n" ++
        "    /* c */\n" ++
        "    <b />\n" ++
        ");\n" ++
        "let z = (\n" ++
        "    // c\n" ++
        "    <b>\n" ++
        "        <c />\n" ++
        "        <d />\n" ++
        "    </b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_d, .wanted = source_d });

    const source_e = "const x = {\n" ++
        "    icon: (\n" ++
        "        // c\n" ++
        "        <Icon />\n" ++
        "    ),\n" ++
        "    other: /* c */ <Icon />,\n" ++
        "    last: (\n" ++
        "        /* c */\n" ++
        "        <Icon />\n" ++
        "    ),\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_e, .wanted = source_e });

    const source_f = "const x = [\n" ++
        "    // c\n" ++
        "    <Icon />,\n" ++
        "    /* c */ <Icon />,\n" ++
        "    /* c */\n" ++
        "    <Icon />,\n" ++
        "    <Icon />, // c\n" ++
        "    <Icon />,\n" ++
        "    // d\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_f, .wanted = source_f });

    const source_g = "const x = a ? (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ") : b ? (\n" ++
        "    // d\n" ++
        "    <c />\n" ++
        ") : (\n" ++
        "    // e\n" ++
        "    <d />\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_g, .wanted = source_g });

    const source_h = "const x = a ? (\n" ++
        "    <b />\n" ++
        ") : b ? (\n" ++
        "    // d\n" ++
        "    <c />\n" ++
        ") : null;\n";

    try expect_javascript(&.{ .source = source_h, .wanted = source_h });

    const source_i = "const x = a && b && (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n" ++
        "const y = a && (\n" ++
        "    /* c */\n" ++
        "    <b />\n" ++
        ");\n" ++
        "const z = a || /* c */ <b />;\n" ++
        "export default function A() {\n" ++
        "    return (\n" ++
        "        // c\n" ++
        "        <b />\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_i, .wanted = source_i });

    const source_j = "export default (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n" ++
        "render(\n" ++
        "    // c\n" ++
        "    <b />,\n" ++
        "    document.body,\n" ++
        ");\n" ++
        "render(/* c */ <b />, document.body);\n" ++
        "render(\n" ++
        "    <b>\n" ++
        "        <c />\n" ++
        "        <d />\n" ++
        "    </b>, // c\n" ++
        "    document.body,\n" ++
        ");\n" ++
        "const x = () => (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n" ++
        "const y = async () => (\n" ++
        "    /* c */ <b>\n" ++
        "        <c />\n" ++
        "        <d />\n" ++
        "    </b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_j, .wanted = source_j });

    const source_k = "const x = (a) => (b) => (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n" ++
        "class A {\n" ++
        "    x = (\n" ++
        "        // c\n" ++
        "        <b />\n" ++
        "    );\n" ++
        "    y = () => (\n" ++
        "        // c\n" ++
        "        <b />\n" ++
        "    );\n" ++
        "    render() {\n" ++
        "        return (\n" ++
        "            /* c */\n" ++
        "            <b />\n" ++
        "        );\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_k, .wanted = source_k });

    const source_l = "const x = (\n" ++
        "    <A>\n" ++
        "        {(a) => (\n" ++
        "            // c\n" ++
        "            <b />\n" ++
        "        )}\n" ++
        "    </A>\n" ++
        ");\n" ++
        "function A({\n" ++
        "    icon = (\n" ++
        "        // c\n" ++
        "        <Icon />\n" ++
        "    ),\n" ++
        "}) {}\n";

    try expect_javascript(&.{ .source = source_l, .wanted = source_l });

    const source_m = "const x = cond(a) && (\n" ++
        "    // eslint-disable-next-line\n" ++
        "    <b onClick={() => a()} className=\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" " ++
        "id=\"bbbbbbbbbbbbbbbbbbbb\" />\n" ++
        ");\n";

    const wanted_m = "const x = cond(a) && (\n" ++
        "    // eslint-disable-next-line\n" ++
        "    <b\n" ++
        "        onClick={() => a()}\n" ++
        "        className=\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n" ++
        "        id=\"bbbbbbbbbbbbbbbbbbbb\"\n" ++
        "    />\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_m, .wanted = wanted_m });

    const source_n = "const x = (\n" ++
        "    // c\n" ++
        "\n" ++
        "    <b />\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_n, .wanted = source_n });

    const source_o = "const x = (\n" ++
        "\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "\n" ++
        "    // e\n" ++
        "    <b />\n" ++
        ");\n";

    const wanted_o = "const x = (\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "\n" ++
        "    // e\n" ++
        "    <b />\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_o, .wanted = wanted_o });

    const source_p = "const x = a ? (\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "    <b />\n" ++
        ") : (\n" ++
        "    // e\n" ++
        "\n" ++
        "    // f\n" ++
        "    <c />\n" ++
        ");\n" ++
        "throw (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n" ++
        "x ??= (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n" ++
        "f({ a: (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        "), b: 1 });\n" ++
        "new A(\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n" ++
        "x = [...(\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ")];\n";

    const wanted_p = "const x = a ? (\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "    <b />\n" ++
        ") : (\n" ++
        "    // e\n" ++
        "\n" ++
        "    // f\n" ++
        "    <c />\n" ++
        ");\n" ++
        "throw (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n" ++
        "x ??= (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n" ++
        "f({\n" ++
        "    a: (\n" ++
        "        // c\n" ++
        "        <b />\n" ++
        "    ),\n" ++
        "    b: 1,\n" ++
        "});\n" ++
        "new A(\n" ++
        "    // c\n" ++
        "    <b />,\n" ++
        ");\n" ++
        "x = [\n" ++
        "    ...(\n" ++
        "        // c\n" ++
        "        <b />\n" ++
        "    ),\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_p, .wanted = wanted_p });
}

test "a comment in the last hole of an array keeps the comma of the hole" {
    const source_a = "x = [a, ,];\n" ++
        "x = [a, /* c */,];\n" ++
        "x = [,];\n" ++
        "x = [/* c */,];\n" ++
        "x = [, /* c */,];\n" ++
        "x = [a, // c\n" ++
        ",];\n" ++
        "x = [, // c\n" ++
        ",];\n" ++
        "x = [// c\n" ++
        ",];\n" ++
        "x = [a, , /* c */,];\n" ++
        "x = [a, , // c\n" ++
        ",];\n" ++
        "x = [a, /* c */, /* d */,];\n" ++
        "x = [a, ,/* c */];\n" ++
        "x = [a, , // c\n" ++
        "];\n" ++
        "x = [a, /* c */ /* d */,];\n" ++
        "x = [a /* c */, ,];\n" ++
        "x = [\n" ++
        "/* c */\n" ++
        ",];\n" ++
        "x = [a,\n" ++
        "/* c */\n" ++
        ",];\n" ++
        "x = [a,\n" ++
        "// c\n" ++
        ",];\n" ++
        "const [a, // c\n" ++
        ",] = d;\n" ++
        "const [\n" ++
        "// c\n" ++
        ",] = d;\n" ++
        "[a, /* c */,] = d;\n" ++
        "f([a, /* c */,]);\n" ++
        "function f([a, /* c */,]) {}\n";

    const wanted_a = "x = [a, ,];\n" ++
        "x = [a, /* c */ ,];\n" ++
        "x = [,];\n" ++
        "x = [/* c */ ,];\n" ++
        "x = [, /* c */ ,];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    ,\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [a, , /* c */ ,];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [a, /* c */ , /* d */ ,];\n" ++
        "x = [a, /* c */ ,];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [a, /* c */ /* d */ ,];\n" ++
        "x = [a /* c */, ,];\n" ++
        "x = [\n" ++
        "    ,\n" ++
        "    /* c */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    /* c */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    // c\n" ++
        "];\n" ++
        "const [\n" ++
        "    a,\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "] = d;\n" ++
        "const [\n" ++
        "    ,\n" ++
        "    // c\n" ++
        "] = d;\n" ++
        "[a, /* c */ ,] = d;\n" ++
        "f([a, /* c */ ,]);\n" ++
        "function f([a, /* c */ ,]) {}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = [a, /* c */\n" ++
        ",];\n" ++
        "x = [a, , /* c */\n" ++
        "];\n" ++
        "x = [a, , // c\n" ++
        "// d\n" ++
        "];\n" ++
        "x = [a, ,\n" ++
        "// c\n" ++
        "];\n" ++
        "x = [a, // c\n" ++
        "// d\n" ++
        ",];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    /* c */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a, /* c */\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    /* c */ ,\n" ++
        "];\n" ++
        "x = [a, // c\n" ++
        ", // d\n" ++
        "];\n" ++
        "x = [a, /* c */, // d\n" ++
        "];\n" ++
        "x = [, // c\n" ++
        "];\n" ++
        "x = [ // c\n" ++
        ", ];\n" ++
        "x = [\n" ++
        "    , /* c */\n" ++
        "];\n";

    const wanted_b = "x = [a, /* c */ ,];\n" ++
        "x = [a, /* c */ ,];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "    // d\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    // c\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "    // d\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    /* c */\n" ++
        "];\n" ++
        "x = [a, /* c */ ,];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    /* c */\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    /* c */ // d\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [/* c */ ,];\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });
}

test "comments beside the holes of an array stay in order" {
    const source_a = "const [a, /* c */, b] = d;\n" ++
        "x = [a, /* c */, b];\n" ++
        "[a, /* c */, b] = d;\n";

    const wanted_a = "const [a, /* c */ , b] = d;\n" ++
        "x = [a, /* c */ , b];\n" ++
        "[a, /* c */ , b] = d;\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "const [/* c */, b] = d;\n" ++
        "x = [/* c */, b];\n";

    const wanted_b = "const [/* c */ , b] = d;\n" ++
        "x = [/* c */ , b];\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "const [, /* c */, b] = d;\n" ++
        "x = [, /* c */, b];\n" ++
        "const [a, /* c */] = d;\n" ++
        "x = [a, /* c */];\n";

    const wanted_c = "const [, /* c */ , b] = d;\n" ++
        "x = [, /* c */ , b];\n" ++
        "const [a /* c */] = d;\n" ++
        "x = [a /* c */];\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "const [a, /* c */,] = d;\n" ++
        "function f([a, /* c */, b]) {}\n";

    const wanted_d = "const [a, /* c */ ,] = d;\n" ++
        "function f([a, /* c */ , b]) {}\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "const [a, , /* c */ b] = d;\n" ++
        "x = [a, , /* c */ b];\n";

    const wanted_e = "const [a, /* c */ , b] = d;\n" ++
        "x = [a, /* c */ , b];\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "const [a /* c */, , b] = d;\n";

    try expect_javascript(&.{ .source = source_f, .wanted = source_f });

    const source_g = "const [a, /* c */, /* d */, b] = e;\n";
    const wanted_g = "const [a, /* c */ , /* d */ , b] = e;\n";

    try expect_javascript(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "const [a, /* c */, , b] = e;\n" ++
        "x = [a, /* c */, , b];\n" ++
        "x = [a, /* c */, /* d */, b];\n" ++
        "const [part1, /* part2 */, part3, part4, part5] = " ++
        "userAgent.split(/[()]/).map(Boolean).map((a) => a.trim());\n";

    const wanted_h = "const [a, /* c */ , , b] = e;\n" ++
        "x = [a, /* c */ , , b];\n" ++
        "x = [a, /* c */ , /* d */ , b];\n" ++
        "const [part1, /* part2 */ , part3, part4, part5] = userAgent\n" ++
        "    .split(/[()]/)\n" ++
        "    .map(Boolean)\n" ++
        "    .map((a) => a.trim());\n";

    try expect_javascript(&.{ .source = source_h, .wanted = wanted_h });

    const source_i = "x = [a,\n" ++
        "/* c */\n" ++
        ", b];\n" ++
        "x = [\n" ++
        "a,\n" ++
        "/* c */ ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "/* c */ ,\n" ++
        "];\n" ++
        "x = [a, // c\n" ++
        "/* d */ ,];\n" ++
        "x = [a,\n" ++
        "// c\n" ++
        "/* d */ , b];\n" ++
        "x = [a, /* c */, /* d */ // e\n" ++
        "];\n" ++
        "x = [a, /* c */, // d\n" ++
        "// e\n" ++
        "];\n" ++
        "x = [a, /* c */,\n" ++
        "/* d */\n" ++
        "];\n" ++
        "x = [a, /* c */,\n" ++
        "];\n" ++
        "x = [\n" ++
        "a, /* c */,\n" ++
        "];\n" ++
        "const [a, /* c */, // d\n" ++
        "] = x;\n" ++
        "x = [/* c */, // d\n" ++
        "];\n" ++
        "x = [/* c */ // d\n" ++
        ", ];\n";

    const wanted_i = "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    /* c */\n" ++
        "    b,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    /* c */\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    /* c */\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "    /* d */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    // c\n" ++
        "    /* d */ b,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    /* c */ /* d */ // e\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    /* c */ // d\n" ++
        "    ,\n" ++
        "    // e\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    /* c */\n" ++
        "    ,\n" ++
        "    /* d */\n" ++
        "];\n" ++
        "x = [a, /* c */ ,];\n" ++
        "x = [a, /* c */ ,];\n" ++
        "const [\n" ++
        "    a,\n" ++
        "    /* c */ // d\n" ++
        "    ,\n" ++
        "] = x;\n" ++
        "x = [\n" ++
        "    /* c */ // d\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    /* c */ // d\n" ++
        "    ,\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "x = [a,\n" ++
        "/* c */ ,];\n" ++
        "x = [a,\n" ++
        "/* c */\n" ++
        ",\n" ++
        "];\n" ++
        "x = [a,\n" ++
        "/* c */ ,\n" ++
        "];\n" ++
        "x = [a,\n" ++
        "/* c */ , ,];\n" ++
        "x = [a,\n" ++
        "/* c */\n" ++
        ", ,];\n" ++
        "x = [a,\n" ++
        "// c\n" ++
        ",\n" ++
        "];\n" ++
        "x = [a,\n" ++
        "/* c */ , /* d */\n" ++
        "];\n" ++
        "x = [a, ,\n" ++
        "/* c */\n" ++
        "];\n" ++
        "x = [a, ,\n" ++
        "/* c */ ];\n" ++
        "x = [a, ,\n" ++
        "/* c */ /* d */ ];\n" ++
        "x = [a, // c\n" ++
        "/* d */\n" ++
        ",];\n" ++
        "x = [a, // c\n" ++
        "\n" ++
        "// d\n" ++
        ",];\n" ++
        "x = [a, ,\n" ++
        "\n" ++
        "// d\n" ++
        "];\n" ++
        "x = [a, /* c */ /* d */, /* e */ // f\n" ++
        "];\n" ++
        "x = [a, /* c */, /* d */\n" ++
        "];\n" ++
        "x = [a, /* c */, /* d */ ];\n" ++
        "x = [a, , , // e\n" ++
        "];\n" ++
        "x = [a, , , /* e */\n" ++
        "];\n" ++
        "x = [a, , , /* e */ ];\n" ++
        "x = [a, , /* d */, /* e */ ];\n" ++
        "const [, , // c\n" ++
        "] = d;\n" ++
        "const [\n" ++
        "    // c\n" ++
        "    , // d\n" ++
        "] = e;\n" ++
        "x = [\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    ,\n" ++
        "    // c\n" ++
        "];\n" ++
        "x = [{ a }, /* c */,];\n" ++
        "x = [{ a: 1 }, /* c */,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a, /* c\n" ++
        "\n" ++
        "    */,\n" ++
        "];\n";

    const wanted_j = "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    /* c */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    /* c */\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    /* c */\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [a, , /* c */ ,];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    /* c */\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [a, /* c */ /* d */ ,];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    /* c */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    /* c */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    /* c */ /* d */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "    /* d */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    // c\n" ++
        "\n" ++
        "    ,\n" ++
        "\n" ++
        "    // d\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "\n" ++
        "    // d\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    /* c */ /* d */ /* e */ // f\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [a, /* c */ /* d */ ,];\n" ++
        "x = [a, /* c */ /* d */ ,];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    // e\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [a, , /* e */ ,];\n" ++
        "x = [a, , /* e */ ,];\n" ++
        "x = [a, , /* d */ /* e */ ,];\n" ++
        "const [\n" ++
        "    ,\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "] = d;\n" ++
        "const [\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "    ,\n" ++
        "] = e;\n" ++
        "x = [\n" ++
        "    // c\n" ++
        "    ,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    ,\n" ++
        "    // c\n" ++
        "];\n" ++
        "x = [{ a }, /* c */ ,];\n" ++
        "x = [{ a: 1 }, /* c */ ,];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    /* c\n" ++
        "\n" ++
        "    */\n" ++
        "    ,\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_j, .wanted = wanted_j });
}

test "a comment in front of the comma of a hole goes to the next element" {
    const source_a = "x = [\n" ++
        "/* 0 */,\n" ++
        "/* 1 */\n" ++
        "/***/ ((a, b) => {\n" ++
        "c();\n" ++
        "})];\n";

    const wanted_a = "x = [\n" ++
        "    ,\n" ++
        "    /* 0 */ /* 1 */\n" ++
        "    /***/ (a, b) => {\n" ++
        "        c();\n" ++
        "    },\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = [\n" ++
        "/* 0 */\n" ++
        ",\n" ++
        "/* 1 */ a, b];\n" ++
        "x = [\n" ++
        "/* 0 */,\n" ++
        "/* 1 */\n" ++
        "/***/ ((module) => {\n" ++
        "c();\n" ++
        "}),\n" ++
        "/* 2 */\n" ++
        "/***/ ((module) => {\n" ++
        "c();\n" ++
        "})];\n" ++
        "x = [\n" ++
        "/* 0 */\n" ++
        "/***/ function(module, exports) {\n" ++
        "\n" ++
        "module.exports = 1;\n" ++
        "\n" ++
        "/***/ },\n" ++
        "/* 1 */,\n" ++
        "/* 2 */\n" ++
        "/***/ function(module, exports) {\n" ++
        "\n" ++
        "module.exports = 1;\n" ++
        "\n" ++
        "/***/ },\n" ++
        "];\n" ++
        "x = [\n" ++
        "/* 1 */,\n" ++
        "/* 2 */\n" ++
        "/***/ {\n" ++
        "a: 1 },\n" ++
        "/* 3 */,\n" ++
        "/* 4 */\n" ++
        "/***/ {\n" ++
        "a: 1 },\n" ++
        "];\n";

    const wanted_b = "x = [\n" ++
        "    ,\n" ++
        "    /* 0 */\n" ++
        "    /* 1 */ a,\n" ++
        "    b,\n" ++
        "];\n" ++
        "x = [\n" ++
        "    ,\n" ++
        "    /* 0 */ /* 1 */\n" ++
        "    /***/ (module) => {\n" ++
        "        c();\n" ++
        "    },\n" ++
        "    /* 2 */\n" ++
        "    /***/ (module) => {\n" ++
        "        c();\n" ++
        "    },\n" ++
        "];\n" ++
        "x = [\n" ++
        "    /* 0 */\n" ++
        "    /***/ function (module, exports) {\n" ++
        "        module.exports = 1;\n" ++
        "\n" ++
        "        /***/\n" ++
        "    },\n" ++
        "    ,\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /***/ function (module, exports) {\n" ++
        "        module.exports = 1;\n" ++
        "\n" ++
        "        /***/\n" ++
        "    },\n" ++
        "];\n" ++
        "x = [\n" ++
        "    ,\n" ++
        "    /* 1 */ /* 2 */\n" ++
        "    /***/ {\n" ++
        "        a: 1,\n" ++
        "    },\n" ++
        "    ,\n" ++
        "    /* 3 */ /* 4 */\n" ++
        "    /***/ {\n" ++
        "        a: 1,\n" ++
        "    },\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "x = [\n" ++
        "// 1\n" ++
        ",\n" ++
        "// 2\n" ++
        "/***/ (function(module, exports) {\n" ++
        "\n" ++
        "module.exports = 1;\n" ++
        "\n" ++
        "/***/ }),\n" ++
        "];\n" ++
        "x = [\n" ++
        "a,\n" ++
        "/* 1 */\n" ++
        ",\n" ++
        "/* 2 */\n" ++
        ",\n" ++
        "/* 3 */\n" ++
        "];\n" ++
        "x = [\n" ++
        "/* 0 */,\n" ++
        "/* 1 */\n" ++
        "];\n" ++
        "x = [ /* a */ /* b */ ];\n" ++
        "x = [\n" ++
        "/* a */ /* b */ ];\n";

    const wanted_c = "x = [\n" ++
        "    ,\n" ++
        "    // 1\n" ++
        "    // 2\n" ++
        "    /***/ function (module, exports) {\n" ++
        "        module.exports = 1;\n" ++
        "\n" ++
        "        /***/\n" ++
        "    },\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    ,\n" ++
        "    /* 1 */\n" ++
        "    /* 2 */\n" ++
        "    ,\n" ++
        "    /* 3 */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    /* 0 */\n" ++
        "    ,\n" ++
        "    /* 1 */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });
}

test "comments alone between brackets stand on a line each" {
    const source_a = "class A { /* a */ /* b */ }\n";

    const wanted_a = "class A {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class A {\n" ++
        "/* a */ /* b */\n" ++
        "}\n" ++
        "function f() { /* a */ /* b */ }\n" ++
        "function f() {\n" ++
        "/* a */ /* b */ }\n" ++
        "x = { /* a */ /* b */ };\n" ++
        "x = {\n" ++
        "/* a */ /* b */ };\n" ++
        "f(/* a */ /* b */);\n" ++
        "f(\n" ++
        "/* a */ /* b */);\n" ++
        "if (a) { /* a */ /* b */ }\n";

    const wanted_b = "class A {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "}\n" ++
        "x = {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "};\n" ++
        "x = {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "};\n" ++
        "f(\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        ");\n" ++
        "f(\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        ");\n" ++
        "if (a) {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "import { /* a */ /* b */ } from \"a\";\n" ++
        "export { /* a */ /* b */ };\n" ++
        "x = () => { /* a */ /* b */ };\n" ++
        "for (;;) { /* a */ /* b */ }\n" ++
        "try { /* a */ /* b */ } catch { /* c */ /* d */ }\n" ++
        "class A { a() { /* a */ /* b */ } static { /* c */ /* d */ } }\n";

    const wanted_c = "import {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "} from \"a\";\n" ++
        "export {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "};\n" ++
        "x = () => {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "};\n" ++
        "for (;;) {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "}\n" ++
        "try {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "} catch {\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "}\n" ++
        "class A {\n" ++
        "    a() {\n" ++
        "        /* a */\n" ++
        "        /* b */\n" ++
        "    }\n" ++
        "    static {\n" ++
        "        /* c */\n" ++
        "        /* d */\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "class A { /* a */ /* b */ // c\n" ++
        "}\n";

    const wanted_d = "class A {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "    // c\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "class A {\n" ++
        "    /* a */\n" ++
        "\n" ++
        "    /* b */\n" ++
        "}\n" ++
        "/* a */ /* b */\n" ++
        "function f(/* a */ /* b */) {}\n" ++
        "new A(/* a */ /* b */);\n";

    const wanted_e = "class A {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "}\n" ++
        "/* a */ /* b */\n" ++
        "function f(\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        ") {}\n" ++
        "new A(\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "interface A { /* a */ /* b */ }\n" ++
        "type A = { /* a */ /* b */ };\n" ++
        "type A = [ /* a */ /* b */ ];\n" ++
        "declare module \"a\" { /* a */ /* b */ }\n";

    const wanted_f = "interface A {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "}\n" ++
        "type A = {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "};\n" ++
        "type A = [\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "];\n" ++
        "declare module \"a\" {\n" ++
        "    /* a */\n" ++
        "    /* b */\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_f, .wanted = wanted_f });
}

test "a comment in front of an empty class body goes into the body" {
    const source_a = "class A /* c */ {\n" ++
        "}\n" ++
        "interface A /* c */ {\n" ++
        "}\n";

    const wanted_a = "class A {\n" ++
        "    /* c */\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    /* c */\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class A extends B /* c */ {\n" ++
        "}\n";

    const wanted_b = "class A extends B {\n" ++
        "    /* c */\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "class A extends B<T> /* c */ {\n" ++
        "}\n";

    const wanted_c = "class A extends B<T> {\n" ++
        "    /* c */\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "class A<T> /* c */ {\n" ++
        "}\n" ++
        "interface A extends B /* c */ {\n" ++
        "}\n" ++
        "x = class /* c */ {\n" ++
        "};\n" ++
        "x = class A /* c */ {\n" ++
        "};\n";

    const wanted_d = "class A<T> {\n" ++
        "    /* c */\n" ++
        "}\n" ++
        "interface A extends B {\n" ++
        "    /* c */\n" ++
        "}\n" ++
        "x = class {\n" ++
        "    /* c */\n" ++
        "};\n" ++
        "x = class A {\n" ++
        "    /* c */\n" ++
        "};\n";

    try expect_typescript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "class A /* c */ {\n" ++
        "\n" ++
        "}\n";

    const wanted_e = "class A {\n" ++
        "    /* c */\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "class A /* c */ /* d */ {\n" ++
        "}\n";

    const wanted_f = "class A {\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "class A /* c */ { /* d */\n" ++
        "}\n";

    const wanted_g = "class A {\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "class A /* c */ {\n" ++
        "    /* d */ }\n" ++
        "class C12 extends S implements Foo /* foo */, Bar /* bar */, " ++
        "Baz_____________________________________ /* baz */ {\n" ++
        "}\n";

    const wanted_h = "class A {\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "}\n" ++
        "class C12\n" ++
        "    extends S\n" ++
        "    implements Foo /* foo */, Bar /* bar */, " ++
        "Baz_____________________________________ {\n" ++
        "    /* baz */\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_h, .wanted = wanted_h });

    const source_i = "x = class /* c */ {};\n" ++
        "x = class /* c */ { a = 1 };\n" ++
        "x = class /* c */ { a() {} };\n" ++
        "x = class /* c */ extends B {};\n" ++
        "export default class /* c */ { a() {} }\n" ++
        "x = class // c\n" ++
        "{};\n" ++
        "x = class // c\n" ++
        "{ a() {} };\n" ++
        "x = class /* c */\n" ++
        "{ a() {} };\n" ++
        "x = class\n" ++
        "/* c */ { a() {} };\n" ++
        "x = class\n" ++
        "/* c */\n" ++
        "{ a() {} };\n" ++
        "class A /* c */ { a = 1; }\n";

    const wanted_i = "x = class {\n" ++
        "    /* c */\n" ++
        "};\n" ++
        "x = class {\n" ++
        "    /* c */ a = 1;\n" ++
        "};\n" ++
        "x = class {\n" ++
        "    /* c */ a() {}\n" ++
        "};\n" ++
        "x = class /* c */ extends B {};\n" ++
        "export default class {\n" ++
        "    /* c */ a() {}\n" ++
        "}\n" ++
        "x = class {\n" ++
        "    // c\n" ++
        "};\n" ++
        "x = class {\n" ++
        "    // c\n" ++
        "    a() {}\n" ++
        "};\n" ++
        "x = class {\n" ++
        "    /* c */\n" ++
        "    a() {}\n" ++
        "};\n" ++
        "x = class {\n" ++
        "    /* c */ a() {}\n" ++
        "};\n" ++
        "x = class {\n" ++
        "    /* c */\n" ++
        "    a() {}\n" ++
        "};\n" ++
        "class A /* c */ {\n" ++
        "    a = 1;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "class A /* c */\n" ++
        "{ a = 1; }\n";

    const wanted_j = "class A {\n" ++
        "    /* c */\n" ++
        "    a = 1;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_j, .wanted = wanted_j });

    const source_k = "class A\n" ++
        "/* c */ { a = 1; }\n";

    const wanted_k = "class A {\n" ++
        "    /* c */ a = 1;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_k, .wanted = wanted_k });

    const source_l = "class A extends B\n" ++
        "/* c */ { a = 1; }\n";

    const wanted_l = "class A extends B {\n" ++
        "    /* c */ a = 1;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_l, .wanted = wanted_l });

    const source_m = "class A extends B\n" ++
        "/* c */ {}\n";

    const wanted_m = "class A extends B {\n" ++
        "    /* c */\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_m, .wanted = wanted_m });

    const source_n = "class A extends B /* c */ { // d\n" ++
        "}\n";

    const wanted_n = "class A extends B {\n" ++
        "    /* c */\n" ++
        "    // d\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_n, .wanted = wanted_n });
}

test "a comment behind the name or the base of a class groups the header" {
    const source_a = "class A /* c */ extends " ++
        "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaa {\n" ++
        "    a = 1;\n" ++
        "}\n";

    const wanted_a = "class A /* c */\n" ++
        "    extends " ++
        "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "{\n" ++
        "    a = 1;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class A /* c */ extends " ++
        "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaa {\n" ++
        "    a = 1;\n" ++
        "}\n";

    const wanted_b = "class A /* c */\n" ++
        "    extends " ++
        "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "{\n" ++
        "    a = 1;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "class A<T> /* c */ extends " ++
        "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaa {\n" ++
        "    a = 1;\n" ++
        "}\n";

    const wanted_c = "class A<T> /* c */\n" ++
        "    extends " ++
        "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "{\n" ++
        "    a = 1;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "class A<T> extends /* c */ " ++
        "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaa {\n" ++
        "    a = 1;\n" ++
        "}\n";

    const wanted_d = "class A<\n" ++
        "    T,\n" ++
        "> extends /* c */ " ++
        "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa {\n" ++
        "    a = 1;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "class A extends " ++
        "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
        "/* c */ {\n" ++
        "}\n";

    const wanted_e = "class A extends " ++
        "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
        "{\n" ++
        "    /* c */\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "class A extends " ++
        "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaa /* c */ {}\n";

    const wanted_f = "class A\n" ++
        "    extends " ++
        "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa /* c " ++
        "*/ {}\n";

    try expect_typescript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "class A /* c */ extends B {\n" ++
        "}\n";

    const wanted_g = "class A /* c */ extends B {}\n";

    try expect_typescript(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "class A /* c */ extends B /* d */ implements C /* e */ {\n" ++
        "    a = 1;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_h, .wanted = source_h });

    const source_i = "class A extends B /* d */ {\n" ++
        "    a = 1;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_i, .wanted = source_i });

    const source_j = "class A implements B /* c */ {\n" ++
        "}\n" ++
        "class C12 extends S implements Foo, Bar, " ++
        "Baz_____________________________________aaaaaaaa /* baz */ {}\n" ++
        "interface I12 extends S, Foo, Bar, " ++
        "Baz_____________________________________aaaaaaaa /* baz */ { a: 1; }\n" ++
        "interface I12 extends S, Foo, Bar, " ++
        "Baz_____________________________________aaaaaaaa /* baz */ {}\n";

    const wanted_j = "class A implements B {\n" ++
        "    /* c */\n" ++
        "}\n" ++
        "class C12\n" ++
        "    extends S\n" ++
        "    implements Foo, Bar, Baz_____________________________________aaaaaaaa /* baz " ++
        "*/ {}\n" ++
        "interface I12\n" ++
        "    extends S,\n" ++
        "        Foo,\n" ++
        "        Bar,\n" ++
        "        Baz_____________________________________aaaaaaaa /* baz */ {\n" ++
        "    a: 1;\n" ++
        "}\n" ++
        "interface I12\n" ++
        "    extends S,\n" ++
        "        Foo,\n" ++
        "        Bar,\n" ++
        "        Baz_____________________________________aaaaaaaa /* baz */ {}\n";

    try expect_typescript(&.{ .source = source_j, .wanted = wanted_j });

    const source_k = "class C12 extends " ++
        "Baz_____________________________________aaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
        "/* baz */ {}\n";

    const wanted_k = "class C12\n" ++
        "    extends Baz_____________________________________aaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
        "/* baz */ {}\n";

    try expect_typescript(&.{ .source = source_k, .wanted = wanted_k });

    const source_l = "class C12 extends S implements Foo /* foo */, Bar /* bar */, " ++
        "Baz_____________________________________aaaaaaaaaaaaaaa /* baz */ {}\n";

    const wanted_l = "class C12\n" ++
        "    extends S\n" ++
        "    implements\n" ++
        "        Foo /* foo */,\n" ++
        "        Bar /* bar */,\n" ++
        "        Baz_____________________________________aaaaaaaaaaaaaaa /* baz */ {}\n";

    try expect_typescript(&.{ .source = source_l, .wanted = wanted_l });

    const source_m = "class C12 extends S implements Foo /* foo */, Bar /* bar */, " ++
        "Baz_____________________________________aaaaaaaaaaaaaaa {}\n";

    const wanted_m = "class C12\n" ++
        "    extends S\n" ++
        "    implements\n" ++
        "        Foo /* foo */,\n" ++
        "        Bar /* bar */,\n" ++
        "        Baz_____________________________________aaaaaaaaaaaaaaa {}\n";

    try expect_typescript(&.{ .source = source_m, .wanted = wanted_m });

    const source_n = "class C12 extends S implements Foo, Bar, " ++
        "Baz_____________________________________aaaaaaaa {}\n";

    const wanted_n = "class C12\n" ++
        "    extends S\n" ++
        "    implements Foo, Bar, Baz_____________________________________aaaaaaaa {}\n";

    try expect_typescript(&.{ .source = source_n, .wanted = wanted_n });

    const source_o = "class C12 extends S implements Foo, Bar, " ++
        "Baz_____________________________________aaaaaaaa /* baz */ {\n" ++
        "}\n" ++
        "class A extends B /* c */ {\n" ++
        "    a = 1;\n" ++
        "}\n";

    const wanted_o = "class C12\n" ++
        "    extends S\n" ++
        "    implements Foo, Bar, Baz_____________________________________aaaaaaaa {\n" ++
        "    /* baz */\n" ++
        "}\n" ++
        "class A extends B /* c */ {\n" ++
        "    a = 1;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_o, .wanted = wanted_o });
}

test "a comment that leads a type of a heritage list takes the line break" {
    const source_a = "interface I12 extends /* foo */ Foo, /* bar */ Bar, /* baz */ " ++
        "Baz__________________________________ {\n" ++
        "}\n" ++
        "class C11 extends S implements /* foo */ Foo, /* bar */ Bar {\n" ++
        "}\n" ++
        "interface I11 extends /* foo */ Foo, /* bar */ Bar {\n" ++
        "}\n" ++
        "class C12 extends S implements Foo, /* bar */ Bar, /* baz */ " ++
        "Baz____________________________________________ {\n" ++
        "}\n" ++
        "interface I12 extends Foo, /* bar */ Bar, /* baz */ " ++
        "Baz_____________________________________________ {\n" ++
        "}\n";

    const wanted_a = "interface I12\n" ++
        "    extends /* foo */ Foo,\n" ++
        "        /* bar */ Bar,\n" ++
        "        /* baz */ Baz__________________________________ {}\n" ++
        "class C11 extends S implements /* foo */ Foo, /* bar */ Bar {}\n" ++
        "interface I11 extends /* foo */ Foo, /* bar */ Bar {}\n" ++
        "class C12\n" ++
        "    extends S\n" ++
        "    implements\n" ++
        "        Foo,\n" ++
        "        /* bar */ Bar,\n" ++
        "        /* baz */ Baz____________________________________________ {}\n" ++
        "interface I12\n" ++
        "    extends Foo,\n" ++
        "        /* bar */ Bar,\n" ++
        "        /* baz */ Baz_____________________________________________ {}\n";

    try expect_typescript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class C12 extends S implements\n" ++
        "    /* foo */ Foo, /* bar */ Bar, /* baz */ Baz__________________________________ {\n" ++
        "}\n";

    const wanted_b = "class C12\n" ++
        "    extends S\n" ++
        "    /* foo */\n" ++
        "    implements Foo, /* bar */ Bar, /* baz */ Baz__________________________________ " ++
        "{}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "class C12 extends S implements /* foo */\n" ++
        "    Foo, /* bar */\n" ++
        "    Bar, /* baz */\n" ++
        "    Baz__________________________________ {\n" ++
        "}\n" ++
        "interface I12 extends /* foo */\n" ++
        "    Foo, /* bar */\n" ++
        "    Bar, /* baz */\n" ++
        "    Baz__________________________________ {\n" ++
        "}\n";

    const wanted_c = "class C12\n" ++
        "    extends S /* foo */\n" ++
        "    implements Foo /* bar */, Bar /* baz */, Baz__________________________________ " ++
        "{}\n" ++
        "interface I12 /* foo */\n" ++
        "    extends Foo /* bar */,\n" ++
        "        Bar /* baz */,\n" ++
        "        Baz__________________________________ {}\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "class C12 extends S implements // foo\n" ++
        "    Foo, // bar\n" ++
        "    Bar, // baz\n" ++
        "    Baz__________________________________ {\n" ++
        "}\n";

    const wanted_d = "class C12\n" ++
        "    extends S // foo\n" ++
        "    implements\n" ++
        "        Foo, // bar\n" ++
        "        Bar, // baz\n" ++
        "        Baz__________________________________ {}\n";

    try expect_typescript(&.{ .source = source_d, .wanted = wanted_d });
}

test "a comment that ends a line breaks a signature only when it stands alone" {
    const source_a = "class x { private async doSignUpFree(sessions: " ++
        "AuthenticationSession[]): Promise<true /* signed up */ | false /* " ++
        "already signed up */ | { errorCode: number } /* error */> { a(); } }\n";

    const wanted_a = "class x {\n" ++
        "    private async doSignUpFree(\n" ++
        "        sessions: AuthenticationSession[],\n" ++
        "    ): Promise<\n" ++
        "        | true /* signed up */\n" ++
        "        | false /* already signed up */\n" ++
        "        | { errorCode: number } /* error */\n" ++
        "    > {\n" ++
        "        a();\n" ++
        "    }\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class x { private async doSignUpFree(sessions: " ++
        "AuthenticationSession[]): Promise<true /* signed up */ | false /* " ++
        "already signed up */ | { errorCode: number }> { a(); } }\n";

    const wanted_b = "class x {\n" ++
        "    private async doSignUpFree(\n" ++
        "        sessions: AuthenticationSession[],\n" ++
        "    ): Promise<\n" ++
        "        true /* signed up */ | false /* already signed up */ | { errorCode: number " ++
        "}\n" ++
        "    > {\n" ++
        "        a();\n" ++
        "    }\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "class x {\n" ++
        "    private async doSignUpFree(\n" ++
        "        sessions: AuthenticationSession[],\n" ++
        "    ): Promise<\n" ++
        "        | true /* signed up */\n" ++
        "        | false /* already signed up */\n" ++
        "        | { errorCode: number } /* error */\n" ++
        "    > {\n" ++
        "        a();\n" ++
        "    }\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_c, .wanted = source_c });
}

test "a comment behind the colon of a member lets the object type spread" {
    const source = "type T = {\n" ++
        "    a: /* c */\n" ++
        "    B\n" ++
        "    | null; }\n" ++
        "type T = {\n" ++
        "    a: /* c */ B\n" ++
        "    | null; }\n" ++
        "type T = {\n" ++
        "    a: /* c */ B | null; }\n" ++
        "type T = {\n" ++
        "    a: /* c */\n" ++
        "    B; }\n" ++
        "type T = {\n" ++
        "    a:\n" ++
        "    // c\n" ++
        "    | B\n" ++
        "    | null; }\n" ++
        "type T = {\n" ++
        "    a: // c\n" ++
        "    | B\n" ++
        "    | null; }\n" ++
        "interface T {\n" ++
        "    a: // c\n" ++
        "    | \"b\"\n" ++
        "    | \"c\"\n" ++
        "    | null; }\n" ++
        "interface T {\n" ++
        "    /* a */\n" ++
        "    a: /* c */ \"b\"\n" ++
        "    | \"c\"\n" ++
        "    | null; }\n" ++
        "type T = {\n" ++
        "    a?: /* c */\n" ++
        "    | B\n" ++
        "    | null; b: \"aaaaaaaaaaaaaaaaaaaaaaaaaaa\" | " ++
        "\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" | \"ccccccccccccccccccc\" }\n" ++
        "type T = {\n" ++
        "    a: /* c */\n" ++
        "    \"aaaaaaaaaaaaaaaaaaaaaaaaaaa\" | \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" | " ++
        "\"ccccccccccccccccccc\" }\n" ++
        "type T = { a: /* c */\n" ++
        "    B }\n" ++
        "type T = { a: /* c */\n" ++
        "    B, b: C }\n" ++
        "type T = { a: /* c */\n" ++
        "    { b: C } }\n" ++
        "type T = {\n" ++
        "    a: /* c */\n" ++
        "    { b: C } }\n" ++
        "type T = {\n" ++
        "    a: /* c */\n" ++
        "    { b: Caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, c: " ++
        "Daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa } }\n" ++
        "type T = {\n" ++
        "    a: /* c */\n" ++
        "    (b: Caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, c: " ++
        "Daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) => void }\n" ++
        "let a: { b: /* c */\n" ++
        "    B } = c;\n";

    const wanted = "type T = {\n" ++
        "    a: /* c */ B | null;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    a: /* c */ B | null;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    a: /* c */ B | null;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    a: /* c */ B;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    a: // c\n" ++
        "    B | null;\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    a: // c\n" ++
        "    B | null;\n" ++
        "};\n" ++
        "interface T {\n" ++
        "    a: // c\n" ++
        "    \"b\" | \"c\" | null;\n" ++
        "}\n" ++
        "interface T {\n" ++
        "    /* a */\n" ++
        "    a: /* c */ \"b\" | \"c\" | null;\n" ++
        "}\n" ++
        "type T = {\n" ++
        "    a?: /* c */ B | null;\n" ++
        "    b:\n" ++
        "        | \"aaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n" ++
        "        | \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
        "        | \"ccccccccccccccccccc\";\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    a: /* c */\n" ++
        "        | \"aaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n" ++
        "        | \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
        "        | \"ccccccccccccccccccc\";\n" ++
        "};\n" ++
        "type T = { a: /* c */ B };\n" ++
        "type T = { a: /* c */ B; b: C };\n" ++
        "type T = { a: /* c */ { b: C } };\n" ++
        "type T = {\n" ++
        "    a: /* c */ { b: C };\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    a: /* c */\n" ++
        "    {\n" ++
        "        b: Caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa;\n" ++
        "        c: Daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa;\n" ++
        "    };\n" ++
        "};\n" ++
        "type T = {\n" ++
        "    a: /* c */\n" ++
        "    (\n" ++
        "        b: Caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        c: Daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "    ) => void;\n" ++
        "};\n" ++
        "let a: { b: /* c */ B } = c;\n";

    try expect_typescript(&.{ .source = source, .wanted = wanted });
}

test "comments at the end of a list let the lists around it break by width" {
    const source_a = "if (a(\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        ")) {}\n" ++
        "return_(a, b(\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        "));\n" ++
        "x = { a: {\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        "}, b: 1 };\n" ++
        "x = [a,\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        "];\n" ++
        "x = [a\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        "];\n" ++
        "x = [a, b,\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        "];\n" ++
        "f(a,\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        ");\n" ++
        "x = { a,\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        "};\n" ++
        "x = { a: 1, b: 2\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        "};\n" ++
        "f({ a: 1, b: 2\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        "}, c);\n" ++
        "x = { a: [a,\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        "], b: 1 };\n" ++
        "f(a, b(c\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        "));\n" ++
        "f(a, b(c\n" ++
        "/* c */\n" ++
        "));\n" ++
        "function f(a,\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        ") {}\n" ++
        "import { a,\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        "} from \"a\";\n" ++
        "x = [/* c */\n" ++
        "/* d */\n" ++
        "];\n" ++
        "x = [\n" ++
        "/* c */\n" ++
        "/* d */];\n" ++
        "x = { a: [\n" ++
        "/* c */\n" ++
        "/* d */], b };\n";

    const wanted_a = "if (\n" ++
        "    a(\n" ++
        "        /* c */\n" ++
        "        /* d */\n" ++
        "    )\n" ++
        ") {\n" ++
        "}\n" ++
        "return_(\n" ++
        "    a,\n" ++
        "    b(\n" ++
        "        /* c */\n" ++
        "        /* d */\n" ++
        "    ),\n" ++
        ");\n" ++
        "x = {\n" ++
        "    a: {\n" ++
        "        /* c */\n" ++
        "        /* d */\n" ++
        "    },\n" ++
        "    b: 1,\n" ++
        "};\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a,\n" ++
        "    b,\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "];\n" ++
        "f(\n" ++
        "    a,\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        ");\n" ++
        "x = {\n" ++
        "    a,\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: 1,\n" ++
        "    b: 2,\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "};\n" ++
        "f(\n" ++
        "    {\n" ++
        "        a: 1,\n" ++
        "        b: 2,\n" ++
        "        /* c */\n" ++
        "        /* d */\n" ++
        "    },\n" ++
        "    c,\n" ++
        ");\n" ++
        "x = {\n" ++
        "    a: [\n" ++
        "        a,\n" ++
        "        /* c */\n" ++
        "        /* d */\n" ++
        "    ],\n" ++
        "    b: 1,\n" ++
        "};\n" ++
        "f(\n" ++
        "    a,\n" ++
        "    b(\n" ++
        "        c,\n" ++
        "        /* c */\n" ++
        "        /* d */\n" ++
        "    ),\n" ++
        ");\n" ++
        "f(\n" ++
        "    a,\n" ++
        "    b(\n" ++
        "        c,\n" ++
        "        /* c */\n" ++
        "    ),\n" ++
        ");\n" ++
        "function f(\n" ++
        "    a,\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        ") {}\n" ++
        "import {\n" ++
        "    a,\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "} from \"a\";\n" ++
        "x = [\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "];\n" ++
        "x = {\n" ++
        "    a: [\n" ++
        "        /* c */\n" ++
        "        /* d */\n" ++
        "    ],\n" ++
        "    b,\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "type A = { a: B\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        "};\n" ++
        "type A = [a\n" ++
        "/* c */\n" ++
        "/* d */\n" ++
        "];\n";

    const wanted_b = "type A = {\n" ++
        "    a: B;\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "};\n" ++
        "type A = [\n" ++
        "    a,\n" ++
        "    /* c */\n" ++
        "    /* d */\n" ++
        "];\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });
}

test "two doc comments without a gap stay without a gap" {
    const source_a = "/**\n" ++
        " * a\n" ++
        " *//**\n" ++
        " * b\n" ++
        " */\n" ++
        "function f() {}\n" ++
        "x = {\n" ++
        "    /**\n" ++
        "     * a\n" ++
        "     *//**\n" ++
        "     * b\n" ++
        "     */\n" ++
        "    c: 1,\n" ++
        "};\n" ++
        "class A {\n" ++
        "    /**\n" ++
        "     * a\n" ++
        "     *//**\n" ++
        "     * b\n" ++
        "     */\n" ++
        "    c() {}\n" ++
        "}\n" ++
        "f(\n" ++
        "    /**\n" ++
        "     * a\n" ++
        "     *//**\n" ++
        "     * b\n" ++
        "     */\n" ++
        "    c,\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_a, .wanted = source_a });

    const source_b = "class A {\n" ++
        "    /**\n" ++
        "     * a\n" ++
        "     *//**\n" ++
        "     * b\n" ++
        "     */\n" ++
        "}\n" ++
        "x = {\n" ++
        "    /**\n" ++
        "     * a\n" ++
        "     *//**\n" ++
        "     * b\n" ++
        "     */\n" ++
        "};\n" ++
        "f();\n" ++
        "/**\n" ++
        " * a\n" ++
        " *//**\n" ++
        " * b\n" ++
        " */\n" ++
        "/** a *//** b */\n" ++
        "function f() {}\n" ++
        "x = /**\n" ++
        " * a\n" ++
        " *//**\n" ++
        " * b\n" ++
        " */ a;\n" ++
        "x = a /**\n" ++
        " * a\n" ++
        " *//**\n" ++
        " * b\n" ++
        " */;\n" ++
        "f(/**\n" ++
        " * a\n" ++
        " *//**\n" ++
        " * b\n" ++
        " */ a);\n" ++
        "if (/**\n" ++
        " * a\n" ++
        " *//**\n" ++
        " * b\n" ++
        " */ a) {}\n";

    const wanted_b = "class A {\n" ++
        "    /**\n" ++
        "     * a\n" ++
        "     *//**\n" ++
        "     * b\n" ++
        "     */\n" ++
        "}\n" ++
        "x = {\n" ++
        "    /**\n" ++
        "     * a\n" ++
        "     *//**\n" ++
        "     * b\n" ++
        "     */\n" ++
        "};\n" ++
        "f();\n" ++
        "/**\n" ++
        " * a\n" ++
        " *//**\n" ++
        " * b\n" ++
        " */\n" ++
        "/** a */ /** b */\n" ++
        "function f() {}\n" ++
        "x = /**\n" ++
        " * a\n" ++
        " *//**\n" ++
        " * b\n" ++
        " */ a;\n" ++
        "x = a /**\n" ++
        " * a\n" ++
        " *//**\n" ++
        " * b\n" ++
        " */;\n" ++
        "f(\n" ++
        "    /**\n" ++
        "     * a\n" ++
        "     *//**\n" ++
        "     * b\n" ++
        "     */ a,\n" ++
        ");\n" ++
        "if (\n" ++
        "    /**\n" ++
        "     * a\n" ++
        "     *//**\n" ++
        "     * b\n" ++
        "     */ a\n" ++
        ") {\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "f(a /**\n" ++
        " * a\n" ++
        " *//**\n" ++
        " * b\n" ++
        " */);\n" ++
        "f(/**\n" ++
        " * a\n" ++
        " *//**\n" ++
        " * b\n" ++
        " *//**\n" ++
        " * c\n" ++
        " */);\n" ++
        "x = [/**\n" ++
        " * a\n" ++
        " *//**\n" ++
        " * b\n" ++
        " */];\n" ++
        "x = [a, /**\n" ++
        " * a\n" ++
        " *//**\n" ++
        " * b\n" ++
        " */];\n" ++
        "f(/* a\n" ++
        " *//* b\n" ++
        " */);\n" ++
        "f(/**\n" ++
        " * a\n" ++
        " */ /**\n" ++
        " * b\n" ++
        " */);\n" ++
        "f(/**\n" ++
        " * a\n" ++
        " */\n" ++
        "/**\n" ++
        " * b\n" ++
        " */);\n" ++
        "f(/**\n" ++
        "  a\n" ++
        " *//**\n" ++
        " * b\n" ++
        " */);\n";

    const wanted_c = "f(\n" ++
        "    a /**\n" ++
        "     * a\n" ++
        "     *//**\n" ++
        "     * b\n" ++
        "     */,\n" ++
        ");\n" ++
        "f(\n" ++
        "    /**\n" ++
        "     * a\n" ++
        "     *//**\n" ++
        "     * b\n" ++
        "     *//**\n" ++
        "     * c\n" ++
        "     */\n" ++
        ");\n" ++
        "x = [\n" ++
        "    /**\n" ++
        "     * a\n" ++
        "     *//**\n" ++
        "     * b\n" ++
        "     */\n" ++
        "];\n" ++
        "x = [\n" ++
        "    a /**\n" ++
        "     * a\n" ++
        "     *//**\n" ++
        "     * b\n" ++
        "     */,\n" ++
        "];\n" ++
        "f(\n" ++
        "    /* a\n" ++
        "     */\n" ++
        "    /* b\n" ++
        "     */\n" ++
        ");\n" ++
        "f(\n" ++
        "    /**\n" ++
        "     * a\n" ++
        "     */\n" ++
        "    /**\n" ++
        "     * b\n" ++
        "     */\n" ++
        ");\n" ++
        "f(\n" ++
        "    /**\n" ++
        "     * a\n" ++
        "     */\n" ++
        "    /**\n" ++
        "     * b\n" ++
        "     */\n" ++
        ");\n" ++
        "f(\n" ++
        "    /**\n" ++
        "  a\n" ++
        " */\n" ++
        "    /**\n" ++
        "     * b\n" ++
        "     */\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });
}

test "comments between a value and its comma stay in front of the comma" {
    const source = "f(\n" ++
        "    a /*\n" ++
        "     * a\n" ++
        "     */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a /*\n" ++
        "     * a\n" ++
        "     */,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a /* a */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a /*\n" ++
        "     * a\n" ++
        "     */ /* b */,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a /*\n" ++
        "     * a\n" ++
        "     */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        "    c,\n" ++
        ");\n" ++
        "x = [\n" ++
        "    a /*\n" ++
        "     * a\n" ++
        "     */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        "];\n" ++
        "x = {\n" ++
        "    a /*\n" ++
        "     * a\n" ++
        "     */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        "};\n" ++
        "f(\n" ++
        "    a /**\n" ++
        "     * a\n" ++
        "     *//**\n" ++
        "     * b\n" ++
        "     */,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a /* a */ /* b */,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a /* a */ /* b */,\n" ++
        "    c /* a */ /* b */,\n" ++
        ");\n" ++
        "f(a /* a */ /*\n" ++
        "     * b\n" ++
        "     */\n" ++
        ");\n" ++
        "f(a /*\n" ++
        "     * b\n" ++
        "     */ /* a */\n" ++
        ");\n" ++
        "f(\n" ++
        "    a, /*\n" ++
        "     * a\n" ++
        "     */ /*\n" ++
        "     * b\n" ++
        "     */\n" ++
        ");\n" ++
        "f(\n" ++
        "    a, /* a */ /*\n" ++
        "     * b\n" ++
        "     */\n" ++
        ");\n" ++
        "x = {\n" ++
        "    a: 1, /* a */ /*\n" ++
        "     * b\n" ++
        "     */\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: 1 /* a */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: 1 /*\n" ++
        "     * a\n" ++
        "     */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        "    c: 2,\n" ++
        "};\n";

    const wanted = "f(\n" ++
        "    a /*\n" ++
        "     * a\n" ++
        "     */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a /*\n" ++
        "     * a\n" ++
        "     */,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a /* a */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a /*\n" ++
        "     * a\n" ++
        "     */ /* b */,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a /*\n" ++
        "     * a\n" ++
        "     */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        "    c,\n" ++
        ");\n" ++
        "x = [\n" ++
        "    a /*\n" ++
        "     * a\n" ++
        "     */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        "];\n" ++
        "x = {\n" ++
        "    a /*\n" ++
        "     * a\n" ++
        "     */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        "};\n" ++
        "f(\n" ++
        "    a /**\n" ++
        "     * a\n" ++
        "     *//**\n" ++
        "     * b\n" ++
        "     */,\n" ++
        ");\n" ++
        "f(a /* a */ /* b */);\n" ++
        "f(a /* a */ /* b */, c /* a */ /* b */);\n" ++
        "f(\n" ++
        "    a /* a */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a /*\n" ++
        "     * b\n" ++
        "     */ /* a */,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a /*\n" ++
        "     * a\n" ++
        "     */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        ");\n" ++
        "f(\n" ++
        "    a /* a */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        ");\n" ++
        "x = {\n" ++
        "    a: 1 /* a */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: 1 /* a */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: 1 /*\n" ++
        "     * a\n" ++
        "     */ /*\n" ++
        "     * b\n" ++
        "     */,\n" ++
        "    c: 2,\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

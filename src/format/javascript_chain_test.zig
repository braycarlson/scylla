const std = @import("std");
const expect_javascript = @import("javascript_test.zig").expect_formatted;
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "a chain breaks in the head of a loop" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "for (const a of aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).map((e) => " ++
                "identifierrrrrrrrrrrrr.valueeeeeeeeeeee)) {}\n",
            .wanted =
            \\for (const a of aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\    .read(r)
            \\    .map((e) => identifierrrrrrrrrrrrr.valueeeeeeeeeeee)) {
            \\}
            \\
            ,
        },
        .{
            .source = "for (const a in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).map((e) => " ++
                "identifierrrrrrrrrrrrr.valueeeeeeeeeeee)) {}\n",
            .wanted =
            \\for (const a in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\    .read(r)
            \\    .map((e) => identifierrrrrrrrrrrrr.valueeeeeeeeeeee)) {
            \\}
            \\
            ,
        },
        .{
            .source = "for (const editor of accessorrrrrrrrrrrrrr.get(ICodeEditorServicee" ++
                "eeeeeeeeee).listEditors()) {}\n",
            .wanted =
            \\for (const editor of accessorrrrrrrrrrrrrr
            \\    .get(ICodeEditorServiceeeeeeeeeeee)
            \\    .listEditors()) {
            \\}
            \\
            ,
        },
        .{
            .source = "for (const editor of accessorrrrrrrrrrrrrr.getttttttttttttttttttt(" ++
                "ICodeEditorServiceeeeeeeeeee)) {}\n",
            .wanted =
            \\for (const editor of accessorrrrrrrrrrrrrr.getttttttttttttttttttt(
            \\    ICodeEditorServiceeeeeeeeeee,
            \\)) {
            \\}
            \\
            ,
        },
        .{
            .source =
            \\for (const a of aaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).map((e) => id.valueeee)) {}
            \\
            ,
            .wanted =
            \\for (const a of aaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).map((e) => id.valueeee)) {
            \\}
            \\
            ,
        },
        .{
            .source = "async () => { for await (const a of " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).map((e) => " ++
                "identifierrrrrrrrrrrrr.valueeeeeeeeeeee)) {} };\n",
            .wanted =
            \\async () => {
            \\    for await (const a of aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\        .read(r)
            \\        .map((e) => identifierrrrrrrrrrrrr.valueeeeeeeeeeee)) {
            \\    }
            \\};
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

test "a chain in the condition of a ternary is measured from its own line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = aaaa || aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).map((e) => " ++
                "identifierrrrrrrrr.valueeee) ? b : c;\n",
            .wanted = "x =\n" ++
                "    aaaa ||\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).map((e) => " ++
                "identifierrrrrrrrr.valueeee)\n" ++
                "        ? b\n" ++
                "        : c;\n",
        },
        .{
            .source = "x = aaaa || aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).map((e) => " ++
                "identifierrrrrrrrr.valueeee) ? b : c;\n",
            .wanted =
            \\x =
            \\    aaaa ||
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\        .read(r)
            \\        .map((e) => identifierrrrrrrrr.valueeee)
            \\        ? b
            \\        : c;
            \\
            ,
        },
        .{
            .source = "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).map((e) => " ++
                "identifierrrrrrrrr.valueeee) ? b : c;\n",
            .wanted = "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).map((e) => " ++
                "identifierrrrrrrrr.valueeee)\n" ++
                "    ? b\n" ++
                "    : c;\n",
        },
        .{
            .source = "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).map((e) => " ++
                "identifierrrrrrrrr.valueeee) ? b : c;\n",
            .wanted =
            \\x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\    .read(r)
            \\    .map((e) => identifierrrrrrrrr.valueeee)
            \\    ? b
            \\    : c;
            \\
            ,
        },
        .{
            .source = "f(aaaa || aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).map((e) => " ++
                "identifierrrrrrrrr.valueeee) ? b : c);\n",
            .wanted = "f(\n" ++
                "    aaaa ||\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).map((e) => " ++
                "identifierrrrrrrrr.valueeee)\n" ++
                "        ? b\n" ++
                "        : c,\n" ++
                ");\n",
        },
        .{
            .source = "f(aaaa || aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).map((e) => " ++
                "identifierrrrrrrrr.valueeee) ? b : c);\n",
            .wanted =
            \\f(
            \\    aaaa ||
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\            .read(r)
            \\            .map((e) => identifierrrrrrrrr.valueeee)
            \\        ? b
            \\        : c,
            \\);
            \\
            ,
        },
        .{
            .source = "const x = { a: aaaa || aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).ma" ++
                "p((e) => identifierrrrrrrrr.valueeee) ? b : c };\n",
            .wanted = "const x = {\n" ++
                "    a:\n" ++
                "        aaaa ||\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).map((e) => " ++
                "identifierrrrrrrrr.valueeee)\n" ++
                "            ? b\n" ++
                "            : c,\n" ++
                "};\n",
        },
        .{
            .source = "const x = { a: aaaa || aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.read(r).m" ++
                "ap((e) => identifierrrrrrrrr.valueeee) ? b : c };\n",
            .wanted =
            \\const x = {
            \\    a:
            \\        aaaa ||
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\            .read(r)
            \\            .map((e) => identifierrrrrrrrr.valueeee)
            \\            ? b
            \\            : c,
            \\};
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

test "a chain in the body of a header without braces is indented below it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "if (a) b = message.arrayBufferrrrrrrrrrr(aaaaaaaaaaaa).then((buffer) " ++
                "=> cb(bufferToData(new Uint8Array(buffer))));\n",
            .wanted =
            \\if (a)
            \\    b = message
            \\        .arrayBufferrrrrrrrrrr(aaaaaaaaaaaa)
            \\        .then((buffer) => cb(bufferToData(new Uint8Array(buffer))));
            \\
            ,
        },
        .{
            .source = "if (a) c; else b = message.arrayBufferrrrrrrrrrr(aaaaaaaaaaaa).the" ++
                "n((buffer) => cb(bufferToData(new Uint8Array(buffer))));\n",
            .wanted =
            \\if (a) c;
            \\else
            \\    b = message
            \\        .arrayBufferrrrrrrrrrr(aaaaaaaaaaaa)
            \\        .then((buffer) => cb(bufferToData(new Uint8Array(buffer))));
            \\
            ,
        },
        .{
            .source = "for (const q of r) b = message.arrayBufferrrrrrrrrrr(aaaaaaaaaaaa)" ++
                ".then((buffer) => cb(bufferToData(new Uint8Array(buffer))));\n",
            .wanted =
            \\for (const q of r)
            \\    b = message
            \\        .arrayBufferrrrrrrrrrr(aaaaaaaaaaaa)
            \\        .then((buffer) => cb(bufferToData(new Uint8Array(buffer))));
            \\
            ,
        },
        .{
            .source = "while (a) b = message.arrayBufferrrrrrrrrrr(aaaaaaaaaaaa).then((bu" ++
                "ffer) => cb(bufferToData(new Uint8Array(buffer))));\n",
            .wanted =
            \\while (a)
            \\    b = message
            \\        .arrayBufferrrrrrrrrrr(aaaaaaaaaaaa)
            \\        .then((buffer) => cb(bufferToData(new Uint8Array(buffer))));
            \\
            ,
        },
        .{
            .source = "do b = message.arrayBufferrrrrrrrrrr(aaaaaaaaaaaa).then((buffer) => " ++
                "cb(bufferToData(new Uint8Array(buffer)))); while (c);\n",
            .wanted =
            \\do
            \\    b = message
            \\        .arrayBufferrrrrrrrrrr(aaaaaaaaaaaa)
            \\        .then((buffer) => cb(bufferToData(new Uint8Array(buffer))));
            \\while (c);
            \\
            ,
        },
        .{
            .source = "function f() { if (a) return message.arrayBufferrrrrrrrrrr(aaaaaaa" ++
                "aaaaa).then((buffer) => cb(bufferToData(new Uint8Array(buffer)))); }\n",
            .wanted =
            \\function f() {
            \\    if (a)
            \\        return message
            \\            .arrayBufferrrrrrrrrrr(aaaaaaaaaaaa)
            \\            .then((buffer) => cb(bufferToData(new Uint8Array(buffer))));
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { if (a) if (d) return " ++
                "message.arrayBufferrrrrrrrrrr(aaaaaaaaaaaa).then((buffer) => " ++
                "cb(bufferToData(new Uint8Array(buffer)))); }\n",
            .wanted =
            \\function f() {
            \\    if (a)
            \\        if (d)
            \\            return message
            \\                .arrayBufferrrrrrrrrrr(aaaaaaaaaaaa)
            \\                .then((buffer) => cb(bufferToData(new Uint8Array(buffer))));
            \\}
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

test "a member behind this breaks before a condition and in the head of a loop" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const reloadActionnnnnnnnnnnnnnnnnnn = " ++
                "this.pppppppppppppppppppppppppppppppppppppppppppp ? " ++
                "aaaaaaaaaaaaaaaaaaaa : bbbbbbbbbbbbbbbbbbb;\n",
            .wanted = "const reloadActionnnnnnnnnnnnnnnnnnn = " ++
                "this.pppppppppppppppppppppppppppppppppppppppppppp\n" ++
                "    ? aaaaaaaaaaaaaaaaaaaa\n" ++
                "    : bbbbbbbbbbbbbbbbbbb;\n",
        },
        .{
            .source = "const reloadActionnnnnnnnnnnnnnnnnnn = " ++
                "this.pppppppppppppppppppppppppppppppppppppppppppp || [\".\"];\n",
            .wanted =
            \\const reloadActionnnnnnnnnnnnnnnnnnn = this
            \\    .pppppppppppppppppppppppppppppppppppppppppppp || ["."];
            \\
            ,
        },
        .{
            .source = "this.depth.biasSlopeScaleeeeeeee = " ++
                "services.options?.tunnel?.pppppppppppppppppppppppppppppp ? " ++
                "-material.polygonOffsetFactor : material.polygonOffsetFactor;\n",
            .wanted =
            \\this.depth.biasSlopeScaleeeeeeee = services.options?.tunnel
            \\    ?.pppppppppppppppppppppppppppppp
            \\    ? -material.polygonOffsetFactor
            \\    : material.polygonOffsetFactor;
            \\
            ,
        },
        .{
            .source = "for (const [toolSessionId, persistentProcess] of " ++
                "this.pppppppppppppppppppppppppppppppppp) { a; }\n",
            .wanted =
            \\for (const [toolSessionId, persistentProcess] of this
            \\    .pppppppppppppppppppppppppppppppppp) {
            \\    a;
            \\}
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

test "a chain in the body of an arrow is measured from the line it ends up on" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const xxxxxxxxxxxxxxxxxx = computed(() => " ++
                "this.diagnosticsState.diagnostics().filter((item) => item.severity " ++
                "=== \"eeeeeeee\").length);\n",
            .wanted =
            \\const xxxxxxxxxxxxxxxxxx = computed(
            \\    () =>
            \\        this.diagnosticsState
            \\            .diagnostics()
            \\            .filter((item) => item.severity === "eeeeeeee").length,
            \\);
            \\
            ,
        },
        .{
            .source = "const xxxxxxxxxxxxxxxxxx = computed(() => " ++
                "head.querySelector(\"meta[http-equiv]\")?.outereeeeeeeeeeeeeeeeeeee." ++
                "toLowerCase() ?? \"\");\n",
            .wanted =
            \\const xxxxxxxxxxxxxxxxxx = computed(
            \\    () =>
            \\        head
            \\            .querySelector("meta[http-equiv]")
            \\            ?.outereeeeeeeeeeeeeeeeeeee.toLowerCase() ?? "",
            \\);
            \\
            ,
        },
        .{
            .source = "const xxxxxxxxxxxxxxxxxx = computed(() => " ++
                "document.querySelector(\"#toggle\").setAttribute(\"aria-eeeeeeeeeeeee" ++
                "eee\", \"true\"));\n",
            .wanted =
            \\const xxxxxxxxxxxxxxxxxx = computed(() =>
            \\    document.querySelector("#toggle").setAttribute("aria-eeeeeeeeeeeeeeee", "true"),
            \\);
            \\
            ,
        },
        .{
            .source = "const xxxxxxxxxxxxxxxxxx = computed(() => " ++
                "extensions.read(reader).map((e) => " ++
                "e.identifier.eeeeeeeeeeeeeeeeeeee.toLowerCase()));\n",
            .wanted = "const xxxxxxxxxxxxxxxxxx = computed(() =>\n" ++
                "    extensions.read(reader).map((e) => " ++
                "e.identifier.eeeeeeeeeeeeeeeeeeee.toLowerCase()),\n" ++
                ");\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a ternary in the body of an arrow measures its condition on the line of the body" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "f((v) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaa && b.c(v) ? { a: 1, b: 2 } : { c: 3, d: 44444444444 " ++
                "});\n",
            .wanted = "f((v) =>\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaa && b.c(v)\n" ++
                "        ? { a: 1, b: 2 }\n" ++
                "        : { c: 3, d: 44444444444 },\n" ++
                ");\n",
        },
        .{
            .source = "f((v) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaa && b.c(v) ? { a: 1, b: 2 } : { c: 3, d: " ++
                "44444444444 });\n",
            .wanted =
            \\f((v) =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&
            \\    b.c(v)
            \\        ? { a: 1, b: 2 }
            \\        : { c: 3, d: 44444444444 },
            \\);
            \\
            ,
        },
        .{
            .source = "f((v) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaa && b.c(v) ? { a: 1, b: 2 } : { c: 3, d: 44444444444 }, a);\n",
            .wanted = "f(\n" ++
                "    (v) =>\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaa && b.c(v)\n" ++
                "            ? { a: 1, b: 2 }\n" ++
                "            : { c: 3, d: 44444444444 },\n" ++
                "    a,\n" ++
                ");\n",
        },
        .{
            .source = "f((v) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa && b.c(v) ? { a: 1, b: 2 } : { c: 3, d: 44444444444 }, " ++
                "a);\n",
            .wanted =
            \\f(
            \\    (v) =>
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&
            \\        b.c(v)
            \\            ? { a: 1, b: 2 }
            \\            : { c: 3, d: 44444444444 },
            \\    a,
            \\);
            \\
            ,
        },
        .{
            .source = "const x = { s: (v) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaa && b.c(v) ? { a: 1, b: 2 } : { c: 3, d: " ++
                "44444444444 } };\n",
            .wanted = "const x = {\n" ++
                "    s: (v) =>\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaa && b.c(v)\n" ++
                "            ? { a: 1, b: 2 }\n" ++
                "            : { c: 3, d: 44444444444 },\n" ++
                "};\n",
        },
        .{
            .source = "const x = { s: (v) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaa && b.c(v) ? { a: 1, b: 2 } : { c: 3, d: " ++
                "44444444444 } };\n",
            .wanted =
            \\const x = {
            \\    s: (v) =>
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&
            \\        b.c(v)
            \\            ? { a: 1, b: 2 }
            \\            : { c: 3, d: 44444444444 },
            \\};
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

test "operators in parentheses that part take a line each" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = ((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
                "/ b) * 100).toFixed(2);\n",
            .wanted =
            \\x = (
            \\    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa / b) *
            \\    100
            \\).toFixed(2);
            \\
            ,
        },
        .{
            .source = "x = ((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaa / b) * 100).toFixed(2);\n",
            .wanted =
            \\x = (
            \\    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa / b) *
            \\    100
            \\).toFixed(2);
            \\
            ,
        },
        .{
            .source = "x = !((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa - b) * (c + d));\n",
            .wanted = "x = !((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa - b) * (c + d));\n",
        },
        .{
            .source = "f(((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
                "&& b) || c).toFixed(2));\n",
            .wanted =
            \\f(
            \\    (
            \\        (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && b) ||
            \\        c
            \\    ).toFixed(2),
            \\);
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

test "a chain behind parentheses that part is indented" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = ((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaa - b) * (c + d)).a().b().c();\n",
            .wanted =
            \\x = (
            \\    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa - b) *
            \\    (c + d)
            \\)
            \\    .a()
            \\    .b()
            \\    .c();
            \\
            ,
        },
        .{
            .source = "(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).a().b().c();\n",
            .wanted =
            \\(
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\)
            \\    .a()
            \\    .b()
            \\    .c();
            \\
            ,
        },
        .{
            .source = "x = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
                "&& aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).a();\n",
            .wanted =
            \\x = (
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\).a();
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

test "a template over several lines parts the chain around it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = `\n`.a().b();\n",
            .wanted =
            \\x = `
            \\`
            \\    .a()
            \\    .b();
            \\
            ,
        },
        .{
            .source = "x = `a${b}\n c`.a(1).b(2).c(3);\n",
            .wanted =
            \\x = `a${b}
            \\ c`
            \\    .a(1)
            \\    .b(2)
            \\    .c(3);
            \\
            ,
        },
        .{
            .source = "x = `a${b}\n c`.a();\n",
            .wanted =
            \\x = `a${b}
            \\ c`.a();
            \\
            ,
        },
        .{
            .source = "x = y.a().b().c(`\n`);\n",
            .wanted =
            \\x = y
            \\    .a()
            \\    .b()
            \\    .c(`
            \\`);
            \\
            ,
        },
        .{
            .source = "x = y.a().b(`\n`);\n",
            .wanted =
            \\x = y.a().b(`
            \\`);
            \\
            ,
        },
        .{
            .source = "x = f(`\n`).a().b();\n",
            .wanted =
            \\x = f(`
            \\`)
            \\    .a()
            \\    .b();
            \\
            ,
        },
        .{
            .source = "\"a\".a((x) => x).b().c();\n",
            .wanted =
            \\"a"
            \\    .a((x) => x)
            \\    .b()
            \\    .c();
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

test "the condition of an else if is measured behind the else" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "if (a) b; else if (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaa && b) c;\n",
            .wanted =
            \\if (a) b;
            \\else if (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && b) c;
            \\
            ,
        },
        .{
            .source = "if (a) b; else if (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaa && b) c;\n",
            .wanted = "if (a) b;\n" ++
                "else if (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaa && b) c;\n",
        },
        .{
            .source = "if (a) b; else if (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaa && b) c;\n",
            .wanted = "if (a) b;\n" ++
                "else if (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaa && b) c;\n",
        },
        .{
            .source = "if (a) { b; } else if (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaa && b) c;\n",
            .wanted = "if (a) {\n" ++
                "    b;\n" ++
                "} else if (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaa && b) c;\n",
        },
        .{
            .source = "if (a) { b; } else if (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaa && b) c;\n",
            .wanted = "if (a) {\n" ++
                "    b;\n" ++
                "} else if (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaa && b) c;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment above the first link of a chain keeps its level" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const x = f(a.filter((b) => b.cccccccccccccccccccccccccccccc && " ++
                "b.dddddddddddddddddddddddddddddd)\n" ++
                " // note\n" ++
                " .slice(0, c.d).reduce((e, g) => e.h(g), []));\n",
            .wanted = "const x = f(\n" ++
                "    a\n" ++
                "        .filter(\n" ++
                "            (b) => b.cccccccccccccccccccccccccccccc && " ++
                "b.dddddddddddddddddddddddddddddd,\n" ++
                "        )\n" ++
                "        // note\n" ++
                "        .slice(0, c.d)\n" ++
                "        .reduce((e, g) => e.h(g), []),\n" ++
                ");\n",
        },
        .{
            .source = "x = f(a, () => { b; })\n // note\n .c().d().e();\n",
            .wanted =
            \\x = f(a, () => {
            \\    b;
            \\})
            \\    // note
            \\    .c()
            \\    .d()
            \\    .e();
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

test "an operator behind a member of a broken call takes the next operand down" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaa?.getMetadata(bbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb, aaaaaaaaaaaaaaaaaaaaaaaaaaaa)?.editor ?? " ++
                "this.sssssssssssssssssssssssssss.initialize(this.cccccccccccccccc." ++
                "document.document);\n",
            .wanted =
            \\x =
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaa?.getMetadata(
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    )?.editor ??
            \\    this.sssssssssssssssssssssssssss.initialize(
            \\        this.cccccccccccccccc.document.document,
            \\    );
            \\
            ,
        },
        .{
            .source = "if (aaaaaaaaaaaaaaaaaaaaaaaaaaaa?.getMetadata(bbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb, aaaaaaaaaaaaaaaaaaaaaaaaaaaa)?.editor + " ++
                "!isArrayEqual(this.usedPipes, cccccccccccccc.usedPipes, " ++
                "isPipeUnaffected)) c;\n",
            .wanted =
            \\if (
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaa?.getMetadata(
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    )?.editor +
            \\    !isArrayEqual(this.usedPipes, cccccccccccccc.usedPipes, isPipeUnaffected)
            \\)
            \\    c;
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

test "templates inside a callback leave the arrow around it hugged" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function g() { {{{{ return { s: " ++
                "mmmmmmmmmmmmmm.servers.get().flatMap((server) => " ++
                "server.prompts.get().map((pppppppppppppppppppppppppp) => { const l = " ++
                "`/m.${p}`; f(`${l} `); return { a: 1 }; })), }; }}}} }\n",
            .wanted =
            \\function g() {
            \\    {
            \\        {
            \\            {
            \\                {
            \\                    return {
            \\                        s: mmmmmmmmmmmmmm.servers.get().flatMap((server) =>
            \\                            server.prompts.get().map((pppppppppppppppppppppppppp) => {
            \\                                const l = `/m.${p}`;
            \\                                f(`${l} `);
            \\                                return { a: 1 };
            \\                            }),
            \\                        ),
            \\                    };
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

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a body without braces takes its own line when something in it must break" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "if (a) b = c.split(\",\").map((t) => t.trim()).join(\",\");\n",
            .wanted =
            \\if (a)
            \\    b = c
            \\        .split(",")
            \\        .map((t) => t.trim())
            \\        .join(",");
            \\
            ,
        },
        .{
            .source = "if (a) d; else b = c.split(\",\").map((t) => t.trim()).join(\",\");\n",
            .wanted =
            \\if (a) d;
            \\else
            \\    b = c
            \\        .split(",")
            \\        .map((t) => t.trim())
            \\        .join(",");
            \\
            ,
        },
        .{
            .source = "for (;;) b = {\n a: 1 };\n",
            .wanted =
            \\for (;;)
            \\    b = {
            \\        a: 1,
            \\    };
            \\
            ,
        },
        .{
            .source = "while (a) f(`\n`);\n",
            .wanted =
            \\while (a)
            \\    f(`
            \\`);
            \\
            ,
        },
        .{
            .source = "if (a) b = [[1, 2], [3, 4]];\n",
            .wanted =
            \\if (a)
            \\    b = [
            \\        [1, 2],
            \\        [3, 4],
            \\    ];
            \\
            ,
        },
        .{
            .source = "if (a) b = f(/* c\n d */ 1);\n",
            .wanted =
            \\if (a)
            \\    b = f(
            \\        /* c
            \\ d */ 1,
            \\    );
            \\
            ,
        },
        .{
            .source = "if (a) b = c.split(\",\").join(\",\");\n",
            .wanted =
            \\if (a) b = c.split(",").join(",");
            \\
            ,
        },
        .{
            .source = "if (a) b = (c, { d: 1 });\n",
            .wanted =
            \\if (a) b = (c, { d: 1 });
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

test "a chain is measured from the level its own line will have" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = d((r) => q ? daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query(\"#toggle" ++
                "\").set(\"aaa\", \"true\") : 0);\n",
            .wanted =
            \\x = d((r) =>
            \\    q ? daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query("#toggle").set("aaa", "true") : 0,
            \\);
            \\
            ,
        },
        .{
            .source = "x = { a: q > 1 ? daaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query(\"#toggle\").s" ++
                "et(\"aaa\", \"true\") + \"a\" + f(b) : g(c) };\n",
            .wanted =
            \\x = {
            \\    a:
            \\        q > 1
            \\            ? daaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query("#toggle").set("aaa", "true") +
            \\              "a" +
            \\              f(b)
            \\            : g(c),
            \\};
            \\
            ,
        },
        .{
            .source = "x = d((r) => new S(daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query(\"#togg" ++
                "le\").set(\"aaa\", \"true\")));\n",
            .wanted =
            \\x = d(
            \\    (r) =>
            \\        new S(daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query("#toggle").set("aaa", "true")),
            \\);
            \\
            ,
        },
        .{
            .source = "p.e(() => w.b.s(() => daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query(\"#t" ++
                "oggle\").set(\"aaa\", \"true\"), 1000));\n",
            .wanted =
            \\p.e(() =>
            \\    w.b.s(
            \\        () => daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query("#toggle").set("aaa", "true"),
            \\        1000,
            \\    ),
            \\);
            \\
            ,
        },
        .{
            .source = "x = q ? y : daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query(\"#toggl" ++
                "e\").set(\"aaa\", \"true\");\n",
            .wanted =
            \\x = q
            \\    ? y
            \\    : daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query("#toggle").set("aaa", "true");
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

test "a chain in front of an object operand breaks before the object does" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query(\"#toggle\")." ++
                "set(\"aaa\", \"true\") ?? { a: 1 };\n",
            .wanted =
            \\x = daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\    .query("#toggle")
            \\    .set("aaa", "true") ?? { a: 1 };
            \\
            ,
        },
        .{
            .source = "x = daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query(\"#toggle\")." ++
                "set(\"aaa\", \"true\") ?? {\n" ++
                " a: 1 };\n",
            .wanted =
            \\x = daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\    .query("#toggle")
            \\    .set("aaa", "true") ?? {
            \\    a: 1,
            \\};
            \\
            ,
        },
        .{
            .source = "f(daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query(\"#toggle\").se" ++
                "t(\"aaa\", \"true\") ?? {\n" ++
                " a: 1 });\n",
            .wanted =
            \\f(
            \\    daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\        .query("#toggle")
            \\        .set("aaa", "true") ?? {
            \\        a: 1,
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "function g() { return daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                ".query(\"#toggle\").set(\"aaa\", \"true\") && [1, 2]; }\n",
            .wanted =
            \\function g() {
            \\    return (
            \\        daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\            .query("#toggle")
            \\            .set("aaa", "true") && [1, 2]
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "x = { a: daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query(\"#togg" ++
                "le\").set(\"aaa\", \"true\") || {\n" ++
                " a: 1 } };\n",
            .wanted =
            \\x = {
            \\    a: daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\        .query("#toggle")
            \\        .set("aaa", "true") || {
            \\        a: 1,
            \\    },
            \\};
            \\
            ,
        },
        .{
            .source = "x = daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query(\"#toggle\")." ++
                "set(\"aaa\", \"true\") ?? f({\n" ++
                " a: 1 });\n",
            .wanted = "x =\n" ++
                "    daaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.query(\"#toggle\")." ++
                "set(\"aaa\", \"true\") ??\n" ++
                "    f({\n" ++
                "        a: 1,\n" ++
                "    });\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a computed head that is asserted not to be null takes the first call" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\const x = process.env["A"]!.split(",").map((t) => t.trim()).join(",");
            \\
            ,
            .wanted =
            \\const x = process.env["A"]!.split(",")
            \\    .map((t) => t.trim())
            \\    .join(",");
            \\
            ,
        },
        .{
            .source = "x = a[\"b\"]!.filter((t) => t.c).map((t) => t.trim()).join(\",\");\n",
            .wanted =
            \\x = a["b"]!.filter((t) => t.c)
            \\    .map((t) => t.trim())
            \\    .join(",");
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

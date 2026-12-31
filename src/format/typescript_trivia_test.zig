const std = @import("std");
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "a comment behind an assignment keeps the value on its own line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const mocker: NativeModuleMocker | undefined =\n        // @ts-expect-" ++
                "error untyped global\n        typeof __vitest_mocker__ !== \"undef" ++
                "ined\" ? __vitest_mocker__ : undefined;\n",
            .wanted =
            \\const mocker: NativeModuleMocker | undefined =
            \\    // @ts-expect-error untyped global
            \\    typeof __vitest_mocker__ !== "undefined" ? __vitest_mocker__ : undefined;
            \\
            ,
        },
        .{
            .source = "mocker =\n        // @ts-expect-error untyped global\n        a && b;" ++
                "\n",
            .wanted =
            \\mocker =
            \\    // @ts-expect-error untyped global
            \\    a && b;
            \\
            ,
        },
        .{
            .source = "mocker =\n        // @ts-expect-error untyped global\n        a && b ?" ++
                " __vitest_mocker__ : undefined;\n",
            .wanted =
            \\mocker =
            \\    // @ts-expect-error untyped global
            \\    a && b ? __vitest_mocker__ : undefined;
            \\
            ,
        },
        .{
            .source = "mocker ||=\n        // @ts-expect-error untyped global\n        (a && " ++
                "b) || __vitest_mocker__ || undefined;\n",
            .wanted =
            \\mocker ||=
            \\    // @ts-expect-error untyped global
            \\    (a && b) || __vitest_mocker__ || undefined;
            \\
            ,
        },
        .{
            .source = "mocker =\n        // @ts-expect-error untyped global\n        a && b |" ++
                "| __vitest_mocker__ || undefineddddddddddddddddddddddddddddddddddd" ++
                "dddddddddddddddd ? a : b;\n",
            .wanted =
            \\mocker =
            \\    // @ts-expect-error untyped global
            \\    (a && b) ||
            \\    __vitest_mocker__ ||
            \\    undefineddddddddddddddddddddddddddddddddddddddddddddddddddd
            \\        ? a
            \\        : b;
            \\
            ,
        },
        .{
            .source = "mocker =\n        // @ts-expect-error untyped global\n        a && b &" ++
                "& __vitest_mocker__ && undefineddddddddddddddddddddddddddddddddddd" ++
                "dddddddddddddddd;\n",
            .wanted =
            \\mocker =
            \\    // @ts-expect-error untyped global
            \\    a &&
            \\    b &&
            \\    __vitest_mocker__ &&
            \\    undefineddddddddddddddddddddddddddddddddddddddddddddddddddd;
            \\
            ,
        },
        .{
            .source = "export const mediumpModelViewMatrixxxxxxxxxxx = /*@__PURE__*/ cameraVi" ++
                "ewMatrix.mul( modelWorldMatrix );\n",
            .wanted =
            \\export const mediumpModelViewMatrixxxxxxxxxxx = /*@__PURE__*/ cameraViewMatrix.mul(
            \\    modelWorldMatrix,
            \\);
            \\
            ,
        },
        .{
            .source = "export const mediumpModelViewMatrixxxxxxxxxxx = /*@__PURE__*/ cameraVi" ++
                "ewMatrix.mul( modelWorldMatrix ) /*a*/;\n",
            .wanted =
            \\export const mediumpModelViewMatrixxxxxxxxxxx = /*@__PURE__*/ cameraViewMatrix.mul(
            \\    modelWorldMatrix,
            \\) /*a*/;
            \\
            ,
        },
        .{
            .source = "export const mediumpModelViewMatrixxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx = " ++
                "/*@__PURE__*/ camera( modelWorldMatrix );\n",
            .wanted =
            \\export const mediumpModelViewMatrixxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx =
            \\    /*@__PURE__*/ camera(modelWorldMatrix);
            \\
            ,
        },
        .{
            .source = "export const mediumpModelViewMatrixxxxxxxxxxxxxxxxxxxxxxx = /*@__PURE_" ++
                "_*/ camera.a( 1 ).bbbbb(2);\n",
            .wanted =
            \\export const mediumpModelViewMatrixxxxxxxxxxxxxxxxxxxxxxx = /*@__PURE__*/ camera
            \\    .a(1)
            \\    .bbbbb(2);
            \\
            ,
        },
        .{
            .source = "export const mediumpModelViewMatrixxxxxxxxxxxxxxxxxxxxxxxxxx = /*@__PU" ++
                "RE__*/ new Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbbb);" ++
                "\n",
            .wanted =
            \\export const mediumpModelViewMatrixxxxxxxxxxxxxxxxxxxxxxxxxx =
            \\    /*@__PURE__*/ new Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbbb);
            \\
            ,
        },
        .{
            .source = "export const PROPAGATION_STOPPED_SYMBOL: unique symbol = /* @__PURE__ " ++
                "*/ Symbol.for(\"propagationStopped\");\n",
            .wanted =
            \\export const PROPAGATION_STOPPED_SYMBOL: unique symbol =
            \\    /* @__PURE__ */ Symbol.for("propagationStopped");
            \\
            ,
        },
        .{
            .source = "export const PROPAGATION_STOPPED_SYMBOL: unique symbol = /* @__PURE__ " ++
                "*/ Symbol.for(\"propagationStopped\", a);\n",
            .wanted =
            \\export const PROPAGATION_STOPPED_SYMBOL: unique symbol = /* @__PURE__ */ Symbol.for(
            \\    "propagationStopped",
            \\    a,
            \\);
            \\
            ,
        },
        .{
            .source = "export const PROPAGATION_STOPPED_SYMBOL_aaaaaaaaaaaaaaaaa = /* @__PURE" ++
                "__ */ abc.for(\"propagationStopped\");\n",
            .wanted =
            \\export const PROPAGATION_STOPPED_SYMBOL_aaaaaaaaaaaaaaaaa = /* @__PURE__ */ abc.for(
            \\    "propagationStopped",
            \\);
            \\
            ,
        },
        .{
            .source = "export const PROPAGATION_STOPPED_SYMBOL_aaaaaaaaaaaaaaaaa = /* @__PURE" ++
                "__ */ this.for(\"propagationStopped\");\n",
            .wanted =
            \\export const PROPAGATION_STOPPED_SYMBOL_aaaaaaaaaaaaaaaaa =
            \\    /* @__PURE__ */ this.for("propagationStopped");
            \\
            ,
        },
        .{
            .source = "export const PROPAGATION_STOPPED_SYMBOL_aaaaaaaaaaaaaaaaa = /* @__PURE" ++
                "__ */ Abcdef.bcd.for(\"propagationStopped\");\n",
            .wanted =
            \\export const PROPAGATION_STOPPED_SYMBOL_aaaaaaaaaaaaaaaaa =
            \\    /* @__PURE__ */ Abcdef.bcd.for("propagationStopped");
            \\
            ,
        },
        .{
            .source = "export const PROPAGATION_STOPPED_SYMBOL_aaaaaaaaaaaaaaaaa = /* @__PURE" ++
                "__ */ Abcdef.for(\"propagationStopped\").a(b);\n",
            .wanted = "export const PROPAGATION_STOPPED_SYMBOL_aaaaaaaaaaaaaaaaa = /* @__PURE" ++
                "__ */ Abcdef.for(\n    \"propagationStopped\",\n).a(b);\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment beside an operand of a condition keeps its indentation" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const isCompletionsEnabled = \"*\" in completionsConfigValue\n    ? co" ++
                "mpletionsConfigValue[\"*\"]\n    : true /* matches ghost-text Copi" ++
                "lot extensions behavior */;\n",
            .wanted =
            \\const isCompletionsEnabled =
            \\    "*" in completionsConfigValue
            \\        ? completionsConfigValue["*"]
            \\        : true /* matches ghost-text Copilot extensions behavior */;
            \\
            ,
        },
        .{
            .source = "const viewport = isIOS && mainWindow.visualViewport ? mainWindow.visua" ++
                "lViewport /** Visual viewport */ : mainWindow /** Layout viewport " ++
                "*/;\n",
            .wanted =
            \\const viewport =
            \\    isIOS && mainWindow.visualViewport
            \\        ? mainWindow.visualViewport /** Visual viewport */
            \\        : mainWindow /** Layout viewport */;
            \\
            ,
        },
        .{
            .source = "const numWordsToRender = renderData.lastRenderTime === 0\n            " ++
                "? 1\n            : renderData.renderedWordCount +\n              /" ++
                "/ Additional words to render beyond what's already rendered\n     " ++
                "         Math.floor(((Date.now() - renderData.lastRenderTime) / 10" ++
                "00) * rate);\n",
            .wanted =
            \\const numWordsToRender =
            \\    renderData.lastRenderTime === 0
            \\        ? 1
            \\        : renderData.renderedWordCount +
            \\          // Additional words to render beyond what's already rendered
            \\          Math.floor(((Date.now() - renderData.lastRenderTime) / 1000) * rate);
            \\
            ,
        },
        .{
            .source = "tnode &&\n        index !== 0 && // 0 are bogus nodes and they are OK." ++
                " See `createContainerRef` in\n        // `view_engine_compatibilit" ++
                "y` for additional context.\n        assertGreaterThanOrEqual(a);\n",
            .wanted =
            \\tnode &&
            \\    index !== 0 && // 0 are bogus nodes and they are OK. See `createContainerRef` in
            \\    // `view_engine_compatibility` for additional context.
            \\    assertGreaterThanOrEqual(a);
            \\
            ,
        },
        .{
            .source = "tnode &&\n        index !== 0 &&\n        // `view_engine_compatibilit" ++
                "y` for additional context.\n        assertGreaterThanOrEqual(a);\n",
            .wanted =
            \\tnode &&
            \\    index !== 0 &&
            \\    // `view_engine_compatibility` for additional context.
            \\    assertGreaterThanOrEqual(a);
            \\
            ,
        },
        .{
            .source = "x = tnode +\n        index + // 0 are bogus nodes and they are OK. See" ++
                " `createContainerRef` in\n        // `view_engine_compatibility` f" ++
                "or additional context.\n        \"a\";\n",
            .wanted =
            \\x =
            \\    tnode +
            \\    index + // 0 are bogus nodes and they are OK. See `createContainerRef` in
            \\    // `view_engine_compatibility` for additional context.
            \\    "a";
            \\
            ,
        },
        .{
            .source = "if (\n// c\n a.b && c(d) ? x : y) { b; }\n",
            .wanted =
            \\if (
            \\    // c
            \\    a.b && c(d) ? x : y
            \\) {
            \\    b;
            \\}
            \\
            ,
        },
        .{
            .source = "if (a.b && \n// c\nc(d) ? x : y) { b; }\n",
            .wanted =
            \\if (
            \\    a.b &&
            \\    // c
            \\    c(d)
            \\        ? x
            \\        : y
            \\) {
            \\    b;
            \\}
            \\
            ,
        },
        .{
            .source = "const meta =\n      a.b ||\n      // c\n      (a.b && c.d)\n        ? " ++
                "null\n        : u(d.a[0]);\n",
            .wanted =
            \\const meta =
            \\    a.b ||
            \\    // c
            \\    (a.b && c.d)
            \\        ? null
            \\        : u(d.a[0]);
            \\
            ,
        },
        .{
            .source = "const meta =\n      a.b && b ||\n      // c\n      a.b\n        ? null" ++
                "\n        : u(d.a[0]);\n",
            .wanted =
            \\const meta =
            \\    (a.b && b) ||
            \\    // c
            \\    a.b
            \\        ? null
            \\        : u(d.a[0]);
            \\
            ,
        },
        .{
            .source = "let nextEditUri = (item.inlineEdit?.command?.id === 'vscode.open' || i" ++
                "tem.inlineEdit?.command?.id === '_workbench.open') &&\n\t\t\t\t// " ++
                "c\n\t\t\t\titem.inlineEdit?.command.arguments?.length ? URI.from(<" ++
                "any>item.inlineEdit?.command.arguments[0]) : undefined;\n",
            .wanted =
            \\let nextEditUri =
            \\    (item.inlineEdit?.command?.id === "vscode.open" ||
            \\        item.inlineEdit?.command?.id === "_workbench.open") &&
            \\    // c
            \\    item.inlineEdit?.command.arguments?.length
            \\        ? URI.from(<any>item.inlineEdit?.command.arguments[0])
            \\        : undefined;
            \\
            ,
        },
        .{
            .source = "const meta =\n      a.b ||\n      // c\n      // d\n      (a.b && c.d)" ++
                "\n        ? null\n        : u(d.a[0]);\n",
            .wanted =
            \\const meta =
            \\    a.b ||
            \\    // c
            \\    // d
            \\    (a.b && c.d)
            \\        ? null
            \\        : u(d.a[0]);
            \\
            ,
        },
        .{
            .source = "const meta =\n      a.b ||\n      // c\n      (aaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaa.b && cccccccccccccccccccccccccccccccccccccc" ++
                "ccccccc.d)\n        ? null\n        : u(d.a[0]);\n",
            .wanted =
            \\const meta =
            \\    a.b ||
            \\    // c
            \\    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.b &&
            \\        ccccccccccccccccccccccccccccccccccccccccccccc.d)
            \\        ? null
            \\        : u(d.a[0]);
            \\
            ,
        },
        .{
            .source = "{\n\t\t\tif (\n\t\t\t\t// c\n\t\t\t\tthis.local.multiple && is_array(s" ++
                "elect_value)\n\t\t\t\t\t? select_value.includes(value)\n\t\t\t\t\t" ++
                ": value === select_value\n\t\t\t) {\n\t\t\t\ta;\n\t\t\t}\n}\n",
            .wanted =
            \\{
            \\    if (
            \\        // c
            \\        this.local.multiple && is_array(select_value)
            \\            ? select_value.includes(value)
            \\            : value === select_value
            \\    ) {
            \\        a;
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

test "a comment in a switch head or a case test keeps its place" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "switch (a) {\n  case c &&\n     // ->\n     d:\n    x;\n  case aaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaa && aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaa && bbbbbbbbbbbbbbb:\n  case aaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaa || aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
                "bbbbbbbbbbbbbbb:\n}\n",
            .wanted =
            \\switch (a) {
            \\    case c &&
            \\        // ->
            \\        d:
            \\        x;
            \\    case aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&
            \\        bbbbbbbbbbbbbbb:
            \\    case aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\        (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && bbbbbbbbbbbbbbb):
            \\}
            \\
            ,
        },
        .{
            .source = "switch (a % 4 // c\n) {\n  case c: a;\n}\n",
            .wanted =
            \\switch (
            \\    a % 4 // c
            \\) {
            \\    case c:
            \\        a;
            \\}
            \\
            ,
        },
        .{
            .source = "switch (a // c\n) {\n  case c: a;\n}\n",
            .wanted =
            \\switch (
            \\    a // c
            \\) {
            \\    case c:
            \\        a;
            \\}
            \\
            ,
        },
        .{
            .source = "switch (a.b\n // c\n) {\n  case c: a;\n}\n",
            .wanted =
            \\switch (a.b) {
            \\    // c
            \\    case c:
            \\        a;
            \\}
            \\
            ,
        },
        .{
            .source = "switch (a) {\n  case c && // ->\n     d:\n    x;\n}\n",
            .wanted =
            \\switch (a) {
            \\    case c && // ->
            \\        d:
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

test "a comment inside an arrow body leaves the arrow hugged" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "        editFile(snapshotFile, (s) =>\n        s\n            // match" ++
                " any numbers match for score\n            .replace(\"score=999\", " ++
                "\"score=/\\\\\\\\d+/\")\n            .replace(\"age=24\\n\", \"\")" ++
                ",\n    );\n",
            .wanted =
            \\editFile(snapshotFile, (s) =>
            \\    s
            \\        // match any numbers match for score
            \\        .replace("score=999", "score=/\\\\d+/")
            \\        .replace("age=24\n", ""),
            \\);
            \\
            ,
        },
        .{
            .source = "    editFile((s) =>\n        s\n            // match any numbers match" ++
                " for score\n            .replace(\"score=999\", \"score=/\\\\\\\\d" ++
                "+/\")\n            .replace(\"age=24\\n\", \"\"),\n    );\n",
            .wanted =
            \\editFile((s) =>
            \\    s
            \\        // match any numbers match for score
            \\        .replace("score=999", "score=/\\\\d+/")
            \\        .replace("age=24\n", ""),
            \\);
            \\
            ,
        },
        .{
            .source = "                const builtins = serializedBuiltins.map((builtin) =>\n" ++
                "                    typeof builtin === \"object\" && builtin && \"" ++
                "type\" in builtin\n                        ? builtin.type\n       " ++
                "                 : // NOTE: Vitest returns raw values instead of s" ++
                "erialized ones\n                          builtin,\n              " ++
                "  );\n",
            .wanted =
            \\const builtins = serializedBuiltins.map((builtin) =>
            \\    typeof builtin === "object" && builtin && "type" in builtin
            \\        ? builtin.type
            \\        : // NOTE: Vitest returns raw values instead of serialized ones
            \\          builtin,
            \\);
            \\
            ,
        },
        .{
            .source = "        merged.plugins = merged.plugins.map((value) =>\n            ty" ++
                "peof value === \"string\" && value.startsWith(\".\") // relative p" ++
                "ath\n                ? path.resolve(path.dirname(result.configFile" ++
                "), value)\n                : value,\n        );\n",
            .wanted =
            \\merged.plugins = merged.plugins.map((value) =>
            \\    typeof value === "string" && value.startsWith(".") // relative path
            \\        ? path.resolve(path.dirname(result.configFile), value)
            \\        : value,
            \\);
            \\
            ,
        },
        .{
            .source = "        merged.plugins = f((value) =>\n            typeof value === \"" ++
                "string\"\n                ? path.resolve(path.dirname(result.confi" ++
                "gFile), value) // c\n                : value,\n        );\n",
            .wanted =
            \\merged.plugins = f((value) =>
            \\    typeof value === "string"
            \\        ? path.resolve(path.dirname(result.configFile), value) // c
            \\        : value,
            \\);
            \\
            ,
        },
        .{
            .source = "        f((value) => aaaaaaaaaaaaaaaaaaa || // c\n              bbbbbb" ++
                ",\n        );\n",
            .wanted =
            \\f(
            \\    (value) =>
            \\        aaaaaaaaaaaaaaaaaaa || // c
            \\        bbbbbb,
            \\);
            \\
            ,
        },
        .{
            .source = "f((s) =>\n   a.b(// c\n   ddddddddddddddddddddddd, ddddddddddddddddddd" ++
                "dddddddd));\n",
            .wanted =
            \\f((s) =>
            \\    a.b(
            \\        // c
            \\        ddddddddddddddddddddddd,
            \\        ddddddddddddddddddddddddddd,
            \\    ),
            \\);
            \\
            ,
        },
        .{
            .source = "f((s) =>\n   a(b.c).d(\n   // c\n   ddddddddddddddddddddddd,\n    dddd" ++
                "ddddddddddddddddddddddd));\n",
            .wanted =
            \\f((s) =>
            \\    a(b.c).d(
            \\        // c
            \\        ddddddddddddddddddddddd,
            \\        ddddddddddddddddddddddddddd,
            \\    ),
            \\);
            \\
            ,
        },
        .{
            .source = "f((s) =>\n   a.b(() => { \n     c; }) // c\n     .then(d => { e; }));" ++
                "\n",
            .wanted =
            \\f((s) =>
            \\    a
            \\        .b(() => {
            \\            c;
            \\        }) // c
            \\        .then((d) => {
            \\            e;
            \\        }),
            \\);
            \\
            ,
        },
        .{
            .source = "f((d) => a.b(() => { c; }) // c\n     .then(d => { e; }));\n",
            .wanted =
            \\f((d) =>
            \\    a
            \\        .b(() => {
            \\            c;
            \\        }) // c
            \\        .then((d) => {
            \\            e;
            \\        }),
            \\);
            \\
            ,
        },
        .{
            .source = "f((d) => a.b(() => { c; })\n      // c\n     .then(d => { e; }));\n",
            .wanted =
            \\f((d) =>
            \\    a
            \\        .b(() => {
            \\            c;
            \\        })
            \\        // c
            \\        .then((d) => {
            \\            e;
            \\        }),
            \\);
            \\
            ,
        },
        .{
            .source = "f((d) => a // c\n     .then(d => { e; }).a());\n",
            .wanted =
            \\f((d) =>
            \\    a // c
            \\        .then((d) => {
            \\            e;
            \\        })
            \\        .a(),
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

test "a comment behind the last argument keeps its parameters whole" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "f(a, (err) => [], // c\n);\n",
            .wanted =
            \\f(
            \\    a,
            \\    (err) => [], // c
            \\);
            \\
            ,
        },
        .{
            .source = "f(a.b((a) => { x }), (err) => [], // ignore missing or binary file\n);" ++
                "\n",
            .wanted =
            \\f(
            \\    a.b((a) => {
            \\        x;
            \\    }),
            \\    (err) => [], // ignore missing or binary file
            \\);
            \\
            ,
        },
        .{
            .source = "f((a) => { x }, (err) => [] // ignore missing or binary file\n);\n",
            .wanted =
            \\f(
            \\    (a) => {
            \\        x;
            \\    },
            \\    (err) => [], // ignore missing or binary file
            \\);
            \\
            ,
        },
        .{
            .source = "f(a, (err) => { b; }, /* c */\n);\n",
            .wanted =
            \\f(
            \\    a,
            \\    (err) => {
            \\        b;
            \\    } /* c */,
            \\);
            \\
            ,
        },
        .{
            .source = "f(a, (err) => ({}), // c\n);\n",
            .wanted =
            \\f(
            \\    a,
            \\    (err) => ({}), // c
            \\);
            \\
            ,
        },
        .{
            .source = "f(a, (err) => g(), // c\n);\n",
            .wanted =
            \\f(
            \\    a,
            \\    (err) => g(), // c
            \\);
            \\
            ,
        },
        .{
            .source = "x = [(err) => [], // c\n];\n",
            .wanted =
            \\x = [
            \\    (err) => [], // c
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

test "a comment before a generic arrow keeps its type parameters whole" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "f(\n        // similar to defineProps<{...}>()\n        <T extends str" ++
                "ing | number>(props: { msg: T; list: T[] }) => {\n            // u" ++
                "se Composition API here like in <script setup>\n           a });\n",
            .wanted =
            \\f(
            \\    // similar to defineProps<{...}>()
            \\    <T extends string | number>(props: { msg: T; list: T[] }) => {
            \\        // use Composition API here like in <script setup>
            \\        a;
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "f(\n        // similar to defineProps<{...}>()\n        async <T, U>(p" ++
                "rops) => {\n           a });\n",
            .wanted =
            \\f(
            \\    // similar to defineProps<{...}>()
            \\    async <T, U>(props) => {
            \\        a;
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "CompdefineComponentaaa(// similar to defineProps_______()\n<T extends " ++
                "stringnumber>(props:{list:[]})=>{(a)})\n",
            .wanted =
            \\CompdefineComponentaaa(
            \\    // similar to defineProps_______()
            \\    <T extends stringnumber>(props: { list: [] }) => {
            \\        a;
            \\    },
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

test "a comment between the links of a chain keeps their level" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a.b(() => { c; }) // c\n     .then(d => { e; });\n",
            .wanted =
            \\x = a
            \\    .b(() => {
            \\        c;
            \\    }) // c
            \\    .then((d) => {
            \\        e;
            \\    });
            \\
            ,
        },
        .{
            .source = "a.b(() => { c; })\n     // c\n     .then(d => { e; });\n",
            .wanted =
            \\a.b(() => {
            \\    c;
            \\})
            \\    // c
            \\    .then((d) => {
            \\        e;
            \\    });
            \\
            ,
        },
        .{
            .source = "a.b(() => { c; }) // c\n     // d\n     .then(d => { e; });\n",
            .wanted =
            \\a.b(() => {
            \\    c;
            \\}) // c
            \\    // d
            \\    .then((d) => {
            \\        e;
            \\    });
            \\
            ,
        },
        .{
            .source = "x = {a: a.b(() => { c; }) // c\n     .then(d => { e; }) // d\n     .ca" ++
                "tch(d => { e; }) }; // e\n",
            .wanted =
            \\x = {
            \\    a: a
            \\        .b(() => {
            \\            c;
            \\        }) // c
            \\        .then((d) => {
            \\            e;
            \\        }) // d
            \\        .catch((d) => {
            \\            e;
            \\        }),
            \\}; // e
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a block comment before a template keeps the template hugged" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const x = new CodeNode(/* glsl */ `\nvec4 tsl_textureGather( const int" ++
                " comp, sampler2D map, vec2 coord, ivec2 offset, bool flipY ) {\n`)" ++
                ";\n",
            .wanted = "const x = new CodeNode(/* glsl */ `\nvec4 tsl_textureGather( const int" ++
                " comp, sampler2D map, vec2 coord, ivec2 offset, bool flipY ) {\n`)" ++
                ";\n",
        },
        .{
            .source = "const x = new CodeNode( `\nvec4 tsl_textureGather( const int comp, sam" ++
                "pler2D map, vec2 coord, ivec2 offset, bool flipY ) {\n` /* c */);" ++
                "\n",
            .wanted = "const x = new CodeNode(`\nvec4 tsl_textureGather( const int comp, samp" ++
                "ler2D map, vec2 coord, ivec2 offset, bool flipY ) {\n` /* c */);\n",
        },
        .{
            .source = "foo(/* c */ `a`);\n",
            .wanted =
            \\foo(/* c */ `a`);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a cast comment before an operand counts toward its width" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "if (/** @type {number} */ (node.start) > /** @type {number} */ (module" ++
                ".ast.start) && /** @type {number} */ (node.end) < /** @type {numbe" ++
                "r} */ (module.ast.end)) { a; }\n",
            .wanted =
            \\if (
            \\    /** @type {number} */ (node.start) > /** @type {number} */ (module.ast.start) &&
            \\    /** @type {number} */ (node.end) < /** @type {number} */ (module.ast.end)
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "if (/** @type {number} */ (node.start) > /** @type {number} */ (module" ++
                ".ast.start)) { a; }\n",
            .wanted =
            \\if (/** @type {number} */ (node.start) > /** @type {number} */ (module.ast.start)) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "x = /** @type {number} */ (node.start) > /** @type {number} */ (module" ++
                ".ast.start) && /** @type {number} */ (node.end) < 5;\n",
            .wanted =
            \\x =
            \\    /** @type {number} */ (node.start) > /** @type {number} */ (module.ast.start) &&
            \\    /** @type {number} */ (node.end) < 5;
            \\
            ,
        },
        .{
            .source = "if (b && /** @type {numbeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeer} */ (no" ++
                "de.start) > aaaaaaaaaaaaaaaaaaaaaaaaaaaa) { a; }\n",
            .wanted =
            \\if (
            \\    b &&
            \\    /** @type {numbeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeer} */ (node.start) >
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "if (/** @type {numbeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeer} */ (node.st" ++
                "art) > aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && b) { a; }\n",
            .wanted =
            \\if (
            \\    /** @type {numbeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeer} */ (node.start) >
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&
            \\    b
            \\) {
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

test "a specifier list with one string name stays on its line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export { default as \"method-find-last-index\" } from \"./transform-me" ++
                "thod-find-last-index-aaaaaaaaaaaaaaaaaaaaa.js\";\n",
            .wanted = "export { default as \"method-find-last-index\" } from \"./transform-me" ++
                "thod-find-last-index-aaaaaaaaaaaaaaaaaaaaa.js\";\n",
        },
        .{
            .source = "export { \"aaaaaaaaaa\" as method } from \"./transform-method-find-las" ++
                "t-index-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.js\";\n",
            .wanted = "export { \"aaaaaaaaaa\" as method } from \"./transform-method-find-las" ++
                "t-index-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.js\";\n",
        },
        .{
            .source = "export { \"aaaaaaaaaa\" } from \"./transform-method-find-last-index-aa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.js\";\n",
            .wanted = "export { \"aaaaaaaaaa\" } from \"./transform-method-find-last-index-aa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.js\";\n",
        },
        .{
            .source = "export { 'b\"' as c } from \"x\";\n",
            .wanted =
            \\export { 'b"' as c } from "x";
            \\
            ,
        },
        .{
            .source = "export { 'b\"' as c, d } from \"x\";\n",
            .wanted =
            \\export { 'b"' as c, d } from "x";
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

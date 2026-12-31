const std = @import("std");
const expect_javascript = @import("javascript_test.zig").expect_formatted;
const expect_settled = @import("javascript_test.zig").expect_settled;
const expect_tsx = @import("typescript_test.zig").expect_formatted_tsx;
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "a chain in a conditional branch is measured where the branch stands" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const x = null == t && (e.id ? aaa.bbb(c).ddd(e).fff(g, " ++
                "qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq) : (u(++n), t));\n",
            .wanted =
            \\const x =
            \\    null == t &&
            \\    (e.id
            \\        ? aaa
            \\              .bbb(c)
            \\              .ddd(e)
            \\              .fff(g, qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq)
            \\        : (u(++n), t));
            \\
            ,
        },
        .{
            .source = "e.id ? zz && aaa.bbb(c).ddd(e).fff(g, " ++
                "qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq) : (u(++n), t);\n",
            .wanted =
            \\e.id
            \\    ? zz &&
            \\      aaa
            \\          .bbb(c)
            \\          .ddd(e)
            \\          .fff(g, qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq)
            \\    : (u(++n), t);
            \\
            ,
        },
        .{
            .source = "e.id ? zz ? aaa.bbb(c).ddd(e).fff(g, " ++
                "qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq) : 1 : (u(++n), t);\n",
            .wanted =
            \\e.id
            \\    ? zz
            \\        ? aaa
            \\              .bbb(c)
            \\              .ddd(e)
            \\              .fff(g, qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq)
            \\        : 1
            \\    : (u(++n), t);
            \\
            ,
        },
        .{
            .source = "foo(null == t && (e.id ? (aaa.bbb(c).ddd(e).fff(g, " ++
                "qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq), h) : (u(++n), t)), t);\n",
            .wanted =
            \\foo(
            \\    null == t &&
            \\        (e.id
            \\            ? (aaa
            \\                  .bbb(c)
            \\                  .ddd(e)
            \\                  .fff(g, qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq),
            \\              h)
            \\            : (u(++n), t)),
            \\    t,
            \\);
            \\
            ,
        },
        .{
            .source = "x = () => x ? (aaa.bbb(c).ddd(e).fff(g, " ++
                "qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq), h) : y;\n",
            .wanted =
            \\x = () =>
            \\    x
            \\        ? (aaa
            \\              .bbb(c)
            \\              .ddd(e)
            \\              .fff(g, qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq),
            \\          h)
            \\        : y;
            \\
            ,
        },
        .{
            .source = "function f() {\n" ++
                "    return null == t && (e.id ? (aaa.bbb(c).ddd(e).fff(g, " ++
                "qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq), h) : (u(++n), (t " ++
                "= n.toString()))), t;\n" ++
                "}\n",
            .wanted =
            \\function f() {
            \\    return (
            \\        null == t &&
            \\            (e.id
            \\                ? (aaa
            \\                      .bbb(c)
            \\                      .ddd(e)
            \\                      .fff(g, qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq),
            \\                  h)
            \\                : (u(++n), (t = n.toString()))),
            \\        t
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "x ? (aaa.bbb(c).ddd(e).fff(g, " ++
                "qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq), h) : y ? (a, b) : " ++
                "(aaa.bbb(c).ddd(e).fff(g, qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq), h);\n",
            .wanted =
            \\x
            \\    ? (aaa.bbb(c).ddd(e).fff(g, qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq), h)
            \\    : y
            \\      ? (a, b)
            \\      : (aaa.bbb(c).ddd(e).fff(g, qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq), h);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an assignment in a conditional branch keeps its chain on the line of the equals sign" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f() {\n" ++
                "    a.b ? (l = a.currentStyle.whiteSpace) : window.getComputedStyle && " ++
                "(l = document.defaultView.getComputedStyle(a, " ++
                "q).getPropertyValue(\"white-space\"));\n" ++
                "}\n",
            .wanted =
            \\function f() {
            \\    a.b
            \\        ? (l = a.currentStyle.whiteSpace)
            \\        : window.getComputedStyle &&
            \\          (l = document.defaultView
            \\              .getComputedStyle(a, q)
            \\              .getPropertyValue("white-space"));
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

test "a sequence as a branch takes one expression per line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "null == t && (e.id ? ((t = e.id), e.setAttribute(\"data-select2-id\", " ++
                "t)) : (e.setAttribute(\"data-select2-id\", ++n), (t = n.toString())));\n",
            .wanted =
            \\null == t &&
            \\    (e.id
            \\        ? ((t = e.id), e.setAttribute("data-select2-id", t))
            \\        : (e.setAttribute("data-select2-id", ++n), (t = n.toString())));
            \\
            ,
        },
        .{
            .source = "null == t && (e.id ? (aaaaaaa, bbbbbbbbbb(c), " ++
                "dddddddddqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq) : " ++
                "(e.setAttribute(\"data-select2-id\", ++n), (t = n.toString())));\n",
            .wanted =
            \\null == t &&
            \\    (e.id
            \\        ? (aaaaaaa,
            \\          bbbbbbbbbb(c),
            \\          dddddddddqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq)
            \\        : (e.setAttribute("data-select2-id", ++n), (t = n.toString())));
            \\
            ,
        },
        .{
            .source =
            \\function f() {
            \\    return null == t && (e.id ? (aa, // c
            \\ bb(c)) : (u(++n), (t = n.toString()))), t;
            \\}
            \\
            ,
            .wanted =
            \\function f() {
            \\    return (
            \\        null == t &&
            \\            (e.id
            \\                ? (aa, // c
            \\                  bb(c))
            \\                : (u(++n), (t = n.toString()))),
            \\        t
            \\    );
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

test "a conditional whose test starts with a parenthesis takes one pair of parentheses in JSX" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <div>\n" ++
                "{a ? (<Aaaaaaaaaaaaaaaaaaaaaaaaaaa original={renderResponse(expected)} " ++
                "modified={renderResponse(response)} />) : (b && c) || d ? (<Editor " ++
                "lineNumbers={false} languageId=\"markdown\" " ++
                "contents={renderResponse(request.response)} />) : " ++
                "(<div>{renderResponse(request.response)}</div>)}\n" ++
                "</div>;\n",
            .wanted =
            \\x = (
            \\    <div>
            \\        {a ? (
            \\            <Aaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\                original={renderResponse(expected)}
            \\                modified={renderResponse(response)}
            \\            />
            \\        ) : (b && c) || d ? (
            \\            <Editor
            \\                lineNumbers={false}
            \\                languageId="markdown"
            \\                contents={renderResponse(request.response)}
            \\            />
            \\        ) : (
            \\            <div>{renderResponse(request.response)}</div>
            \\        )}
            \\    </div>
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

test "a comment between operands stands at the level of the operand below it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f() {\n" ++
                "    return (\n" ++
                "        a.type === \"Pseudooooooooooo\" &&\n" ++
                "        ((b.name !== \"hassssssssssssssssssssssssss\" && (c.name !== " ++
                "\"nottttttttttttttttttttttt\" || c.args === null)) ||\n" ++
                "            // c\n" ++
                "            selector.args === null ||\n" ++
                "            d)\n" ++
                "    );\n" ++
                "}\n",
            .wanted =
            \\function f() {
            \\    return (
            \\        a.type === "Pseudooooooooooo" &&
            \\        ((b.name !== "hassssssssssssssssssssssssss" &&
            \\            (c.name !== "nottttttttttttttttttttttt" || c.args === null)) ||
            \\            // c
            \\            selector.args === null ||
            \\            d)
            \\    );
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

test "an angle cast in a conditional branch closes its parentheses once" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const result = selectedItemmmmmmmmmm ? " ++
                "(<LogLevelQuickPickItem>selectedItem).level ?? " ++
                "<LogChannelQuickPickItem>selectedItem : null;\n",
            .wanted =
            \\const result = selectedItemmmmmmmmmm
            \\    ? ((<LogLevelQuickPickItem>selectedItem).level ??
            \\      <LogChannelQuickPickItem>selectedItem)
            \\    : null;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comparison before a comment on its line breaks after the operator" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const x = a || " ++
                "editorGroupsServiceeeeeeeeeeeeeeee.partOptions.preventPinnedEditorCloseee" ++
                "eee === 'keyboardAndMouseeeeeeeeeeeeee'; // respect setting otherwise\n",
            .wanted =
            \\const x =
            \\    a ||
            \\    editorGroupsServiceeeeeeeeeeeeeeee.partOptions.preventPinnedEditorCloseeeeee ===
            \\        "keyboardAndMouseeeeeeeeeeeeee"; // respect setting otherwise
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an arrow function with type parameters stays on the line of the equals sign" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const resolveInput = <T extends tt.server.protocol.FileRequestArgs " ++
                "& tt.server.protocol.Location & { a?: number; b?: number }>(args: T) => {\n" ++
                "    a;\n" ++
                "};\n",
            .wanted =
            \\const resolveInput = <
            \\    T extends tt.server.protocol.FileRequestArgs &
            \\        tt.server.protocol.Location & { a?: number; b?: number },
            \\>(
            \\    args: T,
            \\) => {
            \\    a;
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

test "parentheses around the whole content of a JSX hole are dropped" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <a>{c ? <b>{(a.length > 0 && " ++
                "<Xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx " ++
                "documentContext={this.props.documentContext} " ++
                "executedCells={executedCells} />)}</b> : d}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {c ? (
            \\            <b>
            \\                {a.length > 0 && (
            \\                    <Xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
            \\                        documentContext={this.props.documentContext}
            \\                        executedCells={executedCells}
            \\                    />
            \\                )}
            \\            </b>
            \\        ) : (
            \\            d
            \\        )}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = c ? <>{\n" ++
                "(a.length > 0 && <Xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx " ++
                "documentContext={this.props.documentContext} executedCells={executedCells} />\n" ++
                ")\n" ++
                "}</> : d;\n",
            .wanted =
            \\x = c ? (
            \\    <>
            \\        {a.length > 0 && (
            \\            <Xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
            \\                documentContext={this.props.documentContext}
            \\                executedCells={executedCells}
            \\            />
            \\        )}
            \\    </>
            \\) : (
            \\    d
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

test "an arrow that returns an element breaks in a child and not in an attribute value" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <a b={a.map((b) => <X key={b} />)} />;\n",
            .wanted = "x = <a b={a.map((b) => <X key={b} />)} />;\n",
        },
        .{
            .source = "x = <a>{a?.map((b) => <X key={b} />)}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {a?.map((b) => (
            \\            <X key={b} />
            \\        ))}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>{...a.map((b) => <X key={b} />)}</a>;\n",
            .wanted = "x = <a>{...a.map((b) => <X key={b} />)}</a>;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_tsx(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a member or chain in an array as a branch is measured from the mark of the branch" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A {\n" ++
                "\tb() {\n" ++
                "\t\tconst raws = this._raw ? Array.isArray(this._raw) ? [...this._raw] : " ++
                "[this._raw] : [this];\n" ++
                "\t}\n" ++
                "}\n",
            .wanted =
            \\class A {
            \\    b() {
            \\        const raws = this._raw
            \\            ? Array.isArray(this._raw)
            \\                ? [...this._raw]
            \\                : [this._raw]
            \\            : [this];
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A {\n" ++
                "\tb() {\n" ++
                "\t\tconst raws = this._rawqqqqqqq ? Array.isArray(this._raw) ? " ++
                "[...this._raw] : [this._raw] : [this];\n" ++
                "\t}\n" ++
                "}\n",
            .wanted =
            \\class A {
            \\    b() {
            \\        const raws = this._rawqqqqqqq
            \\            ? Array.isArray(this._raw)
            \\                ? [...this._raw]
            \\                : [this._raw]
            \\            : [this];
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A {\n" ++
                "\tb() {\n" ++
                "\t\tconst raws = this._rawqqqqqqqqqq ? Array.isArray(this._raw) ? " ++
                "[...this._raw] : [a.b(c).d(e).f(g)] : [this];\n" ++
                "\t}\n" ++
                "}\n",
            .wanted =
            \\class A {
            \\    b() {
            \\        const raws = this._rawqqqqqqqqqq
            \\            ? Array.isArray(this._raw)
            \\                ? [...this._raw]
            \\                : [a.b(c).d(e).f(g)]
            \\            : [this];
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A {\n" ++
                "\tb() {\n" ++
                "\t\traws = this._rawqqqqqqqqqqqqq ? Array.isArray(this._raw) ? " ++
                "[...this._raw] : [this._raw] : [this];\n" ++
                "\t}\n" ++
                "}\n",
            .wanted =
            \\class A {
            \\    b() {
            \\        raws = this._rawqqqqqqqqqqqqq
            \\            ? Array.isArray(this._raw)
            \\                ? [...this._raw]
            \\                : [this._raw]
            \\            : [this];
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

test "a function argument is measured from the last line of a callee that breaks" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export const z = 1;\n" ++
                "(0, (aaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb()).d" ++
                "efault)(function (data) {\n" ++
                "aaa.bbb(c).ddd(e).fff(g, " ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddddddddd);\n" ++
                "});\n",
            .wanted = "export const z = 1;\n" ++
                "(0,\n" ++
                "(aaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb())\n" ++
                "    .default)(function (data) {\n" ++
                "    aaa.bbb(c).ddd(e).fff(g, " ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddddddddd);\n" ++
                "});\n",
        },
        .{
            .source = "export const z = 1;\n" ++
                "(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb()).default" ++
                "(function (data) {\n" ++
                "aaa.bbb(c).ddd(e).fff(g, " ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddddddddd);\n" ++
                "});\n",
            .wanted = "export const z = 1;\n" ++
                "(\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb()\n" ++
                ").default(function (data) {\n" ++
                "    aaa.bbb(c).ddd(e).fff(g, " ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddddddddd);\n" ++
                "});\n",
        },
        .{
            .source = "export const z = 1;\n" ++
                "(0, (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "b()).default)(function (data) {\n" ++
                "aaa.bbb(c).ddd(e).fff(g, " ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddddddddd);\n" ++
                "});\n",
            .wanted = "export const z = 1;\n" ++
                "(0,\n" ++
                "(\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||\n" ++
                "    " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb()\n" ++
                ").default)(function (data) {\n" ++
                "    aaa.bbb(c).ddd(e).fff(g, " ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddddddddd);\n" ++
                "});\n",
        },
        .{
            .source = "export const z = 1;\n" ++
                "(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb())(function (data) {\n" ++
                "aaa.bbb(c).ddd(e).fff(g, " ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddddddddd);\n" ++
                "});\n",
            .wanted = "export const z = 1;\n" ++
                "(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb())(\n" ++
                "    function (data) {\n" ++
                "        aaa.bbb(c)\n" ++
                "            .ddd(e)\n" ++
                "            .fff(g, " ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddddddddd);\n" ++
                "    },\n" ++
                ");\n",
        },
        .{
            .source = "export const z = 1;\n" ++
                "foo((0, (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb()).default)(function (data) {\n" ++
                "aaa.bbb(c).ddd(e).fff(g, " ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddddd);\n" ++
                "}));\n",
            .wanted = "export const z = 1;\n" ++
                "foo(\n" ++
                "    (0,\n" ++
                "    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb())\n" ++
                "        .default)(function (data) {\n" ++
                "        aaa.bbb(c).ddd(e).fff(g, " ++
                "ddddddddddddddddddddddddddddddddddddddddddddddddddddd);\n" ++
                "    }),\n" ++
                ");\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a called sequence of a property stays on the line of its key" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export const z = 1;\n" ++
                "x = { a: (0, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.defa" ++
                "ult)(a, b) };\n",
            .wanted = "export const z = 1;\n" ++
                "x = {\n" ++
                "    a: (0,\n" ++
                "    " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.defa" ++
                "ult)(a, b),\n" ++
                "};\n",
        },
        .{
            .source = "export const z = 1;\n" ++
                "x = { a: (0, (a || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb()).default)(" ++
                "function () { x; }) };\n",
            .wanted =
            \\export const z = 1;
            \\x = {
            \\    a: (0,
            \\    (a || bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb()).default)(
            \\        function () {
            \\            x;
            \\        },
            \\    ),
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

test "a comparison in an arrow body below its arrow counts that level once" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export const z = 1;\n" ++
                "abc(() => foo.bar(function () {\n" ++
                "if (sss === " ++
                "t(ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd)) { " ++
                "x(); }\n" ++
                "}));\n",
            .wanted = "export const z = 1;\n" ++
                "abc(() =>\n" ++
                "    foo.bar(function () {\n" ++
                "        if (\n" ++
                "            sss === " ++
                "t(ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd)\n" ++
                "        ) {\n" ++
                "            x();\n" ++
                "        }\n" ++
                "    }),\n" ++
                ");\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a chain in a function of a branch counts the columns of the branch" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\export const z = 1;
            \\x ? foo(function () {
            \\aaa.bbb(c).ddd(e).fff(g, dddddddddddddddddddddddddddddddddddddddddddddddddddd);
            \\}) : c;
            \\
            ,
            .wanted =
            \\export const z = 1;
            \\x
            \\    ? foo(function () {
            \\          aaa.bbb(c)
            \\              .ddd(e)
            \\              .fff(g, dddddddddddddddddddddddddddddddddddddddddddddddddddd);
            \\      })
            \\    : c;
            \\
            ,
        },
        .{
            .source =
            \\export const z = 1;
            \\x ? c : z ? d : foo(function () {
            \\aaa.bbb(c).ddd(e).fff(g, ddddddddddddddddddddddddddddddddddddddddddddddddddd);
            \\});
            \\
            ,
            .wanted =
            \\export const z = 1;
            \\x
            \\    ? c
            \\    : z
            \\      ? d
            \\      : foo(function () {
            \\            aaa.bbb(c)
            \\                .ddd(e)
            \\                .fff(g, ddddddddddddddddddddddddddddddddddddddddddddddddddd);
            \\        });
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment behind the comma of an element in parentheses stays on its line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = {\n  b: (\n    <b>L</b>\n  ), /* d */\n  c: 3,\n};\n",
            .wanted = "x = {\n    b: <b>L</b> /* d */,\n    c: 3,\n};\n",
        },
        .{
            .source = "f(\n  /* c */\n(\n    <b>L</b>\n  ), /* d */\n  c,\n);\n",
            .wanted = "f(\n    /* c */\n    <b>L</b> /* d */,\n    c,\n);\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a line comment behind the last argument keeps a commented arrow body from the hug" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "foo(() => // c\n{\n  a;\n}\n// d\n);\n",
            .wanted =
            \\foo(
            \\    () =>
            \\        // c
            \\        {
            \\            a;
            \\        },
            \\    // d
            \\);
            \\
            ,
        },
        .{
            .source = "foo(a, (p: T): U => \n/* c */\n{\n  a;\n}\n// d\n// e\n);\n",
            .wanted =
            \\foo(
            \\    a,
            \\    (p: T): U =>
            \\        /* c */
            \\        {
            \\            a;
            \\        },
            \\    // d
            \\    // e
            \\);
            \\
            ,
        },
        .{
            .source = "foo(() => (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ? " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)\n" ++
                "// d\n" ++
                ");\n",
            .wanted =
            \\foo(
            \\    () =>
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\            ? bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\            : bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    // d
            \\);
            \\
            ,
        },
        .{
            .source = "foo((p) => \n// c\n(q) => {\n  a;\n}\n// d\n);\n",
            .wanted =
            \\foo(
            \\    (p) =>
            \\        // c
            \\        (q) => {
            \\            a;
            \\        },
            \\    // d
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

test "an operand of a conditional inside parentheses never takes the bar of a union" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x(c?0:(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa==bbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "b?aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(qe,oe):1073741823)|0);\n",
            .wanted =
            \\x(
            \\    c
            \\        ? 0
            \\        : (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa == bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\              ? aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(qe, oe)
            \\              : 1073741823) | 0,
            \\);
            \\
            ,
        },
        .{
            .source = "if((oe=c?0:(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa==bbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbb?aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(qe,oe):1073741823)|0)){a}\n",
            .wanted =
            \\if (
            \\    (oe = c
            \\        ? 0
            \\        : (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa == bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\              ? aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(qe, oe)
            \\              : 1073741823) | 0)
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "if(oe=c?0:(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa==bbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb?aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(qe,oe):1073741823)|0,b){a}\n",
            .wanted =
            \\if (
            \\    ((oe = c
            \\        ? 0
            \\        : (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa == bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\              ? aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(qe, oe)
            \\              : 1073741823) | 0),
            \\    b)
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "if(oe=c?0:(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)|0,b){a}\n",
            .wanted = "if (\n" ++
                "    ((oe = c\n" ++
                "        ? 0\n" ++
                "        : " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaa |\n" ++
                "          0),\n" ++
                "    b)\n" ++
                ") {\n" ++
                "    a;\n" ++
                "}\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "if (c ? 0 : (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa == " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ? aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(q) : 1) " ++
                "| 0) {\n" ++
                "  a;\n" ++
                "}\n",
            .wanted =
            \\if (
            \\    c
            \\        ? 0
            \\        : (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa == bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\              ? aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(q)
            \\              : 1) | 0
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment before the return type of a curried arrow keeps one comma behind the call" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "foo((p) => (q) /* c */ : R => " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "cccccccccccccccccccccccccccccc));\n",
            .wanted =
            \\foo(
            \\    (p) =>
            \\        (q) /* c */: R =>
            \\            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(
            \\                bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\                cccccccccccccccccccccccccccccc,
            \\            ),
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

test "a callee whose member starts a line settles at any length of the member" {
    const name: [90]u8 = @splat('n');

    try expect_settled("(0, aaa // c\n." ++ &name ++ ")(function () {\n  a;\n});\n");
    try expect_settled("(0, (a || b()) /* c */\n." ++ &name ++ ")(function () {\n  a;\n});\n");
}

test "a curried arrow with comments around its arrows keeps one comma behind it" {
    try expect_settled("foo((p) => (q) /* e */ =>\n// c\n{\n  a;\n},);\n");
    try expect_settled("foo((p) => /* e */ (q) /* e */ =>\n// c\n{\n  a;\n},);\n");
    try expect_settled("foo((p) => async /* e */ (q) =>\n// c\n{\n  a;\n});\n");
    try expect_settled("foo((p) => async /* e */ q =>\n// c\n{\n  a;\n});\n");
}

test "a comment between a trailing comma of the parameters and the body keeps the function" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f(\n    a = b,\n) /* c */ {}\n",
            .wanted = "function f(a = b) /* c */ {}\n",
        },
        .{
            .source = "function f(a = b,) /* c */ {}\n",
            .wanted = "function f(a = b) /* c */ {}\n",
        },
        .{
            .source = "(function (\n    a = b,\n) /* c */ {});\n",
            .wanted = "(function (a = b) /* c */ {});\n",
        },
        .{
            .source = "function f(\n    z,\n    a = b,\n) /* c */ {}\n",
            .wanted = "function f(z, a = b) /* c */ {}\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f(\n    a: T = b,\n) /* c */ {}\n",
            .wanted = "function f(a: T = b) /* c */ {}\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a conditional below a line comment behind the colon of its key" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = {\n  mmmmmmmmmmmmmmmmmmmm: // c\n    c ? d : e,\n};\n",
            .wanted = "x = {\n    mmmmmmmmmmmmmmmmmmmm: // c\n        c ? d : e,\n};\n",
        },
        .{
            .source = "x = {\n" ++
                "  mmmmmmmmmmmmmmmmmmmm: // c\n" ++
                "    // d\n" ++
                "    c ? aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa : " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
                "};\n",
            .wanted =
            \\x = {
            \\    mmmmmmmmmmmmmmmmmmmm: // c
            \\        // d
            \\        c
            \\            ? aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\            : bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\};
            \\
            ,
        },
        .{
            .source = "x = {\n" ++
                "  mmmmmmmmmmmmmmmmmmmm: // c\n" ++
                "    c.d(e) ? aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa : " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
                "};\n",
            .wanted =
            \\x = {
            \\    mmmmmmmmmmmmmmmmmmmm: // c
            \\        c.d(e)
            \\            ? aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\            : bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\};
            \\
            ,
        },
        .{
            .source = "x = { " ++
                "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn: // c\n" ++
                " c ? a | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa : a };\n",
            .wanted =
            \\x = {
            \\    nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn: // c
            \\        c
            \\            ? a |
            \\              aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
            \\              bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\            : a,
            \\};
            \\
            ,
        },
        .{
            .source = "x = { " ++
                "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn: // c\n" ++
                " c ? aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa : " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + /* c */ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa };\n",
            .wanted =
            \\x = {
            \\    nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn: // c
            \\        c
            \\            ? aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\            : bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + /* c */ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\};
            \\
            ,
        },
        .{
            .source = "x = { " ++
                "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn: // c\n" ++
                " c ? f(a) : f(b, /* c */ " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) };\n",
            .wanted = "x = {\n" ++
                "    nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn: // c\n" ++
                "        c\n" ++
                "            ? f(a)\n" ++
                "            : f(\n" ++
                "                  b,\n" ++
                "                  /* c */ " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
                "              ),\n" ++
                "};\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a bracket that is dropped may end its line with a blank, a tab, or a carriage return" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export default (\n  <b />\n) \n\nfoo();\n",
            .wanted = "export default <b />;\n\nfoo();\n",
        },
        .{
            .source = "const a = (\n  <b />\n)\t\nfoo();\n",
            .wanted = "const a = <b />;\nfoo();\n",
        },
        .{
            .source = "function f() {\n  return (\n    <b />\n  ) \n}\n",
            .wanted = "function f() {\n    return <b />;\n}\n",
        },
        .{
            .source = "function f() {\n  return (\n    a\n  ) \n}\n",
            .wanted = "function f() {\n    return a;\n}\n",
        },
        .{
            .source = "a = (\r\n  b\r\n)\r\nc()\r\n",
            .wanted = "a = b;\nc();\n",
        },
        .{
            .source = "function f() {\r\n  return (\r\n    <b />\r\n  )\r\n}\r\n",
            .wanted = "function f() {\n    return <b />;\n}\n",
        },
        .{
            .source = "const a = () => (\r\n  <b />\r\n)\r\n\r\nfoo()\r\n",
            .wanted = "const a = () => <b />;\n\nfoo();\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a disjunction behind a comment takes no bar of a union" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "z = /* c */ a | b | " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n",
            .wanted =
            \\z =
            \\    /* c */ a |
            \\    b |
            \\    xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;
            \\
            ,
        },
        .{
            .source = "z =\n" ++
                "/* c */ a | b | " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n",
            .wanted =
            \\z =
            \\    /* c */ a |
            \\    b |
            \\    xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;
            \\
            ,
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "z = /* c */ a | b | " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;\n",
            .wanted =
            \\z =
            \\    /* c */ a |
            \\    b |
            \\    xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx;
            \\
            ,
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the return type of an arrow in a conditional branch behind a comment" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x(c ? (a):/* c */ AAAAAAAAAAAAAAAAAAAAAAAAAA | " ++
                "BBBBBBBBBBBBBBBBBBBBBBBBBB | CCCCCCCCCCCCCCCCCCCCCCCCCC => x : (a): " ++
                "AAAAAAAAAAAAAAAAAAAAAAAAAA | BBBBBBBBBBBBBBBBBBBBBBBBBB | " ++
                "CCCCCCCCCCCCCCCCCCCCCCCCCC => x);\n",
            .wanted =
            \\x(
            \\    c
            \\        ? (
            \\              a,
            \\          ): /* c */
            \\              | AAAAAAAAAAAAAAAAAAAAAAAAAA
            \\              | BBBBBBBBBBBBBBBBBBBBBBBBBB
            \\              | CCCCCCCCCCCCCCCCCCCCCCCCCC => x
            \\        : (
            \\              a,
            \\          ):
            \\              | AAAAAAAAAAAAAAAAAAAAAAAAAA
            \\              | BBBBBBBBBBBBBBBBBBBBBBBBBB
            \\              | CCCCCCCCCCCCCCCCCCCCCCCCCC => x,
            \\);
            \\
            ,
        },
        .{
            .source = "x(c ? (a):/* c */ A => x : b);\n",
            .wanted = "x(c ? (a): /* c */ A => x : b);\n",
        },
        .{
            .source = "x(c ? (a):/* c */ " ++
                "AAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCC" ++
                "CCCCC => x : b);\n",
            .wanted = "x(\n" ++
                "    c\n" ++
                "        ? (\n" ++
                "              a,\n" ++
                "          ): /* c */ " ++
                "AAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCC" ++
                "CCCCC =>\n" ++
                "              x\n" ++
                "        : b,\n" ++
                ");\n",
        },
        .{
            .source = "x(c ? (a): `a${B}` => x : (a): \"a\" | 1 => y);\n",
            .wanted = "x(c ? (a): `a${B}` => x : (a): \"a\" | 1 => y);\n",
        },
        .{
            .source = "x(c ? (a): (A extends B ? C : D) => x : (a): A => y);\n",
            .wanted = "x(c ? (a): A extends B ? C : D => x : (a): A => y);\n",
        },
        .{
            .source = "x(c ? (a):/* c */\n" ++
                " AAAAAAAAAAAAAAAAAAAAAAAAAA | BBBBBBBBBBBBBBBBBBBBBBBBBB | " ++
                "CCCCCCCCCCCCCCCCCCCCCCCCCC => x : (a): AAAAAAAAAAAAAAAAAAAAAAAAAA | " ++
                "BBBBBBBBBBBBBBBBBBBBBBBBBB | CCCCCCCCCCCCCCCCCCCCCCCCCC => x);\n",
            .wanted =
            \\x(
            \\    c
            \\        ? (
            \\              a,
            \\          ): /* c */
            \\              | AAAAAAAAAAAAAAAAAAAAAAAAAA
            \\              | BBBBBBBBBBBBBBBBBBBBBBBBBB
            \\              | CCCCCCCCCCCCCCCCCCCCCCCCCC => x
            \\        : (
            \\              a,
            \\          ):
            \\              | AAAAAAAAAAAAAAAAAAAAAAAAAA
            \\              | BBBBBBBBBBBBBBBBBBBBBBBBBB
            \\              | CCCCCCCCCCCCCCCCCCCCCCCCCC => x,
            \\);
            \\
            ,
        },
        .{
            .source = "x((a) => c ? (aaaaaaaaaaaaaaaaa): /** c */ (() => " ++
                "AAAAAAAAAAAAAAAAAAAAAAAAAA) | " ++
                "BBBBBBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCCCCCCC => x : (a): (() => " ++
                "AAAAAAAAAAAAAAAAAAAAAAAAAA) | " ++
                "BBBBBBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCCCCCCC => x);\n",
            .wanted =
            \\x((a) =>
            \\    c
            \\        ? (
            \\              aaaaaaaaaaaaaaaaa,
            \\          ): /** c */
            \\              | (() => AAAAAAAAAAAAAAAAAAAAAAAAAA)
            \\              | BBBBBBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCCCCCCC => x
            \\        : (
            \\              a,
            \\          ):
            \\              | (() => AAAAAAAAAAAAAAAAAAAAAAAAAA)
            \\              | BBBBBBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCCCCCCC => x,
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

test "a comment inside brackets of a type that are dropped" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = c ? 0 : (a: (() => " ++
                "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA /* c */) | " ++
                "BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB) => x;\n",
            .wanted =
            \\x = c
            \\    ? 0
            \\    : (
            \\          a:
            \\              | (() => AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA) /* c */
            \\              | BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB,
            \\      ) => x;
            \\
            ,
        },
        .{
            .source =
            \\x = c ? 0 : (a: (() => AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
            \\/* c */
            \\) // c
            \\ | BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB) => x;
            \\
            ,
            .wanted =
            \\x = c
            \\    ? 0
            \\    : (
            \\          a:
            \\              | (() => AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA)
            \\              /* c */ // c
            \\              | BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB,
            \\      ) => x;
            \\
            ,
        },
        .{
            .source =
            \\x = c ? 0 : (a: (AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
            \\/* c */
            \\) // c
            \\ | BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB) => x;
            \\
            ,
            .wanted =
            \\x = c
            \\    ? 0
            \\    : (
            \\          a:
            \\              | AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
            \\              /* c */ // c
            \\              | BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB,
            \\      ) => x;
            \\
            ,
        },
        .{
            .source = "interface A { f(a): (A // c\n); b: C }\n",
            .wanted = "interface A {\n    f(a): A; // c\n    b: C;\n}\n",
        },
        .{
            .source = "interface A { f: (A // c\n); b: C }\n",
            .wanted = "interface A {\n    f: A; // c\n    b: C;\n}\n",
        },
        .{
            .source = "type A = { f(a): (A // c\n); b: C }\n",
            .wanted = "type A = {\n    f(a): A; // c\n    b: C;\n};\n",
        },
        .{
            .source = "interface A { f(a): (A // c\n); b: C }\n",
            .wanted = "interface A {\n    f(a): A; // c\n    b: C;\n}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an operand below its prefix operator or keyword joins it" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export default\n  a;\n",
            .wanted = "export default a;\n",
        },
        .{
            .source = "export default (\n  a\n);\n",
            .wanted = "export default a;\n",
        },
        .{
            .source = "export default (\n  a\n)\n",
            .wanted = "export default a;\n",
        },
        .{
            .source = "!\n  a;\n",
            .wanted = "!a;\n",
        },
        .{
            .source = "-\n  a;\n",
            .wanted = "-a;\n",
        },
        .{
            .source = "void\n  a;\n",
            .wanted = "void a;\n",
        },
        .{
            .source = "import d from 'd';\nawait\n a;\n",
            .wanted = "import d from \"d\";\nawait a;\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function* f() { yield (\na) }\n",
            .wanted = "function* f() {\n    yield a;\n}\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a method named like a jump does not take the next member as its operand" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { throw() { a; } in() { c; } }\n",
            .wanted =
            \\class A {
            \\    throw() {
            \\        a;
            \\    }
            \\    in() {
            \\        c;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { return() { a; } in() { c; } }\n",
            .wanted =
            \\class A {
            \\    return() {
            \\        a;
            \\    }
            \\    in() {
            \\        c;
            \\    }
            \\}
            \\
            ,
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { throw() { a; } in() { c; } }\n",
            .wanted =
            \\class A {
            \\    throw() {
            \\        a;
            \\    }
            \\    in() {
            \\        c;
            \\    }
            \\}
            \\
            ,
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment or a blank between a callee and its parentheses keeps the chain" {
    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\const gitHubInfo = provider.getSessions().workspace.get// c
            \\()!.folders.gitRepository.gitHubInfo;
            \\
            ,
            .wanted =
            \\const gitHubInfo = provider.getSessions().workspace.get(
            \\    // c
            \\)!.folders.gitRepository.gitHubInfo;
            \\
            ,
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\const a = provider.getSessions().workspace.get// c
            \\().folders.gitRepository.gitHubInfoAAAAAAAAAAAAA;
            \\
            ,
            .wanted =
            \\const a = provider.getSessions().workspace.get(
            \\    // c
            \\).folders.gitRepository.gitHubInfoAAAAAAAAAAAAA;
            \\
            ,
        },
        .{
            .source =
            \\a = provider.getSessions().workspace.get// c
            \\().folders.gitRepository.gitHubInfoAAAAAAAAAAAAA;
            \\
            ,
            .wanted =
            \\a = provider.getSessions().workspace.get(
            \\    // c
            \\).folders.gitRepository.gitHubInfoAAAAAAAAAAAAA;
            \\
            ,
        },
        .{
            .source =
            \\const a = provider.getSessions().workspace.get (
            \\// c
            \\).folders.gitRepository.gitHubInfoAAAAAAAAAAAAA;
            \\
            ,
            .wanted =
            \\const a = provider.getSessions().workspace.get(
            \\    // c
            \\).folders.gitRepository.gitHubInfoAAAAAAAAAAAAA;
            \\
            ,
        },
        .{
            .source =
            \\const a = provider.getSessions().workspace.get ( // c
            \\).folders.gitRepository.gitHubInfoAAAAAAAAAAAAA;
            \\
            ,
            .wanted =
            \\const a = provider.getSessions().workspace.get(
            \\    // c
            \\).folders.gitRepository.gitHubInfoAAAAAAAAAAAAA;
            \\
            ,
        },
        .{
            .source = "const a = provider.getSessions().workspace.get (  " ++
                "a).folders.gitRepository.gitHubInfoAAAAAAAAAAAAA;\n",
            .wanted =
            \\const a = provider.getSessions().workspace.get(a).folders
            \\    .gitRepository.gitHubInfoAAAAAAAAAAAAA;
            \\
            ,
        },
        .{
            .source = "const a = provider.getSessions " ++
                "().workspace.get(a).folders.gitRepository.gitHubInfoAAAAAAAAAAAAA;\n",
            .wanted =
            \\const a = provider.getSessions().workspace.get(a).folders
            \\    .gitRepository.gitHubInfoAAAAAAAAAAAAA;
            \\
            ,
        },
        .{
            .source =
            \\const a = provider
            \\ . getSessions ( )
            \\ . workspace
            \\ . get ( a )
            \\ . folders
            \\ . gitRepository
            \\ . gitHubInfoAAAAAAAAAAAAA ;
            \\
            ,
            .wanted =
            \\const a = provider.getSessions().workspace.get(a).folders
            \\    .gitRepository.gitHubInfoAAAAAAAAAAAAA;
            \\
            ,
        },
        .{
            .source = "a.b (c).d (e).f (() => g);\n",
            .wanted = "a.b(c)\n    .d(e)\n    .f(() => g);\n",
        },
        .{
            .source = "if (a.b (c).d (e).f (() => g)) { z; }\n",
            .wanted =
            \\if (
            \\    a
            \\        .b(c)
            \\        .d(e)
            \\        .f(() => g)
            \\) {
            \\    z;
            \\}
            \\
            ,
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment that ends a line before the bar of a union stays with its member" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = (c ? 0 : (a?: (AAAAAAAAAAAAAAAAAAAAAAAAAA | " ++
                "BBBBBBBBBBBBBBBBBBBBBBBBBB)[] /* c */| CCCCCCCCCCCCCCCCCCCCCCCCCC) => x);\n",
            .wanted =
            \\x = c
            \\    ? 0
            \\    : (
            \\          a?:
            \\              | (AAAAAAAAAAAAAAAAAAAAAAAAAA | BBBBBBBBBBBBBBBBBBBBBBBBBB)[] /* c */
            \\              | CCCCCCCCCCCCCCCCCCCCCCCCCC,
            \\      ) => x;
            \\
            ,
        },
        .{
            .source = "x = [c ? 0 : ((a: (AAAAAAAAAAAAAAAAAAAAAAAAAA | " ++
                "BBBBBBBBBBBBBBBBBBBBBBBBBB)[] /** c */ | CCCCCCCCCCCCCCCCCCCCCCCCCC) => " ++
                "x) || d];\n",
            .wanted = "x = [\n" ++
                "    c\n" ++
                "        ? 0\n" ++
                "        : ((\n" ++
                "              a:\n" ++
                "                  | (AAAAAAAAAAAAAAAAAAAAAAAAAA | " ++
                "BBBBBBBBBBBBBBBBBBBBBBBBBB)[] /** c */\n" ++
                "                  | CCCCCCCCCCCCCCCCCCCCCCCCCC,\n" ++
                "          ) => x) || d,\n" ++
                "];\n",
        },
        .{
            .source = "x((/* c */a) => c ? 0 : ((a: " ++
                "AAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCC" ++
                "CCCCC/* c */ | null) => x));\n",
            .wanted = "x((/* c */ a) =>\n" ++
                "    c\n" ++
                "        ? 0\n" ++
                "        : (\n" ++
                "              a:\n" ++
                "                  | " ++
                "AAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCC" ++
                "CCCCC /* c */\n" ++
                "                  | null,\n" ++
                "          ) => x,\n" ++
                ");\n",
        },
        .{
            .source = "x = { a: c ? 0 // c\n" ++
                " : (a: AAAAAAAAAAAAAAAAAAAAAAAAAA | BBBBBBBBBBBBBBBBBBBBBBBBBB/** c */  " ++
                "| CCCCCCCCCCCCCCCCCCCCCCCCCC = z) => x };\n",
            .wanted =
            \\x = {
            \\    a: c
            \\        ? 0 // c
            \\        : (
            \\              a:
            \\                  | AAAAAAAAAAAAAAAAAAAAAAAAAA
            \\                  | BBBBBBBBBBBBBBBBBBBBBBBBBB /** c */
            \\                  | CCCCCCCCCCCCCCCCCCCCCCCCCC = z,
            \\          ) => x,
            \\};
            \\
            ,
        },
        .{
            .source = "x = { a: c ? 0 : (a:/* c\n" ++
                " * d\n" ++
                " */ (AAAAAAAAAAAAAAAAAAAAAAAAAA | BBBBBBBBBBBBBBBBBBBBBBBBBB)[] | " ++
                "CCCCCCCCCCCCCCCCCCCCCCCCCC = z) => x };\n",
            .wanted =
            \\x = {
            \\    a: c
            \\        ? 0
            \\        : (
            \\              a: /* c
            \\               * d
            \\               */
            \\                  | (AAAAAAAAAAAAAAAAAAAAAAAAAA | BBBBBBBBBBBBBBBBBBBBBBBBBB)[]
            \\                  | CCCCCCCCCCCCCCCCCCCCCCCCCC = z,
            \\          ) => x,
            \\};
            \\
            ,
        },
        .{
            .source =
            \\x = c
            \\    ? 0
            \\    : (
            \\          a?:
            \\              | (AAAAAAAAAAAAAAAAAAAAAAAAAA | BBBBBBBBBBBBBBBBBBBBBBBBBB)[] /* c */
            \\              | CCCCCCCCCCCCCCCCCCCCCCCCCC,
            \\      ) => x;
            \\
            ,
            .wanted =
            \\x = c
            \\    ? 0
            \\    : (
            \\          a?:
            \\              | (AAAAAAAAAAAAAAAAAAAAAAAAAA | BBBBBBBBBBBBBBBBBBBBBBBBBB)[] /* c */
            \\              | CCCCCCCCCCCCCCCCCCCCCCCCCC,
            \\      ) => x;
            \\
            ,
        },
        .{
            .source = "function f(\n    a: b /* c */\n     | c,\n    d: d,\n) {}\n",
            .wanted = "function f(a: b /* c */ | c, d: d) {}\n",
        },
        .{
            .source =
            \\class A { constructor(
            \\    private a: b /* c */
            \\     | c,
            \\    d: d
            \\) {} }
            \\
            ,
            .wanted =
            \\class A {
            \\    constructor(
            \\        private a: b /* c */ | c,
            \\        d: d,
            \\    ) {}
            \\}
            \\
            ,
        },
        .{
            .source = "type A = [\n    a /* c */\n     | c,\n    d,\n];\n",
            .wanted = "type A = [a /* c */ | c, d];\n",
        },
        .{
            .source = "function f(\n    a: b /* c */\n    | c\n) {}\n",
            .wanted = "function f(a: b /* c */ | c) {}\n",
        },
        .{
            .source = "type A = [\n    b /* c */\n   | c   \n];\n",
            .wanted = "type A = [b /* c */ | c];\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a yield keeps the parentheses that hold its operand below a comment" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function* f() {\n  yield ( // c\n  a);\n}\n",
            .wanted = "function* f() {\n    yield (\n        // c\n        a\n    );\n}\n",
        },
        .{
            .source = "function* f() {\n  a = yield (\n  /* c */\n  b + c);\n}\n",
            .wanted = "function* f() {\n" ++
                "    a = yield (\n" ++
                "        /* c */\n" ++
                "        b + c\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "function* f() {\n  yield (\n    // c\n    b, c);\n}\n",
            .wanted = "function* f() {\n    yield (\n        // c\n        b, c\n    );\n}\n",
        },
        .{
            .source = "function* f() {\n  yield (\n    // c\n    <b />\n  );\n}\n",
            .wanted = "function* f() {\n    yield (\n        // c\n        <b />\n    );\n}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a union of 1,000 members has one member on each line" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var wanted: std.ArrayList(u8) = .empty;
    defer wanted.deinit(gpa);

    try source.appendSlice(gpa, "export type Icon =");
    try wanted.appendSlice(gpa, "export type Icon =");

    for (0..1000) |index| {
        try source.print(gpa, "{s} \"a{d}\"", .{ if (index == 0) "" else " |", index });
        try wanted.print(gpa, "\n    | \"a{d}\"", .{index});
    }

    try source.appendSlice(gpa, ";\n");
    try wanted.appendSlice(gpa, ";\n");
    try expect_typescript(&.{ .source = source.items, .wanted = wanted.items });
}

test "a chain of 1,400 calls has one call on each line" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var wanted: std.ArrayList(u8) = .empty;
    defer wanted.deinit(gpa);

    try source.appendSlice(gpa, "x.m0(a)");
    try wanted.appendSlice(gpa, "x.m0(a)");

    for (1..1400) |index| {
        try source.print(gpa, ".m{d}(a)", .{index});
        try wanted.print(gpa, "\n    .m{d}(a)", .{index});
    }

    try source.appendSlice(gpa, ";\n");
    try wanted.appendSlice(gpa, ";\n");
    try expect_javascript(&.{ .source = source.items, .wanted = wanted.items });
}

test "a function whose return type has twelve members keeps its body one level in" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f(): A0<b, c> | A1<b, c> | A2<b, c> | A3<b, c> | A4<b, c> | A" ++
                "5<b, c> | A6<b, c> | A7<b, c> | A8<b, c> | A9<b, c> | A10<b, c> | A11<" ++
                "b, c> {\n    a();\n}\n",
            .wanted =
            \\function f():
            \\    | A0<b, c>
            \\    | A1<b, c>
            \\    | A2<b, c>
            \\    | A3<b, c>
            \\    | A4<b, c>
            \\    | A5<b, c>
            \\    | A6<b, c>
            \\    | A7<b, c>
            \\    | A8<b, c>
            \\    | A9<b, c>
            \\    | A10<b, c>
            \\    | A11<b, c> {
            \\    a();
            \\}
            \\
            ,
        },
        .{
            .source = "class K {\n    m(): A0<b, c> | A1<b, c> | A2<b, c> | A3<b, c> | A4<b, c" ++
                "> | A5<b, c> | A6<b, c> | A7<b, c> | A8<b, c> | A9<b, c> | A10<b, c> |" ++
                " A11<b, c> {\n        a();\n    }\n}\n",
            .wanted =
            \\class K {
            \\    m():
            \\        | A0<b, c>
            \\        | A1<b, c>
            \\        | A2<b, c>
            \\        | A3<b, c>
            \\        | A4<b, c>
            \\        | A5<b, c>
            \\        | A6<b, c>
            \\        | A7<b, c>
            \\        | A8<b, c>
            \\        | A9<b, c>
            \\        | A10<b, c>
            \\        | A11<b, c> {
            \\        a();
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "const k = {\n    m(): A0<b, c> | A1<b, c> | A2<b, c> | A3<b, c> | A4<b," ++
                " c> | A5<b, c> | A6<b, c> | A7<b, c> | A8<b, c> | A9<b, c> | A10<b, c>" ++
                " | A11<b, c> {\n        a();\n    },\n};\n",
            .wanted =
            \\const k = {
            \\    m():
            \\        | A0<b, c>
            \\        | A1<b, c>
            \\        | A2<b, c>
            \\        | A3<b, c>
            \\        | A4<b, c>
            \\        | A5<b, c>
            \\        | A6<b, c>
            \\        | A7<b, c>
            \\        | A8<b, c>
            \\        | A9<b, c>
            \\        | A10<b, c>
            \\        | A11<b, c> {
            \\        a();
            \\    },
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

test "a member of an interface with two comments before its semicolon has one semicolon" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "interface A { f(a): (A /* c */ // d\n); b: C }\n",
            .wanted = "interface A {\n    f(a): A /* c */; // d\n    b: C;\n}\n",
        },
        .{
            .source = "interface A { f(a): (A // c\n) /* e */; b: C }\n",
            .wanted = "interface A {\n    f(a): A /* e */; // c\n    b: C;\n}\n",
        },
        .{
            .source = "interface A { f(a): (A\n// c\n) /* e */; }\n",
            .wanted = "interface A {\n    f(a): A /* e */;\n    // c\n}\n",
        },
        .{
            .source = "interface A { f: (A /* c */) // e\n; b: C }\n",
            .wanted = "interface A {\n    f: A /* c */; // e\n    b: C;\n}\n",
        },
        .{
            .source = "type A = { f(a): (A // c\n) /* e */; b: C };\n",
            .wanted = "type A = {\n    f(a): A /* e */; // c\n    b: C;\n};\n",
        },
        .{
            .source = "class A { f: (A\n// c\n) /* e */; b: C }\n",
            .wanted = "class A {\n    f: A /* e */;\n    // c\n    b: C;\n}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a block comment that ends the line of a member leaves the type literal on one line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A = { f(a): A /* c */\nb: C };\n",
            .wanted = "type A = { f(a): A /* c */; b: C };\n",
        },
        .{
            .source = "type A = { f(a): A; /* c */ /* d */\nb: C };\n",
            .wanted = "type A = { f(a): A /* c */ /* d */; b: C };\n",
        },
        .{
            .source = "type A = { f(a): A; /* c */ };\n",
            .wanted = "type A = { f(a): A /* c */ };\n",
        },
        .{
            .source = "type A = {\nf(a): A; /* c */ };\n",
            .wanted = "type A = {\n    f(a): A /* c */;\n};\n",
        },
        .{
            .source = "function f(a: {\nf(a): A; /* c */\n/* d */ }) {}\n",
            .wanted = "function f(a: {\n    f(a): A /* c */;\n    /* d */\n}) {}\n",
        },
        .{
            .source = "function f(a: { f(a): A; /* c */ }) {}\n",
            .wanted = "function f(a: { f(a): A /* c */ }) {}\n",
        },
        .{
            .source = "type A = { f(a): A /* c */\n/* d */ };\n",
            .wanted = "type A = {\n    f(a): A /* c */;\n    /* d */\n};\n",
        },
        .{
            .source = "type A = { f(a): A /* c */\n// d\n};\n",
            .wanted = "type A = {\n    f(a): A /* c */;\n    // d\n};\n",
        },
        .{
            .source = "type A = { f(a): A /* c\n * d\n */\nb: C };\n",
            .wanted = "type A = {\n    f(a): A /* c\n     * d\n     */;\n    b: C;\n};\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a block comment behind the last comma of a type parameter list stands before the comma" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type X<A, B, /* c */> = a;\n",
            .wanted = "type X<A, B /* c */> = a;\n",
        },
        .{
            .source = "type X<A, B, /* c */\n> = a;\n",
            .wanted = "type X<A, B /* c */> = a;\n",
        },
        .{
            .source = "type X<A, B /* c */\n// d\n> = a;\n",
            .wanted = "type X<\n    A,\n    B /* c */,\n    // d\n> = a;\n",
        },
        .{
            .source = "type X<A, B /* c */\n/* d */> = a;\n",
            .wanted = "type X<\n    A,\n    B /* c */,\n    /* d */\n> = a;\n",
        },
        .{
            .source = "function f<A, B, /* c */\n/* d */>() {}\n",
            .wanted = "function f<\n    A,\n    B /* c */,\n    /* d */\n>() {}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a cast behind a bracket that is dropped stays on the line of its operand" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = (\nA\n) as B;\n",
            .wanted = "x = A as B;\n",
        },
        .{
            .source = "const x = (\n'a'\n) as const;\n",
            .wanted = "const x = \"a\" as const;\n",
        },
        .{
            .source = "function f() {\n  return (\nA\n) as B;\n}\n",
            .wanted = "function f() {\n    return A as B;\n}\n",
        },
        .{
            .source = "x = (\n[a, b]\n) as B | C;\n",
            .wanted = "x = [a, b] as B | C;\n",
        },
        .{
            .source = "x = (\nthis\n) as B as C;\n",
            .wanted = "x = this as B as C;\n",
        },
        .{
            .source = "const x = (\nA\n)!;\n",
            .wanted = "const x = A!;\n",
        },
        .{
            .source = "x = (\nA\n)!.b;\n",
            .wanted = "x = A!.b;\n",
        },
        .{
            .source = "x = (\nA\n)(b);\n",
            .wanted = "x = A(b);\n",
        },
        .{
            .source = "const x = (\nA\n)[b];\n",
            .wanted = "const x = A[b];\n",
        },
        .{
            .source = "const a = (\r\n  b\r\n) as C;\r\n",
            .wanted = "const a = b as C;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an assignment ends behind the names that follow a tagged template" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = new A()`b`.c;\n",
            .wanted = "x = new A()`b`.c;\n",
        },
        .{
            .source = "x = a.b(c).d(e)``.c.d;\n",
            .wanted = "x = a.b(c).d(e)``.c.d;\n",
        },
        .{
            .source = "x = a.b(c).d(e).f(g)`b`?.c;\n",
            .wanted = "x = a.b(c).d(e).f(g)`b`?.c;\n",
        },
        .{
            .source = "x = new A()`b b b b b b b b b b b b b b b b b b b b b b b b b b b " ++
                "b b b b b b b b b b b b b `.c.d;\n",
            .wanted = "x =\n" ++
                "    new A()`b b b b b b b b b b b b b b b b b b b b b b b b b b b b b b " ++
                "b b b b b b b b b b `\n" ++
                "        .c.d;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment in brackets that are dropped goes behind the cast it stood before" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = (A\n/* c\n * d\n */) as B;\n",
            .wanted = "x = A as B;\n/* c\n * d\n */\n",
        },
        .{
            .source = "x = (A\n/* c */\n) as B;\n",
            .wanted = "x = A as B;\n/* c */\n",
        },
        .{
            .source = "x = (A // c\n/* d */\n) as B;\n",
            .wanted = "x = A as B; // c\n/* d */\n",
        },
        .{
            .source = "x = (A // c\n\n/* d */\n) satisfies B;\n",
            .wanted = "x = A satisfies B; // c\n\n/* d */\n",
        },
        .{
            .source = "x = (A /* c */\n/* d */) as const;\n",
            .wanted = "x = A /* c */ as const;\n/* d */\n",
        },
        .{
            .source = "x = (A\n/* c\n * d\n */\n)!;\n",
            .wanted = "x = A!;\n/* c\n * d\n */\n",
        },
        .{
            .source = "function f() {\n    return (A // c\n/* d */\n) as B;\n}\n",
            .wanted = "function f() {\n    return A as B; // c\n    /* d */\n}\n",
        },
        .{
            .source = "if ((A\n/* c\n * d\n */\n) as B) b;\n",
            .wanted = "if (\n    A as B\n    /* c\n     * d\n     */\n)\n    b;\n",
        },
        .{
            .source = "x = (A /* c\n * d\n */) as B;\n",
            .wanted = "x = A as B /* c\n * d\n */;\n",
        },
        .{
            .source = "x = (A /* c\n * d\n */)!;\n",
            .wanted = "x = A! /* c\n * d\n */;\n",
        },
        .{
            .source = "function f() {\n    return (A /* c\n * d\n */ /* e */) satisfies B;\n}\n",
            .wanted =
            \\function f() {
            \\    return A satisfies B /* c
            \\     * d
            \\     */ /* e */;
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

test "a comment in brackets that are dropped goes behind a chain with one method call" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = (A // c\n).b;\n",
            .wanted = "x = A.b; // c\n",
        },
        .{
            .source = "x = (A\n/* c */).b;\n",
            .wanted = "x = A.b;\n/* c */\n",
        },
        .{
            .source = "x = (A\n// c\n)!.b;\n",
            .wanted = "x = A!.b;\n// c\n",
        },
        .{
            .source = "f((A // c\n).b);\n",
            .wanted = "f(\n    A.b, // c\n);\n",
        },
        .{
            .source = "if ((A // c\n)[b]) b;\n",
            .wanted = "if (\n    A[b] // c\n)\n    b;\n",
        },
        .{
            .source = "x = (A // c\n).b(c).d;\n",
            .wanted = "x = A.b(c).d; // c\n",
        },
        .{
            .source = "x = (A\n// c\n)(b)(c);\n",
            .wanted = "x = A(b)(c);\n// c\n",
        },
        .{
            .source = "x = (f(a)\n// c\n).b.c;\n",
            .wanted = "x = f(a).b.c;\n// c\n",
        },
        .{
            .source = "x = [(A // c\n).b(c), h];\n",
            .wanted = "x = [\n    A.b(c), // c\n    h,\n];\n",
        },
        .{
            .source = "x = { a: (A\n// c\n).b(c), h };\n",
            .wanted = "x = {\n    a: A.b(c),\n    // c\n    h,\n};\n",
        },
        .{
            .source = "x = (A // c\n).b.c;\n",
            .wanted = "x = A.b.c; // c\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment in brackets that are dropped before a constraint goes behind the constraint" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type X = (A // c\n) extends C ? D : E;\n",
            .wanted = "type X = A extends C // c\n    ? D\n    : E;\n",
        },
        .{
            .source = "type X = (A\n// c\n) extends C ? D : E;\n",
            .wanted = "type X = A extends C\n    ? // c\n      D\n    : E;\n",
        },
        .{
            .source = "type X = (A<B> // c\n// d\n) extends C ? D : E;\n",
            .wanted =
            \\type X =
            \\    A<B> extends C // c
            \\        ? // d
            \\          D
            \\        : E;
            \\
            ,
        },
        .{
            .source = "type X = (A<B>\n/* c */) extends C ? D : E;\n",
            .wanted = "type X = A<B> extends C ? /* c */ D : E;\n",
        },
        .{
            .source = "type X = (A | B /* c */\n/* d */) extends C ? D : E;\n",
            .wanted = "type X = A | B /* c */ extends C ? /* d */ D : E;\n",
        },
        .{
            .source = "type X = (A /* c\n * d\n */) extends C ? D : E;\n",
            .wanted = "type X = A extends C /* c\n * d\n */ ? D : E;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a semicolon behind a comment follows the arguments a constructor without brackets is given" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = new (a.b // c\n);\n",
            .wanted = "x = new a.b(); // c\n",
        },
        .{
            .source = "x = new (a.b\n// c\n);\ny;\n",
            .wanted = "x = new a.b();\n// c\ny;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a member named like a word of a declaration stands below its comment or decorator" {
    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\interface A {
            \\    /** c */
            \\    from: string;
            \\    a: B;
            \\    // d
            \\    from: C;
            \\}
            \\
            ,
            .wanted =
            \\interface A {
            \\    /** c */
            \\    from: string;
            \\    a: B;
            \\    // d
            \\    from: C;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\class A {
            \\    @readonly
            \\    @override
            \\    legs = 4;
            \\
            \\    @type
            \\    from = 1;
            \\}
            \\
            ,
            .wanted =
            \\class A {
            \\    @readonly
            \\    @override
            \\    legs = 4;
            \\
            \\    @type
            \\    from = 1;
            \\}
            \\
            ,
        },
        .{
            .source = "import { a, b }\nfrom \"x\";\nexport *\nfrom\n\"y\";\n",
            .wanted = "import { a, b } from \"x\";\nexport * from \"y\";\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = [\n    a, // c\n    from,\n    type,\n];\n",
            .wanted = "x = [\n    a, // c\n    from,\n    type,\n];\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment in brackets that end a file without a last line break" {
    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "!(a // c\n)",
            .wanted = "!(\n    a // c\n);\n",
        },
        .{
            .source = "(a // c\n).b",
            .wanted = "a.b; // c\n",
        },
        .{
            .source = "type X = (A // c\n)",
            .wanted = "type X = A; // c\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = (a // c\n)",
            .wanted = "x = a; // c\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a key of a type with arguments that ends below its bracket takes no comma" {
    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A = ComponentProps<typeof Button>[\n    \"onClick\"\n];\n",
            .wanted = "type A = ComponentProps<typeof Button>[\"onClick\"];\n",
        },
        .{
            .source = "type A = B<C>[number\n][];\nlet a: B<C>[\"d\"\n] = e;\n",
            .wanted = "type A = B<C>[number][];\nlet a: B<C>[\"d\"] = e;\n",
        },
        .{
            .source = "class A {\n    a: import(\"a\").B<C<D>>[\"d\"\n] = b;\n}\n",
            .wanted = "class A {\n    a: import(\"a\").B<C<D>>[\"d\"] = b;\n}\n",
        },
        .{
            .source = "function f(): A<B>[\"c\"\n] {}\n",
            .wanted = "function f(): A<B>[\"c\"] {}\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a > [0, 1\n];\n",
            .wanted = "x = a > [0, 1];\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a chain the source breaks at a dot keeps the layout of its assignment" {
    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\const aaaaaaaaaaaaaaaaa = bbbbbbbbbbbbbbbbb(ccccccccccccccccc)
            \\    .eeeeeeeeeeeeeeeee(fffffffffffffffffffff);
            \\
            ,
            .wanted =
            \\const aaaaaaaaaaaaaaaaa =
            \\    bbbbbbbbbbbbbbbbb(ccccccccccccccccc).eeeeeeeeeeeeeeeee(fffffffffffffffffffff);
            \\
            ,
        },
        .{
            .source =
            \\const aaaaaaaaaaaaaaaaa = bbbbbbbbbbbbbbbbb(ccccccccccccccccc).
            \\    eeeeeeeeeeeeeeeee(fffffffffffffffffffff);
            \\
            ,
            .wanted =
            \\const aaaaaaaaaaaaaaaaa =
            \\    bbbbbbbbbbbbbbbbb(ccccccccccccccccc).eeeeeeeeeeeeeeeee(fffffffffffffffffffff);
            \\
            ,
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "aaaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaaa = " ++
                "bbbbbbbbbbbbbbbbb.ccccccccccccccccc(ddddddddddddddddd)\n" ++
                "    .eeeeeeeeeeeeeeeeeeeee;\n",
            .wanted =
            \\aaaaaaaaaaaaaaaaa.aaaaaaaaaaaaaaaaa =
            \\    bbbbbbbbbbbbbbbbb.ccccccccccccccccc(ddddddddddddddddd).eeeeeeeeeeeeeeeeeeeee;
            \\
            ,
        },
        .{
            .source = "var aaaaaaaaaaaaaaaaa = " ++
                "bbbbbbbbbbbbbbbbb(ccccccccccccccccc).eeeeeeeeeeeeeeeee(fffffffffffffffffffff)\n" ++
                "  , e = 1;\n",
            .wanted =
            \\var aaaaaaaaaaaaaaaaa =
            \\        bbbbbbbbbbbbbbbbb(ccccccccccccccccc).eeeeeeeeeeeeeeeee(fffffffffffffffffffff),
            \\    e = 1;
            \\
            ,
        },
        .{
            .source = "var a = " ++
                "bbbbbbbbbbbbbbbbb.ccccccccccccccccc(ddddddddddddddddd).eeeeeeeeeeeeeeeee\n" ++
                "  , eeeeeeeeeeeeeeeeeeeeeee = " ++
                "bbbbbbbbbbbbbbbbb.ccccccccccccccccc(ddddddddddddddddd).eeeeeeeeeeeeeeeee\n" ++
                "  , f;\n",
            .wanted =
            \\var a = bbbbbbbbbbbbbbbbb.ccccccccccccccccc(ddddddddddddddddd).eeeeeeeeeeeeeeeee,
            \\    eeeeeeeeeeeeeeeeeeeeeee =
            \\        bbbbbbbbbbbbbbbbb.ccccccccccccccccc(ddddddddddddddddd).eeeeeeeeeeeeeeeee,
            \\    f;
            \\
            ,
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a returned chain of operators takes parentheses wherever the source breaks its lines" {
    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\function f() {
            \\    return a.model.response === b.model.
            \\        entireResponse && !item.isCanceled && errorDetails.message !== canceledName;
            \\}
            \\
            ,
            .wanted =
            \\function f() {
            \\    return (
            \\        a.model.response === b.model.entireResponse &&
            \\        !item.isCanceled &&
            \\        errorDetails.message !== canceledName
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source =
            \\function f() {
            \\    return aaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbb) && !
            \\        ccccccccccccccccccccccc.ddddddddddddddddddd && eeeeeeeeeeeeeeeeeee;
            \\}
            \\
            ,
            .wanted =
            \\function f() {
            \\    return (
            \\        aaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbb) &&
            \\        !ccccccccccccccccccccccc.ddddddddddddddddddd &&
            \\        eeeeeeeeeeeeeeeeeee
            \\    );
            \\}
            \\
            ,
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\function f() {
            \\    throw aaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbb) && typeof
            \\        ccccccccccccccccccccccc.ddddddddddddddddddd && eeeeeeeeeeeeeeeeeee;
            \\}
            \\
            ,
            .wanted =
            \\function f() {
            \\    throw (
            \\        aaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbb) &&
            \\        typeof ccccccccccccccccccccccc.ddddddddddddddddddd &&
            \\        eeeeeeeeeeeeeeeeeee
            \\    );
            \\}
            \\
            ,
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a template literal that is the only argument keeps the closing parenthesis on its line" {
    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "foo(`\n    text\n`\n);\n",
            .wanted = "foo(`\n    text\n`);\n",
        },
        .{
            .source = "const x = dedent(`\n    text ${a}\n`\n).b;\n",
            .wanted = "const x = dedent(`\n    text ${a}\n`).b;\n",
        },
        .{
            .source = "foo(`text`\n);\n",
            .wanted = "foo(`text`);\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "expect(a).toEqual(b`\n    text\n`\n);\n",
            .wanted = "expect(a).toEqual(b`\n    text\n`);\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a type that holds an import closes the assignment that ends the file" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\type TrustedTypePolicyOptions =
            \\    import("trusted-types/lib/index.d.ts").TrustedTypePolicyOptions;
            \\
            ,
            .wanted =
            \\type TrustedTypePolicyOptions =
            \\    import("trusted-types/lib/index.d.ts").TrustedTypePolicyOptions;
            \\
            ,
        },
        .{
            .source = "a;\n" ++
                "export type TrustedTypePolicyOptions = " ++
                "import(\"trusted-types/lib/index.d.ts\").TrustedTypePolicyOptions\n",
            .wanted =
            \\a;
            \\export type TrustedTypePolicyOptions =
            \\    import("trusted-types/lib/index.d.ts").TrustedTypePolicyOptions;
            \\
            ,
        },
        .{
            .source = "type TrustedTypePolicyOptions = typeof " ++
                "import(\"trusted-types/lib/index.d.ts\").TrustedTypePolicyOptions[];\n",
            .wanted =
            \\type TrustedTypePolicyOptions =
            \\    typeof import("trusted-types/lib/index.d.ts").TrustedTypePolicyOptions[];
            \\
            ,
        },
        .{
            .source =
            \\type TrustedTypePolicyOptions = import(
            \\    "trusted-types/lib/index.d.ts").TrustedTypePolicyOptions;
            \\
            ,
            .wanted =
            \\type TrustedTypePolicyOptions =
            \\    import("trusted-types/lib/index.d.ts").TrustedTypePolicyOptions;
            \\
            ,
        },
        .{
            .source = "export type AchievementIdentifier = (typeof " ++
                "AchievementIdentifiers)[keyof typeof AchievementIdentifiers\n" ++
                "];\n",
            .wanted =
            \\export type AchievementIdentifier =
            \\    (typeof AchievementIdentifiers)[keyof typeof AchievementIdentifiers];
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a function that returns an imported type has its body on lines of its own" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\class A {
            \\    b(): import("b").C { return e; }
            \\    get d(): import("d").E { if (a) { b; } }
            \\}
            \\
            ,
            .wanted =
            \\class A {
            \\    b(): import("b").C {
            \\        return e;
            \\    }
            \\    get d(): import("d").E {
            \\        if (a) {
            \\            b;
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "function b(): import(\"b\").C { return e; }\n",
            .wanted = "function b(): import(\"b\").C {\n    return e;\n}\n",
        },
        .{
            .source = "const a = { b(): import(\"b\").C { return e; }, c: function (): " ++
                "import(\"b\").C { return e; } };\n",
            .wanted =
            \\const a = {
            \\    b(): import("b").C {
            \\        return e;
            \\    },
            \\    c: function (): import("b").C {
            \\        return e;
            \\    },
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

test "a blank before a character reference among the children of an element is kept" {
    const cases_tsx = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <a>{b} &amp; c</a>;\n",
            .wanted = "x = <a>{b} &amp; c</a>;\n",
        },
        .{
            .source = "x = <a>{b} &amp; {c}</a>;\n",
            .wanted = "x = (\n    <a>\n        {b} &amp; {c}\n    </a>\n);\n",
        },
        .{
            .source = "x = <a><b /> &amp; c</a>;\n",
            .wanted = "x = (\n    <a>\n        <b /> &amp; c\n    </a>\n);\n",
        },
        .{
            .source = "x = (\n    <a>\n        aaaa{\" \"} \n        &amp; c\n    </a>\n);\n",
            .wanted = "x = <a>aaaa &amp; c</a>;\n",
        },
        .{
            .source = "x = (\n    <a>\n        <b /> \n        &nbsp;c\n    </a>\n);\n",
            .wanted = "x = (\n    <a>\n        <b />\n        &nbsp;c\n    </a>\n);\n",
        },
        .{
            .source = "x = <a>\r\n    aaaa{\" \"}\r\n    &amp; c\r\n</a>;\r\n",
            .wanted = "x = <a>aaaa &amp; c</a>;\n",
        },
        .{
            .source = "x = (\n    <a>\n        &copy; 2024 &amp;\n        &nbsp;b\n    </a>\n);\n",
            .wanted = "x = <a>&copy; 2024 &amp; &nbsp;b</a>;\n",
        },
    };

    for (cases_tsx) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_tsx(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <p>\r\n    <b />\r\n    &lt;c&gt;\r\n</p>;\r\n",
            .wanted = "x = (\n    <p>\n        <b />\n        &lt;c&gt;\n    </p>\n);\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a character reference that starts a line is a word of the text around it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = (\n    <p>\n        Copyright\n        &copy;c\n    </p>\n);\n",
            .wanted = "x = <p>Copyright &copy;c</p>;\n",
        },
        .{
            .source = "x = (\n    <p>\n        {a}&nbsp;\n        word\n    </p>\n);\n",
            .wanted = "x = <p>{a}&nbsp; word</p>;\n",
        },
        .{
            .source = "x = (\n    <A>,\n\n        {a}</A>\n);\n",
            .wanted = "x = <A>,{a}</A>;\n",
        },
        .{
            .source = "x = (\n    <A> ,\n\n        {/* c */} </A>\n);\n",
            .wanted = "x = <A> ,{/* c */} </A>;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_tsx(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "type arguments behind a value that is not null belong to the call" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "aaaaaaaa.bbbbbbbbbbb = configuration!<boolean>([], " ++
                "cccccccccccccccccccccccc, dddddddddddddd, eeeeeeeeeeeeeeeeeeeee);\n",
            .wanted =
            \\aaaaaaaa.bbbbbbbbbbb = configuration!<boolean>(
            \\    [],
            \\    cccccccccccccccccccccccc,
            \\    dddddddddddddd,
            \\    eeeeeeeeeeeeeeeeeeeee,
            \\);
            \\
            ,
        },
        .{
            .source = "const aaaaaaaabbbbbbbbbbb = " ++
                "configuration.eeeeeeeeeeeee!<boolean>(cccccccccccccccccccccccc, " ++
                "dddddddddddddddddddd, e);\n",
            .wanted =
            \\const aaaaaaaabbbbbbbbbbb = configuration.eeeeeeeeeeeee!<boolean>(
            \\    cccccccccccccccccccccccc,
            \\    dddddddddddddddddddd,
            \\    e,
            \\);
            \\
            ,
        },
        .{
            .source = "aaaaaaaa.bbbbbbbbbbb = new Configuration(a as " ++
                "unknown)!<boolean>([], ...cccccccccc, ...dddddddddddddd);\n",
            .wanted =
            \\aaaaaaaa.bbbbbbbbbbb = new Configuration(a as unknown)!<boolean>(
            \\    [],
            \\    ...cccccccccc,
            \\    ...dddddddddddddd,
            \\);
            \\
            ,
        },
        .{
            .source = "aaaaaaaa.bbbbbbbbbbb = " ++
                "!<boolean>configuration(cccccccccccccccccccccccc, dddddddddddddd, " ++
                "eeeeeeeeeeeeeeeeeeeee);\n",
            .wanted =
            \\aaaaaaaa.bbbbbbbbbbb = !(<boolean>(
            \\    configuration(cccccccccccccccccccccccc, dddddddddddddd, eeeeeeeeeeeeeeeeeeeee)
            \\));
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the type of a unique symbol keeps its words together" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const f = (): unique symbol => a;\n",
            .wanted = "const f = (): unique symbol => a;\n",
        },
        .{
            .source = "type A = (unique symbol)[];\n",
            .wanted = "type A = (unique symbol)[];\n",
        },
        .{
            .source = "type A = ((unique symbol)[]) | B;\n",
            .wanted = "type A = (unique symbol)[] | B;\n",
        },
        .{
            .source = "type A = (unique symbol) | B;\n",
            .wanted = "type A = unique symbol | B;\n",
        },
        .{
            .source = "type A = (symbol)[];\n",
            .wanted = "type A = symbol[];\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a disjunction in an object behind a class is no union" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "(a = class {}), { cccccccccccccc: aaaaaaaaaaaaaaa.bbbbbbbbbbbbbb " ++
                "| optionsForUser412.ccccccc | a.ddddddddd | eeeeeeeeeeeeeeeeee };\n",
            .wanted =
            \\(a = class {}),
            \\    {
            \\        cccccccccccccc:
            \\            aaaaaaaaaaaaaaa.bbbbbbbbbbbbbb |
            \\            optionsForUser412.ccccccc |
            \\            a.ddddddddd |
            \\            eeeeeeeeeeeeeeeeee,
            \\    };
            \\
            ,
        },
        .{
            .source = "x = a ? class {} : { options: " ++
                "$el2409`${optionsName411}-${optionsForUser412._private2}` | a || " ++
                "import.meta };\n",
            .wanted =
            \\x = a
            \\    ? class {}
            \\    : {
            \\          options:
            \\              $el2409`${optionsName411}-${optionsForUser412._private2}` | a ||
            \\              import.meta,
            \\      };
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a negation behind a keyword is no call" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export default !(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb || cccccccccccc);\n",
            .wanted =
            \\export default !(
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ||
            \\    cccccccccccc
            \\);
            \\
            ,
        },
        .{
            .source = "x = typeof !(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb || cccccccccccc);\n",
            .wanted =
            \\x = typeof !(
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ||
            \\    cccccccccccc
            \\);
            \\
            ,
        },
        .{
            .source = "for (const a of !(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb || ccccccc)) b;\n",
            .wanted =
            \\for (const a of !(
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ||
            \\    ccccccc
            \\))
            \\    b;
            \\
            ,
        },
        .{
            .source = "x = this!(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccccc);\n",
            .wanted =
            \\x = this!(
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    cccccccccccc,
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

test "an object in the parameters of a signature keeps its commas" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "interface A { b(c: d = { eeeeeeeeeeeeeeeeeeeeeeeeeee: f, " ++
                "ggggggggggggggggggggggggggggggg: h }): iiiiiiiii }\n",
            .wanted =
            \\interface A {
            \\    b(
            \\        c: d = { eeeeeeeeeeeeeeeeeeeeeeeeeee: f, ggggggggggggggggggggggggggggggg: h },
            \\    ): iiiiiiiii;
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

test "a type assertion that starts a statement takes no comma" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "if (a) {\n" ++
                "    b;\n" ++
                "}\n" ++
                "<T>(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb || cccccccccccc);\n",
            .wanted =
            \\if (a) {
            \\    b;
            \\}
            \\<T>(
            \\    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ||
            \\        cccccccccccc)
            \\);
            \\
            ,
        },
        .{
            .source = "if (a) <T>(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb || cccccccccccc);\n",
            .wanted =
            \\if (a)
            \\    <T>(
            \\        (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\            bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ||
            \\            cccccccccccc)
            \\    );
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a type assertion before a colon takes no comma" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a ? <T>(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb || cccccccccccc) : b;\n",
            .wanted =
            \\x = a
            \\    ? <T>(
            \\          (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\              bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ||
            \\              cccccccccccc)
            \\      )
            \\    : b;
            \\
            ,
        },
        .{
            .source = "x = a ? <T>(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb || cccccccccccc) : <T>(b) ? c : d;\n",
            .wanted =
            \\x = a
            \\    ? <T>(
            \\          (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\              bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ||
            \\              cccccccccccc)
            \\      )
            \\    : <T>b
            \\      ? c
            \\      : d;
            \\
            ,
        },
        .{
            .source = "switch (a) {\n" ++
                "    case <T>(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb || cccccccccccc):\n" ++
                "        b;\n" ++
                "}\n",
            .wanted =
            \\switch (a) {
            \\    case <T>(
            \\        (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\            bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ||
            \\            cccccccccccc)
            \\    ):
            \\        b;
            \\}
            \\
            ,
        },
        .{
            .source = "x = <T>(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb || cccccccccccc) ? d : e => f;\n",
            .wanted =
            \\x = <T>(
            \\    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ||
            \\        cccccccccccc)
            \\)
            \\    ? d
            \\    : (e) => f;
            \\
            ,
        },
        .{
            .source = "x = a ? <T>(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb || cccccccccccc) : (b): c => { d; };\n",
            .wanted =
            \\x = a
            \\    ? <T>(
            \\          (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\              bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ||
            \\              cccccccccccc)
            \\      )
            \\    : (b): c => {
            \\          d;
            \\      };
            \\
            ,
        },
        .{
            .source = "a > <T>(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb || cccccccccccc);\n",
            .wanted =
            \\a >
            \\    <T>(
            \\        (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\            bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ||
            \\            cccccccccccc)
            \\    );
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the parentheses of a type assertion hold a whole template" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const a = " ++
                "<T>(`${bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.ccccccccccccc}-${ddddd" ++
                "dddddddddddddddd.e}`);\n",
            .wanted = "const a = <T>(\n" ++
                "    " ++
                "`${bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.ccccccccccccc}-${ddddddddd" ++
                "dddddddddddd.e}`\n" ++
                ");\n",
        },
        .{
            .source = "a(<T>(`${bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.ccccccccccccc" ++
                "}-${ddddddddddddddddddddd.eeeeee}`));\n",
            .wanted = "a(\n" ++
                "    <T>(\n" ++
                "        " ++
                "`${bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.ccccccccccccc}-${ddddddddd" ++
                "dddddddddddd.eeeeee}`\n" ++
                "    ),\n" ++
                ");\n",
        },
        .{
            .source = "a = " ++
                "<T>(`${bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.ccccccccccccc}-${ddddd" ++
                "dddddddddddddddd.eeeeee}`.f(g));\n",
            .wanted = "a = <T>(\n" ++
                "    " ++
                "`${bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.ccccccccccccc}-${ddddddddd" ++
                "dddddddddddd.eeeeee}`.f(\n" ++
                "        g,\n" ++
                "    )\n" ++
                ");\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an imported type closes the group of the pattern before it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "({ a, b }): import(\"c\").D => null;\n",
            .wanted = "({ a, b }): import(\"c\").D => null;\n",
        },
        .{
            .source = "const a = ({ b, c }): typeof import(\"d\") => {\n    e;\n};\n",
            .wanted = "const a = ({ b, c }): typeof import(\"d\") => {\n    e;\n};\n",
        },
        .{
            .source = "const a = ({ bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "cccccccccccccccccccccccccccccc }): import(\"d\").E => f;\n",
            .wanted =
            \\const a = ({
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    cccccccccccccccccccccccccccccc,
            \\}): import("d").E => f;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a block behind the label of a case holds statements" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\switch (a) {
            \\    case import("b"): {
            \\        c = d
            \\    }
            \\    case void 0: {
            \\        if (e) f
            \\    }
            \\    case typeof g: { h }
            \\}
            \\
            ,
            .wanted =
            \\switch (a) {
            \\    case import("b"): {
            \\        c = d;
            \\    }
            \\    case void 0: {
            \\        if (e) f;
            \\    }
            \\    case typeof g: {
            \\        h;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source =
            \\switch (a) {
            \\    case b ? c : d: { e }
            \\    case function () {}: { f = g }
            \\    case b ? c : d:
            \\        h;
            \\}
            \\
            ,
            .wanted =
            \\switch (a) {
            \\    case b ? c : d: {
            \\        e;
            \\    }
            \\    case function () {}: {
            \\        f = g;
            \\    }
            \\    case b ? c : d:
            \\        h;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\switch (a) {
            \\    case void 0: { { b } }
            \\    case c ? d : e: { f: { g } }
            \\}
            \\
            ,
            .wanted =
            \\switch (a) {
            \\    case void 0: {
            \\        {
            \\            b;
            \\        }
            \\    }
            \\    case c ? d : e: {
            \\        f: {
            \\            g;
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

test "a statement keeps the parentheses it needs inside others that go" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "(({ a: b }) ? c : d);\n",
            .wanted = "({ a: b }) ? c : d;\n",
        },
        .{
            .source = "(({ a }).b());\n",
            .wanted = "({ a }).b();\n",
        },
        .{
            .source = "((class {}).a);\n",
            .wanted = "(class {}).a;\n",
        },
        .{
            .source = "((function () {}).a.b);\n",
            .wanted = "(function () {}).a.b;\n",
        },
        .{
            .source = "(function () {} || b) && c;\n",
            .wanted = "((function () {}) || b) && c;\n",
        },
        .{
            .source = "({}.toString || b).call(c);\n",
            .wanted = "(({}).toString || b).call(c);\n",
        },
        .{
            .source = "({ a: b } ? c : d) ? e : f;\n",
            .wanted = "(({ a: b }) ? c : d) ? e : f;\n",
        },
        .{
            .source = "export default ((class {}).a);\n",
            .wanted = "export default (class {}).a;\n",
        },
        .{
            .source = "export default ((class a {}) ? c : d);\n",
            .wanted = "export default (class a {}) ? c : d;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a statement behind a block starts a line of its own" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "aaa: {\n    b;\n}\n+c;\n",
            .wanted = "aaa: {\n    b;\n}\n+c;\n",
        },
        .{
            .source = "aaa: {\n" ++
                "    b;\n" ++
                "}\n" ++
                "<T>(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb || cccccccccccc);\n",
            .wanted =
            \\aaa: {
            \\    b;
            \\}
            \\<T>(
            \\    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ||
            \\        cccccccccccc)
            \\);
            \\
            ,
        },
        .{
            .source = "{\n    a;\n} // b\n+c;\n",
            .wanted = "{\n    a;\n} // b\n+c;\n",
        },
        .{
            .source = "if (a) {\n    b;\n} // c\n-d;\n",
            .wanted = "if (a) {\n    b;\n} // c\n-d;\n",
        },
        .{
            .source = "declare global {\n    let a: b;\n}\n+c;\n",
            .wanted = "declare global {\n    let a: b;\n}\n+c;\n",
        },
        .{
            .source = "switch (a) {\n    case b: {\n        c;\n    }\n}\n+d;\n",
            .wanted = "switch (a) {\n    case b: {\n        c;\n    }\n}\n+d;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a branch of a conditional ends at its own colon" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "a ? (b ? (c ? (d = e) : (f = g)) : h && " ++
                "(iiiiiiiiiiiiiiiiiiiiiiiiiii = jjjjjjjjjjjjjjjjjjjjjjj)) : " ++
                "(kkkkkkkkkkkkkkkkkkk = l);\n",
            .wanted =
            \\a
            \\    ? b
            \\        ? c
            \\            ? (d = e)
            \\            : (f = g)
            \\        : h && (iiiiiiiiiiiiiiiiiiiiiiiiiii = jjjjjjjjjjjjjjjjjjjjjjj)
            \\    : (kkkkkkkkkkkkkkkkkkk = l);
            \\
            ,
        },
        .{
            .source = "function a() {\n" ++
                "    b ? c === d || (c === e && f === g && h() - i < j) ? k(l, m) : (n = " ++
                "!0) : o(p, q) && ((r = s.t), (0 !== r && r < u) || ((s.t = u), v(s)));\n" ++
                "}\n",
            .wanted =
            \\function a() {
            \\    b
            \\        ? c === d || (c === e && f === g && h() - i < j)
            \\            ? k(l, m)
            \\            : (n = !0)
            \\        : o(p, q) && ((r = s.t), (0 !== r && r < u) || ((s.t = u), v(s)));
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

test "an operand on the left of an exponent keeps its brackets" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = (-1) ** a;\n",
            .wanted = "x = (-1) ** a;\n",
        },
        .{
            .source = "(-a) ** b;\n",
            .wanted = "(-a) ** b;\n",
        },
        .{
            .source = "x = a * (+b.c) ** d;\n",
            .wanted = "x = a * (+b.c) ** d;\n",
        },
        .{
            .source = "x = (!a) ** b;\n",
            .wanted = "x = (!a) ** b;\n",
        },
        .{
            .source = "x = (~a) ** b;\n",
            .wanted = "x = (~a) ** b;\n",
        },
        .{
            .source = "x = (typeof a) ** b;\n",
            .wanted = "x = (typeof a) ** b;\n",
        },
        .{
            .source = "x = (void a()) ** b;\n",
            .wanted = "x = (void a()) ** b;\n",
        },
        .{
            .source = "x = (a++) ** b;\n",
            .wanted = "x = (a++) ** b;\n",
        },
        .{
            .source = "x = (--a) ** b;\n",
            .wanted = "x = (--a) ** b;\n",
        },
        .{
            .source = "x = a ** (-b);\n",
            .wanted = "x = a ** -b;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an operator before in and instanceof keeps its brackets" {
    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = (!a) in b;\n",
            .wanted = "x = (!a) in b;\n",
        },
        .{
            .source = "x = (!a.b) instanceof c;\n",
            .wanted = "x = (!a.b) instanceof c;\n",
        },
        .{
            .source = "x = a in (!b);\n",
            .wanted = "x = a in (!b);\n",
        },
        .{
            .source = "x = a instanceof (-b);\n",
            .wanted = "x = a instanceof (-b);\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a in (!b);\n",
            .wanted = "x = a in (!b);\n",
        },
        .{
            .source = "x = a instanceof (-b.c);\n",
            .wanted = "x = a instanceof (-b.c);\n",
        },
        .{
            .source = "x = (!a) in b;\n",
            .wanted = "x = (!a) in b;\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an operator behind another one takes no brackets unless both have the same sign" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = -(+a);\n",
            .wanted = "x = -+a;\n",
        },
        .{
            .source = "x = +(-a);\n",
            .wanted = "x = +-a;\n",
        },
        .{
            .source = "x = !(-a);\n",
            .wanted = "x = !-a;\n",
        },
        .{
            .source = "x = typeof (!a);\n",
            .wanted = "x = typeof !a;\n",
        },
        .{
            .source = "x = void (typeof a);\n",
            .wanted = "x = void typeof a;\n",
        },
        .{
            .source = "x = -(++a);\n",
            .wanted = "x = -++a;\n",
        },
        .{
            .source = "x = -(-a);\n",
            .wanted = "x = -(-a);\n",
        },
        .{
            .source = "x = -(--a);\n",
            .wanted = "x = -(--a);\n",
        },
        .{
            .source = "x = +(+a);\n",
            .wanted = "x = +(+a);\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a decorator keeps the brackets around a literal" {
    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "@(null)\nclass A {}\n",
            .wanted = "@(null)\nclass A {}\n",
        },
        .{
            .source = "class A {\n    @(true) a;\n}\n",
            .wanted = "class A {\n    @(true) a;\n}\n",
        },
        .{
            .source = "@(a.b)\nclass A {}\n",
            .wanted = "@a.b\nclass A {}\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "@(false)\nclass A {}\n",
            .wanted = "@(false)\nclass A {}\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a sequence of three lines stands beside its key when a conditional follows it" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = { a: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "ccccccccccccccccccccccccccccccccccc) ? b : c };\n",
            .wanted =
            \\x = {
            \\    a: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    ccccccccccccccccccccccccccccccccccc)
            \\        ? b
            \\        : c,
            \\};
            \\
            ,
        },
        .{
            .source = "x = { a: { b: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "ccccccccccccccccccccccccccccccccccc) ? c : d ? e : f }, g };\n",
            .wanted =
            \\x = {
            \\    a: {
            \\        b: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        ccccccccccccccccccccccccccccccccccc)
            \\            ? c
            \\            : d
            \\              ? e
            \\              : f,
            \\    },
            \\    g,
            \\};
            \\
            ,
        },
        .{
            .source = "x = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "ccccccccccccccccccccccccccccccccccc) ? b : c;\n",
            .wanted =
            \\x = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\ccccccccccccccccccccccccccccccccccc)
            \\    ? b
            \\    : c;
            \\
            ,
        },
        .{
            .source = "class A { a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "ccccccccccccccccccccccccccccccccccc) ? b : c; }\n",
            .wanted =
            \\class A {
            \\    a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    ccccccccccccccccccccccccccccccccccc)
            \\        ? b
            \\        : c;
            \\}
            \\
            ,
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = { [a]: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "ccccccccccccccccccccccccccccccccccc) ? b : c };\n",
            .wanted =
            \\x = {
            \\    [a]: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    ccccccccccccccccccccccccccccccccccc)
            \\        ? b
            \\        : c,
            \\};
            \\
            ,
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a sequence of three lines before an operator has no empty line above it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "ccccccccccccccccccccccccccccccccccc) || b;\n",
            .wanted =
            \\x =
            \\    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    ccccccccccccccccccccccccccccccccccc) || b;
            \\
            ,
        },
        .{
            .source = "const a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "ccccccccccccccccccccccccccccccccccc) === b;\n",
            .wanted =
            \\const a =
            \\    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    ccccccccccccccccccccccccccccccccccc) === b;
            \\
            ,
        },
        .{
            .source = "class A { a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "ccccccccccccccccccccccccccccccccccc) + 1; }\n",
            .wanted =
            \\class A {
            \\    a =
            \\        (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        ccccccccccccccccccccccccccccccccccc) + 1;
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

test "a sequence of three lines stands beside its equals sign when a link follows it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccccccccccccccccccccc).b;\n",
            .wanted =
            \\x = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\ccccccccccccccccccccccccccccccccccc).b;
            \\
            ,
        },
        .{
            .source = "x = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccccccccccccccccccccc)[b];\n",
            .wanted =
            \\x = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\ccccccccccccccccccccccccccccccccccc)[b];
            \\
            ,
        },
        .{
            .source = "x = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccccccccccccccccccccc)?.b;\n",
            .wanted =
            \\x = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\ccccccccccccccccccccccccccccccccccc)?.b;
            \\
            ,
        },
        .{
            .source = "x = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccccccccccccccccccccc)`b`;\n",
            .wanted =
            \\x = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\ccccccccccccccccccccccccccccccccccc)`b`;
            \\
            ,
        },
        .{
            .source = "const a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "ccccccccccccccccccccccccccccccccccc).b(c).d(e);\n",
            .wanted =
            \\const a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\ccccccccccccccccccccccccccccccccccc)
            \\    .b(c)
            \\    .d(e);
            \\
            ,
        },
        .{
            .source = "x = { a: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "ccccccccccccccccccccccccccccccccccc).b };\n",
            .wanted =
            \\x = {
            \\    a: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    ccccccccccccccccccccccccccccccccccc).b,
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

test "an operand keeps the brackets that its type arguments or its type assertion need" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{ .source = "x = (<a>b) ** c;\n", .wanted = "x = (<a>b) ** c;\n" },
        .{ .source = "x = (<a>b) << c;\n", .wanted = "x = (<a>b) << c;\n" },
        .{ .source = "x = a << (<b>c);\n", .wanted = "x = a << (<b>c);\n" },
        .{ .source = "x = (<a>b) * c;\n", .wanted = "x = <a>b * c;\n" },
        .{ .source = "x = (a<b>) < c;\n", .wanted = "x = (a<b>) < c;\n" },
        .{ .source = "x = (a<b>) >= c;\n", .wanted = "x = (a<b>) >= c;\n" },
        .{ .source = "x = (a<b>) + c;\n", .wanted = "x = (a<b>) + c;\n" },
        .{ .source = "x = (a<b>) * c;\n", .wanted = "x = a<b> * c;\n" },
        .{ .source = "x = a * (b<c>);\n", .wanted = "x = a * b<c>;\n" },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a class that extends a template keeps the text of the template" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A extends a`b${c}` {}\n",
            .wanted = "class A extends a`b${c}` {}\n",
        },
        .{
            .source = "class A extends a.b(c)`${d}` { e() {} }\n",
            .wanted = "class A extends a.b(c)`${d}` {\n    e() {}\n}\n",
        },
        .{
            .source = "class A extends `${a}`.b { c = 1; }\n",
            .wanted = "class A extends `${a}`.b {\n    c = 1;\n}\n",
        },
        .{
            .source = "x = class extends (a`b${c}`) { d; };\n",
            .wanted = "x = class extends a`b${c}` {\n    d;\n};\n",
        },
        .{
            .source = "class A extends a`b${c}d` {}\n",
            .wanted = "class A extends a`b${c}d` {}\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A<T> extends a`b${c}` { d: e; }\n",
            .wanted = "class A<T> extends a`b${c}` {\n    d: e;\n}\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a prefix operator stands beside its operand across a line break or a blank" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = !\n!b;\n",
            .wanted = "x = !!b;\n",
        },
        .{
            .source = "f(!\n!b);\n",
            .wanted = "f(!!b);\n",
        },
        .{
            .source = "x = !\n\n++b;\n",
            .wanted = "x = !++b;\n",
        },
        .{
            .source = "x = ! (!b);\n",
            .wanted = "x = !!b;\n",
        },
        .{
            .source = "x = -( ( !b));\n",
            .wanted = "x = -!b;\n",
        },
        .{
            .source = "x = !\n(!b);\n",
            .wanted = "x = !!b;\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = ~\n-b;\n",
            .wanted = "x = ~-b;\n",
        },
        .{
            .source = "x = +\n-b;\n",
            .wanted = "x = +-b;\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment of two lines behind a class heritage or a return type stays before the body" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A extends (B /* c\n */) {}\n",
            .wanted = "class A extends B /* c\n */ {}\n",
        },
        .{
            .source = "class A extends (B /* c\n */) { a() {} }\n",
            .wanted = "class A extends B /* c\n */ {\n    a() {}\n}\n",
        },
        .{
            .source = "class A extends (B // c\n) { a() {} }\n",
            .wanted = "class A extends B {\n    // c\n    a() {}\n}\n",
        },
        .{
            .source = "function f(): (A /* c\n */) {}\n",
            .wanted = "function f(): A /* c\n */ {}\n",
        },
        .{
            .source = "function f(): (A | B /* c\n */) { b; }\n",
            .wanted = "function f(): A | B /* c\n */ {\n    b;\n}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an object at the start of an arrow body has one pair of brackets" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = () => (({ a }));\n",
            .wanted = "x = () => ({ a });\n",
        },
        .{
            .source = "x = () => (({ a })) % b && c;\n",
            .wanted = "x = () => ({ a }) % b && c;\n",
        },
        .{
            .source = "x = () => ((({ a })) % b) && c;\n",
            .wanted = "x = () => ({ a }) % b && c;\n",
        },
        .{
            .source = "x = () => (({ a }) % b) && c;\n",
            .wanted = "x = () => ({ a }) % b && c;\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "f((a) => ((({ a: b }))).c, d);\n",
            .wanted = "f((a) => ({ a: b }).c, d);\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a function or a class behind export default has one pair of brackets where it needs one" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export default (((function () {})));\n",
            .wanted = "export default (function () {});\n",
        },
        .{
            .source = "export default ((class {}));\n",
            .wanted = "export default (class {});\n",
        },
        .{
            .source = "export default ((function () {}) % b) + c;\n",
            .wanted = "export default (function () {} % b) + c;\n",
        },
        .{
            .source = "export default ((class {}) ? b : c) && d;\n",
            .wanted = "export default (class {} ? b : c) && d;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a statement behind the label of a call is laid out like any other statement" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "switch (a) { case f(b): r(function () { x; }); }\n",
            .wanted =
            \\switch (a) {
            \\    case f(b):
            \\        r(function () {
            \\            x;
            \\        });
            \\}
            \\
            ,
        },
        .{
            .source = "switch (a) { case (b, c): r(b).then(() => { x; y; }); }\n",
            .wanted =
            \\switch (a) {
            \\    case (b, c):
            \\        r(b).then(() => {
            \\            x;
            \\            y;
            \\        });
            \\}
            \\
            ,
        },
        .{
            .source =
            \\switch (true) { case isFoo(x): items.forEach((item) => { a(item); b(item); }); }
            \\
            ,
            .wanted =
            \\switch (true) {
            \\    case isFoo(x):
            \\        items.forEach((item) => {
            \\            a(item);
            \\            b(item);
            \\        });
            \\}
            \\
            ,
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "switch (a) { case x.isB(y): it(\"x\", async () => { await z; }); break; }\n",
            .wanted =
            \\switch (a) {
            \\    case x.isB(y):
            \\        it("x", async () => {
            \\            await z;
            \\        });
            \\        break;
            \\}
            \\
            ,
        },
        .{
            .source = "switch (v) { case f(b): let x: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
                "| bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa2; }\n",
            .wanted =
            \\switch (v) {
            \\    case f(b):
            \\        let x:
            \\            | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\            | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\            | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa2;
            \\}
            \\
            ,
        },
        .{
            .source = "switch (v) { case b as C: let x: " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | c; }\n",
            .wanted = "switch (v) {\n" ++
                "    case b as C:\n" ++
                "        let x: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | c;\n" ++
                "}\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a sequence in the label of a case keeps its brackets free of a trailing comma" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\switch (v) { case (b, c): case r(function () { x; }) ? s : (C) => p(q): {} }
            \\
            ,
            .wanted =
            \\switch (v) {
            \\    case (b, c):
            \\    case r(function () {
            \\        x;
            \\    })
            \\        ? s
            \\        : (C) => p(q): {
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "switch (v) { case (b, c): case r(\"t\", function () { x; }, " ++
                "yyyyyyyyyyyyyyy, zzzzzzzzzzzzzzzzzzzzzzz) ? s : (C) => (i) => p(\"t\", (q) " ++
                "=> (o) => 1): {} }\n",
            .wanted =
            \\switch (v) {
            \\    case (b, c):
            \\    case r(
            \\        "t",
            \\        function () {
            \\            x;
            \\        },
            \\        yyyyyyyyyyyyyyy,
            \\        zzzzzzzzzzzzzzzzzzzzzzz,
            \\    )
            \\        ? s
            \\        : (C) => (i) => p("t", (q) => (o) => 1): {
            \\    }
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

test "a template or a number behind a label stands on its own line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\switch (a) {
            \\    case b:
            \\        c`d${e}`;
            \\    case f:
            \\        `g`;
            \\    case h:
            \\        1;
            \\}
            \\
            ,
            .wanted =
            \\switch (a) {
            \\    case b:
            \\        c`d${e}`;
            \\    case f:
            \\        `g`;
            \\    case h:
            \\        1;
            \\}
            \\
            ,
        },
        .{
            .source = "switch (a) { case b ? c : d: (e && f); }\n",
            .wanted = "switch (a) {\n    case b ? c : d:\n        e && f;\n}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "long parameters break behind a colon that starts no type" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a ? f(b) : (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccccccc) => { i; };\n",
            .wanted =
            \\x = a
            \\    ? f(b)
            \\    : (
            \\          aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\          bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\          ccccccccccccccccccccc,
            \\      ) => {
            \\          i;
            \\      };
            \\
            ,
        },
        .{
            .source = "switch (v) { case f(b): ((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccccccccc) => i); }\n",
            .wanted =
            \\switch (v) {
            \\    case f(b):
            \\        (
            \\            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\            bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\            ccccccccccccccccccccccc,
            \\        ) => i;
            \\}
            \\
            ,
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a ? new F(b) : (a: aaaaaaaaaaaaaaaaaaaaaaaaaaaa, b: " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, c: cccccccccccccccc) => i;\n",
            .wanted =
            \\x = a
            \\    ? new F(b)
            \\    : (
            \\          a: aaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\          b: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\          c: cccccccccccccccc,
            \\      ) => i;
            \\
            ,
        },
        .{
            .source = "function f(b): (a: aaaaaaaaaaaaaaaaaaaaaaaaaaaa, b: " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, c: cccccccccccccccc) => i { x; }\n",
            .wanted =
            \\function f(
            \\    b,
            \\): (
            \\    a: aaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    b: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    c: cccccccccccccccc,
            \\) => i {
            \\    x;
            \\}
            \\
            ,
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the label of a case that ends in an arrow stops at its colon" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "switch (v) { case r ? s : (C) => i: {} }\n",
            .wanted = "switch (v) {\n    case r ? s : (C) => i: {\n    }\n}\n",
        },
        .{
            .source = "switch (v) { case r ? s : (C) => { x; }: y && z; }\n",
            .wanted =
            \\switch (v) {
            \\    case r
            \\        ? s
            \\        : (C) => {
            \\              x;
            \\          }:
            \\        y && z;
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

test "the readonly word stays with its array in unions and intersections" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A = readonly string[] & { raw: string } | undefined;\n",
            .wanted = "type A = (readonly string[] & { raw: string }) | undefined;\n",
        },
        .{
            .source = "let x: readonly string[] & { raw: string } | undefined;\n",
            .wanted = "let x: (readonly string[] & { raw: string }) | undefined;\n",
        },
        .{
            .source = "type A = string | readonly string[] & B;\n",
            .wanted = "type A = string | (readonly string[] & B);\n",
        },
        .{
            .source = "type A = string | readonly string[] & B | undefined;\n",
            .wanted = "type A = string | (readonly string[] & B) | undefined;\n",
        },
        .{
            .source = "type A = (readonly T[] | B) & C;\n",
            .wanted = "type A = (readonly T[] | B) & C;\n",
        },
        .{
            .source = "type A = C & (readonly T[] | B);\n",
            .wanted = "type A = C & (readonly T[] | B);\n",
        },
        .{
            .source = "type A = (readonly T[] & B) | string;\n",
            .wanted = "type A = (readonly T[] & B) | string;\n",
        },
        .{
            .source = "type A = (readonly T[] | B) & C | D | readonly E[] & F;\n",
            .wanted = "type A = ((readonly T[] | B) & C) | D | (readonly E[] & F);\n",
        },
        .{
            .source = "type A = (readonly T[] | B)[];\n",
            .wanted = "type A = (readonly T[] | B)[];\n",
        },
        .{
            .source = "type A = readonly T[] & B;\n",
            .wanted = "type A = readonly T[] & B;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comparison behind the type assertion of an assignment formats" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "a ? <C>(b = d.e = 1) < T : a;\n",
            .wanted = "a ? <C>(b = d.e = 1) < T : a;\n",
        },
        .{
            .source = "x = a ? b : (<C>(b = d = 1) < T) && T;\n",
            .wanted = "x = a ? b : <C>(b = d = 1) < T && T;\n",
        },
        .{
            .source = "(<C>(b = d.e = 1) < T) && T ? a : c;\n",
            .wanted = "<C>(b = d.e = 1) < T && T ? a : c;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "type arguments behind several non-null marks belong to the call" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "value!!<T>(configuration, ...getElementById372).callback(key2374, " ++
                "...aName).identifier23456;\n",
            .wanted =
            \\value!!<T>(configuration, ...getElementById372).callback(key2374, ...aName)
            \\    .identifier23456;
            \\
            ,
        },
        .{
            .source = "x = value!!<T>(configuration, getElementById372, " ++
                "callbackNameForUser, configuration, configu).b;\n",
            .wanted =
            \\x = value!!<T>(
            \\    configuration,
            \\    getElementById372,
            \\    callbackNameForUser,
            \\    configuration,
            \\    configu,
            \\).b;
            \\
            ,
        },
        .{
            .source = "{}!<T>(() => { a; });\n",
            .wanted = "{\n}\n!(<T>(() => {\n    a;\n}));\n",
        },
        .{
            .source = "if (a) { b; }!<T>(() => { a; });\n",
            .wanted = "if (a) {\n    b;\n}\n!(<T>(() => {\n    a;\n}));\n",
        },
        .{
            .source = "x = { a: b }!<T>(() => { a; });\n",
            .wanted = "x = { a: b }!<T>(() => {\n    a;\n});\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an assignment that is assigned loses its brackets in TypeScript as well" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "b = (d = 1);\n",
            .wanted = "b = d = 1;\n",
        },
        .{
            .source = "let x: T = (b = (d += (e = f)));\n",
            .wanted = "let x: T = (b = d += e = f);\n",
        },
        .{
            .source = "x = <C>(b = (d = 1));\n",
            .wanted = "x = <C>(b = d = 1);\n",
        },
        .{
            .source = "if ((b = (d = f()))) c;\n",
            .wanted = "if ((b = d = f())) c;\n",
        },
        .{
            .source = "(b as any) = c;\n",
            .wanted = "(b as any) = c;\n",
        },
        .{
            .source = "x = (b = c) + 1;\n",
            .wanted = "x = (b = c) + 1;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a constructor type without parameters keeps the conditional behind it whole" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type X = Z extends abstract new () => A ? Y : W;\n",
            .wanted = "type X = Z extends abstract new () => A ? Y : W;\n",
        },
        .{
            .source = "type X<T> = T extends abstract new () => infer R ? R : never;\n",
            .wanted = "type X<T> = T extends abstract new () => infer R ? R : never;\n",
        },
        .{
            .source = "type X = Z extends (abstract new () => A) ? Y : W;\n",
            .wanted = "type X = Z extends abstract new () => A ? Y : W;\n",
        },
        .{
            .source = "type X = Z extends new () => A ? Y : W;\n",
            .wanted = "type X = Z extends new () => A ? Y : W;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a member chain that is compared in the test of a conditional stays on its line" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { b() { if (c) { if (d) { this.rotationAngle *= ( " ++
                "this._endNorm.cross( this._startNorm ).dot( this.eye ) < 0 ? 1 : - 1 ); " ++
                "} } } }\n",
            .wanted =
            \\class A {
            \\    b() {
            \\        if (c) {
            \\            if (d) {
            \\                this.rotationAngle *=
            \\                    this._endNorm.cross(this._startNorm).dot(this.eye) < 0 ? 1 : -1;
            \\            }
            \\        }
            \\    }
            \\}
            \\
            ,
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a ? <C>(b = d.e = 1).f(g) < h.i : c;\n",
            .wanted = "x = a ? <C>(b = d.e = 1).f(g) < h.i : c;\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "parentheses that change nothing are dropped from defaults, fields, keys and yield" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f(a = (b), { c = (d) } = (e)) {}\n",
            .wanted = "function f(a = b, { c = d } = e) {}\n",
        },
        .{
            .source = "class A { x = (a); [(b)] = (c || d); }\n",
            .wanted = "class A {\n    x = a;\n    [b] = c || d;\n}\n",
        },
        .{
            .source = "x = { [(a)]: 1 };\n",
            .wanted = "x = { [a]: 1 };\n",
        },
        .{
            .source = "function* g() { yield (a); yield* (b.c); }\n",
            .wanted = "function* g() {\n    yield a;\n    yield* b.c;\n}\n",
        },
        .{
            .source = "[a = (b)] = c;\n",
            .wanted = "[a = b] = c;\n",
        },
        .{
            .source = "for ((a); (b); (c)) {}\n",
            .wanted = "for (a; b; c) {}\n",
        },
        .{
            .source = "async function h() { await (!a); await (await b); x = [...(!c)]; }\n",
            .wanted =
            \\async function h() {
            \\    await !a;
            \\    await await b;
            \\    x = [...!c];
            \\}
            \\
            ,
        },
        .{
            .source = "(a)++; --(b.c); new (d)(); new (e.f)(g);\n",
            .wanted = "a++;\n--b.c;\nnew d();\nnew e.f(g);\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f(a = (b), c: d = (e)) {}\n",
            .wanted = "function f(a = b, c: d = e) {}\n",
        },
        .{
            .source = "class A { x: y = (a); [(b)] = (c); }\n",
            .wanted = "class A {\n    x: y = a;\n    [b] = c;\n}\n",
        },
        .{
            .source = "for ((a); (b); (c)) {}\n",
            .wanted = "for (a; b; c) {}\n",
        },
        .{
            .source = "async function h() { await (!a); (b)++; new (d)(); }\n",
            .wanted = "async function h() {\n    await !a;\n    b++;\n    new d();\n}\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "parentheses that hold a program together stay in the same places" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "for ((a in b); ; ) {}\n",
            .wanted = "for ((a in b); ; ) {}\n",
        },
        .{
            .source = "for (let x = (a in b); ; ) {}\n",
            .wanted = "for (let x = (a in b); ; ) {}\n",
        },
        .{
            .source = "new (a())();\n",
            .wanted = "new (a())();\n",
        },
        .{
            .source = "new (a().b)();\n",
            .wanted = "new (a().b)();\n",
        },
        .{
            .source = "x = [...(a, b)];\n",
            .wanted = "x = [...(a, b)];\n",
        },
        .{
            .source = "function f(a = (b, c)) {}\n",
            .wanted = "function f(a = (b, c)) {}\n",
        },
        .{
            .source = "x = { [(a, b)]: 1 };\n",
            .wanted = "x = { [(a, b)]: 1 };\n",
        },
        .{
            .source = "async function f() { (await a)(); }\n",
            .wanted = "async function f() {\n    (await a)();\n}\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "new (a as b)();\n",
            .wanted = "new (a as b)();\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "parentheses over several lines are dropped from operands" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "let { a = (a\n ? b\n : c) } = b;\n",
            .wanted = "let { a = a ? b : c } = b;\n",
        },
        .{
            .source = "class D { a = " ++
                "(aaaaaaaaaaaaaaaaaaaaaaaaaa.x(bbbbbbbbbbbbbbbbbbbbbbbbbbbbb).y(cccccccccc" ++
                "ccccccccccccccccccc).z()); }\n",
            .wanted =
            \\class D {
            \\    a = aaaaaaaaaaaaaaaaaaaaaaaaaa
            \\        .x(bbbbbbbbbbbbbbbbbbbbbbbbbbbbb)
            \\        .y(ccccccccccccccccccccccccccccc)
            \\        .z();
            \\}
            \\
            ,
        },
        .{
            .source = "class D { static a = " ++
                "(aaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "ccccccccccccccccccccccccccccc)); }\n",
            .wanted =
            \\class D {
            \\    static a = aaaaaaaaaaaaaaaaaaaaaaaaaa(
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        ccccccccccccccccccccccccccccc,
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "for (; ; (!(aaaaaaaaaaaaaaaaaaaaaaaaaa || " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbb || ccccccccccccccccccccccccccccc))) b;\n",
            .wanted =
            \\for (
            \\    ;
            \\    ;
            \\    !(
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbb ||
            \\        ccccccccccccccccccccccccccccc
            \\    )
            \\)
            \\    b;
            \\
            ,
        },
        .{
            .source = "function f(a = ({ aaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccccccccccccccc }), b) {}\n",
            .wanted =
            \\function f(
            \\    a = {
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        ccccccccccccccccccccccccccccc,
            \\    },
            \\    b,
            \\) {}
            \\
            ,
        },
        .{
            .source = "function f({ a = (a\n ? b\n : c), c }) {}\n",
            .wanted = "function f({ a = a ? b : c, c }) {}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment in the parentheses of a loop head keeps its place" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "for ((x\n// c\n);;) {}\n",
            .wanted = "for (\n    x;\n    // c\n    ;\n) {}\n",
        },
        .{
            .source = "for ((x\n/* c */\n);;) {}\n",
            .wanted = "for (\n    x;\n    /* c */\n    ;\n) {}\n",
        },
        .{
            .source = "for (a of (b\n/* c */\n)) {}\n",
            .wanted = "/* c */\nfor (a of b) {\n}\n",
        },
        .{
            .source = "for (a of (b\n// c\n)) {}\n",
            .wanted = "// c\nfor (a of b) {\n}\n",
        },
        .{
            .source = "for (\n    x;\n    // c\n    ;\n) {}\n",
            .wanted = "for (\n    x;\n    // c\n    ;\n) {}\n",
        },
        .{
            .source = "for (\n    x;\n    /* c */\n    ;\n) {}\n",
            .wanted = "for (\n    x;\n    /* c */\n    ;\n) {}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment in the parentheses of a computed key goes behind the member" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = { [(a // c\n)]: 1 };\n",
            .wanted = "x = {\n    [a]: 1, // c\n};\n",
        },
        .{
            .source = "x = { [(a\n// c\n)]: 1 };\n",
            .wanted = "x = {\n    [a]: 1,\n    // c\n};\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a returned function type behind a comment has no trailing comma" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = (): /* c */ (aaaaaaaaaaaaaaaaaaaaaaaa: string, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: string) => c => {};\n",
            .wanted =
            \\x = (): /* c */ ((
            \\    aaaaaaaaaaaaaaaaaaaaaaaa: string,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: string,
            \\) => c) => {};
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a computed member behind a function expression has no trailing comma" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "(function () {})[ // c\nb ](c);\n",
            .wanted = "(function () {})[\n    // c\n    b\n](c);\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a generic function type keeps its parentheses where two angles would be a shift" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "interface I extends Z<(<T>(a: T) => T)> {}\n",
            .wanted = "interface I extends Z<(<T>(a: T) => T)> {}\n",
        },
        .{
            .source = "class A implements B<(<T>(a: T) => T), c> {}\n",
            .wanted = "class A implements B<(<T>(a: T) => T), c> {}\n",
        },
        .{
            .source = "x = <(<T>(a: T) => T)>a;\n",
            .wanted = "x = <(<T>(a: T) => T)>a;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a class or function expression keeps its parentheses as a base class" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A extends (class {}) {}\n",
            .wanted = "class A extends (class {}) {}\n",
        },
        .{
            .source = "class A extends (function () {}) {}\n",
            .wanted = "class A extends (function () {}) {}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a call chain in an element keeps the head of a broken last call on its line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <a>{items.filter(a).map((d) => (<b><c>{d}</c><c>{e}</c></b>))}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {items.filter(a).map((d) => (
            \\            <b>
            \\                <c>{d}</c>
            \\                <c>{e}</c>
            \\            </b>
            \\        ))}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>{items.filter(a).map((d) => <b>{d}</b>)}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {items.filter(a).map((d) => (
            \\            <b>{d}</b>
            \\        ))}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source =
            \\x = <a>{items.filter(a).map((d) => d ? (<b><c>{d}</c><c>{e}</c></b>) : null)}</a>;
            \\
            ,
            .wanted =
            \\x = (
            \\    <a>
            \\        {items.filter(a).map((d) =>
            \\            d ? (
            \\                <b>
            \\                    <c>{d}</c>
            \\                    <c>{e}</c>
            \\                </b>
            \\            ) : null,
            \\        )}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a b={items.filter(a).map((d) => (<b><c>{d}</c><c>{e}</c></b>))} />;\n",
            .wanted =
            \\x = (
            \\    <a
            \\        b={items.filter(a).map((d) => (
            \\            <b>
            \\                <c>{d}</c>
            \\                <c>{e}</c>
            \\            </b>
            \\        ))}
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a><i><u>{items.filter(a).map(({ a, b }, i) => " ++
                "(<b><c>{d}</c><c>{e}</c></b>))}</u></i></a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        <i>
            \\            <u>
            \\                {items.filter(a).map(({ a, b }, i) => (
            \\                    <b>
            \\                        <c>{d}</c>
            \\                        <c>{e}</c>
            \\                    </b>
            \\                ))}
            \\            </u>
            \\        </i>
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>{items.filter(a).map((d) => { return 1; })}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {items.filter(a).map((d) => {
            \\            return 1;
            \\        })}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>{items.filter(a).map(<b><c>{d}</c><c>{e}</c></b>)}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {items.filter(a).map(
            \\            <b>
            \\                <c>{d}</c>
            \\                <c>{e}</c>
            \\            </b>,
            \\        )}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = " ++
                "<a>{items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map((d) => " ++
                "<b><c /><c /></b>)}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map((d) => (
            \\            <b>
            \\                <c />
            \\                <c />
            \\            </b>
            \\        ))}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a><b><c " ++
                "d={items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map((d) => { " ++
                "return 1; })} /></b></a>;\n",
            .wanted = "x = (\n" ++
                "    <a>\n" ++
                "        <b>\n" ++
                "            <c\n" ++
                "                " ++
                "d={items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map((d) => {\n" ++
                "                    return 1;\n" ++
                "                })}\n" ++
                "            />\n" ++
                "        </b>\n" ++
                "    </a>\n" ++
                ");\n",
        },
        .{
            .source = "function f() { return <a><b><c " ++
                "d={items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map((d) => <b><c " ++
                "/><c /></b>)} /></b></a>; }\n",
            .wanted = "function f() {\n" ++
                "    return (\n" ++
                "        <a>\n" ++
                "            <b>\n" ++
                "                <c\n" ++
                "                    " ++
                "d={items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map((d) => (\n" ++
                "                        <b>\n" ++
                "                            <c />\n" ++
                "                            <c />\n" ++
                "                        </b>\n" ++
                "                    ))}\n" ++
                "                />\n" ++
                "            </b>\n" ++
                "        </a>\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "x = <a>{b.map((c) => { return " ++
                "<b><c>{items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map((d) => " ++
                "<b><c /><c /></b>)}</c></b>; })}</a>;\n",
            .wanted = "x = (\n" ++
                "    <a>\n" ++
                "        {b.map((c) => {\n" ++
                "            return (\n" ++
                "                <b>\n" ++
                "                    <c>\n" ++
                "                        " ++
                "{items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map((d) => (\n" ++
                "                            <b>\n" ++
                "                                <c />\n" ++
                "                                <c />\n" ++
                "                            </b>\n" ++
                "                        ))}\n" ++
                "                    </c>\n" ++
                "                </b>\n" ++
                "            );\n" ++
                "        })}\n" ++
                "    </a>\n" ++
                ");\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a call chain in an element breaks when the head of its last call is too wide" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <a><b><c " ++
                "d={items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map((d) => " ++
                "{ return 1; })} /></b></a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        <b>
            \\            <c
            \\                d={items
            \\                    .filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)
            \\                    .map((d) => {
            \\                        return 1;
            \\                    })}
            \\            />
            \\        </b>
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "function f() { return <a><b><c " ++
                "d={items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map((d) => " ++
                "<b><c /><c /></b>)} /></b></a>; }\n",
            .wanted =
            \\function f() {
            \\    return (
            \\        <a>
            \\            <b>
            \\                <c
            \\                    d={items
            \\                        .filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)
            \\                        .map((d) => (
            \\                            <b>
            \\                                <c />
            \\                                <c />
            \\                            </b>
            \\                        ))}
            \\                />
            \\            </b>
            \\        </a>
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "x = <a>{b.map((c) => { return " ++
                "<b><c>{items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map((d) => " ++
                "<b><c /><c /></b>)}</c></b>; })}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {b.map((c) => {
            \\            return (
            \\                <b>
            \\                    <c>
            \\                        {items
            \\                            .filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)
            \\                            .map((d) => (
            \\                                <b>
            \\                                    <c />
            \\                                    <c />
            \\                                </b>
            \\                            ))}
            \\                    </c>
            \\                </b>
            \\            );
            \\        })}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a><b><c " ++
                "data-name={items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map((d) " ++
                "=> { return 1; })} /></b></a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        <b>
            \\            <c
            \\                data-name={items
            \\                    .filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)
            \\                    .map((d) => {
            \\                        return 1;
            \\                    })}
            \\            />
            \\        </b>
            \\    </a>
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

test "a call chain beside an operator in an element breaks at its calls" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\x = <a>{q && items.filter((a) => a.b).map((d) => (<b><c>{d}</c><c>{e}</c></b>))}</a>;
            \\
            ,
            .wanted =
            \\x = (
            \\    <a>
            \\        {q &&
            \\            items
            \\                .filter((a) => a.b)
            \\                .map((d) => (
            \\                    <b>
            \\                        <c>{d}</c>
            \\                        <c>{e}</c>
            \\                    </b>
            \\                ))}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>{q && " ++
                "items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map(bbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb, c)}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {q &&
            \\            items
            \\                .filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)
            \\                .map(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, c)}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>{q && r && items.a(b).c(d).e((f) => g)}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {q &&
            \\            r &&
            \\            items
            \\                .a(b)
            \\                .c(d)
            \\                .e((f) => g)}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>{q ? " ++
                "items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map(" ++
                "(d) => { return 1; }) : null}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {q
            \\            ? items
            \\                  .filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)
            \\                  .map((d) => {
            \\                      return 1;
            \\                  })
            \\            : null}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source =
            \\x = <a>{q ? null : items.filter((a) => a.b).map((d) => { return 1; })}</a>;
            \\
            ,
            .wanted =
            \\x = (
            \\    <a>
            \\        {q
            \\            ? null
            \\            : items
            \\                  .filter((a) => a.b)
            \\                  .map((d) => {
            \\                      return 1;
            \\                  })}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a b={q && " ++
                "items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map((d) => " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.c)} />;\n",
            .wanted =
            \\x = (
            \\    <a
            \\        b={
            \\            q &&
            \\            items
            \\                .filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)
            \\                .map((d) => bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.c)
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a b={q ? " ++
                "items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map(bbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbb, c) : null} />;\n",
            .wanted =
            \\x = (
            \\    <a
            \\        b={
            \\            q
            \\                ? items
            \\                      .filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)
            \\                      .map(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, c)
            \\                : null
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "x = " ++
                "<a>{items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map(bbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbb, c) && q}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {items
            \\            .filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)
            \\            .map(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, c) && q}
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>{q ?? " ++
                "this.props.items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map(bbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb)}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {q ??
            \\            this.props.items
            \\                .filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)
            \\                .map(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)}
            \\    </a>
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

test "a comment in the parentheses of an element stays in them" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f() { return (<a>b</a>\n// c\n); }\n",
            .wanted = "function f() {\n    return (\n        <a>b</a>\n        // c\n    );\n}\n",
        },
        .{
            .source = "x = (<a>b</a>\n// c\n);\n",
            .wanted = "x = (\n    <a>b</a>\n    // c\n);\n",
        },
        .{
            .source = "x = (<a>b</a> // c\n);\n",
            .wanted = "x = (\n    <a>b</a> // c\n);\n",
        },
        .{
            .source = "x = (<a><b /><c /></a> /* c */ );\n",
            .wanted = "x = (\n    <a>\n        <b />\n        <c />\n    </a> /* c */\n);\n",
        },
        .{
            .source = "x = a && (<a>b</a>\n// c\n);\n",
            .wanted = "x = a && (\n    <a>b</a>\n    // c\n);\n",
        },
        .{
            .source = "x = <u>{a && (<a>b</a>\n// c\n)}</u>;\n",
            .wanted =
            \\x = (
            \\    <u>
            \\        {a && (
            \\            <a>b</a>
            \\            // c
            \\        )}
            \\    </u>
            \\);
            \\
            ,
        },
        .{
            .source = "f(() => (<a>b</a> // c\n));\n",
            .wanted = "f(() => (\n    <a>b</a> // c\n));\n",
        },
        .{
            .source = "x = { a: (<a>b</a>\n// c\n) };\n",
            .wanted = "x = {\n    a: (\n        <a>b</a>\n        // c\n    ),\n};\n",
        },
        .{
            .source = "(<a>b</a>\n// c\n).c;\n",
            .wanted = "(\n    <a>b</a>\n    // c\n).c;\n",
        },
        .{
            .source = "x = a ? (<a>b</a>\n// c\n) : c;\n",
            .wanted = "x = a ? (\n    <a>b</a>\n    // c\n) : (\n    c\n);\n",
        },
        .{
            .source = "x = ( /* c */ <a><b /><c /></a>);\n",
            .wanted = "x = (\n    /* c */ <a>\n        <b />\n        <c />\n    </a>\n);\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment behind an element in a list follows its comma" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "f(<a>b</a>\n// c\n);\n",
            .wanted = "f(\n    <a>b</a>,\n    // c\n);\n",
        },
        .{
            .source = "x = [<a>b</a>\n// c\n];\n",
            .wanted = "x = [\n    <a>b</a>,\n    // c\n];\n",
        },
        .{
            .source = "x = {a: <a>b</a>\n// c\n};\n",
            .wanted = "x = {\n    a: <a>b</a>,\n    // c\n};\n",
        },
        .{
            .source = "x = {a: (<a>b</a>\n// c\n), b: 1};\n",
            .wanted = "x = {\n    a: (\n        <a>b</a>\n        // c\n    ),\n    b: 1,\n};\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a broken intersection type indents its members inside brackets" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type E = [Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa & " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb & Dddddddddddddddddddddddddddd];\n",
            .wanted =
            \\type E = [
            \\    Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &
            \\        Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb &
            \\        Dddddddddddddddddddddddddddd,
            \\];
            \\
            ,
        },
        .{
            .source = "type E = { a: Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa & " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb & Dddddddddddddddddddddddddddd };\n",
            .wanted =
            \\type E = {
            \\    a: Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &
            \\        Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb &
            \\        Dddddddddddddddddddddddddddd;
            \\};
            \\
            ,
        },
        .{
            .source = "type E = x | (Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa & " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb & Dddddddddddddddddddddddddddd);\n",
            .wanted =
            \\type E =
            \\    | x
            \\    | (Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &
            \\          Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb &
            \\          Dddddddddddddddddddddddddddd);
            \\
            ,
        },
        .{
            .source = "type E = (a: x) => Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa & " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb & Dddddddddddddddddddddddddddd;\n",
            .wanted =
            \\type E = (
            \\    a: x,
            \\) => Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &
            \\    Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb &
            \\    Dddddddddddddddddddddddddddd;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment between the members of an intersection type indents the next member" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type E = [A & // c\nB];\n",
            .wanted = "type E = [\n    A & // c\n        B,\n];\n",
        },
        .{
            .source = "type E = G<A & // c\nB & D>;\n",
            .wanted = "type E = G<\n    A & // c\n        B &\n        D\n>;\n",
        },
        .{
            .source = "function f(a: A & // c\nB) {}\n",
            .wanted = "function f(\n    a: A & // c\n        B,\n) {}\n",
        },
        .{
            .source = "type E = { a: A & // c\nB };\n",
            .wanted = "type E = {\n    a: A & // c\n        B;\n};\n",
        },
        .{
            .source = "type T<U extends A & // c\nB> = U;\n",
            .wanted = "type T<\n    U extends A & // c\n        B,\n> = U;\n",
        },
        .{
            .source = "type E = [A &\n// c\nB];\n",
            .wanted = "type E = [\n    A &\n        // c\n        B,\n];\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a conditional stays behind the equals sign of a broken annotation" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export const f: (\n" ++
                "  aaaaaaaaaaaaaaaaaaaaaaaaaa: Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "cccccccccccccccccc: Ddddddddddddddddddddd,\n" ++
                ") => void = __FEATURE__\n" ++
                "  ? __TEST__\n" ++
                "    ? // c\n" ++
                "      (fn: any, s: any) => q(fn, s)\n" ++
                "    : q\n" ++
                "  : p\n",
            .wanted =
            \\export const f: (
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaa: Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    cccccccccccccccccc: Ddddddddddddddddddddd,
            \\) => void = __FEATURE__
            \\    ? __TEST__
            \\        ? // c
            \\          (fn: any, s: any) => q(fn, s)
            \\        : q
            \\    : p;
            \\
            ,
        },
        .{
            .source = "const f: (aaaaaaaaaaaaaaaaaaaaaaaaaa: " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccccccccccc: " ++
                "Ddddddddddddddddddddd) => void = Xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx ? " ++
                "yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy : zzzzzzzzzzzzzzzzzzzzz;\n",
            .wanted =
            \\const f: (
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaa: Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    cccccccccccccccccc: Ddddddddddddddddddddd,
            \\) => void = Xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
            \\    ? yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy
            \\    : zzzzzzzzzzzzzzzzzzzzz;
            \\
            ,
        },
        .{
            .source = "const f: { aaaaaaaaaaaaaaaaaaaaaaaaaa: " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccccccccccc: Ddddddddddddddddddddd " ++
                "} = Xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx ? " ++
                "yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy : zzzzzzzzzzzzzzzzzzzzz;\n",
            .wanted =
            \\const f: {
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaa: Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb;
            \\    cccccccccccccccccc: Ddddddddddddddddddddd;
            \\} = Xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
            \\    ? yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy
            \\    : zzzzzzzzzzzzzzzzzzzzz;
            \\
            ,
        },
        .{
            .source = "const f: Map<Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb> = " ++
                "Xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx ? " ++
                "yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy : zzzzzzzzzzzzzzzzzzzzz;\n",
            .wanted =
            \\const f: Map<
            \\    Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\> = Xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
            \\    ? yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy
            \\    : zzzzzzzzzzzzzzzzzzzzz;
            \\
            ,
        },
        .{
            .source = "function g(f: (aaaaaaaaaaaaaaaaaaaaaaaaaa: " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccccccccccc: " ++
                "Ddddddddddddddddddddd) => void = X\n" ++
                " ? // c\n" ++
                " y : z) {}\n",
            .wanted =
            \\function g(
            \\    f: (
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaa: Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        cccccccccccccccccc: Ddddddddddddddddddddd,
            \\    ) => void = X
            \\        ? // c
            \\          y
            \\        : z,
            \\) {}
            \\
            ,
        },
        .{
            .source = "const f: (aaaaaaaaaaaaaaaaaaaaaaaaaa: " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccccccccccc: " ++
                "Ddddddddddddddddddddd) => void = " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
                "xxxxxxxxxxxxxxxxx.yyyy;\n",
            .wanted = "const f: (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaa: Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
                "    cccccccccccccccccc: Ddddddddddddddddddddd,\n" ++
                ") => void =\n" ++
                "    " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
                "xxxxxxxxxxxxxxxxx.yyyy;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a broken call in a template hole is indented from its template line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "describe(\"a\", () => {\n" ++
                "\tdescribe(\"b\", () => {\n" ++
                "\t\tit(\"c\", async () => {\n" ++
                "\t\t\tconst teardown = createCustomTeardown({\n" ++
                "\t\t\t\tcwd,\n" ++
                "\t\t\t\tfiles: {\n" ++
                "\t\t\t\t\t\"test.js\": `\n" ++
                "                        const { ESLint } = require(${JSON.stringify(\n" ++
                "\t\t\t\t\t\t\trequire.resolve(\"eslint\"),\n" ++
                "\t\t\t\t\t\t)});\n" ++
                "                    `,\n" ++
                "\t\t\t\t},\n" ++
                "\t\t\t});\n" ++
                "\t\t});\n" ++
                "\t});\n" ++
                "});\n",
            .wanted =
            \\describe("a", () => {
            \\    describe("b", () => {
            \\        it("c", async () => {
            \\            const teardown = createCustomTeardown({
            \\                cwd,
            \\                files: {
            \\                    "test.js": `
            \\                        const { ESLint } = require(${JSON.stringify(
            \\                            require.resolve("eslint"),
            \\                        )});
            \\                    `,
            \\                },
            \\            });
            \\        });
            \\    });
            \\});
            \\
            ,
        },
        .{
            .source =
            \\const a = { b: { c: `
            \\    foo
            \\    const { E } = require(${JSON.stringify(
            \\ require.resolve("eslint-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"), bbbbbbbbbbbbbbbbb,
            \\)});
            \\    end` } };
            \\
            ,
            .wanted =
            \\const a = {
            \\    b: {
            \\        c: `
            \\    foo
            \\    const { E } = require(${JSON.stringify(
            \\        require.resolve("eslint-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
            \\        bbbbbbbbbbbbbbbbb,
            \\    )});
            \\    end`,
            \\    },
            \\};
            \\
            ,
        },
        .{
            .source =
            \\function f() { function g() { return { a: `
            \\                        foo
            \\                        const { E } = require(${JSON.stringify(
            \\ require.resolve("eslint-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"), bbbbbbbbbbbbbbbbb,
            \\)});
            \\                        end` }; } }
            \\
            ,
            .wanted =
            \\function f() {
            \\    function g() {
            \\        return {
            \\            a: `
            \\                        foo
            \\                        const { E } = require(${JSON.stringify(
            \\                            require.resolve(
            \\                                "eslint-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            \\                            ),
            \\                            bbbbbbbbbbbbbbbbb,
            \\                        )});
            \\                        end`,
            \\        };
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source =
            \\const a = `
            \\  foo
            \\  const { E } = require(${JSON.stringify(
            \\ require.resolve("eslint-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"), bbbbbbbbbbbbbbbbb,
            \\)});
            \\  end`;
            \\
            ,
            .wanted =
            \\const a = `
            \\  foo
            \\  const { E } = require(${JSON.stringify(
            \\      require.resolve("eslint-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
            \\      bbbbbbbbbbbbbbbbb,
            \\  )});
            \\  end`;
            \\
            ,
        },
        .{
            .source =
            \\const a = `
            \\              foo
            \\              const { E } = require(${JSON.stringify(
            \\ require.resolve("eslint-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"), bbbbbbbbbbbbbbbbb,
            \\)});
            \\              end`;
            \\
            ,
            .wanted =
            \\const a = `
            \\              foo
            \\              const { E } = require(${JSON.stringify(
            \\                  require.resolve("eslint-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
            \\                  bbbbbbbbbbbbbbbbb,
            \\              )});
            \\              end`;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a type parameter list keeps its comma in front of a comment" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <T,>/* c */(a, b) => c;\n",
            .wanted = "x = <T,> /* c */(a, b) => c;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_tsx(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the word of a const cast declares nothing" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const a = [b] as const, c = 1;\n",
            .wanted = "const a = [b] as const,\n    c = 1;\n",
        },
        .{
            .source = "let a = b as const, c = 1, d = 2;\n",
            .wanted = "let a = b as const,\n    c = 1,\n    d = 2;\n",
        },
        .{
            .source = "const a = 1, b = [c] as const, d = 1;\n",
            .wanted = "const a = 1,\n    b = [c] as const,\n    d = 1;\n",
        },
        .{
            .source = "const a = [b] /* d */ as /* e */ const, c = 1;\n",
            .wanted = "const a = [b] /* d */ as /* e */ const,\n    c = 1;\n",
        },
        .{
            .source = "function f() { const a = [b] as const, c = 1; }\n",
            .wanted = "function f() {\n    const a = [b] as const,\n        c = 1;\n}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the colon behind the parameters of a function is no branch of a conditional" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "switch (a) { case b ? c : d: function f(a: b): c { d; } }\n",
            .wanted =
            \\switch (a) {
            \\    case b ? c : d:
            \\        function f(a: b): c {
            \\            d;
            \\        }
            \\}
            \\
            ,
        },
        .{
            .source = "a ? function (): b { c; } : d;\n",
            .wanted = "a\n    ? function (): b {\n          c;\n      }\n    : d;\n",
        },
        .{
            .source = "a ? function* (): b { c; } : d;\n",
            .wanted = "a\n    ? function* (): b {\n          c;\n      }\n    : d;\n",
        },
        .{
            .source = "a ? async function b<T>(c: d): e { f; } : g;\n",
            .wanted = "a\n    ? async function b<T>(c: d): e {\n          f;\n      }\n    : g;\n",
        },
        .{
            .source = "x = a ? function (b?: c): d { e; } : f;\n",
            .wanted = "x = a\n    ? function (b?: c): d {\n          e;\n      }\n    : f;\n",
        },
        .{
            .source = "x = { a: b ? function (): c { d; } : e, f: 1 };\n",
            .wanted =
            \\x = {
            \\    a: b
            \\        ? function (): c {
            \\              d;
            \\          }
            \\        : e,
            \\    f: 1,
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

test "a function or class that an arrow argument returns stands below the arrow" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "y.then(() => function (a) { b; });\n",
            .wanted =
            \\y.then(
            \\    () =>
            \\        function (a) {
            \\            b;
            \\        },
            \\);
            \\
            ,
        },
        .{
            .source = "y(c, () => function (a) { b; });\n",
            .wanted =
            \\y(
            \\    c,
            \\    () =>
            \\        function (a) {
            \\            b;
            \\        },
            \\);
            \\
            ,
        },
        .{
            .source = "y.then(() => class { a = 1; });\n",
            .wanted = "y.then(\n    () =>\n        class {\n            a = 1;\n        },\n);\n",
        },
        .{
            .source = "y.then((a) => (b) => function (c) { d; });\n",
            .wanted =
            \\y.then(
            \\    (a) => (b) =>
            \\        function (c) {
            \\            d;
            \\        },
            \\);
            \\
            ,
        },
        .{
            .source = "y.then(async () => function a() { b; });\n",
            .wanted =
            \\y.then(
            \\    async () =>
            \\        function a() {
            \\            b;
            \\        },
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

test "the body of an arrow that is exported by default stands below the arrow" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export default () => function (a) { b; };\n",
            .wanted = "export default () =>\n    function (a) {\n        b;\n    };\n",
        },
        .{
            .source = "export default (a) => " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaa, aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa);\n",
            .wanted =
            \\export default (a) =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    );
            \\
            ,
        },
        .{
            .source = "export default (a) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa;\n",
            .wanted =
            \\export default (a) =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa;
            \\
            ,
        },
        .{
            .source = "export default async () => async function (a) { b; };\n",
            .wanted = "export default async () =>\n    async function (a) {\n        b;\n    };\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the body of an annotated arrow that is exported by default stands below it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export default (a: A): B => " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaa, aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa);\n",
            .wanted =
            \\export default (a: A): B =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    );
            \\
            ,
        },
        .{
            .source = "export default <T,>(a: T): B<T> => " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaa, aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa);\n",
            .wanted =
            \\export default <T>(a: T): B<T> =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    );
            \\
            ,
        },
        .{
            .source = "export default async (a: A): Promise<B[]> => " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaa, aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa);\n",
            .wanted =
            \\export default async (a: A): Promise<B[]> =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    );
            \\
            ,
        },
        .{
            .source = "export default (a: A): a is B => " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && b;\n",
            .wanted =
            \\export default (a: A): a is B =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&
            \\    b;
            \\
            ,
        },
        .{
            .source = "export default (a: A): () => B => " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaa, aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa);\n",
            .wanted =
            \\export default (a: A): (() => B) =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    );
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment behind a case label moves into the block of the label" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "switch (a) { case b: // c\n{ x; } }\n",
            .wanted = "switch (a) {\n    case b: {\n        // c\n        x;\n    }\n}\n",
        },
        .{
            .source = "switch (a) { case b: // c\n{ x; break; }\ncase d: e; }\n",
            .wanted =
            \\switch (a) {
            \\    case b: {
            \\        // c
            \\        x;
            \\        break;
            \\    }
            \\    case d:
            \\        e;
            \\}
            \\
            ,
        },
        .{
            .source = "switch (a) { default: // c\n{ x; } }\n",
            .wanted = "switch (a) {\n    default: {\n        // c\n        x;\n    }\n}\n",
        },
        .{
            .source = "switch (a) { case b: // c\n{} }\n",
            .wanted = "switch (a) {\n    case b: {\n        // c\n    }\n}\n",
        },
        .{
            .source = "switch (a) { case b: // c\n { // d\n x; } }\n",
            .wanted =
            \\switch (a) {
            \\    case b: {
            \\        // c
            \\        // d
            \\        x;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source =
            \\switch (a) { case b: { // c
            \\ x; } case d: // e
            \\ { y; }
            \\// f
            \\ case g: { z; } }
            \\
            ,
            .wanted =
            \\switch (a) {
            \\    case b: {
            \\        // c
            \\        x;
            \\    }
            \\    case d: {
            \\        // e
            \\        y;
            \\    }
            \\    // f
            \\    case g: {
            \\        z;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "switch (a) { case b: // c\n{ const d = 1; }\n\ncase e: // f\n\n{ g; } }\n",
            .wanted =
            \\switch (a) {
            \\    case b: {
            \\        // c
            \\        const d = 1;
            \\    }
            \\
            \\    case e: {
            \\        // f
            \\        g;
            \\    }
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

test "a function, an object or a call in a template hole is indented from the line of the hole" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = `\n    b=${e => {\nlet a;\n}}\n    c`;\n",
            .wanted = "x = `\n    b=${(e) => {\n        let a;\n    }}\n    c`;\n",
        },
        .{
            .source = "f(`\n\t\t\t\t\t\tb=${e => {\nlet a;\n}}\n\t\t\t\t\t\tc`);\n",
            .wanted = "f(`\n" ++
                "\t\t\t\t\t\tb=${(e) => {\n" ++
                "                            let a;\n" ++
                "                        }}\n" ++
                "\t\t\t\t\t\tc`);\n",
        },
        .{
            .source = "x = `\nb=${{ a: b,\nc: d }}\nc`;\n",
            .wanted = "x = `\nb=${{ a: b, c: d }}\nc`;\n",
        },
        .{
            .source = "x = `\n          b=${{\na: b, c: { e: f,\ng: h } }}\n          c`;\n",
            .wanted =
            \\x = `
            \\          b=${{
            \\              a: b,
            \\              c: { e: f, g: h },
            \\          }}
            \\          c`;
            \\
            ,
        },
        .{
            .source = "x = { a: { b: `\n  <a>\n  ${{\na: b, c: { e: f,\ng: h } }}</a>` } };\n",
            .wanted =
            \\x = {
            \\    a: {
            \\        b: `
            \\  <a>
            \\  ${{
            \\      a: b,
            \\      c: { e: f, g: h },
            \\  }}</a>`,
            \\    },
            \\};
            \\
            ,
        },
        .{
            .source = "const a = b`\n    <a>\n    ${f(e => {\nlet a;\n})}</a>`;\n",
            .wanted = "const a = b`\n    <a>\n    ${f((e) => {\n        let a;\n    })}</a>`;\n",
        },
        .{
            .source = "x = `\n  b=${a ? {\nb: c } : d}\n  c`;\n",
            .wanted =
            \\x = `
            \\  b=${
            \\      a
            \\          ? {
            \\                b: c,
            \\            }
            \\          : d
            \\  }
            \\  c`;
            \\
            ,
        },
        .{
            .source = "x = `\n          <a>\n          ${a && (() => {\nb;\n})}</a>`;\n",
            .wanted =
            \\x = `
            \\          <a>
            \\          ${
            \\              a &&
            \\              (() => {
            \\                  b;
            \\              })
            \\          }</a>`;
            \\
            ,
        },
        .{
            .source = "function g() {\n" ++
                "return b`\n" ++
                "\t\tb=${() => {\n" ++
                "if (a) {\n" ++
                "b;\n" ++
                "}\n" ++
                "}}\n" ++
                "\t\tc`;\n" ++
                "}\n",
            .wanted = "function g() {\n" ++
                "    return b`\n" ++
                "\t\tb=${() => {\n" ++
                "            if (a) {\n" ++
                "                b;\n" ++
                "            }\n" ++
                "        }}\n" ++
                "\t\tc`;\n" ++
                "}\n",
        },
        .{
            .source = "f((a) => b`\n          b=${a.b(c).d((e) => {\nf;\n})}\n          c`);\n",
            .wanted =
            \\f(
            \\    (a) => b`
            \\          b=${a.b(c).d((e) => {
            \\              f;
            \\          })}
            \\          c`,
            \\);
            \\
            ,
        },
        .{
            .source = "x = `\n    b=${`x\n    ${() => {\na;\n}}`}\n    c`;\n",
            .wanted = "x = `\n    b=${`x\n    ${() => {\n        a;\n    }}`}\n    c`;\n",
        },
        .{
            .source = "x = `\n    b=${{\nb() {\nc;\n} }}\n    c`;\n",
            .wanted =
            \\x = `
            \\    b=${{
            \\        b() {
            \\            c;
            \\        },
            \\    }}
            \\    c`;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a chain in an element breaks every link when an earlier call takes a function" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <div>{scopes.filter((scope) => scope.value !== " ++
                "\"\").map((scope, i) => (<FilterChip query={this.props.query} " ++
                "onFilterChosen={this.onSearchScopeClicked} key={i} value={scope.value} " ++
                "name={scope.name} />))}</div>;\n",
            .wanted =
            \\x = (
            \\    <div>
            \\        {scopes
            \\            .filter((scope) => scope.value !== "")
            \\            .map((scope, i) => (
            \\                <FilterChip
            \\                    query={this.props.query}
            \\                    onFilterChosen={this.onSearchScopeClicked}
            \\                    key={i}
            \\                    value={scope.value}
            \\                    name={scope.name}
            \\                />
            \\            ))}
            \\    </div>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <div>{scopes.filter((scope) => scope).map((scope, i) => " ++
                "(<FilterChip query={this.props.query} " ++
                "onFilterChosen={this.onSearchScopeClicked} key={i} value={scope.value} " ++
                "name={scope.name} />))}</div>;\n",
            .wanted =
            \\x = (
            \\    <div>
            \\        {scopes
            \\            .filter((scope) => scope)
            \\            .map((scope, i) => (
            \\                <FilterChip
            \\                    query={this.props.query}
            \\                    onFilterChosen={this.onSearchScopeClicked}
            \\                    key={i}
            \\                    value={scope.value}
            \\                    name={scope.name}
            \\                />
            \\            ))}
            \\    </div>
            \\);
            \\
            ,
        },
        .{
            .source = "x = (\n" ++
                "<div>\n" ++
                "{scopes.filter((scope) => scope.value !== \"\").map((scope, i) => " ++
                "(<FilterChip query={this.props.query} " ++
                "onFilterChosen={this.onSearchScopeClicked} key={i} value={scope.value} " ++
                "name={scope.name} />))}\n" ++
                "</div>);\n",
            .wanted =
            \\x = (
            \\    <div>
            \\        {scopes
            \\            .filter((scope) => scope.value !== "")
            \\            .map((scope, i) => (
            \\                <FilterChip
            \\                    query={this.props.query}
            \\                    onFilterChosen={this.onSearchScopeClicked}
            \\                    key={i}
            \\                    value={scope.value}
            \\                    name={scope.name}
            \\                />
            \\            ))}
            \\    </div>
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

test "a member named function keeps the conditional around it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a ? b.function(null, c) : d ? e : f;\n",
            .wanted = "x = a ? b.function(null, c) : d ? e : f;\n",
        },
        .{
            .source = "x = a ? b?.function(c) : d;\n",
            .wanted = "x = a ? b?.function(c) : d;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the code behind a template hole at the start of a line keeps its level" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\function f() { return { m: () => { g({ k: q ? `
            \\${a}` : 1 + bbbbbbbbbbbb(c), z: 1 }); } }; }
            \\
            ,
            .wanted =
            \\function f() {
            \\    return {
            \\        m: () => {
            \\            g({
            \\                k: q
            \\                    ? `
            \\${a}`
            \\                    : 1 + bbbbbbbbbbbb(c),
            \\                z: 1,
            \\            });
            \\        },
            \\    };
            \\}
            \\
            ,
        },
        .{
            .source = "d(\"a\", () => { h(`\n" ++
                "${a}\n" ++
                "` + aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, 2); });\n",
            .wanted =
            \\d("a", () => {
            \\    h(
            \\        `
            \\${a}
            \\` +
            \\            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +
            \\            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +
            \\            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\        2,
            \\    );
            \\});
            \\
            ,
        },
        .{
            .source =
            \\function f() { return `
            \\${a}`.map((a) => { b; }).filter((c) => { d; }).x(1); }
            \\
            ,
            .wanted =
            \\function f() {
            \\    return `
            \\${a}`
            \\        .map((a) => {
            \\            b;
            \\        })
            \\        .filter((c) => {
            \\            d;
            \\        })
            \\        .x(1);
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { return `\n" ++
                "${a}\n" ++
                "`.trim().split(\"x\").map((a) => " ++
                "a.b).filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).join(aaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaa); }\n",
            .wanted =
            \\function f() {
            \\    return `
            \\${a}
            \\`
            \\        .trim()
            \\        .split("x")
            \\        .map((a) => a.b)
            \\        .filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)
            \\        .join(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa);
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

test "an object or a function at the start of a statement or an arrow body is bracketed alone" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "++({}.a);\n",
            .wanted = "++{}.a;\n",
        },
        .{
            .source = "() => ({ a }.a).b;\n",
            .wanted = "() => ({ a }).a.b;\n",
        },
        .{
            .source = "() => ({ a }.a.b).c();\n",
            .wanted = "() => ({ a }).a.b.c();\n",
        },
        .{
            .source = "() => (({ a }.a).b)[c];\n",
            .wanted = "() => ({ a }).a.b[c];\n",
        },
        .{
            .source = "() => ({ a }.a) + 1;\n",
            .wanted = "() => ({ a }).a + 1;\n",
        },
        .{
            .source = "() => ({ a }.a)`x`;\n",
            .wanted = "() => ({ a }).a`x`;\n",
        },
        .{
            .source = "() => --({}.a);\n",
            .wanted = "() => --{}.a;\n",
        },
        .{
            .source = "() => (function () {}.a)++;\n",
            .wanted = "() => function () {}.a++;\n",
        },
        .{
            .source = "() => a + ({ a }.a).b;\n",
            .wanted = "() => a + { a }.a.b;\n",
        },
        .{
            .source = "({}.a)++;\n",
            .wanted = "({}).a++;\n",
        },
        .{
            .source = "({}.a)--, b;\n",
            .wanted = "({}).a--, b;\n",
        },
        .{
            .source = "(function () {}.name)++;\n",
            .wanted = "(function () {}).name++;\n",
        },
        .{
            .source = "(class {}.name)--;\n",
            .wanted = "(class {}).name--;\n",
        },
        .{
            .source = "(({}.a))++;\n",
            .wanted = "({}).a++;\n",
        },
        .{
            .source = "({}[a])++;\n",
            .wanted = "({})[a]++;\n",
        },
        .{
            .source = "() => ({}.a)++;\n",
            .wanted = "() => ({}).a++;\n",
        },
        .{
            .source = "() => ({ a }.a)--;\n",
            .wanted = "() => ({ a }).a--;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an object that leads a non-null mark or a base class keeps its brackets" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "() => ({}.a)! as any;\n",
            .wanted = "() => ({}).a! as any;\n",
        },
        .{
            .source = "class A extends (a.b) {}\n",
            .wanted = "class A extends a.b {}\n",
        },
        .{
            .source = "({}.a)!++;\n",
            .wanted = "({}).a!++;\n",
        },
        .{
            .source = "({}.a!)--;\n",
            .wanted = "({}).a!--;\n",
        },
        .{
            .source = "() => ({}.a)!++;\n",
            .wanted = "() => ({}).a!++;\n",
        },
        .{
            .source = "class A extends ({}.a) {}\n",
            .wanted = "class A extends ({}.a) {}\n",
        },
        .{
            .source = "class A extends ({}.a()) implements B {}\n",
            .wanted = "class A extends ({}.a()) implements B {}\n",
        },
        .{
            .source = "class A extends ({}.a)<T> {}\n",
            .wanted = "class A extends ({}.a)<T> {}\n",
        },
        .{
            .source = "x = class extends ({}.a) {};\n",
            .wanted = "x = class extends ({}.a) {};\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an element keeps the parentheses of the head of a statement" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "if (<b />) c();\n",
            .wanted = "if (<b />) c();\n",
        },
        .{
            .source = "if ((<b />)) c();\n",
            .wanted = "if (<b />) c();\n",
        },
        .{
            .source = "if (a) c(); else if (<b />) d();\n",
            .wanted = "if (a) c();\nelse if (<b />) d();\n",
        },
        .{
            .source = "while (<b />) c();\n",
            .wanted = "while (<b />) c();\n",
        },
        .{
            .source = "do {} while (<b />);\n",
            .wanted = "do {} while (<b />);\n",
        },
        .{
            .source = "switch (<b />) {}\n",
            .wanted = "switch (<b />) {\n}\n",
        },
        .{
            .source = "for (; <b />; ) c();\n",
            .wanted = "for (; <b />; ) c();\n",
        },
        .{
            .source = "if (<b x={aaa} y={bbb} z={ccc} />) c();\n",
            .wanted = "if (<b x={aaa} y={bbb} z={ccc} />) c();\n",
        },
        .{
            .source = "with (<b />) c();\n",
            .wanted = "with (<b />) c();\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a type parameter in a template hole keeps the comma that marks it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "`${<T,>(x) => x}`;\n",
            .wanted = "`${<T,>(x) => x}`;\n",
        },
        .{
            .source = "`a${<T,>(x) => x}b${<T,>(y) => y}`;\n",
            .wanted = "`a${<T,>(x) => x}b${<T,>(y) => y}`;\n",
        },
        .{
            .source = "`${<const T,>(x) => x}`;\n",
            .wanted = "`${<const T,>(x) => x}`;\n",
        },
        .{
            .source = "`${a<T>(x)}`;\n",
            .wanted = "`${a<T>(x)}`;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_tsx(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a non-null mark behind a comment leaves the arguments of the call apart" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = value /* c */!<T>(configuration, getElementById372, callba" ++
                "ckNameForUser, configuration, configurations);\n",
            .wanted =
            \\x = value /* c */!<T>(
            \\    configuration,
            \\    getElementById372,
            \\    callbackNameForUser,
            \\    configuration,
            \\    configurations,
            \\);
            \\
            ,
        },
        .{
            .source = "x = a[b] /* c */!<T>(configuration, getElementById372, callbac" ++
                "kNameForUser, configuration, configurations);\n",
            .wanted =
            \\x = a[b] /* c */!<T>(
            \\    configuration,
            \\    getElementById372,
            \\    callbackNameForUser,
            \\    configuration,
            \\    configurations,
            \\);
            \\
            ,
        },
        .{
            .source = "x = this /* c */!!<T>(configuration, getElementById372, callba" ++
                "ckNameForUser, configuration, configurations);\n",
            .wanted =
            \\x = this /* c */!!<T>(
            \\    configuration,
            \\    getElementById372,
            \\    callbackNameForUser,
            \\    configuration,
            \\    configurations,
            \\);
            \\
            ,
        },
        .{
            .source = "if (a) /* c */ !(<T>b);\n",
            .wanted = "if (a) /* c */ !(<T>b);\n",
        },
        .{
            .source = "x = a && /* c */ !b;\n",
            .wanted = "x = a && /* c */ !b;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a dropped empty statement keeps the blank line its place gives it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{ .source = "a;\n;\n;\nb;\n", .wanted = "a;\nb;\n" },
        .{ .source = "a;\n;\n\n;\nb;\n", .wanted = "a;\n\nb;\n" },
        .{ .source = "a;\n\n;\n;\nb;\n", .wanted = "a;\nb;\n" },
        .{ .source = "a;\n;\n;\n\nb;\n", .wanted = "a;\n\nb;\n" },
        .{ .source = "a\n\n;\nb;\n", .wanted = "a;\n\nb;\n" },
        .{ .source = "a\n\n;[b].c\n", .wanted = "a;\n\n[b].c;\n" },
        .{ .source = "a; /* x */ ;\n;\nb;\n", .wanted = "a; /* x */\nb;\n" },
        .{
            .source = "class A {\n    a = 1;\n    ;\n    ;\n    b = 2;\n}\n",
            .wanted = "class A {\n    a = 1;\n    b = 2;\n}\n",
        },
        .{
            .source = "class A {\n    a() {}\n\n    ;\n    ;\n    b() {}\n}\n",
            .wanted = "class A {\n    a() {}\n\n    b() {}\n}\n",
        },
    };

    for (cases) |case| {
        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a wide row breaks however many rows stand before it" {
    const gpa = std.testing.allocator;

    const cases = [_]struct { head: []const u8, tail: []const u8 }{
        .{ .head = "x = {\n    a: () => {\n        m.e = [\n", .tail = "        ];\n    },\n};\n" },
        .{ .head = "f({\n    a() {\n        x = [\n", .tail = "        ];\n    },\n});\n" },
    };

    const narrow = "            [1, 2],\n";

    const wide_source = "            [\"configurationconfiguration\", " ++
        "\"configurationconfiguration\", 4, \"configuration\"],\n";

    const wide_wanted =
        \\            [
        \\                "configurationconfiguration",
        \\                "configurationconfiguration",
        \\                4,
        \\                "configuration",
        \\            ],
        \\
    ;

    for ([_]u32{ 0, 253, 254, 255, 256, 257, 600 }) |row_count| {
        for (cases) |case| {
            errdefer std.debug.print("{d} rows, {s}", .{ row_count, case.head });

            var source: std.ArrayList(u8) = .empty;
            defer source.deinit(gpa);

            var wanted: std.ArrayList(u8) = .empty;
            defer wanted.deinit(gpa);

            try source.appendSlice(gpa, case.head);
            try wanted.appendSlice(gpa, case.head);

            for (0..row_count) |_| {
                try source.appendSlice(gpa, narrow);
                try wanted.appendSlice(gpa, narrow);
            }

            for (0..3) |_| {
                try source.appendSlice(gpa, wide_source);
                try wanted.appendSlice(gpa, wide_wanted);
            }

            try source.appendSlice(gpa, case.tail);
            try wanted.appendSlice(gpa, case.tail);
            try expect_javascript(&.{ .source = source.items, .wanted = wanted.items });
        }
    }
}

test "a shifted ternary keeps its place on a second pass" {
    const gpa = std.testing.allocator;
    const statements = [_][]const u8{
        "j = c ? ~~(k > 0 ? a : b) >>> 0 : 0;",
        "j = c ? ~~(kkkkkkkk > f(0) ? a : b) >>> 0 : 0;",
        "j = c ? !(k > 0 ? a : b) + 0 : 0;",
        "j = c ? (k > 0 ? a : b) >>> 0 : 0;",
        "j = O(P(k)) >= O(1) ? ~~(k > O(0) ? O(a) : O(b)) >>> 0 : 0;",
    };

    for (12..24) |depth| {
        for (statements) |statement| {
            errdefer std.debug.print("{d} blocks, {s}\n", .{ depth, statement });

            var source: std.ArrayList(u8) = .empty;
            defer source.deinit(gpa);

            try source.appendNTimes(gpa, '{', depth);
            try source.appendSlice(gpa, statement);
            try source.appendNTimes(gpa, '}', depth);
            try source.append(gpa, '\n');
            try expect_settled(source.items);
        }
    }
}

test "an object type with an index stays the test of a conditional type" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type T = { a: b }[] extends P ? { target: Document; transformError" ++
                "Configuration: unknown } : { target: Document; transformErrorConfi" ++
                "guration: unknown };\n",
            .wanted =
            \\type T = { a: b }[] extends P
            \\    ? { target: Document; transformErrorConfiguration: unknown }
            \\    : { target: Document; transformErrorConfiguration: unknown };
            \\
            ,
        },
        .{
            .source = "type T = { a: b }[\"a\"] extends P ? { target: Document; transformEr" ++
                "rorConfiguration: unknown } : { target: Document; transformErrorCo" ++
                "nfiguration: unknown };\n",
            .wanted =
            \\type T = { a: b }["a"] extends P
            \\    ? { target: Document; transformErrorConfiguration: unknown }
            \\    : { target: Document; transformErrorConfiguration: unknown };
            \\
            ,
        },
        .{
            .source = "type T = { a: b }[\"a\"][][0] extends P ? { target: Document; transf" ++
                "ormErrorConfiguration: unknown } : { target: Document; transformEr" ++
                "rorConfiguration: unknown };\n",
            .wanted =
            \\type T = { a: b }["a"][][0] extends P
            \\    ? { target: Document; transformErrorConfiguration: unknown }
            \\    : { target: Document; transformErrorConfiguration: unknown };
            \\
            ,
        },
        .{
            .source = "type F = (b: D, a: { a: b }[] extends Props ? { target: Document; " ++
                "transformErrorConfiguration: unknown } : { target: Document; trans" ++
                "formErrorConfiguration: unknown }) => void;\n",
            .wanted =
            \\type F = (
            \\    b: D,
            \\    a: { a: b }[] extends Props
            \\        ? { target: Document; transformErrorConfiguration: unknown }
            \\        : { target: Document; transformErrorConfiguration: unknown },
            \\) => void;
            \\
            ,
        },
        .{
            .source = "interface I {\n    a: { a: b }[] extends Props ? { target: Document" ++
                "; transformErrorConfiguration: unknown } : { target: Document; tra" ++
                "nsformErrorConfiguration: unknown };\n}\n",
            .wanted =
            \\interface I {
            \\    a: { a: b }[] extends Props
            \\        ? { target: Document; transformErrorConfiguration: unknown }
            \\        : { target: Document; transformErrorConfiguration: unknown };
            \\}
            \\
            ,
        },
        .{
            .source = "type T = { a: b }[] extends P ? c : d;\n",
            .wanted = "type T = { a: b }[] extends P ? c : d;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a wide test of a conditional in a call indents its operand in every surrounding" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = c ? f(configurationconfiguration > configurationconfigurationc" ++
                "onfigurationconfiguration ? configurationconfiguration.a : configu" ++
                "rationconfiguration.b) : 0;\n",
            .wanted =
            \\x = c
            \\    ? f(
            \\          configurationconfiguration >
            \\              configurationconfigurationconfigurationconfiguration
            \\              ? configurationconfiguration.a
            \\              : configurationconfiguration.b,
            \\      )
            \\    : 0;
            \\
            ,
        },
        .{
            .source = "x = c ? 0 : f(configurationconfiguration > configurationconfigurat" ++
                "ionconfigurationconfiguration ? configurationconfiguration.a : con" ++
                "figurationconfiguration.b);\n",
            .wanted =
            \\x = c
            \\    ? 0
            \\    : f(
            \\          configurationconfiguration >
            \\              configurationconfigurationconfigurationconfiguration
            \\              ? configurationconfiguration.a
            \\              : configurationconfiguration.b,
            \\      );
            \\
            ,
        },
        .{
            .source = "x = c ? f(configurationconfiguration > configurationconfigurationc" ++
                "onfigurationconfiguration ? configurationconfiguration.a : configu" ++
                "rationconfiguration.b) + 1 : 0;\n",
            .wanted =
            \\x = c
            \\    ? f(
            \\          configurationconfiguration >
            \\              configurationconfigurationconfigurationconfiguration
            \\              ? configurationconfiguration.a
            \\              : configurationconfiguration.b,
            \\      ) + 1
            \\    : 0;
            \\
            ,
        },
        .{
            .source = "x = f(configurationconfiguration > configurationconfigurationconfi" ++
                "gurationconfiguration ? configurationconfiguration.a : configurati" ++
                "onconfiguration.b) + 1;\n",
            .wanted =
            \\x =
            \\    f(
            \\        configurationconfiguration >
            \\            configurationconfigurationconfigurationconfiguration
            \\            ? configurationconfiguration.a
            \\            : configurationconfiguration.b,
            \\    ) + 1;
            \\
            ,
        },
        .{
            .source = "x = c && f(configurationconfiguration > configurationconfiguration" ++
                "configurationconfiguration ? configurationconfiguration.a : config" ++
                "urationconfiguration.b);\n",
            .wanted =
            \\x =
            \\    c &&
            \\    f(
            \\        configurationconfiguration >
            \\            configurationconfigurationconfigurationconfiguration
            \\            ? configurationconfiguration.a
            \\            : configurationconfiguration.b,
            \\    );
            \\
            ,
        },
        .{
            .source = "x = c ? new F(configurationconfiguration > configurationconfigurat" ++
                "ionconfigurationconfiguration ? configurationconfiguration.a : con" ++
                "figurationconfiguration.b) : 0;\n",
            .wanted =
            \\x = c
            \\    ? new F(
            \\          configurationconfiguration >
            \\              configurationconfigurationconfigurationconfiguration
            \\              ? configurationconfiguration.a
            \\              : configurationconfiguration.b,
            \\      )
            \\    : 0;
            \\
            ,
        },
        .{
            .source = "x = c ? f(a, configurationconfiguration > configurationconfigurati" ++
                "onconfigurationconfiguration ? configurationconfiguration.a : conf" ++
                "igurationconfiguration.b) : 0;\n",
            .wanted =
            \\x = c
            \\    ? f(
            \\          a,
            \\          configurationconfiguration >
            \\              configurationconfigurationconfigurationconfiguration
            \\              ? configurationconfiguration.a
            \\              : configurationconfiguration.b,
            \\      )
            \\    : 0;
            \\
            ,
        },
        .{
            .source = "x = c ? [configurationconfiguration > configurationconfigurationco" ++
                "nfigurationconfiguration ? configurationconfiguration.a : configur" ++
                "ationconfiguration.b] : 0;\n",
            .wanted =
            \\x = c
            \\    ? [
            \\          configurationconfiguration >
            \\          configurationconfigurationconfigurationconfiguration
            \\              ? configurationconfiguration.a
            \\              : configurationconfiguration.b,
            \\      ]
            \\    : 0;
            \\
            ,
        },
        .{
            .source = "x = c ? g(f(configurationconfiguration > configurationconfiguratio" ++
                "nconfigurationconfiguration ? configurationconfiguration.a : confi" ++
                "gurationconfiguration.b)) : 0;\n",
            .wanted =
            \\x = c
            \\    ? g(
            \\          f(
            \\              configurationconfiguration >
            \\                  configurationconfigurationconfigurationconfiguration
            \\                  ? configurationconfiguration.a
            \\                  : configurationconfiguration.b,
            \\          ),
            \\      )
            \\    : 0;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a suffix stands beside its operand whatever the source puts between them" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{ .source = "f() [a];\n", .wanted = "f()[a];\n" },
        .{ .source = "a[b] [c];\n", .wanted = "a[b][c];\n" },
        .{ .source = "(a || b) [c] [d];\n", .wanted = "(a || b)[c][d];\n" },
        .{ .source = "x = { a: 1 } [c];\n", .wanted = "x = { a: 1 }[c];\n" },
        .{ .source = "(a || b) !;\n", .wanted = "(a || b)!;\n" },
        .{ .source = "x = (a || b) ! .c;\n", .wanted = "x = (a || b)!.c;\n" },
        .{ .source = "x = a[b] ! [c];\n", .wanted = "x = a[b]![c];\n" },
        .{ .source = "type T = (A | B) [];\n", .wanted = "type T = (A | B)[];\n" },
        .{ .source = "type T = A<B> [];\n", .wanted = "type T = A<B>[];\n" },
        .{ .source = "type T = { a: b } [];\n", .wanted = "type T = { a: b }[];\n" },
        .{ .source = "type T = (A | B) [c];\n", .wanted = "type T = (A | B)[c];\n" },
        .{
            .source = "function f(a: (A | B) []): (A | B) [] {}\n",
            .wanted = "function f(a: (A | B)[]): (A | B)[] {}\n",
        },
        .{ .source = "x = function () {} [c];\n", .wanted = "x = function () {}[c];\n" },
        .{ .source = "x = new A() [c];\n", .wanted = "x = new A()[c];\n" },
        .{ .source = "if (a) [b] = c;\n", .wanted = "if (a) [b] = c;\n" },
        .{ .source = "if (a) (b || c) [d] = e;\n", .wanted = "if (a) (b || c)[d] = e;\n" },
        .{ .source = "if (a) !b;\n", .wanted = "if (a) !b;\n" },
        .{ .source = "for (a of b) [c] = d;\n", .wanted = "for (a of b) [c] = d;\n" },
        .{ .source = "for await (a of b) [c] = d;\n", .wanted = "for await (a of b) [c] = d;\n" },
        .{ .source = "while (a) [b] = c;\n", .wanted = "while (a) [b] = c;\n" },
        .{ .source = "do a(); while (c) [d] = e;\n", .wanted = "do a();\nwhile (c);\n[d] = e;\n" },
        .{
            .source = "class A { @d() [k] = 1; @a.b() [k]() {} }\n",
            .wanted = "class A {\n    @d() [k] = 1;\n    @a.b() [k]() {}\n}\n",
        },
        .{ .source = "class A { a = (b) [c]; }\n", .wanted = "class A {\n    a = b[c];\n}\n" },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a call of a function named await takes no trailing comma" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = await (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
                "? bbbbbbbbbbbbbbbbbbbbbbbbbbbbb : ccccccccccccccccccccccccccc).d;\n",
            .wanted =
            \\x = await(
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\        ? bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\        : ccccccccccccccccccccccccccc
            \\).d;
            \\
            ,
        },
        .{
            .source = "x.await(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
                "? bbbbbbbbbbbbbbbbbbbbbbbbbbbbb : ccccccccccccccccccccccccccc);\n",
            .wanted =
            \\x.await(
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\        ? bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\        : ccccccccccccccccccccccccccc,
            \\);
            \\
            ,
        },
        .{
            .source = "function await(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, cccccccccc) {}\n",
            .wanted =
            \\function await(
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    cccccccccc,
            \\) {}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a with statement is laid out like a while statement" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{ .source = "with (a)++x;\n", .wanted = "with (a) ++x;\n" },
        .{ .source = "with (a)[x] = y;\n", .wanted = "with (a) [x] = y;\n" },
        .{ .source = "with (a) /* c */++x;\n", .wanted = "with (a) /* c */ ++x;\n" },
        .{ .source = "with(a){b()}\n", .wanted = "with (a) {\n    b();\n}\n" },
        .{ .source = "with (a);\n", .wanted = "with (a);\n" },
        .{
            .source = "with (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb();\n",
            .wanted =
            \\with (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb();
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

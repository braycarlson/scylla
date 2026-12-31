const std = @import("std");
const expect_javascript = @import("javascript_test.zig").expect_formatted;
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "the object parameter of a function type expands before its return type" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type T = { xa: (params: { request: BrowserMCPRequest }) => Promise<{ " ++
                "response: BrowserMCPResponse; error?: any }> };\n",
            .wanted =
            \\type T = {
            \\    xa: (params: {
            \\        request: BrowserMCPRequest;
            \\    }) => Promise<{ response: BrowserMCPResponse; error?: any }>;
            \\};
            \\
            ,
        },
        .{
            .source = "type T = { xaaaaaaaaaaaaaaaaaaaaaaaaaaaa: (params: { request: " ++
                "BrowserMCPRequest }) => Promise<{ response: BrowserMCPResponse; " ++
                "error?: any }> };\n",
            .wanted =
            \\type T = {
            \\    xaaaaaaaaaaaaaaaaaaaaaaaaaaaa: (params: {
            \\        request: BrowserMCPRequest;
            \\    }) => Promise<{ response: BrowserMCPResponse; error?: any }>;
            \\};
            \\
            ,
        },
        .{
            .source = "type T = { xa: ({ request }: BrowserMCPRequest) => Promise<{ " ++
                "response: BrowserMCPResponse; error?: any }> };\n",
            .wanted =
            \\type T = {
            \\    xa: ({
            \\        request,
            \\    }: BrowserMCPRequest) => Promise<{ response: BrowserMCPResponse; error?: any }>;
            \\};
            \\
            ,
        },
        .{
            .source = "type T = { xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: ({ request }: " ++
                "BrowserMCPRequest) => Promise<{ response: BrowserMCPResponse; error?: " ++
                "any }> };\n",
            .wanted =
            \\type T = {
            \\    xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: ({
            \\        request,
            \\    }: BrowserMCPRequest) => Promise<{ response: BrowserMCPResponse; error?: any }>;
            \\};
            \\
            ,
        },
        .{
            .source = "export const viewporttttttt: UserEventCommand<(options: { width: " ++
                "number; height: number }) => void> = async (context, options) => { " ++
                "a(); };\n",
            .wanted =
            \\export const viewporttttttt: UserEventCommand<
            \\    (options: { width: number; height: number }) => void
            \\> = async (context, options) => {
            \\    a();
            \\};
            \\
            ,
        },
        .{
            .source = "type T = A<xa, (params: { request: BrowserMCPRequest }) => Promise<{ " ++
                "response: BrowserMCPResponse }>>;\n",
            .wanted =
            \\type T = A<
            \\    xa,
            \\    (params: {
            \\        request: BrowserMCPRequest;
            \\    }) => Promise<{ response: BrowserMCPResponse }>
            \\>;
            \\
            ,
        },
        .{
            .source = "type T = A<xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "(params: { request: BrowserMCPRequest }) => Promise<{ response: " ++
                "BrowserMCPResponse }>>;\n",
            .wanted =
            \\type T = A<
            \\    xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    (params: {
            \\        request: BrowserMCPRequest;
            \\    }) => Promise<{ response: BrowserMCPResponse }>
            \\>;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an arrow with an angle bracket cast in its body breaks before the cast" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const ya = (resource, index) => " ++
                "<ISearchTreeFolderMatchWorkspaceRoot>this._createBaseFolderMatch(x" ++
                "aaaaaaa, 1);\n",
            .wanted =
            \\const ya = (resource, index) =>
            \\    <ISearchTreeFolderMatchWorkspaceRoot>this._createBaseFolderMatch(xaaaaaaa, 1);
            \\
            ,
        },
        .{
            .source = "const yaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "(resource, index) => <ISearchTreeFolderMatchWorkspaceRoot>this._cr" ++
                "eateBaseFolderMatch(xaaaaaaa, 1);\n",
            .wanted =
            \\const yaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = (resource, index) =>
            \\    <ISearchTreeFolderMatchWorkspaceRoot>this._createBaseFolderMatch(xaaaaaaa, 1);
            \\
            ,
        },
        .{
            .source = "const f = (from: number, too: number, collapsed: boolean | undefined " ++
                "= undefined, source: FoldSource = f) => <FoldRange>foo(start, too);\n",
            .wanted =
            \\const f = (
            \\    from: number,
            \\    too: number,
            \\    collapsed: boolean | undefined = undefined,
            \\    source: FoldSource = f,
            \\) => <FoldRange>foo(start, too);
            \\
            ,
        },
        .{
            .source = "f((resourcea, index) => <ISearchTreeFolderMatchWorkspaceRoot>this." ++
                "_createBaseFolderMatch(xaaaaaaa, 1));\n",
            .wanted =
            \\f(
            \\    (resourcea, index) =>
            \\        <ISearchTreeFolderMatchWorkspaceRoot>this._createBaseFolderMatch(xaaaaaaa, 1),
            \\);
            \\
            ,
        },
        .{
            .source = "f((resourceaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "index) => <ISearchTreeFolderMatchWorkspaceRoot>this._createBaseFol" ++
                "derMatch(xaaaaaaa, 1));\n",
            .wanted =
            \\f(
            \\    (resourceaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, index) =>
            \\        <ISearchTreeFolderMatchWorkspaceRoot>this._createBaseFolderMatch(xaaaaaaa, 1),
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

test "an assignment in the parentheses of an arrow keeps the test of its ternary" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const u = () => (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "editor.hasWidgetFocus() ? CellFocusMode.Editor : " ++
                "CellFocusMode.Container);\n",
            .wanted =
            \\const u = () =>
            \\    (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = editor.hasWidgetFocus()
            \\        ? CellFocusMode.Editor
            \\        : CellFocusMode.Container);
            \\
            ,
        },
        .{
            .source = "const u = () => (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaa = editor.hasWidgetFocus() ? CellFocusMode.Editor : " ++
                "CellFocusMode.Container);\n",
            .wanted = "const u = () =>\n" ++
                "    (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "editor.hasWidgetFocus()\n" ++
                "        ? CellFocusMode.Editor\n" ++
                "        : CellFocusMode.Container);\n",
        },
        .{
            .source = "f(() => (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "editor.hasWidgetFocus() ? CellFocusMode.Editor : " ++
                "CellFocusMode.Container));\n",
            .wanted =
            \\f(
            \\    () =>
            \\        (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = editor.hasWidgetFocus()
            \\            ? CellFocusMode.Editor
            \\            : CellFocusMode.Container),
            \\);
            \\
            ,
        },
        .{
            .source = "f(() => (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "editor.hasWidgetFocus() ? CellFocusMode.Editor : " ++
                "CellFocusMode.Container));\n",
            .wanted = "f(\n" ++
                "    () =>\n" ++
                "        (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "editor.hasWidgetFocus()\n" ++
                "            ? CellFocusMode.Editor\n" ++
                "            : CellFocusMode.Container),\n" ++
                ");\n",
        },
        .{
            .source = "f((a) => b.c(() => (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "editor.hasWidgetFocus() ? CellFocusMode.Editor : " ++
                "CellFocusMode.Container)));\n",
            .wanted =
            \\f((a) =>
            \\    b.c(
            \\        () =>
            \\            (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = editor.hasWidgetFocus()
            \\                ? CellFocusMode.Editor
            \\                : CellFocusMode.Container),
            \\    ),
            \\);
            \\
            ,
        },
        .{
            .source = "f((a) => b.c(() => (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
                "= editor.hasWidgetFocus() ? CellFocusMode.Editor : " ++
                "CellFocusMode.Container)));\n",
            .wanted = "f((a) =>\n" ++
                "    b.c(\n" ++
                "        () =>\n" ++
                "            (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "editor.hasWidgetFocus()\n" ++
                "                ? CellFocusMode.Editor\n" ++
                "                : CellFocusMode.Container),\n" ++
                "    ),\n" ++
                ");\n",
        },
        .{
            .source = "f({ b: () => (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "editor.hasWidgetFocus() ? CellFocusMode.Editor : " ++
                "CellFocusMode.Container) });\n",
            .wanted =
            \\f({
            \\    b: () =>
            \\        (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = editor.hasWidgetFocus()
            \\            ? CellFocusMode.Editor
            \\            : CellFocusMode.Container),
            \\});
            \\
            ,
        },
        .{
            .source = "f({ b: () => (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "editor.hasWidgetFocus() ? CellFocusMode.Editor : " ++
                "CellFocusMode.Container) });\n",
            .wanted = "f({\n" ++
                "    b: () =>\n" ++
                "        (this.xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "editor.hasWidgetFocus()\n" ++
                "            ? CellFocusMode.Editor\n" ++
                "            : CellFocusMode.Container),\n" ++
                "});\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an assignment in parentheses breaks at its own operator before a function or a call" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = (exports.b = " ++
                "function SourceLocation(p, start, end) { _classCallCheck(this, " ++
                "SourceLocation); });\n",
            .wanted =
            \\const caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = (exports.b =
            \\    function SourceLocation(p, start, end) {
            \\        _classCallCheck(this, SourceLocation);
            \\    });
            \\
            ,
        },
        .{
            .source = "const caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "(exports.b = function SourceLocation(p, start, end) { " ++
                "_classCallCheck(this, SourceLocation); });\n",
            .wanted =
            \\const caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = (exports.b =
            \\    function SourceLocation(p, start, end) {
            \\        _classCallCheck(this, SourceLocation);
            \\    });
            \\
            ,
        },
        .{
            .source = "const caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = (a.b = " ++
                "this.doRecognizeKeyword(cts.token).then((a) => { b(); }));\n",
            .wanted =
            \\const caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = (a.b =
            \\    this.doRecognizeKeyword(cts.token).then((a) => {
            \\        b();
            \\    }));
            \\
            ,
        },
        .{
            .source = "const caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = (a.b " ++
                "= this.doRecognizeKeyword(cts.token).then((a) => { b(); }));\n",
            .wanted =
            \\const caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = (a.b =
            \\    this.doRecognizeKeyword(cts.token).then((a) => {
            \\        b();
            \\    }));
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a sequence breaks after the operator of its assignment" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const vaaaaaaaaaaaaaaaaa = (openBlock(), createBlock(Parent, null, { " ++
                "default: slotFn }));\n",
            .wanted =
            \\const vaaaaaaaaaaaaaaaaa =
            \\    (openBlock(), createBlock(Parent, null, { default: slotFn }));
            \\
            ,
        },
        .{
            .source = "const vaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "(openBlock(), createBlock(Parent, null, { default: slotFn }));\n",
            .wanted =
            \\const vaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa =
            \\    (openBlock(), createBlock(Parent, null, { default: slotFn }));
            \\
            ,
        },
        .{
            .source =
            \\const v =
            \\    (openBlock(), createBlock(Parent, null, { default: slotFn }));
            \\
            ,
            .wanted =
            \\const v = (openBlock(), createBlock(Parent, null, { default: slotFn }));
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a type argument that is an object ignores the line breaks around it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\this.ma = observableValue<
            \\    { range: ModifiedBaseRange | undefined; counter: number }
            \\>(this, { counter: 0 });
            \\
            ,
            .wanted =
            \\this.ma = observableValue<{ range: ModifiedBaseRange | undefined; counter: number }>(
            \\    this,
            \\    { counter: 0 },
            \\);
            \\
            ,
        },
        .{
            .source =
            \\this.maaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = observableValue<
            \\    { range: ModifiedBaseRange | undefined; counter: number }
            \\>(this, { counter: 0 });
            \\
            ,
            .wanted =
            \\this.maaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = observableValue<{
            \\    range: ModifiedBaseRange | undefined;
            \\    counter: number;
            \\}>(this, { counter: 0 });
            \\
            ,
        },
        .{
            .source =
            \\type ma = F<
            \\    { range: ModifiedBaseRange | undefined; counter: number }
            \\>;
            \\
            ,
            .wanted =
            \\type ma = F<{ range: ModifiedBaseRange | undefined; counter: number }>;
            \\
            ,
        },
        .{
            .source =
            \\type maaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = F<
            \\    { range: ModifiedBaseRange | undefined; counter: number }
            \\>;
            \\
            ,
            .wanted =
            \\type maaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = F<{
            \\    range: ModifiedBaseRange | undefined;
            \\    counter: number;
            \\}>;
            \\
            ,
        },
        .{
            .source =
            \\const ma = f<
            \\    { range: ModifiedBaseRange | undefined; counter: number } | null
            \\>(a);
            \\
            ,
            .wanted =
            \\const ma = f<{ range: ModifiedBaseRange | undefined; counter: number } | null>(a);
            \\
            ,
        },
        .{
            .source =
            \\const maaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = f<
            \\    { range: ModifiedBaseRange | undefined; counter: number } | null
            \\>(a);
            \\
            ,
            .wanted =
            \\const maaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = f<{
            \\    range: ModifiedBaseRange | undefined;
            \\    counter: number;
            \\} | null>(a);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "type arguments with a comma stay whole in the operand of an operator" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "foo(a, () => ca.getValue<Record<string, " ++
                "IArtifactGroupConfig>>(ChatConfiguration.ArtifactsRulesByMimeType) ?? " ++
                "{});\n",
            .wanted =
            \\foo(
            \\    a,
            \\    () =>
            \\        ca.getValue<Record<string, IArtifactGroupConfig>>(
            \\            ChatConfiguration.ArtifactsRulesByMimeType,
            \\        ) ?? {},
            \\);
            \\
            ,
        },
        .{
            .source = "foo(a, () => caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaa.getValue<Record<string, IArtifactGroupConfig>>(ChatConfigurati" ++
                "on.ArtifactsRulesByMimeType) ?? {});\n",
            .wanted =
            \\foo(
            \\    a,
            \\    () =>
            \\        caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.getValue<
            \\            Record<string, IArtifactGroupConfig>
            \\        >(ChatConfiguration.ArtifactsRulesByMimeType) ?? {},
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

test "type arguments and a keyword argument decide whether a call stays behind its assignment" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "signal<DirectiveValue | null>(null);\n",
            .wanted =
            \\const aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = signal<DirectiveValue | null>(
            \\    null,
            \\);
            \\
            ,
        },
        .{
            .source = "const aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "signal<DirectiveValue | null>(null);\n",
            .wanted = "const aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "signal<DirectiveValue | null>(\n" ++
                "    null,\n" ++
                ");\n",
        },
        .{
            .source = "const xaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "this.connnn.prototype.customProgramCacheKey.call(this);\n",
            .wanted =
            \\const xaaaaaaaaaaaaaaaaaaaaaaaa =
            \\    this.connnn.prototype.customProgramCacheKey.call(this);
            \\
            ,
        },
        .{
            .source = "const xaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "this.connnn.prototype.customProgramCacheKey.call(this);\n",
            .wanted =
            \\const xaaaaaaaaaaaaaaaaaaaaaaaaaaaaa =
            \\    this.connnn.prototype.customProgramCacheKey.call(this);
            \\
            ,
        },
        .{
            .source = "async () => { const x = !(await " ++
                "this.fileService.exists(resourceeeeeeeeeeeeeeeeeeeeeeeeeeeeeee, " ++
                "22222222)); };\n",
            .wanted =
            \\async () => {
            \\    const x = !(await this.fileService.exists(
            \\        resourceeeeeeeeeeeeeeeeeeeeeeeeeeeeeee,
            \\        22222222,
            \\    ));
            \\};
            \\
            ,
        },
        .{
            .source = "async () => { const xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = !(await " ++
                "this.fileService.exists(resource)); };\n",
            .wanted =
            \\async () => {
            \\    const xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa =
            \\        !(await this.fileService.exists(resource));
            \\};
            \\
            ,
        },
        .{
            .source = "async () => { const xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "!(await this.fileService.exists(resource)); };\n",
            .wanted =
            \\async () => {
            \\    const xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa =
            \\        !(await this.fileService.exists(resource));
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

test "a call before an operator and an object breaks in its arguments" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const x = { confirmed: IChatToolInvocation.executionConfirmedOrDen" ++
                "iedeeeeeeeeaaaaaaaaa(self) || { type: " ++
                "ToolConfirmKind.ConfirmationNotNeeded } };\n",
            .wanted =
            \\const x = {
            \\    confirmed: IChatToolInvocation.executionConfirmedOrDeniedeeeeeeeeaaaaaaaaa(
            \\        self,
            \\    ) || { type: ToolConfirmKind.ConfirmationNotNeeded },
            \\};
            \\
            ,
        },
        .{
            .source = "const x = { confirmed: IChatToolInvocation.executionConfirmedOrDen" ++
                "iedeeeeeeeeaaaaaaaaaaaaaaaaaa(self) || { type: " ++
                "ToolConfirmKind.ConfirmationNotNeeded } };\n",
            .wanted = "const x = {\n" ++
                "    confirmed: IChatToolInvocation.executionConfirmedOrDeniedeeeee" ++
                "eeeaaaaaaaaaaaaaaaaaa(\n" ++
                "        self,\n" ++
                "    ) || { type: ToolConfirmKind.ConfirmationNotNeeded },\n" ++
                "};\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an arrow with a ternary in its body breaks behind its parameters in an attribute" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "<A isErrora={(treeItem) => treeItem.kind === \"group\" ? " ++
                "treeItem.hasLoadErrors : false} b={1} />;\n",
            .wanted =
            \\<A
            \\    isErrora={(treeItem) =>
            \\        treeItem.kind === "group" ? treeItem.hasLoadErrors : false
            \\    }
            \\    b={1}
            \\/>;
            \\
            ,
        },
        .{
            .source = "<A isErroraaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa=" ++
                "{(treeItem) => treeItem.kind === \"group\" ? treeItem.hasLoadErrors : " ++
                "false} b={1} />;\n",
            .wanted =
            \\<A
            \\    isErroraaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa={(treeItem) =>
            \\        treeItem.kind === "group" ? treeItem.hasLoadErrors : false
            \\    }
            \\    b={1}
            \\/>;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an arrow breaks before an element that a member follows" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const ra = (children) => (<html><head></head><body>{children}</bod" ++
                "y></html>).toString();\n",
            .wanted =
            \\const ra = (children) =>
            \\    (
            \\        <html>
            \\            <head></head>
            \\            <body>{children}</body>
            \\        </html>
            \\    ).toString();
            \\
            ,
        },
        .{
            .source = "const raaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "(children) => (<html><head></head><body>{children}</body></html>)." ++
                "toString();\n",
            .wanted =
            \\const raaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = (children) =>
            \\    (
            \\        <html>
            \\            <head></head>
            \\            <body>{children}</body>
            \\        </html>
            \\    ).toString();
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

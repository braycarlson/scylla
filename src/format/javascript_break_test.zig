const std = @import("std");
const expect_javascript = @import("javascript_test.zig").expect_formatted;
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "a target that can break lets the value start its own line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "f((apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "pppp[b] = false), b);\n",
            .wanted =
            \\f(
            \\    (apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp[b] =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "f((apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppppp[b] = false), b);\n",
            .wanted =
            \\f(
            \\    (appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp[b] =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "f(((apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp " ++
                "|| T).bbb = false), b);\n",
            .wanted =
            \\f(
            \\    ((apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp || T).bbb =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "f(((appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp " ++
                "|| T).bbb = false), b);\n",
            .wanted =
            \\f(
            \\    ((appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp || T).bbb =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "f((apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "pp(b).c = false), b);\n",
            .wanted =
            \\f(
            \\    (apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(b).c =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "f((apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp(b).c = false), b);\n",
            .wanted =
            \\f(
            \\    (appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(b).c =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "f((apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "pp[b].c = false), b);\n",
            .wanted =
            \\f(
            \\    (apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp[b].c =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "f((apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp[b].c = false), b);\n",
            .wanted =
            \\f(
            \\    (appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp[b].c =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "f(([appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "pppppp] = false), b);\n",
            .wanted =
            \\f(
            \\    ([appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp] =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "f(([appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppppppp] = false), b);\n",
            .wanted =
            \\f(
            \\    ([apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp] =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "f((apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "p(b)[c] = false), b);\n",
            .wanted =
            \\f(
            \\    (appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(b)[c] =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "f((apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "pp(b)[c] = false), b);\n",
            .wanted =
            \\f(
            \\    (apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(b)[c] =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a target that can break lets the value start its own line in typescript" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "(appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp " ++
                "as T)!.bbb = false;\n",
            .wanted = "(appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp " ++
                "as T)!.bbb = false;\n",
        },
        .{
            .source = "(apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp " ++
                "as T)!.bbb = false;\n",
            .wanted = "(apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp " ++
                "as T)!.bbb = false;\n",
        },
        .{
            .source = "f(((apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp " ++
                "as T).bbb = false), b);\n",
            .wanted =
            \\f(
            \\    ((apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp as T).bbb =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "f(((appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp " ++
                "as T).bbb = false), b);\n",
            .wanted =
            \\f(
            \\    ((appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp as T).bbb =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "f(((await appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "pppp).b = false), b);\n",
            .wanted =
            \\f(
            \\    ((await appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp).b =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "f(((await appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppppp).b = false), b);\n",
            .wanted =
            \\f(
            \\    ((await apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp).b =
            \\        false),
            \\    b,
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a jsdoc cast keeps its parentheses as one operand" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f() { f(/** @type {number} */ " ++
                "(declarator.id.typeAnnotation.endddddddddddddddddddddd ?? " ++
                "declarator.id.enddddddddddddddddddddddddddddddddd), c); }\n",
            .wanted =
            \\function f() {
            \\    f(
            \\        /** @type {number} */ (
            \\            declarator.id.typeAnnotation.endddddddddddddddddddddd ??
            \\                declarator.id.enddddddddddddddddddddddddddddddddd
            \\        ),
            \\        c,
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { f(/** @satisfies {number} */ " ++
                "(declarator.id.typeAnnotation.endddddddddddddddddddddd ?? " ++
                "declarator.id.enddddddddddddddddddddddddddddddddd), c); }\n",
            .wanted =
            \\function f() {
            \\    f(
            \\        /** @satisfies {number} */ (
            \\            declarator.id.typeAnnotation.endddddddddddddddddddddd ??
            \\                declarator.id.enddddddddddddddddddddddddddddddddd
            \\        ),
            \\        c,
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { x = /** @type {number} */ " ++
                "(declarator.id.typeAnnotation.endddddddddddddddddddddd ?? " ++
                "declarator.id.enddddddddddddddddddddddddddddddddd); }\n",
            .wanted =
            \\function f() {
            \\    x = /** @type {number} */ (
            \\        declarator.id.typeAnnotation.endddddddddddddddddddddd ??
            \\            declarator.id.enddddddddddddddddddddddddddddddddd
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { x = /** @satisfies {number} */ " ++
                "(declarator.id.typeAnnotation.endddddddddddddddddddddd ?? " ++
                "declarator.id.enddddddddddddddddddddddddddddddddd); }\n",
            .wanted =
            \\function f() {
            \\    x = /** @satisfies {number} */ (
            \\        declarator.id.typeAnnotation.endddddddddddddddddddddd ??
            \\            declarator.id.enddddddddddddddddddddddddddddddddd
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { x = [/** @type {number} */ " ++
                "(declarator.id.typeAnnotation.endddddddddddddddddddddd ?? " ++
                "declarator.id.enddddddddddddddddddddddddddddddddd), c]; }\n",
            .wanted =
            \\function f() {
            \\    x = [
            \\        /** @type {number} */ (
            \\            declarator.id.typeAnnotation.endddddddddddddddddddddd ??
            \\                declarator.id.enddddddddddddddddddddddddddddddddd
            \\        ),
            \\        c,
            \\    ];
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { x = [/** @satisfies {number} */ " ++
                "(declarator.id.typeAnnotation.endddddddddddddddddddddd ?? " ++
                "declarator.id.enddddddddddddddddddddddddddddddddd), c]; }\n",
            .wanted =
            \\function f() {
            \\    x = [
            \\        /** @satisfies {number} */ (
            \\            declarator.id.typeAnnotation.endddddddddddddddddddddd ??
            \\                declarator.id.enddddddddddddddddddddddddddddddddd
            \\        ),
            \\        c,
            \\    ];
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { x = { a: /** @type {number} */ " ++
                "(declarator.id.typeAnnotation.endddddddddddddddddddddd ?? " ++
                "declarator.id.enddddddddddddddddddddddddddddddddd) }; }\n",
            .wanted =
            \\function f() {
            \\    x = {
            \\        a: /** @type {number} */ (
            \\            declarator.id.typeAnnotation.endddddddddddddddddddddd ??
            \\                declarator.id.enddddddddddddddddddddddddddddddddd
            \\        ),
            \\    };
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { x = { a: /** @satisfies {number} */ " ++
                "(declarator.id.typeAnnotation.endddddddddddddddddddddd ?? " ++
                "declarator.id.enddddddddddddddddddddddddddddddddd) }; }\n",
            .wanted =
            \\function f() {
            \\    x = {
            \\        a: /** @satisfies {number} */ (
            \\            declarator.id.typeAnnotation.endddddddddddddddddddddd ??
            \\                declarator.id.enddddddddddddddddddddddddddddddddd
            \\        ),
            \\    };
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { return /** @type {number} */ " ++
                "(declarator.id.typeAnnotation.endddddddddddddddddddddd ?? " ++
                "declarator.id.enddddddddddddddddddddddddddddddddd); }\n",
            .wanted =
            \\function f() {
            \\    return /** @type {number} */ (
            \\        declarator.id.typeAnnotation.endddddddddddddddddddddd ??
            \\            declarator.id.enddddddddddddddddddddddddddddddddd
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { return /** @satisfies {number} */ " ++
                "(declarator.id.typeAnnotation.endddddddddddddddddddddd ?? " ++
                "declarator.id.enddddddddddddddddddddddddddddddddd); }\n",
            .wanted =
            \\function f() {
            \\    return /** @satisfies {number} */ (
            \\        declarator.id.typeAnnotation.endddddddddddddddddddddd ??
            \\            declarator.id.enddddddddddddddddddddddddddddddddd
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { x = q ? /** @type {number} */ " ++
                "(declarator.id.typeAnnotation.endddddddddddddddddddddd ?? " ++
                "declarator.id.enddddddddddddddddddddddddddddddddd) : c; }\n",
            .wanted =
            \\function f() {
            \\    x = q
            \\        ? /** @type {number} */ (
            \\              declarator.id.typeAnnotation.endddddddddddddddddddddd ??
            \\                  declarator.id.enddddddddddddddddddddddddddddddddd
            \\          )
            \\        : c;
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { x = q ? /** @satisfies {number} */ " ++
                "(declarator.id.typeAnnotation.endddddddddddddddddddddd ?? " ++
                "declarator.id.enddddddddddddddddddddddddddddddddd) : c; }\n",
            .wanted =
            \\function f() {
            \\    x = q
            \\        ? /** @satisfies {number} */ (
            \\              declarator.id.typeAnnotation.endddddddddddddddddddddd ??
            \\                  declarator.id.enddddddddddddddddddddddddddddddddd
            \\          )
            \\        : c;
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { x = () => /** @type {number} */ " ++
                "(declarator.id.typeAnnotation.endddddddddddddddddddddd ?? " ++
                "declarator.id.enddddddddddddddddddddddddddddddddd); }\n",
            .wanted =
            \\function f() {
            \\    x = () =>
            \\        /** @type {number} */ (
            \\            declarator.id.typeAnnotation.endddddddddddddddddddddd ??
            \\                declarator.id.enddddddddddddddddddddddddddddddddd
            \\        );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { x = () => /** @satisfies {number} */ " ++
                "(declarator.id.typeAnnotation.endddddddddddddddddddddd ?? " ++
                "declarator.id.enddddddddddddddddddddddddddddddddd); }\n",
            .wanted =
            \\function f() {
            \\    x = () =>
            \\        /** @satisfies {number} */ (
            \\            declarator.id.typeAnnotation.endddddddddddddddddddddd ??
            \\                declarator.id.enddddddddddddddddddddddddddddddddd
            \\        );
            \\}
            \\
            ,
        },
        .{
            .source = "{ { { { { { { state.str.appendRight(/** @type {number} */ " ++
                "(declarator.id.typeAnnotation?.end ?? declarator.id.end), " ++
                "comment.type); } } } } } } }\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            {
            \\                {
            \\                    {
            \\                        {
            \\                            state.str.appendRight(
            \\                                /** @type {number} */ (
            \\                                    declarator.id.typeAnnotation?.end ??
            \\                                        declarator.id.end
            \\                                ),
            \\                                comment.type,
            \\                            );
            \\                        }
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
            .source = "{ { this.dropdownActions = buildAddModelsDropdownActions(configurableVen" ++
                "dors, supportsAddingModels, (vendor) => " ++
                "this.addModelsForVendor(vendor), this.defaultAccountResolved && " ++
                "this.defaultAccountService.currentDefaultAccount === null ? () => " ++
                "this.commandService.executeCommand(CHAT_SETUP_ACTION_ID) : undefined); " ++
                "} }\n",
            .wanted =
            \\{
            \\    {
            \\        this.dropdownActions = buildAddModelsDropdownActions(
            \\            configurableVendors,
            \\            supportsAddingModels,
            \\            (vendor) => this.addModelsForVendor(vendor),
            \\            this.defaultAccountResolved &&
            \\                this.defaultAccountService.currentDefaultAccount === null
            \\                ? () => this.commandService.executeCommand(CHAT_SETUP_ACTION_ID)
            \\                : undefined,
            \\        );
            \\    }
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a chain is measured from the line that holds it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = { a: session.editingSession?.entries.get().some((e) => " ++
                "mmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmm) ?? false, b };\n",
            .wanted =
            \\x = {
            \\    a:
            \\        session.editingSession?.entries
            \\            .get()
            \\            .some((e) => mmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmm) ??
            \\        false,
            \\    b,
            \\};
            \\
            ,
        },
        .{
            .source = "x = { a: session.editingSession?.entries.get().some((e) => " ++
                "mmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmm) ?? {}, b };\n",
            .wanted = "x = {\n" ++
                "    a:\n" ++
                "        session.editingSession?.entries\n" ++
                "            .get()\n" ++
                "            .some((e) => mmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmm" ++
                "mmmmmmmmmmmm) ??\n" ++
                "        {},\n" ++
                "    b,\n" ++
                "};\n",
        },
        .{
            .source = "if ((session.editingSession?.entries.get().some((e) => " ++
                "mmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmm) === false) " ++
                "|| b) a;\n",
            .wanted =
            \\if (
            \\    session.editingSession?.entries
            \\        .get()
            \\        .some((e) => mmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmm) ===
            \\        false ||
            \\    b
            \\)
            \\    a;
            \\
            ,
        },
        .{
            .source = "if ((session.editingSession?.entries.get().some((e) => " ++
                "mmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmm) === false) || " ++
                "b) a;\n",
            .wanted =
            \\if (
            \\    session.editingSession?.entries
            \\        .get()
            \\        .some((e) => mmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmm) ===
            \\        false ||
            \\    b
            \\)
            \\    a;
            \\
            ,
        },
        .{
            .source = "async function f() { f((await this._gitServicee.getDefaultBranch(ppppppp" ++
                "ppp).catch(() => undefined)).name); }\n",
            .wanted =
            \\async function f() {
            \\    f(
            \\        (await this._gitServicee.getDefaultBranch(pppppppppp).catch(() => undefined))
            \\            .name,
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { return { hasPendingEdits: " ++
                "session.editingSession?.entries.get().some((e) => e.state.get() === " ++
                "ModifiedFileEntryState.Modified) ?? false, isExternal }; }\n",
            .wanted =
            \\function f() {
            \\    return {
            \\        hasPendingEdits:
            \\            session.editingSession?.entries
            \\                .get()
            \\                .some((e) => e.state.get() === ModifiedFileEntryState.Modified) ??
            \\            false,
            \\        isExternal,
            \\    };
            \\}
            \\
            ,
        },
        .{
            .source = "{ { x = [keybindingItem.keybinding?.getAriaLabel() || " ++
                "localize(\"noKeybinding\", \"No keybinding assigned\"), " ++
                "isString(keybindingItem.source) ? keybindingItem.source : " ++
                "(keybindingItem.source.description ?? " ++
                "keybindingItem.source.identifier.value)]; } }\n",
            .wanted =
            \\{
            \\    {
            \\        x = [
            \\            keybindingItem.keybinding?.getAriaLabel() ||
            \\                localize("noKeybinding", "No keybinding assigned"),
            \\            isString(keybindingItem.source)
            \\                ? keybindingItem.source
            \\                : (keybindingItem.source.description ??
            \\                  keybindingItem.source.identifier.value),
            \\        ];
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{ { this._register(bindContextKey(EditorContextKeys.comparingMovedCode, " ++
                "this._contextKeyService, (reader) => " ++
                "!!this._diffModel.read(reader)?.movedTextToCompare.read(reader),),); } }\n",
            .wanted =
            \\{
            \\    {
            \\        this._register(
            \\            bindContextKey(
            \\                EditorContextKeys.comparingMovedCode,
            \\                this._contextKeyService,
            \\                (reader) =>
            \\                    !!this._diffModel.read(reader)?.movedTextToCompare.read(reader),
            \\            ),
            \\        );
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{ { { { { const alternativeActionActive = derived((reader) => " ++
                "(alternativeAction.read(reader)?.active.read(reader) ?? false) || " ++
                "secondaryElementHovered.read(reader)); } } } } }\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            {
            \\                {
            \\                    const alternativeActionActive = derived(
            \\                        (reader) =>
            \\                            (alternativeAction.read(reader)?.active.read(reader) ??
            \\                                false) ||
            \\                            secondaryElementHovered.read(reader),
            \\                    );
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
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a chain is measured from the line that holds it in typescript" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "{ { const baseBranch = (await this._gitService.getDefaultBranch(primaryR" ++
                "oot).catch(() => undefined))?.name; } }\n",
            .wanted = "{\n" ++
                "    {\n" ++
                "        const baseBranch = (\n" ++
                "            await this._gitService.getDefaultBranch(primaryRoot).catch((" ++
                ") => undefined)\n" ++
                "        )?.name;\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment among the arguments ends the measured line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const x = aaaa.bbbbb(1).ccccccc(2).z([d, // e\n g]);\n",
            .wanted =
            \\const x = aaaa.bbbbb(1).ccccccc(2).z([
            \\    d, // e
            \\    g,
            \\]);
            \\
            ,
        },
        .{
            .source = "const x = aaaa.bbbbb(1).ccccccc(2).z(d, g // e\n);\n",
            .wanted =
            \\const x = aaaa.bbbbb(1).ccccccc(2).z(
            \\    d,
            \\    g, // e
            \\);
            \\
            ,
        },
        .{
            .source = "const x = aaaa.bbbbb(1).ccccccc(2).z({ d, // e\n g });\n",
            .wanted =
            \\const x = aaaa.bbbbb(1).ccccccc(2).z({
            \\    d, // e
            \\    g,
            \\});
            \\
            ,
        },
        .{
            .source = "const x = aaaa.bbbbb(1).ccccccc(2).z(\n// e\nd);\n",
            .wanted =
            \\const x = aaaa.bbbbb(1).ccccccc(2).z(
            \\    // e
            \\    d,
            \\);
            \\
            ,
        },
        .{
            .source = "const x = aaaa.bbbbb(1).ccccccc(2).z(d, // e\ng);\n",
            .wanted =
            \\const x = aaaa.bbbbb(1).ccccccc(2).z(
            \\    d, // e
            \\    g,
            \\);
            \\
            ,
        },
        .{
            .source = "const x = aaaa.bbbbb(1).ccccccc(2).ddddd().z([d, // e\n g]);\n",
            .wanted =
            \\const x = aaaa.bbbbb(1).ccccccc(2).ddddd().z([
            \\    d, // e
            \\    g,
            \\]);
            \\
            ,
        },
        .{
            .source = "const x = aaaa.bbbbb(1).ccccccc(2).ddddd().z(d, g // e\n);\n",
            .wanted =
            \\const x = aaaa.bbbbb(1).ccccccc(2).ddddd().z(
            \\    d,
            \\    g, // e
            \\);
            \\
            ,
        },
        .{
            .source = "const x = aaaa.bbbbb(1).ccccccc(2).ddddd().z({ d, // e\n g });\n",
            .wanted =
            \\const x = aaaa.bbbbb(1).ccccccc(2).ddddd().z({
            \\    d, // e
            \\    g,
            \\});
            \\
            ,
        },
        .{
            .source = "const x = aaaa.bbbbb(1).ccccccc(2).ddddd().z(\n// e\nd);\n",
            .wanted =
            \\const x = aaaa.bbbbb(1).ccccccc(2).ddddd().z(
            \\    // e
            \\    d,
            \\);
            \\
            ,
        },
        .{
            .source = "const x = aaaa.bbbbb(1).ccccccc(2).ddddd().z(d, // e\ng);\n",
            .wanted =
            \\const x = aaaa.bbbbb(1).ccccccc(2).ddddd().z(
            \\    d, // e
            \\    g,
            \\);
            \\
            ,
        },
        .{
            .source = "const x = f(1).b(1).z([d, // e\n g]);\n",
            .wanted =
            \\const x = f(1).b(1).z([
            \\    d, // e
            \\    g,
            \\]);
            \\
            ,
        },
        .{
            .source = "const x = f(1).b(1).z(d, g // e\n);\n",
            .wanted =
            \\const x = f(1).b(1).z(
            \\    d,
            \\    g, // e
            \\);
            \\
            ,
        },
        .{
            .source = "const x = f(1).b(1).z({ d, // e\n g });\n",
            .wanted =
            \\const x = f(1).b(1).z({
            \\    d, // e
            \\    g,
            \\});
            \\
            ,
        },
        .{
            .source = "const x = f(1).b(1).z(\n// e\nd);\n",
            .wanted =
            \\const x = f(1).b(1).z(
            \\    // e
            \\    d,
            \\);
            \\
            ,
        },
        .{
            .source = "const x = f(1).b(1).z(d, // e\ng);\n",
            .wanted =
            \\const x = f(1).b(1).z(
            \\    d, // e
            \\    g,
            \\);
            \\
            ,
        },
        .{
            .source = "const x = a.b(1).c(2).z([d, // e\n g]);\n",
            .wanted =
            \\const x = a.b(1).c(2).z([
            \\    d, // e
            \\    g,
            \\]);
            \\
            ,
        },
        .{
            .source = "const x = a.b(1).c(2).z(d, g // e\n);\n",
            .wanted =
            \\const x = a.b(1).c(2).z(
            \\    d,
            \\    g, // e
            \\);
            \\
            ,
        },
        .{
            .source = "const x = a.b(1).c(2).z({ d, // e\n g });\n",
            .wanted =
            \\const x = a.b(1).c(2).z({
            \\    d, // e
            \\    g,
            \\});
            \\
            ,
        },
        .{
            .source = "const x = a.b(1).c(2).z(\n// e\nd);\n",
            .wanted =
            \\const x = a.b(1).c(2).z(
            \\    // e
            \\    d,
            \\);
            \\
            ,
        },
        .{
            .source = "const x = a.b(1).c(2).z(d, // e\ng);\n",
            .wanted =
            \\const x = a.b(1).c(2).z(
            \\    d, // e
            \\    g,
            \\);
            \\
            ,
        },
        .{
            .source =
            \\const languages = options.plugins.toReversed().flatMap((plugin) =>
            \\  // @ts-expect-error -- Safe
            \\  plugin.languages ?? []);
            \\
            ,
            .wanted =
            \\const languages = options.plugins.toReversed().flatMap(
            \\    (plugin) =>
            \\        // @ts-expect-error -- Safe
            \\        plugin.languages ?? [],
            \\);
            \\
            ,
        },
        .{
            .source = "async () => { if (a) { return it.extend(\"apiUrl\", " ++
                "\"https://api.example.com\").extend(\"apiUrl\",\n" ++
                "  // @ts-expect-error false should be string\n" ++
                "  false); } };\n",
            .wanted =
            \\async () => {
            \\    if (a) {
            \\        return it.extend("apiUrl", "https://api.example.com").extend(
            \\            "apiUrl",
            \\            // @ts-expect-error false should be string
            \\            false,
            \\        );
            \\    }
            \\};
            \\
            ,
        },
        .{
            .source =
            \\const classMembers = reflection.getMembersOfClass(clazz).filter(
            \\  (member) => !member.isStatic &&
            \\  // Private fields are not supported in the metadata emit
            \\  member.accessLevel !== ClassMemberAccessLevel.EcmaScriptPrivate);
            \\
            ,
            .wanted =
            \\const classMembers = reflection.getMembersOfClass(clazz).filter(
            \\    (member) =>
            \\        !member.isStatic &&
            \\        // Private fields are not supported in the metadata emit
            \\        member.accessLevel !== ClassMemberAccessLevel.EcmaScriptPrivate,
            \\);
            \\
            ,
        },
        .{
            .source =
            \\f(o.variable("goog").prop("getMsg").callFn(args, null, undefined, [
            \\  tsIgnoreComment(), // `goog` might not be available externally.
            \\]), b);
            \\
            ,
            .wanted =
            \\f(
            \\    o.variable("goog").prop("getMsg").callFn(args, null, undefined, [
            \\        tsIgnoreComment(), // `goog` might not be available externally.
            \\    ]),
            \\    b,
            \\);
            \\
            ,
        },
        .{
            .source = "const x = aaaa.bbbbb(1).ccccccc(2).ddddddd(\n // e\n d);\n",
            .wanted =
            \\const x = aaaa.bbbbb(1).ccccccc(2).ddddddd(
            \\    // e
            \\    d,
            \\);
            \\
            ,
        },
        .{
            .source = "const x = aaaa.bbbbb(1).ccccccc(2).ddddddd(a,\n d, // e\n);\n",
            .wanted =
            \\const x = aaaa.bbbbb(1).ccccccc(2).ddddddd(
            \\    a,
            \\    d, // e
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comparison before a comment is grouped like any other" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "f(a || a.bpppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "pppp === \"nn\" || // cc\n" ++
                " b);\n",
            .wanted =
            \\f(
            \\    a ||
            \\        a.bpppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp ===
            \\            "nn" || // cc
            \\        b,
            \\);
            \\
            ,
        },
        .{
            .source = "f(a || (b && a.bpppppppppppppppppppppppppppppppppppppppppppppppppppp " ++
                "=== \"nn\") /* cc */ || b);\n",
            .wanted =
            \\f(
            \\    a ||
            \\        (b &&
            \\            a.bpppppppppppppppppppppppppppppppppppppppppppppppppppp ===
            \\                "nn") /* cc */ ||
            \\        b,
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a union with null is joined only behind a named type" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp(KEY) as string | null;\n",
            .wanted =
            \\x = apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(KEY) as
            \\    | string
            \\    | null;
            \\
            ,
        },
        .{
            .source = "x = appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp(KEY) as null | string;\n",
            .wanted =
            \\x = apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(KEY) as
            \\    | null
            \\    | string;
            \\
            ,
        },
        .{
            .source = "x = appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp(KEY) as number | null;\n",
            .wanted =
            \\x = apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(KEY) as
            \\    | number
            \\    | null;
            \\
            ,
        },
        .{
            .source = "x = appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp(KEY) as boolean | null;\n",
            .wanted =
            \\x = apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(KEY) as
            \\    | boolean
            \\    | null;
            \\
            ,
        },
        .{
            .source = "x = appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp(KEY) as any | null;\n",
            .wanted =
            \\x = apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(KEY) as
            \\    | any
            \\    | null;
            \\
            ,
        },
        .{
            .source = "x = appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp(KEY) as unknown | null;\n",
            .wanted =
            \\x = apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(KEY) as
            \\    | unknown
            \\    | null;
            \\
            ,
        },
        .{
            .source = "x = appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp(KEY) as undefined | null;\n",
            .wanted =
            \\x = apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(KEY) as
            \\    | undefined
            \\    | null;
            \\
            ,
        },
        .{
            .source = "x = appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp(KEY) as null | undefined;\n",
            .wanted =
            \\x = apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(KEY) as
            \\    | null
            \\    | undefined;
            \\
            ,
        },
        .{
            .source = "x = appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp(KEY) as bigint | null;\n",
            .wanted =
            \\x = apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(KEY) as
            \\    | bigint
            \\    | null;
            \\
            ,
        },
        .{
            .source = "x = appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp(KEY) as object | null;\n",
            .wanted =
            \\x = apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(KEY) as
            \\    | object
            \\    | null;
            \\
            ,
        },
        .{
            .source = "x = appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp(KEY) as never | null;\n",
            .wanted =
            \\x = apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(KEY) as
            \\    | never
            \\    | null;
            \\
            ,
        },
        .{
            .source = "x = appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp(KEY) as symbol | null;\n",
            .wanted =
            \\x = apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(KEY) as
            \\    | symbol
            \\    | null;
            \\
            ,
        },
        .{
            .source = "x = appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp(KEY) as true | null;\n",
            .wanted =
            \\x = apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp(KEY) as
            \\    | true
            \\    | null;
            \\
            ,
        },
        .{
            .source = "function f(apppppppppppppppppppppppppppppppppppp: string | null = " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb) {}\n",
            .wanted =
            \\function f(
            \\    apppppppppppppppppppppppppppppppppppp:
            \\        | string
            \\        | null = bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\) {}
            \\
            ,
        },
        .{
            .source = "let appppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "ppp: string | null = b;\n",
            .wanted =
            \\let apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp:
            \\    | string
            \\    | null = b;
            \\
            ,
        },
        .{
            .source = "type Apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "pppp = string | null;\n",
            .wanted =
            \\type Apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp =
            \\    | string
            \\    | null;
            \\
            ,
        },
        .{
            .source = "type A = { apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                "pppppppppp: string | null };\n",
            .wanted =
            \\type A = {
            \\    apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp:
            \\        | string
            \\        | null;
            \\};
            \\
            ,
        },
        .{
            .source = "type Apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp" ++
                " = string | null;\n",
            .wanted =
            \\type Apppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp =
            \\    | string
            \\    | null;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a union parameter is measured up to the first break of its default" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f(prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = " ++
                "aaa ? bbbbbbbbbbbbbbbbbbbbbbbbbbbbb : cccccccccccccc, b) {}\n",
            .wanted =
            \\function f(
            \\    prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = aaa
            \\        ? bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\        : cccccccccccccc,
            \\    b,
            \\) {}
            \\
            ,
        },
        .{
            .source = "class A { constructor(private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => " ++
                "Aaaaaaaaaaaaaaa | undefined = aaa ? bbbbbbbbbbbbbbbbbbbbbbbbbbbbb : " ++
                "cccccccccccccc, b) {} }\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => Aaaaaaaaaaaaaaa | undefined = aaa
            \\            ? bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\            : cccccccccccccc,
            \\        b,
            \\    ) {}
            \\}
            \\
            ,
        },
        .{
            .source = "function f(prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = " ++
                "() => bbbbbbbbbbbbbbbbbbbbbbbbbbbbb, b) {}\n",
            .wanted =
            \\function f(
            \\    prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = () =>
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    b,
            \\) {}
            \\
            ,
        },
        .{
            .source = "class A { constructor(private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => " ++
                "Aaaaaaaaaaaaaaa | undefined = () => bbbbbbbbbbbbbbbbbbbbbbbbbbbbb, b) " ++
                "{} }\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => Aaaaaaaaaaaaaaa | undefined = () =>
            \\            bbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        b,
            \\    ) {}
            \\}
            \\
            ,
        },
        .{
            .source = "function f(prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = " ++
                "aaa.bbbbbbbbbbbbbbbb.ccccccccccccccccc, b) {}\n",
            .wanted =
            \\function f(
            \\    prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = aaa.bbbbbbbbbbbbbbbb
            \\        .ccccccccccccccccc,
            \\    b,
            \\) {}
            \\
            ,
        },
        .{
            .source = "class A { constructor(private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => " ++
                "Aaaaaaaaaaaaaaa | undefined = aaa.bbbbbbbbbbbbbbbb.ccccccccccccccccc, " ++
                "b) {} }\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => Aaaaaaaaaaaaaaa | undefined = aaa
            \\            .bbbbbbbbbbbbbbbb.ccccccccccccccccc,
            \\        b,
            \\    ) {}
            \\}
            \\
            ,
        },
        .{
            .source = "function f(prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = " ++
                "aaa || bbbbbbbbbbbbbbbbbbbbbbbbbbbbb, b) {}\n",
            .wanted =
            \\function f(
            \\    prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = aaa ||
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    b,
            \\) {}
            \\
            ,
        },
        .{
            .source = "class A { constructor(private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => " ++
                "Aaaaaaaaaaaaaaa | undefined = aaa || bbbbbbbbbbbbbbbbbbbbbbbbbbbbb, b) " ++
                "{} }\n",
            .wanted = "class A {\n" ++
                "    constructor(\n" ++
                "        private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => Aaaaaaaaaaaaaaa | " ++
                "undefined = aaa ||\n" ++
                "            bbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
                "        b,\n" ++
                "    ) {}\n" ++
                "}\n",
        },
        .{
            .source = "function f(prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = " ++
                "this.bbbbbbbbbbbbbbbb.ccccccccccccccccc, b) {}\n",
            .wanted =
            \\function f(
            \\    prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = this.bbbbbbbbbbbbbbbb
            \\        .ccccccccccccccccc,
            \\    b,
            \\) {}
            \\
            ,
        },
        .{
            .source = "class A { constructor(private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => " ++
                "Aaaaaaaaaaaaaaa | undefined = this.bbbbbbbbbbbbbbbb.ccccccccccccccccc, " ++
                "b) {} }\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => Aaaaaaaaaaaaaaa | undefined = this
            \\            .bbbbbbbbbbbbbbbb.ccccccccccccccccc,
            \\        b,
            \\    ) {}
            \\}
            \\
            ,
        },
        .{
            .source = "function f(prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = " ++
                "this.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, b) {}\n",
            .wanted =
            \\function f(
            \\    prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = this
            \\        .bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    b,
            \\) {}
            \\
            ,
        },
        .{
            .source = "class A { constructor(private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => " ++
                "Aaaaaaaaaaaaaaa | undefined = this.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                ", b) {} }\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => Aaaaaaaaaaaaaaa | undefined = this
            \\            .bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        b,
            \\    ) {}
            \\}
            \\
            ,
        },
        .{
            .source = "function f(prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = " ++
                "a?.b?.cccccccccccccccccccccccccccc, b) {}\n",
            .wanted =
            \\function f(
            \\    prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = a?.b
            \\        ?.cccccccccccccccccccccccccccc,
            \\    b,
            \\) {}
            \\
            ,
        },
        .{
            .source = "class A { constructor(private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => " ++
                "Aaaaaaaaaaaaaaa | undefined = a?.b?.cccccccccccccccccccccccccccc, b) {} " ++
                "}\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => Aaaaaaaaaaaaaaa | undefined = a?.b
            \\            ?.cccccccccccccccccccccccccccc,
            \\        b,
            \\    ) {}
            \\}
            \\
            ,
        },
        .{
            .source = "function f(prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = " ++
                "a === bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, b) {}\n",
            .wanted =
            \\function f(
            \\    prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = a ===
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    b,
            \\) {}
            \\
            ,
        },
        .{
            .source = "class A { constructor(private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => " ++
                "Aaaaaaaaaaaaaaa | undefined = a === bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, b) " ++
                "{} }\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => Aaaaaaaaaaaaaaa | undefined = a ===
            \\            bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\        b,
            \\    ) {}
            \\}
            \\
            ,
        },
        .{
            .source = "function f(prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = " ++
                "a!.bbbbb.cccccccccccccccccccccccccccc, b) {}\n",
            .wanted =
            \\function f(
            \\    prReviewStateeeeeeeeeeeeeeeee: IPRReviewState | undefined = a!.bbbbb
            \\        .cccccccccccccccccccccccccccc,
            \\    b,
            \\) {}
            \\
            ,
        },
        .{
            .source = "class A { constructor(private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => " ++
                "Aaaaaaaaaaaaaaa | undefined = a!.bbbbb.cccccccccccccccccccccccccccc, b) " ++
                "{} }\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        private aaaaaaaaaaaaaaaaaaaaaaaaaaa: () => Aaaaaaaaaaaaaaa | undefined = a!
            \\            .bbbbb.cccccccccccccccccccccccccccc,
            \\        b,
            \\    ) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { private _rebuildWidgets(prReviewState: IPRReviewState | " ++
                "undefined = this._sessionResource ? " ++
                "this._codeReviewService.getPRReviewState(this._sessionResource).get() : " ++
                "undefined): void { a; } }\n",
            .wanted =
            \\class A {
            \\    private _rebuildWidgets(
            \\        prReviewState: IPRReviewState | undefined = this._sessionResource
            \\            ? this._codeReviewService.getPRReviewState(this._sessionResource).get()
            \\            : undefined,
            \\    ): void {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { constructor(private getOptimisticResourceGroups: () => " ++
                "GitResourceGroups | undefined = () => undefined, aa: b) {} }\n",
            .wanted = "class A {\n" ++
                "    constructor(\n" ++
                "        private getOptimisticResourceGroups: () => GitResourceGroups | " ++
                "undefined = () =>\n" ++
                "            undefined,\n" ++
                "        aa: b,\n" ++
                "    ) {}\n" ++
                "}\n",
        },
        .{
            .source = "function f(prReviewState: IPRReviewState | undefined = " ++
                "this._sessionResource ? this.aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(this._sessi" ++
                "onResource) : undefined) {}\n",
            .wanted =
            \\function f(
            \\    prReviewState: IPRReviewState | undefined = this._sessionResource
            \\        ? this.aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(this._sessionResource)
            \\        : undefined,
            \\) {}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a value behind a broken target is measured from its last line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const [aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, cccccccccccccccccccccccccc, " ++
                "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee] = test.context._localllllll ? " ++
                "test.context.expect.getState() : getState((globalThis as " ++
                "any)[GLOBAL_EXPECT]);\n",
            .wanted =
            \\const [
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    cccccccccccccccccccccccccc,
            \\    eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee,
            \\] = test.context._localllllll
            \\    ? test.context.expect.getState()
            \\    : getState((globalThis as any)[GLOBAL_EXPECT]);
            \\
            ,
        },
        .{
            .source = "const { aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, cccccccccccccccccccccccccc, " ++
                "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee } = test.context._localllllll ? " ++
                "test.context.expect.getState() : getState((globalThis as " ++
                "any)[GLOBAL_EXPECT]);\n",
            .wanted =
            \\const {
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    cccccccccccccccccccccccccc,
            \\    eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee,
            \\} = test.context._localllllll
            \\    ? test.context.expect.getState()
            \\    : getState((globalThis as any)[GLOBAL_EXPECT]);
            \\
            ,
        },
        .{
            .source = "const { a: { bbbbbbbbbbbbbbbbbbbbbbbbbbbb }, cccccccccccccccccccccccc: " ++
                "{ ddddddddddddddddddd, eeeeeeee } } = test.context._local ? " ++
                "test.context.expect.getState() : getState((globalThis as " ++
                "any)[GLOBAL_EXPECT]);\n",
            .wanted =
            \\const {
            \\    a: { bbbbbbbbbbbbbbbbbbbbbbbbbbbb },
            \\    cccccccccccccccccccccccc: { ddddddddddddddddddd, eeeeeeee },
            \\} = test.context._local
            \\    ? test.context.expect.getState()
            \\    : getState((globalThis as any)[GLOBAL_EXPECT]);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a cast function is hugged like a plain one" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "fff(((pathhhhhhhhhhhhhhhhhhhh: string) => " ++
                "mkdirCalls.pushhhhhhhhhhhhhhhhhhhhhhhhhhhh(path)) as any);\n",
            .wanted =
            \\fff(((pathhhhhhhhhhhhhhhhhhhh: string) =>
            \\    mkdirCalls.pushhhhhhhhhhhhhhhhhhhhhhhhhhhh(path)) as any);
            \\
            ,
        },
        .{
            .source = "fff(\"looks async\", ((pathhhhhhhhhhhhhhhhhhhh: string) => " ++
                "mkdirCalls.pushhhhhhhhhhhhhhhhhhhhhhhhhhhh(path)) as any);\n",
            .wanted =
            \\fff("looks async", ((pathhhhhhhhhhhhhhhhhhhh: string) =>
            \\    mkdirCalls.pushhhhhhhhhhhhhhhhhhhhhhhhhhhh(path)) as any);
            \\
            ,
        },
        .{
            .source = "new Aaa(b, ((pathhhhhhhhhhhhhhhhhhhh: string) => " ++
                "mkdirCalls.pushhhhhhhhhhhhhhhhhhhhhhhhhhhh(path)) as any);\n",
            .wanted =
            \\new Aaa(b, ((pathhhhhhhhhhhhhhhhhhhh: string) =>
            \\    mkdirCalls.pushhhhhhhhhhhhhhhhhhhhhhhhhhhh(path)) as any);
            \\
            ,
        },
        .{
            .source =
            \\fff("looks async", (function (path: string) { mkdirCalls.push(path); }) as any);
            \\
            ,
            .wanted =
            \\fff("looks async", function (path: string) {
            \\    mkdirCalls.push(path);
            \\} as any);
            \\
            ,
        },
        .{
            .source = "new Aaa(b, (function (path: string) { mkdirCalls.push(path); }) as any);\n",
            .wanted =
            \\new Aaa(b, function (path: string) {
            \\    mkdirCalls.push(path);
            \\} as any);
            \\
            ,
        },
        .{
            .source = "fff(((pathhhhhhhhhhhhhhhhhhhh: string) => " ++
                "mkdirCalls.pushhhhhhhhhhhhhhhhhhhhhhhhhhhh(path)) as unknown as any);\n",
            .wanted =
            \\fff(((pathhhhhhhhhhhhhhhhhhhh: string) =>
            \\    mkdirCalls.pushhhhhhhhhhhhhhhhhhhhhhhhhhhh(path)) as unknown as any);
            \\
            ,
        },
        .{
            .source = "fff(\"looks async\", ((pathhhhhhhhhhhhhhhhhhhh: string) => " ++
                "mkdirCalls.pushhhhhhhhhhhhhhhhhhhhhhhhhhhh(path)) as unknown as any);\n",
            .wanted =
            \\fff("looks async", ((pathhhhhhhhhhhhhhhhhhhh: string) =>
            \\    mkdirCalls.pushhhhhhhhhhhhhhhhhhhhhhhhhhhh(path)) as unknown as any);
            \\
            ,
        },
        .{
            .source = "new Aaa(b, ((pathhhhhhhhhhhhhhhhhhhh: string) => " ++
                "mkdirCalls.pushhhhhhhhhhhhhhhhhhhhhhhhhhhh(path)) as unknown as any);\n",
            .wanted =
            \\new Aaa(b, ((pathhhhhhhhhhhhhhhhhhhh: string) =>
            \\    mkdirCalls.pushhhhhhhhhhhhhhhhhhhhhhhhhhhh(path)) as unknown as any);
            \\
            ,
        },
        .{
            .source = "fff(((pathhhhhhh: string) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : ccccccccccccc) as any);\n",
            .wanted =
            \\fff(((pathhhhhhh: string) =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\        ? bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\        : ccccccccccccc) as any);
            \\
            ,
        },
        .{
            .source = "fff(\"looks\", ((pathhhhhhh) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : ccccccccccccc) as any);\n",
            .wanted =
            \\fff("looks", ((pathhhhhhh) =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\        ? bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\        : ccccccccccccc) as any);
            \\
            ,
        },
        .{
            .source = "fff(((pathhhhhhh: string) => ({ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb })) as any);\n",
            .wanted =
            \\fff(((pathhhhhhh: string) => ({
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\})) as any);
            \\
            ,
        },
        .{
            .source = "fff(\"looks\", ((pathhhhhhh) => ({ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb })) as any);\n",
            .wanted =
            \\fff("looks", ((pathhhhhhh) => ({
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\})) as any);
            \\
            ,
        },
        .{
            .source = "fff(((pathhhhhhh: string) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbb()) as any);\n",
            .wanted =
            \\fff(((pathhhhhhh: string) =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb()) as any);
            \\
            ,
        },
        .{
            .source = "fff(\"looks\", ((pathhhhhhh) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb()) as any);\n",
            .wanted =
            \\fff("looks", ((pathhhhhhh) =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb()) as any);
            \\
            ,
        },
        .{
            .source = "fff(((pathhhhhhh: string) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbb).cccc()) as any);\n",
            .wanted =
            \\fff(((pathhhhhhh: string) =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    ).cccc()) as any);
            \\
            ,
        },
        .{
            .source = "fff(\"looks\", ((pathhhhhhh) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb).cccc()) as any);\n",
            .wanted =
            \\fff("looks", ((pathhhhhhh) =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    ).cccc()) as any);
            \\
            ,
        },
        .{
            .source = "fff(((pathhhhhhh: string) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbb, { a: { b: 1, c } })) as any);\n",
            .wanted =
            \\fff(((pathhhhhhh: string) =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, {
            \\        a: { b: 1, c },
            \\    })) as any);
            \\
            ,
        },
        .{
            .source = "fff(\"looks\", ((pathhhhhhh) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, { a: { b: 1, c } })) as any);\n",
            .wanted =
            \\fff("looks", ((pathhhhhhh) =>
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, {
            \\        a: { b: 1, c },
            \\    })) as any);
            \\
            ,
        },
        .{
            .source = "fff(b, (async function (path: string) { a(path); }) as any);\n",
            .wanted =
            \\fff(b, async function (path: string) {
            \\    a(path);
            \\} as any);
            \\
            ,
        },
        .{
            .source = "fff(b, (function* f(path: string) { a(path); }) satisfies A<b>);\n",
            .wanted =
            \\fff(b, function* f(path: string) {
            \\    a(path);
            \\} satisfies A<b>);
            \\
            ,
        },
        .{
            .source = "fff(b, (function (a = {} as B) { a(path); }) as any);\n",
            .wanted =
            \\fff(b, function (a = {} as B) {
            \\    a(path);
            \\} as any);
            \\
            ,
        },
        .{
            .source = "if (a) { if (b) { spyOn(realFs, \"mkdirSync\").and.callFake(((path: " ++
                "string) => mkdirCalls.push(path)) as any); } }\n",
            .wanted =
            \\if (a) {
            \\    if (b) {
            \\        spyOn(realFs, "mkdirSync").and.callFake(((path: string) =>
            \\            mkdirCalls.push(path)) as any);
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "f(((pathhhhhhhhhhhhhhhhhhhh: string) => " ++
                "mkdirCalls.pushhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh(path)) as any);\n",
            .wanted =
            \\f(((pathhhhhhhhhhhhhhhhhhhh: string) =>
            \\    mkdirCalls.pushhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh(path)) as any);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the type of a cast breaks in place of its value" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "return_([isIPv4, addr & mask, maskkkkkkkkkkkkkkkkkkkkkkkk] as [boolean, " ++
                "bigint, bigint, bigint, bbbbbb]);\n",
            .wanted =
            \\return_([isIPv4, addr & mask, maskkkkkkkkkkkkkkkkkkkkkkkk] as [
            \\    boolean,
            \\    bigint,
            \\    bigint,
            \\    bigint,
            \\    bbbbbb,
            \\]);
            \\
            ,
        },
        .{
            .source = "a.b([isIPv4, addr & mask, maskkkkkkkkkkkkkkkkkkkkkkkk] as " ++
                "Aaaaaaaaaa<boolean, bigint, bigint, bigint, bbbbbb>);\n",
            .wanted =
            \\a.b([isIPv4, addr & mask, maskkkkkkkkkkkkkkkkkkkkkkkk] as Aaaaaaaaaa<
            \\    boolean,
            \\    bigint,
            \\    bigint,
            \\    bigint,
            \\    bbbbbb
            \\>);
            \\
            ,
        },
        .{
            .source = "a.b([isIPv4, addr & mask, maskkkkkkkkkkkkkkkkkkkkkkkk] as { a: boolean, " ++
                "b: bigint, c: bigint, d: bigint });\n",
            .wanted =
            \\a.b([isIPv4, addr & mask, maskkkkkkkkkkkkkkkkkkkkkkkk] as {
            \\    a: boolean;
            \\    b: bigint;
            \\    c: bigint;
            \\    d: bigint;
            \\});
            \\
            ,
        },
        .{
            .source = "a.b(c, { isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk } as { a: boolean, " ++
                "b: bigint, c: bigint, d: bigint });\n",
            .wanted =
            \\a.b(c, { isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk } as {
            \\    a: boolean;
            \\    b: bigint;
            \\    c: bigint;
            \\    d: bigint;
            \\});
            \\
            ,
        },
        .{
            .source = "a.b(c, { isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk } as " ++
                "Aaaaaaaaaa<boolean, bigint, bigint, bigint, bbbbbb>);\n",
            .wanted =
            \\a.b(c, { isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk } as Aaaaaaaaaa<
            \\    boolean,
            \\    bigint,
            \\    bigint,
            \\    bigint,
            \\    bbbbbb
            \\>);
            \\
            ,
        },
        .{
            .source = "a.b(c, { isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk } as [boolean, " ++
                "bigint, bigint, bigint, bbbbbb]);\n",
            .wanted =
            \\a.b(c, { isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk } as [
            \\    boolean,
            \\    bigint,
            \\    bigint,
            \\    bigint,
            \\    bbbbbb,
            \\]);
            \\
            ,
        },
        .{
            .source = "a.b(c, { isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk } satisfies " ++
                "[boolean, bigint, bigint, bigint, bbbbbb]);\n",
            .wanted =
            \\a.b(c, { isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk } satisfies [
            \\    boolean,
            \\    bigint,
            \\    bigint,
            \\    bigint,
            \\    bbbbbb,
            \\]);
            \\
            ,
        },
        .{
            .source = "a.b(c, [isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk] as [boolean, bigint, " ++
                "bigint, bigint, bbbbbb][]);\n",
            .wanted =
            \\a.b(c, [isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk] as [
            \\    boolean,
            \\    bigint,
            \\    bigint,
            \\    bigint,
            \\    bbbbbb,
            \\][]);
            \\
            ,
        },
        .{
            .source = "a.b(c, [isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk] as unknown as " ++
                "[boolean, bigint, bigint, bigint, bbbbbb]);\n",
            .wanted =
            \\a.b(c, [isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk] as unknown as [
            \\    boolean,
            \\    bigint,
            \\    bigint,
            \\    bigint,
            \\    bbbbbb,
            \\]);
            \\
            ,
        },
        .{
            .source = "a.b(c, [isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk] as const as readonly " ++
                "[boolean, bigint, bigint, bigint]);\n",
            .wanted =
            \\a.b(c, [isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk] as const as readonly [
            \\    boolean,
            \\    bigint,
            \\    bigint,
            \\    bigint,
            \\]);
            \\
            ,
        },
        .{
            .source = "cidrRules.push([isIPv4, addr & mask, maskkkkkkkkkkkkkkkkkkkkkkkk] as " ++
                "[boolean, bigint, bigint, bigint]);\n",
            .wanted =
            \\cidrRules.push([isIPv4, addr & mask, maskkkkkkkkkkkkkkkkkkkkkkkk] as [
            \\    boolean,
            \\    bigint,
            \\    bigint,
            \\    bigint,
            \\]);
            \\
            ,
        },
        .{
            .source = "cidrRules.push({ isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk } as " ++
                "[boolean, bigint, bigint, bigint, bigint]);\n",
            .wanted =
            \\cidrRules.push({ isIPv4, addr, maskkkkkkkkkkkkkkkkkkkkkkkk } as [
            \\    boolean,
            \\    bigint,
            \\    bigint,
            \\    bigint,
            \\    bigint,
            \\]);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a parenthesized branch breaks behind a compound assignment" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x ||= (remote.isIPv4 ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyy : " ++
                "convertIPv6ToBinary)(a);\n",
            .wanted = "x ||= (\n" ++
                "    remote.isIPv4 ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyy : " ++
                "convertIPv6ToBinary\n" ++
                ")(a);\n",
        },
        .{
            .source = "x += (remote.isIPv4 ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyyy : " ++
                "convertIPv6ToBinary)(a);\n",
            .wanted = "x += (\n" ++
                "    remote.isIPv4 ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyyy : " ++
                "convertIPv6ToBinary\n" ++
                ")(a);\n",
        },
        .{
            .source = "x &&= (remote.isIPv4 ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyy : " ++
                "convertIPv6ToBinary)[a];\n",
            .wanted = "x &&= (\n" ++
                "    remote.isIPv4 ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyy : " ++
                "convertIPv6ToBinary\n" ++
                ")[a];\n",
        },
        .{
            .source = "x ??= (remote.isIPv4 ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyy : " ++
                "convertIPv6ToBinary).aaa;\n",
            .wanted = "x ??= (\n" ++
                "    remote.isIPv4 ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyy : " ++
                "convertIPv6ToBinary\n" ++
                ").aaa;\n",
        },
        .{
            .source = "x = (y ||= (remote.isIPv4 ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyy : " ++
                "convertIPv6ToBinary)(a));\n",
            .wanted =
            \\x = y ||= (
            \\    remote.isIPv4 ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyy : convertIPv6ToBinary
            \\)(a);
            \\
            ,
        },
        .{
            .source = "x += (remote.isIPv4 ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyyy : " ++
                "convertIPv6ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy)(a);\n",
            .wanted =
            \\x += (
            \\    remote.isIPv4
            \\        ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyyy
            \\        : convertIPv6ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy
            \\)(a);
            \\
            ,
        },
        .{
            .source = "const remoteAddr = (remote.binaryAddr ||= (remote.isIPv4 ? " ++
                "convertIPv4ToBinary : convertIPv6ToBinary)(remote.addrrrrrrrrrrrrrr));\n",
            .wanted =
            \\const remoteAddr = (remote.binaryAddr ||= (
            \\    remote.isIPv4 ? convertIPv4ToBinary : convertIPv6ToBinary
            \\)(remote.addrrrrrrrrrrrrrr));
            \\
            ,
        },
        .{
            .source = "x ||= (remote.isIPv4 ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyy : " ++
                "convertIPv6ToBinary)(remote.addrrrrrrrrrrrrrr);\n",
            .wanted = "x ||= (\n" ++
                "    remote.isIPv4 ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyy : " ++
                "convertIPv6ToBinary\n" ++
                ")(remote.addrrrrrrrrrrrrrr);\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a parenthesized branch breaks behind a compound assignment in typescript" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x += (remote.isIPv4 ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyyy : " ++
                "convertIPv6ToBinary) as Bbbbb;\n",
            .wanted = "x += (\n" ++
                "    remote.isIPv4 ? convertIPv4ToBinaryyyyyyyyyyyyyyyyyyyyyyyyyyyy : " ++
                "convertIPv6ToBinary\n" ++
                ") as Bbbbb;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "type arguments break before the object behind an operator" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const x = this.service.getValue<{ markupSource: boolean; markupPreview: " ++
                "boolean; codeSource: boolean; x: b }>(N.f) ?? { a: 1, b: 2 };\n",
            .wanted =
            \\const x = this.service.getValue<{
            \\    markupSource: boolean;
            \\    markupPreview: boolean;
            \\    codeSource: boolean;
            \\    x: b;
            \\}>(N.f) ?? { a: 1, b: 2 };
            \\
            ,
        },
        .{
            .source = "const x = f<{ markupSource: boolean; markupPreview: boolean; " ++
                "codeSource: boolean; x: b }>(N.f) ?? { a: 1, b: 2 };\n",
            .wanted =
            \\const x = f<{
            \\    markupSource: boolean;
            \\    markupPreview: boolean;
            \\    codeSource: boolean;
            \\    x: b;
            \\}>(N.f) ?? { a: 1, b: 2 };
            \\
            ,
        },
        .{
            .source = "const x = this.service.getValue<{ markupSource: boolean; markupPreview: " ++
                "boolean; codeSource: boolean; x: b }>(N.f) ?? { markupSource: true, " ++
                "markupPreview: true, ccccccccccccccccccccccccccccc: 1 };\n",
            .wanted =
            \\const x = this.service.getValue<{
            \\    markupSource: boolean;
            \\    markupPreview: boolean;
            \\    codeSource: boolean;
            \\    x: b;
            \\}>(N.f) ?? {
            \\    markupSource: true,
            \\    markupPreview: true,
            \\    ccccccccccccccccccccccccccccc: 1,
            \\};
            \\
            ,
        },
        .{
            .source = "const x = f<{ markupSource: boolean; markupPreview: boolean; " ++
                "codeSource: boolean; x: b }>(N.f) ?? { markupSource: true, " ++
                "markupPreview: true, ccccccccccccccccccccccccccccc: 1 };\n",
            .wanted =
            \\const x = f<{
            \\    markupSource: boolean;
            \\    markupPreview: boolean;
            \\    codeSource: boolean;
            \\    x: b;
            \\}>(N.f) ?? {
            \\    markupSource: true,
            \\    markupPreview: true,
            \\    ccccccccccccccccccccccccccccc: 1,
            \\};
            \\
            ,
        },
        .{
            .source = "const findFilters = this._configurationService.getValue<{ markupSource: " ++
                "boolean; markupPreview: boolean; codeSource: boolean " ++
                "}>(NotebookSetting.findFilters) ?? { markupSource: true, markupPreview: " ++
                "true };\n",
            .wanted =
            \\const findFilters = this._configurationService.getValue<{
            \\    markupSource: boolean;
            \\    markupPreview: boolean;
            \\    codeSource: boolean;
            \\}>(NotebookSetting.findFilters) ?? { markupSource: true, markupPreview: true };
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a constructor in parentheses keeps its members on one line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const x = new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrrrrrrrr\").S)();\n",
            .wanted = "const x =\n" ++
                "    new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrr\").S)();\n",
        },
        .{
            .source = "x.yyyyyyyyyyyyyyyyyy = new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr\").S)();\n",
            .wanted = "x.yyyyyyyyyyyyyyyyyy =\n" ++
                "    new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrr\").S)();\n",
        },
        .{
            .source = "f(new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrr\").S)());\n",
            .wanted = "f(\n" ++
                "    new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrr\").S)(),\n" ++
                ");\n",
        },
        .{
            .source = "() => new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrrrr\").S)();\n",
            .wanted = "() =>\n" ++
                "    new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrr\").S)();\n",
        },
        .{
            .source = "x.yyyyyyyyyyyyyyyyyy = new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrr\").Session)();\n",
            .wanted =
            \\x.yyyyyyyyyyyyyyyyyy =
            \\    new (require("node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr").Session)();
            \\
            ,
        },
        .{
            .source = "const x = new (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbb().ccccccccccccccc)();\n",
            .wanted = "const x =\n" ++
                "    new (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbb().ccccccccccccccc)();\n",
        },
        .{
            .source = "x.yyyyyyyyyyyyyyyyyy = new (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbb().ccccccccccccccc)();\n",
            .wanted = "x.yyyyyyyyyyyyyyyyyy =\n" ++
                "    new (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbb().ccccccccccccccc)();\n",
        },
        .{
            .source = "f(new (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bb().ccccccccccccccc)());\n",
            .wanted = "f(\n" ++
                "    new (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbb().ccccccccccccccc)(),\n" ++
                ");\n",
        },
        .{
            .source = "() => new (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbb().ccccccccccccccc)();\n",
            .wanted = "() =>\n" ++
                "    new (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbb().ccccccccccccccc)();\n",
        },
        .{
            .source = "f(new (foo(\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\", " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb).ccccccccc)());\n",
            .wanted =
            \\f(
            \\    new (foo(
            \\        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    ).ccccccccc)(),
            \\);
            \\
            ,
        },
        .{
            .source = "() => new (foo(\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\", " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb).ccccccccc)();\n",
            .wanted =
            \\() =>
            \\    new (foo(
            \\        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    ).ccccccccc)();
            \\
            ,
        },
        .{
            .source = "new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrr\").Session.bbbbbbb.cc)();\n",
            .wanted = "new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrr\").Session.bbbbbbb.cc)();\n",
        },
        .{
            .source = "new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrr\").a().Session.bbbbb)();\n",
            .wanted = "new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrr\").a().Session.bbbbb)();\n",
        },
        .{
            .source = "new (a().b().c().ddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddddddddddddddddddddd)();\n",
            .wanted = "new (a()\n" ++
                "    .b()\n" ++
                "    .c().ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddddddddddddd)();\n",
        },
        .{
            .source = "new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrr\").Session[bbbbbbb])();\n",
            .wanted = "new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrr\").Session[\n" ++
                "    bbbbbbb\n" ++
                "])();\n",
        },
        .{
            .source = "new (await_(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb).Session)(a);\n",
            .wanted =
            \\new (await_(
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\).Session)(a);
            \\
            ,
        },
        .{
            .source = "const x = new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrrrrrrrrrrrr\").Session)();\n",
            .wanted = "const x =\n" ++
                "    new (require(\"node:inspectorrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrrrrrr\").Session)();\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

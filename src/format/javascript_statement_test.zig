const std = @import("std");
const expect_javascript = @import("javascript_test.zig").expect_formatted;
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "a short head keeps its first call at every statement position" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "switch (a) { case x ? y : z: tp.getProp(\"get\").propagate(new " ++
                "infer.IsCallee(infer.ANull, [], null, this.targettttttttttttt)); }\n",
            .wanted =
            \\switch (a) {
            \\    case x ? y : z:
            \\        tp.getProp("get").propagate(
            \\            new infer.IsCallee(infer.ANull, [], null, this.targettttttttttttt),
            \\        );
            \\}
            \\
            ,
        },
        .{
            .source = "/* c */ tp.getProp(\"get\").propagate(new infer.IsCallee(infer.ANull, " ++
                "[], null, this.targettttttttttttt));\n",
            .wanted =
            \\/* c */ tp.getProp("get").propagate(
            \\    new infer.IsCallee(infer.ANull, [], null, this.targettttttttttttt),
            \\);
            \\
            ,
        },
        .{
            .source = "switch (a) { case 1: l: tp.getProp(\"get\").propagate(new " ++
                "infer.IsCallee(infer.ANull, [], null, this.targettttttttttttt)); }\n",
            .wanted =
            \\switch (a) {
            \\    case 1:
            \\        l: tp.getProp("get").propagate(
            \\            new infer.IsCallee(infer.ANull, [], null, this.targettttttttttttt),
            \\        );
            \\}
            \\
            ,
        },
        .{
            .source = "for (a of b) tp.getProp(\"get\").propagate(new " ++
                "infer.IsCallee(infer.ANull, [], null, this.targettttttttttttt));\n",
            .wanted =
            \\for (a of b)
            \\    tp.getProp("get").propagate(
            \\        new infer.IsCallee(infer.ANull, [], null, this.targettttttttttttt),
            \\    );
            \\
            ,
        },
        .{
            .source = "while (a) tp.getProp(\"get\").propagate(new infer.IsCallee(infer.ANull, " ++
                "[], null, this.targettttttttttttt));\n",
            .wanted =
            \\while (a)
            \\    tp.getProp("get").propagate(
            \\        new infer.IsCallee(infer.ANull, [], null, this.targettttttttttttt),
            \\    );
            \\
            ,
        },
        .{
            .source = "switch (a) { case 1: tp.getProp(\"get\").propagate(new " ++
                "infer.IsCallee(infer.ANull, [], null, this.targettttttttttttt)); " ++
                "default: b; }\n",
            .wanted =
            \\switch (a) {
            \\    case 1:
            \\        tp.getProp("get").propagate(
            \\            new infer.IsCallee(infer.ANull, [], null, this.targettttttttttttt),
            \\        );
            \\    default:
            \\        b;
            \\}
            \\
            ,
        },
        .{
            .source = "l: (tp.getProp(\"get\").propagate(new infer.IsCallee(infer.ANull, [], " ++
                "null, this.targettttttttttttt)));\n",
            .wanted =
            \\l: tp.getProp("get").propagate(
            \\    new infer.IsCallee(infer.ANull, [], null, this.targettttttttttttt),
            \\);
            \\
            ,
        },
        .{
            .source = "function f() { l: tp.getProp(\"get\").propagate(new " ++
                "infer.IsCallee(infer.ANull, [], null, this.targettttttttttttt)); }\n",
            .wanted =
            \\function f() {
            \\    l: tp.getProp("get").propagate(
            \\        new infer.IsCallee(infer.ANull, [], null, this.targettttttttttttt),
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "(tp.getProp(\"get\").propagate(new infer.IsCallee(infer.ANull, [], " ++
                "null, this.targettttttttttttt))).x;\n",
            .wanted =
            \\tp
            \\    .getProp("get")
            \\    .propagate(new infer.IsCallee(infer.ANull, [], null, this.targettttttttttttt)).x;
            \\
            ,
        },
        .{
            .source = "tp.getProp(\"get\").propagate(new infer.IsCallee(infer.ANull, [], null, " ++
                "this.targettttttttttttt)).a;\n",
            .wanted =
            \\tp
            \\    .getProp("get")
            \\    .propagate(new infer.IsCallee(infer.ANull, [], null, this.targettttttttttttt)).a;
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

test "a function is hugged before every short second argument" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x.y(async () => { a; }, import(a.b()));\n",
            .wanted =
            \\x.y(async () => {
            \\    a;
            \\}, import(a.b()));
            \\
            ,
        },
        .{
            .source = "x.y(async () => { a; }, new Error(`a ${b} ${c}`));\n",
            .wanted =
            \\x.y(
            \\    async () => {
            \\        a;
            \\    },
            \\    new Error(`a ${b} ${c}`),
            \\);
            \\
            ,
        },
        .{
            .source = "function f() { x.y(() => { a; }, a[b]?.(c)); }\n",
            .wanted =
            \\function f() {
            \\    x.y(() => {
            \\        a;
            \\    }, a[b]?.(c));
            \\}
            \\
            ,
        },
        .{
            .source = "x.y(async () => { a; }, import(a));\n",
            .wanted =
            \\x.y(async () => {
            \\    a;
            \\}, import(a));
            \\
            ,
        },
        .{
            .source = "x.y(async () => { a; }, new Error(`a ${b} c`));\n",
            .wanted =
            \\x.y(
            \\    async () => {
            \\        a;
            \\    },
            \\    new Error(`a ${b} c`),
            \\);
            \\
            ,
        },
        .{
            .source = "x.y(async () => { a; }, tag`${b}`.c);\n",
            .wanted =
            \\x.y(async () => {
            \\    a;
            \\}, tag`${b}`.c);
            \\
            ,
        },
        .{
            .source = "x.y(async () => { a; }, f(`${b} ${c}`));\n",
            .wanted =
            \\x.y(
            \\    async () => {
            \\        a;
            \\    },
            \\    f(`${b} ${c}`),
            \\);
            \\
            ,
        },
        .{
            .source = "x.y(async () => { a; }, f(a?.[b]));\n",
            .wanted =
            \\x.y(async () => {
            \\    a;
            \\}, f(a?.[b]));
            \\
            ,
        },
        .{
            .source = "const a = x.y(async () => { await " ++
                "cli.execute(`\"${filePath}/${globPattern}\"`); }, tag`a`);\n",
            .wanted =
            \\const a = x.y(async () => {
            \\    await cli.execute(`"${filePath}/${globPattern}"`);
            \\}, tag`a`);
            \\
            ,
        },
        .{
            .source = "x.y(async () => { a; }, a?.[b()]);\n",
            .wanted =
            \\x.y(async () => {
            \\    a;
            \\}, a?.[b()]);
            \\
            ,
        },
        .{
            .source = "const a = x.y(async () => { await " ++
                "cli.execute(`\"${filePath}/${globPattern}\"`); }, import('a'));\n",
            .wanted =
            \\const a = x.y(async () => {
            \\    await cli.execute(`"${filePath}/${globPattern}"`);
            \\}, import("a"));
            \\
            ,
        },
        .{
            .source = "x.y(function () { a; }, new A(`${b}`).c);\n",
            .wanted =
            \\x.y(
            \\    function () {
            \\        a;
            \\    },
            \\    new A(`${b}`).c,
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

test "the type of a cast breaks only at a list or a type" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export type $ZodSuperRefineIssue<T extends errors.$ZodIssueBase = " ++
                "errors.$ZodIssue> = T extends any ? RawIssue<T> : never;\n",
            .wanted =
            \\export type $ZodSuperRefineIssue<T extends errors.$ZodIssueBase = errors.$ZodIssue> =
            \\    T extends any ? RawIssue<T> : never;
            \\
            ,
        },
        .{
            .source = "f({ hideFromUser: true, aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: 1 } as keyof " ++
                "Map<string, ITerminalInstance, aaaa>);\n",
            .wanted =
            \\f({ hideFromUser: true, aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: 1 } as keyof Map<
            \\    string,
            \\    ITerminalInstance,
            \\    aaaa
            \\>);
            \\
            ,
        },
        .{
            .source = "{ { { { { x = { editor: await this.textEditorService.resolveTextEditor(e" ++
                "ditorrrrrrrrrrrrrrr), options: editor.options }; } } } } }\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            {
            \\                {
            \\                    x = {
            \\                        editor:
            \\                            await this.textEditorService.resolveTextEditor(
            \\                                editorrrrrrrrrrrrrrr,
            \\                            ),
            \\                        options: editor.options,
            \\                    };
            \\                }
            \\            }
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{ { restoredTerminal._testSetShellLaunchConfig({ " ++
                "attachPersistentProcess: { id: 1 } } as " ++
                "ITerminalInstance[\"shellLaunchConfig\"]); } }\n",
            .wanted =
            \\{
            \\    {
            \\        restoredTerminal._testSetShellLaunchConfig({
            \\            attachPersistentProcess: { id: 1 },
            \\        } as ITerminalInstance["shellLaunchConfig"]);
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "f(a, ((c: AbstractControl) => validator.validate(ccccccccccccccccccccccc" ++
                "ccccccccccccc)) as unknown as V);\n",
            .wanted =
            \\f(a, ((c: AbstractControl) =>
            \\    validator.validate(cccccccccccccccccccccccccccccccccccc)) as unknown as V);
            \\
            ,
        },
        .{
            .source = "f(a, b ? c : (((c: AbstractControl) => " ++
                "validator.validate(ccccccccccccccccccccccccccc)) as unknown as V));\n",
            .wanted =
            \\f(
            \\    a,
            \\    b
            \\        ? c
            \\        : (((c: AbstractControl) =>
            \\              validator.validate(ccccccccccccccccccccccccccc)) as unknown as V),
            \\);
            \\
            ,
        },
        .{
            .source = "function f() { return validators.map((validator) => { return " ++
                "isValidatorFn<V>(validator) ? validator : (((c: AbstractControl) => " ++
                "validator.validate(c)) as unknown as V); }); }\n",
            .wanted =
            \\function f() {
            \\    return validators.map((validator) => {
            \\        return isValidatorFn<V>(validator)
            \\            ? validator
            \\            : (((c: AbstractControl) => validator.validate(c)) as unknown as V);
            \\    });
            \\}
            \\
            ,
        },
        .{
            .source = "type AddFirstParameterToFunction<T, TargetFunctionsReturnType, " ++
                "FirstParameter> = T extends (...args: any[]) => " ++
                "TargetFunctionsReturnType ? (firstArg: FirstParameter, ...args: " ++
                "Parameters<T>) => ReturnType<T> : never;\n",
            .wanted =
            \\type AddFirstParameterToFunction<T, TargetFunctionsReturnType, FirstParameter> =
            \\    T extends (...args: any[]) => TargetFunctionsReturnType
            \\        ? (firstArg: FirstParameter, ...args: Parameters<T>) => ReturnType<T>
            \\        : never;
            \\
            ,
        },
        .{
            .source = "f([[1, 2], [3, 4]] as [any, any][]);\n",
            .wanted =
            \\f([
            \\    [1, 2],
            \\    [3, 4],
            \\] as [any, any][]);
            \\
            ,
        },
        .{
            .source = "{ { { mockSession.fire(\"abort\", { reason: \"user_abort\" } as " ++
                "SessionEventPayload<\"abort\">[\"data\"]); } } }\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            mockSession.fire("abort", {
            \\                reason: "user_abort",
            \\            } as SessionEventPayload<"abort">["data"]);
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "f({ hideFromUser: true, aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: 1 } as " ++
                "[ITerminalInstance, shellLaunchConfiggg]);\n",
            .wanted =
            \\f({ hideFromUser: true, aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: 1 } as [
            \\    ITerminalInstance,
            \\    shellLaunchConfiggg,
            \\]);
            \\
            ,
        },
        .{
            .source = "{ { const result = await_.page.evaluate((pair: [IsoDate, number]) => " ++
                "pair[0], [date, 42] as [IsoDate, number]); } }\n",
            .wanted =
            \\{
            \\    {
            \\        const result = await_.page.evaluate((pair: [IsoDate, number]) => pair[0], [
            \\            date,
            \\            42,
            \\        ] as [IsoDate, number]);
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "new Foo(((c: AbstractControl) => " ++
                "validator.validate(cccccccccccccccccccccccccccccccccccc)) as unknown as " ++
                "V);\n",
            .wanted =
            \\new Foo(((c: AbstractControl) =>
            \\    validator.validate(cccccccccccccccccccccccccccccccccccc)) as unknown as V);
            \\
            ,
        },
        .{
            .source = "{ { const activeSessionPromise: Promise<ISession | undefined> = " ++
                "activeTarget.resource ? this._waitForSession(activeTarget.resource, " ++
                "token, RESTORE_SESSION_WAIT_TIMEOUT) : Promise.resolve<ISession | " ++
                "undefined>(undefined); } }\n",
            .wanted =
            \\{
            \\    {
            \\        const activeSessionPromise: Promise<ISession | undefined> =
            \\            activeTarget.resource
            \\                ? this._waitForSession(
            \\                      activeTarget.resource,
            \\                      token,
            \\                      RESTORE_SESSION_WAIT_TIMEOUT,
            \\                  )
            \\                : Promise.resolve<ISession | undefined>(undefined);
            \\    }
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a chain in parentheses is measured from the line that prints it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { b(o) { { return this.editorsObserver.editors.filter((groupIddd" ++
                "d, editor) => !this.editorGroupsContainer.getGroup(groupId)?.isStickyyyy" ++
                "(eeeeeeeee)); }} }\n",
            .wanted =
            \\class A {
            \\    b(o) {
            \\        {
            \\            return this.editorsObserver.editors.filter(
            \\                (groupIdddd, editor) =>
            \\                    !this.editorGroupsContainer
            \\                        .getGroup(groupId)
            \\                        ?.isStickyyyy(eeeeeeeee),
            \\            );
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { b(o) { { return this.editorsObserver.editors.filter((groupIddd" ++
                "d, editor) => -this.editorGroupsContainer.getGroup(groupId)?.isStickyyyy" ++
                "(eee)); }} }\n",
            .wanted =
            \\class A {
            \\    b(o) {
            \\        {
            \\            return this.editorsObserver.editors.filter(
            \\                (groupIdddd, editor) =>
            \\                    -this.editorGroupsContainer.getGroup(groupId)?.isStickyyyy(eee),
            \\            );
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { b(o) { { return this.editorsObserver.editors.filter((groupIddd" ++
                "d, editor) => !!this.editorGroupsContainer.getGroup(groupId)?.isStickyyy" ++
                "y(eeeeeeeeee)); }} }\n",
            .wanted =
            \\class A {
            \\    b(o) {
            \\        {
            \\            return this.editorsObserver.editors.filter(
            \\                (groupIdddd, editor) =>
            \\                    !!this.editorGroupsContainer
            \\                        .getGroup(groupId)
            \\                        ?.isStickyyyy(eeeeeeeeee),
            \\            );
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

test "a chain in parentheses is measured from the line that prints it in typescript" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "{ { { const count = async (table: string) => (await db.prepare(`SELECT " ++
                "COUNT(*) as c FROM ${table}`).gett(ee)) as { c: number }; } } }\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            const count = async (table: string) =>
            \\                (await db.prepare(`SELECT COUNT(*) as c FROM ${table}`).gett(ee)) as {
            \\                    c: number;
            \\                };
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{ { { f(async (table: string) => !!(db.prepare(`SELECT COUNT(*) as c " ++
                "FROM ${table}`).gett(eeeeeeeeeee))); } } }\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            f(
            \\                async (table: string) =>
            \\                    !!db
            \\                        .prepare(`SELECT COUNT(*) as c FROM ${table}`)
            \\                        .gett(eeeeeeeeeee),
            \\            );
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{ { { const count = async (table: string) => (db.prepare(`SELECT " ++
                "COUNT(*) as c FROM ${table}`).gett(ee) as unknown as { c: number }); } " ++
                "} }\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            const count = async (table: string) =>
            \\                db
            \\                    .prepare(`SELECT COUNT(*) as c FROM ${table}`)
            \\                    .gett(ee) as unknown as { c: number };
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{ f(async (table: string) => !!(db.prepare(`SELECT COUNT(*) as c FROM " ++
                "${table}`).gett(eeeeeeeeeeeeeeeeeeee))); }\n",
            .wanted =
            \\{
            \\    f(
            \\        async (table: string) =>
            \\            !!db
            \\                .prepare(`SELECT COUNT(*) as c FROM ${table}`)
            \\                .gett(eeeeeeeeeeeeeeeeeeee),
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "{ f(async (table: string) => (db.prepare(`SELECT COUNT(*) as c FROM " ++
                "${table}`).gett(eeeeeeeeeee) as any).c); }\n",
            .wanted = "{\n" ++
                "    f(\n" ++
                "        async (table: string) =>\n" ++
                "            (db.prepare(`SELECT COUNT(*) as c FROM " ++
                "${table}`).gett(eeeeeeeeeee) as any)\n" ++
                "                .c,\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "{ const count = async (table: string) => ((await db.prepare(`SELECT " ++
                "COUNT(*) as c FROM ${table}`).gett(eeeeeeee)) as { c: number }).c; }\n",
            .wanted = "{\n" ++
                "    const count = async (table: string) =>\n" ++
                "        (\n" ++
                "            (await db.prepare(`SELECT COUNT(*) as c FROM " ++
                "${table}`).gett(eeeeeeee)) as {\n" ++
                "                c: number;\n" ++
                "            }\n" ++
                "        ).c;\n" ++
                "}\n",
        },
        .{
            .source = "{ f(async (table: string) => (db.prepare(`SELECT COUNT(*) as c FROM " ++
                "${table}`).gett(eeeee) as unknown as { c: number }).c); }\n",
            .wanted =
            \\{
            \\    f(
            \\        async (table: string) =>
            \\            (
            \\                db
            \\                    .prepare(`SELECT COUNT(*) as c FROM ${table}`)
            \\                    .gett(eeeee) as unknown as { c: number }
            \\            ).c,
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "{ const count = async (table: string) => (db.prepare(`SELECT COUNT(*) " ++
                "as c FROM ${table}`).gett(eeeeeeeeeeeeee) as any).c; }\n",
            .wanted =
            \\{
            \\    const count = async (table: string) =>
            \\        (db.prepare(`SELECT COUNT(*) as c FROM ${table}`).gett(eeeeeeeeeeeeee) as any)
            \\            .c;
            \\}
            \\
            ,
        },
        .{
            .source = "{ { { f(async (table: string) => !(await db.prepare(`SELECT COUNT(*) as " ++
                "c FROM ${table}`).gett(ee))); } } }\n",
            .wanted = "{\n" ++
                "    {\n" ++
                "        {\n" ++
                "            f(\n" ++
                "                async (table: string) =>\n" ++
                "                    !(await db.prepare(`SELECT COUNT(*) as c FROM " ++
                "${table}`).gett(ee)),\n" ++
                "            );\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "{ { { const count = (db.prepare(`SELECT COUNT(*) as c FROM " ++
                "${table}`).gett(ee) as unknown as { c: number }).c; } } }\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            const count = (
            \\                db
            \\                    .prepare(`SELECT COUNT(*) as c FROM ${table}`)
            \\                    .gett(ee) as unknown as { c: number }
            \\            ).c;
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{ const count = async (table: string) => (await db.prepare(`SELECT " ++
                "COUNT(*) as c FROM ${table}`).gett(ee)) as { c: number }; }\n",
            .wanted =
            \\{
            \\    const count = async (table: string) =>
            \\        (await db.prepare(`SELECT COUNT(*) as c FROM ${table}`).gett(ee)) as {
            \\            c: number;
            \\        };
            \\}
            \\
            ,
        },
        .{
            .source = "{ { { f(async (table: string) => (await db.prepare(`SELECT COUNT(*) as " ++
                "c FROM ${table}`).gett(ee)) as { c: number }); } } }\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            f(
            \\                async (table: string) =>
            \\                    (await db
            \\                        .prepare(`SELECT COUNT(*) as c FROM ${table}`)
            \\                        .gett(ee)) as { c: number },
            \\            );
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{ { { const count = async (table: string) => (await db.prepare(`SELECT " ++
                "COUNT(*) as c FROM ${table}`).gett(ee)).c; } } }\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            const count = async (table: string) =>
            \\                (await db.prepare(`SELECT COUNT(*) as c FROM ${table}`).gett(ee)).c;
            \\        }
            \\    }
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a prefixed value starts its own line like the call behind it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "async function f() { t = { [abcd]: " ++
                "-this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(e" ++
                "ditor) }; }\n",
            .wanted =
            \\async function f() {
            \\    t = {
            \\        [abcd]:
            \\            -this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(
            \\                editor,
            \\            ),
            \\    };
            \\}
            \\
            ,
        },
        .{
            .source = "async function f() { t = { ed: await " ++
                "this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(`editor`)," ++
                " o: 1 }; }\n",
            .wanted =
            \\async function f() {
            \\    t = {
            \\        ed:
            \\            await this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(
            \\                `editor`,
            \\            ),
            \\        o: 1,
            \\    };
            \\}
            \\
            ,
        },
        .{
            .source = "async function* f() { t = { abcdefghijkl: " ++
                "!this.t().rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rr(ed), o: 1 }; }\n",
            .wanted = "async function* f() {\n" ++
                "    t = {\n" ++
                "        abcdefghijkl:\n" ++
                "            !this.t().rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrr(\n" ++
                "                ed,\n" ++
                "            ),\n" ++
                "        o: 1,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "async function* f() { t = { ab: " ++
                "!this.t().rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rr(), o: 1 }; }\n",
            .wanted = "async function* f() {\n" ++
                "    t = {\n" ++
                "        ab:\n" ++
                "            !this.t().rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrr(),\n" ++
                "        o: 1,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "async function f() { class A { static { } } t = { \"a-b\": await " ++
                "this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(`e" ++
                "ditor`), o: 1 }; }\n",
            .wanted = "async function f() {\n" ++
                "    class A {\n" ++
                "        static {}\n" ++
                "    }\n" ++
                "    t = {\n" ++
                "        \"a-b\":\n" ++
                "            await this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrr(\n" ++
                "                `editor`,\n" ++
                "            ),\n" ++
                "        o: 1,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "async function f() { t = { [abcd]: " ++
                "!this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(e" ++
                "ditor) }; }\n",
            .wanted =
            \\async function f() {
            \\    t = {
            \\        [abcd]:
            \\            !this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(
            \\                editor,
            \\            ),
            \\    };
            \\}
            \\
            ,
        },
        .{
            .source = "class X extends Y { f() { t = { \"a-b\": " ++
                "!!a.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rr(b), o: 1 }; } }\n",
            .wanted = "class X extends Y {\n" ++
                "    f() {\n" ++
                "        t = {\n" ++
                "            \"a-b\":\n" ++
                "                !!a.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrrrrr(\n" ++
                "                    b,\n" ++
                "                ),\n" ++
                "            o: 1,\n" ++
                "        };\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "async function* f() { t = { abcdefghijkl: " ++
                "this.t().rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(ed), " ++
                "o: 1 }; }\n",
            .wanted =
            \\async function* f() {
            \\    t = {
            \\        abcdefghijkl:
            \\            this.t().rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(ed),
            \\        o: 1,
            \\    };
            \\}
            \\
            ,
        },
        .{
            .source = "async function* f() { t = { ab: await " ++
                "a.t(b).rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrr, o: 1 }; }\n",
            .wanted = "async function* f() {\n" ++
                "    t = {\n" ++
                "        ab:\n" ++
                "            await a.t(b)\n" ++
                "                .rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrr,\n" ++
                "        o: 1,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "async function* f() { t = { \"a-b\": yield " ++
                "a.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrr(b), o: 1 }; }\n",
            .wanted = "async function* f() {\n" ++
                "    t = {\n" ++
                "        \"a-b\":\n" ++
                "            yield a.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(\n" ++
                "                b,\n" ++
                "            ),\n" ++
                "        o: 1,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "async function f() { t = { editor: typeof " ++
                "this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(ed" ++
                "itor), options: editor.options }; }\n",
            .wanted = "async function f() {\n" ++
                "    t = {\n" ++
                "        editor:\n" ++
                "            typeof this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrrr(\n" ++
                "                editor,\n" ++
                "            ),\n" ++
                "        options: editor.options,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "async function f() { t = { [abcd]: await " ++
                "this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr() " ++
                "}; }\n",
            .wanted = "async function f() {\n" ++
                "    t = {\n" ++
                "        [abcd]:\n" ++
                "            await this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrr(),\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "async function* f() { t = { ab: await " ++
                "this.t().rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(ed" ++
                "), o: 1 }; }\n",
            .wanted = "async function* f() {\n" ++
                "    t = {\n" ++
                "        ab:\n" ++
                "            await this.t().rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrr(\n" ++
                "                ed,\n" ++
                "            ),\n" ++
                "        o: 1,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "async function f() { class A { static { } } t = { \"a-b\": await " ++
                "this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(editor), " ++
                "o: 1 }; }\n",
            .wanted = "async function f() {\n" ++
                "    class A {\n" ++
                "        static {}\n" ++
                "    }\n" ++
                "    t = {\n" ++
                "        \"a-b\":\n" ++
                "            await this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrr(editor),\n" ++
                "        o: 1,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "async function f() { t = { ed: await " ++
                "this.t[0].rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(editor)" ++
                ", o: 1 }; }\n",
            .wanted =
            \\async function f() {
            \\    t = {
            \\        ed:
            \\            await this.t[0].rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(
            \\                editor,
            \\            ),
            \\        o: 1,
            \\    };
            \\}
            \\
            ,
        },
        .{
            .source = "async function f() { class A { static { } } t = { \"a-b\": typeof " ++
                "this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(ed" ++
                "itor), o: 1 }; }\n",
            .wanted = "async function f() {\n" ++
                "    class A {\n" ++
                "        static {}\n" ++
                "    }\n" ++
                "    t = {\n" ++
                "        \"a-b\":\n" ++
                "            typeof this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrrr(\n" ++
                "                editor,\n" ++
                "            ),\n" ++
                "        o: 1,\n" ++
                "    };\n" ++
                "}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a prefixed value starts its own line like the call behind it in typescript" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class X extends Y { f() { t = { \"a-b\": typeof " ++
                "a.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(b)!, o: 1 " ++
                "}; } }\n",
            .wanted = "class X extends Y {\n" ++
                "    f() {\n" ++
                "        t = {\n" ++
                "            \"a-b\":\n" ++
                "                typeof a.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrr(b)!,\n" ++
                "            o: 1,\n" ++
                "        };\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "async function f() { t = { [abcd]: await " ++
                "this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr(ed" ++
                "itor)! }; }\n",
            .wanted = "async function f() {\n" ++
                "    t = {\n" ++
                "        [abcd]:\n" ++
                "            await this.t.rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrrrrrrr(\n" ++
                "                editor,\n" ++
                "            )!,\n" ++
                "    };\n" ++
                "}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a conditional alias breaks inside a target only when it is too wide" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export type StrictPropertyChecker<TEvent, TClassification, TError> = " ++
                "keyof TEvent extends keyof OmitMetadata<TClassification> ? keyof " ++
                "OmitMetadata<TClassification> extends keyof TEvent ? TEvent : TError : " ++
                "TError;\n",
            .wanted =
            \\export type StrictPropertyChecker<TEvent, TClassification, TError> =
            \\    keyof TEvent extends keyof OmitMetadata<TClassification>
            \\        ? keyof OmitMetadata<TClassification> extends keyof TEvent
            \\            ? TEvent
            \\            : TError
            \\        : TError;
            \\
            ,
        },
        .{
            .source = "export type ObservableArrayToValueUnion<T extends readonly " ++
                "ObservableValue<any>[]> = T extends ObservableValue<infer R>[] ? R : " ++
                "never;\n",
            .wanted =
            \\export type ObservableArrayToValueUnion<T extends readonly ObservableValue<any>[]> =
            \\    T extends ObservableValue<infer R>[] ? R : never;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment in a condition leaves the operands level" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "if (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaa ||\n" ++
                "    (originalRange && !originalRange.getStartPosition().equals(editRange" ++
                ".getStartPosition())) ||\n" ++
                "    cursorPosition.lineNumber !== " ++
                "minimizedReplacement.range.startLineNumber ||\n" ++
                "    minimizedReplacement.isEmpty // if the\n" ++
                ") {\n" ++
                "    b;\n" ++
                "}\n" ++
                "if (\n" ++
                "    (showMarkdownHeadersOnly && entry.level === " ++
                "NotebookOutlineConstants.NonHeaderOutlineLevel) || // show\n" ++
                "    (!showCodeCells && entry.cell.cellKind === CellKind.Code) // cc\n" ++
                ") {\n" ++
                "    b;\n" ++
                "}\n",
            .wanted =
            \\if (
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaa ||
            \\    (originalRange &&
            \\        !originalRange.getStartPosition().equals(editRange.getStartPosition())) ||
            \\    cursorPosition.lineNumber !== minimizedReplacement.range.startLineNumber ||
            \\    minimizedReplacement.isEmpty // if the
            \\) {
            \\    b;
            \\}
            \\if (
            \\    (showMarkdownHeadersOnly &&
            \\        entry.level === NotebookOutlineConstants.NonHeaderOutlineLevel) || // show
            \\    (!showCodeCells && entry.cell.cellKind === CellKind.Code) // cc
            \\) {
            \\    b;
            \\}
            \\
            ,
        },
        .{
            .source = "{ { { { { { { while ((type = inst._renderedNodeType) === " ++
                "ReactNodeTypes.COMPOSITE) { b; } } } } } } } }\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            {
            \\                {
            \\                    {
            \\                        {
            \\                            while (
            \\                                (type = inst._renderedNodeType) ===
            \\                                ReactNodeTypes.COMPOSITE
            \\                            ) {
            \\                                b;
            \\                            }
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
            .source = "{ { { { { { {\n" ++
                "!(inputProps.checked == null && inputProps.onChange == nulllll) ? " ++
                "\"development\" !== \"production\" ? invariant(false, " ++
                "\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\") : " ++
                "_prodInvariant(\"87\") : void 0;\n" ++
                "ReactShallowRenderer.prototype.unmountttttttttttttttt = function " ++
                "unmount() { if (this._instance) { a; } };\n" ++
                "EventPluginHub.injection.injectEventPluginsByNammmmme = function () { " ++
                "oldInjectEventPlugins.apply(this, arguments); };\n" ++
                "a = bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ? \" Instead of passing a string " ++
                "like 'div', pass \" : typeof nextElement === \"function\" ? \" Instead " ++
                "of passing a class like Foo, pass \" : nextElement != null;\n" ++
                "} } } } } } }\n",
            .wanted = "{\n" ++
                "    {\n" ++
                "        {\n" ++
                "            {\n" ++
                "                {\n" ++
                "                    {\n" ++
                "                        {\n" ++
                "                            !(\n" ++
                "                                inputProps.checked == null &&\n" ++
                "                                inputProps.onChange == nulllll\n" ++
                "                            )\n" ++
                "                                ? \"development\" !== \"production\"\n" ++
                "                                    ? invariant(\n" ++
                "                                          false,\n" ++
                "                                          " ++
                "\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\n" ++
                "                                      )\n" ++
                "                                    : _prodInvariant(\"87\")\n" ++
                "                                : void 0;\n" ++
                "                            ReactShallowRenderer.prototype.unmounttttttt" ++
                "ttttttttt =\n" ++
                "                                function unmount() {\n" ++
                "                                    if (this._instance) {\n" ++
                "                                        a;\n" ++
                "                                    }\n" ++
                "                                };\n" ++
                "                            EventPluginHub.injection.injectEventPluginsB" ++
                "yNammmmme =\n" ++
                "                                function () {\n" ++
                "                                    oldInjectEventPlugins.apply(this, " ++
                "arguments);\n" ++
                "                                };\n" ++
                "                            a = bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "                                ? \" Instead of passing a string like " ++
                "'div', pass \"\n" ++
                "                                : typeof nextElement === \"function\"\n" ++
                "                                  ? \" Instead of passing a class like " ++
                "Foo, pass \"\n" ++
                "                                  : nextElement != null;\n" ++
                "                        }\n" ++
                "                    }\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "class A { async b() { { {\n" ++
                "typedEditor = isEditorInputWithOptions(editor) ? editor : { editor: " ++
                "await this.textEditorService.resolveTextEditor(editor), options: " ++
                "editor.options };\n" ++
                "} } } }\n",
            .wanted =
            \\class A {
            \\    async b() {
            \\        {
            \\            {
            \\                typedEditor = isEditorInputWithOptions(editor)
            \\                    ? editor
            \\                    : {
            \\                          editor:
            \\                              await this.textEditorService.resolveTextEditor(editor),
            \\                          options: editor.options,
            \\                      };
            \\            }
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { async b() { for (const c of d) { if (e) { if (g) {\n" ++
                " const typedEditor = isEditorInputWithOptions(editor) ? editor : { " ++
                "editor: await this.textEditorService.resolveTextEditor(editor), " ++
                "options: editor.options };\n" ++
                "} } } }\n" ++
                " getEditors(options) { { { { return " ++
                "this.editorsObserver.editors.filter(({ groupId, editor }) => " ++
                "!this.editorGroupsContainer.getGroup(groupId)?.isSticky(editor)); } } } " ++
                "} }\n",
            .wanted =
            \\class A {
            \\    async b() {
            \\        for (const c of d) {
            \\            if (e) {
            \\                if (g) {
            \\                    const typedEditor = isEditorInputWithOptions(editor)
            \\                        ? editor
            \\                        : {
            \\                              editor:
            \\                                  await this.textEditorService.resolveTextEditor(
            \\                                      editor,
            \\                                  ),
            \\                              options: editor.options,
            \\                          };
            \\                }
            \\            }
            \\        }
            \\    }
            \\    getEditors(options) {
            \\        {
            \\            {
            \\                {
            \\                    return this.editorsObserver.editors.filter(
            \\                        ({ groupId, editor }) =>
            \\                            !this.editorGroupsContainer
            \\                                .getGroup(groupId)
            \\                                ?.isSticky(editor),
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

test "a comment in a condition leaves the operands level in typescript" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { f() { const count = (table: string) => (db.prepare(`SELECT " ++
                "COUNT(*) as c FROM ${table}`).get() as unknown as { c: number }).c; } }\n",
            .wanted =
            \\class A {
            \\    f() {
            \\        const count = (table: string) =>
            \\            (
            \\                db.prepare(`SELECT COUNT(*) as c FROM ${table}`).get() as unknown as {
            \\                    c: number;
            \\                }
            \\            ).c;
            \\    }
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

const std = @import("std");
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "a decorated parameter with a union type parts by width" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "let a: (typeof import(\"vitest\"))[];\n",
            .wanted =
            \\let a: typeof import("vitest")[];
            \\
            ,
        },
        .{
            .source = "let a: typeof import(\"vitest\").b[\"suite\"];\n",
            .wanted =
            \\let a: typeof import("vitest").b["suite"];
            \\
            ,
        },
        .{
            .source = "let a: Promise<typeof import(\"vitest\")[\"suite\"]>;\n",
            .wanted =
            \\let a: Promise<typeof import("vitest")["suite"]>;
            \\
            ,
        },
        .{
            .source = "class A { constructor(@Optional() @Self() @Inject(NG_VALIDATORS) " ++
                "validators: Array<Validator | ValidatorFnnnnnnnn>, b: c) {} }\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        @Optional() @Self() @Inject(NG_VALIDATORS) validators: Array<
            \\            Validator | ValidatorFnnnnnnnn
            \\        >,
            \\        b: c,
            \\    ) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { constructor(@Optional() @Self() @Inject(NG_VALIDATORS) " ++
                "validators: (Validator | ValidatorFn)[], @Optional() b: c) {} }\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        @Optional() @Self() @Inject(NG_VALIDATORS) validators: (
            \\            | Validator
            \\            | ValidatorFn
            \\        )[],
            \\        @Optional() b: c,
            \\    ) {}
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

test "a computed key with a call keeps an object value on its line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A = { x: { b: c;\n" ++
                " outcome: \"update-reference\" | \"matched-immediately\" | " ++
                "\"matched-after-comparison-aa\" } };\n",
            .wanted =
            \\type A = {
            \\    x: {
            \\        b: c;
            \\        outcome:
            \\            | "update-reference"
            \\            | "matched-immediately"
            \\            | "matched-after-comparison-aa";
            \\    };
            \\};
            \\
            ,
        },
        .{
            .source = "f({ [computeMsgId(\"{VAR_SELECT, select, 10 {ten} 20 {twenty}  " ++
                "aaaaaaaaaaaaaaaaaa other {other}}\")]: { a: " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb } });\n",
            .wanted = "f({\n" ++
                "    [computeMsgId(\n" ++
                "        \"{VAR_SELECT, select, 10 {ten} 20 {twenty}  " ++
                "aaaaaaaaaaaaaaaaaa other {other}}\",\n" ++
                "    )]: { a: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb },\n" ++
                "});\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a decorated pattern stays beside its decorator" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { constructor(@Inject(NG_VALIDATORS) { constructor }) {} }\n",
            .wanted =
            \\class A {
            \\    constructor(@Inject(NG_VALIDATORS) { constructor }) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { constructor(@Inject(NG_VALIDATORS)\n{ constructor }, b) {} }\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        @Inject(NG_VALIDATORS)
            \\        { constructor },
            \\        b,
            \\    ) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { constructor(\n" ++
                "  @Inject(INQUIRER) { constructor },\n" ++
                "  @Inject(REQUEST) private readonly request,\n" ++
                ") {} }\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        @Inject(INQUIRER) { constructor },
            \\        @Inject(REQUEST) private readonly request,
            \\    ) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { f(@Inject(ELEMENT_MODULE_LOAD_CALLBACKS_TOKEN) " ++
                "...elementModulePaths: Map<string, LoadChildrenCallback>) {} }\n",
            .wanted =
            \\class A {
            \\    f(
            \\        @Inject(ELEMENT_MODULE_LOAD_CALLBACKS_TOKEN)
            \\        ...elementModulePaths: Map<string, LoadChildrenCallback>
            \\    ) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { constructor(@Optional() @Self() @Inject(NG_VALIDATORS) { " ++
                "constructor, bbbbbbbbbbbbbbbb, ccccccccccccccccccc }, b: c) {} }\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        @Optional() @Self() @Inject(NG_VALIDATORS) {
            \\            constructor,
            \\            bbbbbbbbbbbbbbbb,
            \\            ccccccccccccccccccc,
            \\        },
            \\        b: c,
            \\    ) {}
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

test "a queried import type keeps its parentheses under an index" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "let a: (typeof import(\"vitest\"))[];\n",
            .wanted =
            \\let a: typeof import("vitest")[];
            \\
            ,
        },
        .{
            .source = "let a: (typeof import(\"vitest\"))[\"suite\"];\n",
            .wanted =
            \\let a: typeof import("vitest")["suite"];
            \\
            ,
        },
        .{
            .source = "let a: (typeof import(\"vitest\").b)[\"suite\"];\n",
            .wanted =
            \\let a: typeof import("vitest").b["suite"];
            \\
            ,
        },
        .{
            .source = "let a: typeof import(\"vitest\").b<T>[\"suite\"];\n",
            .wanted =
            \\let a: typeof import("vitest").b<T>["suite"];
            \\
            ,
        },
        .{
            .source = "let a: (typeof import(\"vitest\").b<T>)[\"suite\"];\n",
            .wanted =
            \\let a: typeof import("vitest").b<T>["suite"];
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a value moves below a computed key that is too wide" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "f({ [computeMsgId(\"{VAR_SELECT, select, 10 {ten} 20 {twenty} other " ++
                "{other}} aaaaaaaaaaaaaaaaaa\")]: 1 });\n",
            .wanted =
            \\f({
            \\    [computeMsgId(
            \\        "{VAR_SELECT, select, 10 {ten} 20 {twenty} other {other}} aaaaaaaaaaaaaaaaaa",
            \\    )]: 1,
            \\});
            \\
            ,
        },
        .{
            .source = "f({ [computeMsgId(\"{VAR_SELECT, select, 10 {ten} 20 {twenty} other " ++
                "{other}}\", aaaaaaaaaaaaaaaaaaaaa)]: \"a\" });\n",
            .wanted =
            \\f({
            \\    [computeMsgId(
            \\        "{VAR_SELECT, select, 10 {ten} 20 {twenty} other {other}}",
            \\        aaaaaaaaaaaaaaaaaaaaa,
            \\    )]: "a",
            \\});
            \\
            ,
        },
        .{
            .source = "f({ [computeMsgId(\"{VAR_SELECT, select, 10 {ten} 20 {twenty} other " ++
                "{other}} aaaaaaaaaaaaaaaaaa\")]: () => { a; } });\n",
            .wanted =
            \\f({
            \\    [computeMsgId(
            \\        "{VAR_SELECT, select, 10 {ten} 20 {twenty} other {other}} aaaaaaaaaaaaaaaaaa",
            \\    )]: () => {
            \\        a;
            \\    },
            \\});
            \\
            ,
        },
        .{
            .source = "f({ [computeMsgId(\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaa\")]: \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" });\n",
            .wanted =
            \\f({
            \\    [computeMsgId(
            \\        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            \\    )]: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            \\});
            \\
            ,
        },
        .{
            .source = "f({ [computeMsgId(\"{VAR_SELECT, select, 10 {ten} 20 {twenty} other " ++
                "{other}} aaaaaaaaaaaaaaaaaa\")]: aaaaaaaaaaaa.bbbbbbbbbbbbbbbbbb });\n",
            .wanted =
            \\f({
            \\    [computeMsgId(
            \\        "{VAR_SELECT, select, 10 {ten} 20 {twenty} other {other}} aaaaaaaaaaaaaaaaaa",
            \\    )]: aaaaaaaaaaaa.bbbbbbbbbbbbbbbbbb,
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

test "a pattern with a named type is measured with the type" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const { emit }: {\n a: string } = x;\n",
            .wanted =
            \\const {
            \\    emit,
            \\}: {
            \\    a: string;
            \\} = x;
            \\
            ,
        },
        .{
            .source = "const { emit }: SetupContext<{\n a: string }> = x;\n",
            .wanted =
            \\const {
            \\    emit,
            \\}: SetupContext<{
            \\    a: string;
            \\}> = x;
            \\
            ,
        },
        .{
            .source = "function f(file: A, { sortedRootDirs, projectRoot }: " ++
                "Pick<ProgramInfo, \"sortedRootDirs\" | \"projectRoot\">): B {}\n",
            .wanted =
            \\function f(
            \\    file: A,
            \\    {
            \\        sortedRootDirs,
            \\        projectRoot,
            \\    }: Pick<ProgramInfo, "sortedRootDirs" | "projectRoot">,
            \\): B {}
            \\
            ,
        },
        .{
            .source = "function f(a: b, { sortedRootDirs, projectRoot }: Pick<ProgramInfo, " ++
                "\"sortedRootDirs\" | \"projectRoot\"> = {}): B {}\n",
            .wanted =
            \\function f(
            \\    a: b,
            \\    {
            \\        sortedRootDirs,
            \\        projectRoot,
            \\    }: Pick<ProgramInfo, "sortedRootDirs" | "projectRoot"> = {},
            \\): B {}
            \\
            ,
        },
        .{
            .source = "const f = (a, { sortedRootDirs, projectRoot }: Pick<ProgramInfo, " ++
                "\"sortedRootDirssssssssss\" | \"projectRoot\">): B => {}\n",
            .wanted =
            \\const f = (
            \\    a,
            \\    {
            \\        sortedRootDirs,
            \\        projectRoot,
            \\    }: Pick<ProgramInfo, "sortedRootDirssssssssss" | "projectRoot">,
            \\): B => {};
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a union return type is measured with the parameters" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function getDeepLinkProperties(instance: {}): { url: string; " ++
                "description: string } | undefined { }\n",
            .wanted =
            \\function getDeepLinkProperties(instance: {}):
            \\    | { url: string; description: string }
            \\    | undefined {}
            \\
            ,
        },
        .{
            .source = "export function detectAsyncLeaks(testFile: string, projectName: " ++
                "string): () => Promise<AsyncLeak[]> { }\n",
            .wanted =
            \\export function detectAsyncLeaks(
            \\    testFile: string,
            \\    projectName: string,
            \\): () => Promise<AsyncLeak[]> {}
            \\
            ,
        },
        .{
            .source = "class A { createTrackingIdGetterrrrrrrrrrrrr(tokenStore: " ++
                "ICopilotTokenStore): () => string | undefined; }\n",
            .wanted =
            \\class A {
            \\    createTrackingIdGetterrrrrrrrrrrrr(
            \\        tokenStore: ICopilotTokenStore,
            \\    ): () => string | undefined;
            \\}
            \\
            ,
        },
        .{
            .source = "interface A { createTrackingIdGetterrrrrrrrrrrrr(tokenStore: " ++
                "ICopilotTokenStore): () => string | undefined }\n",
            .wanted =
            \\interface A {
            \\    createTrackingIdGetterrrrrrrrrrrrr(
            \\        tokenStore: ICopilotTokenStore,
            \\    ): () => string | undefined;
            \\}
            \\
            ,
        },
        .{
            .source = "interface A {\n" ++
                "    /** a */\n" ++
                "    injectImpl: null | (<T>(token: ProviderToken<T>, flags?: " ++
                "InternalInjectFlags) => T);\n" ++
                "}\n",
            .wanted = "interface A {\n" ++
                "    /** a */\n" ++
                "    injectImpl: null | (<T>(token: ProviderToken<T>, flags?: " ++
                "InternalInjectFlags) => T);\n" ++
                "}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an empty object parameter does not part before the return type" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { getDeepLinkPropertiessssssssssssssssssssssssssssssssssss" ++
                "sssssssssss(aaaaaaa: {}): Pppp { } }\n",
            .wanted = "class A {\n" ++
                "    getDeepLinkPropertiessssssssssssssssssssssssssssssssssssssssss" ++
                "sssss(aaaaaaa: {}): Pppp {}\n" ++
                "}\n",
        },
        .{
            .source = "class A { getDeepLinkProperties({ a }): { url: string; description: " ++
                "stringgggg } | undefineddddddddd { } }\n",
            .wanted =
            \\class A {
            \\    getDeepLinkProperties({
            \\        a,
            \\    }): { url: string; description: stringgggg } | undefineddddddddd {}
            \\}
            \\
            ,
        },
        .{
            .source = "function getDeepLinkProperties({}): Promise<{ url: string; " ++
                "description: stringgggg }, undefineddddddddd> { }\n",
            .wanted =
            \\function getDeepLinkProperties({}): Promise<
            \\    { url: string; description: stringgggg },
            \\    undefineddddddddd
            \\> {}
            \\
            ,
        },
        .{
            .source = "function getDeepLinkProperties(instance: {}): Promise<{ url: string; " ++
                "description: stringgggg }, undefined> { }\n",
            .wanted =
            \\function getDeepLinkProperties(instance: {}): Promise<
            \\    { url: string; description: stringgggg },
            \\    undefined
            \\> {}
            \\
            ,
        },
        .{
            .source = "const getDeepLinkProperties = ({}: Abcdefgh): " ++
                "Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa<bbb> => { };\n",
            .wanted =
            \\const getDeepLinkProperties =
            \\    ({}: Abcdefgh): Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa<bbb> => {};
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a cast in a property parts its type and not the property" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const x = {\n" ++
                " endOffsets: endOffsetsAndScopes as {\n" ++
                " endOffset: number; scopes: string[]; }[],\n" ++
                "};\n",
            .wanted =
            \\const x = {
            \\    endOffsets: endOffsetsAndScopes as {
            \\        endOffset: number;
            \\        scopes: string[];
            \\    }[],
            \\};
            \\
            ,
        },
        .{
            .source = "const x = {\n" ++
                " trackBy: null as { expression: ASTWithSource; keywordSpan: " ++
                "ParseSourceSpannnnnnnnn; } | null,\n" ++
                "};\n",
            .wanted =
            \\const x = {
            \\    trackBy: null as {
            \\        expression: ASTWithSource;
            \\        keywordSpan: ParseSourceSpannnnnnnnn;
            \\    } | null,
            \\};
            \\
            ,
        },
        .{
            .source = "const x = { trackBy: a as [ASTWithSource, " ++
                "ParseSourceSpannnnnnnnnnnnnnnnnnn, " ++
                "ParseSourceSpannnnnnnnnnnnnnnnnnn], };\n",
            .wanted =
            \\const x = {
            \\    trackBy: a as [
            \\        ASTWithSource,
            \\        ParseSourceSpannnnnnnnnnnnnnnnnnn,
            \\        ParseSourceSpannnnnnnnnnnnnnnnnnn,
            \\    ],
            \\};
            \\
            ,
        },
        .{
            .source = "const x = {\n" ++
                " endOffsets: endOffsetsAndScopes as { endOffset: number; scopes: " ++
                "string[]; encodedLanguageId: LanguageId; },\n" ++
                "};\n",
            .wanted =
            \\const x = {
            \\    endOffsets: endOffsetsAndScopes as {
            \\        endOffset: number;
            \\        scopes: string[];
            \\        encodedLanguageId: LanguageId;
            \\    },
            \\};
            \\
            ,
        },
        .{
            .source = "const x = {\n" ++
                " trackBy: aaaaaaaaaaaaaa as Aaaaaaaaaaaaaaaaaaa & { expression: " ++
                "ASTWithSource; keywordSpan: Parseeeeeeeeeeee; },\n" ++
                "};\n",
            .wanted =
            \\const x = {
            \\    trackBy: aaaaaaaaaaaaaa as Aaaaaaaaaaaaaaaaaaa & {
            \\        expression: ASTWithSource;
            \\        keywordSpan: Parseeeeeeeeeeee;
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

test "a mapped type and a union in type arguments part by width" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "f((controls: {\n [K in TControl]: Abstr<any>; }) => a);\n",
            .wanted =
            \\f(
            \\    (
            \\        controls: {
            \\            [K in TControl]: Abstr<any>;
            \\        },
            \\    ) => a,
            \\);
            \\
            ,
        },
        .{
            .source = "function validateForm(controls: {\n" ++
                " [K in TControl]: Abstr<any>; }) { a; }\n",
            .wanted =
            \\function validateForm(
            \\    controls: {
            \\        [K in TControl]: Abstr<any>;
            \\    },
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "class A { validateForm(controls: {\n" ++
                " [K in TControl]: Abstr<any>; }): void { a; } }\n",
            .wanted =
            \\class A {
            \\    validateForm(
            \\        controls: {
            \\            [K in TControl]: Abstr<any>;
            \\        },
            \\    ): void {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "const [[startIndex, endIndex], [urlStart, urlEnddddddddddddddddddd]] " ++
                "= match.indices as Array<[number, number]>;\n",
            .wanted =
            \\const [[startIndex, endIndex], [urlStart, urlEnddddddddddddddddddd]] =
            \\    match.indices as Array<[number, number]>;
            \\
            ,
        },
        .{
            .source = "type A = { x: { b: c;\n" ++
                " outcome: \"update-reference\" | \"matched-immediately\" | " ++
                "\"matched-after-comparison-aa\"; d: e } };\n",
            .wanted =
            \\type A = {
            \\    x: {
            \\        b: c;
            \\        outcome:
            \\            | "update-reference"
            \\            | "matched-immediately"
            \\            | "matched-after-comparison-aa";
            \\        d: e;
            \\    };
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

test "a promise of a union parts behind a sole parameter" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { constructor(@A public a: A, @B public b: B) {} }\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        @A public a: A,
            \\        @B public b: B,
            \\    ) {}
            \\}
            \\
            ,
        },
        .{
            .source = "interface A {\n" ++
                "    injectImpl: null | keyof aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaa;\n" ++
                "}\n",
            .wanted =
            \\interface A {
            \\    injectImpl:
            \\        | null
            \\        | keyof aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa;
            \\}
            \\
            ,
        },
        .{
            .source = "class A { async run({ a, bbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccc " ++
                "}: { a: boolean; } = { a: false }): Promise<any> {} }\n",
            .wanted =
            \\class A {
            \\    async run(
            \\        { a, bbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccc }: { a: boolean } = {
            \\            a: false,
            \\        },
            \\    ): Promise<any> {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { set items(items: T extends " ++
                "Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? bbbbbbbbbbbbbbbbbbbbbbbb : " ++
                "cccccccccccccccccccc) { a; } }\n",
            .wanted =
            \\class A {
            \\    set items(items: T extends Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\        ? bbbbbbbbbbbbbbbbbbbbbbbb
            \\        : cccccccccccccccccccc) {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { findRelatedTestFiles(params: { files: string[]; }): " ++
                "Promise<{ testFiles: string[]; errors?: reporterTypes.TestError[]; }> " ++
                "{} }\n",
            .wanted =
            \\class A {
            \\    findRelatedTestFiles(params: {
            \\        files: string[];
            \\    }): Promise<{ testFiles: string[]; errors?: reporterTypes.TestError[] }> {}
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

test "a union return type is measured with the body behind it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const f = ({ a }: { b: c }): D | " ++
                "Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx => {}\n",
            .wanted =
            \\const f = ({
            \\    a,
            \\}: {
            \\    b: c;
            \\}): D | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx => {};
            \\
            ,
        },
        .{
            .source = "const f = ({ a }: { b: c }): Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
                "xxxxxxxxxxxxxxxxx => {}\n",
            .wanted =
            \\const f = ({
            \\    a,
            \\}: {
            \\    b: c;
            \\}): Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx => {};
            \\
            ,
        },
        .{
            .source = "const f = ({ a }: { b: c }): P<D, " ++
                "Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx> => {}\n",
            .wanted =
            \\const f = ({
            \\    a,
            \\}: {
            \\    b: c;
            \\}): P<D, Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx> => {};
            \\
            ,
        },
        .{
            .source = "const f = ({ a }: { b: c }): D | " ++
                "Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx => { a; }\n",
            .wanted =
            \\const f = ({
            \\    a,
            \\}: {
            \\    b: c;
            \\}): D | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx => {
            \\    a;
            \\};
            \\
            ,
        },
        .{
            .source = "class A { f(aaaaa: bbbbbb, ccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccccc: ddddd): D | " ++
                "Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
                "xxxxxxxxx {} }\n",
            .wanted = "class A {\n" ++
                "    f(\n" ++
                "        aaaaa: bbbbbb,\n" ++
                "        cccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccc: ddddd,\n" ++
                "    ):\n" ++
                "        | D\n" ++
                "        | Cxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
                "xxxxxxxxxxxxxxxxxxx {}\n" ++
                "}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an arrow is measured with its empty body" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const f = ({ a }: { b: c }): CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC" ++
                "CCCCCCCCCCCCCCCC => {};\n",
            .wanted =
            \\const f = ({
            \\    a,
            \\}: {
            \\    b: c;
            \\}): CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC => {};
            \\
            ,
        },
        .{
            .source = "function f({ a }: { b: c }): CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC" ++
                "CCCCCCCCCCCCCCCCCCCC {}\n",
            .wanted =
            \\function f({
            \\    a,
            \\}: {
            \\    b: c;
            \\}): CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC {}
            \\
            ,
        },
        .{
            .source = "const f = ({ a }: { b: c }): CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC" ++
                "CCCCCCCCCCCCCCCCC => {};\n",
            .wanted =
            \\const f = ({
            \\    a,
            \\}: {
            \\    b: c;
            \\}): CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC => {};
            \\
            ,
        },
        .{
            .source = "const f = ({ a }: { b: c }): CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC" ++
                "CCCCCCCCCCCCCCCCCC => {};\n",
            .wanted =
            \\const f = ({
            \\    a,
            \\}: {
            \\    b: c;
            \\}): CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC => {};
            \\
            ,
        },
        .{
            .source = "const f = ({ a }: { b: c }): CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC" ++
                "CCCCCCCCCCCCCCCCCCC => {};\n",
            .wanted =
            \\const f = ({
            \\    a,
            \\}: {
            \\    b: c;
            \\}): CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC => {};
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an object in a returned type argument parts by width" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { fffffffff({ a }: { bbb: c }): Promise<{ sessionId: string; " ++
                "inheritedTurnId: string | undefined }> { a; } }\n",
            .wanted =
            \\class A {
            \\    fffffffff({
            \\        a,
            \\    }: {
            \\        bbb: c;
            \\    }): Promise<{ sessionId: string; inheritedTurnId: string | undefined }> {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { fffffffff(aaaa: { bbb: c }): Promise<[sessionId, " ++
                "inheritedTurnId, aaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbb]> { a; } }\n",
            .wanted =
            \\class A {
            \\    fffffffff(aaaa: {
            \\        bbb: c;
            \\    }): Promise<
            \\        [sessionId, inheritedTurnId, aaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbb]
            \\    > {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { f(fork: { readonly source: URI; }): Promise<{ sessionId: " ++
                "string; inheritedTurnId: string | undefined } | undefined> { a; } }\n",
            .wanted =
            \\class A {
            \\    f(fork: {
            \\        readonly source: URI;
            \\    }): Promise<
            \\        { sessionId: string; inheritedTurnId: string | undefined } | undefined
            \\    > {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { fffffffff(aaaa: { bbb: c }): " ++
                "Promise<Aaaaaaaaaaaaaaaaaaaaaaaaaaaaa, { sessionId: string; " ++
                "inheritedTurnId: string }> { a; } }\n",
            .wanted =
            \\class A {
            \\    fffffffff(aaaa: {
            \\        bbb: c;
            \\    }): Promise<
            \\        Aaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\        { sessionId: string; inheritedTurnId: string }
            \\    > {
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

test "a returned type with more arguments parts behind a sole parameter" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f({ aaaa }): Promise<Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "{ aaaaaaaaa: b; ccccccccccccccc: d }> { a; }\n",
            .wanted =
            \\function f({
            \\    aaaa,
            \\}): Promise<
            \\    Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    { aaaaaaaaa: b; ccccccccccccccc: d }
            \\> {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "function f({ aaaa }): Promise<{ aaaaaaaaa: b; ccccccccccccccc: d }, " ++
                "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa> { a; }\n",
            .wanted =
            \\function f({
            \\    aaaa,
            \\}): Promise<
            \\    { aaaaaaaaa: b; ccccccccccccccc: d },
            \\    Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\> {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "function f({ aaaa }: B): Promise<Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa | { aaaaaaaaa: b; ccccccccccccccc: d }> { a; }\n",
            .wanted =
            \\function f({
            \\    aaaa,
            \\}: B): Promise<
            \\    Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | { aaaaaaaaa: b; ccccccccccccccc: d }
            \\> {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "function f(aaaa: { bbb: c }): Promise<Aaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa> { a; }\n",
            .wanted =
            \\function f(aaaa: {
            \\    bbb: c;
            \\}): Promise<
            \\    Aaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\> {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "class A { f(fork: { readonly source: URI; }): Promise<{ sessionId: " ++
                "string; inheritedTurnId: string | undefined } | undefinee> { a; } }\n",
            .wanted =
            \\class A {
            \\    f(fork: {
            \\        readonly source: URI;
            \\    }): Promise<
            \\        { sessionId: string; inheritedTurnId: string | undefined } | undefinee
            \\    > {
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

test "the last semicolon of a flat object type is not measured" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { findRelatedTestFiles(params: { files: string }): Promise<{ " ++
                "testFiles: string; errors: reporterTypesTestErroraaaaa; }> {} }\n",
            .wanted =
            \\class A {
            \\    findRelatedTestFiles(params: {
            \\        files: string;
            \\    }): Promise<{ testFiles: string; errors: reporterTypesTestErroraaaaa }> {}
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

test "a constructor parameter keeps the line break of its object type" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { constructor(private readonly data?: {\n" ++
                " position: number }) {} }\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        private readonly data?: {
            \\            position: number;
            \\        },
            \\    ) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { constructor(data: {\n" ++
                " position: number; end: number; toInsert: string }) {} }\n",
            .wanted =
            \\class A {
            \\    constructor(data: {
            \\        position: number;
            \\        end: number;
            \\        toInsert: string;
            \\    }) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { constructor(public data: {\n" ++
                " position: number; end: number; toInsert: string }) {} }\n",
            .wanted =
            \\class A {
            \\    constructor(
            \\        public data: {
            \\            position: number;
            \\            end: number;
            \\            toInsert: string;
            \\        },
            \\    ) {}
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

test "a setter keeps the line break of its object type" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { set f(data: {\n a: b }) {} }\n",
            .wanted =
            \\class A {
            \\    set f(data: {
            \\        a: b;
            \\    }) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { set f({ data }: {\n a: b }) {} }\n",
            .wanted =
            \\class A {
            \\    set f({
            \\        data,
            \\    }: {
            \\        a: b;
            \\    }) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { constructor(data: {\n a: b }) {} }\n",
            .wanted =
            \\class A {
            \\    constructor(data: {
            \\        a: b;
            \\    }) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { constructor(data?: {\n a: b }) {} }\n",
            .wanted =
            \\class A {
            \\    constructor(data?: {
            \\        a: b;
            \\    }) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { constructor({ data }: {\n a: b }) {} }\n",
            .wanted =
            \\class A {
            \\    constructor({
            \\        data,
            \\    }: {
            \\        a: b;
            \\    }) {}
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

test "a setter parts before a conditional type" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { set items(items: T extends Aaaaaaaaaaaaaaaaaaa ? " ++
                "bbbbbbbbbbbbbbbbbbbbbbbb : ccccccccccc) { a; } }\n",
            .wanted =
            \\class A {
            \\    set items(items: T extends Aaaaaaaaaaaaaaaaaaa
            \\        ? bbbbbbbbbbbbbbbbbbbbbbbb
            \\        : ccccccccccc) {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { set items(items: O extends { useSeparators: true } ? " ++
                "Array<T | IQuickPickSeparator> : Array<T>) { a; } }\n",
            .wanted =
            \\class A {
            \\    set items(items: O extends { useSeparators: true }
            \\        ? Array<T | IQuickPickSeparator>
            \\        : Array<T>) {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { set items(items: T extends " ++
                "Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? bbbbbbbbbbbbbbbbbbbbbbbb : " ++
                "cccccccccccccccccccc) { a; } }\n",
            .wanted =
            \\class A {
            \\    set items(items: T extends Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\        ? bbbbbbbbbbbbbbbbbbbbbbbb
            \\        : cccccccccccccccccccc) {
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

test "a union in parentheses of a type argument parts by width" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type AgentHostProxyConfigurationKey = keyof typeof " ++
                "agentHostProxyConfigSchema.definition & string;\n",
            .wanted =
            \\type AgentHostProxyConfigurationKey =
            \\    keyof typeof agentHostProxyConfigSchema.definition & string;
            \\
            ,
        },
        .{
            .source = "type X = { [K in A]: () => any; } & (T extends (...args: any[]) => " ++
                "any ? ParametersToFns<OverloadParameters<T>> : {});\n",
            .wanted =
            \\type X = { [K in A]: () => any } & (T extends (...args: any[]) => any
            \\    ? ParametersToFns<OverloadParameters<T>>
            \\    : {});
            \\
            ,
        },
        .{
            .source = "class D extends Component<\n" ++
                " { default: boolean } & (\n" ++
                "  | {\n" ++
                "    type: 'string';\n" ++
                "    str: string;\n" ++
                "  }\n" ++
                "  | {\n" ++
                "    type: 'number';\n" ++
                "  }\n" ++
                " )\n" ++
                "> { a = 1; }\n",
            .wanted =
            \\class D extends Component<
            \\    { default: boolean } & (
            \\        | {
            \\              type: "string";
            \\              str: string;
            \\          }
            \\        | {
            \\              type: "number";
            \\          }
            \\    )
            \\> {
            \\    a = 1;
            \\}
            \\
            ,
        },
        .{
            .source = "type A = {\n" ++
                " 1: [T[0]];\n" ++
                "}[T extends Readonly<[any]> ? 1 : T extends Readonly<[any, any]> ? 2 " ++
                ": T extends Readonly<[any, any, any]> ? 3 : \"fallback\"];\n",
            .wanted =
            \\type A = {
            \\    1: [T[0]];
            \\}[T extends Readonly<[any]>
            \\    ? 1
            \\    : T extends Readonly<[any, any]>
            \\      ? 2
            \\      : T extends Readonly<[any, any, any]>
            \\        ? 3
            \\        : "fallback"];
            \\
            ,
        },
        .{
            .source = "const booleanOptions: (keyof (GlobalOptions & OpenOptions & " ++
                "AttachOptions & { all?: boolean; g?: boolean }))[] = [\"all\", \"g\", " ++
                "\"help\", \"json\", \"raw\", \"version\"];\n",
            .wanted =
            \\const booleanOptions: (keyof (GlobalOptions &
            \\    OpenOptions &
            \\    AttachOptions & { all?: boolean; g?: boolean }))[] = [
            \\    "all",
            \\    "g",
            \\    "help",
            \\    "json",
            \\    "raw",
            \\    "version",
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

test "a nested conditional in an indexed type keeps its level" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "let a: B[T extends Readonly<[any]> ? " ++
                "1111111111111111111111111111111111 : " ++
                "2222222222222222222222222222222222];\n",
            .wanted =
            \\let a: B[T extends Readonly<[any]>
            \\    ? 1111111111111111111111111111111111
            \\    : 2222222222222222222222222222222222];
            \\
            ,
        },
        .{
            .source = "type X = { [K in A]: () => any; } & (T extends (...args: any[]) => " ++
                "any ? ParametersToFns<OverloadParameters<T>> : {});\n",
            .wanted =
            \\type X = { [K in A]: () => any } & (T extends (...args: any[]) => any
            \\    ? ParametersToFns<OverloadParameters<T>>
            \\    : {});
            \\
            ,
        },
        .{
            .source = "type A = {\n" ++
                " 1: [T[0]];\n" ++
                "}[T extends Readonly<[any]> ? 1 : T extends Readonly<[any, any]> ? 2 " ++
                ": T extends Readonly<[any, any, any]> ? 3 : \"fallback\"];\n",
            .wanted =
            \\type A = {
            \\    1: [T[0]];
            \\}[T extends Readonly<[any]>
            \\    ? 1
            \\    : T extends Readonly<[any, any]>
            \\      ? 2
            \\      : T extends Readonly<[any, any, any]>
            \\        ? 3
            \\        : "fallback"];
            \\
            ,
        },
        .{
            .source = "declare module \"a\" { export type C<D> = D extends " ++
                "SvelteComponent<infer Props> ? Props : D extends Component<infer " ++
                "Props, any> ? Props : neverrrrrrrrrrrrrrrrrrrr; }\n",
            .wanted =
            \\declare module "a" {
            \\    export type C<D> =
            \\        D extends SvelteComponent<infer Props>
            \\            ? Props
            \\            : D extends Component<infer Props, any>
            \\              ? Props
            \\              : neverrrrrrrrrrrrrrrrrrrr;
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

test "an import in a declared module parts like an import at the top" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type WorkerFixtureValue<R, Args extends {}> = Exclude<R, Function> | " ++
                "WorkerFixture<R, Argssss>;\n",
            .wanted =
            \\type WorkerFixtureValue<R, Args extends {}> =
            \\    | Exclude<R, Function>
            \\    | WorkerFixture<R, Argssss>;
            \\
            ,
        },
        .{
            .source = "declare module \"a\" { import { ArrayExpression, " ++
                "ArrowFunctionExpression, VariableDeclaration, VariableDeclarator } " ++
                "from \"estree\"; }\n",
            .wanted =
            \\declare module "a" {
            \\    import {
            \\        ArrayExpression,
            \\        ArrowFunctionExpression,
            \\        VariableDeclaration,
            \\        VariableDeclarator,
            \\    } from "estree";
            \\}
            \\
            ,
        },
        .{
            .source = "declare module \"a\" { import type { ArrayExpression, " ++
                "ArrowFunctionExpression, VariableDeclaration, VariableDeclarator } " ++
                "from \"estree\"; }\n",
            .wanted =
            \\declare module "a" {
            \\    import type {
            \\        ArrayExpression,
            \\        ArrowFunctionExpression,
            \\        VariableDeclaration,
            \\        VariableDeclarator,
            \\    } from "estree";
            \\}
            \\
            ,
        },
        .{
            .source = "declare module \"a\" { export type { ArrayExpression, " ++
                "ArrowFunctionExpression, VariableDeclaration, VariableDeclarator } " ++
                "from \"estree\"; }\n",
            .wanted =
            \\declare module "a" {
            \\    export type {
            \\        ArrayExpression,
            \\        ArrowFunctionExpression,
            \\        VariableDeclaration,
            \\        VariableDeclarator,
            \\    } from "estree";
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

test "a union behind type parameters that hold an object parts by width" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type WorkerFixtureValue<R, Args extends {}> = Exclude<R, " ++
                "Functionssssssssssssssssss> | WorkerFixture;\n",
            .wanted =
            \\type WorkerFixtureValue<R, Args extends {}> =
            \\    | Exclude<R, Functionssssssssssssssssss>
            \\    | WorkerFixture;
            \\
            ,
        },
        .{
            .source = "type WorkerFixtureValue<R, Args extends B> = Exclude<R, Functions> | " ++
                "WorkerFixturesssssss<R, Argssss>;\n",
            .wanted =
            \\type WorkerFixtureValue<R, Args extends B> =
            \\    | Exclude<R, Functions>
            \\    | WorkerFixturesssssss<R, Argssss>;
            \\
            ,
        },
        .{
            .source = "type WorkerFixtureValue<R, Args = {}> = Exclude<R, Function> | " ++
                "WorkerFixtureeeeeeeeeeeeee<R, Argssss>;\n",
            .wanted =
            \\type WorkerFixtureValue<R, Args = {}> =
            \\    | Exclude<R, Function>
            \\    | WorkerFixtureeeeeeeeeeeeee<R, Argssss>;
            \\
            ,
        },
        .{
            .source = "type WorkerFixtureValue<R, Args extends { a: b }> = Exclude<R, " ++
                "Function> | WorkerFixtureeeeeeeeeeeeee<R, Argssss>;\n",
            .wanted =
            \\type WorkerFixtureValue<R, Args extends { a: b }> =
            \\    | Exclude<R, Function>
            \\    | WorkerFixtureeeeeeeeeeeeee<R, Argssss>;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an intersection in an alias ignores the line breaks of the source" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export type PartiallyMockedFunction<T extends Procedure | " ++
                "Constructable> = PartialMock<T>\n" ++
                "  & MockedObject<T>;\n",
            .wanted =
            \\export type PartiallyMockedFunction<T extends Procedure | Constructable> =
            \\    PartialMock<T> & MockedObject<T>;
            \\
            ,
        },
        .{
            .source = "type T<A = {}> = Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
                "& Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb & C;\n",
            .wanted =
            \\type T<A = {}> = Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &
            \\    Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb &
            \\    C;
            \\
            ,
        },
        .{
            .source = "interface T<A> extends C<{}>, D<{ a: b }> { reporter?: " ++
                "Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa<A> | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb<C>; }\n",
            .wanted =
            \\interface T<A> extends C<{}>, D<{ a: b }> {
            \\    reporter?:
            \\        | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa<A>
            \\        | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb<C>;
            \\}
            \\
            ,
        },
        .{
            .source = "type A = { [K in keyof B as Exclude<K, 'aaaaaaaaaaaaaaaaa' | " ++
                "'bbbbbbbbbbbbbbbbbbbbb' | 'ccccccccccccccccccccccc' | " ++
                "'getPropertyPriority'>]?: string | number | null | undefined };\n",
            .wanted =
            \\type A = {
            \\    [K in keyof B as Exclude<
            \\        K,
            \\        | "aaaaaaaaaaaaaaaaa"
            \\        | "bbbbbbbbbbbbbbbbbbbbb"
            \\        | "ccccccccccccccccccccccc"
            \\        | "getPropertyPriority"
            \\    >]?: string | number | null | undefined;
            \\};
            \\
            ,
        },
        .{
            .source = "export type AccessibleImgHTMLAttributes<T extends EventTarget = " ++
                "HTMLImageElement> = Omit<PartialImgHTMLAttributes<T>, 'role' | " ++
                "'aria-label' | 'aria-labelledby' | 'title'> & ImgAriaRoles;\n",
            .wanted =
            \\export type AccessibleImgHTMLAttributes<T extends EventTarget = HTMLImageElement> =
            \\    Omit<
            \\        PartialImgHTMLAttributes<T>,
            \\        "role" | "aria-label" | "aria-labelledby" | "title"
            \\    > &
            \\        ImgAriaRoles;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the members of an intersection behind a broken assignment are indented twice" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "export type PartiallyMockedFunctionnnnnnnnnnnnnnnnnnnnn = " ++
                "PartialMockkkkkkkkkkkkkkk.AAAAAAAAAAAAAAAAAAAAAA & " ++
                "MockedObjectttttttttttttttttttttt;\n",
            .wanted =
            \\export type PartiallyMockedFunctionnnnnnnnnnnnnnnnnnnnn =
            \\    PartialMockkkkkkkkkkkkkkk.AAAAAAAAAAAAAAAAAAAAAA &
            \\        MockedObjectttttttttttttttttttttt;
            \\
            ,
        },
        .{
            .source = "export type PartiallyMockedFunctionnnnnnnnnnnnnnnnnnnnn = " ++
                "PartialMockkkkkkkkkkkkkkkAAAAAAAAAAAAAAAAAAAAAAA & " ++
                "MockedObjectttttttttttttttttttttt;\n",
            .wanted =
            \\export type PartiallyMockedFunctionnnnnnnnnnnnnnnnnnnnn =
            \\    PartialMockkkkkkkkkkkkkkkAAAAAAAAAAAAAAAAAAAAAAA &
            \\        MockedObjectttttttttttttttttttttt;
            \\
            ,
        },
        .{
            .source = "export type PartiallyMockedFunctionnnnnnnnnnnnnnn = " ++
                "PartialMockkkkkkkkkkkk<Taaaaaaaaaaaaaaaaa> & " ++
                "MockedObject<Ttttttttttttttt> & Cccccccccccccccccccccccc;\n",
            .wanted =
            \\export type PartiallyMockedFunctionnnnnnnnnnnnnnn =
            \\    PartialMockkkkkkkkkkkk<Taaaaaaaaaaaaaaaaa> &
            \\        MockedObject<Ttttttttttttttt> &
            \\        Cccccccccccccccccccccccc;
            \\
            ,
        },
        .{
            .source = "export type PartiallyMockedFunctionnnnnnnnnnnnnnnnnnnnn = " ++
                "PartialMockkkkkkkkkkkkkkkAAAAAAAAAAAAAAAAAAAAAAA & " ++
                "MockedObjectttttttttttttttttttttt & Ddddddddddddddddddd;\n",
            .wanted =
            \\export type PartiallyMockedFunctionnnnnnnnnnnnnnnnnnnnn =
            \\    PartialMockkkkkkkkkkkkkkkAAAAAAAAAAAAAAAAAAAAAAA &
            \\        MockedObjectttttttttttttttttttttt &
            \\        Ddddddddddddddddddd;
            \\
            ,
        },
        .{
            .source = "export type PartiallyMockedFunctionnnnnnnnnnnnnnnnnnnnn = " ++
                "PartialMockkkkkkkkkkkkkkkAAAAAAAAAAAAAAAAAAAAAAA & A & { a: " ++
                "MockedObjectttttttttttttttttttttt; b: C; d: E };\n",
            .wanted =
            \\export type PartiallyMockedFunctionnnnnnnnnnnnnnnnnnnnn =
            \\    PartialMockkkkkkkkkkkkkkkAAAAAAAAAAAAAAAAAAAAAAA &
            \\        A & { a: MockedObjectttttttttttttttttttttt; b: C; d: E };
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a returned tuple ignores the line breaks of the source" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f(plugins: string): Promise<[\n  Hook,\n  Hook,\n]> {}\n",
            .wanted =
            \\function f(plugins: string): Promise<[Hook, Hook]> {}
            \\
            ,
        },
        .{
            .source = "class A { a: [\n  a, b\n  ]; b(c: [\n  a, b\n  ]): [\n  a, b\n  ] {} }\n",
            .wanted =
            \\class A {
            \\    a: [a, b];
            \\    b(c: [a, b]): [a, b] {}
            \\}
            \\
            ,
        },
        .{
            .source = "type AgentHostProxyConfigurationKey = keyof typeof " ++
                "agentHostProxyConfigSchema.definition & string;\n",
            .wanted =
            \\type AgentHostProxyConfigurationKey =
            \\    keyof typeof agentHostProxyConfigSchema.definition & string;
            \\
            ,
        },
        .{
            .source = "type AgentHostProxyConfigurationKeyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy" ++
                "yyyyyyyyy = keyof foooooooooo & string;\n",
            .wanted =
            \\type AgentHostProxyConfigurationKeyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy =
            \\    keyof foooooooooo & string;
            \\
            ,
        },
        .{
            .source = "type AgentHostProxyConfigurationKeyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy" ++
                "yyyyyyyyy = fooooooooo.foooooooooo & string;\n",
            .wanted =
            \\type AgentHostProxyConfigurationKeyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy =
            \\    fooooooooo.foooooooooo & string;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a union in an intersection of a heritage clause parts by width" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class D extends Component<{ foo: string } & (| {\n" ++
                " type: \"string\"; str: string; } | {\n" ++
                " type: \"number\"; num: number; })> {}\n",
            .wanted =
            \\class D extends Component<
            \\    { foo: string } & (
            \\        | {
            \\              type: "string";
            \\              str: string;
            \\          }
            \\        | {
            \\              type: "number";
            \\              num: number;
            \\          }
            \\    )
            \\> {}
            \\
            ,
        },
        .{
            .source = "class D extends Component<{\n" ++
                " foo: string } & (| {\n" ++
                " type: \"string\"; str: string; } | {\n" ++
                " type: \"number\"; num: number; })> {}\n",
            .wanted =
            \\class D extends Component<
            \\    {
            \\        foo: string;
            \\    } & (
            \\        | {
            \\              type: "string";
            \\              str: string;
            \\          }
            \\        | {
            \\              type: "number";
            \\              num: number;
            \\          }
            \\    )
            \\> {}
            \\
            ,
        },
        .{
            .source = "class D extends Component<{ foo: string } & (| { type: \"string\"; str: " ++
                "string; } | { type: \"number\"; numbbbbbbbbbbbbbbbbbbbbbbbbbbb: number; " ++
                "})> {}\n",
            .wanted =
            \\class D extends Component<
            \\    { foo: string } & (
            \\        | { type: "string"; str: string }
            \\        | { type: "number"; numbbbbbbbbbbbbbbbbbbbbbbbbbbb: number }
            \\    )
            \\> {}
            \\
            ,
        },
        .{
            .source = "const booleanOptions: (keyof (GlobalOptions & OpenOptions & " ++
                "AttachOptions & { all?: boolean, g?: boolean }))[] = ['all', 'g', " ++
                "'help', 'json', 'raw', 'version'];\n",
            .wanted =
            \\const booleanOptions: (keyof (GlobalOptions &
            \\    OpenOptions &
            \\    AttachOptions & { all?: boolean; g?: boolean }))[] = [
            \\    "all",
            \\    "g",
            \\    "help",
            \\    "json",
            \\    "raw",
            \\    "version",
            \\];
            \\
            ,
        },
        .{
            .source = "let a: { compilerOptions?: (CompilerOptions & BootstrapOptions & { " ++
                "applicationProviders?: Array<Provider | EnvironmentProviders>; }) | " ++
                "Array<CompilerOptions>; };\n",
            .wanted =
            \\let a: {
            \\    compilerOptions?:
            \\        | (CompilerOptions &
            \\              BootstrapOptions & {
            \\                  applicationProviders?: Array<Provider | EnvironmentProviders>;
            \\              })
            \\        | Array<CompilerOptions>;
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

test "a chain ends its first line at the call when the body is a cast" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "{{{ createClientStub = vi.spyOn(client, " ++
                "'createClient').mockImplementation(() => ({\n" ++
                " addListener: () => ({}), removeListener: () => ({}), on: () => ({}) " ++
                "}) as any); }}}\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            createClientStub = vi.spyOn(client, "createClient").mockImplementation(
            \\                () =>
            \\                    ({
            \\                        addListener: () => ({}),
            \\                        removeListener: () => ({}),
            \\                        on: () => ({}),
            \\                    }) as any,
            \\            );
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{{ createClientStub = vi.spyOn(client, " ++
                "'createClient').mockImplementation(() => [{\n" ++
                " addListener: () => ({}), removeListener: () => ({}), on: () => ({}) " ++
                "}] as any); }}}\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            createClientStub = vi.spyOn(client, "createClient").mockImplementation(
            \\                () =>
            \\                    [
            \\                        {
            \\                            addListener: () => ({}),
            \\                            removeListener: () => ({}),
            \\                            on: () => ({}),
            \\                        },
            \\                    ] as any,
            \\            );
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{{ const createClientStub = vi.spyOn(client, " ++
                "'createClie').mockImplementation(() => ({\n" ++
                " addListener: () => ({}), removeListener: () => ({}), on: () => ({}) " ++
                "}) as any); }}}\n",
            .wanted = "{\n" ++
                "    {\n" ++
                "        {\n" ++
                "            const createClientStub = vi.spyOn(client, " ++
                "\"createClie\").mockImplementation(\n" ++
                "                () =>\n" ++
                "                    ({\n" ++
                "                        addListener: () => ({}),\n" ++
                "                        removeListener: () => ({}),\n" ++
                "                        on: () => ({}),\n" ++
                "                    }) as any,\n" ++
                "            );\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "{{{ createClientStub = vi.spyOn(client, " ++
                "'createClient').mockImplementation(() => ({\n" ++
                " addListener: () => ({}), removeListener: () => ({}), on: () => ({}) " ++
                "}) as Aaaaaaaaaaaaaaaaaaaa); }}}\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            createClientStub = vi.spyOn(client, "createClient").mockImplementation(
            \\                () =>
            \\                    ({
            \\                        addListener: () => ({}),
            \\                        removeListener: () => ({}),
            \\                        on: () => ({}),
            \\                    }) as Aaaaaaaaaaaaaaaaaaaa,
            \\            );
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class TestDomSanitizer {\n" ++
                "  bypassSecurityTrustHtml = jasmine.createSpy('bypassSecurityTrust" ++
                "Html').and.callFake((html: string) => ({\n" ++
                " changingThisBreaksApplicationSecurity: html, getTypeName: () => " ++
                "'HTML', }) as TestSafeHtml);\n" ++
                "}\n",
            .wanted = "class TestDomSanitizer {\n" ++
                "    bypassSecurityTrustHtml = jasmine.createSpy(\"bypassSecurityTru" ++
                "stHtml\").and.callFake(\n" ++
                "        (html: string) =>\n" ++
                "            ({\n" ++
                "                changingThisBreaksApplicationSecurity: html,\n" ++
                "                getTypeName: () => \"HTML\",\n" ++
                "            }) as TestSafeHtml,\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a chain ends its first line at the call when the body cannot be hugged" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "{{{ createClientStubbbbbb = vi.spyOn(client, " ++
                "'createClie').mockImplementation(() => a || {\n" ++
                " addListener: () => ({}), removeListener: () => ({}), on: () => ({}) " ++
                "}); }}}\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            createClientStubbbbbb = vi.spyOn(client, "createClie").mockImplementation(
            \\                () =>
            \\                    a || {
            \\                        addListener: () => ({}),
            \\                        removeListener: () => ({}),
            \\                        on: () => ({}),
            \\                    },
            \\            );
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{{ const createClientStub = vi.spyOn(client, " ++
                "'createClie').mockImplementation(() => a || {\n" ++
                " addListener: () => ({}), removeListener: () => ({}), on: () => ({}) " ++
                "}); }}}\n",
            .wanted = "{\n" ++
                "    {\n" ++
                "        {\n" ++
                "            const createClientStub = vi.spyOn(client, " ++
                "\"createClie\").mockImplementation(\n" ++
                "                () =>\n" ++
                "                    a || {\n" ++
                "                        addListener: () => ({}),\n" ++
                "                        removeListener: () => ({}),\n" ++
                "                        on: () => ({}),\n" ++
                "                    },\n" ++
                "            );\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "{{{ const createClientStub = vi.spyOn(client, " ++
                "'createClie').mockImplementation(() => a.b({\n" ++
                " addListener: () => ({}), removeListener: () => ({}), on: () => ({}) " ++
                "}).c); }}}\n",
            .wanted = "{\n" ++
                "    {\n" ++
                "        {\n" ++
                "            const createClientStub = vi.spyOn(client, " ++
                "\"createClie\").mockImplementation(\n" ++
                "                () =>\n" ++
                "                    a.b({\n" ++
                "                        addListener: () => ({}),\n" ++
                "                        removeListener: () => ({}),\n" ++
                "                        on: () => ({}),\n" ++
                "                    }).c,\n" ++
                "            );\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "{{{ const createClientStub = vi.spyOn(client, " ++
                "'createClie').mockImplementation(() => new f({\n" ++
                " addListener: () => ({}), removeListener: () => ({}), on: () => ({}) " ++
                "})); }}}\n",
            .wanted = "{\n" ++
                "    {\n" ++
                "        {\n" ++
                "            const createClientStub = vi.spyOn(client, " ++
                "\"createClie\").mockImplementation(\n" ++
                "                () =>\n" ++
                "                    new f({\n" ++
                "                        addListener: () => ({}),\n" ++
                "                        removeListener: () => ({}),\n" ++
                "                        on: () => ({}),\n" ++
                "                    }),\n" ++
                "            );\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "{{{ const createClientStub = vi.spyOn(client, " ++
                "'createClie').mockImplementation(() => f({\n" ++
                " addListener: () => ({}), removeListener: () => ({}), on: () => ({}) " ++
                "}) as any); }}}\n",
            .wanted = "{\n" ++
                "    {\n" ++
                "        {\n" ++
                "            const createClientStub = vi.spyOn(client, " ++
                "\"createClie\").mockImplementation(\n" ++
                "                () =>\n" ++
                "                    f({\n" ++
                "                        addListener: () => ({}),\n" ++
                "                        removeListener: () => ({}),\n" ++
                "                        on: () => ({}),\n" ++
                "                    }) as any,\n" ++
                "            );\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a chain with a short cast body stays on its first line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "{{{ const createClientStub = vi.spyOn(cl, " ++
                "'cliessss').mockImplementation(() => ({\n" ++
                " a: 1 }) as any); }}}\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            const createClientStub = vi.spyOn(cl, "cliessss").mockImplementation(
            \\                () =>
            \\                    ({
            \\                        a: 1,
            \\                    }) as any,
            \\            );
            \\        }
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{{{ const createClientStub = vi.spyOn(cl, " ++
                "'clientssss').mockImplementation(() => ({\n" ++
                " a: 1 }) as any); }}}\n",
            .wanted =
            \\{
            \\    {
            \\        {
            \\            const createClientStub = vi.spyOn(cl, "clientssss").mockImplementation(
            \\                () =>
            \\                    ({
            \\                        a: 1,
            \\                    }) as any,
            \\            );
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

test "an intersection in parentheses parts before its object" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A = keyof (Aaaaaaaaa & {\n" ++
                " a: b }) | (D & {\n" ++
                " b: c }) | (D & E & {\n" ++
                " b: c });\n",
            .wanted =
            \\type A =
            \\    | keyof (Aaaaaaaaa & {
            \\          a: b;
            \\      })
            \\    | (D & {
            \\          b: c;
            \\      })
            \\    | (D &
            \\          E & {
            \\              b: c;
            \\          });
            \\
            ,
        },
        .{
            .source = "let a: (Aaaaaaaaa & Bbbbbbbb & { appl: Array<Provider | " ++
                "EnvironmentProviders>; bbbbbbbbbbbbbbbbbbbbb: c }) | null;\n",
            .wanted =
            \\let a:
            \\    | (Aaaaaaaaa &
            \\          Bbbbbbbb & {
            \\              appl: Array<Provider | EnvironmentProviders>;
            \\              bbbbbbbbbbbbbbbbbbbbb: c;
            \\          })
            \\    | null;
            \\
            ,
        },
        .{
            .source = "let a: (keyof (Aaaaaaaaa & Bbbbbbbb & { appl: Array<Provider | " ++
                "EnvironmentProviders>; }))[] = [b, c, dddddddddddddd];\n",
            .wanted =
            \\let a: (keyof (Aaaaaaaaa &
            \\    Bbbbbbbb & { appl: Array<Provider | EnvironmentProviders> }))[] = [
            \\    b,
            \\    c,
            \\    dddddddddddddd,
            \\];
            \\
            ,
        },
        .{
            .source = "let a: C | (Aaaaaaaaa & Bbbbbbbb & { applicationProviders?: " ++
                "Array<Provider | EnvironmentProviders>; aaaaaaaaaa: b; });\n",
            .wanted =
            \\let a:
            \\    | C
            \\    | (Aaaaaaaaa &
            \\          Bbbbbbbb & {
            \\              applicationProviders?: Array<Provider | EnvironmentProviders>;
            \\              aaaaaaaaaa: b;
            \\          });
            \\
            ,
        },
        .{
            .source = "let a: keyof (Aaaaaaaaa & Bbbbbbbb & { applicationProviders?: " ++
                "Array<Provider | EnvironmentProviders>; aaaaaaaaaa: b; });\n",
            .wanted =
            \\let a: keyof (Aaaaaaaaa &
            \\    Bbbbbbbb & {
            \\        applicationProviders?: Array<Provider | EnvironmentProviders>;
            \\        aaaaaaaaaa: b;
            \\    });
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a body behind a returned import type keeps its level" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const a = (file: string, options: " ++
                "AaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaIPtyForkOptions | " ++
                "BbbbbbbbbbbbbbbbbbbIWindowsPtyForkOptions): " ++
                "Promise<import('node-pty').IPty> => { b(); }\n",
            .wanted =
            \\const a = (
            \\    file: string,
            \\    options:
            \\        | AaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaIPtyForkOptions
            \\        | BbbbbbbbbbbbbbbbbbbIWindowsPtyForkOptions,
            \\): Promise<import("node-pty").IPty> => {
            \\    b();
            \\};
            \\
            ,
        },
        .{
            .source = "function _spawnPty(file: string, options: " ++
                "AaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaIPtyForkOptions | " ++
                "BbbbbbbbbbbbbbbbbbbIWindowsPtyForkOptions): " ++
                "Promise<import('node-pty').IPty> { b(); }\n",
            .wanted =
            \\function _spawnPty(
            \\    file: string,
            \\    options:
            \\        | AaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaIPtyForkOptions
            \\        | BbbbbbbbbbbbbbbbbbbIWindowsPtyForkOptions,
            \\): Promise<import("node-pty").IPty> {
            \\    b();
            \\}
            \\
            ,
        },
        .{
            .source = "class A { protected async _spawnPty(file: string, options: " ++
                "AaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaIPtyForkOptions | " ++
                "BbbbbbbbbbbbbbbbbbbIWindowsPtyForkOptions): Promise<() => {}> { b(); } }\n",
            .wanted =
            \\class A {
            \\    protected async _spawnPty(
            \\        file: string,
            \\        options:
            \\            | AaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaIPtyForkOptions
            \\            | BbbbbbbbbbbbbbbbbbbIWindowsPtyForkOptions,
            \\    ): Promise<() => {}> {
            \\        b();
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { protected async _spawnPty(file: string, options: " ++
                "AaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaIPtyForkOptions | " ++
                "BbbbbbbbbbbbbbbbbbbIWindowsPtyForkOptions): import('node-pty').IPty { " ++
                "b(); } }\n",
            .wanted =
            \\class A {
            \\    protected async _spawnPty(
            \\        file: string,
            \\        options:
            \\            | AaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaIPtyForkOptions
            \\            | BbbbbbbbbbbbbbbbbbbIWindowsPtyForkOptions,
            \\    ): import("node-pty").IPty {
            \\        b();
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { protected async _spawnPty(file: string, options: " ++
                "AaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaIPtyForkOptions | " ++
                "BbbbbbbbbbbbbbbbbbbIWindowsPtyForkOptions): " ++
                "Promise<import('node-pty').IPty> { b(); } }\n",
            .wanted =
            \\class A {
            \\    protected async _spawnPty(
            \\        file: string,
            \\        options:
            \\            | AaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaIPtyForkOptions
            \\            | BbbbbbbbbbbbbbbbbbbIWindowsPtyForkOptions,
            \\    ): Promise<import("node-pty").IPty> {
            \\        b();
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

test "an expanded object in parentheses parts the union around it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A = D | (Aaaaaaaaa & {\n a: b });\n",
            .wanted =
            \\type A =
            \\    | D
            \\    | (Aaaaaaaaa & {
            \\          a: b;
            \\      });
            \\
            ,
        },
        .{
            .source = "type A = D | (Aaaaaaaaa & E & {\n a: b });\n",
            .wanted =
            \\type A =
            \\    | D
            \\    | (Aaaaaaaaa &
            \\          E & {
            \\              a: b;
            \\          });
            \\
            ,
        },
        .{
            .source = "type A = keyof (Aaaaaaaaa & {\n a: b }) | D;\n",
            .wanted =
            \\type A =
            \\    | keyof (Aaaaaaaaa & {
            \\          a: b;
            \\      })
            \\    | D;
            \\
            ,
        },
        .{
            .source = "function f(a: (Aaaaaaaaa & E & {\n a: b }) | D) {}\n",
            .wanted =
            \\function f(
            \\    a:
            \\        | (Aaaaaaaaa &
            \\              E & {
            \\                  a: b;
            \\              })
            \\        | D,
            \\) {}
            \\
            ,
        },
        .{
            .source = "type A = (Aaaaaaaaa & {\n a: b }) | (D & {\n b: c });\n",
            .wanted =
            \\type A =
            \\    | (Aaaaaaaaa & {
            \\          a: b;
            \\      })
            \\    | (D & {
            \\          b: c;
            \\      });
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an arrow in a type parameter default does not start a chain of arrows" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class D extends Component<{ foo: string } & ({\n" ++
                " type: \"string\"; str: string; } | {\n" ++
                " type: \"number\"; num: number; })> {}\n",
            .wanted =
            \\class D extends Component<
            \\    { foo: string } & (
            \\        | {
            \\              type: "string";
            \\              str: string;
            \\          }
            \\        | {
            \\              type: "number";
            \\              num: number;
            \\          }
            \\    )
            \\> {}
            \\
            ,
        },
        .{
            .source = "class D extends Component<{ foo: string } & ({ type: \"string\"; str: " ++
                "string; } | { type: \"number\"; numbbbbbbbbbbbbbbbbbbbbbbbbbbb: number; " ++
                "})> {}\n",
            .wanted =
            \\class D extends Component<
            \\    { foo: string } & (
            \\        | { type: "string"; str: string }
            \\        | { type: "number"; numbbbbbbbbbbbbbbbbbbbbbbbbbbb: number }
            \\    )
            \\> {}
            \\
            ,
        },
        .{
            .source = "const createHook = <T extends Function = () => any>(lifecycle: " ++
                "LifecycleHooks) => (hook: T, target: ComponentInternalInstance | null " ++
                "= currentInstance): void => { a; };\n",
            .wanted =
            \\const createHook =
            \\    <T extends Function = () => any>(lifecycle: LifecycleHooks) =>
            \\    (hook: T, target: ComponentInternalInstance | null = currentInstance): void => {
            \\        a;
            \\    };
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a conditional in the parentheses of a return type is measured alone" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f(a: b): (Eager extends true ? true : false) extends true ? " ++
                "Record<string, Aaaaaaaaaaaaaaaaaaaaaa> : Record<string, () => " ++
                "Promise<Aaaaaaaaaaaaaa>> {}\n",
            .wanted =
            \\function f(
            \\    a: b,
            \\): (Eager extends true ? true : false) extends true
            \\    ? Record<string, Aaaaaaaaaaaaaaaaaaaaaa>
            \\    : Record<string, () => Promise<Aaaaaaaaaaaaaa>> {}
            \\
            ,
        },
        .{
            .source = "interface A { <Eager>(a: b): (Eager extends true ? true : false) " ++
                "extends true ? Record<string, Aaaaaaaaaaaaaaaaaaaaaa> : " ++
                "Record<string, () => Promise<Aaaaaaaaaaaaaa>>; }\n",
            .wanted =
            \\interface A {
            \\    <Eager>(
            \\        a: b,
            \\    ): (Eager extends true ? true : false) extends true
            \\        ? Record<string, Aaaaaaaaaaaaaaaaaaaaaa>
            \\        : Record<string, () => Promise<Aaaaaaaaaaaaaa>>;
            \\}
            \\
            ,
        },
        .{
            .source = "function f(a: b): (Eager extends trueeeeeeeeeeeeeeeeeeeeeeeeeeeee ? " ++
                "true : falseeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee) extends true ? " ++
                "Record<string, Aaaaaaaaaaaaaaaaaaaaaa> : Record<string, () => " ++
                "Promise<Aaaaaaaaaaaaaa>> {}\n",
            .wanted =
            \\function f(
            \\    a: b,
            \\): (
            \\    Eager extends trueeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\        ? true
            \\        : falseeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\) extends true
            \\    ? Record<string, Aaaaaaaaaaaaaaaaaaaaaa>
            \\    : Record<string, () => Promise<Aaaaaaaaaaaaaa>> {}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an alias in a block does not change the statements behind it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "f(async () => {\n" ++
                "    type O = A;\n" ++
                "    const setHandler = chrome.devtools.panels.setOpenResourceHandler " ++
                "as OpenResourceHandlerrrrrr;\n" ++
                "});\n",
            .wanted =
            \\f(async () => {
            \\    type O = A;
            \\    const setHandler = chrome.devtools.panels
            \\        .setOpenResourceHandler as OpenResourceHandlerrrrrr;
            \\});
            \\
            ,
        },
        .{
            .source = "f(async () => {\n" ++
                "    type O = A<B>;\n" ++
                "    const setHandler = chrome.devtools.panels.setOpenResourceHandler " ++
                "as OpenResourceHandlerrrrrr;\n" ++
                "});\n",
            .wanted =
            \\f(async () => {
            \\    type O = A<B>;
            \\    const setHandler = chrome.devtools.panels
            \\        .setOpenResourceHandler as OpenResourceHandlerrrrrr;
            \\});
            \\
            ,
        },
        .{
            .source = "f(async () => {\n" ++
                "    type O = { a: b };\n" ++
                "    const setHandler = chrome.devtools.panels.setOpenResourceHandler " ++
                "as OpenResourceHandlerrrrrr;\n" ++
                "});\n",
            .wanted =
            \\f(async () => {
            \\    type O = { a: b };
            \\    const setHandler = chrome.devtools.panels
            \\        .setOpenResourceHandler as OpenResourceHandlerrrrrr;
            \\});
            \\
            ,
        },
        .{
            .source = "f(async () => {\n" ++
                "    type O = typeof b._output;\n" ++
                "    const setHandler = chrome.devtools.panels.setOpenResourceHandler " ++
                "as OpenResourceHandlerrrrrr;\n" ++
                "});\n",
            .wanted =
            \\f(async () => {
            \\    type O = typeof b._output;
            \\    const setHandler = chrome.devtools.panels
            \\        .setOpenResourceHandler as OpenResourceHandlerrrrrr;
            \\});
            \\
            ,
        },
        .{
            .source = "f(async () => {\n" ++
                "    type O = typeof b._output;\n" ++
                "});\n" ++
                "const setHandler = chrome.devtools.panels.setOpenResourceHandlerrr" ++
                "rrrrr as OpenResourceHandlerrrrrr;\n",
            .wanted =
            \\f(async () => {
            \\    type O = typeof b._output;
            \\});
            \\const setHandler = chrome.devtools.panels
            \\    .setOpenResourceHandlerrrrrrrr as OpenResourceHandlerrrrrr;
            \\
            ,
        },
        .{
            .source = "f(async () => {\n" ++
                "    type O = (a: Dispatch) => AddTodoAction\n" ++
                "    const res = toSignal(src as Observable<Animal>, { " ++
                "initialValueeeeeeeeeeeeeeeeeeeeeeee: \"cow\" });\n" ++
                "});\n",
            .wanted =
            \\f(async () => {
            \\    type O = (a: Dispatch) => AddTodoAction;
            \\    const res = toSignal(src as Observable<Animal>, {
            \\        initialValueeeeeeeeeeeeeeeeeeeeeeee: "cow",
            \\    });
            \\});
            \\
            ,
        },
        .{
            .source = "f(async () => {\n" ++
                "    type O = typeof b._output;\n" ++
                "    return a;\n" ++
                "});\n" ++
                "const setHandler = chrome.devtools.panels.setOpenResourceHandlerrr" ++
                "rrrrr as OpenResourceHandlerrrrrr;\n",
            .wanted =
            \\f(async () => {
            \\    type O = typeof b._output;
            \\    return a;
            \\});
            \\const setHandler = chrome.devtools.panels
            \\    .setOpenResourceHandlerrrrrrrr as OpenResourceHandlerrrrrr;
            \\
            ,
        },
        .{
            .source = "f(async () => {\n" ++
                "    type O = (\n" ++
                "        a: (b: { url: string }) => void,\n" ++
                "        c?: string,\n" ++
                "    ) => void;\n" ++
                "    const setHandler = chrome.devtools.panels.setOpenResourceHandler " ++
                "as OpenResourceHandlerrrrrr;\n" ++
                "});\n",
            .wanted =
            \\f(async () => {
            \\    type O = (a: (b: { url: string }) => void, c?: string) => void;
            \\    const setHandler = chrome.devtools.panels
            \\        .setOpenResourceHandler as OpenResourceHandlerrrrrr;
            \\});
            \\
            ,
        },
        .{
            .source = "class A { b() {\n" ++
                "    type O = { a: b };\n" ++
                "    const setHandler = chrome.devtools.panels.setOpenResourceHandler " ++
                "as OpenResourceHandlerrrrrr;\n" ++
                "}\n" ++
                "c() {\n" ++
                "    const setHandler = chrome.devtools.panels.setOpenResourceHandler " ++
                "as OpenResourceHandlerrrrrr;\n" ++
                "}\n" ++
                "}\n",
            .wanted =
            \\class A {
            \\    b() {
            \\        type O = { a: b };
            \\        const setHandler = chrome.devtools.panels
            \\            .setOpenResourceHandler as OpenResourceHandlerrrrrr;
            \\    }
            \\    c() {
            \\        const setHandler = chrome.devtools.panels
            \\            .setOpenResourceHandler as OpenResourceHandlerrrrrr;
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

test "a pattern in front of other parameters is measured alone" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function getChatHistory({ sessionId, workspace }: { sessionId: " ++
                "string; workspace: IWorkspaceInfo }, token: CancellationToken) { a; }\n",
            .wanted =
            \\function getChatHistory(
            \\    { sessionId, workspace }: { sessionId: string; workspace: IWorkspaceInfo },
            \\    token: CancellationToken,
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "export interface IRenderValueOptions {\n" ++
                "    hover?: false | { commands: { id: string; args: unknown[] }[]; " ++
                "commandService: ICommandServiceeeeeeeeeeeeee };\n" ++
                "}\n",
            .wanted =
            \\export interface IRenderValueOptions {
            \\    hover?:
            \\        | false
            \\        | {
            \\              commands: { id: string; args: unknown[] }[];
            \\              commandService: ICommandServiceeeeeeeeeeeeee;
            \\          };
            \\}
            \\
            ,
        },
        .{
            .source = "export type Plugin<Options = any[], Paaaaaaaaaaaaaa extends unknown[] " ++
                "= Options extends unknown[] ? Options : [Options]> = " ++
                "FunctionPlugin<P> | ObjectPlugin<P>;\n",
            .wanted = "export type Plugin<\n" ++
                "    Options = any[],\n" ++
                "    Paaaaaaaaaaaaaa extends unknown[] = Options extends unknown[] ? " ++
                "Options : [Options],\n" ++
                "> = FunctionPlugin<P> | ObjectPlugin<P>;\n",
        },
        .{
            .source = "export interface IRenderValueOptions {\n" ++
                "    showChanged?: boolean;\n" ++
                "\thover?: false | {\n" ++
                "\t\tcommands: { id: string; args: unknown[] }[];\n" ++
                "\t\tcommandService: ICommandService;\n" ++
                "\t};\n" ++
                "}\n",
            .wanted =
            \\export interface IRenderValueOptions {
            \\    showChanged?: boolean;
            \\    hover?:
            \\        | false
            \\        | {
            \\              commands: { id: string; args: unknown[] }[];
            \\              commandService: ICommandService;
            \\          };
            \\}
            \\
            ,
        },
        .{
            .source = "function getChatHistory({ sessionId, workspace }: { sessionId: " ++
                "string; workspace: IWorkspaceInfo }, token: CancellationToken): " ++
                "Promise<(ChatRequestTurn2 | ChatResponseTurn2)[]> { a; }\n",
            .wanted =
            \\function getChatHistory(
            \\    { sessionId, workspace }: { sessionId: string; workspace: IWorkspaceInfo },
            \\    token: CancellationToken,
            \\): Promise<(ChatRequestTurn2 | ChatResponseTurn2)[]> {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "class A {\n" ++
                "    public async getChatHistory({ sessionId, workspace }: { " ++
                "sessionId: string; workspace: IWorkspaceInfo }, token: " ++
                "CancellationToken): Promise<(ChatRequestTurn2 | ChatResponseTurn2)[]> " ++
                "{ a; }\n" ++
                "}\n",
            .wanted =
            \\class A {
            \\    public async getChatHistory(
            \\        { sessionId, workspace }: { sessionId: string; workspace: IWorkspaceInfo },
            \\        token: CancellationToken,
            \\    ): Promise<(ChatRequestTurn2 | ChatResponseTurn2)[]> {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "export interface IRenderValueOptions {\n" ++
                "    showChanged?: boolean;\n" ++
                "    /** If set, a hover will be shown on the element. Requires a " ++
                "disposable store for usage. */\n" ++
                "\thover?: false | {\n" ++
                "\t\tcommands: { id: string; args: unknown[] }[];\n" ++
                "\t\tcommandService: ICommandService;\n" ++
                "\t};\n" ++
                "}\n",
            .wanted = "export interface IRenderValueOptions {\n" ++
                "    showChanged?: boolean;\n" ++
                "    /** If set, a hover will be shown on the element. Requires a " ++
                "disposable store for usage. */\n" ++
                "    hover?:\n" ++
                "        | false\n" ++
                "        | {\n" ++
                "              commands: { id: string; args: unknown[] }[];\n" ++
                "              commandService: ICommandService;\n" ++
                "          };\n" ++
                "}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a trailing comma does not change the first line of a chain" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f() {\n" ++
                "\treturn this._workspaceContextService.getWorkspace().folders.map(\n" ++
                "\t\t(folder) => ({\n" ++
                "\t\t\tid: `agentHostFolder.${folder.uri.toString()}`,\n" ++
                "\t\t\tlabel: folder.name,\n" ++
                "\t\t}) satisfies IActionWidgetDropdownAction);\n" ++
                "}\n",
            .wanted =
            \\function f() {
            \\    return this._workspaceContextService.getWorkspace().folders.map(
            \\        (folder) =>
            \\            ({
            \\                id: `agentHostFolder.${folder.uri.toString()}`,
            \\                label: folder.name,
            \\            }) satisfies IActionWidgetDropdownAction,
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() {\n" ++
                "\treturn this._workspaceContextService.getWorkspace().folders.map(\n" ++
                "        (folder) =>\n" ++
                "\t\t[{\n" ++
                "\t\t\tid: `agentHostFolder.${folder.uri.toString()}`,\n" ++
                "\t\t\tlabel: folder.name,\n" ++
                "\t\t}] as IActionWidgetDropdownAction);\n" ++
                "}\n",
            .wanted =
            \\function f() {
            \\    return this._workspaceContextService.getWorkspace().folders.map(
            \\        (folder) =>
            \\            [
            \\                {
            \\                    id: `agentHostFolder.${folder.uri.toString()}`,
            \\                    label: folder.name,
            \\                },
            \\            ] as IActionWidgetDropdownAction,
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() {\n" ++
                "\treturn this._workspaceContextService.getWorkspace().folders.map(\n" ++
                "        (folder) =>\n" ++
                "\t\t({\n" ++
                "\t\t\tid: `agentHostFolder.${folder.uri.toString()}`,\n" ++
                "\t\t\tlabel: folder.name,\n" ++
                "\t\t}) satisfies IActionWidgetDropdownAction);\n" ++
                "}\n",
            .wanted =
            \\function f() {
            \\    return this._workspaceContextService.getWorkspace().folders.map(
            \\        (folder) =>
            \\            ({
            \\                id: `agentHostFolder.${folder.uri.toString()}`,
            \\                label: folder.name,
            \\            }) satisfies IActionWidgetDropdownAction,
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() {\n" ++
                "\treturn this._workspaceContextService.getWorkspace().folders.map(\n" ++
                "        (folder) =>\n" ++
                "\t\t({ id: `agentHostFolder.${folder.uri.toString()}`, label: " ++
                "folder.nameeeeeeeeeeeeeeeeeeeeeeee }) as IActionWidgetDropdownAction);\n" ++
                "}\n",
            .wanted =
            \\function f() {
            \\    return this._workspaceContextService.getWorkspace().folders.map(
            \\        (folder) =>
            \\            ({
            \\                id: `agentHostFolder.${folder.uri.toString()}`,
            \\                label: folder.nameeeeeeeeeeeeeeeeeeeeeeee,
            \\            }) as IActionWidgetDropdownAction,
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "class TestDomSanitizer {\n" ++
                "  bypassSecurityTrustHtml = jasmine.createSpy('bypassSecurityTrust" ++
                "Html').and.callFake(\n" ++
                "      (html: string) =>\n" ++
                "        ({\n" ++
                "          changingThisBreaksApplicationSecurity: html,\n" ++
                "          getTypeName: () => 'HTML',\n" ++
                "        }) as TestSafeHtml,\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "class TestDomSanitizer {\n" ++
                "    bypassSecurityTrustHtml = jasmine.createSpy(\"bypassSecurityTru" ++
                "stHtml\").and.callFake(\n" ++
                "        (html: string) =>\n" ++
                "            ({\n" ++
                "                changingThisBreaksApplicationSecurity: html,\n" ++
                "                getTypeName: () => \"HTML\",\n" ++
                "            }) as TestSafeHtml,\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment in type parameters does not part the union behind them" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type Plugin<\n  // TODO\n  P\n> = FunctionPlugin<P>;\n",
            .wanted =
            \\type Plugin<
            \\    // TODO
            \\    P,
            \\> = FunctionPlugin<P>;
            \\
            ,
        },
        .{
            .source = "type Plugin<\n  // TODO\n  P\n> = P extends B ? FunctionPlugin<P> : E;\n",
            .wanted =
            \\type Plugin<
            \\    // TODO
            \\    P,
            \\> = P extends B ? FunctionPlugin<P> : E;
            \\
            ,
        },
        .{
            .source = "type Plugin<\n" ++
                "  /** TODO */\n" ++
                "  P extends B = C,\n" ++
                "> = FunctionPlugin<P> | ObjectPlugin<P>;\n",
            .wanted =
            \\type Plugin<
            \\    /** TODO */
            \\    P extends B = C,
            \\> = FunctionPlugin<P> | ObjectPlugin<P>;
            \\
            ,
        },
        .{
            .source = "type Plugin<\n" ++
                "  A = any[],\n" ++
                "  // TODO\n" ++
                "  P extends B = C,\n" ++
                "> = FunctionPlugin<P> | ObjectPlugin<P>;\n",
            .wanted =
            \\type Plugin<
            \\    A = any[],
            \\    // TODO
            \\    P extends B = C,
            \\> = FunctionPlugin<P> | ObjectPlugin<P>;
            \\
            ,
        },
        .{
            .source = "type Plugin<\n" ++
                "  Options = any[],\n" ++
                "  // TODO\n" ++
                "  P extends unknown[] = Options extends unknown[] ? Options : " ++
                "[Optionssssssssssssssss],\n" ++
                "> = FunctionPlugin<P> | ObjectPluginnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
                "nnnnnnnnnnnnnnnnnnnnnn<P>;\n",
            .wanted =
            \\type Plugin<
            \\    Options = any[],
            \\    // TODO
            \\    P extends unknown[] = Options extends unknown[]
            \\        ? Options
            \\        : [Optionssssssssssssssss],
            \\> =
            \\    | FunctionPlugin<P>
            \\    | ObjectPluginnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn<P>;
            \\
            ,
        },
        .{
            .source = "type Plugin<\n" ++
                "  Options = any[],\n" ++
                "  // TODO\n" ++
                "  P extends unknown[] = Options extends unknown[] ? Options : " ++
                "[Optionssssssssssssssss],\n" ++
                "> = FunctionPlugin<P> | ObjectPluginnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn" ++
                "nnnnnnnnnnnnnnnnnnnnnnnn<P>;\n",
            .wanted =
            \\type Plugin<
            \\    Options = any[],
            \\    // TODO
            \\    P extends unknown[] = Options extends unknown[]
            \\        ? Options
            \\        : [Optionssssssssssssssss],
            \\> =
            \\    | FunctionPlugin<P>
            \\    | ObjectPluginnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn<P>;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a pattern with a default is measured up to the value" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f({ a, b }: { a: boolean } = { a: false }) {}\n",
            .wanted =
            \\function f({ a, b }: { a: boolean } = { a: false }) {}
            \\
            ,
        },
        .{
            .source = "function f({ a, b }: { a: boolean } = {\n" ++
                "            a: false,\n" ++
                "        },\n" ++
                ") {}\n",
            .wanted =
            \\function f(
            \\    { a, b }: { a: boolean } = {
            \\        a: false,
            \\    },
            \\) {}
            \\
            ,
        },
        .{
            .source = "class A { async run({ a, bbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccc " ++
                "}: { a: boolean; } = { a: false }): Promise<any> {} }\n",
            .wanted =
            \\class A {
            \\    async run(
            \\        { a, bbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccc }: { a: boolean } = {
            \\            a: false,
            \\        },
            \\    ): Promise<any> {}
            \\}
            \\
            ,
        },
        .{
            .source = "function f(\n" ++
                "        { a, bbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccc }: { a: " ++
                "boolean } = {\n" ++
                "            a: false,\n" ++
                "        },\n" ++
                ") {}\n",
            .wanted =
            \\function f(
            \\    { a, bbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccc }: { a: boolean } = {
            \\        a: false,
            \\    },
            \\) {}
            \\
            ,
        },
        .{
            .source = "class A {\n" ++
                "    async run(\n" ++
                "        { a, bbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccc }: { a: " ++
                "boolean } = {\n" ++
                "            a: false,\n" ++
                "        },\n" ++
                "    ): Promise<any> {}\n" ++
                "}\n",
            .wanted =
            \\class A {
            \\    async run(
            \\        { a, bbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccc }: { a: boolean } = {
            \\            a: false,
            \\        },
            \\    ): Promise<any> {}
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

test "a returned object that the source parts puts its brace on its own line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A = { f(a: b): {\n a: X } };\n",
            .wanted =
            \\type A = {
            \\    f(a: b): {
            \\        a: X;
            \\    };
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { f(a: b): {\n a: X }[] };\n",
            .wanted =
            \\type A = {
            \\    f(a: b): {
            \\        a: X;
            \\    }[];
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { f(): {\n a: X;\n} | undefined };\n",
            .wanted =
            \\type A = {
            \\    f():
            \\        | {
            \\              a: X;
            \\          }
            \\        | undefined;
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { f(a: b): undefined | {\n a: X } };\n",
            .wanted =
            \\type A = {
            \\    f(a: b):
            \\        | undefined
            \\        | {
            \\              a: X;
            \\          };
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { f(a: b): {\n a: X;\n} | undefined };\n",
            .wanted =
            \\type A = {
            \\    f(a: b):
            \\        | {
            \\              a: X;
            \\          }
            \\        | undefined;
            \\};
            \\
            ,
        },
        .{
            .source = "type A = { f(a: b): Promise<{\n a: X } | undefined> };\n",
            .wanted =
            \\type A = {
            \\    f(a: b): Promise<
            \\        | {
            \\              a: X;
            \\          }
            \\        | undefined
            \\    >;
            \\};
            \\
            ,
        },
        .{
            .source = "type A = {\n" ++
                "    f(a: b):\n" ++
                "        | {\n" ++
                "              a: X;\n" ++
                "          }\n" ++
                "        | undefined;\n" ++
                "};\n",
            .wanted =
            \\type A = {
            \\    f(a: b):
            \\        | {
            \\              a: X;
            \\          }
            \\        | undefined;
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

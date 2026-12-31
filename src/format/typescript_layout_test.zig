const std = @import("std");
const expect_formatted = @import("typescript_test.zig").expect_formatted;
const expect_formatted_tsx = @import("typescript_test.zig").expect_formatted_tsx;

test "a member named like a cast word keeps its union after the colon" {
    const source = "interface L {\n" ++
        "\tas?:\n" ++
        "\t\t| 'fetch'\n" ++
        "\t\t| 'audio'\n" ++
        "\t\t| 'audioworklet'\n" ++
        "\t\t| 'document'\n" ++
        "\t\t| 'embed'\n" ++
        "\t\t| 'font'\n" ++
        "\t\t| 'frame'\n" ++
        "\t\t| 'iframe';\n" ++
        "\tsatisfies: 'fetch' | 'audio' | 'audioworklet' | 'document' | 'embed' | " ++
        "'font' | 'frame';\n" ++
        "}\n" ++
        "class C {\n" ++
        "\tas(value: string): string | number | boolean | undefined | null | symbol " ++
        "| bigint | object {\n" ++
        "\t\treturn value;\n" ++
        "\t}\n" ++
        "}\n";

    const wanted = "interface L {\n" ++
        "    as?:\n" ++
        "        | \"fetch\"\n" ++
        "        | \"audio\"\n" ++
        "        | \"audioworklet\"\n" ++
        "        | \"document\"\n" ++
        "        | \"embed\"\n" ++
        "        | \"font\"\n" ++
        "        | \"frame\"\n" ++
        "        | \"iframe\";\n" ++
        "    satisfies:\n" ++
        "        | \"fetch\"\n" ++
        "        | \"audio\"\n" ++
        "        | \"audioworklet\"\n" ++
        "        | \"document\"\n" ++
        "        | \"embed\"\n" ++
        "        | \"font\"\n" ++
        "        | \"frame\";\n" ++
        "}\n" ++
        "class C {\n" ++
        "    as(\n" ++
        "        value: string,\n" ++
        "    ): string | number | boolean | undefined | null | symbol | bigint | " ++
        "object {\n" ++
        "        return value;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a type assertion an export default holds takes parentheses" {
    const source_a = "export default <Environment>{\n" ++
        "\tname: 'x',\n" ++
        "\ttransformMode: 'web',\n" ++
        "};\n";

    const wanted_a = "export default (<Environment>{\n" ++
        "    name: \"x\",\n" ++
        "    transformMode: \"web\",\n" ++
        "});\n";

    const kept_b = "export default (<T>x);\n";

    const source_c = "export default <T>x.y;\n" ++
        "class A extends (<T>B) {}\n" ++
        "const t = (<T>x)`tpl`;\n";

    const wanted_c = "export default (<T>x.y);\n" ++
        "class A extends (<T>B) {}\n" ++
        "const t = (<T>x)`tpl`;\n";

    const kept_d = "export = <T>x;\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });
    try expect_formatted(&.{ .source = wanted_a, .wanted = wanted_a });
    try expect_formatted(&.{ .source = kept_b, .wanted = kept_b });
    try expect_formatted(&.{ .source = source_c, .wanted = wanted_c });
    try expect_formatted(&.{ .source = wanted_c, .wanted = wanted_c });
    try expect_formatted(&.{ .source = kept_d, .wanted = kept_d });
}

test "an import type in a union is a member, so the union breaks at its bars" {
    const source = "export type ClassValue = string | import('clsx').ClassArray | " ++
        "import('clsx').ClassDictionary;\n" ++
        "export type ClassValue2 = string | ClsxModule.ClassArrayxxxxxx | " ++
        "ClsxModule.ClassDictionaryxxxx;\n" ++
        "export type ClassValue3 = string | ClsxModuleeeee<ClassArrayyyyy> | " ++
        "ClsxModuleeeee<ClassDictionary>;\n" ++
        "export type ClassValue4 = string | (ClsxModuleeeee.ClassArrayyyyy) | " ++
        "(ClsxModuleeeee.ClassDictionary);\n" ++
        "export type ClassValue5 = string | typeof ClsxModuleeeee.ClassArrayyyy | " ++
        "typeof ClsxModule.ClassDict;\n" ++
        "export type ClassValue6 = import('clsx').ClassArray | string | " ++
        "import('clsx').ClassDictionaryxxxx;\n";

    const wanted = "export type ClassValue =\n" ++
        "    | string\n" ++
        "    | import(\"clsx\").ClassArray\n" ++
        "    | import(\"clsx\").ClassDictionary;\n" ++
        "export type ClassValue2 =\n" ++
        "    | string\n" ++
        "    | ClsxModule.ClassArrayxxxxxx\n" ++
        "    | ClsxModule.ClassDictionaryxxxx;\n" ++
        "export type ClassValue3 =\n" ++
        "    | string\n" ++
        "    | ClsxModuleeeee<ClassArrayyyyy>\n" ++
        "    | ClsxModuleeeee<ClassDictionary>;\n" ++
        "export type ClassValue4 =\n" ++
        "    | string\n" ++
        "    | ClsxModuleeeee.ClassArrayyyyy\n" ++
        "    | ClsxModuleeeee.ClassDictionary;\n" ++
        "export type ClassValue5 =\n" ++
        "    | string\n" ++
        "    | typeof ClsxModuleeeee.ClassArrayyyy\n" ++
        "    | typeof ClsxModule.ClassDict;\n" ++
        "export type ClassValue6 =\n" ++
        "    | import(\"clsx\").ClassArray\n" ++
        "    | string\n" ++
        "    | import(\"clsx\").ClassDictionaryxxxx;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an array cast in a for of head and a non-null object index drop their outer parentheses" {
    const source = "for (const modifier of (['Shift', 'Control', 'Alt', 'Meta']) as " ++
        "types.KeyboardModifier[]) {\n" ++
        "\tparts.push(modifier);\n" ++
        "}\n" ++
        "const f = (c) => ({ '&': '&amp;', '\"': '&quot;', '<': '&lt;', '>': '&gt;' " ++
        "}[c]!);\n" ++
        "const g = (c) => ({ a: 1 }[c]);\n" ++
        "const h = (c) => ({ a: 1 }).b;\n";

    const wanted = "for (const modifier of [\n" ++
        "    \"Shift\",\n" ++
        "    \"Control\",\n" ++
        "    \"Alt\",\n" ++
        "    \"Meta\",\n" ++
        "] as types.KeyboardModifier[]) {\n" ++
        "    parts.push(modifier);\n" ++
        "}\n" ++
        "const f = (c) => ({ \"&\": \"&amp;\", '\"': \"&quot;\", \"<\": \"&lt;\", " ++
        "\">\": \"&gt;\" })[c]!;\n" ++
        "const g = (c) => ({ a: 1 })[c];\n" ++
        "const h = (c) => ({ a: 1 }).b;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a signature breaks its parameters unless one plain parameter holds an object return" {
    const source = "interface I {\n" ++
        "\t(this: void, internals: ComponentInternals, props: Props): {\n" ++
        "\t\t$on?(type: string, callback: (e: any) => void): () => void;\n" ++
        "\t\t$set?(props: Partial<Props>): void;\n" ++
        "\t} & Exports;\n" ++
        "}\n" ++
        "declare function $inspect<T extends any[]>(...values: T): { with: (fn: " ++
        "(type: 'init' | 'update', ...values: T) => void) => void };\n" ++
        "class C {\n" ++
        "\ttoJointMappedObject<O = T>(transform: (value: T) => O): " ++
        "{[classPropertyName: string]: O} {\n" ++
        "\t\treturn 1;\n" ++
        "\t}\n" ++
        "}\n" ++
        "declare function inspect<T extends any[]>(...values: T): { with: (fn: " ++
        "(type: 'init' | 'update', ...values: T) => void) => void };\n";

    const wanted = "interface I {\n" ++
        "    (\n" ++
        "        this: void,\n" ++
        "        internals: ComponentInternals,\n" ++
        "        props: Props,\n" ++
        "    ): {\n" ++
        "        $on?(type: string, callback: (e: any) => void): () => void;\n" ++
        "        $set?(props: Partial<Props>): void;\n" ++
        "    } & Exports;\n" ++
        "}\n" ++
        "declare function $inspect<T extends any[]>(\n" ++
        "    ...values: T\n" ++
        "): { with: (fn: (type: \"init\" | \"update\", ...values: T) => void) => " ++
        "void };\n" ++
        "class C {\n" ++
        "    toJointMappedObject<O = T>(\n" ++
        "        transform: (value: T) => O,\n" ++
        "    ): { [classPropertyName: string]: O } {\n" ++
        "        return 1;\n" ++
        "    }\n" ++
        "}\n" ++
        "declare function inspect<T extends any[]>(\n" ++
        "    ...values: T\n" ++
        "): { with: (fn: (type: \"init\" | \"update\", ...values: T) => void) => " ++
        "void };\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a function, an export, a type member and a static method break their parameters alike" {
    const source = "function inspect2<T extends any[]>(...values: T): { with: (fn: (type: " ++
        "'init' | 'update', ...values: T) => void) => void } { return 1; }\n" ++
        "export function inspect3<T extends any[]>(...values: T): { with: (fn: " ++
        "(type: 'init' | 'update', ...values: T) => void) => void };\n" ++
        "export function inspect3(...values: any[]): any { return 1; }\n" ++
        "type S = {\n" ++
        "\tstore: Pick<{ add<T extends { dispose(): void }>(t: T): T }, 'add'>;\n" ++
        "};\n" ++
        "class M {\n" ++
        "\tstatic fromMappedObject<T extends InputOrOutput>(obj: " ++
        "{[classPropertyName: string]: BindingPropertyName | T}): " ++
        "ClassPropertyMapping<T> {\n" ++
        "\t\treturn 1;\n" ++
        "\t}\n" ++
        "}\n";

    const wanted = "function inspect2<T extends any[]>(\n" ++
        "    ...values: T\n" ++
        "): { with: (fn: (type: \"init\" | \"update\", ...values: T) => void) => " ++
        "void } {\n" ++
        "    return 1;\n" ++
        "}\n" ++
        "export function inspect3<T extends any[]>(\n" ++
        "    ...values: T\n" ++
        "): { with: (fn: (type: \"init\" | \"update\", ...values: T) => void) => " ++
        "void };\n" ++
        "export function inspect3(...values: any[]): any {\n" ++
        "    return 1;\n" ++
        "}\n" ++
        "type S = {\n" ++
        "    store: Pick<{ add<T extends { dispose(): void }>(t: T): T }, \"add\">;\n" ++
        "};\n" ++
        "class M {\n" ++
        "    static fromMappedObject<T extends InputOrOutput>(obj: {\n" ++
        "        [classPropertyName: string]: BindingPropertyName | T;\n" ++
        "    }): ClassPropertyMapping<T> {\n" ++
        "        return 1;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a binary operand of as or satisfies takes parentheses" {
    const source = "function f(ticks: number, ms: number) {\n" ++
        "\treturn (ticks + ms) as Ticks;\n" ++
        "}\n" ++
        "const a = (b || c) as D;\n" ++
        "const e = (f ?? g) satisfies H;\n" ++
        "const i = j + k as L;\n" ++
        "const m = (n === o) as boolean;\n";

    const wanted = "function f(ticks: number, ms: number) {\n" ++
        "    return (ticks + ms) as Ticks;\n" ++
        "}\n" ++
        "const a = (b || c) as D;\n" ++
        "const e = (f ?? g) satisfies H;\n" ++
        "const i = (j + k) as L;\n" ++
        "const m = (n === o) as boolean;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a return type angle breaks when its expanded content does not hug" {
    const source = "class C {\n" ++
        "  #layout: unknown;\n" ++
        "  setLayout = (\n" ++
        "    layout: Layout<PropsForRenderer & { Layout: Layout }>\n" ++
        "  ): Layout<\n" ++
        "    PropsForRenderer & {\n" ++
        "      Layout: Layout\n" ++
        "    }\n" ++
        "  > => (this.#layout = layout)\n" ++
        "}\n" ++
        "const h = (a: A): Layout<B, {\n" ++
        "    L: L\n" ++
        "}> => a\n";

    const wanted = "class C {\n" ++
        "    #layout: unknown;\n" ++
        "    setLayout = (\n" ++
        "        layout: Layout<PropsForRenderer & { Layout: Layout }>,\n" ++
        "    ): Layout<\n" ++
        "        PropsForRenderer & {\n" ++
        "            Layout: Layout;\n" ++
        "        }\n" ++
        "    > => (this.#layout = layout);\n" ++
        "}\n" ++
        "const h = (\n" ++
        "    a: A,\n" ++
        "): Layout<\n" ++
        "    B,\n" ++
        "    {\n" ++
        "        L: L;\n" ++
        "    }\n" ++
        "> => a;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an arrow body after a hugged parameter object takes the parameter line's level" {
    const source = "const jwt = (options: {\n" ++
        "  cookie?:\n" ++
        "    | string\n" ++
        "    | { key: string; secret?: string | BufferSource; prefixOptions?: " ++
        "CookiePrefixOptions }\n" ++
        "}) => {\n" ++
        "  const verifyOpts = options.verification || {}\n" ++
        "}\n";

    const wanted = "const jwt = (options: {\n" ++
        "    cookie?:\n" ++
        "        | string\n" ++
        "        | {\n" ++
        "              key: string;\n" ++
        "              secret?: string | BufferSource;\n" ++
        "              prefixOptions?: CookiePrefixOptions;\n" ++
        "          };\n" ++
        "}) => {\n" ++
        "    const verifyOpts = options.verification || {};\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a comment or an expanded object in arrow type parameters breaks the parameters" {
    const source = "const y = <\n" ++
        "  A,\n" ++
        "  // c\n" ++
        "  B,\n" ++
        ">(a: A) => a\n" ++
        "const z = <T extends {\n" ++
        "  a: 1\n" ++
        "}>(a: T) => a\n";

    const wanted = "const y = <\n" ++
        "    A,\n" ++
        "    // c\n" ++
        "    B,\n" ++
        ">(\n" ++
        "    a: A,\n" ++
        ") => a;\n" ++
        "const z = <\n" ++
        "    T extends {\n" ++
        "        a: 1;\n" ++
        "    },\n" ++
        ">(\n" ++
        "    a: T,\n" ++
        ") => a;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "type parameters after class or function are no cast" {
    const source = "const R = class<T> extends RegExpRouter<T> {\n" ++
        "  m() {}\n" ++
        "}\n" ++
        "const S = function <T>(a: T) { return a }\n";

    const wanted = "const R = class<T> extends RegExpRouter<T> {\n" ++
        "    m() {}\n" ++
        "};\n" ++
        "const S = function <T>(a: T) {\n" ++
        "    return a;\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an expanded return type breaks the arrow parameters and keeps its union bars" {
    const source = "const g = (a: A): Layout<B | {\n" ++
        "    L: L\n" ++
        "}> => a\n" ++
        "const k = (a: A): Layout<{\n" ++
        "    L: L\n" ++
        "}> => a\n" ++
        "const m = (a: A, b: B): Layout<{\n" ++
        "    L: L\n" ++
        "}> => a\n";

    const wanted = "const g = (\n" ++
        "    a: A,\n" ++
        "): Layout<\n" ++
        "    | B\n" ++
        "    | {\n" ++
        "          L: L;\n" ++
        "      }\n" ++
        "> => a;\n" ++
        "const k = (\n" ++
        "    a: A,\n" ++
        "): Layout<{\n" ++
        "    L: L;\n" ++
        "}> => a;\n" ++
        "const m = (\n" ++
        "    a: A,\n" ++
        "    b: B,\n" ++
        "): Layout<{\n" ++
        "    L: L;\n" ++
        "}> => a;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

const overload_member_source = "  // overload\n" ++
    "  <\n" ++
    "    P extends string = CurrentPath,\n" ++
    "    I extends Input = BlankInput,\n" ++
    "    R extends HandlerResponse<any> = any,\n" ++
    "    E2 extends Env = E,\n" ++
    "  >(\n" ++
    "    handler: H<E2, P, I, R>\n" ++
    "  ): HonoBase<IntersectNonAnyTypes<[E, E2]>, S & ToSchema<M, P, I, " ++
    "MergeTypedResponse<R>>, BasePath>\n";

const overload_member_wanted = "    // overload\n" ++
    "    <\n" ++
    "        P extends string = CurrentPath,\n" ++
    "        I extends Input = BlankInput,\n" ++
    "        R extends HandlerResponse<any> = any,\n" ++
    "        E2 extends Env = E,\n" ++
    "    >(\n" ++
    "        handler: H<E2, P, I, R>,\n" ++
    "    ): HonoBase<\n" ++
    "        IntersectNonAnyTypes<[E, E2]>,\n" ++
    "        S & ToSchema<M, P, I, MergeTypedResponse<R>>,\n" ++
    "        BasePath\n" ++
    "    >;\n";

test "a call signature deep in a long interface keeps its type parameter group" {
    const gpa = std.testing.allocator;
    const member_copies: u32 = 6;

    const source_last = "  // last\n" ++
        "  <\n" ++
        "    P extends string = CurrentPath,\n" ++
        "    R extends HandlerResponse<any> = any,\n" ++
        "    // Middleware\n" ++
        "    M1 extends H<E2, P, I> = H<E2, P, I>,\n" ++
        "  >(\n" ++
        "    ...handlers: [H<E2, P, I> & M1, H<E3, P, I2> & M2, H<E4, P, I3> & " ++
        "M3, H<E5, P, I4, R>]\n" ++
        "  ): HonoBase<IntersectNonAnyTypes<[E, E2, E3]>, BasePath, " ++
        "CurrentPath>\n";

    const wanted_last = "    // last\n" ++
        "    <\n" ++
        "        P extends string = CurrentPath,\n" ++
        "        R extends HandlerResponse<any> = any,\n" ++
        "        // Middleware\n" ++
        "        M1 extends H<E2, P, I> = H<E2, P, I>,\n" ++
        "    >(\n" ++
        "        ...handlers: [\n" ++
        "            H<E2, P, I> & M1,\n" ++
        "            H<E3, P, I2> & M2,\n" ++
        "            H<E4, P, I3> & M3,\n" ++
        "            H<E5, P, I4, R>,\n" ++
        "        ]\n" ++
        "    ): HonoBase<IntersectNonAnyTypes<[E, E2, E3]>, BasePath, " ++
        "CurrentPath>;\n";

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var wanted: std.ArrayList(u8) = .empty;
    defer wanted.deinit(gpa);

    try source.appendSlice(gpa, "interface X {\n");
    try wanted.appendSlice(gpa, "interface X {\n");

    for (0..member_copies) |index| {
        if (index > 0) {
            try source.appendSlice(gpa, "\n");
            try wanted.appendSlice(gpa, "\n");
        }

        try source.appendSlice(gpa, overload_member_source);
        try wanted.appendSlice(gpa, overload_member_wanted);
    }

    try source.appendSlice(gpa, "\n");
    try source.appendSlice(gpa, source_last);
    try source.appendSlice(gpa, "}\n");
    try wanted.appendSlice(gpa, "\n");
    try wanted.appendSlice(gpa, wanted_last);
    try wanted.appendSlice(gpa, "}\n");

    try expect_formatted(&.{ .source = source.items, .wanted = wanted.items });
    try expect_formatted(&.{ .source = wanted.items, .wanted = wanted.items });
}

test "a call signature after a comment or a line break is a signature member" {
    const source = "interface X {\n" ++
        "  <\n" ++
        "    P extends string = CurrentPath,\n" ++
        "    R extends HandlerResponse<any> = any,\n" ++
        "    M1 extends H<E2, P, I> = H<E2, P, I>,\n" ++
        "  >(\n" ++
        "    handler: H<E2, P, I, R>\n" ++
        "  ): HonoBase<IntersectNonAnyTypes<[E, E2]>, S & ToSchema<M, P, I, " ++
        "MergeTypedResponse<R>>, BasePath>\n" ++
        "\n" ++
        "  // app.get(handler x2)\n" ++
        "  <\n" ++
        "    P extends string = CurrentPath,\n" ++
        "    R extends HandlerResponse<any> = any,\n" ++
        "    M1 extends H<E2, P, I> = H<E2, P, I>,\n" ++
        "  >(\n" ++
        "    handler: H<E2, P, I, R>\n" ++
        "  ): HonoBase<IntersectNonAnyTypes<[E, E2]>, S & ToSchema<M, P, I, " ++
        "MergeTypedResponse<R>>, BasePath>\n" ++
        "}\n";

    const wanted = "interface X {\n" ++
        "    <\n" ++
        "        P extends string = CurrentPath,\n" ++
        "        R extends HandlerResponse<any> = any,\n" ++
        "        M1 extends H<E2, P, I> = H<E2, P, I>,\n" ++
        "    >(\n" ++
        "        handler: H<E2, P, I, R>,\n" ++
        "    ): HonoBase<\n" ++
        "        IntersectNonAnyTypes<[E, E2]>,\n" ++
        "        S & ToSchema<M, P, I, MergeTypedResponse<R>>,\n" ++
        "        BasePath\n" ++
        "    >;\n" ++
        "\n" ++
        "    // app.get(handler x2)\n" ++
        "    <\n" ++
        "        P extends string = CurrentPath,\n" ++
        "        R extends HandlerResponse<any> = any,\n" ++
        "        M1 extends H<E2, P, I> = H<E2, P, I>,\n" ++
        "    >(\n" ++
        "        handler: H<E2, P, I, R>,\n" ++
        "    ): HonoBase<\n" ++
        "        IntersectNonAnyTypes<[E, E2]>,\n" ++
        "        S & ToSchema<M, P, I, MergeTypedResponse<R>>,\n" ++
        "        BasePath\n" ++
        "    >;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a call hugs from the line a broken type annotation leaves" {
    const source = "export const upgradeWebSocket: UpgradeWebSocket<WebSocket, " ++
        "Deno.UpgradeWebSocketOptions> =\n" ++
        "  defineWebSocketHelper(async (c, events, options) => {\n" ++
        "    const subprotocol = c.req.header(\"sec-websocket-protocol\")?.split(\"," ++
        "\")[0]?.trim()\n" ++
        "  })\n";

    const wanted = "export const upgradeWebSocket: UpgradeWebSocket<\n" ++
        "    WebSocket,\n" ++
        "    Deno.UpgradeWebSocketOptions\n" ++
        "> = defineWebSocketHelper(async (c, events, options) => {\n" ++
        "    const subprotocol = c.req.header(\"sec-websocket-protocol\")?.split(\"," ++
        "\")[0]?.trim();\n" ++
        "});\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a blank line before a leading semicolon stays" {
    const source = "foo()\n" ++
        "\n" ++
        ";[a].forEach(x)\n" ++
        "bar()\n" ++
        ";[b].forEach(x)\n" ++
        "baz()\n" ++
        ";\n" ++
        "[c].forEach(x)\n" ++
        "qux()\n" ++
        "\n" ++
        ";\n" ++
        "[d].forEach(x)\n" ++
        "quux()\n" ++
        ";\n" ++
        "\n" ++
        "[e].forEach(x)\n";

    const wanted = "foo();\n" ++
        "\n" ++
        "[a].forEach(x);\n" ++
        "bar();\n" ++
        "[b].forEach(x);\n" ++
        "baz();\n" ++
        "[c].forEach(x);\n" ++
        "qux();\n" ++
        "\n" ++
        "[d].forEach(x);\n" ++
        "quux();\n" ++
        "\n" ++
        "[e].forEach(x);\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a statement binary breaks at its operator around an expanded object" {
    const source = "function f() {\n" ++
        "  socket.onmessage &&\n" ++
        "    socket.onmessage(\n" ++
        "      new MessageEvent(\"message\", {\n" ++
        "        data,\n" ++
        "      })\n" ++
        "    )\n" ++
        "  a || b({\n" ++
        "    data\n" ++
        "  })\n" ++
        "  a || {\n" ++
        "    data\n" ++
        "  }\n" ++
        "  a && b(new C(\"message\", { data }))\n" ++
        "}\n";

    const wanted = "function f() {\n" ++
        "    socket.onmessage &&\n" ++
        "        socket.onmessage(\n" ++
        "            new MessageEvent(\"message\", {\n" ++
        "                data,\n" ++
        "            }),\n" ++
        "        );\n" ++
        "    a ||\n" ++
        "        b({\n" ++
        "            data,\n" ++
        "        });\n" ++
        "    a || {\n" ++
        "        data,\n" ++
        "    };\n" ++
        "    a && b(new C(\"message\", { data }));\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a type annotation is complex only when a whole argument is generic" {
    const source = "let blockingPromiseMap: Record<string, Promise<Event> | undefined> = " ++
        "Object.create(null)\n" ++
        "let blockingPromiseMapzzzzz: Record<string, Promise<Eventsssss>> = " ++
        "Object.create(nullish)\n" ++
        "let blockingPromiseMapzzzzy: Record<string, Promise<Eventsss>[]> = " ++
        "Object.create(nullish)\n" ++
        "let blockingPromiseMapx: Record<string, Map<Event, Ev>> = " ++
        "Object.create(nullishhhhhhhhhhhh)\n" ++
        "let blockingPromiseMapy: Record<string, Map<Event, Ev> & Foo> = " ++
        "Object.create(nullishhhh)\n";

    const wanted = "let blockingPromiseMap: Record<string, Promise<Event> | undefined> =\n" ++
        "    Object.create(null);\n" ++
        "let blockingPromiseMapzzzzz: Record<string, Promise<Eventsssss>> = " ++
        "Object.create(\n" ++
        "    nullish,\n" ++
        ");\n" ++
        "let blockingPromiseMapzzzzy: Record<string, Promise<Eventsss>[]> =\n" ++
        "    Object.create(nullish);\n" ++
        "let blockingPromiseMapx: Record<string, Map<Event, Ev>> = Object.create(\n" ++
        "    nullishhhhhhhhhhhh,\n" ++
        ");\n" ++
        "let blockingPromiseMapy: Record<string, Map<Event, Ev> & Foo> =\n" ++
        "    Object.create(nullishhhh);\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an arrow body after a broken type annotation takes the declaration's level" {
    const source = "export const form: FC<\n" ++
        "  PropsWithChildren<{\n" ++
        "    ref?: RefObject<HTMLFormElement | null> | ((e: HTMLFormElement | null) " ++
        "=> void | (() => void))\n" ++
        "  }>\n" ++
        "> = (props) => {\n" ++
        "  const { action, ...restProps } = props\n" ++
        "}\n";

    const wanted = "export const form: FC<\n" ++
        "    PropsWithChildren<{\n" ++
        "        ref?:\n" ++
        "            | RefObject<HTMLFormElement | null>\n" ++
        "            | ((e: HTMLFormElement | null) => void | (() => void));\n" ++
        "    }>\n" ++
        "> = (props) => {\n" ++
        "    const { action, ...restProps } = props;\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a function type after broken type parameters measures from their close" {
    const source = "export type EventContext<Env = {}, P extends string = any, Data = " ++
        "Record<string, unknown>> = {\n" ++
        "  request: Request\n" ++
        "}\n" ++
        "type PagesFunction<\n" ++
        "  Env = unknown,\n" ++
        "  Params extends string = any,\n" ++
        "  Data extends Record<string, unknown> = Record<string, unknown>,\n" ++
        "> = (context: EventContext<Env, Params, Data>) => Response | " ++
        "Promise<Response>\n";

    const wanted = "export type EventContext<\n" ++
        "    Env = {},\n" ++
        "    P extends string = any,\n" ++
        "    Data = Record<string, unknown>,\n" ++
        "> = {\n" ++
        "    request: Request;\n" ++
        "};\n" ++
        "type PagesFunction<\n" ++
        "    Env = unknown,\n" ++
        "    Params extends string = any,\n" ++
        "    Data extends Record<string, unknown> = Record<string, unknown>,\n" ++
        "> = (context: EventContext<Env, Params, Data>) => Response | " ++
        "Promise<Response>;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an unnamed call signature breaks its parameters with its type parameters" {
    const source = "interface JSONRespond {\n" ++
        "  <\n" ++
        "    T extends JSONValue | {} | InvalidJSONValue,\n" ++
        "    U extends ContentfulStatusCode = ContentfulStatusCode,\n" ++
        "  >(\n" ++
        "    object: T,\n" ++
        "    status?: U,\n" ++
        "    headers?: HeaderRecord\n" ++
        "  ): JSONRespondReturn<T, U>\n" ++
        "  <\n" ++
        "    T extends JSONValue | {} | InvalidJSONValue,\n" ++
        "    U extends ContentfulStatusCode = ContentfulStatusCode,\n" ++
        "  >(\n" ++
        "    object: T,\n" ++
        "    init?: ResponseOrInit<U>\n" ++
        "  ): JSONRespondReturn<T, U>\n" ++
        "}\n";

    const wanted = "interface JSONRespond {\n" ++
        "    <\n" ++
        "        T extends JSONValue | {} | InvalidJSONValue,\n" ++
        "        U extends ContentfulStatusCode = ContentfulStatusCode,\n" ++
        "    >(\n" ++
        "        object: T,\n" ++
        "        status?: U,\n" ++
        "        headers?: HeaderRecord,\n" ++
        "    ): JSONRespondReturn<T, U>;\n" ++
        "    <\n" ++
        "        T extends JSONValue | {} | InvalidJSONValue,\n" ++
        "        U extends ContentfulStatusCode = ContentfulStatusCode,\n" ++
        "    >(\n" ++
        "        object: T,\n" ++
        "        init?: ResponseOrInit<U>,\n" ++
        "    ): JSONRespondReturn<T, U>;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "type parameters after function star are generic" {
    const source = "export const fetchRoutesContent = function* <\n" ++
        "  E extends Env = Env,\n" ++
        "  S extends Schema = {},\n" ++
        "  BasePath extends string = \"/\",\n" ++
        ">(\n" ++
        "  app: Hono<E, S, BasePath>,\n" ++
        "  beforeRequestHook?: BeforeRequestHook,\n" ++
        "): Generator<number> {\n" ++
        "  yield 1\n" ++
        "}\n" ++
        "export const f2 = function <\n" ++
        "  E extends Env = Env,\n" ++
        "  S extends Schema = {},\n" ++
        "  BasePath extends string = \"/\",\n" ++
        ">(\n" ++
        "  app: Hono<E, S, BasePath>,\n" ++
        "  beforeRequestHook?: BeforeRequestHook,\n" ++
        "): Generator<number> {\n" ++
        "  return 1\n" ++
        "}\n";

    const wanted = "export const fetchRoutesContent = function* <\n" ++
        "    E extends Env = Env,\n" ++
        "    S extends Schema = {},\n" ++
        "    BasePath extends string = \"/\",\n" ++
        ">(app: Hono<E, S, BasePath>, beforeRequestHook?: BeforeRequestHook): " ++
        "Generator<number> {\n" ++
        "    yield 1;\n" ++
        "};\n" ++
        "export const f2 = function <\n" ++
        "    E extends Env = Env,\n" ++
        "    S extends Schema = {},\n" ++
        "    BasePath extends string = \"/\",\n" ++
        ">(app: Hono<E, S, BasePath>, beforeRequestHook?: BeforeRequestHook): " ++
        "Generator<number> {\n" ++
        "    return 1;\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a sole hugged parameter expands when the return type forces a break" {
    const source = "interface CreateCssJsxDomObjectsType {\n" ++
        "  (args: {\n" ++
        "    id: Readonly<string>\n" ++
        "  }): readonly [\n" ++
        "    {\n" ++
        "      toString(this: CssClassName): string\n" ++
        "    },\n" ++
        "    FC<PropsWithChildren<void>>,\n" ++
        "  ]\n" ++
        "}\n" ++
        "interface J {\n" ++
        "  (args: {\n" ++
        "    id: Readonly<string>\n" ++
        "  }): R\n" ++
        "  m(args: {\n" ++
        "    id: Readonly<string>\n" ++
        "  }): R\n" ++
        "}\n" ++
        "function f(args: {\n" ++
        "  id: Readonly<string>\n" ++
        "}): R {}\n" ++
        "const l = ({ a }: A): Layout<{\n" ++
        "    L: L\n" ++
        "}> => a\n" ++
        "const l2 = (args: {\n" ++
        "  id: string\n" ++
        "}): Layout<{\n" ++
        "    L: L\n" ++
        "}> => a\n" ++
        "const l3 = ({ a }: A): Layout<{ L: L }> => a\n";

    const wanted = "interface CreateCssJsxDomObjectsType {\n" ++
        "    (args: {\n" ++
        "        id: Readonly<string>;\n" ++
        "    }): readonly [\n" ++
        "        {\n" ++
        "            toString(this: CssClassName): string;\n" ++
        "        },\n" ++
        "        FC<PropsWithChildren<void>>,\n" ++
        "    ];\n" ++
        "}\n" ++
        "interface J {\n" ++
        "    (args: { id: Readonly<string> }): R;\n" ++
        "    m(args: { id: Readonly<string> }): R;\n" ++
        "}\n" ++
        "function f(args: { id: Readonly<string> }): R {}\n" ++
        "const l = ({\n" ++
        "    a,\n" ++
        "}: A): Layout<{\n" ++
        "    L: L;\n" ++
        "}> => a;\n" ++
        "const l2 = (args: {\n" ++
        "    id: string;\n" ++
        "}): Layout<{\n" ++
        "    L: L;\n" ++
        "}> => a;\n" ++
        "const l3 = ({ a }: A): Layout<{ L: L }> => a;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a multi-line comment after the equals breaks before a flat union" {
    const source = "type A3 = /**\n" ++
        "     * octahedral\n" ++
        "     */\n" ++
        "    a | (b | c);\n" ++
        "type A0 = /* comment */\n" ++
        "    | B\n" ++
        "    | C;\n" ++
        "type A2 = /** doc */ B | C;\n";

    const wanted = "type A3 =\n" ++
        "    /**\n" ++
        "     * octahedral\n" ++
        "     */\n" ++
        "    a | (b | c);\n" ++
        "type A0 = /* comment */ B | C;\n" ++
        "type A2 = /** doc */ B | C;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "only a line comment before a return argument keeps its parenthesis" {
    const source = "function conditional(value: number) {\n" ++
        "    return (\n" ++
        "        // Reason for 42\n" ++
        "        value\n" ++
        "    ) ? 1 : 2;\n" ++
        "}\n" ++
        "function blockSameLine() {\n" ++
        "    return (\n" ++
        "        /** Result -> */ \"result\"\n" ++
        "    );\n" ++
        "}\n";

    const wanted = "function conditional(value: number) {\n" ++
        "    return (\n" ++
        "        // Reason for 42\n" ++
        "        value ? 1 : 2\n" ++
        "    );\n" ++
        "}\n" ++
        "function blockSameLine() {\n" ++
        "    return /** Result -> */ \"result\";\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a type literal's last semicolon takes no width in a union" {
    const source = "var unionOfDifferentReturnTypeABCDEFGHIJKLMNO: { aaaaaaa: number; } | { " ++
        "bbbbbbbb: Date; };\n" ++
        "var unionOfDifferentReturnTypeABCDEFGHIJKL: { aaaaaaa(): number; } | { " ++
        "bbbbbbbb(): Date; };\n";

    const wanted = "var unionOfDifferentReturnTypeABCDEFGHIJKLMNO: { aaaaaaa: number } | { " ++
        "bbbbbbbb: Date };\n" ++
        "var unionOfDifferentReturnTypeABCDEFGHIJKL:\n" ++
        "    | { aaaaaaa(): number }\n" ++
        "    | { bbbbbbbb(): Date };\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a lone union member takes no parentheses" {
    const source = "type E1 = | a & b;\n" ++
        "type E3 = | a & (| b);\n" ++
        "type E4 = | (a & b);\n" ++
        "type E5 = (| a & b);\n" ++
        "type C3 = /*1*/ | a & (| b);\n" ++
        "type D3 = /*1*/ & a | (& b);\n" ++
        "type D4 = /*1*/ & (a | b);\n" ++
        "type X = A | B & C;\n" ++
        "let w: | B & C | D;\n";

    const wanted = "type E1 = a & b;\n" ++
        "type E3 = a & b;\n" ++
        "type E4 = a & b;\n" ++
        "type E5 = a & b;\n" ++
        "type C3 = /*1*/ a & b;\n" ++
        "type D3 = /*1*/ a | b;\n" ++
        "type D4 = /*1*/ a | b;\n" ++
        "type X = A | (B & C);\n" ++
        "let w: (B & C) | D;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a sole arrow parameter drops a trailing comma written before the line break" {
    const source = "const a4 = ({ size }: P,\n" ++
        ") => {};\n" ++
        "const a5 = ({ size },\n" ++
        ") => {};\n" ++
        "type F1 = (a: T,\n" ++
        ") => R;\n" ++
        "const foo = f(({\n" ++
        "    // foo\n" ++
        "    size,\n" ++
        "}: P,\n" ++
        ") => {});\n";

    const wanted = "const a4 = ({ size }: P) => {};\n" ++
        "const a5 = ({ size }) => {};\n" ++
        "type F1 = (a: T) => R;\n" ++
        "const foo = f(\n" ++
        "    ({\n" ++
        "        // foo\n" ++
        "        size,\n" ++
        "    }: P) => {},\n" ++
        ");\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a parenthesized tuple element is no call signature" {
    const source = "type D = [\n" ++
        "  (AAAAAAAAAAAAAAAAAAAAAA | BBBBBBBBBBBBBBBBBBBBBB | CCCCCCCCCCCCCCCCCCCCCC " ++
        "| DDDDDDDDDDDDDDDDDDDDDD),\n" ++
        "  (AAAAAAAAAAAAAAAAAAAAAA | BBBBBBBBBBBBBBBBBBBBBB | CCCCCCCCCCCCCCCCCCCCCC " ++
        "| DDDDDDDDDDDDDDDDDDDDDD)\n" ++
        "]\n" ++
        "type F = [(a: number) => void, (b: string) => void];\n" ++
        "type G = [\n" ++
        "  (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: number) => void,\n" ++
        "  (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: string, cccccccccccccccccc: " ++
        "number) => void\n" ++
        "];\n";

    const wanted = "type D = [\n" ++
        "    (\n" ++
        "        | AAAAAAAAAAAAAAAAAAAAAA\n" ++
        "        | BBBBBBBBBBBBBBBBBBBBBB\n" ++
        "        | CCCCCCCCCCCCCCCCCCCCCC\n" ++
        "        | DDDDDDDDDDDDDDDDDDDDDD\n" ++
        "    ),\n" ++
        "    (\n" ++
        "        | AAAAAAAAAAAAAAAAAAAAAA\n" ++
        "        | BBBBBBBBBBBBBBBBBBBBBB\n" ++
        "        | CCCCCCCCCCCCCCCCCCCCCC\n" ++
        "        | DDDDDDDDDDDDDDDDDDDDDD\n" ++
        "    ),\n" ++
        "];\n" ++
        "type F = [(a: number) => void, (b: string) => void];\n" ++
        "type G = [\n" ++
        "    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: number) => void,\n" ++
        "    (\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: string,\n" ++
        "        cccccccccccccccccc: number,\n" ++
        "    ) => void,\n" ++
        "];\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a type literal inside a hugged pattern's generic annotation spreads" {
    const source = "const f = ({ a }: Partial<{ a: string }>) => a;\n" ++
        "function g({ a, b }: Readonly<{ aaaaaaaaaaaaaaaaaaaa: string; " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: number }>) {}\n" ++
        "class C {\n" ++
        "    m({ providerId, clientId, authorizationServer, label }: Partial<{ " ++
        "providerId: string; clientId: string; authorizationServer: UriComponents " ++
        "}>): Promise<void> {\n" ++
        "        return;\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "const f = ({ a }: Partial<{ a: string }>) => a;\n" ++
        "function g({\n" ++
        "    a,\n" ++
        "    b,\n" ++
        "}: Readonly<{\n" ++
        "    aaaaaaaaaaaaaaaaaaaa: string;\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: number;\n" ++
        "}>) {}\n" ++
        "class C {\n" ++
        "    m({\n" ++
        "        providerId,\n" ++
        "        clientId,\n" ++
        "        authorizationServer,\n" ++
        "        label,\n" ++
        "    }: Partial<{\n" ++
        "        providerId: string;\n" ++
        "        clientId: string;\n" ++
        "        authorizationServer: UriComponents;\n" ++
        "    }>): Promise<void> {\n" ++
        "        return;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a comparison whose operand ends in an expanded object argument stays on the closing line" {
    const source = "function f() {\n" ++
        "  if (\n" ++
        "    typeof reducer(undefined, {\n" ++
        "      type: ActionTypes.PROBE_UNKNOWN_ACTION()\n" ++
        "    }) === \"undefined\"\n" ++
        "  ) {\n" ++
        "    throw new Error(\"x\");\n" ++
        "  }\n" ++
        "}\n";

    const wanted = "function f() {\n" ++
        "    if (\n" ++
        "        typeof reducer(undefined, {\n" ++
        "            type: ActionTypes.PROBE_UNKNOWN_ACTION(),\n" ++
        "        }) === \"undefined\"\n" ++
        "    ) {\n" ++
        "        throw new Error(\"x\");\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an import type's attribute object keeps its commas" {
    const source = "type A = import(\"foo\", { with: { type: \"json\", mode: \"x\" } });\n" ++
        "type B = typeof import(\"./a/very/long/long/long/long/long/long/long/path/to" ++
        "/module\", { with: { type: \"json\" } });\n";

    const wanted = "type A = import(\"foo\", { with: { type: \"json\", mode: \"x\" } });\n" ++
        "type B = typeof import(\"./a/very/long/long/long/long/long/long/long/path/to" ++
        "/module\", {\n" ++
        "    with: { type: \"json\" },\n" ++
        "});\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an object that leads a statement through a chain keeps parentheses" {
    const source = "({ a }.b());\n" ++
        "({ a }.b())!.c();\n" ++
        "if (a) ({ a }.b());\n" ++
        "if (a) ({ a, ...b }.a())!.c();\n" ++
        "while (a) ({ a }).b;\n";

    const wanted = "({ a }).b();\n" ++
        "({ a }).b()!.c();\n" ++
        "if (a) ({ a }).b();\n" ++
        "if (a) ({ a, ...b }).a()!.c();\n" ++
        "while (a) ({ a }).b;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a type literal a return type holds is no function body" {
    const source = "function lookup(url: string, method: string, headers: HeadersArray, " ++
        "postData: Buffer | undefined, isNavigationRequest: boolean): Wrap<{\n" ++
        "    action: string,\n" ++
        "    message?: string\n" ++
        "  }> {}\n" ++
        "class A {\n" ++
        "  _resolveOptions(): { outputFolder: string, open: HtmlReportOpenOption, " ++
        "attachmentsBaseURL: string, host: string | undefined } {\n" ++
        "    return x;\n" ++
        "  }\n" ++
        "}\n";

    const wanted = "function lookup(\n" ++
        "    url: string,\n" ++
        "    method: string,\n" ++
        "    headers: HeadersArray,\n" ++
        "    postData: Buffer | undefined,\n" ++
        "    isNavigationRequest: boolean,\n" ++
        "): Wrap<{\n" ++
        "    action: string;\n" ++
        "    message?: string;\n" ++
        "}> {}\n" ++
        "class A {\n" ++
        "    _resolveOptions(): {\n" ++
        "        outputFolder: string;\n" ++
        "        open: HtmlReportOpenOption;\n" ++
        "        attachmentsBaseURL: string;\n" ++
        "        host: string | undefined;\n" ++
        "    } {\n" ++
        "        return x;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a defaulted parameter's type literal is no destructuring pattern" {
    const source = "async function storageState(options: { path?: string, indexedDB?: boolean, " ++
        "opfs?: boolean } = {}): Promise<StorageState> {\n" ++
        "    return state;\n" ++
        "}\n";

    const wanted = "async function storageState(\n" ++
        "    options: { path?: string; indexedDB?: boolean; opfs?: boolean } = {},\n" ++
        "): Promise<StorageState> {\n" ++
        "    return state;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a chain an if without braces holds indents its links past the statement" {
    const source = "function f() {\n" ++
        "  if (condition) someObject.methodNumberOne().methodNumberTwo()" ++
        ".methodNumberThree().methodNumberFour();\n" ++
        "  if (condition)\n" ++
        "    this.someObject.methodNumberOne().methodNumberTwo().methodNumberThree()" ++
        ".methodFour();\n" ++
        "}\n";

    const wanted = "function f() {\n" ++
        "    if (condition)\n" ++
        "        someObject\n" ++
        "            .methodNumberOne()\n" ++
        "            .methodNumberTwo()\n" ++
        "            .methodNumberThree()\n" ++
        "            .methodNumberFour();\n" ++
        "    if (condition)\n" ++
        "        this.someObject\n" ++
        "            .methodNumberOne()\n" ++
        "            .methodNumberTwo()\n" ++
        "            .methodNumberThree()\n" ++
        "            .methodFour();\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a line comment before as or satisfies goes to the end of the cast" {
    const source = "(1 // comment\n" ++
        ") as const;\n" ++
        "const v = (x // c\n" ++
        ") satisfies T;\n";

    const wanted = "1 as const; // comment\n" ++
        "const v = x satisfies T; // c\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a closing angle takes a space before the equals sign or the brace that follows it" {
    const source = "type X<T>=T[];\n" ++
        "let x: A<B>=y;\n" ++
        "function f(p: A<B>= q, r: C<D>= s): Promise<A>{\n" ++
        "  return a;\n" ++
        "}\n" ++
        "const g = (): A<B<C>>=> x;\n" ++
        "class K extends A<B>{\n" ++
        "  static z: Map<K, V>=new Map();\n" ++
        "}\n";

    const wanted = "type X<T> = T[];\n" ++
        "let x: A<B> = y;\n" ++
        "function f(p: A<B> = q, r: C<D> = s): Promise<A> {\n" ++
        "    return a;\n" ++
        "}\n" ++
        "const g = (): A<B<C>> => x;\n" ++
        "class K extends A<B> {\n" ++
        "    static z: Map<K, V> = new Map();\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a for await header heads its body the way a for header does" {
    const source = "async function f() {\n" ++
        "  for await (const chunk of stream)\n" ++
        "    result += chunk;\n" ++
        "  for await (const chunk of stream) {\n" ++
        "    result += chunk;\n" ++
        "  }\n" ++
        "  for await (const [metadata, sdkObject] of " ++
        "this._currentCallsMetadataOfTheRecorderInstance)\n" ++
        "    result += chunk;\n" ++
        "}\n";

    const wanted = "async function f() {\n" ++
        "    for await (const chunk of stream) result += chunk;\n" ++
        "    for await (const chunk of stream) {\n" ++
        "        result += chunk;\n" ++
        "    }\n" ++
        "    for await (const [metadata, sdkObject] of this\n" ++
        "        ._currentCallsMetadataOfTheRecorderInstance)\n" ++
        "        result += chunk;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an assignment an if without braces holds measures from its own line" {
    const source = "function f() {\n" ++
        "  if (!extraOptions.headless)\n" ++
        "    contextOptions.deviceScaleFactor = os.platform() === \"darwin\" ? 2 : 1;\n" ++
        "}\n";

    const wanted = "function f() {\n" ++
        "    if (!extraOptions.headless)\n" ++
        "        contextOptions.deviceScaleFactor = os.platform() === \"darwin\" ? 2 : 1;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a template assigned under an if without braces stays on the operator's line" {
    const source = "class A {\n" ++
        "  constructor(selector: string) {\n" ++
        "    if (options?.hasText)\n" ++
        "      selector += ` >> internal:has-text=" ++
        "${escapeForTextSelector(options.hasText, false)}`;\n" ++
        "  }\n" ++
        "}\n";

    const wanted = "class A {\n" ++
        "    constructor(selector: string) {\n" ++
        "        if (options?.hasText)\n" ++
        "            selector += ` >> internal:has-text=" ++
        "${escapeForTextSelector(options.hasText, false)}`;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a chain an if without braces leads with parentheses measures from its own line" {
    const source = "class A {\n" ++
        "  m(event: string, enabled: boolean) {\n" ++
        "    if (protocolEvent)\n" ++
        "      (this._channel as any).updateSubscription({ event: protocolEvent, enabled })" ++
        ".catch(() => {});\n" ++
        "    if (this._jsCoverageActive)\n" ++
        "      (this._page.coverage as CRCoverage).stopJSCoverage().catch(() => {});\n" ++
        "  }\n" ++
        "}\n";

    const wanted = "class A {\n" ++
        "    m(event: string, enabled: boolean) {\n" ++
        "        if (protocolEvent)\n" ++
        "            (this._channel as any)\n" ++
        "                .updateSubscription({ event: protocolEvent, enabled })\n" ++
        "                .catch(() => {});\n" ++
        "        if (this._jsCoverageActive)\n" ++
        "            (this._page.coverage as CRCoverage).stopJSCoverage().catch(() => {});\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a non-null assertion keeps a short chain poorly breakable" {
    const source = "function f() {\n" ++
        "    if (a) {\n" ++
        "        if (b) {\n" ++
        "            if (c) {\n" ++
        "                if (d) {\n" ++
        "                    const depsForBlock = analysis.explicitlyDeferredTypesByBlock!" ++
        ".get(blockName);\n" ++
        "                    const depsForChunk = analysis!.explicitlyDeferredTypesByBlock" ++
        ".get(blockName);\n" ++
        "                }\n" ++
        "            }\n" ++
        "        }\n" ++
        "    }\n" ++
        "    const nodeToProjectOrRNodes = componentNode.projection!" ++
        "[tProjectionNode.projection]!;\n" ++
        "}\n";

    const wanted = "function f() {\n" ++
        "    if (a) {\n" ++
        "        if (b) {\n" ++
        "            if (c) {\n" ++
        "                if (d) {\n" ++
        "                    const depsForBlock =\n" ++
        "                        analysis.explicitlyDeferredTypesByBlock!.get(blockName);\n" ++
        "                    const depsForChunk =\n" ++
        "                        analysis!.explicitlyDeferredTypesByBlock.get(blockName);\n" ++
        "                }\n" ++
        "            }\n" ++
        "        }\n" ++
        "    }\n" ++
        "    const nodeToProjectOrRNodes =\n" ++
        "        componentNode.projection![tProjectionNode.projection]!;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a jsx attribute holding a conditional or a cast breaks inside its braces" {
    const source = "const a = <A setExpanded={setFileExpandedddddd ? (expanded) => " ++
        "setFileExpanded(file.fileId, expanded) : undefined} />;\n" ++
        "const b = <div style={{ ...style, \"--annotation-color\": a.color, " ++
        "\"--another-property\": c.color } as React.CSSProperties} />;\n";

    const wanted = "const a = (\n" ++
        "    <A\n" ++
        "        setExpanded={\n" ++
        "            setFileExpandedddddd\n" ++
        "                ? (expanded) => setFileExpanded(file.fileId, expanded)\n" ++
        "                : undefined\n" ++
        "        }\n" ++
        "    />\n" ++
        ");\n" ++
        "const b = (\n" ++
        "    <div\n" ++
        "        style={\n" ++
        "            {\n" ++
        "                ...style,\n" ++
        "                \"--annotation-color\": a.color,\n" ++
        "                \"--another-property\": c.color,\n" ++
        "            } as React.CSSProperties\n" ++
        "        }\n" ++
        "    />\n" ++
        ");\n";

    try expect_formatted_tsx(&.{ .source = source, .wanted = wanted });
    try expect_formatted_tsx(&.{ .source = wanted, .wanted = wanted });
}

test "a jsx element on one line is measured by the text it prints" {
    const source = "function f() {\n" ++
        "    if (!frameSrc) return <div className=\"screencast-placeholder\">" ++
        "Connecting...</div>;\n" ++
        "    return x;\n" ++
        "}\n";

    try expect_formatted_tsx(&.{ .source = source, .wanted = source });
}

test "a return type's flat type literal drops the separator written before its brace" {
    const source = "function f(nestedRanges: {\n" ++
        "  startOffset: number;\n" ++
        "  count: number; }[]): { start: number; end: number; }[] {\n" ++
        "  return x;\n" ++
        "}\n" ++
        "function g(a: string): { start: number; end: number; }[] {\n" ++
        "  return x;\n" ++
        "}\n";

    const wanted = "function f(\n" ++
        "    nestedRanges: {\n" ++
        "        startOffset: number;\n" ++
        "        count: number;\n" ++
        "    }[],\n" ++
        "): { start: number; end: number }[] {\n" ++
        "    return x;\n" ++
        "}\n" ++
        "function g(a: string): { start: number; end: number }[] {\n" ++
        "    return x;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a curried arrow chain ends past the template holes its body holds" {
    const source = "function createSmallTabs(children: number) {\n" ++
        "  return defineComponent({\n" ++
        "    setup: () => () =>\n" ++
        "      h(SmallTabs, null, {\n" ++
        "        default: () =>\n" ++
        "          Array.from({ length: children }, (_, i) =>\n" ++
        "            h(SmallTabsPane, { title: `title-${i}` }, () => " ++
        "`content-${i}`),\n" ++
        "          ),\n" ++
        "      }),\n" ++
        "  })\n" ++
        "}\n";

    const wanted = "function createSmallTabs(children: number) {\n" ++
        "    return defineComponent({\n" ++
        "        setup: () => () =>\n" ++
        "            h(SmallTabs, null, {\n" ++
        "                default: () =>\n" ++
        "                    Array.from({ length: children }, (_, i) =>\n" ++
        "                        h(SmallTabsPane, { title: `title-${i}` }, () => " ++
        "`content-${i}`),\n" ++
        "                    ),\n" ++
        "            }),\n" ++
        "    });\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an assigned conditional measures its forced head after broken type parameters" {
    const source = "export type CoverageReporterWithOptions<ReporterName extends " ++
        "CoverageReporter = CoverageReporter> =\n" ++
        "  ReporterName extends keyof ReportOptions\n" ++
        "    ? [ReporterName, object] // E.g. the \"none\" reporter\n" ++
        "    : [ReporterName, Record<string, unknown>]\n";

    const wanted = "export type CoverageReporterWithOptions<\n" ++
        "    ReporterName extends CoverageReporter = CoverageReporter,\n" ++
        "> = ReporterName extends keyof ReportOptions\n" ++
        "    ? [ReporterName, object] // E.g. the \"none\" reporter\n" ++
        "    : [ReporterName, Record<string, unknown>];\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a union in a conditional branch joins the source breaks before its bars" {
    const kept = "type F<T> = A extends B\n" ++
        "    ? C\n" ++
        "    :\n" ++
        "          | T[K]\n" ++
        "          | (T[K] extends any\n" ++
        "                ? FixtureFn<T, K, Omit<ExtraContext, Exclude<keyof T, " ++
        "K>>, MoreMoreMore>\n" ++
        "                : never);\n";

    const source = "type F<T> = A extends B\n" ++
        "    ? C\n" ++
        "    :\n" ++
        "          | D\n" ++
        "          | (E extends F ? G : H);\n";

    const wanted = "type F<T> = A extends B ? C : D | (E extends F ? G : H);\n";

    try expect_formatted(&.{ .source = kept, .wanted = kept });
    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a block comment before a template value keeps it on the key's line" {
    const source = "const files = {\n" ++
        "  \"basic.test.ts\": /* ts */ `\n" ++
        "    test(\"x\", () => {})\n" ++
        "  `,\n" ++
        "  \"other.ts\": `\n" ++
        "    plain\n" ++
        "  `,\n" ++
        "}\n";

    const wanted = "const files = {\n" ++
        "    \"basic.test.ts\": /* ts */ `\n" ++
        "    test(\"x\", () => {})\n" ++
        "  `,\n" ++
        "    \"other.ts\": `\n" ++
        "    plain\n" ++
        "  `,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a default import named like a declaration word heads no body" {
    const kept = "import module, { createRequire, isBuiltin } from \"node:module\";\n" ++
        "import namespace, { a } from \"x\";\n";

    try expect_formatted(&.{ .source = kept, .wanted = kept });
}

test "an index signature or commented mapped type key takes no trailing comma" {
    const source = "type T = {\n    [\n        k: string\n    ]: number;\n};\n" ++
        "type M<T> = {\n    // c\n    [\n        K in keyof T\n    ]: T[K];\n};\n";

    const wanted = "type T = {\n    [k: string]: number;\n};\n" ++
        "type M<T> = {\n    // c\n    [K in keyof T]: T[K];\n};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a comment after a keyof opening parenthesis follows the keyword and settles" {
    const source = "type K<T> = keyof (\n    // c\n    T\n);\n";
    const wanted = "type K<T> = keyof // c\nT;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a jsx element in extends or optional chaining keeps its parentheses" {
    const source = "class A extends (<div />) {}\n" ++
        "const x = (<div />)?.props;\n";

    const wanted = "class A extends (<div />) {}\n" ++
        "const x = (<div />)?.props;\n";

    try expect_formatted_tsx(&.{ .source = source, .wanted = wanted });
    try expect_formatted_tsx(&.{ .source = wanted, .wanted = wanted });
}

test "a one-line declare global block expands its members" {
    const source = "export {};\n" ++
        "declare global { interface Window { x: number } }\n" ++
        "declare global { var x: number }\n" ++
        "declare global {}\n";

    const wanted = "export {};\n" ++
        "declare global {\n    interface Window {\n        x: number;\n    }\n}\n" ++
        "declare global {\n    var x: number;\n}\n" ++
        "declare global {}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "biome-ignore format suppresses a tsx child element" {
    const source = "const x = (\n" ++
        "    <div>\n" ++
        "        {/* biome-ignore format: keep */}\n" ++
        "        <span   a = \"1\">  hi  </span>\n" ++
        "        <span   b = \"2\" />\n" ++
        "    </div>\n" ++
        ");\n";

    const wanted = "const x = (\n" ++
        "    <div>\n" ++
        "        {/* biome-ignore format: keep */}\n" ++
        "        <span   a = \"1\">  hi  </span>\n" ++
        "        <span b=\"2\" />\n" ++
        "    </div>\n" ++
        ");\n";

    try expect_formatted_tsx(&.{ .source = source, .wanted = wanted });
    try expect_formatted_tsx(&.{ .source = wanted, .wanted = wanted });
}

test "comments and breaks inside an import type stay inside its parentheses" {
    const source = "type T = import( // c\n\"a\");\n" ++
        "type U = typeof import( // c\n\"a\");\n" ++
        "type V = import( // c\n\"a\").B;\n" ++
        "let x: typeof import( // c\n\"a\");\n" ++
        "type W = import(/* 15 */\"a\"\n);\n" ++
        "type W2 = import(\n/* 15 */\"a\"\n);\n" ++
        "type U2 = import( /* 15 */ \"a\");\n" ++
        "type Z = import(\n// c\n\"a\");\n" ++
        "function f() {\n" ++
        "    type A = import( // c\n" ++
        "    \"a\");\n" ++
        "}\n";

    const wanted = "type T = import(// c\n\"a\");\n" ++
        "type U = typeof import(// c\n\"a\");\n" ++
        "type V = import(// c\n\"a\").B;\n" ++
        "let x: typeof import(// c\n\"a\");\n" ++
        "type W = import(/* 15 */ \"a\");\n" ++
        "type W2 = import(/* 15 */ \"a\");\n" ++
        "type U2 = import(/* 15 */ \"a\");\n" ++
        "type Z = import(// c\n\"a\");\n" ++
        "function f() {\n" ++
        "    type A = import(// c\n" ++
        "    \"a\");\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a line comment before a typescript interface or typed function brace moves inside" {
    const source = "interface I // c\n{\n    a: number;\n}\n" ++
        "function f(): void // c\n{\n    b();\n}\n";

    const wanted = "interface I {\n    // c\n    a: number;\n}\n" ++
        "function f(): void {\n    // c\n    b();\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "catch with a type annotation collapses source line breaks" {
    const source = "try {} catch (\nerr: unknown) {}\n";
    const wanted = "try {\n} catch (err: unknown) {}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "readonly parenthesized arrays and construct signatures keep their spacing" {
    const readonly_cases = "type A = readonly (keyof T)[];\n" ++
        "function f(a: readonly (string | number)[]) {}\n";

    const construct_let = "let x: { new (): T };\n";

    const construct_declare = "interface X {}\n" ++
        "declare const X: { new (props: P): X; prototype: X };\n" ++
        "declare const Y: { new (props: P): T; prototype: T };\n";

    try expect_formatted(&.{ .source = readonly_cases, .wanted = readonly_cases });
    try expect_formatted(&.{ .source = construct_let, .wanted = construct_let });
    try expect_formatted(&.{ .source = construct_declare, .wanted = construct_declare });
}

test "a union in an arrow parameter on the right of an assignment breaks" {
    const source =
        "const f = (options: ClassSerializerContextOptions | " ++
        "StandardSchemaSerializerContextOptions | Other) => 1;\n" ++
        "const g = (options: | A | B) => 1;\n" ++
        "type F = (options: ClassSerializerContextOptions | " ++
        "StandardSchemaSerializerContextOptions | Other) => 1;\n" ++
        "const o = { f: (options: ClassSerializerContextOptions | " ++
        "StandardSchemaSerializerContextOptions | Other) => 1 };\n";

    const wanted =
        "const f = (\n" ++
        "    options:\n" ++
        "        | ClassSerializerContextOptions\n" ++
        "        | StandardSchemaSerializerContextOptions\n" ++
        "        | Other,\n" ++
        ") => 1;\n" ++
        "const g = (options: A | B) => 1;\n" ++
        "type F = (\n" ++
        "    options:\n" ++
        "        | ClassSerializerContextOptions\n" ++
        "        | StandardSchemaSerializerContextOptions\n" ++
        "        | Other,\n" ++
        ") => 1;\n" ++
        "const o = {\n" ++
        "    f: (\n" ++
        "        options:\n" ++
        "            | ClassSerializerContextOptions\n" ++
        "            | StandardSchemaSerializerContextOptions\n" ++
        "            | Other,\n" ++
        "    ) => 1,\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a union in a parenthesized arrow parameter breaks and drops a fitting leading bar" {
    const source =
        "x = ((...args: [createEvents: Context, options?: U] | " ++
        "[c: Context, events: WSEvents<T>, opts?: U]) => 1) as X;\n" ++
        "function g() {\n" ++
        "    return ((...args: | [a: A] | [b: B]) => 1) as X;\n" ++
        "}\n";

    const wanted =
        "x = ((\n" ++
        "    ...args:\n" ++
        "        | [createEvents: Context, options?: U]\n" ++
        "        | [c: Context, events: WSEvents<T>, opts?: U]\n" ++
        ") => 1) as X;\n" ++
        "function g() {\n" ++
        "    return ((...args: [a: A] | [b: B]) => 1) as X;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a union as a type parameter default breaks and drops a fitting leading bar" {
    const source =
        "function f<T = N.Function | N.TSDeclareMethod | N.TSDeclareFunction | " ++
        "N.ClassPrivateMethod | Foo>() {}\n" ++
        "function g<T = | A | B>() {}\n" ++
        "function veryLongFunctionNameHereThatMakesTheHeaderTooLong<" ++
        "T = MemberOne | MemberTwo | MemberThree>() {}\n" ++
        "type X<T = N.Function | N.TSDeclareMethod | N.TSDeclareFunction | " ++
        "N.ClassPrivateMethod | Foo> = T;\n";

    const wanted =
        "function f<\n" ++
        "    T =\n" ++
        "        | N.Function\n" ++
        "        | N.TSDeclareMethod\n" ++
        "        | N.TSDeclareFunction\n" ++
        "        | N.ClassPrivateMethod\n" ++
        "        | Foo,\n" ++
        ">() {}\n" ++
        "function g<T = A | B>() {}\n" ++
        "function veryLongFunctionNameHereThatMakesTheHeaderTooLong<\n" ++
        "    T = MemberOne | MemberTwo | MemberThree,\n" ++
        ">() {}\n" ++
        "type X<\n" ++
        "    T =\n" ++
        "        | N.Function\n" ++
        "        | N.TSDeclareMethod\n" ++
        "        | N.TSDeclareFunction\n" ++
        "        | N.ClassPrivateMethod\n" ++
        "        | Foo,\n" ++
        "> = T;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a fitting type alias union drops its leading bar" {
    const source = "type U = | A | B;\ntype V = | \"a\" | \"b\" | \"c\";\n";
    const wanted = "type U = A | B;\ntype V = \"a\" | \"b\" | \"c\";\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an object return type before a union bar expands when the full return overflows" {
    const source =
        "function f(\n" ++
        "    a: string,\n" ++
        "): { offset: number; templateName: string; isDirective: boolean; " ++
        "overrideKind?: string } | null {\n" ++
        "    return null;\n" ++
        "}\n" ++
        "function g(\n" ++
        "    a: string,\n" ++
        "): Promise<{ frame: Frame; info: SelectorInfo; frameVisible: boolean; " ++
        "result: R } | null> {\n" ++
        "    return null as any;\n" ++
        "}\n" ++
        "function h(\n" ++
        "    a: string,\n" ++
        "): Promise<{ actual: DecodedImage; buffer: Buffer<ArrayBufferLike>; " ++
        "retries: number } | null> {\n" ++
        "    return null as any;\n" ++
        "}\n";

    const wanted =
        "function f(a: string): {\n" ++
        "    offset: number;\n" ++
        "    templateName: string;\n" ++
        "    isDirective: boolean;\n" ++
        "    overrideKind?: string;\n" ++
        "} | null {\n" ++
        "    return null;\n" ++
        "}\n" ++
        "function g(a: string): Promise<{\n" ++
        "    frame: Frame;\n" ++
        "    info: SelectorInfo;\n" ++
        "    frameVisible: boolean;\n" ++
        "    result: R;\n" ++
        "} | null> {\n" ++
        "    return null as any;\n" ++
        "}\n" ++
        "function h(a: string): Promise<{\n" ++
        "    actual: DecodedImage;\n" ++
        "    buffer: Buffer<ArrayBufferLike>;\n" ++
        "    retries: number;\n" ++
        "} | null> {\n" ++
        "    return null as any;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an intersection or union before a parameter default counts the default width" {
    const source =
        "function scrollIntoViewIfNeeded(\n" ++
        "    options: channels.ElementHandleScrollIntoViewIfNeededOptionsLong & " ++
        "TimeoutOptions = {},\n" ++
        ") {}\n" ++
        "const f = (options: channels.ElementHandleScrollIntoViewIfNeededOptionsLong & " ++
        "TimeoutOptions = {}) => {};\n" ++
        "function scrollUnion(" ++
        "options: ElementHandleScrollIntoViewIfNeededOptionsXYZWABCDEFGH | " ++
        "TimeoutOptions = {}) {}\n" ++
        "const g = (options: ElementHandleScrollIntoViewIfNeededOptionsXYZWABCDEFGH | " ++
        "TimeoutOptions = {}) => {};\n";

    const wanted =
        "function scrollIntoViewIfNeeded(\n" ++
        "    options: channels.ElementHandleScrollIntoViewIfNeededOptionsLong &\n" ++
        "        TimeoutOptions = {},\n" ++
        ") {}\n" ++
        "const f = (\n" ++
        "    options: channels.ElementHandleScrollIntoViewIfNeededOptionsLong &\n" ++
        "        TimeoutOptions = {},\n" ++
        ") => {};\n" ++
        "function scrollUnion(\n" ++
        "    options:\n" ++
        "        | ElementHandleScrollIntoViewIfNeededOptionsXYZWABCDEFGH\n" ++
        "        | TimeoutOptions = {},\n" ++
        ") {}\n" ++
        "const g = (\n" ++
        "    options:\n" ++
        "        | ElementHandleScrollIntoViewIfNeededOptionsXYZWABCDEFGH\n" ++
        "        | TimeoutOptions = {},\n" ++
        ") => {};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a conditional type as a type parameter default breaks before question and colon" {
    const source =
        "export function defineComponent<\n" ++
        "    ResolvedEmits = {} extends RuntimeEmitsOptions ? " ++
        "TypeEmitsToOptions<TypeEmits> : RuntimeEmitsOptions,\n" ++
        ">() {}\n" ++
        "export function defineConstrained<\n" ++
        "    ResolvedEmits extends EmitsOptions = {} extends RuntimeEmitsOptions ? " ++
        "TypeEmitsToOptions<TypeEmits> : RuntimeEmitsOptions,\n" ++
        ">() {}\n";

    const wanted =
        "export function defineComponent<\n" ++
        "    ResolvedEmits = {} extends RuntimeEmitsOptions\n" ++
        "        ? TypeEmitsToOptions<TypeEmits>\n" ++
        "        : RuntimeEmitsOptions,\n" ++
        ">() {}\n" ++
        "export function defineConstrained<\n" ++
        "    ResolvedEmits extends EmitsOptions = {} extends RuntimeEmitsOptions\n" ++
        "        ? TypeEmitsToOptions<TypeEmits>\n" ++
        "        : RuntimeEmitsOptions,\n" ++
        ">() {}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an object return type with a member line break collapses stably in one pass" {
    const source =
        "function genDestructuredDefaultValue(" ++
        "ctx: TypeResolveContext, key: string, inferredType?: string[]" ++
        "): { valueString: string\nneedSkipFactory: boolean } | undefined {\n" ++
        "    return undefined;\n" ++
        "}\n";

    const wanted =
        "function genDestructuredDefaultValue(\n" ++
        "    ctx: TypeResolveContext,\n" ++
        "    key: string,\n" ++
        "    inferredType?: string[],\n" ++
        "): { valueString: string; needSkipFactory: boolean } | undefined {\n" ++
        "    return undefined;\n" ++
        "}\n";

    const expanded =
        "function genDestructuredDefaultValue(\n" ++
        "    ctx: TypeResolveContext,\n" ++
        "    key: string,\n" ++
        "    inferredType?: string[],\n" ++
        "):\n" ++
        "    | {\n" ++
        "          valueString: string;\n" ++
        "          needSkipFactory: boolean;\n" ++
        "      }\n" ++
        "    | undefined {\n" ++
        "    return undefined;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
    try expect_formatted(&.{ .source = expanded, .wanted = expanded });
}

test "a cast union inside a conditional branch breaks at its pending indent" {
    const source =
        "const value = index === -1 ? localRefExtractor(tNode as TElementNode | " ++
        "TContainerNode | TElementContainerNodeLongerName1234, viewData) : viewData[index];\n";

    const wanted =
        "const value =\n" ++
        "    index === -1\n" ++
        "        ? localRefExtractor(\n" ++
        "              tNode as\n" ++
        "                  | TElementNode\n" ++
        "                  | TContainerNode\n" ++
        "                  | TElementContainerNodeLongerName1234,\n" ++
        "              viewData,\n" ++
        "          )\n" ++
        "        : viewData[index];\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "unions inside deeply chained conditional types break at their pending indent" {
    const source =
        "type X<T> = [T] extends [A0] ? B : [T] extends [A1] ? B : [T] extends [A2] ? B : " ++
        "[T] extends [A3] ? B : [T] extends [A4] ? B : [T] extends [A5] ? B : " ++
        "[T] extends [A6] ? B : [T] extends [A7] ? B : [T] extends [A8] ? B : " ++
        "[T] extends [A9] ? B : [T] extends [A10] ? B : [T] extends [A11] ? B : " ++
        "[T] extends [A12] ? FormControl<Exclude<U, ValidatorConfig | " ++
        "PermissiveAbstractControlOptions> | N> : FormControl<T | N>;\n";

    const wanted =
        "type X<T> = [T] extends [A0]\n" ++
        "    ? B\n" ++
        "    : [T] extends [A1]\n" ++
        "      ? B\n" ++
        "      : [T] extends [A2]\n" ++
        "        ? B\n" ++
        "        : [T] extends [A3]\n" ++
        "          ? B\n" ++
        "          : [T] extends [A4]\n" ++
        "            ? B\n" ++
        "            : [T] extends [A5]\n" ++
        "              ? B\n" ++
        "              : [T] extends [A6]\n" ++
        "                ? B\n" ++
        "                : [T] extends [A7]\n" ++
        "                  ? B\n" ++
        "                  : [T] extends [A8]\n" ++
        "                    ? B\n" ++
        "                    : [T] extends [A9]\n" ++
        "                      ? B\n" ++
        "                      : [T] extends [A10]\n" ++
        "                        ? B\n" ++
        "                        : [T] extends [A11]\n" ++
        "                          ? B\n" ++
        "                          : [T] extends [A12]\n" ++
        "                            ? FormControl<\n" ++
        "                                  | Exclude<\n" ++
        "                                        U,\n" ++
        "                                        | ValidatorConfig\n" ++
        "                                        | PermissiveAbstractControlOptions\n" ++
        "                                    >\n" ++
        "                                  | N\n" ++
        "                              >\n" ++
        "                            : FormControl<T | N>;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "type arguments nested past 32 levels break every level" {
    const gpa = std.testing.allocator;
    const depth: u32 = 40;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var wanted: std.ArrayList(u8) = .empty;
    defer wanted.deinit(gpa);

    try source.appendSlice(gpa, "type R<T extends readonly any[]> = ");

    for (0..depth) |_| {
        try source.appendSlice(gpa, "_R<T, ");
    }

    try source.appendSlice(gpa, "readonly []");

    for (0..depth) |_| {
        try source.append(gpa, '>');
    }

    try source.appendSlice(gpa, ";\n");
    try wanted.appendSlice(gpa, "type R<T extends readonly any[]> = _R<\n");

    for (1..depth) |level| {
        try wanted.appendNTimes(gpa, ' ', level * 4);
        try wanted.appendSlice(gpa, "T,\n");
        try wanted.appendNTimes(gpa, ' ', level * 4);
        try wanted.appendSlice(gpa, "_R<\n");
    }

    try wanted.appendNTimes(gpa, ' ', depth * 4);
    try wanted.appendSlice(gpa, "T,\n");
    try wanted.appendNTimes(gpa, ' ', depth * 4);
    try wanted.appendSlice(gpa, "readonly []\n");

    var level = depth;

    while (level > 1) {
        level -= 1;

        try wanted.appendNTimes(gpa, ' ', level * 4);
        try wanted.appendSlice(gpa, ">\n");
    }

    try wanted.appendSlice(gpa, ">;\n");

    try expect_formatted(&.{ .source = source.items, .wanted = wanted.items });
    try expect_formatted(&.{ .source = wanted.items, .wanted = wanted.items });
}

test "a union in an angle bracket type assertion breaks with leading bars" {
    const source =
        "const stillTooLong2 = <PermissionsChecker<object> | undefined | number | " ++
        "string | boolean | null | never | objectXY>(<any>permissions);\n" ++
        "const fitCast = < | A | B>y;\n";

    const wanted =
        "const stillTooLong2 = <\n" ++
        "    | PermissionsChecker<object>\n" ++
        "    | undefined\n" ++
        "    | number\n" ++
        "    | string\n" ++
        "    | boolean\n" ++
        "    | null\n" ++
        "    | never\n" ++
        "    | objectXY\n" ++
        ">(<any>permissions);\n" ++
        "const fitCast = <A | B>y;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a union as the sole element of a tuple type breaks with leading bars" {
    const source =
        "type A = [AAAAAAAAAAAAAAAAAAAAAA | BBBBBBBBBBBBBBBBBBBBBB | " ++
        "CCCCCCCCCCCCCCCCCCCCCC | DDDDDDDDDDDDDDDDDDDDDD];\n" ++
        "type B = [ | AAAAAAAAAAAAAAAAAAAAAA | BBBBBBBBBBBBBBBBBBBBBB | " ++
        "CCCCCCCCCCCCCCCCCCCCCC | DDDDDDDDDDDDDDDDDDDDDD];\n" ++
        "type C = [ | A | B];\n";

    const wanted =
        "type A = [\n" ++
        "    | AAAAAAAAAAAAAAAAAAAAAA\n" ++
        "    | BBBBBBBBBBBBBBBBBBBBBB\n" ++
        "    | CCCCCCCCCCCCCCCCCCCCCC\n" ++
        "    | DDDDDDDDDDDDDDDDDDDDDD,\n" ++
        "];\n" ++
        "type B = [\n" ++
        "    | AAAAAAAAAAAAAAAAAAAAAA\n" ++
        "    | BBBBBBBBBBBBBBBBBBBBBB\n" ++
        "    | CCCCCCCCCCCCCCCCCCCCCC\n" ++
        "    | DDDDDDDDDDDDDDDDDDDDDD,\n" ++
        "];\n" ++
        "type C = [A | B];\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an intersection ending in an empty object type keeps its type argument list intact" {
    const source =
        "type E = { m(): C<Readonly<v.E<{}>> | v.Slot<any> | VNode<v.N, v.R, {}>[] | " ++
        "{ d: () => VNode<{}>[] }, unknown, {}, {}, v.Mixin, v.Mixin, {}, " ++
        "v.Props & v.Allowed & {}, {}, {}, {}> };\n" ++
        "type F = C<Readonly<v.E<{}>> | v.Slot<any> | VNode<v.N, v.R, {}>[] | " ++
        "{ d: () => VNode<{}>[] }, unknown, {}, {}, v.Mixin, v.Mixin, {}, " ++
        "v.Props & v.Allowed & {}, {}, {}, {}>;\n";

    const wanted =
        "type E = {\n" ++
        "    m(): C<\n" ++
        "        | Readonly<v.E<{}>>\n" ++
        "        | v.Slot<any>\n" ++
        "        | VNode<v.N, v.R, {}>[]\n" ++
        "        | { d: () => VNode<{}>[] },\n" ++
        "        unknown,\n" ++
        "        {},\n" ++
        "        {},\n" ++
        "        v.Mixin,\n" ++
        "        v.Mixin,\n" ++
        "        {},\n" ++
        "        v.Props & v.Allowed & {},\n" ++
        "        {},\n" ++
        "        {},\n" ++
        "        {}\n" ++
        "    >;\n" ++
        "};\n" ++
        "type F = C<\n" ++
        "    Readonly<v.E<{}>> | v.Slot<any> | VNode<v.N, v.R, {}>[] | " ++
        "{ d: () => VNode<{}>[] },\n" ++
        "    unknown,\n" ++
        "    {},\n" ++
        "    {},\n" ++
        "    v.Mixin,\n" ++
        "    v.Mixin,\n" ++
        "    {},\n" ++
        "    v.Props & v.Allowed & {},\n" ++
        "    {},\n" ++
        "    {},\n" ++
        "    {}\n" ++
        ">;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an annotated arrow declaration breaks its type arguments before the arrow" {
    const source =
        "export const CopyToClipboardContainer: React.FunctionComponent<" ++
        "CopyToClipboardContainerProps> = ({ children, value }) => { return 1; };\n" ++
        "export const CopyToClipboardContainer2: React.FunctionComponent<" ++
        "CopyToClipboardContainerProps> = (props) => { return 1; };\n" ++
        "export const CopyToClipboardContainer3: React.FunctionComponent<" ++
        "CopyToClipboardContainerProps> = () => 1;\n" ++
        "let CopyToClipboardContainerLonger: React.FunctionComponent<" ++
        "CopyToClipboardContainerProps> = async ({ children, value }) => { return 1; };\n" ++
        "const CopyToClipboardContainer4: React.FunctionComponent<" ++
        "CopyToClipboardContainerProps> = (a) => (b) => { return 1; };\n" ++
        "const CopyToClipboardContainer5: React.FunctionComponent<" ++
        "CopyToClipboardContainerProps> = someLongValueHere;\n" ++
        "const Foo: React.FunctionComponent<Props> = () => " ++
        "someVeryLongExpressionThatExceedsLineWidth();\n" ++
        "class C {\n" ++
        "    CopyToClipboardContainer: React.FunctionComponent<" ++
        "CopyToClipboardContainerProps> = () => 1;\n" ++
        "}\n";

    const wanted =
        "export const CopyToClipboardContainer: React.FunctionComponent<\n" ++
        "    CopyToClipboardContainerProps\n" ++
        "> = ({ children, value }) => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "export const CopyToClipboardContainer2: React.FunctionComponent<\n" ++
        "    CopyToClipboardContainerProps\n" ++
        "> = (props) => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "export const CopyToClipboardContainer3: React.FunctionComponent<\n" ++
        "    CopyToClipboardContainerProps\n" ++
        "> = () => 1;\n" ++
        "let CopyToClipboardContainerLonger: React.FunctionComponent<\n" ++
        "    CopyToClipboardContainerProps\n" ++
        "> = async ({ children, value }) => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "const CopyToClipboardContainer4: React.FunctionComponent<\n" ++
        "    CopyToClipboardContainerProps\n" ++
        "> = (a) => (b) => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "const CopyToClipboardContainer5: React.FunctionComponent<" ++
        "CopyToClipboardContainerProps> =\n" ++
        "    someLongValueHere;\n" ++
        "const Foo: React.FunctionComponent<Props> = () =>\n" ++
        "    someVeryLongExpressionThatExceedsLineWidth();\n" ++
        "class C {\n" ++
        "    CopyToClipboardContainer: React.FunctionComponent<" ++
        "CopyToClipboardContainerProps> =\n" ++
        "        () => 1;\n" ++
        "}\n";

    try expect_formatted_tsx(&.{ .source = source, .wanted = wanted });
    try expect_formatted_tsx(&.{ .source = wanted, .wanted = wanted });
}

test "a literal value stays on equals after hugged generic and empty array types" {
    const p68 = "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx";
    const p65 = "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx";
    const p61 = "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxx";

    const source = "const a" ++ p68 ++ ": T<Aaa> = 1;\n" ++
        "const b" ++ p65 ++ ": T<Aaa> = false;\n" ++
        "const c" ++ p61 ++ ": T<Aaa> = class {};\n" ++
        "const d" ++ p68 ++ ": T[] = true;\n" ++
        "const e" ++ p61 ++ ": T<Aaa, Bbb> = true;\n";

    const wanted = "const a" ++ p68 ++ ": T<Aaa> = 1;\n" ++
        "const b" ++ p65 ++ ": T<Aaa> = false;\n" ++
        "const c" ++ p61 ++ ": T<Aaa> = class {};\n" ++
        "const d" ++ p68 ++ ": T[] = true;\n" ++
        "const e" ++ p61 ++ ": T<Aaa, Bbb> =\n    true;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an arrow with a sole object pattern breaks the pattern before a union return type" {
    const source =
        "const appendStyleLongerNameForTheTest = ({ buffer, context }): " ++
        "Promise<string> | undefined => { return 1; };\n" ++
        "const appendStyleLongerNameForTh = ({ buffer, context }): " ++
        "Promise<string> | undefined => 1;\n" ++
        "const appendStyleLongerNameForThe = ({ buffer, context }): " ++
        "Promise<string> | undefined => 1;\n" ++
        "const appendStyleLongerNameForTheTest2 = ([buffer, context]): " ++
        "Promise<string> | undefined => { return 1; };\n" ++
        "const obj = {\n" ++
        "    appendStyleLongerNameForTheTest: ({ buffer, context }): " ++
        "Promise<string> | undefined => {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        "};\n" ++
        "register(longFunctionNameHereExtraLong, ({ buffer, context }): " ++
        "Promise<string> | undefined => {\n" ++
        "    return 1;\n" ++
        "});\n";

    const wanted =
        "const appendStyleLongerNameForTheTest = ({\n" ++
        "    buffer,\n" ++
        "    context,\n" ++
        "}): Promise<string> | undefined => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "const appendStyleLongerNameForTh = ({ buffer, context }): " ++
        "Promise<string> | undefined =>\n" ++
        "    1;\n" ++
        "const appendStyleLongerNameForThe = ({\n" ++
        "    buffer,\n" ++
        "    context,\n" ++
        "}): Promise<string> | undefined => 1;\n" ++
        "const appendStyleLongerNameForTheTest2 = ([buffer, context]):\n" ++
        "    | Promise<string>\n" ++
        "    | undefined => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "const obj = {\n" ++
        "    appendStyleLongerNameForTheTest: ({\n" ++
        "        buffer,\n" ++
        "        context,\n" ++
        "    }): Promise<string> | undefined => {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        "};\n" ++
        "register(\n" ++
        "    longFunctionNameHereExtraLong,\n" ++
        "    ({ buffer, context }): Promise<string> | undefined => {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        ");\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an annotated arrow with a union return type breaks its left generic first" {
    const source =
        "const CopyToClipboardContainer: React.FunctionComponent<" ++
        "CopyToClipboardContainerProps> = ({ children, value }): JSX.Element | null => {\n" ++
        "    return null;\n" ++
        "};\n";

    const wanted =
        "const CopyToClipboardContainer: React.FunctionComponent<\n" ++
        "    CopyToClipboardContainerProps\n" ++
        "> = ({ children, value }): JSX.Element | null => {\n" ++
        "    return null;\n" ++
        "};\n";

    try expect_formatted_tsx(&.{ .source = source, .wanted = wanted });
    try expect_formatted_tsx(&.{ .source = wanted, .wanted = wanted });
}

test "a non-sole typed object pattern parameter breaks the pattern first" {
    const source =
        "function f({ test, result, anchor }: { test?: TestCase | TestCaseSummary; " ++
        "result?: TestResult | TestResultSummary; anchor?: string }, " ++
        "searchParams: URLSearchParams) {}\n" ++
        "function g({ test, result, anchor }: { test?: string; result?: string; " ++
        "anchor?: string; x?: number }, searchParams: URLSearchParams) {}\n" ++
        "function h(searchParams: URLSearchParams, { test, result, anchor }: " ++
        "{ test?: string; result?: string; anchor?: string; x?: number }) {}\n" ++
        "function i({ test, result, anchor }: " ++
        "VeryLongTypeNameHereThatMakesTheSingleParameterExceed88Columns, " ++
        "searchParams: URLSearchParams) {}\n" ++
        "function j(\n    { a, b }: {\n        a: number;\n        b: number;\n    },\n" ++
        "    c: string,\n) {}\n" ++
        "function k(\n    {\n        a,\n        b,\n    }: { a: number; b: number },\n" ++
        "    c: string,\n) {}\n";

    const wanted =
        "function f(\n" ++
        "    {\n" ++
        "        test,\n" ++
        "        result,\n" ++
        "        anchor,\n" ++
        "    }: {\n" ++
        "        test?: TestCase | TestCaseSummary;\n" ++
        "        result?: TestResult | TestResultSummary;\n" ++
        "        anchor?: string;\n" ++
        "    },\n" ++
        "    searchParams: URLSearchParams,\n" ++
        ") {}\n" ++
        "function g(\n" ++
        "    {\n" ++
        "        test,\n" ++
        "        result,\n" ++
        "        anchor,\n" ++
        "    }: { test?: string; result?: string; anchor?: string; x?: number },\n" ++
        "    searchParams: URLSearchParams,\n" ++
        ") {}\n" ++
        "function h(\n" ++
        "    searchParams: URLSearchParams,\n" ++
        "    {\n" ++
        "        test,\n" ++
        "        result,\n" ++
        "        anchor,\n" ++
        "    }: { test?: string; result?: string; anchor?: string; x?: number },\n" ++
        ") {}\n" ++
        "function i(\n" ++
        "    {\n" ++
        "        test,\n" ++
        "        result,\n" ++
        "        anchor,\n" ++
        "    }: VeryLongTypeNameHereThatMakesTheSingleParameterExceed88Columns,\n" ++
        "    searchParams: URLSearchParams,\n" ++
        ") {}\n" ++
        "function j(\n" ++
        "    {\n" ++
        "        a,\n" ++
        "        b,\n" ++
        "    }: {\n" ++
        "        a: number;\n" ++
        "        b: number;\n" ++
        "    },\n" ++
        "    c: string,\n" ++
        ") {}\n" ++
        "function k({ a, b }: { a: number; b: number }, c: string) {}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a member chain inside a jsx handler breaks when wide" {
    const source =
        "const x = <div><div><div><div><div><div><div><div>" ++
        "<input onChange={() => { const configFile = " ++
        "testModelWithLongerName?.configuration?.configFileName; }} />" ++
        "</div></div></div></div></div></div></div></div>;\n";

    const wanted =
        "const x = (\n" ++
        "    <div>\n" ++
        "        <div>\n" ++
        "            <div>\n" ++
        "                <div>\n" ++
        "                    <div>\n" ++
        "                        <div>\n" ++
        "                            <div>\n" ++
        "                                <div>\n" ++
        "                                    <input\n" ++
        "                                        onChange={() => {\n" ++
        "                                            const configFile =\n" ++
        "                                                " ++
        "testModelWithLongerName?.configuration\n" ++
        "                                                    ?.configFileName;\n" ++
        "                                        }}\n" ++
        "                                    />\n" ++
        "                                </div>\n" ++
        "                            </div>\n" ++
        "                        </div>\n" ++
        "                    </div>\n" ++
        "                </div>\n" ++
        "            </div>\n" ++
        "        </div>\n" ++
        "    </div>\n" ++
        ");\n";

    try expect_formatted_tsx(&.{ .source = source, .wanted = wanted });
    try expect_formatted_tsx(&.{ .source = wanted, .wanted = wanted });
}

test "a member chain inside a jsx attribute breaks after the expression hole" {
    const source =
        "const y = <div><div><div><div><div><div><div><div>" ++
        "<input value={testModelWithLongerName?.configuration?.configFileName} />" ++
        "</div></div></div></div></div></div></div></div>;\n" ++
        "const z = <div><div><div><div><div>" ++
        "<input value={testModelWithLongerName?.configuration?.configFileName} />" ++
        "</div></div></div></div></div>;\n";

    const wanted =
        "const y = (\n" ++
        "    <div>\n" ++
        "        <div>\n" ++
        "            <div>\n" ++
        "                <div>\n" ++
        "                    <div>\n" ++
        "                        <div>\n" ++
        "                            <div>\n" ++
        "                                <div>\n" ++
        "                                    <input\n" ++
        "                                        value={\n" ++
        "                                            " ++
        "testModelWithLongerName?.configuration\n" ++
        "                                                ?.configFileName\n" ++
        "                                        }\n" ++
        "                                    />\n" ++
        "                                </div>\n" ++
        "                            </div>\n" ++
        "                        </div>\n" ++
        "                    </div>\n" ++
        "                </div>\n" ++
        "            </div>\n" ++
        "        </div>\n" ++
        "    </div>\n" ++
        ");\n" ++
        "const z = (\n" ++
        "    <div>\n" ++
        "        <div>\n" ++
        "            <div>\n" ++
        "                <div>\n" ++
        "                    <div>\n" ++
        "                        <input\n" ++
        "                            value={\n" ++
        "                                testModelWithLongerName?.configuration" ++
        "?.configFileName\n" ++
        "                            }\n" ++
        "                        />\n" ++
        "                    </div>\n" ++
        "                </div>\n" ++
        "            </div>\n" ++
        "        </div>\n" ++
        "    </div>\n" ++
        ");\n";

    try expect_formatted_tsx(&.{ .source = source, .wanted = wanted });
    try expect_formatted_tsx(&.{ .source = wanted, .wanted = wanted });
}

test "a cast array after an arrow argument still hugs as the last argument" {
    const source =
        "function f() {\n" ++
        "    const actions = React.useMemo(() => model?.filteredActions(actionsFilter), " ++
        "[model, actionsFilter] as const);\n" ++
        "}\n";

    const wanted =
        "function f() {\n" ++
        "    const actions = React.useMemo(() => model?.filteredActions(actionsFilter), [\n" ++
        "        model,\n" ++
        "        actionsFilter,\n" ++
        "    ] as const);\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an empty call or non-null assertion before a trailing call breaks after equals" {
    const source =
        "const eventEmittersLongerNameWithMoreLettersForWidth = " ++
        "reflectComponentType()!.outputs.map(({ propName, templateName }) => {});\n" ++
        "const eventEmitters: Observable<NgElementStrategyEvent>[] = " ++
        "reflectComponentType()!.outputs.map(({ propName, templateName }) => {});\n" ++
        "const eventEmitters2LongerNameWithMoreLettersForWidth = " ++
        "reflectComponentType().outputs.map(({ propName, templateName }) => {});\n" ++
        "const eventEmitters3LongerNameWithMoreLettersForWidth = " ++
        "reflectComponentType()!.outputs.map(({ propName, templateName }) => {\n" ++
        "    return propName;\n" ++
        "});\n" ++
        "const eventEmittersShort = " ++
        "reflectComponentType()!.outputs.map(({ propName, templateName }) => {});\n" ++
        "const eventEmittersLongerNameWithMoreLettersFor = " ++
        "reflectComponentType(comp)!.outputs.map(({ propName, templateName }) => {});\n";

    const wanted =
        "const eventEmittersLongerNameWithMoreLettersForWidth =\n" ++
        "    reflectComponentType()!.outputs.map(({ propName, templateName }) => {});\n" ++
        "const eventEmitters: Observable<NgElementStrategyEvent>[] =\n" ++
        "    reflectComponentType()!.outputs.map(({ propName, templateName }) => {});\n" ++
        "const eventEmitters2LongerNameWithMoreLettersForWidth =\n" ++
        "    reflectComponentType().outputs.map(({ propName, templateName }) => {});\n" ++
        "const eventEmitters3LongerNameWithMoreLettersForWidth =\n" ++
        "    reflectComponentType()!.outputs.map(({ propName, templateName }) => {\n" ++
        "        return propName;\n" ++
        "    });\n" ++
        "const eventEmittersShort = reflectComponentType()!.outputs.map(\n" ++
        "    ({ propName, templateName }) => {},\n" ++
        ");\n" ++
        "const eventEmittersLongerNameWithMoreLettersFor = reflectComponentType(\n" ++
        "    comp,\n" ++
        ")!.outputs.map(({ propName, templateName }) => {});\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a broken call after a numeric index breaks after equals under a wide type" {
    const source =
        "const directive: DirectiveNeedsContentChildLonger = " ++
        "view.debugElement.children[0].injector.get(\n" ++
        "    DirectiveNeedsContentChildLonger,\n" ++
        ");\n" ++
        "const directive2: DirectiveNeedsContentChildLonger = " ++
        "view.debugElement.children[0].injector.get(\n" ++
        "    DirectiveNeedsContentChildLonger,\n" ++
        "    otherArg,\n" ++
        ");\n" ++
        "const directive3 = view.debugElement.children[0].injector.get(\n" ++
        "    DirectiveNeedsContentChildLonger,\n" ++
        ");\n" ++
        "const directive4: DirectiveNeedsContentChildLonger = " ++
        "view.debugElement.children[idx].injector.get(\n" ++
        "    DirectiveNeedsContentChildLonger,\n" ++
        ");\n";

    const wanted =
        "const directive: DirectiveNeedsContentChildLonger =\n" ++
        "    view.debugElement.children[0].injector.get(DirectiveNeedsContentChildLonger);\n" ++
        "const directive2: DirectiveNeedsContentChildLonger =\n" ++
        "    view.debugElement.children[0].injector.get(\n" ++
        "        DirectiveNeedsContentChildLonger,\n" ++
        "        otherArg,\n" ++
        "    );\n" ++
        "const directive3 = view.debugElement.children[0].injector.get(\n" ++
        "    DirectiveNeedsContentChildLonger,\n" ++
        ");\n" ++
        "const directive4: DirectiveNeedsContentChildLonger = view.debugElement.children[\n" ++
        "    idx\n" ++
        "].injector.get(DirectiveNeedsContentChildLonger);\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a parenthesized spread operand breaks its call before its operator" {
    const source =
        "function m() {\n" ++
        "    const mod = [...(this.environment.moduleGraph." ++
        "getModulesByFileXXXXXXXXXXXXXXXXXXX(resolved) ?? [])];\n" ++
        "    const modOr = [...(this.environment.moduleGraph." ++
        "getModulesByFileXXXXXXXXXXXXXXXXXXX(resolved) || [])];\n" ++
        "    const modAnd = [...(this.environment.moduleGraph." ++
        "getModulesByFileXXXXXXXXXXXXXXXXXXX(resolved) && [])];\n" ++
        "    const modFit = [...(this.environment.moduleGraph." ++
        "getModulesByFileXXXXXXXXXXXXXXXXXX(resolved) ?? [])];\n" ++
        "}\n" ++
        "const o = {\n" ++
        "    m() {\n" ++
        "        const mod = [...(this.environment.moduleGraph." ++
        "getModulesByFileXXXXXXXXXXXXXXX(resolved) ?? [])];\n" ++
        "        const modWide = [...(this.environment.moduleGraph." ++
        "getModulesByFileXXXXXXXXXXXXXXXXXXXX(resolved) ?? [])];\n" ++
        "        const modFit = [...(this.environment.moduleGraph." ++
        "getModulesByFileXXXXXXXXXXXXXX(resolved) ?? [])];\n" ++
        "    },\n" ++
        "};\n";

    const wanted =
        "function m() {\n" ++
        "    const mod = [\n" ++
        "        ...(this.environment.moduleGraph.getModulesByFileXXXXXXXXXXXXXXXXXXX(\n" ++
        "            resolved,\n" ++
        "        ) ?? []),\n" ++
        "    ];\n" ++
        "    const modOr = [\n" ++
        "        ...(this.environment.moduleGraph.getModulesByFileXXXXXXXXXXXXXXXXXXX(\n" ++
        "            resolved,\n" ++
        "        ) || []),\n" ++
        "    ];\n" ++
        "    const modAnd = [\n" ++
        "        ...(this.environment.moduleGraph.getModulesByFileXXXXXXXXXXXXXXXXXXX(\n" ++
        "            resolved,\n" ++
        "        ) && []),\n" ++
        "    ];\n" ++
        "    const modFit = [\n" ++
        "        ...(this.environment.moduleGraph.getModulesByFileXXXXXXXXXXXXXXXXXX" ++
        "(resolved) ??\n" ++
        "            []),\n" ++
        "    ];\n" ++
        "}\n" ++
        "const o = {\n" ++
        "    m() {\n" ++
        "        const mod = [\n" ++
        "            ...(this.environment.moduleGraph.getModulesByFileXXXXXXXXXXXXXXX(\n" ++
        "                resolved,\n" ++
        "            ) ?? []),\n" ++
        "        ];\n" ++
        "        const modWide = [\n" ++
        "            ...(this.environment.moduleGraph.getModulesByFileXXXXXXXXXXXXXXXXXXXX(\n" ++
        "                resolved,\n" ++
        "            ) ?? []),\n" ++
        "        ];\n" ++
        "        const modFit = [\n" ++
        "            ...(this.environment.moduleGraph.getModulesByFileXXXXXXXXXXXXXX" ++
        "(resolved) ??\n" ++
        "                []),\n" ++
        "        ];\n" ++
        "    },\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an indexed access type joins source breaks" {
    const source =
        "type T = A[\nB\n];\n" ++
        "type U = A[\nB\n][\nC\n];\n";

    const wanted =
        "type T = A[B];\n" ++
        "type U = A[B][C];\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a long element access followed by a property breaks before the dot" {
    const source =
        "const widthAndHeightXYZ = topSnapshotWindowXXXXXXXXXXXXXXXXXXXXXXXXX[" ++
        "\"__playwright_frame_bounding_rects_x\"].viewport;\n" ++
        "const widthAndHeightXYZ2 = topSnapshotWindowXXXXXXXXXXXXXXXXXXXXXXXXX[" ++
        "playwright_frame_bounding_rects_xxxxx].viewport;\n" ++
        "const fit88 = topSnapshotWindowXXXXXXX[" ++
        "\"__playwright_frame_bounding_rects_x\"].viewport;\n" ++
        "const over89 = topSnapshotWindowXXXXXXXX[" ++
        "\"__playwright_frame_bounding_rects_x\"].viewport;\n" ++
        "const o = {\n" ++
        "    k: topSnapshotWindowXXXXXXXXXXXXXXXXXXXXXXXXX[" ++
        "\"__playwright_frame_bounding_rects_x\"].viewport,\n" ++
        "};\n" ++
        "topSnapshotWindowXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX[" ++
        "\"__playwright_frame_bounding_rects_x\"].viewport;\n";

    const wanted =
        "const widthAndHeightXYZ =\n" ++
        "    topSnapshotWindowXXXXXXXXXXXXXXXXXXXXXXXXX[" ++
        "\"__playwright_frame_bounding_rects_x\"]\n" ++
        "        .viewport;\n" ++
        "const widthAndHeightXYZ2 =\n" ++
        "    topSnapshotWindowXXXXXXXXXXXXXXXXXXXXXXXXX[" ++
        "playwright_frame_bounding_rects_xxxxx]\n" ++
        "        .viewport;\n" ++
        "const fit88 = topSnapshotWindowXXXXXXX[" ++
        "\"__playwright_frame_bounding_rects_x\"].viewport;\n" ++
        "const over89 =\n" ++
        "    topSnapshotWindowXXXXXXXX[" ++
        "\"__playwright_frame_bounding_rects_x\"].viewport;\n" ++
        "const o = {\n" ++
        "    k: topSnapshotWindowXXXXXXXXXXXXXXXXXXXXXXXXX[" ++
        "\"__playwright_frame_bounding_rects_x\"]\n" ++
        "        .viewport,\n" ++
        "};\n" ++
        "topSnapshotWindowXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX[\n" ++
        "    \"__playwright_frame_bounding_rects_x\"\n" ++
        "].viewport;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a property chain of eight or more links breaks" {
    const source =
        "xxxxxxxx = NESTED.c0xxxxxx.c1xxxxxx.c2xxxxxx.c3xxxxxx.c4xxxxxx." ++
        "c5xxxxxx.c6xxxxxx.zzzzzzzzzzzzzzzzzzzzzzz;\n" ++
        "x = {\n" ++
        "    original: NESTED_RECORD[0].children[0].children[0].children[0]." ++
        "children[0].children[0].children[0].children[0],\n" ++
        "};\n";

    const wanted =
        "xxxxxxxx =\n" ++
        "    NESTED.c0xxxxxx.c1xxxxxx.c2xxxxxx.c3xxxxxx.c4xxxxxx.c5xxxxxx.c6xxxxxx\n" ++
        "        .zzzzzzzzzzzzzzzzzzzzzzz;\n" ++
        "x = {\n" ++
        "    original:\n" ++
        "        NESTED_RECORD[0].children[0].children[0].children[0].children[0]" ++
        ".children[0]\n" ++
        "            .children[0].children[0],\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a deeply indented parenthesized chained assignment breaks cleanly" {
    const source =
        "if (a) { if (b) { if (c) { if (d) { if (e) { if (f) { if (g) { if (h) { if (i) {\n" ++
        "    const importAcceptedExports = (orderedAcceptedExports[index] =\n" ++
        "new Set<string>());\n" ++
        "} } } } } } } } }\n";

    const wanted =
        "if (a) {\n" ++
        "    if (b) {\n" ++
        "        if (c) {\n" ++
        "            if (d) {\n" ++
        "                if (e) {\n" ++
        "                    if (f) {\n" ++
        "                        if (g) {\n" ++
        "                            if (h) {\n" ++
        "                                if (i) {\n" ++
        "                                    const importAcceptedExports =\n" ++
        "                                        (orderedAcceptedExports[index] =\n" ++
        "                                            new Set<string>());\n" ++
        "                                }\n" ++
        "                            }\n" ++
        "                        }\n" ++
        "                    }\n" ++
        "                }\n" ++
        "            }\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "non-null calls, class keywords after operators, and long async arrow settle" {
    const source =
        "class X extends Base {\n" ++
        "    private readonly _visibleSessions = observableValue<\n" ++
        "        readonly (IActiveSession | undefined)[]\n" ++
        "    >(this, [undefined]);\n" ++
        "    override readonly model =\n" ++
        "        new (class extends mock<IChatWidget>() {\n" ++
        "            override input = 1;\n" ++
        "        })();\n" ++
        "    register() {\n" ++
        "        if (eventHandle !== undefined) {\n" ++
        "            subscription = provider.onDidChangeCellStatusBarItems!(_ => " ++
        "this._notebookProxy.$emitCellStatusBarEvent(eventHandle));\n" ++
        "        }\n" ++
        "        part.addDisposable!(toDisposable(() => {\n" ++
        "            return 1;\n" ++
        "        }));\n" ++
        "    }\n" ++
        "}\n";

    const wanted =
        "class X extends Base {\n" ++
        "    private readonly _visibleSessions = observableValue<\n" ++
        "        readonly (IActiveSession | undefined)[]\n" ++
        "    >(this, [undefined]);\n" ++
        "    override readonly model = new (class extends mock<IChatWidget>() {\n" ++
        "        override input = 1;\n" ++
        "    })();\n" ++
        "    register() {\n" ++
        "        if (eventHandle !== undefined) {\n" ++
        "            subscription = provider.onDidChangeCellStatusBarItems!((_) =>\n" ++
        "                this._notebookProxy.$emitCellStatusBarEvent(eventHandle),\n" ++
        "            );\n" ++
        "        }\n" ++
        "        part.addDisposable!(\n" ++
        "            toDisposable(() => {\n" ++
        "                return 1;\n" ++
        "            }),\n" ++
        "        );\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "an array literal inside a jsx attribute hole is not a computed property key" {
    const source =
        "const x = (\n" ++
        "    <Foo\n" ++
        "        a={[\n" ++
        "            {\n" ++
        "                id: \"response\",\n" ++
        "            },\n" ++
        "        ]}\n" ++
        "    />\n" ++
        ");\n" ++
        "const y = (\n" ++
        "    <Foo\n" ++
        "        a={[\n" ++
        "            `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa`,\n" ++
        "            `bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb`,\n" ++
        "        ].join(\"\\n\")}\n" ++
        "    />\n" ++
        ");\n";

    try expect_formatted_tsx(&.{ .source = source, .wanted = source });
}

test "object type in call after class, commented empty union, and union parameter settle" {
    const source =
        "class C {\n" ++
        "    x = 1;\n" ++
        "}\n" ++
        "registerSingleton(\n" ++
        "    IAgentHostService,\n" ++
        "    WorkbenchAgentHostService as unknown as " ++
        "{ new(...args: unknown[]): IAgentHostService },\n" ++
        "    InstantiationType.Delayed,\n" ++
        ");\n" ++
        "type a1 = (\n" ++
        "  a:  | {//\n" ++
        "      }\n" ++
        "    | {//\n" ++
        "      },\n" ++
        ") => void;\n" ++
        "const getLastSymbolRename = (args: { lastSymbolRename?: Range } | undefined): " ++
        "Range | undefined => {\n" ++
        "    return undefined;\n" ++
        "};\n" ++
        "abstract class A {\n" ++
        "    abstract f(\n" ++
        "        a: number,\n" ++
        "        ...rest: string[] // c\n" ++
        "    ): void;\n" ++
        "}\n";

    const wanted =
        "class C {\n" ++
        "    x = 1;\n" ++
        "}\n" ++
        "registerSingleton(\n" ++
        "    IAgentHostService,\n" ++
        "    WorkbenchAgentHostService as unknown as {\n" ++
        "        new (...args: unknown[]): IAgentHostService;\n" ++
        "    },\n" ++
        "    InstantiationType.Delayed,\n" ++
        ");\n" ++
        "type a1 = (\n" ++
        "    a:\n" ++
        "        | {\n" ++
        "              //\n" ++
        "          }\n" ++
        "        | {\n" ++
        "              //\n" ++
        "          },\n" ++
        ") => void;\n" ++
        "const getLastSymbolRename = (\n" ++
        "    args: { lastSymbolRename?: Range } | undefined,\n" ++
        "): Range | undefined => {\n" ++
        "    return undefined;\n" ++
        "};\n" ++
        "abstract class A {\n" ++
        "    abstract f(\n" ++
        "        a: number,\n" ++
        "        ...rest: string[] // c\n" ++
        "    ): void;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "optional chains in new or template tags, destructuring cast defaults, and hole binary" {
    const source =
        "new ((a?.b)!.c)();\n" ++
        "new (a?.())!();\n" ++
        "new ((a?.b)!)<c>();\n" ++
        "((a?.b)!.c)``;\n" ++
        "(a as number) = 42;\n" ++
        "({ a: (b as any) = 2000 } = x);\n" ++
        "({ a: (b satisfies any) = 2000 } = x);\n" ++
        "const o = { a: b = 1 };\n" ++
        "function g() {\n" ++
        "    if (a) {\n" ++
        "        if (b) {\n" ++
        "            ctx.addFailureAtNode(\n" ++
        "                member,\n" ++
        "                `Enum member has a duplicate value '${value}'. " ++
        "First occurrence is on line ${\n" ++
        "                    sourceFile.getLineAndCharacterOfPosition(" ++
        "seenValues.get(value)!.getStart())\n" ++
        "                        .line + 1\n" ++
        "                }.`,\n" ++
        "            );\n" ++
        "            ctx.addFailureAtNode(\n" ++
        "                member,\n" ++
        "                `First occurrence is on line ${\n" ++
        "                    sourceFile.getLineAndCharacterOfPosition(\n" ++
        "                        seenValues.get(value)!.getStart(),\n" ++
        "                    ).line +\n" ++
        "                    veryLongOffsetIdentifierThatForcesBreakAfterPlusOperator\n" ++
        "                }.`,\n" ++
        "            );\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n";

    const wanted =
        "new ((a?.b)!.c)();\n" ++
        "new (a?.()!)();\n" ++
        "new (a?.b!)<c>();\n" ++
        "((a?.b)!.c)``;\n" ++
        "(a as number) = 42;\n" ++
        "({ a: (b as any) = 2000 } = x);\n" ++
        "({ a: (b satisfies any) = 2000 } = x);\n" ++
        "const o = { a: (b = 1) };\n" ++
        "function g() {\n" ++
        "    if (a) {\n" ++
        "        if (b) {\n" ++
        "            ctx.addFailureAtNode(\n" ++
        "                member,\n" ++
        "                `Enum member has a duplicate value '${value}'. " ++
        "First occurrence is on line ${\n" ++
        "                    sourceFile.getLineAndCharacterOfPosition(\n" ++
        "                        seenValues.get(value)!.getStart(),\n" ++
        "                    ).line + 1\n" ++
        "                }.`,\n" ++
        "            );\n" ++
        "            ctx.addFailureAtNode(\n" ++
        "                member,\n" ++
        "                `First occurrence is on line ${\n" ++
        "                    sourceFile.getLineAndCharacterOfPosition(\n" ++
        "                        seenValues.get(value)!.getStart(),\n" ++
        "                    ).line + " ++
        "veryLongOffsetIdentifierThatForcesBreakAfterPlusOperator\n" ++
        "                }.`,\n" ++
        "            );\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
    try expect_formatted(&.{ .source = wanted, .wanted = wanted });
}

test "a global block in a declaration breaks its body" {
    const source_a = "declare module \"m\" {\n" ++
        "    global {\n" ++
        "        interface Window {\n" ++
        "            x: number;\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n" ++
        "export {};\n" ++
        "declare global { interface A { a: string } interface B { b: number } }\n" ++
        "declare module \"m\" { global { var x: number; var y: string } }\n" ++
        "export {};\n" ++
        "declare global { interface Window { x: number } } declare global { var y: number }\n" ++
        "export {};\n" ++
        "declare global {\n" ++
        "    interface Window { x: number }\n" ++
        "}\n" ++
        "declare module \"m\" {\n" ++
        "    export function f(): void;\n" ++
        "    global { var x: number }\n" ++
        "}\n" ++
        "declare global { interface Window { x: number } }\n" ++
        "declare global { var x: number }\n" ++
        "export {};\n" ++
        "declare global { var x: number }\n" ++
        "import \"a\";\n" ++
        "declare global { interface Window { x: number; y: string } }\n" ++
        "export {};\n" ++
        "declare global { interface Window { x: number } }\n" ++
        "declare module \"m\" {\n" ++
        "    global { var x: number }\n" ++
        "}\n" ++
        "export {};\n" ++
        "declare global { const y: string; function f(): void }\n" ++
        "export {};\n" ++
        "declare global { namespace NodeJS { interface ProcessEnv { A: string } } }\n" ++
        "declare module \"m\" { global { var x: number } }\n" ++
        "const global = { a: 1 };\n" ++
        "global.a = 2;\n" ++
        "let g: typeof global;\n" ++
        "export {};\n" ++
        "declare global {}\n" ++
        "declare module \"m\" { namespace N { var x: number } }\n" ++
        "declare module \"m\" { global { interface Window { x: number } } }\n";

    const wanted_a = "declare module \"m\" {\n" ++
        "    global {\n" ++
        "        interface Window {\n" ++
        "            x: number;\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n" ++
        "export {};\n" ++
        "declare global {\n" ++
        "    interface A {\n" ++
        "        a: string;\n" ++
        "    }\n" ++
        "    interface B {\n" ++
        "        b: number;\n" ++
        "    }\n" ++
        "}\n" ++
        "declare module \"m\" {\n" ++
        "    global {\n" ++
        "        var x: number;\n" ++
        "        var y: string;\n" ++
        "    }\n" ++
        "}\n" ++
        "export {};\n" ++
        "declare global {\n" ++
        "    interface Window {\n" ++
        "        x: number;\n" ++
        "    }\n" ++
        "}\n" ++
        "declare global {\n" ++
        "    var y: number;\n" ++
        "}\n" ++
        "export {};\n" ++
        "declare global {\n" ++
        "    interface Window {\n" ++
        "        x: number;\n" ++
        "    }\n" ++
        "}\n" ++
        "declare module \"m\" {\n" ++
        "    export function f(): void;\n" ++
        "    global {\n" ++
        "        var x: number;\n" ++
        "    }\n" ++
        "}\n" ++
        "declare global {\n" ++
        "    interface Window {\n" ++
        "        x: number;\n" ++
        "    }\n" ++
        "}\n" ++
        "declare global {\n" ++
        "    var x: number;\n" ++
        "}\n" ++
        "export {};\n" ++
        "declare global {\n" ++
        "    var x: number;\n" ++
        "}\n" ++
        "import \"a\";\n" ++
        "declare global {\n" ++
        "    interface Window {\n" ++
        "        x: number;\n" ++
        "        y: string;\n" ++
        "    }\n" ++
        "}\n" ++
        "export {};\n" ++
        "declare global {\n" ++
        "    interface Window {\n" ++
        "        x: number;\n" ++
        "    }\n" ++
        "}\n" ++
        "declare module \"m\" {\n" ++
        "    global {\n" ++
        "        var x: number;\n" ++
        "    }\n" ++
        "}\n" ++
        "export {};\n" ++
        "declare global {\n" ++
        "    const y: string;\n" ++
        "    function f(): void;\n" ++
        "}\n" ++
        "export {};\n" ++
        "declare global {\n" ++
        "    namespace NodeJS {\n" ++
        "        interface ProcessEnv {\n" ++
        "            A: string;\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n" ++
        "declare module \"m\" {\n" ++
        "    global {\n" ++
        "        var x: number;\n" ++
        "    }\n" ++
        "}\n" ++
        "const global = { a: 1 };\n" ++
        "global.a = 2;\n" ++
        "let g: typeof global;\n" ++
        "export {};\n" ++
        "declare global {}\n" ++
        "declare module \"m\" {\n" ++
        "    namespace N {\n" ++
        "        var x: number;\n" ++
        "    }\n" ++
        "}\n" ++
        "declare module \"m\" {\n" ++
        "    global {\n" ++
        "        interface Window {\n" ++
        "            x: number;\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "declare module \"m\" { global { interface Window { x: number } } }\n" ++
        "declare global { var x: number }\n" ++
        "export {};\n";

    const wanted_b = "declare module \"m\" {\n" ++
        "    global {\n" ++
        "        interface Window {\n" ++
        "            x: number;\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n" ++
        "declare global {\n" ++
        "    var x: number;\n" ++
        "}\n" ++
        "export {};\n";

    try expect_formatted(&.{ .source = source_b, .wanted = wanted_b });
}

test "a conditional type inside another type takes parentheses and breaks" {
    const source_a = "export function defineComponent<\n" ++
        "    Props = AAAAAAAAAAAAAAAAAAAAAAAA extends BBBBBBBBBBBBBBB ? CCCCCCCC : " ++
        "DDDDDDDDDDDDDDDDDDDDDD extends EEEEEEEEEEEEEE ? FFFFFFFFFFFFF : GGGGGGGGG,\n" ++
        ">() {}\n";

    const wanted_a = "export function defineComponent<\n" ++
        "    Props = AAAAAAAAAAAAAAAAAAAAAAAA extends BBBBBBBBBBBBBBB\n" ++
        "        ? CCCCCCCC\n" ++
        "        : DDDDDDDDDDDDDDDDDDDDDD extends EEEEEEEEEEEEEE\n" ++
        "          ? FFFFFFFFFFFFF\n" ++
        "          : GGGGGGGGG,\n" ++
        ">() {}\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "export function defineComponent<\n" ++
        "    Props = AAAAAAAAAAAAAAAAAAAAAAAA extends BBBBBBBBBBBBBBB ? " ++
        "XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX extends YYYYYYYYYYYYYYYYYYYYYYYY ? CCCCCCCC : " ++
        "ZZZZZZZZ : GGGGGGGGG,\n" ++
        ">() {}\n" ++
        "type T = AAAAAAAAAAAAAAAAAAAAAAAA extends BBBBBBBBBBBBBBB ? " ++
        "XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX extends YYYYYYYYYYYYYYYYYYYYYYYY ? CCCCCCCC : " ++
        "ZZZZZZZZ : GGGGGGGGG;\n";

    const wanted_b = "export function defineComponent<\n" ++
        "    Props = AAAAAAAAAAAAAAAAAAAAAAAA extends BBBBBBBBBBBBBBB\n" ++
        "        ? XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX extends YYYYYYYYYYYYYYYYYYYYYYYY\n" ++
        "            ? CCCCCCCC\n" ++
        "            : ZZZZZZZZ\n" ++
        "        : GGGGGGGGG,\n" ++
        ">() {}\n" ++
        "type T = AAAAAAAAAAAAAAAAAAAAAAAA extends BBBBBBBBBBBBBBB\n" ++
        "    ? XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX extends YYYYYYYYYYYYYYYYYYYYYYYY\n" ++
        "        ? CCCCCCCC\n" ++
        "        : ZZZZZZZZ\n" ++
        "    : GGGGGGGGG;\n";

    try expect_formatted(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "export function defineComponent<\n" ++
        "    ResolvedEmits = {} extends RuntimeEmitsOptions ? TypeEmitsToOptions<TypeEmits> " ++
        ": RuntimeEmitsOptions,\n" ++
        ">() {}\n";

    const wanted_c = "export function defineComponent<\n" ++
        "    ResolvedEmits = {} extends RuntimeEmitsOptions\n" ++
        "        ? TypeEmitsToOptions<TypeEmits>\n" ++
        "        : RuntimeEmitsOptions,\n" ++
        ">() {}\n";

    try expect_formatted(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "export function defineComponent<\n" ++
        "    ResolvedEmits extends EmitsOptions = {} extends RuntimeEmitsOptions ? " ++
        "TypeEmitsToOptions<TypeEmits> : RuntimeEmitsOptions,\n" ++
        ">() {}\n";

    const wanted_d = "export function defineComponent<\n" ++
        "    ResolvedEmits extends EmitsOptions = {} extends RuntimeEmitsOptions\n" ++
        "        ? TypeEmitsToOptions<TypeEmits>\n" ++
        "        : RuntimeEmitsOptions,\n" ++
        ">() {}\n";

    try expect_formatted(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "export function defineComponent<\n" ++
        "    InferredProps = IsKeyValues<TypeProps> extends true ? TypeProps : string " ++
        "extends RuntimePropsKeys ? ComponentObjectPropsOptions extends RuntimePropsOptions " ++
        "? {} : ExtractPropTypes<RuntimePropsOptions> : { [key in RuntimePropsKeys]?: any },\n" ++
        ">() {}\n" ++
        "type InferredProps = IsKeyValues<TypeProps> extends true ? TypeProps : string " ++
        "extends RuntimePropsKeys ? ComponentObjectPropsOptions extends RuntimePropsOptions " ++
        "? {} : ExtractPropTypes<RuntimePropsOptions> : { [key in RuntimePropsKeys]?: any };\n";

    const wanted_e = "export function defineComponent<\n" ++
        "    InferredProps = IsKeyValues<TypeProps> extends true\n" ++
        "        ? TypeProps\n" ++
        "        : string extends RuntimePropsKeys\n" ++
        "          ? ComponentObjectPropsOptions extends RuntimePropsOptions\n" ++
        "              ? {}\n" ++
        "              : ExtractPropTypes<RuntimePropsOptions>\n" ++
        "          : { [key in RuntimePropsKeys]?: any },\n" ++
        ">() {}\n" ++
        "type InferredProps =\n" ++
        "    IsKeyValues<TypeProps> extends true\n" ++
        "        ? TypeProps\n" ++
        "        : string extends RuntimePropsKeys\n" ++
        "          ? ComponentObjectPropsOptions extends RuntimePropsOptions\n" ++
        "              ? {}\n" ++
        "              : ExtractPropTypes<RuntimePropsOptions>\n" ++
        "          : { [key in RuntimePropsKeys]?: any };\n";

    try expect_formatted(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "export function defineComponent<InferredProps = A extends B ? C : " ++
        "DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD extends E ? " ++
        "FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF : G>() {}\n" ++
        "function f(a: IsKeyValues<TypeProps> extends true ? TypeProps : string extends " ++
        "RuntimePropsKeys ? ComponentObjectPropsOptions extends RuntimePropsOptions ? {} : " ++
        "ExtractPropTypes<RuntimePropsOptions> : { [key in RuntimePropsKeys]?: any }) {}\n" ++
        "type D<\n" ++
        "    ResolvedEmits = {} extends RuntimeEmitsOptions ? TypeEmitsToOptions<TypeEmits> " ++
        ": RuntimeEmitsOptions,\n" ++
        "> = ResolvedEmits;\n" ++
        "interface I<ResolvedEmits = {} extends RuntimeEmitsOptions ? " ++
        "TypeEmitsToOptions<TypeEmits> : RuntimeEmitsOptionsXX> {}\n" ++
        "function g<A, ResolvedEmits = {} extends RuntimeEmitsOptions ? " ++
        "TypeEmitsToOptions<TypeEmits> : RuntimeEmitsOptions>() {}\n" ++
        "function h<T = A extends B ? C : D>() {}\n" ++
        "class K<ResolvedEmits = {} extends RuntimeEmitsOptions ? " ++
        "TypeEmitsToOptions<TypeEmits> : RuntimeEmitsOptions> {}\n" ++
        "type ProcessHead<T> = IfAnyThenEmptyObject<T extends Env ? Env extends T ? {} : T " ++
        ": T>;\n" ++
        "type P<T> = F<T extends Env ? Env extends T ? {} : T : T>;\n" ++
        "type P<T> = T extends Env ? Env extends T ? {} : T : T;\n" ++
        "type P<T> = [T extends Env ? Env extends T ? {} : T : T];\n" ++
        "type P<T> = { a: T extends Env ? Env extends T ? {} : T : T };\n" ++
        "let x: F<T extends A ? B : C>;\n" ++
        "type P<T> = F<T extends Env ? 1 : Env extends T ? {} : T>;\n";

    const wanted_f = "export function defineComponent<\n" ++
        "    InferredProps = A extends B\n" ++
        "        ? C\n" ++
        "        : DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD extends E\n" ++
        "          ? FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF\n" ++
        "          : G,\n" ++
        ">() {}\n" ++
        "function f(\n" ++
        "    a: IsKeyValues<TypeProps> extends true\n" ++
        "        ? TypeProps\n" ++
        "        : string extends RuntimePropsKeys\n" ++
        "          ? ComponentObjectPropsOptions extends RuntimePropsOptions\n" ++
        "              ? {}\n" ++
        "              : ExtractPropTypes<RuntimePropsOptions>\n" ++
        "          : { [key in RuntimePropsKeys]?: any },\n" ++
        ") {}\n" ++
        "type D<\n" ++
        "    ResolvedEmits = {} extends RuntimeEmitsOptions\n" ++
        "        ? TypeEmitsToOptions<TypeEmits>\n" ++
        "        : RuntimeEmitsOptions,\n" ++
        "> = ResolvedEmits;\n" ++
        "interface I<\n" ++
        "    ResolvedEmits = {} extends RuntimeEmitsOptions\n" ++
        "        ? TypeEmitsToOptions<TypeEmits>\n" ++
        "        : RuntimeEmitsOptionsXX,\n" ++
        "> {}\n" ++
        "function g<\n" ++
        "    A,\n" ++
        "    ResolvedEmits = {} extends RuntimeEmitsOptions\n" ++
        "        ? TypeEmitsToOptions<TypeEmits>\n" ++
        "        : RuntimeEmitsOptions,\n" ++
        ">() {}\n" ++
        "function h<T = A extends B ? C : D>() {}\n" ++
        "class K<\n" ++
        "    ResolvedEmits = {} extends RuntimeEmitsOptions\n" ++
        "        ? TypeEmitsToOptions<TypeEmits>\n" ++
        "        : RuntimeEmitsOptions,\n" ++
        "> {}\n" ++
        "type ProcessHead<T> = IfAnyThenEmptyObject<\n" ++
        "    T extends Env ? (Env extends T ? {} : T) : T\n" ++
        ">;\n" ++
        "type P<T> = F<T extends Env ? (Env extends T ? {} : T) : T>;\n" ++
        "type P<T> = T extends Env ? (Env extends T ? {} : T) : T;\n" ++
        "type P<T> = [T extends Env ? (Env extends T ? {} : T) : T];\n" ++
        "type P<T> = { a: T extends Env ? (Env extends T ? {} : T) : T };\n" ++
        "let x: F<T extends A ? B : C>;\n" ++
        "type P<T> = F<T extends Env ? 1 : Env extends T ? {} : T>;\n";

    try expect_formatted(&.{ .source = source_f, .wanted = wanted_f });
}

test "the type arguments of an annotated arrow declaration break only when they are complex" {
    const source_a = "export const CopyToClipboardContainer: " ++
        "React.FunctionComponent<CopyToClipboardContainerProps> = ({ children, " ++
        "value }) => { return 1; };\n";

    const wanted_a = "export const CopyToClipboardContainer: React.FunctionComponent<\n" ++
        "    CopyToClipboardContainerProps\n" ++
        "> = ({ children, value }) => {\n" ++
        "    return 1;\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "export const CopyToClipboardContainer: " ++
        "React.FunctionComponent<CopyToClipboardContainerProps> = (props) => { " ++
        "return 1; };\n";

    const wanted_b = "export const CopyToClipboardContainer: React.FunctionComponent<\n" ++
        "    CopyToClipboardContainerProps\n" ++
        "> = (props) => {\n" ++
        "    return 1;\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "export const CopyToClipboardContainer: " ++
        "React.FunctionComponent<CopyToClipboardContainerProps> = () => 1;\n" ++
        "export const ExportToExcalidrawPlus: React.FC<{ elements: readonly " ++
        "NonDeletedExcalidrawElement[]; appState: AppState }> = ({ elements, appState }) => " ++
        "{\n" ++
        "    return null;\n" ++
        "};\n" ++
        "const Short: FC<{\n" ++
        "    a: string;\n" ++
        "}> = ({ a }) => {\n" ++
        "    return null;\n" ++
        "};\n" ++
        "const handlerWithAnObjectTypeArgument: Handler<{ a: string; b: number }> = (event) " ++
        "=> {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "const x: Array<{\n" ++
        "    a: string;\n" ++
        "}> = [];\n" ++
        "const CopyToClipboardContainerX: " ++
        "React.FunctionComponent<CopyToClipboardContainerProps> = ({ children, value }) => " ++
        "{ return 1; };\n" ++
        "let handlerForTheThingWithLongName: " ++
        "EventHandler<SomeVeryLongEventTypeNameForTheTest> = (event) => { return 1; };\n";

    const wanted_c = "export const CopyToClipboardContainer: React.FunctionComponent<\n" ++
        "    CopyToClipboardContainerProps\n" ++
        "> = () => 1;\n" ++
        "export const ExportToExcalidrawPlus: React.FC<{\n" ++
        "    elements: readonly NonDeletedExcalidrawElement[];\n" ++
        "    appState: AppState;\n" ++
        "}> = ({ elements, appState }) => {\n" ++
        "    return null;\n" ++
        "};\n" ++
        "const Short: FC<{\n" ++
        "    a: string;\n" ++
        "}> = ({ a }) => {\n" ++
        "    return null;\n" ++
        "};\n" ++
        "const handlerWithAnObjectTypeArgument: Handler<{ a: string; b: number }> = (event) " ++
        "=> {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "const x: Array<{\n" ++
        "    a: string;\n" ++
        "}> = [];\n" ++
        "const CopyToClipboardContainerX: React.FunctionComponent<\n" ++
        "    CopyToClipboardContainerProps\n" ++
        "> = ({ children, value }) => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "let handlerForTheThingWithLongName: EventHandler<\n" ++
        "    SomeVeryLongEventTypeNameForTheTest\n" ++
        "> = (event) => {\n" ++
        "    return 1;\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "export const CopyToClipboardContainer: " ++
        "React.FunctionComponent<CopyToClipboardContainerProps> = " ++
        "makeComponent();\n";

    const wanted_d = "export const CopyToClipboardContainer: " ++
        "React.FunctionComponent<CopyToClipboardContainerProps> =\n" ++
        "    makeComponent();\n";

    try expect_formatted(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "export const CopyToClipboardContainer: " ++
        "React.FunctionComponent<CopyToClipboardContainerProps, Other> = " ++
        "(props) => { return 1; };\n";

    const wanted_e = "export const CopyToClipboardContainer: React.FunctionComponent<\n" ++
        "    CopyToClipboardContainerProps,\n" ++
        "    Other\n" ++
        "> = (props) => {\n" ++
        "    return 1;\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "export const CopyToClipboardContainer: " ++
        "FunctionComponent<CopyToClipboardContainerPropsLonger> = async " ++
        "(props) => { return 1; };\n" ++
        "export const P: F<{\n" ++
        "    text: string;\n" ++
        "}> = ({ text }) => {\n" ++
        "    return 1;\n" ++
        "};\n";

    const wanted_f = "export const CopyToClipboardContainer: FunctionComponent<\n" ++
        "    CopyToClipboardContainerPropsLonger\n" ++
        "> = async (props) => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "export const P: F<{\n" ++
        "    text: string;\n" ++
        "}> = ({ text }) => {\n" ++
        "    return 1;\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "export const P: F<{\n" ++
        "    text: string;\n" ++
        "}> = (text) => {\n" ++
        "    return 1;\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source_g, .wanted = source_g });

    const source_h = "export const P: F<{\n" ++
        "    text: string;\n" ++
        "}> = ({ text }) => 1;\n";

    try expect_formatted(&.{ .source = source_h, .wanted = source_h });

    const source_i = "export const ExportToExcalidrawPlus: React.FC<{\n" ++
        "  elements: readonly NonDeletedExcalidrawElement[];\n" ++
        "  appState: AppState;\n" ++
        "  onError: (error: Error) => void;\n" ++
        "}> = ({ elements, appState, onError }) => {\n" ++
        "  return null;\n" ++
        "}\n" ++
        "export const PlaceholderPanel: React.FunctionComponent<{\n" ++
        "    text: string;\n" ++
        "}> = ({ text }) => {\n" ++
        "    return 1;\n" ++
        "};\n";

    const wanted_i = "export const ExportToExcalidrawPlus: React.FC<{\n" ++
        "    elements: readonly NonDeletedExcalidrawElement[];\n" ++
        "    appState: AppState;\n" ++
        "    onError: (error: Error) => void;\n" ++
        "}> = ({ elements, appState, onError }) => {\n" ++
        "    return null;\n" ++
        "};\n" ++
        "export const PlaceholderPanel: React.FunctionComponent<{\n" ++
        "    text: string;\n" ++
        "}> = ({ text }) => {\n" ++
        "    return 1;\n" ++
        "};\n";

    try expect_formatted_tsx(&.{ .source = source_i, .wanted = wanted_i });
}

test "an object return type breaks its members before the parameters" {
    const source_a = "interface I {\n" ++
        "    genDestructuredDefaultValue(ctx: TypeResolveContext, key: string, " ++
        "inferredType?: string[]): { valueString: string\n" ++
        "needSkipFactory: boolean } | undefined;\n" ++
        "}\n" ++
        "async function genDestructuredDefault(ctx: TypeResolveContext, key: string, " ++
        "inferredType?: string[]): Promise<{ valueString: string\n" ++
        "needSkipFactory: boolean } | undefined> {\n" ++
        "    return undefined;\n" ++
        "}\n" ++
        "function f(ctx: TypeResolveContext, key: string, inferredType?: string[]): { " ++
        "valueString: string\n" ++
        "needSkipFactory: boolean\n" ++
        "another: string } | undefined | null | Somethingggggggg {\n" ++
        "    return undefined;\n" ++
        "}\n";

    const wanted_a = "interface I {\n" ++
        "    genDestructuredDefaultValue(\n" ++
        "        ctx: TypeResolveContext,\n" ++
        "        key: string,\n" ++
        "        inferredType?: string[],\n" ++
        "    ): { valueString: string; needSkipFactory: boolean } | undefined;\n" ++
        "}\n" ++
        "async function genDestructuredDefault(\n" ++
        "    ctx: TypeResolveContext,\n" ++
        "    key: string,\n" ++
        "    inferredType?: string[],\n" ++
        "): Promise<{ valueString: string; needSkipFactory: boolean } | undefined> {\n" ++
        "    return undefined;\n" ++
        "}\n" ++
        "function f(\n" ++
        "    ctx: TypeResolveContext,\n" ++
        "    key: string,\n" ++
        "    inferredType?: string[],\n" ++
        "):\n" ++
        "    | { valueString: string; needSkipFactory: boolean; another: string }\n" ++
        "    | undefined\n" ++
        "    | null\n" ++
        "    | Somethingggggggg {\n" ++
        "    return undefined;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "function f(a: A): undefined | { valueString: string\n" ++
        "needSkipFactory: boolean } {\n" ++
        "    return undefined;\n" ++
        "}\n";

    const wanted_b = "function f(a: A): undefined | { valueString: string; needSkipFactory: " ++
        "boolean } {\n" ++
        "    return undefined;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "function f(a: A): { valueString: string; needSkipFactory: boolean\n" ++
        "} | undefined {\n" ++
        "    return undefined;\n" ++
        "}\n";

    const wanted_c = "function f(a: A): { valueString: string; needSkipFactory: boolean } | " ++
        "undefined {\n" ++
        "    return undefined;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "function f(a: Map<string, A>): { v: string\n" ++
        "n: boolean } | undefined {\n" ++
        "    return undefined;\n" ++
        "}\n" ++
        "type F = (ctx: TypeResolveContext, key: string, inferredType?: string[]) => { " ++
        "valueString: string\n" ++
        "needSkipFactory: boolean } | undefined;\n" ++
        "function genDestructuredDefaultValue(ctx: TypeResolveContext, key: string, " ++
        "inferredType?: string[]): { valueString: string // c\n" ++
        "needSkipFactory: boolean } | undefined {\n" ++
        "    return undefined;\n" ++
        "}\n";

    const wanted_d = "function f(a: Map<string, A>): { v: string; n: boolean } | undefined {\n" ++
        "    return undefined;\n" ++
        "}\n" ++
        "type F = (\n" ++
        "    ctx: TypeResolveContext,\n" ++
        "    key: string,\n" ++
        "    inferredType?: string[],\n" ++
        ") => { valueString: string; needSkipFactory: boolean } | undefined;\n" ++
        "function genDestructuredDefaultValue(\n" ++
        "    ctx: TypeResolveContext,\n" ++
        "    key: string,\n" ++
        "    inferredType?: string[],\n" ++
        "):\n" ++
        "    | {\n" ++
        "          valueString: string; // c\n" ++
        "          needSkipFactory: boolean;\n" ++
        "      }\n" ++
        "    | undefined {\n" ++
        "    return undefined;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "function f(a: A): { a: { b: string\n" ++
        "c: number }; d: string } | undefined {\n" ++
        "    return undefined;\n" ++
        "}\n";

    const wanted_e = "function f(a: A): { a: { b: string; c: number }; d: string } | " ++
        "undefined {\n" ++
        "    return undefined;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "function f(a: A): { a: { b: string\n" ++
        "c: number }; d: string } {\n" ++
        "    return undefined;\n" ++
        "}\n";

    const wanted_f = "function f(a: A): { a: { b: string; c: number }; d: string } {\n" ++
        "    return undefined;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "function f(a: A): Promise<{ a: { b: string\n" ++
        "c: number }; d: string } | undefined> {\n" ++
        "    return undefined;\n" ++
        "}\n";

    const wanted_g = "function f(a: A): Promise<{ a: { b: string; c: number }; d: string } " ++
        "| undefined> {\n" ++
        "    return undefined;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "function f(a: A, b: B): { a: { b: string\n" ++
        "c: number }; d: string } | undefined {\n" ++
        "    return undefined;\n" ++
        "}\n";

    const wanted_h = "function f(a: A, b: B): { a: { b: string; c: number }; d: string } | " ++
        "undefined {\n" ++
        "    return undefined;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_h, .wanted = wanted_h });

    const source_i = "function f(a: A): { a: string; d: { b: string\n" ++
        "c: number } } | undefined {\n" ++
        "    return undefined;\n" ++
        "}\n";

    const wanted_i = "function f(a: A): { a: string; d: { b: string; c: number } } | " ++
        "undefined {\n" ++
        "    return undefined;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "function f(a: A): { a: string; d(x: string,\n" ++
        "c: number): void } | undefined {\n" ++
        "    return undefined;\n" ++
        "}\n" ++
        "class C {\n" ++
        "    f(a: A): { a: { b: string;\n" ++
        "        c: number }; d: string } | undefined {\n" ++
        "        return undefined;\n" ++
        "    }\n" ++
        "}\n";

    const wanted_j = "function f(a: A): { a: string; d(x: string, c: number): void } | " ++
        "undefined {\n" ++
        "    return undefined;\n" ++
        "}\n" ++
        "class C {\n" ++
        "    f(a: A): { a: { b: string; c: number }; d: string } | undefined {\n" ++
        "        return undefined;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_j, .wanted = wanted_j });

    const source_k = "function f(a: A): { a: Array<string,\n" ++
        "number>; d: string } {\n" ++
        "    return undefined;\n" ++
        "}\n";

    const wanted_k = "function f(a: A): { a: Array<string, number>; d: string } {\n" ++
        "    return undefined;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_k, .wanted = wanted_k });

    const source_l = "function f(a: A): { a: string; // c\n" ++
        "d: string } {\n" ++
        "    return undefined;\n" ++
        "}\n";

    const wanted_l = "function f(a: A): {\n" ++
        "    a: string; // c\n" ++
        "    d: string;\n" ++
        "} {\n" ++
        "    return undefined;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_l, .wanted = wanted_l });

    const source_m = "const f = (a: A): { a: { b: string\n" ++
        "c: number }; d: string } | undefined => {\n" ++
        "    return undefined;\n" ++
        "};\n";

    const wanted_m = "const f = (a: A): { a: { b: string; c: number }; d: string } | " ++
        "undefined => {\n" ++
        "    return undefined;\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source_m, .wanted = wanted_m });

    const source_n = "function f(a: A): { a: {\n" ++
        "    b: string;\n" ++
        "    c: number }; d: string } | undefined {\n" ++
        "    return undefined;\n" ++
        "}\n" ++
        "class A {\n" ++
        "    private separateData(data: Record<string, any>): { properties: Record<string, " ++
        "any>; measurements: Record<string, number> } {\n" ++
        "        return data;\n" ++
        "    }\n" ++
        "}\n";

    const wanted_n = "function f(a: A):\n" ++
        "    | {\n" ++
        "          a: {\n" ++
        "              b: string;\n" ++
        "              c: number;\n" ++
        "          };\n" ++
        "          d: string;\n" ++
        "      }\n" ++
        "    | undefined {\n" ++
        "    return undefined;\n" ++
        "}\n" ++
        "class A {\n" ++
        "    private separateData(data: Record<string, any>): {\n" ++
        "        properties: Record<string, any>;\n" ++
        "        measurements: Record<string, number>;\n" ++
        "    } {\n" ++
        "        return data;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_n, .wanted = wanted_n });

    const source_o = "class A {\n" ++
        "    private separateData(data: Map<string, any>): { properties: Map<string, any>; " ++
        "measurements: Map<string, number> } {\n" ++
        "        return data;\n" ++
        "    }\n" ++
        "}\n";

    const wanted_o = "class A {\n" ++
        "    private separateData(data: Map<string, any>): {\n" ++
        "        properties: Map<string, any>;\n" ++
        "        measurements: Map<string, number>;\n" ++
        "    } {\n" ++
        "        return data;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_o, .wanted = wanted_o });

    const source_p = "class A {\n" ++
        "    private separateData(data: RecordStringAnyX): { properties: Record<string, " ++
        "any>; measurements: Record<string, number> } {\n" ++
        "        return data;\n" ++
        "    }\n" ++
        "}\n" ++
        "function separateData(data: Record<string, any>): { properties: Record<string, " ++
        "any>; measurements: Record<string, number> } {\n" ++
        "    return data;\n" ++
        "}\n" ++
        "export function getSubagentMetadata(parameters: Record<string, unknown> | " ++
        "undefined): { agentName?: string; description?: string } {\n" ++
        "    return {};\n" ++
        "}\n";

    const wanted_p = "class A {\n" ++
        "    private separateData(data: RecordStringAnyX): {\n" ++
        "        properties: Record<string, any>;\n" ++
        "        measurements: Record<string, number>;\n" ++
        "    } {\n" ++
        "        return data;\n" ++
        "    }\n" ++
        "}\n" ++
        "function separateData(data: Record<string, any>): {\n" ++
        "    properties: Record<string, any>;\n" ++
        "    measurements: Record<string, number>;\n" ++
        "} {\n" ++
        "    return data;\n" ++
        "}\n" ++
        "export function getSubagentMetadata(parameters: Record<string, unknown> | " ++
        "undefined): {\n" ++
        "    agentName?: string;\n" ++
        "    description?: string;\n" ++
        "} {\n" ++
        "    return {};\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_p, .wanted = wanted_p });

    const source_q = "export function getSubagentMetadata(parametersLongerName: " ++
        "Recordstring, b: unknown): { agentName?: string; description?: string " ++
        "} {\n" ++
        "    return {};\n" ++
        "}\n" ++
        "function createMockHeaders(entries: Record<string, string> = {}): { get(name: " ++
        "string): string | null } {\n" ++
        "    return 1;\n" ++
        "}\n" ++
        "function createHost(store: Pick<DisposableStore, \"add\">): { root: HTMLElement; " ++
        "container: HTMLElement; addContainer(): HTMLElement } {\n" ++
        "    return 1;\n" ++
        "}\n";

    const wanted_q = "export function getSubagentMetadata(\n" ++
        "    parametersLongerName: Recordstring,\n" ++
        "    b: unknown,\n" ++
        "): { agentName?: string; description?: string } {\n" ++
        "    return {};\n" ++
        "}\n" ++
        "function createMockHeaders(entries: Record<string, string> = {}): {\n" ++
        "    get(name: string): string | null;\n" ++
        "} {\n" ++
        "    return 1;\n" ++
        "}\n" ++
        "function createHost(store: Pick<DisposableStore, \"add\">): {\n" ++
        "    root: HTMLElement;\n" ++
        "    container: HTMLElement;\n" ++
        "    addContainer(): HTMLElement;\n" ++
        "} {\n" ++
        "    return 1;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_q, .wanted = wanted_q });

    const source_r = "function createHost(store: StoreTypeNameLongEnoughToForceBreaking): { " ++
        "root: HTMLElement; container: HTMLElement } {\n" ++
        "    return 1;\n" ++
        "}\n" ++
        "export function getSubagentMetadata(parameters: RecordStringUnknownXYZWV | " ++
        "undefined): { agentName?: string; description?: string } {\n" ++
        "    return {};\n" ++
        "}\n";

    const wanted_r = "function createHost(store: StoreTypeNameLongEnoughToForceBreaking): {\n" ++
        "    root: HTMLElement;\n" ++
        "    container: HTMLElement;\n" ++
        "} {\n" ++
        "    return 1;\n" ++
        "}\n" ++
        "export function getSubagentMetadata(parameters: RecordStringUnknownXYZWV | " ++
        "undefined): {\n" ++
        "    agentName?: string;\n" ++
        "    description?: string;\n" ++
        "} {\n" ++
        "    return {};\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_r, .wanted = wanted_r });

    const source_s = "export function getSubagentMetadata(parametersLongerName: " ++
        "Record<string, unknown>): { agentName?: string; description?: string " ++
        "} {\n" ++
        "    return {};\n" ++
        "}\n";

    const wanted_s = "export function getSubagentMetadata(parametersLongerName: " ++
        "Record<string, unknown>): {\n" ++
        "    agentName?: string;\n" ++
        "    description?: string;\n" ++
        "} {\n" ++
        "    return {};\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_s, .wanted = wanted_s });

    const source_t = "export function getSubagentMetadata(parametersLongerNameXYZW: " ++
        "Record<stringunknown>): { agentName?: string; description?: string } {\n" ++
        "    return {};\n" ++
        "}\n";

    const wanted_t = "export function getSubagentMetadata(parametersLongerNameXYZW: " ++
        "Record<stringunknown>): {\n" ++
        "    agentName?: string;\n" ++
        "    description?: string;\n" ++
        "} {\n" ++
        "    return {};\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_t, .wanted = wanted_t });

    const source_u = "export function getSubagentMetadata(parametersLongerNameXYZWQ: " ++
        "[string, unknown]): { agentName?: string; description?: string } {\n" ++
        "    return {};\n" ++
        "}\n";

    const wanted_u = "export function getSubagentMetadata(parametersLongerNameXYZWQ: " ++
        "[string, unknown]): {\n" ++
        "    agentName?: string;\n" ++
        "    description?: string;\n" ++
        "} {\n" ++
        "    return {};\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_u, .wanted = wanted_u });

    const source_v = "export function getSubagentMetadata(parametersLongerNameXYZWQ: (a: s, " ++
        "b: u) => v): { agentName?: string; description?: string } {\n" ++
        "    return {};\n" ++
        "}\n";

    const wanted_v = "export function getSubagentMetadata(parametersLongerNameXYZWQ: (a: s, " ++
        "b: u) => v): {\n" ++
        "    agentName?: string;\n" ++
        "    description?: string;\n" ++
        "} {\n" ++
        "    return {};\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_v, .wanted = wanted_v });
}

test "a tuple in the type arguments of a member is not a computed key" {
    const source_a = "type X = Record<string, [\n" ++
        "    minifiedName: string,\n" ++
        "    flags: number,\n" ++
        "    transform: InputTransformFunction | null\n" ++
        "]>;\n" ++
        "class P {\n" ++
        "    fac: F<M, [{ optional: true; }]>;\n" ++
        "}\n";

    const wanted_a = "type X = Record<\n" ++
        "    string,\n" ++
        "    [minifiedName: string, flags: number, transform: InputTransformFunction | null]\n" ++
        ">;\n" ++
        "class P {\n" ++
        "    fac: F<M, [{ optional: true }]>;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class P {\n" ++
        "    fac: [{ optional: true; }];\n" ++
        "}\n";

    const wanted_b = "class P {\n" ++
        "    fac: [{ optional: true }];\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "class P {\n" ++
        "    fac: F<[{ optional: true; }]>;\n" ++
        "}\n";

    const wanted_c = "class P {\n" ++
        "    fac: F<[{ optional: true }]>;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "class P {\n" ++
        "    fac: F<M, [{ a: true; }, 1]>;\n" ++
        "}\n";

    const wanted_d = "class P {\n" ++
        "    fac: F<M, [{ a: true }, 1]>;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "class P {\n" ++
        "    fac: F<{ optional: true; }>;\n" ++
        "}\n";

    const wanted_e = "class P {\n" ++
        "    fac: F<{ optional: true }>;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "class P {\n" ++
        "    fac: F<M, [x: { optional: true; }]>;\n" ++
        "}\n" ++
        "interface P {\n" ++
        "    fac: F<M, [{ a: true; }, 1]>;\n" ++
        "}\n" ++
        "interface P {\n" ++
        "    fac: F<M, [x: { optional: true; }]>;\n" ++
        "}\n" ++
        "let fac: F<M, [{ a: true; }, 1]>;\n";

    const wanted_f = "class P {\n" ++
        "    fac: F<M, [x: { optional: true }]>;\n" ++
        "}\n" ++
        "interface P {\n" ++
        "    fac: F<M, [{ a: true }, 1]>;\n" ++
        "}\n" ++
        "interface P {\n" ++
        "    fac: F<M, [x: { optional: true }]>;\n" ++
        "}\n" ++
        "let fac: F<M, [{ a: true }, 1]>;\n";

    try expect_formatted(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "let fac: F<M, [x: { optional: true; }]>;\n" ++
        "declare class P {\n" ++
        "    static fac: i0.FactoryDeclaration<MyOtherPipe, [{ optional: true; }]>;\n" ++
        "}\n" ++
        "type A = F<M, [{ optional: true; }]>;\n";

    const wanted_g = "let fac: F<M, [x: { optional: true }]>;\n" ++
        "declare class P {\n" ++
        "    static fac: i0.FactoryDeclaration<MyOtherPipe, [{ optional: true }]>;\n" ++
        "}\n" ++
        "type A = F<M, [{ optional: true }]>;\n";

    try expect_formatted(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "interface DirectiveDef<T> {\n" ++
        "    readonly inputs: Record<string, [\n" ++
        "        minifiedName: string,\n" ++
        "        flags: number,\n" ++
        "        transform: InputTransformFunction | null\n" ++
        "    ]>;\n" ++
        "}\n" ++
        "interface DirectiveDef<T> {\n" ++
        "    readonly inputs: Record<string, [\n" ++
        "        string,\n" ++
        "        number,\n" ++
        "        InputTransformFunction | null\n" ++
        "    ]>;\n" ++
        "}\n";

    const wanted_h = "interface DirectiveDef<T> {\n" ++
        "    readonly inputs: Record<\n" ++
        "        string,\n" ++
        "        [minifiedName: string, flags: number, transform: InputTransformFunction | " ++
        "null]\n" ++
        "    >;\n" ++
        "}\n" ++
        "interface DirectiveDef<T> {\n" ++
        "    readonly inputs: Record<string, [string, number, InputTransformFunction | " ++
        "null]>;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_h, .wanted = wanted_h });
}

test "an operator in a template type is text" {
    const source_a = "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}%${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}*=${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}/=${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}==${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}-=${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}&&${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}||${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}??${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n";

    try expect_formatted(&.{ .source = source_a, .wanted = source_a });

    const source_b = "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}-${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}!${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}~${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}^${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}<${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}%%${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}a/${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}*${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n";

    try expect_formatted(&.{ .source = source_b, .wanted = source_b });

    const source_c = "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}+${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}.${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}/${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}?${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}|${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "const t =\n" ++
        "    `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa${a}/${b}` + " ++
        "`ccccccccccccccccccccccccccccccc${c}`;\n" ++
        "test(\"x\", () => {\n" ++
        "    expectTypeOf<z.infer<typeof connectionString>>().toEqualTypeOf<\n" ++
        "        | `mongodb://${string}:${number}`\n" ++
        "        | `mongodb://${string}:${number}/${string}`\n" ++
        "        | `mongodb://${string}:${number}/${string}?${string}`\n" ++
        "        | `mongodb://${string}:${string}@${string}:${number}`\n" ++
        "    >();\n" ++
        "});\n";

    const wanted_c = "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}+${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}.${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}/${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}?${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "type T =\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaa${string}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbb${string}|${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccccccccc${string}`;\n" ++
        "const t =\n" ++
        "    `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa${a}/${b}` +\n" ++
        "    `ccccccccccccccccccccccccccccccc${c}`;\n" ++
        "test(\"x\", () => {\n" ++
        "    expectTypeOf<z.infer<typeof connectionString>>().toEqualTypeOf<\n" ++
        "        | `mongodb://${string}:${number}`\n" ++
        "        | `mongodb://${string}:${number}/${string}`\n" ++
        "        | `mongodb://${string}:${number}/${string}?${string}`\n" ++
        "        | `mongodb://${string}:${string}@${string}:${number}`\n" ++
        "    >();\n" ++
        "});\n";

    try expect_formatted(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "f<\n" ++
        "    | `a${string}:${number}`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb${string}`\n" ++
        "    | `cccccccccccccccccccccccccccccccc${string}?${string}`\n" ++
        ">();\n" ++
        "f<\n" ++
        "    | `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa`\n" ++
        "    | `bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb`\n" ++
        "    | `cccccccccccccccccccccccccccccccc`\n" ++
        ">();\n" ++
        "type T =\n" ++
        "    | `mongodb://${string}:${number}`\n" ++
        "    | `mongodb://${string}:${number}/${string}`\n" ++
        "    | `mongodb://${string}:${number}/${string}?${string}`;\n" ++
        "type T =\n" ++
        "    | `a${string}:${number}`\n" ++
        "    | `b${string}:${number}/${string}`\n" ++
        "    | " ++
        "`ccccccccccccccccccccccccccccccccccccccccccccccccc${string}:${number}/${string}?${s" ++
        "tring}`;\n" ++
        "type T =\n" ++
        "    | `a${string}`\n" ++
        "    | `b${string}:${number}`\n" ++
        "    | " ++
        "`ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc${string}:${num" ++
        "ber}`;\n" ++
        "type T =\n" ++
        "    | `a:${number}`\n" ++
        "    | `b:${number}/${string}`\n" ++
        "    | " ++
        "`cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc:${number}/${strin" ++
        "g}?`;\n";

    try expect_formatted(&.{ .source = source_d, .wanted = source_d });
}

test "parentheses stay around a type only where the type needs them" {
    const source_a = "type A = (B)[];\n" ++
        "type C = (B | D)[];\n" ++
        "type E = (keyof B)[];\n" ++
        "type F = (typeof b)[];\n" ++
        "type G = (() => void)[];\n" ++
        "type H = (B[])[];\n" ++
        "type I = ({ a: b })[];\n";

    const wanted_a = "type A = B[];\n" ++
        "type C = (B | D)[];\n" ++
        "type E = (keyof B)[];\n" ++
        "type F = (typeof b)[];\n" ++
        "type G = (() => void)[];\n" ++
        "type H = B[][];\n" ++
        "type I = { a: b }[];\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "type A = keyof (B);\n" ++
        "type C = keyof (B | D);\n" ++
        "type E = keyof (B[]);\n" ++
        "type F = readonly (B)[];\n" ++
        "type G = keyof (typeof b);\n";

    const wanted_b = "type A = keyof B;\n" ++
        "type C = keyof (B | D);\n" ++
        "type E = keyof B[];\n" ++
        "type F = readonly B[];\n" ++
        "type G = keyof typeof b;\n";

    try expect_formatted(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "type A = [(B)?, (C | D)?, ...(E)[]];\n" ++
        "type F = (B)[\"a\"];\n" ++
        "type G = (B | C)[\"a\"];\n" ++
        "type H = (typeof b)[\"a\"];\n" ++
        "type I = (import(\"a\"))[\"b\"];\n";

    const wanted_c = "type A = [B?, (C | D)?, ...E[]];\n" ++
        "type F = B[\"a\"];\n" ++
        "type G = (B | C)[\"a\"];\n" ++
        "type H = (typeof b)[\"a\"];\n" ++
        "type I = import(\"a\")[\"b\"];\n";

    try expect_formatted(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "type A = (B) | (C);\n" ++
        "type D = (B) & (C);\n" ++
        "type E = (B | C) & D;\n" ++
        "type F = (() => void) | B;\n" ++
        "type G = (new () => void) | B;\n";

    const wanted_d = "type A = B | C;\n" ++
        "type D = B & C;\n" ++
        "type E = (B | C) & D;\n" ++
        "type F = (() => void) | B;\n" ++
        "type G = (new () => void) | B;\n";

    try expect_formatted(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "type A = (B) extends (C) ? (D) : (E);\n" ++
        "type F = (() => B) extends C ? D : E;\n";

    const wanted_e = "type A = B extends C ? D : E;\n" ++
        "type F = (() => B) extends C ? D : E;\n";

    try expect_formatted(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "let a: (b);\n" ++
        "let c: (d | e);\n" ++
        "function f(g: (h)): (i) {}\n" ++
        "let j = <(k)>l;\n" ++
        "let m = n as (o);\n";

    const wanted_f = "let a: b;\n" ++
        "let c: d | e;\n" ++
        "function f(g: h): i {}\n" ++
        "let j = <k>l;\n" ++
        "let m = n as o;\n";

    try expect_formatted(&.{ .source = source_f, .wanted = wanted_f });
}

test "a signed literal type follows its cast keyword with one space" {
    const source = "a = b as -1;\n" ++
        "a = b as `a`;\n" ++
        "a = b as (-1);\n" ++
        "a = b as (`a`);\n" ++
        "a = b satisfies -1;\n" ++
        "a = b satisfies `a${B}`;\n" ++
        "a = b as -1 | -2;\n" ++
        "f(b as -1);\n" ++
        "type T = A extends -1 ? -2 : -3;\n" ++
        "type U = A | -1;\n" ++
        "type V = [-1, -2];\n" ++
        "function f(a: -1 = -1): -1 {}\n" ++
        "let a: `a` = `a`;\n";

    const wanted = "a = b as -1;\n" ++
        "a = b as `a`;\n" ++
        "a = b as -1;\n" ++
        "a = b as `a`;\n" ++
        "a = b satisfies -1;\n" ++
        "a = b satisfies `a${B}`;\n" ++
        "a = b as -1 | -2;\n" ++
        "f(b as -1);\n" ++
        "type T = A extends -1 ? -2 : -3;\n" ++
        "type U = A | -1;\n" ++
        "type V = [-1, -2];\n" ++
        "function f(a: -1 = -1): -1 {}\n" ++
        "let a: `a` = `a`;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a conditional type that a function type returns breaks on its own" {
    const source = "export type Wrapped<T> = (<V>() => V extends T ? 1 : 2) extends () => " ++
        "void ? true : false;\n" ++
        "export type AssertEqual<T, U> = (<V>() => V extends T ? 1 : 2) extends <V>() => V " ++
        "extends U ? 1 : 2 ? true : false;\n" ++
        "type A = (() => V extends T ? 1 : 2) extends () => V extends U ? 1 : 2 ? true : " ++
        "false;\n" ++
        "type A = (() => V extends T ? 1 : 2) extends B ? true : false;\n" ++
        "type A = B extends (() => V extends U ? 1 : 2) ? true : false;\n" ++
        "type AAAAAAAAAAAAAAAAAAAA = Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx extends (() " ++
        "=> V extends U ? 1 : 2) ? true : false;\n" ++
        "type A = (V extends T ? 1 : 2) extends B ? true : false;\n" ++
        "type AAAAAAAAAAAAAAAAAAAA = (Vxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx extends T ? 1 : 2) " ++
        "extends Bxxxxxxxxxxxxxxxx ? true : false;\n";

    const wanted = "export type Wrapped<T> =\n" ++
        "    (<V>() => V extends T ? 1 : 2) extends () => void ? true : false;\n" ++
        "export type AssertEqual<T, U> =\n" ++
        "    (<V>() => V extends T ? 1 : 2) extends <V>() => V extends U ? 1 : 2 ? true : " ++
        "false;\n" ++
        "type A = (() => V extends T ? 1 : 2) extends () => V extends U ? 1 : 2 ? true : " ++
        "false;\n" ++
        "type A = (() => V extends T ? 1 : 2) extends B ? true : false;\n" ++
        "type A = B extends () => V extends U ? 1 : 2 ? true : false;\n" ++
        "type AAAAAAAAAAAAAAAAAAAA =\n" ++
        "    Bxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx extends () => V extends U ? 1 : 2\n" ++
        "        ? true\n" ++
        "        : false;\n" ++
        "type A = (V extends T ? 1 : 2) extends B ? true : false;\n" ++
        "type AAAAAAAAAAAAAAAAAAAA = (\n" ++
        "    Vxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx extends T\n" ++
        "        ? 1\n" ++
        "        : 2\n" ++
        ") extends Bxxxxxxxxxxxxxxxx\n" ++
        "    ? true\n" ++
        "    : false;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a sole pattern parameter breaks before the return type of its arrow" {
    const source_a = "const o = {\n" ++
        "    append: ({ buffer, context, anotherOne, yetAnother }): Promise<string> | " ++
        "undefined => { return 1; },\n" ++
        "};\n" ++
        "const appendStyleLongerNameForTheTest = async ({ buffer, context }): " ++
        "Promise<string | undefined> => { return 1; };\n";

    const wanted_a = "const o = {\n" ++
        "    append: ({\n" ++
        "        buffer,\n" ++
        "        context,\n" ++
        "        anotherOne,\n" ++
        "        yetAnother,\n" ++
        "    }): Promise<string> | undefined => {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        "};\n" ++
        "const appendStyleLongerNameForTheTest = async ({\n" ++
        "    buffer,\n" ++
        "    context,\n" ++
        "}): Promise<string | undefined> => {\n" ++
        "    return 1;\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "const appendStyleLongerNameForTheTest = ({ buffer, context }: Props): " ++
        "Promise<string> | undefined => 1;\n" ++
        "class A {\n" ++
        "    appendStyleLongerName = ({ buffer, context, another }): Promise<string> | " ++
        "undefined => { return 1; };\n" ++
        "}\n";

    const wanted_b = "const appendStyleLongerNameForTheTest = ({\n" ++
        "    buffer,\n" ++
        "    context,\n" ++
        "}: Props): Promise<string> | undefined => 1;\n" ++
        "class A {\n" ++
        "    appendStyleLongerName = ({\n" ++
        "        buffer,\n" ++
        "        context,\n" ++
        "        another,\n" ++
        "    }): Promise<string> | undefined => {\n" ++
        "        return 1;\n" ++
        "    };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "const appendStyleLongerNameForTheTest = ({ buffer, context }, b): " ++
        "Promise<string> | undefined => { return 1; };\n";

    const wanted_c = "const appendStyleLongerNameForTheTest = (\n" ++
        "    { buffer, context },\n" ++
        "    b,\n" ++
        "): Promise<string> | undefined => {\n" ++
        "    return 1;\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "const appendStyleLongerNameForTheTest = ({ buffer, context } = {}): " ++
        "Promise<string> | undefined => { return 1; };\n" ++
        "foo(({ buffer, context, anotherOne, yetAnotherOne, more }): Promise<string> | " ++
        "undefined => { return 1; });\n";

    const wanted_d = "const appendStyleLongerNameForTheTest = ({\n" ++
        "    buffer,\n" ++
        "    context,\n" ++
        "} = {}): Promise<string> | undefined => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "foo(\n" ++
        "    ({\n" ++
        "        buffer,\n" ++
        "        context,\n" ++
        "        anotherOne,\n" ++
        "        yetAnotherOne,\n" ++
        "        more,\n" ++
        "    }): Promise<string> | undefined => {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        ");\n";

    try expect_formatted(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "const appendStyleLongerNameForTheTest = ({ buffer, context }): value " ++
        "is Foooooooooo | Bar => { return 1; };\n" ++
        "const f = c ? ({ buffer, context, anotherOne, yetAnotherOnee }): Promise<string> | " ++
        "undefined => { return 1; } : null;\n" ++
        "foo(a, ({ buffer, context, anotherOne, yetAnotherOne, moreee }): Promise<string> | " ++
        "undefined => { return 1; });\n" ++
        "const appendStyle = useCallback(({ buffer, context, anotherOne }): Promise<string> " ++
        "| undefined => { return 1; });\n";

    const wanted_e = "const appendStyleLongerNameForTheTest = ({\n" ++
        "    buffer,\n" ++
        "    context,\n" ++
        "}): value is Foooooooooo | Bar => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "const f = c\n" ++
        "    ? ({\n" ++
        "          buffer,\n" ++
        "          context,\n" ++
        "          anotherOne,\n" ++
        "          yetAnotherOnee,\n" ++
        "      }): Promise<string> | undefined => {\n" ++
        "          return 1;\n" ++
        "      }\n" ++
        "    : null;\n" ++
        "foo(\n" ++
        "    a,\n" ++
        "    ({\n" ++
        "        buffer,\n" ++
        "        context,\n" ++
        "        anotherOne,\n" ++
        "        yetAnotherOne,\n" ++
        "        moreee,\n" ++
        "    }): Promise<string> | undefined => {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        ");\n" ++
        "const appendStyle = useCallback(\n" ++
        "    ({ buffer, context, anotherOne }): Promise<string> | undefined => {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        ");\n";

    try expect_formatted(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "const appendStyle = useCallback((buffer, context, anotherOneeeeee): " ++
        "Promise<string> | undefined => { return 1; });\n" ++
        "foo(({ buffer, context, anotherOne, yetAnotherOne, more, moreeeeeeeee }): " ++
        "Promise<string> => { return 1; });\n";

    const wanted_f = "const appendStyle = useCallback(\n" ++
        "    (buffer, context, anotherOneeeeee): Promise<string> | undefined => {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        ");\n" ++
        "foo(\n" ++
        "    ({\n" ++
        "        buffer,\n" ++
        "        context,\n" ++
        "        anotherOne,\n" ++
        "        yetAnotherOne,\n" ++
        "        more,\n" ++
        "        moreeeeeeeee,\n" ++
        "    }): Promise<string> => {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        ");\n";

    try expect_formatted(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "const appendStyle = useCallback(async ({ buffer, context }: Props): " ++
        "Promise<string> | undefined => { return 1; }, []);\n" ++
        "export default ({ buffer, context, anotherOne, yetAnotherOne, moree }): " ++
        "Promise<string> | undefined => { return 1; };\n" ++
        "function g() {\n" ++
        "    return ({ buffer, context, anotherOne, yetAnotherOne, mor }): Promise<string> " ++
        "| undefined => { return 1; };\n" ++
        "}\n" ++
        "const f = [({ buffer, context, anotherOne, yetAnotherOne, moreeee }): " ++
        "Promise<string> | undefined => { return 1; }];\n" ++
        "const electronAssetResolver = electronFeed\n" ++
        "    ? async ({ fileName }: { url: string; fileName: string }): Promise<Response> " ++
        "=> {\n" ++
        "          return 1;\n" ++
        "      }\n" ++
        "    : undefined;\n" ++
        "const x = c\n" ++
        "    ? ({ fileName }, b: { url: string; fileName: string }): Promise<Response> => {\n" ++
        "          return 1;\n" ++
        "      }\n" ++
        "    : undefined;\n" ++
        "const resolver = async ({ fileName }: { url: string; fileName: string }): " ++
        "Promise<Response> => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "const resolverWithLongerName = async ({ fileName }: { url: string; fileName: " ++
        "string }): Promise<Response> => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "f(async ({ fileName }: { url: string; fileName: string }): Promise<Response> => {\n" ++
        "    return 1;\n" ++
        "});\n";

    const wanted_g = "const appendStyle = useCallback(\n" ++
        "    async ({ buffer, context }: Props): Promise<string> | undefined => {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        "    [],\n" ++
        ");\n" ++
        "export default ({\n" ++
        "    buffer,\n" ++
        "    context,\n" ++
        "    anotherOne,\n" ++
        "    yetAnotherOne,\n" ++
        "    moree,\n" ++
        "}): Promise<string> | undefined => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "function g() {\n" ++
        "    return ({\n" ++
        "        buffer,\n" ++
        "        context,\n" ++
        "        anotherOne,\n" ++
        "        yetAnotherOne,\n" ++
        "        mor,\n" ++
        "    }): Promise<string> | undefined => {\n" ++
        "        return 1;\n" ++
        "    };\n" ++
        "}\n" ++
        "const f = [\n" ++
        "    ({\n" ++
        "        buffer,\n" ++
        "        context,\n" ++
        "        anotherOne,\n" ++
        "        yetAnotherOne,\n" ++
        "        moreeee,\n" ++
        "    }): Promise<string> | undefined => {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        "];\n" ++
        "const electronAssetResolver = electronFeed\n" ++
        "    ? async ({ fileName }: { url: string; fileName: string }): Promise<Response> " ++
        "=> {\n" ++
        "          return 1;\n" ++
        "      }\n" ++
        "    : undefined;\n" ++
        "const x = c\n" ++
        "    ? ({ fileName }, b: { url: string; fileName: string }): Promise<Response> => {\n" ++
        "          return 1;\n" ++
        "      }\n" ++
        "    : undefined;\n" ++
        "const resolver = async ({\n" ++
        "    fileName,\n" ++
        "}: {\n" ++
        "    url: string;\n" ++
        "    fileName: string;\n" ++
        "}): Promise<Response> => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "const resolverWithLongerName = async ({\n" ++
        "    fileName,\n" ++
        "}: {\n" ++
        "    url: string;\n" ++
        "    fileName: string;\n" ++
        "}): Promise<Response> => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "f(async ({ fileName }: { url: string; fileName: string }): Promise<Response> => {\n" ++
        "    return 1;\n" ++
        "});\n";

    try expect_formatted(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "const x = c\n" ++
        "    ? ({ fileName }: { url: string; fileName: string }): Promise<Response> => {\n" ++
        "          return 1;\n" ++
        "      }\n" ++
        "    : undefined;\n";

    try expect_formatted(&.{ .source = source_h, .wanted = source_h });

    const source_i = "const x = c\n" ++
        "    ? async ({ fileName }: { url: string; fileName: string }) => {\n" ++
        "          return 1;\n" ++
        "      }\n" ++
        "    : undefined;\n";

    try expect_formatted(&.{ .source = source_i, .wanted = source_i });

    const source_j = "const x = c\n" ++
        "    ? ({ fileName }: { url: string; fileNameXYZ: string }): Promise<Response> => {\n" ++
        "          return 1;\n" ++
        "      }\n" ++
        "    : undefined;\n";

    try expect_formatted(&.{ .source = source_j, .wanted = source_j });

    const source_k = "const x = c\n" ++
        "    ? ({ fileName }: { url: string; fileNameXYZWVU: string }): Promise<Response> " ++
        "=> {\n" ++
        "          return 1;\n" ++
        "      }\n" ++
        "    : undefined;\n";

    try expect_formatted(&.{ .source = source_k, .wanted = source_k });

    const source_l = "const x = c\n" ++
        "    ? ({ fileName }: { url: string; fileName: string }): PromiseLongerResponseXY " ++
        "=> {\n" ++
        "          return 1;\n" ++
        "      }\n" ++
        "    : undefined;\n";

    try expect_formatted(&.{ .source = source_l, .wanted = source_l });

    const source_m = "const x = c\n" ++
        "    ? ({ fileName }: { url: string; fileNameXYZWVU: string }): PromiseXYZWVUQ => {\n" ++
        "          return 1;\n" ++
        "      }\n" ++
        "    : undefined;\n";

    try expect_formatted(&.{ .source = source_m, .wanted = source_m });

    const source_n = "const x = c\n" ++
        "    ? ({ fileName }: { url: string; fileNameXYZWVU: string; abcdefghijk: X }) => {\n" ++
        "          return 1;\n" ++
        "      }\n" ++
        "    : undefined;\n";

    try expect_formatted(&.{ .source = source_n, .wanted = source_n });

    const source_o = "const x = c\n" ++
        "    ? (fileNameXYZ: { url: string; fileNameXYZWVU: string }): Promise<Response> => " ++
        "{\n" ++
        "          return 1;\n" ++
        "      }\n" ++
        "    : undefined;\n" ++
        "function f() {\n" ++
        "    return ({ fileName }: { url: string; fileNameXYZWVUABCD: string }): " ++
        "Promise<Response> => {\n" ++
        "        return 1;\n" ++
        "    };\n" ++
        "}\n";

    const wanted_o = "const x = c\n" ++
        "    ? (fileNameXYZ: { url: string; fileNameXYZWVU: string }): Promise<Response> => " ++
        "{\n" ++
        "          return 1;\n" ++
        "      }\n" ++
        "    : undefined;\n" ++
        "function f() {\n" ++
        "    return ({\n" ++
        "        fileName,\n" ++
        "    }: {\n" ++
        "        url: string;\n" ++
        "        fileNameXYZWVUABCD: string;\n" ++
        "    }): Promise<Response> => {\n" ++
        "        return 1;\n" ++
        "    };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_o, .wanted = wanted_o });

    const source_p = "const x = c\n" ++
        "    ? ({ fileName }: { url: string; fileNameXYZWVU: string }): Promise<Response> =>\n" ++
        "          1\n" ++
        "    : undefined;\n";

    const wanted_p = "const x = c\n" ++
        "    ? ({ fileName }: { url: string; fileNameXYZWVU: string }): Promise<Response> " ++
        "=> 1\n" ++
        "    : undefined;\n";

    try expect_formatted(&.{ .source = source_p, .wanted = wanted_p });
}

test "a sole typed pattern of a signature is hugged and its type breaks with it" {
    const source_a = "interface I {\n" ++
        "    m(eventTarget: EventTarget, { test, result, anchor }: { test?: TestCase; " ++
        "result?: TestResult; anchor?: string }): void;\n" ++
        "}\n" ++
        "abstract class A {\n" ++
        "    abstract m(eventTarget: EventTarget, { test, result, anchor }: { test?: " ++
        "TestCase; result?: TestResult; anchor?: string }): void;\n" ++
        "}\n" ++
        "class N {\n" ++
        "    constructor(eventTarget: EventTarget, { test, result, anchor }: { test?: " ++
        "TestCase; result?: TestResult; anchor?: string }) {}\n" ++
        "}\n" ++
        "type F = (eventTarget: EventTarget, { test, result, anchor }: { test?: TestCase; " ++
        "result?: TestResult; anchor?: string }) => void;\n" ++
        "function f({ test, result, anchor }: { test?: TestCase | TestCaseSummary; result?: " ++
        "TestResult | TestResultSummary; anchor?: string }, searchParams: URLSearchParams) " ++
        "{}\n" ++
        "const g = ({ test, result, anchor }: { test?: TestCase | TestCaseSummary; result?: " ++
        "TestResult | TestResultSummary; anchor?: string }, searchParams: URLSearchParams) " ++
        "=> {};\n" ++
        "function h(searchParams: URLSearchParams, { test, result, anchor }: { test?: " ++
        "TestCase | TestCaseSummary; result?: TestResult | TestResultSummary; anchor?: " ++
        "string }) {}\n" ++
        "class K {\n" ++
        "    m({ test, result, anchor }: { test?: TestCase | TestCaseSummary; result?: " ++
        "TestResult | TestResultSummary; anchor?: string }, searchParams: URLSearchParams) " ++
        "{}\n" ++
        "}\n" ++
        "function k({ testCaseIdentifier, resultIdentifier, anchorIdentifier, otherThing }: " ++
        "Props, searchParams: URLSearchParams) {}\n";

    const wanted_a = "interface I {\n" ++
        "    m(\n" ++
        "        eventTarget: EventTarget,\n" ++
        "        {\n" ++
        "            test,\n" ++
        "            result,\n" ++
        "            anchor,\n" ++
        "        }: { test?: TestCase; result?: TestResult; anchor?: string },\n" ++
        "    ): void;\n" ++
        "}\n" ++
        "abstract class A {\n" ++
        "    abstract m(\n" ++
        "        eventTarget: EventTarget,\n" ++
        "        {\n" ++
        "            test,\n" ++
        "            result,\n" ++
        "            anchor,\n" ++
        "        }: { test?: TestCase; result?: TestResult; anchor?: string },\n" ++
        "    ): void;\n" ++
        "}\n" ++
        "class N {\n" ++
        "    constructor(\n" ++
        "        eventTarget: EventTarget,\n" ++
        "        {\n" ++
        "            test,\n" ++
        "            result,\n" ++
        "            anchor,\n" ++
        "        }: { test?: TestCase; result?: TestResult; anchor?: string },\n" ++
        "    ) {}\n" ++
        "}\n" ++
        "type F = (\n" ++
        "    eventTarget: EventTarget,\n" ++
        "    { test, result, anchor }: { test?: TestCase; result?: TestResult; anchor?: " ++
        "string },\n" ++
        ") => void;\n" ++
        "function f(\n" ++
        "    {\n" ++
        "        test,\n" ++
        "        result,\n" ++
        "        anchor,\n" ++
        "    }: {\n" ++
        "        test?: TestCase | TestCaseSummary;\n" ++
        "        result?: TestResult | TestResultSummary;\n" ++
        "        anchor?: string;\n" ++
        "    },\n" ++
        "    searchParams: URLSearchParams,\n" ++
        ") {}\n" ++
        "const g = (\n" ++
        "    {\n" ++
        "        test,\n" ++
        "        result,\n" ++
        "        anchor,\n" ++
        "    }: {\n" ++
        "        test?: TestCase | TestCaseSummary;\n" ++
        "        result?: TestResult | TestResultSummary;\n" ++
        "        anchor?: string;\n" ++
        "    },\n" ++
        "    searchParams: URLSearchParams,\n" ++
        ") => {};\n" ++
        "function h(\n" ++
        "    searchParams: URLSearchParams,\n" ++
        "    {\n" ++
        "        test,\n" ++
        "        result,\n" ++
        "        anchor,\n" ++
        "    }: {\n" ++
        "        test?: TestCase | TestCaseSummary;\n" ++
        "        result?: TestResult | TestResultSummary;\n" ++
        "        anchor?: string;\n" ++
        "    },\n" ++
        ") {}\n" ++
        "class K {\n" ++
        "    m(\n" ++
        "        {\n" ++
        "            test,\n" ++
        "            result,\n" ++
        "            anchor,\n" ++
        "        }: {\n" ++
        "            test?: TestCase | TestCaseSummary;\n" ++
        "            result?: TestResult | TestResultSummary;\n" ++
        "            anchor?: string;\n" ++
        "        },\n" ++
        "        searchParams: URLSearchParams,\n" ++
        "    ) {}\n" ++
        "}\n" ++
        "function k(\n" ++
        "    { testCaseIdentifier, resultIdentifier, anchorIdentifier, otherThing }: Props,\n" ++
        "    searchParams: URLSearchParams,\n" ++
        ") {}\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "function f({ test, result, anchor }: { test?: TestCase | " ++
        "TestCaseSummary; result?: TestResult | TestResultSummary; anchor?: " ++
        "string }) {}\n" ++
        "abstract class N {\n" ++
        "    abstract m(eventTarget: EventTarget, { test, result, anchor }: { test?: " ++
        "TestCase; result?: TestResult; anchor?: string }): void;\n" ++
        "}\n";

    const wanted_b = "function f({\n" ++
        "    test,\n" ++
        "    result,\n" ++
        "    anchor,\n" ++
        "}: {\n" ++
        "    test?: TestCase | TestCaseSummary;\n" ++
        "    result?: TestResult | TestResultSummary;\n" ++
        "    anchor?: string;\n" ++
        "}) {}\n" ++
        "abstract class N {\n" ++
        "    abstract m(\n" ++
        "        eventTarget: EventTarget,\n" ++
        "        {\n" ++
        "            test,\n" ++
        "            result,\n" ++
        "            anchor,\n" ++
        "        }: { test?: TestCase; result?: TestResult; anchor?: string },\n" ++
        "    ): void;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "class N {\n" ++
        "    constructor({ url, sameDocument, historyState, state, key, id, index }: { url: " ++
        "string; sameDocument: boolean; historyState: unknown; state?: unknown }) {}\n" ++
        "}\n";

    const wanted_c = "class N {\n" ++
        "    constructor({\n" ++
        "        url,\n" ++
        "        sameDocument,\n" ++
        "        historyState,\n" ++
        "        state,\n" ++
        "        key,\n" ++
        "        id,\n" ++
        "        index,\n" ++
        "    }: {\n" ++
        "        url: string;\n" ++
        "        sameDocument: boolean;\n" ++
        "        historyState: unknown;\n" ++
        "        state?: unknown;\n" ++
        "    }) {}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "class N {\n" ++
        "    constructor(eventTarget: EventTarget, url: string | null, { id, key, index, " ++
        "sameDocument, state, historyState }: { id: string; key: string; index: number; " ++
        "sameDocument: boolean; historyState: unknown; state?: unknown }) {}\n" ++
        "}\n" ++
        "function f(eventTarget: EventTarget, url: string | null, { id, key, index, " ++
        "sameDocument, state, historyState }: { id: string; key: string; index: number; " ++
        "sameDocument: boolean; historyState: unknown; state?: unknown }) {}\n";

    const wanted_d = "class N {\n" ++
        "    constructor(\n" ++
        "        eventTarget: EventTarget,\n" ++
        "        url: string | null,\n" ++
        "        {\n" ++
        "            id,\n" ++
        "            key,\n" ++
        "            index,\n" ++
        "            sameDocument,\n" ++
        "            state,\n" ++
        "            historyState,\n" ++
        "        }: {\n" ++
        "            id: string;\n" ++
        "            key: string;\n" ++
        "            index: number;\n" ++
        "            sameDocument: boolean;\n" ++
        "            historyState: unknown;\n" ++
        "            state?: unknown;\n" ++
        "        },\n" ++
        "    ) {}\n" ++
        "}\n" ++
        "function f(\n" ++
        "    eventTarget: EventTarget,\n" ++
        "    url: string | null,\n" ++
        "    {\n" ++
        "        id,\n" ++
        "        key,\n" ++
        "        index,\n" ++
        "        sameDocument,\n" ++
        "        state,\n" ++
        "        historyState,\n" ++
        "    }: {\n" ++
        "        id: string;\n" ++
        "        key: string;\n" ++
        "        index: number;\n" ++
        "        sameDocument: boolean;\n" ++
        "        historyState: unknown;\n" ++
        "        state?: unknown;\n" ++
        "    },\n" ++
        ") {}\n";

    try expect_formatted(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "class N {\n" ++
        "    constructor(eventTarget: EventTarget, { test, result, anchor }: { test?: " ++
        "TestCase; result?: TestResult; anchor?: string });\n" ++
        "    constructor(...a: any[]) {}\n" ++
        "}\n";

    const wanted_e = "class N {\n" ++
        "    constructor(\n" ++
        "        eventTarget: EventTarget,\n" ++
        "        {\n" ++
        "            test,\n" ++
        "            result,\n" ++
        "            anchor,\n" ++
        "        }: { test?: TestCase; result?: TestResult; anchor?: string },\n" ++
        "    );\n" ++
        "    constructor(...a: any[]) {}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "foo(({ buffer, context } = {}): Promise<string> | undefined => { " ++
        "return 1; });\n" ++
        "foo(({ buffer, context, another, more, anotherone, mmmm } = {}): Promise<string> | " ++
        "undefined => { return 1; });\n" ++
        "foo(({ buffer, context, another, more, anotherone, mmmm }: T = {}): " ++
        "Promise<string> | undefined => { return 1; });\n" ++
        "const y = ({ buffer, context, another, more, anotherone, mmmm } = {}): " ++
        "Promise<string> | undefined => { return 1; };\n" ++
        "const z = ({ buffer, context, another, more, anotherone, mmmm } = {}): " ++
        "Promise<string> => { return 1111111; };\n" ++
        "function f({ buffer, context, another, more, anotherone, mmmm } = {}): " ++
        "Promise<string> | undefined { return 1; }\n" ++
        "class K1 {\n" ++
        "    constructor({ buffer, context, another, more }: { buffer: string; context: " ++
        "number; aaa: b });\n" ++
        "    constructor({ buffer, context }: { buffer: string });\n" ++
        "    foo({ buffer, context, another, more }: { buffer: string; context: number; " ++
        "aaaaaaaaaaaaaaa: b });\n" ++
        "    foo() {}\n" ++
        "}\n" ++
        "interface K2 {\n" ++
        "    ({ buffer, context, another, more }: { buffer: string; context: number; " ++
        "aaaaaaaaaaaaaaa: b });\n" ++
        "    new ({ buffer, context, another, more }: { buffer: string; context: number; " ++
        "aaaaaaaaaaa: b });\n" ++
        "    foo({ buffer, context, another, more }: { buffer: string; context: number; " ++
        "aaaaaaaaaaaaaaa: b });\n" ++
        "}\n";

    const wanted_f = "foo(({ buffer, context } = {}): Promise<string> | undefined => {\n" ++
        "    return 1;\n" ++
        "});\n" ++
        "foo(\n" ++
        "    ({\n" ++
        "        buffer,\n" ++
        "        context,\n" ++
        "        another,\n" ++
        "        more,\n" ++
        "        anotherone,\n" ++
        "        mmmm,\n" ++
        "    } = {}): Promise<string> | undefined => {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        ");\n" ++
        "foo(\n" ++
        "    ({\n" ++
        "        buffer,\n" ++
        "        context,\n" ++
        "        another,\n" ++
        "        more,\n" ++
        "        anotherone,\n" ++
        "        mmmm,\n" ++
        "    }: T = {}): Promise<string> | undefined => {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        ");\n" ++
        "const y = ({\n" ++
        "    buffer,\n" ++
        "    context,\n" ++
        "    another,\n" ++
        "    more,\n" ++
        "    anotherone,\n" ++
        "    mmmm,\n" ++
        "} = {}): Promise<string> | undefined => {\n" ++
        "    return 1;\n" ++
        "};\n" ++
        "const z = ({\n" ++
        "    buffer,\n" ++
        "    context,\n" ++
        "    another,\n" ++
        "    more,\n" ++
        "    anotherone,\n" ++
        "    mmmm,\n" ++
        "} = {}): Promise<string> => {\n" ++
        "    return 1111111;\n" ++
        "};\n" ++
        "function f({\n" ++
        "    buffer,\n" ++
        "    context,\n" ++
        "    another,\n" ++
        "    more,\n" ++
        "    anotherone,\n" ++
        "    mmmm,\n" ++
        "} = {}): Promise<string> | undefined {\n" ++
        "    return 1;\n" ++
        "}\n" ++
        "class K1 {\n" ++
        "    constructor({\n" ++
        "        buffer,\n" ++
        "        context,\n" ++
        "        another,\n" ++
        "        more,\n" ++
        "    }: { buffer: string; context: number; aaa: b });\n" ++
        "    constructor({ buffer, context }: { buffer: string });\n" ++
        "    foo({\n" ++
        "        buffer,\n" ++
        "        context,\n" ++
        "        another,\n" ++
        "        more,\n" ++
        "    }: {\n" ++
        "        buffer: string;\n" ++
        "        context: number;\n" ++
        "        aaaaaaaaaaaaaaa: b;\n" ++
        "    });\n" ++
        "    foo() {}\n" ++
        "}\n" ++
        "interface K2 {\n" ++
        "    ({\n" ++
        "        buffer,\n" ++
        "        context,\n" ++
        "        another,\n" ++
        "        more,\n" ++
        "    }: {\n" ++
        "        buffer: string;\n" ++
        "        context: number;\n" ++
        "        aaaaaaaaaaaaaaa: b;\n" ++
        "    });\n" ++
        "    new ({\n" ++
        "        buffer,\n" ++
        "        context,\n" ++
        "        another,\n" ++
        "        more,\n" ++
        "    }: {\n" ++
        "        buffer: string;\n" ++
        "        context: number;\n" ++
        "        aaaaaaaaaaa: b;\n" ++
        "    });\n" ++
        "    foo({\n" ++
        "        buffer,\n" ++
        "        context,\n" ++
        "        another,\n" ++
        "        more,\n" ++
        "    }: {\n" ++
        "        buffer: string;\n" ++
        "        context: number;\n" ++
        "        aaaaaaaaaaaaaaa: b;\n" ++
        "    });\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "class N5 { constructor({ url, sameDocument, historyState, state, key, " ++
        "id, index }: { url: string; sameDocument: boolean }) {} }\n" ++
        "class N6 { constructoo({ url, sameDocument, historyState, state, key, id, index }: " ++
        "{ url: string; sameDocument: boolean }) {} }\n" ++
        "class N7 { constructor(a, { url, sameDocument, historyState, state, key, id, index " ++
        "}: { url: string; sameDocument: boolean }) {} }\n" ++
        "class N8 { constructor({ url, sameDocument, historyState, state, key, id, index }: " ++
        "{ url: string; sameDocument: boolean } = {}) {} }\n" ++
        "class N9 { constructor({ url }: { url: string; sameDocument: boolean; " ++
        "historyState: string; state: string; }) {} }\n" ++
        "class N10 { constructor({ url }: { url: string; sameDocument: boolean; " ++
        "historyState: string; state: string; }); }\n" ++
        "class N11 { constructor({ url, aaaaaaaaaaaa, bbbbbbbbbbbbb, " ++
        "cccccccccccccccccccccccccccccccccccccccccccccccc }: Aa) }\n" ++
        "class N12 { constructor({ url, aaaaaaaaaaaa, bbbbbbbbbbbbb, " ++
        "cccccccccccccccccccccccccccccccccccccccccccccccc }) {} }\n" ++
        "class N13 { constructor({ url, sameDocument, historyState, state, key, id }: { " ++
        "url: string; sameDocument: boolean }) { a; } }\n" ++
        "interface N14 { new ({ url, sameDocument, historyState, state, key, id, index }: { " ++
        "url: string; sameDocument: boolean }) }\n" ++
        "interface N15 { new ({ url, sameDocument, historyState, state, key, id, index }: { " ++
        "url: string; sameDocument: boolean }): A }\n" ++
        "type N16 = new ({ url, sameDocument, historyState, state, key, id, index }: { url: " ++
        "string; sameDocument: boolean }) => void;\n" ++
        "type N17 = ({ url, sameDocument, historyState, state, key, id, index }: { url: " ++
        "string; sameDocument: boolean }) => void;\n";

    const wanted_g = "class N5 {\n" ++
        "    constructor({\n" ++
        "        url,\n" ++
        "        sameDocument,\n" ++
        "        historyState,\n" ++
        "        state,\n" ++
        "        key,\n" ++
        "        id,\n" ++
        "        index,\n" ++
        "    }: { url: string; sameDocument: boolean }) {}\n" ++
        "}\n" ++
        "class N6 {\n" ++
        "    constructoo({\n" ++
        "        url,\n" ++
        "        sameDocument,\n" ++
        "        historyState,\n" ++
        "        state,\n" ++
        "        key,\n" ++
        "        id,\n" ++
        "        index,\n" ++
        "    }: {\n" ++
        "        url: string;\n" ++
        "        sameDocument: boolean;\n" ++
        "    }) {}\n" ++
        "}\n" ++
        "class N7 {\n" ++
        "    constructor(\n" ++
        "        a,\n" ++
        "        {\n" ++
        "            url,\n" ++
        "            sameDocument,\n" ++
        "            historyState,\n" ++
        "            state,\n" ++
        "            key,\n" ++
        "            id,\n" ++
        "            index,\n" ++
        "        }: { url: string; sameDocument: boolean },\n" ++
        "    ) {}\n" ++
        "}\n" ++
        "class N8 {\n" ++
        "    constructor({\n" ++
        "        url,\n" ++
        "        sameDocument,\n" ++
        "        historyState,\n" ++
        "        state,\n" ++
        "        key,\n" ++
        "        id,\n" ++
        "        index,\n" ++
        "    }: { url: string; sameDocument: boolean } = {}) {}\n" ++
        "}\n" ++
        "class N9 {\n" ++
        "    constructor({\n" ++
        "        url,\n" ++
        "    }: { url: string; sameDocument: boolean; historyState: string; state: string " ++
        "}) {}\n" ++
        "}\n" ++
        "class N10 {\n" ++
        "    constructor({\n" ++
        "        url,\n" ++
        "    }: { url: string; sameDocument: boolean; historyState: string; state: string " ++
        "});\n" ++
        "}\n" ++
        "class N11 {\n" ++
        "    constructor({\n" ++
        "        url,\n" ++
        "        aaaaaaaaaaaa,\n" ++
        "        bbbbbbbbbbbbb,\n" ++
        "        cccccccccccccccccccccccccccccccccccccccccccccccc,\n" ++
        "    }: Aa);\n" ++
        "}\n" ++
        "class N12 {\n" ++
        "    constructor({\n" ++
        "        url,\n" ++
        "        aaaaaaaaaaaa,\n" ++
        "        bbbbbbbbbbbbb,\n" ++
        "        cccccccccccccccccccccccccccccccccccccccccccccccc,\n" ++
        "    }) {}\n" ++
        "}\n" ++
        "class N13 {\n" ++
        "    constructor({\n" ++
        "        url,\n" ++
        "        sameDocument,\n" ++
        "        historyState,\n" ++
        "        state,\n" ++
        "        key,\n" ++
        "        id,\n" ++
        "    }: { url: string; sameDocument: boolean }) {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n" ++
        "interface N14 {\n" ++
        "    new ({\n" ++
        "        url,\n" ++
        "        sameDocument,\n" ++
        "        historyState,\n" ++
        "        state,\n" ++
        "        key,\n" ++
        "        id,\n" ++
        "        index,\n" ++
        "    }: {\n" ++
        "        url: string;\n" ++
        "        sameDocument: boolean;\n" ++
        "    });\n" ++
        "}\n" ++
        "interface N15 {\n" ++
        "    new ({\n" ++
        "        url,\n" ++
        "        sameDocument,\n" ++
        "        historyState,\n" ++
        "        state,\n" ++
        "        key,\n" ++
        "        id,\n" ++
        "        index,\n" ++
        "    }: {\n" ++
        "        url: string;\n" ++
        "        sameDocument: boolean;\n" ++
        "    }): A;\n" ++
        "}\n" ++
        "type N16 = new ({\n" ++
        "    url,\n" ++
        "    sameDocument,\n" ++
        "    historyState,\n" ++
        "    state,\n" ++
        "    key,\n" ++
        "    id,\n" ++
        "    index,\n" ++
        "}: {\n" ++
        "    url: string;\n" ++
        "    sameDocument: boolean;\n" ++
        "}) => void;\n" ++
        "type N17 = ({\n" ++
        "    url,\n" ++
        "    sameDocument,\n" ++
        "    historyState,\n" ++
        "    state,\n" ++
        "    key,\n" ++
        "    id,\n" ++
        "    index,\n" ++
        "}: {\n" ++
        "    url: string;\n" ++
        "    sameDocument: boolean;\n" ++
        "}) => void;\n";

    try expect_formatted(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "declare function f(eventTarget: EventTarget, { test, result, anchor " ++
        "}: { test?: TestCase; result?: TestResult; anchor?: string }): void;\n" ++
        "declare class N {\n" ++
        "    constructor(eventTarget: EventTarget, url: string | null, { id, key, index, " ++
        "sameDocument, state, historyState }: { id: string; key: string; index: number; " ++
        "sameDocument: boolean; historyState: unknown; state?: unknown });\n" ++
        "}\n" ++
        "declare class N {\n" ++
        "    m(eventTarget: EventTarget, { test, result, anchor }: { test?: TestCase; " ++
        "result?: TestResult; anchor?: string }): void;\n" ++
        "}\n" ++
        "declare class N {\n" ++
        "    constructor({ url, sameDocument, historyState, state, key, id, index }: { url: " ++
        "string; sameDocument: boolean; historyState: unknown; state?: unknown });\n" ++
        "}\n" ++
        "declare function f(eventTarget: EventTarget, url: string | null, { id, key, index, " ++
        "sameDocument, state, historyState }: { id: string; key: string; index: number; " ++
        "sameDocument: boolean; historyState: unknown; state?: unknown }): void;\n" ++
        "declare class N {\n" ++
        "    constructor(eventTarget: EventTarget, { test, result, anchor }: { test?: " ++
        "TestCase; result?: TestResult; anchor?: string });\n" ++
        "}\n";

    const wanted_h = "declare function f(\n" ++
        "    eventTarget: EventTarget,\n" ++
        "    { test, result, anchor }: { test?: TestCase; result?: TestResult; anchor?: " ++
        "string },\n" ++
        "): void;\n" ++
        "declare class N {\n" ++
        "    constructor(\n" ++
        "        eventTarget: EventTarget,\n" ++
        "        url: string | null,\n" ++
        "        {\n" ++
        "            id,\n" ++
        "            key,\n" ++
        "            index,\n" ++
        "            sameDocument,\n" ++
        "            state,\n" ++
        "            historyState,\n" ++
        "        }: {\n" ++
        "            id: string;\n" ++
        "            key: string;\n" ++
        "            index: number;\n" ++
        "            sameDocument: boolean;\n" ++
        "            historyState: unknown;\n" ++
        "            state?: unknown;\n" ++
        "        },\n" ++
        "    );\n" ++
        "}\n" ++
        "declare class N {\n" ++
        "    m(\n" ++
        "        eventTarget: EventTarget,\n" ++
        "        {\n" ++
        "            test,\n" ++
        "            result,\n" ++
        "            anchor,\n" ++
        "        }: { test?: TestCase; result?: TestResult; anchor?: string },\n" ++
        "    ): void;\n" ++
        "}\n" ++
        "declare class N {\n" ++
        "    constructor({\n" ++
        "        url,\n" ++
        "        sameDocument,\n" ++
        "        historyState,\n" ++
        "        state,\n" ++
        "        key,\n" ++
        "        id,\n" ++
        "        index,\n" ++
        "    }: { url: string; sameDocument: boolean; historyState: unknown; state?: " ++
        "unknown });\n" ++
        "}\n" ++
        "declare function f(\n" ++
        "    eventTarget: EventTarget,\n" ++
        "    url: string | null,\n" ++
        "    {\n" ++
        "        id,\n" ++
        "        key,\n" ++
        "        index,\n" ++
        "        sameDocument,\n" ++
        "        state,\n" ++
        "        historyState,\n" ++
        "    }: {\n" ++
        "        id: string;\n" ++
        "        key: string;\n" ++
        "        index: number;\n" ++
        "        sameDocument: boolean;\n" ++
        "        historyState: unknown;\n" ++
        "        state?: unknown;\n" ++
        "    },\n" ++
        "): void;\n" ++
        "declare class N {\n" ++
        "    constructor(\n" ++
        "        eventTarget: EventTarget,\n" ++
        "        {\n" ++
        "            test,\n" ++
        "            result,\n" ++
        "            anchor,\n" ++
        "        }: { test?: TestCase; result?: TestResult; anchor?: string },\n" ++
        "    );\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_h, .wanted = wanted_h });
}

test "a short union return type stays on the line of its colon" {
    const source_a = "export function useLocalStorage<S>(key: string, defaultValue: S): [S, " ++
        "(newV: S | ((oldV: S | undefined) => S)) => void] {\n" ++
        "    return 1;\n" ++
        "}\n" ++
        "export function useLocal(key: string, defaultValueLonger: S, more: number): " ++
        "[(newV: S | T) => void] {\n" ++
        "    return 1;\n" ++
        "}\n";

    const wanted_a = "export function useLocalStorage<S>(\n" ++
        "    key: string,\n" ++
        "    defaultValue: S,\n" ++
        "): [S, (newV: S | ((oldV: S | undefined) => S)) => void] {\n" ++
        "    return 1;\n" ++
        "}\n" ++
        "export function useLocal(\n" ++
        "    key: string,\n" ++
        "    defaultValueLonger: S,\n" ++
        "    more: number,\n" ++
        "): [(newV: S | T) => void] {\n" ++
        "    return 1;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "export function useLocal(key: string, defaultValueLonger: S, more: " ++
        "number): [S, (newV: S) => void] {\n" ++
        "    return 1;\n" ++
        "}\n";

    const wanted_b = "export function useLocal(\n" ++
        "    key: string,\n" ++
        "    defaultValueLonger: S,\n" ++
        "    more: number,\n" ++
        "): [S, (newV: S) => void] {\n" ++
        "    return 1;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "export function useLocal(key: string, defaultValueLonger: S, more: " ++
        "numberX): [S, S | T] {\n" ++
        "    return 1;\n" ++
        "}\n";

    const wanted_c = "export function useLocal(\n" ++
        "    key: string,\n" ++
        "    defaultValueLonger: S,\n" ++
        "    more: numberX,\n" ++
        "): [S, S | T] {\n" ++
        "    return 1;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "export function useLocal(key: string, defaultValueLonger: S, " ++
        "moreAAAA: number): { a: (newV: S | T) => void } {\n" ++
        "    return 1;\n" ++
        "}\n";

    const wanted_d = "export function useLocal(\n" ++
        "    key: string,\n" ++
        "    defaultValueLonger: S,\n" ++
        "    moreAAAA: number,\n" ++
        "): { a: (newV: S | T) => void } {\n" ++
        "    return 1;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "export function useLocal(key: string): [S, (newV: S | T) => void] {\n" ++
        "    return 1;\n" ++
        "}\n" ++
        "type X = Foo<VeryLongTypeArgumentNameNumberOne, VeryLongTypeArgumentNameNumberTwo, " ++
        "[S, (newV: S | T) => void]>;\n" ++
        "const f = (key: string, defaultValueLongerNameXYZW: S, moreParameterName: number): " ++
        "[S, (newV: S | T) => void] => 1;\n" ++
        "function g(veryLongArgumentNameNumberOne: string, veryLongArgumentNameNumberTwo: " ++
        "[S, (newV: S | T) => void]) {}\n" ++
        "type T = [S, (newV: S | ((oldV: S | undefined) => S)) => void];\n" ++
        "let x: [S, (newV: S | ((oldV: S) => S)) => void];\n";

    const wanted_e = "export function useLocal(key: string): [S, (newV: S | T) => void] {\n" ++
        "    return 1;\n" ++
        "}\n" ++
        "type X = Foo<\n" ++
        "    VeryLongTypeArgumentNameNumberOne,\n" ++
        "    VeryLongTypeArgumentNameNumberTwo,\n" ++
        "    [S, (newV: S | T) => void]\n" ++
        ">;\n" ++
        "const f = (\n" ++
        "    key: string,\n" ++
        "    defaultValueLongerNameXYZW: S,\n" ++
        "    moreParameterName: number,\n" ++
        "): [S, (newV: S | T) => void] => 1;\n" ++
        "function g(\n" ++
        "    veryLongArgumentNameNumberOne: string,\n" ++
        "    veryLongArgumentNameNumberTwo: [S, (newV: S | T) => void],\n" ++
        ") {}\n" ++
        "type T = [S, (newV: S | ((oldV: S | undefined) => S)) => void];\n" ++
        "let x: [S, (newV: S | ((oldV: S) => S)) => void];\n";

    try expect_formatted(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "let x: (newV: S | ((oldV: S) => S)) => void;\n";

    try expect_formatted(&.{ .source = source_f, .wanted = source_f });

    const source_g = "let x: [(newV: S | T) => void];\n";

    try expect_formatted(&.{ .source = source_g, .wanted = source_g });

    const source_h = "let x: [S, (newV: S | T) => void];\n";

    try expect_formatted(&.{ .source = source_h, .wanted = source_h });

    const source_i = "let x: [S, (newV: S | (() => S)) => void];\n" ++
        "export function useLocal(key: string, defaultValueLonger: S, more: number): [S, " ++
        "(newV: S | T) => void] {\n" ++
        "    return 1;\n" ++
        "}\n";

    const wanted_i = "let x: [S, (newV: S | (() => S)) => void];\n" ++
        "export function useLocal(\n" ++
        "    key: string,\n" ++
        "    defaultValueLonger: S,\n" ++
        "    more: number,\n" ++
        "): [S, (newV: S | T) => void] {\n" ++
        "    return 1;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "export function useLocal(key: string, defaultValueLonger: S, more: " ++
        "number): (newV: S | T) => void {\n" ++
        "    return 1;\n" ++
        "}\n";

    const wanted_j = "export function useLocal(\n" ++
        "    key: string,\n" ++
        "    defaultValueLonger: S,\n" ++
        "    more: number,\n" ++
        "): (newV: S | T) => void {\n" ++
        "    return 1;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_j, .wanted = wanted_j });
}

test "a union in a tuple takes parentheses when it breaks" {
    const source_a = "export interface A {\n" ++
        "    \"capitalized-comments\": Linter.RuleEntry<\n" ++
        "        [\n" ++
        "            \"always\" | \"never\",\n" ++
        "            (\n" ++
        "                | CapitalizedCommentsCommonOptions\n" ++
        "                | Partial<{\n" ++
        "                      line: CapitalizedCommentsCommonOptions;\n" ++
        "                      block: CapitalizedCommentsCommonOptions;\n" ++
        "                  }>\n" ++
        "            ),\n" ++
        "        ]\n" ++
        "    >;\n" ++
        "}\n" ++
        "type B = [\n" ++
        "    \"always\" | \"never\",\n" ++
        "    (\n" ++
        "        | CapitalizedCommentsCommonOptions\n" ++
        "        | Partial<{\n" ++
        "              line: CapitalizedCommentsCommonOptions;\n" ++
        "              block: CapitalizedCommentsCommonOptions;\n" ++
        "          }>\n" ++
        "    ),\n" ++
        "];\n" ++
        "type C = [a, \"always\" | \"never\" | { enforce: Array<{\n" ++
        "                      blankLine: \"always\" | \"never\";\n" ++
        "                      prev: \"method\" | \"field\" | \"*\"; }> } ];\n" ++
        "type D = [a, \"always\" | {\n" ++
        "    enforce: b } ];\n" ++
        "type E = [a, \"always\" | C<{\n" ++
        "    enforce: b }> ];\n";

    const wanted_a = "export interface A {\n" ++
        "    \"capitalized-comments\": Linter.RuleEntry<\n" ++
        "        [\n" ++
        "            \"always\" | \"never\",\n" ++
        "            (\n" ++
        "                | CapitalizedCommentsCommonOptions\n" ++
        "                | Partial<{\n" ++
        "                      line: CapitalizedCommentsCommonOptions;\n" ++
        "                      block: CapitalizedCommentsCommonOptions;\n" ++
        "                  }>\n" ++
        "            ),\n" ++
        "        ]\n" ++
        "    >;\n" ++
        "}\n" ++
        "type B = [\n" ++
        "    \"always\" | \"never\",\n" ++
        "    (\n" ++
        "        | CapitalizedCommentsCommonOptions\n" ++
        "        | Partial<{\n" ++
        "              line: CapitalizedCommentsCommonOptions;\n" ++
        "              block: CapitalizedCommentsCommonOptions;\n" ++
        "          }>\n" ++
        "    ),\n" ++
        "];\n" ++
        "type C = [\n" ++
        "    a,\n" ++
        "    (\n" ++
        "        | \"always\"\n" ++
        "        | \"never\"\n" ++
        "        | {\n" ++
        "              enforce: Array<{\n" ++
        "                  blankLine: \"always\" | \"never\";\n" ++
        "                  prev: \"method\" | \"field\" | \"*\";\n" ++
        "              }>;\n" ++
        "          }\n" ++
        "    ),\n" ++
        "];\n" ++
        "type D = [\n" ++
        "    a,\n" ++
        "    (\n" ++
        "        | \"always\"\n" ++
        "        | {\n" ++
        "              enforce: b;\n" ++
        "          }\n" ++
        "    ),\n" ++
        "];\n" ++
        "type E = [\n" ++
        "    a,\n" ++
        "    (\n" ++
        "        | \"always\"\n" ++
        "        | C<{\n" ++
        "              enforce: b;\n" ++
        "          }>\n" ++
        "    ),\n" ++
        "];\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "type B = [\n" ++
        "    \"always\" | \"never\",\n" ++
        "    CapitalizedCommentsCommonOptionsxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx | " ++
        "CapitalizedCommentsCommonOptions2,\n" ++
        "];\n" ++
        "type C = [\n" ++
        "    \"always\" | \"never\",\n" ++
        "    (CapitalizedCommentsCommonOptionsxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx | " ++
        "CapitalizedCommentsCommonOptions2),\n" ++
        "];\n" ++
        "type D = [\n" ++
        "    (CapitalizedCommentsCommonOptionsxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx | " ++
        "CapitalizedCommentsCommonOptions2),\n" ++
        "];\n" ++
        "type E = [a, (b | c)];\n" ++
        "type F = [a, b | {\n" ++
        "    a: string }];\n" ++
        "type G = [b | {\n" ++
        "    a: string }];\n" ++
        "type H = [a, null | {\n" ++
        "    a: string }];\n" ++
        "type I = [a, {\n" ++
        "    a: string } | null];\n" ++
        "type J = [a, {\n" ++
        "    a: string } | b];\n" ++
        "type K = [a, {\n" ++
        "    a: string } | b | c];\n";

    const wanted_b = "type B = [\n" ++
        "    \"always\" | \"never\",\n" ++
        "    (\n" ++
        "        | CapitalizedCommentsCommonOptionsxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "        | CapitalizedCommentsCommonOptions2\n" ++
        "    ),\n" ++
        "];\n" ++
        "type C = [\n" ++
        "    \"always\" | \"never\",\n" ++
        "    (\n" ++
        "        | CapitalizedCommentsCommonOptionsxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "        | CapitalizedCommentsCommonOptions2\n" ++
        "    ),\n" ++
        "];\n" ++
        "type D = [\n" ++
        "    | CapitalizedCommentsCommonOptionsxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
        "    | CapitalizedCommentsCommonOptions2,\n" ++
        "];\n" ++
        "type E = [a, b | c];\n" ++
        "type F = [\n" ++
        "    a,\n" ++
        "    (\n" ++
        "        | b\n" ++
        "        | {\n" ++
        "              a: string;\n" ++
        "          }\n" ++
        "    ),\n" ++
        "];\n" ++
        "type G = [\n" ++
        "    | b\n" ++
        "    | {\n" ++
        "          a: string;\n" ++
        "      },\n" ++
        "];\n" ++
        "type H = [\n" ++
        "    a,\n" ++
        "    null | {\n" ++
        "        a: string;\n" ++
        "    },\n" ++
        "];\n" ++
        "type I = [\n" ++
        "    a,\n" ++
        "    {\n" ++
        "        a: string;\n" ++
        "    } | null,\n" ++
        "];\n" ++
        "type J = [\n" ++
        "    a,\n" ++
        "    (\n" ++
        "        | {\n" ++
        "              a: string;\n" ++
        "          }\n" ++
        "        | b\n" ++
        "    ),\n" ++
        "];\n" ++
        "type K = [\n" ++
        "    a,\n" ++
        "    (\n" ++
        "        | {\n" ++
        "              a: string;\n" ++
        "          }\n" ++
        "        | b\n" ++
        "        | c\n" ++
        "    ),\n" ++
        "];\n";

    try expect_formatted(&.{ .source = source_b, .wanted = wanted_b });
}

test "a blank line before the last comment of a condition is kept" {
    const source = "function f() {\n" ++
        "    if (\n" ++
        "        (\n" ++
        "            a\n" ++
        "            && b // c\n" ++
        "        ) || (\n" ++
        "            // e\n" ++
        "            d\n" ++
        "            && e // f\n" ++
        "            && g\n" ++
        "        )\n" ++
        "\n" ++
        "        // Disabled for now\n" ++
        "        // enums\n" ++
        "        /* || (\n" ++
        "            // Exported enum\n" ++
        "        )*/\n" ++
        "    ) {\n" ++
        "        h();\n" ++
        "    }\n" ++
        "    const x = (\n" ++
        "        a && b\n" ++
        "    )\n" ++
        "\n" ++
        "    // c\n" ++
        "    ;\n" ++
        "    if (\n" ++
        "        a && b\n" ++
        "\n" ++
        "        // c\n" ++
        "    ) {\n" ++
        "        h();\n" ++
        "    }\n" ++
        "    if (\n" ++
        "        (a || b)\n" ++
        "\n" ++
        "        // c\n" ++
        "    ) {\n" ++
        "        h();\n" ++
        "    }\n" ++
        "    if (\n" ++
        "        (a)\n" ++
        "\n" ++
        "        // c\n" ++
        "    ) {\n" ++
        "        h();\n" ++
        "    }\n" ++
        "    if (\n" ++
        "        a && (b || c)\n" ++
        "\n" ++
        "        // c\n" ++
        "    ) {\n" ++
        "        h();\n" ++
        "    }\n" ++
        "}\n";

    const wanted = "function f() {\n" ++
        "    if (\n" ++
        "        (a && b) || // c\n" ++
        "        // e\n" ++
        "        (d &&\n" ++
        "            e && // f\n" ++
        "            g)\n" ++
        "\n" ++
        "        // Disabled for now\n" ++
        "        // enums\n" ++
        "        /* || (\n" ++
        "            // Exported enum\n" ++
        "        )*/\n" ++
        "    ) {\n" ++
        "        h();\n" ++
        "    }\n" ++
        "    const x = a && b;\n" ++
        "\n" ++
        "    // c\n" ++
        "    if (\n" ++
        "        a &&\n" ++
        "        b\n" ++
        "\n" ++
        "        // c\n" ++
        "    ) {\n" ++
        "        h();\n" ++
        "    }\n" ++
        "    if (\n" ++
        "        a ||\n" ++
        "        b\n" ++
        "\n" ++
        "        // c\n" ++
        "    ) {\n" ++
        "        h();\n" ++
        "    }\n" ++
        "    if (\n" ++
        "        a\n" ++
        "\n" ++
        "        // c\n" ++
        "    ) {\n" ++
        "        h();\n" ++
        "    }\n" ++
        "    if (\n" ++
        "        a &&\n" ++
        "        (b || c)\n" ++
        "\n" ++
        "        // c\n" ++
        "    ) {\n" ++
        "        h();\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "the bar of a union of one member is dropped at every depth" {
    const source = "type A6 = | (| (| (| A\n" ++
        "          // A comment to force break\n" ++
        "          | B)));\n" ++
        "type A6 = (| (| (| A\n" ++
        "          // A comment to force break\n" ++
        "          | B)));\n" ++
        "type A6 = (| A\n" ++
        "          // A comment to force break\n" ++
        "          | B);\n" ++
        "type A6 = | (| A\n" ++
        "          // A comment to force break\n" ++
        "          | B);\n" ++
        "type A6 = | (A\n" ++
        "          // A comment to force break\n" ++
        "          | B);\n" ++
        "type A6 = | ((A\n" ++
        "          // A comment to force break\n" ++
        "          | B));\n" ++
        "type A6 = /*1*/ | (| A\n" ++
        "          // A comment to force break\n" ++
        "          | B);\n" ++
        "type A6 =\n" ++
        "    /*1*/ | (| A\n" ++
        "          // A comment to force break\n" ++
        "          | B);\n" ++
        "type A6 = | (\n" ++
        "      | A\n" ++
        "          // A comment to force break\n" ++
        "          | B);\n" ++
        "type A6 = /*1*/ | (\n" ++
        "      | A\n" ++
        "          // A comment to force break\n" ++
        "          | B);\n" ++
        "type A6 = /*1*/ | A\n" ++
        "          // A comment to force break\n" ++
        "          | B;\n" ++
        "type A6 =\n" ++
        "    /*1*/ | A\n" ++
        "          // A comment to force break\n" ++
        "          | B;\n";

    const wanted = "type A6 =\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B;\n" ++
        "type A6 =\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B;\n" ++
        "type A6 =\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B;\n" ++
        "type A6 =\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B;\n" ++
        "type A6 =\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B;\n" ++
        "type A6 =\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B;\n" ++
        "type A6 =\n" ++
        "    /*1*/\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B;\n" ++
        "type A6 =\n" ++
        "    /*1*/\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B;\n" ++
        "type A6 =\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B;\n" ++
        "type A6 =\n" ++
        "    /*1*/\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B;\n" ++
        "type A6 =\n" ++
        "    /*1*/\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B;\n" ++
        "type A6 =\n" ++
        "    /*1*/\n" ++
        "    | A\n" ++
        "    // A comment to force break\n" ++
        "    | B;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "the parentheses of a setter never break" {
    const source_a = "class A {\n" ++
        "    set foo(valueeeeeeeeeeeeeeeeeeeeeeeeeee: Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
        "| Bbbbbbbbbbbbbbbbbbbbbbb) {}\n" ++
        "}\n";

    const wanted_a = "class A {\n" ++
        "    set foo(valueeeeeeeeeeeeeeeeeeeeeeeeeee:\n" ++
        "        | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        | Bbbbbbbbbbbbbbbbbbbbbbb) {}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class A {\n" ++
        "    set foo(valueeeeeeeeeeeeeeeeeeeeeeeeeee: " ++
        "Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) {}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_b, .wanted = source_b });

    const source_c = "class A {\n" ++
        "    set foo(valueeeeeeeeeeeeeeeeeeeeeeeeeee: { a: " ++
        "Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, b: Bbbbbbbbbbbbbbbbb }) {}\n" ++
        "}\n";

    const wanted_c = "class A {\n" ++
        "    set foo(valueeeeeeeeeeeeeeeeeeeeeeeeeee: {\n" ++
        "        a: Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa;\n" ++
        "        b: Bbbbbbbbbbbbbbbbb;\n" ++
        "    }) {}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "class A {\n" ++
        "    set foo(value: string,) {}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_d, .wanted = source_d });

    const source_e = "class A {\n" ++
        "    set foo(value: (aaaaaaaaaaaaaaaaaaaaaaaaaa: Aaaaaaaaaaaaaaaaaaaaaaa, " ++
        "bbbbbbbbbbbbbbbbbbbbbb: B) => void) {}\n" ++
        "}\n";

    const wanted_e = "class A {\n" ++
        "    set foo(value: (\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaa: Aaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbb: B,\n" ++
        "    ) => void) {}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "class A {\n" ++
        "    set foo(value: Map<Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
        "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb>) {}\n" ++
        "}\n";

    const wanted_f = "class A {\n" ++
        "    set foo(value: Map<\n" ++
        "        Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    >) {}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "class A {\n" ++
        "    set foo(\n" ++
        "        value: string\n" ++
        "    ) {}\n" ++
        "}\n";

    const wanted_g = "class A {\n" ++
        "    set foo(value: string) {}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "class A {\n" ++
        "    set foo(/* c */ value: string) {}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_h, .wanted = source_h });

    const source_i = "class A {\n" ++
        "    set foo(value: string // c\n" ++
        "        ) {}\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    set foo(value: Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | Bbbbbbbbbbbbbbbbbbbbbbb " ++
        "| Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb);\n" ++
        "}\n";

    const wanted_i = "class A {\n" ++
        "    set foo(value: string) {\n" ++
        "        // c\n" ++
        "    }\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    set foo(value:\n" ++
        "        | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        | Bbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb);\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "abstract class A {\n" ++
        "    abstract set foo(value: Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | " ++
        "Bbbbbbbbbbbbbbbbbbbbbbb | Bbbbbbbbbbbbbbbbbbbbbbbbb);\n" ++
        "}\n";

    const wanted_j = "abstract class A {\n" ++
        "    abstract set foo(value:\n" ++
        "        | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        | Bbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        | Bbbbbbbbbbbbbbbbbbbbbbbbb);\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_j, .wanted = wanted_j });

    const source_k = "class A {\n" ++
        "    set foo(value: | \"aaaaaaaaaaaaaaaaaaaaaaaaaa\" | " ++
        "\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\" | \"cccccccccccccccccccccccc\") {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    const wanted_k = "class A {\n" ++
        "    set foo(value:\n" ++
        "        | \"aaaaaaaaaaaaaaaaaaaaaaaaaa\"\n" ++
        "        | \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
        "        | \"cccccccccccccccccccccccc\") {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_k, .wanted = wanted_k });
}

test "a union in the tuple of a return type breaks after the parameters" {
    const source_a = "function* allTargetOptions(target: workspaces.TargetDefinition): " ++
        "Iterable<[string | undefined, Record<string, json.JsonValue | " ++
        "undefined>]> {\n" ++
        "    a;\n" ++
        "}\n";

    const wanted_a = "function* allTargetOptions(\n" ++
        "    target: workspaces.TargetDefinition,\n" ++
        "): Iterable<[string | undefined, Record<string, json.JsonValue | undefined>]> {\n" ++
        "    a;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "function* allTargetOptions(target: workspaces.TargetDefinition): " ++
        "Iterable<[string, Record<string, json.JsonValue | undefined>, " ++
        "aaaaaaa]> {\n" ++
        "    a;\n" ++
        "}\n";

    const wanted_b = "function* allTargetOptions(\n" ++
        "    target: workspaces.TargetDefinition,\n" ++
        "): Iterable<[string, Record<string, json.JsonValue | undefined>, aaaaaaa]> {\n" ++
        "    a;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "function allTargetOptions(target: workspaces.TargetDefinition): " ++
        "[string | undefined, Record<string, json.JsonValue | undefined>] {\n" ++
        "    a;\n" ++
        "}\n";

    const wanted_c = "function allTargetOptions(\n" ++
        "    target: workspaces.TargetDefinition,\n" ++
        "): [string | undefined, Record<string, json.JsonValue | undefined>] {\n" ++
        "    a;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "function allTargetOptions(target: workspaces.TargetDefinition): " ++
        "Iterable<string | undefined, Record<string, json.JsonValue | " ++
        "undefined>> {\n" ++
        "    a;\n" ++
        "}\n" ++
        "class A {\n" ++
        "    private toEncodeDecodeParameters(opts?: { uri?: vscode.Uri; encoding?: string " ++
        "}): [UriComponents | undefined, { encoding: string } | undefined] {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    const wanted_d = "function allTargetOptions(\n" ++
        "    target: workspaces.TargetDefinition,\n" ++
        "): Iterable<string | undefined, Record<string, json.JsonValue | undefined>> {\n" ++
        "    a;\n" ++
        "}\n" ++
        "class A {\n" ++
        "    private toEncodeDecodeParameters(opts?: {\n" ++
        "        uri?: vscode.Uri;\n" ++
        "        encoding?: string;\n" ++
        "    }): [UriComponents | undefined, { encoding: string } | undefined] {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "class A {\n" ++
        "    private toEncodeDecodeParameters(opts?: { uri?: vscode.Uri; encoding?: string " ++
        "}): [UriComponents, { encoding: string }, aaaaaaaaaaaaaaa] {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    const wanted_e = "class A {\n" ++
        "    private toEncodeDecodeParameters(opts?: {\n" ++
        "        uri?: vscode.Uri;\n" ++
        "        encoding?: string;\n" ++
        "    }): [UriComponents, { encoding: string }, aaaaaaaaaaaaaaa] {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "class A {\n" ++
        "    private toEncodeDecodeParameters(opts?: { uri?: vscode.Uri; encoding?: string " ++
        "}): [UriComponents | undefined, B] {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    const wanted_f = "class A {\n" ++
        "    private toEncodeDecodeParameters(opts?: {\n" ++
        "        uri?: vscode.Uri;\n" ++
        "        encoding?: string;\n" ++
        "    }): [UriComponents | undefined, B] {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "class A {\n" ++
        "    private toEncodeDecodeParameters(opts: Aaaaaaaaaaaaaaaaaaaaaaaaaaaaa, b: B): " ++
        "[UriComponents | undefined, { encoding: string } | undefined] {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n" ++
        "const f = (opts: Aaaaaaaaaaaaaaaaaaaaaaaaaaaaa, b: B): [UriComponents | undefined, " ++
        "{ encoding: string } | undefined] => {\n" ++
        "    a;\n" ++
        "};\n";

    const wanted_g = "class A {\n" ++
        "    private toEncodeDecodeParameters(\n" ++
        "        opts: Aaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        b: B,\n" ++
        "    ): [UriComponents | undefined, { encoding: string } | undefined] {\n" ++
        "        a;\n" ++
        "    }\n" ++
        "}\n" ++
        "const f = (\n" ++
        "    opts: Aaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "    b: B,\n" ++
        "): [UriComponents | undefined, { encoding: string } | undefined] => {\n" ++
        "    a;\n" ++
        "};\n";

    try expect_formatted(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "function f(opts: Aaaaaaaaaaaaaaaaaaaaaaaaaaaaa): [UriComponents | " ++
        "undefined, { encodinggggggggggggggggggggg: string } | undefined, " ++
        "Aaaaaaaaaa] {\n" ++
        "    a;\n" ++
        "}\n";

    const wanted_h = "function f(\n" ++
        "    opts: Aaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "): [\n" ++
        "    UriComponents | undefined,\n" ++
        "    { encodinggggggggggggggggggggg: string } | undefined,\n" ++
        "    Aaaaaaaaaa,\n" ++
        "] {\n" ++
        "    a;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_h, .wanted = wanted_h });

    const source_i = "function f(): [UriComponents | undefined, { " ++
        "encodinggggggggggggggggggggg: string } | undefined, Aaaaaaaaaa] {\n" ++
        "    a;\n" ++
        "}\n";

    const wanted_i = "function f(): [\n" ++
        "    UriComponents | undefined,\n" ++
        "    { encodinggggggggggggggggggggg: string } | undefined,\n" ++
        "    Aaaaaaaaaa,\n" ++
        "] {\n" ++
        "    a;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "function f(): Promise<[UriComponents | undefined, { " ++
        "encodinggggggggggggggggggggg: string } | undefined, Aaaa]> {\n" ++
        "    a;\n" ++
        "}\n";

    const wanted_j = "function f(): Promise<\n" ++
        "    [\n" ++
        "        UriComponents | undefined,\n" ++
        "        { encodinggggggggggggggggggggg: string } | undefined,\n" ++
        "        Aaaa,\n" ++
        "    ]\n" ++
        "> {\n" ++
        "    a;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_j, .wanted = wanted_j });

    const source_k = "function f(a: B): " ++
        "Promise<[UriComponentsssssssssssssssssssssssssssssssss | undefined, { " ++
        "encodinggggggggggggggggggggg: string } | undefined, Aaaa]> {\n" ++
        "    a;\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    allTargetOptions(target: workspaces.TargetDefinition): Iterable<[string | " ++
        "undefined, Record<string, json.JsonValue | undefined>]>;\n" ++
        "}\n" ++
        "type A = (target: workspaces.TargetDefinition) => Iterable<[string | undefined, " ++
        "Record<string, json.JsonValue | undefined>]>;\n";

    const wanted_k = "function f(\n" ++
        "    a: B,\n" ++
        "): Promise<\n" ++
        "    [\n" ++
        "        UriComponentsssssssssssssssssssssssssssssssss | undefined,\n" ++
        "        { encodinggggggggggggggggggggg: string } | undefined,\n" ++
        "        Aaaa,\n" ++
        "    ]\n" ++
        "> {\n" ++
        "    a;\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    allTargetOptions(\n" ++
        "        target: workspaces.TargetDefinition,\n" ++
        "    ): Iterable<[string | undefined, Record<string, json.JsonValue | undefined>]>;\n" ++
        "}\n" ++
        "type A = (\n" ++
        "    target: workspaces.TargetDefinition,\n" ++
        ") => Iterable<[string | undefined, Record<string, json.JsonValue | undefined>]>;\n";

    try expect_formatted(&.{ .source = source_k, .wanted = wanted_k });
}

test "a return type that breaks leaves a sole parameter on the line" {
    const source_a = "export function d<T>(\n" ++
        "  options: A,\n" ++
        "): D<\n" ++
        "  P,\n" ++
        "  // c\n" ++
        "  // d\n" ++
        "  unknown extends T ? true : false,\n" ++
        "  R\n" ++
        ">\n" ++
        "export function d<T>(\n" ++
        "  options: A,\n" ++
        "): D<\n" ++
        "  P,\n" ++
        "  // c\n" ++
        "  unknown extends T ? true : false,\n" ++
        "  R\n" ++
        ">\n" ++
        "export function d<T>(\n" ++
        "  options: A,\n" ++
        "): D<\n" ++
        "  P,\n" ++
        "  // c\n" ++
        "  // d\n" ++
        "  Q,\n" ++
        "  R\n" ++
        ">\n" ++
        "type X = D<\n" ++
        "  P,\n" ++
        "  // c\n" ++
        "  // d\n" ++
        "  unknown extends T ? true : false,\n" ++
        "  R\n" ++
        ">\n" ++
        "declare class A {\n" ++
        "    set a(handler: // c\n" ++
        "    ((this: N, ev: E) => any) | null);\n" ++
        "}\n" ++
        "declare class A {\n" ++
        "    set a(handler: // c\n" ++
        "    B | null);\n" ++
        "}\n" ++
        "declare class A {\n" ++
        "    set oncurrententrychange(handler: // tslint:disable-next-line:no-any\n" ++
        "    ((this: Navigation, ev: NavigationCurrentEntryChangeEvent) => any) | null);\n" ++
        "}\n" ++
        "class A {\n" ++
        "    set a(handler: // c\n" ++
        "    ((this: N, ev: E) => any) | null) { b; }\n" ++
        "}\n";

    const wanted_a = "export function d<T>(options: A): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "    unknown extends T ? true : false,\n" ++
        "    R\n" ++
        ">;\n" ++
        "export function d<T>(options: A): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    unknown extends T ? true : false,\n" ++
        "    R\n" ++
        ">;\n" ++
        "export function d<T>(options: A): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "    Q,\n" ++
        "    R\n" ++
        ">;\n" ++
        "type X = D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "    unknown extends T ? true : false,\n" ++
        "    R\n" ++
        ">;\n" ++
        "declare class A {\n" ++
        "    set a(handler: // c\n" ++
        "    ((this: N, ev: E) => any) | null);\n" ++
        "}\n" ++
        "declare class A {\n" ++
        "    set a(handler: // c\n" ++
        "    B | null);\n" ++
        "}\n" ++
        "declare class A {\n" ++
        "    set oncurrententrychange(handler: // tslint:disable-next-line:no-any\n" ++
        "    ((this: Navigation, ev: NavigationCurrentEntryChangeEvent) => any) | null);\n" ++
        "}\n" ++
        "class A {\n" ++
        "    set a(handler: // c\n" ++
        "    ((this: N, ev: E) => any) | null) {\n" ++
        "        b;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class A {\n" ++
        "    set a(handler: // c\n" ++
        "    B) { b; }\n" ++
        "}\n" ++
        "function d(): D<P, // c\n" ++
        "Q> {}\n";

    const wanted_b = "class A {\n" ++
        "    set a(handler: // c\n" ++
        "    B) {\n" ++
        "        b;\n" ++
        "    }\n" ++
        "}\n" ++
        "function d(): D<\n" ++
        "    P, // c\n" ++
        "    Q\n" ++
        "> {}\n";

    try expect_formatted(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "const d = (): D<P,\n" ++
        "// c\n" ++
        "Q> => {};\n" ++
        "class A {\n" ++
        "    d(a): D<P,\n" ++
        "// c\n" ++
        "Q> {}\n" ++
        "}\n";

    const wanted_c = "const d = (): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        "> => {};\n" ++
        "class A {\n" ++
        "    d(a): D<\n" ++
        "        P,\n" ++
        "        // c\n" ++
        "        Q\n" ++
        "    > {}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "function d(options: A): D<P,\n" ++
        "// c\n" ++
        "Q> { return 1; }\n";

    const wanted_d = "function d(options: A): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        "> {\n" ++
        "    return 1;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "function d(options: A): D<P, Q\n" ++
        "// c\n" ++
        "> { return 1; }\n";

    const wanted_e = "function d(options: A): D<\n" ++
        "    P,\n" ++
        "    Q\n" ++
        "    // c\n" ++
        "> {\n" ++
        "    return 1;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "function d(options: A): D<\n" ++
        "// c\n" ++
        "P, Q\n" ++
        "> { return 1; }\n" ++
        "let x: D<P,\n" ++
        "// c\n" ++
        "Q> = 1;\n" ++
        "declare function d(options: A): D<P,\n" ++
        "// c\n" ++
        "Q>;\n" ++
        "type F = (options: A) => D<P,\n" ++
        "// c\n" ++
        "Q>;\n" ++
        "f<P,\n" ++
        "// c\n" ++
        "Q>(a);\n" ++
        "class A extends B<P,\n" ++
        "// c\n" ++
        "Q> {}\n";

    const wanted_f = "function d(options: A): D<\n" ++
        "    // c\n" ++
        "    P,\n" ++
        "    Q\n" ++
        "> {\n" ++
        "    return 1;\n" ++
        "}\n" ++
        "let x: D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        "> = 1;\n" ++
        "declare function d(options: A): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        ">;\n" ++
        "type F = (options: A) => D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        ">;\n" ++
        "f<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        ">(a);\n" ++
        "class A extends B<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        "> {}\n";

    try expect_formatted(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "function d(options: A): D<P, /* c */ Q> { return 1; }\n";

    const wanted_g = "function d(options: A): D<P, /* c */ Q> {\n" ++
        "    return 1;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "function d(options: A): D<P,\n" ++
        "/* c */\n" ++
        "Q> { return 1; }\n";

    const wanted_h = "function d(options: A): D<\n" ++
        "    P,\n" ++
        "    /* c */\n" ++
        "    Q\n" ++
        "> {\n" ++
        "    return 1;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_h, .wanted = wanted_h });

    const source_i = "type F = (a: A, b: B) => D<P,\n" ++
        "// c\n" ++
        "Q>;\n" ++
        "function d(a: A, b: B): D<P,\n" ++
        "// c\n" ++
        "Q> {}\n" ++
        "type F = (a: A) => D<P, {\n" ++
        "q: r }>;\n" ++
        "type F = (a: A, b: B) => D<P, {\n" ++
        "q: r }>;\n" ++
        "type F = new (a: A) => D<P,\n" ++
        "// c\n" ++
        "Q>;\n" ++
        "type F = (a: A) => [P,\n" ++
        "// c\n" ++
        "Q];\n" ++
        "type F = (a: A) => D<P, Q\n" ++
        "// c\n" ++
        ">;\n" ++
        "type F = (a: A) => D<\n" ++
        "// c\n" ++
        "P, Q>;\n" ++
        "type F = <T>(a: A) => D<P,\n" ++
        "// c\n" ++
        "Q>;\n" ++
        "type F = (a: A) => (b: B) => D<P,\n" ++
        "// c\n" ++
        "Q>;\n" ++
        "let f: (a: A) => D<P,\n" ++
        "// c\n" ++
        "Q>;\n" ++
        "f((a: A): D<P,\n" ++
        "// c\n" ++
        "Q> => {});\n" ++
        "type F = (a: { b: C }) => D<P,\n" ++
        "// c\n" ++
        "Q>;\n" ++
        "type F = (a: A | B) => D<P, // c\n" ++
        "Q>;\n";

    const wanted_i = "type F = (\n" ++
        "    a: A,\n" ++
        "    b: B,\n" ++
        ") => D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        ">;\n" ++
        "function d(\n" ++
        "    a: A,\n" ++
        "    b: B,\n" ++
        "): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        "> {}\n" ++
        "type F = (a: A) => D<\n" ++
        "    P,\n" ++
        "    {\n" ++
        "        q: r;\n" ++
        "    }\n" ++
        ">;\n" ++
        "type F = (\n" ++
        "    a: A,\n" ++
        "    b: B,\n" ++
        ") => D<\n" ++
        "    P,\n" ++
        "    {\n" ++
        "        q: r;\n" ++
        "    }\n" ++
        ">;\n" ++
        "type F = new (\n" ++
        "    a: A,\n" ++
        ") => D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        ">;\n" ++
        "type F = (a: A) => [\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q,\n" ++
        "];\n" ++
        "type F = (a: A) => D<\n" ++
        "    P,\n" ++
        "    Q\n" ++
        "    // c\n" ++
        ">;\n" ++
        "type F = (a: A) => D<\n" ++
        "    // c\n" ++
        "    P,\n" ++
        "    Q\n" ++
        ">;\n" ++
        "type F = <T>(a: A) => D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        ">;\n" ++
        "type F = (a: A) => (b: B) => D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        ">;\n" ++
        "let f: (a: A) => D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        ">;\n" ++
        "f(\n" ++
        "    (\n" ++
        "        a: A,\n" ++
        "    ): D<\n" ++
        "        P,\n" ++
        "        // c\n" ++
        "        Q\n" ++
        "    > => {},\n" ++
        ");\n" ++
        "type F = (a: { b: C }) => D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        ">;\n" ++
        "type F = (a: A | B) => D<\n" ++
        "    P, // c\n" ++
        "    Q\n" ++
        ">;\n";

    try expect_formatted(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "function d(a: A, b: B): D<P, {\n" ++
        "c: d }> {}\n";

    const wanted_j = "function d(\n" ++
        "    a: A,\n" ++
        "    b: B,\n" ++
        "): D<\n" ++
        "    P,\n" ++
        "    {\n" ++
        "        c: d;\n" ++
        "    }\n" ++
        "> {}\n";

    try expect_formatted(&.{ .source = source_j, .wanted = wanted_j });

    const source_k = "function d(a: A, b: B): {\n" ++
        "c: d } {}\n" ++
        "class K { d(a: A, b: B): D<P,\n" ++
        "// c\n" ++
        "Q> {} }\n";

    const wanted_k = "function d(\n" ++
        "    a: A,\n" ++
        "    b: B,\n" ++
        "): {\n" ++
        "    c: d;\n" ++
        "} {}\n" ++
        "class K {\n" ++
        "    d(\n" ++
        "        a: A,\n" ++
        "        b: B,\n" ++
        "    ): D<\n" ++
        "        P,\n" ++
        "        // c\n" ++
        "        Q\n" ++
        "    > {}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_k, .wanted = wanted_k });

    const source_l = "class K { d(a: A): D<P,\n" ++
        "// c\n" ++
        "Q> {} }\n" ++
        "const f = (a: A, b: B): D<P,\n" ++
        "// c\n" ++
        "Q> => {};\n";

    const wanted_l = "class K {\n" ++
        "    d(a: A): D<\n" ++
        "        P,\n" ++
        "        // c\n" ++
        "        Q\n" ++
        "    > {}\n" ++
        "}\n" ++
        "const f = (\n" ++
        "    a: A,\n" ++
        "    b: B,\n" ++
        "): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        "> => {};\n";

    try expect_formatted(&.{ .source = source_l, .wanted = wanted_l });

    const source_m = "const f = (a: A): D<P,\n" ++
        "// c\n" ++
        "Q> => {};\n" ++
        "interface K { d(a: A, b: B): D<P,\n" ++
        "// c\n" ++
        "Q>; e(a: A): D<P,\n" ++
        "// c\n" ++
        "Q>; }\n" ++
        "function d(a: A, b: B): [P,\n" ++
        "// c\n" ++
        "Q] {}\n";

    const wanted_m = "const f = (\n" ++
        "    a: A,\n" ++
        "): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        "> => {};\n" ++
        "interface K {\n" ++
        "    d(\n" ++
        "        a: A,\n" ++
        "        b: B,\n" ++
        "    ): D<\n" ++
        "        P,\n" ++
        "        // c\n" ++
        "        Q\n" ++
        "    >;\n" ++
        "    e(a: A): D<\n" ++
        "        P,\n" ++
        "        // c\n" ++
        "        Q\n" ++
        "    >;\n" ++
        "}\n" ++
        "function d(\n" ++
        "    a: A,\n" ++
        "    b: B,\n" ++
        "): [\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q,\n" ++
        "] {}\n";

    try expect_formatted(&.{ .source = source_m, .wanted = wanted_m });

    const source_n = "function d(a: A): [P,\n" ++
        "// c\n" ++
        "Q] {}\n" ++
        "declare function d(a: A, b: B): D<P,\n" ++
        "// c\n" ++
        "Q>;\n";

    const wanted_n = "function d(a: A): [\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q,\n" ++
        "] {}\n" ++
        "declare function d(\n" ++
        "    a: A,\n" ++
        "    b: B,\n" ++
        "): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        ">;\n";

    try expect_formatted(&.{ .source = source_n, .wanted = wanted_n });

    const source_o = "function d<T>(a: A): D<P,\n" ++
        "// c\n" ++
        "Q> {}\n";

    const wanted_o = "function d<T>(a: A): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        "> {}\n";

    try expect_formatted(&.{ .source = source_o, .wanted = wanted_o });

    const source_p = "function d<T, U>(a: A): D<P,\n" ++
        "// c\n" ++
        "Q> {}\n";

    const wanted_p = "function d<T, U>(\n" ++
        "    a: A,\n" ++
        "): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        "> {}\n";

    try expect_formatted(&.{ .source = source_p, .wanted = wanted_p });

    const source_q = "function d(\n" ++
        "    a: A,\n" ++
        "): D<P,\n" ++
        "// c\n" ++
        "Q> {}\n";

    const wanted_q = "function d(a: A): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        "> {}\n";

    try expect_formatted(&.{ .source = source_q, .wanted = wanted_q });

    const source_r = "function d(\n" ++
        "    a: A,\n" ++
        "): {\n" ++
        "c: d } {}\n" ++
        "type F = (\n" ++
        "    a: A,\n" ++
        ") => D<P,\n" ++
        "// c\n" ++
        "Q>;\n" ++
        "class I { d(\n" ++
        "    a: A,\n" ++
        "): D<P,\n" ++
        "// c\n" ++
        "Q> {} }\n" ++
        "export function d<T>(\n" ++
        "  options: A,\n" ++
        "): D<\n" ++
        "  P,\n" ++
        "  // c\n" ++
        "  Q,\n" ++
        "  R\n" ++
        ">;\n" ++
        "export function d<T>(options: A): D<\n" ++
        "  P,\n" ++
        "  // c\n" ++
        "  Q,\n" ++
        "  R\n" ++
        ">\n" ++
        "type F = (\n" ++
        "    a: A,\n" ++
        ") => {\n" ++
        "c: d };\n" ++
        "const f = (\n" ++
        "    a: A,\n" ++
        "): D<P, {\n" ++
        "c: d }> => {};\n";

    const wanted_r = "function d(a: A): {\n" ++
        "    c: d;\n" ++
        "} {}\n" ++
        "type F = (a: A) => D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q\n" ++
        ">;\n" ++
        "class I {\n" ++
        "    d(a: A): D<\n" ++
        "        P,\n" ++
        "        // c\n" ++
        "        Q\n" ++
        "    > {}\n" ++
        "}\n" ++
        "export function d<T>(options: A): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q,\n" ++
        "    R\n" ++
        ">;\n" ++
        "export function d<T>(options: A): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q,\n" ++
        "    R\n" ++
        ">;\n" ++
        "type F = (a: A) => {\n" ++
        "    c: d;\n" ++
        "};\n" ++
        "const f = (\n" ++
        "    a: A,\n" ++
        "): D<\n" ++
        "    P,\n" ++
        "    {\n" ++
        "        c: d;\n" ++
        "    }\n" ++
        "> => {};\n";

    try expect_formatted(&.{ .source = source_r, .wanted = wanted_r });

    const source_s = "function f(a: string): {\n" ++
        "    offset: number;\n" ++
        "    templateName: string;\n" ++
        "    isDirective: boolean;\n" ++
        "    overrideKind?: string;\n" ++
        "} | null {\n" ++
        "    return null;\n" ++
        "}\n" ++
        "export function d(options: { a: B } & C<A> & D<E>): D<\n" ++
        "  P,\n" ++
        "  // c\n" ++
        "  // d\n" ++
        "  unknown extends T ? true : false,\n" ++
        "  R\n" ++
        ">\n" ++
        "export function d(options: { a?: B;\n" ++
        "/** c */\n" ++
        "c: d } & C<A> & D<E<F, string>>): D<\n" ++
        "  P,\n" ++
        "  // c\n" ++
        "  // d\n" ++
        "  unknown extends T ? true : false,\n" ++
        "  R\n" ++
        ">\n" ++
        "export function d<\n" ++
        "  // c\n" ++
        "  A\n" ++
        ">(options: { a?: B;\n" ++
        "/** c */\n" ++
        "c: d } & C<A, {}, // Defaults\n" ++
        "B> & D<E<F, string>>): D<\n" ++
        "  P,\n" ++
        "  // c\n" ++
        "  // d\n" ++
        "  unknown extends T ? true : false,\n" ++
        "  R\n" ++
        ">\n" ++
        "export function d(a: C<A, {}, // Defaults\n" ++
        "B>): D<\n" ++
        "  P,\n" ++
        "  // c\n" ++
        "  Q,\n" ++
        "  R\n" ++
        ">\n" ++
        "export function d(options: Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
        "& Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb): D<\n" ++
        "  P,\n" ++
        "  // c\n" ++
        "  Q,\n" ++
        "  R\n" ++
        ">\n";

    const wanted_s = "function f(a: string): {\n" ++
        "    offset: number;\n" ++
        "    templateName: string;\n" ++
        "    isDirective: boolean;\n" ++
        "    overrideKind?: string;\n" ++
        "} | null {\n" ++
        "    return null;\n" ++
        "}\n" ++
        "export function d(options: { a: B } & C<A> & D<E>): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "    unknown extends T ? true : false,\n" ++
        "    R\n" ++
        ">;\n" ++
        "export function d(\n" ++
        "    options: {\n" ++
        "        a?: B;\n" ++
        "        /** c */\n" ++
        "        c: d;\n" ++
        "    } & C<A> &\n" ++
        "        D<E<F, string>>,\n" ++
        "): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "    unknown extends T ? true : false,\n" ++
        "    R\n" ++
        ">;\n" ++
        "export function d<\n" ++
        "    // c\n" ++
        "    A,\n" ++
        ">(\n" ++
        "    options: {\n" ++
        "        a?: B;\n" ++
        "        /** c */\n" ++
        "        c: d;\n" ++
        "    } & C<\n" ++
        "        A,\n" ++
        "        {}, // Defaults\n" ++
        "        B\n" ++
        "    > &\n" ++
        "        D<E<F, string>>,\n" ++
        "): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "    unknown extends T ? true : false,\n" ++
        "    R\n" ++
        ">;\n" ++
        "export function d(\n" ++
        "    a: C<\n" ++
        "        A,\n" ++
        "        {}, // Defaults\n" ++
        "        B\n" ++
        "    >,\n" ++
        "): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q,\n" ++
        "    R\n" ++
        ">;\n" ++
        "export function d(\n" ++
        "    options: Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &\n" ++
        "        Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "): D<\n" ++
        "    P,\n" ++
        "    // c\n" ++
        "    Q,\n" ++
        "    R\n" ++
        ">;\n";

    try expect_formatted(&.{ .source = source_s, .wanted = wanted_s });
}

test "the last comment of type arguments keeps its line" {
    const source_a = "let a: D<P, Q\n" ++
        "// c\n" ++
        ">;\n";

    const wanted_a = "let a: D<\n" ++
        "    P,\n" ++
        "    Q\n" ++
        "    // c\n" ++
        ">;\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "let a = b<P, Q\n" ++
        "// c\n" ++
        ">();\n" ++
        "function f<P, Q\n" ++
        "// c\n" ++
        ">() {}\n";

    const wanted_b = "let a = b<\n" ++
        "    P,\n" ++
        "    Q\n" ++
        "    // c\n" ++
        ">();\n" ++
        "function f<\n" ++
        "    P,\n" ++
        "    Q,\n" ++
        "    // c\n" ++
        ">() {}\n";

    try expect_formatted(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "let a: [P, Q\n" ++
        "// c\n" ++
        "];\n";

    const wanted_c = "let a: [\n" ++
        "    P,\n" ++
        "    Q,\n" ++
        "    // c\n" ++
        "];\n";

    try expect_formatted(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "let a: D<P, Q\n" ++
        "/* c */\n" ++
        ">;\n";

    const wanted_d = "let a: D<\n" ++
        "    P,\n" ++
        "    Q\n" ++
        "    /* c */\n" ++
        ">;\n";

    try expect_formatted(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "let a: D<P, Q /* c */\n" ++
        ">;\n";

    const wanted_e = "let a: D<P, Q /* c */>;\n";

    try expect_formatted(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "let a: D<P, Q // c\n" ++
        ">;\n" ++
        "class A<P, Q\n" ++
        "// c\n" ++
        "> {}\n";

    const wanted_f = "let a: D<\n" ++
        "    P,\n" ++
        "    Q // c\n" ++
        ">;\n" ++
        "class A<\n" ++
        "    P,\n" ++
        "    Q,\n" ++
        "    // c\n" ++
        "> {}\n";

    try expect_formatted(&.{ .source = source_f, .wanted = wanted_f });
}

test "an arrow with a return type keeps its body on the line in a conditional branch" {
    const source = "a ? (b): B => d : e;\n" ++
        "a ? (b): B =>\n" ++
        "  d : e;\n" ++
        "x = a ? b : (b): B =>\n" ++
        "  d;\n" ++
        "x = a ? (b): Promise<A, B> =>\n" ++
        "  d : (b): { a: b } =>\n" ++
        "  c;\n" ++
        "x = a ? async (b): Promise<A> =>\n" ++
        "  d : e;\n" ++
        "x = a ? <T>(b): Promise<A> =>\n" ++
        "  d : e;\n" ++
        "x = a ? async <T>(b): Promise<A> =>\n" ++
        "  d : e;\n" ++
        "x = a ? (b): (A | B) =>\n" ++
        "  d : e;\n" ++
        "x = a ? (b): A[] =>\n" ++
        "  ({ a: b }) : e;\n" ++
        "x = a ? (b): A => {\n" ++
        "  c;\n" ++
        "} : e;\n" ++
        "x = a ? (b): A => " ++
        "dddddddddddddddddddddddddddddddddddddddddddddddd.eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee " ++
        ": e;\n" ++
        "x = a ? (b): A => " ++
        "dddddddddddddddddddddddddddddddddddddddddddddddd(eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee)" ++
        " : e;\n" ++
        "x = a ? (b): A => dddddddddddddddddddddddddddddddddddddddddddddddd && " ++
        "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee : e;\n" ++
        "f(a ? (b): B =>\n" ++
        "  d : e);\n" ++
        "x = [a ? (b): B =>\n" ++
        "  d : e, 1];\n" ++
        "x = { a: a ? (b): B =>\n" ++
        "  d : e };\n" ++
        "x = a ? (b): b is B =>\n" ++
        "  d : e;\n" ++
        "x = a ? (b): asserts b is B =>\n" ++
        "  d : e;\n" ++
        "x = a ? <T,>(b: T) =>\n" ++
        "  d : e;\n" ++
        "x = a ? (b): typeof c =>\n" ++
        "  d : e;\n" ++
        "x = a ? (b) =>\n" ++
        "  d : c =>\n" ++
        "  d;\n" ++
        "x = a ? (b): (() => B) =>\n" ++
        "  d : e;\n" ++
        "return_(a ? (b): B => // c\n" ++
        "  d : e);\n" ++
        "x = a ? (b): B =>\n" ++
        "  c ? d : e : f;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ? (bbbbbbbbbbbbbbbbbbbb: string, " ++
        "cccccccccccccccccccccc: number): B => dddddddddddd : e;\n";

    const wanted = "a ? (b): B => d : e;\n" ++
        "a ? (b): B => d : e;\n" ++
        "x = a ? b : (b): B => d;\n" ++
        "x = a ? (b): Promise<A, B> => d : (b): { a: b } => c;\n" ++
        "x = a ? async (b): Promise<A> => d : e;\n" ++
        "x = a ? <T>(b): Promise<A> => d : e;\n" ++
        "x = a ? async <T>(b): Promise<A> => d : e;\n" ++
        "x = a ? (b): A | B => d : e;\n" ++
        "x = a ? (b): A[] => ({ a: b }) : e;\n" ++
        "x = a\n" ++
        "    ? (b): A => {\n" ++
        "          c;\n" ++
        "      }\n" ++
        "    : e;\n" ++
        "x = a\n" ++
        "    ? (b): A =>\n" ++
        "          " ++
        "dddddddddddddddddddddddddddddddddddddddddddddddd.eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\n" ++
        "    : e;\n" ++
        "x = a\n" ++
        "    ? (b): A =>\n" ++
        "          dddddddddddddddddddddddddddddddddddddddddddddddd(\n" ++
        "              eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee,\n" ++
        "          )\n" ++
        "    : e;\n" ++
        "x = a\n" ++
        "    ? (b): A =>\n" ++
        "          dddddddddddddddddddddddddddddddddddddddddddddddd &&\n" ++
        "          eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\n" ++
        "    : e;\n" ++
        "f(a ? (b): B => d : e);\n" ++
        "x = [a ? (b): B => d : e, 1];\n" ++
        "x = { a: a ? (b): B => d : e };\n" ++
        "x = a ? (b): b is B => d : e;\n" ++
        "x = a ? (b): asserts b is B => d : e;\n" ++
        "x = a ? <T>(b: T) => d : e;\n" ++
        "x = a ? (b): typeof c => d : e;\n" ++
        "x = a ? (b) => d : (c) => d;\n" ++
        "x = a ? (b): (() => B) => d : e;\n" ++
        "return_(\n" ++
        "    a\n" ++
        "        ? (b): B =>\n" ++
        "              // c\n" ++
        "              d\n" ++
        "        : e,\n" ++
        ");\n" ++
        "x = a ? (b): B => (c ? d : e) : f;\n" ++
        "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    ? (bbbbbbbbbbbbbbbbbbbb: string, cccccccccccccccccccccc: number): B => " ++
        "dddddddddddd\n" ++
        "    : e;\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comma between the members of an interface in a namespace becomes a semicolon" {
    const source = "declare global { interface A { a: b, c: d } }\n" ++
        "namespace C { interface A { a: b, c: d, } }\n" ++
        "declare module \"x\" { export interface A { a: b, c: d } interface B {} }\n" ++
        "namespace C { interface A { a: b\n" ++
        ", c: d } }\n" ++
        "{ interface A { a: { b: c, d: e }, f(g: h, i: j): k, <T, U>(l: m): n, [o: p]: q } }\n" ++
        "function f() { interface A { a: b, // c\n" ++
        " c: d /* e */, f: g } }\n" ++
        "namespace C { interface A extends B<C, D> { a: Map<b, c>, d: [e, f], g: (h, i) => " ++
        "j } }\n" ++
        "namespace C { enum A { a, b } class D { a = { b, c }; } interface A { a?: b, " ++
        "readonly c: d } }\n" ++
        "namespace C { interface A { \"a\": b, 1: c, get d(): e, set f(g: h), new (i, j): k " ++
        "} }\n" ++
        "namespace C { interface A {\n" ++
        "  // a\n" ++
        "  a: b,\n" ++
        "  /** c */\n" ++
        "  c: d,\n" ++
        "\n" ++
        "  e: f\n" ++
        "} }\n" ++
        "interface A { a: b, c: d, }\n" ++
        "interface A { a: b, }\n" ++
        "interface A {\n" ++
        "  a: b,\n" ++
        "}\n" ++
        "interface A {\n" ++
        "  a: b, // c\n" ++
        "}\n" ++
        "interface A {\n" ++
        "  a: b // c\n" ++
        "  ,\n" ++
        "}\n" ++
        "namespace A { interface A { a: b, }\n" ++
        "interface A {\n" ++
        "  a: b,\n" ++
        "}\n" ++
        "interface A {\n" ++
        "  a: b, // c\n" ++
        "}\n" ++
        "interface A {\n" ++
        "  a: b, /* c */\n" ++
        "}\n" ++
        "interface A {\n" ++
        "  a: b,\n" ++
        "  // c\n" ++
        "}\n" ++
        "}\n" ++
        "interface A { a: b, /* c */ }\n" ++
        "interface A { a: { b: c, }, d: [e, f, ], }\n" ++
        "namespace A { interface A { a: { b: c, }, d: [e, f, ], g(h, ): j, } }\n";

    const wanted = "declare global {\n" ++
        "    interface A {\n" ++
        "        a: b;\n" ++
        "        c: d;\n" ++
        "    }\n" ++
        "}\n" ++
        "namespace C {\n" ++
        "    interface A {\n" ++
        "        a: b;\n" ++
        "        c: d;\n" ++
        "    }\n" ++
        "}\n" ++
        "declare module \"x\" {\n" ++
        "    export interface A {\n" ++
        "        a: b;\n" ++
        "        c: d;\n" ++
        "    }\n" ++
        "    interface B {}\n" ++
        "}\n" ++
        "namespace C {\n" ++
        "    interface A {\n" ++
        "        a: b;\n" ++
        "        c: d;\n" ++
        "    }\n" ++
        "}\n" ++
        "{\n" ++
        "    interface A {\n" ++
        "        a: { b: c; d: e };\n" ++
        "        f(g: h, i: j): k;\n" ++
        "        <T, U>(l: m): n;\n" ++
        "        [o: p]: q;\n" ++
        "    }\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    interface A {\n" ++
        "        a: b; // c\n" ++
        "        c: d /* e */;\n" ++
        "        f: g;\n" ++
        "    }\n" ++
        "}\n" ++
        "namespace C {\n" ++
        "    interface A extends B<C, D> {\n" ++
        "        a: Map<b, c>;\n" ++
        "        d: [e, f];\n" ++
        "        g: (h, i) => j;\n" ++
        "    }\n" ++
        "}\n" ++
        "namespace C {\n" ++
        "    enum A {\n" ++
        "        a,\n" ++
        "        b,\n" ++
        "    }\n" ++
        "    class D {\n" ++
        "        a = { b, c };\n" ++
        "    }\n" ++
        "    interface A {\n" ++
        "        a?: b;\n" ++
        "        readonly c: d;\n" ++
        "    }\n" ++
        "}\n" ++
        "namespace C {\n" ++
        "    interface A {\n" ++
        "        a: b;\n" ++
        "        1: c;\n" ++
        "        get d(): e;\n" ++
        "        set f(g: h);\n" ++
        "        new (i, j): k;\n" ++
        "    }\n" ++
        "}\n" ++
        "namespace C {\n" ++
        "    interface A {\n" ++
        "        // a\n" ++
        "        a: b;\n" ++
        "        /** c */\n" ++
        "        c: d;\n" ++
        "\n" ++
        "        e: f;\n" ++
        "    }\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    a: b;\n" ++
        "    c: d;\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    a: b;\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    a: b;\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    a: b; // c\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    a: b; // c\n" ++
        "}\n" ++
        "namespace A {\n" ++
        "    interface A {\n" ++
        "        a: b;\n" ++
        "    }\n" ++
        "    interface A {\n" ++
        "        a: b;\n" ++
        "    }\n" ++
        "    interface A {\n" ++
        "        a: b; // c\n" ++
        "    }\n" ++
        "    interface A {\n" ++
        "        a: b /* c */;\n" ++
        "    }\n" ++
        "    interface A {\n" ++
        "        a: b;\n" ++
        "        // c\n" ++
        "    }\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    a: b /* c */;\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    a: { b: c };\n" ++
        "    d: [e, f];\n" ++
        "}\n" ++
        "namespace A {\n" ++
        "    interface A {\n" ++
        "        a: { b: c };\n" ++
        "        d: [e, f];\n" ++
        "        g(h): j;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "the declarators of a namespace or a catch block stand on their own lines" {
    const source_a = "{\n" ++
        "  {\n" ++
        "    let aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb<cccccccccccccccccccccccccccc, d> = e;\n" ++
        "    type A = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | " ++
        "cccccccccccccccccccccccccccc;\n" ++
        "    const a = b as aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, c = d as " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb;\n" ++
        "  }\n" ++
        "}\n" ++
        "interface A { a: { b: { c: d; e: f } } } namespace B { { let c = 1, d = 2; } }\n" ++
        "namespace B { let c = 1, d = 2; }\n" ++
        "namespace B.C { let c = 1, d = 2; }\n" ++
        "declare module \"x\" { let c: a, d: b; }\n" ++
        "declare global { let c: a, d: b; }\n" ++
        "try { let c = 1, d = 2; } catch { let c = 1, d = 2; }\n" ++
        "namespace B { export const c = 1, d = 2; export var e, f = 1; }\n" ++
        "export namespace B.C { let aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccc = ddddddd; }\n" ++
        "namespace B { " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.cccccccccccccccc = " ++
        "ddddddddddddddddd.eeeeeeeeeee; }\n" ++
        "declare global { interface A { a: b, c: d } type B = { a: b, c: d }; function " ++
        "f(aaaaaaaaaaaaaaaaaaaaa: bbbbbbbbbbbbbbbbbbbb, cccccccccccccc: ddddddddddd): e; }\n" ++
        "try { a(); } catch { " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.cccccccccccccccc = " ++
        "ddddddddddddddddd.eeeeeeeeeee; }\n";

    const wanted_a = "{\n" ++
        "    {\n" ++
        "        let aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb<\n" ++
        "            cccccccccccccccccccccccccccc,\n" ++
        "            d\n" ++
        "        > = e;\n" ++
        "        type A =\n" ++
        "            | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "            | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "            | cccccccccccccccccccccccccccc;\n" ++
        "        const a = b as aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "            c = d as bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb;\n" ++
        "    }\n" ++
        "}\n" ++
        "interface A {\n" ++
        "    a: { b: { c: d; e: f } };\n" ++
        "}\n" ++
        "namespace B {\n" ++
        "    {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "    }\n" ++
        "}\n" ++
        "namespace B {\n" ++
        "    let c = 1,\n" ++
        "        d = 2;\n" ++
        "}\n" ++
        "namespace B.C {\n" ++
        "    let c = 1,\n" ++
        "        d = 2;\n" ++
        "}\n" ++
        "declare module \"x\" {\n" ++
        "    let c: a, d: b;\n" ++
        "}\n" ++
        "declare global {\n" ++
        "    let c: a, d: b;\n" ++
        "}\n" ++
        "try {\n" ++
        "    let c = 1,\n" ++
        "        d = 2;\n" ++
        "} catch {\n" ++
        "    let c = 1,\n" ++
        "        d = 2;\n" ++
        "}\n" ++
        "namespace B {\n" ++
        "    export const c = 1,\n" ++
        "        d = 2;\n" ++
        "    export var e,\n" ++
        "        f = 1;\n" ++
        "}\n" ++
        "export namespace B.C {\n" ++
        "    let aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "        ccccccccccccccccc = ddddddd;\n" ++
        "}\n" ++
        "namespace B {\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.cccccccccccccccc =\n" ++
        "        ddddddddddddddddd.eeeeeeeeeee;\n" ++
        "}\n" ++
        "declare global {\n" ++
        "    interface A {\n" ++
        "        a: b;\n" ++
        "        c: d;\n" ++
        "    }\n" ++
        "    type B = { a: b; c: d };\n" ++
        "    function f(\n" ++
        "        aaaaaaaaaaaaaaaaaaaaa: bbbbbbbbbbbbbbbbbbbb,\n" ++
        "        cccccccccccccc: ddddddddddd,\n" ++
        "    ): e;\n" ++
        "}\n" ++
        "try {\n" ++
        "    a();\n" ++
        "} catch {\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.cccccccccccccccc =\n" ++
        "        ddddddddddddddddd.eeeeeeeeeee;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "const a = { catch: { let: 1, c: 2 }, static: { let: 1, c: 2 }, " ++
        "global: { let: 1, c: 2 } };\n" ++
        "type A = { a: { let: 1, c: 2 }, b: { c: { let: 1, d: 2 } } };\n" ++
        "class B { a = { let: 1, c: 2 }; b = { c: { let: 1, d: 2 } }; let: { c: d; e: f }; }\n";

    const wanted_b = "const a = {\n" ++
        "    catch: { let: 1, c: 2 },\n" ++
        "    static: { let: 1, c: 2 },\n" ++
        "    global: { let: 1, c: 2 },\n" ++
        "};\n" ++
        "type A = { a: { let: 1; c: 2 }; b: { c: { let: 1; d: 2 } } };\n" ++
        "class B {\n" ++
        "    a = { let: 1, c: 2 };\n" ++
        "    b = { c: { let: 1, d: 2 } };\n" ++
        "    let: { c: d; e: f };\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_b, .wanted = wanted_b });
}

test "a union with null keeps no line break of the source" {
    const source_aa = "let a: null\n" ++
        "    | B;\n";

    const wanted_aa = "let a: null | B;\n";

    try expect_formatted(&.{ .source = source_aa, .wanted = wanted_aa });

    const source_ab = "let a: B\n" ++
        "    | null;\n";

    const wanted_ab = "let a: B | null;\n";

    try expect_formatted(&.{ .source = source_ab, .wanted = wanted_ab });

    const source_ac = "let a: B\n" ++
        "    | null\n" ++
        "    | C;\n";

    const wanted_ac = "let a: B | null | C;\n";

    try expect_formatted(&.{ .source = source_ac, .wanted = wanted_ac });

    const source_ad = "let a:\n" ++
        "    | B\n" ++
        "    | null;\n";

    const wanted_ad = "let a: B | null;\n";

    try expect_formatted(&.{ .source = source_ad, .wanted = wanted_ad });

    const source_ae = "let a: B\n" ++
        "    | void;\n";

    const wanted_ae = "let a: B | void;\n";

    try expect_formatted(&.{ .source = source_ae, .wanted = wanted_ae });

    const source_af = "let a: B\n" ++
        "    | true;\n";

    const wanted_af = "let a: B | true;\n";

    try expect_formatted(&.{ .source = source_af, .wanted = wanted_af });

    const source_ag = "let a: B\n" ++
        "    | 1;\n";

    const wanted_ag = "let a: B | 1;\n";

    try expect_formatted(&.{ .source = source_ag, .wanted = wanted_ag });

    const source_ah = "let a: B\n" ++
        "    | null = 1;\n" ++
        "type A = B\n" ++
        "    | null;\n" ++
        "type A =\n" ++
        "    | B\n" ++
        "    | null;\n" ++
        "type A =\n" ++
        "    | null\n" ++
        "    | B;\n" ++
        "function f(a: B\n" ++
        "    | null): C\n" ++
        "    | null {}\n" ++
        "class A { a(): B\n" ++
        "    | null { return 1 } }\n";

    const wanted_ah = "let a: B | null = 1;\n" ++
        "type A = B | null;\n" ++
        "type A = B | null;\n" ++
        "type A = null | B;\n" ++
        "function f(a: B | null): C | null {}\n" ++
        "class A {\n" ++
        "    a(): B | null {\n" ++
        "        return 1;\n" ++
        "    }\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_ah, .wanted = wanted_ah });

    const source_ai = "interface T {\n" ++
        "    a: /* c */\n" ++
        "    | B\n" ++
        "    | null;\n" ++
        "}\n" ++
        "class T {\n" ++
        "    a:\n" ++
        "    | B\n" ++
        "    | null;\n" ++
        "}\n";

    const wanted_ai = "interface T {\n" ++
        "    a: /* c */ B | null;\n" ++
        "}\n" ++
        "class T {\n" ++
        "    a: B | null;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_ai, .wanted = wanted_ai });

    const source_aj = "class T {\n" ++
        "    a: /* c */\n" ++
        "    | B\n" ++
        "    | null;\n" ++
        "}\n";

    const wanted_aj = "class T {\n" ++
        "    a: /* c */\n" ++
        "    B | null;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_aj, .wanted = wanted_aj });

    const source_ak = "class T {\n" ++
        "    a: B\n" ++
        "    | null; }\n" ++
        "interface T { a: B\n" ++
        "    | null; }\n" ++
        "let a: /* c */ B\n" ++
        "    | null;\n" ++
        "function f(): /* c */ B\n" ++
        "    | null {}\n";

    const wanted_ak = "class T {\n" ++
        "    a: B | null;\n" ++
        "}\n" ++
        "interface T {\n" ++
        "    a: B | null;\n" ++
        "}\n" ++
        "let a: /* c */ B | null;\n" ++
        "function f(): /* c */ B | null {}\n";

    try expect_formatted(&.{ .source = source_ak, .wanted = wanted_ak });

    const source_al = "function f():\n" ++
        "    | B\n" ++
        "    | null {}\n" ++
        "class A { f():\n" ++
        "    | B\n" ++
        "    | null {} }\n" ++
        "let a: {\n" ++
        "    b: C;\n" ++
        "}\n" ++
        "    | null;\n";

    const wanted_al = "function f(): B | null {}\n" ++
        "class A {\n" ++
        "    f(): B | null {}\n" ++
        "}\n" ++
        "let a: {\n" ++
        "    b: C;\n" ++
        "} | null;\n";

    try expect_formatted(&.{ .source = source_al, .wanted = wanted_al });

    const source_am = "let a:\n" ++
        "    | {\n" ++
        "    b: C;\n" ++
        "}\n" ++
        "    | null;\n";

    const wanted_am = "let a: {\n" ++
        "    b: C;\n" ++
        "} | null;\n";

    try expect_formatted(&.{ .source = source_am, .wanted = wanted_am });

    const source_an = "let a: Array<B\n" ++
        "    | null>;\n";

    const wanted_an = "let a: Array<B | null>;\n";

    try expect_formatted(&.{ .source = source_an, .wanted = wanted_an });

    const source_ao = "let a = b<B\n" ++
        "    | null>(c);\n";

    const wanted_ao = "let a = b<B | null>(c);\n";

    try expect_formatted(&.{ .source = source_ao, .wanted = wanted_ao });

    const source_ap = "let a = (b as B\n" ++
        "    | null);\n";

    const wanted_ap = "let a = b as B | null;\n";

    try expect_formatted(&.{ .source = source_ap, .wanted = wanted_ap });

    const source_aq = "let a = (b: B\n" ++
        "    | null) => c;\n" ++
        "type A = (B\n" ++
        "    | null)[];\n" ++
        "type A = [B\n" ++
        "    | null, C];\n";

    const wanted_aq = "let a = (b: B | null) => c;\n" ++
        "type A = (B | null)[];\n" ++
        "type A = [B | null, C];\n";

    try expect_formatted(&.{ .source = source_aq, .wanted = wanted_aq });

    const source_ar = "let a: " ++
        "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaaaaaaaaa\n" ++
        "    | null;\n" ++
        "type Aaaaaaaaaaaaaaaaaaaaaaaaa = " ++
        "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    | null;\n";

    const wanted_ar = "let a: " ++
        "Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaaaaaaaaa | null;\n" ++
        "type Aaaaaaaaaaaaaaaaaaaaaaaaa =\n" ++
        "    Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | null;\n";

    try expect_formatted(&.{ .source = source_ar, .wanted = wanted_ar });

    const source_as = "let a: Faaaaaaaaaaaaaaaaaaaaaaaaaaa<Baaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
        "Caaaaaaaaaaaaaaaaaaaaaaaaaaaaaa>\n" ++
        "    | null;\n";

    const wanted_as = "let a: Faaaaaaaaaaaaaaaaaaaaaaaaaaa<\n" ++
        "    Baaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "    Caaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "> | null;\n";

    try expect_formatted(&.{ .source = source_as, .wanted = wanted_as });

    const source_at = "let a: B\n" ++
        "    // c\n" ++
        "    | null;\n";

    const wanted_at = "let a:\n" ++
        "    | B\n" ++
        "    // c\n" ++
        "    | null;\n";

    try expect_formatted(&.{ .source = source_at, .wanted = wanted_at });

    const source_au = "let a: B // c\n" ++
        "    | null;\n";

    const wanted_au = "let a:\n" ++
        "    | B // c\n" ++
        "    | null;\n";

    try expect_formatted(&.{ .source = source_au, .wanted = wanted_au });

    const source_av = "let a: B /* c */\n" ++
        "    | null;\n";

    const wanted_av = "let a: B /* c */ | null;\n";

    try expect_formatted(&.{ .source = source_av, .wanted = wanted_av });

    const source_aw = "let a: B\n" ++
        "    | /* c */ null;\n";

    const wanted_aw = "let a: B | /* c */ null;\n";

    try expect_formatted(&.{ .source = source_aw, .wanted = wanted_aw });

    const source_ax = "let a: B\n" ++
        "    | null // c\n" ++
        "    ;\n" ++
        "function f(a?: B\n" ++
        "    | null, b: C\n" ++
        "    | void = d) {}\n" ++
        "abstract class A { abstract a: B\n" ++
        "    | null; abstract b(): C\n" ++
        "    | null; }\n" ++
        "declare function f(a: B\n" ++
        "    | null): C\n" ++
        "    | null;\n";

    const wanted_ax = "let a: B | null; // c\n" ++
        "function f(a?: B | null, b: C | void = d) {}\n" ++
        "abstract class A {\n" ++
        "    abstract a: B | null;\n" ++
        "    abstract b(): C | null;\n" ++
        "}\n" ++
        "declare function f(a: B | null): C | null;\n";

    try expect_formatted(&.{ .source = source_ax, .wanted = wanted_ax });

    const source_ay = "function f(a): a is B\n" ++
        "    | null {}\n" ++
        "let a: \"b\"\n" ++
        "    | null;\n";

    const wanted_ay = "function f(a): a is B | null {}\n" ++
        "let a: \"b\" | null;\n";

    try expect_formatted(&.{ .source = source_ay, .wanted = wanted_ay });

    const source_az = "let a: (() => B)\n" ++
        "    | null;\n";

    const wanted_az = "let a: (() => B) | null;\n";

    try expect_formatted(&.{ .source = source_az, .wanted = wanted_az });

    const source_ba = "let a: (() => B) |\n" ++
        "    null;\n";

    const wanted_ba = "let a: (() => B) | null;\n";

    try expect_formatted(&.{ .source = source_ba, .wanted = wanted_ba });

    const source_bb = "let a: B\n" ++
        "    | undefined;\n" ++
        "type A = /* tslint */\n" ++
        "    | B\n" ++
        "    | null;\n" ++
        "class A { handler:\n" ++
        "    /* tslint */\n" ++
        "    | B\n" ++
        "    | null; }\n";

    const wanted_bb = "let a: B | undefined;\n" ++
        "type A = /* tslint */ B | null;\n" ++
        "class A {\n" ++
        "    handler: /* tslint */\n" ++
        "    B | null;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_bb, .wanted = wanted_bb });

    const source_bc = "class A { handler: /* tslint */\n" ++
        "    B\n" ++
        "    | null; }\n" ++
        "x = a as\n" ++
        "    /* tslint */\n" ++
        "    | B\n" ++
        "    | null;\n";

    const wanted_bc = "class A {\n" ++
        "    handler: /* tslint */\n" ++
        "    B | null;\n" ++
        "}\n" ++
        "x = a as\n" ++
        "    /* tslint */\n" ++
        "    B | null;\n";

    try expect_formatted(&.{ .source = source_bc, .wanted = wanted_bc });
}

test "a union whose bars end the lines is joined when it fits" {
    const source_a = "type A =\n" ++
        "    B |\n" ++
        "    C |\n" ++
        "    D;\n" ++
        "type A = B |\n" ++
        "    C |\n" ++
        "    D;\n" ++
        "interface T {\n" ++
        "    a: B |\n" ++
        "        C |\n" ++
        "        D;\n" ++
        "}\n" ++
        "class T {\n" ++
        "    a: B |\n" ++
        "        C;\n" ++
        "    b: B |\n" ++
        "        null = 1;\n" ++
        "}\n" ++
        "function f(a: B |\n" ++
        "        C): B |\n" ++
        "        C {}\n" ++
        "let a: B |\n" ++
        "    { b: C };\n";

    const wanted_a = "type A = B | C | D;\n" ++
        "type A = B | C | D;\n" ++
        "interface T {\n" ++
        "    a: B | C | D;\n" ++
        "}\n" ++
        "class T {\n" ++
        "    a: B | C;\n" ++
        "    b: B | null = 1;\n" ++
        "}\n" ++
        "function f(a: B | C): B | C {}\n" ++
        "let a: B | { b: C };\n";

    try expect_formatted(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "let a: B |\n" ++
        "    { b: C } | {\n" ++
        "        c: D };\n";

    const wanted_b = "let a:\n" ++
        "    | B\n" ++
        "    | { b: C }\n" ++
        "    | {\n" ++
        "          c: D;\n" ++
        "      };\n";

    try expect_formatted(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "let a = b as B |\n" ++
        "    C;\n" ++
        "type A = \"a\" | \"b\" |\n" ++
        "    \"c\" | \"d\" |\n" ++
        "    \"e\" | \"f\";\n" ++
        "function f(): B |\n" ++
        "    C {}\n" ++
        "interface T { f(): B |\n" ++
        "    C;\n" ++
        "    g(a: B |\n" ++
        "    C): D; }\n";

    const wanted_c = "let a = b as B | C;\n" ++
        "type A = \"a\" | \"b\" | \"c\" | \"d\" | \"e\" | \"f\";\n" ++
        "function f(): B | C {}\n" ++
        "interface T {\n" ++
        "    f(): B | C;\n" ++
        "    g(a: B | C): D;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "type A = Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |\n" ++
        "    Caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |\n" ++
        "    Daaaaaaaaaaaaaaaaa;\n" ++
        "type A =\n" ++
        "    Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |\n" ++
        "    Caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |\n" ++
        "    Daaaaaaaaaaaaaaaaa;\n" ++
        "interface T {\n" ++
        "    a: Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |\n" ++
        "    Caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |\n" ++
        "    Daaaaaaaaaaaaaaaaa;\n" ++
        "}\n" ++
        "type A = \"aaaaaaaaaaaaaaaaaaaa\" | \"bbbbbbbbbbbbbbbbbbbbbbbbb\" |\n" ++
        "    \"cccccccccccccccccccc\" | \"ddddddddddddddddddddddd\" |\n" ++
        "    \"eeeeeeeeeeeeeeeeeeee\" | \"fffffffffffffffffffffffffffff\";\n" ++
        "let a: \"aaaaaaaaaaaaaaaaaaaa\" | \"bbbbbbbbbbbbbbbbbbbbbbbbb\" |\n" ++
        "    \"cccccccccccccccccccc\" | \"ddddddddddddddddddddddd\" |\n" ++
        "    \"eeeeeeeeeeeeeeeeeeee\" | \"fffffffffffffffffffffffffffff\";\n" ++
        "interface T {\n" ++
        "    a?: B |\n" ++
        "        C;\n" ++
        "}\n";

    const wanted_d = "type A =\n" ++
        "    | Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    | Caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    | Daaaaaaaaaaaaaaaaa;\n" ++
        "type A =\n" ++
        "    | Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    | Caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "    | Daaaaaaaaaaaaaaaaa;\n" ++
        "interface T {\n" ++
        "    a:\n" ++
        "        | Baaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        | Caaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        | Daaaaaaaaaaaaaaaaa;\n" ++
        "}\n" ++
        "type A =\n" ++
        "    | \"aaaaaaaaaaaaaaaaaaaa\"\n" ++
        "    | \"bbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
        "    | \"cccccccccccccccccccc\"\n" ++
        "    | \"ddddddddddddddddddddddd\"\n" ++
        "    | \"eeeeeeeeeeeeeeeeeeee\"\n" ++
        "    | \"fffffffffffffffffffffffffffff\";\n" ++
        "let a:\n" ++
        "    | \"aaaaaaaaaaaaaaaaaaaa\"\n" ++
        "    | \"bbbbbbbbbbbbbbbbbbbbbbbbb\"\n" ++
        "    | \"cccccccccccccccccccc\"\n" ++
        "    | \"ddddddddddddddddddddddd\"\n" ++
        "    | \"eeeeeeeeeeeeeeeeeeee\"\n" ++
        "    | \"fffffffffffffffffffffffffffff\";\n" ++
        "interface T {\n" ++
        "    a?: B | C;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "let a: B |\n" ++
        "    C;\n";

    const wanted_e = "let a: B | C;\n";

    try expect_formatted(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "let a: B |\n" ++
        "    C | D |\n" ++
        "    E;\n";

    const wanted_f = "let a: B | C | D | E;\n";

    try expect_formatted(&.{ .source = source_f, .wanted = wanted_f });
}

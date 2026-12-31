const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Context = @import("check_context.zig").Context;
const Dialect = @import("dialect.zig").Dialect;
const EventsType = @import("../tree.zig").EventsType;
const Grammar = @import("dialect.zig").Grammar;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const Structure = @import("../tree.zig").Structure;
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const ambient = @import("check_typescript/ambient.zig");
const bodies = @import("check_typescript/bodies.zig");
const check_ecmascript = @import("check_ecmascript.zig");
const constructors = @import("check_typescript/constructors.zig");
const cycles = @import("check_typescript/cycles.zig");
const declarations = @import("check_typescript/declarations.zig");
const directives = @import("check_typescript/directives.zig");
const enums = @import("check_typescript/enums.zig");
const expressions = @import("check_typescript/expressions.zig");
const javascript = @import("check_typescript/javascript.zig");
const lex = @import("lex.zig").lex;
const members = @import("check_typescript/members.zig");
const merging = @import("check_typescript/merging.zig");
const modifiers = @import("check_typescript/modifiers.zig");
const overloads = @import("check_typescript/overloads.zig");
const raw_of = @import("../raw.zig").raw_of;
const references = @import("check_typescript/references.zig");
const relex = @import("relex.zig");
pub const scan = @import("check_typescript/scan.zig");
const symbols = @import("check_typescript/symbols.zig");
const truthiness = @import("check_typescript/truthiness.zig");
const type_rules = @import("check_typescript/type_rules.zig");
const Events = EventsType(Kind);
const Tree = TreeType(Kind);

const TestCase = struct {
    accepted: bool,
    grammar: Grammar = .{ .dialect = .typescript, .goal = .module },
    source: []const u8,
};

pub fn check(context: *const Context, tree: *Tree) Structure {
    assert(context.tokens.len == context.raw.len);
    assert(tree.count() <= std.math.maxInt(u32));

    var outcome: Structure = .complete;

    if (!context.dialect.typed()) {
        javascript.check(context, tree, &outcome);

        return outcome;
    }

    const module_file = scan.is_module_file(context, tree) or scan.has_import_meta(context);

    directives.check(context, tree, &outcome);
    ambient.check_file(context, tree, &outcome, module_file);

    const table: symbols.Table = .init(context, tree, module_file);

    cycles.check(&table, tree, &outcome);

    for (0..tree.count()) |position| {
        const node: u32 = @intCast(position);

        ambient.check_node(context, tree, &outcome, node, module_file);
        modifiers.check_node(context, tree, &outcome, node);
        declarations.check_node(&table, tree, &outcome, node);
        enums.check_node(&table, tree, &outcome, node);
        bodies.check_node(&table, tree, &outcome, node);
        constructors.check_node(&table, tree, &outcome, node);
        members.check_node(context, tree, &outcome, node);
        overloads.check_node(context, tree, &outcome, node);
        merging.check_node(&table, tree, &outcome, node);
        references.check_node(&table, tree, &outcome, node);
        type_rules.check_node(&table, tree, &outcome, node);
        expressions.check_node(&table, tree, &outcome, node);
        truthiness.check_node(&table, tree, &outcome, node);
    }

    if (context.scratch.refused) check_ecmascript.nodes.record_exhausted(&outcome);

    return outcome;
}

fn expect_verdicts(cases: []const TestCase) !void {
    assert(cases.len > 0);
    assert(cases.len <= 256);

    const gpa = std.testing.allocator;
    const parser = try gpa.create(Parser);
    defer gpa.destroy(parser);

    var events: Events = undefined;
    try events.init(gpa, 1 << 14);
    defer events.deinit(gpa);

    var raw: ArrayType(Kind) = try .init(gpa, 1 << 12);
    defer raw.deinit(gpa);

    var tokens: Tokens = try .init(gpa, 1 << 12);
    defer tokens.deinit(gpa);

    var tree: Tree = try .init(gpa, .{
        .diagnostic_count_max = 128,
        .node_count_max = 1 << 13,
    });

    defer tree.deinit(gpa);

    for (cases) |case| {
        tokens.clear();

        try lex(case.source, &tokens, case.grammar.dialect);
        try raw_of(Kind, tokens.slice(), &raw);

        const built = try relex.build(
            parser,
            case.source,
            .{ .raw = &raw, .tokens = &tokens },
            &events,
            &tree,
            case.grammar,
        );

        const accepted = built == .complete and tree.diagnostics.count() == 0;

        if (accepted != case.accepted) {
            std.debug.print("case failed: {s} -> accepted {}, wanted {}\n", .{
                case.source,
                accepted,
                case.accepted,
            });

            return error.TestUnexpectedResult;
        }
    }
}

fn case_javascript(source: []const u8, accepted: bool) TestCase {
    assert(source.len > 0);
    assert(source.len <= 4096);

    return .{
        .accepted = accepted,
        .grammar = .{ .dialect = .javascript, .goal = .module },
        .source = source,
    };
}

fn case_typescript(source: []const u8, accepted: bool) TestCase {
    assert(source.len > 0);
    assert(source.len <= 4096);

    return .{
        .accepted = accepted,
        .grammar = .{ .dialect = .typescript, .goal = .module },
        .source = source,
    };
}

fn case_typescript_script(source: []const u8, accepted: bool) TestCase {
    assert(source.len > 0);
    assert(source.len <= 4096);

    return .{
        .accepted = accepted,
        .grammar = .{ .dialect = .typescript, .goal = .script },
        .source = source,
    };
}

fn tsx(source: []const u8, accepted: bool) TestCase {
    assert(source.len > 0);
    assert(source.len <= 4096);

    return .{
        .accepted = accepted,
        .grammar = .{ .dialect = .tsx, .goal = .module },
        .source = source,
    };
}

fn mts(source: []const u8, accepted: bool) TestCase {
    assert(source.len > 0);
    assert(source.len <= 4096);

    return .{
        .accepted = accepted,
        .grammar = .{ .dialect = .typescript, .goal = .module, .module_extension = true },
        .source = source,
    };
}

fn cts(source: []const u8, accepted: bool) TestCase {
    assert(source.len > 0);
    assert(source.len <= 4096);

    return .{
        .accepted = accepted,
        .grammar = .{ .dialect = .typescript, .goal = .commonjs, .module_extension = true },
        .source = source,
    };
}

fn dts_script(source: []const u8, accepted: bool) TestCase {
    assert(source.len > 0);
    assert(source.len <= 4096);

    return .{
        .accepted = accepted,
        .grammar = .{ .ambient = true, .dialect = .typescript, .goal = .script },
        .source = source,
    };
}

fn dts(source: []const u8, accepted: bool) TestCase {
    assert(source.len > 0);
    assert(source.len <= 4096);

    return .{
        .accepted = accepted,
        .grammar = .{ .ambient = true, .dialect = .typescript, .goal = .module },
        .source = source,
    };
}

test "javascript rejects typescript-only syntax" {
    try expect_verdicts(&.{
        case_javascript("function f();\n", false),
        case_javascript("function f()\ng();\n", false),
        case_javascript("async function f();\n", false),
        case_javascript("function* g();\n", false),
        case_javascript("class A { m?() {} }\n", false),
        case_javascript("class A { x? = 1; }\n", false),
        case_javascript("class A { x?; }\n", false),
        case_javascript("class A { [k]? = 1; }\n", false),
        case_javascript("class A { #x? = 1; }\n", false),
        case_javascript("class A { get x?() {} }\n", false),
        case_javascript("x = { m?() {} };\n", false),
        case_javascript("x = (b?) => c;\n", false),
        case_javascript("function f(a?) {}\n", false),
        case_javascript("function f({ x }?) {}\n", false),
        case_javascript("function f(...a?) {}\n", false),
        case_javascript("function foo(bar? = undefined) {}\n", false),
        case_javascript("import x = require(\"y\");\n", false),
        case_javascript("x = <C<number> />;\n", false),
        case_javascript("x = <C<number>></C>;\n", false),
        case_javascript("function f(@dec a) {}\n", false),
        case_javascript("class C { m(@dec a) {} }\n", false),
        case_javascript("class C { constructor(@dec a) {} }\n", false),
        case_javascript("x = { m(@dec a) {} };\n", false),
        case_javascript("function f(a = b ? 1 : 2) {}\n", true),
        case_javascript("class C { @dec m() {} }\n", true),
        case_javascript("x = <C />;\n", true),
    });
}

test "marks and definite assignment assertions enforce rules" {
    try expect_verdicts(&.{
        case_typescript("let [a]!: number[] = [];\n", false),
        case_typescript("let {}! = {};\n", false),
        case_typescript("declare let [b]!: number[];\n", false),
        case_typescript("class C { x?!: number; }\n", false),
        case_typescript("class C { get x?() { return 1; } }\n", false),
        case_typescript("class C { set x?(v) {} }\n", false),
        case_typescript("class C { constructor?() {} }\n", false),
        case_typescript("x = { get a?() { return 1; } };\n", false),
        case_typescript("let x!;\n", false),
        case_typescript("let x!: number = 1;\n", false),
        case_typescript("class C { x!; }\n", false),
        case_typescript("class C { x!: number = 1; }\n", false),
        case_typescript("declare let x!: number;\n", false),
        case_typescript("class C { static x!: number; }\n", false),
        case_typescript("class C { declare x!: number; }\n", false),
        case_typescript("abstract class C { abstract x!: number; }\n", false),
        case_typescript("let a!: number;\n", true),
        case_typescript(
            "class C { x!: number; y?: number; #z!: number; accessor w!: number; }\n",
            true,
        ),
    });
}

test "type operators, import types, and type argument commas enforce rules" {
    try expect_verdicts(&.{
        case_typescript("type T = keyof () => void;\n", false),
        case_typescript("type T = readonly () => A;\n", false),
        case_typescript("type T = keyof new () => A;\n", false),
        case_typescript("type T = readonly | A;\n", false),
        case_typescript("type T = readonly & A;\n", false),
        case_typescript("type T = unique | A;\n", false),
        case_typescript("let x: unique ;\n", false),
        case_typescript("type T = typeof | A;\n", false),
        case_typescript("type T = infer | A;\n", false),
        case_typescript("type T = asserts extends A ? B : C;\n", false),
        case_typescript("type Foo = intrinsic[\"foo\"];\n", false),
        case_typescript("type T = keyof readonly A[];\n", true),
        case_typescript("type T = readonly string[] | number;\n", true),
        case_typescript("type T = A.unique;\n", true),
        case_typescript("type Foo = intrinsic;\n", false),
        case_typescript("type Uppercase<S extends string> = intrinsic;\n", true),
        case_typescript("type X = import(3);\n", false),
        case_typescript("type X = import(x);\n", false),
        case_typescript("let x: typeof import();\n", false),
        case_typescript("let x: import().A;\n", false),
        case_typescript("type X = import(\"a\", );\n", false),
        case_typescript("type X = import(\"a\", { with: {} }, );\n", false),
        case_typescript("type X = import(\"a\", { \"with\": { type: \"json\" } });\n", false),
        case_typescript("type X = import(\"a\", { with: { type: \"json\", ...b } });\n", false),
        case_typescript("type X = import(\"a\", { with: { [k]: \"json\" } });\n", false),
        case_typescript("let x: import(\"a\", 1).B;\n", false),
        case_typescript("let x: import(\"a\", {}).B;\n", false),
        case_typescript("let x: typeof import.meta;\nexport {};\n", false),
        case_typescript("let x: import.meta;\nexport {};\n", false),
        case_typescript("import data from 'mod' with { 1: 'json' };\n", false),
        case_typescript("export const f = () => import();\n", false),
        case_typescript("type X = import(\"a\", { with: { type: \"json\" }, });\n", true),
        case_typescript("let x: A<B,>;\n", false),
        case_typescript("f<A,>();\n", false),
        case_typescript("new F<A,>();\n", false),
        case_typescript("x = f<A,>;\n", false),
        case_typescript("class C extends B<A,> {}\n", false),
        case_typescript("interface I extends B<A,> {}\n", false),
        case_typescript("type T<A,> = A;\n", true),
    });
}

test "triple-slash directives reject malformed reference tags" {
    try expect_verdicts(&.{
        case_typescript("/// <reference path=\"a.ts />\nlet x = 1;\n", false),
        case_typescript(
            "/// <reference types=\"a\" resolution-mode=\"esm\" />\nlet x = 1;\n",
            false,
        ),
        case_typescript("/// <reference types=\"a\" resolution-mode=\"\" />\nlet x = 1;\n", true),
        case_typescript("/// <reference />\nlet x = 1;\n", false),
        case_typescript("/// <reference path=\"a.ts\" />\nlet x = 1;\n", true),
        case_typescript(
            "/// <reference types=\"a\" resolution-mode=\"import\" />\nlet x = 1;\n",
            true,
        ),
        case_typescript(
            "/// <reference types=\"a\" resolution-mode=\"require\" />\nlet x = 1;\n",
            true,
        ),
        case_typescript("/// <reference no-default-lib=\"true\" />\nlet x = 1;\n", true),
        case_typescript("/// <reference lib=\"es2015\" />\nlet x = 1;\n", true),
        case_typescript("let x = 1;\n/// <reference path=\"a.ts />\n", true),
    });
}

test "parameters, accessors, and constructors enforce grammar rules" {
    try expect_verdicts(&.{
        case_typescript("function f(a?: number = 1) {}\n", false),
        case_typescript("function f(a?: number, b: number) {}\n", false),
        case_typescript("function f(...a?: number[]) {}\n", false),
        case_typescript("function f(...a = []) {}\n", false),
        case_typescript("class C { constructor(public { a }) {} }\n", false),
        case_typescript("class C { constructor(public ...a) {} }\n", false),
        case_typescript("class C { constructor(public constructor: string) {} }\n", false),
        case_typescript("function f(public a) {}\n", false),
        case_typescript("declare function f(a = 1): void;\n", false),
        case_typescript("type F = ({ first = 0 }: { first?: number }) => unknown;\n", false),
        case_typescript("function f([a]?) {}\n", false),
        case_typescript("function f(x, this: T) {}\n", false),
        case_typescript("class C { constructor(this: C) {} }\n", false),
        case_typescript("let f = (this: T) => 1;\n", false),
        case_typescript("class C { get x(this: C) { return 1; } }\n", false),
        case_typescript("function f(@dec this: T) {}\n", false),
        case_typescript("function f(this = 1) {}\n", false),
        case_typescript("function f(this!: T) {}\n", false),
        case_typescript("function f(this: T, a = 1, b: number) {}\n", true),
        case_typescript("function f(a?: number, b = 1, ...c: number[]) {}\n", true),
        case_typescript("class C { constructor(public readonly x: number) {} }\n", true),
        case_typescript("class C { set x(a?) {} }\n", false),
        case_typescript("class C { set x(a = 1) {} }\n", false),
        case_typescript("class C { get x<T>() { return 1; } }\n", false),
        case_typescript("class C { set x(v): void {} }\n", false),
        case_typescript("class C { set x(v) { return 1; } }\n", false),
        case_typescript("class C { get value(): number; }\n", false),
        case_typescript("interface I { get x(a): number }\n", false),
        case_typescript("interface I { set x(): void }\n", false),
        case_typescript("type T = { set x(...a) };\n", false),
        case_typescript("class C { set x(v) { const f = () => { return 1; }; return; } }\n", true),
        case_typescript("class C { constructor<T>() {} }\n", false),
        case_typescript("class C { constructor(): void {} }\n", false),
        case_typescript(
            "class B {} class C extends B { override constructor() { super(); } }\n",
            false,
        ),
        case_typescript("class C { async constructor() {} }\n", false),
        case_typescript("class C { static constructor() {} }\n", false),
        case_typescript("abstract class C { abstract constructor(); }\n", false),
        case_typescript("class C { private constructor() {} }\n", true),
    });
}

test "modifiers enforce order, repetition, compatibility, placement, and line breaks" {
    try expect_verdicts(&.{
        case_typescript("class C { static public x; }\n", false),
        case_typescript("class C { readonly readonly x; }\n", false),
        case_typescript("class C { static static [x: string]: string; }\n", false),
        case_typescript("interface I { public x: number }\n", false),
        case_typescript("interface I { *m(): void }\n", false),
        case_typescript("interface I { async m(): void }\n", false),
        case_typescript("class C { public [x: string]: string; }\n", false),
        case_typescript("class C { abstract m(); }\n", false),
        case_typescript("class C { abstract x: number; }\n", false),
        case_typescript("abstract class C { private abstract m(): void; }\n", false),
        case_typescript("abstract class C { static abstract m(): void; }\n", false),
        case_typescript("class C { accessor x?: number; }\n", false),
        case_typescript("class C { readonly accessor x = 1; }\n", false),
        case_typescript("class C { declare accessor x: number; }\n", false),
        case_typescript("class C { declare override x: number; }\n", false),
        case_typescript("class C { public #x; }\n", false),
        case_typescript("class C { declare #x; }\n", false),
        case_typescript("abstract class C { abstract #x; }\n", false),
        case_typescript("class C { readonly m() {} }\n", false),
        case_typescript("x = { public m() {} };\n", false),
        case_typescript("x = { async get a() { return 1; } };\n", false),
        case_typescript("{ declare var x: number; }\n", false),
        case_typescript("function f() { declare class C {} }\n", false),
        case_typescript("namespace N { function f() { export const x = 1; } }\n", false),
        case_typescript("export import d from \"./s\";\n", false),
        case_typescript("class C { constructor(public\nx) {} }\n", false),
        case_typescript("class C { constructor(readonly\nx: number) {} }\n", false),
        case_typescript("class C { constructor(override\nx) {} }\n", false),
        case_typescript("function f<in\nT>() {}\n", false),
        case_typescript("type A<out\nT> = T;\n", false),
        case_typescript("function f<const\nT>() {}\n", false),
        case_typescript("class C<out extends U> {}\n", false),
        case_typescript("class C<const> {}\n", false),
        case_typescript("class C<const extends U> {}\n", false),
        case_typescript("class C<out\nextends U> {}\n", true),
        case_typescript("class C<out> {}\n", true),
        case_typescript("class C<out = U> {}\n", true),
        case_typescript("class C<out of> {}\n", true),
        case_typescript("class C { constructor(\n    public x,\n) {} }\n", true),
        case_typescript("class C { public\nx }\n", true),
        case_typescript("abstract class C { public abstract m(): void; }\n", true),
        case_typescript("class C { public declare readonly x: number; }\n", true),
    });
}

test "index signatures, heritage clauses, and enums enforce grammar" {
    try expect_verdicts(&.{
        case_typescript("interface I { [x: string] }\n", false),
        case_typescript("interface I { [x: string, y: string]: T }\n", false),
        case_typescript("interface I { []: any }\n", false),
        case_typescript("interface I { [x: string,]: any }\n", false),
        case_typescript("class C { [x: string]?: number; }\n", false),
        case_typescript("interface I { [x: string]-?: number }\n", false),
        case_typescript("type T = { [K in U]?: number; };\n", true),
        case_typescript("type T = { [K in U]-?: number; };\n", true),
        case_typescript("interface I { [x]: T }\n", true),
        case_typescript("class C extends A extends B {}\n", false),
        case_typescript("class C implements I extends B {}\n", false),
        case_typescript("class C extends A, B {}\n", false),
        case_typescript("class C implements I implements J {}\n", false),
        case_typescript("interface I extends A extends B {}\n", false),
        case_typescript("interface F extends implements {}\n", false),
        case_typescript("class C implements A[] {}\n", false),
        case_typescript("class C implements A | B {}\n", false),
        case_typescript("class C implements (A) {}\n", false),
        case_typescript("class C implements {} {}\n", false),
        case_typescript("class C implements \"a\" {}\n", false),
        case_typescript("interface I extends keyof A {}\n", false),
        case_typescript("interface I extends 1 {}\n", false),
        case_typescript("class C implements A.B<C> {}\n", true),
        case_typescript("interface I extends A.B<C>, D {}\n", true),
        case_typescript("enum E { [a] = 1 }\n", false),
        case_typescript("enum E { 1 = 1 }\n", false),
        case_typescript("enum E { 1n }\n", false),
        case_typescript("enum E { #a }\n", false),
        case_typescript("enum E { [1] }\n", false),
        case_typescript("enum E { \"1\" = 1 }\n", false),
        case_typescript("enum E { [\"a\"], [`b`], \"c\" }\n", true),
    });
}

test "ambient contexts, namespaces, and file kinds enforce placement" {
    try expect_verdicts(&.{
        case_typescript("declare function f() {}\n", false),
        case_typescript("declare class C { m() {} }\n", false),
        case_typescript("declare let x = f();\n", false),
        case_typescript("declare const x: number = 1;\n", false),
        case_typescript("declare namespace N { x = 1; }\n", false),
        case_typescript("declare namespace N { declare let x: number; }\n", false),
        case_typescript("declare class C { private async m(): void; }\n", false),
        case_typescript("declare function* f(): any;\n", false),
        case_typescript("function* f(): any;\n", false),
        case_typescript("class C { *m(): any; *m() {} }\n", false),
        case_typescript("async function f(): Promise<void>;\nasync function f() {}\n", true),
        case_typescript("declare module \"m\" { export = f(); }\n", false),
        case_typescript("declare module \"a\" \"b\";\n", false),
        case_typescript("declare module \"a\"\n\"b\";\n", true),
        case_typescript("declare module \"a\"; \"b\";\n", true),
        case_typescript("declare namespace N { using x: T; }\n", false),
        case_typescript("if (x) export var a = 1;\n", false),
        case_typescript("function f() { declare var a: number; }\n", false),
        case_typescript("declare const x = 1;\n", true),
        case_typescript("declare class C { readonly x = \"a\"; }\n", true),
        case_typescript("module \"m\" {}\n", false),
        case_typescript("namespace N { export = x; }\n", false),
        case_typescript("namespace N { import x = require(\"m\"); }\n", false),
        case_typescript("namespace N { export * from \"m\"; }\n", false),
        case_typescript("namespace N { export { x }; }\n", false),
        case_typescript("function f() { export = x; }\n", false),
        case_typescript("function f() { namespace N {} }\n", false),
        case_typescript("function f() { declare module \"m\" {} }\n", false),
        case_typescript("declare module \"./a\" {}\n", false),
        case_typescript("declare module \"m\" { import x = require(\"./y\"); }\n", false),
        case_typescript("module N {}\n", false),
        case_typescript("export {}; global {}\n", false),
        case_typescript("global\nfoo();\n", false),
        case_typescript("export declare module \"m\" {}\n", false),
        case_typescript("export {}; declare global { export { a }; }\n", false),
        case_typescript("export {}; declare module \"./a\" {}\n", true),
        case_typescript("global;\nfoo();\n", true),
        case_typescript("export {};\ndeclare global {}\n", true),
        mts("let v = <T>y;\n", false),
        mts("let f = <T>() => {};\n", false),
        mts("const f = async <T>() => {};\n", false),
        mts("const b = <T>(arg: T): T => arg;\n", false),
        mts("let f = <const T>() => {};\n", false),
        mts("let f = <T = any>() => {};\n", false),
        mts("let f = <T,>() => {};\n", true),
        mts("let f = <T extends U>() => {};\n", true),
        mts("let v = y as T;\n", true),
        dts("let x: number;\n", false),
        dts("x = 1;\n", false),
        dts("export function f() {}\n", false),
        dts("function f(): void;\n", false),
        dts("export as namespace N;\n", false),
        case_typescript("export {};\nexport as namespace N;\n", false),
        dts("declare let x: number;\n", true),
        dts("export let x: number;\n", true),
        dts("export {};\nexport as namespace N;\n", true),
        dts("interface I {}\ntype T = number;\n", true),
    });
}

test "type grammar and type parameter modifiers enforce positions" {
    try expect_verdicts(&.{
        case_typescript("interface I { x: unique symbol }\n", false),
        case_typescript("class C { x: unique symbol; }\n", false),
        case_typescript("let x: unique symbol;\n", false),
        case_typescript("const [a]: unique symbol = s;\n", false),
        case_typescript("type T = unique symbol;\n", false),
        case_typescript("declare const x: unique symbol;\n", true),
        case_typescript("interface I { readonly x: unique symbol }\n", true),
        case_typescript("class C { static readonly x: unique symbol; }\n", true),
        case_typescript("type T = infer U;\n", false),
        case_typescript("type T = A extends B ? infer U : never;\n", false),
        case_typescript("type T = A extends infer U ? U : never;\n", true),
        case_typescript("type T = readonly string;\n", false),
        case_typescript("type T = readonly (string[]);\n", false),
        case_typescript("type T = readonly string[];\n", true),
        case_typescript("type T = [string?, string];\n", false),
        case_typescript("type T = [a?: string, b: string];\n", false),
        case_typescript("type T = [...a?: string[]];\n", false),
        case_typescript("type T = [string?, ...number[], boolean];\n", false),
        case_typescript("type T = [string?, ...number[]];\n", true),
        case_typescript("type T = ?string;\n", false),
        case_typescript("let x: *;\n", false),
        case_typescript("let x: this;\n", false),
        case_typescript("class C { constructor(x: this) {} }\n", false),
        case_typescript("class C { static m(): this { throw 1; } }\n", false),
        case_typescript("class C { m(): this { return this; } }\n", true),
        case_typescript("interface I { clone(): this; }\n", true),
        case_typescript("type T = new (x) => x is string;\n", false),
        case_typescript("let x: { get a(): a is string };\n", false),
        case_typescript("function f(...x): x is string { return true; }\n", false),
        case_typescript("function f([x]): x is string { return true; }\n", false),
        case_typescript("type T = (x) => x is string;\n", true),
        case_typescript("function f<in T>() {}\n", false),
        case_typescript("type T<const U> = U;\n", false),
        case_typescript("interface I<const T> {}\n", false),
        case_typescript("type T<out in U> = U;\n", false),
        case_typescript("function f<string>() {}\n", false),
        case_typescript("function f<T = 1, U>() {}\n", false),
        case_typescript("class C<in out T> {}\n", true),
        case_typescript("function f<const T>() {}\n", true),
        case_typescript("type T = A extends (x: B extends C ? D : E) => 0 ? F : G;\n", false),
        case_typescript("type T = A extends new (x: B extends C ? D : E) => 0 ? F : G;\n", false),
        case_typescript("type T = A extends (x: (B extends C ? D : E)) => 0 ? F : G;\n", true),
        case_typescript("type T = A extends (x: B) => B extends C ? D : E ? F : G;\n", true),
        case_typescript("type T = A extends { (x: B extends C ? D : E): 0 } ? F : G;\n", true),
    });
}

test "statements, expressions, object literals, and tsx enforce rules" {
    try expect_verdicts(&.{
        case_typescript("new <T>Foo();\n", false),
        case_typescript("x = new <any>y;\n", false),
        case_typescript("x = new (<any>y)();\n", true),
        case_typescript("const y = x as T!;\n", false),
        case_typescript("const y = x as const!;\n", false),
        case_typescript("const y = x satisfies T!;\n", false),
        case_typescript("const y = (x as T)!;\n", true),
        case_typescript("with (x) {}\n", false),
        case_typescript("if (x);\n", false),
        case_typescript("if (x) {} else;\n", true),
        case_typescript("while (x);\n", true),
        case_typescript("delete x;\n", false),
        case_typescript("delete f();\n", false),
        case_typescript("delete 1;\n", false),
        case_typescript("delete (a.b);\n", true),
        case_typescript("for ({ a } in b) {}\n", false),
        case_typescript("for (var [a] in b) {}\n", false),
        case_typescript("for (const [a] of b) {}\n", true),
        case_typescript("switch (x) { default: await using y = z; }\n", false),
        case_typescript("switch (x) { case 1: using y = z; break; }\n", false),
        case_typescript("switch (x) { case 1: { using y = z; } break; }\n", true),
        case_typescript("namespace N { this; }\n", false),
        case_typescript("namespace N { function f() { this; } }\n", true),
        case_typescript("class C { [this.a]() {} }\n", false),
        case_typescript("x = { [this.a]: 1 };\n", true),
        case_typescript("x instanceof f<T>;\n", false),
        case_typescript("class C { #b = 1; m() { this?.#b; } }\n", false),
        case_typescript("class C { #b = 1; m(a: any) { a?.x.#b; } }\n", false),
        case_typescript("class B {} class C extends B { constructor() { super<T>(); } }\n", false),
        case_typescript("class B {} class C extends B { m() { super.m<T>(); } }\n", true),
        case_typescript("x = { a: 1, a: 2 };\n", false),
        case_typescript("x = { a, a };\n", false),
        case_typescript("x = { a: 1, [\"a\"]: 2 };\n", false),
        case_typescript("x = { 0b11: 1, 3: 2 };\n", false),
        case_typescript("x = { get a() { return 1; }, get a() { return 2; } };\n", false),
        case_typescript("x = { a: 1, get a() { return 1; } };\n", false),
        case_typescript("x = { m?() {} };\n", false),
        case_typescript("x = { m() {}, m() {} };\n", true),
        case_typescript("x = { get a() { return 1; }, set a(v) {} };\n", true),
        case_typescript("x = { 1n: 123 };\n", false),
        case_typescript("class C { 1n = 1; }\n", false),
        case_typescript("interface I { 1n: number }\n", false),
        case_typescript("class C { 1n() {} }\n", true),
        case_typescript("let { 1n: a } = x;\n", true),
        case_typescript("x = { [1n]: 1 };\n", true),
        tsx("let x = <div a=\"1\" a=\"2\" />;\n", false),
        tsx("let x = <div a {...b} a />;\n", false),
        tsx("let x = <div a b />;\n", true),
        case_javascript("let x = <div a=\"1\" a=\"2\" />;\n", true),
    });
}

test "type-only imports, predefined names, aliases, and decorators enforce rules" {
    try expect_verdicts(&.{
        case_typescript("import type A, { B } from \"m\";\n", false),
        case_typescript("import type { type A } from \"m\";\n", false),
        case_typescript("export type { type A } from \"m\";\n", false),
        case_typescript("import type A from \"m\" with { type: \"json\" };\n", false),
        case_typescript("export type * from \"m\" with { type: \"json\" };\n", false),
        case_typescript("import type defer * as ns from \"m\";\n", false),
        case_typescript(
            "export type { A } from \"m\" with { \"resolution-mode\": \"import\" };\n",
            true,
        ),
        case_typescript("class string {}\n", false),
        case_typescript("let x = class string {};\n", false),
        case_typescript("interface number {}\n", false),
        case_typescript("enum any {}\n", false),
        case_typescript("type never = 1;\n", false),
        case_typescript("import { string } from \"m\";\n", true),
        case_typescript("import a = b<T>;\n", false),
        case_typescript("import a = b.c<T>;\n", false),
        case_typescript("export import a = b.c<T>;\n", false),
        case_typescript("import a = b.c;\n", true),
        case_typescript("class C { constructor(public @dec p: number) {} }\n", false),
        case_typescript("v = (@dec a) => 1;\n", false),
        case_typescript("function f(@dec a) {}\n", false),
        case_typescript("x = { m(@dec a) {} };\n", false),
        case_typescript("class C { @dec m(): void; m() {} }\n", false),
        case_typescript("class C { m(@dec a): void; m(a) {} }\n", false),
        case_typescript("class C { @dec constructor() {} }\n", false),
        case_typescript("class C { @dec [x: string]: any; }\n", false),
        case_typescript("class C { @dec static {} }\n", false),
        case_typescript("class C { constructor(@dec public p: number) {} }\n", true),
        case_typescript("class C { m(@dec a) {} }\n", true),
    });
}

test "import alias predefined names, ambient augmentations, and constructors" {
    try expect_verdicts(&.{
        case_typescript(
            "declare namespace test { interface istring {} import string = test.istring; }\n",
            false,
        ),
        case_typescript(
            "declare namespace test { namespace mstring {} import string = mstring; }\n",
            true,
        ),
        case_typescript(
            "declare namespace test2 { namespace mi_string { export interface I {} } " ++
                "interface mi_string {} import string = mi_string; }\n",
            false,
        ),
        case_typescript(
            "namespace a { export type A = number; } " ++
                "namespace b { export import A = a.A; } " ++
                "namespace c { import any = b.A; }\n",
            false,
        ),
        case_typescript("import string = M.x;\n", true),
        case_typescript("namespace M { export const x = 1; } import string = M.x;\n", true),
        case_typescript("enum E { A = 1 } import string = E.A;\n", false),
        case_typescript("namespace A.B { export interface C {} } import string = A.B.C;\n", false),
        case_typescript(
            "namespace a { export import A = b.A; } " ++
                "namespace b { export import A = a.A; } import any = b.A;\n",
            false,
        ),
        case_typescript_script("declare module \"m\" { global { interface X {} } }\n", true),
        case_typescript("declare module \"m\" { global { interface X {} } }\n", true),
        dts("declare module \"m\" { global { interface X {} } }\n", true),
        case_typescript_script("declare module \"a\" { module \"b\" { interface I {} } }\n", true),
        case_typescript_script(
            "declare module \"a\" { import { O } from \"O\"; " ++
                "module \"O\" { interface O<T> {} } }\n",
            true,
        ),
        dts("declare module \"a\" { module \"b\" { interface I {} } }\n", true),
        case_typescript("namespace A { declare global {} }\n", false),
        case_typescript("declare namespace A { global {} }\n", false),
        case_typescript("declare namespace A { module \"b\" {} }\n", false),
        case_typescript("export declare namespace E { const A: number; export { A }; }\n", true),
        case_typescript("declare namespace N { export {}; }\n", true),
        case_typescript(
            "declare namespace N { const _try: number; export { _try as try }; }\n",
            true,
        ),
        case_typescript("declare namespace N { export { nullthrows as default }; }\n", true),
        case_typescript("declare namespace N { namespace M { export { A }; } }\n", true),
        case_typescript("declare namespace N { export type { _CSS as CSS }; }\n", true),
        dts("export namespace N { export { builders, printer }; }\n", true),
        case_typescript("declare namespace N { export { x } from \"m\"; }\n", false),
        case_typescript("namespace N { const A = 1; export { A }; }\n", false),
        case_typescript("enum E { A = 1 } class C { declare readonly baz = E.A; }\n", true),
        case_typescript(
            "declare module \"m\" { enum Bar { a = 1 } export const c = Bar.a; }\n",
            true,
        ),
        case_typescript("declare const x = E[\"a\"];\n", true),
        case_typescript("declare const x = y;\n", false),
        dts("export default foo.bar;\n", true),
        dts("export default undefined;\n", true),
        case_typescript("declare module \"m\" { export default undefined; }\n", true),
        dts("export default 1;\n", false),
        case_typescript("class C { constructor() { const t: Array<this> = []; } }\n", true),
        case_typescript("class C { constructor(x: this) {} }\n", false),
        case_typescript("abstract class C { abstract 'constructor'?(): void; }\n", true),
        case_typescript("class C { 'constructor'?(): void {} }\n", true),
        case_typescript("class C { static 'constructor'(): void {} }\n", false),
        case_typescript("abstract class C { abstract 'constructor'(): void; }\n", false),
    });
}

test "declare modifiers, strict type names, and tsx generic function types" {
    try expect_verdicts(&.{
        case_typescript("declare declare var x;\n", false),
        case_typescript("declare import a = b;\n", false),
        case_typescript("declare export = x;\n", false),
        case_typescript("declare export import a = x.c;\n", false),
        case_typescript("declare export var x: number;\n", false),
        case_typescript("declare\ndeclare var x;\n", true),
        case_typescript("declare\nexport = x;\n", true),
        case_typescript_script("class C { m(x: public) {} }\n", false),
        case_typescript_script("class C { async *m() { let x: yield; } }\n", false),
        case_typescript("export {}; let x: public;\n", false),
        case_typescript("export {}; let x: yield;\n", false),
        case_typescript("export {}; let x: implements;\n", false),
        case_typescript("export {}; let x: interface;\n", false),
        case_typescript("export {}; let x: let;\n", false),
        case_typescript("export {}; let x: package;\n", false),
        case_typescript("export {}; let x: private;\n", false),
        case_typescript("export {}; let x: protected;\n", false),
        case_typescript("export {}; let x: static;\n", false),
        case_typescript("export {}; let x: publ\\u0069c;\n", false),
        case_typescript_script("'use strict'; let x: public;\n", false),
        case_typescript_script("function f() { 'use strict'; let x: static; }\n", false),
        case_typescript_script("function* g() { let x: yield; }\n", false),
        case_typescript_script("let x: public;\n", false),
        case_typescript_script("let x: yield;\n", false),
        case_typescript("export declare namespace N { export let x: public; }\n", true),
        case_typescript("export {}; declare function f(x: static): void;\n", true),
        dts("export type T = public;\n", true),
        case_typescript("export {}; let x: A.public;\n", true),
        case_typescript_script("class C { m(x: A.static) {} }\n", true),
        tsx("let f: <T>(x: T) => T;\n", true),
        tsx("declare function g(): <T>(x: T) => T;\n", true),
        tsx("type O = { m: <T>(x: T) => T };\n", true),
        tsx("let a: Array<<T>(x: T) => T>;\n", true),
        tsx(
            "const x = [1].filter(Boolean as unknown as (<C>(x: C) => x is NonNullable<C>));\n",
            true,
        ),
        tsx("type O = { <T>(x: T): T };\n", true),
        tsx("type O = { new <T>(x: T): T };\n", true),
        tsx("interface I { m?<T>(x: T): T; }\n", true),
        tsx("const f = (x: number): <T>(y: T) => T => (y) => y;\n", true),
        tsx("let f: <T>(x: T) => T;\nconst el = <div />;\n", true),
        tsx("const f = <T>(x: T) => x;\n", false),
        tsx("let x = <Component<<T>(v: T) => void> />;\n", false),
        tsx("let x = <Component<A<B>> />;\n", true),
        tsx("let x = <Component< <T>(v: T) => void> />;\n", true),
        tsx("let x = <Component<Array<<T>(v: T) => void>> />;\n", true),
    });
}

test "typescript await and yield in types, enums, namespaces, and type parameters" {
    try expect_verdicts(&.{
        case_typescript_script("async function f() { let x: typeof await; }\n", true),
        case_typescript("export {}; async function f() { let x: typeof await; }\n", true),
        case_typescript_script("class C { async m() { let x: typeof await; } }\n", true),
        case_typescript_script("const f = async () => { let x: typeof await; };\n", true),
        case_typescript_script("async function f() { let x: Array<typeof await>; }\n", true),
        case_typescript("export {}; enum await { a }\n", true),
        case_typescript("export {}; namespace await {}\n", true),
        case_typescript_script("function* g() { let x: typeof yield; }\n", false),
        case_typescript_script("function* g() { let x: yield.foo; }\n", false),
        case_typescript_script("function* g() { let x: Array<yield>; }\n", false),
        case_typescript_script("function* g() { let x: (yield) => void; }\n", false),
        case_typescript_script("function* g() { type T = yield; }\n", false),
        case_typescript_script("function* g() { interface I { a: yield } }\n", false),
        case_typescript("export {}; let x: await;\n", false),
        case_typescript("export {}; interface await {}\n", false),
        case_typescript("export {}; type await = 1;\n", false),
        case_typescript("export {}; let x: typeof await;\n", false),
        case_typescript_script("async function f() { type await = 1; }\n", false),
        case_typescript_script("async function f() { interface await {} }\n", false),
        case_typescript_script("async function f() { function h<await>() {} }\n", false),
        case_typescript_script("function* g() { function h<yield>() {} }\n", false),
        case_typescript_script("async function f<await>() {}\n", true),
        case_typescript_script("function* g<yield>() {}\n", false),
        case_typescript("export {}; interface I { a: await }\n", true),
        case_typescript("export {}; function f() { let x: await; }\n", true),
        case_typescript_script("async function f() { let x: <await>() => void; }\n", true),
        case_typescript_script("async function f() { function h() { type await = 1; } }\n", true),
    });
}

test "typescript declare let, declare type, declare enum, and declare global" {
    try expect_verdicts(&.{
        case_typescript_script("declare let;\n", false),
        case_typescript_script("declare let = 1;\n", false),
        case_typescript_script("declare let : any;\n", false),
        case_typescript_script("declare let ();\n", false),
        case_typescript_script("declare let.x;\n", false),
        case_typescript_script("declare let!;\n", false),
        case_typescript_script("declare let", false),
        case_typescript_script("declare type;\n", false),
        case_typescript_script("declare type = 1;\n", false),
        case_typescript_script("declare enum;\n", false),
        case_typescript_script("declare global;\n", true),
        case_typescript_script("declare global = 1;\n", true),
        case_typescript_script("declare global();\n", true),
        case_typescript_script("declare global.x;\n", true),
        case_typescript_script("declare global {}\n", false),
        case_typescript_script("declare global\n{}\n", false),
        case_typescript("export {}; declare global {}\n", true),
        case_typescript("export {}; declare global\n{}\n", true),
        mts("declare global {}\n", true),
        cts("declare global {}\n", true),
        case_typescript_script("declare global foo;\n", false),
        case_typescript_script("declare global export {};\n", false),
        case_typescript_script("declare global\nfoo;\n", true),
        case_typescript_script("global\nfoo;\n", false),
        case_typescript_script("interface F extends implements, A {}\n", false),
        case_typescript_script("interface F extends A, implements, B {}\n", false),
        case_typescript_script("interface F extends implements {}\n", false),
        case_typescript_script("interface F extends A, implements {}\n", false),
        case_typescript_script("class C implements A, implements, B {}\n", false),
        case_typescript("export {}; interface F extends implements, A {}\n", false),
        case_typescript("declare const dec: any; const C = class { m(@dec x: any) {} };\n", false),
        case_typescript(
            "declare const dec: any; const D = class { constructor(@dec x: any) {} };\n",
            false,
        ),
        case_typescript(
            "declare const dec: any; const F = class G { static m(@dec x: any) {} };\n",
            false,
        ),
        case_typescript(
            "declare const dec: any; export default class { m(@dec x: any) {} }\n",
            true,
        ),
        case_typescript(
            "declare const dec: any; export default (class { m(@dec x: any) {} });\n",
            false,
        ),
        case_typescript("declare const dec: any; class C { m(@dec x: any) {} }\n", true),
        case_typescript("declare using x = 1;\n", false),
        case_typescript("declare using x: any = f();\n", false),
        case_typescript("namespace N { declare using x = f(); }\n", false),
        case_typescript("export {}; declare await using x = f();\n", false),
        case_typescript("function g() { declare using x = f(); }\n", false),
        case_typescript("declare using x;\n", false),
        dts("abstract declare class F {}\n", true),
        dts("abstract declare class F { abstract m(): void; }\n", true),
        dts("export abstract declare class H { abstract m(): void; }\n", true),
        case_typescript("abstract declare class B {}\n", false),
        case_typescript("export abstract declare class D {}\n", false),
        case_typescript("({ 1: 1, [+1]: 0 });\n", false),
        case_typescript("({ \"-1\": 1, [-1]: 0 });\n", false),
        case_typescript("({ \"+1\": 1, [+1]: 0 });\n", true),
        case_typescript("({ 0: 1, [-0]: 0 });\n", true),
        case_typescript("({ \"-0\": 1, [-0]: 0 });\n", false),
        case_typescript("const n = 1; ({ [n]: 1, [n]: 2 });\n", false),
        case_typescript("const s = \"s\"; ({ [s]: 1, s: 2 });\n", false),
        case_typescript("enum E { A = \"k\" } ({ [E.A]: 1, [E.A]: 2 });\n", false),
        case_typescript("enum E { B } ({ 0: 1, [E.B]: 2 });\n", false),
        case_typescript("declare const u: unique symbol; ({ [u]: 1, [u]: 2 });\n", false),
        case_typescript("declare const u: unique symbol; ({ u: 1, [u]: 2 });\n", true),
        case_typescript("let n = 1; ({ [n]: 1, [n]: 2 });\n", true),
        case_typescript("const n = 1 as number; ({ [n]: 1, [n]: 2 });\n", true),
        case_typescript(
            "const n = 1; function f(n: number) { return { [n]: 1, [n]: 2 }; }\n",
            true,
        ),
        case_typescript("declare enum E { B } ({ 0: 1, [E.B]: 2 });\n", true),
        case_typescript("declare enum E { B = 0 } ({ 0: 1, [E.B]: 2 });\n", false),
        case_typescript("class A { \"constructor\"<T>(): number { return 1; } }\n", true),
        case_typescript("class A { \"constructor\"(): number { return 1; } }\n", false),
        case_typescript("class A { constructor<T>() {} }\n", false),
    });
}

test "typescript decorators on declare and abstract fields and export import require in namespace" {
    try expect_verdicts(&.{
        case_typescript("declare const d: any; class C { @d declare x: number; }\n", false),
        case_typescript(
            "declare const d: any; class C { @d declare readonly x: number; }\n",
            false,
        ),
        case_typescript(
            "declare const d: any; abstract class C { @d abstract x: number; }\n",
            false,
        ),
        case_typescript(
            "declare const d: any; declare abstract class C { @d abstract x: number; }\n",
            false,
        ),
        case_typescript("declare const d: any; declare class C { @d x: number; }\n", true),
        case_typescript("declare const d: any; class C { @d x: number; }\n", true),
        case_typescript("namespace N { export import x = require(\"y\"); }\n", false),
        case_typescript("declare namespace Q { export import x = require(\"y\"); }\n", false),
        case_typescript(
            "namespace A { export const y = 1; } namespace N { export import x = A.y; }\n",
            true,
        ),
        dts("declare module \"m\" { export import x = require(\"y\"); }\n", true),
    });
}

test "typescript statement modifier before in and predefined heritage types" {
    try expect_verdicts(&.{
        case_typescript_script("let readonly: any; readonly in {};\n", false),
        case_typescript_script("public in {};\n", false),
        case_typescript_script("private in {};\n", false),
        case_typescript_script("protected in {};\n", false),
        case_typescript_script("static in {};\n", false),
        case_typescript_script("accessor in function* g() {}\n", false),
        case_typescript_script("let readonly: any; readonly\nin {};\n", true),
        case_typescript_script("let readonly: any; (readonly in {});\n", true),
        case_typescript_script("let declare: any; declare in {};\n", true),
        case_typescript_script("let abstract: any; abstract in {};\n", true),
        case_typescript_script("let override: any; override in {};\n", true),
        case_typescript_script("let async: any; async in {};\n", true),
        case_typescript_script("let out: any; out in {};\n", true),
        case_javascript("let readonly; readonly in {};\n", true),
        case_javascript("let accessor; accessor in {};\n", true),
        case_typescript("interface I extends string {}\n", false),
        case_typescript("interface I extends number {}\n", false),
        case_typescript("interface I extends boolean {}\n", false),
        case_typescript("interface I extends any {}\n", false),
        case_typescript("interface I extends unknown {}\n", false),
        case_typescript("interface I extends never {}\n", false),
        case_typescript("interface I extends object {}\n", false),
        case_typescript("interface I extends symbol {}\n", false),
        case_typescript("interface I extends bigint {}\n", false),
        case_typescript("interface I extends void {}\n", false),
        case_typescript("interface I extends undefined {}\n", false),
        case_typescript("class C implements number {}\n", false),
        case_typescript("class C implements any {}\n", false),
        case_typescript("class C implements object {}\n", false),
        case_typescript("interface A {} interface I extends A {}\n", true),
    });
}

test "typescript tuple rest, index keys, rest params, tuple negative index, and catch types" {
    try expect_verdicts(&.{
        case_typescript("type T = [...string[], number?];\n", false),
        case_typescript("type T = [...rest: string[], x?: number];\n", false),
        case_typescript("type T = [...readonly string[], number?];\n", false),
        case_typescript("type T = [...string[], ...number[]];\n", false),
        case_typescript("type T = [...string];\n", false),
        case_typescript("type T = [...unknown];\n", false),
        case_typescript("type T = [...1];\n", false),
        case_typescript("type T = [...[1, 2], number?];\n", true),
        case_typescript("type T = [...string[], number];\n", true),
        case_typescript("type T = [...any];\n", true),
        case_typescript("type T = [...never];\n", true),
        case_typescript("type T<A extends any[]> = [...{ [K in keyof A]: A[K] }];\n", true),
        case_typescript("interface I { [x: 'a']: any }\n", false),
        case_typescript("interface I { [x: 1]: any }\n", false),
        case_typescript("interface I { [x: boolean]: any }\n", false),
        case_typescript("interface I { [x: object]: any }\n", false),
        case_typescript("interface I { [x: any]: any }\n", false),
        case_typescript("interface I { [x: string | boolean]: any }\n", false),
        case_typescript("interface I { [x: string]: any }\n", true),
        case_typescript("interface I { [x: number]: any }\n", true),
        case_typescript("interface I { [x: symbol]: any }\n", true),
        case_typescript("interface I { [x: `a${string}`]: any }\n", true),
        case_typescript("interface I { [x: string | number]: any }\n", true),
        case_typescript("interface I { [x: string | 'a']: any }\n", true),
        case_typescript("function f(...x: string) {}\n", false),
        case_typescript("function f(...x: unknown) {}\n", false),
        case_typescript("function f(...x: any) {}\n", true),
        case_typescript("function f(...x: never) {}\n", true),
        case_typescript("function f(...x: string[]) {}\n", true),
        case_typescript("type T = [1][-1];\n", false),
        case_typescript("type T = [1][-0];\n", true),
        case_typescript("try {} catch (e: string) {}\n", false),
        case_typescript("try {} catch (e: 1) {}\n", false),
        case_typescript("try {} catch (e: number[]) {}\n", false),
        case_typescript("try {} catch (e: [number]) {}\n", false),
        case_typescript("try {} catch (e: { a: 1 }) {}\n", false),
        case_typescript("try {} catch (e: () => void) {}\n", false),
        case_typescript("try {} catch (e: unknown & string) {}\n", false),
        case_typescript("try {} catch (e: any) {}\n", true),
        case_typescript("try {} catch (e: unknown) {}\n", true),
        case_typescript("try {} catch (e: unknown | string) {}\n", true),
        case_typescript("try {} catch (e: any & string) {}\n", true),
        case_typescript("type E = unknown; try {} catch (e: E) {}\n", true),
    });
}

test "typescript enum initializers, forward refs, and const enum rules" {
    try expect_verdicts(&.{
        case_typescript("enum E { A = \"a\", B }\n", false),
        case_typescript("enum E { A = `a`, B }\n", false),
        case_typescript("enum E { A = 1, B }\n", true),
        case_typescript("enum E { A, B }\n", true),
        case_typescript("enum E { A = B, B = 1 }\n", false),
        case_typescript("enum E { A = B + 1, B = 1 }\n", false),
        case_typescript("enum E { A = E.B, B = 1 }\n", false),
        case_typescript("enum E { A = 1, B = A }\n", true),
        case_typescript("const enum E { A = Math.random() }\n", false),
        case_typescript("const enum E { A = 1 / 0 }\n", false),
        case_typescript("const enum E { A = 0 / 0 }\n", false),
        case_typescript("const enum E { A = 1 % 0 }\n", false),
        case_typescript("const enum E { A = 1 + 2, B = A * 2 }\n", true),
    });
}

test "typescript syntactic truthiness, nullishness, comma, and object literal comparison" {
    try expect_verdicts(&.{
        case_typescript("if (/a/) {}\n", false),
        case_typescript("if ({}) {}\n", false),
        case_typescript("if (() => 1) {}\n", false),
        case_typescript("while ([]) {}\n", false),
        case_typescript("declare const x: any; if (void x) {}\n", false),
        case_typescript("if (\"\") {}\n", false),
        case_typescript("if (null) {}\n", false),
        case_typescript("if (undefined) {}\n", false),
        case_typescript("if (1n) {}\n", false),
        case_typescript("const a = !{};\n", false),
        case_typescript("while (1) {}\n", true),
        case_typescript("if (0) {}\n", true),
        case_typescript("do {} while (0);\n", true),
        case_typescript("if (true) {}\n", true),
        case_typescript("if (false) {}\n", true),
        case_typescript("const a = 1 ?? 2;\n", false),
        case_typescript("const b = {} ?? 2;\n", false),
        case_typescript("declare const x: any; const c = !x ?? 2;\n", false),
        case_typescript("const c = `a` ?? 1;\n", false),
        case_typescript("declare const x: any; const c = (1 + x) ?? 2;\n", false),
        case_typescript("declare const x: any; const c = null ?? x;\n", false),
        case_typescript("declare const x: any; const c = undefined ?? x;\n", false),
        case_typescript("const c = new Date() ?? 2;\n", true),
        case_typescript("declare const x: any; const c = (x as any) ?? 1;\n", true),
        case_typescript("declare const x: any; const d = (x, 1);\n", false),
        case_typescript("declare const f: any; (0, f)();\n", false),
        case_typescript("declare const x: any; const d = (-1, x);\n", false),
        case_typescript("declare const x: any; const d = (typeof x, 1);\n", false),
        case_typescript("declare const x: any; const d = (\"use\", x);\n", false),
        case_typescript("declare const o: any; (0, o.m)();\n", true),
        case_typescript("(0, eval)(\"1\");\n", true),
        case_typescript("declare const x: any; const d = (void 0, x);\n", true),
        case_typescript("declare const f: any; const d = (f(), 2);\n", true),
        case_typescript("declare const o: any; const d = (o.p, 1);\n", true),
        case_typescript("declare const x: any; if (x === []) {}\n", false),
        case_typescript("declare const x: any; if (x !== {}) {}\n", false),
        case_javascript("if ({}) {} const a = 1 ?? 2; const d = (x, 1); if (x === []) {}\n", true),
    });
}

test "typescript duplicate members, export assignment conflicts, and overload groups" {
    try expect_verdicts(&.{
        case_typescript("class C { x = 1; x = 2; }\n", false),
        case_typescript("class C { static x = 1; static x = 2; }\n", false),
        case_typescript("class C { get x() { return 1; } x = 2; }\n", false),
        case_typescript("class C { m() {} m() {} }\n", false),
        case_typescript("enum E { A, A }\n", false),
        case_typescript("type T = { a: 1; a: 2 };\n", false),
        case_typescript("interface I { m(x, x): void }\n", false),
        case_typescript("declare function f(x, x): void;\n", false),
        case_typescript("function f(x, x): void; function f(a, b) {}\n", false),
        case_typescript("interface I { [x: string]: any; [y: string]: any }\n", false),
        case_typescript("class C { get x() { return 1; } set x(v) {} }\n", true),
        case_typescript("class C { static x = 1; x = 2; }\n", true),
        case_typescript("class C { m(x: number): void; m(x: string): void; m(x: any) {} }\n", true),
        case_typescript("interface I { m(x: number): void; m(x: string): void }\n", true),
        case_javascript("class C { x = 1; x = 2; m() {} m() {} }\n", true),
        case_typescript("declare const x: any; export = x; export const y = 1;\n", false),
        case_typescript("declare const x: any; export = x; export default 1;\n", false),
        dts("declare module \"m\" { export = x; export const y: 1; }\n", false),
        case_typescript("declare const x: any; export = x; export = x;\n", false),
        case_typescript("declare const x: any; export = x; export {};\n", true),
        case_typescript("function f(): void;\n", false),
        case_typescript("class C { m(): void; }\n", false),
        case_typescript("function f(): void; let x = 1; function f() {}\n", false),
        case_typescript("function f(): void; function g() {}\n", false),
        case_typescript("class C { constructor(); }\n", false),
        case_typescript("export function f(): void; function f() {}\n", false),
        case_typescript("class C { m?(): void; m() {} }\n", false),
        case_typescript("class C { static m(): void; m() {} }\n", false),
        case_typescript("class C { m(): void; static m() {} }\n", false),
        case_typescript("class C { private m(): void; public m() {} }\n", false),
        case_typescript(
            "abstract class C { abstract m(): void; x = 1; abstract m(): void; }\n",
            false,
        ),
        case_typescript("class C { public m(): void; m() {} }\n", true),
        case_typescript("class C { m?(): void; }\n", true),
        case_typescript("declare function f(): void;\n", true),
        case_typescript("abstract class C { abstract m(): void; }\n", true),
    });
}

test "typescript constructor super, parameter defaults, getter returns, merging, and globals" {
    try expect_verdicts(&.{
        case_typescript("class B {} class C extends B { constructor() {} }\n", false),
        case_typescript("class B {} class C extends B { constructor() { return; } }\n", false),
        case_typescript(
            "class B {} class C extends B { constructor() { (() => super())(); } }\n",
            false,
        ),
        case_typescript(
            "class B { y = 1; } class C extends B { constructor(x = super.y) { super(); } }\n",
            false,
        ),
        case_typescript("class C extends null { constructor() {} }\n", true),
        case_typescript(
            "class B {} class C extends B { constructor(); constructor() { super(); } }\n",
            true,
        ),
        case_typescript("declare class B {} declare class C extends B { constructor(); }\n", true),
        case_javascript("class B {} class C extends B { constructor() {} }\n", true),
        case_typescript("function f(x = x) {}\n", false),
        case_typescript("function f(x = y, y = 1) {}\n", false),
        case_typescript("const f = (a = b, b = 1) => 0;\n", false),
        case_typescript("function f(x = () => x) {}\n", true),
        case_typescript("function f(x = this.y, y = 1) {}\n", true),
        case_javascript("function f(x = x) {} function g(x = y, y = 1) {}\n", true),
        case_typescript("class C { get x() {} }\n", false),
        case_typescript("class C { get x(): void {} }\n", false),
        case_typescript("class C { get x(): any {} }\n", false),
        case_typescript("const o = { get x() {} };\n", false),
        case_typescript("declare const c: any; class C { get x() { if (c) return 1; } }\n", true),
        case_typescript("class C { get x() { throw 1; } }\n", true),
        case_typescript("class C { get x() { return; } }\n", true),
        case_typescript("class C { get x() { while (true) {} } }\n", true),
        case_typescript("abstract class C { abstract get x(): number; }\n", true),
        case_typescript("type T = 1; type T = 2;\n", false),
        case_typescript("interface I {} type I = 1;\n", false),
        case_typescript_script("function f() {} function f() {}\n", false),
        case_typescript("const enum E { A } enum E { B = 1 }\n", false),
        case_typescript("export interface I {} interface I {}\n", false),
        case_typescript("interface I<T> {} interface I<U> {}\n", false),
        case_typescript("class C {} interface C<T> {}\n", false),
        case_typescript("enum E { A } enum E { B }\n", false),
        case_typescript("namespace N { export const x = 1; } class N {}\n", false),
        case_typescript(
            "export default function f() {} namespace f { export const a = 1; }\n",
            false,
        ),
        case_typescript("interface I { x: number; } interface I { x?: number; }\n", false),
        case_typescript("namespace N { export type X = 1; } class N {}\n", true),
        case_typescript(
            "export interface I { a: number; } namespace I { export function f() {} }\n",
            true,
        ),
        case_typescript("interface I<T> {} interface I<T, U = number> {}\n", true),
        case_typescript("enum E { A } enum E { B = 1 }\n", true),
        case_typescript_script("var globalThis = 1;\n", false),
        case_typescript_script("let globalThis = 1;\n", false),
        case_typescript_script("const globalThis = 1;\n", false),
        case_typescript_script("function globalThis() {}\n", false),
        case_typescript_script("class globalThis {}\n", false),
        case_typescript_script("declare var globalThis: any;\n", false),
        case_typescript_script("var undefined = 1;\n", false),
        dts_script("declare global {}\n", false),
        dts_script("declare var globalThis: any;\n", false),
        case_typescript("export {}; var globalThis = 1; let undefined = 1;\n", true),
        case_typescript_script("namespace N { var globalThis = 1; }\n", true),
        mts("var globalThis = 1;\n", true),
        cts("var globalThis = 1;\n", true),
    });
}

test "typescript immutable binding writes and temporal dead zone reads" {
    try expect_verdicts(&.{
        case_typescript("const x = 1; x = 2;\n", false),
        case_typescript("const x = 1; x++;\n", false),
        case_typescript("const x = 1; x += 1;\n", false),
        case_typescript("const x = 1; [x] = [2];\n", false),
        case_typescript("const x = 1; ({ x } = { x: 2 });\n", false),
        case_typescript("const x = 1; for (x of [1]) {}\n", false),
        case_typescript("for (const x of [1]) { x = 2; }\n", false),
        case_typescript("const x = 1; function f() { x = 2; }\n", false),
        case_typescript("class C { m() { C = 1 as any; } }\n", false),
        case_typescript("enum E { A } E = 1 as any;\n", false),
        case_typescript("function f() {} f = 1 as any;\n", false),
        case_typescript("namespace N { export const a = 1; } N = 1 as any;\n", false),
        case_typescript("import * as ns from \"m\"; ns = 1 as any;\n", false),
        case_typescript("const x = 1; { let x = 2; x = 3; }\n", true),
        case_typescript("const o: any = {}; o.x = 1; [o.x] = [2];\n", true),
        case_typescript("for (const x of [1]) { const y = x; }\n", true),
        case_javascript("const x = 1; x = 2; function f() {} f = 1;\n", true),
        case_typescript("x; let x = 1;\n", false),
        case_typescript("{ x; } let x = 1;\n", false),
        case_typescript("let x = x;\n", false),
        case_typescript("let a = { [x]: 1 }; let x = \"k\";\n", false),
        case_typescript("class A { static p = x; } let x = 1;\n", false),
        case_typescript("class A { static p = [{ a: x }]; } let x = 1;\n", false),
        case_typescript("new C(); class C {}\n", false),
        case_typescript("class D extends B {} class B {}\n", false),
        case_typescript("E.A; enum E { A }\n", false),
        case_typescript("const f = () => x; let x = 1;\n", true),
        case_typescript("class A { p = x; } let x = 1;\n", true),
        case_typescript("class A { p = [{ a: x }]; } let x = 1;\n", true),
        case_typescript("type T = typeof x; const x = 1;\n", true),
        case_typescript("export { x }; const x = 1;\n", true),
        case_typescript("const { a, b = a } = { a: 1 };\n", true),
        case_typescript("declare function D(o: any): any; @D({ use: C }) class C {}\n", true),
        case_typescript(
            "declare function D(o: any): any; @D({ use: C }) export class C {}\n",
            true,
        ),
        case_javascript("x; let x = 1; new C(); class C {}\n", true),
    });
}

test "typescript class field init order, type param scope, variance, and intrinsic" {
    try expect_verdicts(&.{
        case_typescript("class C { a = this.b; b = 1; }\n", false),
        case_typescript("class C { a = this.b; b!: number; }\n", false),
        case_typescript("class C { a = this.#b; #b = 1; }\n", false),
        case_typescript("class C { static x = C.y; static y = 1; }\n", false),
        case_typescript("class C { static x = this.y; static y = 1; }\n", false),
        case_typescript("class C { a = this.a; }\n", false),
        case_typescript("class C { static { const x = this.y; } static y = 1; }\n", false),
        case_typescript("class C { a = () => this.b; b = 1; }\n", true),
        case_typescript("class C { a = this.m(); m() { return 1; } }\n", true),
        case_typescript("class C { a = this[\"b\"]; b = 1; }\n", true),
        case_typescript("class C { b = 1; a = this.b; }\n", true),
        case_typescript("class C { a = this.b; get b() { return 1; } }\n", true),
        case_typescript("class C { a = this.b; constructor(public b = 1) {} }\n", true),
        case_typescript("class C { static b = 1; static { const x = this.b; } }\n", true),
        case_javascript("class C { a = this.b; b = 1; }\n", true),
        case_typescript("class C<T> { static x: T; }\n", false),
        case_typescript("class C<T> { static m(x: T) {} }\n", false),
        case_typescript("class C<T> { static x = (y: T) => y; }\n", false),
        case_typescript("class C<T> { static [k: string]: T; }\n", false),
        case_typescript("class C<T> { static { let x: T; } }\n", false),
        case_typescript("class C<T> { static m<T>(x: T): T { return x; } }\n", true),
        case_typescript("class C<T> { static m() { type T = number; let x: T; } }\n", true),
        case_typescript("function f<T = U, U = 1>() {}\n", false),
        case_typescript("type F<T = T> = T;\n", false),
        case_typescript("interface I<T = T> {}\n", false),
        case_typescript("type F<T = <U>(x: U) => U, U = 1> = T;\n", true),
        case_typescript("type T<in U> = U;\n", false),
        case_typescript("type T<in out U> = U | 1;\n", false),
        case_typescript("type T<in U> = U[];\n", false),
        case_typescript("type T<out U> = [U];\n", false),
        case_typescript("type T<in U> = { a: (x: U) => void };\n", true),
        case_typescript("type T<out U> = { [K in \"a\"]: U };\n", true),
        case_typescript("type T<in U> = (x: U) => void;\n", true),
        case_typescript("type T<out U> = new () => U;\n", true),
        case_typescript("type T<out U> = ({ a: U });\n", true),
        case_typescript("type Foo<S> = intrinsic;\n", false),
        case_typescript("type Uppercase = intrinsic;\n", false),
        case_typescript("type Uppercase<A, B> = intrinsic;\n", false),
        case_typescript("type Uppercase<S extends string> = intrinsic;\n", true),
        case_typescript("type Lowercase<S extends string> = intrinsic;\n", true),
        case_typescript("type Capitalize<S extends string> = intrinsic;\n", true),
        case_typescript("type Uncapitalize<S extends string> = intrinsic;\n", true),
        case_typescript("type NoInfer<T> = intrinsic;\n", true),
    });
}

test "typescript circular types, constraints, typeof, interfaces, and import aliases" {
    try expect_verdicts(&.{
        case_typescript("type T = T;\n", false),
        case_typescript("type T = T | 1;\n", false),
        case_typescript("type A = B; type B = A;\n", false),
        case_typescript("type T = keyof T;\n", false),
        case_typescript("type T = T[\"a\"];\n", false),
        case_typescript("type T = `${T}`;\n", false),
        case_typescript("type A<T> = B<T>; type B<T> = A<T>;\n", false),
        case_typescript("type T = { a: T };\n", true),
        case_typescript("type T = T[];\n", true),
        case_typescript("type T = [T];\n", true),
        case_typescript("type T = () => T;\n", true),
        case_typescript(
            "type Deep<T> = T extends object ? { [K in keyof T]: Deep<T[K]> } : T;\n",
            true,
        ),
        case_typescript("function f<T extends T>() {}\n", false),
        case_typescript("function f<T extends U, U extends T>() {}\n", false),
        case_typescript("function f<T extends T | 1>() {}\n", false),
        case_typescript("function f<T extends T[]>() {}\n", true),
        case_typescript("function f<T extends { a: T }>() {}\n", true),
        case_typescript("let x: typeof x;\n", false),
        case_typescript("let x: typeof x | number;\n", false),
        case_typescript("let a: typeof b; let b: typeof a;\n", false),
        case_typescript("let x: { a: typeof x };\n", true),
        case_typescript("let x: (typeof x)[];\n", false),
        case_typescript("let x: () => typeof x;\n", true),
        case_typescript("class C extends C {}\n", false),
        case_typescript("interface I extends I {}\n", false),
        case_typescript("interface I extends J {} interface J extends I {}\n", false),
        case_typescript("import a = b; import b = a;\n", false),
        case_typescript("namespace N { export import x = N.x; }\n", false),
        case_typescript("namespace N { export const y = 1; export import x = N.y; }\n", true),
    });
}

test "typescript value/type spaces, import type, const enum, and abstract classes" {
    try expect_verdicts(&.{
        case_typescript("const v = 1; let y: v;\n", false),
        case_typescript("function f() {} let x: f;\n", false),
        case_typescript("interface I {} const v = I;\n", false),
        case_typescript("type T = 1; const v = T;\n", false),
        case_typescript("interface I {} class C extends I {}\n", false),
        case_typescript("namespace N { export type X = 1; } const x = N;\n", false),
        case_typescript("namespace N {} const x = N;\n", false),
        case_typescript("interface A { b: 1 } type T = A.b;\n", false),
        case_typescript("type A = { b: 1 }; type T = A.b;\n", false),
        case_typescript("interface I {} type T = typeof I;\n", false),
        case_typescript("declare const I: any; interface I {} class C extends I {}\n", true),
        case_typescript("namespace N { export const x = 1; } const v = N;\n", true),
        case_typescript(
            "interface Foo { a: 1 } " ++
                "function f() { const Foo = 1; let x: Foo = { a: 1 }; return Foo; }\n",
            true,
        ),
        case_typescript(
            "const Foo = 1; " ++
                "function f() { interface Foo { a: 1 } const v = Foo; let x: Foo = { a: 1 }; }\n",
            true,
        ),
        case_typescript("export {}; const Error = 1; let x: Error;\n", true),
        case_typescript("export {}; declare const Zone: any; let x: Zone;\n", true),
        case_typescript("export function f(Zone: ZoneType): void { let x: Zone; }\n", true),
        case_typescript(
            "import type {} from \"zone.js\"; " ++
                "function f() { const Zone = 1; let x: Zone; }\n",
            true,
        ),
        case_typescript("export function bigint() {} let x: bigint;\n", true),
        case_typescript("import type { A } from \"m\"; new A();\n", false),
        case_typescript("import { type A } from \"m\"; A;\n", false),
        case_typescript("import type * as ns from \"m\"; ns.x;\n", false),
        case_typescript("import type { A } from \"m\"; class C extends A {}\n", false),
        case_typescript("import type { A } from \"m\"; import B = A.x;\n", false),
        case_typescript("import { type A } from \"m\"; import B = A;\n", false),
        case_typescript("import type { A } from \"m\"; type T = typeof A; export { A };\n", true),
        case_typescript(
            "import type * as ns from \"m\"; type T = ns.Item; type Q = typeof ns.x;\n",
            true,
        ),
        case_typescript("import type { S } from \"m\"; type R = { [S]: true };\n", true),
        case_typescript("const enum E { A } let x = E;\n", false),
        case_typescript("const enum E { A } f(E);\n", false),
        case_typescript("const enum E { A } const x = E[0];\n", false),
        case_typescript("const enum E { A } declare const k: any; const x = E[k];\n", false),
        case_typescript(
            "const enum E { A } const a = E.A; const b = E[\"A\"]; " ++
                "const c = E[`A`]; type T = typeof E; export { E };\n",
            true,
        ),
        case_typescript("abstract class C {} new C();\n", false),
        case_typescript("abstract class C {} new (C)();\n", false),
        case_typescript(
            "abstract class C {} const x = C; " ++
                "class D extends C {} new D(); new (C as any)();\n",
            true,
        ),
        case_typescript(
            "abstract class C { abstract x: number; constructor() { const a = this.x; } }\n",
            false,
        ),
        case_typescript(
            "abstract class C { abstract x: number; constructor() { this.x = 1; } }\n",
            false,
        ),
        case_typescript(
            "abstract class C { abstract get x(): number; " ++
                "constructor() { const a = this.x; } }\n",
            false,
        ),
        case_typescript(
            "abstract class C { abstract x: number; " ++
                "constructor() { const f = () => this.x; } m() { return this.x; } }\n",
            true,
        ),
        case_typescript(
            "abstract class C { abstract m(): void; constructor() { this.m(); } }\n",
            true,
        ),
    });
}

test "typescript accessors, private members, signatures, returns, computed, this, const, override" {
    try expect_verdicts(&.{
        case_typescript(
            "class C { private get x() { return 1; } public set x(v: number) {} }\n",
            false,
        ),
        case_typescript(
            "class C { private get x() { return 1; } protected set x(v: number) {} }\n",
            false,
        ),
        case_typescript(
            "class C { protected get x() { return 1; } public set x(v: number) {} }\n",
            false,
        ),
        case_typescript("class C { private get x() { return 1; } set x(v: number) {} }\n", false),
        case_typescript(
            "class C { public get x() { return 1; } private set x(v: number) {} }\n",
            true,
        ),
        case_typescript(
            "abstract class C { get x() { return 1; } abstract set x(v: number); }\n",
            false,
        ),
        case_typescript(
            "abstract class C { abstract get x(): number; abstract set x(v: number); }\n",
            true,
        ),
        case_typescript("class C { set #x(v: number) {} m() { return this.#x; } }\n", false),
        case_typescript("class C { set #x(v: number) {} m() { this.#x += 1; } }\n", false),
        case_typescript("class C { set #x(v: number) {} m() { this.#x = 1; } }\n", true),
        case_typescript("class C { #m() {} n() { this.#m = () => {}; } }\n", false),
        case_typescript("class C { get #x() { return 1; } n() { this.#x = 2; } }\n", false),
        case_typescript("class C { get #x() { return 1; } n() { this.#x++; } }\n", false),
        case_typescript(
            "class C { get #x() { return 1; } set #x(v: number) {} n() { this.#x += 1; } }\n",
            true,
        ),
        case_typescript("declare function f({ a: string }): void;\n", false),
        case_typescript("interface I { m({ a: string }): void }\n", false),
        case_typescript("type F = ({ a: string }) => void;\n", false),
        case_typescript("function f({ a: string }): void; function f(x: any) {}\n", false),
        case_typescript("class C { constructor({ a: string }); constructor(x: any) {} }\n", false),
        case_typescript("declare function f({ a: string }: { a: number }): void;\n", false),
        case_typescript("function f({ a: string }) { return string; }\n", true),
        case_typescript("declare function f({ a: { b } }: any): void;\n", true),
        case_typescript("function f(): number {}\n", false),
        case_typescript("const f = (): string => {};\n", false),
        case_typescript("class C { m(): string {} }\n", false),
        case_typescript("const o = { m(): boolean {} };\n", false),
        case_typescript("function f(): 1 {}\n", false),
        case_typescript("function f(): unknown {}\n", false),
        case_typescript("function f(): number | undefined {}\n", false),
        case_typescript("function f(): never {}\n", false),
        case_typescript("function f(): never { return; }\n", false),
        case_typescript("function* g(): void {}\n", false),
        case_typescript("function f(): number { throw 1; }\n", true),
        case_typescript("function f(): never { while (true) {} }\n", true),
        case_typescript("function f(): void {}\n", true),
        case_typescript("function f(): number | void {}\n", true),
        case_typescript("interface Promise<T> {} async function f(): Promise<void> {}\n", true),
        case_typescript("interface Promise<T> {} async function f(): Promise<number> {}\n", false),
        case_typescript("interface I { [f()]: number }\n", false),
        case_typescript("type T = { [a + b]: 1 };\n", false),
        case_typescript("class C { [f()]: number; }\n", false),
        case_typescript("class C { [f()] = 1; }\n", false),
        case_typescript("class C { [f()](): void; [f()]() {} }\n", false),
        case_typescript(
            "interface I { [k]: number; [o.k]: string; " ++
                "[\"a\"]: 1; [1]: 2; [`b`]: 3; [-1]: 4; }\n",
            true,
        ),
        case_typescript("class C { [f()]() {} }\n", true),
        case_typescript("enum E { A = this }\n", false),
        case_typescript("enum E { A = (() => this)() }\n", false),
        case_typescript("const enum E { A = this }\n", false),
        case_typescript("enum E { A = (function() { return this; })() }\n", true),
        case_typescript("declare const a: any; const x = a as const;\n", false),
        case_typescript("declare const a: any; const x = <const>a;\n", false),
        case_typescript("declare const a: any; const x = (a) as const;\n", false),
        case_typescript("declare function f(): any; const x = f() as const;\n", false),
        case_typescript("const x = null as const;\n", false),
        case_typescript("const x = undefined as const;\n", false),
        case_typescript("const x = (1 + 2) as const;\n", false),
        case_typescript("const x = -\"a\" as const;\n", false),
        case_typescript("const x = /a/ as const;\n", false),
        case_typescript("const x = (() => 1) as const;\n", false),
        case_typescript("declare const a: any; const x = a! as const;\n", false),
        case_typescript("declare const a: any; const x = a as any as const;\n", false),
        case_typescript(
            "enum E { A } const a = E.A as const; const b = -1 as const; " ++
                "const c = 1n as const; const d = [1] as const; const e = { a: 1 } as const;\n",
            true,
        ),
        case_typescript("class C { override m() {} }\n", false),
        case_typescript("class C { override x = 1; }\n", false),
        case_typescript("declare class C { override m(): void; }\n", false),
        case_typescript("const o = class { override m() {} };\n", false),
        case_typescript("class C { constructor(override x: number) {} }\n", false),
        case_typescript("class B { m() {} } class C extends B { override m() {} }\n", true),
        case_javascript(
            "const o = { get x() {} }; class C { #m() {} n() { this.#m = 1; } }\n",
            true,
        ),
    });
}

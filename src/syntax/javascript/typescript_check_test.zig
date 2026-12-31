const expect_offsets = @import("typescript_declaration_test.zig").expect_offsets;
const expect_readable = @import("typescript_declaration_test.zig").expect_readable;
const expect_readable_in = @import("typescript_declaration_test.zig").expect_readable_in;

test "a value name is no type and a type name is no value" {
    try expect_offsets(&.{
        .{ .offset = 20, .source = "const v = 1; let y: v;" },
        .{ .offset = 23, .source = "function f() {} let x: f;" },
        .{ .offset = 25, .source = "interface I {} const v = I;" },
        .{ .offset = 22, .source = "type T = 1; const v = T;" },
        .{ .offset = 31, .source = "interface I {} class C extends I {}" },
        .{ .offset = 45, .source = "namespace N { export type X = 1; } const x = N;" },
        .{ .offset = 30, .source = "interface A { b: 1 } type T = A.b;" },
        .{ .offset = 28, .source = "class A { b = 1; } type T = A.b;" },
        .{ .offset = 25, .source = "function g<T>() { return T; }" },
        .{ .offset = 36, .source = "function g<T>(x: T) { let y: typeof T; }" },
        .{ .offset = 30, .source = "interface I {}\nfunction g(a = I) {}" },
        .{ .offset = 35, .source = "interface I {}\nfunction g(a: any = I) {}" },
        .{ .offset = 30, .source = "interface I {}\nconst g = (a = I) => a;" },
        .{ .offset = 34, .source = "interface I {}\nfunction g({ a } = I) {}" },
        .{ .offset = 32, .source = "interface I {}\nfunction g({ a = I }: any) {}" },
        .{ .offset = 26, .source = "interface I {}\nconst [a = I] = [] as any;" },
        .{ .source = "declare const I: any; interface I {} class C extends I {}" },
        .{ .source = "namespace N { export const x = 1; } const y = N;" },
        .{ .source = "namespace N { export type X = 1; } type T = N.X;" },
        .{ .offset = 42, .source = "namespace n { export type X = 1; } let y: n;" },
        .{ .offset = 43, .source = "namespace n { export const x = 1; } let y: n;" },
        .{ .source = "enum E { A } let x: E.A; type T = E;" },
        .{ .source = "enum E { A } let x: E; const v = E;" },
        .{ .offset = 26, .source = "class C<T> { m() { return T; } }" },
        .{ .source = "class C<T> { static m() { return T; } }" },
        .{ .offset = 19, .source = "type A<T> = typeof T;" },
        .{ .offset = 37, .source = "type M<T> = { [K in keyof T]: typeof K };" },
        .{ .offset = 39, .source = "type M<T> = T extends infer U ? typeof U : 1;" },
        .{ .source = "interface I {} export { I }; export default I;" },
        .{ .source = "interface I {} export = I;" },
        .{ .source = "type T = 1; export default T;" },
        .{ .offset = 16, .source = "interface I {} [I];" },
        .{ .offset = 18, .source = "interface I {} ({ I });" },
        .{ .offset = 15, .source = "interface I {} I = 1 as any;" },
        .{ .offset = 19, .source = "interface I {} new I();" },
        .{ .offset = 29, .source = "interface I {} let x: typeof I;" },
        .{ .source = "const v = 1; function f<v>(x: v) {}" },
        .{ .offset = 30, .source = "const v = 1; type X = { [k in v]: 1 };" },
        .{ .offset = 33, .source = "const v = 1; interface X extends v {}" },
        .{ .offset = 32, .source = "const v = 1; class X implements v {}" },
        .{ .offset = 26, .source = "const v = 1; let x: Array<v>;" },
        .{ .offset = 22, .source = "const v = 1; let x = <v>{};" },
        .{ .offset = 26, .source = "const v = 1; let x = 1 as v;" },
        .{ .source = "import v from \"m\"; let x: v; let y = v;" },
        .{ .source = "import { v } from \"m\"; let x: v.y;" },
        .{ .offset = 31, .source = "function f(p: number) { let x: p; }" },
        .{ .source = "let v = 1; type v = 2; let x: v = 2;" },
        .{ .source = "enum v { a } let x: v;" },
        .{ .source = "enum E { a, b = a } let x: a;" },
        .{ .source = "class v {} let x: v;" },
        .{
            .source = "namespace N { export interface v {} } const v = 1; namespace" ++
                " N { let x: v; }",
        },
        .{ .offset = 20, .source = "interface Array2 {} Array2;" },
        .{ .offset = 25, .source = "interface Map2<T> {} new Map2();" },
        .{ .offset = 29, .source = "export {}; interface Zone {} Zone;" },
        .{ .source = "type T = 1; { const T = 1; T; }" },
        .{ .source = "{ type T = 1; } T;" },
        .{ .source = "type T = 1; T: for (;;) break T;" },
        .{ .source = "type T = 1; const o = { T: 1 }; o.T;" },
        .{ .offset = 24, .source = "type T = 1; const o = { T };" },
        .{ .source = "type T = 1; const { T: a } = {} as any;" },
        .{ .source = "type T = 1; enum E { T = 1, B = T }" },
        .{ .offset = 25, .source = "type T = 1; enum E { B = T }" },
        .{ .source = "type T = 1; class C { T = 1; }" },
        .{ .source = "import type { I } from \"m\"; type T = I.x;" },
        .{ .offset = 21, .source = "type A = 1; type T = A.b.c;" },
        .{ .offset = 28, .source = "interface A { b: 1 } let x: A.b;" },
        .{ .offset = 41, .source = "interface A { b: 1 } interface B extends A.b {}" },
        .{ .offset = 35, .source = "interface A { b: 1 } let x: typeof A.b;" },
        .{ .source = "function T() {} type T = 1; const x = T;" },
    });
}

test "a binding is read before its declaration only where the read runs later" {
    try expect_offsets(&.{
        .{ .offset = 9, .source = "(() => { x; })(); let x = 1;" },
        .{ .offset = 15, .source = "(function () { x; })(); let x = 1;" },
        .{ .offset = 15, .source = "let x = (() => x)();" },
        .{ .offset = 11, .source = "class A { [x] = 1; } let x = \"k\";" },
        .{ .offset = 11, .source = "class A { [A.x] = 1; static x = \"k\" as const; }" },
        .{ .offset = 18, .source = "class A { static [x] = 1; } let x = \"k\";" },
        .{ .offset = 20, .source = "let x = class { p = x; };" },
        .{ .source = "let x = () => x;" },
        .{ .source = "class A { [x]() {} } let x = \"k\";" },
        .{ .source = "class A { p = x; } let x = 1;" },
        .{ .offset = 21, .source = "class A { static p = x; } let x = 1;" },
        .{ .offset = 19, .source = "class A { static { x; } } let x = 1;" },
        .{ .offset = 15, .source = "(async () => { x; })(); let x = 1;" },
        .{ .offset = 16, .source = "(function* () { x; })(); let x = 1;" },
        .{ .offset = 21, .source = "(async function () { x; })(); let x = 1;" },
        .{ .source = "let x: any = (async () => x)();" },
        .{ .source = "let x: any = (function* () { x; })();" },
        .{ .offset = 0, .source = "x; let x = 1;" },
        .{ .offset = 2, .source = "{ x; } let x = 1;" },
        .{ .offset = 13, .source = "let x: any = x;" },
        .{ .offset = 11, .source = "let a = { [x]: 1 }; let x = \"k\";" },
        .{ .offset = 4, .source = "new C(); class C {}" },
        .{ .offset = 16, .source = "class D extends B {} class B {}" },
        .{ .offset = 0, .source = "E.A; enum E { A }" },
        .{ .source = "function f() { x; } let x = 1;" },
        .{ .offset = 15, .source = "function f() { x; let x = 1; }" },
        .{ .source = "let y: typeof x; let x = 1;" },
        .{ .source = "export { x }; let x = 1;" },
        .{ .offset = 15, .source = "export default x; let x = 1;" },
        .{ .source = "namespace N { export let x = 1; } N.x;" },
        .{ .source = "N.x; namespace N { export let x = 1; }" },
        .{ .offset = 12, .source = "const { a = a } = {} as any;" },
        .{ .source = "const { a, b = a } = {} as any;" },
        .{ .offset = 12, .source = "const { b = a, a } = {} as any;" },
        .{ .offset = 11, .source = "const [a = b, b] = [] as any;" },
        .{ .offset = 16, .source = "for (const x of x) {}" },
        .{ .offset = 16, .source = "for (const x in x) {}" },
        .{ .source = "for (const x of [() => x]) {}" },
        .{ .offset = 13, .source = "for (let i = i; ;) {}" },
        .{ .source = "switch (x) { case 1: let x = 1; }" },
        .{ .offset = 29, .source = "let y = 1; switch (y) { case x: break; case 2: let x = 1; }" },
        .{ .source = "@d class C { static x = C; } function d(...a: any[]): any {}" },
        .{ .source = "@((() => C) as any) class C {}" },
        .{ .source = "class C { @((() => C) as any) m() {} }" },
        .{ .offset = 32, .source = "class C { static a = C; b = C; [C.name] = 1; }" },
        .{ .offset = 6, .source = "class C extends (C as any) {}" },
        .{ .offset = 11, .source = "class C { @x m() {} } let x: any;" },
        .{ .offset = 13, .source = "class C { m(@x a: any) {} } let x: any;" },
        .{ .offset = 11, .source = "class C { @x p = 1; } let x: any;" },
        .{ .source = "function f(a = x) {} let x = 1;" },
        .{ .offset = 10, .source = "let { x = y, y } = {} as any;" },
        .{ .offset = 6, .source = "try { x; } catch (x) { x; } let x = 1;" },
        .{ .source = "f(); function f() {}" },
        .{ .source = "declare let a: typeof b; declare let b: number;" },
        .{ .source = "type T = typeof x; let x = 1;" },
        .{ .source = "interface I { [k]: 1 } declare const k: unique symbol;" },
        .{ .offset = 13, .source = "const o = { [k]: 1 }; const k = \"a\";" },
        .{ .source = "const o = { get [k]() { return 1; } }; const k = \"a\";" },
        .{ .source = "let z: { [k]: 1 }; const k = \"a\";" },
        .{ .offset = 29, .source = "abstract class C { abstract [k]: 1; } const k = \"a\";" },
        .{ .source = "declare class C { [k]: 1; } declare const k: unique symbol;" },
        .{ .source = "class A { static m = () => x; } let x = 1;" },
        .{
            .offset = 46,
            .source = "class A { accessor p = x; static accessor q = x; } let x = 1" ++
                ";",
        },
        .{ .source = "const f = function () { return x; }; let x = 1;" },
        .{ .offset = 8, .source = "let v = v!;" },
        .{ .source = "class C {} interface C { a: 1 } new C();" },
        .{ .offset = 4, .source = "new C(); interface C { a: 1 } class C {}" },
        .{ .offset = 18, .source = "namespace N { new C(); class C {} }" },
        .{ .offset = 18, .source = "namespace N { new C(); export class C {} }" },
        .{
            .offset = 29,
            .source = "namespace N { export let q = x; } namespace N { export let x" ++
                " = 1; }",
        },
        .{ .source = "let q = N.x; namespace N { export let x = 1; }" },
        .{ .offset = 23, .source = "export {}; { using x = x; }" },
        .{ .offset = 22, .source = "let a = 1, b = a, c = d, d = 1;" },
        .{ .source = "const a = E.A; const enum E { A = 1 }" },
        .{ .source = "function f() { return E.A; } const enum E { A }" },
        .{ .source = "function f() { E.A; const enum E { A } }" },
        .{ .source = "E.A; declare enum E { A }" },
        .{ .source = "E.A; declare const enum E { A }" },
        .{ .source = "const a = E[\"A\"]; const enum E { A = 1 }" },
        .{ .offset = 17, .source = "const { x: { b = a }, a } = {} as any;" },
        .{ .offset = 17, .source = "const { x: { b = a }, y: { a } } = {} as any;" },
        .{ .offset = 24, .source = "const { x: { b = (() => a)() }, y: { a } } = {} as any;" },
        .{ .source = "const { x: { b = () => a }, y: { a } } = {} as any;" },
        .{ .source = "const { a, x: { b = a } } = {} as any;" },
        .{ .source = "const { x: { a }, b = a } = {} as any;" },
        .{ .offset = 17, .source = "const { x: { a = a }, b } = {} as any;" },
        .{ .source = "const { x: { b = 1 } = b } = {} as any;" },
        .{ .source = "const { x: { b = 1 } = { b: b } } = {} as any;" },
        .{ .offset = 15, .source = "const { x: a = b } = {} as any, b = 1;" },
        .{ .offset = 11, .source = "const [a = b, ...b] = [] as any;" },
        .{ .offset = 9, .source = "const { [b]: a, b } = {} as any;" },
        .{ .offset = 9, .source = "const { [a]: a } = {} as any;" },
        .{ .source = "const { b, [b]: a } = {} as any;" },
        .{ .offset = 17, .source = "for (const { b = a, a } of [] as any) ;" },
        .{ .source = "for (const { a, b = a } of [] as any) ;" },
        .{
            .offset = 53,
            .source = "declare const D: any; class C { static w: any; @C.w [C.w] = " ++
                "1; }",
        },
        .{ .offset = 25, .source = "declare const D: any; @D(B) class C {} class B {}" },
        .{ .offset = 35, .source = "declare const D: any; class C { @D(B) m() {} } class B {}" },
        .{ .offset = 35, .source = "declare const D: any; class C { @D(b) m() {} } const b = 1;" },
        .{ .source = "declare function D(o: any): any; @D(() => C) class C {}" },
        .{ .offset = 48, .source = "async function f() {\n    for (await using of of of);\n}" },
        .{ .offset = 16, .source = "for (const x of x);" },
        .{ .offset = 15, .source = "for (let of of of);" },
    });
}

test "a catch variable is typed by any or unknown alone" {
    try expect_offsets(&.{
        .{ .offset = 17, .source = "try {} catch (e: | string) {}" },
        .{ .offset = 17, .source = "try {} catch (e: string & unknown) {}" },
        .{ .source = "try {} catch (e: | any) {}" },
        .{ .source = "try {} catch (e: unknown & unknown) {}" },
        .{ .source = "try {} catch (e: string | (string & (number | any))) {}" },
        .{ .source = "try {} catch (e: string | (unknown & (unknown | string))) {}" },
        .{ .source = "try {} catch (e: string | (unknown & unknown)) {}" },
    });
}

test "an import alias takes no name of a predefined type for a type" {
    try expect_offsets(&.{
        .{ .offset = 0, .source = "import b = b.X; type T = b;" },
        .{
            .offset = 62,
            .source = "namespace M { export import q = M; export class I {} } import string " ++
                "= M.q.q.q.I;",
        },
        .{ .source = "namespace M { export const a = 1; } import string = M.a;" },
        .{ .source = "namespace M { export const a = 1; } import string = M;" },
    });
}

test "an assignment reaches only a binding that can be written" {
    try expect_offsets(&.{
        .{
            .offset = 55,
            .source = "namespace N { export const a: any = 1; } namespace N { a = 2" ++
                "; }",
        },
        .{
            .offset = 55,
            .source = "namespace N { export const a: any = 1; } namespace N { a++; " ++
                "}",
        },
        .{
            .offset = 53,
            .source = "namespace N { export function f() {} } namespace N { f = 1 a" ++
                "s any; }",
        },
        .{ .offset = 33, .source = "declare global { const q: any; }\nq = 1; export {};" },
        .{
            .offset = 39,
            .source = "declare global { function q(): void; }\nq = 1 as any; export" ++
                " {};",
        },
        .{ .source = "namespace N { export let a: any = 1; } namespace N { a = 2; }" },
        .{ .source = "namespace N { const a: any = 1; } namespace N { a = 2; }" },
        .{
            .offset = 78,
            .source = "namespace A.B { export const a: any = 1; } namespace A { exp" ++
                "ort namespace B { a = 2; } }",
        },
        .{ .source = "const x: any = 1; { let x: any; x = 2; }" },
        .{ .source = "const x: any = 1; function f(x: any) { x = 2; }" },
        .{ .offset = 33, .source = "const x: any = 1; function f() { x = 2; }" },
        .{ .offset = 19, .source = "const x: any = 1; [x] = [2];" },
        .{ .offset = 21, .source = "const x: any = 1; ({ x } = { x: 2 });" },
        .{ .offset = 24, .source = "const x: any = 1; ({ y: x } = { y: 2 });" },
        .{ .offset = 24, .source = "const x: any = 1; ({ y: x = 3 } = { y: 2 });" },
        .{ .offset = 21, .source = "const x: any = 1; ({ x = 3 } = { x: 2 });" },
        .{ .offset = 22, .source = "const x: any = 1; [...x] = [2];" },
        .{ .offset = 19, .source = "const x: any = 1; [x = 1] = [2];" },
        .{ .offset = 30, .source = "for (const x of [1 as any]) { x = 2; }" },
        .{ .offset = 30, .source = "for (const x of [1 as any]) { x++; }" },
        .{ .source = "for (let x of [1 as any]) { x = 2; }" },
        .{ .offset = 23, .source = "const x: any = 1; for (x of [1]) {}" },
        .{ .offset = 23, .source = "const x: any = 1; for (x in {}) {}" },
        .{ .offset = 16, .source = "class C { m() { C = 1 as any; } }" },
        .{ .offset = 11, .source = "class C {} C = 1 as any;" },
        .{ .offset = 26, .source = "const D = class C { m() { C = 1 as any; } };" },
        .{ .offset = 25, .source = "const D = function f() { f = 1 as any; };" },
        .{ .offset = 16, .source = "function f() {} f = 1 as any;" },
        .{ .offset = 13, .source = "enum E { A } E = 1 as any;" },
        .{ .offset = 36, .source = "namespace N { export const x = 1; } N = 1 as any;" },
        .{ .offset = 25, .source = "import * as ns from \"m\"; ns = 1 as any;" },
        .{ .offset = 19, .source = "import a from \"m\"; a = 1 as any;" },
        .{ .offset = 23, .source = "import { a } from \"m\"; a++;" },
        .{ .source = "import { a } from \"m\"; { let a: any; a++; }" },
        .{ .source = "try {} catch (e) { e = 1; }" },
        .{ .source = "let x: any; x = 1; var y: any; y = 1;" },
        .{ .offset = 51, .source = "namespace N { export let x: any; } import a = N.x; a = 1;" },
        .{ .offset = 31, .source = "const { a, b: [c] }: any = {}; a = 1; c = 2;" },
        .{ .offset = 21, .source = "enum E { A = 1, B = (A = 2) }" },
        .{ .offset = 34, .source = "export {}; { using x: any = null; x = 1; }" },
        .{ .offset = 18, .source = "const x: any = 1; x &&= 2; x ||= 1; x ??= 3; x **= 2;" },
        .{ .source = "const x: any = 1; delete x.y; x.y = 1; x[0] = 1;" },
        .{
            .offset = 52,
            .source = "function f() {} namespace f { export const x = 1; } f = 1 as" ++
                " any;",
        },
        .{ .offset = 22, .source = "declare const x: any; x = 1;" },
        .{ .offset = 33, .source = "const x: any = 1; function f(y = x = 2) {}" },
        .{ .source = "const x: any = 1; function f() { var x: any; x = 2; }" },
        .{ .source = "const x: any = 1; if (1) { var x2: any; } x2 = 1;" },
        .{ .offset = 36, .source = "const a: any = 1; label: for (;;) { a = 2; break label; }" },
        .{ .source = "const x: any = 1; (x as any) = 2;" },
        .{ .source = "const x: any = 1; (<any>x) = 2;" },
        .{ .source = "const x: any = 1; (x as any)++;" },
        .{ .source = "const x: any = 1; ((x as any)!) = 2;" },
        .{ .source = "const x: any = 1; [(x as any)] = [2];" },
        .{ .source = "const x: any = 1; ({ a: (x as any) } = { a: 2 });" },
        .{ .source = "const x: any = 1; for ((x as any) of []) {}" },
        .{ .offset = 19, .source = "const x: any = 1; (x!) = 2;" },
        .{ .offset = 20, .source = "const x: any = 1; ((x)) = 2;" },
        .{ .offset = 18, .source = "const x: any = 1; x! = 2;" },
        .{ .source = "const x: any = 1; (x satisfies any) = 2;" },
        .{ .source = "class C {} (C as any) = 1;" },
        .{ .source = "function f() {} (f as any) = 1;" },
        .{ .source = "enum E {} (E as any) = 1;" },
        .{ .source = "import a from \"m\"; (a as any) = 1;" },
    });
}

test "an enum member hides a later binding of its name" {
    try expect_offsets(&.{
        .{ .source = "enum E { \"a\" = 1, b = a }\nconst a = \"x\";" },
        .{ .source = "enum E { 'a' = 1, b = a }\nconst a = \"x\";" },
        .{ .offset = 29, .source = "enum E { \"a\\\\u0062\" = 1, b = ab }\nconst ab = \"x\";" },
        .{ .source = "const enum E { \"a\" = 1, b = a }\nconst a = \"x\";" },
        .{ .source = "enum E { \"a\" = 1, b = a }\nlet a = \"x\";" },
        .{ .source = "enum E { \"a\" = 1, b = a }\nclass a {}" },
        .{ .source = "function f() { enum E { \"a\" = 1, b = a }\nconst a = \"x\"; }" },
        .{ .source = "enum E { a = 1 }\nenum E { b = a }\nconst a = \"x\";" },
        .{ .source = "enum E { a = 1, b = a }\nconst a = \"x\";" },
        .{ .offset = 13, .source = "enum E { b = a }\nconst a = 1;" },
        .{ .source = "enum E { [`a`] = 1, b = a }\nconst a = \"x\";" },
        .{ .offset = 30, .source = "enum F { a = 1 }\nenum E { b = a }\nconst a = 1;" },
        .{
            .source = "namespace N { export enum E { a = 1 } } namespace N { export" ++
                " enum E { b = a } }\nconst a = \"x\";",
        },
        .{
            .offset = 60,
            .source = "namespace N { enum E { a = 1 } } namespace N { enum E { b = " ++
                "a } }\nconst a = 1;",
        },
    });
}

test "a type only import that shares its name with a type is still type only" {
    try expect_offsets(&.{
        .{ .offset = 43, .source = "interface C {} import type { C } from \"x\"; C.m();" },
        .{ .offset = 43, .source = "import type { C } from \"x\"; interface C {} C.m();" },
        .{ .offset = 39, .source = "interface C {} import type C from \"x\"; C;" },
        .{ .offset = 43, .source = "interface C {} import { type C } from \"x\"; C.m();" },
        .{ .offset = 46, .source = "namespace C {} import type * as C from \"x\"; f(C);" },
        .{ .offset = 42, .source = "type C = 1; import type C = require(\"x\"); C.m();" },
        .{ .offset = 54, .source = "interface C {} import type { C } from \"x\"; import B = C.x;" },
        .{ .offset = 54, .source = "import type { C } from \"x\"; interface C {} import B = C.x;" },
        .{ .offset = 51, .source = "type C = 1; import { type C } from \"x\"; import B = C;" },
        .{ .offset = 52, .source = "enum C { x } import type { C } from \"x\"; import B = C.x;" },
        .{ .source = "interface C {} import { C } from \"x\"; C.m();" },
        .{ .source = "interface C {} import C from \"x\"; C.m();" },
        .{ .source = "interface C {} import * as C from \"x\"; C.m();" },
        .{ .source = "namespace C {} import C = A.B; C.m();" },
        .{ .source = "type C = 1; import { C } from \"x\"; C;" },
        .{ .source = "interface C {} import type { C } from \"x\"; let a: C;" },
        .{ .source = "interface C {} import { C } from \"x\"; import B = C.x;" },
    });
}

test "a type only import and a const enum are read only where their value exists" {
    try expect_offsets(&.{
        .{ .offset = 32, .source = "import type { A } from \"m\"; new A();" },
        .{ .offset = 28, .source = "import { type A } from \"m\"; A;" },
        .{ .offset = 30, .source = "import type * as ns from \"m\"; ns.x;" },
        .{ .offset = 44, .source = "import type { A } from \"m\"; class C extends A {}" },
        .{ .source = "import type { A } from \"m\"; let x: typeof A; export { A };" },
        .{ .source = "import type { A } from \"m\"; export type { A };" },
        .{ .source = "import type { A } from \"m\"; export default A;" },
        .{ .source = "import type { A } from \"m\"; export = A;" },
        .{ .offset = 39, .source = "import type { A } from \"m\"; import B = A.x;" },
        .{ .offset = 39, .source = "import { type A } from \"m\"; import B = A;" },
        .{ .source = "import type { A } from \"m\";\ndeclare class C extends A {}" },
        .{
            .ambient = true,
            .source = "import type { A } from \"m\";\nexport declare class C extend" ++
                "s A {}",
        },
        .{
            .source = "import type { A } from \"m\";\ndeclare namespace N { class C" ++
                " extends A {} }",
        },
        .{ .source = "import type { A } from \"m\";\ndeclare class C { [A.k]: 1; }" },
        .{ .source = "import type { A } from \"m\";\nabstract class C { abstract [A.k]: 1; }" },
        .{
            .offset = 48,
            .source = "import type { A } from \"m\";\nabstract class C { [A.k] = 1;" ++
                " }",
        },
        .{ .source = "import type { A } from \"m\";\ninterface C { [A.k]: 1; }" },
        .{ .source = "import type { A } from \"m\";\ntype C = { [A.k]: 1; [A]: 2 };" },
        .{ .offset = 43, .source = "import type { A } from \"m\";\nfunction g(a = A) {}" },
        .{ .offset = 48, .source = "import type { A } from \"m\";\nconst g = (a: any = A) => a;" },
        .{ .offset = 47, .source = "import type { A } from \"m\";\nfunction g({ a } = A) {}" },
        .{
            .source = "import type { A } from \"m\";\nclass C implements A {} inter" ++
                "face D extends A {}",
        },
        .{
            .source = "import type { A } from \"m\";\nclass C implements A.b {} int" ++
                "erface D extends A.b {}",
        },
        .{ .offset = 30, .source = "import type A = require(\"m\"); A.x;" },
        .{ .source = "import type A = require(\"m\"); let x: A.x;" },
        .{ .source = "import type { A } from \"m\"; { let A: any; A; }" },
        .{ .offset = 31, .source = "import type { A } from \"m\"; ({ A });" },
        .{ .source = "import type { A } from \"m\"; ({ A: 1 }).A;" },
        .{ .offset = 29, .source = "import type { A } from \"m\"; @A class C {}" },
        .{ .offset = 28, .source = "import type { A } from \"m\"; A = 1;" },
        .{ .offset = 37, .source = "import type { A } from \"m\"; const { [A]: x } = {} as any;" },
        .{ .offset = 39, .source = "import { type default as A } from \"m\"; A;" },
        .{ .source = "import type from \"m\"; type;" },
        .{ .source = "import { type } from \"m\"; type;" },
        .{ .source = "import { type as A } from \"m\"; A;" },
        .{ .offset = 34, .source = "import { type as as A } from \"m\"; A;" },
        .{ .offset = 28, .source = "import type { A } from \"m\"; A satisfies any;" },
        .{ .offset = 27, .source = "const enum E { A } let x = E;" },
        .{ .offset = 21, .source = "const enum E { A } E[0];" },
        .{ .offset = 43, .source = "const enum E { A } declare const k: any; E[k];" },
        .{ .source = "const enum E { A } E.A; E[\"A\"]; let x: typeof E;" },
        .{ .source = "const enum E { A } export = E;" },
        .{ .source = "const enum E { A } export default E;" },
        .{ .source = "const enum E { A } export { E };" },
        .{ .source = "const enum E { A } E[`A`];" },
        .{ .offset = 20, .source = "const enum E { A } (E).A;" },
        .{ .source = "const enum E { A } (E.A);" },
        .{ .offset = 19, .source = "const enum E { A } E!.A;" },
        .{ .source = "const enum E { A } E?.A;" },
        .{ .offset = 21, .source = "const enum E { A } f(E); function f(x: any) {}" },
        .{ .offset = 22, .source = "const enum E { A } ({ E });" },
        .{ .source = "const enum E { A } import X = E; X.A;" },
        .{ .offset = 41, .source = "const enum E { A } import X = E; let y = X;" },
        .{ .offset = 50, .source = "namespace N { export const enum E { A } }\nlet x = N.E;" },
        .{ .offset = 46, .source = "namespace N { export const enum E { A } }\nN.E[0];" },
        .{
            .offset = 66,
            .source = "namespace N { export const enum E { A } }\nimport X = N.E;" ++
                "\nlet x = X;",
        },
        .{ .source = "namespace N { export const enum E { A } }\nN.E.A; N.E[\"A\"];" },
        .{ .source = "namespace N { const enum E { A } }\nlet x = (N as any).E;" },
        .{ .offset = 52, .source = "namespace N.M { export const enum E { A } }\nlet x = N.M.E;" },
        .{
            .offset = 64,
            .source = "namespace N { export const enum E { A } }\nimport X = N;" ++
                "\nlet x = X.E;",
        },
        .{ .source = "namespace N { export const enum E { A } }\nlet N2: any = N;" },
        .{ .source = "const enum E { A } function f(E: any) { return E; }" },
        .{ .offset = 35, .source = "declare const enum E { A } let x = E;" },
        .{ .offset = 19, .source = "const enum E { A } E = 1 as any;" },
        .{ .offset = 19, .source = "const enum E { A } E;" },
        .{ .offset = 26, .source = "const enum E { A } typeof E;" },
        .{
            .offset = 64,
            .source = "const enum E { A } namespace M { export import F = E; } let " ++
                "x = M.F;",
        },
        .{ .source = "enum E { A } let x = E; E[0];" },
    });
}

test "an abstract class is neither built nor read through its abstract members" {
    try expect_offsets(&.{
        .{ .offset = 20, .source = "abstract class C {} new C();" },
        .{ .source = "abstract class C {} new (C as any)();" },
        .{ .offset = 20, .source = "abstract class C {} new (C)();" },
        .{ .offset = 20, .source = "abstract class C {} new C;" },
        .{ .offset = 20, .source = "abstract class C {} new C!();" },
        .{ .source = "abstract class C {} class D extends C {} new D();" },
        .{ .offset = 43, .source = "namespace N { export abstract class C {} } new N.C();" },
        .{ .offset = 43, .source = "namespace N { export abstract class C {} } new (N.C)();" },
        .{
            .offset = 59,
            .source = "namespace N { export abstract class C {} } import D = N.C; n" ++
                "ew D();",
        },
        .{ .offset = 41, .source = "namespace N { export abstract class C {} new C(); }" },
        .{ .offset = 39, .source = "abstract class C { static m() { return new C(); } }" },
        .{ .source = "abstract class C {} function f(C: any) { new C(); }" },
        .{ .offset = 23, .source = "abstract class C<T> {} new C<number>();" },
        .{ .offset = 28, .source = "declare abstract class C {} new C();" },
        .{ .offset = 41, .source = "abstract class C {} interface C { a: 1 } new C();" },
        .{
            .offset = 60,
            .source = "abstract class C { abstract x: number; constructor() { this." ++
                "x; } }",
        },
        .{ .offset = 48, .source = "abstract class C { abstract x: number; y = this.x; }" },
        .{
            .offset = 63,
            .source = "abstract class C { abstract x: number; constructor() { const" ++
                " { x } = this; } }",
        },
        .{
            .offset = 63,
            .source = "abstract class C { abstract x: number; constructor() { const" ++
                " { x: y } = this; } }",
        },
        .{
            .offset = 65,
            .source = "abstract class C { abstract x: number; constructor() { let y" ++
                "; ({ x: y } = this); } }",
        },
        .{
            .offset = 63,
            .source = "abstract class C { abstract x: number; constructor() { const" ++
                " { \"x\": y } = this; } }",
        },
        .{ .source = "abstract class C { abstract x: number; m() { this.x; } }" },
        .{ .source = "abstract class C { abstract x: number; constructor() { () => this.x; } }" },
        .{
            .source = "abstract class C { abstract x: number; constructor() { (() =" ++
                "> this.x)(); } }",
        },
        .{ .source = "abstract class C { abstract x: number; y = () => this.x; }" },
        .{
            .offset = 60,
            .source = "abstract class C { abstract x: number; constructor() { this." ++
                "x = 1; } }",
        },
        .{
            .offset = 60,
            .source = "abstract class C { abstract x: number; constructor(a = this." ++
                "x) {} }",
        },
        .{ .source = "abstract class C { abstract x(): number; constructor() { this.x(); } }" },
        .{
            .offset = 66,
            .source = "abstract class C { abstract get x(): number; constructor() {" ++
                " this.x; } }",
        },
        .{ .offset = 54, .source = "abstract class C { abstract get x(): number; y = this.x; }" },
        .{ .source = "abstract class C { abstract x: number; constructor() { this[\"x\"]; } }" },
        .{
            .source = "abstract class C { abstract x: number; constructor() { funct" ++
                "ion f(this: C) { this.x; } } }",
        },
        .{
            .offset = 63,
            .source = "abstract class C { abstract x: number; constructor() { const" ++
                " { x } = this, { a } = 1 as any; } }",
        },
        .{
            .offset = 57,
            .source = "abstract class C { abstract x: number; accessor y = this.x; " ++
                "}",
        },
        .{
            .offset = 70,
            .source = "abstract class C { abstract x: number; constructor(o: any) {" ++
                " ({ [this.x]: 1 }); } }",
        },
        .{
            .source = "abstract class C { abstract x: number; constructor() { class" ++
                " D { x = 1; y = this.x; } } }",
        },
        .{
            .offset = 61,
            .source = "abstract class C { abstract x: number; constructor() { this?" ++
                ".x; } }",
        },
        .{ .source = "abstract class C { abstract x: number; constructor() { (this).x; } }" },
        .{ .source = "abstract class C { abstract x: number; constructor() { this!.x; } }" },
    });
}

test "a parameter default reads only what is bound before it" {
    try expect_offsets(&.{
        .{ .offset = 15, .source = "function f(x = x) {}" },
        .{ .offset = 15, .source = "function f(x = y, y = 1) {}" },
        .{ .offset = 15, .source = "const f = (a = b, b = 1) => 0;" },
        .{ .source = "function f(x = () => x) {}" },
        .{ .source = "function f(x: any = { m() { return x; } }) {}" },
        .{ .source = "function f(x: any = { get g() { return y; } }, y = 1) {}" },
        .{ .source = "function f(x: any = { set g(v) { y; } }, y = 1) {}" },
        .{ .source = "function f(x: any = { async m() { return x; } }) {}" },
        .{ .source = "function f(x: any = { *m() { yield x; } }) {}" },
        .{ .source = "class C { constructor(public x: any = x) {} }" },
        .{ .offset = 38, .source = "class C { constructor(public x: any = y, y = 1) {} }" },
        .{ .source = "class C { constructor(readonly x: any = x) {} }" },
        .{ .offset = 31, .source = "class C { constructor(x: any = x) {} }" },
        .{ .offset = 21, .source = "class C { m(x: any = x) {} }" },
        .{ .offset = 23, .source = "const o = { m(x: any = x) {} };" },
        .{ .offset = 27, .source = "function f(x: any = (() => x)()) {}" },
        .{ .offset = 39, .source = "function f(x: any = class { static p = x; }) {}" },
        .{ .source = "function f(x: any = class { p = x; }) {}" },
        .{ .offset = 29, .source = "function f(x: any = class { [x] = 1; }) {}" },
        .{ .offset = 29, .source = "function f(x: any = class { [x]() {} }) {}" },
        .{ .offset = 37, .source = "function f(x: any = class { static { x; } }) {}" },
        .{ .offset = 41, .source = "function f(x: any = function () { return y; }(), y = 1) {}" },
        .{ .offset = 42, .source = "function f(x: any = (function () { return y; })(), y = 1) {}" },
        .{ .source = "function f(x: any = (async () => x)()) {}" },
        .{ .source = "function f(x: any = (function* () { yield x; })()) {}" },
        .{ .offset = 17, .source = "function f({ a = a }: any) {}" },
        .{ .source = "function f({ a, b = a }: any) {}" },
        .{ .offset = 17, .source = "function f({ b = a, a }: any) {}" },
        .{ .offset = 17, .source = "function f({ a = b }: any, b = 1) {}" },
        .{ .offset = 22, .source = "function f({ a: { c = b } }: any, b = 1) {}" },
        .{ .offset = 19, .source = "function f({ a } = a) {}" },
        .{ .offset = 17, .source = "function f([a] = a) {}" },
        .{ .offset = 16, .source = "function f([a = b, b]: any) {}" },
        .{ .offset = 14, .source = "function f({ [x]: a }: any, x = 1) {}" },
        .{ .source = "function f(x: any, { [x]: a }: any) {}" },
        .{ .offset = 22, .source = "function f(x = typeof x) {}" },
        .{ .source = "function f(x: any = <typeof x>1) {}" },
        .{ .source = "function f(x: any = 1 as typeof x) {}" },
        .{ .source = "function f(x: any = y) {} let y = 1;" },
        .{ .source = "function f(x: any = y) { var y = 1; }" },
        .{ .source = "function f(x: any = y) { let y = 1; }" },
        .{ .source = "function f(x: any = y) { class y {} }" },
        .{ .source = "var y = 1; function f(x = y) { var y = 2; }" },
        .{
            .offset = 17,
            .source = "declare function f(x: any): void; function f(x: any = 1, y =" ++
                " x) {}",
        },
        .{ .offset = 22, .source = "function f(x: any = { x }) {}" },
        .{ .source = "function f(x: any = { x: 1 }) {}" },
        .{ .offset = 21, .source = "function f(x: any = [x]) {}" },
        .{ .offset = 23, .source = "function f(x: any = `${x}`) {}" },
        .{ .offset = 20, .source = "function f(x: any = x.y) {}" },
        .{ .source = "function f(x: any = y => x) {}" },
        .{ .offset = 21, .source = "function f(x: any = (x = 1)) {}" },
        .{ .offset = 40, .source = "function f(...x: any) {} function g(a = b, ...b: any) {}" },
        .{ .source = "function f(x: any, y = x, z = y) {}" },
        .{ .offset = 24, .source = "function f(a?: any, b = c, c?: any) {}" },
    });
}

test "a class field is read only after its own initializer" {
    try expect_offsets(&.{
        .{ .offset = 19, .source = "class C { a = this.b; b = 1; }" },
        .{ .offset = 19, .source = "class C { a = this.b; b!: number; }" },
        .{ .offset = 19, .source = "class C { a = this.b; b: number; }" },
        .{ .offset = 19, .source = "class C { a = this.#b; #b = 1; }" },
        .{ .offset = 23, .source = "class C { static x = C.y; static y = 1; }" },
        .{ .source = "class C { a = this.b; b?: number; }" },
        .{ .source = "class C { a = this.b; b? = 1; }" },
        .{ .source = "class C { static a = C.b; static b?: number; }" },
        .{ .offset = 20, .source = "class C { a = this?.b; b = 1; }" },
        .{ .offset = 24, .source = "class C { static x = C?.y; static y = 1; }" },
        .{ .offset = 20, .source = "class C { a = this!.b; b = 1; }" },
        .{ .offset = 21, .source = "class C { a = (this).b; b = 1; }" },
        .{ .source = "class C { a = () => this.b; b = 1; }" },
        .{ .source = "class C { a = (() => this.b)(); b = 1; }" },
        .{ .source = "class C { a = this.m(); m() { return 1; } }" },
        .{ .source = "class C { a = this[\"b\"]; b = 1; }" },
        .{ .source = "class C { a = () => this.b; constructor(public b = 1) {} }" },
        .{ .offset = 26, .source = "class C { static x = this.y; static y = 1; }" },
        .{ .offset = 21, .source = "class C { static { C.y; } static y = 1; }" },
        .{ .offset = 24, .source = "class C { static { this.y; } static y = 1; }" },
        .{ .offset = 19, .source = "class C { a = this.a; }" },
        .{ .offset = 24, .source = "class C { a: any = this.a; }" },
        .{ .offset = 24, .source = "class C { a: any = this.a = 1; }" },
        .{ .offset = 19, .source = "class C { a = this.b = 1; b = 1; }" },
        .{ .offset = 19, .source = "class C { a = this.b.c; b = { c: 1 }; }" },
        .{ .source = "class C { a = this.b; get b() { return 1; } }" },
        .{ .offset = 19, .source = "class C { a = this.b; accessor b = 1; }" },
        .{ .offset = 19, .source = "class C { a = this.b; static b = 1; b = 2; }" },
        .{ .offset = 24, .source = "class C { a = { x: this.b }; b = 1; }" },
        .{ .offset = 31, .source = "class C { a = class { c = this.b; b = 1; }; }" },
        .{ .source = "class C { a = class { c = (null as any).b; }; b = 1; }" },
        .{ .offset = 19, .source = "class C { a = this.b; declare b: number; }" },
        .{ .source = "declare class C { a: 1; b: 2; }" },
        .{ .offset = 19, .source = "class C { a = this.b; b; }" },
        .{ .offset = 19, .source = "class C { a = this.b; \"b\" = 1; }" },
        .{ .offset = 19, .source = "class C { a = this.b; [\"b\"] = 1; }" },
        .{ .offset = 28, .source = "abstract class C { a = this.b; abstract b: number; }" },
        .{ .offset = 23, .source = "class C { static a = C.#b; static #b = 1; }" },
        .{ .offset = 33, .source = "const D = class C { static a = C.b; static b = 1; };" },
        .{
            .offset = 21,
            .source = "class C { static a = D.b; static b = 1; } class D { static b" ++
                " = 1; }",
        },
        .{ .source = "class C { static a = function () { return C.b; }(); static b = 1; }" },
        .{ .offset = 26, .source = "class C { a = typeof this.b; b = 1; }" },
        .{ .source = "class C { a: typeof this.b = 1; b = 1; }" },
        .{ .offset = 20, .source = "class C { a = this!.b!; b = 1; }" },
        .{ .offset = 11, .source = "class C { [C.b] = 1; static b = \"x\" as const; }" },
    });
}

test "type parameters, variance, and defaults follow the resolved names" {
    try expect_offsets(&.{
        .{ .offset = 23, .source = "class C<T> { static x: T; }" },
        .{ .offset = 25, .source = "class C<T> { static m(x: T) {} }" },
        .{ .offset = 28, .source = "class C<T> { static x = (y: T) => y; }" },
        .{ .offset = 33, .source = "class C<T> { static [x: string]: T; }" },
        .{ .source = "class C<T> { static m<T>(x: T) {} }" },
        .{ .offset = 29, .source = "class C<T> { static { let x: T; } }" },
        .{ .offset = 29, .source = "class C<T> { static get x(): T { return 1 as any; } }" },
        .{ .offset = 28, .source = "class C<T> { static x: { a: T }; }" },
        .{ .offset = 37, .source = "class C<T> { static x = class D { y: T; }; }" },
        .{ .source = "class C<T> extends D<T> {} declare class D<T> {}" },
        .{ .offset = 21, .source = "class C<T> extends f<T>() {} declare function f<T>(): any;" },
        .{ .offset = 13, .source = "class C<T> { [f<T>()] = 1; } declare function f<T>(): any;" },
        .{ .offset = 16, .source = "class C<T> { [f<T>()]() {} } declare function f<T>(): any;" },
        .{ .offset = 35, .source = "type T = 1; class C<T> { static x: T; }" },
        .{ .offset = 15, .source = "function f<T = U, U = 1>() {}" },
        .{ .offset = 11, .source = "type F<T = T> = T;" },
        .{ .offset = 16, .source = "interface I<T = T> {}" },
        .{ .source = "type F<T, U = T> = T;" },
        .{ .offset = 16, .source = "type F<T = { a: U }, U = 1> = T;" },
        .{ .source = "type F<T extends U, U = 1> = T;" },
        .{ .offset = 23, .source = "type U = 1; type F<T = U, U = 1> = T;" },
        .{ .offset = 12, .source = "class C<T = U, U = 1> {}" },
        .{ .source = "type F<T = <U>(x: U) => U, U = 1> = T;" },
        .{ .offset = 15, .source = "type F<T = (x: U) => 1, U = 1> = T;" },
        .{ .offset = 7, .source = "type T<in U> = U;" },
        .{ .offset = 7, .source = "type T<in out U> = U | 1;" },
        .{ .offset = 7, .source = "type T<out U> = [U];" },
        .{ .source = "type T<out U> = { a: U };" },
        .{ .source = "type T<in U> = (x: U) => void;" },
        .{ .source = "type T<out U> = new () => U;" },
        .{ .source = "type T<out U> = { [K in keyof U]: U[K] };" },
        .{ .source = "type B<U> = { a: U }; type A<out U> = B<U>;" },
        .{ .source = "type A<out U> = { a: U } extends infer X ? X : never;" },
        .{ .offset = 7, .source = "type A<out U> = U extends 1 ? 1 : 2;" },
        .{ .offset = 7, .source = "type A<out U> = { a: U } & { b: 1 };" },
        .{ .offset = 7, .source = "type A<out U> = { a: U } | { b: 1 };" },
        .{ .source = "type A<out U> = ({ a: U });" },
        .{ .offset = 7, .source = "type A<out U> = keyof U;" },
        .{ .offset = 7, .source = "type A<out U> = U[\"x\"];" },
        .{ .offset = 7, .source = "type A<out U> = string;" },
        .{ .offset = 7, .source = "type A<out U> = 1;" },
        .{ .offset = 7, .source = "type A<out U> = \"a\";" },
        .{ .offset = 7, .source = "type A<out U> = `a${U & string}`;" },
        .{ .offset = 7, .source = "type A<out U> = Array<U>;" },
        .{ .offset = 7, .source = "type A<out U> = Promise<U>;" },
        .{ .source = "type A<out U> = typeof x; declare const x: { a: 1 };" },
        .{ .source = "type A<out U> = typeof f; declare function f(): void;" },
        .{ .source = "type A<out U> = typeof C; class C {}" },
        .{ .offset = 7, .source = "type A<out U> = any;" },
        .{ .offset = 7, .source = "type A<out U> = never;" },
        .{ .offset = 7, .source = "type A<out U> = object;" },
        .{ .source = "type A<out U> = { a: { b: U } }[\"a\"];" },
        .{ .offset = 7, .source = "type A<out U> = U extends 1 ? { a: U } : { b: U };" },
        .{ .source = "type A<out U> = 1 extends 1 ? { a: U } : { b: U };" },
        .{ .source = "type A<out U> = [{ a: U }][0];" },
        .{ .offset = 7, .source = "type A<out U> = unique symbol;" },
        .{ .source = "type Foo<X> = { x: (v: X) => void }; type T<in U> = Foo<U>;" },
        .{ .source = "type Fn<X> = (x: X) => void; type T<in U> = Fn<U>;" },
        .{ .source = "type Foo<X> = { x: X }; type T<out U> = (Foo<U>);" },
        .{ .source = "namespace N { export type Foo<X> = { x: X }; } type T<out U> = N.Foo<U>;" },
        .{ .offset = 31, .source = "interface I<X> { x: X } type T<out U> = I<U>;" },
        .{ .offset = 28, .source = "class K<X> { x!: X } type T<out U> = K<U>;" },
        .{ .source = "type C<X> = X; type T<out U> = C<{ a: U }>;" },
        .{ .offset = 22, .source = "type C<X> = X; type T<out U> = C<U>;" },
        .{ .offset = 33, .source = "type C<X> = X & { a: 1 }; type T<out U> = C<U>;" },
        .{ .source = "type D<X> = { a: X }; type C<X> = D<X>; type T<out U> = C<U>;" },
        .{ .offset = 20, .source = "enum E { A } type T<out U> = E;" },
        .{ .offset = 23, .source = "enum E { A, B } type T<out U> = E;" },
        .{ .offset = 19, .source = "type D = 1; type T<out U> = D;" },
        .{ .source = "type Id<X> = X; type T<out U> = Id<Id<{ a: U }>>;" },
        .{
            .source = "import I = N.Foo; namespace N { export type Foo<X> = { x: X " ++
                "}; } type T<out U> = I<U>;",
        },
        .{
            .offset = 7,
            .source = "type T<out U> = Map<U, U>; type S<out U> = Uppercase<U & str" ++
                "ing>;",
        },
        .{ .offset = 7, .source = "type T<out U> = Function; type S<out U> = Record<string, U>;" },
        .{ .source = "function f() { type T<out U> = L<U>; type L<X> = { x: X }; }" },
        .{ .source = "type B<T> = { x: T }; type A<out T> = B<T>;" },
        .{ .source = "type F<T> = () => T; type A<out T> = F<T>;" },
        .{ .source = "type M<T> = { [K in \"a\"]: T }; type A<out T> = M<T>;" },
        .{ .source = "namespace N { export type B<T> = { x: T }; } type A<out T> = N.B<T>;" },
        .{ .source = "declare const f: () => void; type A<out T> = typeof f;" },
        .{ .offset = 31, .source = "interface I<T> { x: T } type A<out T> = I<T>;" },
        .{ .offset = 28, .source = "class K<T> { x: T; } type A<out T> = K<T>;" },
        .{ .offset = 7, .source = "type A<out T> = T extends 1 ? { x: T } : 2;" },
        .{ .offset = 7, .source = "type A<out T> = T;" },
        .{ .offset = 7, .source = "type A<out T> = string;" },
        .{ .offset = 7, .source = "type A<out T> = { x: T } & { y: 1 };" },
        .{ .source = "type B<T> = T; type A<out T> = B<{ x: T }>;" },
        .{ .offset = 33, .source = "type B<T> = { x: T } | 1; type A<out T> = B<T>;" },
        .{ .source = "type A<out T> = (B<T>); type B<T> = { x: T };" },
        .{ .offset = 39, .source = "class C<T> { static m() { class D { x: T; } } }" },
        .{ .source = "class C<T> { static m() { type T = number; let x: T; } }" },
        .{ .source = "class C<T> { static x: typeof T; }" },
        .{ .offset = 32, .source = "class C<T> { @d static x: Array<T>; } declare const d: any;" },
        .{ .source = "class C<T> { @(d<T>) x = 1; } declare function d<T>(...a: any[]): any;" },
        .{ .offset = 47, .source = "class C<T> { static async *m(): AsyncGenerator<T> {} }" },
        .{ .offset = 27, .source = "class C<T> { static m(): C<T>; static m(): any {} }" },
        .{ .offset = 31, .source = "const x = class<T> { static y: T; };" },
        .{ .source = "type F<A, B = A, C = B> = 1;" },
        .{ .offset = 14, .source = "type F<A, B = C, C = B> = 1;" },
        .{ .offset = 11, .source = "type F<A = A[]> = 1;" },
        .{ .offset = 16, .source = "type F<A = { x: A }> = 1;" },
        .{
            .offset = 29,
            .source = "type F<A = typeof x, B = (x: B) => 1> = 1; declare const x: " ++
                "1;",
        },
        .{ .source = "type F<A extends A[] = never> = 1;" },
        .{ .source = "type F<A = (<A>(x: A) => A)> = 1;" },
        .{ .source = "type F<A = { [A in \"x\"]: A }> = 1;" },
        .{ .source = "type F<A = 1 extends infer A ? A : 1> = 1;" },
        .{ .source = "function f<A = B>() { type B = 1; } type B = 2;" },
        .{ .source = "class C<A = C<1>> {}" },
        .{ .source = "type A<out U> = B<{ a: U }>; type B<X> = X;" },
        .{ .offset = 7, .source = "type A<out U> = B<C<U>>; type B<X> = X; type C<X> = X;" },
        .{ .source = "type A<out U> = B<C<U>>; type B<X> = X; type C<X> = { a: X };" },
        .{ .source = "type A<out U> = B<{ a: U }>; type B<X> = C<X>; type C<X> = X;" },
        .{ .source = "type A<out U> = B<U>; type B<X, Y = { a: X }> = Y;" },
        .{ .offset = 5, .source = "type A<out U> = A2<U>; type A2<U> = A<U>;" },
        .{
            .offset = 7,
            .source = "type A<out U> = N.I<U>; namespace N { export interface I<X> " ++
                "{ a: X } }",
        },
        .{ .offset = 7, .source = "type A<out U> = Function;" },
        .{ .offset = 7, .source = "type A<out U> = Date;" },
        .{ .offset = 7, .source = "type A<out U> = U[\"a\"][\"b\"];" },
        .{ .offset = 7, .source = "type A<out U> = (U)[\"a\"];" },
    });
}

test "circular aliases, constraints, bases, and annotations are refused" {
    try expect_offsets(&.{
        .{ .offset = 5, .source = "type T = T;" },
        .{ .offset = 5, .source = "type T = T | 1;" },
        .{ .offset = 5, .source = "type A = B; type B = A;" },
        .{ .offset = 5, .source = "type A = B; type B = A; type C = A;" },
        .{ .offset = 21, .source = "function f<T extends T>() {}" },
        .{ .offset = 21, .source = "function f<T extends U, U extends T>() {}" },
        .{ .offset = 34, .source = "function f<T extends U, U extends V, V extends U>() {}" },
        .{ .source = "function f<T extends T[]>() {}" },
        .{ .source = "function f<T extends { a: T }>() {}" },
        .{ .offset = 21, .source = "function f<T extends T | 1>() {}" },
        .{ .offset = 21, .source = "function f<T extends T & 1>() {}" },
        .{ .source = "function f<T extends keyof T>() {}" },
        .{ .offset = 21, .source = "function f<T extends T[\"a\"]>() {}" },
        .{ .offset = 21, .source = "function f<T extends (T)>() {}" },
        .{ .source = "function f<T extends Array<T>>() {}" },
        .{ .offset = 21, .source = "function f<T extends T extends 1 ? 1 : 2>() {}" },
        .{
            .offset = 22,
            .source = "interface I<T extends T> {} class C<T extends T> {} type A<T" ++
                " extends T> = 1;",
        },
        .{ .offset = 35, .source = "type A = 1 extends infer T extends T ? 1 : 2;" },
        .{ .offset = 17, .source = "type M = { [K in K]: 1 };" },
        .{ .source = "type M = { [K in keyof K]: 1 };" },
        .{ .offset = 4, .source = "let x: typeof x;" },
        .{ .source = "let x: { a: typeof x };" },
        .{ .offset = 4, .source = "let x: typeof x | 1;" },
        .{ .offset = 4, .source = "let x: [typeof x];" },
        .{ .source = "let x: () => typeof x;" },
        .{ .offset = 4, .source = "let x: typeof x.a;" },
        .{ .offset = 4, .source = "let x: typeof y; let y: typeof x;" },
        .{ .offset = 4, .source = "let x: keyof typeof x;" },
        .{ .offset = 4, .source = "let x: Array<typeof x>;" },
        .{ .offset = 4, .source = "let x: A<typeof x>; type A<X> = { a: X };" },
        .{ .offset = 4, .source = "let x: A<typeof x>; type A<X> = X;" },
        .{ .offset = 4, .source = "let x: (typeof x)[\"a\"];" },
        .{ .offset = 4, .source = "let x: (typeof x) extends 1 ? 1 : 2;" },
        .{ .offset = 4, .source = "let x: 1 extends 1 ? typeof x : 2;" },
        .{ .offset = 4, .source = "let x: `${typeof x}`;" },
        .{ .source = "let x: import(\"m\").A<typeof x>;" },
        .{ .offset = 6, .source = "const x: typeof x = 1; var y: typeof y;" },
        .{ .offset = 11, .source = "function f(a: typeof a) {}" },
        .{ .offset = 11, .source = "function f(a: typeof b, b: typeof a) {}" },
        .{ .offset = 11, .source = "function f(a: typeof a = 1) {}" },
        .{ .offset = 11, .source = "function f(...a: typeof a) {}" },
        .{ .offset = 11, .source = "function f(a?: typeof a) {}" },
        .{ .offset = 12, .source = "class C { m(a: typeof a) {} }" },
        .{
            .offset = 22,
            .source = "class C { constructor(a: typeof a) {} set x(v: typeof v) {} " ++
                "}",
        },
        .{ .offset = 10, .source = "type F = (a: typeof a) => void;" },
        .{ .offset = 19, .source = "declare function f(a: typeof a): void;" },
        .{ .offset = 11, .source = "const f = (a: typeof a) => 1;" },
        .{ .source = "const f = (a: { b: typeof a }) => 1;" },
        .{
            .offset = 16,
            .source = "interface I { m(a: typeof a): void; (a: typeof a): void; new" ++
                " (a: typeof a): void }",
        },
        .{ .source = "type T = T[];" },
        .{ .source = "type T = { a: T };" },
        .{ .offset = 5, .source = "type T = { a: T }[\"a\"];" },
        .{ .source = "type T = { a: { b: T } }[\"a\"];" },
        .{ .source = "type T = [T];" },
        .{ .offset = 5, .source = "type T = [T][0];" },
        .{ .offset = 5, .source = "type T = T[0];" },
        .{ .offset = 5, .source = "type T = T[\"a\"];" },
        .{ .offset = 5, .source = "type T = 1[T];" },
        .{ .offset = 5, .source = "type T = (T);" },
        .{ .offset = 5, .source = "type T = keyof T;" },
        .{ .source = "type T = keyof { a: T };" },
        .{ .offset = 5, .source = "type T = `${T}`;" },
        .{ .source = "type T = readonly T[];" },
        .{ .source = "type T = () => T;" },
        .{ .offset = 5, .source = "type T<X> = T<X>;" },
        .{ .offset = 5, .source = "type T<X> = T<X> | 1;" },
        .{ .offset = 5, .source = "type T = T extends 1 ? 1 : 2;" },
        .{ .offset = 5, .source = "type T = 1 extends T ? 1 : 2;" },
        .{ .offset = 5, .source = "type T = 1 extends 1 ? T : 2;" },
        .{ .source = "type T<X> = X extends 1 ? T<X> : 2;" },
        .{ .offset = 5, .source = "type T<X> = T<X> extends 1 ? 1 : 2;" },
        .{ .offset = 5, .source = "type T<X> = X extends T<X> ? 1 : 2;" },
        .{ .offset = 5, .source = "type A = Id<A>; type Id<X> = X;" },
        .{ .offset = 5, .source = "type A = Id<A>; type Id<X> = { a: X };" },
        .{ .offset = 5, .source = "type A = Id<A>; type Id<X> = X[];" },
        .{ .offset = 5, .source = "type A = Id<A>; type Id<X> = 1;" },
        .{ .source = "type A = I<A>; interface I<X> { a: X }" },
        .{ .offset = 5, .source = "type A = Partial<A>;" },
        .{ .offset = 5, .source = "type A = Record<string, A>;" },
        .{ .offset = 5, .source = "type A = Record<A & string, 1>;" },
        .{ .offset = 5, .source = "type A = A & { a: 1 };" },
        .{ .source = "type T = import(\"m\").X<T>;" },
        .{ .offset = 26, .source = "namespace N { export type T = N.T; }" },
        .{ .offset = 26, .source = "namespace N { export type T = T; }" },
        .{
            .offset = 26,
            .source = "namespace N { export type A = M.B; } namespace M { export ty" ++
                "pe B = N.A; }",
        },
        .{ .offset = 5, .source = "type T = typeof x;\ndeclare let x: T;" },
        .{ .offset = 5, .source = "type T = typeof x | 1;\ndeclare let x: T;" },
        .{ .source = "type T = { a: typeof x };\ndeclare let x: T;" },
        .{ .offset = 5, .source = "type T = typeof x.a;\ndeclare let x: T;" },
        .{ .source = "type T = typeof f; declare function f(a: T): T;" },
        .{ .source = "type T = typeof c; declare const c: { a: T };" },
        .{ .offset = 5, .source = "type T = typeof c; const c: T = 1 as any;" },
        .{ .offset = 6, .source = "class C extends C {}" },
        .{ .offset = 6, .source = "class C extends D {} class D extends C {}" },
        .{ .offset = 10, .source = "interface I extends I {}" },
        .{ .offset = 10, .source = "interface I extends J {} interface J extends I {}" },
        .{
            .offset = 35,
            .source = "interface I extends J {} interface J extends K {} interface " ++
                "K extends J {}",
        },
        .{ .source = "interface I extends J<I> {} interface J<T> {}" },
        .{ .source = "interface I extends C {} class C implements I {}" },
        .{ .offset = 10, .source = "interface I extends A {} type A = I;" },
        .{ .source = "interface I extends A {} type A = { a: I };" },
        .{ .source = "class C implements C {}" },
        .{
            .offset = 60,
            .source = "class C extends N.C {} namespace N { export class C extends " ++
                "C2 {} class C2 {} }",
        },
        .{ .offset = 27, .source = "namespace N { export class C extends N.C {} }" },
        .{ .offset = 31, .source = "namespace N { export interface I extends N.I {} }" },
        .{ .offset = 27, .source = "interface C { a: 1 } class C extends C {}" },
        .{ .offset = 28, .source = "declare const x: any; class C extends (C as any) {}" },
        .{ .offset = 0, .source = "import a = b; import b = a;" },
        .{ .offset = 0, .source = "import a = a;" },
        .{ .offset = 0, .source = "import a = b.c; import b = a.c;" },
        .{ .offset = 14, .source = "namespace N { export import x = N.x; }" },
        .{
            .offset = 14,
            .source = "namespace N { export import x = M.y; } namespace M { export " ++
                "import y = N.x; }",
        },
        .{ .offset = 0, .source = "import a = N.x; namespace N { export import x = a; }" },
        .{
            .ambient = true,
            .offset = 27,
            .source = "declare module \"moduleC\" { import self = require(" ++
                "\"moduleC\"); export = self; }",
        },
        .{
            .ambient = true,
            .source = "declare module \"moduleC\" { import self = require(" ++
                "\"moduleC\"); export const x: 1; }",
        },
        .{
            .ambient = true,
            .offset = 21,
            .source = "declare module \"a\" { import b = require(\"b\"); export = b" ++
                "; } declare module \"b\" { import a = require(\"a\"); export" ++
                " = a; }",
        },
        .{ .offset = 28, .source = "interface I<X> { a: X } let x: I<typeof x>;" },
        .{ .offset = 4, .source = "let x: Unknown1<typeof x>;" },
        .{ .offset = 4, .source = "let x: Partial<typeof x>;" },
        .{ .source = "type T = 1 extends 2 ? T : 3;" },
        .{ .source = "type T = 1 extends 1 ? 2 : T;" },
        .{ .source = "type T = string extends number ? T : 2;" },
        .{ .offset = 5, .source = "type T<X> = [T<X>] extends [1] ? 1 : 2;" },
        .{ .source = "type A = I<Id<A>>; interface I<X> { a: X } type Id<X> = X;" },
        .{ .source = "type A = Id<A[]>; type Id<X> = X;" },
        .{ .source = "type A = I<A>[]; interface I<X> { a: X }" },
        .{ .offset = 5, .source = "type A = [A][\"length\"];" },
        .{ .offset = 21, .source = "function f<T extends `a${T}`>() {}" },
        .{ .offset = 21, .source = "function f<T extends T[U], U extends string>() {}" },
        .{ .source = "function f<U extends T, T extends { a: U }>() {}" },
        .{ .offset = 21, .source = "function f<T extends U extends 1 ? 1 : 2, U extends T>() {}" },
        .{
            .offset = 21,
            .source = "function f<T extends (T extends string ? string : never)>() " ++
                "{}",
        },
        .{ .source = "function f<T extends [T] extends [string] ? string : never>() {}" },
        .{
            .offset = 21,
            .source = "function f<K extends X[K]>() {} interface X { [k: string]: s" ++
                "tring }",
        },
        .{
            .source = "type P<T extends keyof T> = 1; type Q<T extends { [K in keyo" ++
                "f T]: 1 }> = 1;",
        },
        .{ .offset = 5, .source = "type M = { [K in keyof M]: 1 };" },
        .{ .offset = 5, .source = "type M = { [K in M]: 1 };" },
        .{ .offset = 6, .source = "class C extends f(C) {} declare function f(x: any): any;" },
        .{ .source = "class C extends f(() => C) {} declare function f(x: any): any;" },
        .{ .offset = 6, .source = "class D extends (C as any) {} class C extends D {}" },
        .{ .offset = 14, .source = "declare class C extends D {} declare class D extends C {}" },
        .{
            .offset = 43,
            .source = "declare class C extends D {} declare class D extends E {} de" ++
                "clare class E extends D {}",
        },
        .{ .offset = 6, .source = "class C extends C.D {}" },
        .{ .offset = 10, .source = "interface C extends D {} class C {} class D extends C {}" },
        .{
            .offset = 10,
            .source = "interface I extends A {} type A = J; interface J extends I {" ++
                "}",
        },
        .{ .offset = 10, .source = "interface I extends A {} type A = (I);" },
        .{ .offset = 10, .source = "interface I extends A<1> {} type A<X> = I;" },
        .{ .source = "interface I extends Pick<I, \"a\"> {}" },
        .{
            .source = "namespace N { export interface I {} export namespace M { int" ++
                "erface I extends N.I {} } }",
        },
        .{ .offset = 39, .source = "interface I {} namespace M { interface I extends I {} }" },
        .{ .offset = 19, .source = "class C {} { class C extends C {} }" },
        .{ .offset = 29, .source = "class C {} { const D = class C extends C {}; }" },
        .{ .source = "type T = typeof f; function f(): T { return f; }" },
        .{ .source = "type A = typeof b; const b: { x: A } = {} as any;" },
        .{ .offset = 12, .source = "export type T = T;" },
        .{ .offset = 20, .source = "export declare type T = T;" },
        .{ .offset = 17, .source = "export interface I extends I {}" },
        .{ .offset = 21, .source = "export default class C extends C {}" },
        .{ .offset = 25, .source = "export default interface I extends I {}" },
        .{ .offset = 0, .source = "export import a = a;" },
        .{ .source = "import a = N; namespace N { export import b = a; }" },
        .{ .offset = 28, .source = "import a = N; namespace N { export import b = a.b; }" },
        .{
            .source = "import a = N.M; namespace N { export namespace M { export im" ++
                "port c = a; } }",
        },
        .{
            .offset = 51,
            .source = "import a = N.M; namespace N { export namespace M { export im" ++
                "port c = a.c; } }",
        },
        .{
            .ambient = true,
            .source = "declare module \"a\" { import self = require(\"a\"); const x" ++
                ": 1; export = x; }",
        },
        .{
            .ambient = true,
            .offset = 21,
            .source = "declare module \"a\" { import b = require(\"b\"); import c =" ++
                " b; export = c; } declare module \"b\" { import a = require(" ++
                "\"a\"); export = a; }",
        },
        .{ .offset = 5, .source = "type T = `a${string}` | `${T}`;" },
        .{ .source = "type A<T> = T extends A<T>[] ? 1 : 2;" },
        .{ .source = "type A = { a: 1; b: A }[\"a\"];" },
        .{ .source = "type A = { a: 1; b: A }[keyof { a: 1 }];" },
        .{ .offset = 5, .source = "type A = ({ a: A })[\"a\"];" },
        .{ .offset = 5, .source = "type A = { \"a\": A }[\"a\"];" },
        .{ .offset = 5, .source = "type A = { a?: A }[\"a\"];" },
        .{ .source = "type A = { a(): A }[\"a\"];" },
        .{ .source = "type A = [x: A, y?: A, ...A[]];" },
        .{ .source = "type A = 1 | [x: A];" },
        .{ .offset = 5, .source = "type A = 1 | [...A];" },
        .{ .source = "type A = 1 | [...A[]];" },
        .{ .offset = 5, .source = "type A = [...A];" },
        .{ .offset = 4, .source = "let x: [a: typeof x];" },
        .{ .offset = 4, .source = "let x: { a: typeof x }[\"a\"];" },
        .{ .source = "type A = B[]; type B = A;" },
        .{ .source = "type A = B[]; type B = A[];" },
        .{ .offset = 5, .source = "type A = B | 1; type B = { a: A } | A;" },
        .{ .source = "type U<X extends U<any>> = 1;" },
        .{ .source = "type A = import(\"m\").B<A>;" },
        .{ .offset = 5, .source = "type A = N.B<A>; namespace N { export type B<X> = X; }" },
        .{ .source = "type A = N.B<A>; namespace N { export interface B<X> { a: X } }" },
        .{ .offset = 5, .source = "type A = NonNullable<A> | Exclude<A, 1>;" },
        .{ .offset = 33, .source = "type Partial<X> = { a: X }; type A = Partial<A>; export {};" },
        .{ .source = "interface Partial<X> { a: X } type A = Partial<A>; export {};" },
        .{ .offset = 35, .source = "declare function f(this: typeof f, a: typeof a): void;" },
        .{ .offset = 11, .source = "function f(a: typeof a.b, { c }: typeof c) {}" },
        .{
            .offset = 22,
            .source = "class C { constructor(public a: typeof a, private b?: typeof" ++
                " b) {} }",
        },
        .{
            .offset = 22,
            .source = "class C { constructor(@d a: typeof a) {} } declare const d: " ++
                "any;",
        },
        .{ .source = "let f: (a: typeof f) => void; let g: new (a: typeof g) => void;" },
        .{ .offset = 9, .source = "for (let x: typeof x; ;) {}" },
        .{ .offset = 4, .source = "var x: typeof x; var x: any;" },
        .{ .source = "var x: any; var x: typeof x;" },
        .{ .offset = 5, .source = "type T1 = T2; type T2 = T3; type T3 = T1; type T4 = T1 | T4;" },
        .{ .source = "type A = [[A]][0];" },
        .{ .offset = 5, .source = "type A = [A | 1] extends [1] ? 1 : 2;" },
        .{ .offset = 5, .source = "type A = [1] extends [A] ? 1 : 2;" },
        .{ .source = "type A = { a: { [K in keyof A]: 1 } };" },
        .{ .offset = 4, .source = "let x: { [K in keyof typeof x]: 1 };" },
        .{ .offset = 5, .source = "type A<T> = { [K in keyof A<T>]: 1 };" },
        .{ .source = "type A = { [K in \"a\"]: A };" },
        .{ .source = "type A = [1, ...A[], A];" },
        .{ .offset = 5, .source = "type A = [1, A, ...B]; type B = 1[];" },
        .{ .source = "type A = [1, 1, 1, 1, 1, 1, 1, 1, 1, A];" },
        .{ .offset = 5, .source = "type A = [A, 1, 1, 1, 1, 1, 1, 1, 1, 1, ...B]; type B = 1[];" },
        .{ .source = "type A = [A, 1, 1, 1, 1, 1, 1, 1, 1, 1, ...B[]]; type B = 1;" },
        .{ .source = "type A = [[A, 1, 1, 1, 1, 1, 1, 1, 1, 1], ...B]; type B = 1[];" },
        .{
            .offset = 5,
            .source = "type A = [A, 1, 1, 1, 1, 1, 1, 1, 1, A] extends [1, 1, 1, 1," ++
                " 1, 1, 1, 1, 1, 1] ? 1 : 2;",
        },
        .{
            .source = "type A = [1, 1, 1, 1, 1, 1, 1, 1, 1, 1] extends [1, 1, 1, 1," ++
                " 1, 1, 1, 1, 1, 1?] ? 1 : [A];",
        },
        .{
            .ambient = true,
            .offset = 28,
            .source = "type _d = typeof d;\ndeclare global { const d: _d; }",
        },
        .{
            .ambient = true,
            .offset = 5,
            .source = "type _d = typeof d;\ndeclare global { const d: _d; }" ++
                "\nexport {};",
        },
        .{ .ambient = true, .offset = 5, .source = "type _d = typeof d;\ndeclare const d: _d;" },
        .{ .offset = 10, .source = "interface F<A = 1> extends F {}" },
        .{ .offset = 10, .source = "interface F<A> extends F<1> {}" },
        .{ .offset = 10, .source = "interface F<A> extends G {} interface G extends F<1> {}" },
        .{ .offset = 17, .source = "type M = { [K in K | \"a\"]: 1 };" },
        .{ .offset = 17, .source = "type M = { [K in (K)]: 1 };" },
        .{ .offset = 35, .source = "type M<K extends string> = { [K in K]: 1 };" },
        .{ .source = "type M<K> = { [K in keyof K]: 1 };" },
        .{ .offset = 17, .source = "type M<T extends X, X extends T> = 1;" },
        .{ .offset = 5, .source = "type M = { [K in T]: 1 }; type T = M;" },
        .{ .offset = 5, .source = "type A = { [K in A]: 1 };" },
        .{ .offset = 42, .source = "namespace b { export type A = 1; } import any = b.A;" },
        .{ .offset = 31, .source = "type Q = typeof x\n<T>(a: T) => T;" },
        .{ .offset = 31, .source = "type Q = typeof x\n<T>(a: T) => T; declare const x: 1;" },
    });
}

test "index keys are refused by the type they resolve to" {
    try expect_offsets(&.{
        .{ .offset = 32, .source = "type S = string; interface I { [k: S & number]: 1 }" },
        .{ .offset = 30, .source = "interface A {} interface I { [k: A]: 1 }" },
        .{ .offset = 26, .source = "class A {} interface I { [k: A]: 1 }" },
        .{ .offset = 28, .source = "enum A { a } interface I { [k: A]: 1 }" },
        .{ .offset = 43, .source = "function f<T extends string>() { let x: { [k: T]: 1 }; }" },
        .{ .source = "type S = S2; type S2 = string; interface I { [k: S]: 1 }" },
        .{ .offset = 5, .source = "type S = S; interface I { [k: S]: 1 }" },
        .{ .source = "type S<T> = string; interface I { [k: S<1>]: 1 }" },
        .{ .offset = 15, .source = "interface I { [k: \"a\" & {}]: 1 }" },
        .{ .offset = 15, .source = "interface I { [k: string & object]: 1 }" },
        .{ .source = "interface I { [k: string & {}]: 1 }" },
        .{ .source = "interface I { [k: `a${string}` & { x: 1 }]: 1 }" },
        .{ .source = "interface I { [k: `a${string}` | \"ab\"]: 1 }" },
        .{ .source = "interface I { [k: `a${string}` | string]: 1 }" },
        .{ .source = "interface I { [k: (string | number) & string]: 1 }" },
        .{ .source = "interface I { [k: (string | number) & (string | symbol)]: 1 }" },
        .{ .offset = 15, .source = "interface I { [k: (\"a\" | \"b\") & string]: 1 }" },
        .{ .offset = 15, .source = "interface I { [k: string & (1 | \"a\")]: 1 }" },
        .{ .source = "interface I { [k: string | (number & symbol)]: 1 }" },
        .{ .offset = 15, .source = "interface I { [k: unknown]: 1 }" },
        .{ .offset = 15, .source = "interface I { [k: string | unknown]: 1 }" },
        .{ .offset = 15, .source = "interface I { [k: string & boolean]: 1 }" },
        .{ .source = "interface I { [k: { a: string }[\"a\"]]: 1 }" },
        .{ .source = "interface I { [k: [string, 1][0]]: 1 }" },
        .{ .offset = 15, .source = "interface I { [k: [string, 1][1]]: 1 }" },
        .{ .source = "interface I { [k: keyof any]: 1 }" },
        .{
            .source = "interface A { a: string } interface A { b: 1 } interface I {" ++
                " [k: A[\"a\"]]: 1 }",
        },
        .{ .source = "interface I { [k: string & { __brand: 1 } & {}]: 1 }" },
        .{
            .source = "type Brand<T, B> = T & { b: B }; type Id = Brand<string, 1>;" ++
                " interface I { [k: Id]: 1 }",
        },
        .{ .source = "type Id = string & { b: 1 }; interface I { [k: Id | number]: 1 }" },
        .{ .source = "type Id = string & { b: 1 }; interface I { [k: Id & string]: 1 }" },
        .{ .source = "type Id = \"a\" | string; interface I { [k: Id & string]: 1 }" },
        .{ .offset = 15, .source = "interface I { [k: any & string]: 1 }" },
        .{ .offset = 15, .source = "interface I { [k: -1]: 1 }" },
        .{ .offset = 15, .source = "interface I { [k: null]: 1 }" },
        .{ .offset = 12, .source = "type T = { [x: string & {} & number]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string & number & {}]: any };" },
        .{ .source = "type T = { [x: string & {} ]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string & number]: any };" },
        .{ .source = "type P<T> = { [K in keyof T as K extends string ? K : never]: T[K] };" },
        .{ .source = "type P<T> = { [K in keyof T as K]: T[K] };" },
        .{ .offset = 20, .source = "interface Foo<A, B, A> {}" },
        .{ .offset = 22, .source = "interface Foo<\n  A,\n  A,\n  A,\n> {}" },
        .{ .offset = 13, .source = "class Foo<A, A> {}" },
        .{ .offset = 20, .source = "type P<T> = { [K in K]: T[K] };" },
    });
}

test "accessors, private names, and signature patterns keep the compiler verdicts" {
    try expect_offsets(&.{
        .{ .source = "class C { set #x(v: number) {} m() { this.#x ??= 1; } }" },
        .{ .source = "class C { set #x(v: number) {} m() { this.#x ||= 1; } }" },
        .{ .source = "class C { set #x(v: number) {} m() { this.#x &&= 1; } }" },
        .{ .source = "class C { set #x(v: number) {} m() { (this.#x) &&= 1; } }" },
        .{ .offset = 37, .source = "class C { set #x(v: number) {} m() { this.#x += 1; } }" },
        .{ .offset = 37, .source = "class C { set #x(v: number) {} m() { this.#x++; } }" },
        .{ .offset = 44, .source = "class C { set #x(v: number) {} m() { return this.#x; } }" },
        .{ .offset = 44, .source = "class C { get #x() { return 1; } m() { this.#x ??= 1; } }" },
        .{ .offset = 44, .source = "class C { get #x() { return 1; } m() { this.#x += 1; } }" },
        .{ .offset = 40, .source = "class C { #x() { return 1; } m() { this.#x ??= 1; } }" },
        .{ .ambient = true, .source = "declare function f({ a: string }): void;" },
        .{ .source = "declare function f({ a: b }): typeof b;" },
        .{ .source = "type F = ({ a: b }) => typeof b;" },
        .{ .source = "declare function f({ a: b }, c: typeof b): void;" },
        .{ .offset = 24, .source = "declare function f({ a: string }): void;" },
        .{ .offset = 21, .source = "interface I { m({ a: string }): void }" },
        .{ .offset = 15, .source = "type F = ({ a: string }) => void;" },
        .{ .offset = 16, .source = "function f({ a: string }): void; function f(x: any) {}" },
        .{
            .offset = 27,
            .source = "class C { constructor({ a: string }); constructor(x: any) {}" ++
                " }",
        },
        .{ .offset = 24, .source = "declare function f({ a: string }: { a: number }): void;" },
        .{ .source = "function f({ a: string }) { return string; }" },
        .{ .source = "declare function f({ a: { b } }): void;" },
        .{ .offset = 29, .source = "declare function f({ a: { b: c } }): void;" },
        .{ .offset = 24, .source = "declare function f({ a: b = 1 }): void;" },
        .{ .source = "declare function f({ a: [b] }): void;" },
        .{ .offset = 24, .source = "declare function f({ a: b, ...c }): typeof c;" },
        .{ .offset = 24, .source = "declare function f({ a: b }): asserts b;" },
        .{ .source = "declare function f({ a: b }, c: { x: typeof b.d }): void;" },
        .{ .offset = 24, .source = "declare function f({ a: b }, c: (b: 1) => typeof b): void;" },
        .{ .offset = 25, .source = "declare class C { m({ a: b }): void }" },
        .{ .offset = 35, .source = "abstract class C { abstract m({ a: b }): void }" },
        .{ .offset = 38, .source = "declare namespace N { function f({ a: b }): void }" },
        .{ .offset = 19, .source = "type F = new ({ a: b }) => void;" },
        .{ .offset = 17, .source = "class C { m({ a: b }): void; m(x: any) {} }" },
        .{ .offset = 26, .source = "declare function f({ \"a\": b }): void;" },
        .{ .offset = 26, .source = "declare function f({ [1]: b }): void;" },
        .{ .source = "const f = ({ a: b }) => 1;" },
        .{ .offset = 21, .source = "declare function f({ a = 1 }): void;" },
        .{ .offset = 20, .source = "declare function f([a = 1]): void;" },
        .{ .offset = 19, .source = "declare function f({ a = 1 } = {}): void;" },
        .{ .offset = 19, .source = "declare function f(a = 1): void;" },
        .{ .offset = 26, .source = "declare function f({ a: { b = 1 } }): void;" },
        .{ .offset = 18, .source = "interface I { m({ a = 1 }): void }" },
        .{ .offset = 12, .source = "type F = ({ a = 1 }) => void;" },
        .{ .offset = 14, .source = "class C { m({ a = 1 }): void; m(x: any) {} }" },
        .{ .offset = 32, .source = "abstract class C { abstract m({ a = 1 }): void }" },
    });
}

test "computed names in types and intrinsic aliases keep the compiler verdicts" {
    try expect_offsets(&.{
        .{ .source = "export type BuiltinIteratorReturn = intrinsic;" },
        .{ .offset = 39, .source = "export type BuiltinIteratorReturn<T> = intrinsic;" },
        .{ .offset = 24, .source = "export type Uppercase = intrinsic;" },
        .{ .source = "export type NoInfer<T> = intrinsic;" },
        .{ .offset = 21, .source = "export type Foo<S> = intrinsic;" },
        .{ .source = "declare function f(): string;\ninterface I { get [f()](): number }" },
        .{ .source = "declare function f(): string;\ninterface I { set [f()](v: number) }" },
        .{ .source = "declare function f(): string;\ntype T = { get [f()](): 1 };" },
        .{ .source = "declare function f(): string;\ndeclare class C { get [f()](): number; }" },
        .{
            .source = "declare function f(): string;\nabstract class C { abstract g" ++
                "et [f()](): number; }",
        },
        .{
            .source = "declare function f(): string;\nabstract class C { abstract s" ++
                "et [f()](v: number); }",
        },
        .{
            .offset = 44,
            .source = "declare function f(): string;\ninterface I { [f()](): number" ++
                " }",
        },
        .{
            .offset = 58,
            .source = "declare function f(): string;\nabstract class C { abstract [" ++
                "f()](): number; }",
        },
        .{
            .offset = 48,
            .source = "declare function f(): string;\ndeclare class C { [f()](): nu" ++
                "mber; }",
        },
        .{
            .offset = 52,
            .source = "declare function f(): string;\ninterface I { get: 1; [f()]: " ++
                "number }",
        },
        .{
            .offset = 54,
            .source = "declare function f(): string;\ninterface I { get(): 1; [f()]" ++
                "(): number }",
        },
    });
}

test "a signature binds its parameters and an infer only its own branch" {
    try expect_offsets(&.{
        .{ .source = "interface I { [k: string]: typeof k }" },
        .{ .source = "type T = { [k: string]: typeof k };" },
        .{ .source = "const k = 1; type T = { [k: string]: typeof k };" },
        .{ .source = "type T = { [k: string]: { a: typeof k } };" },
        .{ .offset = 24, .source = "type T = { [k: string]: k };" },
        .{ .source = "type k = 1; type T = { [k: string]: k };" },
        .{ .source = "class C { [k: string]: typeof k; }" },
        .{ .source = "type T = { [k: string]: typeof k; b: typeof k };" },
        .{ .offset = 30, .source = "type T = { [K in \"a\"]: typeof K };" },
        .{ .source = "type T = { [k: string]: (k: 1) => typeof k };" },
        .{ .offset = 38, .source = "type A<T> = T extends infer U extends U ? 1 : 2;" },
        .{ .source = "type A<T> = T extends infer U extends string ? U : 2;" },
        .{ .source = "type A<T> = T extends [infer U extends string, infer V extends U] ? 1 : 2;" },
        .{ .source = "type A<T> = T extends [infer U extends V, infer V] ? 1 : 2;" },
        .{ .source = "type A<T> = T extends [infer U, U] ? 1 : 2;" },
        .{ .source = "type A<T> = T extends infer U extends U[] ? 1 : 2;" },
        .{ .source = "type A<T> = T extends infer U extends { a: U } ? 1 : 2;" },
        .{ .source = "type A<T> = T extends infer U ? 1 : U;" },
    });
}

test "a body returns what its annotation asks for" {
    try expect_offsets(&.{
        .{
            .source = "function f(x: number): number { switch (x) { case 1: throw 1" ++
                "; default: throw 2; } }",
        },
        .{ .source = "function f(x: number): never { switch (x) { default: throw 2; } }" },
        .{
            .offset = 23,
            .source = "function f(x: number): number { switch (x) { case 1: throw 1" ++
                "; case 2: throw 2; } }",
        },
        .{
            .offset = 23,
            .source = "function f(x: number): never { switch (x) { case 1: throw 1;" ++
                " } }",
        },
        .{ .source = "function f(x: 1): never { switch (x) { case 1: throw 1; } }" },
        .{
            .source = "function f(x: 1 | 2): number { switch (x) { case 1: throw 1;" ++
                " case 2: throw 2; } }",
        },
        .{ .offset = 22, .source = "function f(): never { return; }" },
        .{ .offset = 31, .source = "function f(): never { throw 1; return; }" },
        .{ .offset = 14, .source = "function f(): never { }" },
        .{ .offset = 35, .source = "function f(c: any): never { if (c) return; throw 1; }" },
        .{ .source = "function f(): number { while (true) {} }" },
        .{ .offset = 14, .source = "function f(): number { while (1) {} }" },
        .{ .source = "function f(): number { for (;;) {} }" },
        .{ .source = "function f(): number { do { } while (true) }" },
        .{ .offset = 20, .source = "async function f(): Promise<number> {}" },
        .{ .offset = 20, .source = "async function f(): Promise<never> {}" },
        .{ .source = "async function f(): Promise<void> {}" },
        .{ .offset = 14, .source = "function f(): string[] {}" },
        .{ .offset = 14, .source = "function f(): { a: 1 } {}" },
        .{ .offset = 20, .source = "function f(x: any): x is string {}" },
        .{ .source = "function f(x: any): asserts x {}" },
        .{ .source = "function f(): any {}" },
        .{ .source = "function f(): undefined {}" },
        .{ .source = "function f(): void | number {}" },
        .{ .offset = 14, .source = "function f(): number | undefined {}" },
        .{ .offset = 14, .source = "function f(): null {}" },
        .{ .offset = 14, .source = "function f(): (number) {}" },
        .{ .offset = 15, .source = "class C { m(): never {} }" },
        .{ .offset = 14, .source = "const f = (): never => {};" },
        .{ .offset = 28, .source = "const f = (): (string) => {};" },
        .{ .offset = 23, .source = "const f = function (): string {};" },
        .{ .offset = 14, .source = "class C { get x(): number {} }" },
        .{ .offset = 25, .source = "class C { constructor(): number {} }" },
        .{ .offset = 21, .source = "export function f(): number {}" },
        .{ .offset = 14, .source = "function f(): number {}" },
        .{ .offset = 19, .source = "class C {\n    m(): string {}\n}" },
        .{ .offset = 21, .source = "const o = {\n    m(): string {}\n};" },
        .{ .offset = 21, .source = "export const f = (): string => {};" },
        .{ .offset = 21, .source = "export function f(): never {}" },
        .{ .offset = 22, .source = "export function* g(): void {}" },
        .{ .offset = 27, .source = "export async function f(): Promise<number> {}" },
    });
}

test "a get accessor returns a value" {
    try expect_offsets(&.{
        .{
            .source = "declare const c: any; class C { get x() { switch (c) { case " ++
                "1: throw 1; default: throw 2; } } }",
        },
        .{
            .source = "declare const c: any; class C { get x() { switch (c) { case " ++
                "1: default: throw 1; } } }",
        },
        .{ .source = "declare const c: any; class C { get x() { do { throw 1; } while (c); } }" },
        .{ .source = "class C { get x() { if (true) throw 1; } }" },
        .{ .offset = 14, .source = "class C { get x() { while (1) {} } }" },
        .{
            .offset = 36,
            .source = "declare const c: any; class C { get x() { l: { if (c) break " ++
                "l; throw 1; } } }",
        },
        .{
            .offset = 14,
            .source = "class C { get x() { outer: while (true) { while (true) { bre" ++
                "ak outer; } } } }",
        },
        .{ .offset = 14, .source = "class C { get x() { while (true) { break; } } }" },
        .{ .source = "class C { get x() { for (;;) {} } }" },
        .{ .offset = 14, .source = "class C { get x() { for (;;) { break; } } }" },
        .{ .source = "class C { get x() { for (;true;) {} } }" },
        .{ .source = "class C { get x() { do {} while (true); } }" },
        .{ .offset = 14, .source = "class C { get x() { do { continue; } while (false); } }" },
        .{ .offset = 14, .source = "class C { get x() { do { break; } while (true); } }" },
        .{ .offset = 14, .source = "class C { get x() { while (!false) {} } }" },
        .{ .offset = 14, .source = "class C { get x() { while ((true)) {} } }" },
        .{ .source = "class C { get x() { while (true && true) {} } }" },
        .{ .source = "declare const c: any; class C { get x() { while (true || c) {} } }" },
        .{
            .source = "declare const c: any; class C { get x() { if (false && c) {}" ++
                " else throw 1; } }",
        },
        .{ .offset = 14, .source = "class C { get x() { try { throw 1; } catch {} } }" },
        .{ .source = "class C { get x() { try { throw 1; } catch { throw 2; } } }" },
        .{ .source = "class C { get x() { try { throw 1; } finally {} } }" },
        .{ .source = "class C { get x() { try { } finally { throw 1; } } }" },
        .{
            .offset = 36,
            .source = "declare const c: any; class C { get x() { try { if (c) throw" ++
                " 1; } catch { throw 2; } } }",
        },
        .{
            .offset = 36,
            .source = "declare const c: any; class C { get x() { for (const a of c)" ++
                " { throw 1; } } }",
        },
        .{
            .offset = 36,
            .source = "declare const c: any; class C { get x() { for (const a in c)" ++
                " throw 1; } }",
        },
        .{
            .offset = 36,
            .source = "declare const c: any; class C { get x() { switch (c) { case " ++
                "1: throw 1; } } }",
        },
        .{
            .offset = 34,
            .source = "declare const c: 1; class C { get x() { switch (c) { case 1:" ++
                " throw 1; } } }",
        },
        .{
            .offset = 39,
            .source = "declare const c: string; class C { get x() { switch (c) { ca" ++
                "se \"1\": throw 1; } } }",
        },
        .{
            .offset = 36,
            .source = "declare const c: any; class C { get x() { switch (c) { case " ++
                "1: break; default: throw 1; } } }",
        },
        .{
            .offset = 36,
            .source = "declare const c: any; class C { get x() { switch (c) { defau" ++
                "lt: throw 1; case 1: } } }",
        },
        .{
            .source = "declare const c: any; class C { get x() { switch (c) { defau" ++
                "lt: case 1: throw 1; } } }",
        },
        .{ .offset = 14, .source = "class C { get x() { switch (1) { } } }" },
        .{
            .offset = 14,
            .source = "class C { get x() { switch (true) { case true: throw 1; } } " ++
                "}",
        },
        .{ .offset = 14, .source = "class C { get x() { ; } }" },
        .{ .source = "class C { get x() { return; } }" },
        .{ .source = "class C { get x() { throw 1; return; } }" },
        .{ .offset = 14, .source = "class C { get x() { function f() { return 1; } } }" },
        .{ .source = "class C { get x() { { throw 1; } } }" },
        .{ .source = "class C { get x() { a: throw 1; } }" },
        .{ .source = "class C { get x() { a: b: for (;;) { continue a; } } }" },
        .{ .offset = 14, .source = "class C { get x() { a: { break a; } } }" },
        .{
            .offset = 50,
            .source = "function fail(): never { throw 1; } class C { get x() { fail" ++
                "(); } }",
        },
        .{ .offset = 43, .source = "function fail() { throw 1; } class C { get x() { fail(); } }" },
        .{
            .offset = 46,
            .source = "declare function fail(): never; class C { get x() { fail(); " ++
                "} }",
        },
        .{ .offset = 42, .source = "declare function g(): void; class C { get x() { g(); } }" },
        .{ .offset = 30, .source = "function g() {} class C { get x() { g(); } }" },
        .{ .offset = 44, .source = "declare const g: () => never; class C { get x() { g(); } }" },
        .{ .offset = 36, .source = "declare const g: any; class C { get x() { g.h(); } }" },
        .{ .source = "class C { get x() { (() => { throw 1; })(); } }" },
        .{ .offset = 14, .source = "class C { get x() { a: while (true) { break; } } }" },
        .{ .source = "class C { get x() { if (true) return 1; else {} } }" },
        .{ .offset = 14, .source = "class C { get x() { if (1) throw 1; } }" },
        .{ .source = "class C { get x() { if (false) {} else throw 1; } }" },
        .{ .offset = 20, .source = "class C { get x() { with (1) { throw 1; } } }" },
        .{ .source = "({ get x() { switch (1 as any) { default: throw 1; } } });" },
        .{ .offset = 7, .source = "({ get x() { while (1) {} } });" },
        .{ .offset = 14, .source = "class C { get x() { 1, 2; } }" },
    });
}

test "a derived constructor calls super before it reads this" {
    try expect_offsets(&.{
        .{
            .offset = 47,
            .source = "class B {} class C extends B { constructor() { this.x; super" ++
                "(); } }",
        },
        .{
            .offset = 53,
            .source = "class B {} class C extends B { constructor() { super(this); " ++
                "} }",
        },
        .{
            .offset = 47,
            .source = "class B {} class C extends B { constructor(a = this) { super" ++
                "(); } }",
        },
        .{
            .offset = 61,
            .source = "class B { m() {} } class C extends B { constructor() { super" ++
                "(super.m); } }",
        },
        .{
            .offset = 55,
            .source = "class B { m() {} } class C extends B { constructor() { super" ++
                ".m(); super(); } }",
        },
        .{ .offset = 39, .source = "class C extends null { constructor() { super(); } }" },
        .{ .offset = 41, .source = "class C extends (null) { constructor() { super(); } }" },
        .{
            .source = "class B {} class C extends B { constructor(x = { m() { retur" ++
                "n super.toString(); } }) { super(); } }",
        },
        .{
            .source = "class B {} class C extends B { constructor(x = { get m() { r" ++
                "eturn super.toString(); } }) { super(); } }",
        },
        .{
            .offset = 55,
            .source = "class B { y = 1; } class C extends B { constructor(x = super" ++
                ".y) { super(); } }",
        },
        .{ .offset = 45, .source = "class B { y = 1; } class C { constructor(x = super.y) { } }" },
        .{
            .source = "class B {} class C extends B { constructor() { const f = () " ++
                "=> this; super(); } }",
        },
        .{
            .source = "class B {} class C extends B { constructor(c: any) { if (c) " ++
                "super(); else super(); this; } }",
        },
        .{
            .offset = 62,
            .source = "class B {} class C extends B { constructor(c: any) { if (c) " ++
                "{ this; } super(); } }",
        },
        .{
            .source = "class B {} class C extends B { constructor(c: any) { if (c) " ++
                "{ throw 1; this; } super(); } }",
        },
        .{
            .offset = 31,
            .source = "class B {} class C extends B { constructor(c: any) { throw 1" ++
                "; this; } }",
        },
        .{
            .offset = 31,
            .source = "class B {} class C extends B { constructor(c: any) { return;" ++
                " this; } }",
        },
        .{ .offset = 31, .source = "class B {} class C extends B { constructor() { } }" },
        .{
            .offset = 31,
            .source = "class B {} class C extends B { constructor() { this.x; } x: " ++
                "any; }",
        },
        .{
            .offset = 31,
            .source = "class B {} class C extends B { constructor() { (() => super(" ++
                "))(); } }",
        },
        .{
            .offset = 39,
            .source = "class B {} class C extends B { #p = 1; constructor() { (() =" ++
                "> super())(); } }",
        },
        .{
            .source = "class B {} class C extends B { constructor() { for (;;this) " ++
                "{ super(); } } }",
        },
        .{
            .offset = 60,
            .source = "class B {} class C extends B { constructor() { for (let i = " ++
                "this;;) { super(); } } }",
        },
        .{
            .source = "class B {} class C extends B { constructor() { function f(th" ++
                "is: any) { this; } super(); } }",
        },
        .{
            .source = "class B {} class C extends B { constructor() { class D { x =" ++
                " this; } super(); } }",
        },
        .{
            .source = "class B {} class C extends B { constructor() { ({ m() { this" ++
                "; } }); super(); } }",
        },
        .{
            .offset = 53,
            .source = "class B {} class C extends B { constructor() { ({ m: this })" ++
                "; super(); } }",
        },
        .{ .source = "class B {} class C extends B { constructor() { let x: this; super(); } }" },
        .{
            .source = "class B {} class C extends B { constructor(); constructor() " ++
                "{ super(); this; } }",
        },
        .{ .source = "class B {} class C extends B { constructor() { super(), this; } }" },
        .{
            .source = "class B {} class C extends B { constructor() { super()!; thi" ++
                "s.a; } a = 1; }",
        },
        .{
            .offset = 58,
            .source = "class B {} class C extends B { constructor() { const x = [th" ++
                "is, super()]; } }",
        },
        .{
            .offset = 59,
            .source = "class B {} class C extends B { constructor() { const { a = t" ++
                "his } = super() as any; } }",
        },
        .{
            .offset = 57,
            .source = "class B {} class C extends B { constructor() { class D { [th" ++
                "is as any]: 1 } super(); } }",
        },
        .{
            .offset = 55,
            .source = "class B {} const o = class extends B { constructor() { this;" ++
                " super(); } };",
        },
        .{
            .offset = 59,
            .source = "class B {} class C extends B { constructor() { while (1) { t" ++
                "his; super(); } } }",
        },
        .{
            .source = "class B {} class C extends B { constructor() { do { super();" ++
                " } while (this); } }",
        },
        .{
            .offset = 50,
            .source = "class B {} class C extends B { constructor() { `${this}`; su" ++
                "per(); } }",
        },
        .{
            .offset = 55,
            .source = "class B { m() {} } class C extends B { constructor() { super" ++
                "[\"m\"](); super(); } }",
        },
        .{ .offset = 26, .source = "class C { constructor() { super.toString(); } }" },
        .{ .offset = 26, .source = "class C { constructor() { super(); } }" },
        .{
            .offset = 44,
            .source = "class C extends undefined { constructor() { this; super(); }" ++
                " }",
        },
        .{ .source = "const N = null; class A extends N { constructor() {} }" },
        .{ .source = "const N = (null); class A extends N { constructor() {} }" },
        .{ .source = "var n = null; class A extends n { constructor() {} }" },
        .{ .source = "let n: null = null; class A extends n { constructor() {} }" },
        .{ .source = "declare const M: null; class A extends M { constructor() {} }" },
        .{ .offset = 41, .source = "const N: any = null; class A extends N { constructor() {} }" },
        .{
            .offset = 52,
            .source = "const N = null; class A extends N { constructor() { super();" ++
                " } }",
        },
        .{
            .offset = 56,
            .source = "let n: null = null; class A extends n { constructor() { supe" ++
                "r(); } }",
        },
        .{
            .offset = 60,
            .source = "const N: (null) = null; class A extends N { constructor() { " ++
                "super(); } }",
        },
        .{ .source = "const N = null; class A extends N { constructor() { this; } }" },
        .{ .source = "const { N } = { N: null }; class A extends N { constructor() {} }" },
        .{ .source = "const [N = null] = []; class A extends N { constructor() {} }" },
        .{ .source = "function f(N: null) { class A extends N { constructor() {} } }" },
        .{ .source = "function f(N = null) { class A extends N { constructor() {} } }" },
        .{
            .offset = 43,
            .source = "const N = null as any; class A extends N { constructor() {} " ++
                "}",
        },
        .{ .offset = 37, .source = "const N = null!; class A extends N { constructor() {} }" },
        .{ .offset = 41, .source = "const N = undefined; class A extends N { constructor() {} }" },
        .{ .source = "type N = null; declare const M: N; class A extends M { constructor() {} }" },
        .{ .source = "const N = null; class A extends (N) { constructor() {} }" },
        .{ .source = "const N = null; const M = N; class A extends M { constructor() {} }" },
    });
}

test "conditions that never change are refused" {
    try expect_offsets(&.{
        .{ .offset = 29, .source = "declare const x: number; if (x === NaN) {}" },
        .{ .offset = 25, .source = "declare const x: number; NaN == x;" },
        .{ .offset = 29, .source = "declare const x: number; if (NaN !== x) {}" },
        .{ .source = "declare const x: number; if (x === -NaN) {}" },
        .{ .source = "declare const x: number; if (x < NaN) {}" },
        .{ .source = "declare const x: number; if (x !== Number.NaN) {}" },
        .{ .source = "declare const x: number; { const NaN = 1; if (x !== NaN) {} }" },
        .{ .source = "declare const x: number; function f(NaN: number) { if (x !== NaN) {} }" },
        .{ .source = "declare const x: number; switch (x) { case NaN: }" },
        .{ .offset = 29, .source = "declare const x: number; if (x === (NaN)) {}" },
        .{ .source = "declare const x: number; if (x != (NaN as number)) {}" },
        .{ .source = "if (0.0) {}" },
        .{ .source = "if (0x1) {}" },
        .{ .source = "if (0b0) {}" },
        .{ .source = "if (1e0) {}" },
        .{ .source = "while (1.0) {}" },
        .{ .offset = 4, .source = "if (2) {}" },
        .{ .offset = 4, .source = "if (1_0) {}" },
        .{ .offset = 4, .source = "if (0n) {}" },
        .{ .offset = 4, .source = "if (0x0n) {}" },
        .{ .offset = 4, .source = "if (1n) {}" },
        .{ .source = "if (.0) {}" },
        .{ .offset = 5, .source = "if (0_0) {}" },
        .{ .offset = 4, .source = "if (undefined) {}" },
        .{ .source = "function f(undefined: any) { if (undefined) {} }" },
        .{ .source = "{ let undefined = 1; if (undefined) {} }" },
        .{ .offset = 0, .source = "undefined ?? 1;" },
        .{ .offset = 26, .source = "declare const x: any; if (x === []) {}" },
        .{ .source = "declare const x: any; if (x === ([])) {}" },
        .{ .offset = 26, .source = "declare const x: any; if (NaN === []) {}" },
        .{ .source = "do {} while (0x0);" },
        .{ .source = "const a = 1 ? 1 : 2;" },
        .{ .offset = 10, .source = "const a = 3 ? 1 : 2;" },
        .{ .source = "const a = !1;" },
        .{ .offset = 11, .source = "const a = !3;" },
        .{ .source = "const a = !!1;" },
    });
}

test "duplicate computed keys are found through constants and enums" {
    try expect_offsets(&.{
        .{ .offset = 33, .source = "const n = 1 as const; ({ [n]: 1, [n]: 2 });" },
        .{ .offset = 31, .source = "const n = <const>1; ({ [n]: 1, [n]: 2 });" },
        .{ .offset = 35, .source = "const s = \"a\" as const; ({ [s]: 1, a: 2 });" },
        .{ .offset = 37, .source = "enum E { A = 1, B = A } ({ [E.A]: 1, [E.B]: 2 });" },
        .{ .offset = 39, .source = "enum E { A = 1, B = E.A } ({ [E.A]: 1, [E.B]: 2 });" },
        .{ .offset = 39, .source = "enum E { A = 1, B = (A) } ({ [E.A]: 1, [E.B]: 2 });" },
        .{ .offset = 36, .source = "enum E { A = 1, B = A, C } ({ 2: 1, [E.C]: 2 });" },
        .{ .offset = 28, .source = "enum E { A, B, C } ({ 2: 1, [E.C]: 2 });" },
        .{ .source = "enum E { A, B, C } ({ 2: 1, [E.B]: 2 });" },
        .{ .offset = 35, .source = "enum E { A = \"a\", B = A } ({ a: 1, [E.B]: 2 });" },
        .{ .offset = 30, .source = "enum E { A = -1, B } ({ 0: 1, [E.B]: 2 });" },
        .{ .source = "declare enum E { A, B } ({ 1: 1, [E.B]: 2 });" },
        .{ .source = "declare enum E { A = 1, B } ({ 2: 1, [E.B]: 2 });" },
        .{ .offset = 39, .source = "declare const enum E { A, B } ({ 1: 1, [E.B]: 2 });" },
        .{ .offset = 13, .source = "enum E { A = B, B = A } ({ 0: 1, [E.B]: 2 });" },
        .{ .source = "const n = 1 as number; ({ [n]: 1, [n]: 2 });" },
        .{ .source = "const n = <number>1; ({ [n]: 1, [n]: 2 });" },
        .{ .offset = 35, .source = "const n = (1 as const); ({ [n]: 1, 1: 2 });" },
        .{ .offset = 33, .source = "const n = \"a\" as \"b\"; ({ [n]: 1, b: 2 });" },
        .{ .offset = 31, .source = "const n = <\"a\">\"a\"; ({ [n]: 1, a: 2 });" },
        .{ .offset = 50, .source = "const n = 1 as const satisfies number; ({ [n]: 1, 1: 2 });" },
        .{ .offset = 23, .source = "const m = 1; const n = m as const; ({ [n]: 1, 1: 2 });" },
        .{ .offset = 20, .source = "({ [1 as const]: 1, 1: 2 });" },
        .{ .offset = 20, .source = "({ [<const>\"a\"]: 1, a: 2 });" },
    });
}

test "this and const assertions are refused where they mean nothing" {
    try expect_offsets(&.{
        .{ .offset = 19, .source = "enum E { A = ((a = this) => 1)() }" },
        .{ .offset = 24, .source = "enum E { A = ((a: any = this) => 1)() }" },
        .{ .offset = 29, .source = "namespace N { const g = (a = this) => 1; }" },
        .{ .offset = 20, .source = "enum E { A = ((a = [this]) => 1)() }" },
        .{ .source = "enum E { A = (function (this: any, a = this) { return 1; })() }" },
        .{ .source = "namespace N { function g(this: any) {} }" },
        .{ .source = "namespace N { type F = (this: any) => 1; }" },
        .{ .offset = 10, .source = "class C { [((a = this) => 1)() as any] = 1; }" },
        .{ .source = "namespace N { type F = (this) => 1; }" },
        .{ .source = "namespace N { function g(this) {} }" },
        .{ .offset = 31, .source = "namespace N { const g = ({ a = this }: any) => 1; }" },
        .{ .offset = 30, .source = "namespace N { const g = ([a = this]: any) => 1; }" },
        .{ .source = "namespace N { declare class C { m(): asserts this; n(): this is C; } }" },
        .{ .offset = 0, .source = "+1n as const;" },
        .{ .offset = 7, .source = "<const>+1n;" },
        .{ .offset = 0, .source = "(+1n) as const;" },
        .{ .source = "-1n as const;" },
        .{ .source = "+1 as const;" },
        .{ .source = "-0x1n as const;" },
        .{ .offset = 0, .source = "+0x1n as const;" },
        .{ .offset = 0, .source = "+(1) as const;" },
        .{ .offset = 0, .source = "- -1 as const;" },
        .{ .source = "+1e3 as const;" },
        .{ .offset = 0, .source = "~1 as const;" },
        .{ .offset = 30, .source = "class C { m() { function f(x: this) {} } }" },
        .{ .offset = 34, .source = "class C { get m() { function f(x: this) {} return 1; } }" },
        .{ .offset = 27, .source = "class C { x = function (y: this) {}; }" },
        .{ .offset = 30, .source = "class C { m() { return { n(y: this) {} }; } }" },
        .{ .offset = 41, .source = "class C { m() { function* g(): Generator<this> {} } }" },
        .{
            .offset = 36,
            .source = "class C { m() { return function (): this { return this; }; }" ++
                " }",
        },
        .{ .source = "class C { m() { return (x: this) => x; } }" },
        .{ .source = "class C { m(x: this) {} }" },
        .{ .source = "class C { x = (y: this) => 1; }" },
        .{ .source = "class C { m() { let x: this; } }" },
        .{ .offset = 28, .source = "class C { m() { let x: { a: this }; } }" },
        .{ .offset = 30, .source = "class C { m() { let x: { a(): this }; } }" },
        .{ .source = "class C { m() { let x: (a: this) => this; } }" },
        .{ .offset = 38, .source = "class C { m() { let x: { [k: string]: this }; } }" },
        .{ .offset = 33, .source = "class C { m() { let x: { new (): this }; } }" },
        .{ .offset = 26, .source = "class C { static { let x: this; } }" },
        .{ .offset = 22, .source = "class C { static m(): this {} }" },
        .{ .offset = 20, .source = "class C { static x: this; }" },
        .{ .offset = 25, .source = "class C { constructor(x: this) {} }" },
        .{ .source = "class C { constructor() { let x: this; } }" },
        .{ .source = "class C { constructor() { const f = (x: this) => 1; } }" },
        .{ .offset = 40, .source = "class C { constructor() { function f(x: this) {} } }" },
        .{
            .offset = 34,
            .source = "class C { m() { return { get n(): this { return 1 as any; } " ++
                "}; } }",
        },
        .{ .offset = 36, .source = "class C { m() { async function f(x: this) {} } }" },
        .{ .source = "class C { m() { return { n: (y: this) => 1 }; } }" },
        .{ .offset = 26, .source = "interface I { m(): { n(): this }; }" },
        .{ .offset = 22, .source = "interface I { x: { n: this }; }" },
        .{ .source = "interface I { x: (a: this) => this; }" },
        .{ .offset = 27, .source = "interface I { x: { new (a: this): 1 }; }" },
        .{ .offset = 34, .source = "class C { m() { enum E { A = 1 as this } } }" },
        .{ .offset = 16, .source = "class C { m() { namespace N { let x: this; } } }" },
        .{ .offset = 14, .source = "function f(): this {}" },
        .{ .offset = 7, .source = "let x: this;" },
        .{ .offset = 33, .source = "class C { m() { function f(this: this) {} } }" },
    });
}

test "a pattern that only typescript refuses leaves the file readable" {
    try expect_readable(true, &.{
        "const x = /\\1/;",
        "const x = /(a)\\2/;",
        "const x = /\\08/;",
        "const x = /[\\1]/;",
        "const x = /\\u{61}/;",
        "const x = /\\k<a>/;",
    });

    try expect_readable(false, &.{
        "const x = /(/;",
        "const x = /a/gg;",
        "const x = /a/q;",
        "const x = /\\1/u;",
        "const x = /(?<a>x)\\k<b>/;",
        "const x = /[b-a]/;",
    });
}

test "a second declaration is readable where one of the two leaves no code" {
    try expect_readable(true, &.{
        "declare const X: number; const X = 1;",
        "declare class X {} class X {}",
        "declare let X: number; class X {}",
        "class X {} enum X { A }",
        "function X() {} enum X { A }",
        "var X = 1; enum X { A }",
        "var X = 1; namespace X { export const a = 1; }",
        "enum X { A } var X = 1;",
        "declare function f(X, X): void;",
        "function f(X, X): void;",
        "interface I { m(X, X): void; }",
        "type T = (X, X) => void;",
        "class C { m(X, X): void; m(a, b) {} }",
    });

    try expect_readable(false, &.{
        "const X = 1; const X = 1;",
        "class X {} class X {}",
        "let X = 1; class X {}",
        "const X = 1; enum X { A }",
        "enum X { A } class X {}",
        "const X = 1; namespace X { export const a = 1; }",
        "function f() { var X = 1; enum X { A } }",
        "function f() { enum X { A } var X = 1; }",
        "function f(X, X) {}",
        "const f = (X, X) => 1;",
        "class C { m(X, X) {} }",
    });
}

test "a statement body is readable where it leaves no code" {
    try expect_readable(true, &.{
        "if (x) interface I {}",
        "if (x) type T = 1;",
        "label: interface I {}",
        "label: type T = 1;",
        "label: enum E { A }",
        "label: declare const a: number;",
        "if (x);",
    });

    try expect_readable(false, &.{
        "if (x) let a = 1;",
        "if (x) const a = 1;",
        "label: class C {}",
        "label: let a = 1;",
        "label: function f(): void;",
    });
}

test "super and new.target are readable wherever a script allows them" {
    try expect_readable(true, &.{
        "class C { m() { super.x; } }",
        "class C { a = super.x; }",
        "class C { static { super.x; } }",
        "class C { m(a = super.x) {} }",
        "class C { m() { return () => super.x; } }",
        "class C { a = new.target; }",
        "namespace N { const a = new.target; }",
        "enum E { A = new.target }",
    });

    try expect_readable(false, &.{
        "super.x;",
        "function f() { super.x; }",
        "const o = { m: function () { super.x; } };",
        "class C { [super.x]() {} }",
        "class C { constructor() { super(); } }",
        "class C { m() { super(); } }",
        "new.target;",
        "const a = () => new.target;",
    });
}

test "a decorator is readable as a chain of members and calls" {
    try expect_readable(true, &.{
        "@a()() class C {}",
        "@a()().b class C {}",
        "@a?.b class C {}",
        "class C { @this.a b; }",
        "@a export @b class C {}",
        "@a export default @b class C {}",
        "class C { @a declare b; }",
        "abstract class C { @a abstract b; }",
        "class C { @a static constructor() {} }",
    });

    try expect_readable(false, &.{
        "@new a class C {}",
        "class C { @this b; }",
        "@a export @b function f() {}",
        "class C { @a constructor() {} }",
        "class C { @a [b: string]: any; }",
    });
}

test "a class member is readable where the script accepts it" {
    try expect_readable(true, &.{
        "class C { static declare prototype: number; }",
        "class C { static prototype(): void; }",
        "class C { static get constructor() { return 1; } }",
        "class C { static constructor() {} }",
        "class C { static async constructor() {} }",
        "declare class C { get constructor(): number; }",
        "declare class C { #constructor: number; }",
        "declare class C { #a: number; #a: number; }",
        "class C { static a!: number; }",
        "class C { a!: number = 1; }",
        "class C { override a = 1; }",
        "class C { override m() {} }",
        "class C { constructor(override a) {} }",
        "class C { constructor(private a); constructor(a) {} }",
        "class C { set a(b) { return 1; } }",
    });

    try expect_readable(false, &.{
        "class C { static prototype = 1; }",
        "class C { static prototype() {} }",
        "class C { get constructor() { return 1; } }",
        "class C { #constructor = 1; }",
        "class C { #a; #a; }",
        "class C { declare a!: number; }",
        "abstract class C { abstract a!: number; }",
        "class C { a! = 1; }",
        "class C { abstract m(); }",
        "class C { m(private a) {} }",
        "class C { async constructor() {} }",
    });
}

test "an export is readable where one side leaves no code" {
    try expect_readable(true, &.{
        "export const a = 1; export { a };",
        "export function a() {} export { a };",
        "export default function a() {} export { a as default };",
        "type a = 1; export { a, a };",
        "import type { X } from \"a\"; export { X, X };",
        "export type { X };",
        "export { type X };",
        "export declare const a: number; export const a = 1;",
        "export type a = 1; export type a = 2;",
    });

    try expect_readable(false, &.{
        "const a = 1; export { a, a };",
        "const b = 1; export const a = 1; export { b as a };",
        "export { a } from \"a\"; export { a } from \"b\";",
        "export { a } from \"a\"; export const a = 1;",
        "export const a = 1; export const a = 2;",
        "export default 1; export default 2;",
        "export { X };",
    });
}

test "a declaration without code is readable" {
    try expect_readable(true, &.{
        "declare let a = 1;",
        "declare const a = b;",
        "declare const a: number = 1;",
        "declare let a!: number;",
        "declare class C { readonly a = b; }",
        "declare import a from \"a\";",
        "declare import a = b.c;",
        "declare namespace N { a = 1; }",
        "declare namespace N { export default 1; }",
        "declare namespace N { export = a; }",
        "declare global { export default 1; }",
        "namespace N { import a from \"a\"; }",
        "export = a; export const b = 1;",
        "var undefined;",
        "function undefined() {}",
    });

    try expect_readable(false, &.{
        "declare export const a: number;",
        "declare declare const a: number;",
        "declare class C { a = 1; }",
        "declare class C { readonly a: number = 1; }",
        "class undefined {}",
        "type undefined = 1;",
    });
}

test "a parameter is readable where only its type is refused" {
    try expect_readable(true, &.{
        "function f(a?, b) {}",
        "function f({ a }?) {}",
        "function f([a]?) {}",
        "function f(...a: number) {}",
        "class C { constructor(readonly a); constructor(a) {} }",
    });

    try expect_readable(false, &.{
        "function f(a? = 1) {}",
        "function f(...a?) {}",
        "function f(...a = 1) {}",
        "function f(private a) {}",
        "class C { constructor(private { a }) {} }",
    });
}

test "an expression is readable where the script runs" {
    try expect_readable(true, &.{
        "delete a();",
        "delete 1;",
        "a instanceof b<c>;",
        "f<a,>(b);",
        "new F<a,>(b);",
        "f<a,>`b`;",
    });

    try expect_readable(false, &.{
        "delete a;",
        "let a: B<c,>;",
        "class C extends B<a,> {}",
        "let a: typeof b<c,>;",
    });
}

test "a type is readable where only its meaning is refused" {
    try expect_readable(true, &.{
        "type T = import(1);",
        "type T = import(\"a\", { assert: { \"resolution-mode\": \"import\" } });",
        "let a: unique symbol;",
        "let a: unique symbol[];",
        "let a: unique symbol.b;",
        "type T = unique string;",
        "type T = [a?, b];",
        "type T = [...a[], b?];",
        "type T = [...a[], ...b[]];",
        "type T = [...a: 1];",
        "type T = [a?: b, c: d];",
        "type T<a = 1, b> = 1;",
        "type T<in a> = 1;",
        "type T<out a> = 1;",
        "type T = [a, b][-1];",
        "let a: if.b;",
        "let a: class.b.c;",
        "interface I extends string {}",
        "interface I extends undefined {}",
        "class C implements number {}",
        "import type a = b.c;",
        "export import type a = b.c;",
        "import type { type a } from \"a\";",
        "export type { type a } from \"a\";",
        "import type a from \"a\" with { \"type\": \"json\" };",
    });

    try expect_readable(false, &.{
        "type T = [...a?: b[]];",
        "type T = import(\"a\", { width: { \"resolution-mode\": \"import\" } });",
        "function f<in a>() {}",
        "type T<in in a> = 1;",
        "type T<out in a> = 1;",
        "let a: function.b;",
        "interface I extends void {}",
        "interface I extends {} {}",
        "import type a = b.c, d;",
    });
}

test "a comma in a jsx expression and an assertion in a module file stay readable" {
    try expect_readable_in(.tsx, true, &.{
        "<a>{b, c}</a>;",
        "<a b={b, c} />;",
        "<a>{b, c, d}</a>;",
        "const f = (a = <b>{c, d}</b>) => a;",
        "const f = async (a = <b>{c, d}</b>) => a;",
        "const f = ({ a = <b>{c, d}</b> }) => a;",
        "const f = a ? (b = <c>{d, e}</c>) => h : g;",
        "const f = a ? (b = <c>{d, e}</c>) : g => h;",
        "const f = (a = () => (b = <c>{d, e}</c>) => b) => a;",
        "const a = `${(b = <c>{d, e}</c>) => b}`;",
        "f(<b>{c, d}</b>);",
    });

    try expect_readable_in(.tsx, false, &.{
        "<a>{,b}</a>;",
        "<a>{b,}</a>;",
        "(<c>{d, e}</c>) => a;",
        "const f = (a = <b>{, d}</b>) => a;",
        "const f = (a = <b>{c, d}</b>, a) => a;",
        "<a<string,> />;",
    });

    try expect_readable_in(.mts, true, &.{
        "<T>(a: T) => a;",
        "<a>b;",
    });

    try expect_readable_in(.cts, true, &.{
        "<T>(a: T) => a;",
        "<a>b;",
    });
}

test "a checked name, super, or decorator leaves no error where the compiler has none" {
    try expect_offsets(&.{
        .{ .source = "{ function X(): void; async function X() {} }" },
        .{ .source = "{ function X(): void; function* X() {} }" },
        .{ .source = "const o = { m() { super.x; } };" },
        .{ .source = "@a!.b class C {}" },
        .{ .source = "function f() { return new.target; }" },
        .{ .source = "@a.b() class C {}" },
        .{ .source = "import type = b.c;" },
        .{ .source = "import type a = require(\"a\");" },
        .{ .source = "export import type a = require(\"a\");" },
        .{ .source = "const a: unique symbol = b;" },
        .{ .source = "type T = readonly symbol[];" },
        .{ .source = "export @d class C {}" },
        .{ .source = "@d export class C {}" },
    });
}

test "a unique type is refused at an operand other than symbol" {
    try expect_offsets(&.{
        .{ .offset = 14, .source = "let a: unique symbol[];" },
        .{ .offset = 14, .source = "let a: unique symbol[][];" },
        .{ .offset = 14, .source = "let a: unique symbol[\"b\"];" },
        .{ .offset = 14, .source = "let a: unique symbol.b;" },
        .{ .offset = 14, .source = "let a: unique string;" },
        .{ .offset = 14, .source = "let a: unique string[];" },
        .{ .offset = 14, .source = "let a: unique [string];" },
        .{ .offset = 14, .source = "let a: unique (symbol);" },
        .{ .offset = 16, .source = "type T = unique readonly symbol[];" },
        .{ .offset = 16, .source = "type T = unique unique symbol;" },
        .{ .offset = 24, .source = "declare const a: unique symbol[];" },
        .{ .offset = 9, .source = "type T = unique symbol;" },
        .{ .offset = 9, .source = "type T = readonly unique symbol[];" },
    });
}

test "a directive comment silences the line below it" {
    try expect_offsets(&.{
        .{ .source = "export const x = {\n    /* @ts-ignore */ a: 1,\n    end: /\\1/,\n};" },
        .{ .source = "export const x = {\n    /* @ts-expect-error */ b: 2,\n    end: /\\1/,\n};" },
        .{ .source = "/**\n * @ts-ignore */\nexport const x = /\\1/;" },
        .{ .source = "// @ts-ignore\n// note\nexport const x = /\\1/;" },
        .{ .source = "// @ts-ignore\n\n\nexport const x = /\\1/;" },
        .{ .source = "export const y = 1; // @ts-ignore\nexport const x = /\\1/;" },
        .{ .source = "// @ts-nocheck\nexport const x = /\\1/;" },
        .{ .source = "// @ts-nocheck note\nexport const x = /\\1/;" },
        .{ .source = "// @ts-nocheck: note\nexport const x = /\\1/;" },
        .{ .source = "// @TS-NOCHECK\nexport const x = /\\1/;" },
        .{ .source = "/// @ts-nocheck\nexport const x = /\\1/;" },
        .{ .source = "// @ts-check\n// @ts-nocheck\nexport const x = /\\1/;" },
        .{ .source = "// a\n// @ts-nocheck\nexport const x = /\\1/;" },
        .{ .source = "#!/usr/bin/env node\n// @ts-nocheck\nexport const x = /\\1/;" },
        .{ .source = "//@ts-ignore\nexport const x = /\\1/;" },
        .{ .source = "/// @ts-ignore\nexport const x = /\\1/;" },
        .{ .source = "//// @ts-ignore\nexport const x = /\\1/;" },
        .{ .source = "// @ts-ignorefoo\nexport const x = /\\1/;" },
        .{ .source = "/*@ts-ignore*/\nexport const x = /\\1/;" },
        .{ .source = "export const x =\n    // @ts-ignore\n    /\\1/;" },
        .{ .source = "// @ts-ignore\\r\nexport const x = /\\1/;" },
        .{ .offset = 16, .source = "// @ts-ignore\\r\n\\r\nexport const x = /\\1/;" },
        .{ .source = "// @ts-ignore\nconst x = 1; x = 2;" },
        .{ .source = "const x = 1;\n// @ts-ignore\nx = 2;" },
        .{ .source = "const x = 1;\n// @ts-expect-error\nx = 2;" },
        .{ .source = "// @ts-nocheck\nconst x = 1; x = 2;" },
        .{ .source = "// @ts-ignore\ntype A = A;" },
        .{ .source = "// @ts-ignore\nclass C { get x() {} }" },
        .{ .source = "class C {\n// @ts-ignore\nget x() {} }" },
        .{ .source = "// @ts-ignore\nfunction f(): number {}" },
        .{ .offset = 29, .source = "// @ts-ignore\nfunction f(\n): number {}" },
        .{ .offset = 22, .source = "// @ts-ignore\nlet x = ;" },
        .{ .offset = 23, .source = "// @ts-nocheck\nlet x = ;" },
        .{ .source = "// @ts-ignore\nenum E { 1 }" },
        .{ .source = "// @ts-ignore\nclass C { abstract x: 1; }" },
        .{ .source = "// @ts-ignore\ndeclare const x = 1 + 1;" },
        .{ .source = "// @ts-ignore\nclass C { constructor(): number {} }" },
        .{ .source = "// @ts-ignore\nif (/a/) {}" },
        .{ .source = "// @ts-ignore\nif (x) ;" },
        .{ .offset = 39, .source = "// @ts-ignore\nexport default interface { }" },
        .{ .source = "// @ts-ignore\nfunction f(a?, b) {}" },
        .{ .source = "// @ts-ignore\nfunction f(a? = 1) {}" },
        .{ .source = "// @ts-ignore\nclass C { readonly readonly x: 1 }" },
        .{ .source = "// @ts-ignore\nclass C { static public x: 1 }" },
        .{ .source = "// @ts-ignore\nlet x!;" },
        .{ .source = "// @ts-ignore\nlet x! = 1;" },
        .{ .source = "// @ts-ignore\nimport type A, { B } from \"a\";" },
        .{ .source = "// @ts-ignore\ntype T = [a: 1, ...b?: 2];" },
        .{ .source = "// @ts-ignore\ntype T = [...a: 1, b?: 2, c: 3];" },
    });
}

test "a circular alias, constant, or property ends in the answer of the compiler" {
    try expect_offsets(&.{
        .{ .offset = 15, .source = "interface I { [x: I[\"a\"]]: any; a: I[\"a\"] }" },
        .{ .offset = 39, .source = "type A = { a: A[\"a\"] }; interface I { [x: A[\"a\"]]: any }" },
        .{
            .offset = 7,
            .source = "type A<in T> = B<T>; type B<T> = C<{ x: T }, T>; type C<U, V> = V;",
        },
        .{ .offset = 25, .source = "function f<T>() { type A<in U> = T; }" },
        .{ .offset = 25, .source = "function f<T>() { type A<in U> = B; type B = T; }" },
        .{ .source = "type A<out T> = B<T>; type B<T> = { a: T; b: A<T> };" },
        .{ .source = "enum E { a = 1, b = a, c = b } const o = { [E.c]: 1, 2: 2 };" },
        .{ .offset = 53, .source = "enum E { a = 1, b = a, c = b } const o = { [E.c]: 1, 1: 2 };" },
    });
}

test "a loop variable may not take the name of a global value in a script" {
    try expect_offsets(&.{
        .{ .offset = 9, .source = "for (var globalThis in {}) {}" },
        .{ .offset = 9, .source = "for (var globalThis of []) {}" },
        .{ .offset = 9, .source = "for (var undefined of []) {}" },
        .{ .offset = 11, .source = "for (var { globalThis } of [] as any) {}" },
        .{ .offset = 10, .source = "for (var [globalThis] of [] as any) {}" },
        .{ .offset = 14, .source = "for (var { a: undefined } of [] as any) {}" },
        .{ .offset = 11, .source = "{ for (var globalThis in {}) {} }" },
        .{ .offset = 16, .source = "if (1) for (var globalThis of []) {}" },
        .{ .source = "for (let globalThis in {}) {}" },
        .{ .source = "for (const globalThis of []) {}" },
        .{ .source = "for (let undefined in {}) {}" },
        .{ .source = "function f() { for (var globalThis in {}) {} }" },
        .{ .source = "for (var globalThis in {}) {} export {};" },
        .{ .source = "namespace N { for (var globalThis in {}) {} }" },
        .{ .source = "class C { static { for (var globalThis in {}) {} } }" },
    });
}

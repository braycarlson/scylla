const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Dialect = @import("dialect.zig").Dialect;
const EventsType = @import("../tree.zig").EventsType;
const Goal = @import("dialect.zig").Goal;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const relex = @import("relex.zig");
const Events = EventsType(Kind);
const Tree = TreeType(Kind);
const diagnostic_count_max: u32 = 1 << 7;
const offset_none: u32 = std.math.maxInt(u32);
const token_count_max: u32 = 1 << 13;

const Case = struct {
    ambient: bool = false,
    file: File = .typescript,
    offset: ?u32 = null,
    source: []const u8,
};

const Listed = struct {
    ambient: bool = false,
    offsets: []const u32,
    source: []const u8,
};

const File = enum {
    cts,
    javascript,
    mts,
    tsx,
    typescript,
};

const Machine = struct {
    events: Events,
    parser: Parser,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    fn create(gpa: std.mem.Allocator) !*Machine {
        const machine = try gpa.create(Machine);
        errdefer gpa.destroy(machine);

        try machine.events.init(gpa, token_count_max * 4);
        errdefer machine.events.deinit(gpa);

        machine.raw = try .init(gpa, token_count_max);
        errdefer machine.raw.deinit(gpa);

        machine.tokens = try .init(gpa, token_count_max);
        errdefer machine.tokens.deinit(gpa);

        machine.tree = try .init(gpa, .{
            .diagnostic_count_max = diagnostic_count_max,
            .node_count_max = token_count_max * 2,
        });

        assert(machine.raw.capacity() == token_count_max);
        assert(machine.tokens.items.capacity() == token_count_max);

        return machine;
    }

    fn destroy(machine: *Machine, gpa: std.mem.Allocator) void {
        assert(machine.raw.capacity() == token_count_max);
        assert(machine.tokens.items.capacity() == token_count_max);

        machine.tree.deinit(gpa);
        machine.tokens.deinit(gpa);
        machine.raw.deinit(gpa);
        machine.events.deinit(gpa);
        gpa.destroy(machine);
    }

    fn offset_first(machine: *Machine, case: *const Case) !u32 {
        assert(case.source.len > 0);
        assert(case.source.len <= std.math.maxInt(u32));

        const goal: ?Goal = switch (case.file) {
            .cts => .commonjs,
            .mts => .module,
            .javascript, .typescript, .tsx => null,
        };

        const dialect: Dialect = switch (case.file) {
            .javascript => .javascript,
            .tsx => .tsx,
            .cts, .mts, .typescript => .typescript,
        };

        const structure = try relex.build_options(
            &machine.parser,
            case.source,
            .{ .raw = &machine.raw, .tokens = &machine.tokens },
            &machine.events,
            &machine.tree,
            .{
                .ambient = case.ambient,
                .dialect = dialect,
                .goal = goal,
                .module_extension = goal != null,
            },
        );

        try std.testing.expect(structure == .complete);

        const diagnostics = machine.tree.diagnostic_slice();
        var offset = offset_none;

        for (diagnostics) |held| offset = @min(offset, held.span.offset);

        assert(offset <= case.source.len or diagnostics.len == 0);

        return offset;
    }
};

pub fn expect_offsets(cases: []const Case) !void {
    assert(cases.len > 0);
    assert(cases.len <= std.math.maxInt(u32));

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (cases) |*case| {
        const offset = try machine.offset_first(case);

        std.testing.expectEqual(case.offset orelse offset_none, offset) catch |err| {
            std.debug.print("\ncase failed: `{s}`\n", .{case.source});

            return err;
        };
    }
}

fn expect_every_offset(cases: []const Listed) !void {
    assert(cases.len > 0);
    assert(cases.len <= std.math.maxInt(u32));

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (cases) |*case| {
        errdefer std.debug.print("\ncase failed: `{s}`\n", .{case.source});

        const first = try machine.offset_first(&.{
            .ambient = case.ambient,
            .source = case.source,
        });

        const diagnostics = machine.tree.diagnostic_slice();

        try std.testing.expectEqual(case.offsets.len, diagnostics.len);

        if (case.offsets.len == 0) continue;

        try std.testing.expectEqual(case.offsets[0], first);

        for (diagnostics) |held| {
            try std.testing.expect(std.mem.findScalar(u32, case.offsets, held.span.offset) != null);
        }
    }
}

pub fn expect_readable(readable: bool, sources: []const []const u8) !void {
    assert(sources.len > 0);
    assert(sources.len <= std.math.maxInt(u32));

    try expect_readable_in(.typescript, readable, sources);
}

pub fn expect_readable_in(file: File, readable: bool, sources: []const []const u8) !void {
    assert(sources.len > 0);
    assert(sources.len <= std.math.maxInt(u32));

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (sources) |source| {
        const offset = try machine.offset_first(&.{ .file = file, .source = source });
        const refusal = Diagnostic.syntax_error_first(machine.tree.diagnostic_slice());
        const agrees = offset != offset_none and readable == (refusal == null);

        std.testing.expect(agrees) catch |err| {
            std.debug.print("\ncase failed: `{s}`\n", .{source});

            return err;
        };
    }
}

test "type errors never fill the list or hide a syntax error behind them" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for ([_][]const u8{ "/\\1/;\n", "<a>{b, c}</a>;\n" }) |repeated| {
        var source: std.ArrayList(u8) = .empty;
        defer source.deinit(gpa);

        for (0..diagnostic_count_max * 2) |_| try source.appendSlice(gpa, repeated);

        _ = try machine.offset_first(&.{ .file = .tsx, .source = source.items });

        const semantic = machine.tree.diagnostic_slice();

        try std.testing.expectEqual(diagnostic_count_max - 1, semantic.len);
        try std.testing.expectEqual(null, Diagnostic.syntax_error_first(semantic));

        const offset = source.items.len + "const b = 1; const ".len;

        try source.appendSlice(gpa, "const b = 1; const b = 1;\n");

        _ = try machine.offset_first(&.{ .file = .tsx, .source = source.items });

        const refusal = Diagnostic.syntax_error_first(machine.tree.diagnostic_slice()).?;

        try std.testing.expectEqual(offset, refusal.span.offset);
        try std.testing.expectEqual(.duplicate_declaration, refusal.kind);
    }
}

test "a type error and a syntax error at one place refuse the file" {
    try expect_readable(true, &.{"declare namespace N { export default 1; }"});

    try expect_readable(false, &.{
        "class C { constructor(readonly { a }, private { b }) {} }",
        "export { X, X };",
    });
}

test "a fault in a file without types refuses the file" {
    try expect_readable_in(.javascript, false, &.{
        "@a[0] class C {}",
        "class C { #a(); #a(); }",
        "class C { #constructor(); }",
        "class C { *constructor(); }",
        "class C { async constructor(); }",
        "class C { constructor(); constructor(); }",
        "class C { constructor(a, a); }",
        "class C { get constructor(); }",
        "class C { m() { super(); } }",
        "class C { static async prototype(); }",
        "class C { static prototype(); }",
        "export function f(); export function f() {}",
        "export { missing };",
        "function f() {} function f();",
        "function f(); function f() {}",
        "function f(); var f = 1;",
        "function f(a, a);",
        "new.target;",
        "switch (1) { case 1: function f(); class f {} }",
        "{ function f(); function f() {} }",
    });
}

test "duplicate declarations are reported at the later name" {
    try expect_offsets(&.{
        .{ .offset = 17, .source = "class A {} class A {}" },
        .{ .offset = 17, .source = "class A {} class A {} class A {}" },
        .{ .offset = 17, .source = "type T = 1; type T = 2;" },
        .{ .offset = 31, .source = "export class A {} export class A {}" },
        .{ .offset = 22, .source = "type T = 1; interface T {}" },
        .{ .offset = 20, .source = "interface T {} type T = 1;" },
        .{ .offset = 16, .source = "enum E {} class E {}" },
        .{ .offset = 16, .source = "class E {} enum E {}" },
        .{ .offset = 16, .source = "class E {} type E = 1;" },
        .{ .offset = 20, .source = "interface I {} enum I {}" },
        .{ .offset = 25, .source = "function f() {} function f() {}" },
        .{ .offset = 25, .source = "function f() {} function f() {} function f() {}" },
        .{ .offset = 22, .source = "function f() {} class f {}" },
        .{ .offset = 20, .source = "class f {} function f() {}" },
        .{ .offset = 20, .source = "function f() {} let f;" },
        .{ .offset = 16, .source = "let f; function f() {}" },
        .{ .offset = 16, .source = "var f; function f() {}" },
        .{ .offset = 20, .source = "function f() {} var f;" },
        .{ .offset = 19, .source = "{ class A {} class A {} }" },
        .{ .offset = 19, .source = "{ type T = 1; type T = 2; }" },
        .{ .offset = 38, .source = "switch (1) { case 1: type T = 1; type T = 2; }" },
        .{ .offset = 46, .source = "switch (1) { case 1: type T = 1; case 2: type T = 2; }" },
        .{ .offset = 46, .source = "switch (1) { case 1: class T {} case 2: class T {} }" },
        .{ .offset = 32, .source = "function g() { type T = 1; type T = 2; }" },
        .{ .offset = 25, .source = "() => { type T = 1; type T = 2; }" },
        .{ .offset = 36, .source = "class C { static { type T = 1; type T = 2; } }" },
        .{ .offset = 22, .source = "enum E {A} const enum E {B}" },
        .{ .source = "const enum E {A} const enum E {B = 1}" },
        .{ .offset = 19, .source = "enum E {A} enum E {B}" },
        .{ .offset = 19, .source = "enum E {A} enum E {A = 1}" },
        .{ .offset = 19, .source = "enum E {A} enum E {B} enum E {C}" },
        .{ .offset = 11, .source = "let a; let a;" },
        .{ .offset = 13, .source = "let a; const a = 1; var a;" },
        .{ .source = "var a; var a;" },
        .{ .offset = 22, .source = "class \\u0041 {} class A {}" },
        .{ .offset = 17, .source = "type A = 1; type \\u0041 = 2;" },
        .{ .offset = 22, .source = "if (1) { var a; } let a;" },
        .{ .source = "import {a} from \"x\"; let a;" },
        .{ .source = "import {a} from \"x\"; interface a {}" },
        .{ .source = "import {a} from \"x\"; type a = 1;" },
        .{ .offset = 29, .source = "import {a} from \"x\"; import {a} from \"y\";" },
        .{ .offset = 28, .source = "import {a} from \"x\"; import a = b.c;" },
        .{ .source = "import {type a} from \"x\"; let a;" },
        .{ .source = "import {a} from \"x\"; class a {}" },
        .{ .source = "import {a} from \"x\"; declare class a {}" },
        .{ .ambient = true, .offset = 33, .source = "declare class A {} declare class A {}" },
        .{ .ambient = true, .offset = 30, .source = "declare let a: 1; declare let a: 1;" },
        .{ .ambient = true, .offset = 18, .source = "declare let a: 1, a: 2;" },
        .{ .ambient = true, .offset = 32, .source = "declare const a: 1; declare var a: 2;" },
        .{ .ambient = true, .source = "export {}; declare function f(): void; declare class f {}" },
        .{ .offset = 39, .source = "declare namespace N { class A {} class A {} }" },
        .{ .offset = 46, .source = "declare namespace N { class A {} export class A {} }" },
        .{ .offset = 43, .source = "declare namespace N { let a: 1; export let a: 1; }" },
        .{ .offset = 18, .source = "namespace N { let a; export let a; }" },
        .{ .offset = 18, .source = "namespace N { let a; export let a; export {} }" },
        .{ .offset = 20, .source = "namespace N { class A {} export class A {} }" },
        .{ .offset = 31, .source = "namespace N { export interface A {} interface A {} }" },
        .{ .offset = 26, .source = "namespace N { export type A = 1; interface A {} }" },
        .{ .source = "namespace N { export const A = 1; interface A {} }" },
        .{ .offset = 12, .source = "export type A = 1; type A = 1;" },
        .{ .source = "export type A = 1; const A = 1;" },
        .{ .source = "export const A = 1; type A = 1;" },
        .{ .offset = 13, .source = "export class A {} interface A {}" },
        .{ .offset = 13, .source = "export class A {} namespace A { let x }" },
        .{ .source = "export class A {} namespace A { type x = 1 }" },
        .{ .offset = 17, .source = "export interface A {} export default interface A {}" },
        .{ .source = "export default interface A {} export default interface A {}" },
        .{ .offset = 10, .source = "interface A {} export default interface A {}" },
        .{ .offset = 25, .source = "export default interface A {} interface A {}" },
        .{ .offset = 21, .source = "export default class A {} interface A {}" },
        .{ .offset = 21, .source = "export default class A {} class A {}" },
        .{ .offset = 24, .source = "export default function f() {} namespace f { let x }" },
        .{ .offset = 21, .source = "export default class A {} type A = 1;" },
    });
}

test "a namespace merges by the state of its body" {
    try expect_offsets(&.{
        .{ .offset = 23, .source = "const E = 1; namespace E { const enum A {B} }" },
        .{ .offset = 17, .source = "let x; namespace x { export const enum A {B} }" },
        .{ .offset = 17, .source = "var x; namespace x { export const enum A {B} }" },
        .{ .source = "namespace N { const enum E {A} } class N {}" },
        .{ .source = "namespace N { const enum E {A} } function N() {}" },
        .{ .source = "namespace N { export interface I {} } const N = 1;" },
        .{ .source = "namespace N { export interface I {} } let N = 1; function g() {}" },
        .{ .offset = 10, .source = "namespace N { let x } class N {}" },
        .{ .offset = 10, .source = "namespace N { let x } function N() {}" },
        .{ .source = "class N {} namespace N { let x }" },
        .{ .source = "namespace N { let x } declare class N {}" },
        .{ .source = "declare namespace N { let x } class N {}" },
        .{ .offset = 10, .source = "namespace N { export import a = b; } class N {}" },
        .{ .offset = 10, .source = "namespace N { ; } class N {}" },
        .{ .offset = 10, .source = "namespace N { declare const x: 1; } class N {}" },
        .{ .offset = 42, .source = "namespace N { declare const x: 1; } const N = 1;" },
        .{ .source = "namespace N { let x } enum N {}" },
        .{ .offset = 33, .source = "namespace N { let x } const enum N {}" },
        .{ .source = "namespace N {} const enum N {}" },
        .{ .source = "enum N {} namespace N { let x }" },
        .{ .source = "namespace N { let x } type N = 1;" },
        .{ .source = "namespace N { let x } interface N {}" },
        .{ .source = "import N = require(\"x\"); namespace N {}" },
        .{ .offset = 23, .source = "import N = A.B; import N = A.C;" },
        .{ .source = "import { N } from \"x\"; namespace N { let x }" },
        .{ .offset = 48, .source = "namespace N { export const enum E { A } } const N = 1;" },
        .{ .offset = 46, .source = "namespace N { export const enum E { A } } var N;" },
        .{ .offset = 39, .source = "namespace N { const enum E { A } } let N = 1;" },
        .{
            .offset = 57,
            .source = "namespace N { namespace M { const enum E { A } } } const N =" ++
                " 1;",
        },
        .{
            .offset = 57,
            .source = "declare namespace N { const enum E { A } } declare const N: " ++
                "number;",
        },
        .{ .offset = 42, .source = "namespace N { export enum E { A } } const N = 1;" },
        .{ .source = "namespace N { type A = 1; } var N;" },
        .{ .offset = 49, .source = "namespace N { declare const enum E { A } } const N = 1;" },
        .{ .offset = 23, .source = "const N = 1; namespace N { const enum E { A } }" },
        .{ .source = "namespace N { const enum E { A } } class N {}" },
        .{ .source = "namespace N { const enum E { A } } function N() {}" },
        .{ .source = "namespace N { const enum E { A } } import { N } from \"m\";" },
        .{ .source = "import { N } from \"m\"; namespace N { export type F = 1; }" },
    });
}

test "the exports of one namespace are compared across its bodies" {
    try expect_every_offset(&.{
        .{
            .offsets = &.{61},
            .source = "namespace C { export type D = 1; } namespace C { export type " ++
                "D = 2; }",
        },
        .{
            .offsets = &.{},
            .source = "namespace C { export type D = 1; } namespace C { export let " ++
                "D: any; }",
        },
        .{
            .offsets = &.{},
            .source = "namespace C { export type D = 1; } namespace C { type D = 2; " ++
                "}",
        },
        .{
            .offsets = &.{60},
            .source = "namespace C { export let D: any; } namespace C { export var " ++
                "D: any; }",
        },
        .{
            .offsets = &.{},
            .source = "namespace C { export var D: any; } namespace C { export var " ++
                "D: any; }",
        },
        .{
            .offsets = &.{},
            .source = "namespace C { export class D {} } namespace C { export " ++
                "interface D {} }",
        },
        .{
            .offsets = &.{61},
            .source = "namespace C { export class D {} } namespace C { export class " ++
                "D {} }",
        },
        .{
            .offsets = &.{64},
            .source = "namespace C { export interface D {} } namespace C { export " ++
                "type D = 1; }",
        },
        .{
            .offsets = &.{},
            .source = "namespace C { export enum D { a } } namespace C { export enum " ++
                "D { b = 1 } }",
        },
        .{
            .offsets = &.{66},
            .source = "namespace C { export enum D { a } } namespace C { export enum " ++
                "D { b } }",
        },
        .{
            .offsets = &.{66},
            .source = "namespace C { export enum D { a } } namespace C { export enum " ++
                "D { a = 1 } }",
        },
        .{
            .offsets = &.{68},
            .source = "namespace C { export enum D { a } } namespace C { export " ++
                "const enum D { b = 1 } }",
        },
        .{
            .offsets = &.{69},
            .source = "namespace C { export function D() {} } namespace C { export " ++
                "function D() {} }",
        },
        .{
            .offsets = &.{66},
            .source = "namespace C { export function D() {} } namespace C { export " ++
                "class D {} }",
        },
        .{
            .offsets = &.{31},
            .source = "namespace C { export namespace D { let x; } } namespace C { " ++
                "export class D {} }",
        },
        .{
            .offsets = &.{},
            .source = "namespace C { export class D {} } namespace C { export " ++
                "namespace D { let x; } }",
        },
        .{
            .offsets = &.{104},
            .source = "namespace C { export namespace D { export let x: any; } } " ++
                "namespace C { export namespace D { export let x: any; } }",
        },
        .{
            .offsets = &.{72},
            .source = "namespace C { export interface D<T> {} } namespace C { export " ++
                "interface D<U> {} }",
        },
        .{
            .offsets = &.{},
            .source = "namespace C { export interface D { p: 1 } } namespace C { " ++
                "export interface D { p: 2 } }",
        },
        .{
            .offsets = &.{},
            .source = "namespace C { export interface D { p: 1 } } namespace C { " ++
                "export interface D { q: 2 } }",
        },
        .{
            .offsets = &.{},
            .source = "namespace C { export import D = A.B; } namespace C { export " ++
                "type D = 1; }",
        },
        .{
            .offsets = &.{67},
            .source = "namespace C { export import D = A.B; } namespace C { export " ++
                "import D = A.B; }",
        },
        .{
            .offsets = &.{ 76, 111 },
            .source = "namespace C { export type D = 1; } namespace C {} namespace C " ++
                "{ export type D = 2; } namespace C { export type D = 3; }",
        },
        .{
            .offsets = &.{84},
            .source = "namespace A.C { export type D = 1; } namespace A { export " ++
                "namespace C { export type D = 2; } }",
        },
        .{
            .offsets = &.{},
            .source = "namespace A.C { export type D = 1; } namespace A { namespace " ++
                "C { export type D = 2; } }",
        },
        .{
            .offsets = &.{54},
            .source = "namespace A.C.E { let x; } namespace A.C { export let E: any; " ++
                "}",
        },
        .{
            .offsets = &.{63},
            .source = "declare namespace C { type D = 1; } declare namespace C { " ++
                "type D = 2; }",
        },
        .{
            .offsets = &.{},
            .source = "declare namespace C { type D = 1; } namespace C { type D = 2; " ++
                "}",
        },
        .{
            .offsets = &.{},
            .source = "declare namespace C { type D = 1; export {}; } declare " ++
                "namespace C { type D = 2; }",
        },
        .{
            .offsets = &.{},
            .source = "declare namespace C { type D = 1; } declare namespace C { " ++
                "import D = A.B; }",
        },
        .{
            .offsets = &.{61},
            .source = "declare module \"x\" { type D = 1; } declare module \"x\" { " ++
                "type D = 2; }",
        },
        .{
            .offsets = &.{},
            .source = "declare module \"x\" { type D = 1; } declare module \"y\" { " ++
                "type D = 2; }",
        },
        .{
            .offsets = &.{53},
            .source = "declare global { type D = 1; } declare global { type D = 2; } " ++
                "export {};",
        },
        .{
            .offsets = &.{59},
            .source = "declare global { let D: any; } declare global { export let D: " ++
                "any; } export {};",
        },
        .{
            .offsets = &.{},
            .source = "declare global { interface D { a: 1 } } declare global { " ++
                "interface D { b: 1 } } export {};",
        },
        .{
            .offsets = &.{38},
            .source = "enum C { D } namespace C { export let D: any; " ++
                "}",
        },
        .{ .offsets = &.{}, .source = "enum C { D } namespace C { export let E: any; }" },
        .{
            .offsets = &.{ 17, 52 },
            .source = "export namespace C { export type D = 1; } namespace C { " ++
                "export type D = 2; }",
        },
        .{
            .offsets = &.{},
            .source = "namespace A { export namespace C { export type D = 1; } } " ++
                "namespace B { export namespace C { export type D = 1; } }",
        },
        .{
            .offsets = &.{ 23, 45 },
            .source = "namespace C { function D(): void; export let D: any; " ++
                "}",
        },
        .{
            .offsets = &.{ 25, 42 },
            .source = "namespace C { export let D: any; function D() {} " ++
                "}",
        },
        .{
            .offsets = &.{},
            .source = "declare namespace C { import D = A.B; export import D = A.B; " ++
                "}",
        },
        .{
            .offsets = &.{68},
            .source = "namespace A.C.E.F { export let x: any; } namespace A.C { " ++
                "export let E: any; }",
        },
        .{
            .offsets = &.{68},
            .source = "namespace A.C.E { export let x: any; } namespace A.C.E { " ++
                "export let x: any; }",
        },
        .{
            .offsets = &.{22},
            .source = "let A: any; namespace A.B.C { export let x: any; " ++
                "}",
        },
        .{
            .offsets = &.{ 45, 85, 115 },
            .source = "namespace C { export let D: any; export type D = 1; } " ++
                "namespace C { export namespace D { let x; } export interface D {} }",
        },
        .{
            .offsets = &.{51},
            .source = "export {}; declare global { export let D: any; var D: any; " ++
                "interface D {} }",
        },
        .{
            .offsets = &.{ 35, 50 },
            .source = "declare module \"x\" { namespace B { declare module \"x\" { " ++
                "export type D = 1; } } export type D = 1; }",
        },
    });
}

test "merged declarations agree on type parameters" {
    try expect_offsets(&.{
        .{ .offset = 28, .source = "interface I<T> {} interface I<U> {}" },
        .{ .offset = 28, .source = "interface I<T> {} interface I {}" },
        .{ .offset = 25, .source = "interface I {} interface I<T> {}" },
        .{ .source = "interface I<T = 1> {} interface I {}" },
        .{ .source = "interface I<T> {} interface I<T, U = 1> {}" },
        .{ .offset = 28, .source = "interface I<T> {} interface I<T, U> {}" },
        .{
            .offset = 43,
            .source = "interface I<T extends string> {} interface I<T extends numbe" ++
                "r> {}",
        },
        .{ .source = "interface I<T extends string> {} interface I<T> {}" },
        .{ .source = "interface I<T extends string> {} interface I<T extends string> {}" },
        .{
            .offset = 40,
            .source = "interface I<T extends \"a\"> {} interface I<T extends " ++
                "\"b\"> {}",
        },
        .{ .source = "interface I<T extends \"a\"> {} interface I<T extends 'a'> {}" },
        .{
            .offset = 40,
            .source = "interface I<T extends \"a\"> {} interface I<T extends string" ++
                "> {}",
        },
        .{ .source = "interface I<T extends 1> {} interface I<T extends 1.0> {}" },
        .{
            .offset = 44,
            .source = "interface I<T extends unknown> {} interface I<T extends stri" ++
                "ng> {}",
        },
        .{
            .offset = 40,
            .source = "interface I<T extends any> {} interface I<T extends string> " ++
                "{}",
        },
        .{
            .offset = 43,
            .source = "interface I<T extends object> {} interface I<T extends {}> {" ++
                "}",
        },
        .{
            .offset = 41,
            .source = "interface I<T extends null> {} interface I<T extends undefin" ++
                "ed> {}",
        },
        .{ .offset = 37, .source = "interface I<T = string> {} interface I<T = number> {}" },
        .{ .source = "interface I<T = string> {} interface I<T> {}" },
        .{ .offset = 24, .source = "class I<T> {} interface I<U> {}" },
        .{ .source = "class I<T> {} interface I<T> {}" },
        .{ .offset = 24, .source = "class I<T> {} interface I {}" },
        .{ .source = "interface I<\\u0054> {} interface I<T> {}" },
        .{ .offset = 49, .source = "declare module \"m\" { interface I<T> {} interface I<U> {} }" },
        .{ .source = "interface I<T> {} { interface I<U> {} }" },
        .{
            .offset = 43,
            .source = "interface I<T extends string> {} interface I<T extends numbe" ++
                "r> {} interface I<T extends string> {}",
        },
        .{
            .offset = 53,
            .source = "interface I<T> {} interface I<T, U = 1> {} interface I<T, V " ++
                "= 1> {}",
        },
        .{ .offset = 28, .source = "interface I<T> {} interface I<U> {} interface I<T> {}" },
        .{ .source = "interface I<T extends (string)> {} interface I<T extends string> {}" },
        .{
            .offset = 41,
            .source = "interface I<T extends true> {} interface I<T extends false> " ++
                "{}",
        },
        .{ .offset = 39, .source = "interface I<T extends -1> {} interface I<T extends 1> {}" },
        .{ .offset = 40, .source = "interface I<T extends \"1\"> {} interface I<T extends 1> {}" },
        .{ .source = "interface I<T extends 1n> {} interface I<T extends 1n> {}" },
        .{ .source = "interface I<T extends undefined> {} interface I<T extends undefined> {}" },
        .{ .source = "interface I<T extends `a`> {} interface I<T extends \"a\"> {}" },
        .{ .source = "interface I<T extends {}> {} interface I<T extends {}> {}" },
        .{ .source = "interface I<T extends string[]> {} interface I<T extends string[]> {}" },
        .{ .source = "interface I<T extends null> {} interface I<T extends null> {}" },
    });
}

test "merged declarations agree on their members" {
    try expect_offsets(&.{
        .{ .offset = 44, .source = "interface I { readonly a: 1 } interface I { a: 1 }" },
        .{ .offset = 36, .source = "interface I { a?: 1 } interface I { a: 1 }" },
        .{ .source = "interface I { a: 1 } interface I { a: 1 }" },
        .{
            .offset = 58,
            .source = "interface I { a?: 1; readonly b: 1 } interface I { a?: 1; b:" ++
                " 1 }",
        },
        .{ .offset = 38, .source = "interface I { \"a\"?: 1 } interface I { a: 1 }" },
        .{ .offset = 32, .source = "class C { a?: 1 } interface C { a: 1 }" },
        .{ .offset = 41, .source = "class C { readonly a = 1 } interface C { a: 1 }" },
        .{ .offset = 40, .source = "class C { private a = 1 } interface C { a: number }" },
        .{ .offset = 42, .source = "class C { protected a = 1 } interface C { a: number }" },
        .{ .source = "class C { public a = 1 } interface C { a: number }" },
        .{ .source = "class C { static a = 1 } interface C { a?: number }" },
        .{ .source = "class C { declare a: 1 } interface C { a: 1 }" },
        .{ .offset = 49, .source = "abstract class C { abstract a: 1 } interface C { a: 1 }" },
        .{ .source = "class C { constructor(public a: 1) {} } interface C { a: 1 }" },
        .{
            .offset = 56,
            .source = "class C { constructor(readonly a: 1) {} } interface C { a: 1" ++
                " }",
        },
        .{
            .offset = 55,
            .source = "class C { constructor(public a?: 1) {} } interface C { a: 1 " ++
                "}",
        },
        .{ .offset = 33, .source = "class C { a() {} } interface C { a: 1 }" },
        .{ .source = "class C { a() {} } interface C { a(): void }" },
        .{ .offset = 32, .source = "class C { a = 1 } interface C { a(): void }" },
        .{ .offset = 36, .source = "interface C { a(): void } class C { a = 1 }" },
        .{ .source = "interface C { a(): void } class C { a() {} }" },
        .{ .offset = 31, .source = "interface C { a: 1 } class C { a() {} }" },
        .{ .source = "class C { get a() { return 1 as 1 } } interface C { a: 1 }" },
        .{
            .offset = 56,
            .source = "class C { get a() { return 1 as 1 } } interface C { get a():" ++
                " 1 }",
        },
        .{ .source = "class C { get a() { return 1 as 1 } } interface C { set a(v: 1) }" },
        .{ .offset = 40, .source = "interface I { a(): void } interface I { a: 1 }" },
        .{ .offset = 35, .source = "interface I { a: 1 } interface I { a(): void }" },
        .{ .offset = 40, .source = "interface I { a(): void } interface I { a?(): void }" },
        .{ .source = "interface I { get a(): 1 } interface I { a: 1 }" },
        .{ .offset = 45, .source = "interface I { get a(): 1 } interface I { get a(): 1 }" },
        .{
            .offset = 54,
            .source = "interface I { readonly [k: string]: 1 } interface I { [k: st" ++
                "ring]: 1 }",
        },
        .{ .offset = 14, .source = "interface I { 1n: 1 } interface I { readonly 1n: 1 }" },
        .{ .source = "interface I { [x]: 1 } interface I { readonly [x]: 1 }" },
        .{ .offset = 46, .source = "{ interface I { readonly a: 1 } interface I { a: 1 } }" },
        .{
            .source = "interface I { readonly a: 1 } export {}; namespace N { inter" ++
                "face I { a: 1 } }",
        },
        .{ .offset = 17, .source = "export interface I { readonly a: 1 } interface I { a: 1 }" },
        .{ .source = "class C { #a = 1 } interface C { a: 1 }" },
        .{ .offset = 29, .source = "interface I { readonly a: 1; a: 1 }" },
        .{ .offset = 50, .source = "interface I { a: 1 } interface I { a: 1; readonly a: 1 }" },
    });
}

test "overloads are followed by one implementation" {
    try expect_offsets(&.{
        .{ .offset = 10, .source = "class C { m(): void; ; m() {} }" },
        .{ .offset = 17, .source = "class C { static m(): void; ; static m() {} }" },
        .{ .offset = 10, .source = "class C { constructor(); ; constructor(x?: any) {} }" },
        .{
            .offset = 28,
            .source = "abstract class C { abstract m(): void; ; abstract m(x: any):" ++
                " void; }",
        },
        .{ .offset = 9, .source = "function f(): void; ; function f() {}" },
        .{ .source = "class C { m(): void\n; m() {} }" },
        .{ .source = "class C { ; m(): void; m() {} ; }" },
        .{ .offset = 20, .source = "class C { m(): void m() {} }" },
        .{ .source = "class C { m(): void\nm() {} }" },
        .{ .offset = 9, .source = "function f(): void;" },
        .{ .offset = 10, .source = "class C { m(): void; }" },
        .{ .offset = 9, .source = "function f(): void; let x = 1; function f() {}" },
        .{ .offset = 29, .source = "function f(): void; function g() {}" },
        .{ .offset = 10, .source = "class C { constructor(); }" },
        .{ .offset = 16, .source = "export function f(): void; function f() {}" },
        .{ .offset = 10, .source = "class C { m?(): void; m() {} }" },
        .{
            .offset = 28,
            .source = "abstract class C { abstract m(): void; x = 1; abstract m(): " ++
                "void; }",
        },
        .{ .offset = 28, .source = "class C { static m(): void; m() {} }" },
        .{ .offset = 28, .source = "class C { m(): void; static m() {} }" },
        .{ .offset = 18, .source = "class C { private m(): void; m() {} }" },
        .{ .offset = 10, .source = "class C { private constructor(); constructor() {} }" },
        .{ .offset = 29, .source = "class C { m(): void; private m(): void; m() {} }" },
        .{ .offset = 28, .source = "abstract class C { abstract m(): void; m() {} }" },
        .{ .offset = 39, .source = "abstract class C { m(): void; abstract m(): void; }" },
        .{ .offset = 26, .source = "interface I { m?(): void; m(): void }" },
        .{ .offset = 23, .source = "type T = { m?(): void; m(): void }" },
        .{ .source = "interface I { m(): void; x: 1; m(a: 1): void }" },
        .{ .offset = 30, .source = "declare class C { m?(): void; m(): void }" },
        .{ .source = "declare class C { m(): void; x: 1; m(a: 1): void }" },
        .{ .offset = 10, .source = "class C { m(): void; get m() { return 1 } }" },
        .{ .offset = 21, .source = "class C { m(): void; n() {} }" },
        .{ .offset = 10, .source = "class C { m(): void; n(): void; n() {} m() {} }" },
        .{ .offset = 32, .source = "class C { m(): void; m(): void; n() {} }" },
        .{ .source = "class C { \"m\"(): void; m() {} }" },
        .{ .source = "class C { \"\\u006d\"(): void; m() {} }" },
        .{ .source = "class C { 1(): void; \"1\"() {} }" },
        .{ .source = "class C { [x](): void; [x]() {} }" },
        .{
            .offset = 53,
            .source = "declare const x: \"a\", y: \"b\"; class C { [x](): void; [y]" ++
                "() {} }",
        },
        .{ .source = "class C { [Symbol.iterator](): any; [Symbol.iterator]() {} }" },
        .{ .source = "class C { #m(): void; #m() {} }" },
        .{ .offset = 22, .source = "class C { #m(): void; m() {} }" },
        .{ .offset = 29, .source = "function f(): void; function f(): void; f();" },
        .{ .offset = 11, .source = "{ function f(): void; }" },
        .{ .source = "{ function f(): void; function f() {} }" },
        .{ .source = "switch (1) { case 1: function f(): void; function f() {} }" },
        .{ .offset = 23, .source = "namespace N { function f(): void; export function f() {} }" },
        .{ .offset = 17, .source = "declare function f(): void; function f() {}" },
        .{
            .offset = 37,
            .source = "function f(): void; declare function f(): void; function f()" ++
                " {}",
        },
        .{ .offset = 22, .source = "class C { @dec m() {} m(): void; }" },
        .{ .source = "class C { m(): void; @dec m() {} }" },
        .{ .source = "class C { m(): void /* c */; /* d */ m() {} }" },
        .{ .source = "function f(): void; // c\nfunction f() {}" },
        .{ .offset = 17, .source = "class C { m() {} m(): void; }" },
        .{ .offset = 28, .source = "class C { m(): void; m() {} m(): void; }" },
        .{ .offset = 49, .source = "abstract class C { abstract m?(): void; abstract m(): void }" },
    });
}

test "optional methods need no implementation" {
    try expect_offsets(&.{
        .{ .source = "class A { m?(): void; static m?(): void }" },
        .{ .source = "class A { static m?(): void; m?(): void }" },
        .{ .source = "class A { m?(): void; static m() {} }" },
        .{ .source = "class A { m?(): void; static m(): void; static m() {} }" },
        .{ .source = "class A { async?(): void; static async?(): void }" },
        .{ .source = "class A { m(): void; m() {} static m(): void; static m() {} }" },
        .{ .source = "class A { m?(): void }" },
    });
}

test "unnamed default signatures need an implementation" {
    try expect_offsets(&.{
        .{ .offset = 40, .source = "export default function f() {} function f() {}" },
        .{ .offset = 29, .source = "export default function() {} export default function() {}" },
        .{ .source = "export = function () {}" },
        .{ .source = "export default function* () {} let a;" },
        .{
            .offset = 35,
            .source = "export default function f(): void; export default function()" ++
                " {}",
        },
        .{
            .offset = 23,
            .source = "export default function*(): any; export default function*() " ++
                "{}",
        },
        .{ .offset = 0, .source = "export default function(x?: number): void;" },
        .{ .offset = 0, .source = "export default async function(): Promise<void>;" },
        .{ .offset = 0, .source = "export default function<T>(x: T): void;" },
        .{ .offset = 0, .source = "export default function<T>(): T;" },
        .{ .offset = 0, .source = "export default function(x?: number): void" },
        .{ .offset = 0, .source = "export default function(): void; let y = 1;" },
        .{
            .offset = 0,
            .source = "export default function(): void;\nlet z = 2;\nexport default" ++
                " function() {}",
        },
        .{ .offset = 24, .source = "export default function f(x?: number): void;" },
        .{
            .source = "export default function(x?: number): void; export default fu" ++
                "nction(x?: number) {}",
        },
        .{ .source = "declare module \"m\" { export default function(x?: number): void; }" },
        .{ .ambient = true, .source = "export default function(x?: number): void;" },
        .{ .source = "export default function(): void; export default function f() {}" },
        .{ .source = "export default function f(): void; export default function f() {}" },
        .{ .offset = 9, .source = "function f(): void; export default function f() {}" },
        .{ .offset = 24, .source = "export default function f(): void; function f() {}" },
        .{
            .source = "export default function(): void; export default function(a: " ++
                "1): void; export default function(a?: any) {}",
        },
    });
}

test "bigint member names have no identity" {
    try expect_offsets(&.{
        .{ .source = "class C { 1n() {} 1n() {} }" },
        .{ .source = "type T = { 1n(): void; get 1n(): number };" },
        .{ .source = "class C { 1n?(): void; 1n() {} }" },
        .{ .offset = 22, .source = "class C { 1n(): void; 1n() {} }" },
        .{ .offset = 10, .source = "class C { 1n(): void; }" },
        .{ .offset = 17, .source = "class C { 1() {} 1() {} }" },
        .{ .offset = 11, .source = "type T = { 1n: 1; 1n: 2 };" },
        .{ .offset = 10, .source = "class C { 1n = 1; 1n = 2 }" },
        .{ .offset = 10, .source = "class C { 1n(): void; 1n(a: 1): void; 1n(a?: 1) {} }" },
        .{ .offset = 6, .source = "x = { 1n: 1, 1n: 2 };" },
        .{ .offset = 22, .source = "class C { 1n(): void; 2n() {} }" },
    });
}

test "ambient bodies export every declaration" {
    try expect_offsets(&.{
        .{ .source = "declare namespace N { function f(): void; export function f(a: 1): void; }" },
        .{
            .ambient = true,
            .source = "declare namespace N { function f(): void; export function f(" ++
                "a: 1): void; }",
        },
        .{ .source = "declare namespace N { export function f(): void; function f(a: 1): void; }" },
        .{
            .source = "declare module \"m\" { function f(): void; export function f" ++
                "(a: 1): void; }",
        },
        .{
            .offset = 58,
            .source = "declare namespace N { function f(): void; export function f(" ++
                "a: 1): void; export {}; }",
        },
        .{
            .offset = 57,
            .source = "declare module \"m\" { function f(): void; export function f" ++
                "(a: 1): void; export {}; }",
        },
        .{
            .offset = 57,
            .source = "declare module \"m\" { function f(): void; export function f" ++
                "(a: 1): void; export default f; }",
        },
        .{
            .ambient = true,
            .offset = 44,
            .source = "export function f(): void; declare function f(a: 1): void;",
        },
        .{
            .ambient = true,
            .offset = 44,
            .source = "export function f(): void; declare function f(a: 1): void; e" ++
                "xport {};",
        },
        .{ .source = "declare namespace N { interface I {} export interface I { a: 1 } }" },
        .{
            .offset = 32,
            .source = "declare namespace N { interface I {} export interface I { a:" ++
                " 1 } export {}; }",
        },
        .{
            .offset = 64,
            .source = "export {}; declare global { function f(): void; export funct" ++
                "ion f(a: 1): void; }",
        },
        .{
            .offset = 66,
            .source = "namespace N { declare function f(): void; export declare fun" ++
                "ction f(a: 1): void; }",
        },
        .{
            .source = "declare namespace N { namespace M { function f(): void; expo" ++
                "rt function f(a: 1): void; } export {}; }",
        },
        .{
            .source = "declare namespace N.M { function f(): void; export function " ++
                "f(a: 1): void; }",
        },
        .{
            .offset = 51,
            .source = "export function f(): void; export declare function f(): void" ++
                ";",
        },
        .{
            .offset = 52,
            .source = "declare function f(): void; export declare function f(a: 1):" ++
                " void;",
        },
    });
}

test "static index signatures may repeat" {
    try expect_offsets(&.{
        .{ .source = "class C { static [k: string]: any; static readonly [k: string]: any }" },
        .{
            .offset = 76,
            .source = "class C { static [k: string]: any; static [k: string]: any; " ++
                "[k: string]: 1; [k: string]: 1 }",
        },
        .{ .source = "class C { static [k: string]: any; static [j: string]: any }" },
        .{ .source = "class C { static [k: number]: any; static [j: number]: any }" },
        .{ .source = "class C { static [k: symbol]: any; static [j: symbol]: any }" },
        .{ .source = "declare class C { static [k: string]: any; static [j: string]: any }" },
        .{ .offset = 28, .source = "class C { [k: string]: any; [j: string]: any }" },
        .{ .source = "class C { [k: string]: any; static [j: string]: any }" },
    });
}

test "class members, type parameters and index signatures are unique" {
    try expect_offsets(&.{
        .{ .source = "type T = { [K in \"a\"]: 1 } extends infer U ? U : infer_;" },
        .{ .source = "type T<A> = A extends [infer U, infer U] ? U : 1;" },
        .{ .source = "class C<T> { m<T>() {} }" },
        .{ .offset = 20, .source = "function f<const T, T>() {}" },
        .{ .offset = 18, .source = "class C<in T, out T> {}" },
        .{ .offset = 21, .source = "function f<T>(x: <T, T>() => void) {}" },
        .{ .offset = 42, .source = "class C { constructor(public a: 1, public a: 2) {} }" },
        .{ .offset = 14, .source = "function f<T, T>() {}" },
        .{ .offset = 15, .source = "interface I<T, T> {}" },
        .{ .offset = 10, .source = "type T<U, U> = 1;" },
        .{ .offset = 15, .source = "class C { m<T, T>() {} }" },
        .{ .offset = 14, .source = "const f = <T, T>() => 1;" },
        .{ .offset = 11, .source = "class C<T, T> {}" },
        .{ .offset = 18, .source = "export class C<T, T> {}" },
        .{ .offset = 21, .source = "export function f<T, T>(): void {}" },
        .{ .offset = 22, .source = "export interface I<T, T> {}" },
        .{ .offset = 17, .source = "export type A<T, T> = T;" },
        .{ .offset = 29, .source = "export interface N { new <A, A>(a: A): N }" },
        .{ .offset = 13, .source = "type F = <A, A>(a: A) => void;" },
        .{ .offset = 17, .source = "type F = new <A, A>(a: A) => void;" },
        .{ .offset = 22, .source = "interface I { m<A, B, A>(): void; <A, A>(): void }" },
        .{ .offset = 16, .source = "class C<\\u0041, A> {}" },
        .{ .offset = 36, .source = "class C { a = 1; constructor(public a: any) {} }" },
        .{ .offset = 40, .source = "class C { constructor(public a: any) {} a = 1; }" },
        .{ .offset = 40, .source = "class C { constructor(public a: any) {} a() {} }" },
        .{
            .offset = 44,
            .source = "class C { constructor(public a: any) {} get a() { return 1 }" ++
                " }",
        },
        .{ .source = "class C { constructor(a: any) {} a = 1; }" },
        .{ .source = "class C { static a = 1; constructor(public a: any) {} }" },
        .{ .offset = 19, .source = "class C { 1.0 = 1; 1 = 2; }" },
        .{ .offset = 19, .source = "class C { 0x1 = 1; \"1\" = 2; }" },
        .{ .offset = 17, .source = "class C { x = 1; \"\\u0078\" = 2; }" },
        .{ .offset = 31, .source = "class C { static x = 1; static x = 2; }" },
        .{ .offset = 17, .source = "class C { x = 1; x() {} }" },
        .{ .offset = 13, .source = "class C { x; x; }" },
        .{ .offset = 35, .source = "class C { get x() { return 1 } get x() { return 1 } }" },
        .{ .offset = 43, .source = "class C { private get x() { return 1 } set x(v) { } }" },
        .{ .offset = 44, .source = "abstract class C { abstract get x(): 1; set x(v) { } }" },
        .{ .offset = 17, .source = "class C { m() {} m() {} }" },
        .{ .offset = 17, .source = "class C { \"a b\"; \"a\\x20b\"; }" },
        .{ .offset = 26, .source = "type T = { a: 1; readonly a: 2 };" },
        .{ .offset = 20, .source = "interface I { a: 1; a: 1 }" },
        .{
            .offset = 47,
            .source = "interface I { [x: string]: any } interface I { [y: string]: " ++
                "any }",
        },
        .{ .offset = 32, .source = "interface I { [x: string]: any; [y: string]: any }" },
        .{ .source = "interface I { [x: string]: any } interface I { [y: number]: any }" },
        .{
            .offset = 43,
            .source = "interface I { [x: string]: any } class I { [y: string]: any " ++
                "}",
        },
        .{
            .offset = 43,
            .source = "class C { [x: string]: any } interface C { [y: string]: any " ++
                "}",
        },
        .{ .offset = 20, .source = "class C { [-1] = 1; [-1] = 2 }" },
        .{ .offset = 20, .source = "class C { [-1] = 1; \"-1\" = 2 }" },
    });
}

test "enum members are evaluated" {
    try expect_offsets(&.{
        .{ .offset = 18, .source = "enum E { A = \"a\", B }" },
        .{ .offset = 18, .source = "enum E { A = `a`, B }" },
        .{ .source = "enum E { A = 1, B }" },
        .{ .offset = 13, .source = "enum E { A = B, B = 1 }" },
        .{ .offset = 13, .source = "enum E { A = A }" },
        .{ .offset = 13, .source = "enum E { A = E.B, B = 1 }" },
        .{ .offset = 13, .source = "enum E { A = E[\"B\"], B = 1 }" },
        .{ .source = "enum E { A = f(B), B = 1 }" },
        .{ .offset = 19, .source = "const enum E { A = Math.random() }" },
        .{ .offset = 19, .source = "const enum E { A = 1 / 0 }" },
        .{ .offset = 19, .source = "const enum E { A = 0 / 0 }" },
        .{ .offset = 19, .source = "const enum E { A = 1 % 0 }" },
        .{ .source = "const enum E { A = -1 % 2 }" },
        .{ .offset = 51, .source = "declare function f(): number; declare enum E { A = f() }" },
        .{ .offset = 21, .source = "declare enum E { A = \"a\".length }" },
        .{ .ambient = true, .offset = 21, .source = "declare enum E { A = \"a\".length }" },
        .{ .offset = 21, .source = "declare enum E { A = Math.random() }" },
        .{ .source = "declare enum E { A = 1 + 2, B = A * 2, C = \"x\" + \"y\" }" },
        .{ .offset = 46, .source = "declare const x: number; declare enum E { A = x }" },
        .{ .source = "const x = 1; declare enum E { A = x }" },
        .{ .offset = 36, .source = "const x = f(); declare enum E { A = x }" },
        .{ .offset = 32, .source = "let x = 1; declare enum E { A = x }" },
        .{ .offset = 19, .source = "const enum E { A = \"a\".length }" },
        .{ .offset = 19, .source = "const enum E { A = Infinity }" },
        .{ .offset = 19, .source = "const enum E { A = NaN }" },
        .{ .offset = 19, .source = "const enum E { A = -Infinity }" },
        .{ .offset = 25, .source = "enum E { A = 'a'.length, B }" },
        .{ .offset = 19, .source = "enum E { A = -'a', B }" },
        .{ .offset = 25, .source = "enum E { A = 'a', B = A, C }" },
        .{ .offset = 18, .source = "enum E { A = f(), B }" },
        .{ .offset = 18, .source = "enum E { A = [1], B }" },
        .{ .offset = 23, .source = "enum E { A = 1 as any, B }" },
        .{ .source = "enum E { A = (1), B }" },
        .{ .offset = 17, .source = "enum E { A = !1, B }" },
        .{ .offset = 17, .source = "enum E { A = 1n, B }" },
        .{ .offset = 22, .source = "enum E { A = `a${1}`, B }" },
        .{ .offset = 24, .source = "enum E { A = `a${f()}`, B }" },
        .{ .offset = 22, .source = "enum E { A = 1 + \"a\", B }" },
        .{ .offset = 24, .source = "enum E { A = undefined, B }" },
        .{ .offset = 22, .source = "enum E { A = Math.PI, B }" },
        .{ .offset = 21, .source = "enum E { A = 1 && 2, B }" },
        .{ .offset = 20, .source = "enum E { A = 1 < 2, B }" },
        .{ .offset = 31, .source = "const x = \"s\"; enum E { A = x, B }" },
        .{ .offset = 35, .source = "const x = \"s\"; enum E { A = x + 1, B }" },
        .{ .source = "const x = 5; enum E { A = x, B }" },
        .{ .offset = 37, .source = "const x: number = 5; enum E { A = x, B }" },
        .{ .offset = 13, .source = "enum E { A = x, B } const x = 5;" },
        .{ .source = "function g() { enum E { A = x, B } } const x = 5;" },
        .{ .offset = 37, .source = "enum F { A = \"a\" } enum E { A = F.A, B }" },
        .{ .source = "enum F { A } enum E { A = F.A, B }" },
        .{ .source = "enum F { A = 1 } enum E { A = F.A, B }" },
        .{ .source = "enum E { A = 1 } enum E { B = A, C }" },
        .{ .offset = 35, .source = "enum E { A = \"x\" } enum E { B = A, C }" },
        .{ .offset = 37, .source = "enum E { A = \"x\" } enum E { B = E.A, C }" },
        .{ .offset = 12, .source = "enum E { A, A }" },
        .{ .offset = 12, .source = "enum E { A, \"\\u0041\" }" },
        .{ .offset = 12, .source = "enum E { A, [\"A\"] }" },
        .{ .offset = 23, .source = "enum E { \"\\u{41}\" = 1, A }" },
        .{ .offset = 9, .source = "enum E { \"1e+21\" }" },
        .{ .source = "enum E { \"1e21\" }" },
        .{ .source = "enum E { \"Infinity\", \"NaN\", \"-Infinity\" }" },
        .{ .offset = 9, .source = "enum E { \"-1\" }" },
        .{ .offset = 9, .source = "enum E { [-1] }" },
        .{ .offset = 9, .source = "enum E { [1] }" },
        .{ .offset = 9, .source = "enum E { 1n }" },
        .{ .offset = 9, .source = "enum E { 1 }" },
        .{ .offset = 9, .source = "enum E { [`1`] }" },
        .{ .offset = 9, .source = "enum E { #a }" },
        .{
            .source = "enum E { a = 1, b = a << 31, c = a >>> 0, d = ~a, e = a ** 2" ++
                ", f = 7 % 3, g }",
        },
        .{ .source = "declare enum E { A = \"a\", B }" },
        .{ .ambient = true, .source = "declare enum E { A = \"a\", B }" },
        .{ .source = "declare enum E { A = `a`, B }" },
        .{ .source = "declare namespace N { enum E { A = \"a\", B } }" },
        .{ .source = "declare module \"m\" { enum E { A = \"a\", B } }" },
        .{ .source = "export {}; declare global { enum E { A = \"a\", B } }" },
        .{ .offset = 32, .source = "declare const enum E { A = \"a\", B }" },
        .{ .offset = 24, .source = "declare enum E { A, B = A }" },
        .{ .offset = 31, .source = "declare enum E { A = 1, B, C = B }" },
        .{ .source = "class C {} namespace C { export const x = 1 } enum E { A = C.x, B }" },
        .{ .source = "namespace N { export const x = 1 } enum E { A = N.x, B }" },
        .{ .source = "namespace N { export const x = \"1\" } const enum E { A = N.x }" },
        .{ .offset = 32, .source = "function x() {} enum E { A = x, B }" },
        .{ .source = "enum E { A = ((((1)))) + (2), B }" },
        .{ .source = "const a = 1, b = a + a; enum E { A = b, B }" },
        .{ .offset = 10, .source = "const a = b, b = a; enum E { A = a, B }" },
        .{ .offset = 23, .source = "enum E { A = typeof 1, B }" },
        .{ .offset = 19, .source = "const enum E { A = 1 as any }" },
        .{ .offset = 19, .source = "const enum E { A = <any>1 }" },
        .{ .offset = 19, .source = "const enum E { A = 1! }" },
        .{ .offset = 18, .source = "enum E { A = 1! , B }" },
        .{ .offset = 19, .source = "const enum E { A = (1, 2) }" },
        .{ .offset = 13, .source = "enum E { A = E?.B, B }" },
        .{ .offset = 30, .source = "enum E { \\u0041 = \"a\", B = A, C }" },
        .{ .offset = 30, .source = "enum E { A = \"a\", B = \\u0041, C }" },
        .{ .offset = 19, .source = "const enum E { A = 1 ** Infinity }" },
        .{ .offset = 17, .source = "enum E { A = 1 + A }" },
        .{ .source = "enum E { [\"A\"] = 1, B = A }" },
        .{ .offset = 25, .source = "export enum E { A = \"a\", B }" },
        .{ .offset = 30, .source = "enum E { A = 'a', B = `${A}`, C }" },
        .{ .offset = 22, .source = "enum E { A = `a` + 1, 'B' }" },
        .{ .offset = 24, .source = "enum E { A = f() + 'a', B }" },
        .{ .offset = 16, .source = "enum E { A = E, B }" },
        .{ .offset = 13, .source = "enum E { A = this.x, B }" },
        .{ .offset = 13, .source = "enum E { A = new.target, B }" },
        .{ .source = "enum E { A = 1 >>> 0, B }" },
        .{ .source = "enum E { A = 1 >> 0, B }" },
        .{ .source = "enum E { A = -1 >>> 1, B }" },
        .{ .source = "enum E { A = -1 >> 1, B }" },
        .{ .source = "const enum E { A = (1 << 11) >>> 0, B = 2 }" },
        .{ .source = "const enum E { A = 1 ** 2, B = 2 % 1 | 3 & 4 ^ 5, C }" },
        .{ .offset = 19, .source = "const enum E { A = 1 > 2, B = 2 }" },
        .{ .offset = 19, .source = "const enum E { A = 1 >= 2, B = 2 }" },
        .{ .offset = 20, .source = "enum E { A = 1 > 2, B }" },
        .{ .source = "const enum E { A = 1 >> (0), B = 0 >>> 0, C = 1 >> -1 }" },
        .{ .offset = 41, .source = "const enum E { A = 0x80000000 >> 31, B = 1 / 0 }" },
        .{ .source = "enum E { A = 1 >> /* c */ 0, B }" },
    });
}

test "a declare modifier follows decorators" {
    try expect_offsets(&.{
        .{ .source = "export default @dec declare class C {}" },
        .{ .source = "export default @dec declare class {}" },
        .{ .source = "export default @dec() declare class C {}" },
        .{ .source = "export default @dec declare abstract class C {}" },
        .{ .source = "export default @dec @dec2 declare class C {}" },
        .{ .source = "export default @dec abstract class {}" },
        .{ .source = "export default @dec class C {}" },
        .{ .offset = 23, .source = "export default declare class C {}" },
        .{ .offset = 20, .source = "export default @dec export class C {}" },
        .{ .source = "@dec declare class C {}" },
        .{ .offset = 39, .source = "export default @dec declare class C {} export default 1;" },
        .{ .source = "export default @dec declare class { m(): void; }" },
        .{ .offset = 42, .source = "export default @dec declare class C { x = 1; }" },
        .{ .source = "export default @dec declare abstract class { abstract m(): void; }" },
        .{ .source = "export default @dec abstract class { abstract m(): void; }" },
        .{ .source = "export default @dec declare class C { constructor(); }" },
        .{ .source = "export default @dec declare class implements I {}" },
        .{ .source = "export default @dec class {}" },
    });
}

test "a constructor is named by a keyword or a called string" {
    try expect_offsets(&.{
        .{ .source = "class C { \"\\u0063onstructor\"(public a) {} }" },
        .{ .source = "class C { \"constructor\"(public a) {} }" },
        .{ .offset = 26, .source = "class C { [\"constructor\"](public a) {} }" },
        .{ .source = "class C { \"\\x63onstructor\"(public a) {} }" },
        .{ .offset = 10, .source = "class C { static \"constructor\"(public a) {} }" },
        .{ .source = "class C { \"\\u{63}onstructor\"(public a: any) {} }" },
        .{ .offset = 10, .source = "class C { \\u0063onstructor(public a: any) {} }" },
        .{ .offset = 10, .source = "class C { static \"constructor\"() {} }" },
        .{ .offset = 32, .source = "class C { \"\\u0063onstructor\"(): void {} }" },
        .{
            .offset = 31,
            .source = "class B {} class C extends B { override \"\\u0063onstructor" ++
                "\"() { super(); } }",
        },
        .{ .offset = 10, .source = "class C { static constructor() {} }" },
        .{ .offset = 10, .source = "class C { \\u0063onstructor(): void {} }" },
        .{ .source = "class C { private \"constructor\"() {} }" },
        .{ .offset = 10, .source = "class C { async \"constructor\"() {} }" },
        .{ .source = "class C { *\"constructor\"() {} }" },
        .{ .source = "class C { get \"constructor\"() { return 1 } }" },
        .{ .offset = 10, .source = "class C { static \"constructor\"(): void; }" },
        .{ .offset = 18, .source = "declare class C { static \"constructor\"(): void; }" },
        .{ .offset = 18, .source = "declare class C { static \"constructor\"(); }" },
        .{ .offset = 10, .source = "class C { @dec static \"constructor\"() {} }" },
        .{ .offset = 10, .source = "class C { @dec \"\\u0063onstructor\"() {} }" },
        .{ .offset = 10, .source = "class C { @dec \"constructor\"() {} }" },
        .{ .offset = 10, .source = "class C { @dec constructor() {} }" },
        .{ .offset = 27, .source = "class C { \"constructor\"(): number { return 1; } }" },
        .{ .offset = 25, .source = "class C { constructor(): void {} }" },
        .{ .source = "class C { \"constructor\"<T>(): number { return 1; } }" },
        .{ .source = "class C { async \"constructor\"<T>() {} }" },
        .{ .source = "class C { *\"constructor\"<T>() {} }" },
        .{ .source = "class C { \"constructor\"<T>() {} constructor() {} }" },
        .{ .offset = 29, .source = "class C { \"constructor\"() {} constructor() {} }" },
        .{ .offset = 29, .source = "class C { \"constructor\"() {} \"constructor\"() {} }" },
        .{ .offset = 41, .source = "class C extends B { \"constructor\"<T>() { super(); } }" },
        .{ .source = "class C extends B { \"constructor\"() { super(); } }" },
        .{ .source = "class C { get \"constructor\"() { return 1; } }" },
        .{ .source = "class C { set \"constructor\"(x) {} }" },
        .{ .offset = 14, .source = "class C { get constructor() { return 1; } }" },
        .{ .source = "class C { static \"constructor\"<T>() {} }" },
        .{ .offset = 10, .source = "class C { static \"constructor\"() {} constructor() {} }" },
        .{ .offset = 10, .source = "class C { async constructor() {} }" },
        .{ .offset = 11, .source = "class C { *constructor() {} }" },
        .{ .offset = 21, .source = "class C { static get constructor() { return 1; } }" },
        .{ .source = "class C { \"constructor\"?() {} }" },
        .{ .offset = 21, .source = "class C { constructor?() {} }" },
        .{ .offset = 10, .source = "class C { \"constructor\" = 1; }" },
        .{ .offset = 10, .source = "class C { \"constructor\": number; }" },
        .{ .offset = 34, .source = "class C { \"construct\\u006fr\"() {} constructor() {} }" },
        .{ .offset = 10, .source = "class C { readonly constructor() {} }" },
        .{ .source = "class C { static { } constructor() {} }" },
        .{ .offset = 19, .source = "abstract class C { abstract \"constructor\"(): void; }" },
        .{ .offset = 19, .source = "abstract class C { abstract constructor(); }" },
        .{ .offset = 10, .source = "class C { override constructor() {} }" },
        .{
            .ambient = true,
            .offset = 18,
            .source = "declare class C { static \"constructor\"(); constructor(); " ++
                "\"constructor\"(x: number); }",
        },
        .{
            .offset = 46,
            .source = "class C { /* a */ \"constructor\" /* b */ () {} constructor(" ++
                ") {} }",
        },
        .{ .source = "class C { [\"constructor\"]() {} constructor() {} }" },
        .{ .offset = 18, .source = "class C { static *constructor() {} }" },
        .{ .offset = 10, .source = "class C { static async constructor() {} }" },
        .{ .offset = 21, .source = "class C { static set constructor(x) {} }" },
        .{ .offset = 24, .source = "class C { static async *constructor() {} }" },
        .{ .source = "class C { static *\"constructor\"() {} }" },
        .{ .source = "class C { static get \"constructor\"() { return 1; } }" },
    });
}

test "a static method cannot be named prototype" {
    try expect_offsets(&.{
        .{ .source = "declare class C { static prototype: number; }" },
        .{ .offset = 25, .source = "declare class C { static prototype(): void; }" },
        .{
            .offset = 39,
            .source = "declare namespace N { class C { static prototype(): void; } " ++
                "}",
        },
        .{
            .ambient = true,
            .offset = 24,
            .source = "export class C { static prototype(): void; }",
        },
        .{ .offset = 17, .source = "class C { static prototype() {} }" },
        .{ .offset = 17, .source = "class C { static prototype = 1; }" },
        .{ .offset = 17, .source = "class C { static \"prototype\"() {} }" },
        .{ .offset = 25, .source = "declare class C { static \"prototype\"(): void; }" },
        .{ .source = "declare class C { prototype(): void; }" },
    });
}

test "a definite assignment belongs to a variable statement" {
    try expect_offsets(&.{
        .{ .offset = 10, .source = "for (let x!: number;;) {}" },
        .{ .offset = 10, .source = "for (var x!: number;;) {}" },
        .{ .offset = 10, .source = "for (let x!: number, y;;) {}" },
        .{ .source = "for (let x: number;;) {}" },
        .{ .offset = 13, .source = "for (let y, x!: number;;) {}" },
        .{ .offset = 10, .source = "for (let x! of []) {}" },
        .{ .offset = 10, .source = "for (let x!: number of []) {}" },
        .{ .offset = 10, .source = "for (let x! in {}) {}" },
        .{ .offset = 10, .source = "for (let x!: number of y) {}" },
        .{ .offset = 10, .source = "for (let x! of y) {}" },
        .{ .offset = 10, .source = "for (let x!;;) {}" },
        .{ .offset = 10, .source = "for (let x!: number = 1;;) {}" },
        .{ .source = "for (let x: number;;) { let y!: number; }" },
        .{ .source = "for (;;) { var x!: number; }" },
        .{ .offset = 12, .source = "for (const x!: number of []) {}" },
        .{ .offset = 10, .source = "for (var x!: number in {}) {}" },
        .{ .offset = 18, .source = "for await (const x!: any of y) {}" },
    });
}

test "a const type parameter modifier may repeat" {
    try expect_offsets(&.{
        .{ .source = "class C<const const T> {}" },
        .{ .source = "function f<const const T>() {}" },
        .{ .source = "declare function g<const const T>(x: T): T;" },
        .{ .source = "class C { m<const const T>() {} }" },
        .{ .source = "interface I { m<const const T>(): T }" },
        .{ .source = "type F = <const const T>() => T;" },
        .{ .offset = 11, .source = "class C<in in T> {}" },
        .{ .source = "class C<const in T> {}" },
        .{ .source = "class C<in const T> {}" },
        .{ .offset = 12, .source = "class C<out in T> {}" },
        .{ .source = "class C<const T> {}" },
        .{ .offset = 7, .source = "type T<const const U> = U;" },
        .{ .source = "class C<const T, const const U> {}" },
        .{ .offset = 12, .source = "interface I<const const U> {}" },
        .{ .offset = 7, .source = "type T<const U> = U;" },
        .{ .offset = 7, .source = "type T<in out out U> = U;" },
    });
}

test "object literal keys are compared by value" {
    try expect_offsets(&.{
        .{ .offset = 20, .source = "x = { \"a\\u0062\": 1, ab: 2 };" },
        .{ .offset = 18, .source = "x = { a\\u0062: 1, ab: 2 };" },
        .{ .offset = 15, .source = "x = { 'ab': 1, \"a\\x62\": 2 };" },
        .{ .offset = 22, .source = "x = { [\"a\\u0062\"]: 1, ab: 2 };" },
        .{ .offset = 16, .source = "x = { 'a\\'': 1, \"a'\": 2 };" },
        .{ .source = "x = { ab: 1, \"a\\u0063\": 2 };" },
        .{ .offset = 14, .source = "x = { \"1\": 1, 1: 2 };" },
        .{ .offset = 19, .source = "x = { \"\\u0031\": 1, 1: 2 };" },
        .{ .offset = 18, .source = "x = { a\\u{62}: 1, ab };" },
        .{ .source = "x = { \"a\\\nb\": 1, \"a\\u000ab\": 2 };" },
        .{ .offset = 19, .source = "x = { \"\\u00e9\": 1, \"\u{e9}\": 2 };" },
        .{ .offset = 22, .source = "x = { \"\\u{1F600}\": 1, \"\u{1f600}\": 2 };" },
        .{ .source = "({ 0: 1, [-0]: 0 });" },
        .{ .offset = 12, .source = "({ \"-0\": 1, [-0]: 0 });" },
        .{ .offset = 12, .source = "({ [-0]: 1, [-0]: 0 });" },
        .{ .source = "class C { 0 = 1; [-0] = 1; }" },
        .{ .offset = 12, .source = "({ [-1]: 1, \"-1\": 0 });" },
        .{ .offset = 33, .source = "enum E { A = 1, B } ({ [E.B]: 1, 2: 2 });" },
        .{ .offset = 41, .source = "enum E { A = \"x\", B = `y` } ({ [E.B]: 1, y: 2 });" },
        .{ .offset = 39, .source = "enum E { \"a b\" = 3 } ({ [E[\"a b\"]]: 1, 3: 2 });" },
        .{ .offset = 12, .source = "({ [+1]: 1, 1: 2 });" },
        .{ .source = "({ [~1]: 1, [-2]: 2 });" },
        .{ .offset = 3, .source = "({ 1n: 1, 1: 2 });" },
        .{ .offset = 12, .source = "({ 0x10: 1, 16: 2 });" },
        .{ .offset = 11, .source = "({ 1e3: 1, \"1000\": 2 });" },
        .{ .offset = 17, .source = "({ __proto__: 1, __proto__: 2 });" },
        .{ .offset = 17, .source = "({ __proto__: 1, \"__proto__\": 2 });" },
        .{ .offset = 17, .source = "({ __proto__: 1, [\"__proto__\"]: 2 });" },
    });
}

test "a type import may be named defer" {
    try expect_offsets(&.{
        .{ .source = "import type defer from \"m\";" },
        .{ .source = "import type defer from \"m\"; export type T = defer;" },
        .{ .source = "import type defer\nfrom \"m\";" },
        .{ .offset = 18, .source = "import type defer * as ns from \"m\";" },
        .{ .offset = 7, .source = "import type defer, { A } from \"m\";" },
        .{ .source = "import type { defer } from \"m\";" },
        .{ .source = "import defer from \"m\";" },
        .{ .offset = 18, .source = "import type defer { A } from \"m\";" },
        .{ .offset = 18, .source = "import type defer * as x from \"m\";" },
        .{ .offset = 7, .source = "import type defer, * as x from \"m\";" },
        .{ .source = "import type defer = require(\"m\");" },
        .{ .offset = 7, .source = "import type A, { B } from \"m\";" },
        .{ .offset = 7, .source = "import type A, * as B from \"m\";" },
        .{ .source = "import type { A } from \"m\";" },
        .{ .source = "import type from \"m\";" },
        .{ .offset = 16, .source = "import type from, { A } from \"m\";" },
        .{ .source = "import type, { A } from \"m\";" },
        .{ .source = "import defer * as x from \"m\";" },
        .{ .source = "import defer, { A } from \"m\";" },
        .{ .source = "import type source from \"m\";" },
        .{ .source = "import type * as defer from \"m\";" },
        .{ .source = "import type type from \"m\";" },
    });
}

test "predefined type names are compared by value" {
    try expect_offsets(&.{
        .{ .offset = 6, .source = "class str\\u0069ng {}" },
        .{ .offset = 10, .source = "interface \\u0061ny {}" },
        .{ .offset = 5, .source = "enum \\u0061ny {}" },
        .{ .offset = 5, .source = "type \\u0073tring = 1;" },
        .{ .offset = 14, .source = "let x = class \\u0073tring {};" },
        .{ .offset = 6, .source = "class \\u{73}tring {}" },
        .{ .source = "class str\\u0069ngs {}" },
        .{ .offset = 11, .source = "function f<\\u0073tring>() {}" },
        .{
            .offset = 53,
            .source = "declare namespace test { interface istring {} import " ++
                "\\u0073tring = test.istring; }",
        },
    });
}

test "ambient modules nest only at the top of a script" {
    try expect_offsets(&.{
        .{ .offset = 39, .source = "export {};\ndeclare module \"a\" { module \"b\" {} }" },
        .{
            .ambient = true,
            .offset = 39,
            .source = "export {};\ndeclare module \"a\" { module \"b\" {} }",
        },
        .{ .offset = 40, .source = "import \"x\";\ndeclare module \"a\" { module \"b\" {} }" },
        .{ .offset = 41, .source = "declare module \"a\" { module \"b\" { module \"c\" {} } }" },
        .{ .offset = 32, .source = "export {};\ndeclare module \"a\" { global {} }" },
        .{ .source = "declare module \"a\" { module \"b\" {} }" },
        .{ .source = "declare module \"a\" { global {} }" },
        .{ .source = "declare module \"a\" { global { interface X {} } }" },
        .{ .offset = 34, .source = "declare module \"a\" { module \"b\" { global {} } }" },
        .{ .offset = 35, .source = "declare module \"a\" { namespace N { global {} } }" },
        .{ .offset = 37, .source = "declare module \"a\" { global { module \"b\" {} } }" },
        .{ .offset = 8, .source = "declare global { module \"b\" {} }" },
        .{ .offset = 35, .source = "export {}; declare global { module \"b\" {} }" },
        .{ .offset = 35, .source = "export {}; declare global { module \"b\" { global {} } }" },
        .{ .offset = 21, .source = "namespace N { module \"b\" {} }" },
        .{ .offset = 29, .source = "declare namespace N { module \"b\" {} }" },
        .{ .offset = 7, .source = "module \"a\" {}" },
        .{ .offset = 7, .source = "module \"a\" { module \"b\" {} }" },
        .{ .offset = 0, .source = "export declare module \"a\" {}" },
        .{ .offset = 0, .source = "export declare module \"a\" { module \"b\" {} }" },
        .{ .source = "declare module \"a\" { module \"./b\" {} }" },
        .{ .source = "declare module \"a\" { module \"b\"; }" },
        .{ .source = "declare module \"a\" { module \"b\"; module \"c\" {} }" },
        .{ .offset = 21, .source = "declare module \"a\" { export module \"b\" {} }" },
        .{ .offset = 21, .source = "declare module \"a\" { declare module \"b\" {} }" },
        .{ .offset = 21, .source = "declare module \"a\" { global; }" },
        .{ .ambient = true, .offset = 0, .source = "module \"a\" { module \"b\" {} }" },
        .{ .ambient = true, .source = "declare module \"a\" { module \"b\" {} global {} }" },
        .{ .ambient = true, .offset = 8, .source = "declare global { module \"b\" {} }" },
        .{ .offset = 2, .source = "{ declare module \"a\" {} }" },
        .{ .offset = 11, .source = "export {}; export declare global {}" },
        .{ .offset = 0, .source = "export declare global {}" },
        .{ .offset = 33, .source = "export {}; declare namespace N { global {} }" },
        .{ .offset = 7, .source = "module \"b\";" },
        .{ .offset = 19, .source = "declare module \"b\" x;" },
        .{ .offset = 32, .source = "declare module \"a\" { module \"b\" x; }" },
        .{ .source = "declare module \"a\"" },
        .{ .offset = 21, .source = "declare module \"a\" { export module \"b\"; }" },
    });
}

test "a rest parameter takes a trailing comma in ambient code" {
    try expect_offsets(&.{
        .{ .source = "declare let x: (...a: number[],) => void;" },
        .{ .source = "declare function f(cb: (...a: any[],) => void): void;" },
        .{ .source = "declare class C { p: (...a: any[],) => void; }" },
        .{ .source = "declare let y: new (...a: any[],) => object;" },
        .{ .ambient = true, .source = "export type F = (...a: any[],) => void;" },
        .{ .offset = 22, .source = "let x: (...a: number[],) => void;" },
        .{ .source = "declare class C { m(...a: any[],): void; }" },
        .{ .offset = 27, .source = "interface I { m(...a: any[],): void; }" },
        .{ .source = "declare namespace N { interface I { m(...a: any[],): void; } }" },
        .{ .source = "declare type F = (...a: any[],) => void;" },
        .{ .source = "class C { declare p: (...a: any[],) => void; }" },
        .{ .source = "declare let x: { (...a: any[],): void; new (...a: any[],): void };" },
        .{ .source = "declare interface I { m(...a: any[],): void; }" },
        .{ .ambient = true, .offset = 24, .source = "declare function f([...a,]): void;" },
        .{ .offset = 15, .source = "function f(...a,) {}" },
        .{ .offset = 31, .source = "function f(...a: any[] /* c */ , ) {}" },
        .{ .offset = 11, .source = "function f(...a: any[], b: any) {}" },
        .{ .offset = 5, .source = "(...a,) => 1;" },
        .{
            .offset = 16,
            .source = "class C { m(...a,) {} constructor(...a,) {} set x(...a,) {} " ++
                "}",
        },
        .{ .offset = 9, .source = "let [...a,] = b;" },
        .{ .offset = 5, .source = "[...a,] = b;" },
        .{ .offset = 9, .source = "let {...a,} = b;" },
        .{ .offset = 6, .source = "({...a,} = b);" },
        .{ .offset = 8, .source = "let [...a, c] = b;" },
        .{ .offset = 1, .source = "[...a, c] = b;" },
        .{ .offset = 2, .source = "({...a, c} = b);" },
        .{ .offset = 8, .source = "let {...a, c} = b;" },
        .{ .offset = 14, .source = "for (let [...a,] of b) {}" },
        .{ .offset = 25, .source = "declare class C { m([...a,]): void; }" },
        .{ .offset = 16, .source = "class C { m(...a,): void; m() {} }" },
        .{
            .offset = 66,
            .source = "class C { declare p: { m(...a: any[],): void }; q: { m(...a:" ++
                " any[],): void }; }",
        },
        .{ .offset = 27, .source = "type T = { new (...a: any[],): void };" },
        .{ .offset = 22, .source = "let f = function (...a,) {};" },
        .{ .source = "declare module \"m\" { function f(...a,): void; }" },
        .{ .offset = 41, .source = "abstract class C { abstract m(...a: any[],): void; }" },
        .{ .offset = 33, .source = "function f(this: any, ...a: any[],) {}" },
        .{ .offset = 8, .source = "let {...a, ...c} = b;" },
        .{ .offset = 8, .source = "let [...a, ...c] = b;" },
        .{ .offset = 15, .source = "function f([...a, b]) {}" },
    });
}

test "await is a name outside async code and module level" {
    try expect_offsets(&.{
        .{ .source = "export {}; const f = (await) => 1;" },
        .{ .source = "export {}; const f = (a, await) => 1;" },
        .{ .source = "export {}; const f = (a = await) => 1;" },
        .{ .offset = 26, .source = "export {}; const f = (a = await x) => 1;" },
        .{ .offset = 28, .source = "export {}; const f = async (await) => 1;" },
        .{ .offset = 32, .source = "export {}; const f = async (a = await x) => 1;" },
        .{ .source = "export {}; f((await x), 1);" },
        .{ .source = "export {}; const y = (await x);" },
        .{ .offset = 27, .source = "export {}; const y = (await);" },
        .{ .source = "export {}; const f = <T>(await) => 1;" },
        .{ .source = "export {}; const f = ({ await }) => 1;" },
        .{ .source = "export {}; const f = (x: await) => 1;" },
        .{ .offset = 36, .source = "async function g() { const f = (a = await x) => 1; }" },
        .{ .offset = 5, .source = "(a = await x) => 1;" },
        .{ .source = "await 1;" },
        .{ .source = "const x = await f();" },
        .{ .source = "declare const y: any;\nawait y;" },
        .{ .source = "await [1];" },
        .{ .source = "await -1;" },
        .{ .source = "await\n1;" },
        .{ .source = "await\nx;" },
        .{ .source = "await \"a\";" },
        .{ .source = "await 1n;" },
        .{ .source = "await `a`;" },
        .{ .offset = 9, .source = "await /a/;" },
        .{ .source = "await this;" },
        .{ .source = "await new X();" },
        .{ .offset = 6, .source = "await in x;" },
        .{ .offset = 9, .source = "await as any;" },
        .{ .source = "await of;" },
        .{ .source = "await as;" },
        .{ .source = "await;" },
        .{ .source = "const x = await;" },
        .{ .source = "var await = 1;" },
        .{ .source = "await = 1;" },
        .{ .source = "await await 1;" },
        .{ .source = "await await;" },
        .{ .source = "if (await x) {}" },
        .{ .source = "f(await x);" },
        .{ .source = "(await x).y;" },
        .{ .offset = 10, .source = "new await x;" },
        .{ .source = "new await;" },
        .{ .source = "a + await x;" },
        .{ .source = "a ** await x;" },
        .{ .offset = 0, .source = "await x ** 2;" },
        .{ .offset = 14, .source = "class C { x = await 1; }" },
        .{ .offset = 21, .source = "class C { static x = await y; }" },
        .{ .offset = 10, .source = "class C { [await x]: number; }" },
        .{ .source = "class C extends (await x) {}" },
        .{ .offset = 19, .source = "class C { static { await x; } }" },
        .{ .offset = 25, .source = "class C { static { const await = 1; } }" },
        .{ .offset = 15, .source = "function f() { await x; }" },
        .{ .offset = 15, .source = "function f() { await 1; }" },
        .{ .offset = 19, .source = "function f() { for await (const x of y) {} }" },
        .{ .offset = 15, .source = "function f() { await using x = y; }" },
        .{ .offset = 15, .source = "function f(a = await x) {}" },
        .{ .offset = 6, .source = "() => await x;" },
        .{ .offset = 8, .source = "() => { await x; }" },
        .{ .offset = 11, .source = "async (a = await x) => 1;" },
        .{ .source = "async () => await x;" },
        .{ .source = "{ await x; }" },
        .{ .source = "{ const await = 1; }" },
        .{ .offset = 14, .source = "namespace N { await x; }" },
        .{ .source = "namespace N { const await = 1; }" },
        .{ .offset = 13, .source = "enum E { A = await x }" },
        .{ .source = "@(await x) class C {}" },
        .{ .source = "await using;" },
        .{ .source = "await using\nx;" },
        .{ .source = "export {}; await 1;" },
        .{ .offset = 16, .source = "export {}; await;" },
        .{ .offset = 17, .source = "export {}; const await = 1;" },
        .{ .source = "export {}; function f() { const await = 1; }" },
        .{ .source = "export {}; function f() { await; }" },
        .{ .source = "export {}; function f(await) {}" },
        .{ .offset = 20, .source = "export {}; function await() {}" },
        .{ .offset = 17, .source = "export {}; class await {}" },
        .{ .source = "export {}; class C { m() { const await = 1; } }" },
        .{ .source = "export {}; class C { m(await) {} }" },
        .{ .source = "export {}; class C { x = await; }" },
        .{ .source = "export {}; class C { static x = await; }" },
        .{ .offset = 30, .source = "export {}; class C { static { await; } }" },
        .{ .offset = 27, .source = "export {}; class C { [await]: number; }" },
        .{ .source = "export {}; const f = () => { const await = 1; };" },
        .{ .source = "export {}; const f = function await() {};" },
        .{ .offset = 27, .source = "export {}; const f = class await {};" },
        .{ .offset = 19, .source = "export {}; { const await = 1; }" },
        .{ .source = "export {}; function f() { await: 1; }" },
        .{ .offset = 19, .source = "export {}; const { await } = x;" },
        .{ .source = "export {}; const { await: y } = x;" },
        .{ .offset = 23, .source = "export {}; const y = { await };" },
        .{ .source = "export {}; namespace N { const await = 1; }" },
        .{ .source = "export {}; namespace N { let await; }" },
        .{ .source = "export {}; namespace N { await: 1; }" },
        .{ .source = "export {}; namespace N { const x = await; }" },
        .{ .offset = 35, .source = "export {}; namespace N { const x = await 42; }" },
        .{ .source = "export {}; namespace N { function f(await) {} }" },
        .{ .source = "export {}; namespace N { class await {} }" },
        .{ .source = "export {}; namespace N { type await = 1; }" },
        .{ .source = "export {}; namespace N { let x: await; }" },
        .{ .source = "export {}; namespace await {}" },
        .{ .source = "export {}; namespace N { namespace await {} }" },
        .{ .source = "export {}; namespace N.await {}" },
        .{ .source = "export {}; enum await {}" },
        .{ .source = "export {}; enum E { await }" },
        .{ .offset = 18, .source = "export {}; import await = A.B;" },
        .{ .source = "export {}; function f(x: await) {}" },
        .{ .source = "export {}; function f() { let x: await; }" },
        .{ .source = "export {}; interface I { x: await }" },
        .{ .source = "export {}; interface I { await: number }" },
        .{ .offset = 26, .source = "export {}; function f() { await x; }" },
        .{ .source = "export {}; await(1);" },
        .{ .source = "export {}; await [1];" },
        .{ .offset = 18, .source = "export {}; f(await);" },
        .{ .source = "export {}; x = await(1) + 1;" },
        .{ .source = "export {}; declare const await: any;" },
        .{ .source = "export {}; declare function f(await: any): void;" },
        .{ .offset = 21, .source = "export {}; type T = (await: any) => void;" },
        .{ .offset = 38, .source = "export {}; async function f() { const await = 1; }" },
        .{ .source = "export {}; async function f() { function g() { const await = 1; } }" },
        .{ .offset = 41, .source = "export {}; async function f() { function await() {} }" },
        .{ .offset = 25, .source = "export {}; try {} catch (await) {}" },
        .{ .offset = 22, .source = "export {}; for (const await of x) {}" },
        .{ .offset = 25, .source = "export {}; for (await of x) {}" },
        .{ .offset = 27, .source = "async function f() { const await = 1; }" },
        .{ .offset = 36, .source = "async function f() { function g() { await x; } }" },
        .{ .offset = 35, .source = "async function f() { class C { x = await y; } }" },
        .{ .offset = 30, .source = "async function f() { function await() {} }" },
        .{ .source = "async function await() {}" },
        .{ .offset = 16, .source = "function* g() { await x; }" },
        .{ .source = "let x: typeof await;" },
        .{ .source = "await?.x;" },
        .{ .source = "await!;" },
        .{ .source = "await.x;" },
        .{ .source = "await ? 1 : 2;" },
        .{ .offset = 0, .source = "await, 1;" },
        .{ .source = "await++;" },
        .{ .offset = 6, .source = "await instanceof X;" },
        .{ .source = "await typeof x;" },
        .{ .source = "await void 0;" },
        .{ .source = "await function () {};" },
        .{ .source = "await class {};" },
        .{ .source = "await null;" },
        .{ .source = "await <T>x;" },
        .{ .offset = 6, .source = "await #x;" },
        .{ .offset = 6, .source = "await ...x;" },
    });
}

test "import types take a trailing comma in their type arguments" {
    try expect_offsets(&.{
        .{ .source = "export type C = import('m').T<string,>;" },
        .{ .source = "export let x: import('m').T<string, number,>;" },
        .{ .source = "let x: import('m')<string,>;" },
        .{ .source = "let x: typeof import('m').f<string,>;" },
        .{ .source = "let x: typeof import('m')<string,>;" },
        .{ .source = "let x: Array<import('m').T<string,>>;" },
        .{ .offset = 17, .source = "let x: Map<string,>;" },
        .{ .offset = 12, .source = "let x: A.B<C,>;" },
        .{ .offset = 19, .source = "let x: typeof a.b<C,>;" },
        .{ .offset = 8, .source = "f<string,>();" },
        .{ .offset = 20, .source = "import('m').f<string,>();" },
        .{ .offset = 21, .source = "let x: import('m').T<,>;" },
        .{ .source = "let x: import('m').a.b.c<string,>;" },
        .{ .offset = 24, .source = "class C extends A<string,> {}" },
        .{ .offset = 24, .source = "let x: import('m').T<A,>.B;" },
    });
}

test "import meta marks a module" {
    try expect_offsets(&.{
        .{ .offset = 8, .source = "declare global { interface X {} }" },
        .{ .offset = 4, .source = "var globalThis = 1;" },
        .{ .source = "declare global { interface X {} } function f() { return import.meta; }" },
        .{ .offset = 8, .source = "declare global { interface X {} } import(\"x\");" },
    });
}

test "an optional chain names a computed member" {
    try expect_offsets(&.{
        .{ .source = "declare const a: any; interface I { [a?.b]: number }" },
        .{ .source = "class C { [a?.b] = 1; }" },
        .{ .source = "declare class C { [a?.b]: number }" },
        .{ .source = "class C { [a?.b](): void; [a?.b]() {} }" },
        .{ .offset = 10, .source = "class C { [a!.b]: number; }" },
        .{ .offset = 10, .source = "class C { [(a.b)]: number; }" },
        .{ .offset = 10, .source = "class C { [a?.[\"b\"]]: number; }" },
        .{ .offset = 10, .source = "class C { [a?.b()]: number; }" },
        .{ .offset = 10, .source = "class C { [a?.()]: number; }" },
        .{ .offset = 10, .source = "class C { [a.b!]: number; }" },
        .{ .source = "type T = { [a?.b]: 1 };" },
    });
}

test "an import type needs its argument" {
    try expect_offsets(&.{
        .{ .offset = 14, .source = "let x: import().T;" },
        .{ .offset = 21, .source = "let x: typeof import().T;" },
        .{ .offset = 15, .source = "let x: import( );" },
        .{ .offset = 22, .source = "type T = typeof import;" },
        .{ .offset = 20, .source = "let x: typeof import;" },
        .{ .offset = 20, .source = "let x: typeof import.meta;" },
        .{ .offset = 13, .source = "let x: import;" },
        .{ .offset = 13, .source = "let x: import.T;" },
    });
}

test "an export assignment names an alias" {
    try expect_offsets(&.{
        .{
            .ambient = true,
            .source = "export = Lib;\nexport as namespace Lib;\ndeclare namespace L" ++
                "ib { interface Item { v: number } }",
        },
        .{
            .ambient = true,
            .source = "export as namespace Lib;\nexport interface Lib { v: number }",
        },
        .{ .ambient = true, .source = "export as namespace Lib;\nexport type Lib = 1;" },
        .{ .ambient = true, .source = "export as namespace Lib;\nexport const x: number;" },
        .{
            .ambient = true,
            .source = "export as namespace Lib;\nexport namespace Lib { interface I" ++
                "tem { v: number } }",
        },
        .{ .ambient = true, .source = "export = x; declare const x: any;" },
    });
}

test "a namespace without values leaves the global value" {
    try expect_offsets(&.{
        .{ .offset = 35, .source = "namespace N { export type K = 1; }\nN;" },
        .{ .source = "const N = 1; namespace M { namespace N { export type K = 1; } N; }" },
        .{ .offset = 49, .source = "namespace M { namespace N { export type K = 1; } N; }" },
    });
}

test "decorator arguments are not modifiers" {
    try expect_offsets(&.{
        .{ .source = "declare const declare: any; class C { @declare x = 1; }" },
        .{ .source = "class C { @declare static x = 1; }" },
        .{ .source = "class C { @d(declare) x = 1; }" },
        .{ .source = "class C { @d.declare.abstract x = 1; }" },
        .{ .offset = 10, .source = "class C { @d declare x = 1; }" },
        .{ .offset = 10, .source = "class C { @declare declare x = 1; }" },
        .{ .source = "class C { @d(abstract) x!: number; }" },
        .{ .source = "abstract class C { @abstract x = 1; }" },
        .{ .offset = 34, .source = "class C { @declare x: (...a: any[],) => void; }" },
    });
}

test "a class without a name may implement" {
    try expect_offsets(&.{
        .{ .source = "interface I {}\nexport default class implements I {}" },
        .{ .source = "export default class implements I, J {}" },
        .{ .source = "export default class implements I<number> {}" },
        .{ .source = "export default abstract class implements I {}" },
        .{ .source = "const C = class implements I {};" },
        .{ .offset = 21, .source = "export default class implements {}" },
        .{ .offset = 32, .source = "export default class implements extends A {}" },
        .{ .source = "export default class extends A implements I {}" },
        .{ .source = "@d export default class implements I {}" },
        .{ .source = "export default @d class implements I {}" },
    });
}

test "type operators are names in a heritage clause" {
    try expect_offsets(&.{
        .{ .source = "interface readonly {} interface I extends readonly {}" },
        .{ .source = "interface keyof {} interface I extends keyof {}" },
        .{ .source = "interface unique {} interface I extends unique {}" },
        .{ .source = "interface infer {} interface I extends infer {}" },
        .{ .source = "interface readonly {} class C implements readonly {}" },
        .{ .source = "interface readonly {} interface I extends readonly, Object {}" },
        .{ .source = "interface readonly {} interface I extends Object, readonly {}" },
        .{ .source = "interface keyof<T> {} interface I extends keyof<string> {}" },
        .{ .source = "class C extends readonly {}" },
        .{ .source = "class C implements keyof, infer {}" },
        .{ .source = "interface I extends A<keyof {}> {}" },
        .{ .source = "interface I extends A<readonly {}[]> {}" },
        .{ .offset = 20, .source = "interface I extends typeof x {}" },
        .{ .source = "interface I extends asserts {}" },
        .{ .source = "interface I extends abstract {}" },
    });
}

test "a this type needs an instance member" {
    try expect_offsets(&.{
        .{ .source = "class C { constructor() { const t: Array<this> = []; } }" },
        .{ .offset = 40, .source = "class C { constructor() { function f(x: this) {} } }" },
        .{ .offset = 47, .source = "class C { constructor() { let g = function (x: this) {}; } }" },
        .{ .offset = 41, .source = "class C { constructor() { let o = { m(x: this) {} }; } }" },
        .{ .source = "class C { constructor() { let g = (x: this) => {}; } }" },
        .{ .offset = 25, .source = "class C { constructor(x: this) {} }" },
        .{ .offset = 30, .source = "class C { m() { function f(x: this) {} } }" },
        .{ .source = "class C { m() { return (x: this) => x; } }" },
        .{ .offset = 35, .source = "class C { m() { let o = { get p(): this { return 1; } }; } }" },
        .{ .offset = 18, .source = "class C { x: { y: this }; }" },
        .{ .offset = 20, .source = "class C { x: { y(): this }; }" },
        .{ .offset = 28, .source = "class C { x: { [k: string]: this }; }" },
        .{ .offset = 20, .source = "class C { static x: this; }" },
        .{ .offset = 22, .source = "class C { static m(): this; static m() {} }" },
        .{ .offset = 26, .source = "class C { static { let x: this; } }" },
        .{ .source = "class C { [k: string]: this; }" },
        .{ .offset = 30, .source = "class C { static [k: string]: this; }" },
        .{ .offset = 22, .source = "interface I { x: { y: this } }" },
        .{ .offset = 23, .source = "interface I { x: { (): this } }" },
        .{ .offset = 22, .source = "interface I<T extends this> {}" },
        .{ .offset = 22, .source = "interface I extends A<this> {}" },
        .{ .offset = 18, .source = "class C<T extends this> {}" },
        .{ .offset = 18, .source = "class C extends B<this> {}" },
        .{ .offset = 21, .source = "class C implements B<this> {}" },
        .{ .source = "class C { m<T extends this>() {} }" },
        .{ .offset = 7, .source = "let x: this;" },
        .{ .offset = 14, .source = "function f(): this {}" },
        .{ .offset = 9, .source = "type T = this;" },
        .{ .offset = 14, .source = "type T = { x: this };" },
        .{ .offset = 36, .source = "class C { m() { class D { static x: this; } } }" },
        .{ .offset = 34, .source = "class C { m() { enum E { A = 1 as this } } }" },
        .{ .offset = 21, .source = "class C { @d(null as this) m() {} }" },
        .{ .offset = 21, .source = "class C { @d(null as this) static m() {} }" },
        .{ .offset = 19, .source = "class C { [null as this]() {} }" },
        .{ .offset = 26, .source = "class C { static [\"a\"](): this { return 1; } }" },
        .{ .offset = 11, .source = "class C { @static x: this; }" },
        .{ .offset = 47, .source = "class C { x = null as this; static y = null as this; }" },
        .{ .source = "class C { get x(): this { return this; } set x(v: this) {} }" },
        .{ .source = "class C { is(): this is D { return true; } }" },
        .{ .source = "let x: { is(): this is D };" },
        .{ .source = "class C { \"constructor\"<T>(x: this) {} }" },
    });
}

test "strict words are refused as type members and labels" {
    try expect_offsets(&.{
        .{ .offset = 30, .source = "export {}; let x: import('m').public;" },
        .{ .offset = 30, .source = "export {}; let x: import('m').package<string>;" },
        .{ .offset = 37, .source = "export {}; let x: typeof import('m').public;" },
        .{ .offset = 25, .source = "class C { x: import('m').static; }" },
        .{ .offset = 21, .source = "export {}; type T = [public: number];" },
        .{ .offset = 21, .source = "export {}; type T = [public?: number];" },
        .{ .offset = 24, .source = "export {}; type T = [...public: number[]];" },
        .{ .offset = 14, .source = "class C { x: [static: number]; }" },
        .{ .source = "let x: import('m').a.public;" },
        .{ .source = "type T = [string: number];" },
        .{ .offset = 10, .source = "type T = [in: number];" },
        .{ .source = "let x: typeof a.public;" },
        .{ .offset = 19, .source = "let x: import('m').\\\\u0070ublic;" },
        .{ .source = "declare let x: import('m').public;" },
        .{ .source = "declare let x: [public: number];" },
        .{ .ambient = true, .source = "export type T = [public: number];" },
        .{ .offset = 28, .source = "export {}; type T = { [k in await]: 1 };" },
        .{ .offset = 23, .source = "export {}; type T = { [await in 'a']: 1 };" },
        .{ .offset = 21, .source = "export {}; type T = [await: number];" },
        .{ .offset = 30, .source = "export {}; let x: import('m').await;" },
        .{ .source = "type T = { [await in 'a']: 1 };" },
        .{ .source = "type T = [await: number];" },
        .{ .source = "export {}; function f() { type T = [await: number]; }" },
        .{ .source = "export {}; function f() { let x: import('m').await; }" },
        .{ .source = "export {}; async function f() { type T = [await: number]; }" },
        .{ .source = "async function f() { type T = { [await in 'a']: 1 }; }" },
        .{ .source = "async function f() { let x: import('m').await; }" },
        .{ .offset = 37, .source = "export {}; let x: typeof import('m').await;" },
        .{ .offset = 18, .source = "export {}; let x: await;" },
        .{ .offset = 20, .source = "export {}; let x: A<await>;" },
        .{ .offset = 18, .source = "export {}; let x: await.b;" },
        .{ .source = "export {}; interface I { x: [await: number] }" },
        .{ .offset = 19, .source = "export {}; let x: (await: any) => void;" },
        .{ .offset = 21, .source = "export {}; type T = [await?: number];" },
        .{ .offset = 18, .source = "export {}; type T<await> = 1;" },
        .{ .offset = 36, .source = "export {}; type T = X extends infer await ? 1 : 2;" },
        .{ .offset = 25, .source = "export {}; let x: typeof await;" },
        .{ .offset = 30, .source = "abstract class A { abstract m(eval: number): void; }" },
        .{ .source = "declare function f(eval: number): void;" },
        .{ .offset = 12, .source = "class C { m(eval: number): void; m(x) {} }" },
        .{ .offset = 22, .source = "class C { constructor(eval: number); constructor(x) {} }" },
        .{ .source = "declare class C { m(eval: number): void; }" },
        .{ .ambient = true, .source = "export type F = (eval: any) => void;" },
        .{ .source = "type F = (x: any) => arguments;" },
        .{ .source = "interface eval {}" },
        .{ .source = "type eval = 1;" },
        .{ .source = "namespace eval {}" },
        .{ .source = "type T = [eval: number];" },
        .{ .source = "function f(x: typeof eval) {}" },
        .{ .offset = 14, .source = "class C { x: (eval: any) => void; }" },
    });
}

test "decorators may instantiate" {
    try expect_offsets(&.{
        .{ .source = "@decorator<string>\nclass Test {}" },
        .{ .source = "@x.y<T>\nclass C {}" },
        .{ .source = "@x.y.z<number>\nclass C {}" },
        .{ .source = "@d!<string>\nclass C {}" },
        .{ .source = "class C { @d<string>\n x = 1; }" },
        .{ .offset = 1, .source = "@this.x class C {}" },
        .{ .offset = 1, .source = "@x?.y class C {}" },
        .{ .offset = 1, .source = "@x()() class C {}" },
        .{ .offset = 1, .source = "@x!()() class C {}" },
        .{ .offset = 2, .source = "@x<T> class C {}" },
        .{ .source = "@x<T>() class C {}" },
        .{ .offset = 2, .source = "@x<T>.y class C {}" },
        .{ .offset = 2, .source = "@x[0] class C {}" },
        .{ .source = "@(x<T>) class C {}" },
        .{ .source = "@x()<T>\nclass C {}" },
    });
}

test "using is not ambient" {
    try expect_offsets(&.{
        .{ .offset = 0, .source = "declare await using basic: any;" },
        .{ .offset = 0, .source = "declare await using x: any = null;" },
        .{ .offset = 0, .source = "declare using x = 1;" },
        .{ .offset = 0, .source = "declare using x: any;" },
        .{ .offset = 0, .source = "export declare using x: any;" },
        .{ .source = "declare using\nx;" },
        .{ .ambient = true, .offset = 0, .source = "using x: any;" },
        .{ .ambient = true, .offset = 0, .source = "declare using x: any;" },
        .{ .offset = 22, .source = "declare namespace N { using x: any; }" },
        .{ .offset = 0, .source = "export declare await using x: any;" },
        .{ .offset = 14, .source = "namespace N { export declare using x: any; }" },
        .{ .offset = 0, .source = "export\ndeclare using x: any;" },
    });
}

test "index signature keys are checked by their type" {
    try expect_offsets(&.{
        .{ .offset = 15, .source = "interface I { [x: string[]]: any }" },
        .{ .offset = 11, .source = "class C { [x: string[]]: any }" },
        .{ .offset = 12, .source = "type T = { [x: [1]]: any };" },
        .{ .offset = 12, .source = "type T = { [x: (string[])]: any };" },
        .{ .offset = 12, .source = "type T = { [x: 1[] | string]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string | number[]]: any };" },
        .{ .offset = 12, .source = "type T = { [x: 'a' & string]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string & 'a']: any };" },
        .{ .source = "type T = { [x: string & { a: 1 }]: any };" },
        .{ .offset = 12, .source = "type T = { [x: number & string]: any };" },
        .{ .source = "type T = { [x: string & {}]: any };" },
        .{ .source = "type T = { [x: `a${string}`]: any };" },
        .{ .source = "type T = { [x: string]: any[] };" },
        .{ .source = "type T = { [x: string]: [1] };" },
        .{ .offset = 12, .source = "type T = { [x: string[],]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string, y: string[]]: any };" },
        .{ .offset = 12, .source = "type T = { [x: (() => void)[]]: any };" },
        .{ .offset = 12, .source = "type T = { [x: { a: string[] }]: any };" },
        .{ .source = "type T = { [x]: any };" },
        .{ .offset = 18, .source = "class C { static [x: string[]]: any }" },
        .{ .offset = 12, .source = "type T = { [...x: string[]]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string & number]: any };" },
        .{ .offset = 12, .source = "type T = { [x: symbol & string]: any };" },
        .{ .source = "type T = { [x: string & string]: any };" },
        .{ .offset = 12, .source = "type T = { [x: (string & number)]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string & {} & number]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string & any]: any };" },
        .{ .source = "type T = { [x: string & unknown]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string & never]: any };" },
        .{ .offset = 12, .source = "type T = { [x: never]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string & boolean]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string & null]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string & object]: any };" },
        .{ .source = "type T = { [x: `a${string}` & string]: any };" },
        .{ .offset = 12, .source = "type T = { [x: `a${string}` & number]: any };" },
        .{ .source = "type T = { [x: `a${string}` & `${string}b`]: any };" },
        .{ .source = "type T = { [x: {} & number]: any };" },
        .{ .offset = 12, .source = "type T = { [x: {}]: any };" },
        .{ .offset = 12, .source = "type T = { [x: any]: any };" },
        .{ .offset = 12, .source = "type T = { [x: unknown]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string & undefined]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string & void]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string & bigint]: any };" },
        .{ .source = "type T = { [x: string & (number | string)]: any };" },
        .{ .source = "type T = { [x: string & symbol[]]: any };" },
        .{ .source = "type T = { [x: string | (number & string)]: any };" },
        .{ .offset = 11, .source = "class C { [x: number & string]: any }" },
        .{ .source = "type T = { [x: string | never]: any };" },
        .{ .offset = 12, .source = "type T = { [x: never | never]: any };" },
        .{ .source = "type T = { [x: string | (string & null)]: any };" },
        .{ .source = "type T = { [x: string | (\"a\" & string)]: any };" },
        .{ .source = "type T = { [x: symbol | (string & boolean)]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string | (string & any)]: any };" },
        .{ .offset = 12, .source = "type T = { [x: string | object]: any };" },
        .{ .offset = 12, .source = "type T = { [x: object & {}]: any };" },
        .{ .offset = 12, .source = "type T = { [x: \"a\" | (string & {})]: any };" },
        .{ .offset = 12, .source = "type T = { [x: \"a\" | `x${string}`]: any };" },
        .{ .offset = 12, .source = "type T = { [x: 1 | (number & {})]: any };" },
        .{ .source = "type T = { [x: `a${string}` & {}]: any };" },
        .{ .offset = 12, .source = "type T = { [x: \"a\" & string]: any };" },
    });
}

test "html comments are not typescript" {
    try expect_offsets(&.{
        .{ .offset = 5, .source = "x;\n--> c" },
        .{ .source = "f(a <!-- b);" },
        .{ .source = "if (a <!--b) {}" },
        .{ .source = "f(a <!-- b);\nexport {};" },
        .{ .offset = 9, .source = "x = 1;\n--> c" },
    });
}

test "typescript has no buffer boundaries" {
    try expect_offsets(&.{
        .{ .offset = 11, .source = "const r = /\\A/u;" },
        .{ .offset = 11, .source = "const r = /\\A/v;" },
        .{ .offset = 11, .source = "const r = /\\z/u;" },
        .{ .offset = 11, .source = "const r = /\\Z/v;" },
        .{ .source = "const r = /\\A/;" },
        .{ .source = "const r = /\\z\\Z/;" },
    });
}

test "attributes follow an export on its line" {
    try expect_offsets(&.{
        .{ .offset = 28, .source = "export * from './x.js'\nwith { type: 'json' };" },
        .{ .offset = 32, .source = "export { a } from './x.js'\nwith {};" },
        .{ .offset = 33, .source = "export * as n from './x.js'\nwith {};" },
        .{ .source = "export { a } from './x.js' with { type: 'json' };" },
        .{ .source = "import a from './x.js'\nwith { type: 'json' };" },
        .{ .source = "export { a } from './x.js' /* c */ with {};" },
    });
}

test "a zero width space is whitespace" {
    try expect_offsets(&.{
        .{ .source = "x\u{200b}= 1;" },
        .{ .source = "let\u{200b}a = 1;" },
        .{ .source = "\u{200b}let a = 1;\u{200b}" },
        .{ .offset = 0, .source = "return\u{200b}1;" },
    });
}

test "import alias targets and duplicates" {
    try expect_offsets(&.{
        .{ .offset = 13, .source = "import a = b.default;" },
        .{ .offset = 13, .source = "import a = b.class;" },
        .{ .offset = 22, .source = "export import a = b.c.default;" },
        .{ .offset = 27, .source = "namespace N { import a = b.if; }" },
        .{ .offset = 19, .source = "import a = require.default;" },
        .{ .offset = 13, .source = "import a = b.new;" },
        .{ .offset = 14, .source = "import a = b\n.default;" },
        .{ .offset = 11, .source = "import a = default;" },
        .{ .offset = 13, .source = "import a = b.default.c;" },
        .{ .offset = 13, .source = "import a = b.enum;" },
        .{ .offset = 13, .source = "import a = b.\\\\u0064efault;" },
        .{ .offset = 30, .source = "import { X } from \"m\"; import X = require(\"n\");" },
        .{ .offset = 34, .source = "import X = require(\"n\"); import { X } from \"m\";" },
        .{ .offset = 26, .source = "import X from \"m\"; import X = require(\"n\");" },
        .{ .offset = 31, .source = "import * as X from \"m\"; import X = require(\"n\");" },
        .{ .offset = 32, .source = "import X = require(\"n\"); import X = require(\"m\");" },
        .{ .offset = 36, .source = "namespace N {} import X = N; import X = N;" },
        .{
            .offset = 51,
            .source = "declare module \"q\" { import { X } from \"m\"; import X = r" ++
                "equire(\"n\"); }",
        },
        .{ .source = "namespace N { export import X = M; import X = M; } namespace M {}" },
        .{ .offset = 32, .source = "import { X } from \"m\"; import { X } from \"n\";" },
        .{ .offset = 37, .source = "import { X } from \"m\"; import { Y as X } from \"n\";" },
        .{ .source = "import { X } from \"m\"; import Y = require(\"n\");" },
        .{ .offset = 35, .source = "import type { X } from \"m\"; import X = require(\"n\");" },
    });
}

test "the statics of a class are compared with the exports of its namespace" {
    try expect_every_offset(&.{
        .{
            .offsets = &.{50},
            .source = "class C { static D = 1 } namespace C { export let D: any; " ++
                "}",
        },
        .{
            .offsets = &.{},
            .source = "class C { D = 1 } namespace C { export let D: any; " ++
                "}",
        },
        .{
            .offsets = &.{},
            .source = "class C { static #D = 1 } namespace C { export let D: any; " ++
                "}",
        },
        .{
            .offsets = &.{54},
            .source = "class C { static \"D\" = 1 } namespace C { export const D = " ++
                "1; }",
        },
        .{
            .offsets = &.{60},
            .source = "class C { static [\"D\"]() {} } namespace C { export function " ++
                "D() {} }",
        },
        .{
            .offsets = &.{53},
            .source = "class C { static D() {} } namespace C { export class D {} " ++
                "}",
        },
        .{
            .offsets = &.{65},
            .source = "class C { static get D() { return 1 } } namespace C { export " ++
                "var D: any; }",
        },
        .{
            .offsets = &.{60},
            .source = "class C { static accessor D = 1 } namespace C { export enum D " ++
                "{ a } }",
        },
        .{
            .offsets = &.{65},
            .source = "class C { private static D: any } namespace C { export " ++
                "namespace D { export let q: any; } }",
        },
        .{
            .offsets = &.{},
            .source = "class C { static D = 1 } namespace C { export namespace D { " ++
                "export type q = 1; } }",
        },
        .{
            .offsets = &.{},
            .source = "class C { static D = 1 } namespace C { export interface D {} " ++
                "}",
        },
        .{
            .offsets = &.{},
            .source = "class C { static D = 1 } namespace C { export type D = 1; " ++
                "}",
        },
        .{
            .offsets = &.{},
            .source = "class C { static D = 1 } namespace C { let D: any; " ++
                "}",
        },
        .{
            .offsets = &.{52},
            .source = "class C { static D = 1 } namespace C { export class D {} } " ++
                "namespace C { export type D = 1; }",
        },
        .{
            .offsets = &.{ 51, 85 },
            .source = "class C { static D = 1 } namespace C { export type D = 1; } " ++
                "namespace C { export let D: any; }",
        },
        .{
            .offsets = &.{},
            .source = "class C { static [x: string]: any; static { let D = 1; } } " ++
                "namespace C { export let D: any; }",
        },
        .{
            .offsets = &.{},
            .source = "class C { constructor(public D: any) {} } namespace C { " ++
                "export let D: any; }",
        },
        .{
            .offsets = &.{61},
            .source = "declare namespace C { let D: any; } declare class C { static " ++
                "D: any }",
        },
        .{
            .offsets = &.{61},
            .source = "declare namespace C { let D: any; } declare class C { static " ++
                "D(): void }",
        },
        .{
            .offsets = &.{},
            .source = "declare namespace C { let D: any; } declare class C { D: any " ++
                "}",
        },
        .{
            .offsets = &.{69},
            .source = "declare namespace C { function D(): void; } declare class C { " ++
                "static D: any }",
        },
        .{
            .offsets = &.{},
            .source = "declare namespace C { namespace D { let q: any; } } declare " ++
                "class C { static D: any }",
        },
        .{
            .offsets = &.{81},
            .source = "declare namespace C { namespace D { let q: any; } } declare " ++
                "class C { static get D(): any }",
        },
        .{
            .offsets = &.{},
            .source = "declare namespace C { interface D {} } declare class C { " ++
                "static D: any }",
        },
        .{
            .offsets = &.{62},
            .source = "declare namespace C { enum D { a } } declare class C { static " ++
                "D: any }",
        },
        .{
            .offsets = &.{ 18, 47 },
            .source = "let C: any; class C { static D = 1 } namespace C { export let " ++
                "D: any; }",
        },
        .{
            .offsets = &.{ 21, 57 },
            .source = "export default class C { static D = 1 } export namespace C { " ++
                "export let D: any; }",
        },
        .{
            .offsets = &.{36},
            .source = "class C {} namespace C { export let prototype: any; " ++
                "}",
        },
        .{
            .offsets = &.{27},
            .source = "declare namespace C { type prototype = 1; } declare class C " ++
                "{}",
        },
        .{
            .offsets = &.{},
            .source = "class C {} namespace C { export type prototype = 1; " ++
                "}",
        },
        .{
            .offsets = &.{75},
            .source = "namespace A { export class C { static D = 1 } } namespace A.C " ++
                "{ export let D: any; }",
        },
        .{
            .offsets = &.{},
            .source = "namespace A { class C { static D = 1 } } namespace A.C { " ++
                "export let D: any; }",
        },
    });
}

test "an enum without a first value is reported after one that opened its symbol" {
    try expect_every_offset(&.{
        .{
            .offsets = &.{ 19, 39, 43 },
            .source = "namespace P { enum Q { y } export enum Q { z } " ++
                "}",
        },
        .{
            .offsets = &.{ 26, 39 },
            .source = "namespace P { export enum Q { y } enum Q { z } " ++
                "}",
        },
        .{
            .offsets = &.{ 25, 51, 55 },
            .source = "namespace P { const enum Q { y } export const enum Q { z } " ++
                "}",
        },
        .{
            .offsets = &.{ 32, 51 },
            .source = "namespace P { export const enum Q { y } const enum Q { z } " ++
                "}",
        },
        .{
            .offsets = &.{ 19, 39 },
            .source = "namespace P { enum Q { y } export enum Q { z = 1 } " ++
                "}",
        },
        .{
            .offsets = &.{ 19, 43 },
            .source = "namespace P { enum Q { y = 1 } export enum Q { z } " ++
                "}",
        },
        .{
            .offsets = &.{ 19, 45 },
            .source = "namespace P { enum Q { y } export const enum Q { z } " ++
                "}",
        },
        .{
            .offsets = &.{ 50, 76, 80 },
            .source = "export namespace P.Q { namespace P.P { const enum Q { z } " ++
                "export const enum Q { z } } }",
        },
    });
}

test "a rejected name does not reject the names after it" {
    try expect_every_offset(&.{
        .{
            .offsets = &.{ 39, 72 },
            .source = "namespace C { export let D: any; } let C: any; namespace C { " ++
                "export let D: any; }",
        },
        .{
            .offsets = &.{ 22, 57 },
            .source = "let C: any; namespace C { export let D: any; } namespace C { " ++
                "export let D: any; }",
        },
        .{
            .offsets = &.{ 45, 60, 74 },
            .source = "namespace C { export let D: any; } namespace C { export let " ++
                "D: any; } let C: any;",
        },
        .{ .offsets = &.{ 21, 32 }, .source = "let C: any; function C() {} var C: any;" },
        .{ .offsets = &.{ 20, 32 }, .source = "function C() {} var C: any; let C: any;" },
        .{
            .offsets = &.{ 34, 45 },
            .source = "function f() { { var D } function D() {} let D: any; " ++
                "}",
        },
        .{ .offsets = &.{ 15, 29 }, .source = "class C {} let C: any; class C {}" },
        .{ .offsets = &.{36}, .source = "function f() { function* D() {} var D; }" },
        .{ .offsets = &.{31}, .source = "function f() { var D; function D() {} }" },
        .{ .offsets = &.{ 16, 28 }, .source = "let C: any; var C: any; let C: any;" },
    });
}

test "the functions of one namespace are all ambient or none across its bodies" {
    try expect_every_offset(&.{
        .{
            .offsets = &.{74},
            .source = "declare namespace C { function D(): void; } namespace C { " ++
                "export function D() {} }",
        },
        .{
            .offsets = &.{70},
            .source = "namespace C { export function D() {} } declare namespace C { " ++
                "function D(): void; }",
        },
        .{
            .offsets = &.{97},
            .source = "namespace C { export function D(): void; export function D() " ++
                "{} } declare namespace C { function D(): void; }",
        },
        .{
            .offsets = &.{ 74, 101 },
            .source = "declare namespace C { function D(): void; } namespace C { " ++
                "export function D(): void; export function D() {} }",
        },
        .{
            .offsets = &.{},
            .source = "declare namespace C { function D(): void; } declare namespace " ++
                "C { function D(): void; }",
        },
        .{
            .offsets = &.{89},
            .source = "declare namespace C { interface D {} function D(): void; } " ++
                "namespace C { export function D() {} }",
        },
        .{
            .offsets = &.{92},
            .source = "namespace C { export interface D {} export function D() {} } " ++
                "declare namespace C { function D(): void; }",
        },
    });
}

test "a variable of a nested block meets the names of its function or namespace" {
    try expect_every_offset(&.{
        .{
            .offsets = &.{},
            .source = "export {}; class D {} declare global { interface D {} " ++
                "var D: any; }",
        },
        .{ .offsets = &.{37}, .source = "function f() { function D() {} { var D } }" },
        .{ .offsets = &.{34}, .source = "function f() { { var D } function D() {} }" },
        .{ .offsets = &.{22}, .source = "function D() {} { var D }" },
        .{ .offsets = &.{33}, .source = "export {}; function D() {} { var D }" },
        .{
            .offsets = &.{40},
            .source = "function f() { function D() {} for (var D of []) {} " ++
                "}",
        },
        .{
            .offsets = &.{40},
            .source = "function f() { function D() {} for (var D = 1;;) {} " ++
                "}",
        },
        .{
            .offsets = &.{ 45, 67 },
            .source = "function f() { function D() {} if (1) { var [D]: any = []; } " ++
                "{ var D } }",
        },
        .{
            .offsets = &.{},
            .source = "function f() { function D() {} () => { var D; }; " ++
                "}",
        },
        .{ .offsets = &.{}, .source = "function f() { function D() {} { let D } }" },
        .{
            .offsets = &.{38},
            .source = "class C { static { { var D } function D() {} } " ++
                "}",
        },
        .{
            .offsets = &.{44},
            .source = "class C { m() { async function D() {} { var D } } " ++
                "}",
        },
        .{
            .offsets = &.{54},
            .source = "const f = () => { function* D() {} try {} catch { var D } " ++
                "};",
        },
        .{ .offsets = &.{36}, .source = "namespace N { function D() {} { var D } }" },
        .{
            .offsets = &.{51},
            .source = "namespace N { let D: any; switch (1) { case 1: var D: any } " ++
                "}",
        },
        .{
            .offsets = &.{},
            .source = "declare namespace N { let D: any; interface D {} " ++
                "}",
        },
        .{
            .offsets = &.{ 37, 51 },
            .source = "function f() { { var D: any; } { var D: any; } let D: any; " ++
                "}",
        },
    });
}

test "a parameter shares the scope of the function body" {
    try expect_every_offset(&.{
        .{ .offsets = &.{25}, .source = "function f(C: any) { let C: any; var C: any; }" },
        .{
            .offsets = &.{ 25, 37 },
            .source = "function f(C: any) { var C: any; let C: any; " ++
                "}",
        },
        .{
            .offsets = &.{25},
            .source = "function f(C: any) { let C: any; { var C: any; } " ++
                "}",
        },
        .{
            .offsets = &.{30},
            .source = "function f(C: any) { function C() {} { var C: any; } " ++
                "}",
        },
        .{
            .offsets = &.{ 30, 43 },
            .source = "function f(C: any) { function C() {} class C {} var C: any; " ++
                "}",
        },
        .{
            .offsets = &.{34},
            .source = "function f({ a: [C] }: any) { let C: any; var C: any; " ++
                "}",
        },
        .{
            .offsets = &.{29},
            .source = "function f(...C: any) { enum C {} var C: any; " ++
                "}",
        },
        .{ .offsets = &.{23}, .source = "const f = C => { const C = 1; var C: any; };" },
        .{
            .offsets = &.{ 34, 44 },
            .source = "const f = (C: any) => { interface C {} type C = 1; " ++
                "};",
        },
        .{
            .offsets = &.{26},
            .source = "class A { m(C: any) { let C: any; var C: any; } " ++
                "}",
        },
        .{
            .offsets = &.{44},
            .source = "class A { constructor(private C: any) { let C: any; var C: " ++
                "any; } }",
        },
        .{
            .offsets = &.{30},
            .source = "class A { set m(C: any) { let C: any; var C: any; } " ++
                "}",
        },
        .{
            .offsets = &.{ 26, 43 },
            .source = "function f(C: any) { enum C { a = 1 } enum C { a = 1 } " ++
                "}",
        },
        .{
            .offsets = &.{21},
            .source = "function f(C: any) { namespace C { } var C: any; " ++
                "}",
        },
        .{ .offsets = &.{23}, .source = "function f<C>() { type C = 1; }" },
        .{
            .offsets = &.{ 14, 28, 40, 53 },
            .source = "function f<C>(C: any) { let C: any; var C: any; type C = 1; " ++
                "}",
        },
        .{ .offsets = &.{}, .source = "class A<C> { m() { type C = 1; } }" },
        .{
            .offsets = &.{},
            .source = "function f(C: any) { () => { let C: any; }; { let C: any; } " ++
                "}",
        },
    });
}

test "an export specifier of a namespace meets the exports of every body" {
    try expect_every_offset(&.{
        .{
            .offsets = &.{ 26, 35 },
            .source = "namespace C { let D: any; export { D } } namespace C { export " ++
                "let D: any; }",
        },
        .{
            .offsets = &.{ 14, 23 },
            .source = "namespace C { export { D } } namespace C { export let D: any; " ++
                "}",
        },
        .{
            .offsets = &.{26},
            .source = "namespace C { let D: any; export { D } } namespace C { let D: " ++
                "any; }",
        },
        .{
            .offsets = &.{ 26, 67, 76 },
            .source = "namespace C { let D: any; export { D } } namespace C { let D: " ++
                "any; export { D } }",
        },
        .{
            .offsets = &.{26},
            .source = "namespace C { type E = 1; export { E as D } } namespace C { " ++
                "export let D: any; }",
        },
        .{
            .offsets = &.{ 26, 35 },
            .source = "namespace C { type E = 1; export { E as D } } namespace C { " ++
                "export type D = 1; }",
        },
        .{
            .offsets = &.{ 45, 54 },
            .source = "namespace C { export let x: any; let D: any; export { D as x " ++
                "} }",
        },
        .{
            .offsets = &.{ 24, 33 },
            .source = "namespace C { enum E {} export { E as D } } namespace C { " ++
                "export namespace D {} }",
        },
        .{
            .offsets = &.{14},
            .source = "namespace C { export { Z as D } } namespace C { export let D: " ++
                "any; }",
        },
        .{
            .offsets = &.{43},
            .source = "declare namespace C { let D: any; export { D } } declare " ++
                "namespace C { let D: any; }",
        },
        .{
            .offsets = &.{41},
            .source = "declare module \"x\" { class E {} export { E as D } } declare " ++
                "module \"x\" { interface D {} }",
        },
        .{
            .offsets = &.{},
            .source = "declare module \"x\" { export { D } from \"y\"; } declare " ++
                "module \"x\" { export let D: any; }",
        },
        .{
            .offsets = &.{53},
            .source = "declare module \"x\" { export { D } from \"y\"; export { D } " ++
                "from \"z\"; }",
        },
        .{
            .offsets = &.{},
            .source = "declare module \"x\" { import { E } from \"y\"; export { E as " ++
                "D }; let D: any; }",
        },
        .{
            .offsets = &.{ 51, 60 },
            .source = "class C { static D = 1 } namespace C { let D: any; export { D " ++
                "} }",
        },
        .{
            .offsets = &.{ 39, 48 },
            .source = "enum C { D } namespace C { let D: any; export { D } " ++
                "}",
        },
    });
}

test "a static member named prototype is reported for a computed name too" {
    try expect_every_offset(&.{
        .{ .offsets = &.{17}, .source = "class Q { static [\"prototype\"] = 1 }" },
        .{ .offsets = &.{17}, .source = "class Q { static [\"prototype\"]: any }" },
        .{
            .offsets = &.{25},
            .source = "class Q { static declare [\"prototype\"]: any " ++
                "}",
        },
        .{
            .offsets = &.{26},
            .source = "class Q { static readonly [\"prototype\"] = 1 " ++
                "}",
        },
        .{
            .offsets = &.{26},
            .source = "class Q { static accessor [\"prototype\"] = 1 " ++
                "}",
        },
        .{ .offsets = &.{17}, .source = "class Q { static [\"prototype\"]() {} }" },
        .{ .offsets = &.{24}, .source = "class Q { static async *[\"prototype\"]() {} }" },
        .{
            .offsets = &.{21},
            .source = "class Q { static get [\"prototype\"]() { return 1; } " ++
                "}",
        },
        .{ .offsets = &.{21}, .source = "class Q { static set [\"prototype\"](a) {} }" },
        .{ .offsets = &.{17}, .source = "class Q { static [`prototype`] = 1 }" },
        .{
            .offsets = &.{},
            .source = "class Q { [\"prototype\"] = 1; [\"prototype\" + \"\"]() {} " ++
                "}",
        },
        .{ .offsets = &.{}, .source = "class Q { static [\"proto\"] = 1 }" },
        .{ .offsets = &.{}, .source = "declare class Q { static prototype: any }" },
        .{ .offsets = &.{}, .source = "declare class Q { static [\"prototype\"]: any }" },
        .{
            .offsets = &.{25},
            .source = "declare class Q { static [\"prototype\"](): any " ++
                "}",
        },
        .{
            .offsets = &.{29},
            .source = "declare class Q { static get prototype(): any " ++
                "}",
        },
        .{
            .offsets = &.{34},
            .source = "declare class Q { static accessor prototype: any " ++
                "}",
        },
        .{
            .offsets = &.{},
            .source = "declare namespace N { class Q { static [\"prototype\"]: any } " ++
                "}",
        },
    });
}

test "a clash of names that JavaScript accepts leaves the file readable" {
    try expect_readable(true, &.{
        "function f() { function D() {} { var D } }",
        "function D() {} { var D }",
        "function f(C) { function C() {} }",
        "function f() { function D() {} for (var D of []) {} }",
        "class Q { static [\"prototype\"] = 1 }",
        "class Q { static [\"prototype\"]() {} }",
    });

    try expect_readable(false, &.{
        "function f(C) { let C; var C; }",
        "function f() { let D; { var D } }",
        "class Q { static prototype = 1 }",
    });
}

test "a declaration file without exports reports a clash of names once" {
    try expect_every_offset(&.{
        .{
            .ambient = true,
            .offsets = &.{0},
            .source = "var D: any; declare var D: any;",
        },
        .{
            .ambient = true,
            .offsets = &.{ 0, 26 },
            .source = "var D: any; declare class D {}",
        },
        .{
            .ambient = true,
            .offsets = &.{ 0, 30 },
            .source = "{ var D: any; } declare class D {}",
        },
        .{
            .ambient = true,
            .offsets = &.{32},
            .source = "declare let D: any; declare let D: any;",
        },
        .{
            .ambient = true,
            .offsets = &.{ 18, 40 },
            .source = "declare interface D {} export interface D {}",
        },
    });
}

test "a global block with an export clause exports only what it names" {
    try expect_every_offset(&.{
        .{
            .offsets = &.{29},
            .source = "declare global { let D: any; export { D }; } export {};",
        },
        .{
            .offsets = &.{ 28, 48 },
            .source = "declare global { class D {} export { D }; class D {} } export {};",
        },
        .{
            .offsets = &.{ 35, 44 },
            .source = "declare global { export class D {} export { D }; } export {};",
        },
        .{
            .offsets = &.{ 29, 38 },
            .source = "declare global { let P: any; export { P as D }; export let D: " ++
                "any; } export {};",
        },
        .{
            .offsets = &.{29},
            .source = "declare global { let P: any; export { P as D }; function D(): " ++
                "void; } export {};",
        },
        .{
            .offsets = &.{ 29, 38 },
            .source = "declare global { let P: any; export { P as D }; } declare " ++
                "global { let D: any; } export {};",
        },
    });
}

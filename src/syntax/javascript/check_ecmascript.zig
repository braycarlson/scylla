const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Context = @import("check_context.zig").Context;
const Dialect = @import("dialect.zig").Dialect;
const EventsType = @import("../tree.zig").EventsType;
const Goal = @import("dialect.zig").Goal;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const Structure = @import("../tree.zig").Structure;
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const hoisted = @import("check_ecmascript/hoisted.zig");
const modules = @import("check_ecmascript/modules.zig");
const relex = @import("relex.zig");
pub const nodes = @import("check_ecmascript/nodes.zig");
pub const suppression = @import("check_ecmascript/suppression.zig");
pub const tokens = @import("check_ecmascript/tokens.zig");
const walk = @import("check_ecmascript/walk.zig");
pub const Hoisted = hoisted.Hoisted;
pub const is_always_reserved = tokens.is_always_reserved;
const Events = EventsType(Kind);
const Tree = TreeType(Kind);

const Case = struct {
    accepted: bool,
    ambient: bool = false,
    dialect: Dialect = .javascript,
    goal: Goal = .script,
    source: []const u8,
};

const Harness = struct {
    events: Events,
    parser: Parser,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    const cap: u32 = 4096;

    fn create(gpa: std.mem.Allocator) !*Harness {
        const harness = try gpa.create(Harness);
        errdefer gpa.destroy(harness);

        try harness.events.init(gpa, cap * 4);
        errdefer harness.events.deinit(gpa);

        harness.raw = try .init(gpa, cap);
        errdefer harness.raw.deinit(gpa);

        harness.tokens = try .init(gpa, cap);
        errdefer harness.tokens.deinit(gpa);

        harness.tree = try .init(gpa, .{
            .diagnostic_count_max = 128,
            .node_count_max = cap * 2,
        });

        assert(harness.raw.capacity() == cap);
        assert(harness.tokens.items.capacity() == cap);

        return harness;
    }

    fn destroy(harness: *Harness, gpa: std.mem.Allocator) void {
        assert(harness.raw.capacity() == cap);
        assert(harness.tokens.items.capacity() == cap);

        harness.tree.deinit(gpa);
        harness.tokens.deinit(gpa);
        harness.raw.deinit(gpa);
        harness.events.deinit(gpa);
        gpa.destroy(harness);
    }

    fn accepts(harness: *Harness, case: *const Case) !bool {
        assert(case.source.len <= std.math.maxInt(u32));
        assert(harness.raw.capacity() == cap);

        const structure = try relex.build(
            &harness.parser,
            case.source,
            .{ .raw = &harness.raw, .tokens = &harness.tokens },
            &harness.events,
            &harness.tree,
            .{ .ambient = case.ambient, .dialect = case.dialect, .goal = case.goal },
        );

        return structure == .complete and harness.tree.diagnostics.count() == 0;
    }
};

pub fn check(context: *const Context, tree: *Tree) Structure {
    assert(context.tokens.len == context.raw.len);
    assert(tree.count() <= std.math.maxInt(u32));

    var outcome: Structure = .complete;

    tokens.check_tokens(context, tree, &outcome);
    walk.run(context, tree, &outcome);

    if (tree.count() > 0) {
        if (tree.kind_at(0) == .program) {
            modules.check_module_exports(context, tree, &outcome, 0);
        }
    }

    return outcome;
}

fn expect_cases(cases: []const Case) !void {
    assert(cases.len > 0);
    assert(cases.len <= 256);

    const gpa = std.testing.allocator;
    const harness = try Harness.create(gpa);
    defer harness.destroy(gpa);

    for (cases) |case| {
        const actual = try harness.accepts(&case);

        if (actual != case.accepted) {
            std.debug.print(
                "\ncase failed: `{s}` (dialect={s}, goal={s}): got {}, want {}\n",
                .{
                    case.source,
                    @tagName(case.dialect),
                    @tagName(case.goal),
                    actual,
                    case.accepted,
                },
            );

            return error.TestUnexpectedResult;
        }
    }
}

test "strict mode tracking and non-simple directive prologues" {
    const cases = [_]Case{
        .{ .source = "'use strict'; with ({}) {}", .accepted = false },
        .{ .source = "\"use strict\"; with ({}) {}", .accepted = false },
        .{ .source = "'a'; 'use strict'; with ({}) {}", .accepted = false },
        .{ .source = "('use strict'); with ({}) {}", .accepted = true },
        .{ .source = "'use\\x20strict'; with ({}) {}", .accepted = true },
        .{ .source = "1; 'use strict'; with ({}) {}", .accepted = true },
        .{ .source = "with ({}) {}", .goal = .module, .accepted = false },
        .{ .source = "class C { m() { with ({}) {} } }", .accepted = false },
        .{ .source = "function f(a = 1) { 'use strict'; }", .accepted = false },
        .{ .source = "function f(...a) { 'use strict'; }", .accepted = false },
        .{ .source = "function f([a]) { 'use strict'; }", .accepted = false },
        .{ .source = "function f({a}) { 'use strict'; }", .accepted = false },
        .{ .source = "const f = (a = 1) => { 'use strict'; };", .accepted = false },
        .{ .source = "({ m(a = 1) { 'use strict'; } });", .accepted = false },
        .{ .source = "function f(a, b) { 'use strict'; }", .accepted = true },
        .{
            .source = "function f(this: any, a: number) { 'use strict'; }",
            .dialect = .typescript,
            .accepted = true,
        },
        .{ .source = "function f(a = 1) { ('use strict'); }", .accepted = true },
    };

    try expect_cases(&cases);
}

test "strict with, delete, eval, arguments, and reserved words" {
    const cases = [_]Case{
        .{ .source = "with ({}) {}", .accepted = true },
        .{ .source = "delete x;", .accepted = true },
        .{ .source = "'use strict'; delete x;", .accepted = false },
        .{ .source = "'use strict'; delete (x);", .accepted = false },
        .{ .source = "'use strict'; delete undefined;", .accepted = false },
        .{ .source = "'use strict'; delete o.x;", .accepted = true },
        .{ .source = "var eval = 1; eval = 2; eval++;", .accepted = true },
        .{ .source = "'use strict'; var eval = 1;", .accepted = false },
        .{ .source = "'use strict'; let arguments = 1;", .accepted = false },
        .{ .source = "function eval() { 'use strict'; }", .accepted = false },
        .{ .source = "function f(arguments) { 'use strict'; }", .accepted = false },
        .{ .source = "'use strict'; eval = 1;", .accepted = false },
        .{ .source = "'use strict'; arguments++;", .accepted = false },
        .{ .source = "'use strict'; ({ eval } = x);", .accepted = false },
        .{ .source = "'use strict'; [arguments] = x;", .accepted = false },
        .{ .source = "'use strict'; try {} catch (eval) {}", .accepted = false },
        .{ .source = "class eval {}", .accepted = false },
        .{ .source = "import eval from 'm';", .goal = .module, .accepted = false },
        .{ .source = "import { a as arguments } from 'm';", .goal = .module, .accepted = false },
        .{ .source = "'use strict'; o.eval = 1;", .accepted = true },
        .{ .source = "var implements = 1; var let = 2; var yield = 3;", .accepted = true },
        .{ .source = "'use strict'; var implements = 1;", .accepted = false },
        .{ .source = "'use strict'; var interface = 1;", .accepted = false },
        .{ .source = "'use strict'; var package = 1;", .accepted = false },
        .{ .source = "'use strict'; var private = 1;", .accepted = false },
        .{ .source = "'use strict'; var protected = 1;", .accepted = false },
        .{ .source = "'use strict'; var public = 1;", .accepted = false },
        .{ .source = "'use strict'; var static = 1;", .accepted = false },
        .{ .source = "'use strict'; var yield = 1;", .accepted = false },
        .{
            .source = "interface I {} class C implements I { private x = 1; public y = 2; }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
    };

    try expect_cases(&cases);
}

test "legacy octal numbers and string escapes in strict js and typescript" {
    const cases = [_]Case{
        .{ .source = "x = 017; y = 08; z = '\\01\\8\\9';", .accepted = true },
        .{ .source = "'use strict'; x = 017;", .accepted = false },
        .{ .source = "'use strict'; x = 00;", .accepted = false },
        .{ .source = "'use strict'; x = 08;", .accepted = false },
        .{ .source = "'use strict'; x = 09.5;", .accepted = false },
        .{ .source = "'use strict'; x = '\\01';", .accepted = false },
        .{ .source = "'use strict'; x = '\\1';", .accepted = false },
        .{ .source = "'use strict'; x = '\\8';", .accepted = false },
        .{ .source = "'use strict'; x = '\\9';", .accepted = false },
        .{ .source = "'use strict'; x = '\\08';", .accepted = false },
        .{ .source = "'\\01'; 'use strict';", .accepted = false },
        .{ .source = "function f() { '\\8'; 'use strict'; }", .accepted = false },
        .{ .source = "'\\01'; 1; 'use strict';", .accepted = true },
        .{ .source = "'use strict'; x = '\\0'; y = '\\0a'; z = '\\\\8';", .accepted = true },
        .{ .source = "'use strict'; x = 0; y = 0.5; z = 0o77;", .accepted = true },
        .{ .source = "x = 017;", .dialect = .typescript, .accepted = false },
        .{ .source = "x = 08;", .dialect = .typescript, .accepted = false },
        .{ .source = "x = '\\01';", .dialect = .typescript, .accepted = false },
        .{ .source = "x = '\\8';", .dialect = .tsx, .accepted = false },
        .{ .source = "const x = <div a=\"\\1\" />;", .dialect = .tsx, .accepted = true },
    };

    try expect_cases(&cases);
}

test "duplicate parameters and let as lexical name" {
    const cases = [_]Case{
        .{ .source = "function f(a, a) {}", .accepted = true },
        .{ .source = "function* g(a, a) {}", .accepted = true },
        .{ .source = "async function f(a, a) {}", .accepted = true },
        .{ .source = "'use strict'; function f(a, a) {}", .accepted = false },
        .{ .source = "function f(a, a) { 'use strict'; }", .accepted = false },
        .{ .source = "const f = (a, a) => {};", .accepted = false },
        .{ .source = "({ m(a, a) {} });", .accepted = false },
        .{ .source = "class C { m(a, a) {} }", .accepted = false },
        .{ .source = "function f(a = 1, a) {}", .accepted = false },
        .{ .source = "function f({a}, a) {}", .accepted = false },
        .{ .source = "function f(a, ...a) {}", .accepted = false },
        .{ .source = "let let = 1;", .accepted = false },
        .{ .source = "const let = 1;", .accepted = false },
        .{ .source = "let { let } = x;", .accepted = false },
        .{ .source = "let [let] = x;", .accepted = false },
        .{ .source = "for (let let of x) {}", .accepted = false },
        .{ .source = "for (const let in x) {}", .accepted = false },
        .{ .source = "{ using let = x; }", .accepted = false },
        .{ .source = "var let = 1; let { let: a } = x;", .accepted = true },
    };

    try expect_cases(&cases);
}

test "lexical redeclarations and typescript declaration merging" {
    const cases = [_]Case{
        .{ .source = "let a; let a;", .accepted = false },
        .{ .source = "let a; var a;", .accepted = false },
        .{ .source = "var a; let a;", .accepted = false },
        .{ .source = "{ let a; { var a; } }", .accepted = false },
        .{ .source = "function f(a) { let a; }", .accepted = false },
        .{ .source = "for (let a = 1; ; ) { var a; }", .accepted = false },
        .{ .source = "for (let a of x) var a;", .accepted = false },
        .{ .source = "switch (x) { case 1: let a; case 2: var a; }", .accepted = false },
        .{ .source = "try {} catch ({e}) { var e; }", .accepted = false },
        .{ .source = "try {} catch (e) { let e; }", .accepted = false },
        .{ .source = "class C { static { let a; var a; } }", .accepted = false },
        .{ .source = "class C { static { let a; function a() {} } }", .accepted = false },
        .{ .source = "function f() {} function f() {}", .goal = .module, .accepted = false },
        .{ .source = "'use strict'; { function f() {} function f() {} }", .accepted = false },
        .{ .source = "{ async function f() {} async function f() {} }", .accepted = false },
        .{ .source = "{ function* f() {} function* f() {} }", .accepted = false },
        .{ .source = "function f(a) { var a; }", .accepted = true },
        .{ .source = "try {} catch (e) { var e; }", .accepted = true },
        .{ .source = "{ function f() {} function f() {} }", .accepted = true },
        .{ .source = "class C { static { function f() {} function f() {} } }", .accepted = true },
        .{ .source = "class C { static { var a; function a() {} } }", .accepted = true },
        .{ .source = "var a; { let a; }", .accepted = true },
        .{
            .source = "interface A {} interface A {} namespace N {} namespace N {}",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "enum E { A } enum E { B = 1 } class C {} namespace C {}",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "function f(x: number): void; function f(x: any) {} namespace f {}",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "import type { T } from 'm'; const T = 1;",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
    };

    try expect_cases(&cases);
}

test "declaration positions, for-in initializers, using, and missing initializers" {
    const cases = [_]Case{
        .{ .source = "if (a) let x = 1;", .accepted = false },
        .{ .source = "if (a) const x = 1;", .accepted = false },
        .{ .source = "if (a) class C {}", .accepted = false },
        .{ .source = "if (a) async function f() {}", .accepted = false },
        .{ .source = "if (a) function* g() {}", .accepted = false },
        .{ .source = "'use strict'; if (a) function f() {}", .accepted = false },
        .{ .source = "while (a) function f() {}", .accepted = false },
        .{ .source = "if (a) l: function f() {}", .accepted = false },
        .{ .source = "if (a) function f() {} else function g() {}", .accepted = true },
        .{ .source = "l: function f() {}", .accepted = true },
        .{ .source = "if (a) interface I {}", .dialect = .typescript, .accepted = false },
        .{ .source = "if (a) type T = 1;", .dialect = .typescript, .accepted = false },
        .{ .source = "for (var a = 1 in b) {}", .accepted = true },
        .{ .source = "'use strict'; for (var a = 1 in b) {}", .accepted = false },
        .{ .source = "for (var [a] = 1 in b) {}", .accepted = false },
        .{ .source = "for (var a = 1 of b) {}", .accepted = false },
        .{ .source = "using x = a;", .accepted = false },
        .{ .source = "using x = a;", .goal = .module, .accepted = true },
        .{ .source = "{ using x = a; }", .accepted = true },
        .{ .source = "if (c) using x = a;", .accepted = false },
        .{ .source = "function f() { await using x = a; }", .accepted = false },
        .{ .source = "async function f() { await using x = a; }", .accepted = true },
        .{ .source = "await using x = a;", .goal = .module, .accepted = true },
        .{ .source = "{ using { a } = x; }", .accepted = false },
        .{ .source = "{ using x; }", .accepted = false },
        .{ .source = "const x;", .accepted = false },
        .{ .source = "let [a];", .accepted = false },
        .{ .source = "var { a };", .accepted = false },
        .{ .source = "declare const x: number;", .dialect = .typescript, .accepted = true },
        .{ .source = "for (const x of y) {} for (let [a] of y) {}", .accepted = true },
    };

    try expect_cases(&cases);
}

test "arguments, super, new.target, import.meta, return, and labels" {
    const cases = [_]Case{
        .{ .source = "class C { x = arguments; }", .accepted = false },
        .{ .source = "class C { x = () => arguments; }", .accepted = false },
        .{ .source = "class C { static { arguments; } }", .accepted = false },
        .{ .source = "class C { static { arguments: ; } }", .accepted = true },
        .{ .source = "class C { x = () => { arguments: ; }; }", .accepted = true },
        .{ .source = "class C { x = this.arguments; y = { arguments: 1 }; }", .accepted = true },
        .{ .source = "class C { x = function() { return arguments; }; }", .accepted = true },
        .{ .source = "function f() { class C { [arguments] = 1; } }", .accepted = true },
        .{ .source = "class C { constructor() { super(); } }", .accepted = false },
        .{ .source = "class C extends B { m() { super(); } }", .accepted = false },
        .{ .source = "class C extends B { constructor() { super(); } }", .accepted = true },
        .{
            .source = "class C extends B { constructor() { const f = () => super(); } }",
            .accepted = true,
        },
        .{
            .source = "class C extends B { constructor() {" ++
                " class D { constructor() { super(); } } } }",
            .accepted = false,
        },
        .{ .source = "function f() { return super.x; }", .accepted = false },
        .{ .source = "class C { [super.x]() {} }", .accepted = false },
        .{
            .source = "class C { x = super.y; static { super.z; } m() { super.w; } }",
            .accepted = true,
        },
        .{ .source = "({ m() { return super.x; } });", .accepted = true },
        .{ .source = "new.target;", .accepted = false },
        .{ .source = "new.target;", .goal = .module, .accepted = false },
        .{ .source = "new.target;", .goal = .commonjs, .accepted = true },
        .{ .source = "const f = () => new.target;", .accepted = false },
        .{ .source = "const f = () => new.target;", .goal = .commonjs, .accepted = true },
        .{
            .source = "new.target;",
            .dialect = .typescript,
            .goal = .commonjs,
            .accepted = false,
        },
        .{
            .source = "const f = () => new.target;",
            .dialect = .typescript,
            .goal = .commonjs,
            .accepted = false,
        },
        .{ .source = "function f() { return () => new.target; }", .accepted = true },
        .{ .source = "class C { x = new.target; static { new.target; } }", .accepted = true },
        .{ .source = "import.meta;", .goal = .script, .accepted = false },
        .{ .source = "import.meta;", .goal = .commonjs, .accepted = false },
        .{ .source = "import.meta;", .goal = .module, .accepted = true },
        .{ .source = "return 1;", .goal = .script, .accepted = false },
        .{ .source = "return 1;", .goal = .module, .accepted = false },
        .{ .source = "return 1;", .goal = .commonjs, .accepted = true },
        .{
            .source = "if (x) { return; }",
            .dialect = .typescript,
            .goal = .commonjs,
            .accepted = false,
        },
        .{
            .source = "return 1;",
            .dialect = .typescript,
            .goal = .commonjs,
            .accepted = false,
        },
        .{ .source = "function f() { class C { static { return; } } }", .accepted = false },
        .{ .source = "break;", .accepted = false },
        .{ .source = "switch (x) { case 1: continue; }", .accepted = false },
        .{ .source = "a: { continue a; }", .accepted = false },
        .{ .source = "break missing;", .accepted = false },
        .{ .source = "a: a: ;", .accepted = false },
        .{ .source = "while (1) { function f() { break; } }", .accepted = false },
        .{ .source = "while (1) { class C { static { break; } } }", .accepted = false },
        .{ .source = "a: ; a: ; b: { break b; } c: while (1) { continue c; }", .accepted = true },
    };

    try expect_cases(&cases);
}

test "private names, class constructors, element names, and accessors" {
    const cases = [_]Case{
        .{ .source = "class C { m() { return this.#x; } }", .accepted = false },
        .{ .source = "class C { #x; #x; }", .accepted = false },
        .{ .source = "class C { static #x; #x; }", .accepted = false },
        .{ .source = "class C extends this.#x { #x; }", .accepted = false },
        .{ .source = "class C { #x; m() { return super.#x; } }", .accepted = false },
        .{ .source = "({ #m() {} });", .accepted = false },
        .{ .source = "interface I { #x: number; }", .dialect = .typescript, .accepted = false },
        .{ .source = "class C { #x; get #a() {} set #a(v) {} [this.#x]() {} }", .accepted = true },
        .{
            .source = "class A { #x; m() { class B { n() { return #x in this; } } } }",
            .accepted = true,
        },
        .{ .source = "class C { #x; m() { delete this.#x; } }", .accepted = false },
        .{ .source = "class C { #x; m() { delete (this.#x); } }", .accepted = false },
        .{ .source = "class C { #x; m() { delete this?.#x; } }", .accepted = false },
        .{ .source = "class C { #x; m() { delete this.#x.y; } }", .accepted = true },
        .{ .source = "class C { async constructor() {} }", .accepted = false },
        .{ .source = "class C { *constructor() {} }", .accepted = false },
        .{ .source = "class C { get constructor() {} }", .accepted = false },
        .{ .source = "class C { set constructor(v) {} }", .accepted = false },
        .{ .source = "class C { #constructor() {} }", .accepted = false },
        .{ .source = "class C { constructor() {} 'constructor'() {} }", .accepted = false },
        .{ .source = "class C { static constructor() {} ['constructor']() {} }", .accepted = true },
        .{
            .source = "class C { constructor(a: number); constructor(a: any) {} }",
            .dialect = .typescript,
            .accepted = true,
        },
        .{ .source = "class C { constructor = 1; }", .accepted = false },
        .{ .source = "class C { static constructor = 1; }", .accepted = false },
        .{ .source = "class C { static prototype = 1; }", .accepted = false },
        .{ .source = "class C { static prototype() {} }", .accepted = false },
        .{ .source = "class C { prototype = 1; static ['prototype']() {} }", .accepted = true },
        .{ .source = "({ get x(a) {} });", .accepted = false },
        .{ .source = "({ set x() {} });", .accepted = false },
        .{ .source = "({ set x(a, b) {} });", .accepted = false },
        .{ .source = "({ set x(...a) {} });", .accepted = false },
        .{ .source = "class C { get x() {} set x(v = 1) {} }", .accepted = true },
        .{
            .source = "class C { get x(this: C) {} set x(this: C, v: number) {} }",
            .dialect = .typescript,
            .accepted = false,
        },
    };

    try expect_cases(&cases);
}

test "assignment targets, destructuring, rest, proto, optional chains, and operators" {
    const cases = [_]Case{
        .{ .source = "1 = 2;", .accepted = false },
        .{ .source = "this = 1;", .accepted = false },
        .{ .source = "function f() { new.target++; }", .accepted = false },
        .{ .source = "f() &&= 1;", .accepted = false },
        .{ .source = "f`a` = 1;", .accepted = false },
        .{ .source = "import(a) = 1;", .accepted = false },
        .{ .source = "a?.b = 1;", .accepted = false },
        .{ .source = "f() = 1; f()++; for (f() in o) {}", .goal = .script, .accepted = true },
        .{ .source = "[f()] = x;", .accepted = false },
        .{ .source = "({ a: f() } = x);", .accepted = false },
        .{ .source = "({ ...f() } = x);", .accepted = false },
        .{ .source = "({ ...{a} } = x);", .accepted = false },
        .{ .source = "([a]) = x;", .accepted = false },
        .{ .source = "({ a = 1 } = x); [...{a}] = x; ({ ...a.b } = x);", .accepted = true },
        .{ .source = "[...a, b] = x;", .accepted = false },
        .{ .source = "[...a,] = x;", .accepted = false },
        .{ .source = "[...a = 1] = x;", .accepted = false },
        .{ .source = "let { ...a, b } = x;", .accepted = false },
        .{ .source = "let { ...{a} } = x;", .accepted = false },
        .{ .source = "function f(...a, b) {}", .accepted = false },
        .{ .source = "function f(...a,) {}", .accepted = false },
        .{ .source = "function f(...a = 1) {}", .accepted = false },
        .{ .source = "({ a = 1 });", .accepted = false },
        .{ .source = "({ __proto__: 1, __proto__: 2 });", .accepted = false },
        .{ .source = "({ '__proto__': 1, \"__proto__\": 2 });", .accepted = false },
        .{ .source = "({ __proto__: 1, ['__proto__']: 2, __proto__() {} });", .accepted = true },
        .{ .source = "({ __proto__: a, __proto__: b } = x);", .accepted = true },
        .{ .source = "a?.b`x`;", .accepted = false },
        .{ .source = "new a?.b();", .accepted = false },
        .{ .source = "(a?.b)`x`; new (a?.b)();", .accepted = true },
        .{ .source = "a ?? b && c;", .accepted = false },
        .{ .source = "a || b ?? c;", .accepted = false },
        .{ .source = "(a ?? b) && c; a ?? (b || c);", .accepted = true },
        .{ .source = "-a ** b;", .accepted = false },
        .{ .source = "!a ** b;", .accepted = false },
        .{ .source = "async function f() { await a ** b; }", .accepted = false },
        .{ .source = "<number>a ** b;", .dialect = .typescript, .accepted = false },
        .{ .source = "(-a) ** b; a ** -b; a++ ** b;", .accepted = true },
    };

    try expect_cases(&cases);
}

test "throw newline, html comments, assert clause, enum, and decorators" {
    const cases = [_]Case{
        .{ .source = "throw\n1;", .accepted = false },
        .{ .source = "throw 1; throw (\n1\n);", .accepted = true },
        .{ .source = "<!-- comment\n", .goal = .module, .accepted = false },
        .{ .source = "--> comment\n", .goal = .module, .accepted = false },
        .{ .source = "<!-- comment\n--> comment\n", .goal = .script, .accepted = true },
        .{
            .source = "import x from 'y' assert { type: 'json' };",
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export * from 'y' assert { type: 'json' };",
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "import x from 'y' with { type: 'json' };",
            .goal = .module,
            .accepted = true,
        },
        .{ .source = "var enum = 1;", .accepted = false },
        .{ .source = "x = enum;", .accepted = false },
        .{ .source = "enum: ;", .accepted = false },
        .{ .source = "enum E { A }", .dialect = .typescript, .accepted = true },
        .{ .source = "o.enum = ({ enum: 1 }).enum;", .accepted = true },
        .{ .source = "@dec().x class C {}", .dialect = .typescript, .accepted = false },
        .{ .source = "@a?.b class C {}", .dialect = .typescript, .accepted = false },
        .{ .source = "@x`t` class C {}", .dialect = .typescript, .accepted = false },
        .{ .source = "@new X() class C {}", .dialect = .typescript, .accepted = false },
        .{ .source = "@a()() class C {}", .dialect = .typescript, .accepted = false },
        .{
            .source = "@ export class E {}",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{ .source = "@ class {} class D {}", .dialect = .typescript, .accepted = false },
        .{
            .source = "@dec @a.b.c() @(dec().x) class C {}",
            .dialect = .typescript,
            .accepted = true,
        },
        .{ .source = "@dec<number>() class C {}", .dialect = .typescript, .accepted = true },
    };

    try expect_cases(&cases);
}

test "module declarations, exports, imports, and escaped keywords" {
    const cases = [_]Case{
        .{ .source = "import 'a';", .goal = .script, .accepted = false },
        .{ .source = "{ import 'a'; }", .goal = .module, .accepted = false },
        .{ .source = "export const x = 1;", .goal = .script, .accepted = false },
        .{
            .source = "declare module 'a' { export const x: number; }",
            .dialect = .typescript,
            .goal = .script,
            .accepted = true,
        },
        .{
            .source = "namespace N { export const y = 1; }",
            .dialect = .typescript,
            .goal = .script,
            .accepted = true,
        },
        .{
            .source = "export const a = 1; export const a = 2;",
            .goal = .module,
            .accepted = false,
        },
        .{ .source = "export default 1; export default 2;", .goal = .module, .accepted = false },
        .{
            .source = "export { a as 'x', b as x } from 'm';",
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export type T = number; export const T = 1;",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{ .source = "export { missing };", .goal = .module, .accepted = false },
        .{
            .source = "const a = 1; export { a }; export { b } from 'm';",
            .goal = .module,
            .accepted = true,
        },
        .{ .source = "var \\u0069f = 1;", .accepted = false },
        .{ .source = "f\\u0061lse = 1;", .accepted = false },
        .{ .source = "async function f() { void \\u0061wait; }", .accepted = false },
        .{ .source = "function* g() { void \\u0079ield; }", .accepted = false },
        .{ .source = "'use strict'; var \\u0069mplements = 1;", .accepted = false },
        .{ .source = "const { \\u0069f } = x;", .accepted = false },
        .{ .source = "class \\u006cet {}", .accepted = false },
        .{
            .source = "o.\\u0069f = ({ \\u0069f: 1 }).\\u0069f; var l\\u0065t = 1;",
            .accepted = true,
        },
        .{ .source = "export { 'a' };", .goal = .module, .accepted = false },
        .{ .source = "export { do };", .goal = .module, .accepted = false },
        .{
            .source = "const a = 1; export { a as '\\uD800' };",
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "import { '\\uD800' as a } from 'm';",
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export { 'a' } from 'm'; const a = 1; export { a as '\\uD800\\uDC00' };",
            .goal = .module,
            .accepted = true,
        },
        .{ .source = "import { if } from 'm';", .goal = .module, .accepted = false },
        .{ .source = "import { 'a' } from 'm';", .goal = .module, .accepted = false },
        .{
            .source = "import { type if } from 'm';",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "import { if as x, 'a' as y } from 'm';",
            .goal = .module,
            .accepted = true,
        },
    };

    try expect_cases(&cases);
}

test "dynamic import, import attributes, and regex literals" {
    const cases = [_]Case{
        .{ .source = "import();", .accepted = false },
        .{ .source = "import(a, b, c);", .accepted = false },
        .{ .source = "import(...a);", .accepted = false },
        .{ .source = "new import(a);", .accepted = false },
        .{ .source = "typeof import;", .accepted = false },
        .{ .source = "import.defer();", .accepted = false },
        .{ .source = "import.defer(...a);", .accepted = false },
        .{ .source = "new import.defer(a);", .accepted = false },
        .{ .source = "import.defer;", .accepted = false },
        .{
            .source = "import('a'); import('a', {}); import('a',); import.defer('a');",
            .accepted = true,
        },
        .{ .source = "new (import('a'))();", .accepted = true },
        .{
            .source = "import x from 'm' with { type: 'json', 'type': 'js' };",
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "import x from 'm' with { type: 123 };",
            .goal = .module,
            .accepted = false,
        },
        .{ .source = "/a/gg;", .accepted = false },
        .{ .source = "/a/uv;", .accepted = false },
        .{ .source = "/a{2,1}/;", .accepted = false },
        .{ .source = "/(?<=a)?/;", .accepted = false },
        .{ .source = "/\\p{Nope}/u;", .accepted = false },
        .{ .source = "/\\p{RGI_Emoji}/u;", .accepted = false },
        .{ .source = "/[^\\p{RGI_Emoji}]/v;", .accepted = false },
        .{ .source = "/a/gi; /\\p{ASCII}/u; /[\\p{RGI_Emoji}]/v;", .accepted = true },
    };

    try expect_cases(&cases);
}

test "labelled function redeclarations and strict or typescript call targets" {
    const cases = [_]Case{
        .{ .source = "{ l: function f() {} let f; }", .accepted = false },
        .{ .source = "try {} catch (f) { l: function f() {} }", .accepted = false },
        .{ .source = "function g() { l: function f() {} let f; }", .accepted = false },
        .{
            .source = "switch (0) { case 1: l: function f() {} case 2: let f; }",
            .accepted = false,
        },
        .{ .source = "l: function f() {} let f;", .accepted = false },
        .{ .source = "{ l: function f() {} var f; }", .accepted = false },
        .{ .source = "l: function f() {} var f;", .accepted = true },
        .{ .source = "function g(f) { l: function f() {} }", .accepted = true },
        .{ .source = "{ l: function f() {} function f() {} }", .accepted = true },
        .{ .source = "function g() { { l: function f() {} } let f; }", .accepted = true },
        .{ .source = "'use strict'; f() = 1;", .accepted = false },
        .{ .source = "'use strict'; (f()) = 1;", .accepted = false },
        .{ .source = "'use strict'; f() += 1;", .accepted = false },
        .{ .source = "'use strict'; ++f();", .accepted = false },
        .{ .source = "'use strict'; f()--;", .accepted = false },
        .{ .source = "'use strict'; for (f() of x);", .accepted = false },
        .{ .source = "'use strict'; for (f() in x);", .accepted = false },
        .{ .source = "export {}; f() = 1;", .goal = .module, .accepted = false },
        .{ .source = "class C { m() { f() = 1; } }", .accepted = false },
        .{ .source = "f() = 1;", .dialect = .typescript, .accepted = false },
        .{ .source = "(f()) = 1;", .dialect = .typescript, .accepted = false },
        .{ .source = "f()++;", .dialect = .typescript, .accepted = false },
        .{ .source = "for (f() in x);", .dialect = .typescript, .accepted = false },
        .{ .source = "a.b<number> = 1;", .dialect = .typescript, .accepted = false },
        .{ .source = "f() = 1; (f()) += 1; ++f(); for (f() of x);", .accepted = true },
    };

    try expect_cases(&cases);
}

test "typescript declaration merging accepts tsc merges and rejects value clashes" {
    const cases = [_]Case{
        .{
            .source = "declare namespace axios { interface AxiosStatic {} } " ++
                "declare const axios: axios.AxiosStatic;",
            .dialect = .typescript,
            .accepted = true,
        },
        .{
            .source = "namespace N { export interface I {} } const N = 1;",
            .dialect = .typescript,
            .accepted = true,
        },
        .{
            .source = "namespace N { export const x = 1; } const N = 1;",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "namespace N { export const x = 1; } var N = 1;",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "namespace N { export enum E { A } } const N = 1;",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "declare function C(): void; declare class C {}",
            .dialect = .typescript,
            .accepted = true,
        },
        .{
            .source = "declare class C {} function C() {}",
            .dialect = .typescript,
            .accepted = true,
        },
        .{
            .source = "class C {} function C() {}",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "import { X } from 'm'; const X = 42;",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "import { N } from 'm'; namespace N { export type F = 1; }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "import { a, a } from 'm';",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
    };

    try expect_cases(&cases);
}

test "typescript global exports and cts commonjs modules" {
    const cases = [_]Case{
        .{
            .source = "declare global { class Model {} } export { Model };",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "declare global { export import Alias = Foo; } export { Alias };",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "declare global { class Model {} } export { Missing };",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "import type { A } from './b'; import * as fs from 'fs'; " ++
                "export const x = 1; export {};",
            .dialect = .typescript,
            .goal = .commonjs,
            .accepted = true,
        },
        .{
            .source = "import * as fs from 'fs';",
            .dialect = .javascript,
            .goal = .commonjs,
            .accepted = false,
        },
        .{
            .source = "export const x = 1;",
            .dialect = .javascript,
            .goal = .commonjs,
            .accepted = false,
        },
    };

    try expect_cases(&cases);
}

test "typescript ambient rest comma, strict words, eval, and static prototype" {
    const cases = [_]Case{
        .{
            .source = "declare function foo(...args: any[],): void;",
            .dialect = .typescript,
            .accepted = true,
        },
        .{
            .source = "declare class C { m(...a: any[],): void; }",
            .dialect = .typescript,
            .accepted = true,
        },
        .{
            .source = "let x: (...a: number[],) => void;",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "export declare namespace N { " ++
                "export var static: any; export var yield: any; }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export var static: any; export var yield: any;",
            .ambient = true,
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export declare function f(static: any, arguments: any): void;",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export declare namespace N { export var eval: any; }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "declare class C { static prototype: number; }",
            .dialect = .typescript,
            .accepted = true,
        },
        .{
            .source = "class C { static prototype: number; }",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "export class C { static prototype: number; }",
            .ambient = true,
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
    };

    try expect_cases(&cases);
}

test "typescript ambient eval classes and ambient arguments variables" {
    const cases = [_]Case{
        .{ .source = "declare class eval {}", .dialect = .typescript, .accepted = true },
        .{
            .source = "export declare class eval {}",
            .ambient = true,
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "declare namespace N { class eval {} }",
            .dialect = .typescript,
            .accepted = true,
        },
        .{
            .source = "declare module \"m\" { class eval {} }",
            .dialect = .typescript,
            .accepted = true,
        },
        .{
            .source = "export {}; declare global { class eval {} }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export {}; declare var arguments: any;",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export {}; declare let arguments: any;",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export {}; declare const arguments: any;",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export declare let arguments: any;",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export {}; declare namespace N { var arguments: any; }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "\"use strict\"; declare let arguments: any;",
            .dialect = .typescript,
            .accepted = false,
        },
    };

    try expect_cases(&cases);
}

test "typescript decorators with non-null assertions" {
    const cases = [_]Case{
        .{ .source = "@x! class C {}", .dialect = .typescript, .accepted = true },
        .{ .source = "@x!() class C {}", .dialect = .typescript, .accepted = true },
        .{ .source = "@x!.y() class C {}", .dialect = .typescript, .accepted = true },
        .{ .source = "@x.y!() class C {}", .dialect = .typescript, .accepted = true },
        .{ .source = "@x!!() class C {}", .dialect = .typescript, .accepted = true },
        .{ .source = "class C { @x! m() {} }", .dialect = .typescript, .accepted = true },
        .{
            .source = "class C { @Input() !event: any; }",
            .dialect = .typescript,
            .accepted = true,
        },
        .{ .source = "class C { m(@x! a: any) {} }", .dialect = .typescript, .accepted = true },
        .{ .source = "@this.x class C {}", .dialect = .typescript, .accepted = false },
        .{ .source = "@(x)! class C {}", .dialect = .typescript, .accepted = false },
        .{ .source = "@x!()() class C {}", .dialect = .typescript, .accepted = false },
        .{ .source = "@x()!.y class C {}", .dialect = .typescript, .accepted = false },
        .{ .source = "@x!?.y class C {}", .dialect = .typescript, .accepted = false },
    };

    try expect_cases(&cases);
}

test "typescript super restrictions and function expression await/yield names" {
    const cases = [_]Case{
        .{
            .source = "class B {} class C extends B { constructor() { super(); " ++
                "() => { var obj = { [(super(), 'prop')]() {} }; }; } }",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "class B {} class C extends B { constructor() { super(); " ++
                "() => { var obj = { [(super(), 'prop')]() {} }; }; } }",
            .dialect = .javascript,
            .accepted = true,
        },
        .{
            .source = "class B {} class A extends B { m() { class C { [super.x]() {} } } }",
            .dialect = .typescript,
            .accepted = true,
        },
        .{
            .source = "class C { m() { super.x; } }",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "class C { constructor() { super.x; } }",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "class C { m() { super[x]; } }",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "const o = { m() { super.x; } };",
            .dialect = .typescript,
            .accepted = true,
        },
        .{
            .source = "async function f() { const x = function await() {}; }",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "async function* f() { const x = function yield() {}; }",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "function* f() { const x = function yield() {}; }",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "async function f() { const x = function await() {}; }",
            .dialect = .javascript,
            .accepted = true,
        },
        .{
            .source = "function* f() { const x = function yield() {}; }",
            .dialect = .javascript,
            .accepted = true,
        },
    };

    try expect_cases(&cases);
}

test "typescript enum await/yield and strict labeled declarations" {
    const cases = [_]Case{
        .{
            .source = "async function* t(x: any) { enum E { foo = await x } }",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "function* t() { enum E { foo = (yield 1) as any } }",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "enum E { foo = (async () => await 1)() as any }",
            .dialect = .typescript,
            .accepted = true,
        },
        .{
            .source = "export {}; label: interface I {}",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export {}; label: var x = 1;",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export {}; label: type T = number;",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export {}; label: enum E {}",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "class C { m() { label: var x = 1; } }",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "label: var x = 1;",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "export {}; label: var x = 1;",
            .dialect = .javascript,
            .goal = .module,
            .accepted = true,
        },
    };

    try expect_cases(&cases);
}

test "typescript for-in initializers, top-level using, and regex escapes" {
    const cases = [_]Case{
        .{
            .source = "for (var a = 1 in X) {}",
            .dialect = .typescript,
            .accepted = false,
        },
        .{
            .source = "for (var a = 1 in X) {}",
            .dialect = .javascript,
            .accepted = true,
        },
        .{
            .source = "using z = { [Symbol.dispose]() {} };",
            .dialect = .typescript,
            .accepted = true,
        },
        .{
            .source = "await using z = { [Symbol.asyncDispose]() {} };",
            .dialect = .typescript,
            .accepted = true,
        },
        .{
            .source = "using z = { [Symbol.dispose]() {} };",
            .dialect = .javascript,
            .accepted = false,
        },
        .{
            .source = "/\\1/; /\\8/; /(a)\\2/; /\\p{L}/; /\\00/; /\\u{61}/; /\\k<a>/;",
            .dialect = .javascript,
            .accepted = true,
        },
        .{ .source = "/\\1/;", .dialect = .typescript, .accepted = false },
        .{ .source = "/\\8/;", .dialect = .typescript, .accepted = false },
        .{ .source = "/(a)\\2/;", .dialect = .typescript, .accepted = false },
        .{ .source = "/\\p{L}/;", .dialect = .typescript, .accepted = false },
        .{ .source = "/\\00/;", .dialect = .typescript, .accepted = false },
        .{ .source = "/\\u{61}/;", .dialect = .typescript, .accepted = false },
        .{ .source = "/\\k<a>/;", .dialect = .typescript, .accepted = false },
        .{ .source = "/[?&]/v;", .dialect = .typescript, .accepted = true },
        .{ .source = "/\\A/u;", .dialect = .typescript, .accepted = false },
        .{ .source = "/\\z/v;", .dialect = .typescript, .accepted = false },
        .{ .source = "/\\Z/u;", .dialect = .typescript, .accepted = false },
        .{ .source = "/\\A/u; /\\z/v; /\\Z/u;", .dialect = .javascript, .accepted = true },
        .{
            .source = "export const x = {\n    // @ts-ignore\n    end: /\\1/,\n};",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export const x = {\n    // @ts-expect-error\n    end: /\\1/,\n};",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export const x = {\n    /* @ts-ignore */\n    end: /\\1/,\n};",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export const x = {\n    // @ts-ignore\n    // note\n    end: /\\1/,\n};",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "// @ts-nocheck\nexport const x = { end: /\\1/ };",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export const x = {\n    // @ts-ignore\n    a: 1,\n    end: /\\1/,\n};",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export const x = { /* @ts-ignore */ end: /\\1/ };",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "import source a from \"./a.wasm\";",
            .dialect = .typescript,
            .goal = .commonjs,
            .accepted = false,
        },
        .{
            .source = "import source a from \"./a.wasm\";",
            .ambient = true,
            .dialect = .typescript,
            .goal = .commonjs,
            .accepted = true,
        },
        .{
            .source = "import defer * as a from \"./a.js\";",
            .dialect = .typescript,
            .goal = .commonjs,
            .accepted = true,
        },
        .{
            .source = "import.source(\"./a.wasm\");",
            .dialect = .typescript,
            .goal = .commonjs,
            .accepted = true,
        },
        .{
            .source = "import source from \"./a.wasm\";",
            .dialect = .typescript,
            .goal = .commonjs,
            .accepted = true,
        },
        .{ .source = "var yield = 1;", .dialect = .typescript, .accepted = false },
        .{ .source = "var let = 1;", .dialect = .typescript, .accepted = false },
        .{ .source = "var eval = 1;", .dialect = .typescript, .accepted = false },
        .{ .source = "arguments = 1;", .dialect = .typescript, .accepted = false },
        .{ .source = "function f(eval: any) {}", .dialect = .typescript, .accepted = false },
        .{ .source = "label: function f() {}", .dialect = .typescript, .accepted = false },
        .{ .source = "<!-- c\nalert(1);\n", .goal = .commonjs, .accepted = true },
        .{ .source = "<!-- c\n--> d\nalert(1);\n", .goal = .commonjs, .accepted = true },
        .{ .source = "<!-- c\nalert(1);\n", .goal = .module, .accepted = false },
        .{
            .source = "<!-- c\nalert(1);\n",
            .dialect = .typescript,
            .goal = .commonjs,
            .accepted = false,
        },
    };

    try expect_cases(&cases);
}

test "typescript namespace bodies forbid await outside async functions in modules" {
    const cases = [_]Case{
        .{
            .source = "export {}; namespace N { const x = await 42; }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export {}; namespace N.O { for await (const x of y) {} }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export {}; namespace N { await using x = y; }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export {}; namespace N { for (await using x of y) {} }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export {}; namespace N { export const x = await 42; }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export {}; namespace N { namespace M { const x = await 42; } }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export {}; namespace N { namespace M { for await (const x of y) {} } }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export {}; module M { const x = await 42; }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "export {}; module M { for await (const x of y) {} }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = false,
        },
        .{
            .source = "namespace N { const x = await 42; }",
            .dialect = .typescript,
            .goal = .script,
            .accepted = false,
        },
        .{
            .source = "namespace N.O { for await (const x of y) {} }",
            .dialect = .typescript,
            .goal = .script,
            .accepted = false,
        },
        .{
            .source = "export {}; namespace N { async function f() { " ++
                "const x = await 42; for await (const a of b) {} await using u = v; } }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export {}; namespace N { export const f = async () => await 42; }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export {}; namespace N { class C { async m() { return await 42; } } }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export {}; declare namespace N { export const await: number; }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export {}; declare module \"m\" { export const await: number; }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export {}; declare namespace N { export function f(await: any): void; }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export {}; namespace await { export const x = 1; }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export {}; namespace N { type await = number; }",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
        .{
            .source = "export {}; const x = await 42; " ++
                "for await (const a of b) {} await using u = v;",
            .dialect = .typescript,
            .goal = .module,
            .accepted = true,
        },
    };

    try expect_cases(&cases);
}

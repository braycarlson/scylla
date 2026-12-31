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
const slash_count_max = @import("lex.zig").slash_count_max;
const Events = EventsType(Kind);
const Tree = TreeType(Kind);
const token_count_max: u32 = 1 << 13;

const Fault = struct {
    kind: Diagnostic.Kind,
    offset: u32,
};

const Case = struct {
    dialect: Dialect = .javascript,
    fault: ?Fault = null,
    goal: Goal = .script,
    source: []const u8,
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
            .diagnostic_count_max = 1 << 7,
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

    fn parse(machine: *Machine, case: *const Case) !void {
        assert(case.source.len > 0);
        assert(case.source.len <= std.math.maxInt(u32));

        const structure = try relex.build(
            &machine.parser,
            case.source,
            .{ .raw = &machine.raw, .tokens = &machine.tokens },
            &machine.events,
            &machine.tree,
            .{ .dialect = case.dialect, .goal = case.goal },
        );

        try std.testing.expect(structure == .complete);
    }

    fn fault_first(machine: *const Machine) ?Fault {
        assert(machine.raw.capacity() == token_count_max);
        assert(machine.tokens.items.capacity() == token_count_max);

        const diagnostics = machine.tree.diagnostic_slice();
        if (diagnostics.len == 0) return null;

        var earliest = diagnostics[0];

        for (diagnostics[1..]) |held| {
            if (held.span.offset < earliest.span.offset) earliest = held;
        }

        return .{ .kind = earliest.kind, .offset = earliest.span.offset };
    }
};

fn expect_faults(cases: []const Case) !void {
    assert(cases.len > 0);
    assert(cases.len <= 256);

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (cases) |*case| {
        try machine.parse(case);

        std.testing.expectEqualDeep(case.fault, machine.fault_first()) catch |err| {
            std.debug.print("\ncase failed: `{s}` ({t}, {t})\n", .{
                case.source,
                case.dialect,
                case.goal,
            });

            return err;
        };
    }
}

test "an iteration head takes any member target and names an initializer at its declaration" {
    try expect_faults(&.{
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .source = "for (let x = 1 of y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .source = "for (let x = 1 in y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 11 },
            .source = "for (const x = 1 in y) {}",
        },
        .{ .source = "for (var x = 1 in y) {}" },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 23 },
            .source = "'use strict'; for (var x = 1 in y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .source = "for (var [x] = 1 in y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .source = "for (var x = 1 of y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 11 },
            .source = "for (const [x] = [] of y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 11 },
            .source = "for (const {x} = {} in y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 36 },
            .source = "async function f() { for await (var x = 1 of y) {} }",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 38 },
            .source = "async function f() { for await (const [x] = [] of y) {} }",
        },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 5 },
            .source = "for (x = 1 of y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 5 },
            .source = "for (x = 1 in y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 5 },
            .source = "for ([x] = 1 of y) {}",
        },
        .{ .source = "for (let x = (a in b);;) {}" },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .source = "for (let x = f(1) of y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .source = "for (let x = `a` of y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .source = "for (let x = /a/ of y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .source = "for (let x = 's' of y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .source = "for (let x = this of y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .source = "for (let x = b++ of y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 5 },
            .source = "for (1 of y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 5 },
            .source = "for (`a` of y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 5 },
            .source = "for (a++ of y) {}",
        },
        .{ .source = "for (var i = of;;) {}" },
        .{ .source = "for (var of of of) {}" },
        .{ .source = "for (of of of) {}" },
        .{ .source = "for (var i = a > of;;) {}" },
        .{ .source = "for (var i = 1 + of;;) {}" },
        .{ .source = "for (var i = (1, of);;) {}" },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .source = "for (var i = a => 1 of y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .source = "for (var i = a => {} of y) {}",
        },
        .{ .source = "function* g() { for (var x = yield of;;) {} }" },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .dialect = .typescript,
            .source = "for (let x = 1 of y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .dialect = .typescript,
            .source = "for (let x = 1 in y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 11 },
            .dialect = .typescript,
            .source = "for (const [x] = [] of y) {}",
        },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 5 },
            .dialect = .typescript,
            .source = "for (x = 1 of y) {}",
        },
        .{ .dialect = .typescript, .source = "for (x as any of y) {}" },
        .{ .dialect = .typescript, .source = "for (x as A<B> of y) {}" },
        .{ .dialect = .typescript, .source = "for (let i = a > of;;) {}" },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .dialect = .typescript,
            .source = "for (let i = x! of y) {}",
        },
        .{
            .dialect = .typescript,
            .source = "class C { #f!: number; m() { for (this.#f! of [1]) ; } }",
        },
        .{
            .dialect = .typescript,
            .source = "class C { #f!: number; m() { for (this.#f!! of [1]) ; } }",
        },
        .{
            .dialect = .typescript,
            .source = "class C { #f!: number; m() { for (this.#f of [1]) ; } }",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 11 },
            .source = "for (using x = 1 of y) {}",
        },
        .{ .source = "for (let async of y);" },
        .{ .source = "for (async of => {};;);" },
    });
}

test "a class heritage refuses a type assertion" {
    try expect_faults(&.{
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 16 },
            .dialect = .typescript,
            .source = "class C extends <any>A.B {}",
        },
        .{ .dialect = .typescript, .source = "class C extends (<any>A) {}" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 16 },
            .dialect = .tsx,
            .source = "class C extends <any>A {}",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 16 },
            .dialect = .typescript,
            .source = "class C extends <const>A {}",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 16 },
            .dialect = .typescript,
            .source = "class C extends <any>A<T> {}",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 22 },
            .dialect = .typescript,
            .source = "var C = class extends <any>A {};",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 37 },
            .dialect = .typescript,
            .source = "class C extends A {} class D extends <C>A {}",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 16 },
            .dialect = .tsx,
            .source = "class C extends <any>A</any> {}",
        },
        .{ .dialect = .typescript, .source = "class C extends f<T>(x) {}" },
        .{ .dialect = .typescript, .source = "class C extends (<T>(x) => x)(1) {}" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 16 },
            .dialect = .typescript,
            .source = "class C extends < {}",
        },
    });
}

test "a tagged template follows a non-null assertion that ends an optional chain" {
    try expect_faults(&.{
        .{ .dialect = .typescript, .source = "x = a?.b!`x${1}y`;" },
        .{ .dialect = .typescript, .source = "a?.()!`x`;" },
        .{ .dialect = .typescript, .source = "a?.[0]!`x`;" },
        .{
            .fault = .{ .kind = .invalid_optional_chain, .offset = 7 },
            .dialect = .typescript,
            .source = "a?.b!()`x`;",
        },
        .{
            .fault = .{ .kind = .invalid_optional_chain, .offset = 4 },
            .dialect = .typescript,
            .source = "a?.b`x`;",
        },
        .{ .dialect = .typescript, .source = "(a?.b!)`x`;" },
        .{ .dialect = .typescript, .source = "(a?.b)`x`;" },
        .{ .dialect = .typescript, .source = "a?.b.c!`x`;" },
        .{
            .fault = .{ .kind = .invalid_optional_chain, .offset = 5 },
            .dialect = .typescript,
            .source = "new a?.b!;",
        },
        .{ .dialect = .typescript, .source = "a!?.b!`x`;" },
        .{
            .fault = .{ .kind = .invalid_optional_chain, .offset = 7 },
            .dialect = .typescript,
            .source = "a?.b<T>`x`;",
        },
        .{ .dialect = .typescript, .source = "a?.b!`x``y`;" },
        .{ .dialect = .typescript, .source = "a?.b!!`x`;" },
        .{ .dialect = .typescript, .source = "a?.b!<T>`x`;" },
        .{
            .fault = .{ .kind = .invalid_optional_chain, .offset = 7 },
            .dialect = .typescript,
            .source = "a?.b!.c`x`;",
        },
        .{
            .fault = .{ .kind = .invalid_optional_chain, .offset = 8 },
            .dialect = .typescript,
            .source = "a?.b![0]`x`;",
        },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 0 },
            .dialect = .typescript,
            .source = "a?.b! = 1;",
        },
        .{
            .fault = .{ .kind = .invalid_delete, .offset = 7 },
            .dialect = .typescript,
            .source = "delete a?.b!;",
        },
    });
}

test "a private name is an accessor signature key and no other type member" {
    try expect_faults(&.{
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 17 },
            .dialect = .typescript,
            .source = "type T = { get #a: number };",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 18 },
            .dialect = .typescript,
            .source = "type T = { get #a };",
        },
        .{ .dialect = .typescript, .source = "type T = { set #a(v: number) };" },
        .{ .dialect = .typescript, .source = "type T = { get\n#a(): number };" },
        .{
            .fault = .{ .kind = .invalid_private_name, .offset = 16 },
            .dialect = .typescript,
            .source = "type T = { get; #a(): number };",
        },
        .{
            .fault = .{ .kind = .invalid_private_name, .offset = 21 },
            .dialect = .typescript,
            .source = "type T = { get(): 1; #a: number };",
        },
        .{
            .fault = .{ .kind = .invalid_private_name, .offset = 20 },
            .dialect = .typescript,
            .source = "type T = { readonly #a: number };",
        },
        .{ .dialect = .typescript, .source = "declare class C { get #a(): number; }" },
        .{
            .dialect = .typescript,
            .source = "interface I { get #a(): number; set #a(v: number); }",
        },
        .{
            .dialect = .typescript,
            .source = "declare namespace N { interface I { get #a(): number } }",
        },
        .{
            .fault = .{ .kind = .invalid_private_name, .offset = 15 },
            .dialect = .typescript,
            .source = "type T = { get #constructor(): number };",
        },
        .{ .dialect = .typescript, .source = "type T = { get #\\u0061(): number };" },
        .{
            .fault = .{ .kind = .invalid_private_name, .offset = 7 },
            .dialect = .typescript,
            .source = "({ get #a() { return 1; } });",
        },
        .{
            .fault = .{ .kind = .invalid_modifier, .offset = 19 },
            .dialect = .typescript,
            .source = "abstract class C { abstract get #a(): number; }",
        },
    });
}

test "a source phase import may break its line and refuses a type modifier" {
    try expect_faults(&.{
        .{ .goal = .module, .source = "import source\nx from 'x';" },
        .{ .goal = .module, .source = "import source /*\n*/ x from 'x';" },
        .{ .goal = .module, .source = "import source\n\nx from 'x';" },
        .{ .goal = .module, .source = "import source // c\nx from 'x';" },
        .{ .goal = .module, .source = "import source\nfrom\nfrom 'x';" },
        .{ .goal = .module, .source = "import source\nfrom 'x';" },
        .{ .goal = .module, .source = "import source from from 'x';" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 15 },
            .goal = .module,
            .source = "import source, x from 'x';",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 15 },
            .goal = .module,
            .source = "import source\nx, {y} from 'x';",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 14 },
            .goal = .module,
            .source = "import source\n{x} from 'x';",
        },
        .{ .goal = .module, .source = "import source source from 'x';" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 18 },
            .goal = .module,
            .source = "import source from;",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 15 },
            .goal = .module,
            .source = "import source\nx;",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 19 },
            .dialect = .typescript,
            .goal = .module,
            .source = "import type source x from 'x';",
        },
        .{ .dialect = .typescript, .goal = .module, .source = "import type source from 'x';" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 19 },
            .dialect = .typescript,
            .goal = .module,
            .source = "import type source\nx from 'x';",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 18 },
            .dialect = .typescript,
            .goal = .module,
            .source = "import type defer * as x from 'x';",
        },
        .{ .dialect = .typescript, .goal = .module, .source = "import defer * as x from 'x';" },
        .{ .dialect = .typescript, .goal = .module, .source = "import type * as x from 'x';" },
        .{ .dialect = .typescript, .goal = .module, .source = "import type, {x} from 'x';" },
        .{ .dialect = .typescript, .goal = .module, .source = "import type x = require('x');" },
    });
}

test "a reserved word never names a class or a type binding" {
    try expect_faults(&.{
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 6 },
            .dialect = .typescript,
            .source = "class implements {}",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 21 },
            .dialect = .typescript,
            .goal = .module,
            .source = "export default class implements {}",
        },
        .{ .dialect = .typescript, .source = "x = class implements I {};" },
        .{
            .dialect = .typescript,
            .goal = .module,
            .source = "@dec export default class implements I {}",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 6 },
            .source = "class implements {}",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 10 },
            .dialect = .typescript,
            .source = "interface enum {}",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 8 },
            .dialect = .typescript,
            .source = "class C<enum> {}",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 11 },
            .dialect = .typescript,
            .source = "class C<in enum> {}",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 10 },
            .dialect = .typescript,
            .source = "type T = <enum>() => void;",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 12 },
            .dialect = .typescript,
            .source = "type T = { [enum in K]: 1 };",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 25 },
            .dialect = .typescript,
            .source = "type T = A extends infer enum ? 1 : 2;",
        },
        .{
            .fault = .{ .kind = .expected_type, .offset = 10 },
            .dialect = .typescript,
            .source = "type T = [enum: 1];",
        },
        .{
            .fault = .{ .kind = .expected_type, .offset = 20 },
            .dialect = .typescript,
            .source = "interface I extends enum {}",
        },
        .{
            .fault = .{ .kind = .expected_type, .offset = 19 },
            .dialect = .typescript,
            .source = "class C implements enum {}",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 5 },
            .dialect = .typescript,
            .source = "type v\\u0061r = 1;",
        },
        .{ .dialect = .typescript, .source = "interface I { enum: 1; }" },
        .{ .dialect = .typescript, .source = "namespace N.enum {}" },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 13 },
            .dialect = .typescript,
            .goal = .module,
            .source = "import x = N.enum;",
        },
        .{ .dialect = .typescript, .source = "let x: enum;" },
        .{ .dialect = .typescript, .source = "let x: N.enum;" },
        .{
            .fault = .{ .kind = .expected_type, .offset = 13 },
            .dialect = .typescript,
            .source = "let x: Array<enum>;",
        },
        .{ .dialect = .typescript, .source = "let x: A | enum;" },
        .{
            .fault = .{ .kind = .expected_type, .offset = 8 },
            .dialect = .typescript,
            .source = "let x: [enum];",
        },
        .{
            .fault = .{ .kind = .expected_type, .offset = 11 },
            .dialect = .typescript,
            .source = "let x: [A, enum];",
        },
        .{
            .fault = .{ .kind = .expected_type, .offset = 8 },
            .dialect = .typescript,
            .source = "let x: [enum, A];",
        },
        .{ .dialect = .typescript, .source = "let x: [...enum];" },
        .{ .dialect = .typescript, .source = "let x: [a: enum];" },
        .{ .dialect = .typescript, .source = "let x: enum[];" },
        .{
            .fault = .{ .kind = .expected_type, .offset = 13 },
            .dialect = .typescript,
            .source = "let x: Array<enum[]>;",
        },
        .{
            .fault = .{ .kind = .expected_type, .offset = 14 },
            .dialect = .typescript,
            .source = "let x: Map<A, enum>;",
        },
        .{
            .fault = .{ .kind = .expected_type, .offset = 23 },
            .dialect = .typescript,
            .source = "interface I extends A, enum {}",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 13 },
            .dialect = .typescript,
            .goal = .module,
            .source = "import x = N.var;",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 13 },
            .dialect = .typescript,
            .goal = .module,
            .source = "import x = N.enum.M;",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 14 },
            .dialect = .typescript,
            .goal = .module,
            .source = "import type { enum } from 'a';",
        },
        .{
            .dialect = .typescript,
            .goal = .module,
            .source = "import { type enum as e } from 'a';",
        },
        .{ .dialect = .typescript, .goal = .module, .source = "export { enum } from 'a';" },
        .{ .dialect = .typescript, .source = "let x: { [K in enum]: 1 };" },
        .{ .dialect = .typescript, .source = "type T = enum;" },
    });
}

test "an escaped reserved word is reported at its own token" {
    try expect_faults(&.{
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 0 }, .source = "v\\u0061r x = 1;" },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 9 }, .source = "l\\u0065t x = 1;" },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 0 }, .source = "n\\u0065w X();" },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 0 }, .source = "\\u0069f (x) {}" },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 10 },
            .source = "if (x) {} \\u0065lse {}",
        },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 0 }, .source = "v\\u0061r: x;" },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 2 }, .source = "({v\\u0061r});" },
        .{ .source = "({v\\u0061r: 1}).v\\u0061r;" },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 2 }, .source = "f(v\\u0061r);" },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 4 }, .source = "let v\\u0061r = 1;" },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 0 },
            .source = "fun\\u0063tion f() {}",
        },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 0 }, .source = "cl\\u0061ss C {}" },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 0 }, .source = "retu\\u0072n x;" },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 0 }, .source = "\\u{76}ar x;" },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 0 }, .source = "\\u0065num x;" },
        .{ .goal = .module, .source = "import { v\\u0061r as x } from 'a';" },
        .{ .goal = .module, .source = "export { v\\u0061r } from 'a';" },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 0 },
            .goal = .module,
            .source = "\\u0065xport default 1;",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 13 },
            .source = "x: while (1) br\\u0065ak x;",
        },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 0 }, .source = "typ\\u0065of x;" },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 0 }, .source = "sup\\u0065r();" },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 0 }, .source = "thr\\u006fw x;" },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 0 }, .source = "v\\u0061r\nx = 1;" },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 0 },
            .dialect = .typescript,
            .source = "v\\u0061r x = 1;",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 0 },
            .dialect = .typescript,
            .source = "\\u0065num E {}",
        },
        .{ .dialect = .typescript, .source = "let x: v\\u0061r;" },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 10 },
            .dialect = .typescript,
            .source = "interface v\\u0061r {}",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 8 },
            .dialect = .typescript,
            .source = "class C<v\\u0061r> {}",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 0 },
            .dialect = .typescript,
            .source = "n\\u0065w X();",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 3 },
            .dialect = .typescript,
            .source = "l: br\\u0065ak l;",
        },
    });
}

test "a bare throw and an empty decorator are reported where the operand is missing" {
    try expect_faults(&.{
        .{
            .fault = .{ .kind = .illegal_newline_after_throw, .offset = 17 },
            .source = "function f() {\n  throw\n  ;\n}",
        },
        .{
            .fault = .{ .kind = .illegal_newline_after_throw, .offset = 17 },
            .source = "function f() {\n  throw\n}",
        },
        .{ .fault = .{ .kind = .illegal_newline_after_throw, .offset = 0 }, .source = "throw\n;" },
        .{
            .fault = .{ .kind = .illegal_newline_after_throw, .offset = 7 },
            .source = "if (a) throw\nelse b;",
        },
        .{ .fault = .{ .kind = .illegal_newline_after_throw, .offset = 0 }, .source = "throw\n" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 5 }, .source = "throw" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 5 }, .source = "throw;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 8 }, .source = "{ throw }" },
        .{
            .fault = .{ .kind = .illegal_newline_after_throw, .offset = 0 },
            .source = "throw /*\n*/ x;",
        },
        .{
            .fault = .{ .kind = .illegal_newline_after_throw, .offset = 0 },
            .source = "throw // c\n x;",
        },
        .{ .fault = .{ .kind = .illegal_newline_after_throw, .offset = 0 }, .source = "throw\nx;" },
        .{
            .fault = .{ .kind = .illegal_newline_after_throw, .offset = 0 },
            .source = "throw\nvar x;",
        },
        .{
            .fault = .{ .kind = .illegal_newline_after_throw, .offset = 0 },
            .source = "throw\nif (x) {}",
        },
        .{
            .fault = .{ .kind = .illegal_newline_after_throw, .offset = 21 },
            .source = "switch (a) { case 1: throw\ncase 2: }",
        },
        .{ .fault = .{ .kind = .expected_expression, .offset = 12 }, .source = "throw /* */ ;" },
        .{ .fault = .{ .kind = .illegal_newline_after_throw, .offset = 0 }, .source = "throw\n}" },
        .{
            .fault = .{ .kind = .illegal_newline_after_throw, .offset = 3 },
            .source = "do throw\nwhile (1)",
        },
        .{
            .fault = .{ .kind = .illegal_newline_after_throw, .offset = 0 },
            .source = "throw\n=> 1;",
        },
        .{
            .fault = .{ .kind = .illegal_newline_after_throw, .offset = 0 },
            .source = "throw\n) 1;",
        },
        .{
            .fault = .{ .kind = .invalid_decorator, .offset = 2 },
            .goal = .module,
            .source = "@ export class E {}",
        },
        .{
            .fault = .{ .kind = .invalid_decorator, .offset = 2 },
            .dialect = .typescript,
            .goal = .module,
            .source = "@ export class E {}",
        },
        .{
            .fault = .{ .kind = .invalid_decorator, .offset = 2 },
            .goal = .module,
            .source = "@ export default class F {}",
        },
        .{
            .fault = .{ .kind = .invalid_decorator, .offset = 2 },
            .dialect = .typescript,
            .goal = .module,
            .source = "@ export default class F {}",
        },
        .{
            .fault = .{ .kind = .invalid_decorator, .offset = 2 },
            .goal = .module,
            .source = "@\nexport default class {}",
        },
        .{
            .fault = .{ .kind = .invalid_decorator, .offset = 2 },
            .dialect = .typescript,
            .goal = .module,
            .source = "@\nexport default class {}",
        },
        .{
            .fault = .{ .kind = .invalid_decorator, .offset = 3 },
            .goal = .module,
            .source = "@  export class E {}",
        },
        .{
            .fault = .{ .kind = .invalid_decorator, .offset = 3 },
            .dialect = .typescript,
            .goal = .module,
            .source = "@  export class E {}",
        },
        .{
            .fault = .{ .kind = .invalid_decorator, .offset = 10 },
            .goal = .module,
            .source = "@ /* c */ export class E {}",
        },
        .{
            .fault = .{ .kind = .invalid_decorator, .offset = 10 },
            .dialect = .typescript,
            .goal = .module,
            .source = "@ /* c */ export class E {}",
        },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 2 }, .source = "@ ;" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 2 },
            .dialect = .typescript,
            .source = "@ ;",
        },
        .{
            .fault = .{ .kind = .invalid_decorator, .offset = 2 },
            .source = "@ class {} class D {}",
        },
        .{
            .fault = .{ .kind = .invalid_decorator, .offset = 2 },
            .dialect = .typescript,
            .source = "@ class {} class D {}",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 12 },
            .source = "class C { @\nstatic m() {} }",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 12 },
            .dialect = .typescript,
            .source = "class C { @\nstatic m() {} }",
        },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 1 }, .source = "@" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 1 },
            .dialect = .typescript,
            .source = "@",
        },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 6 }, .source = "@ // c" },
        .{ .fault = .{ .kind = .expected_identifier, .offset = 12 }, .source = "class C { @ }" },
        .{
            .fault = .{ .kind = .expected_identifier, .offset = 12 },
            .dialect = .typescript,
            .source = "class C { @ }",
        },
        .{ .source = "@ abstract class E {}" },
        .{ .dialect = .typescript, .source = "@ abstract class E {}" },
        .{ .fault = .{ .kind = .invalid_decorator, .offset = 2 }, .source = "@ @x class E {}" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 15 },
            .dialect = .typescript,
            .source = "@ @x class E {}",
        },
        .{ .fault = .{ .kind = .expected_expression, .offset = 2 }, .source = "@() class E {}" },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 2 },
            .dialect = .typescript,
            .source = "@() class E {}",
        },
    });
}

test "jsx refuses the comma operator and reads a const tag as type parameters in tsx" {
    try expect_faults(&.{
        .{ .source = "x = <T extends X></T>;" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 17 },
            .dialect = .tsx,
            .source = "x = <const a=\"1\" />;",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 17 },
            .dialect = .tsx,
            .source = "x = <const a={1} />;",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 19 },
            .dialect = .tsx,
            .source = "x = <const a = \"1\" />;",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 17 },
            .dialect = .tsx,
            .source = "x = <const a=\"1\"></const>;",
        },
        .{
            .fault = .{ .kind = .expected_identifier, .offset = 11 },
            .dialect = .tsx,
            .source = "x = <const extends=\"1\" />;",
        },
        .{ .dialect = .tsx, .source = "x = <const extends />;" },
        .{ .dialect = .tsx, .source = "x = <const extends/>;" },
        .{ .dialect = .tsx, .source = "x = <const/>;" },
        .{ .dialect = .tsx, .source = "x = <const a/>;" },
        .{ .dialect = .tsx, .source = "x = <const a></const>;" },
        .{ .dialect = .tsx, .source = "x = <const T = unknown>(a: T) => a;" },
        .{ .dialect = .tsx, .source = "x = <const T,>(a: T) => a;" },
        .{ .dialect = .tsx, .source = "x = <const T extends U>(a: T) => a;" },
        .{ .dialect = .tsx, .source = "x = <T = 1>(a: T) => a;" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 10 },
            .dialect = .tsx,
            .source = "x = <T=\"1\"/>;",
        },
        .{ .dialect = .tsx, .source = "x = <T extends=\"1\"/>;" },
        .{ .dialect = .tsx, .source = "x = <T extends/>;" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 16 },
            .dialect = .tsx,
            .source = "x = <T extends U/>;",
        },
        .{ .dialect = .tsx, .source = "x = <a b=\"1\"/>;" },
        .{ .dialect = .tsx, .source = "x = <const.a b=\"1\"/>;" },
        .{ .dialect = .tsx, .source = "x = <const:a b=\"1\"/>;" },
        .{ .dialect = .tsx, .source = "x = <const a:b=\"1\"/>;" },
        .{
            .fault = .{ .kind = .unmatched_bracket, .offset = 18 },
            .dialect = .tsx,
            .source = "x = <const T>(a) => a;",
        },
        .{
            .fault = .{ .kind = .unmatched_bracket, .offset = 12 },
            .dialect = .tsx,
            .source = "x = <T>(a) => a;",
        },
        .{ .fault = .{ .kind = .invalid_jsx_comma, .offset = 4 }, .source = "<a>{a, b}</a>;" },
        .{ .fault = .{ .kind = .invalid_jsx_comma, .offset = 6 }, .source = "<a b={a, b} />;" },
        .{ .source = "<a>{(a, b)}</a>;" },
        .{ .fault = .{ .kind = .invalid_jsx_comma, .offset = 4 }, .source = "<a>{a, b, c}</a>;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 6 }, .source = "<a>{a,}</a>;" },
        .{ .fault = .{ .kind = .invalid_jsx_comma, .offset = 4 }, .source = "<a>{,a}</a>;" },
        .{ .fault = .{ .kind = .unmatched_bracket, .offset = 8 }, .source = "<a {...b, c} />;" },
        .{ .fault = .{ .kind = .invalid_jsx_comma, .offset = 4 }, .source = "<a>{a, <b/>}</a>;" },
        .{ .source = "<a>{f(a, b)}</a>;" },
        .{ .fault = .{ .kind = .unmatched_bracket, .offset = 6 }, .source = "<a>{a b}</a>;" },
        .{ .fault = .{ .kind = .unmatched_bracket, .offset = 5 }, .source = "<a>{a;}</a>;" },
        .{
            .fault = .{ .kind = .invalid_jsx_comma, .offset = 4 },
            .dialect = .tsx,
            .source = "<a>{a, b}</a>;",
        },
        .{
            .fault = .{ .kind = .invalid_jsx_comma, .offset = 6 },
            .dialect = .tsx,
            .source = "<a b={a, b} />;",
        },
        .{
            .fault = .{ .kind = .invalid_jsx_comma, .offset = 7 },
            .dialect = .tsx,
            .source = "<a>{...b, c}</a>;",
        },
        .{
            .fault = .{ .kind = .invalid_jsx_comma, .offset = 17 },
            .dialect = .tsx,
            .source = "const x = <a>{...b, c}</a>;",
        },
        .{
            .fault = .{ .kind = .invalid_jsx_comma, .offset = 4 },
            .dialect = .tsx,
            .source = "<a>{a, b, c}</a>;",
        },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 6 },
            .dialect = .tsx,
            .source = "<a>{a,}</a>;",
        },
        .{
            .fault = .{ .kind = .invalid_jsx_comma, .offset = 4 },
            .dialect = .tsx,
            .source = "<a>{,a}</a>;",
        },
        .{
            .fault = .{ .kind = .invalid_jsx_comma, .offset = 4 },
            .dialect = .tsx,
            .source = "<a>{a, <b/>}</a>;",
        },
        .{ .dialect = .tsx, .source = "<a>{f(a, b)}</a>;" },
        .{
            .fault = .{ .kind = .unmatched_bracket, .offset = 6 },
            .dialect = .tsx,
            .source = "<a>{a b}</a>;",
        },
        .{
            .fault = .{ .kind = .unmatched_bracket, .offset = 5 },
            .dialect = .tsx,
            .source = "<a>{a;}</a>;",
        },
    });
}

test "import.meta and new.target follow the commonjs goal of each dialect" {
    try expect_faults(&.{
        .{
            .dialect = .typescript,
            .goal = .commonjs,
            .source = "const x = import.meta; export {};",
        },
        .{ .dialect = .typescript, .goal = .commonjs, .source = "const x = import.meta;" },
        .{
            .dialect = .typescript,
            .goal = .commonjs,
            .source = "export const u = import.meta.url;",
        },
        .{
            .dialect = .typescript,
            .goal = .commonjs,
            .source = "function f() { return import.meta.url; } export {};",
        },
        .{
            .fault = .{ .kind = .invalid_return, .offset = 9 },
            .dialect = .typescript,
            .goal = .commonjs,
            .source = "if (x) { return; }",
        },
        .{
            .fault = .{ .kind = .invalid_expression, .offset = 0 },
            .dialect = .typescript,
            .goal = .commonjs,
            .source = "new.target;",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 7 },
            .dialect = .typescript,
            .goal = .commonjs,
            .source = "import.met;",
        },
        .{ .dialect = .typescript, .goal = .module, .source = "const x = import.meta;" },
        .{
            .fault = .{ .kind = .invalid_import, .offset = 10 },
            .goal = .commonjs,
            .source = "const x = import.meta;",
        },
        .{ .goal = .commonjs, .source = "new.target;" },
        .{ .goal = .commonjs, .source = "const f = () => new.target;" },
        .{ .goal = .commonjs, .source = "function f() { new.target } return;" },
        .{ .goal = .commonjs, .source = "class C { x = new.target; }" },
        .{ .fault = .{ .kind = .invalid_expression, .offset = 0 }, .source = "new.target;" },
        .{ .dialect = .typescript, .goal = .module, .source = "import.meta;" },
        .{ .goal = .module, .source = "import.meta;" },
    });
}

test "less-than follows a function or a class only where the brace closed a value" {
    try expect_faults(&.{
        .{ .source = "x = new class {} < y;" },
        .{ .dialect = .tsx, .source = "x = new class {} < y;" },
        .{ .dialect = .tsx, .source = "x = new function(){} < y;" },
        .{ .source = "f = () => class {} < y;" },
        .{ .dialect = .tsx, .source = "f = () => class {} < y;" },
        .{ .dialect = .tsx, .source = "f = () => function(){} < y;" },
        .{ .source = "switch (x) { case class {} < y: }" },
        .{ .dialect = .tsx, .source = "switch (x) { case class {} < y: }" },
        .{ .dialect = .tsx, .source = "switch (x) { case function(){} < y: }" },
        .{ .source = "x = a > class {} < y;" },
        .{ .dialect = .tsx, .source = "x = a > class {} < y;" },
        .{ .dialect = .tsx, .source = "x = a > function(){} < y;" },
        .{ .source = "x = a >> class {} < y;" },
        .{ .dialect = .tsx, .source = "x = a >> class {} < y;" },
        .{ .dialect = .tsx, .source = "x = a >> function(){} < y;" },
        .{ .source = "x = a >>> class {} < y;" },
        .{ .dialect = .tsx, .source = "x = a >>> class {} < y;" },
        .{ .dialect = .tsx, .source = "x = a >>> function(){} < y;" },
        .{ .source = "x = `${class {} < y}`;" },
        .{ .dialect = .tsx, .source = "x = `${class {} < y}`;" },
        .{ .dialect = .tsx, .source = "x = `${function(){} < y}`;" },
        .{ .source = "x = a ? 1 : class {} < y;" },
        .{ .dialect = .tsx, .source = "x = a ? 1 : class {} < y;" },
        .{ .dialect = .tsx, .source = "x = a ? 1 : function(){} < y;" },
        .{ .source = "x = {k: class {} < y};" },
        .{ .dialect = .tsx, .source = "x = {k: class {} < y};" },
        .{ .dialect = .tsx, .source = "x = {k: function(){} < y};" },
        .{ .source = "x = {default: class {} < y};" },
        .{ .dialect = .tsx, .source = "x = {default: class {} < y};" },
        .{ .dialect = .tsx, .source = "x = {default: function(){} < y};" },
        .{ .source = "x = {k: 1, j: class {} < y};" },
        .{ .dialect = .tsx, .source = "x = {k: 1, j: class {} < y};" },
        .{ .dialect = .tsx, .source = "x = {k: 1, j: function(){} < y};" },
        .{ .source = "x = [class {} < y];" },
        .{ .dialect = .tsx, .source = "x = [class {} < y];" },
        .{ .dialect = .tsx, .source = "x = [function(){} < y];" },
        .{ .source = "f(a ? b : class {} < y);" },
        .{ .dialect = .tsx, .source = "f(a ? b : class {} < y);" },
        .{ .dialect = .tsx, .source = "f(a ? b : function(){} < y);" },
        .{ .source = "label: function f(){}\n<a/>;" },
        .{ .source = "async: function f(){}\n<a/>;" },
        .{ .source = "a: b: function f(){}\n<a/>;" },
        .{ .source = "switch (x) { case 1: function f(){}\n<a/>; }" },
        .{ .source = "switch (x) { default: function f(){}\n<a/>; }" },
        .{ .source = "switch (x) { case 1: class C {}\n<a/>; }" },
        .{ .source = "switch (x) { case y ? 1 : 2: function f(){}\n<a/>; }" },
        .{ .source = "switch (x) { case f(1): case 2: async function f(){}\n<a/>; }" },
        .{ .source = "switch (x) { default: class C {}\n<a/>; }" },
        .{ .source = "x = <a>{function(){} < y}</a>;" },
        .{ .source = "x = <a>{class {} < y}</a>;" },
        .{ .source = "x = <a b={{c: 1} < y}/>;" },
        .{ .source = "x = <a>{{} < y}</a>;" },
        .{ .source = "x = <a>{() => { return <b/>; }}</a>;" },
        .{ .source = "x = <a>{() => {}\n}</a>;" },
        .{ .source = "x = `${{} < y}`;" },
        .{ .source = "x = new {} < y;" },
        .{ .source = "switch (x) { case {} < y: }" },
        .{ .source = "x = () => {}\n<a/>;" },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 26 },
            .source = "x = () => function(){}\n<a/>;",
        },
        .{ .source = "x = () => { function f(){}\n<a/>; }" },
        .{ .source = "if (x) { l: function f(){}\n<a/>; }" },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 16 },
            .source = "x = class {}\n<a/>;",
        },
        .{ .source = "function f() {}\n<a/>;" },
        .{ .goal = .module, .source = "export default function f() {}\n<a/>;" },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 23 },
            .source = "x = `${function(){}\n<a/>}`;",
        },
        .{ .dialect = .tsx, .source = "switch (x) { case 1: function f(){}\n<a/>; }" },
        .{ .dialect = .tsx, .source = "switch (x) { default: function f(){}\n<a/>; }" },
        .{ .dialect = .tsx, .source = "switch (x) { case 1: class C {}\n<a/>; }" },
        .{ .dialect = .tsx, .source = "switch (x) { case y ? 1 : 2: function f(){}\n<a/>; }" },
        .{
            .dialect = .tsx,
            .source = "switch (x) { case f(1): case 2: async function f(){}\n<a/>; }",
        },
        .{ .dialect = .tsx, .source = "switch (x) { default: class C {}\n<a/>; }" },
        .{ .dialect = .tsx, .source = "x = <a>{function(){} < y}</a>;" },
        .{ .dialect = .tsx, .source = "x = <a>{class {} < y}</a>;" },
        .{ .dialect = .tsx, .source = "x = <a b={{c: 1} < y}/>;" },
        .{ .dialect = .tsx, .source = "x = <a>{{} < y}</a>;" },
        .{ .dialect = .tsx, .source = "x = <a>{() => { return <b/>; }}</a>;" },
        .{ .dialect = .tsx, .source = "x = <a>{() => {}\n}</a>;" },
        .{ .dialect = .tsx, .source = "x = `${{} < y}`;" },
        .{ .dialect = .tsx, .source = "x = new {} < y;" },
        .{ .dialect = .tsx, .source = "switch (x) { case {} < y: }" },
        .{ .dialect = .tsx, .source = "x = () => {}\n<a/>;" },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 26 },
            .dialect = .tsx,
            .source = "x = () => function(){}\n<a/>;",
        },
        .{ .dialect = .tsx, .source = "x = () => { function f(){}\n<a/>; }" },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 16 },
            .dialect = .tsx,
            .source = "x = class {}\n<a/>;",
        },
        .{ .dialect = .tsx, .source = "function f() {}\n<a/>;" },
        .{ .dialect = .tsx, .goal = .module, .source = "export default function f() {}\n<a/>;" },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 23 },
            .dialect = .tsx,
            .source = "x = `${function(){}\n<a/>}`;",
        },
        .{ .dialect = .tsx, .source = "class A<T> {}\n<a/>;" },
        .{ .dialect = .tsx, .source = "type X = A<T>\nfunction f() {}\n<a/>;" },
        .{ .dialect = .tsx, .source = "let x: A<T>\nclass C {}\n<a/>;" },
        .{ .dialect = .tsx, .source = "function f(): A<T> {}\n<a/>;" },
        .{ .dialect = .tsx, .source = "x = f<T>\nfunction g() {}\n<a/>;" },
        .{ .dialect = .tsx, .source = "interface I<T> {}\n<a/>;" },
        .{ .source = "switch (x) { case y ? 1 : 2: function f(){}\n<a/>; }" },
        .{ .source = "switch (x) { case y ? 1 : b: function f(){}\n<a/>; }" },
        .{ .source = "x = p ? q ? 1 : b : function(){} < y;" },
        .{ .source = "x = p ? q ? 1 : b : {} < y;" },
        .{ .source = "switch (x) { case y ? 1 : 2: {}\n<a/>; }" },
        .{ .source = "switch (x) { case 1: x ? y : function(){} < y; }" },
        .{ .source = "l: x ? y : {} < y;" },
        .{ .source = "switch (x) { case 1: y ? 1 : {} < y; }" },
        .{ .source = "switch (x) { case a?.b: function f(){}\n<a/>; }" },
        .{ .source = "switch (x) { case y ?? 1: function f(){}\n<a/>; }" },
        .{ .dialect = .tsx, .source = "switch (x) { case y ? 1 : 2: function f(){}\n<a/>; }" },
        .{ .dialect = .tsx, .source = "switch (x) { case y ? 1 : b: function f(){}\n<a/>; }" },
        .{ .dialect = .tsx, .source = "x = p ? q ? 1 : b : function(){} < y;" },
        .{ .dialect = .tsx, .source = "x = p ? q ? 1 : b : {} < y;" },
        .{ .dialect = .tsx, .source = "switch (x) { case y ? 1 : 2: {}\n<a/>; }" },
        .{ .dialect = .tsx, .source = "switch (x) { case 1: x ? y : function(){} < y; }" },
        .{ .dialect = .tsx, .source = "l: x ? y : {} < y;" },
        .{ .dialect = .tsx, .source = "switch (x) { case 1: y ? 1 : {} < y; }" },
        .{ .dialect = .tsx, .source = "switch (x) { case a?.b: function f(){}\n<a/>; }" },
        .{ .dialect = .tsx, .source = "switch (x) { case y ?? 1: function f(){}\n<a/>; }" },
    });
}

test "a number or a string that ends badly names the first wrong character" {
    try expect_faults(&.{
        .{ .fault = .{ .kind = .expected_expression, .offset = 6 }, .source = "x = 1n_;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 8 }, .source = "x = 0x1n_;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 6 }, .source = "x = 1n__;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 6 }, .source = "x = 1n1;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 6 }, .source = "x = 1nn;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 6 }, .source = "x = 1na;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 8 }, .source = "x = 0b1n1;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 8 }, .source = "x = 0x1n1;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 8 }, .source = "x = 0b1n_1;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 8 }, .source = "x = 0o7n__;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 6 }, .source = "x = 1__0n_;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 5 }, .source = "x = 1_n;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 5 }, .source = "x = 1_n_;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 7 }, .source = "x = 0x1_n_;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 6 }, .source = "x = 0x_1n_;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 4 }, .source = "x = 01n;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 4 }, .source = "x = 01n_;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 4 }, .source = "x = 1.5n;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 4 }, .source = "x = 1.5n_;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 4 }, .source = "x = 1e5n;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 4 }, .source = "x = 1en_;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 6 }, .source = "x = 0n_;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 4 }, .source = "x = 00n;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 4 }, .source = "x = 09n_;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 4 }, .source = "x = 3in;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 5 }, .source = "x = 3_in;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 6 }, .source = "x = 0xn;" },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 6 }, .source = "x = 1n\u{e9};" },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 6 }, .source = "x = 1n\\u0061;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 8 }, .source = "x = 1_1n_;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 8 }, .source = "x = 1_1nz;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 9 }, .source = "x = <a b=\"c />;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 9 }, .source = "x = <a b='c />;" },
        .{ .fault = .{ .kind = .expected_expression, .offset = 9 }, .source = "x = <a b=\"c" },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 15 },
            .source = "x = <a b=\"c\" d=\"e />;",
        },
        .{ .fault = .{ .kind = .expected_expression, .offset = 9 }, .source = "x = <a b=\"" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 22 },
            .source = "x = <a b=\"c />;\ny = \"z\";",
        },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 15 },
            .source = "x = <a b=\"c\" d='e />;\n</a>",
        },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 10 }, .source = "x = <a b={\"c} />;" },
        .{ .source = "x = <a b=\"c\nd\" />;" },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 12 },
            .source = "x = <a><b c=\"d></b></a>;",
        },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 9 },
            .source = "x = <a b=c\"d\" />",
        },
    });
}

test "an early error ahead of a parse error is reported first" {
    try expect_faults(&.{
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 0 },
            .source = "1 = 2;\nf(a b);",
        },
        .{ .fault = .{ .kind = .invalid_assignment_target, .offset = 0 }, .source = "1 = 2;\n{ (" },
        .{ .fault = .{ .kind = .invalid_return, .offset = 0 }, .source = "return;\nlet x = ;" },
        .{
            .fault = .{ .kind = .invalid_expression, .offset = 0 },
            .source = "new.target;\nf(a b);",
        },
        .{ .fault = .{ .kind = .invalid_expression, .offset = 0 }, .source = "new.target;\n{ (" },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 0 },
            .source = "a?.b = 1;\nlet x = ;",
        },
        .{ .fault = .{ .kind = .missing_initializer, .offset = 6 }, .source = "const z;\nf(a b);" },
        .{ .fault = .{ .kind = .missing_initializer, .offset = 6 }, .source = "const z;\n{ (" },
        .{
            .fault = .{ .kind = .invalid_typescript_syntax, .offset = 12 },
            .source = "function f(a?) {}\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .invalid_strict_syntax, .offset = 28 },
            .source = "function f(a){'use strict'; with(a){}}\nf(a b);",
        },
        .{
            .fault = .{ .kind = .invalid_strict_syntax, .offset = 28 },
            .source = "function f(a){'use strict'; with(a){}}\n{ (",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 11 },
            .source = "let a; let a;\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .invalid_break_or_continue, .offset = 0 },
            .source = "break;\nf(a b);",
        },
        .{ .fault = .{ .kind = .invalid_break_or_continue, .offset = 0 }, .source = "break;\n{ (" },
        .{ .fault = .{ .kind = .duplicate_label, .offset = 3 }, .source = "x: x: ;\nlet x = ;" },
        .{ .fault = .{ .kind = .undefined_label, .offset = 9 }, .source = "continue y;\nf(a b);" },
        .{ .fault = .{ .kind = .undefined_label, .offset = 9 }, .source = "continue y;\n{ (" },
        .{
            .fault = .{ .kind = .invalid_class_member, .offset = 26 },
            .source = "class A { constructor(){} constructor(){} }\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 14 },
            .source = "class A { #a; #a; }\nf(a b);",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 14 },
            .source = "class A { #a; #a; }\n{ (",
        },
        .{
            .fault = .{ .kind = .invalid_private_name, .offset = 21 },
            .source = "class A { m() { this.#q } }\nlet x = ;",
        },
        .{ .fault = .{ .kind = .invalid_super, .offset = 0 }, .source = "super();\nf(a b);" },
        .{ .fault = .{ .kind = .invalid_super, .offset = 0 }, .source = "super();\n{ (" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 6 },
            .source = "await x => 1;\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .invalid_strict_syntax, .offset = 14 },
            .source = "'use strict'; eval = 1;\nf(a b);",
        },
        .{
            .fault = .{ .kind = .invalid_strict_syntax, .offset = 14 },
            .source = "'use strict'; eval = 1;\n{ (",
        },
        .{
            .fault = .{ .kind = .invalid_literal, .offset = 14 },
            .source = "'use strict'; 010;\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .invalid_strict_syntax, .offset = 21 },
            .source = "'use strict'; delete x;\nf(a b);",
        },
        .{
            .fault = .{ .kind = .invalid_strict_syntax, .offset = 21 },
            .source = "'use strict'; delete x;\n{ (",
        },
        .{
            .fault = .{ .kind = .invalid_property, .offset = 7 },
            .source = "({a:1, a = 1});\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .duplicate_property, .offset = 14 },
            .source = "({__proto__:1,__proto__:2});\nf(a b);",
        },
        .{
            .fault = .{ .kind = .duplicate_property, .offset = 14 },
            .source = "({__proto__:1,__proto__:2});\n{ (",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 9 },
            .source = "for (let let of x);\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 32 },
            .source = "for (let x of y) { let x; }\nf(a b);",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 31 },
            .source = "for (let x of y) { let x; }\n{ (",
        },
        .{ .fault = .{ .kind = .invalid_regex, .offset = 1 }, .source = "/(/;\nlet x = ;" },
        .{ .fault = .{ .kind = .invalid_regex, .offset = 4 }, .source = "/a/gg;\nf(a b);" },
        .{ .fault = .{ .kind = .invalid_regex, .offset = 4 }, .source = "/a/gg;\n{ (" },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 1 }, .source = "`\\u{}`;\nlet x = ;" },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 1 },
            .source = "\"\\u{110000}\";\nf(a b);",
        },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 1 },
            .source = "\"\\u{110000}\";\n{ (",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 29 },
            .source = "async function f(){ function await(){} }\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 24 },
            .source = "function* g(){ function yield(){} var yield; }\nf(a b);",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 24 },
            .source = "function* g(){ function yield(){} var yield; }\n{ (",
        },
        .{
            .fault = .{ .kind = .duplicate_parameter, .offset = 13 },
            .source = "function f(a,a){'use strict'}\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .duplicate_parameter, .offset = 3 },
            .source = "(a,a)=>1;\nf(a b);",
        },
        .{ .fault = .{ .kind = .duplicate_parameter, .offset = 3 }, .source = "(a,a)=>1;\n{ (" },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 7 },
            .source = "let [x,x]=1;\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 6 },
            .source = "if(1) class C{}\nf(a b);",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 6 },
            .source = "if(1) class C{}\n{ (",
        },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 22 },
            .source = "if (1) let\na;\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 7 },
            .source = "label: function* g(){}\nf(a b);",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 7 },
            .source = "label: function* g(){}\n{ (",
        },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 21 },
            .goal = .module,
            .source = "import.meta;\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 16 },
            .goal = .module,
            .source = "export {q};\nf(a b);",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 15 },
            .goal = .module,
            .source = "export {q};\n{ (",
        },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 29 },
            .goal = .module,
            .source = "import {a} from 'x';\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .duplicate_export, .offset = 19 },
            .goal = .module,
            .source = "export {q};export {q};\nf(a b);",
        },
        .{
            .fault = .{ .kind = .duplicate_export, .offset = 19 },
            .goal = .module,
            .source = "export {q};export {q};\n{ (",
        },
        .{
            .fault = .{ .kind = .invalid_super, .offset = 24 },
            .source = "class A extends B { m(){super()} }\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .invalid_parameter, .offset = 14 },
            .source = "class A{ get a(b){} }\nf(a b);",
        },
        .{
            .fault = .{ .kind = .invalid_parameter, .offset = 14 },
            .source = "class A{ get a(b){} }\n{ (",
        },
        .{
            .fault = .{ .kind = .invalid_parameter, .offset = 7 },
            .source = "({set a(){}});\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .invalid_super, .offset = 6 },
            .source = "({a(){super()}});\nf(a b);",
        },
        .{ .fault = .{ .kind = .invalid_super, .offset = 6 }, .source = "({a(){super()}});\n{ (" },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .source = "for (let x = 1 of y);\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 26 },
            .source = "for (var i = 1 in y);\nf(a b);",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 25 },
            .source = "for (var i = 1 in y);\n{ (",
        },
        .{
            .fault = .{ .kind = .illegal_newline_after_throw, .offset = 0 },
            .source = "throw\n1;\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .expected_catch_or_finally, .offset = 6 },
            .source = "try{}\nf(a b);",
        },
        .{ .fault = .{ .kind = .expected_catch_or_finally, .offset = 6 }, .source = "try{}\n{ (" },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 4 },
            .source = "var enum;\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 14 },
            .source = "var a\\u{62}c, v\\u{61}r;\nf(a b);",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 14 },
            .source = "var a\\u{62}c, v\\u{61}r;\n{ (",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 8 },
            .source = "a => {} || b;\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 0 },
            .source = "1++;\nf(a b);",
        },
        .{ .fault = .{ .kind = .invalid_assignment_target, .offset = 0 }, .source = "1++;\n{ (" },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 2 },
            .source = "++a++;\nlet x = ;",
        },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 11 }, .source = "--f();\nf(a b);" },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 10 }, .source = "--f();\n{ (" },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 17 },
            .source = "f() = 1;\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 1 },
            .source = "[a+1] = 2;\nf(a b);",
        },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 1 },
            .source = "[a+1] = 2;\n{ (",
        },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 4 },
            .source = "({a:1} = 1);\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .rest_must_be_last, .offset = 1 },
            .source = "[...a, b] = c;\nf(a b);",
        },
        .{ .fault = .{ .kind = .rest_must_be_last, .offset = 1 }, .source = "[...a, b] = c;\n{ (" },
        .{
            .fault = .{ .kind = .rest_must_be_last, .offset = 1 },
            .source = "[...a,] = c;\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 10 },
            .source = "(a)=>{let a};\nf(a b);",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 10 },
            .source = "(a)=>{let a};\n{ (",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 18 },
            .source = "try{}catch(e){let e}\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 34 },
            .source = "switch(1){case 1:let a;case 2:let a}\nf(a b);",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 34 },
            .source = "switch(1){case 1:let a;case 2:let a}\n{ (",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 18 },
            .source = "switch(1){default:default:}\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .invalid_optional_chain, .offset = 5 },
            .source = "new a?.b();\nf(a b);",
        },
        .{
            .fault = .{ .kind = .invalid_optional_chain, .offset = 5 },
            .source = "new a?.b();\n{ (",
        },
        .{
            .fault = .{ .kind = .invalid_optional_chain, .offset = 4 },
            .source = "a?.b`x`;\nlet x = ;",
        },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 7 },
            .source = "a ?? b || c;\nf(a b);",
        },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 7 }, .source = "a ?? b || c;\n{ (" },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 0 }, .source = "-1 ** 2;\nlet x = ;" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 11 },
            .source = "async (x = await 1) => 1;\nf(a b);",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 11 },
            .source = "async (x = await 1) => 1;\n{ (",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 16 },
            .source = "function* g(x = yield){}\nlet x = ;",
        },
    });
}

test "an early error is left out where a parse error cuts its construct short" {
    try expect_faults(&.{
        .{
            .fault = .{ .kind = .invalid_decorator, .offset = 27 },
            .source = "class A { m() { this.#q } @@@",
        },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 30 },
            .source = "class A { m() { this.#q } x = ; #q }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 28 },
            .source = "class A { m(){ this.#q; f(a b) } }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 28 },
            .source = "class A { m(){ this.#q; f(a b) } #q }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 45 },
            .source = "class A { constructor(){} constructor(){ f(a b) } }",
        },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 19 },
            .source = "class A { #a; #a = ; }",
        },
        .{
            .fault = .{ .kind = .invalid_super, .offset = 25 },
            .source = "class A { constructor(){ super(); } m( }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 48 },
            .source = "class A extends B { constructor(){ super(); f(a b) }",
        },
        .{
            .fault = .{ .kind = .duplicate_parameter, .offset = 13 },
            .source = "function f(a,a){ 'use strict'; f(a b) }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 21 },
            .source = "function f(a,a){ f(a b); 'use strict' }",
        },
        .{
            .fault = .{ .kind = .invalid_strict_syntax, .offset = 28 },
            .source = "function f(){ 'use strict'; with(a) f(a b) }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 30 },
            .source = "async function f(){ await f(a b) }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 20 },
            .source = "function f(){ await f(a b) }",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 24 },
            .source = "async function f(){ var await; f(a b) }",
        },
        .{ .fault = .{ .kind = .missing_initializer, .offset = 6 }, .source = "const z" },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 8 }, .source = "const z f" },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 8 }, .source = "const z @" },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 10 }, .source = "const {a} f" },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 16 }, .source = "const {a} = f(a b)" },
        .{ .fault = .{ .kind = .invalid_assignment_target, .offset = 0 }, .source = "1 = f(a b)" },
        .{ .fault = .{ .kind = .invalid_assignment_target, .offset = 0 }, .source = "1 = ;" },
        .{ .fault = .{ .kind = .invalid_assignment_target, .offset = 0 }, .source = "a?.b = ;" },
        .{ .fault = .{ .kind = .invalid_assignment_target, .offset = 4 }, .source = "({a:1} = ;" },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 9 }, .source = "({a = 1} f" },
        .{ .fault = .{ .kind = .invalid_property, .offset = 2 }, .source = "({a = 1}, f(a b))" },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 8 },
            .source = "[a = 1, 2] = f(a b)",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 16 },
            .source = "({a = 1, b: f(a b)})",
        },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 9 }, .source = "(a, a, b c) => 1" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 16 },
            .source = "for (let x of y z) ;",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 9 },
            .source = "for (let x = 1 of y z) ;",
        },
        .{
            .fault = .{ .kind = .missing_initializer, .offset = 11 },
            .source = "for (const x; ; f(a b)) ;",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 18 },
            .source = "for (const x in y z) ;",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 20 },
            .source = "let a; { let a; f(a b) } let a;",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 13 },
            .source = "let a; { var a; f(a b) }",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 21 },
            .source = "{ function f(){} let f; f(a b) }",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 38 },
            .source = "switch(1){ case 1: let a; case 2: let a; f(a b) }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 10 },
            .source = "try { f(a b) } catch(e) { let e }",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 22 },
            .source = "try {} catch(e) { let e; f(a b) }",
        },
        .{ .fault = .{ .kind = .duplicate_label, .offset = 8 }, .source = "x: { y: x: f(a b) }" },
        .{
            .fault = .{ .kind = .invalid_break_or_continue, .offset = 0 },
            .source = "break; f(a b)",
        },
        .{
            .fault = .{ .kind = .invalid_break_or_continue, .offset = 25 },
            .source = "while(1) { function g(){ break; f(a b) } }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 11 },
            .source = "while (f(a b)) { break }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 19 },
            .source = "do { continue; f(a b) } while(0)",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 24 },
            .source = "function* g(){ function yield(){} f(a b) }",
        },
        .{
            .fault = .{ .kind = .expected_expression, .offset = 21 },
            .source = "function* g(){ yield\n* 2; f(a b) }",
        },
        .{ .fault = .{ .kind = .invalid_return, .offset = 0 }, .source = "return f(a b)" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 25 },
            .source = "function f(){ return f(a b) } return",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 7 },
            .source = "if (1) class C { f(a b) }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 25 },
            .source = "if (1) function f(){ f(a b) }",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 7 },
            .source = "if (1) async function f(){ f(a b) }",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 7 },
            .source = "label: class C { m(a b){} }",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 7 },
            .source = "label: async function f(){ f(a b) }",
        },
        .{ .fault = .{ .kind = .invalid_regex, .offset = 1 }, .source = "/(/.test(a b)" },
        .{ .fault = .{ .kind = .invalid_regex, .offset = 4 }, .source = "/a/gg.test(a b)" },
        .{
            .fault = .{ .kind = .invalid_literal, .offset = 14 },
            .source = "'use strict'; 010 + f(a b)",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 23 },
            .source = "010; 'use strict'; f(a b)",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 28 },
            .source = "eval = 1; 'use strict'; f(a b)",
        },
        .{
            .fault = .{ .kind = .invalid_strict_syntax, .offset = 14 },
            .source = "'use strict'; eval = f(a b)",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 15 },
            .source = "'use strict'; (eval) => f(a b)",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 23 },
            .source = "'use strict'; function eval(){ f(a b) }",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 18 },
            .source = "'use strict'; let static; f(a b)",
        },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 14 }, .source = "delete x; f(a b)" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 23 },
            .source = "'use strict'; delete x f",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 28 },
            .source = "({__proto__:1,__proto__:f(a b)})",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 30 },
            .source = "({__proto__:1,__proto__:2,f(a b)})",
        },
        .{ .fault = .{ .kind = .invalid_expression, .offset = 0 }, .source = "new.target.x f" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 25 },
            .source = "function f(){ new.target f }",
        },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 9 }, .source = "import(a b)" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 12 },
            .goal = .module,
            .source = "import.meta f",
        },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 9 }, .source = "a => { } f" },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 8 }, .source = "a => {} || f(a b)" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 32 },
            .source = "async () => { for await (x of y z); }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 12 },
            .source = "() => { for await (x of y z); }",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 8 },
            .source = "let [a, a] = f(a b)",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 11 },
            .source = "let {a, b: a} = f(a b)",
        },
        .{ .fault = .{ .kind = .duplicate_declaration, .offset = 7 }, .source = "let a, a f" },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 13 }, .source = "var let; f(a b)" },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 4 }, .source = "let let = f(a b)" },
        .{ .fault = .{ .kind = .invalid_identifier, .offset = 4 }, .source = "let let f" },
        .{
            .fault = .{ .kind = .invalid_parameter, .offset = 15 },
            .source = "class A { get a(b){ f(a b) } }",
        },
        .{
            .fault = .{ .kind = .invalid_parameter, .offset = 15 },
            .source = "class A { set a(){ f(a b) } }",
        },
        .{
            .fault = .{ .kind = .invalid_parameter, .offset = 8 },
            .source = "({ get a(b){ f(a b) } })",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 34 },
            .source = "class A { static prototype(){ f(a b) } }",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 14 },
            .source = "class A { x = arguments; y = f(a b) }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 19 },
            .source = "class A { static { await; f(a b) } }",
        },
        .{
            .fault = .{ .kind = .invalid_return, .offset = 19 },
            .source = "class A { static { return; f(a b) } }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 20 },
            .source = "class A extends f(a b) { constructor(){ super() } }",
        },
        .{
            .fault = .{ .kind = .invalid_super, .offset = 25 },
            .source = "class A { constructor(){ super(); f(a b) } }",
        },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 6 }, .source = "++a++ f" },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 0 }, .source = "-1 ** f(a b)" },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 7 }, .source = "a ?? b || f(a b)" },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 7 }, .source = "a || b ?? f(a b)" },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 0 }, .source = "typeof x ** y f" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 24 },
            .goal = .module,
            .source = "let x; export { x, y, f b }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 18 },
            .goal = .module,
            .source = "export { x }; f(a b)",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 11 },
            .goal = .module,
            .source = "import {a, a} from 'x'; f(a b)",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 11 },
            .goal = .module,
            .source = "import {a, a f} from 'x';",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 37 },
            .goal = .module,
            .source = "export default 1; export default f(a b)",
        },
        .{
            .fault = .{ .kind = .duplicate_export, .offset = 23 },
            .goal = .module,
            .source = "export let a; export { a }; f(a b)",
        },
        .{
            .fault = .{ .kind = .duplicate_declaration, .offset = 23 },
            .goal = .module,
            .source = "import a from 'x'; let a; f(a b)",
        },
        .{
            .fault = .{ .kind = .invalid_identifier, .offset = 8 },
            .goal = .module,
            .source = "import {default} from 'x' f",
        },
        .{
            .fault = .{ .kind = .illegal_newline_after_throw, .offset = 0 },
            .source = "throw\n f(a b)",
        },
        .{
            .fault = .{ .kind = .invalid_declaration, .offset = 7 },
            .source = "if (1) let\n[a] = f(a b)",
        },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 3 },
            .source = "`${1 = 2} ${f(a b)}`",
        },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 1 }, .source = "`\\u{} ${f(a b)}`" },
        .{ .fault = .{ .kind = .invalid_super, .offset = 0 }, .source = "super.x f" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 16 },
            .source = "({ m(){ super.x f } })",
        },
        .{
            .fault = .{ .kind = .invalid_super, .offset = 14 },
            .source = "function f(){ super.x f }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 11 },
            .source = "async (a = await 1) => f(a b)",
        },
        .{
            .fault = .{ .kind = .duplicate_parameter, .offset = 10 },
            .source = "async (a, a) => f(a b)",
        },
        .{
            .fault = .{ .kind = .duplicate_parameter, .offset = 15 },
            .source = "function f(a, [a]){ f(a b) }",
        },
        .{
            .fault = .{ .kind = .duplicate_parameter, .offset = 16 },
            .source = "function f({a}, a){ f(a b) }",
        },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 22 },
            .source = "function f(a, a){ f(a b) }",
        },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 6 }, .source = "using x f" },
        .{
            .fault = .{ .kind = .unexpected_token, .offset = 6 },
            .source = "await using x = 1; f(a b)",
        },
        .{ .fault = .{ .kind = .unexpected_token, .offset = 8 }, .source = "{ using x; f(a b) }" },
    });
}

test "update targets and mixed nullish operators are reported at the operand and the operator" {
    try expect_faults(&.{
        .{ .fault = .{ .kind = .invalid_assignment_target, .offset = 2 }, .source = "++1" },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 2 },
            .dialect = .typescript,
            .source = "++1",
        },
        .{ .fault = .{ .kind = .invalid_assignment_target, .offset = 3 }, .source = "++\n1" },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 3 },
            .dialect = .typescript,
            .source = "++\n1",
        },
        .{ .fault = .{ .kind = .invalid_assignment_target, .offset = 2 }, .source = "++a++" },
        .{ .source = "--\nf()" },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 3 },
            .dialect = .typescript,
            .source = "--\nf()",
        },
        .{ .fault = .{ .kind = .invalid_assignment_target, .offset = 2 }, .source = "++(1)" },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 2 },
            .dialect = .typescript,
            .source = "++(1)",
        },
        .{ .fault = .{ .kind = .invalid_assignment_target, .offset = 2 }, .source = "++this" },
        .{ .fault = .{ .kind = .invalid_assignment_target, .offset = 2 }, .source = "++a?.b" },
        .{
            .fault = .{ .kind = .invalid_assignment_target, .offset = 2 },
            .dialect = .typescript,
            .source = "++a?.b",
        },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 7 }, .source = "a ?? b || c" },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a ?? b || c",
        },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 7 }, .source = "a || b ?? c" },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a || b ?? c",
        },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 7 }, .source = "a ?? b || c || d" },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a ?? b || c || d",
        },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 7 }, .source = "a ?? b && c || d" },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a ?? b && c || d",
        },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 7 }, .source = "a && b ?? c" },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a && b ?? c",
        },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 12 }, .source = "a && b || c ?? d" },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a && b || c ?? d",
        },
        .{ .source = "a ?? (b || c)" },
        .{ .dialect = .typescript, .source = "a ?? (b || c)" },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 12 }, .source = "a ?? b ?? c || d" },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a ?? b ?? c || d",
        },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 7 }, .source = "a || b ?? c || d" },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a || b ?? c || d",
        },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 11 }, .source = "a ?? b | c && d" },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 5 },
            .dialect = .typescript,
            .source = "a ?? b | c && d",
        },
        .{ .fault = .{ .kind = .invalid_operator, .offset = 11 }, .source = "a | b ?? c || d" },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a | b ?? c || d",
        },
        .{ .fault = .{ .kind = .invalid_optional_chain, .offset = 5 }, .source = "new a?.b" },
        .{
            .fault = .{ .kind = .invalid_optional_chain, .offset = 5 },
            .dialect = .typescript,
            .source = "new a?.b",
        },
        .{ .fault = .{ .kind = .invalid_optional_chain, .offset = 5 }, .source = "new a?.b.c()" },
        .{
            .fault = .{ .kind = .invalid_optional_chain, .offset = 5 },
            .dialect = .typescript,
            .source = "new a?.b.c()",
        },
        .{ .source = "new (a?.b)()" },
        .{ .dialect = .typescript, .source = "new (a?.b)()" },
        .{ .fault = .{ .kind = .invalid_optional_chain, .offset = 5 }, .source = "new a?.()" },
        .{
            .fault = .{ .kind = .invalid_optional_chain, .offset = 5 },
            .dialect = .typescript,
            .source = "new a?.()",
        },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a ?? b || c",
        },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a || b ?? c",
        },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a ?? b || c || d",
        },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a ?? b && c || d",
        },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a && b ?? c",
        },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 9 },
            .dialect = .typescript,
            .source = "x = y + (a && b ?? c)",
        },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 5 },
            .dialect = .typescript,
            .source = "a ?? b && c",
        },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a ?? b || c && d",
        },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a && b || c ?? d",
        },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a ?? b ?? c || d",
        },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 0 },
            .dialect = .typescript,
            .source = "a || b || c ?? d",
        },
        .{ .dialect = .typescript, .source = "a ?? (b || c)" },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 5 },
            .dialect = .typescript,
            .source = "f(a, b || c ?? d)",
        },
        .{
            .fault = .{ .kind = .invalid_operator, .offset = 5 },
            .dialect = .typescript,
            .source = "a ?? b\n  && c",
        },
    });
}

test "a slash or an angle after parentheses follows the word that opened them" {
    try expect_faults(&.{
        .{ .source = "if (/* ( */ a) /* ) */ /re/g.test(b);" },
        .{ .source = "if (a)\n/re/g.test(b);" },
        .{ .source = "while (a) /re/g.test(b);" },
        .{ .source = "for (;;) /re/g.test(b);" },
        .{ .source = "with (a) /re/g.test(b);" },
        .{ .source = "a.if(b) / 2 / 3;" },
        .{ .source = "a?.while(b) / 2 / 3;" },
        .{ .source = "a.catch(b)\n/ 2 / 3;" },
        .{ .source = "({ if(a) {} }) / 2;" },
        .{
            .fault = .{ .kind = .expected_identifier, .offset = 20 },
            .source = "class A { if(a) { } /re/() {} }",
        },
        .{ .source = "a++ / 2 / 3;" },
        .{ .source = "a++ /* b */ / 2 / 3;" },
        .{ .source = "a--\n/ 2 / 3;" },
        .{ .source = "++/re/.a;" },
        .{ .source = "a\n++/re/.a;" },
        .{ .source = "a + --/re/.b;" },
        .{ .source = "if (a) ++/re/.b;" },
        .{ .source = "async function f() { for await (a of ')') /re/g.test(b); }" },
        .{ .source = "if (a) <b />;" },
        .{ .source = "a.if(b) <c;" },
        .{ .source = "x = await / 2 / 3;" },
        .{ .source = "x = yield / 2 / 3;" },
        .{ .source = "x = {} / 2 / 3;" },
        .{ .source = "{} /re/g.test(b);" },
    });
}

const Repeated = struct {
    after: []const u8,
    before: []const u8 = "",
    count: u32,
    dialect: Dialect = .javascript,
    fault: ?Fault,
    goal: Goal = .script,
    line: []const u8,
};

fn expect_repeated(case: *const Repeated) !void {
    assert(case.count > 0);
    assert(case.after.len > 0);

    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, case.before);

    for (0..case.count) |index| {
        const number: u32 = @intCast(index);
        const line = std.mem.cut(u8, case.line, "@").?;

        try source.print(gpa, "{s}{d}{s}", .{ line[0], number, line[1] });
    }

    const offset: u32 = @intCast(source.items.len);

    try source.appendSlice(gpa, case.after);

    const fault: ?Fault = if (case.fault) |held| .{
        .kind = held.kind,
        .offset = offset + held.offset,
    } else null;

    try expect_faults(&.{.{
        .dialect = case.dialect,
        .fault = fault,
        .goal = case.goal,
        .source = source.items,
    }});
}

test "a long scope keeps every name that its checks look up" {
    const cases = [_]Repeated{
        .{
            .after = "c) /re/g.test(b);",
            .before = "if (",
            .count = 600,
            .fault = null,
            .line = "a@ + ",
        },
        .{
            .after = "var a;",
            .before = "let a;",
            .count = 600,
            .fault = .{ .kind = .duplicate_declaration, .offset = 4 },
            .line = "x@;",
        },
        .{
            .after = "let a; var a;",
            .count = 600,
            .fault = .{ .kind = .duplicate_declaration, .offset = 11 },
            .line = "x@;",
        },
        .{
            .after = "{ var a; }",
            .before = "let a;",
            .count = 600,
            .fault = .{ .kind = .duplicate_declaration, .offset = 6 },
            .line = "x@;",
        },
        .{
            .after = "function a(){}",
            .before = "const a = 1;",
            .count = 600,
            .fault = .{ .kind = .duplicate_declaration, .offset = 9 },
            .line = "function f@(){}",
        },
        .{
            .after = "let a; let a;",
            .count = 700,
            .fault = .{ .kind = .duplicate_declaration, .offset = 11 },
            .line = "let b@;",
        },
        .{
            .after = "let b699;",
            .count = 700,
            .fault = .{ .kind = .duplicate_declaration, .offset = 4 },
            .line = "let b@;",
        },
        .{
            .after = "a0 } = x;",
            .before = "let { ",
            .count = 600,
            .fault = .{ .kind = .duplicate_declaration, .offset = 0 },
            .line = "a@, ",
        },
        .{
            .after = "b } = x;",
            .before = "let { ",
            .count = 600,
            .fault = null,
            .line = "a@, ",
        },
        .{
            .after = "#p699; }",
            .before = "class A { ",
            .count = 700,
            .fault = .{ .kind = .duplicate_declaration, .offset = 0 },
            .line = "#p@;",
        },
        .{
            .after = "m() { this.#q } }",
            .before = "class A { ",
            .count = 700,
            .fault = .{ .kind = .invalid_private_name, .offset = 11 },
            .line = "#p@;",
        },
        .{
            .after = "m() { this.#p0; this.#p699 } }",
            .before = "class A { ",
            .count = 700,
            .fault = null,
            .line = "#p@;",
        },
        .{
            .after = "{ l69: ; }",
            .count = 70,
            .fault = .{ .kind = .duplicate_label, .offset = 2 },
            .line = "l@: ",
        },
        .{
            .after = "{ break l69; }",
            .count = 70,
            .fault = null,
            .line = "l@: ",
        },
        .{
            .after = "{ break l70; }",
            .count = 70,
            .fault = .{ .kind = .undefined_label, .offset = 8 },
            .line = "l@: ",
        },
        .{
            .after = "a0) {}",
            .before = "'use strict'; function f(",
            .count = 300,
            .fault = .{ .kind = .duplicate_parameter, .offset = 0 },
            .line = "a@, ",
        },
        .{
            .after = "eval] = x;",
            .before = "'use strict'; [",
            .count = 300,
            .fault = .{ .kind = .invalid_strict_syntax, .offset = 0 },
            .line = "a@, ",
        },
        .{
            .after = "evil] = x;",
            .before = "'use strict'; [",
            .count = 300,
            .fault = null,
            .line = "a@, ",
        },
        .{
            .after = "if (a) { var late; } export { late };",
            .count = 300,
            .fault = null,
            .goal = .module,
            .line = "x@;",
        },
        .{
            .after = "try { var late; } catch {} export { late };",
            .count = 300,
            .fault = null,
            .goal = .module,
            .line = "x@;",
        },
        .{
            .after = "for (var late of []); export { late };",
            .count = 300,
            .fault = null,
            .goal = .module,
            .line = "x@;",
        },
        .{
            .after = "export { q };",
            .count = 600,
            .fault = .{ .kind = .undefined_export, .offset = 9 },
            .goal = .module,
            .line = "export let b@;",
        },
        .{
            .after = "let q; export { q as b599 };",
            .count = 600,
            .fault = .{ .kind = .duplicate_export, .offset = 21 },
            .goal = .module,
            .line = "export let b@;",
        },
        .{
            .after = "export { q };",
            .count = 1000,
            .fault = .{ .kind = .undefined_export, .offset = 9 },
            .goal = .module,
            .line = "var b@;",
        },
        .{
            .after = "export { b999 };",
            .count = 1000,
            .fault = null,
            .goal = .module,
            .line = "var b@;",
        },
        .{
            .after = "k69: '' };",
            .before = "import a from 'x' with { ",
            .count = 70,
            .fault = .{ .kind = .duplicate_property, .offset = 0 },
            .goal = .module,
            .line = "k@: '', ",
        },
        .{
            .after = "k70: '' };",
            .before = "import a from 'x' with { ",
            .count = 70,
            .fault = null,
            .goal = .module,
            .line = "k@: '', ",
        },
        .{
            .after = "(?<g599>b)/;",
            .before = "x = /",
            .count = 600,
            .fault = .{ .kind = .invalid_regex, .offset = 0 },
            .line = "(?<g@>a)",
        },
        .{
            .after = "(?<g600>b)\\k<g0>/;",
            .before = "x = /",
            .count = 600,
            .fault = null,
            .line = "(?<g@>a)",
        },
        .{
            .after = ")(?<a>b)/;",
            .before = "x = /(?<a>",
            .count = 300,
            .fault = .{ .kind = .invalid_regex, .offset = 1 },
            .line = "\\\\@",
        },
        .{
            .after = "(?<h>a)(?<h>b)/;",
            .before = "x = /",
            .count = 1100,
            .fault = .{ .kind = .invalid_regex, .offset = 7 },
            .line = "(?<h>@)|",
        },
        .{
            .after = "(?<h>a)/;",
            .before = "x = /",
            .count = 1100,
            .fault = null,
            .line = "(?<h>@)|",
        },
    };

    for (&cases) |*case| {
        errdefer std.debug.print("case failed: {s}\n", .{case.after});

        try expect_repeated(case);
    }
}

test "deep blocks keep the kind of every brace" {
    const gpa = std.testing.allocator;

    for ([_]u32{ 63, 64, 2047, 2048, 4000 }) |depth| {
        var source: std.ArrayList(u8) = .empty;
        defer source.deinit(gpa);

        try source.appendNTimes(gpa, '{', depth);
        try source.appendSlice(gpa, "x = {} < b; {} /a/g.test(b); x = {} / 1 / 2;");
        try source.appendNTimes(gpa, '}', depth);
        try expect_faults(&.{.{ .source = source.items }});
    }
}

test "a file that needs more slash corrections than the parser holds is refused" {
    const gpa = std.testing.allocator;
    const line = "await / 2 / 3;";
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    for (0..slash_count_max) |_| try source.appendSlice(gpa, line);

    try machine.parse(&.{ .source = source.items });
    try std.testing.expectEqual(null, machine.fault_first());
    try source.appendSlice(gpa, line);
    try std.testing.expectError(error.Truncated, machine.parse(&.{ .source = source.items }));
}

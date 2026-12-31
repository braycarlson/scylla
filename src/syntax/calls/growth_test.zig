const std = @import("std");
const assert = std.debug.assert;
const Calls = @import("../calls.zig").Calls;
const Clock = @import("../../stdx.zig").timing.Clock;
const Front = @import("../front.zig").Front;
const Language = @import("../language.zig").Language;
const SourceType = @import("../language.zig").SourceType;

const Program = struct {
    calls: Calls,
    front: Front,
    scratch: Front.Scratch,

    fn init(program: *Program, gpa: std.mem.Allocator, language: Language) !void {
        assert(language != .css);
        assert(language != .markup);

        try program.scratch.init(gpa, &capacity, .initOne(language));
        errdefer program.scratch.deinit(gpa);

        try program.front.init(gpa, &capacity, language);
        errdefer program.front.deinit(gpa);

        try program.calls.init(gpa, .{
            .edge_count_max = 1 << 14,
            .function_count_max = 1 << 13,
            .node_count_max = capacity.node_count_max,
        });
    }

    fn deinit(program: *Program, gpa: std.mem.Allocator) void {
        program.calls.deinit(gpa);
        program.front.deinit(gpa);
        program.scratch.deinit(gpa);
        program.* = undefined;
    }

    fn elapsed(program: *Program, source: []const u8, timed: Timed) !u64 {
        assert(source.len > 0);
        assert(source.len <= std.math.maxInt(u32));

        var clock: Clock = .fine(std.testing.io);
        const front = &program.front;

        try front.parse(&program.scratch, .of(front.language), source, &.{});

        if (timed == .table) {
            clock = .fine(std.testing.io);

            if (front.namespace_paths) |*paths| paths.build(front);
            if (front.type_names) |*names| names.build(front);
        }

        program.calls.build(front, &returns);

        for (program.calls.aliases.const_slice()) |alias| {
            const target = program.calls.alias_of(alias.name.text(source));

            try std.testing.expect(target != null);
        }

        const nanoseconds = clock.nanoseconds();

        try std.testing.expectEqual(0, front.diagnostics().len);
        try std.testing.expect(!program.calls.truncated.any());

        return nanoseconds;
    }

    fn grows_evenly(program: *Program, sources: *const Sources) !bool {
        assert(sources.small.len > 0);
        assert(sources.small.len < sources.large.len);

        var least: u64 = std.math.maxInt(u64);

        for (0..run_count) |_| {
            least = @min(least, try program.elapsed(sources.small, sources.timed));
        }

        for (0..run_count) |_| {
            if (try program.elapsed(sources.large, sources.timed) <= least * ratio_max) return true;
        }

        return false;
    }
};

const Shape = struct {
    declared: []const u8,
    foot: []const u8 = "",
    head: []const u8 = "",
    language: Language,
    middle: []const u8 = "",
    name: []const u8,
    timed: Timed = .file,
    used: []const u8 = "",
};

const Sources = struct {
    large: []const u8,
    small: []const u8,
    timed: Timed,
};

const Timed = enum {
    file,
    table,

    fn copies(timed: Timed, count: u32) u32 {
        assert(count > copies_nested_divisor);
        assert(count % copies_nested_divisor == 0);

        return switch (timed) {
            .file => count,
            .table => @divExact(count, copies_nested_divisor),
        };
    }
};

const capacity: Front.Capacity = .{
    .diagnostic_count_max = 1 << 8,
    .event_count_max = 1 << 20,
    .node_count_max = 1 << 18,
    .semantic = .{
        .binding_count_max = 1 << 14,
        .fact_count_max = 1 << 14,
        .reference_count_max = 1 << 16,
        .scope_count_max = 1 << 14,
    },
    .tag_count_max = 1 << 8,
    .token_count_max = 1 << 18,
};

const copies_large: u32 = 1600;
const copies_nested_divisor: u32 = 4;
const copies_small: u32 = 200;
const go_head = "package p\n\ntype Node struct{}\n\nfunc (n *Node) set(v int) {}\n\n";
const ratio_max: u32 = 12;

const returns: Calls.Returns = .{
    .nothing_words = &.{"void"},
    .optional_markers = &.{},
    .spelled = false,
};

const round_count: u32 = 4;
const run_count: u32 = 3;

const shapes = [_]Shape{
    .{
        .declared =
        \\class P#:
        \\    def size(self) -> int:
        \\        return 1
        \\
        ,
        .language = .python,
        .middle = "def f(first: Other):\n",
        .name = "python calls on a parameter of a type from elsewhere",
        .used = "    held# = 1 + first.size()\n",
    },
    .{
        .declared =
        \\class P#:
        \\    def size(self) -> int:
        \\        return 1
        \\
        ,
        .language = .python,
        .name = "python calls on a parameter of its own class",
        .used =
        \\def f#(first: P#):
        \\    return first.size()
        \\
        ,
    },
    .{
        .declared =
        \\    def f#(self) -> int:
        \\        self.held = Inner()
        \\        return self.held.size()
        \\
        ,
        .head =
        \\class Inner:
        \\    def size(self) -> int:
        \\        return 1
        \\class P:
        \\
        ,
        .language = .python,
        .name = "python calls on a field that every method sets",
    },
    .{
        .declared = "    check!(held);\n",
        .foot = "}\n",
        .head =
        \\macro_rules! check { ($held:ident) => { $held() }; }
        \\fn held() -> u32 { 1 }
        \\fn go() {
        \\
        ,
        .language = .rust,
        .name = "rust calls beside macros of one block that take the same name",
        .used = "    held();\n",
    },
    .{
        .declared = "macro_rules! m# { ($held:ident) => { declare! { $held } }; }\n",
        .foot = "}\n",
        .head =
        \\macro_rules! declare { ($name:ident) => { fn $name() -> u32 { 1 } }; }
        \\
        ,
        .language = .rust,
        .middle = "fn held() -> u32 { 1 }\nmod a {\n    use super::*;\n",
        .name = "rust macros that call the same macro",
        .used = "    m#! { g# }\n    fn h#() -> u32 { g#() + held() }\n",
    },
    .{
        .declared = "    declare!(g#);\n    g#();\n",
        .foot = "}\n",
        .head =
        \\macro_rules! declare { ($name:ident) => { fn $name() -> u32 { 1 } }; }
        \\fn go() {
        \\
        ,
        .language = .rust,
        .name = "rust macros that declare functions in one block",
    },
    .{
        .declared = " + g(x)",
        .foot = "\n",
        .head = "def g(x):\n    return x\ndef f(x):\n    return x",
        .language = .python,
        .name = "python calls in one sum",
    },
    .{
        .declared = " + x",
        .foot = "\n",
        .head = "def f(x):\n    return x",
        .language = .python,
        .name = "python names in one sum",
    },
    .{
        .declared = " + x",
        .foot = "\n    x = 1\n",
        .head = "def f():\n    return x",
        .language = .python,
        .name = "python names in one sum before their assignment",
    },
    .{
        .declared = ".next()",
        .foot = "\n",
        .head =
        \\class P:
        \\    def next(self) -> "P":
        \\        return self
        \\def f(first: P):
        \\    return first
        ,
        .language = .python,
        .name = "python calls in one chain",
    },
    .{
        .declared = " else if (x == #) {\n        return g(x);\n    }",
        .foot = "\n\n    return x;\n}\n",
        .head = "fn g(x: u32) u32 {\n    return x;\n}\nfn f(x: u32) u32 {\n" ++
            "    if (x > 9000) {\n        return 0;\n    }",
        .language = .zig,
        .name = "zig branches of one statement",
    },
    .{
        .declared = " else if x == # {\n        return g(x)\n    }",
        .foot = "\n\n    return x\n}\n",
        .head = "package p\n\nfunc g(x int) int {\n    return x\n}\n\nfunc f(x int) int {\n" ++
            "    if x < 0 {\n        return 0\n    }",
        .language = .go,
        .name = "go branches of one statement",
    },
    .{
        .declared = " else if x == # {\n        return g(x)\n    }",
        .foot = "\n\n    return x\n}\n",
        .head = "package p\n\ng :: proc(x: int) -> int {\n    return x\n}\n\n" ++
            "f :: proc(x: int) -> int {\n    if x < 0 {\n        return 0\n    }",
        .language = .odin,
        .name = "odin branches of one statement",
    },
    .{
        .declared = " + x",
        .foot = ";\n}\n",
        .head = "fn f(x: u32) u32 {\n    return x",
        .language = .zig,
        .name = "zig names in one sum",
    },
    .{
        .declared = " + x",
        .foot = "\n}\n",
        .head = "package p\n\nfunc f(x int) int {\n    return x",
        .language = .go,
        .name = "go names in one sum",
    },
    .{
        .declared = " + x",
        .foot = "\n}\n",
        .head = "package p\n\nf :: proc(x: int) -> int {\n    return x",
        .language = .odin,
        .name = "odin names in one sum",
    },
    .{
        .declared =
        \\    elif x == #:
        \\        return g(x)
        \\    elif x < #:
        \\        y: int = g(#)
        \\
        ,
        .head = "def g(x):\n    return x\ndef f(x):\n    if x < 0:\n        return 0\n",
        .language = .python,
        .name = "python branches of one statement",
    },
    .{
        .declared =
        \\    elif x == #:
        \\        class C#:
        \\            def run(self) -> int:
        \\                return self.run()
        \\    elif x < #:
        \\        return #
        \\
        ,
        .head = "def f(x):\n    if x < 0:\n        return 0\n",
        .language = .python,
        .name = "python classes in the branches of one statement",
    },
    .{
        .declared =
        \\class P# {
        \\    size(): number {
        \\        return 1;
        \\    }
        \\}
        \\
        ,
        .foot = "}\n",
        .language = .typescript,
        .middle = "function f(first: Other) {\n",
        .name = "typescript calls on a parameter of a type from elsewhere",
        .used = "    const held# = 1 + first.size();\n",
    },
    .{
        .declared = "type P# = Base;\n",
        .head = "class Base { size(): number { return 1; } }\n",
        .language = .typescript,
        .name = "typescript calls through type aliases",
        .used = "function f#(first: P#) { return first.size(); }\n",
    },
    .{
        .declared = "interface P# { size(): number; }\n",
        .language = .typescript,
        .name = "typescript calls through interfaces",
        .used = "function f#(first: P#) { return first.size(); }\n",
    },
    .{
        .declared = "function f#(first: P) { return first.next().next().next(); }\n",
        .head = "class P { next(): P { return this; } }\n",
        .language = .typescript,
        .name = "typescript chains of calls",
    },
    .{
        .declared = " | this",
        .foot = " { return this; } }\n",
        .head = "class P { next(): this",
        .language = .typescript,
        .name = "typescript members of one union of this types",
    },
    .{
        .declared =
        \\class A# {
        \\    size(): number { return 1; }
        \\    next(): number { return this.size(); }
        \\}
        \\class B# extends A# { size(): number { return 2; } }
        \\
        ,
        .language = .typescript,
        .name = "typescript calls that an override answers",
    },
    .{
        .declared = "    size(first: #): number;\n",
        .head = "class P {\n",
        .language = .typescript,
        .middle =
        \\    size(first: number): number { return 1; }
        \\}
        \\
        ,
        .name = "typescript overloads of one method",
        .used = "function f#(first: P) { return first.size(#); }\n",
    },
    .{
        .declared = "namespace A { export class P# { size(): number { return 1; } } }\n",
        .language = .typescript,
        .name = "typescript blocks of one merged namespace",
        .used = "function f#(first: A.P#) { return first.size(); }\n",
    },
    .{
        .declared = "namespace A# { export class P { size(): number { return 1; } } }\n",
        .language = .typescript,
        .name = "typescript namespaces merged in pairs",
        .used = "namespace A# { export function f(first: P) { return first.size(); } }\n",
    },
    .{
        .declared = "namespace A.B# { export function f(): number { return 1; } }\n",
        .language = .typescript,
        .name = "typescript dotted namespaces",
        .used = "function g#() { return A.B#.f(); }\n",
    },
    .{
        .declared = "    namespace B# { function f(): number; }\n",
        .head = "declare namespace A {\n",
        .language = .typescript,
        .middle = "}\n",
        .name = "typescript namespaces of an ambient namespace",
        .used = "function g#() { return A.B#.f(); }\n",
    },
    .{
        .declared = "declare global { namespace A# { function f(): number; } }\n",
        .head = "export {};\n",
        .language = .typescript,
        .name = "typescript namespaces of the global scope",
    },
    .{
        .declared = "function f#() { f0();\n",
        .language = .typescript,
        .name = "typescript functions in one another that call the first",
        .timed = .table,
        .used = "}\n",
    },
    .{
        .declared = "namespace A# { export const held = 1;\n",
        .language = .typescript,
        .name = "typescript namespaces in one another",
        .timed = .table,
        .used = "}\n",
    },
    .{
        .declared = "namespace A { export const held = 1;\n",
        .language = .typescript,
        .name = "typescript namespaces of one name in one another",
        .timed = .table,
        .used = "}\n",
    },
    .{
        .declared = "namespace A#.B.C { export const held = 1;\n",
        .language = .typescript,
        .name = "typescript dotted namespaces in one another",
        .timed = .table,
        .used = "}\n",
    },
    .{
        .declared = "namespace A# { export class P { size() { return this.size(); } }\n",
        .language = .typescript,
        .name = "typescript classes in namespaces in one another",
        .timed = .table,
        .used = "}\n",
    },
    .{
        .declared = "namespace B# { let a#: A.P;\n",
        .head = "namespace A { export class P { size() { return 1; } } }\n",
        .language = .typescript,
        .name = "typescript namespaces in one another that name an outer one",
        .timed = .table,
        .used = "}\n",
    },
    .{
        .declared = "namespace B# { namespace A.C {} let a#: A.X.P;\n",
        .head = "namespace A.X { export class P { size() { return 1; } } }\n",
        .language = .typescript,
        .name = "typescript namespaces in one another that name part of an outer one",
        .timed = .table,
        .used = "}\n",
    },
    .{
        .declared = "function f#(first#: A.P) { first#.size();\n",
        .head = "namespace A { export class P { size() { return 1; } } }\n",
        .language = .typescript,
        .name = "typescript calls in functions in one another on an outer namespace",
        .timed = .table,
        .used = "}\n",
    },
    .{
        .declared = " + g(x)",
        .foot = "; }\n",
        .head = "function g(x: number) { return x; }\nfunction f(x: number) { return x",
        .language = .typescript,
        .name = "typescript calls in one sum",
    },
    .{
        .declared = " + x",
        .foot = "; }\n",
        .head = "function f(y: number) { const x = y; return x",
        .language = .typescript,
        .name = "typescript names in one sum",
    },
    .{
        .declared = " | A",
        .foot = ";\n",
        .head = "interface A { size: number; }\ntype B = A",
        .language = .typescript,
        .name = "typescript names in one union type",
    },
    .{
        .declared = " else if (x === #) { var y = this.held; const z = y; return g(z); }",
        .foot = " return 1; }\n",
        .head =
        \\function g(x: number) { return x; }
        \\function f(x: number) { if (x < 0) { return 0; }
        ,
        .language = .typescript,
        .name = "typescript branches of one statement",
    },
    .{
        .declared = "Held.prototype.f# = function () { return 1; };\n",
        .head = "function Held() {}\n",
        .language = .javascript,
        .name = "javascript methods of a prototype",
        .used = "function g#() { return new Held().f#(); }\n",
    },
    .{
        .declared = "module.exports.f# = function () { return 1; };\n",
        .language = .javascript,
        .name = "javascript methods of the module exports",
        .used = "function g#() { return module.exports.f#(); }\n",
    },
    .{
        .declared = "    f#() { return 1; },\n",
        .head = "const held = {\n",
        .language = .javascript,
        .middle = "};\n",
        .name = "javascript methods of one object",
        .used = "function g#() { return held.f#(); }\n",
    },
    .{
        .declared = " && g(x)",
        .foot = "; }\n",
        .head = "function g(x) { return x; }\nfunction f(x) { return x",
        .language = .javascript,
        .name = "javascript calls in one condition",
    },
    .{
        .declared = " && x",
        .foot = "; }\n",
        .head = "function f(x) { return x",
        .language = .javascript,
        .name = "javascript names in one condition",
    },
    .{
        .declared = ".then(g)",
        .foot = "; }\n",
        .head = "function g(x) { return x; }\nfunction f(x) { return x",
        .language = .javascript,
        .name = "javascript functions passed along one chain",
    },
    .{
        .declared = ".next()",
        .foot = "; }\n",
        .head = "class P { next() { return this; } }\nfunction f() { return new P()",
        .language = .javascript,
        .name = "javascript calls in one chain",
    },
    .{
        .declared = "x === # ? g(#) :\n    ",
        .foot = "x;\n}\n",
        .head = "function g(x) { return x; }\nfunction f(x) {\n    return ",
        .language = .javascript,
        .name = "javascript branches of one expression",
    },
    .{
        .declared = "x = ",
        .foot = "1;\n}\n",
        .head = "function f(x) {\n    ",
        .language = .javascript,
        .name = "javascript assignments in one expression",
    },
    .{
        .declared = "const a# = std.b#;\n",
        .head = "const std = @import(\"std\");\n",
        .language = .zig,
        .name = "zig aliases of a namespace",
    },
    .{
        .declared = "    fn f#(held: *const P) u32 { return held.f#(); }\n",
        .foot = "};\n",
        .head = "const P = struct {\n",
        .language = .zig,
        .name = "zig methods of one struct",
    },
    .{
        .declared = "const P# = struct { fn size(held: *const P#) u32 { return held.a; } };\n",
        .language = .zig,
        .name = "zig calls on a parameter of its own struct",
        .used = "fn f#(first: *const P#) u32 { return first.size(); }\n",
    },
    .{
        .declared = " + g(x)",
        .foot = "; }\n",
        .head = "fn g(x: u32) u32 { return x; }\nfn f(x: u32) u32 { return x",
        .language = .zig,
        .name = "zig calls in one sum",
    },
    .{
        .declared = " + x",
        .foot = "; }\n",
        .head = "fn f(x: u32) u32 { return x",
        .language = .zig,
        .name = "zig names in one sum",
    },
    .{
        .declared = " orelse g(x)",
        .foot = "; }\n",
        .head = "fn g(x: ?u32) ?u32 { return x; }\nfn f(x: ?u32) ?u32 { return x",
        .language = .zig,
        .name = "zig calls in one fallback",
    },
    .{
        .declared = "struct P#;\nimpl P# { fn size(&self) -> u32 { 1 } }\n",
        .language = .rust,
        .name = "rust calls on a parameter of its own struct",
        .used = "fn f#(first: &P#) -> u32 { first.size() }\n",
    },
    .{
        .declared = "    fn f#(&self) -> u32 { self.f#() + Self::f#(self) }\n",
        .foot = "}\n",
        .head = "struct P;\nimpl P {\n",
        .language = .rust,
        .name = "rust methods of one impl",
    },
    .{
        .declared = "    fn f#(&self, held: Self::Item) -> u32 { held.size() }\n",
        .foot = "}\n",
        .head =
        \\struct P;
        \\impl P { fn size(&self) -> u32 { 1 } }
        \\impl Held for P {
        \\
        ,
        .language = .rust,
        .middle = "    type Item = P;\n",
        .name = "rust methods of one trait impl",
    },
    .{
        .declared = "    V#(P),\n",
        .foot = "    }\n}\n",
        .head = "struct P;\nimpl P { fn size(&self) -> u32 { 1 } }\nenum E {\n",
        .language = .rust,
        .middle = "}\nfn f(held: &E) -> u32 {\n    match held {\n",
        .name = "rust variants of one enum",
        .used = "        E::V#(first) => first.size(),\n",
    },
    .{
        .declared = "    f#: P,\n",
        .foot = "}\n",
        .head = "struct P;\nimpl P { fn size(&self) -> u32 { 1 } }\nstruct A {\n",
        .language = .rust,
        .middle = "}\nimpl A {\n",
        .name = "rust fields of one struct",
        .used = "    fn g#(&self) -> u32 { self.f#.size() }\n",
    },
    .{
        .declared = "struct P#;\nimpl Size for P# { fn size(&self) -> u32 { 1 } }\n",
        .head = "trait Size { fn size(&self) -> u32; }\n",
        .language = .rust,
        .name = "rust impls of one trait",
        .used = "fn f#(first: &P#) -> u32 { first.size() }\n",
    },
    .{
        .declared = "    let held# = first.next();\n    held#.next();\n",
        .foot = "}\n",
        .head = "struct P;\nimpl P { fn next(&self) -> P { P } }\nfn f(first: &P) {\n",
        .language = .rust,
        .name = "rust calls on the results of calls",
    },
    .{
        .declared =
        \\    let held# = vec![first.size()];
        \\    println!("{}", held#.len() as u32 + first.size());
        \\
        ,
        .foot = "}\n",
        .head = "struct P;\nimpl P { fn size(&self) -> u32 { 1 } }\nfn f(first: &P) {\n",
        .language = .rust,
        .name = "rust calls in the arguments of many macros",
    },
    .{
        .declared = "        first.size(),\n",
        .foot = "    ];\n}\n",
        .head =
        \\struct P;
        \\impl P { fn size(&self) -> u32 { 1 } }
        \\fn f(first: &P) {
        \\    let held = vec![
        \\
        ,
        .language = .rust,
        .name = "rust calls in the arguments of one macro",
    },
    .{
        .declared = "    g();\n",
        .foot = "}\n",
        .head = "fn plain() {}\nfn f() {\n    let g = plain;\n",
        .language = .rust,
        .name = "rust calls between a let and an item of one name",
        .used = "    fn g() {}\n",
    },
    .{
        .declared =
        \\    let held# = P;
        \\    make!(held#);
        \\    held#.size();
        \\
        ,
        .foot = "}\n",
        .head =
        \\struct P;
        \\impl P { fn size(&self) -> u32 { 1 } }
        \\macro_rules! make { ($name:ident) => { let $name = P; }; }
        \\fn f() {
        \\
        ,
        .language = .rust,
        .name = "rust calls on locals that a macro binds again",
    },
    .{
        .declared = "    let g# = P::size;\n",
        .foot = "}\n",
        .head = "struct P;\nimpl P { fn size(&self) -> u32 { 1 } }\nfn f(first: &P) {\n",
        .language = .rust,
        .name = "rust calls of functions that lets hold",
        .used = "    g#(first);\n",
    },
    .{
        .declared =
        \\    println! { "{}", first.size() }
        \\    matches!(first.some(), Some(held) if held.size() == 1);
        \\
        ,
        .foot = "}\n",
        .head =
        \\struct P;
        \\impl P { fn size(&self) -> u32 { 1 } fn some(&self) -> Option<P> { None } }
        \\fn f(first: &P) {
        \\
        ,
        .language = .rust,
        .name = "rust calls in macros between braces and in guards",
    },
    .{
        .declared = " && held.size() == 1",
        .foot = ")\n}\n",
        .head =
        \\struct P;
        \\impl P { fn size(&self) -> u32 { 1 } fn some(&self) -> Option<P> { None } }
        \\fn f(first: &P) -> bool {
        \\    matches!(first.some(), Some(held) if held.size() == 1
        ,
        .language = .rust,
        .name = "rust calls in one guard of a matches macro",
    },
    .{
        .declared = " first.size(),",
        .foot = " };\n}\n",
        .head =
        \\struct P;
        \\impl P { fn size(&self) -> u32 { 1 } }
        \\fn f(first: &P) {
        \\    let held = vec! {
        ,
        .language = .rust,
        .name = "rust calls in one macro between braces",
    },
    .{
        .declared = "    declare!(g#);\n    fn h#() -> u32 { g#() + f#() }\n",
        .head =
        \\macro_rules! declare { ($name:ident) => { fn $name() -> u32 { 1 } }; }
        \\mod a {
        \\    use super::*;
        \\
        ,
        .language = .rust,
        .middle = "}\n",
        .name = "rust macros that declare functions in one module",
        .used = "fn f#() -> u32 { 2 }\n",
    },
    .{
        .declared = "    check!(g#, held());\n    fn h#() -> u32 { held() }\n",
        .foot = "}\n",
        .head =
        \\macro_rules! check { ($name:ident, $held:expr) => { fn $name() -> u32 { $held } }; }
        \\fn held() -> u32 { 1 }
        \\mod a {
        \\    use super::*;
        \\
        ,
        .language = .rust,
        .name = "rust calls beside macros that take the same name",
    },
    .{
        .declared = " + g(x)",
        .foot = " }\n",
        .head = "fn g(x: u32) -> u32 { x }\nfn f(x: u32) -> u32 { x",
        .language = .rust,
        .name = "rust calls in one sum",
    },
    .{
        .declared = " + { fn h#() -> u32 { 1 } h#() }",
        .foot = " }\n",
        .head = "fn f(x: u32) -> u32 { x",
        .language = .rust,
        .name = "rust functions in the operands of one sum",
    },
    .{
        .declared = " + P::g(x)",
        .foot = " }\n",
        .head = "struct P;\nimpl P { fn g(x: u32) -> u32 { x } }\nfn f(x: u32) -> u32 { x",
        .language = .rust,
        .name = "rust calls of one path in one sum",
    },
    .{
        .declared = " + g(x)",
        .foot = "); }\n",
        .head = "fn g(x: u32) -> u32 { x }\nfn f(x: u32) { println!(\"{}\", x",
        .language = .rust,
        .name = "rust calls in one sum that a macro takes",
    },
    .{
        .declared = " + x",
        .foot = " }\n",
        .head = "fn f(x: u32) -> u32 { x",
        .language = .rust,
        .name = "rust names in one sum",
    },
    .{
        .declared = ".next()",
        .foot = "; }\n",
        .head = "struct P;\nimpl P { fn next(&self) -> &P { self } }\nfn f(first: &P) { first",
        .language = .rust,
        .name = "rust calls in one chain",
    },
    .{
        .declared = "a#, ",
        .foot = "}\n",
        .head = go_head ++ "func f(",
        .language = .go,
        .middle = "last *Node) {\n",
        .name = "go calls on the names of one parameter list",
        .used = "\ta#.set(1)\n",
    },
    .{
        .declared = "a#, ",
        .foot = "}\n",
        .head = go_head ++ "var ",
        .language = .go,
        .middle = "last *Node\n\nfunc f() {\n",
        .name = "go calls on the names of one variable declaration",
        .used = "\ta#.set(1)\n",
    },
    .{
        .declared = "a#, ",
        .foot = "f\n}\n",
        .head = go_head ++ "func f() {\n\t",
        .language = .go,
        .middle = "last := ",
        .name = "go names and values of one short declaration",
        .used = "func() {}, ",
    },
    .{
        .declared = "a#, ",
        .foot = "}\n",
        .head = go_head ++ "type Held struct {\n\t",
        .language = .go,
        .middle = "last *Node\n}\n\nfunc f(held *Held) {\n",
        .name = "go calls on the names of one field list",
        .used = "\theld.a#.set(1)\n",
    },
    .{
        .declared = "\tset# *Node\n",
        .foot = "}\n",
        .head = go_head ++ "type Outer struct {\n\tNode\n",
        .language = .go,
        .middle = "}\n\nfunc f(outer *Outer) {\n",
        .name = "go calls of a promoted method",
        .used = "\touter.set(1)\n",
    },
    .{
        .declared = "a#, ",
        .foot = "\t}\n}\n",
        .head = go_head ++ "func f(v any) {\n\tswitch ",
        .language = .go,
        .middle = "last := made(); x := v.(type) {\n\tcase *Node:\n",
        .name = "go calls on the names before the guard of one type switch",
        .used = "\t\ta#.set(1)\n",
    },
    .{
        .declared = "*Node, ",
        .foot = "\t}\n}\n",
        .head = go_head ++ "func f(v any) {\n\tswitch x := v.(type) {\n\tcase ",
        .language = .go,
        .middle = "*Node:\n",
        .name = "go calls in a case of many types",
        .used = "\t\tx.set(1)\n",
    },
    .{
        .declared = "nil, ",
        .foot = "}\n",
        .head = go_head ++ "var table = [...]*Node{",
        .language = .go,
        .middle = "nil}\n\nfunc f() {\n",
        .name = "go calls on the elements of one table",
        .used = "\ttable[#].set(1)\n",
    },
    .{
        .declared = "func (c C) set#(v int) {}\n\n",
        .foot = "}\n",
        .head = go_head ++ "type C = Node\n\n",
        .language = .go,
        .middle = "func f(node *Node) {\n",
        .name = "go calls of methods declared through one alias",
        .used = "\tnode.set#(1)\n",
    },
    .{
        .declared = "a#, ",
        .foot = "}\n",
        .head = go_head ++ "func f(held struct {\n\t",
        .language = .go,
        .middle = "last *Node\n}) {\n",
        .name = "go calls on the fields of one struct without a name",
        .used = "\theld.a#.set(1)\n",
    },
    .{
        .declared = "var a# = new(Node)\n\n",
        .foot = "}\n",
        .head = go_head,
        .language = .go,
        .middle = "func f() {\n",
        .name = "go calls on variables without a type",
        .used = "\ta#.set(1)\n",
    },
    .{
        .declared = "{ f(); ",
        .foot = "\n",
        .head = "function f() {}\nwith (f()) {}\n",
        .language = .javascript,
        .name = "javascript calls in nested blocks beside a with statement",
        .timed = .table,
        .used = "}",
    },
    .{
        .declared = "[0]",
        .foot = "[0].set(1)\n}\n",
        .head = go_head ++ "func f(held []*Node) {\n\theld",
        .language = .go,
        .name = "go indexes in one receiver",
    },
    .{
        .declared = "\tfor _, held := range list {\n\t\theld.set(1)\n\t}\n",
        .foot = "}\n",
        .head = go_head ++ "func f(list []Node) {\n",
        .language = .go,
        .name = "go calls on the elements of one slice",
    },
};

fn source_of(gpa: std.mem.Allocator, shape: *const Shape, count: u32) ![]u8 {
    assert(count > 0);
    assert(shape.declared.len > 0);

    var source: std.ArrayList(u8) = .empty;
    errdefer source.deinit(gpa);

    try source.appendSlice(gpa, shape.head);
    try repeated_append(gpa, &source, shape.declared, count);
    try source.appendSlice(gpa, shape.middle);
    try repeated_append(gpa, &source, shape.used, count);
    try source.appendSlice(gpa, shape.foot);

    return source.toOwnedSlice(gpa);
}

fn repeated_append(
    gpa: std.mem.Allocator,
    source: *std.ArrayList(u8),
    form: []const u8,
    count: u32,
) !void {
    assert(count > 0);
    assert(form.len <= std.math.maxInt(u16));

    if (form.len == 0) return;

    for (0..count) |index| {
        var pieces = std.mem.splitScalar(u8, form, '#');

        try source.appendSlice(gpa, pieces.first());

        for (0..form.len) |_| {
            const piece = pieces.next() orelse break;

            try source.print(gpa, "{d}{s}", .{ index, piece });
        }
    }
}

test "the call table is built in time that grows with the file" {
    const gpa = std.testing.allocator;

    for (shapes) |shape| {
        errdefer std.debug.print("{s}\n", .{shape.name});

        var program: Program = undefined;

        try program.init(gpa, shape.language);
        defer program.deinit(gpa);

        const large = try source_of(gpa, &shape, shape.timed.copies(copies_large));
        defer gpa.free(large);

        const small = try source_of(gpa, &shape, shape.timed.copies(copies_small));
        defer gpa.free(small);

        const sources: Sources = .{ .large = large, .small = small, .timed = shape.timed };

        for (0..round_count) |_| {
            if (try program.grows_evenly(&sources)) break;
        } else {
            return error.TestUnexpectedGrowth;
        }
    }
}

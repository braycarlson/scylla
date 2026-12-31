const std = @import("std");
const assert = std.debug.assert;
const AnnotationScratch = @import("semantic.zig").AnnotationScratch;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const CheckError = @import("check.zig").CheckError;
const CheckInput = @import("check.zig").Input;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Semantic = @import("semantic.zig").Semantic;
const SemanticInput = @import("semantic.zig").SemanticInput;
const Span = @import("../../stdx.zig").bounded.Span;
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const check = @import("check.zig").check;
const error_count_max_default = @import("check.zig").error_count_max_default;
const lex_for = @import("lex.zig").lex_for;
const raw_of = @import("../raw.zig").raw_of;
const Events = EventsType(Kind);
const Tree = TreeType(Kind);

pub const Fixture = struct {
    errors: ArrayType(CheckError),
    events: Events,
    gpa: std.mem.Allocator,
    names: ArrayType(Span),
    parser: *Parser,
    raw: ArrayType(Kind),
    scratch: *AnnotationScratch,
    semantic: Semantic,
    tokens: Tokens,
    tree: Tree,

    pub fn init(fixture: *Fixture, gpa: std.mem.Allocator) !void {
        fixture.gpa = gpa;

        fixture.errors = try .init(gpa, error_count_max_default);
        errdefer fixture.errors.deinit(gpa);

        try fixture.events.init(gpa, event_count_max);
        errdefer fixture.events.deinit(gpa);

        fixture.names = try .init(gpa, error_count_max_default);
        errdefer fixture.names.deinit(gpa);

        fixture.parser = try gpa.create(Parser);
        errdefer gpa.destroy(fixture.parser);

        fixture.raw = try .init(gpa, token_count_max);
        errdefer fixture.raw.deinit(gpa);

        fixture.scratch = try gpa.create(AnnotationScratch);
        errdefer gpa.destroy(fixture.scratch);

        try fixture.scratch.init(gpa, &.{
            .node_count_max = 1 << 8,
            .token_count_max = 1 << 8,
            .tree_node_count_max = token_count_max,
        });

        errdefer fixture.scratch.deinit(gpa);

        try fixture.semantic.init(gpa, &.{
            .binding_count_max = 1 << 10,
            .fact_count_max = 1 << 8,
            .reference_count_max = 1 << 12,
            .scope_count_max = 1 << 8,
        });

        errdefer fixture.semantic.deinit(gpa);

        fixture.tokens = try .init(gpa, token_count_max);
        errdefer fixture.tokens.deinit(gpa);

        fixture.tree = try .init(gpa, .{
            .diagnostic_count_max = tree_error_count_max,
            .node_count_max = token_count_max,
        });

        assert(fixture.errors.capacity() == error_count_max_default);
        assert(fixture.raw.capacity() == token_count_max);
    }

    pub fn deinit(fixture: *Fixture) void {
        const gpa = fixture.gpa;

        assert(fixture.raw.capacity() == token_count_max);
        assert(fixture.errors.count() <= fixture.errors.capacity());

        fixture.tree.deinit(gpa);
        fixture.tokens.deinit(gpa);
        fixture.semantic.deinit(gpa);
        fixture.scratch.deinit(gpa);
        gpa.destroy(fixture.scratch);
        fixture.raw.deinit(gpa);
        gpa.destroy(fixture.parser);
        fixture.names.deinit(gpa);
        fixture.events.deinit(gpa);
        fixture.errors.deinit(gpa);
        fixture.* = undefined;
    }

    pub fn reconciled_offset(
        fixture: *Fixture,
        source: []const u8,
        version: PythonVersion,
    ) !Offset {
        assert(source.len > 0);
        assert(source.len < token_count_max);

        fixture.tokens.clear();

        try lex_for(source, &fixture.tokens, version);
        try raw_of(Kind, fixture.tokens.slice(), &fixture.raw);

        const structure = fixture.parser.build_for(
            source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &fixture.events,
            &fixture.tree,
            version,
        );

        assert(structure == .complete);

        const semantic_input: SemanticInput = .{
            .builtins = &.{},
            .raw = fixture.raw.const_slice(),
            .source = source,
            .tokens = fixture.tokens.slice(),
            .tree = &fixture.tree,
            .version = version,
        };
        const model = fixture.semantic.build(&semantic_input, fixture.scratch);

        assert(model == .complete);

        const input: CheckInput = .{
            .raw = fixture.raw.const_slice(),
            .semantic = &fixture.semantic,
            .source = source,
            .tokens = fixture.tokens.slice(),
            .tree = &fixture.tree,
            .version = version,
        };
        const outcome = check(&input, &fixture.errors, &fixture.names);

        assert(outcome == .complete);

        fixture.parser.confirmation.reconcile(
            &.{
                .raw = fixture.raw.const_slice(),
                .source = source,
                .tokens = fixture.tokens.slice(),
                .version = version,
            },
            &fixture.tree.diagnostics,
            &fixture.errors,
        );

        return fixture.offset_first();
    }

    fn offset_first(fixture: *const Fixture) Offset {
        assert(fixture.tree.count() > 0);
        assert(fixture.errors.count() <= fixture.errors.capacity());

        const diagnostics = fixture.tree.diagnostic_slice();

        if (diagnostics.len > 0) {
            var best = diagnostics[0].span.offset;

            for (diagnostics[1..]) |diag| best = @min(best, diag.span.offset);

            return .{ .offset = best };
        }

        if (fixture.errors.count() > 0) {
            return .{ .offset = fixture.errors.get(0).span.offset };
        }

        return .ok;
    }
};

pub const Offset = union(enum) {
    offset: u32,
    ok,
};

const MatrixCase = struct {
    offsets: [8]?u32,
    source: []const u8,
};

const event_count_max: u32 = 1 << 14;
const token_count_max: u32 = 1 << 12;
const tree_error_count_max: u32 = 1 << 8;

const matrix_versions: [8]PythonVersion = .{
    .py38,
    .py39,
    .py310,
    .py311,
    .py312,
    .py313,
    .py314,
    .py315,
};

const batch_6b_matrix_cases: []const MatrixCase = &.{
    .{ .offsets = .{ 6, 6, 14, 14, 14, 14, 14, 14 }, .source = "x = 1 2\n1 = a\n)\n" },
    .{ .offsets = .{ 6, 6, 14, 14, 14, 14, 14, 14 }, .source = "x = 1 2\ndel 1\n)\n" },
    .{ .offsets = .{ 6, 6, 16, 16, 16, 16, 16, 16 }, .source = "x = 1 2\nf() = 1\n)\n" },
    .{ .offsets = .{ 6, 6, 18, 18, 18, 18, 18, 18 }, .source = "x = 1 2\n1 = a\ny = 'abc\n" },
    .{ .offsets = .{ 6, 6, 20, 20, 20, 20, 20, 20 }, .source = "x = 1 2\n1 = a\ny = 0b2\n" },
    .{ .offsets = .{ 6, 0, 6, 6, 6, 6, 6, 6 }, .source = "1 = a\n)\n" },
    .{ .offsets = .{ 12, 0, 14, 14, 14, 14, 14, 14 }, .source = "1 = a\nx = 1 2\n)\n" },
    .{ .offsets = .{ 12, 0, 12, 12, 12, 12, 12, 12 }, .source = "1 = a\ny = 1e+\n" },
    .{ .offsets = .{ 12, 0, 0, 0, 0, 0, 0, 0 }, .source = "1 = a; x = (\n" },
    .{ .offsets = .{ 5, 0, 4, 4, 4, 4, 4, 4 }, .source = "1 = (\n" },
    .{ .offsets = .{ 6, 0, 0, 6, 6, 6, 6, 6 }, .source = "1 = a\n\x7f\n" },
    .{
        .offsets = .{ null, null, null, null, null, null, null, null },
        .source = "x = 1 if 05else 2\n",
    },
    .{
        .offsets = .{ null, null, null, null, null, null, null, null },
        .source = "x = 1 if 0_5else 2\n",
    },
    .{
        .offsets = .{ null, null, null, null, null, null, null, null },
        .source = "x = 1 if 012else 2\n",
    },
    .{ .offsets = .{ 6, 6, 5, 5, 5, 5, 5, 5 }, .source = "x = 05Ex\n" },
    .{ .offsets = .{ 7, 7, 6, 6, 6, 6, 6, 6 }, .source = "x = 012Ex\n" },
    .{ .offsets = .{ 6, 6, 5, 5, 5, 5, 5, 5 }, .source = "EST+05EDT,M3.2.0,M11.1.0\n" },
    .{ .offsets = .{ 15, 15, 15, 15, 15, 15, 15, 15 }, .source = "return 1\nx = 1\nglobal x\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "break\nnonlocal x\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "yield i; global i\n" },
    .{ .offsets = .{ 9, 9, 18, 18, 18, 18, 18, 18 }, .source = "continue\ndef f(a, a): pass\n" },
    .{ .offsets = .{ 14, 14, 14, 14, 14, 14, 14, 14 }, .source = "a, *b, *c = d\nnonlocal x\n" },
    .{
        .offsets = .{ 33, 33, 33, 33, 33, 33, 33, 33 },
        .source = "def f():\n    x = 1\n    break\n    global x\n",
    },
    .{ .offsets = .{ 7, 12, 12, 12, 12, 12, 12, 12 }, .source = "f(a=1, a=2)\nnonlocal x\n" },
    .{
        .offsets = .{ 0, 0, 37, 37, 37, 37, 37, 37 },
        .source = "def f():\n    break\n    from m import *\n",
    },
    .{
        .offsets = .{ 11, 11, 12, 12, 12, 12, 12, 12 },
        .source = "{(i := 0): (i := 0) for i in range(5)}\n",
    },
    .{
        .offsets = .{ 11, 11, 12, 12, 12, 12, 12, 12 },
        .source = "{(a := 1): (b := 2) for a, b in c}\n",
    },
    .{
        .offsets = .{ 24, 24, 25, 25, 25, 25, 25, 25 },
        .source = "def f():\n    {(i := 0): (j := 0) for i, j in x}\n",
    },
    .{
        .offsets = .{ 0, 0, 24, 24, 24, 24, 24, 24 },
        .source = "[(yield) for i in x if (yield)]\n",
    },
    .{
        .offsets = .{ 1, 1, 25, 25, 25, 25, 25, 25 },
        .source = "[(i := 0) for i in x if (yield)]\n",
    },
    .{
        .offsets = .{ 0, 0, 30, 30, 30, 30, 30, 30 },
        .source = "[(yield) for i in x for j in (yield)]\n",
    },
    .{
        .offsets = .{ 30, 30, 31, 31, 31, 31, 31, 31 },
        .source = "[(i := 0) for i in x for j in (j := y)]\n",
    },
    .{
        .offsets = .{ 0, 0, 24, 24, 24, 24, 24, 24 },
        .source = "{(yield) for i in x if (yield)}\n",
    },
    .{
        .offsets = .{ 0, 0, 24, 24, 24, 24, 24, 24 },
        .source = "((yield) for i in x if (yield))\n",
    },
    .{
        .offsets = .{ 0, 0, 27, 27, 27, 27, 27, 27 },
        .source = "{(yield): 1 for i in x if (yield)}\n",
    },
    .{
        .offsets = .{ 24, 24, 25, 25, 25, 25, 25, 25 },
        .source = "class C:\n    {(a := 1): (b := 2) for i in x}\n",
    },
    .{
        .offsets = .{ 37, 37, 38, 38, 38, 38, 38, 38 },
        .source = "class C:\n    [(a := 1) for i in x if (b := 2)]\n",
    },
    .{ .offsets = .{ 10, 10, 7, 7, 7, 7, 7, 7 }, .source = "f(x=1, (y.))\n" },
    .{ .offsets = .{ 11, 11, 7, 7, 7, 7, 7, 7 }, .source = "f(x=1, (y +))\n" },
    .{ .offsets = .{ 8, 8, 7, 7, 7, 7, 7, 7 }, .source = "f(x=1, -)\n" },
    .{ .offsets = .{ 10, 10, 7, 7, 7, 7, 7, 7 }, .source = "f(**x, (y.))\n" },
    .{ .offsets = .{ 21, 21, 7, 7, 7, 7, 7, 7 }, .source = "f(x=1, (y for y in z 1))\n" },
    .{ .offsets = .{ 21, 21, 7, 7, 7, 7, 7, 7 }, .source = "f(x=1, [y for y in z 1])\n" },
    .{
        .offsets = .{ 29, 29, 11, 11, 11, 11, 11, 11 },
        .source = "dict(x=34, (x for x in range 10), 1); x $ y\n",
    },
    .{ .offsets = .{ 7, 10, 10, 10, 10, 10, 10, 10 }, .source = "f(x=1, (y))\n" },
    .{ .offsets = .{ 16, 16, 13, 13, 13, 13, 13, 13 }, .source = "class A(x=1, (y.)): pass\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "(*x := 1)\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "(*x +)\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "(*x.)\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "(*x :=)\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "x = (*x := 1)\n" },
    .{ .offsets = .{ 4, 8, 2, 2, 2, 2, 2, 2 }, .source = "(*x if y)\n" },
    .{ .offsets = .{ 1, 1, 1, 1, 1, 1, 1, 1 }, .source = "(*x)\n" },
    .{ .offsets = .{ 2, 3, 3, 3, 3, 3, 3, 3 }, .source = "f((a)=1)\n" },
    .{ .offsets = .{ 2, 3, 3, 3, 3, 3, 3, 3 }, .source = "f((a.b)=1)\n" },
    .{ .offsets = .{ 2, 4, 4, 4, 4, 4, 4, 4 }, .source = "f(((a))=1)\n" },
    .{ .offsets = .{ 5, 6, 6, 6, 6, 6, 6, 6 }, .source = "f(x, (a)=1)\n" },
    .{ .offsets = .{ 8, 9, 9, 9, 9, 9, 9, 9 }, .source = "class A((a)=1): pass\n" },
    .{ .offsets = .{ 8, 8, 6, 6, 6, 6, 6, 6 }, .source = "x = [(a)=1]\n" },
    .{ .offsets = .{ 8, 8, 6, 6, 6, 6, 6, 6 }, .source = "x = {(a)=1}\n" },
    .{ .offsets = .{ 4, 4, 2, 2, 2, 2, 2, 2 }, .source = "((a)=1)\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 2 }, .source = "f((a) + 1=2)\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "a: int += 1\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "a.b: int += 1\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "a: int = 1 = 2\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 3, 3, 3, 3 }, .source = "f'{lambda: 1}'\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 3, 3, 3, 3 }, .source = "f'{lambda x: 1}'\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 3, 3, 3, 3 }, .source = "f'{lambda x, y: 1}'\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 6, 6, 6, 6 }, .source = "f'{x, lambda: 1}'\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 3, 3, 3, 3 }, .source = "f'{lambda 1: 2}'\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 3, 3, 3, 3 }, .source = "f'{lambda x y: 1}'\n" },
    .{ .offsets = .{ 3, 1, 1, 1, 3, 3, 3, 3 }, .source = "f'{*x}'\n" },
    .{ .offsets = .{ 4, 2, 2, 2, 4, 4, 4, 4 }, .source = "f'{ *x}'\n" },
    .{ .offsets = .{ 4, 1, 1, 1, 4, 4, 4, 4 }, .source = "f'a{*x}'\n" },
    .{ .offsets = .{ 4, 2, 2, 2, 4, 4, 4, null }, .source = "f'{[*x for x in y]}'\n" },
    .{ .offsets = .{ 4, 2, 2, 2, 4, 4, 4, null }, .source = "f'{(*x for x in y)}'\n" },
    .{ .offsets = .{ 6, 3, 3, 3, 5, 5, 5, null }, .source = "f'{f(*x for x in y)}'\n" },
    .{ .offsets = .{ 4, 3, 3, 3, 5, 5, 5, null }, .source = "f'{ {**x for x in y} }'\n" },
    .{ .offsets = .{ 3, 5, 1, null, null, null, null, null }, .source = "f'{x[*y]}'\n" },
    .{ .offsets = .{ 1, 3, 3, 3, 3, 3, 3, 3 }, .source = "f'{yield!r}'\n" },
    .{ .offsets = .{ 1, 3, 3, 3, 3, 3, 3, 3 }, .source = "f'{yield=}'\n" },
    .{ .offsets = .{ 5, 11, 11, 11, 11, 11, 11, 11 }, .source = "x = 'a' f'{yield}'\n" },
    .{ .offsets = .{ 13, 3, 3, 3, 3, 3, 3, 3 }, .source = "f'{yield!r} {yield}'\n" },
    .{ .offsets = .{ 15, 15, 10, 10, 10, 10, 10, 10 }, .source = "x = f'''\n{yield}'''\n" },
    .{ .offsets = .{ 1, 1, 1, 1, 3, 3, 3, 3 }, .source = "f'{*x!r}'\n" },
    .{ .offsets = .{ 2, 4, 4, 4, 4, 4, 4, 4 }, .source = "f'{(__debug__ := 1)!r}'\n" },
    .{ .offsets = .{ 8, 8, 0, 0, null, null, null, null }, .source = "f'{x # c\n}'\n" },
    .{ .offsets = .{ 14, 14, 6, 6, null, null, null, null }, .source = "x = 1\nf'{x # c\n}'\n" },
    .{ .offsets = .{ 11, 11, 0, 0, null, null, null, null }, .source = "f'{x}{y # c\n}'\n" },
    .{ .offsets = .{ 14, 14, 0, 0, null, null, null, null }, .source = "f'a # b {x # c\n}'\n" },
    .{ .offsets = .{ 0, 10, 10, 10, 2, 2, 2, 2 }, .source = "f'{x # c}'\n" },
    .{ .offsets = .{ 0, 15, 15, 15, null, null, null, null }, .source = "f'''{x # c\n}'''\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 9 }, .source = "x = [y, *a b]\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 9 }, .source = "x = (y, *a b)\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 9 }, .source = "x = {y, *a b}\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 9 }, .source = "x = [y, *a.b c]\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 12, 12, 12, 10 }, .source = "x = [[y, *a b]]\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 9 }, .source = "x = [y, *a b for c in d]\n" },
    .{ .offsets = .{ 8, 8, 6, 6, 6, 6, 6, 6 }, .source = "x = [*a b]\n" },
    .{ .offsets = .{ 8, 8, 6, 6, 6, 6, 6, 6 }, .source = "f(y, *a b)\n" },
    .{ .offsets = .{ 6, 6, 2, 6, 6, 6, 6, 6 }, .source = "f(x, *)\n" },
    .{ .offsets = .{ 8, 8, 2, 8, 8, 8, 8, 8 }, .source = "f(x=1, *)\n" },
    .{ .offsets = .{ 9, 9, 2, 9, 9, 9, 9, 9 }, .source = "f(x, y, *)\n" },
    .{ .offsets = .{ 7, 7, 2, 7, 7, 7, 7, 7 }, .source = "f(*a, *)\n" },
    .{ .offsets = .{ 6, 6, 2, 6, 6, 6, 6, 6 }, .source = "f(x, *, y)\n" },
    .{ .offsets = .{ 7, 7, 2, 7, 7, 7, 7, 7 }, .source = "f(x, *+)\n" },
    .{ .offsets = .{ 6, 6, 2, 6, 6, 6, 6, 6 }, .source = "f(x, *:)\n" },
    .{ .offsets = .{ 12, 12, 8, 12, 12, 12, 12, 12 }, .source = "class A(x, *): pass\n" },
    .{ .offsets = .{ 10, 10, 4, 4, 4, 4, 4, 4 }, .source = "x = (1 + \\\n" },
    .{ .offsets = .{ 8, 8, 4, 4, 4, 4, 4, 4 }, .source = "x = (1,\\" },
    .{ .offsets = .{ 9, 9, 4, 4, 4, 4, 4, 4 }, .source = "x = [1,\n\\" },
    .{ .offsets = .{ 21, 21, 4, 4, 4, 4, 4, 4 }, .source = "\"\\\n\"(1 for c in I,\\\n\\" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "x = 1 + \\" },
    .{ .offsets = .{ 9, 9, 1, 1, 1, 1, 1, 1 }, .source = "f(a=1, b\\\n" },
    .{ .offsets = .{ 16, 16, 1, 1, 1, 1, 1, 1 }, .source = "f(a for a in b,\\\n" },
    .{ .offsets = .{ 18, 18, 1, 1, 1, 1, 1, 1 }, .source = "f(a for a in b, c\\\n" },
    .{ .offsets = .{ 15, 2, 1, 1, 1, 1, 1, 1 }, .source = "f(a for a in b,\n" },
    .{ .offsets = .{ 0, 0, 7, 7, 7, 7, 7, 7 }, .source = "def f(*a, b, a): pass\n" },
    .{ .offsets = .{ 0, 0, 7, 7, 7, 7, 7, 7 }, .source = "def f(*a, a): pass\n" },
    .{ .offsets = .{ 0, 0, 11, 11, 11, 11, 11, 11 }, .source = "def f(p1, *k1, k1=100): pass\n" },
    .{ .offsets = .{ 0, 0, 8, 8, 8, 8, 8, 8 }, .source = "lambda *a, a: 0\n" },
    .{ .offsets = .{ 0, 0, 13, 13, 13, 13, 13, 13 }, .source = "def f(*a, b, b, a): pass\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "def f(*: int): pass\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "def f(*:): pass\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "def f(a, *: int): pass\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "def f(* : int, a): pass\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "def f(*: *Ts): pass\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "def f5(*as: *b = (1,)): pass\n" },
    .{ .offsets = .{ 7, 8, 8, 8, 8, 8, 8, 8 }, .source = "lambda *: 0\n" },
    .{ .offsets = .{ 6, 6, 5, 5, 5, 5, 5, 5 }, .source = "x = 1j1\n" },
    .{ .offsets = .{ 6, 6, 5, 5, 5, 5, 5, 5 }, .source = "x = 1J1\n" },
    .{ .offsets = .{ 7, 7, 6, 6, 6, 6, 6, 6 }, .source = "x = 1.j1\n" },
    .{ .offsets = .{ 8, 8, 7, 7, 7, 7, 7, 7 }, .source = "x = 1.5j2\n" },
    .{ .offsets = .{ 8, 8, 7, 7, 7, 7, 7, 7 }, .source = "x = 1e5j1\n" },
    .{ .offsets = .{ 7, 7, 6, 6, 6, 6, 6, 6 }, .source = "x = .5j1\n" },
    .{
        .offsets = .{ 31, 31, 31, 34, 34, 34, 31, 31 },
        .source = "try: pass\nexcept E: pass\nexcept* E\n",
    },
    .{
        .offsets = .{ 31, 31, 31, 32, 32, 32, 31, 31 },
        .source = "try: pass\nexcept E: pass\nexcept*: pass\n",
    },
    .{
        .offsets = .{ 31, 31, 31, 33, 33, 33, 31, 31 },
        .source = "try: pass\nexcept E: pass\nexcept* E, F: pass\n",
    },
    .{
        .offsets = .{ 31, 31, 31, 31, 31, 31, 31, 31 },
        .source = "try: pass\nexcept E: pass\nexcept* E as 1: pass\n",
    },
    .{
        .offsets = .{ 16, 16, 16, 34, 34, 34, 33, 33 },
        .source = "try: pass\nexcept* E: pass\nexcept E\n",
    },
    .{
        .offsets = .{ 16, 16, 16, 32, 32, 32, 32, 32 },
        .source = "try: pass\nexcept* E: pass\nexcept\n",
    },
    .{
        .offsets = .{ 16, 16, 16, 33, 33, 33, 33, 33 },
        .source = "try: pass\nexcept* E: pass\nexcept E as 1: pass\n",
    },
    .{
        .offsets = .{ 31, 31, 31, 25, 25, 25, 25, 25 },
        .source = "try: pass\nexcept E: pass\nexcept* E: pass\n",
    },
    .{
        .offsets = .{ 16, 16, 16, 26, 26, 26, 26, 26 },
        .source = "try: pass\nexcept* E: pass\nexcept E: pass\n",
    },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "A[x for]\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "A[x:y for]\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "A[x async for]\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "del A[x for]\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 12, 12, 12, 12 }, .source = "class C(A[x for]): pass\n" },
    .{ .offsets = .{ 2, 8, 2, 5, 5, 5, 5, 5 }, .source = "A[*x for]\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 9, 4, 4 }, .source = "A[x for y]\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 11, 4, 4 }, .source = "A[x for y.z]\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "[1, x for]\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "{1, x for}\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "[1, x async for]\n" },
    .{ .offsets = .{ 10, 10, 7, 7, 7, 7, 7, 7 }, .source = "f(x, y for)\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "A[1, x for]\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "(1, x for)\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 6, 6, 6 }, .source = "(1, x for y)\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 12, 12, 12, 12 }, .source = "{1: 2, x: y for}\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 12, 12, 12, 12 }, .source = "{1: 2, x: y for z}\n" },
    .{ .offsets = .{ 6, 6, 6, 6, 6, 11, 11, 11 }, .source = "[1, x for y]\n" },
    .{ .offsets = .{ 12, 12, 7, 7, 7, 12, 12, 12 }, .source = "f(x, y for z)\n" },
    .{ .offsets = .{ 12, 12, 7, 7, 7, 12, 12, 12 }, .source = "f(x, y for y)\n" },
    .{ .offsets = .{ 15, 15, 7, 7, 7, 7, 7, 7 }, .source = "f(x, y for y in)\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 12, 12, 12, 12 }, .source = "f(a=1, y for)\n" },
    .{ .offsets = .{ 14, 14, 14, 14, 14, 14, 14, 14 }, .source = "f(a=1, y for y)\n" },
    .{ .offsets = .{ 17, 17, 17, 17, 17, 17, 17, 17 }, .source = "f(a=1, y for y in)\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 12, 12, 12, 12 }, .source = "f(**a, y for)\n" },
    .{ .offsets = .{ 14, 14, 14, 14, 14, 14, 14, 14 }, .source = "f(**a, y for y)\n" },
    .{ .offsets = .{ 17, 17, 17, 17, 17, 17, 17, 17 }, .source = "f(**a, y for y in)\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "f(a=1, y for y in z)\n" },
    .{ .offsets = .{ 7, 7, 4, 4, 4, 4, 4, 4 }, .source = "x = f'a\nb'\n" },
    .{ .offsets = .{ 3, 3, 0, 0, 0, 0, 0, 0 }, .source = "f'a\n'\n" },
    .{ .offsets = .{ 7, 7, 4, 4, 4, 4, 4, 4 }, .source = "x = f'a\ny = )\n" },
    .{ .offsets = .{ 7, 7, 4, 4, 4, 4, 4, 4 }, .source = "x = f'a\ny = 0b2\n" },
    .{ .offsets = .{ 7, 7, 4, 4, 4, 4, 4, 4 }, .source = "x = f'a\ny = 1\nz = 'b\n" },
    .{ .offsets = .{ 8, 8, 4, 4, 4, 4, 4, 4 }, .source = "x = rf'a\nb'\n" },
    .{ .offsets = .{ 7, 7, 5, 5, 5, 5, 4, 4 }, .source = "x = t'a\nb'\n" },
    .{ .offsets = .{ 6, 6, 12, 12, 6, 6, 6, 6 }, .source = "x = 1 2\ny = f'abc\n" },
    .{ .offsets = .{ 6, 6, 12, 12, 6, 6, 6, 6 }, .source = "x = 1 2\ny = f'abc\nz = )\n" },
    .{ .offsets = .{ 9, 9, 6, 6, 6, 6, 6, 6 }, .source = "x = (\nf'a\nb'\n" },
    .{ .offsets = .{ 1, 1, 2, 1, 1, 1, 1, 1 }, .source = "x\x7f01\n" },
    .{ .offsets = .{ 5, 5, 7, 5, 5, 5, 5, 5 }, .source = "x = 1\x7f 01\n" },
    .{ .offsets = .{ 5, 5, 11, 5, 5, 5, 5, 5 }, .source = "x = 1\x7f\ny = 01\n" },
    .{ .offsets = .{ 2, 2, 4, 2, 2, 2, 2, 2 }, .source = "x \x7f )\n" },
    .{ .offsets = .{ 0, 0, 1, 0, 0, 0, 0, 0 }, .source = "\x7f)\n" },
    .{ .offsets = .{ 2, 2, 3, 2, 2, 2, 2, 2 }, .source = "b9\x7f01\x7fef" },
    .{ .offsets = .{ 2, 2, 6, 6, 6, 6, 6, 6 }, .source = "f(x.y := 1)\n" },
    .{ .offsets = .{ 2, 2, 4, 4, 4, 4, 4, 4 }, .source = "f(1 := 1)\n" },
    .{ .offsets = .{ 2, 2, 6, 6, 6, 6, 6, 6 }, .source = "f(f() := 1)\n" },
    .{ .offsets = .{ 5, 5, 10, 10, 10, 10, 10, 10 }, .source = "f(a, x[0] := 1)\n" },
    .{ .offsets = .{ 11, 2, 6, 6, 6, 6, 6, 6 }, .source = "f(x.y := 1 for z in w)\n" },
    .{ .offsets = .{ 7, 7, 8, 8, 8, 8, 8, 8 }, .source = "f(a=1, x.y := 1)\n" },
    .{ .offsets = .{ 8, 8, 12, 12, 12, 12, 12, 12 }, .source = "class C(x.y := 1): pass\n" },
    .{ .offsets = .{ 3, 3, 7, 7, 7, 7, 7, 7 }, .source = "@f(x.y := 1)\ndef g(): pass\n" },
    .{ .offsets = .{ 6, 6, 2, 2, 2, 2, 2, 2 }, .source = "x[a.b := 1]\n" },
    .{ .offsets = .{ 1, 1, 1, 1, 1, 1, 1, 1 }, .source = "[x.y := 1]\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "x = 1 + #c" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "if x #c" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "def f() #c" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "import #c" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, 3 }, .source = "-+ #0" },
    .{ .offsets = .{ 11, 11, 4, 4, 4, 4, 4, 4 }, .source = "x = (1 + #c" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "if x: #c" },
    .{ .offsets = .{ 21, 21, 21, 21, 21, 21, 21, 21 }, .source = "def f():\n    x = 1 + #c" },
    .{
        .offsets = .{ 8, 8, 8, 8, 15, 15, 15, 15 },
        .source = "def read[Held, Held](): pass\nclass Holder[__classdict__]: pass\n",
    },
    .{ .offsets = .{ 18, 0, 9, 9, 9, 9, 9, 9 }, .source = "def f(a, a): pass\n__debug__ = 1\n" },
    .{
        .offsets = .{ 0, 14, 23, 23, 23, 23, 0, 0 },
        .source = "__debug__ = 1\ndef f(a, a): pass\n",
    },
    .{
        .offsets = .{ 36, 36, 45, 45, 45, 45, 6, 6 },
        .source = "x = 1\nfrom __future__ import braces\ndef f(a, a): pass\n",
    },
    .{
        .offsets = .{ 0, 0, 9, 9, 9, 9, 9, 9 },
        .source = "def f(a, a): pass\nfrom __future__ import braces\n",
    },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "f(x=1, 1 + )\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "f(x=1, a.)\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 }, .source = "f(x=1, a, (y.))\n" },
    .{ .offsets = .{ 15, 15, 15, 15, 15, 15, 15, 15 }, .source = "f(x=1, (y), (z.))\n" },
    .{ .offsets = .{ 15, 15, 12, 12, 12, 12, 12, 12 }, .source = "f(x=1, a=2, (y.))\n" },
    .{ .offsets = .{ 14, 14, 11, 11, 11, 11, 11, 11 }, .source = "f(x=1, *a, (y.))\n" },
    .{ .offsets = .{ 10, 10, 7, 7, 7, 7, 7, 7 }, .source = "f(x=1, (y.) + 1)\n" },
    .{ .offsets = .{ 10, 10, 7, 7, 7, 7, 7, 7 }, .source = "f(x=1, [y.] + 1)\n" },
    .{ .offsets = .{ 12, 12, 7, 7, 7, 7, 7, 7 }, .source = "f(x=1, - (y.))\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "f(x=1, -y.)\n" },
    .{ .offsets = .{ 10, 10, 7, 7, 7, 7, 7, 7 }, .source = "f(x=1, not)\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 }, .source = "f(x=1, not y.)\n" },
    .{ .offsets = .{ 12, 12, 7, 7, 7, 7, 7, 7 }, .source = "f(x=1, await)\n" },
    .{ .offsets = .{ 15, 15, 15, 15, 15, 15, 15, 15 }, .source = "f(x=1, await y.)\n" },
    .{ .offsets = .{ 16, 16, 7, 7, 7, 7, 7, 7 }, .source = "f(x=1, lambda x:)\n" },
    .{ .offsets = .{ 20, 20, 20, 20, 20, 20, 20, 20 }, .source = "f(x=1, lambda x: y +)\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "f(x=1, (a).)\n" },
    .{ .offsets = .{ 10, 10, 7, 7, 7, 7, 7, 7 }, .source = "f(x=1, (a.))\n" },
    .{ .offsets = .{ 12, 12, 9, 9, 9, 9, 9, 9 }, .source = "f(x=1, a := )\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "f(x=1, 1 := 2)\n" },
    .{ .offsets = .{ 14, 14, 8, 8, 8, 8, 8, 8 }, .source = "f(x=1, (y if z))\n" },
    .{ .offsets = .{ 10, 10, 8, 8, 8, 8, 8, 8 }, .source = "f(x=1, [a b])\n" },
    .{ .offsets = .{ 9, 9, 8, 8, 8, 8, 8, 8 }, .source = "f(x=1, (a=1))\n" },
    .{ .offsets = .{ 7, 8, 8, 8, 8, 8, 8, 8 }, .source = "f(x=1, (a)=2)\n" },
    .{ .offsets = .{ 7, 10, 14, 14, 14, 14, 14, 14 }, .source = "f(a=1, b, x.y := 1)\n" },
    .{ .offsets = .{ 7, 8, 7, 7, 7, 7, 7, 7 }, .source = "f(a=1, (x) := 1)\n" },
    .{ .offsets = .{ 7, 7, 8, 8, 8, 8, 8, 8 }, .source = "f(a=1, x[0] := 1)\n" },
    .{ .offsets = .{ 7, 7, 8, 8, 8, 8, 8, 8 }, .source = "f(a=1, f() := 1)\n" },
    .{ .offsets = .{ 7, 7, 9, 9, 9, 9, 9, 9 }, .source = "f(a=1, a + b := 1)\n" },
    .{ .offsets = .{ 13, 14, 14, 14, 14, 14, 14, 14 }, .source = "class A(x=1, (a)=2): pass\n" },
    .{ .offsets = .{ 17, 17, 17, 17, 17, 17, 17, 17 }, .source = "class A(x=1, 1 + ): pass\n" },
    .{ .offsets = .{ 15, 15, 15, 15, 15, 15, 15, 15 }, .source = "class A(x=1, a.): pass\n" },
    .{ .offsets = .{ 14, 14, 13, 13, 13, 13, 13, 13 }, .source = "class A(x=1, -): pass\n" },
    .{ .offsets = .{ 13, 13, 14, 14, 14, 14, 14, 14 }, .source = "class A(x=1, x.y := 1): pass\n" },
    .{ .offsets = .{ 13, 13, 13, 13, 13, 13, 13, 13 }, .source = "class A(x=1, 1 := 1): pass\n" },
    .{ .offsets = .{ 19, 19, 19, 19, 19, 19, 19, 19 }, .source = "class A(x=1, a, (y.)): pass\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "(*x := 1, y)\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "[*x := 1]\n" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "{*x := 1}\n" },
    .{ .offsets = .{ 5, 5, 5, 5, 5, 5, 5, 5 }, .source = "f(*x := 1)\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "(*x + 1 := 2)\n" },
    .{ .offsets = .{ 4, 1, 1, 1, 1, 1, 1, 1 }, .source = "(*x if y else z)\n" },
    .{ .offsets = .{ 4, 1, 1, 1, 1, 1, 1, 1 }, .source = "(*x and y)\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "a: int = 1 += 2\n" },
    .{ .offsets = .{ 7, 0, 0, 0, 0, 0, 0, 0 }, .source = "1: int += 1\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 3, 3, 3, 3 }, .source = "f'{lambda x=1: 2}'\n" },
    .{ .offsets = .{ 12, 12, 12, 12, 3, 3, 3, 3 }, .source = "f'{lambda x, y=1: 2}'\n" },
    .{ .offsets = .{ 7, 7, 7, 7, 3, 3, 3, 3 }, .source = "f'{lambda}'\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 3, 3, 3, 3 }, .source = "f'{lambda x}'\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 11, 11, 11, 11 }, .source = "f'{lambda *: 1}'\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 3, 3, 3, 3 }, .source = "f'{lambda /: 1}'\n" },
    .{ .offsets = .{ 10, 10, 10, 10, 3, 3, 3, 3 }, .source = "f'{lambda **: 1}'\n" },
    .{
        .offsets = .{ null, null, null, null, null, null, null, null },
        .source = "f'{(lambda: 1)}'\n",
    },
    .{ .offsets = .{ 10, 10, 2, 10, 10, 10, 10, 10 }, .source = "f(x, *(1 +))\n" },
    .{ .offsets = .{ 10, 10, 2, 10, 10, 10, 10, 10 }, .source = "f(x, *[1 +])\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "f(x, *1 +)\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "f(x, *a.)\n" },
    .{ .offsets = .{ 9, 9, 7, 9, 9, 9, 7, 7 }, .source = "f(x, *(a b))\n" },
    .{ .offsets = .{ 13, 13, 8, 13, 13, 13, 13, 13 }, .source = "class C(x, *+): pass\n" },
    .{ .offsets = .{ 16, 16, 8, 16, 16, 16, 16, 16 }, .source = "class C(x, *(1 +)): pass\n" },
    .{ .offsets = .{ 15, 15, 15, 15, 15, 15, 15, 15 }, .source = "class C(x, *1 +): pass\n" },
    .{ .offsets = .{ 8, 8, 8, 8, 8, 8, 8, 8 }, .source = "def f(* = 1): pass\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "def f(** = 1): pass\n" },
    .{ .offsets = .{ 9, 9, 9, 9, 9, 9, 9, 9 }, .source = "lambda * = 1: 1\n" },
    .{
        .offsets = .{ 31, 31, 31, 25, 25, 25, 25, 25 },
        .source = "try: pass\nexcept E: pass\nexcept* E:\n",
    },
    .{
        .offsets = .{ 31, 31, 31, 31, 31, 31, 31, 31 },
        .source = "try: pass\nexcept E: pass\nexcept* E, F as 1: pass\n",
    },
    .{
        .offsets = .{ 31, 31, 31, 31, 31, 31, 31, 31 },
        .source = "try: pass\nexcept E: pass\nexcept* (E +): pass\n",
    },
    .{
        .offsets = .{ 16, 16, 16, 33, 33, 33, 33, 33 },
        .source = "try: pass\nexcept* E: pass\nexcept E, F: pass\n",
    },
    .{
        .offsets = .{ 16, 16, 16, 33, 33, 33, 33, 33 },
        .source = "try: pass\nexcept* E: pass\nexcept (E +): pass\n",
    },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 12, 12, 12 }, .source = "A[1, x for y]\n" },
    .{ .offsets = .{ 2, 10, 2, 5, 5, 10, 10, 5 }, .source = "A[*x for y]\n" },
    .{ .offsets = .{ 2, 2, 2, 2, 2, 2, 2, 5 }, .source = "A[*x for y in z]\n" },
    .{ .offsets = .{ 19, 5, 5, 5, 5, 5, 5, 5 }, .source = "f(x, y for y in 1 +)\n" },
    .{ .offsets = .{ 19, 19, 7, 7, 7, 7, 7, 7 }, .source = "f(x, y for y in (z.))\n" },
    .{ .offsets = .{ 14, 14, 7, 7, 7, 7, 7, 7 }, .source = "f(x, y for (y.) in z)\n" },
    .{ .offsets = .{ 11, 11, 7, 7, 7, 7, 7, 7 }, .source = "f(x, y for in z)\n" },
    .{ .offsets = .{ 20, 5, 5, 5, 5, 5, 5, 5 }, .source = "f(x, y for y in z if)\n" },
    .{ .offsets = .{ 18, 5, 5, 5, 5, 5, 5, 5 }, .source = "f(x, a for a in b = 1)\n" },
    .{ .offsets = .{ 6, 14, 6, 6, 6, 6, 6, 6 }, .source = "f(a=x for x in)\n" },
    .{ .offsets = .{ 6, 14, 6, 6, 6, 6, 6, 6 }, .source = "f(**x for x in)\n" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "def f(): #c" },
    .{ .offsets = .{ 11, 11, 11, 11, 11, 11, 11, 11 }, .source = "class A: #c" },
    .{ .offsets = .{ 7, 7, 7, 7, 7, 7, 7, 7 }, .source = "try: #c" },
    .{ .offsets = .{ 10, 10, 10, 10, 10, 10, 10, 10 }, .source = "lambda x: #c" },
    .{ .offsets = .{ 3, 3, 3, 3, 3, 3, 3, 3 }, .source = "a: #c" },
    .{ .offsets = .{ 4, 4, 4, 4, 4, 4, 4, 4 }, .source = "x = #c" },
};

test "cpython 3.8 through 3.15 reconciled matrix for batch 6b issues" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    var mismatches: u32 = 0;

    for (batch_6b_matrix_cases) |case| {
        for (matrix_versions, 0..) |version, index| {
            const actual_result = try fixture.reconciled_offset(case.source, version);
            const actual: ?u32 = switch (actual_result) {
                .ok => null,
                .offset => |off| off,
            };

            if (actual != case.offsets[index]) {
                std.debug.print(
                    "MISMATCH {s} {f}: expected {any}, actual {any}\n",
                    .{
                        @tagName(version),
                        std.zig.fmtString(case.source),
                        case.offsets[index],
                        actual,
                    },
                );

                mismatches += 1;
            }
        }
    }

    try std.testing.expectEqual(0, mismatches);
}

test "a star after an unpacked mapping with no comma between them is a syntax error" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    const mapping_then_star = try fixture.reconciled_offset("f(x, **a for *a in b)\n", .py310);
    const triple_star = try fixture.reconciled_offset("f(x, ***a for a in b)\n", .py310);

    try std.testing.expectEqual(Offset{ .offset = 9 }, mapping_then_star);
    try std.testing.expectEqual(Offset{ .offset = 7 }, triple_star);
}

const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx/bounded/array.zig").ArrayType;
const EventsType = @import("../tree.zig").EventsType;
const Dialect = @import("dialect.zig").Dialect;
const Grammar = @import("dialect.zig").Grammar;
const Kind = @import("kind.zig").Kind;
const PRNG = @import("../../testing/prng.zig");
const Parser = @import("parse.zig").Parser;
const Structure = @import("../tree.zig").Structure;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const expression = @import("expression.zig");
const fuzz = @import("../../testing/fuzz.zig");
const fuzzing = @import("../testing/fuzzing.zig");
const parse_context = @import("parse_context.zig");
const parse_state = @import("parse_state.zig");
const relex = @import("relex.zig");
const Events = EventsType(Kind);
const Tree = TreeType(Kind);

const Limits = struct {
    diagnostic_count_max: u32,
    event_count_max: u32,
    node_count_max: u32,
    token_count_max: u32,
};

const Run = struct {
    events: Events,
    parser: Parser,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    fn init(run: *Run, gpa: std.mem.Allocator, limits: *const Limits) !void {
        try run.events.init(gpa, limits.event_count_max);
        errdefer run.events.deinit(gpa);

        run.raw = try .init(gpa, limits.token_count_max);
        errdefer run.raw.deinit(gpa);

        run.tokens = try .init(gpa, limits.token_count_max);
        errdefer run.tokens.deinit(gpa);

        run.tree = try .init(gpa, .{
            .diagnostic_count_max = limits.diagnostic_count_max,
            .node_count_max = limits.node_count_max,
        });

        assert(run.raw.capacity() == run.tokens.items.capacity());
        assert(run.raw.empty());
    }

    fn deinit(run: *Run, gpa: std.mem.Allocator) void {
        run.tree.deinit(gpa);
        run.tokens.deinit(gpa);
        run.raw.deinit(gpa);
        run.events.deinit(gpa);
    }

    fn parse(run: *Run, source: []const u8, dialect: Dialect) ?Structure {
        assert(source.len <= std.math.maxInt(u32));

        run.tree.clear();
        run.tokens.clear();

        return relex.build(
            &run.parser,
            source,
            .{ .raw = &run.raw, .tokens = &run.tokens },
            &run.events,
            &run.tree,
            .{ .dialect = dialect, .goal = .module },
        ) catch |err| switch (err) {
            error.Truncated => return null,
        };
    }
};

const Harness = struct {
    dialect: Dialect,
    limits: Limits,
    first: *Run,
    again: *Run,

    fn init(harness: *Harness, gpa: std.mem.Allocator, limits: Limits, dialect: Dialect) !void {
        assert(limits.token_count_max > 0);
        assert(limits.node_count_max > 0);

        harness.dialect = dialect;
        harness.limits = limits;

        harness.first = try gpa.create(Run);
        errdefer gpa.destroy(harness.first);

        try harness.first.init(gpa, &harness.limits);
        errdefer harness.first.deinit(gpa);

        harness.again = try gpa.create(Run);
        errdefer gpa.destroy(harness.again);

        try harness.again.init(gpa, &harness.limits);
    }

    fn deinit(harness: *Harness, gpa: std.mem.Allocator) void {
        assert(harness.first != harness.again);

        harness.again.deinit(gpa);
        gpa.destroy(harness.again);
        harness.first.deinit(gpa);
        gpa.destroy(harness.first);
    }

    fn check(harness: *Harness, source: []const u8) void {
        assert(source.len <= std.math.maxInt(u32));

        const outcome = harness.first.parse(source, harness.dialect) orelse {
            harness.overflowed(source);

            return;
        };

        const tree = &harness.first.tree;

        tree.verify(Token, harness.first.tokens.slice(), source);

        assert(tree.diagnostic_slice().len <= harness.limits.diagnostic_count_max);

        const repeated = harness.again.parse(source, harness.dialect).?;

        assert(std.meta.eql(repeated, outcome));

        assert(fuzz.rows_equal(Events.Event, &.{
            .actual = harness.again.events.slice(),
            .expected = harness.first.events.slice(),
        }));

        assert(fuzz.rows_equal(Tree.Node, &.{
            .actual = harness.again.tree.slice(),
            .expected = tree.slice(),
        }));

        assert(fuzz.rows_equal(Diagnostic, &.{
            .actual = harness.again.tree.diagnostic_slice(),
            .expected = tree.diagnostic_slice(),
        }));
    }

    fn overflowed(harness: *Harness, source: []const u8) void {
        const tokens = harness.first.tokens.slice();
        const consumed = if (tokens.len == 0) 0 else tokens[tokens.len - 1].end();
        var end_previous: u32 = 0;

        assert(consumed <= source.len);

        for (tokens) |token| {
            assert(token.offset >= end_previous);
            assert(token.end() <= source.len);

            end_previous = token.end();
        }

        fuzzing.gaps_tile(tokens, consumed);
        const repeated = harness.again.parse(source, harness.dialect);
        const again = harness.again.tokens.slice();
        const consumed_again = if (again.len == 0) 0 else again[again.len - 1].end();

        assert(repeated == null);
        assert(consumed_again == consumed);
    }
};

const atoms = [_][]const u8{
    "let ",
    "const ",
    "var ",
    "function ",
    "f(",
    "(",
    ")",
    "[",
    "]",
    "{",
    "}",
    "a",
    "b",
    "1",
    "1.5",
    "\"s\"",
    "'c'",
    "`t${",
    "`r`",
    "/re/g",
    ",",
    ";",
    ":",
    "=",
    "=>",
    "+=",
    "++",
    "--",
    "?",
    "?.",
    "??",
    "!",
    "...",
    "<",
    ">",
    ">>",
    "<T>",
    "<div>",
    "</div>",
    "<a b={c} />",
    "&amp;",
    ".",
    "\n",
    " ",
    "// c\n",
    "/* c */",
    "/* open",
    "if ",
    "else ",
    "for ",
    "of ",
    "in ",
    "while ",
    "do ",
    "switch ",
    "case ",
    "default:",
    "return ",
    "break ",
    "continue ",
    "throw ",
    "try ",
    "catch ",
    "finally ",
    "class ",
    "extends ",
    "implements ",
    "interface ",
    "type ",
    "enum ",
    "namespace ",
    "declare ",
    "abstract ",
    "readonly ",
    "keyof ",
    "typeof ",
    "infer ",
    "as ",
    "satisfies ",
    "import ",
    "export ",
    "from ",
    "async ",
    "await ",
    "yield ",
    "new ",
    "this",
    "@d ",
    "x: number",
    "a is string",
    "asserts x",
    "\xff",
    "\xc3\xa9",
};

const prefixes = [_][]const u8{
    "",
    "let x = ",
    "function f() {\n",
    "type T = ",
    "class C {\n",
    "const v = <div>",
};

const nesting = [_][]const u8{
    "(",
    "f(",
    "[",
    "{",
    "() => {",
    "function () {",
    "if (a) ",
    "for (;;) ",
    "switch (a) { case 1:",
    "class { m() {",
    "x: { a: ",
    "{ a: ",
    "<T extends ",
    "keyof ",
    "Array<",
    "(a: ",
    "{ [k in ",
    "`${",
    "<div>",
    "<a b={",
    "-",
    "!",
};

const limits_default: Limits = .{
    .diagnostic_count_max = 1 << 10,
    .event_count_max = 1 << 19,
    .node_count_max = 1 << 16,
    .token_count_max = 1 << 16,
};

const limits_starved: Limits = .{
    .diagnostic_count_max = 4,
    .event_count_max = 256,
    .node_count_max = 64,
    .token_count_max = 96,
};

const atom_count_max = 1_024;
const atom_bytes_max = 32;
const event_count_default = 512;
const prefix_bytes_max = 32;
const source_bytes_max = atom_count_max * atom_bytes_max + prefix_bytes_max;

comptime {
    for (atoms ++ nesting) |atom| {
        assert(atom.len > 0);
        assert(atom.len <= atom_bytes_max);
    }

    for (prefixes) |prefix| assert(prefix.len <= prefix_bytes_max);
}

pub fn main(gpa: std.mem.Allocator, arguments: fuzz.Arguments) !void {
    assert((arguments.events_max orelse 1) > 0);

    const source_buffer = try gpa.alloc(u8, source_bytes_max);
    defer gpa.free(source_buffer);

    var plenty: Harness = undefined;

    try plenty.init(gpa, limits_default, .typescript);
    defer plenty.deinit(gpa);

    var starved: Harness = undefined;

    try starved.init(gpa, limits_starved, .typescript);
    defer starved.deinit(gpa);

    var marked: Harness = undefined;

    try marked.init(gpa, limits_default, .tsx);
    defer marked.deinit(gpa);

    var marked_starved: Harness = undefined;

    try marked_starved.init(gpa, limits_starved, .tsx);
    defer marked_starved.deinit(gpa);

    var prng: PRNG = .init(arguments.seed);
    const event_count = arguments.events_max orelse event_count_default;

    for (0..event_count) |_| {
        const source = source_generate(&prng, source_buffer);

        plenty.check(source);
        starved.check(source);
        marked.check(source);
        marked_starved.check(source);
    }
}

fn source_generate(prng: *PRNG, buffer: []u8) []const u8 {
    assert(buffer.len == source_bytes_max);

    const nested = prng.int_inclusive(u32, 3) == 0;
    const atom_count = prng.int_inclusive(u32, atom_count_max);
    const repeated = nesting[prng.index(nesting.len)];
    const prefix = prefixes[prng.index(prefixes.len)];
    var length: usize = prefix.len;

    @memcpy(buffer[0..prefix.len], prefix);

    for (0..atom_count) |_| {
        const atom = if (nested) repeated else atoms[prng.index(atoms.len)];

        @memcpy(buffer[length..][0..atom.len], atom);
        length += atom.len;
    }

    assert(length <= buffer.len);

    return buffer[0..length];
}

test "a parse fuzz run holds its invariants" {
    try main(std.testing.allocator, .{ .seed = 42, .events_max = 8 });
}

test "a deep chain of nested if statements stops at the depth cut-off" {
    const gpa = std.testing.allocator;
    const prefix = "let x = 1;\n";
    const unit = "if (a) ";
    const depth = parse_state.nest_depth_max + 44;
    const buffer = try gpa.alloc(u8, prefix.len + unit.len * depth);
    defer gpa.free(buffer);

    @memcpy(buffer[0..prefix.len], prefix);

    for (0..depth) |index| {
        @memcpy(buffer[prefix.len + unit.len * index ..][0..unit.len], unit);
    }

    var harness: Harness = undefined;

    try harness.init(gpa, limits_default, .typescript);
    defer harness.deinit(gpa);

    const outcome = harness.first.parse(buffer, harness.dialect);

    try std.testing.expectEqual(Structure.too_deep, outcome.?);
}

test "a chain of nested if statements as deep as generated validators write parses whole" {
    const gpa = std.testing.allocator;
    const prefix = "let x = 1;\n";
    const unit = "if (a) ";
    const depth = 200;
    var buffer: [prefix.len + unit.len * depth + 2]u8 = undefined;

    @memcpy(buffer[0..prefix.len], prefix);

    for (0..depth) |index| {
        @memcpy(buffer[prefix.len + unit.len * index ..][0..unit.len], unit);
    }

    @memcpy(buffer[prefix.len + unit.len * depth ..], "x;");

    var harness: Harness = undefined;

    try harness.init(gpa, limits_default, .typescript);
    defer harness.deinit(gpa);

    const outcome = harness.first.parse(&buffer, harness.dialect);

    try std.testing.expectEqual(Structure.complete, outcome.?);
}

test "a deep chain of nested parentheses stops at the expression depth cut-off" {
    const gpa = std.testing.allocator;
    const prefix = "let x = ";
    const unit = "(";
    const depth = expression.depth_max + 44;
    const buffer = try gpa.alloc(u8, prefix.len + unit.len * depth);
    defer gpa.free(buffer);

    @memcpy(buffer[0..prefix.len], prefix);
    @memset(buffer[prefix.len..], '(');

    var harness: Harness = undefined;

    try harness.init(gpa, limits_default, .tsx);
    defer harness.deinit(gpa);

    const outcome = harness.first.parse(buffer, harness.dialect);

    try std.testing.expectEqual(Structure.too_deep, outcome.?);
}

test "a refused trial leaves the tree that a parser without trials builds" {
    const gpa = std.testing.allocator;
    const limits: Limits = .{
        .diagnostic_count_max = 64,
        .event_count_max = 1 << 12,
        .node_count_max = 1 << 11,
        .token_count_max = 1 << 10,
    };

    const tried = try gpa.create(Run);
    defer gpa.destroy(tried);

    try tried.init(gpa, &limits);
    defer tried.deinit(gpa);

    const plain = try gpa.create(Run);
    defer gpa.destroy(plain);

    try plain.init(gpa, &limits);
    defer plain.deinit(gpa);

    const sources = [_][]const u8{
        "x = a < b.c() > (d);",
        "x = a < typeof (b) > (c);",
        "x = a < b + c > (d);",
        "x = a ? (b) : c;",
        "x = a ? (b(), c) : (d);",
        "x = a ? (b) : (c(), d);",
        "x = a ? b ? (c) : (d) : (e);",
        "x = a ? (b) : c ? (d) : (e);",
        "x = f((a), (b(), c), [(d)]);",
        "x = async (a, b.c);",
        "x = async (a) + (b);",
        "switch (a) { case (b): { c; } case (d): e; }",
    };

    var rewinds: u64 = 0;

    for (sources) |source| {
        try std.testing.expectEqual(Structure.complete, tried.parse(source, .typescript).?);
        try std.testing.expectEqual(Structure.complete, plain.parse(source, .javascript).?);
        try std.testing.expectEqual(0, tried.tree.diagnostics.count());
        try std.testing.expectEqual(0, plain.tree.diagnostics.count());
        try std.testing.expectEqual(0, plain.parser.trial_rewinds);
        try std.testing.expectEqualSlices(Tree.Node, plain.tree.slice(), tried.tree.slice());

        rewinds += tried.parser.trial_rewinds;
    }

    try std.testing.expect(rewinds + 1 >= sources.len);
}

test "nested trials stay within the rewind budget" {
    const gpa = std.testing.allocator;
    const depth_max: u32 = 300;
    const run = try gpa.create(Run);
    defer gpa.destroy(run);

    try run.init(gpa, &.{
        .diagnostic_count_max = 1 << 12,
        .event_count_max = 1 << 16,
        .node_count_max = 1 << 15,
        .token_count_max = 1 << 14,
    });

    defer run.deinit(gpa);

    const nests = [_]struct { opens: []const u8, closes: []const u8 }{
        .{ .opens = "(a, ", .closes = ")" },
        .{ .opens = "a ? (b) : ", .closes = "" },
        .{ .opens = "a ? (b = ", .closes = ") : c" },
        .{ .opens = "a < b > (", .closes = ")" },
        .{ .opens = "a < ", .closes = " > (b)" },
        .{ .opens = "(a = ", .closes = "): b" },
    };

    for (nests) |nest| {
        var source: std.ArrayList(u8) = .empty;
        defer source.deinit(gpa);

        try source.appendSlice(gpa, "x = ");
        for (0..depth_max) |_| try source.appendSlice(gpa, nest.opens);
        try source.appendSlice(gpa, "y");
        for (0..depth_max) |_| try source.appendSlice(gpa, nest.closes);
        try source.appendSlice(gpa, ";");

        const structure = run.parse(source.items, .typescript).?;
        const budget = 4 * run.tokens.count() + (1 << 14);

        try std.testing.expect(run.tree.count() > 0);
        try std.testing.expect(run.parser.trial_rewinds <= budget);
        try std.testing.expectEqual(0, run.parser.trial_count);
        try std.testing.expect(structure != .complete or run.tree.count() > depth_max);
    }
}

const context_openers = [_][2][]const u8{
    .{ "(", ")" },
    .{ "(() => { await; ", "})();" },
    .{ "(async (b = await) => { yield; ", "})();" },
    .{ "(async function* () { yield await a; ", "});" },
    .{ "[await, ", "yield];" },
    .{ "async function f(a = await) { await a; ", "}" },
    .{ "class A { [await]; b = yield; static { await; ", "} }" },
    .{ "class A { async *m(a = yield) { yield a; ", "} }" },
    .{ "class A<T> extends (yield, ", "B) {}" },
    .{ "declare namespace N { let await: any; ", "}" },
    .{ "for (const a of await) { ", "}" },
    .{ "function* f(yield) { yield ", "}" },
    .{ "if (await) { ", "}" },
    .{ "let a: (await: any) => void = <T,>(await: T, b = yield) => { ", "};" },
    .{ "namespace N { await; ", "}" },
    .{ "x = a ? (await) : (b, ", "c) => yield;" },
};

test "the kept enclosures of a task are the ones that a climb finds" {
    const gpa = std.testing.allocator;
    const run = try gpa.create(Run);
    defer gpa.destroy(run);

    try run.init(gpa, &limits_default);
    defer run.deinit(gpa);

    var prng: PRNG = .init(std.testing.random_seed);
    var checked: u32 = 0;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    for (0..256) |round| {
        source.clearRetainingCapacity();

        var closers: [24][]const u8 = undefined;

        for (&closers) |*closer| {
            const opener = context_openers[prng.index(context_openers.len)];

            closer.* = opener[1];

            try source.appendSlice(gpa, opener[0]);

            if (prng.index(8) == 0) try source.appendSlice(gpa, atoms[prng.index(atoms.len)]);
        }

        for (0..closers.len) |index| {
            try source.appendSlice(gpa, closers[closers.len - 1 - index]);
        }

        const grammar: Grammar = .{
            .dialect = if (round % 4 == 0) .javascript else .typescript,
            .goal = if (round % 2 == 0) .module else .script,
        };

        _ = run.parse(source.items, grammar.dialect) orelse continue;

        checked += enclosures_agree(run, &prng, source.items, grammar);
    }

    try std.testing.expect(checked > 256 * 24);
}

fn enclosures_agree(run: *Run, prng: *PRNG, source: []const u8, grammar: Grammar) u32 {
    const parser = &run.parser;

    assert(run.tokens.count() > 0);
    assert(source.len > 0);

    run.tree.clear();

    parser.prepare(
        source,
        run.tokens.slice(),
        run.raw.const_slice(),
        &run.events,
        &run.tree,
        grammar,
    );

    parser.tasks_start();

    var checked: u32 = 0;

    for (0..source_bytes_max * 64) |_| {
        if (parser.task_count == 0) return checked;

        parser.tasks_advance();

        if (prng.index(3) == 0) continue;

        var climbed: parse_context.Enclosure = .{};
        var frame_top = parser.frame_count;

        for (0..parser.task_count) |above| {
            const depth: u32 = @intCast(parser.task_count - 1 - above);
            const outer = parse_context.enclosure_of(parser, depth, &frame_top);

            climbed = climbed.within(.{ .outer = outer });
        }

        assert(climbed == parse_context.enclosure_here(parser));

        checked += 1;
    }

    unreachable;
}

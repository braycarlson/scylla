const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const lex_for = @import("lex.zig").lex_for;
const raw_of = @import("../raw.zig").raw_of;
const walk = @import("../tree.zig").walk;
const Tree = TreeType(Kind);

const BoundaryCase = struct {
    body: []const u8,
    close: []const u8,
    head: []const u8,
    open: []const u8,
    pass_count: u32,
    tail: []const u8,
    version: PythonVersion,
};

const Brackets = struct {
    clauses: u32,
    depth: u32,
    offset: u32,
};

const Cost = struct {
    bracket: u32,
    clause: u32,
    limit: u32,
    node: u32,

    fn of(version: PythonVersion) Cost {
        const is_pgen = version == .py38;
        const cost: Cost = if (is_pgen)
            .{ .bracket = 17, .clause = 4, .limit = 1600, .node = 6 }
        else
            .{ .bracket = 34, .clause = 0, .limit = 5800, .node = 12 };

        assert(cost.bracket > cost.node);
        assert(cost.limit > cost.bracket);

        return cost;
    }
};

const Deepest = struct {
    depth: u32,
    index: u32,
};

const PassCase = struct {
    body: []const u8,
    close: []const u8,
    count: u32,
    head: []const u8,
    open: []const u8,
    tail: []const u8,
    version: PythonVersion,
};

const TestHarness = struct {
    events: EventsType(Kind),
    parser: Parser,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    const token_max: u32 = 1 << 16;

    fn create(gpa: std.mem.Allocator) !*TestHarness {
        const harness = try gpa.create(TestHarness);
        errdefer gpa.destroy(harness);

        try harness.events.init(gpa, token_max * 4);
        errdefer harness.events.deinit(gpa);

        harness.raw = try .init(gpa, token_max);
        errdefer harness.raw.deinit(gpa);

        harness.tokens = try .init(gpa, token_max);
        errdefer harness.tokens.deinit(gpa);

        harness.tree = try .init(gpa, .{
            .diagnostic_count_max = 16,
            .node_count_max = token_max,
        });

        return harness;
    }

    fn destroy(harness: *TestHarness, gpa: std.mem.Allocator) void {
        assert(harness.raw.capacity() == token_max);
        assert(harness.tokens.items.capacity() == token_max);

        harness.tree.deinit(gpa);
        harness.tokens.deinit(gpa);
        harness.raw.deinit(gpa);
        harness.events.deinit(gpa);
        gpa.destroy(harness);
    }

    fn parse_for(harness: *TestHarness, source: []const u8, version: PythonVersion) !void {
        assert(source.len <= std.math.maxInt(u32));

        harness.tokens.clear();
        harness.raw.clear();

        try lex_for(source, &harness.tokens, version);
        try raw_of(Kind, harness.tokens.slice(), &harness.raw);

        const structure = harness.parser.build_for(
            source,
            harness.tokens.slice(),
            harness.raw.const_slice(),
            &harness.events,
            &harness.tree,
            version,
        );

        try std.testing.expectEqual(.complete, structure);
    }
};

const NestedShape = struct {
    body: []const u8,
    close: []const u8,
    head: []const u8,
    open: []const u8,
    tail: []const u8,
};

const const_bits_words: u32 = 512;

const peg_boundary_cases = [_]BoundaryCase{
    .{
        .body = "1",
        .close = "]",
        .head = "x = ",
        .open = "[1, ",
        .pass_count = 199,
        .tail = "\n",
        .version = .py39,
    },
    .{
        .body = "1",
        .close = "]",
        .head = "x = ",
        .open = "[1, ",
        .pass_count = 199,
        .tail = "\n",
        .version = .py312,
    },
    .{
        .body = "1",
        .close = "]",
        .head = "x = ",
        .open = "[1, ",
        .pass_count = 199,
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "1",
        .close = "]",
        .head = "x = ",
        .open = "[1, ",
        .pass_count = 187,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = "}",
        .head = "x = ",
        .open = "{1, ",
        .pass_count = 199,
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "1",
        .close = "}",
        .head = "x = ",
        .open = "{1, ",
        .pass_count = 187,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = "}",
        .head = "x = ",
        .open = "{1: 1, 2: ",
        .pass_count = 199,
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "1",
        .close = "}",
        .head = "x = ",
        .open = "{1: 1, 2: ",
        .pass_count = 193,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = ": 2}",
        .head = "x = ",
        .open = "{1: 1, ",
        .pass_count = 199,
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "1",
        .close = ": 2}",
        .head = "x = ",
        .open = "{1: 1, ",
        .pass_count = 193,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = "}",
        .head = "x = ",
        .open = "{**d, 1: ",
        .pass_count = 193,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "x = ",
        .open = "(1 or ",
        .pass_count = 199,
        .tail = "\n",
        .version = .py39,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "x = ",
        .open = "(1 or ",
        .pass_count = 199,
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "x = ",
        .open = "(1 and ",
        .pass_count = 199,
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "x = ",
        .open = "(1, 1, ",
        .pass_count = 193,
        .tail = "\n",
        .version = .py39,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "x = ",
        .open = "(1, 1, ",
        .pass_count = 193,
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "x = ",
        .open = "(1, 1, ",
        .pass_count = 181,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "x = ",
        .open = "(1 < ",
        .pass_count = 193,
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "x = ",
        .open = "(1 < ",
        .pass_count = 199,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "x = ",
        .open = "(lambda a=1: ",
        .pass_count = 199,
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "1",
        .close = ": 1)",
        .head = "x = ",
        .open = "(lambda a=",
        .pass_count = 166,
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "1",
        .close = ": 1)",
        .head = "x = ",
        .open = "(lambda a=",
        .pass_count = 170,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = "",
        .head = "x = ",
        .open = "lambda a=1: ",
        .pass_count = 2980,
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "1",
        .close = "",
        .head = "x = ",
        .open = "lambda a=1: ",
        .pass_count = 2979,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "def f():\n x = ",
        .open = "(yield ",
        .pass_count = 199,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = "]}'",
        .head = "x = ",
        .open = "f'{[1, ",
        .pass_count = 94,
        .tail = "\n",
        .version = .py312,
    },
    .{
        .body = "1",
        .close = "]}'",
        .head = "x = ",
        .open = "f'{[1, ",
        .pass_count = 90,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = ")}'",
        .head = "x = ",
        .open = "f'{(1, 1, ",
        .pass_count = 93,
        .tail = "\n",
        .version = .py312,
    },
    .{
        .body = "1",
        .close = ")}'",
        .head = "x = ",
        .open = "f'{(1, 1, ",
        .pass_count = 89,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = "]",
        .head = "x = 1 + ",
        .open = "[1, ",
        .pass_count = 198,
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "1",
        .close = "]",
        .head = "x = 1 + ",
        .open = "[1, ",
        .pass_count = 186,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = "]",
        .head = "def f():\n x = ",
        .open = "[1, ",
        .pass_count = 186,
        .tail = "\n",
        .version = .py315,
    },
};

const peg_pass_cases = [_]PassCase{
    .{
        .body = "1",
        .close = ")",
        .count = 200,
        .head = "x = ",
        .open = "(lambda a=1: ",
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = ")",
        .count = 200,
        .head = "x = ",
        .open = "(1 or ",
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "a",
        .close = ")",
        .count = 200,
        .head = "x = ",
        .open = "(1, *",
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "a",
        .close = ")",
        .count = 200,
        .head = "x = ",
        .open = "(1, *",
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = ")",
        .count = 200,
        .head = "def f():\n x = ",
        .open = "(yield from ",
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "1",
        .close = ")",
        .count = 200,
        .head = "def f():\n x = ",
        .open = "(yield from ",
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = ")",
        .count = 200,
        .head = "def f():\n x = ",
        .open = "(yield ",
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "1",
        .close = ", 1]",
        .count = 200,
        .head = "x = ",
        .open = "[",
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = "}",
        .count = 200,
        .head = "x = ",
        .open = "{1: ",
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = " or 1)",
        .count = 200,
        .head = "x = ",
        .open = "(",
        .tail = "\n",
        .version = .py314,
    },
    .{
        .body = "1",
        .close = " for a in b)",
        .count = 200,
        .head = "x = ",
        .open = "f(",
        .tail = "\n",
        .version = .py315,
    },
};

const pgen_boundary_cases = [_]BoundaryCase{
    .{
        .body = "a",
        .close = "]",
        .head = "x = ",
        .open = "[*",
        .pass_count = 139,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "a",
        .close = "]",
        .head = "x = ",
        .open = "[1, *",
        .pass_count = 139,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "a",
        .close = "}",
        .head = "x = ",
        .open = "{*",
        .pass_count = 139,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "d",
        .close = "}",
        .head = "x = ",
        .open = "{**",
        .pass_count = 152,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "d",
        .close = "}",
        .head = "x = ",
        .open = "{1: 1, **",
        .pass_count = 152,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = " for a in b}",
        .head = "x = ",
        .open = "{",
        .pass_count = 104,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = " for a in b}",
        .head = "x = ",
        .open = "{1: ",
        .pass_count = 104,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = ": 1 for a in b}",
        .head = "x = ",
        .open = "{",
        .pass_count = 104,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = "]",
        .head = "x = ",
        .open = "[a for a in b if ",
        .pass_count = 83,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "",
        .close = "",
        .head = "x = (a for a in b",
        .open = " if 1",
        .pass_count = 830,
        .tail = ")\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = " else 1)",
        .head = "x = ",
        .open = "(1 if ",
        .pass_count = 98,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = " if 1 else 1)",
        .head = "x = ",
        .open = "(",
        .pass_count = 98,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "x = ",
        .open = "(1 if 1 else ",
        .pass_count = 93,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "def f():\n x = ",
        .open = "(yield from ",
        .pass_count = 98,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "def f():\n x = ",
        .open = "(yield ",
        .pass_count = 93,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "x = ",
        .open = "(lambda a=1: ",
        .pass_count = 88,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = ": 1)",
        .head = "x = ",
        .open = "(lambda a=",
        .pass_count = 83,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = "",
        .head = "x = ",
        .open = "lambda a=1: ",
        .pass_count = 839,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = ": 1",
        .head = "x = ",
        .open = "lambda a=",
        .pass_count = 559,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = "**1)",
        .head = "x = ",
        .open = "(",
        .pass_count = 98,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "x = ",
        .open = "(1**",
        .pass_count = 88,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = ")}",
        .head = "x = ",
        .open = "{1: (1, ",
        .pass_count = 50,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = ")}",
        .head = "x = ",
        .open = "{(1, ",
        .pass_count = 50,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = ")]",
        .head = "x = ",
        .open = "[1, (",
        .pass_count = 49,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = " for a in b)",
        .head = "x = ",
        .open = "f(",
        .pass_count = 98,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = "]",
        .head = "x = ",
        .open = "a[::",
        .pass_count = 93,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = "]",
        .head = "x = ",
        .open = "a[:",
        .pass_count = 98,
        .tail = "\n",
        .version = .py38,
    },
};

const head_nested = nested: {
    var held: []const u8 = "";

    for (0..20) |level| {
        const indent: [level]u8 = @splat(' ');

        held = held ++ indent ++ "if a:\n";
    }

    const indent: [20]u8 = @splat(' ');

    break :nested held ++ indent ++ "x = ";
};

const context_boundary_cases = [_]BoundaryCase{
    .{
        .body = "a",
        .close = "",
        .head = "",
        .open = "-",
        .pass_count = 1679,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "a",
        .close = "",
        .head = "def g():\n    return ",
        .open = "-",
        .pass_count = 1674,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "a",
        .close = "",
        .head = "while ",
        .open = "not ",
        .pass_count = 1680,
        .tail = ":\n    pass\n",
        .version = .py38,
    },
    .{
        .body = "",
        .close = "",
        .head = "def g():\n    return a",
        .open = " ** 2",
        .pass_count = 837,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "f\"{((1))}\"",
        .close = ")",
        .head = "x = ",
        .open = "(",
        .pass_count = 98,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = ")",
        .head = "x = f\"{",
        .open = "(",
        .pass_count = 98,
        .tail = "}\"\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = "",
        .head = head_nested,
        .open = "-",
        .pass_count = 1599,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "1",
        .close = "",
        .head = "while a:\n while a:\n  while a:\n   while a:\n    while a:\n     x = ",
        .open = "-",
        .pass_count = 1659,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "a",
        .close = "]",
        .head = "while a:\n while a:\n  while a:\n   while a:\n    while a:\n     x = ",
        .open = "[",
        .pass_count = 97,
        .tail = "\n",
        .version = .py38,
    },
    .{
        .body = "",
        .close = "",
        .head = "x = [a",
        .open = " for a in b",
        .pass_count = 555,
        .tail = "]\n",
        .version = .py38,
    },
    .{
        .body = "",
        .close = "",
        .head = "def g():\n    return a",
        .open = " ** 2",
        .pass_count = 2980,
        .tail = "\n",
        .version = .py39,
    },
    .{
        .body = "1",
        .close = "",
        .head = head_nested,
        .open = "-",
        .pass_count = 5847,
        .tail = "\n",
        .version = .py39,
    },
    .{
        .body = "1",
        .close = "",
        .head = "while a:\n while a:\n  while a:\n   while a:\n    while a:\n     x = ",
        .open = "-",
        .pass_count = 5937,
        .tail = "\n",
        .version = .py39,
    },
    .{
        .body = "a",
        .close = "",
        .head = "",
        .open = "-",
        .pass_count = 5969,
        .tail = "\n",
        .version = .py312,
    },
    .{
        .body = "a",
        .close = "",
        .head = "def g():\n    return ",
        .open = "-",
        .pass_count = 5961,
        .tail = "\n",
        .version = .py312,
    },
    .{
        .body = "a",
        .close = "",
        .head = "while ",
        .open = "not ",
        .pass_count = 5970,
        .tail = ":\n    pass\n",
        .version = .py312,
    },
    .{
        .body = "",
        .close = "",
        .head = "def g():\n    return a",
        .open = " ** 2",
        .pass_count = 2980,
        .tail = "\n",
        .version = .py312,
    },
    .{
        .body = "1",
        .close = "",
        .head = head_nested,
        .open = "-",
        .pass_count = 5846,
        .tail = "\n",
        .version = .py312,
    },
    .{
        .body = "1",
        .close = "",
        .head = "while a:\n while a:\n  while a:\n   while a:\n    while a:\n     x = ",
        .open = "-",
        .pass_count = 5936,
        .tail = "\n",
        .version = .py312,
    },
    .{
        .body = "a",
        .close = "",
        .head = "",
        .open = "-",
        .pass_count = 5968,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "a",
        .close = "",
        .head = "def g():\n    return ",
        .open = "-",
        .pass_count = 5960,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "a",
        .close = "",
        .head = "while ",
        .open = "not ",
        .pass_count = 5969,
        .tail = ":\n    pass\n",
        .version = .py315,
    },
    .{
        .body = "",
        .close = "",
        .head = "def g():\n    return a",
        .open = " ** 2",
        .pass_count = 2979,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = "",
        .head = head_nested,
        .open = "-",
        .pass_count = 5845,
        .tail = "\n",
        .version = .py315,
    },
    .{
        .body = "1",
        .close = "",
        .head = "while a:\n while a:\n  while a:\n   while a:\n    while a:\n     x = ",
        .open = "-",
        .pass_count = 5935,
        .tail = "\n",
        .version = .py315,
    },
};

pub fn deepest(
    tokens: []const Token,
    raw: []const Kind,
    tree: *const Tree,
    version: PythonVersion,
) ?u32 {
    assert(tokens.len == raw.len);
    assert(tree.count() <= std.math.maxInt(u32));

    if (tree.count() == 0) return null;

    const cost = Cost.of(version);
    const brackets = brackets_of(tokens, raw);
    const nodes = deepest_node(tree);
    const levels_bracket = @as(u64, brackets.depth) * cost.bracket;
    const levels_clause = @as(u64, brackets.clauses) * cost.clause;
    const levels_node = @as(u64, nodes.depth) * cost.node;
    if (levels_bracket + levels_clause + levels_node < cost.limit) return null;
    if (levels_bracket >= levels_node) return brackets.offset;

    const token = @min(tree.at(nodes.index).token_start, tokens.len - 1);

    return tokens[token].offset;
}

pub fn exceeds_compile_recursion(tree: *const Tree, version: PythonVersion) bool {
    assert(tree.count() <= std.math.maxInt(u32));
    assert(version.at_least(.py38));

    if (version.at_least(.py314)) return false;
    if (tree.count() == 0) return false;

    const depth_allowed: u32 = switch (version) {
        .py38, .py39, .py310 => 2991,
        .py311 => 2994,
        .py312 => 9998,
        .py313 => 9997,
        .py314, .py315 => unreachable,
    };

    if (compile_depth_unfolded(tree, version) <= depth_allowed) return false;
    if (version.at_least(.py310)) return true;

    return compile_depth_folded(tree, version) > depth_allowed;
}

fn brackets_of(tokens: []const Token, raw: []const Kind) Brackets {
    assert(tokens.len == raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    var clauses: u32 = 0;
    var depth: u32 = 0;
    var held: Brackets = .{ .clauses = 0, .depth = 0, .offset = 0 };

    for (raw, tokens) |kind, token| {
        switch (kind) {
            .brace_open, .bracket_open, .paren_open => {
                depth += 1;

                if (depth > held.depth) {
                    held.depth = depth;
                    held.offset = token.offset;
                }
            },
            .brace_close, .bracket_close, .paren_close => depth -|= 1,
            .for_keyword, .if_keyword => if (depth > 0) {
                clauses += 1;
                held.clauses = @max(held.clauses, clauses);
            },
            .newline => clauses = 0,
            else => {},
        }
    }

    assert(held.depth <= raw.len);

    return held;
}

fn compile_depth_unfolded(tree: *const Tree, version: PythonVersion) u32 {
    assert(tree.count() > 0);
    assert(!version.at_least(.py314));

    var steps = walk(Tree, tree);
    var depth: u32 = 0;
    var depth_max: u32 = 0;

    for (0..steps.step_max) |_| {
        const step = steps.next() orelse break;

        switch (step) {
            .enter => |node| {
                depth += compile_weight(tree, node, version);
                depth_max = @max(depth_max, depth);
            },
            .leave => |node| depth -= compile_weight(tree, node, version),
        }
    }

    assert(depth == 0);
    assert(depth_max <= tree.count());

    return depth_max;
}

fn compile_weight(tree: *const Tree, node: u32, version: PythonVersion) u32 {
    assert(node < tree.count());
    assert(!version.at_least(.py314));

    return switch (tree.kind_at(node)) {
        .slice => @intFromBool(version.at_least(.py39)),
        .alias,
        .arg,
        .arguments,
        .block,
        .comprehension,
        .else_clause,
        .error_node,
        .except_handler,
        .finally_clause,
        .keyword,
        .match_case,
        .module,
        .parenthesized,
        .type_params,
        .with_item,
        => 0,
        else => 1,
    };
}

fn compile_depth_folded(tree: *const Tree, version: PythonVersion) u32 {
    assert(tree.count() > 0);
    assert(version == .py38 or version == .py39);

    var non_const: [const_bits_words]u64 = @splat(0);
    var steps = walk(Tree, tree);
    var tree_depth: u32 = 0;
    var depth: u32 = 0;
    var depth_max: u32 = 0;

    for (0..steps.step_max) |_| {
        const step = steps.next() orelse break;

        switch (step) {
            .enter => |node| {
                tree_depth += 1;

                bit_clear(&non_const, @min(tree_depth, const_bits_words * 64 - 1));
                depth += compile_weight(tree, node, version);
            },
            .leave => |node| {
                const bit_index = @min(tree_depth, const_bits_words * 64 - 1);
                const child_non_const = bit_get(&non_const, bit_index);
                const kind = tree.kind_at(node);
                const is_const = kind == .constant or (is_foldable(kind) and !child_non_const);
                const is_visited = !is_const or !is_operand(tree, node);

                if (!is_const) {
                    if (tree_depth > 1) bit_set(&non_const, @min(tree_depth - 1, bit_index));
                }

                if (is_visited) depth_max = @max(depth_max, depth);

                depth -= compile_weight(tree, node, version);
                tree_depth -= 1;
            },
        }
    }

    assert(depth == 0);
    assert(tree_depth == 0);

    return depth_max;
}

fn deepest_node(tree: *const Tree) Deepest {
    assert(tree.count() > 0);

    var steps = walk(Tree, tree);
    var depth: u32 = 0;
    var held: Deepest = .{ .depth = 0, .index = 0 };

    for (0..steps.step_max) |_| {
        const step = steps.next() orelse break;

        switch (step) {
            .enter => |node| {
                depth += @intFromBool(!is_looped(tree, node));

                if (depth > held.depth) held = .{ .depth = depth, .index = node };
            },
            .leave => |node| depth -= @intFromBool(!is_looped(tree, node)),
        }
    }

    assert(depth == 0);
    assert(held.index < tree.count());

    return held;
}

fn is_foldable(kind: Kind) bool {
    assert(kind.is_node());

    return kind == .bin_op or kind == .unary_op;
}

fn is_looped(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node).is_node());

    const parent = tree.parent_of(node) orelse return false;

    switch (tree.kind_at(parent)) {
        .attribute, .bin_op, .call, .subscript => {},
        else => return false,
    }

    return tree.child_first_of(parent) == node;
}

fn is_operand(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node).is_node());

    const parent = tree.parent_of(node) orelse return false;

    return is_foldable(tree.kind_at(parent));
}

fn bit_clear(bits: *[const_bits_words]u64, index: u32) void {
    assert(index < const_bits_words * 64);

    bits[index / 64] &= ~(@as(u64, 1) << @intCast(index % 64));
}

fn bit_set(bits: *[const_bits_words]u64, index: u32) void {
    assert(index < const_bits_words * 64);

    bits[index / 64] |= @as(u64, 1) << @intCast(index % 64);
}

fn bit_get(bits: *const [const_bits_words]u64, index: u32) bool {
    assert(index < const_bits_words * 64);

    return (bits[index / 64] & (@as(u64, 1) << @intCast(index % 64))) != 0;
}

fn build_nested(
    source: *std.ArrayList(u8),
    gpa: std.mem.Allocator,
    shape: *const NestedShape,
    count: u32,
) !void {
    assert(count > 0);
    assert(shape.open.len > 0);

    source.clearRetainingCapacity();
    try source.appendSlice(gpa, shape.head);

    for (0..count) |_| try source.appendSlice(gpa, shape.open);

    try source.appendSlice(gpa, shape.body);

    for (0..count) |_| try source.appendSlice(gpa, shape.close);

    try source.appendSlice(gpa, shape.tail);
}

fn expect_boundary(
    harness: *TestHarness,
    gpa: std.mem.Allocator,
    case: *const BoundaryCase,
) !void {
    assert(case.pass_count > 0);
    assert(case.open.len > 0);

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    const shape: NestedShape = .{
        .body = case.body,
        .close = case.close,
        .head = case.head,
        .open = case.open,
        .tail = case.tail,
    };

    try build_nested(&source, gpa, &shape, case.pass_count);

    try harness.parse_for(source.items, case.version);
    try std.testing.expectEqual(0, harness.tree.diagnostic_slice().len);

    try build_nested(&source, gpa, &shape, case.pass_count + 1);

    try harness.parse_for(source.items, case.version);
    try std.testing.expectEqual(1, harness.tree.diagnostic_slice().len);
    try std.testing.expectEqual(.depth_exceeded, harness.tree.diagnostic_slice()[0].kind);
}

fn expect_passes(
    harness: *TestHarness,
    gpa: std.mem.Allocator,
    case: *const PassCase,
) !void {
    assert(case.count > 0);
    assert(case.open.len > 0);

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    const shape: NestedShape = .{
        .body = case.body,
        .close = case.close,
        .head = case.head,
        .open = case.open,
        .tail = case.tail,
    };

    try build_nested(&source, gpa, &shape, case.count);

    try harness.parse_for(source.items, case.version);
    try std.testing.expectEqual(0, harness.tree.diagnostic_slice().len);
}

test "python 3.9 to 3.15 peg stack model matches cpython item position and lambda boundaries" {
    const gpa = std.testing.allocator;
    const harness = try TestHarness.create(gpa);
    defer harness.destroy(gpa);

    for (&peg_boundary_cases) |*case| try expect_boundary(harness, gpa, case);
    for (&peg_pass_cases) |*case| try expect_passes(harness, gpa, case);
}

test "python 3.8 pgen stack model matches cpython for starred, comps, conditionals, and lambdas" {
    const gpa = std.testing.allocator;
    const harness = try TestHarness.create(gpa);
    defer harness.destroy(gpa);

    for (&pgen_boundary_cases) |*case| try expect_boundary(harness, gpa, case);
}

test "the parser stack is counted from the statement and the blocks around it" {
    const gpa = std.testing.allocator;
    const harness = try TestHarness.create(gpa);
    defer harness.destroy(gpa);

    for (&context_boundary_cases) |*case| try expect_boundary(harness, gpa, case);
}

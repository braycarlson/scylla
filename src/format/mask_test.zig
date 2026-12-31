const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const EventsType = @import("../syntax.zig").tree.EventsType;
const Language = @import("../syntax.zig").language.Language;
const Tokens = @import("../syntax.zig").Tokens;
const TreeType = @import("../syntax.zig").tree.TreeType;
const brace = @import("brace.zig");
const grammars = @import("../syntax.zig").grammars;
const lex_into = @import("../syntax.zig").raw.lex_into;
const mask = @import("mask.zig");
const tag = @import("tag.zig");

test "settled gaps move every token and keep its text" {
    const cases = [_]struct {
        gaps: []const mask.Gap,
        source: []const u8,
        wanted: []const u8,
    }{
        .{
            .gaps = &.{.{ .opens = false, .position = 1 }},
            .source = "a \t b;",
            .wanted = "ab;",
        },
        .{
            .gaps = &.{.{ .opens = true, .position = 1 }},
            .source = "a=b;",
            .wanted = "a =b;",
        },
        .{
            .gaps = &.{
                .{ .opens = true, .position = 1 },
                .{ .opens = true, .position = 2 },
                .{ .opens = false, .position = 3 },
            },
            .source = " a=b  ; c",
            .wanted = " a = b; c",
        },
        .{
            .gaps = &.{
                .{ .opens = false, .position = 1 },
                .{ .opens = true, .position = 2 },
            },
            .source = "/* c */  a=\n  b // d\n",
            .wanted = "/* c */a =\n  b // d\n",
        },
    };
    const gpa = std.testing.allocator;

    for (cases) |case| {
        errdefer std.debug.print("{s}\n", .{case.source});

        var stream = try mask.Terminators.init(gpa, .{
            .element_count_max = 64,
            .scratch_bytes_max = 64,
        });

        defer stream.deinit(gpa);

        try stream.source.push(case.source);

        var offset: u32 = 0;

        while (offset < case.source.len) {
            const length = token_length(case.source[offset..]);
            const blank = std.mem.findScalar(u8, " \t\n", case.source[offset]) != null;

            if (!blank) {
                stream.tokens.push(.{ .kind = .identifier, .length = length, .offset = offset });
                stream.roles.push(0);
            }

            offset += length;
        }

        var texts: [16][]const u8 = undefined;

        for (stream.tokens_slice(), 0..) |token, index| texts[index] = token.text(case.source);

        try stream.gaps_settled(case.gaps);
        try std.testing.expectEqualStrings(case.wanted, stream.source_slice());

        for (stream.tokens_slice(), 0..) |token, index| {
            try std.testing.expectEqualStrings(texts[index], token.text(stream.source_slice()));
        }
    }
}

test "settled gaps report a source that outgrows its buffer" {
    const gpa = std.testing.allocator;

    var stream = try mask.Terminators.init(gpa, .{
        .element_count_max = 4,
        .scratch_bytes_max = 3,
    });

    defer stream.deinit(gpa);

    try stream.source.push("a=b");

    for (0..3) |offset| {
        stream.tokens.push(.{ .kind = .identifier, .length = 1, .offset = @intCast(offset) });
        stream.roles.push(0);
    }

    const gaps = [_]mask.Gap{.{ .opens = true, .position = 1 }};

    try std.testing.expectError(error.Overflow, stream.gaps_settled(&gaps));
}

fn token_length(text: []const u8) u32 {
    assert(text.len > 0);
    assert(text.len <= 64);

    if (std.mem.startsWith(u8, text, "/*")) {
        const length: u32 = @intCast(std.mem.find(u8, text, "*/").? + 2);

        assert(length <= text.len);

        return length;
    }

    if (std.mem.startsWith(u8, text, "//")) {
        const length: u32 = @intCast(std.mem.findScalar(u8, text, '\n').?);

        assert(length < text.len);

        return length;
    }

    return 1;
}

test "terminated drops plain parens, owes semicolons and rebalances a chain" {
    const Parsed = ParsedType(grammars.javascript);
    const Pinned = PinnedType(grammars.javascript.Kind);
    const gpa = std.testing.allocator;
    const source = "let a = (b)\nconst m = d && (a && b && c)\n";
    const parsed = try gpa.create(Parsed);
    defer gpa.destroy(parsed);

    try parsed.init(gpa, .javascript, source);
    defer parsed.deinit(gpa);

    var stream = try mask.Terminators.init(gpa, .{
        .element_count_max = 256,
        .scratch_bytes_max = 1024,
    });

    defer stream.deinit(gpa);

    const tokens = parsed.tokens.slice();

    try mask.terminated(
        grammars.javascript.Kind,
        &parsed.tree,
        source,
        tokens,
        &Pinned.rules,
        &stream,
    );

    const kinds = [_]u8{ 4, 3, 7, 3, 7, 4, 3, 7, 3, 7, 7, 3, 7, 3, 7, 7, 3, 7 };

    try std.testing.expectEqualStrings(
        "let a = b;\nconst m = d && (a && b) && c;\n",
        stream.source_slice(),
    );

    try std.testing.expectEqual(kinds.len, stream.tokens_slice().len);
    try std.testing.expectEqual(kinds.len, stream.roles_slice().len);
    try std.testing.expectEqual(kinds.len, stream.labels_slice().len);
    try std.testing.expectEqual(0, stream.lists_slice().len);
    try std.testing.expectEqual(0, stream.added_slice().len);
    try std.testing.expectEqualStrings(";", stream.tokens_slice()[4].text(stream.source_slice()));
    try std.testing.expectEqualStrings("(", stream.tokens_slice()[10].text(stream.source_slice()));
    try std.testing.expectEqualStrings(")", stream.tokens_slice()[14].text(stream.source_slice()));
    try std.testing.expectEqualStrings(";", stream.tokens_slice()[17].text(stream.source_slice()));

    for (stream.tokens_slice(), kinds) |token, kind| {
        try std.testing.expectEqual(kind, @backingInt(std.meta.activeTag(token.kind)));
    }

    for (stream.roles_slice()) |role| try std.testing.expectEqual(0, role);
    for (stream.labels_slice()) |label| try std.testing.expectEqual(0, label);
}

test "marked flags node starts, blocks and lambdas" {
    const Parsed = ParsedType(grammars.rust);
    const gpa = std.testing.allocator;
    const source = "fn main() {\n    let f = |a| { a + 1 };\n}\n";
    const parsed = try gpa.create(Parsed);
    defer gpa.destroy(parsed);

    try parsed.init(gpa, .rust, source);
    defer parsed.deinit(gpa);

    var roles = try ArrayType(u16).init(gpa, 64);
    defer roles.deinit(gpa);

    try mask.marked(grammars.rust.Kind, &parsed.tree, parsed.tokens.slice(), &roles);

    const expected = [_]u16{ 2, 2, 0, 0, 3, 2, 2, 0, 6, 2, 0, 3, 2, 0, 2, 0, 0, 0 };

    try std.testing.expectEqual(parsed.tokens.slice().len, roles.count());
    try std.testing.expectEqual(brace.role_start, roles.const_slice()[0]);
    try std.testing.expectEqual(brace.role_block | brace.role_start, roles.const_slice()[4]);
    try std.testing.expectEqual(brace.role_lambda | brace.role_start, roles.const_slice()[8]);
    try std.testing.expectEqual(brace.role_block | brace.role_start, roles.const_slice()[11]);
    try std.testing.expectEqualSlices(u16, &expected, roles.const_slice());
}

test "a stream reserved too small overflows instead of truncating" {
    const Parsed = ParsedType(grammars.javascript);
    const Pinned = PinnedType(grammars.javascript.Kind);
    const gpa = std.testing.allocator;
    const source = "let a = (b)\nconst m = d && (a && b && c)\n";
    const parsed = try gpa.create(Parsed);
    defer gpa.destroy(parsed);

    try parsed.init(gpa, .javascript, source);
    defer parsed.deinit(gpa);

    var stream = try mask.Terminators.init(gpa, .{
        .element_count_max = 4,
        .scratch_bytes_max = 1024,
    });

    defer stream.deinit(gpa);

    const tokens = parsed.tokens.slice();

    const outcome = mask.terminated(
        grammars.javascript.Kind,
        &parsed.tree,
        source,
        tokens,
        &Pinned.rules,
        &stream,
    );

    try std.testing.expectError(error.Overflow, outcome);

    var tight = try mask.Terminators.init(gpa, .{
        .element_count_max = 256,
        .scratch_bytes_max = 8,
    });

    defer tight.deinit(gpa);

    const scratch_outcome = mask.terminated(
        grammars.javascript.Kind,
        &parsed.tree,
        source,
        tokens,
        &Pinned.rules,
        &tight,
    );

    try std.testing.expectError(error.Overflow, scratch_outcome);
}

fn ParsedType(comptime Module: type) type {
    return struct {
        events: EventsType(Module.Kind),
        parser: Module.Parser,
        raw: ArrayType(Module.Kind),
        tokens: Tokens,
        tree: TreeType(Module.Kind),

        const Parsed = @This();
        const element_count_max: u32 = 1024;

        fn init(
            parsed: *Parsed,
            gpa: std.mem.Allocator,
            language: Language,
            source: []const u8,
        ) !void {
            assert(language.lexes());
            assert(source.len <= std.math.maxInt(u32));

            try parsed.events.init(gpa, element_count_max * 4);
            errdefer parsed.events.deinit(gpa);

            parsed.raw = try .init(gpa, element_count_max);
            errdefer parsed.raw.deinit(gpa);

            parsed.tokens = try .init(gpa, element_count_max);
            errdefer parsed.tokens.deinit(gpa);

            parsed.tree = try .init(gpa, .{
                .diagnostic_count_max = element_count_max,
                .node_count_max = element_count_max * 2,
            });

            errdefer parsed.tree.deinit(gpa);

            try lex_into(Module.Kind, .of(language), source, &parsed.tokens, &parsed.raw);

            const dialected = comptime @hasDecl(Module, "Dialect");

            const dialect = if (dialected) .{
                Module.Dialect.of_language(language).grammar(.module),
            } else .{};

            const tokens = parsed.tokens.slice();
            const raw = parsed.raw.const_slice();

            const arguments = .{
                &parsed.parser,
                source,
                tokens,
                raw,
                &parsed.events,
                &parsed.tree,
            } ++ dialect;

            const structure = @call(.auto, Module.Parser.build, arguments);

            assert(parsed.tokens.slice().len == parsed.raw.const_slice().len);

            try std.testing.expectEqual(.complete, structure);
        }

        fn deinit(parsed: *Parsed, gpa: std.mem.Allocator) void {
            assert(parsed.tokens.slice().len == parsed.raw.const_slice().len);
            assert(parsed.tree.nodes.count() > 0);

            parsed.tree.deinit(gpa);
            parsed.tokens.deinit(gpa);
            parsed.raw.deinit(gpa);
            parsed.events.deinit(gpa);
        }
    };
}

fn PinnedType(comptime Kind: type) type {
    return struct {
        const rules: mask.RulesType(Kind) = .{
            .angles = never_pair,
            .arrows = never,
            .assignments = never,
            .bodiless = never,
            .bodies = never,
            .braced = never,
            .branches = never,
            .calls = never,
            .cases = never,
            .casts = never,
            .chains = never_chain,
            .defaults = never,
            .denies = never_pair,
            .drops = drops,
            .holes = never_hole,
            .imports = never_pair,
            .indexes = never_index,
            .initializers = never_initializer,
            .invokes = never,
            .jsx = jsx,
            .jsx_wraps = never,
            .jumps = never_pair,
            .labels = never,
            .leads = never,
            .links = never,
            .lists = never,
            .members = never,
            .mixes = mixes,
            .names = never,
            .nests = nests,
            .opens = never,
            .operators = never,
            .owes = owes,
            .parameters = never,
            .parens = parens,
            .packs = never_packed,
            .passes = never,
            .patterns = never_pattern,
            .prefixes = never,
            .queries = never,
            .signs = signs,
            .soles = never,
            .statements = statements,
            .tests = tests,
            .unaries = never,
            .updates = never,
            .wraps = wraps,
        };

        fn named(kind: Kind, word: []const u8) bool {
            assert(word.len <= std.math.maxInt(u32));
            assert(kind.is_node());

            return std.ascii.findIgnoreCase(kind.name(), word) != null;
        }

        fn never(kind: Kind) bool {
            assert(kind.is_node());

            return false;
        }

        fn never_packed(kind: Kind) @import("blank_packed.zig").Packed {
            assert(kind.is_node());

            return .none;
        }

        fn never_pair(kind: Kind, _: Kind) bool {
            assert(kind.is_node());

            return false;
        }

        fn never_initializer(kind: Kind) mask.Initializer {
            assert(kind.is_node());

            return .none;
        }

        fn never_index(child: Kind, kind: Kind, parent: Kind) mask.Indexed {
            assert(child.is_node());
            assert(kind.is_node());
            assert(parent.is_node());

            return .none;
        }

        fn never_pattern(kind: Kind) mask.Patterned {
            assert(kind.is_node());

            return .none;
        }

        fn never_hole(kind: Kind) mask.Holed {
            assert(kind.is_node());

            return .plain;
        }

        fn never_chain(kind: Kind) mask.Chained {
            assert(kind.is_node());

            return .none;
        }

        fn drops(kind: Kind, _: Kind, _: ?Kind, heads: mask.Heads, _: bool) bool {
            assert(kind.is_node());

            return !heads.called;
        }

        fn jsx(kind: Kind) tag.Jsx {
            assert(kind.is_node());

            return .none;
        }

        fn mixes(kind: Kind) bool {
            assert(kind.is_node());

            return named(kind, "binary") or named(kind, "logical");
        }

        fn nests(left: []const u8, _: []const u8, _: bool) bool {
            assert(left.len > 0);

            return false;
        }

        fn owes(kind: Kind, _: Kind) bool {
            assert(kind.is_node());

            return named(kind, "statement") or named(kind, "declaration");
        }

        fn parens(kind: Kind) bool {
            assert(kind.is_node());

            return named(kind, "paren");
        }

        fn signs(kind: Kind, _: Kind, _: []const u8, _: []const u8, _: bool) ?bool {
            assert(kind.is_node());

            return null;
        }

        fn statements(kind: Kind) bool {
            assert(kind.is_node());

            return named(kind, "program") or named(kind, "block") or named(kind, "statement") or
                named(kind, "file") or named(kind, "source");
        }

        fn tests(kind: Kind, _: Kind) ?bool {
            assert(kind.is_node());

            return null;
        }

        fn wraps(kind: Kind, _: Kind, _: ?Kind, _: bool) bool {
            assert(kind.is_node());

            return false;
        }
    };
}

const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Dialect = @import("dialect.zig").Dialect;
const EventsType = @import("../tree.zig").EventsType;
const Front = @import("../front.zig").Front;
const Goal = @import("dialect.zig").Goal;
const Grammar = @import("dialect.zig").Grammar;
const Kind = @import("kind.zig").Kind;
const MalformedReason = @import("lex.zig").MalformedReason;
const Parser = @import("parse.zig").Parser;
const Random = @import("../../testing/random.zig");
const SourceType = @import("../language.zig").SourceType;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const corpus = @import("../../testing/corpus.zig");
const environment = @import("../../testing/environment.zig");
const floor = @import("../../testing/floor.zig");
const lex = @import("lex.zig").lex;
const oracle = @import("../../testing/oracle.zig");
const oracle_names = @import("../testing/names.zig");
const raw_of = @import("../raw.zig").raw_of;
const relex = @import("relex.zig");
const stripe = @import("../../testing/stripe.zig");
const tally = @import("../../testing/tally.zig");
const trivia = @import("../trivia.zig");
const Events = EventsType(Kind);
const Node = Tree.Node;
const Row = oracle.Row;
const Tree = TreeType(Kind);

const Machine = struct {
    events: Events,
    expected: std.ArrayList(Row),
    held: std.ArrayList(Row),
    parser: Parser,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    fn create(gpa: std.mem.Allocator) !*Machine {
        const machine = try gpa.create(Machine);
        errdefer gpa.destroy(machine);

        try machine.events.init(gpa, event_count_max);
        errdefer machine.events.deinit(gpa);

        machine.raw = try .init(gpa, raw_count_max);
        errdefer machine.raw.deinit(gpa);

        machine.tokens = try .init(gpa, token_count_max);
        errdefer machine.tokens.deinit(gpa);

        machine.tree = try .init(gpa, .{
            .diagnostic_count_max = diagnostic_count_max,
            .node_count_max = node_count_max,
        });
        machine.expected = .empty;
        machine.held = .empty;

        assert(machine.raw.capacity() == machine.tokens.items.capacity());
        assert(machine.tree.count() == 0);

        return machine;
    }

    fn destroy(machine: *Machine, gpa: std.mem.Allocator) void {
        assert(machine.raw.capacity() == raw_count_max);
        assert(machine.tokens.items.capacity() == token_count_max);

        machine.held.deinit(gpa);
        machine.expected.deinit(gpa);
        machine.tree.deinit(gpa);
        machine.tokens.deinit(gpa);
        machine.raw.deinit(gpa);
        machine.events.deinit(gpa);
        gpa.destroy(machine);
    }

    fn complete(machine: *Machine, source: []const u8) bool {
        assert(source.len <= std.math.maxInt(u32));

        machine.tokens.clear();

        lex(source, &machine.tokens, .javascript) catch |err| switch (err) {
            error.Truncated => return false,
        };

        assert(!machine.tokens.items.full() or machine.tokens.count() > 0);

        return true;
    }

    fn run(machine: *Machine, source: []const u8) bool {
        assert(source.len <= std.math.maxInt(u32));

        machine.tokens.clear();

        lex(source, &machine.tokens, .javascript) catch |err| switch (err) {
            error.Truncated => assert(machine.tokens.items.full()),
        };

        raw_of(Kind, machine.tokens.slice(), &machine.raw) catch |err| switch (err) {
            error.Truncated => return false,
        };

        assert(machine.raw.count() == machine.tokens.count());

        return true;
    }

    fn parse(machine: *Machine, source: []const u8) !Structure {
        assert(source.len <= std.math.maxInt(u32));

        return machine.parse_options(source, .{ .dialect = .javascript, .goal = null });
    }

    fn parse_file(
        machine: *Machine,
        options: *const struct { name: []const u8, source: []const u8 },
    ) !Structure {
        assert(options.name.len > 0);
        assert(options.source.len <= std.math.maxInt(u32));

        const flavor: SourceType.Flavor = if (SourceType.of_path(options.name)) |held|
            held.flavor
        else
            .plain;
        const goal: ?Goal = switch (flavor) {
            .module, .stub_module => .module,
            .commonjs, .stub_commonjs => .commonjs,
            else => null,
        };

        return machine.parse_options(options.source, .{ .dialect = .javascript, .goal = goal });
    }

    fn parse_options(
        machine: *Machine,
        source: []const u8,
        options: relex.BuildOptions,
    ) !Structure {
        assert(source.len <= std.math.maxInt(u32));
        assert(!options.ambient or options.dialect.typed());
        assert(machine.events.count() <= event_count_max);

        return relex.build_options(
            &machine.parser,
            source,
            .{ .raw = &machine.raw, .tokens = &machine.tokens },
            &machine.events,
            &machine.tree,
            options,
        ) catch .{ .truncated = .tokens };
    }

    fn parse_as(machine: *Machine, source: []const u8, grammar: Grammar) !Structure {
        assert(source.len <= std.math.maxInt(u32));

        machine.tokens.clear();

        lex(source, &machine.tokens, grammar.dialect) catch |err| switch (err) {
            error.Truncated => assert(machine.tokens.items.full()),
        };

        raw_of(Kind, machine.tokens.slice(), &machine.raw) catch |err| switch (err) {
            error.Truncated => return error.TestUnexpectedResult,
        };

        assert(machine.raw.count() == machine.tokens.count());
        assert(machine.events.count() <= event_count_max);

        if (machine.tokens.items.full()) {
            return machine.parser.build(
                source,
                machine.tokens.slice(),
                machine.raw.const_slice(),
                &machine.events,
                &machine.tree,
                grammar,
            );
        }

        return relex.build(
            &machine.parser,
            source,
            .{ .raw = &machine.raw, .tokens = &machine.tokens },
            &machine.events,
            &machine.tree,
            grammar,
        );
    }

    fn walk(machine: *Machine, gpa: std.mem.Allocator, length: u32) !void {
        const tokens = machine.tokens.slice();

        assert(tokens.len == machine.raw.count());
        if (tokens.len > 0) assert(tokens[tokens.len - 1].end() <= length);

        machine.held.clearRetainingCapacity();

        if (machine.tree.count() == 0) return;

        for (machine.tree.slice()) |node| {
            if (std.mem.findScalar(Kind, &skipped, node.kind) != null) continue;

            const span = node.span(Token, tokens);
            const name = oracle_names.name_of(Kind, node.kind);

            if (node.kind == .program) {
                try machine.held.append(gpa, .{
                    .name = name,
                    .offset = span.offset,
                    .end = length,
                });

                continue;
            }

            try machine.held.append(gpa, .{
                .name = name,
                .offset = span.offset,
                .end = span.end(),
            });
        }

        Row.sort_slice(machine.held.items);
    }

    fn census(machine: *const Machine) Census {
        var kinds: [statements.len]Kind = undefined;
        var found: Census = @splat(0);

        for (statements, &kinds) |name, *kind| {
            const held = oracle_names.kind_of(Kind, name);

            assert(held != null);

            kind.* = held.?;
        }

        for (machine.tree.slice()) |node| {
            const index = std.mem.findScalar(Kind, &kinds, node.kind) orelse continue;

            found[index] += 1;
        }

        assert(std.mem.findScalar(Kind, &kinds, .program) == null);

        return found;
    }

    fn walk_matches(
        machine: *Machine,
        gpa: std.mem.Allocator,
        source: []const u8,
        rows: []const Row,
    ) !bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(rows.len <= std.math.maxInt(u32));

        const length: u32 = @intCast(source.len);

        try machine.walk(gpa, length);
        try wanted(gpa, source, rows, &machine.expected);

        assert(machine.held.items.len <= machine.tree.count());
        assert(machine.expected.items.len <= rows.len);

        return rows_equal(&.{
            .held = machine.held.items,
            .expected = machine.expected.items,
        });
    }
};

const GoldenPath = struct {
    root: []const u8,
    name: []const u8,
};

const NamedSource = struct {
    source: []const u8,
    name: []const u8,
};

const RowComparison = struct {
    held: []const Row,
    expected: []const Row,
};

const VerdictPair = struct {
    sources: []const []const u8,
    valid: []const []const u8,
};

const Census = [statements.len]u32;

const Check = enum {
    census,
    classify,
    invariants,
    walk,
};

const CorpusShared = struct {
    carried: *const oracle.Residue,
    golden: ?[]const u8,
};

const CorpusTally = struct {
    abstained: u32,
    compared: u32,
    differing: u32,
};

const Differing = struct {
    count: u32,
    shown_end: usize,
    text: std.ArrayList(u8),

    fn noted(differing: *Differing) void {
        differing.count += 1;

        if (differing.count <= report_shown_max) differing.shown_end = differing.text.items.len;

        assert(differing.count > 0);
        assert(differing.shown_end <= differing.text.items.len);
    }
};

const Fixture = corpus.File;

const Outcome = enum {
    abstained,
    compared,
};

const Range = struct {
    offset: u32,
    end: u32,
};

const Walked = enum {
    abstained,
    differs,
    matches,
};

const alphabet = "abc_09 \t\n\r()[]{}:,.=+-*/%<>!&|^~@;'\"\\#?$`newclassfunctionrtu" ++
    "\x00\xff\xc3\xa9";

const diagnostic_count_max: u32 = 0x0000_0400;
const event_count_max: u32 = 0x000C_0000;
const every_category = [_][]const u8{ "jsx", "not-javascript", "shape" };
const extensions = [_][]const u8{ ".cjs", ".js", ".mjs" };
const file_count_max: u32 = 1 << 20;
const fixture_root = "tests/fixtures/javascript";
const golden_root = "tests/fixtures/golden-javascript";
const node_count_max: u32 = 0x0004_0000;
const none: u32 = std.math.maxInt(u32);
const not_javascript = [_][]const u8{ "jsx", "not-javascript" };
const raw_count_max: u32 = 0x0004_0000;
const report_lines_max: u32 = 24;
const report_shown_max: u32 = 3;
const residue_name = "residue-javascript.json";
const skipped = [_]Kind{.error_node};
const soup_bytes_max: u32 = 512;
const soup_round_count: u32 = 512;
const source_bytes_max: u32 = 1 << 24;
const suite = "syntax_javascript";
const token_count_max: u32 = 0x0004_0000;

const statements = [_][]const u8{
    "break_statement",
    "class_declaration",
    "continue_statement",
    "debugger_statement",
    "do_statement",
    "empty_statement",
    "export_statement",
    "expression_statement",
    "for_in_statement",
    "for_statement",
    "function_declaration",
    "generator_function_declaration",
    "if_statement",
    "import_statement",
    "labeled_statement",
    "lexical_declaration",
    "return_statement",
    "statement_block",
    "switch_statement",
    "throw_statement",
    "try_statement",
    "variable_declaration",
    "while_statement",
    "with_statement",
};

const unrepresented = [_][]const u8{
    "comment",
    "escape_sequence",
    "hash_bang_line",
    "html_character_reference",
    "html_comment",
    "regex_flags",
    "regex_pattern",
    "string_fragment",
};

fn corpus_fixtures(gpa: std.mem.Allocator) !corpus.Files {
    const root = corpus.named(.root) orelse return error.SkipZigTest;
    const found = try corpus.collect(gpa, root, source_bytes_max, corpus_selected);

    assert(root.len > 0);
    assert(found.slice().len <= file_count_max);

    return found;
}

fn corpus_selected(basename: []const u8) bool {
    assert(basename.len > 0);

    return is_javascript(basename);
}

fn fixtures(gpa: std.mem.Allocator) !corpus.Files {
    const found = try corpus.collect(gpa, fixture_root, source_bytes_max, corpus_selected);

    assert(found.slice().len <= file_count_max);
    if (found.slice().len > 1) assert(Fixture.less_than({}, found.slice()[0], found.slice()[1]));

    return found;
}

fn is_javascript(basename: []const u8) bool {
    assert(basename.len > 0);

    const extension = std.Io.Dir.path.extension(basename);

    assert(extensions.len == 3);

    for (extensions) |held| {
        if (std.mem.eql(u8, extension, held)) return true;
    }

    return false;
}

fn soup(random: *Random, buffer: *[soup_bytes_max]u8) []const u8 {
    const length = random.below(soup_bytes_max) + 1;

    assert(length > 0);
    assert(length <= buffer.len);

    for (buffer[0..length]) |*byte| byte.* = alphabet[random.below(alphabet.len)];

    return buffer[0..length];
}

fn gaps_are_blank(named: *const NamedSource, tokens: []const Token) !void {
    assert(named.source.len <= std.math.maxInt(u32));
    assert(tokens.len < std.math.maxInt(u32));

    const length: u32 = @intCast(named.source.len);
    var gaps = trivia.gaps(Token, length, tokens);
    var end_previous: u32 = 0;
    var gap_count: u32 = 0;

    assert(named.name.len > 0);

    while (gaps.next()) |gap| : (gap_count += 1) {
        assert(gap_count <= tokens.len);

        try require(
            trivia.gap_is_blank(named.source, gap.span),
            "{s} carries a non-blank gap at {d} of {d} bytes",
            .{ named.name, gap.span.offset, gap.span.length },
        );

        try require(
            gap.span.offset >= end_previous,
            "{s} runs its gaps backwards",
            .{named.name},
        );

        try require(gap.token == gap_count, "{s} numbers its gaps out of order", .{named.name});

        end_previous = gap.span.end();
    }

    try require(
        gap_count == tokens.len + 1,
        "{s} owes one gap per token plus a trailing one",
        .{named.name},
    );

    try require(end_previous == length, "{s} leaves bytes past its last gap", .{named.name});
}

fn invariants_hold(machine: *const Machine, name: []const u8) !void {
    const nodes = machine.tree.slice();
    const node_count = machine.tree.count();
    const token_count = machine.tokens.count();

    assert(nodes.len == node_count);
    assert(name.len > 0);

    for (nodes, 0..) |node, position| {
        const index: u32 = @intCast(position);
        const parent_held = node.parent == none or node.parent < index;
        const child_held = node.child_first == none or node.child_first > index;
        const sibling_held = node.sibling_next == none or node.sibling_next < node_count;

        try require(node.token_start <= node.token_end, "{s}: node {d}", .{ name, index });

        try require(
            node.token_end <= token_count,
            "{s}: node {d} runs past the tokens",
            .{ name, index },
        );

        try require(parent_held, "{s}: node {d} names a parent out of preorder", .{ name, index });
        try require(child_held, "{s}: node {d} names a child out of preorder", .{ name, index });

        try require(
            sibling_held,
            "{s}: node {d} names a sibling out of bounds",
            .{ name, index },
        );

        try children_hold(nodes, index, name);
    }
}

fn children_hold(nodes: []const Node, index: u32, name: []const u8) !void {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(index < nodes.len);
    assert(name.len > 0);

    const node = nodes[index];
    const node_count: u32 = @intCast(nodes.len);
    var child = node.child_first;
    var end_previous = node.token_start;

    assert(index < node_count);
    assert(node.token_start <= node.token_end);

    for (0..node_count) |_| {
        if (child == none) break;

        try require(child < node_count, "{s}: node {d} names no node", .{ name, child });

        const held = nodes[child];

        try require(held.parent == index, "{s}: node {d} disowns its parent", .{ name, child });

        try require(
            held.token_start >= end_previous,
            "{s}: node {d} overlaps its sibling",
            .{ name, child },
        );

        try require(
            held.token_end <= node.token_end,
            "{s}: node {d} runs past its parent",
            .{ name, child },
        );

        end_previous = held.token_end;
        child = held.sibling_next;
    }

    try require(child == none, "{s}: node {d} loops over its children", .{ name, index });
}

fn CorpusWorkerType(comptime check: Check) type {
    return struct {
        gpa: std.mem.Allocator,
        machine: *Machine,
        shared: *const CorpusShared,

        const CorpusWorker = @This();
        pub const Item = Fixture;
        pub const Shared = CorpusShared;
        pub const Tally = CorpusTally;
        pub const weight = Fixture.weight;

        pub fn init(worker: *CorpusWorker, gpa: std.mem.Allocator, shared: *const Shared) !void {
            assert(shared.carried.fixtures.items.len <= file_count_max);
            assert((shared.golden == null) == (check == .classify or check == .invariants));

            worker.* = .{ .gpa = gpa, .machine = try Machine.create(gpa), .shared = shared };

            assert(worker.machine.tree.count() == 0);
        }

        pub fn deinit(worker: *CorpusWorker, gpa: std.mem.Allocator) void {
            assert(worker.gpa.vtable == gpa.vtable);
            assert(worker.shared.carried.fixtures.items.len <= file_count_max);

            worker.machine.destroy(gpa);
            worker.* = undefined;
        }

        pub fn visit(worker: *CorpusWorker, fixture: *const Fixture, counted: *Tally) !void {
            const machine = worker.machine;

            assert(fixture.name.len > 0);
            assert(counted.differing <= counted.compared);

            if (worker.shared.carried.contains(fixture.name)) return;
            if (!machine.complete(fixture.source)) return;

            switch (check) {
                .census => {
                    const root = worker.shared.golden.?;

                    switch (try census_against_corpus(worker.gpa, machine, root, fixture)) {
                        .abstained => counted.abstained += 1,
                        .compared => counted.compared += 1,
                    }
                },
                .classify => {
                    try require(machine.run(fixture.source), "{s} overran", .{fixture.name});

                    for (machine.raw.const_slice(), 0..) |kind, position| {
                        try require(
                            kind != .error_token,
                            "{s} classifies token {d} to an ErrorToken",
                            .{ fixture.name, position },
                        );
                    }

                    try gaps_are_blank(
                        &.{ .source = fixture.source, .name = fixture.name },
                        machine.tokens.slice(),
                    );
                    try tally.agree(&.{
                        .name = fixture.name,
                        .suite = suite,
                        .test_name = "classify",
                    });
                    counted.compared += 1;
                },
                .invariants => {
                    _ = try machine.parse_file(&.{
                        .name = fixture.name,
                        .source = fixture.source,
                    });

                    try invariants_hold(machine, fixture.name);
                    try tally.agree(&.{
                        .name = fixture.name,
                        .suite = suite,
                        .test_name = "invariants",
                    });
                },
                .walk => try worker.visit_walk(fixture, counted),
            }
        }

        fn visit_walk(worker: *CorpusWorker, fixture: *const Fixture, counted: *Tally) !void {
            assert(fixture.name.len > 0);
            assert(counted.differing <= counted.compared);

            const root = worker.shared.golden.?;
            const no_differing: ?*Differing = null;

            switch (try walk_against_corpus(
                worker.gpa,
                worker.machine,
                root,
                fixture,
                no_differing,
            )) {
                .abstained => counted.abstained += 1,
                .differs => {
                    counted.compared += 1;
                    counted.differing += 1;
                },
                .matches => {
                    try tally.agree(&.{
                        .name = fixture.name,
                        .suite = suite,
                        .test_name = "walk",
                    });
                    counted.compared += 1;
                },
            }
        }
    };
}

fn corpus_checked(
    comptime check: Check,
    gpa: std.mem.Allocator,
    carried: *const oracle.Residue,
    golden: ?[]const u8,
    found: []const Fixture,
) !CorpusTally {
    if (golden) |held| assert(held.len <= std.math.maxInt(u32));

    const shared: CorpusShared = .{ .carried = carried, .golden = golden };
    var counted: CorpusTally = .{ .abstained = 0, .compared = 0, .differing = 0 };

    assert(found.len > 0);
    assert(found.len <= file_count_max);

    try stripe.run(CorpusWorkerType(check), gpa, &shared, found, &counted);

    assert(counted.differing <= counted.compared);
    assert(counted.abstained + counted.compared <= found.len);

    return counted;
}

fn walk_reported(
    gpa: std.mem.Allocator,
    carried: *const oracle.Residue,
    root: []const u8,
    found: []const Fixture,
    counted: *const CorpusTally,
) !void {
    assert(root.len > 0);
    assert(counted.differing <= counted.compared);
    assert(found.len <= std.math.maxInt(u32));

    if (counted.differing == 0) return;

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var differing: Differing = .{ .count = 0, .shown_end = 0, .text = .empty };
    defer differing.text.deinit(gpa);

    for (found) |*fixture| {
        if (carried.contains(fixture.name)) continue;
        if (!machine.complete(fixture.source)) continue;

        _ = try walk_against_corpus(gpa, machine, root, fixture, &differing);
    }

    assert(differing.count == counted.differing);

    try differing_fail(&differing, counted.compared);
}

fn classify_fails(machine: *Machine, source: []const u8) bool {
    assert(source.len <= std.math.maxInt(u32));

    if (!machine.run(source)) return true;
    if (std.mem.findScalar(Kind, machine.raw.const_slice(), .error_token) != null) return true;

    const length: u32 = @intCast(source.len);
    const tokens = machine.tokens.slice();
    var gaps = trivia.gaps(Token, length, tokens);
    var end_previous: u32 = 0;
    var gap_count: u32 = 0;

    assert(tokens.len == machine.raw.count());

    while (gaps.next()) |gap| : (gap_count += 1) {
        assert(gap_count <= tokens.len);

        if (!trivia.gap_is_blank(source, gap.span)) return true;
        if (gap.span.offset < end_previous) return true;
        if (gap.token != gap_count) return true;

        end_previous = gap.span.end();
    }

    return gap_count != tokens.len + 1 or end_previous != length;
}

fn diverges(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
) !bool {
    assert(root.len > 0);
    assert(fixture.name.len > 0);

    if (classify_fails(machine, fixture.source)) return true;

    var golden: oracle.Golden = undefined;
    if (!try oracle.golden(gpa, &.{ .name = fixture.name, .root = root }, &golden)) return false;
    defer golden.deinit(gpa);

    if (golden.broken) return false;

    _ = try machine.parse_file(&.{ .name = fixture.name, .source = fixture.source });

    const matches = try machine.walk_matches(gpa, fixture.source, golden.ast.items);
    return !matches;
}

fn census_against_corpus(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
) !Outcome {
    assert(root.len <= std.math.maxInt(u32));

    var golden: oracle.Golden = undefined;
    if (!try oracle.golden(
        gpa,
        &.{
            .name = fixture.name,
            .root = root,
        },
        &golden,
    )) return .abstained;

    defer golden.deinit(gpa);

    assert(root.len > 0);

    assert(fixture.name.len > 0);

    if (golden.broken) return .abstained;

    _ = try machine.parse_file(&.{ .name = fixture.name, .source = fixture.source });

    try census_matches(machine, golden.ast.items, fixture.name);
    try tally.agree(&.{ .name = fixture.name, .suite = suite, .test_name = "census" });

    return .compared;
}

fn walk_against_corpus(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
    differing: ?*Differing,
) !Walked {
    if (differing) |held| assert(held.text.items.len <= held.text.capacity);
    assert(root.len <= std.math.maxInt(u32));

    var golden: oracle.Golden = undefined;
    if (!try oracle.golden(
        gpa,
        &.{
            .name = fixture.name,
            .root = root,
        },
        &golden,
    )) return .abstained;

    defer golden.deinit(gpa);

    assert(root.len > 0);

    assert(fixture.name.len > 0);

    if (golden.broken) return .abstained;

    _ = try machine.parse_file(&.{ .name = fixture.name, .source = fixture.source });

    if (try machine.walk_matches(gpa, fixture.source, golden.ast.items)) return .matches;

    if (differing) |held| {
        try report(gpa, &held.text, fixture.name, &.{
            .held = machine.held.items,
            .expected = machine.expected.items,
        });
        held.noted();
    }

    return .differs;
}

fn census_matches(machine: *const Machine, rows: []const Row, name: []const u8) !void {
    assert(rows.len <= std.math.maxInt(u32));

    const held = machine.census();
    const expected = census_of(rows);

    assert(name.len > 0);
    assert(held.len == expected.len);

    try require(
        std.meta.eql(held, expected),
        "{s} counts its statements differently: {any} against {any}",
        .{ name, held, expected },
    );
}

fn differing_fail(differing: *const Differing, compared: u32) !void {
    assert(differing.count <= compared);
    assert(differing.shown_end <= differing.text.items.len);

    if (differing.count == 0) return;

    var path_bytes: [environment.value_bytes_max]u8 = undefined;

    if (environment.get("SCYLLA_REPORT", &path_bytes)) |path| {
        try std.Io.Dir.cwd().writeFile(std.testing.io, .{
            .sub_path = path,
            .data = differing.text.items,
        });
    }

    std.debug.print("{d} of {d} corpus files differ\n{s}", .{
        differing.count,
        compared,
        differing.text.items[0..differing.shown_end],
    });

    return error.TestUnexpectedResult;
}

fn golden_held(
    gpa: std.mem.Allocator,
    location: *const GoldenPath,
    golden: *oracle.Golden,
) !void {
    assert(location.root.len > 0);
    assert(location.name.len > 0);

    const found = try oracle.golden(
        gpa,
        &.{
            .name = location.name,
            .root = location.root,
        },
        golden,
    );

    try require(found, "{s} has no golden", .{location.name});
}

fn wanted(
    gpa: std.mem.Allocator,
    source: []const u8,
    rows: []const Row,
    found: *std.ArrayList(Row),
) !void {
    assert(source.len <= std.math.maxInt(u32));
    assert(rows.len <= std.math.maxInt(u32));

    const length: u32 = @intCast(source.len);
    var comments: std.ArrayList(Range) = .empty;
    defer comments.deinit(gpa);

    try comments_of(gpa, rows, &comments);
    found.clearRetainingCapacity();

    for (rows) |row| {
        if (names_contain(&unrepresented, row.name)) continue;

        if (std.mem.eql(u8, row.name, "program")) {
            try found.append(gpa, .{ .name = row.name, .offset = row.offset, .end = length });

            continue;
        }

        const range: Range = .{ .offset = row.offset, .end = row.end };

        try found.append(gpa, .{
            .name = row.name,
            .offset = row.offset,
            .end = trimmed(source, comments.items, range),
        });
    }

    Row.sort_slice(found.items);

    assert(found.items.len <= rows.len);
    assert(found.capacity >= found.items.len);
}

fn comments_of(gpa: std.mem.Allocator, rows: []const Row, comments: *std.ArrayList(Range)) !void {
    assert(comments.items.len == 0);
    assert(rows.len <= std.math.maxInt(u32));

    for (rows) |row| {
        if (!is_comment(row.name)) continue;

        try comments.append(gpa, .{ .offset = row.offset, .end = row.end });
    }

    assert(comments.items.len <= rows.len);
}

fn trimmed(source: []const u8, comments: []const Range, range: Range) u32 {
    assert(range.offset < none);
    assert(range.end <= source.len);

    var held = range.end;
    var cut = false;

    assert(comments.len <= std.math.maxInt(u32));

    for (0..comments.len + 1) |_| {
        const back = blank_trimmed(source, .{ .offset = range.offset, .end = held });
        const comment = comment_ending(comments, .{ .offset = range.offset, .end = back }) orelse {
            break;
        };

        cut = true;
        held = comment.offset;
    }

    if (!cut) return held;

    held = blank_trimmed(source, .{ .offset = range.offset, .end = held });

    assert(held <= range.end);

    return held;
}

fn blank_trimmed(source: []const u8, range: Range) u32 {
    assert(range.offset < none);
    assert(range.end <= source.len);

    var held = range.end;

    for (0..range.end -| range.offset) |_| {
        if (held <= range.offset) break;
        if (!std.ascii.isWhitespace(source[held - 1])) break;

        held -= 1;
    }

    assert(held <= range.end);

    return held;
}

fn comment_ending(comments: []const Range, range: Range) ?Range {
    assert(comments.len <= std.math.maxInt(u32));
    assert(range.offset < none);

    for (comments) |comment| {
        if (comment.end != range.end) continue;
        if (comment.offset <= range.offset) continue;
        return comment;
    }

    return null;
}

fn is_comment(name: []const u8) bool {
    assert(name.len > 0);
    assert(name.len < std.math.maxInt(u32));

    return std.mem.eql(u8, name, "comment");
}

fn census_of(rows: []const Row) Census {
    assert(rows.len <= std.math.maxInt(u32));

    var found: Census = @splat(0);
    var counted: u32 = 0;

    for (rows) |row| {
        const index = statement_index(row.name) orelse continue;

        found[index] += 1;
        counted += 1;
    }

    assert(counted <= rows.len);
    assert(std.mem.findScalar(u32, &found, counted + 1) == null);

    return found;
}

fn statement_index(name: []const u8) ?usize {
    assert(statements.len > 0);
    assert(statements[0].len > 0);
    assert(name.len > 0);

    for (statements, 0..) |statement, index| {
        if (std.mem.eql(u8, statement, name)) return index;
    }

    return null;
}

fn rows_equal(comparison: *const RowComparison) bool {
    if (comparison.held.len != comparison.expected.len) return false;

    for (comparison.held, comparison.expected) |left, right| {
        if (Row.order(.{ .left = &left, .right = &right }) != .eq) return false;
    }

    return true;
}

fn report(
    gpa: std.mem.Allocator,
    lines: *std.ArrayList(u8),
    name: []const u8,
    comparison: *const RowComparison,
) !void {
    const held = comparison.held;
    const expected = comparison.expected;
    var shown: u32 = 0;
    var mine: usize = 0;
    var theirs: usize = 0;

    assert(name.len > 0);
    assert(!rows_equal(comparison));

    try lines.print(gpa, "{s}: the walks differ\n", .{name});

    for (0..held.len + expected.len) |_| {
        const drained = mine >= held.len and theirs >= expected.len;

        if (shown >= report_lines_max) break;
        if (drained) break;

        const extra = theirs >= expected.len or
            (mine < held.len and Row.order(.{
                .left = &held[mine],
                .right = &expected[theirs],
            }) == .lt);

        if (extra) {
            try report_row(gpa, lines, "extra  ", held[mine]);
            mine += 1;
            shown += 1;

            continue;
        }

        const missing = mine >= held.len or Row.order(.{
            .left = &expected[theirs],
            .right = &held[mine],
        }) == .lt;

        if (missing) {
            try report_row(gpa, lines, "missing", expected[theirs]);
            theirs += 1;
            shown += 1;

            continue;
        }

        mine += 1;
        theirs += 1;
    }
}

fn report_row(
    gpa: std.mem.Allocator,
    lines: *std.ArrayList(u8),
    label: []const u8,
    row: Row,
) !void {
    assert(row.offset <= row.end);

    const lines_before = lines.items.len;

    assert(label.len == "missing".len);

    try lines.print(gpa, "  {s} {s} {d} {d}\n", .{ label, row.name, row.offset, row.end });

    assert(lines.items.len > lines_before);
}

fn names_contain(names: []const []const u8, name: []const u8) bool {
    assert(name.len > 0);
    assert(names.len <= file_count_max);

    for (names) |held| {
        if (std.mem.eql(u8, held, name)) return true;
    }

    return false;
}

fn walk_contains(rows: []const Row, wanted_row: Row) bool {
    assert(wanted_row.name.len > 0);
    assert(wanted_row.offset <= wanted_row.end);
    assert(rows.len <= std.math.maxInt(u32));

    for (rows) |row| {
        if (Row.order(.{ .left = &row, .right = &wanted_row }) == .eq) return true;
    }

    return false;
}

fn walk_names(rows: []const Row, name: []const u8) bool {
    assert(name.len > 0);
    assert(rows.len <= node_count_max);

    for (rows) |row| {
        if (std.mem.eql(u8, row.name, name)) return true;
    }

    return false;
}

fn verdicts_hold(machine: *Machine, cases: *const VerdictPair) !void {
    assert(cases.sources.len > 0);
    assert(cases.valid.len > 0);

    for (cases.sources) |source| {
        _ = try machine.parse(source);

        try require(
            machine.tree.diagnostic_slice().len > 0,
            "\"{s}\" parsed without an error",
            .{source},
        );
    }

    for (cases.valid) |source| {
        try std.testing.expectEqual(Structure.complete, try machine.parse(source));

        try require(
            machine.tree.diagnostic_slice().len == 0,
            "\"{s}\" parsed with an error",
            .{source},
        );
    }
}

fn require(condition: bool, comptime format: []const u8, arguments: anytype) !void {
    comptime assert(format.len > 0);
    comptime assert(@typeInfo(@TypeOf(arguments)) == .@"struct");

    if (condition) return;

    std.debug.print(format ++ "\n", arguments);

    return error.TestUnexpectedResult;
}

test "classify is total over the fixtures" {
    const gpa = std.testing.allocator;
    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    try require(found.slice().len > 0, "{s} holds no source", .{fixture_root});

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (found.slice()) |*fixture| {
        try require(machine.run(fixture.source), "{s} overran", .{fixture.name});

        const errors = std.mem.countScalar(Kind, machine.raw.const_slice(), .error_token);

        try require(errors == 0, "{s} classifies to an ErrorToken", .{fixture.name});
        try std.testing.expectEqual(machine.raw.count(), machine.tokens.count());
    }
}

test "the gaps over the fixtures hold only blank bytes" {
    const gpa = std.testing.allocator;
    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    try require(found.slice().len > 0, "{s} holds no source", .{fixture_root});

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (found.slice()) |*fixture| {
        _ = machine.run(fixture.source);

        try gaps_are_blank(
            &.{ .source = fixture.source, .name = fixture.name },
            machine.tokens.slice(),
        );
    }
}

test "classify is total on byte soup" {
    const gpa = std.testing.allocator;
    var random: Random = .init(0x2545_F491_4F6C_DD1D);
    var buffer: [soup_bytes_max]u8 = undefined;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (0..soup_round_count) |round| {
        const source = soup(&random, &buffer);

        try require(machine.run(source), "round {d} overran", .{round});
        try std.testing.expectEqual(machine.raw.count(), machine.tokens.count());
        try gaps_are_blank(
            &.{ .source = source, .name = "byte soup" },
            machine.tokens.slice(),
        );
    }
}

test "the parser holds its invariants on byte soup" {
    const gpa = std.testing.allocator;
    var random: Random = .init(0x9E37_79B9_7F4A_7C15);
    var buffer: [soup_bytes_max]u8 = undefined;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (0..soup_round_count) |round| {
        const source = soup(&random, &buffer);

        _ = try machine.parse(source);

        try invariants_hold(machine, "byte soup");

        const first = try gpa.dupe(Node, machine.tree.slice());
        defer gpa.free(first);

        _ = try machine.parse(source);
        errdefer std.debug.print("round {d} parses differently the second time\n", .{round});

        try std.testing.expectEqualSlices(Node, first, machine.tree.slice());
    }
}

test "classify runs the corpus without an unclaimed byte" {
    const gpa = std.testing.allocator;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &not_javascript);
    defer carried.deinit(gpa);

    const no_golden: ?[]const u8 = null;
    const counted = try corpus_checked(.classify, gpa, &carried, no_golden, found.slice());

    try require(
        counted.compared >= floor.corpus_classify_javascript,
        "the corpus lost its JavaScript files: {d} classified, floor {d}",
        .{ counted.compared, floor.corpus_classify_javascript },
    );
}

test "the tree holds its invariants over the corpus" {
    const gpa = std.testing.allocator;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &not_javascript);
    defer carried.deinit(gpa);

    const no_golden: ?[]const u8 = null;

    _ = try corpus_checked(.invariants, gpa, &carried, no_golden, found.slice());
}

test "the statement census matches the goldens" {
    const gpa = std.testing.allocator;
    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    try require(found.slice().len > 0, "{s} holds no source", .{fixture_root});

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var compared: u32 = 0;

    for (found.slice()) |*fixture| {
        var golden: oracle.Golden = undefined;

        try golden_held(gpa, &.{ .root = golden_root, .name = fixture.name }, &golden);
        defer golden.deinit(gpa);

        try require(!golden.broken, "{s} does not parse", .{fixture.name});

        const outcome = try machine.parse_file(&.{
            .name = fixture.name,
            .source = fixture.source,
        });

        try require(outcome == .complete, "{s}", .{fixture.name});
        try census_matches(machine, golden.ast.items, fixture.name);

        compared += 1;
    }

    try require(compared == found.slice().len, "a fixture went uncompared", .{});
}

test "an import attribute follows the module string" {
    const gpa = std.testing.allocator;
    const source = "import held from \"./held.json\" with { type: \"json\" };\n";
    const length: u32 = @intCast(source.len);
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(Structure.complete, try machine.parse(source));
    try machine.walk(gpa, length);

    const attribute: Row = .{ .name = "import_attribute", .offset = 31, .end = 52 };

    try require(walk_contains(machine.held.items, attribute), "{any}", .{machine.held.items});
}

test "a stray error token at the top level does not end the program" {
    const gpa = std.testing.allocator;
    const source = "\\;\nfunction walk(n) {\n    walk(n);\n}\n";
    const length: u32 = @intCast(source.len);
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse(source);

    try machine.walk(gpa, length);

    const walked = machine.held.items;

    try require(walk_names(walked, "function_declaration"), "{any}", .{walked});
}

test "a backslash outside a unicode escape is an error" {
    const gpa = std.testing.allocator;
    const sources = [_][]const u8{ "/\\/~", "a\\b", "\\" };
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (sources) |source| {
        _ = try machine.parse(source);

        try require(
            machine.tree.diagnostic_slice().len > 0,
            "\"{s}\" parsed without an error",
            .{source},
        );
    }

    const escaped = "let \\u0041 = 1;\n";

    try std.testing.expectEqual(Structure.complete, try machine.parse(escaped));
    try std.testing.expectEqual(@as(usize, 0), machine.tree.diagnostic_slice().len);
}

test "an operator owed an operand or a group left open is an error" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "x=",
        "a+",
        "+",
        "&x",
        "return&x",
        "x=>",
        "x=>,",
        "a?:b",
        "import.",
        "import.=",
        "(a",
        "[a",
        "f(a",
        "x={a:1",
        "`a",
        "`a${b",
    };

    const valid = [_][]const u8{
        "function* g() {\n    yield;\n}\n",
        "x = import.meta;\n",
        "a = `b${c}d`;\n",
        "f(a)(b);\n",
        "x = (a) => ({ b: 1 });\n",
    };

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (sources) |source| {
        _ = try machine.parse(source);

        try require(
            machine.tree.diagnostic_slice().len > 0,
            "\"{s}\" parsed without an error",
            .{source},
        );
    }

    for (valid) |source| {
        try std.testing.expectEqual(Structure.complete, try machine.parse(source));

        try require(
            machine.tree.diagnostic_slice().len == 0,
            "\"{s}\" parsed with an error",
            .{source},
        );
    }
}

test "a with statement after a module string stays a statement" {
    const gpa = std.testing.allocator;
    const source = "import held from \"./held\"\nwith (held) {}\n";
    const length: u32 = @intCast(source.len);
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(Structure.complete, try machine.parse(source));
    try machine.walk(gpa, length);

    const walked = machine.held.items;

    try require(walk_names(walked, "with_statement"), "{any}", .{walked});
    try require(!walk_names(walked, "import_attribute"), "{any}", .{walked});
}

test "a semicolon after an exported declaration is a statement of its own" {
    const gpa = std.testing.allocator;
    const source = "export function f() {}\n;\nexport default function () {}\n;\n";
    const length: u32 = @intCast(source.len);
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(Structure.complete, try machine.parse(source));
    try machine.walk(gpa, length);

    const walked = machine.held.items;
    const declared: Row = .{ .name = "export_statement", .offset = 0, .end = 22 };
    const emptied: Row = .{ .name = "empty_statement", .offset = 23, .end = 24 };
    const trailed: Row = .{ .name = "export_statement", .offset = 25, .end = 56 };

    try require(walk_contains(walked, declared), "{any}", .{walked});
    try require(walk_contains(walked, emptied), "{any}", .{walked});
    try require(walk_contains(walked, trailed), "{any}", .{walked});
}

test "a parameter spelled undefined is an undefined pattern and a declarator name is not" {
    const gpa = std.testing.allocator;
    const source = "function f(undefined) {}\nvar undefined;\ntry {} catch (undefined) {}\n";
    const length: u32 = @intCast(source.len);
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(Structure.complete, try machine.parse(source));
    try machine.walk(gpa, length);

    const walked = machine.held.items;
    const parameter: Row = .{ .name = "undefined", .offset = 11, .end = 20 };
    const declared: Row = .{ .name = "identifier", .offset = 29, .end = 38 };
    const caught: Row = .{ .name = "identifier", .offset = 54, .end = 63 };

    try require(walk_contains(walked, parameter), "{any}", .{walked});
    try require(walk_contains(walked, declared), "{any}", .{walked});
    try require(walk_contains(walked, caught), "{any}", .{walked});
}

test "a member of a literal is an assignment target and never a binding" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "let [{ a: 1 }.b] = x;\n",
        "let { c: [1][0] } = x;\n",
        "let [a.b] = x;\n",
        "let { ...a.b } = x;\n",
        "function f(a.b) {}\n",
        "function g([a.b]) {}\n",
        "try {} catch ({ a: b.c }) {}\n",
        "for (const [a.b] of x);\n",
    };

    const valid = [_][]const u8{
        "[[1, 2][0], { a }.a] = x;\n",
        "({ a: { b: 1 }.b = 2 } = x);\n",
        "({ ...a.b } = x);\n",
        "for ({ a: { b: 1 }.b } of x);\n",
        "({ options: { set value(o) {} }.value } = x);\n",
    };

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try verdicts_hold(machine, &.{ .sources = &sources, .valid = &valid });

    const source = valid[valid.len - 1];
    const length: u32 = @intCast(source.len);

    try machine.walk(gpa, length);

    const walked = machine.held.items;
    const target: Row = .{ .name = "member_expression", .offset = 12, .end = 37 };

    try require(walk_contains(walked, target), "{any}", .{walked});
    try require(walk_names(walked, "method_definition"), "{any}", .{walked});
}

test "a try statement owes a catch or a finally clause" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "try {}\n",
        "try {} x;\n",
        "function f() {\n    try {\n    }\n}\n",
    };

    const valid = [_][]const u8{
        "try {} catch {}\n",
        "try {} finally {}\n",
        "try {} catch (e) {} finally {}\n",
    };

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try verdicts_hold(machine, &.{ .sources = &sources, .valid = &valid });
}

test "the normalized walk matches the goldens" {
    const gpa = std.testing.allocator;
    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    try require(found.slice().len > 0, "{s} holds no source", .{fixture_root});

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var lines: std.ArrayList(u8) = .empty;
    defer lines.deinit(gpa);

    var compared: u32 = 0;

    for (found.slice()) |*fixture| {
        if (carried.contains(fixture.name)) continue;

        var golden: oracle.Golden = undefined;

        try golden_held(gpa, &.{ .root = golden_root, .name = fixture.name }, &golden);
        defer golden.deinit(gpa);

        _ = try machine.parse(fixture.source);

        if (!try machine.walk_matches(gpa, fixture.source, golden.ast.items)) {
            try report(gpa, &lines, fixture.name, &.{
                .held = machine.held.items,
                .expected = machine.expected.items,
            });
            std.debug.print("{s}", .{lines.items});

            return error.TestUnexpectedResult;
        }

        compared += 1;
    }

    try require(
        compared >= floor.fixture_walk_javascript,
        "the JavaScript fixtures lost a walk: {d} compared, floor {d}",
        .{ compared, floor.fixture_walk_javascript },
    );
}

test "the statement census matches the corpus goldens" {
    const gpa = std.testing.allocator;
    const held = corpus.named(.golden) orelse return error.SkipZigTest;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    const counted = try corpus_checked(.census, gpa, &carried, held, found.slice());

    try require(
        counted.compared >= floor.corpus_census_javascript,
        "the corpus lost its JavaScript files: {d} counted, {d} abstained, floor {d}",
        .{ counted.compared, counted.abstained, floor.corpus_census_javascript },
    );
}

test "the normalized walk matches the corpus goldens" {
    const gpa = std.testing.allocator;
    const held = corpus.named(.golden) orelse return error.SkipZigTest;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    const counted = try corpus_checked(.walk, gpa, &carried, held, found.slice());
    const named: u32 = counted.compared + @as(u32, @intCast(carried.fixtures.items.len));

    try require(
        named >= floor.corpus_walk_javascript,
        "the corpus lost its JavaScript files: {d} named, {d} abstained, floor {d}",
        .{ named, counted.abstained, floor.corpus_walk_javascript },
    );

    try walk_reported(gpa, &carried, held, found.slice(), &counted);
}

test "every residue row names a file that diverges" {
    const gpa = std.testing.allocator;
    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    var named: std.ArrayList([]const u8) = .empty;
    defer named.deinit(gpa);

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    for (found.slice()) |*fixture| {
        if (!carried.contains(fixture.name)) continue;

        try named.append(gpa, fixture.name);

        try require(
            try diverges(gpa, machine, golden_root, fixture),
            "{s} matches its golden and needs no residue row",
            .{fixture.name},
        );
    }

    const held = corpus.named(.golden) orelse return error.SkipZigTest;
    var found_corpus = try corpus_fixtures(gpa);
    defer found_corpus.deinit(gpa);

    var stale: u32 = 0;

    for (found_corpus.slice()) |*fixture| {
        if (!carried.contains(fixture.name)) continue;
        if (!machine.complete(fixture.source)) continue;

        try named.append(gpa, fixture.name);

        if (!try diverges(gpa, machine, held, fixture)) {
            std.debug.print(
                "{s} matches its corpus golden and needs no residue row\n",
                .{fixture.name},
            );
            stale += 1;
        }
    }

    try require(stale == 0, "{d} residue rows excuse nothing", .{stale});

    for (carried.fixtures.items) |name| {
        try require(
            names_contain(named.items, name),
            "the residue names `{s}` and neither the fixtures nor the corpus carry it",
            .{name},
        );
    }
}

test "a syntax error names the kind it expected and the kind it found" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse("if x) {}");

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);

    const held = machine.tree.diagnostic_slice()[0];

    try std.testing.expectEqual(Kind.paren_open, held.expected_kind(Kind).?);
    try std.testing.expectEqual(Kind.identifier, held.found_kind(Kind).?);

    const ended_source = "let a =";

    _ = try machine.parse(ended_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);

    const ended = machine.tree.diagnostic_slice()[0];

    try std.testing.expectEqual(ended_source.len, ended.span.offset);
    try std.testing.expectEqual(0, ended.span.length);

    try std.testing.expectEqual(null, ended.expected_kind(Kind));
    try std.testing.expectEqual(null, ended.found_kind(Kind));
}

fn verdicts_as(machine: *Machine, grammar: Grammar, pair: *const VerdictPair) !void {
    assert(pair.sources.len > 0 or pair.valid.len > 0);
    assert(machine.raw.capacity() == raw_count_max);

    for (pair.sources) |source| {
        const outcome = try machine.parse_as(source, grammar);

        try require(outcome == .complete, "{s} did not complete: {any}", .{ source, outcome });
        try require(
            machine.tree.diagnostic_slice().len > 0,
            "{s} passed without a diagnostic",
            .{source},
        );
    }

    for (pair.valid) |source| {
        const outcome = try machine.parse_as(source, grammar);

        try require(outcome == .complete, "{s} did not complete: {any}", .{ source, outcome });
        try require(
            machine.tree.diagnostic_slice().len == 0,
            "{s} failed with {d} diagnostics",
            .{ source, machine.tree.diagnostic_slice().len },
        );
    }
}

test "await follows enclosing context in scripts, modules, static blocks, and resource heads" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const script_bad = [_][]const u8{
        "async function f() { var await; }\n",
        "async function f() { var \\u0061wait; }\n",
        "async (await) => 1;\n",
        "async await => 1;\n",
        "async function f() { void await; }\n",
        "class C { static { var await; } }\n",
        "class C { static { await 1; } }\n",
        "class C { static { let x = await; } }\n",
        "async function f(a = await 1) {}\n",
        "async function f(a = await) {}\n",
        "function f() { await 1; }\n",
        "async () => class { [await] = 1 };\n",
        "async function f() { await; }\n",
        "async function f() { await .x; }\n",
        "async function f() { await ?.x; }\n",
        "async function f() { (await); }\n",
        "async function f() { await != 1; }\n",
        "async function f() { await => 1; }\n",
        "function f() { for await (x of y); }\n",
        "class A { static { for await (x of y); } }\n",
        "for await (x of y);\n",
        "function f() { await using x = h(); }\n",
        "function f() { for (await using x of y); }\n",
    };

    const script_ok = [_][]const u8{
        "{ await\n  using x = h(); }\n",
        "var await; new await;\n",
        "class await {} new await instanceof await;\n",
        "function f() { using await = null; }\n",
        "class C { static { (() => { using await = null; }); } }\n",
        "function f() { for (using await of []); }\n",
        "async function f() { class C { x = await; } }\n",
        "async function f() { class C { [await 1] = 2; } }\n",
        "async function f() { await using x = h(); }\n",
        "async function f() { for (await using x of y); }\n",
    };

    try verdicts_as(
        machine,
        .{ .dialect = .javascript, .goal = .script },
        &.{ .sources = &script_bad, .valid = &script_ok },
    );

    const module_bad = [_][]const u8{
        "var await;\n",
        "function f() { var await; }\n",
        "await => 1;\n",
        "import await from 'm';\n",
        "import * as await from 'm';\n",
        "import { await } from 'm';\n",
        "import { x as await } from 'm';\n",
    };

    const module_ok = [_][]const u8{
        "await 1;\n",
        "for await (const x of y) {}\n",
        "await using x = h();\n",
        "import { await as x } from 'm';\n",
        "export * as await from 'm';\n",
    };

    try verdicts_as(
        machine,
        .{ .dialect = .javascript, .goal = .module },
        &.{ .sources = &module_bad, .valid = &module_ok },
    );
}

test "yield follows enclosing generator context and yield star requires an operand" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const bad = [_][]const u8{
        "function f() { yield 1; }\n",
        "yield x = 1;\n",
        "function* g() { var yield; }\n",
        "function* g() { var \\u0079ield; }\n",
        "function* g() { yield: ; }\n",
        "function* g(a = yield) {}\n",
        "function* g() { const h = (a = yield) => 1; }\n",
        "function* g() { yield\n* 1; }\n",
        "function* g() { yield*; }\n",
        "function* g() { yield *; }\n",
        "function* g() { (yield*); }\n",
        "class C { @yield m() {} }\n",
    };

    const ok = [_][]const u8{
        "new yield();\n",
        "x = new yield;\n",
        "new yield.a();\n",
        "function* g() { yield; }\n",
        "function* g() { yield 1; }\n",
        "function* g() { yield *\n1; }\n",
        "function* g() { yield\n1; }\n",
        "@await class C {}\n",
        "class C { @await m() {} }\n",
        "@yield class C {}\n",
        "var C = @yield class {};\n",
    };

    try verdicts_as(
        machine,
        .{ .dialect = .javascript, .goal = .script },
        &.{ .sources = &bad, .valid = &ok },
    );

    try verdicts_as(
        machine,
        .{ .dialect = .javascript, .goal = .module },
        &.{ .sources = &.{"@await class C {}\n"}, .valid = &.{} },
    );
}

test "class heritage, class declarations, and method or field modifiers follow the grammar" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const bad = [_][]const u8{
        "class C extends () => {} {}\n",
        "class C extends x => x {}\n",
        "class C extends a = b {}\n",
        "class C extends a + b {}\n",
        "class C extends a, b {}\n",
        "class C extends !A {}\n",
        "class {}\n",
        "class extends A {}\n",
        "class A { get get a() {} }\n",
        "class A { async static a() {} }\n",
        "class A { async get a() {} }\n",
        "class A { * *a() {} }\n",
        "x = { static a() {} };\n",
        "x = { async async a() {} };\n",
        "class A { set c = 1; }\n",
        "class C { *foo }\n",
        "class C { *foo = 1 }\n",
        "class C { async foo }\n",
        "class C { async *foo }\n",
        "class C { static async *foo = 1 }\n",
        "class C { get foo }\n",
        "class C { get *a(){} }\n",
        "class C { accessor static x; }\n",
    };

    const ok = [_][]const u8{
        "export default class {}\n",
        "const C = class {};\n",
        "function* g() { class C extends (yield) {} }\n",
        "class C extends new A() {}\n",
        "class C extends async function() {} {}\n",
        "class C { accessor x = 1; }\n",
        "class C { static accessor x; }\n",
        "class C { accessor #x; }\n",
        "class C { accessor $; }\n",
        "class C { accessor\nx = 1; }\n",
        "class C { get\n*a(){} }\n",
        "class C { set\n*a(){} }\n",
        "class C { static\n*a(){} }\n",
        "class A { get\n@dec a }\n",
        "class A { static\n@dec c }\n",
        "class A { get get() {} }\n",
        "class A { async async() {} }\n",
        "class A { static static() {} }\n",
        "x = { static() {} };\n",
    };

    try verdicts_as(
        machine,
        .{ .dialect = .javascript, .goal = .module },
        &.{ .sources = &bad, .valid = &ok },
    );

    try verdicts_as(
        machine,
        .{ .dialect = .typescript, .goal = .module },
        &.{
            .sources = &.{"abstract class {}\n"},
            .valid = &.{
                "export default abstract class {}\n",
                "class A { public set\n@dec b }\n",
            },
        },
    );
}

test "switch, control flow heads, missing bodies, and for-in/of rules are enforced" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const bad = [_][]const u8{
        "switch (x) { default: ; default: ; }\n",
        "switch (x) { case: ; }\n",
        "switch (x) { a(); case 1: ; }\n",
        "for (async of []) ;\n",
        "if ();\n",
        "while () ;\n",
        "do ; while ();\n",
        "switch () {}\n",
        "with () ;\n",
        "for (a of );\n",
        "for (a in );\n",
        "throw ;\n",
        "x = { []: 1 };\n",
        "class A { []() {} }\n",
        "let { []: a } = b;\n",
        "{ if (a) }\n",
        "{ while (a) }\n",
        "{ a: }\n",
        "while (a)\n",
        "for (;;)\n",
        "if (a) b; else\n",
        "if (a)\nelse b;\n",
        "switch (x) { case 0: a:\ncase 2: }\n",
        "switch (x) { case 0: if (x)\ncase 2: }\n",
        "switch (x) { case 0: while (x)\ndefault: }\n",
        "async function f() { for await (x in y) {} }\n",
        "for (let.foo of []);\n",
        "for (let().bar of []);\n",
        "for (let``.bar of []);\n",
        "for (let\n.foo of []);\n",
        "for (let of []);\n",
    };

    const ok = [_][]const u8{
        "for (async.x of []) ;\n",
        "for ((async) of []) ;\n",
        "async function f() { for await (async of []) ; }\n",
        "for (var let of x) {}\n",
        "for (let of of x) {}\n",
        "for ((let).foo of []);\n",
        "for (let.foo in []);\n",
        "for ((let) of []);\n",
        "for (a ? b in c : d; ; ) {}\n",
        "class C { #x; m() { for (this.#x of [1]) {} } }\n",
    };

    try verdicts_as(
        machine,
        .{ .dialect = .javascript, .goal = .script },
        &.{ .sources = &bad, .valid = &ok },
    );

    try verdicts_as(
        machine,
        .{ .dialect = .typescript, .goal = .module },
        &.{ .sources = &.{ "export = ;\n", "export =" }, .valid = &.{"export = x;\n"} },
    );
}

test "patterns, catch, object literals, postfix trailers, super, and modules are enforced" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const bad = [_][]const u8{
        "try {} catch (\"x\") {}\n",
        "try {} catch (1) {}\n",
        "try {} catch (-x) {}\n",
        "try {} catch ((x)) {}\n",
        "try {} catch (`t`) {}\n",
        "try {} catch (this) {}\n",
        "try {} catch (...a) {}\n",
        "const [a, 1] = b;\n",
        "const [a, .5] = b;\n",
        "const [\"a\"] = b;\n",
        "const {a: 1} = b;\n",
        "let [a, (b)] = d;\n",
        "function f([a, 1]) {}\n",
        "([5]) => 1;\n",
        "({a: (b)}) => 1;\n",
        "for (var ...a of b);\n",
        "for (var (a) of b);\n",
        "function f([this]) {}\n",
        "function f(...this) {}\n",
        "[f()] = a;\n",
        "({ a: f() } = b);\n",
        "[f`x`] = b;\n",
        "[...f()] = a;\n",
        "[...f().x = 1] = a;\n",
        "x = { a, (b) };\n",
        "x = { a, !b };\n",
        "x = { a`t` };\n",
        "x = { a++ };\n",
        "x = { a ? b : c };\n",
        "x = { a += 1 };\n",
        "a++ (b);\n",
        "a++ .b;\n",
        "a++ [0];\n",
        "a++ `x`;\n",
        "a++ ?.b;\n",
        "a-- --;\n",
        "class A extends B { constructor() { super; } }\n",
        "class A extends B { constructor() { new super(); } }\n",
        "class A extends B { constructor() { super`x`; } }\n",
        "export default null, null;\n",
        "export default;\n",
        "export default\nexport const x = 1;\n",
        "export let = 1;\n",
        "export let;\n",
        "export async\nfunction f() {}\n",
        "import , { a } from \"b\";\n",
        "import , * as a from \"b\";\n",
        "import source x, { a } from \"m\";\n",
        "import source { a } from \"m\";\n",
        "import.source();\n",
        "import.source(a, b, c);\n",
        "import.source(...a);\n",
        "new import.source(\"m\");\n",
        "x = import.source;\n",
        "x = class A {}\n<a/>;\n",
        "x = function () {}\n<a/>;\n",
    };

    const ok = [_][]const u8{
        "[f().x] = a;\n",
        "[f().x = 1] = a;\n",
        "({ a: f().x } = b);\n",
        "[f`x`.a] = b;\n",
        "a++\n(b);\n",
        "class C { a = id++\n[b]() {} }\n",
        "class A extends B { constructor() { super(); new super.x(); } }\n",
        "export default (null, null);\n",
        "export let [a] = b;\n",
        "export let\nx = 1;\n",
        "export * from './x.js'\nwith {};\n",
        "export { a } from './x.js'\nwith { type: 'json' };\n",
        "import source x from './x.wasm';\n",
        "import source from './x.js';\n",
        "import source, { a } from './x.js';\n",
        "import.source('./x.js');\n",
        "import.source('./x.js', opts);\n",
        "x = function(){} < y;\n",
        "x = class {} < y;\n",
        "x = async function(){} < y;\n",
        "x = function*(){} < y;\n",
        "(function(){} < function(){});\n",
    };

    try verdicts_as(
        machine,
        .{ .dialect = .javascript, .goal = .module },
        &.{ .sources = &bad, .valid = &ok },
    );

    try verdicts_as(
        machine,
        .{ .dialect = .typescript, .goal = .module },
        &.{
            .sources = &.{
                "let x: (...this) => void;\n",
                "declare let : any;\n",
                "export declare let : number;\n",
                "export declare = y;\n",
                "export declare\nconst x: number;\n",
                "export abstract\nclass C {}\n",
            },
            .valid = &.{
                "function f(this: number) {}\n",
                "class C { [e] = id++\n[e2]: number }\n",
                "declare\nlet x: number;\n",
            },
        },
    );
}

test "a source cut at any byte keeps the invariants of its tree" {
    const gpa = std.testing.allocator;
    const machine: *Machine = try .create(gpa);
    defer machine.destroy(gpa);

    const dialects = [_]Dialect{ .javascript, .typescript, .tsx };

    const sources = [_][]const u8{
        "import(\"a\", { with: b });\n",
        "import.defer(\"a\", b, ...c);\n",
        "import.source(\"a\", { with: b });\n",
        "x = import.meta.url[import.source(a)];\n",
        "new a.b(c, ...d)?.e?.(f)[g]`h${i}j`;\n",
        "async (a, { b = c }, ...d) => await e(function* () { yield* f; });\n",
        "x = a ? (b, c) : { d, [e]: f, get g() { return !h; }, ...i };\n",
        "class A extends (b, c) { static #d = super.e(import.defer(f)); }\n",
    };

    for (dialects) |dialect| {
        for (sources) |source| {
            for (0..source.len + 1) |length| {
                const cut = source[0..length];

                _ = try machine.parse_options(cut, .{ .dialect = dialect, .goal = .module });

                try invariants_hold(machine, source);
            }
        }
    }
}

test "error positions, deduplication, and malformed token details match the grammar" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const positions = [_]struct { source: []const u8, dialect: Dialect, offset: u32 }{
        .{
            .source = "async function f() { for await ([ _ of ] [x]) {} }\n",
            .dialect = .javascript,
            .offset = 36,
        },
        .{
            .source = "async function f() { for await (let [x!= of y) {} }\n",
            .dialect = .javascript,
            .offset = 38,
        },
        .{ .source = "a || b = c;\n", .dialect = .javascript, .offset = 0 },
        .{ .source = "~a += 1;\n", .dialect = .javascript, .offset = 0 },
        .{ .source = "[a + b] = c;\n", .dialect = .javascript, .offset = 1 },
        .{ .source = "function 1() {}\n", .dialect = .javascript, .offset = 9 },
        .{ .source = "function* 1() {}\n", .dialect = .javascript, .offset = 10 },
        .{ .source = "async function 1() {}\n", .dialect = .javascript, .offset = 15 },
        .{ .source = "async function* () {}\n", .dialect = .javascript, .offset = 16 },
        .{ .source = "let {, a} = c;\n", .dialect = .javascript, .offset = 5 },
        .{ .source = "function f({a, , b}) {}\n", .dialect = .javascript, .offset = 15 },
        .{ .source = "let {a,,} = c;\n", .dialect = .javascript, .offset = 7 },
        .{ .source = "enum E { , A }\n", .dialect = .typescript, .offset = 9 },
    };

    for (positions) |case| {
        _ = try machine.parse_as(case.source, .{ .dialect = case.dialect, .goal = .module });
        const diagnostics = machine.tree.diagnostic_slice();

        try require(diagnostics.len > 0, "{s} had no diagnostics", .{case.source});
        try require(
            diagnostics[0].span.offset == case.offset,
            "{s} reported at {d}, wanted {d}",
            .{ case.source, diagnostics[0].span.offset, case.offset },
        );
    }

    _ = try machine.parse("try {} (e) {}\n");
    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    try std.testing.expectEqual(null, machine.tree.diagnostic_slice()[0].expected_kind(Kind));

    for ([_][]const u8{ "function a.b() {}\n", "var = 1;\n", "class C { m( {} }\n" }) |source| {
        _ = try machine.parse(source);
        const diagnostics = machine.tree.diagnostic_slice();

        try std.testing.expect(diagnostics.len > 0);

        for (diagnostics, 0..) |first, i| {
            for (diagnostics[i + 1 ..]) |second| {
                try std.testing.expect(first.span.offset != second.span.offset);
            }
        }
    }
}

test "malformed tokens, templates, regexes, and JSX carry specific diagnostic reasons" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const cases = [_]struct { source: []const u8, reason: MalformedReason }{
        .{ .source = "x = 1__0;\n", .reason = .numeric_separator_consecutive },
        .{ .source = "x = 1_;\n", .reason = .numeric_separator_trailing },
        .{ .source = "x = 0x;\n", .reason = .expected_radix_digits },
        .{ .source = "x = 1e;\n", .reason = .expected_exponent_digits },
        .{ .source = "x = 3in y;\n", .reason = .identifier_after_number },
        .{ .source = "x = 0b2;\n", .reason = .invalid_radix_digit },
        .{ .source = "x = 1.5n;\n", .reason = .invalid_bigint },
        .{ .source = "x = '\\x0';\n", .reason = .invalid_hex_escape },
        .{ .source = "x = '\\u{110000}';\n", .reason = .unicode_code_point_out_of_bounds },
        .{ .source = "x = '\\u{41';\n", .reason = .invalid_unicode_escape },
        .{ .source = "x = 'abc", .reason = .unterminated_string },
        .{ .source = "x = \"a\nb\";\n", .reason = .unterminated_string },
        .{ .source = "x = /abc", .reason = .unterminated_regex },
        .{ .source = "x = /a\nb/;\n", .reason = .unterminated_regex },
        .{ .source = "x = `abc", .reason = .unterminated_template },
        .{ .source = "x = <a>abc", .reason = .unterminated_jsx },
        .{ .source = "x = `\\unicode`;\n", .reason = .invalid_unicode_escape },
        .{ .source = "x = `\\xZ`;\n", .reason = .invalid_hex_escape },
        .{ .source = "x = `\\01`;\n", .reason = .octal_escape_in_template },
        .{ .source = "x = `\\8`;\n", .reason = .non_octal_decimal_escape },
        .{ .source = "x = \\u0030a;\n", .reason = .invalid_unicode_escape },
        .{ .source = "x = a\\u0020;\n", .reason = .invalid_identifier_escape },
        .{ .source = "x = #;\n", .reason = .unexpected_hash },
        .{ .source = "x = \\;\n", .reason = .invalid_unicode_escape },
        .{ .source = "x = 1; /* abc", .reason = .unterminated_block_comment },
        .{ .source = "x\u{180e}= 1;\n", .reason = .unexpected_character },
        .{ .source = "x = <a>b > c</a>;\n", .reason = .unexpected_jsx_gt },
        .{ .source = "x = <a>}</a>;\n", .reason = .unexpected_jsx_rbrace },
    };

    for (cases) |case| {
        _ = try machine.parse_as(case.source, .{ .dialect = .javascript, .goal = .module });
        const diagnostics = machine.tree.diagnostic_slice();

        try require(diagnostics.len > 0, "{s} had no diagnostics", .{case.source});
        try require(
            MalformedReason.of_u8(diagnostics[0].detail) == case.reason,
            "{s} got detail {d}, wanted {any}",
            .{ case.source, diagnostics[0].detail, case.reason },
        );
    }
}

test "deep else-if chains and 300-deep nesting parse complete without hitting depth cut-off" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var chain: std.ArrayList(u8) = .empty;
    defer chain.deinit(gpa);

    try chain.appendSlice(gpa, "if (a) x;\n");

    for (0..500) |_| try chain.appendSlice(gpa, "else if (a) x;\n");

    try chain.appendSlice(gpa, "else x;\n");

    const chained = try machine.parse(chain.items);

    try std.testing.expectEqual(Structure.complete, chained);
    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);

    var nested: std.ArrayList(u8) = .empty;
    defer nested.deinit(gpa);

    for (0..300) |_| try nested.appendSlice(gpa, "{");

    try nested.appendSlice(gpa, "x;");

    for (0..300) |_| try nested.appendSlice(gpa, "}");

    const blocked = try machine.parse(nested.items);

    try std.testing.expectEqual(Structure.complete, blocked);
    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);

    var parens: std.ArrayList(u8) = .empty;
    defer parens.deinit(gpa);

    try parens.appendSlice(gpa, "const v = ");

    for (0..300) |_| try parens.appendSlice(gpa, "(");

    try parens.appendSlice(gpa, "1");

    for (0..300) |_| try parens.appendSlice(gpa, ")");

    try parens.appendSlice(gpa, ";\n");

    const grouped = try machine.parse(parens.items);

    try std.testing.expectEqual(Structure.complete, grouped);
    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);
}

test "typescript accepts exported import require forms and rejects invalid placements" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const valid = [_][]const u8{
        "export import x = require(\"A\");\n",
        "export import type a = require(\"a\");\n",
        "export import\ntype a = require(\"a\");\n",
        "export import type foo = require('bar');\n",
    };

    const invalid = [_][]const u8{
        "export import { a } from \"m\";\n",
        "{ export import x = require(\"A\"); }\n",
    };

    try verdicts_as(
        machine,
        .{ .dialect = .typescript, .goal = .module },
        &.{ .sources = &invalid, .valid = &valid },
    );
}

test "auto-detected js goal stays script without import, export, or import.meta" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const script_only = [_][]const u8{
        "await something();\n",
        "await import(\"./foo.js\");\n",
        "using x = bar();\n",
        "for await (const x of y) {}\n",
        "for await (using of of);\n",
    };

    for (script_only) |source| {
        const built = try relex.build_options(
            &machine.parser,
            source,
            .{ .raw = &machine.raw, .tokens = &machine.tokens },
            &machine.events,
            &machine.tree,
            .{ .dialect = .javascript, .goal = null },
        );

        try require(built == .complete, "{s} did not complete", .{source});
        try require(
            machine.tree.diagnostic_slice().len > 0,
            "{s} unexpectedly passed under auto-detected script goal",
            .{source},
        );
    }

    const module_marked = [_][]const u8{
        "export {}; await something();\n",
        "import 'a'; using x = bar();\n",
        "const u = import.meta.url; await something();\n",
        "export {}; for await (const x of y) {}\n",
    };

    for (module_marked) |source| {
        const built = try relex.build_options(
            &machine.parser,
            source,
            .{ .raw = &machine.raw, .tokens = &machine.tokens },
            &machine.events,
            &machine.tree,
            .{ .dialect = .javascript, .goal = null },
        );

        try require(built == .complete, "{s} did not complete", .{source});
        try require(
            machine.tree.diagnostic_slice().len == 0,
            "{s} failed under auto-detected module goal",
            .{source},
        );
    }
}

test "early errors and syntax diagnostics render readable messages" {
    const gpa = std.testing.allocator;
    const capacity: Front.Capacity = .{
        .diagnostic_count_max = 1 << 6,
        .event_count_max = 1 << 12,
        .node_count_max = 1 << 10,
        .semantic = null,
        .tag_count_max = 1 << 6,
        .token_count_max = 1 << 10,
    };

    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initOne(.javascript));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity, .javascript);
    defer front.deinit(gpa);

    const early_cases = [_]struct {
        expected: []const u8,
        goal: Goal,
        source: []const u8,
    }{
        .{ .source = "let a; let a;\n", .goal = .script, .expected = "Duplicate declaration" },
        .{ .source = "new a?.b();\n", .goal = .script, .expected = "Invalid optional chain" },
        .{
            .source = "class C { static { arguments; } }\n",
            .goal = .script,
            .expected = "Invalid identifier in this context",
        },
        .{
            .source = "'use strict'; with (a) {}\n",
            .goal = .script,
            .expected = "Invalid syntax in strict mode",
        },
        .{
            .source = "function f() { break; }\n",
            .goal = .script,
            .expected = "Invalid 'break' or 'continue' statement",
        },
        .{ .source = "/a{2,1}/;\n", .goal = .script, .expected = "Invalid regular expression" },
    };

    var buffer: [256]u8 = undefined;

    for (early_cases) |case| {
        const options: Front.Options = .{ .javascript_goal = case.goal };

        try front.parse(&scratch, .of(.javascript), case.source, &options);

        const diagnostics = front.diagnostics();

        try require(diagnostics.len == 1, "{s} had {d} diagnostics", .{
            case.source,
            diagnostics.len,
        });

        var out: std.Io.Writer = .fixed(&buffer);

        try front.diagnostic_write(diagnostics[0], &out);

        const rendered = out.buffered();

        try std.testing.expectEqualStrings(case.expected, rendered);
        try std.testing.expect(std.mem.find(u8, rendered, "Unexpected token") == null);
        try std.testing.expect(std.mem.find(u8, rendered, "found identifier") == null);
        try std.testing.expect(std.mem.find(u8, rendered, "question_dot") == null);
        try std.testing.expect(std.mem.find(u8, rendered, "with_keyword") == null);
        try std.testing.expect(std.mem.find(u8, rendered, "break_keyword") == null);
        try std.testing.expect(std.mem.find(u8, rendered, "found regex") == null);
    }

    const parser_cases = [_]struct {
        expected: []const u8,
        source: []const u8,
    }{
        .{ .source = "const this = 1;\n", .expected = "Expected an identifier, found 'this'" },
        .{
            .source = "const x = <div {a} />;\n",
            .expected = "Expected '...', found an identifier",
        },
        .{
            .source = "const x = { a undefined };\n",
            .expected = "Expected '}', found 'undefined'",
        },
        .{
            .source = "const <div /> = 1;\n",
            .expected = "Expected an identifier, found '<'",
        },
    };

    for (parser_cases) |case| {
        try front.parse(&scratch, .of(.javascript), case.source, &.{});

        const diagnostics = front.diagnostics();

        try require(diagnostics.len > 0, "{s} had no diagnostics", .{case.source});

        var out: std.Io.Writer = .fixed(&buffer);

        try front.diagnostic_write(diagnostics[0], &out);

        const rendered = out.buffered();

        try std.testing.expect(std.mem.find(u8, rendered, "dot_dot_dot") == null);
        try std.testing.expect(std.mem.find(u8, rendered, "this_keyword") == null);
        try std.testing.expect(std.mem.find(u8, rendered, "undefined_keyword") == null);
        try std.testing.expect(std.mem.find(u8, rendered, "jsx_tag_start") == null);
        try std.testing.expectEqualStrings(case.expected, rendered);
    }
}

const EarliestCase = struct {
    expected: []const u8,
    offset: u32,
    source: []const u8,
};

fn expect_js_earliest(cases: []const EarliestCase) !void {
    assert(cases.len > 0);
    assert(cases.len <= 64);

    const gpa = std.testing.allocator;
    const capacity: Front.Capacity = .{
        .diagnostic_count_max = 1 << 6,
        .event_count_max = 1 << 12,
        .node_count_max = 1 << 10,
        .semantic = null,
        .tag_count_max = 1 << 6,
        .token_count_max = 1 << 10,
    };

    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initOne(.javascript));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity, .javascript);
    defer front.deinit(gpa);

    var buffer: [256]u8 = undefined;

    for (cases) |case| {
        try front.parse(&scratch, .of(.javascript), case.source, &.{});

        const diagnostics = front.diagnostics();

        try require(diagnostics.len > 0, "{s} had no diagnostics", .{case.source});

        var earliest = diagnostics[0];

        for (diagnostics[1..]) |held| {
            if (held.span.offset < earliest.span.offset) earliest = held;
        }

        try std.testing.expectEqual(case.offset, earliest.span.offset);

        var out: std.Io.Writer = .fixed(&buffer);

        try front.diagnostic_write(earliest, &out);
        try std.testing.expectEqualStrings(case.expected, out.buffered());
    }
}

test "missing closing brackets report expected closer and parse errors skip recovery checks" {
    const cases = [_]EarliestCase{
        .{ .source = "f(a, b;\n", .offset = 6, .expected = "Expected ')', found ';'" },
        .{ .source = "let x = [1, 2;\n", .offset = 13, .expected = "Expected ']', found ';'" },
        .{ .source = "let o = {a: 1;\n", .offset = 13, .expected = "Expected '}', found ';'" },
        .{ .source = "if (a {}\n", .offset = 6, .expected = "Expected ')', found '{'" },
        .{
            .source = "function g(a b) {}\n",
            .offset = 13,
            .expected = "Expected ')', found an identifier",
        },
        .{
            .source = "function f( {\n}\n",
            .offset = 16,
            .expected = "Expected ')', found end of file",
        },
    };

    try expect_js_earliest(&cases);
}

test "missing conditional consequent, bad template substitutions, and new postfix update" {
    const expected_expression = "Expected an expression, found ':'";
    const cases = [_]EarliestCase{
        .{ .source = "let y = x ? : 1;\n", .offset = 12, .expected = expected_expression },
        .{ .source = "f(x ? : 1);\n", .offset = 6, .expected = expected_expression },
        .{ .source = "[x ? : 1]\n", .offset = 5, .expected = expected_expression },
        .{ .source = "let y = x ? 1 : 2 ? : 3;\n", .offset = 20, .expected = expected_expression },
        .{ .source = "var v = a ?\n   : c;\n", .offset = 15, .expected = expected_expression },
        .{
            .source = "let s = `${a b}`;\n",
            .offset = 13,
            .expected = "Expected '}', found an identifier",
        },
        .{
            .source = "f(`Hello ${.name}`);\n",
            .offset = 11,
            .expected = "Expected an expression, found '.'",
        },
        .{
            .source = "`a${1}b${2gh}c`;\n",
            .offset = 9,
            .expected = "Identifier directly after number",
        },
        .{
            .source = "`abc${ { x: 10, :y 20 } }def`;\n",
            .offset = 16,
            .expected = "Unexpected token, found ':'",
        },
        .{
            .source = "let s = `${a b",
            .offset = 8,
            .expected = "Unterminated template literal",
        },
        .{ .source = "new X--;\n", .offset = 0, .expected = "Invalid assignment target" },
        .{ .source = "new X++;\n", .offset = 0, .expected = "Invalid assignment target" },
        .{ .source = "new X.y--;\n", .offset = 0, .expected = "Invalid assignment target" },
        .{ .source = "x = new X--\n", .offset = 4, .expected = "Invalid assignment target" },
        .{
            .source = "throw new X--> (1);\n",
            .offset = 6,
            .expected = "Invalid assignment target",
        },
    };

    try expect_js_earliest(&cases);
}

test "deep jsx and templates parse complete with zero diagnostics and valid new updates pass" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for ([_][]const u8{ "new (X--);\n", "new X\n--y;\n", "!x++;\n" }) |valid| {
        const structure = try machine.parse(valid);

        try std.testing.expectEqual(Structure.complete, structure);
        try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);
    }

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "x = ");

    for (0..1023) |_| try source.appendSlice(gpa, "<a>");
    for (0..1023) |_| try source.appendSlice(gpa, "</a>");

    try source.append(gpa, ';');

    const jsx_nested = try machine.parse(source.items);

    try std.testing.expectEqual(Structure.complete, jsx_nested);
    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);

    source.clearRetainingCapacity();

    try source.appendSlice(gpa, "x = ");

    for (0..512) |_| try source.appendSlice(gpa, "<a>{");

    try source.append(gpa, '1');

    for (0..512) |_| try source.appendSlice(gpa, "}</a>");

    try source.append(gpa, ';');

    const jsx_expression = try machine.parse_as(source.items, .{
        .dialect = .tsx,
        .goal = .module,
    });

    try std.testing.expectEqual(Structure.complete, jsx_expression);
    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);

    source.clearRetainingCapacity();

    try source.appendSlice(gpa, "x = ");

    for (0..512) |_| try source.appendSlice(gpa, "`${");

    try source.append(gpa, '1');

    for (0..512) |_| try source.appendSlice(gpa, "}`");

    try source.append(gpa, ';');

    const tmpl_nested = try machine.parse(source.items);

    try std.testing.expectEqual(Structure.complete, tmpl_nested);
    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);
}

test "throw newline, try clause, numeric separator diagnostics, and long member chains" {
    const cases = [_]EarliestCase{
        .{
            .source = "throw\n1;\n",
            .offset = 0,
            .expected = "Illegal newline after throw",
        },
        .{
            .source = "function f() { throw\nx; }\n",
            .offset = 15,
            .expected = "Illegal newline after throw",
        },
        .{
            .source = "try {}\n",
            .offset = 7,
            .expected = "Expected 'catch' or 'finally', found end of file",
        },
        .{
            .source = "try {} let x = 1;\n",
            .offset = 7,
            .expected = "Expected 'catch' or 'finally', found 'let'",
        },
        .{
            .source = "1_.5;\n",
            .offset = 1,
            .expected = "Numeric separators are only allowed between two digits",
        },
        .{
            .source = "0x_1;\n",
            .offset = 2,
            .expected = "Numeric separators are only allowed between two digits",
        },
        .{
            .source = "1_e1;\n",
            .offset = 1,
            .expected = "Numeric separators are only allowed between two digits",
        },
        .{
            .source = "1_n;\n",
            .offset = 1,
            .expected = "Numeric separators are not allowed at end of number",
        },
    };

    try expect_js_earliest(&cases);

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var chain: std.ArrayList(u8) = .empty;
    defer chain.deinit(gpa);

    try chain.appendSlice(gpa, "let x = a");

    for (0..1000) |_| try chain.appendSlice(gpa, ".m()");

    try chain.appendSlice(gpa, ";\n");

    const built = try machine.parse(chain.items);

    try std.testing.expectEqual(Structure.complete, built);
    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);
}

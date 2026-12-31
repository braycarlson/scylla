const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const Random = @import("../../testing/random.zig");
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
const stripe = @import("../../testing/stripe.zig");
const tally = @import("../../testing/tally.zig");
const trivia = @import("../trivia.zig");
const Events = EventsType(Kind);
const Node = Tree.Node;
const Row = oracle.Row;
const Tree = TreeType(Kind);

pub const Machine = struct {
    events: Events,
    expected: std.ArrayList(Row),
    held: std.ArrayList(Row),
    parser: Parser,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    pub fn create(gpa: std.mem.Allocator) !*Machine {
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

    pub fn destroy(machine: *Machine, gpa: std.mem.Allocator) void {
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

        lex(source, &machine.tokens) catch |err| switch (err) {
            error.Truncated => return false,
        };

        assert(!machine.tokens.items.full() or machine.tokens.count() > 0);

        return true;
    }

    fn run(machine: *Machine, source: []const u8) bool {
        assert(source.len <= std.math.maxInt(u32));

        machine.tokens.clear();

        lex(source, &machine.tokens) catch |err| switch (err) {
            error.Truncated => assert(machine.tokens.items.full()),
        };

        raw_of(Kind, machine.tokens.slice(), &machine.raw) catch |err| switch (err) {
            error.Truncated => return false,
        };

        assert(machine.raw.count() == machine.tokens.count());

        return true;
    }

    pub fn parse(machine: *Machine, source: []const u8) !Structure {
        assert(source.len <= std.math.maxInt(u32));

        try require(machine.run(source), "the source overran its tokens", .{});

        assert(machine.raw.count() == machine.tokens.count());
        assert(machine.events.count() <= event_count_max);

        return machine.parser.build(
            source,
            machine.tokens.slice(),
            machine.raw.const_slice(),
            &machine.events,
            &machine.tree,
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

            if (node.kind == .source_file) {
                try machine.held.append(gpa, .{ .name = name, .offset = 0, .end = length });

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

        assert(std.mem.findScalar(Kind, &kinds, .source_file) == null);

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

        return rows_equal(&.{ .held = machine.held.items, .expected = machine.expected.items });
    }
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

const ParsedCase = struct {
    source: []const u8,
    nodes: []const Spelled,
};

const Range = struct {
    offset: u32,
    end: u32,
};

const Spelled = struct {
    kind: Kind,
    spelling: []const u8,
};

const Walked = enum {
    abstained,
    differs,
    matches,
};

const alphabet = "abc_09 \t\n\r()[]{}:,.=+-*/%<>!&|^~;'\"`@#$?procstructforifswitch" ++
    "\x00\xff\xc3\xa9";

const continuation: u8 = '\\';
const diagnostic_count_max: u32 = 0x0000_0400;
const event_count_max: u32 = 0x0040_0000;
const every_category = [_][]const u8{ "grammar", "not-odin", "shape" };
const file_count_max: u32 = 1 << 20;
const fixture_root = "tests/fixtures/odin";
const golden_root = "tests/fixtures/golden-odin";
const node_count_max: u32 = 0x0010_0000;
const none: u32 = std.math.maxInt(u32);
const not_odin = [_][]const u8{"not-odin"};
const raw_count_max: u32 = 0x0010_0000;
const report_lines_max: u32 = 24;
const report_shown_max: u32 = 3;
const residue_name = "residue-odin.json";
const skipped = [_]Kind{.error_node};
const soup_bytes_max: u32 = 512;
const soup_round_count: u32 = 512;
const source_bytes_max: u32 = 1 << 24;
const suite = "syntax_odin";
const token_count_max: u32 = 0x0010_0000;

const statements = [_][]const u8{
    "assignment_statement",
    "binary_expression",
    "block",
    "call_expression",
    "const_declaration",
    "defer_statement",
    "field",
    "for_statement",
    "identifier",
    "if_statement",
    "import_declaration",
    "member_expression",
    "procedure",
    "procedure_declaration",
    "return_statement",
    "struct_declaration",
    "switch_case",
    "switch_statement",
    "type",
    "var_declaration",
};

const unrepresented = [_][]const u8{
    "block_comment",
    "comment",
    "escape_sequence",
    "string_content",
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

    return std.mem.eql(u8, std.Io.Dir.path.extension(basename), ".odin");
}

fn fixtures(gpa: std.mem.Allocator) !corpus.Files {
    const found = try corpus.collect(gpa, fixture_root, source_bytes_max, corpus_selected);

    assert(found.slice().len <= file_count_max);
    if (found.slice().len > 1) assert(Fixture.less_than({}, found.slice()[0], found.slice()[1]));

    return found;
}

fn soup(random: *Random, buffer: *[soup_bytes_max]u8) []const u8 {
    const length = random.below(soup_bytes_max) + 1;

    assert(length > 0);
    assert(length <= buffer.len);

    for (buffer[0..length]) |*byte| byte.* = alphabet[random.below(alphabet.len)];

    return buffer[0..length];
}

const GoldenPath = struct {
    name: []const u8,
    root: []const u8,
};

const NamedSource = struct {
    name: []const u8,
    source: []const u8,
};

const RowComparison = struct {
    expected: []const Row,
    held: []const Row,
};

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
            trivia.gap_is_blank_continued(named.source, gap.span, continuation),
            "{s} carries a non-blank gap at {d} of {d} bytes",
            .{ named.name, gap.span.offset, gap.span.length },
        );

        try require(gap.span.offset >= end_previous, "{s} runs its gaps backwards", .{named.name});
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
                        &.{ .name = fixture.name, .source = fixture.source },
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
                    _ = try machine.parse(fixture.source);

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

fn diverges(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
) !bool {
    var golden: oracle.Golden = undefined;
    if (!try oracle.golden(gpa, &.{ .name = fixture.name, .root = root }, &golden)) return true;
    defer golden.deinit(gpa);

    assert(root.len > 0);
    assert(fixture.name.len > 0);

    if (golden.broken) return true;
    if (!machine.run(fixture.source)) return true;
    if (std.mem.findScalar(Kind, machine.raw.const_slice(), .error_token) != null) return true;

    _ = try machine.parse(fixture.source);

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

    _ = try machine.parse(fixture.source);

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

    _ = try machine.parse(fixture.source);

    if (try machine.walk_matches(gpa, fixture.source, golden.ast.items)) return .matches;

    if (differing) |held| {
        try report(
            gpa,
            &held.text,
            fixture.name,
            &.{ .held = machine.held.items, .expected = machine.expected.items },
        );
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

        if (std.mem.eql(u8, row.name, "source_file")) {
            try found.append(gpa, .{ .name = row.name, .offset = 0, .end = length });

            continue;
        }

        if (row.offset >= row.end) continue;

        try found.append(gpa, .{
            .name = row.name,
            .offset = row.offset,
            .end = trimmed(source, comments.items, .{ .offset = row.offset, .end = row.end }),
        });
    }

    Row.sort_slice(found.items);

    assert(found.items.len <= rows.len);
    if (found.items.len > 0) assert(found.items[0].offset <= found.items[0].end);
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
    assert(comments.len <= std.math.maxInt(u32));
    assert(range.offset < range.end);

    var held = range.end;

    assert(range.end <= source.len);

    for (0..comments.len + 1) |_| {
        held = blank_trimmed(source, .{ .offset = range.offset, .end = held });

        const active: Range = .{ .offset = range.offset, .end = held };
        const comment = comment_across(comments, active) orelse break;

        held = comment.offset;
    }

    assert(held >= range.offset);
    assert(held <= range.end);

    return held;
}

fn blank_trimmed(source: []const u8, range: Range) u32 {
    assert(range.offset <= range.end);

    var held = range.end;

    assert(range.end <= source.len);

    for (0..range.end - range.offset) |_| {
        if (held <= range.offset) break;
        if (!std.ascii.isWhitespace(source[held - 1])) break;

        held -= 1;
    }

    assert(held >= range.offset);

    return held;
}

fn comment_across(comments: []const Range, range: Range) ?Range {
    assert(range.offset <= range.end);
    assert(comments.len <= std.math.maxInt(u32));

    for (comments) |comment| {
        if (comment.end < range.end) continue;
        if (comment.offset >= range.end) continue;
        if (comment.offset <= range.offset) continue;
        return comment;
    }

    return null;
}

fn is_comment(name: []const u8) bool {
    assert(name.len > 0);
    assert(name.len < std.math.maxInt(u32));

    if (std.mem.eql(u8, name, "comment")) return true;
    return std.mem.eql(u8, name, "block_comment");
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
    assert(name.len > 0);
    assert(!rows_equal(comparison));

    const held = comparison.held;
    const expected = comparison.expected;
    var shown: u32 = 0;
    var mine: usize = 0;
    var theirs: usize = 0;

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

fn cases_parsed(cases: []const ParsedCase) !void {
    assert(cases.len > 0);

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (cases) |case| {
        assert(case.nodes.len > 0);

        try std.testing.expectEqual(.complete, try machine.parse(case.source));

        try require(
            machine.tree.diagnostic_slice().len == 0,
            "\"{s}\" parsed with an error",
            .{case.source},
        );

        for (case.nodes) |node| {
            try require(
                kind_spelled(machine, case.source, node),
                "\"{s}\" holds no {s} spelled \"{s}\"",
                .{ case.source, node.kind.name(), node.spelling },
            );
        }
    }
}

fn kind_spelled(machine: *const Machine, source: []const u8, spelled: Spelled) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(spelled.spelling.len > 0);

    const tokens = machine.tokens.slice();

    for (machine.tree.slice()) |node| {
        if (node.kind != spelled.kind) continue;

        const span = node.span(Token, tokens);

        assert(span.end() <= source.len);

        if (std.mem.eql(u8, source[span.offset..span.end()], spelled.spelling)) return true;
    }

    return false;
}

fn sources_accepted(sources: []const []const u8) !void {
    assert(sources.len > 0);

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (sources) |source| {
        assert(source.len > 0);

        const outcome = try machine.parse(source);

        try require(
            outcome == .complete,
            "\"{s}\" did not finish ({s})",
            .{ source, @tagName(outcome) },
        );

        const diagnostics = machine.tree.diagnostic_slice();

        try require(
            diagnostics.len == 0,
            "\"{s}\" reported {d} errors",
            .{ source, diagnostics.len },
        );
    }
}

fn sources_refused(sources: []const []const u8) !void {
    assert(sources.len > 0);

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (sources) |source| {
        assert(source.len > 0);

        _ = try machine.parse(source);

        try require(
            machine.tree.diagnostic_slice().len > 0,
            "\"{s}\" parsed without an error",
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
            &.{ .name = fixture.name, .source = fixture.source },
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
        try gaps_are_blank(&.{ .name = "byte soup", .source = source }, machine.tokens.slice());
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

    var carried = try oracle.residue_of(gpa, residue_name, &not_odin);
    defer carried.deinit(gpa);

    const no_golden: ?[]const u8 = null;
    const counted = try corpus_checked(.classify, gpa, &carried, no_golden, found.slice());

    try require(
        counted.compared >= floor.corpus_classify_odin,
        "the corpus lost its Odin files: {d} classified, floor {d}",
        .{ counted.compared, floor.corpus_classify_odin },
    );
}

test "the tree holds its invariants over the corpus" {
    const gpa = std.testing.allocator;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &not_odin);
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

        const outcome = try machine.parse(fixture.source);

        try require(outcome == .complete, "{s}", .{fixture.name});
        try census_matches(machine, golden.ast.items, fixture.name);

        compared += 1;
    }

    try require(compared == found.slice().len, "a fixture went uncompared", .{});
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
            try report(
                gpa,
                &lines,
                fixture.name,
                &.{ .held = machine.held.items, .expected = machine.expected.items },
            );
            std.debug.print("{s}", .{lines.items});

            return error.TestUnexpectedResult;
        }

        compared += 1;
    }

    try require(
        compared >= floor.fixture_walk_odin,
        "the Odin fixtures lost a walk: {d} compared, floor {d}",
        .{ compared, floor.fixture_walk_odin },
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
        counted.compared >= floor.corpus_census_odin,
        "the corpus lost its Odin files: {d} counted, {d} abstained, floor {d}",
        .{ counted.compared, counted.abstained, floor.corpus_census_odin },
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
        named >= floor.corpus_walk_odin,
        "the corpus lost its Odin files: {d} named, {d} abstained, floor {d}",
        .{ named, counted.abstained, floor.corpus_walk_odin },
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

    for (found_corpus.slice()) |*fixture| {
        if (!carried.contains(fixture.name)) continue;
        if (!machine.complete(fixture.source)) continue;

        try named.append(gpa, fixture.name);

        try require(
            try diverges(gpa, machine, held, fixture),
            "{s} matches its corpus golden and needs no residue row",
            .{fixture.name},
        );
    }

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

    _ = try machine.parse("package p\nwhen true x\n");

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);

    const held = machine.tree.diagnostic_slice()[0];

    try std.testing.expectEqual(Kind.brace_open, held.expected_kind(Kind).?);
    try std.testing.expectEqual(Kind.identifier, held.found_kind(Kind).?);

    const ended_source = "package p\nwhen true";

    _ = try machine.parse(ended_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);

    const ended = machine.tree.diagnostic_slice()[0];

    try std.testing.expectEqual(ended_source.len, ended.span.offset);
    try std.testing.expectEqual(0, ended.span.length);

    try std.testing.expectEqual(Kind.brace_open, ended.expected_kind(Kind).?);
    try std.testing.expectEqual(null, ended.found_kind(Kind));
}

test "an import names its path" {
    const gpa = std.testing.allocator;
    const pathless = [_][]const u8{ "import", "import()", "import fmt" };

    const pathed = [_][]const u8{
        "package p\nimport \"core:fmt\"\n",
        "package p\nimport fmt \"core:fmt\"\n",
        "package p\nforeign import lib { \"a\", \"b\" }\n",
    };

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (pathless) |source| {
        _ = try machine.parse(source);

        try require(
            machine.tree.diagnostic_slice().len > 0,
            "\"{s}\" parsed without an error",
            .{source},
        );
    }

    for (pathed) |source| {
        _ = try machine.parse(source);

        try require(
            machine.tree.diagnostic_slice().len == 0,
            "\"{s}\" parsed with an error",
            .{source},
        );
    }
}

test "a conditional expression holds a chain in its alternative, as the Odin compiler parses it" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const Case = struct { expression: []const u8, nested: []const u8 };

    const cases = [_]Case{
        .{ .expression = "a ? 1 : b ? 2 : 3", .nested = "b ? 2 : 3" },
        .{ .expression = "1 if a else 2 if b else 3", .nested = "2 if b else 3" },
        .{ .expression = "1 when a else 2 when b else 3", .nested = "2 when b else 3" },
        .{ .expression = "a ? b ? 1 : 2 : 3", .nested = "b ? 1 : 2" },
        .{ .expression = "a ? 1 if b else 2 : 3", .nested = "1 if b else 2" },
        .{ .expression = "a || b ? 1 : c + d", .nested = "a || b ? 1 : c + d" },
        .{ .expression = "y[a ? 1 : 2]", .nested = "a ? 1 : 2" },
        .{ .expression = "y[1:a ? 2 : 3]", .nested = "a ? 2 : 3" },
        .{ .expression = "y[a ? 1 : 2:]", .nested = "a ? 1 : 2" },
    };

    var buffer: [128]u8 = undefined;

    for (cases) |case| {
        const source = try std.mem.print(
            &buffer,
            "package p\n\nf :: proc() {{\n    x := {s}\n}}\n",
            .{case.expression},
        );

        _ = try machine.parse(source);

        try require(
            machine.tree.diagnostic_slice().len == 0,
            "\"{s}\" parsed with an error",
            .{case.expression},
        );

        try require(
            kind_spelled(machine, source, .{
                .kind = .ternary_expression,
                .spelling = case.nested,
            }),
            "\"{s}\" holds no conditional spelled \"{s}\"",
            .{ case.expression, case.nested },
        );
    }
}

test "true, false and nil are names wherever the Odin compiler takes an identifier" {
    try cases_parsed(&.{
        .{
            .source = "package p\nf :: proc(c: int, true, false: T, nil: T) -> T ---\n",
            .nodes = &.{
                .{ .kind = .parameter, .spelling = "true, false: T" },
                .{ .kind = .parameter, .spelling = "nil: T" },
                .{ .kind = .identifier_node, .spelling = "true" },
                .{ .kind = .identifier_node, .spelling = "false" },
                .{ .kind = .identifier_node, .spelling = "nil" },
            },
        },
        .{
            .source = "package p\nf :: proc() -> (true: int, nil: bool) {}\n",
            .nodes = &.{
                .{ .kind = .named_type, .spelling = "true: int" },
                .{ .kind = .named_type, .spelling = "nil: bool" },
            },
        },
        .{
            .source = "package p\nS :: struct {\n\ttrue: int,\n\tnil, a: bool,\n}\n",
            .nodes = &.{
                .{ .kind = .field, .spelling = "true: int" },
                .{ .kind = .field, .spelling = "nil, a: bool" },
            },
        },
        .{
            .source = "package p\nE :: enum { true, nil = 2 }\n",
            .nodes = &.{
                .{ .kind = .identifier_node, .spelling = "true" },
                .{ .kind = .identifier_node, .spelling = "nil" },
            },
        },
        .{
            .source = "package p\nf :: proc() {\n\ttrue: for {\n\t\tbreak true\n\t}\n}\n",
            .nodes = &.{
                .{
                    .kind = .label_statement,
                    .spelling = "true: for {\n\t\tbreak true\n\t}",
                },
                .{ .kind = .break_statement, .spelling = "break true" },
                .{ .kind = .identifier_node, .spelling = "true" },
            },
        },
        .{
            .source = "package p\nf :: proc() {\n\tx := E.true\n\tx->nil(1)\n}\n",
            .nodes = &.{
                .{ .kind = .member_expression, .spelling = "E.true" },
                .{ .kind = .selector_call_expression, .spelling = "x->nil(1)" },
            },
        },
        .{
            .source = "package p\nf :: proc() {\n\ttrue: int = 1\n\tx: ^true\n}\n",
            .nodes = &.{
                .{ .kind = .var_declaration, .spelling = "true: int = 1" },
                .{ .kind = .pointer_type, .spelling = "^true" },
                .{ .kind = .identifier_node, .spelling = "true" },
            },
        },
        .{
            .source = "package p\nfalse :: 1\ntrue, nil: int\n",
            .nodes = &.{
                .{ .kind = .identifier_node, .spelling = "false" },
                .{ .kind = .identifier_node, .spelling = "true" },
                .{ .kind = .identifier_node, .spelling = "nil" },
            },
        },
        .{
            .source = "package p\nf :: proc() {\n\ta, nil := 1, 2\n}\n",
            .nodes = &.{
                .{ .kind = .identifier_node, .spelling = "nil" },
            },
        },
        .{
            .source = "package p\n@(true = 1)\n@nil\nx := 1\n",
            .nodes = &.{
                .{ .kind = .attribute, .spelling = "@(true = 1)" },
                .{ .kind = .attribute, .spelling = "@nil" },
                .{ .kind = .identifier_node, .spelling = "true" },
                .{ .kind = .identifier_node, .spelling = "nil" },
            },
        },
    });
}

test "a procedure group puts a condition on any of its members" {
    try cases_parsed(&.{
        .{
            .source = "package p\nf :: proc {\n\ta where X,\n\tb,\n\tc where Y == 1,\n}\n",
            .nodes = &.{
                .{
                    .kind = .overloaded_procedure_declaration,
                    .spelling = "f :: proc {\n\ta where X,\n\tb,\n\tc where Y == 1,\n}",
                },
                .{ .kind = .where_clause, .spelling = "where X" },
                .{ .kind = .identifier_node, .spelling = "b" },
                .{ .kind = .where_clause, .spelling = "where Y == 1" },
            },
        },
        .{
            .source = "package p\nf :: proc() {\n\th(proc { a, b where X })\n}\n",
            .nodes = &.{
                .{ .kind = .call_expression, .spelling = "h(proc { a, b where X })" },
                .{ .kind = .where_clause, .spelling = "where X" },
                .{ .kind = .identifier_node, .spelling = "a" },
            },
        },
    });

    try sources_refused(&.{
        "package p\nf :: proc { a where X where Y, b }\n",
        "package p\nf :: proc { a where X, {\n",
        "package p\nf :: proc { a where, b }\n",
        "package p\nf :: proc { where X, b }\n",
        "package p\nf :: proc {}\n",
    });
}

test "a directive apart from its name leaves the names behind it to the parameter" {
    try cases_parsed(&.{
        .{
            .source = "package p\nf :: proc(#/* c */no_alias a, b: ^T) {}\n",
            .nodes = &.{.{ .kind = .parameter, .spelling = "#/* c */no_alias a, b: ^T" }},
        },
        .{
            .source = "package p\nf :: proc(# // c\n any_int a, b: int)\n",
            .nodes = &.{.{ .kind = .parameter, .spelling = "# // c\n any_int a, b: int" }},
        },
        .{
            .source = "package p\nf :: proc \"c\" (#c_vararg v: ..any)\n",
            .nodes = &.{.{ .kind = .parameter, .spelling = "#c_vararg v: ..any" }},
        },
    });

    try sources_refused(&.{"package p\nf :: proc(# /* c */ 1 a, b: int) {}\n"});
}

test "a record gives its polymorphic parameters defaults" {
    try cases_parsed(&.{
        .{
            .source = "package p\nS :: struct($T: typeid, $D: E = E.Both) { a: T }\n",
            .nodes = &.{
                .{
                    .kind = .polymorphic_parameters,
                    .spelling = "($T: typeid, $D: E = E.Both)",
                },
                .{ .kind = .member_expression, .spelling = "E.Both" },
                .{ .kind = .field, .spelling = "a: T" },
            },
        },
        .{
            .source = "package p\nU :: union($T: typeid, $N := 4) { T }\n",
            .nodes = &.{
                .{
                    .kind = .polymorphic_parameters,
                    .spelling = "($T: typeid, $N := 4)",
                },
                .{ .kind = .identifier_node, .spelling = "N" },
                .{ .kind = .number_node, .spelling = "4" },
            },
        },
    });

    try sources_refused(&.{
        "package p\nS :: struct($N: int =) { a: int }\n",
        "package p\nS :: struct($N :=) { a: int }\n",
    });
}

test "a polymorphic type names its arguments or leaves them open" {
    try cases_parsed(&.{
        .{
            .source = "package p\nv: Foo(T = []int, N = 4)\n",
            .nodes = &.{
                .{ .kind = .polymorphic_type, .spelling = "Foo(T = []int, N = 4)" },
                .{ .kind = .identifier_node, .spelling = "T" },
                .{ .kind = .array_type, .spelling = "[]int" },
                .{ .kind = .number_node, .spelling = "4" },
            },
        },
        .{
            .source = "package p\nv: Foo(..)\nw: Foo(int, ..)\n",
            .nodes = &.{
                .{ .kind = .polymorphic_type, .spelling = "Foo(..)" },
                .{ .kind = .polymorphic_type, .spelling = "Foo(int, ..)" },
                .{ .kind = .variadic_type, .spelling = ".." },
            },
        },
    });

    try sources_refused(&.{
        "package p\nf :: proc(a: ..)\n",
        "package p\nf :: proc() -> (int, ..) {}\n",
        "package p\nv: Foo(T = ..)\n",
    });
}

test "a parenthesized conditional type spans lines and holds a chain in its alternative" {
    try cases_parsed(&.{
        .{
            .source = "package p\nx: (\n\tuint when A else\n\tu32 when B else\n\tu64\n)\n",
            .nodes = &.{
                .{
                    .kind = .conditional_type,
                    .spelling = "(\n\tuint when A else\n\tu32 when B else\n\tu64\n)",
                },
                .{ .kind = .conditional_type, .spelling = "u32 when B else\n\tu64" },
                .{ .kind = .type, .spelling = "u64" },
            },
        },
        .{
            .source = "package p\nx: (int\n\twhen A\n\telse u32)\n",
            .nodes = &.{
                .{ .kind = .conditional_type, .spelling = "(int\n\twhen A\n\telse u32)" },
                .{ .kind = .type, .spelling = "u32" },
            },
        },
        .{
            .source = "package p\nx: (^int when X else []u8)\n",
            .nodes = &.{
                .{ .kind = .conditional_type, .spelling = "(^int when X else []u8)" },
                .{ .kind = .pointer_type, .spelling = "^int" },
                .{ .kind = .array_type, .spelling = "[]u8" },
            },
        },
        .{
            .source = "package p\nx: (#simd[4]f32 when X else f32)\n",
            .nodes = &.{
                .{ .kind = .conditional_type, .spelling = "(#simd[4]f32 when X else f32)" },
                .{ .kind = .array_type, .spelling = "[4]f32" },
            },
        },
        .{
            .source = "package p\nx := ^a + 1\n",
            .nodes = &.{
                .{ .kind = .binary_expression, .spelling = "^a + 1" },
                .{ .kind = .pointer_type, .spelling = "^a" },
            },
        },
    });
}

test "a where clause belongs to a procedure with a body" {
    try cases_parsed(&.{
        .{
            .source = "package p\nf :: proc(a: $T) -> T where A, B { return a }\n",
            .nodes = &.{.{ .kind = .where_clause, .spelling = "where A, B" }},
        },
    });

    try sources_refused(&.{
        "package p\nf :: proc(a: $T) -> T where X ---\n",
        "package p\nf :: proc(a: $T) -> T\n\twhere X ---\n",
        "package p\nf :: proc() {\n\tx := proc() where X ---\n}\n",
        "package p\nx: proc(a: int) where X\n",
        "package p\nT :: #type proc(a: int) where X\n",
    });
}

test "using declares the names it is given" {
    try cases_parsed(&.{
        .{
            .source = "package p\nf :: proc() {\n\tusing x := f()\n}\n",
            .nodes = &.{
                .{ .kind = .using_statement, .spelling = "using x := f()" },
                .{ .kind = .assignment_statement, .spelling = "x := f()" },
            },
        },
        .{
            .source = "package p\nf :: proc() {\n\tusing a, b: S = g()\n}\n",
            .nodes = &.{
                .{ .kind = .using_statement, .spelling = "using a, b: S = g()" },
                .{ .kind = .var_declaration, .spelling = "a, b: S = g()" },
            },
        },
        .{
            .source = "package p\nf :: proc() {\n\tusing a, b.c\n}\n",
            .nodes = &.{
                .{ .kind = .using_statement, .spelling = "using a, b.c" },
                .{ .kind = .member_expression, .spelling = "b.c" },
            },
        },
    });
}

test "an arrow selects a member without calling it" {
    try cases_parsed(&.{
        .{
            .source = "package p\nf :: proc() {\n\tx := a->b\n\ty := a->b->c(1)->d\n}\n",
            .nodes = &.{
                .{ .kind = .member_expression, .spelling = "a->b" },
                .{ .kind = .selector_call_expression, .spelling = "a->b->c(1)" },
                .{ .kind = .member_expression, .spelling = "a->b->c(1)->d" },
            },
        },
    });
}

test "an exclusive or assignment updates its target, as the Odin compiler parses it" {
    const source = "package p\nf :: proc() {\n\tcount: u32 = 12\n\tcount ~= 5\n\tcount &~= 5\n}\n";

    try cases_parsed(&.{
        .{
            .source = source,
            .nodes = &.{
                .{ .kind = .update_statement, .spelling = "count ~= 5" },
                .{ .kind = .update_statement, .spelling = "count &~= 5" },
            },
        },
    });

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse(source);

    try std.testing.expect(!kind_spelled(machine, source, .{
        .kind = .binary_expression,
        .spelling = "count ~= 5",
    }));

    try sources_refused(&.{
        "package p\nf :: proc() {\n\tcount: u32 = 12\n\tx := count ~= 5\n}\n",
    });
}

test "a statement takes a separator before another on its line, as the Odin compiler parses it" {
    try cases_parsed(&.{
        .{
            .source = "package p\r\n\r\nmain :: proc() {\r\n\tx: int = 1\r\n\t_ = x\r\n}\r\n",
            .nodes = &.{
                .{ .kind = .var_declaration, .spelling = "x: int = 1" },
                .{ .kind = .assignment_statement, .spelling = "_ = x" },
            },
        },
        .{
            .source = "package p; f :: proc() { x := 1; y := 2; _ = x; _ = y }",
            .nodes = &.{
                .{ .kind = .assignment_statement, .spelling = "y := 2" },
                .{ .kind = .assignment_statement, .spelling = "_ = y" },
            },
        },
        .{
            .source = "package p\nf :: proc() {\n\tx := 1 /* a\n\t*/ y := 2\n\t_, _ = x, y\n}\n",
            .nodes = &.{
                .{ .kind = .assignment_statement, .spelling = "x := 1" },
                .{ .kind = .assignment_statement, .spelling = "y := 2" },
            },
        },
        .{
            .source = "package p\nf :: proc() { return }\n",
            .nodes = &.{.{ .kind = .return_statement, .spelling = "return" }},
        },
        .{
            .source = "package p\nx :: 1 + \\\n2\ny :: 1 + \\\r\n2\n",
            .nodes = &.{
                .{ .kind = .binary_expression, .spelling = "1 + \\\n2" },
                .{ .kind = .binary_expression, .spelling = "1 + \\\r\n2" },
            },
        },
    });

    try sources_refused(&.{
        "package p\r\rmain :: proc() {\r\tx: int = \"a\"\r}\r",
        "package p import \"core:fmt\"\n",
        "package p\nx :: 1 y :: 2\n",
        "package p\nf :: proc() {} g :: proc() {}\n",
        "package p\na :: proc() {}\nb :: proc() {}\nf :: proc { a, b } g :: 1\n",
        "package p\nforeign import lib \"system:c\"\nforeign lib {} x :: 1\n",
        "package p\nf :: proc() {\n\tx := 1 y := 2\n\t_, _ = x, y\n}\n",
        "package p\ng :: proc() {}\nf :: proc() {\n\tg() g()\n}\n",
        "package p\ng :: proc() {}\nf :: proc() -> int {\n\treturn 1 g()\n}\n",
        "package p\ng :: proc() {}\nf :: proc() {\n\tdefer g() g()\n}\n",
        "package p\ng :: proc() {}\nf :: proc() {\n\tfor {\n\t\tbreak g()\n\t}\n}\n",
        "package p\nf :: proc() {\n\t#assert(true) x := 1\n\t_ = x\n}\n",
        "package p\nS :: struct { a: int }\nf :: proc() {\n\ts: S\n\tusing s x := 1\n\t_ = x\n}\n",
        "package p\nf :: proc() {\n\touter: for { break outer } x := 1\n\t_ = x\n}\n",
        "package p\nx :: 1 + \\\r2\n",
    });
}

test "a statement that ends in a block takes no separator before another, as odin check reads it" {
    try cases_parsed(&.{
        .{
            .source = "package p\nf :: proc() {\n\tif true {} x := 1\n\t_ = x\n}\n",
            .nodes = &.{
                .{ .kind = .if_statement, .spelling = "if true {}" },
                .{ .kind = .assignment_statement, .spelling = "x := 1" },
            },
        },
        .{
            .source = "package p\nf :: proc() {\n\tfor {break} x := 1\n\t_ = x\n}\n",
            .nodes = &.{
                .{ .kind = .for_statement, .spelling = "for {break}" },
                .{ .kind = .assignment_statement, .spelling = "x := 1" },
            },
        },
        .{
            .source = "package p\nf :: proc() -> int {\n\tdefer {} return 1\n}\n",
            .nodes = &.{
                .{ .kind = .defer_statement, .spelling = "defer {}" },
                .{ .kind = .return_statement, .spelling = "return 1" },
            },
        },
        .{
            .source = "package p\nf :: proc() {\n\t#no_bounds_check {} x := 1\n\t_ = x\n}\n",
            .nodes = &.{
                .{ .kind = .tag, .spelling = "#no_bounds_check" },
                .{ .kind = .assignment_statement, .spelling = "x := 1" },
            },
        },
        .{
            .source = "package p\nwhen true {} x :: 1\n",
            .nodes = &.{
                .{ .kind = .when_statement, .spelling = "when true {}" },
                .{ .kind = .const_declaration, .spelling = "x :: 1" },
            },
        },
        .{
            .source = "package a\n\nmain :: proc() {\n\ty := [4]int{}\n" ++
                "\t#unroll(4) for x in y {\n\t\t_ = x\n\t}\n}\n",
            .nodes = &.{.{ .kind = .for_statement, .spelling = "for x in y {\n\t\t_ = x\n\t}" }},
        },
    });
}

test "a tag, a label, or a literal suffix keeps a statement on its line" {
    try cases_parsed(&.{
        .{
            .source = "package p\n\nf :: proc(a: []int) -> int {\n" ++
                "\t#no_bounds_check return a[0]\n}\n",
            .nodes = &.{
                .{ .kind = .tag, .spelling = "#no_bounds_check" },
                .{ .kind = .return_statement, .spelling = "return a[0]" },
            },
        },
        .{
            .source = "package p\n\nf :: proc(list: []int) {\n" ++
                "\tloop: #reverse for x in list {\n\t\tif x > 0 do break loop\n\t}\n}\n",
            .nodes = &.{
                .{
                    .kind = .label_statement,
                    .spelling = "loop: #reverse for x in list {\n\t\tif x > 0 do break loop\n\t}",
                },
                .{ .kind = .tag, .spelling = "#reverse" },
            },
        },
        .{
            .source = "package p\n\nf :: proc(v: union{int, f32}) {\n" ++
                "\tloop: #partial switch x in v {\n\tcase int:\n\t\tbreak loop\n\t}\n}\n",
            .nodes = &.{
                .{ .kind = .tag, .spelling = "#partial" },
                .{ .kind = .break_statement, .spelling = "break loop" },
            },
        },
        .{
            .source = "package p\n\nf :: proc(a: []int) {\n" ++
                "\tdefer #no_bounds_check for i in 0 ..< 4 {\n\t\t_ = a[i]\n\t}\n}\n",
            .nodes = &.{
                .{
                    .kind = .defer_statement,
                    .spelling = "defer #no_bounds_check for i in 0 ..< 4 {\n\t\t_ = a[i]\n\t}",
                },
                .{ .kind = .for_statement, .spelling = "for i in 0 ..< 4 {\n\t\t_ = a[i]\n\t}" },
            },
        },
        .{
            .source = "package p\n\nX :: struct{x: int}{2}\nE :: enum{A, B}{}\n",
            .nodes = &.{
                .{ .kind = .const_declaration, .spelling = "X :: struct{x: int}{2}" },
                .{ .kind = .const_declaration, .spelling = "E :: enum{A, B}{}" },
            },
        },
    });
}

test "a declaration in a switch header leaves its separator to the header" {
    const source = "package p\ng :: proc() -> int { return 1 }\n" ++
        "f :: proc() {\n\tswitch x : int = g(); x {\n\tcase 1:\n\t}\n}\n";

    try cases_parsed(&.{
        .{
            .source = source,
            .nodes = &.{
                .{ .kind = .var_declaration, .spelling = "x : int = g()" },
                .{ .kind = .switch_case, .spelling = "case 1:" },
            },
        },
    });

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse(source);

    try std.testing.expect(!kind_spelled(machine, source, .{
        .kind = .@"struct",
        .spelling = "x {",
    }));
}

test "a procedure signature with neither a body nor --- is a procedure type" {
    const source = "package p\n\nRun :: proc(a, b, c, d, e, f, g, h: i32)\n\n" ++
        "wide :: proc(a, b, c, d, e, f, g, h: i32) {}\n\n" ++
        "main :: proc() {\n\tcallback: Run = wide\n\t_ = callback\n}\n";

    try cases_parsed(&.{
        .{
            .source = source,
            .nodes = &.{
                .{
                    .kind = .const_declaration,
                    .spelling = "Run :: proc(a, b, c, d, e, f, g, h: i32)",
                },
                .{ .kind = .procedure_type, .spelling = "proc(a, b, c, d, e, f, g, h: i32)" },
                .{
                    .kind = .procedure_declaration,
                    .spelling = "wide :: proc(a, b, c, d, e, f, g, h: i32) {}",
                },
            },
        },
        .{
            .source = "package p\n\nforeign import lib \"system:c\"\n\n" ++
                "foreign lib {\n\tputs :: proc(s: cstring) -> i32 ---\n}\n",
            .nodes = &.{
                .{
                    .kind = .procedure_declaration,
                    .spelling = "puts :: proc(s: cstring) -> i32 ---",
                },
                .{ .kind = .procedure, .spelling = "proc(s: cstring) -> i32 ---" },
                .{ .kind = .uninitialized, .spelling = "---" },
            },
        },
        .{
            .source = "package p\n\nsame :: proc(x: $T) -> T where T == int {\n\treturn x\n}\n\n" ++
                "fast :: proc() #no_bounds_check {\n}\n\n" ++
                "later :: proc(x: $T) -> T\n\twhere T == int\n{\n\treturn x\n}\n",
            .nodes = &.{
                .{
                    .kind = .procedure_declaration,
                    .spelling = "same :: proc(x: $T) -> T where T == int {\n\treturn x\n}",
                },
                .{
                    .kind = .procedure_declaration,
                    .spelling = "fast :: proc() #no_bounds_check {\n}",
                },
                .{
                    .kind = .procedure_declaration,
                    .spelling = "later :: proc(x: $T) -> T\n\twhere T == int\n{\n\treturn x\n}",
                },
            },
        },
    });

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse(source);

    try std.testing.expect(!kind_spelled(machine, source, .{
        .kind = .procedure_declaration,
        .spelling = "Run :: proc(a, b, c, d, e, f, g, h: i32)",
    }));

    try std.testing.expect(!kind_spelled(machine, source, .{
        .kind = .procedure,
        .spelling = "proc(a, b, c, d, e, f, g, h: i32)",
    }));
}

test "a procedure type in a signature leaves --- to its procedure, as odin check reads it" {
    const foreign = "package p\n\nforeign import libc \"system:c\"\n\nforeign libc {\n" ++
        "\tsignal :: proc(sig: i32, func: proc \"c\" (i32)) -> proc \"c\" (i32) ---\n}\n";

    try cases_parsed(&.{
        .{
            .source = foreign,
            .nodes = &.{
                .{
                    .kind = .procedure_declaration,
                    .spelling = "signal :: proc(sig: i32, func: proc \"c\" (i32)) -> " ++
                        "proc \"c\" (i32) ---",
                },
                .{
                    .kind = .procedure,
                    .spelling = "proc(sig: i32, func: proc \"c\" (i32)) -> proc \"c\" (i32) ---",
                },
                .{ .kind = .procedure_type, .spelling = "proc \"c\" (i32)" },
                .{ .kind = .uninitialized, .spelling = "---" },
            },
        },
        .{
            .source = "package p\n\nforeign import libc \"system:c\"\n\n" ++
                "foreign libc {\n\tnested :: proc() -> proc() -> proc(i32) ---\n}\n",
            .nodes = &.{
                .{
                    .kind = .procedure_declaration,
                    .spelling = "nested :: proc() -> proc() -> proc(i32) ---",
                },
                .{ .kind = .procedure, .spelling = "proc() -> proc() -> proc(i32) ---" },
                .{ .kind = .procedure_type, .spelling = "proc() -> proc(i32)" },
                .{ .kind = .procedure_type, .spelling = "proc(i32)" },
            },
        },
    });

    try sources_refused(&.{
        "package p\n\nT :: #type proc() ---\n",
    });

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse(foreign);

    try std.testing.expect(!kind_spelled(machine, foreign, .{
        .kind = .procedure_type,
        .spelling = "proc \"c\" (i32) ---",
    }));
}

test "an asm template takes a signature, specifications and instructions" {
    try cases_parsed(&.{
        .{
            .source = "package p\nf :: asm(a: i8) -> (r: i16) { movsx r, a; }\n",
            .nodes = &.{
                .{ .kind = .asm_template, .spelling = "asm(a: i8) -> (r: i16) { movsx r, a; }" },
                .{ .kind = .tuple_type, .spelling = "(r: i16)" },
                .{ .kind = .asm_instruction, .spelling = "movsx r, a" },
            },
        },
        .{
            .source = "package p\nf :: asm(a: i32) -> (r: i32) " ++
                "[a -> r, x: i32 = %eax #early, #volatile, #clobber %rax] {\n" ++
                "\tmov x, a\n\tinc r\n}\n",
            .nodes = &.{
                .{ .kind = .asm_specification, .spelling = "a -> r" },
                .{ .kind = .asm_specification, .spelling = "x: i32 = %eax #early" },
                .{ .kind = .asm_instruction, .spelling = "mov x, a" },
                .{ .kind = .asm_instruction, .spelling = "inc r" },
            },
        },
        .{
            .source = "package p\nf :: asm() {\n.loop:\n" ++
                "\tmov %rax, [%gs:%rbx + %rcx*8 - 16]:u64\n\tjmp .loop\n}\n",
            .nodes = &.{
                .{
                    .kind = .asm_instruction,
                    .spelling = "mov %rax, [%gs:%rbx + %rcx*8 - 16]:u64",
                },
                .{ .kind = .type, .spelling = "u64" },
                .{ .kind = .asm_instruction, .spelling = "jmp .loop" },
            },
        },
        .{
            .source = "package p\nf :: asm { a, b where X }\n",
            .nodes = &.{
                .{
                    .kind = .overloaded_procedure_declaration,
                    .spelling = "f :: asm { a, b where X }",
                },
                .{ .kind = .where_clause, .spelling = "where X" },
            },
        },
        .{
            .source = "package p\nmain :: proc() {\n\tg := asm { a, b }\n" ++
                "\tasm(a: i32) { mov %eax, a }(3)\n}\n",
            .nodes = &.{
                .{ .kind = .procedure_group, .spelling = "asm { a, b }" },
                .{ .kind = .call_expression, .spelling = "asm(a: i32) { mov %eax, a }(3)" },
                .{ .kind = .asm_template, .spelling = "asm(a: i32) { mov %eax, a }" },
            },
        },
    });
}

test "an asm template refuses what the Odin parser refuses in it" {
    try sources_refused(&.{
        "package p\nf :: asm(a: i32 = 4) { nop }\n",
        "package p\nf :: asm(a: i32) [a] { nop }\n",
        "package p\nf :: asm(a: i32) -> (r: i32) [a -> r: i32] { inc r }\n",
        "package p\nf :: asm() [#foo] { nop }\n",
        "package p\nf :: asm() { mov %in, %rbx }\n",
        "package p\nf :: asm() { #if a }\n",
        "package p\nf :: asm() { mov %rax, 4i }\n",
        "package p\nf :: asm() { nop\n",
        "package p\nf :: asm()\n",
        "package p\nf :: asm() where X { nop }\n",
        "package p\nf :: asm() { mov %rax, [[%rbx]] }\n",
        "package p\nf :: asm() [\n\tx: i32\n] { nop }\n",
        "package p\nf :: asm() { mov %rax, [%rbx]:u8 + 1 }\n",
        "package p\nf :: asm() { 4 }\n",
        "package p\nf :: asm {}\n",
    });
}

test "a block, a list or a literal still open at end of file is refused, as odin check reads it" {
    try cases_parsed(&.{
        .{
            .source = "package p\n\nx := [2]int{\n\t1,\n\t2\n}\n",
            .nodes = &.{.{ .kind = .struct_field, .spelling = "2" }},
        },
        .{
            .source = "package p\n\nx := f(\n\t1,\n\t2\n)\n",
            .nodes = &.{.{ .kind = .call_expression, .spelling = "f(\n\t1,\n\t2\n)" }},
        },
    });

    try sources_refused(&.{
        "package p\n\nf :: proc() {\n",
        "package p\n\nx := f(1",
        "package p\n\nx := [2]int{1, 2",
        "package p\n\nx := (1 + 2",
        "package p\n\nx := a[1",
        "package p\n\nf :: proc(a: int",
        "package p\n\nS :: struct {\n\ta: int,\n",
        "package p\n\nE :: enum {\n\tA,\n",
        "package p\n\nf :: proc() {\n\tif x {\n",
        "package p\n\nf :: proc() {\n\tswitch x {\n",
        "package p\n\nf :: proc { a, b",
        "package p\n\nx := f(1\n",
        "package p\n\nx := [2]int{1, 2\n",
        "package p\n\nf :: proc() {\n\tx := 1 // c\r}\n",
        "package p\n\nU :: union {\n\tint,\n",
        "package p\n\nB :: bit_field u8 {\n\ta: u8 | 1,\n",
        "package p\n\nf :: proc() {\n\tfor {\n",
        "package p\n\nf :: proc() {\n\twhen X {\n",
        "package p\n\nforeign import lib \"x\"\nforeign lib {\n",
        "package p\n\nx := map[int]int{1 = 2",
        "package p\n\nx: [2",
        "package p\n\n@(private",
        "package p\n\nT :: struct($N: int",
        "package p\n\nf :: proc() -> (a: int",
        "package p\n\nf :: proc() {\n\tdefer {\n",
        "package p\n\nx := S{a = 1",
        "package p\n\nf :: proc() {\n\tswitch x {\n\tcase 1:\n",
        "package p\n\nE :: enum int\n",
        "package p\n\nx := y.(int\n",
        "package p\n\nx := cast(int\n",
        "package p\n\nx := #config(A, 1\n",
        "package p\n\nx :: struct #align(4 {}\n",
    });
}

test "a record item takes a comma before another item, as odin check reads it" {
    try cases_parsed(&.{
        .{
            .source = "package p\n\nS :: struct {\n\ta: int\n}\n",
            .nodes = &.{.{ .kind = .field, .spelling = "a: int" }},
        },
        .{
            .source = "package p\n\nE :: enum {\n\tA\n}\n",
            .nodes = &.{.{ .kind = .identifier_node, .spelling = "A" }},
        },
        .{
            .source = "package p\n\nU :: union {\n\tint\n}\n",
            .nodes = &.{.{ .kind = .type, .spelling = "int" }},
        },
        .{
            .source = "package p\n\nB :: bit_field u8 {\n\ta: u8 | 1\n}\n",
            .nodes = &.{.{ .kind = .number_node, .spelling = "1" }},
        },
        .{
            .source = "package a\n\nB :: bit_field u8 { a: int | 4 `tag` }\n",
            .nodes = &.{.{ .kind = .string, .spelling = "`tag`" }},
        },
    });

    try sources_refused(&.{
        "package p\n\nS :: struct {\n\ta: int\n\tb: int\n}\n",
        "package p\n\nE :: enum {\n\tA\n\tB\n}\n",
        "package p\n\nU :: union {\n\tint\n\tf32\n}\n",
        "package p\n\nB :: bit_field u8 {\n\ta: u8 | 1\n\tb: u8 | 2\n}\n",
        "package p\n\nS :: struct { a: int; b: int }\n",
        "package p\n\nE :: enum { A B }\n",
        "package p\n\nU :: union { int f32 }\n",
        "package p\n\nS :: struct { a: int, b: int; }\n",
        "package p\n\nE :: enum { A; B }\n",
        "package p\n\nS :: struct { a: int b: int }\n",
    });
}

test "file tags validate name, arguments, and position before package" {
    try sources_accepted(&.{
        "#+build linux, darwin\npackage p\n",
        "#+build !js\npackage p\n",
        "#+build amd64, arm64\npackage p\n",
        "#+build linux amd64\npackage p\n",
        "#+vet unused shadowing\npackage p\n",
        "#+vet !style\npackage p\n",
        "#+feature dynamic-literals using-stmt\npackage p\n",
        "#+private\npackage p\n",
        "#+private file\npackage p\n",
        "#+private package\npackage p\n",
        "#+test\npackage p\n",
        "#+ignore\npackage p\n",
        "#+lazy\npackage p\n",
        "#+no-instrumentation\npackage p\n",
        "#+build-project-name demo\npackage p\n",
    });

    try sources_refused(&.{
        "#+nonsense\npackage p\n",
        "#+build nonsense\npackage p\n",
        "#+build wasm32 wasm32, wasm64p32\npackage p\n",
        "#+build !!\npackage p\n",
        "#+vet nonsense\npackage p\n",
        "#+vet unused, shadowing\npackage p\n",
        "#+feature nonsense\npackage p\n",
        "#+feature dynamic-literals, using-stmt\npackage p\n",
        "package p\n#+private\n",
    });
}

test "string escapes, rune literals, numbers, and triple-quoted strings are validated" {
    try sources_accepted(&.{
        "package p\nx :: \"a\\n\\t\\r\\a\\b\\e\\f\\v\\\\\\\"\\x41\\u0041\\U00000041\"\n",
        "package p\nc1 :: 'a'\nc2 :: '\\n'\nc3 :: '\\''\nc4 :: '\\x41'\nc5 :: '\\101'\n",
        "package p\nc6 :: '\\u0041'\nc7 :: '\\U00000041'\nc8 :: 'é'\nc9 :: '\\\"'\n",
        "package p\na :: 0b1010\nb :: 0o755\nc :: 0d123\nd :: 0z12\ne :: 0xDEAD_beef\n",
        "package p\nf :: 0h3c00\ng :: 0h3f80_0000\nh :: 0h3ff0000000000000\n",
        "package p\na :: 1.5\nb :: .5\nc :: 1e10\nd :: 1.5e-3\ne :: 2i\nf :: 3j\ng :: 4k\n",
        "package p\ns :: \"\"\"\n\tabc\n\t\"\"\"\n",
        "package p\ns :: \"\"\"\n\tabc\n\n\tdef\n\t\"\"\"\n",
        "package p\ns :: \"\"\"abc\"\"\"\n",
        "package p\ns :: ```\n\tabc\n\t```\n",
    });

    try sources_refused(&.{
        "package p\nx :: \"\\q\"\n",
        "package p\nx :: \"\\x4\"\n",
        "package p\nx :: \"\\u123\"\n",
        "package p\nx :: \"\\U1234567\"\n",
        "package p\nx :: \"\\U00110000\"\n",
        "package p\nx :: '\\q'\n",
        "package p\nx :: ''\n",
        "package p\nx :: 'ab'\n",
        "package p\nx :: '\\x4'\n",
        "package p\nx :: '\\777'\n",
        "package p\nx :: 0b102\n",
        "package p\nx :: 0o78\n",
        "package p\nx :: 0x\n",
        "package p\nx :: 0b\n",
        "package p\nx :: 0h123\n",
        "package p\nx :: 0h12345\n",
        "package p\nx :: 123abc\n",
        "package p\nx :: 1e\n",
        "package p\nx :: 1e+\n",
        "package p\ns :: \"\"\"\n\tabc\"\"\"\n",
        "package p\ns :: \"\"\"\nabc\n\t\"\"\"\n",
        "package p\ns :: \"\"\"\n  abc\n\t\"\"\"\n",
        "package p\ns :: \"\"\"\n\t\\q\n\t\"\"\"\n",
        "package p\ns :: ```\n\tabc```\n",
        "package p\ns :: \"\"\"abc\n\t\"\"\"\n",
    });
}

test "encoding errors, split directives, ellipsis, and unsupported operators match odin" {
    try sources_accepted(&.{
        "\xef\xbb\xbfpackage p\n",
        "package p\nα :: 1\n",
        "package p\nx :: 1 #! c\n",
        "package p\n#!/bin/sh\nx :: 1\n",
        "package p\n# assert(true)\n",
        "package p\nx :: #\nconfig(X, 1)\n",
        "package p\nf :: proc(args: ..int) {}\n",
        "package p\nf :: proc(a: int, m: map[int]int) -> bool { return a not_in m }\n",
    });

    try sources_refused(&.{
        "package p\n// a\x00b\n",
        "package p\nx :: \"a\x00b\"\n",
        "package p\nx :: \"\xff\"\n",
        "package p\n\n\xef\xbb\xbfx :: 1\n",
        "package p\n\nx :: 1 \xef\xbb\xbf+ 2\n",
        "package p\n// \xef\xbb\xbfhi\n",
        "package p\nx :: \"\xef\xbb\xbfhi\"\n",
        "package p\n\xf0\x9f\x98\x80 :: 1\n",
        "package p\nf :: proc() { x := #if }\n",
        "package p\nf :: proc(args: ...int) {}\n",
        "package p\nf :: proc() { x := ... }\n",
        "package p\nf :: proc(x: int) { ++x }\n",
        "package p\nf :: proc(x: int) { x++ }\n",
        "package p\nf :: proc(x: int) { x-- }\n",
        "package p\nf :: proc(x: int) { y := x++ }\n",
        "package p\nf :: proc() { x := 2 ** 3 }\n",
        "package p\nf :: proc(x: int) { x **= 3 }\n",
        "package p\nf :: proc() { notin := 1 }\n",
    });
}

test "missing values, types, operands, commas, and names are refused" {
    try sources_accepted(&.{
        "package p\nf :: proc() -> int { return 1, }\n",
        "package p\nf :: proc(c: bool) -> int { return 1 if c else 2 if c else 3 }\n",
        "package p\nf :: proc(c: bool) -> int { return c ? 1 : 2 }\n",
    });

    try sources_refused(&.{
        "package p\nf :: proc() {\n\tx :=\n}\n",
        "package p\nf :: proc() {\n\tx =\n}\n",
        "package p\nf :: proc() {\n\tx: int =\n}\n",
        "package p\nf :: proc() {\n\tx :\n}\n",
        "package p\nf :: proc() {\n\tusing\n}\n",
        "package p\nf :: proc(a: ) {}\n",
        "package p\nf :: proc() -> {}\n",
        "package p\nS :: struct {a: }\n",
        "package p\nf :: proc(v: any) { _ = v.() }\n",
        "package p\nB :: bit_set[0..<8;]\n",
        "package p\nE :: enum {A = , B}\n",
        "package p\n@(link_name=)\nx :: 1\n",
        "package p\nf :: proc() { s := S{a = } }\n",
        "package p\nf :: proc(x: int) { x -= }\n",
        "package p\nX ::\n",
        "package p\nX ::\nimport \"core:fmt\"\n",
        "package p\nf :: proc() { x := 1 + }\n",
        "package p\nf :: proc() { x := - }\n",
        "package p\nf :: proc() { g(1 +) }\n",
        "package p\nf :: proc() { x := / 2 }\n",
        "package p\nf :: proc(c: bool) { x := c ? 1 : }\n",
        "package p\nf :: proc() { x := cast(int) }\n",
        "package p\nf :: proc() { x := g() or_else }\n",
        "package p\nf :: proc() { x := 1 in }\n",
        "package p\nf :: proc() { x := () }\n",
        "package p\nf :: proc() { g(()) }\n",
        "package p\nf :: proc(a: []int) { x := a[] }\n",
        "package p\nf :: proc(x: int) { if if x == 1 {} }\n",
        "package p\nf :: proc(x: int) { switch x { case if: } }\n",
        "package p\nf :: proc() { x := 1 if true else if false else 2 }\n",
        "package p\nf :: proc() { x := 1 if true }\n",
        "package p\nf :: proc(x: int) { g() if x != 1 {} }\n",
    });
}

test "empty comma elements and missing required identifiers are refused" {
    try sources_refused(&.{
        "package p\nf :: proc() { g(1,, 2) }\n",
        "package p\nf :: proc() { x := []int{1,, 2} }\n",
        "package p\nS :: struct {a: int,, b: int}\n",
        "package p\nf :: proc(a: int,, b: int) {}\n",
        "package p\nE :: enum {A,, B}\n",
        "package p\nf :: proc(x: int) { switch x { case 1,, 2: } }\n",
        "package p\n@(cold,, private)\nf :: proc() {}\n",
        "package p\nf :: proc() -> int { return , 1 }\n",
        "package p\nf :: proc() { a, , b := 1, 2, 3 }\n",
        "package p\nf :: proc() { x := 1, }\n",
        "package p\nf :: proc(a: S) { x := a. }\n",
        "package p\nf :: proc(a: S) { x := a. + 1 }\n",
        "package p\nf :: proc(a: []int) { x := a[.] }\n",
        "package p\nS :: struct {: int}\n",
        "package p\n@(=1)\nx :: 1\n",
        "package p\n@\nx :: 1\n",
        "package p\nf :: proc(x: $) {}\n",
        "package p\nE :: enum {= 1}\n",
        "package p\nf :: proc() { g(1, = 2) }\n",
        "package p\nf :: proc() { g(= 2) }\n",
        "package p\nf :: proc() { g(=) }\n",
        "package p\nf :: proc() { s := S{= 1} }\n",
        "package p\nf :: proc() { s := S{a = 1, = 2} }\n",
    });
}

test "statement starters, scope rules, imports, packages, and or_return match odin" {
    try sources_accepted(&.{
        "package p\nimport \"core:fmt\"\nforeign import lib \"system:c\"\n",
        "package p\nf :: proc()\n{\n}\n",
        "package p\nwhen true {\n\tX :: 1\n}\n",
        "package p\nforeign import lib \"system:c\"\nforeign lib {\n\tf :: proc() ---\n}\n",
        "package p\nf :: proc() -> (int, bool) {\n\tx := (g() or_return) + 1\n" ++
            "\treturn x, true\n}\n",
        "package p\nf :: proc() -> (int, bool) {\n\treturn #force_inline g() or_return, true\n}\n",
    });

    try sources_refused(&.{
        "package p\nf :: proc() { .a = 1 }\n",
        "package p\nf :: proc(x: int) { cast(int)x }\n",
        "package p\nf :: proc() { map[int]int{} }\n",
        "package p\nf :: proc() { []int{1}[0] = 2 }\n",
        "package p\nf :: proc() { distinct int }\n",
        "package p\nf :: proc() { typeid }\n",
        "package p\nf :: proc() { --- }\n",
        "package p\nf :: proc() { , x }\n",
        "package p\nf :: proc() { ? }\n",
        "package p\nf :: proc() { == 1 }\n",
        "package p\nf :: proc() { if S{1}.a > 0 {} }\n",
        "package p\nif true {}\n",
        "package p\nfor {}\n",
        "package p\n{}\n",
        "package p\nreturn\n",
        "package p\nx = 1\n",
        "package p\nf()\n",
        "package p\nf :: proc()\n\n{\n}\n",
        "package p\nforeign import lib \"x\"\nforeign lib {\n\tx = 1\n}\n",
        "package p\nforeign import lib \"x\"\nforeign lib {\n\tif true {}\n}\n",
        "package p\nmain :: proc() {\n\timport \"core:fmt\"\n}\n",
        "package p\nmain :: proc() {\n\tforeign import lib \"system:c\"\n}\n",
        "package p\nwhen true {\n\timport \"core:fmt\"\n}\n",
        "x :: 1\n",
        "package\n",
        "package\nimport \"core:fmt\"\n",
        "package _\n",
        "package builtin\n",
        "package intrinsics\n",
        "package p\nf :: proc() { x := g() or_return + 1 }\n",
        "package p\nf :: proc() { x := -g() or_return }\n",
        "package p\nf :: proc() { x := g() or_return.y }\n",
        "package p\nf :: proc() { for { x := g() or_break + 1 } }\n",
        "package p\nf :: proc() { for { x := g() or_continue^ } }\n",
        "package p\nf :: proc() { x := g() or_return() }\n",
    });
}

test "directives, attributes, and directive combinations match odin" {
    try sources_accepted(&.{
        "package p\nE :: enum { A, B }\nX :: #partial #sparse [E]int { .A = 1 }\n",
        "package p\nE :: enum { A }\nf :: proc(e: E) { #partial lbl: switch e { case .A: } }\n",
        "package p\nf :: proc(xs: []int) { #reverse for i := 0; x in xs { _ = i; _ = x } }\n",
        "package p\nf :: proc() { if ! #force_inline g() { return } }\n",
        "package p\nf :: proc() { if #force_inline g() { return } }\n",
        "package p\n#bounds_check x: int = 1\n",
        "package p\nV :: #simd[4]f32\nS :: #soa[]int\nM :: #row_major matrix[2, 2]f32\n",
        "package p\n@(private)\nx :: 1\n",
        "package p\n@(default_calling_convention=\"c\")\nforeign lib {}\n",
    });

    try sources_refused(&.{
        "package p\nf :: proc() { #foo }\n",
        "package p\nf :: proc() { #load(\"x\") }\n",
        "package p\n#include \"x\"\n",
        "package p\n#config(X, 1)\n",
        "package p\nf :: proc() #foo {}\n",
        "package p\nf :: proc() -> int #require_results { return 1 }\n",
        "package p\nf :: proc(#foo a: int) {}\n",
        "package p\nS :: struct #foo {a: int}\n",
        "package p\nU :: union #packed {int}\n",
        "package p\nS :: struct {#no_alias a: int}\n",
        "package p\nf :: proc() { #partial if true {} }\n",
        "package p\nf :: proc() { x := #partial 1 }\n",
        "package p\nf :: proc() { #reverse for i := 0; i < 3; i += 1 {} }\n",
        "package p\nf :: proc() { #unroll if true {} }\n",
        "package p\nV :: #simd int\n",
        "package p\nV :: #soa S\n",
        "package p\nS :: #sparse int\n",
        "package p\nM :: #row_major [2]int\n",
        "package p\nf :: proc() { x := #force_inline g }\n",
        "package p\nf :: proc() { x := #must_tail 1 }\n",
        "package p\nf :: proc() { x := #must_tail proc() {} }\n",
        "package p\nf :: proc() { #bounds_check g() }\n",
        "package p\nf :: proc() { #assert }\n",
        "package p\nf :: proc() { #panic \"x\" }\n",
        "package p\nF :: proc() #optional_ok\n",
        "package p\nX :: #packed bit_set[E]\n",
        "package p\nf :: proc(y: int) { x := #caller_location y }\n",
        "package p\nX :: #any_int proc() {}\n",
        "package p\nS :: struct #packed #packed {a: int}\n",
        "package p\nS :: struct #align(4) #align(8) {a: int}\n",
        "package p\nU :: union #no_nil #no_nil {int, f32}\n",
        "package p\nU :: union #no_nil #shared_nil {^int}\n",
        "package p\nf :: proc() { #bounds_check #no_bounds_check {} }\n",
        "package p\nf :: proc() { #no_bounds_check\n#bounds_check {} }\n",
        "package p\nf :: proc() #no_bounds_check #no_bounds_check {}\n",
        "package p\nf :: proc() { @(private) if true {} }\n",
        "package p\nf :: proc() { @(private) g() }\n",
        "package p\nf :: proc() { @(private) x = 2 }\n",
        "package p\n@(private)\n",
    });
}

test "control flow, records, parameters, ranges, slices, and types match odin" {
    try sources_accepted(&.{
        "package p\nf :: proc() { #unroll for in 0..<3 {} }\n",
        "package p\nf :: proc(m: map[int]int) { for first := true; k, v in m { _ = first } }\n",
        "package p\nf :: proc() { defer g() }\n",
        "package p\nS :: struct { int, int }\nT :: struct { [2]int, ^f32 }\n",
        "package p\nf :: proc(int, f32) {}\ng :: proc(a, b: int) {}\n",
        "package p\nf :: proc() { proc() {}() }\n",
        "package p\nwhen true {} else when false {} else {}\n",
        "package p\nB :: bit_set[0..<8]\nX :: [dynamic; 10]int\n",
        "package p\nf :: proc(a: []int, m: matrix[2, 2]f32) { _ = a[1:2]; _ = m[0, 1] }\n",
        "package p\nB :: bit_field u32 {a: u8 | 3, b: u8 | 5}\n",
        "package p\nf :: proc() { x := &([dynamic]string){}; y := (int){}; _ = x; _ = y }\n",
        "package p\nS :: struct { a: int }\nf :: proc(x: S) { if x == {} {} }\n",
        "package p\nS :: struct { a: int }\nf :: proc(x: S) { if ({}) == x {} }\n",
        "package p\nf :: proc() { context.user_index = 1; x: typeid = int; _ = x }\n",
    });

    try sources_refused(&.{
        "package p\nf :: proc() { for in 0..<3 {} }\n",
        "package p\nf :: proc(v: any) { switch in v {} }\n",
        "package p\nf :: proc() { for := 1; true; {} }\n",
        "package p\nf :: proc() { for = 1; true; {} }\n",
        "package p\nf :: proc(x: int) { switch x {\n\tx = 2\n\tcase 1:\n\t} }\n",
        "package p\nf :: proc(x: int) { switch x {\n\tcase 1\n\t} }\n",
        "package p\nf :: proc() {\n\tdefer\n}\n",
        "package p\nf :: proc() { defer; }\n",
        "package p\nS :: struct {a u32}\n",
        "package p\nS :: struct {a: int, offset. i64}\n",
        "package p\nS :: struct {a: u8 | 3}\n",
        "package p\nS :: struct {using using b: B}\n",
        "package p\nS :: struct {a: int, f32}\n",
        "package p\nS :: struct {[2]int, a: f32}\n",
        "package p\nB :: bit_field u32 {a u32 | 3}\n",
        "package p\nf :: proc(z: ^A A) {}\n",
        "package p\nf :: proc(a: int, f32) {}\n",
        "package p\nmain :: proc() {\n\tproc() {}\n}\n",
        "package p\nwhen x := 1; x > 0 {}\n",
        "package p\nwhen true {} else if true {}\n",
        "package p\nf :: proc() { x := 0..<10 }\n",
        "package p\nf :: proc() { g(0..<10) }\n",
        "package p\nf :: proc(a: []int) { x := a[0..<2] }\n",
        "package p\nf :: proc(a: []int) { x := a[..<2] }\n",
        "package p\nf :: proc(a: []int) { x := a[..=1] }\n",
        "package p\nf :: proc(a: []int) { x := a[1:2:3] }\n",
        "package p\nB :: bit_field {a: u8 | 3}\n",
        "package p\nB :: bit_field u32 {a: u8}\n",
        "package p\nB :: bit_field u32 {a, b: u8 | 3}\n",
        "package p\nS :: struct\nx :: 1\n",
        "package p\nB :: bit_field u8\nx :: 1\n",
        "package p\nE :: enum u8\n\tA,\n}\n",
        "package p\nU :: union\n\tint,\n}\n",
        "package p\nM :: map int]int\n",
        "package p\nB :: bit_set E]\n",
        "package p\nM :: matrix 2, 2]f32\n",
        "package p\nM :: matrix[2]f32\n",
        "package p\nf :: proc(m: matrix[2, 2]f32) { x := m[0,] }\n",
        "package p\nX :: [dynamic; ]int\n",
        "package p\nX :: [dynamic, 5]int\n",
        "package p\nf :: proc(context: int) {}\n",
        "package p\nS :: struct {context: int}\n",
        "package p\nf :: proc(typeid: int) {}\n",
        "package p\nf :: proc() { typeid := 1 }\n",
        "package p\nf :: proc() { x := 0{} }\n",
        "package p\nf :: proc() { x := \"a\"{1} }\n",
        "package p\nf :: proc(a: []int) { x := a[0]{} }\n",
        "package p\nf :: proc() { x := ^int{} }\n",
        "package p\nf :: proc() { x := (1 + 2){} }\n",
        "package p\nf :: proc() { S{} = 1 }\n",
        "package p\nf :: proc() { x, {} = 1, 2 }\n",
        "package p\nS :: struct { a: int }\nf :: proc(x: S) { if {} == x {} }\n",
        "package p\nf :: proc(b: bool) { b if {\n\t} }\n",
        "package p\nf :: proc() { x := {\"a\", \"b\"}{ }\n",
        "package p\nx: -int\n",
        "package p\nx: &int\n",
        "package p\nx: .int\n",
        "package p\nA :: int\nx: A + A\n",
        "package p\nS :: struct {a: .int}\n",
        "package p\nf :: proc(a: u8 | 3) {}\n",
    });
}

test "an implicit selector takes no postfix operator" {
    try sources_accepted(&.{
        "package p\nE :: enum { a, b }\nf :: proc(x: E) -> bool { return .a == x }\n",
        "package p\nE :: enum { a, b }\nf :: proc(x: E) { switch x { case .a..=.b: } }\n",
        "package p\nE :: enum { a }\nf :: proc(m: Maybe(E)) -> E { return m.? or_else .a }\n",
        "package p\nE :: enum { a }\nf :: proc() { x := (.a).b; _ = x }\n",
        "package p\nE :: enum { a, b }\nf :: proc() { x: bit_set[E] = {.a} | {.b}; _ = x }\n",
    });

    try sources_refused(&.{
        "package p\nE :: enum { a }\nf :: proc() { x: E = .a(1); _ = x }\n",
        "package p\nE :: enum { a }\nf :: proc() { x: E = .a[0]; _ = x }\n",
        "package p\nE :: enum { a }\nf :: proc() { x: E = .a[:]; _ = x }\n",
        "package p\nE :: enum { a }\nf :: proc() { x: E = .a.b; _ = x }\n",
        "package p\nE :: enum { a }\nf :: proc() { x: E = .a^; _ = x }\n",
        "package p\nE :: enum { a }\nf :: proc() { x: E = .a{}; _ = x }\n",
        "package p\nE :: enum { a }\nf :: proc() { x: E = .a->b(); _ = x }\n",
        "package p\nE :: enum { a }\nf :: proc() { g(.a.b) }\n",
        "package p\nE :: enum { a }\nf :: proc() { x := -.a.b; _ = x }\n",
        "package p\nE :: enum { a }\nf :: proc() { x := cast(E).a.b; _ = x }\n",
        "package p\nE :: enum { a }\nf :: proc() { x: E = auto_cast .a.b; _ = x }\n",
        "package p\nE :: enum { a }\n" ++
            "f :: proc() -> (E, bool) { x := .a or_return; return x, true }\n",
        "package p\nE :: enum { a }\nf :: proc() { for { x := .a or_break; _ = x } }\n",
        "package p\nf :: proc() { a := .reinterpret([]u32, tmp[fwlen:2*fwlen]); _ = a }\n",
    });
}

test "an enum, union, or switch body requires its opening brace" {
    try sources_accepted(&.{
        "package p\nE :: enum u8\n{\n\tA,\n\tB,\n}\n",
        "package p\nU :: union #no_nil\n{\n\tint,\n}\n",
        "package p\nf :: proc(x: int) { switch x\n{\n\tcase 1:\n} }\n",
        "package p\nf :: proc(v: any) { switch t in v\n{\n\tcase int:\n} }\n",
    });

    try sources_refused(&.{
        "package p\nE :: enum u8\n\tA,\n\tB,\n}\n",
        "package p\nE :: enum\n\tA,\n}\n",
        "package p\nU :: union #no_nil\n\tint,\n}\n",
        "package p\nf :: proc(x: int) {\n\tswitch x\n\tcase 1:\n\t}\n}\n",
        "package p\nf :: proc(v: any) {\n\tswitch t in v\n\tcase int:\n\t}\n}\n",
        "package p\nf :: proc() {\n\tswitch\n\tcase true:\n\t}\n}\n",
        "package p\nx: enum u8\n\tA,\n}\n",
        "package p\nx: union #no_nil\n\tint,\n}\n",
    });
}

test "a call or compound literal forbids a line break before a comma, equals, or operator" {
    try sources_accepted(&.{
        "package p\nf :: proc() { g(\n\t1,\n\t2,\n) }\n",
        "package p\nf :: proc() { g(\n\t1\n) }\n",
        "package p\nf :: proc() { x := []int{\n\t1,\n\t2\n}; _ = x }\n",
        "package p\nS :: struct { a: int }\nf :: proc() { s := S{\n\ta =\n\t1,\n}; _ = s }\n",
        "package p\nf :: proc() { g(\n\ta =\n\t1,\n) }\n",
        "package p\nf :: proc() { g((1\n\t+ 2)) }\n",
        "package p\nf :: proc(m: matrix[2, 2]f32) { _ = m[0\n\t, 1] }\n",
        "package p\nf :: proc(a: []int) { _ = a[0\n\t: 1] }\n",
        "package p\nf :: proc(a: []int) { _ = a[0\n\t+ 1] }\n",
        "package p\nf :: proc() { g(1 +\n\t2) }\n",
        "package p\nS :: struct { a: int }\nf :: proc(s: S) { g(s.\n\ta) }\n",
        "package p\nf :: proc() { g(1\n// comment\n) }\n",
        "package p\nF :: enum { A, B }\nf :: proc(x: bit_set[F]) {\n" ++
            "\tswitch x & {.A, .B} {\n\tcase {.A}:\n\t}\n}\n",
        "package p\nS :: struct { a: int }\nf :: proc(x: S) { for x == {} { break } }\n",
    });

    try sources_refused(&.{
        "package p\nf :: proc() { g(\n\t1\n\t, 2,\n) }\n",
        "package p\nf :: proc() { x := []int{\n\t1\n\t, 2,\n}; _ = x }\n",
        "package p\nf :: proc() { g(1\n\t+ 2) }\n",
        "package p\nS :: struct { a: int }\nf :: proc() { s := S{\n\ta\n\t= 1,\n}; _ = s }\n",
        "package p\nf :: proc() { g(\n\ta\n\t= 1,\n) }\n",
        "package p\nS :: struct { a, b: int }\n" ++
            "f :: proc() { s := S{\n\ta = 1\n\tb = 2\n}; _ = s }\n",
        "package p\nS :: struct { a: int }\nf :: proc(s: S) { g(s\n\t.a) }\n",
        "package p\nf :: proc(c: bool) { g(c ? 1\n\t: 2) }\n",
        "package p\nf :: proc(c: bool) { g(1 if c\n\telse 2) }\n",
        "package p\nf :: proc() { x := [4]int{0\n\t..= 1 = 2}; _ = x }\n",
    });
}

test "a stray token inside a switch is rejected" {
    try sources_accepted(&.{
        "package p\nf :: proc(x: int) { switch x { case 1: g(1); case: } }\n",
        "package p\nf :: proc(x: int) { switch x { case 1:\n\t;\n} }\n",
    });

    try sources_refused(&.{
        "package p\nf :: proc(x: int) { switch x {\n\tcase 1:\n\t\t)\n} }\n",
        "package p\nf :: proc(x: int) { switch x {\n\tcase:\n\t\t]\n} }\n",
        "package p\nf :: proc(x: int) { switch x {\n\tcase 1:\n\t\telse\n} }\n",
        "package p\nf :: proc(x: int) { switch x {\n\tcase 1:\n\t\t: g(1)\n} }\n",
        "package p\nf :: proc(x: int) { switch x {\n\t)\n\tcase 1:\n} }\n",
        "package p\nf :: proc(x: int) { switch x {\n\tcase 1:\n\t\tcurr := ftell(file) )\n} }\n",
    });
}

test "an attribute list ignores line breaks before commas, equals, and inside values" {
    try sources_accepted(&.{
        "package p\n@(\n\tcold\n\t, private\n)\nf :: proc() {}\n",
        "package p\n@(cold\n, private)\nf :: proc() {}\n",
        "package p\n@(\n\tlink_name\n\t= \"g\"\n)\nf :: proc() {}\n",
        "package p\n@(\n\tlink_name =\n\t\"g\"\n\t, cold\n)\nf :: proc() {}\n",
        "package p\n@(\n\tlink_name = \"a\"\n\t+ \"b\"\n)\nf :: proc() {}\n",
        "package p\n@(\n\tcold\n\t,\n)\nf :: proc() {}\n",
    });

    try sources_refused(&.{
        "package p\n@(cold\nprivate)\nf :: proc() {}\n",
        "package p\n@(link_name = \"g\"\ncold)\nf :: proc() {}\n",
    });
}

test "double dots open a spread only at the start of a positional call argument" {
    try sources_accepted(&.{
        "package p\nf :: proc(xs: ..int) {}\nmain :: proc() { xs := []int{1}; f(..xs) }\n",
        "package p\nf :: proc(a: int, xs: ..int) {}\n" ++
            "main :: proc() { xs := []int{1}; f(1, ..xs) }\n",
        "package p\nf :: proc(xs: ..int) {}\nmain :: proc() { xs := []int{1}; f(...xs) }\n",
        "package p\nf :: proc(xs: ..int, y := 0) {}\n" ++
            "main :: proc() { xs := []int{1}; f(..xs, y = 1) }\n",
        "package p\nS :: struct { f: proc(..int) }\n" ++
            "main :: proc() { s: S; xs := []int{1}; s->f(..xs); s.f(..xs) }\n",
        "package p\nf :: proc(xs: ..int) {}\n" ++
            "main :: proc() { xs := []int{1}; #force_inline f(..xs) }\n",
        "package p\nmain :: proc() { #assert(..true) }\n",
    });

    try sources_refused(&.{
        "package p\nf :: proc(args: ...int) {}\n",
        "package p\nmain :: proc() { x := ... }\n",
        "package p\nmain :: proc() { y := 1; x := ..y; _ = x }\n",
        "package p\nmain :: proc() { y := 1; x := ...y; _ = x }\n",
        "package p\nmain :: proc() { x := ...1; _ = x }\n",
        "package p\nf :: proc() -> int { y := 1; return ...y }\n",
        "package p\nmain :: proc() { y := 1; x := [1]int{...y}; _ = x }\n",
        "package p\nmain :: proc() { y := 1; x := 1 + ..y; _ = x }\n",
        "package p\nmain :: proc() { y := 1; switch y { case ..1: } }\n",
        "package p\nmain :: proc() { y := [2]int{}; x := y[..1]; _ = x }\n",
        "package p\nE :: enum { A }\nmain :: proc() { x := ...A; _ = x }\n",
        "package p\nf :: proc(xs: ..int) {}\nmain :: proc() { xs := []int{1}; f(xs = ..xs) }\n",
        "package p\nf :: proc(xs: ..int) {}\nmain :: proc() { xs := []int{1}; f(1 + ..xs) }\n",
        "package p\nf :: proc(xs: ..int) {}\nmain :: proc() { xs := []int{1}; f((..xs)) }\n",
        "package p\nf :: proc(xs: ..int) {}\nmain :: proc() { xs := []int{1}; f(....xs) }\n",
        "package p\nf :: proc(xs: ..int) {}\nmain :: proc() { xs := []int{1}; f(-..xs) }\n",
        "package p\nf :: proc(xs: ..int) {}\n" ++
            "main :: proc() { xs := []int{1}; f(#force_inline ..xs) }\n",
        "package p\nf :: proc(xs: ..int) {}\nmain :: proc() { f(..) }\n",
    });

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const dots_source = "package p\n\nmain :: proc() {\n\tx := ...\n}\n";

    _ = try machine.parse(dots_source);

    const diagnostics = machine.tree.diagnostic_slice();

    try std.testing.expect(diagnostics.len > 0);
    try std.testing.expectEqual(
        std.mem.find(u8, dots_source, "...").?,
        diagnostics[0].span.offset,
    );
}

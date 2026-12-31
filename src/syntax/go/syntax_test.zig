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
const raw_of = @import("../raw.zig").raw_of;
const oracle = @import("../../testing/oracle.zig");
const oracle_names = @import("../testing/names.zig");
const stripe = @import("../../testing/stripe.zig");
const tally = @import("../../testing/tally.zig");
const trivia = @import("../trivia.zig");
const Events = EventsType(Kind);
const Node = Tree.Node;
const Row = oracle.Row;
const Tree = TreeType(Kind);

pub const Machine = struct {
    attributes: std.ArrayList(Row),
    comments: std.ArrayList(Range),
    events: Events,
    expected: std.ArrayList(Row),
    held: std.ArrayList(Row),
    lexed: Tokens,
    parser: Parser,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    pub fn create(gpa: std.mem.Allocator) !*Machine {
        const machine = try gpa.create(Machine);
        errdefer gpa.destroy(machine);

        try machine.events.init(gpa, event_count_max);
        errdefer machine.events.deinit(gpa);

        machine.lexed = try .init(gpa, token_count_max);
        errdefer machine.lexed.deinit(gpa);

        machine.raw = try .init(gpa, raw_count_max);
        errdefer machine.raw.deinit(gpa);

        machine.tokens = try .init(gpa, token_count_max);
        errdefer machine.tokens.deinit(gpa);

        machine.tree = try .init(gpa, .{
            .diagnostic_count_max = diagnostic_count_max,
            .node_count_max = node_count_max,
        });
        machine.attributes = .empty;
        machine.comments = .empty;
        machine.expected = .empty;
        machine.held = .empty;

        assert(machine.raw.capacity() == machine.tokens.items.capacity());
        assert(machine.tree.count() == 0);

        return machine;
    }

    pub fn destroy(machine: *Machine, gpa: std.mem.Allocator) void {
        assert(machine.raw.capacity() == raw_count_max);
        assert(machine.tokens.items.capacity() == token_count_max);

        machine.attributes.deinit(gpa);
        machine.comments.deinit(gpa);
        machine.held.deinit(gpa);
        machine.expected.deinit(gpa);
        machine.tree.deinit(gpa);
        machine.tokens.deinit(gpa);
        machine.raw.deinit(gpa);
        machine.lexed.deinit(gpa);
        machine.events.deinit(gpa);
        gpa.destroy(machine);
    }

    fn complete(machine: *Machine, source: []const u8) bool {
        assert(source.len <= std.math.maxInt(u32));

        machine.lexed.clear();

        lex(source, &machine.lexed) catch |err| switch (err) {
            error.Truncated => return false,
        };

        assert(!machine.lexed.items.full() or machine.lexed.count() > 0);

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

            if (node.kind == .file) {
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

        assert(std.mem.findScalar(Kind, &kinds, .file) == null);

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
        try machine.comments_collect(gpa);
        try attributes_gather(gpa, rows, &machine.attributes);

        const comments = machine.comments.items;
        const attributes = machine.attributes.items;

        try wanted(
            gpa,
            source,
            comments,
            &.{ .attributes = attributes, .rows = rows },
            &machine.expected,
        );

        assert(machine.held.items.len <= machine.tree.count());
        assert(machine.expected.items.len <= rows.len);

        return rows_equal(&.{ .held = machine.held.items, .expected = machine.expected.items });
    }

    fn comments_collect(machine: *Machine, gpa: std.mem.Allocator) !void {
        const raw = machine.raw.const_slice();
        const tokens = machine.tokens.slice();

        assert(raw.len == tokens.len);

        machine.comments.clearRetainingCapacity();

        for (raw, tokens) |kind, token| {
            if (kind != .comment) continue;

            try machine.comments.append(gpa, .{ .offset = token.offset, .end = token.end() });
        }

        assert(machine.comments.items.len <= tokens.len);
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

const Range = struct {
    offset: u32,
    end: u32,
};

const Walked = enum {
    abstained,
    differs,
    matches,
};

const alphabet = "abc_09 \t\n\r()[]{}:,.=+-*/%<>!&|^~;'\"\\`funcvarypeinterfaceswitch" ++
    "\x00\xff\xc3\xa9";

const arm_count: u32 = 400;
const diagnostic_count_max: u32 = 0x0000_0400;
const event_count_max: u32 = 0x0030_0000;
const every_category = [_][]const u8{ "not-go", "shape" };
const file_count_max: u32 = 1 << 20;
const fixture_root = "tests/fixtures/go";
const golden_root = "tests/fixtures/golden-go";
const node_count_max: u32 = 0x0010_0000;
const none: u32 = std.math.maxInt(u32);
const not_go = [_][]const u8{"not-go"};
const raw_count_max: u32 = 0x0010_0000;
const report_lines_max: u32 = 24;
const report_shown_max: u32 = 3;
const residue_name = "residue-go.json";
const skipped = [_]Kind{.error_node};
const soup_bytes_max: u32 = 512;
const soup_round_count: u32 = 512;
const source_bytes_max: u32 = 1 << 24;
const suite = "syntax_go";
const token_count_max: u32 = 0x0010_0000;

const statements = [_][]const u8{
    "AssignStmt",
    "BlockStmt",
    "BranchStmt",
    "CaseClause",
    "CommClause",
    "DeclStmt",
    "DeferStmt",
    "ExprStmt",
    "ForStmt",
    "FuncDecl",
    "GenDecl",
    "GoStmt",
    "IfStmt",
    "IncDecStmt",
    "LabeledStmt",
    "RangeStmt",
    "ReturnStmt",
    "SelectStmt",
    "SendStmt",
    "SwitchStmt",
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

    return std.mem.eql(u8, std.Io.Dir.path.extension(basename), ".go");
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

const WantedInput = struct {
    attributes: []const Row,
    rows: []const Row,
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
            trivia.gap_is_blank(named.source, gap.span),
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
    comments: []const Range,
    input: *const WantedInput,
    found: *std.ArrayList(Row),
) !void {
    assert(source.len <= std.math.maxInt(u32));
    assert(comments.len <= std.math.maxInt(u32));
    assert(input.attributes.len <= std.math.maxInt(u32));
    assert(input.rows.len <= std.math.maxInt(u32));

    const attributes = input.attributes;
    const rows = input.rows;
    const length: u32 = @intCast(source.len);

    found.clearRetainingCapacity();

    for (rows) |row| {
        if (std.mem.eql(u8, row.name, "File")) {
            try found.append(gpa, .{ .name = row.name, .offset = 0, .end = length });

            continue;
        }

        if (row.offset >= row.end) continue;
        if (inside_comment(comments, row)) continue;

        try found.append(gpa, .{
            .name = row.name,
            .offset = started(source, comments, attributes, rows.len, row),
            .end = row.end,
        });
    }

    Row.sort_slice(found.items);

    assert(found.items.len <= rows.len);
    if (found.items.len > 0) assert(found.items[0].offset <= found.items[0].end);
}

fn inside_comment(comments: []const Range, row: Row) bool {
    assert(row.offset < row.end);
    assert(comments.len <= token_count_max);

    const comment = comment_before(comments, row.offset) orelse return false;

    assert(comment.offset <= row.offset);

    return row.end <= comment.end;
}

fn comment_before(comments: []const Range, offset: u32) ?Range {
    assert(comments.len <= std.math.maxInt(u32));
    assert(offset < none);

    const after = std.sort.partitionPoint(Range, comments, offset, comment_started);

    assert(after <= comments.len);
    if (after < comments.len) assert(comments[after].offset > offset);

    if (after == 0) return null;
    return comments[after - 1];
}

fn comment_started(offset: u32, comment: Range) bool {
    return comment.offset <= offset;
}

fn started(
    source: []const u8,
    comments: []const Range,
    attributes: []const Row,
    row_count: usize,
    row: Row,
) u32 {
    assert(comments.len <= std.math.maxInt(u32));
    assert(attributes.len <= std.math.maxInt(u32));
    assert(row_count < none);
    assert(row.offset < row.end);

    const expression = std.mem.startsWith(u8, row.name, "Expr");
    var start = row.offset;

    assert(row.end <= source.len);

    for (0..comments.len + row_count + 1) |_| {
        const held = start;

        start = advanced(source, comments, .{ .offset = start, .end = row.end });

        if (expression) {
            start = past_attributes(
                source,
                attributes,
                row_count,
                .{ .offset = start, .end = row.end },
            );
        }
        if (start == held) break;
    }

    assert(start >= row.offset);

    return start;
}

fn past_attributes(
    source: []const u8,
    attributes: []const Row,
    row_count: usize,
    range: Range,
) u32 {
    assert(range.offset < none);

    var held = range.offset;

    assert(range.end <= source.len);
    assert(attributes.len <= row_count);

    for (0..row_count) |_| {
        const found = attribute_at(attributes, .{ .offset = held, .end = range.end }) orelse {
            return held;
        };

        held = blank_skipped(source, .{ .offset = found.end, .end = range.end });
    }

    return held;
}

fn attribute_at(attributes: []const Row, range: Range) ?Row {
    assert(attributes.len <= std.math.maxInt(u32));
    assert(range.offset < none);

    const first = std.sort.partitionPoint(Row, attributes, range.offset, attribute_before);

    assert(first <= attributes.len);
    if (first > 0) assert(attributes[first - 1].offset < range.offset);

    for (attributes[first..]) |attribute| {
        if (attribute.offset != range.offset) return null;
        if (attribute.end <= range.end) return attribute;
    }

    return null;
}

fn attribute_before(offset: u32, attribute: Row) bool {
    assert(attribute.offset <= attribute.end);

    return attribute.offset < offset;
}

fn attributes_gather(
    gpa: std.mem.Allocator,
    rows: []const Row,
    attributes: *std.ArrayList(Row),
) !void {
    assert(rows.len <= std.math.maxInt(u32));

    attributes.clearRetainingCapacity();

    for (rows) |row| {
        if (std.mem.eql(u8, row.name, "Attribute")) try attributes.append(gpa, row);
    }

    std.mem.sort(Row, attributes.items, {}, attribute_less_than);

    assert(attributes.items.len <= rows.len);
    if (attributes.items.len > 1) assert(attributes.items[0].offset <= attributes.items[1].offset);
}

fn attribute_less_than(context: void, left: Row, right: Row) bool {
    _ = context;

    assert(left.name.len > 0);
    assert(right.name.len > 0);

    return left.offset < right.offset;
}

fn advanced(source: []const u8, comments: []const Range, range: Range) u32 {
    assert(range.offset < none);

    var held = range.offset;

    assert(range.end <= source.len);
    assert(comments.len <= token_count_max);

    for (0..comments.len + 1) |_| {
        const comment = comment_holding(comments, held) orelse break;

        held = blank_skipped(source, .{ .offset = comment.end, .end = range.end });
    }

    return held;
}

fn comment_holding(comments: []const Range, offset: u32) ?Range {
    assert(comments.len <= token_count_max);
    assert(offset < none);

    const comment = comment_before(comments, offset) orelse return null;

    assert(comment.offset <= offset);

    if (offset < comment.end) return comment;
    return null;
}

fn blank_skipped(source: []const u8, range: Range) u32 {
    assert(range.offset < std.math.maxInt(u32));

    var held = range.offset;

    assert(range.end <= source.len);

    for (0..range.end -| range.offset) |_| {
        if (held >= range.end) break;
        if (!std.ascii.isWhitespace(source[held])) break;

        held += 1;
    }

    assert(held >= range.offset);

    return held;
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

    var carried = try oracle.residue_of(gpa, residue_name, &not_go);
    defer carried.deinit(gpa);

    const no_golden: ?[]const u8 = null;
    const counted = try corpus_checked(.classify, gpa, &carried, no_golden, found.slice());

    try require(
        counted.compared >= floor.corpus_classify_go,
        "the corpus lost its Go files: {d} classified, floor {d}",
        .{ counted.compared, floor.corpus_classify_go },
    );
}

test "the tree holds its invariants over the corpus" {
    const gpa = std.testing.allocator;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &not_go);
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
        compared >= floor.fixture_walk_go,
        "the Go fixtures lost a walk: {d} compared, floor {d}",
        .{ compared, floor.fixture_walk_go },
    );
}

test "the statement census matches the corpus goldens" {
    const gpa = std.testing.allocator;
    const held = corpus.named(.golden) orelse return error.SkipZigTest;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &not_go);
    defer carried.deinit(gpa);

    const counted = try corpus_checked(.census, gpa, &carried, held, found.slice());

    try require(
        counted.compared >= floor.corpus_census_go,
        "the corpus lost its Go files: {d} counted, {d} abstained, floor {d}",
        .{ counted.compared, counted.abstained, floor.corpus_census_go },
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
        named >= floor.corpus_walk_go,
        "the corpus lost its Go files: {d} named, {d} abstained, floor {d}",
        .{ named, counted.abstained, floor.corpus_walk_go },
    );

    try walk_reported(gpa, &carried, held, found.slice(), &counted);
}

test "a long else if chain parses without exhausting the nesting bound" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "package p\n\nfunc run(x int) {\n\tif x == 0 {\n");

    for (1..arm_count) |arm| {
        try source.print(gpa, "\t}} else if x == {d} {{\n", .{arm});
    }

    try source.appendSlice(gpa, "\t}\n}\n");

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(Structure.complete, try machine.parse(source.items));
    try std.testing.expectEqual(@as(usize, 0), machine.tree.diagnostic_slice().len);
}

test "a declaration without a name is an error" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "package p\nfunc",
        "package p\nfunc {}",
        "package p\ntype",
        "package p\nconst",
        "package p\nvar",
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
}

test "an unterminated block comment is an error" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse("package p\n/*");

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);

    _ = try machine.parse("package p\n/* held */\n");

    try std.testing.expectEqual(@as(usize, 0), machine.tree.diagnostic_slice().len);
}

test "an unterminated string or rune is an error" {
    const gpa = std.testing.allocator;

    const unclosed = [_][]const u8{
        "package p\nimport `x",
        "package p\nvar s = `x",
        "package p\nvar s = \"x",
        "package p\nvar r = 'a",
    };

    const closed = [_][]const u8{
        "package p\nvar s = `a\\`\n",
        "package p\nvar s = \"a\\\"b\"\n",
        "package p\nvar r = '\\''\n",
    };

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (unclosed) |source| {
        _ = try machine.parse(source);

        try require(
            machine.tree.diagnostic_slice().len > 0,
            "\"{s}\" parsed without an error",
            .{source},
        );
    }

    for (closed) |source| {
        _ = try machine.parse(source);

        try require(
            machine.tree.diagnostic_slice().len == 0,
            "\"{s}\" parsed with an error",
            .{source},
        );
    }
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

    _ = try machine.parse("package p\nfunc f() {\n\tswitch x {\n\tcase 1\n\t}\n}\n");

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);

    const held = machine.tree.diagnostic_slice()[0];

    try std.testing.expectEqual(Kind.colon, held.expected_kind(Kind).?);
    try std.testing.expectEqual(Kind.newline, held.found_kind(Kind).?);

    const ended_source = "package p\nfunc f() {\n\tx := 1 +";

    _ = try machine.parse(ended_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);

    const ended = machine.tree.diagnostic_slice()[0];

    try std.testing.expectEqual(ended_source.len, ended.span.offset);
    try std.testing.expectEqual(0, ended.span.length);

    try std.testing.expectEqual(null, ended.expected_kind(Kind));
    try std.testing.expectEqual(null, ended.found_kind(Kind));
}

test "a lone carriage return is blank and keeps the next statement on its line, as gofmt reads it" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const Case = struct { source: []const u8, found: u32 };

    const cases = [_]Case{
        .{ .source = "package main\r\rfunc main() {\r\tvar x int = \"a\"\r}\r", .found = 14 },
        .{
            .source = "package main\n\nfunc main() {\r\tx := 1\r\ty := 2\r\t_, _ = x, y\r}\n",
            .found = 37,
        },
        .{ .source = "package main\n\nvar a = 1\rvar b = 2\n", .found = 24 },
        .{ .source = "package main\n\ntype T struct {\r\ta int\r\tb int\r}\n", .found = 38 },
    };

    for (cases) |case| {
        _ = try machine.parse(case.source);

        for (machine.tokens.slice()) |token| {
            if (token.kind != .newline) continue;
            if (token.length == 0) continue;

            try require(
                case.source[token.offset] == '\n',
                "\"{s}\" took a carriage return as a newline",
                .{case.source},
            );
        }

        try require(
            machine.tree.diagnostic_slice().len > 0,
            "\"{s}\" parsed without an error",
            .{case.source},
        );

        try std.testing.expectEqual(case.found, machine.tree.diagnostic_slice()[0].span.offset);
    }

    const crlf = "package main\r\n\r\nfunc main() {\r\n\tvar x int = 1\r\n\t_ = x\r\n}\r\n";

    _ = try machine.parse(crlf);

    try std.testing.expectEqual(@as(usize, 0), machine.tree.diagnostic_slice().len);
}

test "a block, a list or a literal still open at end of file is refused, as gofmt reads it" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][]const u8{
        "package main\n\nfunc main() {\n",
        "package main\n\nvar x = f(1",
        "package main\n\nvar x = []int{1, 2",
        "package main\n\nvar x = (1 + 2",
        "package main\n\nvar x = a[1",
        "package main\n\nfunc f(a int",
        "package main\n\ntype S struct {\n\ta int\n",
        "package main\n\nimport (\n\t\"fmt\"\n",
        "package main\n\nvar (\n\tx = 1\n",
        "package main\n\nfunc main() {\n\tif x {\n",
        "package main\n\nfunc main() {\n\tswitch x {\n",
        "package main\n\nfunc main() {\n\tx := 1 // c\r}\n",
        "package main\n\nvar x = f(1\n",
        "package main\n\nvar x = []int{1, 2\n",
        "package main\n\ntype I interface {\n\tM()\n",
        "package main\n\nvar x = map[int]int{1: 2",
        "package main\n\nfunc main() {\n\tfor {\n",
        "package main\n\nfunc main() {\n\tselect {\n",
        "package main\n\nfunc main() {\n\tgo func() {\n",
        "package main\n\nvar x = S{a: 1",
        "package main\n\nfunc f[T any",
        "package main\n\nfunc main() {\n\tswitch x {\n\tcase 1:\n",
        "package main\n\nconst (\n\ta = 1\n",
        "package main\n\nvar x = func() {\n",
        "package main\n\nfunc (r R) m() {\n",
        "package main\n\nvar x = y.(int\n",
        "package main\n\nvar x map[int\n",
    };

    for (sources) |source| {
        _ = try machine.parse(source);

        try require(
            machine.tree.diagnostic_slice().len > 0,
            "\"{s}\" parsed without an error",
            .{source},
        );
    }
}

test "a file that ends inside a string or a comment reports that token alone" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const Case = struct { source: []const u8, opener: []const u8, found: Kind };

    const cases = [_]Case{
        .{ .source = "package main\n\nvar x = \"abc", .opener = "\"", .found = .string_literal },
        .{ .source = "package main\n\n/* abc", .opener = "/*", .found = .comment },
        .{
            .source = "package main\n\nfunc main() {\n\tx := 1 /* c",
            .opener = "/*",
            .found = .comment,
        },
        .{ .source = "package main\n\nvar x = `abc", .opener = "`", .found = .string_literal },
        .{
            .source = "package main\n\nfunc main() {\n\tx := \"abc\n",
            .opener = "\"",
            .found = .string_literal,
        },
        .{ .source = "package main\n\nvar x = f(1 /* c", .opener = "/*", .found = .comment },
        .{
            .source = "package main\n\nfunc main() {\n\tx := `abc",
            .opener = "`",
            .found = .string_literal,
        },
    };

    for (cases) |case| {
        _ = try machine.parse(case.source);

        const diagnostics = machine.tree.diagnostic_slice();

        try require(
            diagnostics.len == 1,
            "\"{s}\" reported {d} errors",
            .{ case.source, diagnostics.len },
        );

        const offset = std.mem.find(u8, case.source, case.opener).?;

        try std.testing.expectEqual(offset, diagnostics[0].span.offset);
        try std.testing.expectEqual(case.found, diagnostics[0].found_kind(Kind).?);
    }
}

fn expect_rejected(machine: *Machine, sources: []const []const u8) !void {
    assert(sources.len > 0);
    assert(sources.len <= 256);

    for (sources) |source| {
        _ = try machine.parse(source);

        try require(
            machine.tree.diagnostic_slice().len > 0,
            "\"{s}\" parsed without an error",
            .{source},
        );
    }
}

fn expect_accepted(machine: *Machine, sources: []const []const u8) !void {
    assert(sources.len > 0);
    assert(sources.len <= 256);

    for (sources) |source| {
        const outcome = try machine.parse(source);

        try require(outcome == .complete, "\"{s}\" did not complete", .{source});

        try require(
            machine.tree.diagnostic_slice().len == 0,
            "\"{s}\" reported {d} errors",
            .{ source, machine.tree.diagnostic_slice().len },
        );
    }
}

test "invalid escapes, rune literals, numbers, spaces, bytes, and unicode names are rejected" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_rejected(machine, &.{
        "package p\nvar a = '\\z'\n",
        "package p\nvar a = \"\\z\"\n",
        "package p\nvar a = \"\\'\"\n",
        "package p\nvar a = '\\\"'\n",
        "package p\nvar a = '\\08'\n",
        "package p\nvar a = '\\400'\n",
        "package p\nvar a = '\\ud800'\n",
        "package p\nvar a = '\\U00110000'\n",
        "package p\nvar a = \"\\uDFFF\"\n",
        "package p\nvar a = '\\x0'\n",
        "package p\nvar a = '\\u12'\n",
        "package p\nvar a = 'ab'\n",
        "package p\nvar a = ''\n",
        "package p\nvar a = 1__2\n",
        "package p\nvar a = 1_\n",
        "package p\nvar a = 0_x1\n",
        "package p\nvar a = 1p3\n",
        "package p\nvar a = 0x1.0\n",
        "package p\nvar a = 09\n",
        "package p\nvar a = 0b2\n",
        "package p\nvar a = 0o8\n",
        "package p\nvar a = 0_8\n",
        "package p\nvar a = 1e\n",
        "package p\nvar a = 1e+\n",
        "package p\nvar a = 0x1p\n",
        "package p\nvar a = 0x\n",
        "package p\nvar a = 0b\n",
        "package p\nvar x = 1 +\x0b 2\n",
        "package p\nvar x = 1 +\x0c 2\n",
        "package p\nvar x = 1 +\u{00a0}2\n",
        "package p\nvar x = 1 +\u{0085}2\n",
        "package p\nvar x = 1 +\u{2028}2\n",
        "package p\nvar x = 1 +\u{3000}2\n",
        "package p\nvar x = 1 +\xef\xbb\xbf 2\n",
        "package p\nvar a = \"a\x00b\"\n",
        "package p\nvar a = `a\x00b`\n",
        "package p\n/* a\x00b */\n",
        "package p\nvar a = \"a\xffb\"\n",
        "package p\nvar a = `a\xffb`\n",
        "package p\n// a\xffb\n",
        "package p\nvar a = \"\xef\xbb\xbf\"\n",
        "package p\nvar a = `\xef\xbb\xbf`\n",
        "package p\n// \xef\xbb\xbf\n",
        "package p\n/* \xef\xbb\xbf */\n",
        "package p\nvar \u{2160} = 1\n",
        "package p\nvar \u{3007} = 1\n",
        "package p\nvar \u{16ee} = 1\n",
        "package p\nvar a\u{0903} = 1\n",
        "package p\nvar a\u{0345} = 1\n",
        "package p\nvar a\u{1369} = 1\n",
        "package p\nvar a\u{00b2} = 1\n",
    });

    try expect_accepted(machine, &.{
        "\xef\xbb\xbfpackage p\nvar a = 0_1\n",
        "package p\nvar a = 0x_1\n",
        "package p\nvar a = 0x1.0p0\n",
        "package p\nvar a = 0x1p-2\n",
        "package p\nvar a = 1_000\n",
        "package p\nvar a = 0o7_7\n",
        "package p\nvar a = 0b1_0\n",
        "package p\nvar a = 09.5\n",
        "package p\nvar a = 09i\n",
        "package p\nvar a = 08e0\n",
        "package p\nvar a = .5\n",
        "package p\nvar a = 1i\n",
        "package p\nvar a = 0x1p0i\n",
        "package p\nvar a = \"\\a\\b\\f\\n\\r\\t\\v\\\\\\\"\\377\\xff\\u0041\\U0010ffff\"\n",
        "package p\nvar a = '\\''\n",
        "package p\nvar \u{03b1}\u{0663} = 1\n",
    });
}

test "control headers accept conversions, empty init, struct literals, and newline semicolons" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_accepted(machine, &.{
        "package p; func f(s string) { if []byte(s) != nil {}; g(); h() }\n",
        "package p; func f(m any) { for map[int]int(m) != nil {}; g(); h() }\n",
        "package p; func f() { if ; x {} }\n",
        "package p; func f() { switch ; x {} }\n",
        "package p; func f() { switch ; y.(type) {} }\n",
        "package p; func f() { if x == struct{}{} {} }\n",
        "package p; func f() { switch struct{}{} {} }\n",
        "package p; func f() { if struct{}{} == x {} }\n",
        "package p; func f() { if x == struct{ a int }{1} {} }\n",
        "package p\nfunc f() {\n\tif t\n\t(s) {\n\t}\n}\n",
        "package p\nfunc f() {\n\tfor i := 0\n\ti < 3\n\ti++ {\n\t}\n}\n",
        "package p\nfunc f() {\n\tswitch x := 1\n\tx {\n\t}\n}\n",
    });

    try expect_rejected(machine, &.{
        "package p\nfunc f() { for j := 0; j < 32 j++ {} }\n",
        "package p\nfunc f() { for i := 0; i < n {} }\n",
        "package p\nfunc f() { for i := 0 i < n; i++ {} }\n",
        "package p\nfunc f() { x := range y }\n",
        "package p\nfunc f() { if x := range y; x {} }\n",
        "package p\nfunc f() { switch x := range y; x {} }\n",
        "package p\nfunc f() { for x += range y {} }\n",
        "package p\nfunc f() { switch y := x.(type) + 1 {} }\n",
        "package p\nfunc f() { switch x.(type), y {} }\n",
        "package p\nfunc f() { switch a, b := x.(type) {} }\n",
        "package p\nfunc f() { switch y = x.(type) {} }\n",
        "package p\nfunc f() { select { case x++: } }\n",
        "package p\nfunc f() { select { case a, b, c := <-ch: } }\n",
        "package p\nfunc f() { select { case x, y: } }\n",
        "package p\nfunc f() { select { case x += <-c: } }\n",
        "package p\nfunc f() { select { case x = <-c, y: } }\n",
    });
}

test "deep nesting and long label runs parse without hitting depth limits" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var labels: std.ArrayList(u8) = .empty;
    defer labels.deinit(gpa);

    try labels.appendSlice(gpa, "package p\nfunc f() {\n");

    for (1..151) |index| {
        try labels.print(gpa, "L{d}:\n", .{index});
    }

    try labels.appendSlice(gpa, "\tx := 1\n\t_ = x\n}\n");

    try expect_accepted(machine, &.{labels.items});

    var blocks: std.ArrayList(u8) = .empty;
    defer blocks.deinit(gpa);

    try blocks.appendSlice(gpa, "package p\nfunc f() {\n");

    for (0..120) |_| try blocks.appendSlice(gpa, "{ ");
    for (0..120) |_| try blocks.appendSlice(gpa, "} ");

    try blocks.appendSlice(gpa, "\n}\n");

    try expect_accepted(machine, &.{blocks.items});

    var parens: std.ArrayList(u8) = .empty;
    defer parens.deinit(gpa);

    try parens.appendSlice(gpa, "package p\nvar x = ");

    for (0..400) |_| try parens.append(gpa, '(');

    try parens.append(gpa, '1');

    for (0..400) |_| try parens.append(gpa, ')');

    try parens.append(gpa, '\n');

    try expect_accepted(machine, &.{parens.items});
}

test "bracket newlines, empty elements, selectors, and composite literal types are strict" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_rejected(machine, &.{
        "package p\nvar x = []int{1\n}\n",
        "package p\nvar x = f(1,\n3\n)\n",
        "package p\nfunc f(\nx int\n) {}\n",
        "package p\nvar x = m[\n1\n]\n",
        "package p\nvar x = (a\n+ b)\n",
        "package p\nvar x = f([]\nbyte(s))\n",
        "package p\nvar x = f(1 /*\n*/, 2)\n",
        "package p\nfunc f() { x. = 1 }\n",
        "package p\nfunc f() { g(a.) }\n",
        "package p\nfunc f() { _ = a. .b }\n",
        "package p\nfunc f() { _ = a..b }\n",
        "package p\nfunc f() { _ = a.*b }\n",
        "package p\nfunc f(t *testing. .T) {}\n",
        "package p\nfunc f() { g(, x) }\n",
        "package p\nfunc f() { g(a, , b) }\n",
        "package p\nvar x = []any{1, , 2}\n",
        "package p\nvar x = T{, x}\n",
        "package p\nvar x = m[, 1]\n",
        "package p\nvar x = ()\n",
        "package p\nfunc f() { g(()) }\n",
        "package p\nvar x = map[string]T{\"a\": Data{: x}}\n",
        "package p\nvar x = f(){}\n",
        "package p\nvar x = \"a\"{}\n",
        "package p\nvar x = T{}{}\n",
        "package p\nvar x = 1{}\n",
        "package p\nvar x = (a + b){}\n",
        "package p\nvar x = x.(T){}\n",
        "package p\nvar x = (T){}\n",
        "package p\nvar x = (struct{}){}\n",
        "package p\nvar x = ([42]int){}\n",
        "package p\nfunc f() { len(seq) == 0 {} }\n",
    });

    try expect_accepted(machine, &.{
        "package p\nvar x = []int{1,\n}\n",
        "package p\nvar x = f(1,\n3,\n)\n",
        "package p\nvar x = (a +\nb)\n",
        "package p\nvar x = a[1:\n2]\n",
        "package p\nvar x = map[int]int{1:\n2}\n",
        "package p\nfunc f() { g(); g(a,) }\n",
        "package p\nvar x = T[int,]{}\n",
        "package p\nfunc outer(fn func(a ...int), x int) {}\n",
        "package p\ntype S struct { f func(a ...int); g int }\n",
    });
}

test "type positions, signatures, structs, interfaces, and ellipsis obey go grammar" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_rejected(machine, &.{
        "package p\nvar x 1\n",
        "package p\nvar x \"s\"\n",
        "package p\nvar x f()\n",
        "package p\nvar x a + b\n",
        "package p\nvar x *T * U\n",
        "package p\nvar x a.b.c\n",
        "package p\nvar x a[1]\n",
        "package p\nvar x !T\n",
        "package p\nvar x -T\n",
        "package p\nvar x <-T\n",
        "package p\nvar x <-<-chan int\n",
        "package p\nvar x <-chan<-int\n",
        "package p\nvar x []1\n",
        "package p\nvar x map[1]2\n",
        "package p\nvar x [](a + b)\n",
        "package p\nvar _ (T)[int]\n",
        "package p\ntype T 1\n",
        "package p\nfunc f() g() {}\n",
        "package p\nfunc f(\"1\" *testing.T) {}\n",
        "package p\ntype S struct { a b * c }\n",
        "package p\nvar _ = y.(\"s\")\n",
        "package p\nvar _ = y.(i*8)\n",
        "package p\nconst ( maxAlign 32 )\n",
        "package p\nvar ( err errors.New(\"x\") )\n",
        "package p\ntype _ [P*T-T,]struct{}\n",
        "package p\nfunc f int {}\n",
        "package p\nfunc f {}\n",
        "package p\nfunc (r T) m {}\n",
        "package p\nvar x func int\n",
        "package p\nvar x func\n",
        "package p\nfunc f() func func() {}\n",
        "package p\nfunc f() { func g() {} }\n",
        "package p\ntype _ func[]()\n",
        "package p\ntype T struct X int }\n",
        "package p\ntype T struct\nX int\n}\n",
        "package p\ntype T interface\nM()\n}\n",
        "package p\ntype T struct { a int, b int }\n",
        "package p\ntype T interface { M(), N() }\n",
        "package p\ntype T struct { path prefix, suffix string }\n",
        "package p\nfunc f(a int; b int) {}\n",
        "package p\ntype T[P any; Q any] struct{}\n",
    });

    try expect_rejected(machine, &.{
        "package p\ntype I interface { f, g () }\n",
        "package p\ntype I interface { h T }\n",
        "package p\ntype I interface { m int }\n",
        "package p\ntype I interface { f() int | string }\n",
        "package p\ntype S struct { [4]byte }\n",
        "package p\ntype S struct { []int }\n",
        "package p\ntype S struct { map[int]int }\n",
        "package p\ntype S struct { func() }\n",
        "package p\ntype S struct { chan int }\n",
        "package p\ntype S struct { struct{} }\n",
        "package p\ntype S struct { interface{} }\n",
        "package p\ntype S struct { *[]int }\n",
        "package p\ntype S struct { **T }\n",
        "package p\ntype S struct { a.b.c }\n",
        "package p\ntype S struct { (complex128) }\n",
        "package p\ntype S struct { *(bool) }\n",
        "package p\nfunc h(x, y ...int) {}\n",
        "package p\nfunc i(x int, y ...int, z float32) {}\n",
        "package p\nfunc f(...int, ...int) {}\n",
        "package p\nfunc f() (...int) {}\n",
        "package p\nvar _ = ...int\n",
        "package p\nfunc f() { g(...x) }\n",
        "package p\nvar _ = []int{...1}\n",
        "package p\nvar _ = T[...int]{}\n",
        "package p\nvar _ = map[...int]int{}\n",
        "package p\nvar x []...int\n",
        "package p\nfunc f() { a, b }\n",
        "package p\nfunc f() { a, b++ }\n",
        "package p\nfunc f() { a, b <- c }\n",
        "package p\nimport ;\n",
        "package p\nimport x\n",
        "package p\nimport ( x )\n",
        "package p\nfunc f() { switch { case true: fallthrough x } }\n",
    });
}

test "go, defer, type parameters, duplicates, and unbalanced if headers report at exact spans" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const Case = struct { source: []const u8, marker: []const u8 };

    const cases = [_]Case{
        .{ .source = "package p\nfunc f() { go x.(T) }\n", .marker = " }\n" },
        .{ .source = "package p\nfunc f() { defer x }\n", .marker = " }\n" },
        .{ .source = "package p\nfunc f() { defer (f()) }\n", .marker = "(f())" },
        .{ .source = "package p\nfunc f() { go func() {} }\n", .marker = " }\n" },
        .{ .source = "package p\n\nfunc f[a, b]() {}\n", .marker = "]" },
        .{ .source = "package p\n\ntype t[a, b] struct{}\n", .marker = "]" },
        .{ .source = "package p\n\nfunc f[a]() {}\n", .marker = "]" },
        .{ .source = "package p\n\nfunc f[]() {}\n", .marker = "]" },
        .{ .source = "package p\nfunc f() { if i := g()); i == j {} }\n", .marker = ");" },
        .{ .source = "package p\nfunc f() {\n if err := g( // c\n}\n", .marker = "}" },
    };

    for (cases) |case| {
        _ = try machine.parse(case.source);

        const diagnostics = machine.tree.diagnostic_slice();

        try require(diagnostics.len > 0, "\"{s}\" reported no error", .{case.source});

        const expected = std.mem.find(u8, case.source, case.marker).?;

        try std.testing.expectEqual(expected, diagnostics[0].span.offset);
    }

    _ = try machine.parse("package p\nvar x = a :\n");

    try std.testing.expectEqual(@as(usize, 1), machine.tree.diagnostic_slice().len);

    _ = try machine.parse("package p\nfunc f() { x := 1 @ 2 }\n");

    try std.testing.expectEqual(@as(usize, 2), machine.tree.diagnostic_slice().len);
}

test "mixed parameter lists report missing names and types at exact spans" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const Case = struct {
        count: u32,
        kind: Kind.Diagnostic.Kind,
        marker: []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .count = 1,
            .kind = .missing_parameter_name,
            .marker = "*t2",
            .source = "package p\nfunc f(t1, *t2, x t3) {}\n",
        },
        .{
            .count = 1,
            .kind = .missing_parameter_name,
            .marker = "*t3",
            .source = "package p\nfunc f(t1, t2, *t3, x t4) {}\n",
        },
        .{
            .count = 1,
            .kind = .missing_parameter_name,
            .marker = "pkg.T",
            .source = "package p\nfunc f(t1, pkg.T, x t3) {}\n",
        },
        .{
            .count = 1,
            .kind = .missing_parameter_name,
            .marker = "T[int]",
            .source = "package p\nfunc f(t1, T[int], x t3) {}\n",
        },
        .{
            .count = 1,
            .kind = .missing_parameter_name,
            .marker = "[]int",
            .source = "package p\nfunc f(t1, []int, x t3) {}\n",
        },
        .{
            .count = 1,
            .kind = .missing_parameter_name,
            .marker = "[]int",
            .source = "package p\nfunc f(a int, []int) {}\n",
        },
        .{
            .count = 1,
            .kind = .missing_parameter_name,
            .marker = "*t2",
            .source = "package p\nfunc f(*t2, x t3) {}\n",
        },
        .{
            .count = 1,
            .kind = .missing_parameter_name,
            .marker = "runtime",
            .source = "package p\nfunc f(runtime.UintType, i int) {}\n",
        },
        .{
            .count = 1,
            .kind = .expected_type,
            .marker = ") {}",
            .source = "package p\nfunc f() (a int, string) {}\n",
        },
        .{
            .count = 1,
            .kind = .expected_type,
            .marker = ") {}",
            .source = "package p\nfunc f(a int, b,) {}\n",
        },
        .{
            .count = 1,
            .kind = .missing_parameter_name,
            .marker = "*string",
            .source = "package p\nfunc f() (x int, *string) {}\n",
        },
        .{
            .count = 2,
            .kind = .expected_identifier,
            .marker = "*b",
            .source = "package p\ntype S struct { a, *b int }\n",
        },
        .{
            .count = 2,
            .kind = .expected_identifier,
            .marker = "= 1",
            .source = "package p\nvar a, = 1\n",
        },
    };

    for (cases) |case| {
        _ = try machine.parse(case.source);

        const diagnostics = machine.tree.diagnostic_slice();

        try std.testing.expectEqual(case.count, diagnostics.len);

        const expected = std.mem.find(u8, case.source, case.marker).?;

        try std.testing.expectEqual(expected, diagnostics[0].span.offset);
        try std.testing.expectEqual(case.kind, diagnostics[0].kind);
    }

    _ = try machine.parse("package p\nfunc f(t1, *t2, x t3) {}\n");

    var fields: u32 = 0;

    for (machine.tree.slice()) |node| {
        if (node.kind == .field) fields += 1;
    }

    try std.testing.expectEqual(@as(usize, 3), fields);

    try expect_accepted(machine, &.{
        "package p\nfunc f(t1, t2, x t3) {}\n",
        "package p\nfunc f(t1, t2 *t3, x t4) {}\n",
        "package p\nfunc f(t1, t2 [4]int, x t4) {}\n",
        "package p\nfunc f(a, *b) {}\n",
        "package p\nfunc f(a, b,) {}\n",
        "package p\nfunc f(t1, *t2, t3) {}\n",
        "package p\nfunc f[a, b ~int]() {}\n",
    });
}

test "range excess variables, 3-index slices, and statement conditions report exact spans" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const Case = struct {
        count: u32,
        kind: Kind.Diagnostic.Kind,
        marker: []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .count = 1,
            .kind = .too_many_range_variables,
            .marker = "c :=",
            .source = "package p\nfunc f() { for a, b, c := range x {} }\n",
        },
        .{
            .count = 1,
            .kind = .too_many_range_variables,
            .marker = "d =",
            .source = "package p\nfunc f() { for a, b, c, d = range x {} }\n",
        },
        .{
            .count = 1,
            .kind = .too_many_range_variables,
            .marker = "c :=",
            .source = "package p\nfunc f() { for a[0], g(1, 2), c := range x {} }\n",
        },
        .{
            .count = 1,
            .kind = .missing_middle_slice_index,
            .marker = "::1",
            .source = "package p\nvar _ = a[::1]\n",
        },
        .{
            .count = 1,
            .kind = .missing_middle_slice_index,
            .marker = ": : 1",
            .source = "package p\nvar _ = a[0 : : 1]\n",
        },
        .{
            .count = 1,
            .kind = .missing_final_slice_index,
            .marker = ":]",
            .source = "package p\nvar _ = a[0:1:]\n",
        },
        .{
            .count = 2,
            .kind = .missing_middle_slice_index,
            .marker = "::]",
            .source = "package p\nvar _ = a[::]\n",
        },
        .{
            .count = 1,
            .kind = .expected_condition_expression,
            .marker = "c <-",
            .source = "package p\nfunc f() { if c <- v {} }\n",
        },
        .{
            .count = 1,
            .kind = .expected_condition_expression,
            .marker = "x :=",
            .source = "package p\nfunc f() { if x := 1 {} }\n",
        },
        .{
            .count = 1,
            .kind = .expected_condition_expression,
            .marker = "x++",
            .source = "package p\nfunc f() { if x++ {} }\n",
        },
        .{
            .count = 1,
            .kind = .expected_condition_expression,
            .marker = "c <-",
            .source = "package p\nfunc f() { switch c <- v {} }\n",
        },
        .{
            .count = 1,
            .kind = .expected_condition_expression,
            .marker = "x :=",
            .source = "package p\nfunc f() { for x := 1 {} }\n",
        },
        .{
            .count = 1,
            .kind = .expected_condition_expression,
            .marker = "c <-",
            .source = "package p\nfunc f() { if a := 1; c <- v {} }\n",
        },
        .{
            .count = 1,
            .kind = .expected_condition_expression,
            .marker = "c <-",
            .source = "package p\nfunc f() { for a := 1; c <- v; a++ {} }\n",
        },
        .{
            .count = 1,
            .kind = .expected_condition_expression,
            .marker = "c <-",
            .source = "package p\nfunc f() { switch a := 1; c <- v {} }\n",
        },
        .{
            .count = 1,
            .kind = .expected_expression,
            .marker = "a, b",
            .source = "package p\nfunc f() { if a, b {} }\n",
        },
    };

    for (cases) |case| {
        _ = try machine.parse(case.source);

        const diagnostics = machine.tree.diagnostic_slice();

        try std.testing.expectEqual(case.count, diagnostics.len);

        const expected = std.mem.find(u8, case.source, case.marker).?;

        try std.testing.expectEqual(expected, diagnostics[0].span.offset);
        try std.testing.expectEqual(case.kind, diagnostics[0].kind);
    }

    try expect_accepted(machine, &.{
        "package p\nfunc f() { if <-c {} }\n",
        "package p\nfunc f() { for i := 0; i < 10; i++ {} }\n",
        "package p\nfunc f() { switch x := 1; x {} }\n",
        "package p\nvar _ = a[:1:2]\n",
    });
}

test "line directives reject invalid line and column numbers" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_rejected(machine, &.{
        "package p\n//line x.go:0\n",
        "package p\n//line :0\n",
        "package p\n//line x.go:abc\n",
        "package p\n//line x.go:1:0\n",
        "package p\n//line x.go:0:1\n",
        "package p\n//line x.go:1073741825\n",
        "package p\n//line x.go:1:1073741825\n",
        "package p\nvar a = 1 /*line x.go:0*/\n",
        "package p\nvar a = 1 /*line x.go:1:0*/\n",
        "package p\n//line x.go:1 \n",
        "package p\n//line x.go:\n",
        "package p\n//line x.go:1\r\r\n",
        "package p\n/*line x.go:1\r*/\n",
    });

    try expect_accepted(machine, &.{
        "package p\n//line x.go:1\n",
        "package p\n//line x.go:1:1\n",
        "package p\n//line x.go:1073741824\n",
        "package p\n//line :1\n",
        "package p\n//line :1:2\n",
        "package p\n//line x.go:1\r\n",
        "package p\nvar a = 1 /*line x.go:1*/\n",
        "package p\n //line x.go:0\n",
        "package p\n\t//line x.go:0\n",
        "package p\n//line no colon here\n",
        "package p\n/*line no colon here*/\n",
        "package p\n//line C:\\x.go:1\n",
    });
}

test "postfix ellipsis, composite keys, elided literals, dots, and mixed indexes are strict" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_rejected(machine, &.{
        "package p\nvar _ = []int{b...}\n",
        "package p\nvar a = b...\n",
        "package p\nfunc f() int { return b... }\n",
        "package p\nvar _ = b... + 1\n",
        "package p\nvar _ = f(b...)...\n",
        "package p\nvar _ = T...{}\n",
        "package p\nvar _ = m[b...]\n",
        "package p\nvar _ = (b...)\n",
        "package p\nvar _ = f(b..., c)\n",
        "package p\nvar _ = []int{1, ...}\n",
        "package p\nvar _ = f(b... + 1)\n",
        "package p\nvar _ = f(b...,,)\n",
        "package p\nvar _ = T{a: b: c}\n",
        "package p\nvar _ = T{a: b, c: d: e}\n",
        "package p\nvar _ = map[int]int{1: 2: 3}\n",
        "package p\nvar _ = []T{a * {}}\n",
        "package p\nvar _ = []T{-{}}\n",
        "package p\nvar _ = []T{!{}}\n",
        "package p\nvar _ = []T{{}, a + {}}\n",
        "package p\nvar _ = []T{{} + a}\n",
        "package p\nvar _ = []T{{}.a}\n",
        "package p\nvar _ = map[K]V{k: {} + a}\n",
        "package p\nvar _ = s[1:2,]\n",
        "package p\nvar _ = s[:2,]\n",
        "package p\nvar _ = s[1:2:3,]\n",
        "package p\nvar _ = s[1:2, 3]\n",
        "package p\nvar _ = s[1:,]\n",
        "package p\nvar _ = s[a, b:]\n",
        "package p\nvar _ = s[1, :]\n",
        "package p\nvar _ = s[1:2:3:4]\n",
    });

    const dot_cases = [_]struct { marker: []const u8, source: []const u8 }{
        .{ .marker = ".a", .source = "package p\nfunc f() { x := i < f(.a) }\n" },
        .{ .marker = ".a", .source = "package p\nvar _ = i + f(.a)\n" },
        .{ .marker = ".b", .source = "package p\nvar _ = a == f(.b)\n" },
        .{ .marker = ".c", .source = "package p\nvar _ = a < f(b, .c)\n" },
        .{ .marker = ".c", .source = "package p\nvar _ = a < f(b)(.c)\n" },
        .{ .marker = ".c", .source = "package p\nvar _ = a < g.f(.c)\n" },
        .{ .marker = ".a", .source = "package p\nfunc f() { if i < f(.a) {} }\n" },
        .{ .marker = ".a", .source = "package p\nfunc f() { for i < len(.a) {} }\n" },
        .{ .marker = ".b", .source = "package p\nvar _ = a < (.b)\n" },
        .{ .marker = ".c", .source = "package p\nvar _ = a < f[.c]\n" },
        .{ .marker = ".a", .source = "package p\nvar _ = a < f(.a, b)\n" },
    };

    for (dot_cases) |case| {
        _ = try machine.parse(case.source);

        const diagnostics = machine.tree.diagnostic_slice();

        try require(diagnostics.len > 0, "\"{s}\" parsed without an error", .{case.source});
        try std.testing.expectEqual(
            std.mem.find(u8, case.source, case.marker).?,
            diagnostics[0].span.offset,
        );
    }

    try expect_accepted(machine, &.{
        "package p\nvar _ = f(b...)\n",
        "package p\nvar _ = f(b...,)\n",
        "package p\nvar _ = f(a + b...)\n",
        "package p\nvar _ = g(f(b...)...)\n",
        "package p\nvar _ = map[K]V{{a: b}: {c: d}}\n",
        "package p\nvar _ = []T{{}, {}}\n",
        "package p\nvar _ = []int{T{}.x + 1}\n",
    });
}

test "type spec brackets, nested tildes, channel arrows, and array fields match go/parser" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const parameter_sources = [_][]const u8{
        "package p\ntype T[P *[]int] int\n",
        "package p\ntype T[P ([]int)] int\n",
        "package p\ntype T[P *E|[]int] int\n",
        "package p\ntype T[P (~int)] int\n",
        "package p\ntype T[P *(~int)] int\n",
        "package p\ntype T[P *~int] int\n",
        "package p\ntype T[P (~int|string)] int\n",
        "package p\ntype T[P (int|~string)] int\n",
        "package p\ntype T[P ((~int))] int\n",
        "package p\ntype T[P *E|(~int)] int\n",
        "package p\ntype T[P (~int), Q any] int\n",
        "package p\ntype T[P ([]int,)] int\n",
        "package p\ntype T[P (E,), Q any] int\n",
        "package p\ntype T[P *[]int] = int\n",
    };

    for (parameter_sources) |source| {
        try expect_accepted(machine, &.{source});

        var has_type_parameters = false;

        for (machine.tree.slice(), 0..) |node, index| {
            if (node.kind != .type_spec) continue;

            const name_node = machine.tree.child_first_of(@intCast(index)) orelse continue;
            const second = machine.tree.sibling_next_of(name_node) orelse continue;

            if (machine.tree.kind_at(second) == .field_list) has_type_parameters = true;
        }

        try require(has_type_parameters, "\"{s}\" did not parse as type parameters", .{source});
    }

    const array_sources = [_][]const u8{
        "package p\ntype T[N *len(map[int]int{})] byte\n",
        "package p\ntype T[N *f(func())] byte\n",
        "package p\ntype T[N *C(~0)] byte\n",
        "package p\ntype T[P *E] int\n",
        "package p\ntype T[P (E)] int\n",
        "package p\ntype T[P *E|F|G] int\n",
        "package p\ntype T[P **[]int] int\n",
        "package p\ntype T[P *(*~int)] int\n",
        "package p\ntype T[P | []int] int\n",
    };

    for (array_sources) |source| {
        try expect_accepted(machine, &.{source});

        var has_array_type = false;

        for (machine.tree.slice(), 0..) |node, index| {
            if (node.kind != .type_spec) continue;

            const name_node = machine.tree.child_first_of(@intCast(index)) orelse continue;
            const second = machine.tree.sibling_next_of(name_node) orelse continue;

            if (machine.tree.kind_at(second) == .array_type) has_array_type = true;
        }

        try require(has_array_type, "\"{s}\" did not parse as array type", .{source});
    }

    const comma_cases = [_][]const u8{
        "package p\ntype T[N+1, M] int\n",
        "package p\ntype T[P*T-T,] struct{}\n",
        "package p\ntype T[P(a, b), Q any] int\n",
        "package p\ntype T[P(a...), Q any] int\n",
    };

    for (comma_cases) |source| {
        _ = try machine.parse(source);

        const diagnostics = machine.tree.diagnostic_slice();

        try require(diagnostics.len > 0, "\"{s}\" parsed without an error", .{source});
        try std.testing.expectEqual(
            std.mem.findScalarLast(u8, source, ',').?,
            diagnostics[0].span.offset,
        );
    }

    try expect_rejected(machine, &.{
        "package p\ntype T[P any, Q (~int)] int\n",
        "package p\nfunc f[P (~int)]() {}\n",
        "package p\ntype T[P ~int | (~string)] int\n",
        "package p\nfunc f(c any) { go <-chan int(c)() }\n",
        "package p\nfunc f(c any) { defer <-chan int(c)() }\n",
        "package p\nfunc f(c any) { go <-chan int(c) }\n",
        "package p\nvar _ = make(<-chan<-int)\n",
        "package p\nvar _ = make(<-<-chan int)\n",
        "package p\ntype T struct{ x [...]int }\n",
        "package p\nfunc f(x [...]int) {}\n",
        "package p\nfunc f(a, b [...]int) {}\n",
        "package p\nfunc f() (x [...]int) { return }\n",
        "package p\nvar f func(x [...]int)\n",
        "package p\ntype I interface{ M(x [...]int) }\n",
        "package p\nfunc f[P [...]int]() {}\n",
        "package p\ntype T[P [...]int] int\n",
    });

    try expect_accepted(machine, &.{
        "package p\nvar _ = <-chan int(nil)\n",
        "package p\nfunc f(c any) { go (<-chan int)(c)() }\n",
        "package p\nvar _ = []<-chan int{}\n",
        "package p\nvar _ = map[int]<-chan int{}\n",
        "package p\nvar _ = []<-chan int(nil)\n",
        "package p\nvar _ = make(<-chan int)\n",
        "package p\nvar _ = make(<-chan<-chan int)\n",
        "package p\nvar x [...]int\n",
        "package p\ntype T [...]int\n",
        "package p\nfunc f([...]int) {}\n",
        "package p\ntype T struct{ a, b [...]int }\n",
        "package p\nfunc f(x ...[...]int) {}\n",
        "package p\nfunc f(x *[...]int) {}\n",
    });
}

test "missing if condition reports at header separator including block comment newline" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const Case = struct { marker: []const u8, source: []const u8 };

    const cases = [_]Case{
        .{ .marker = ";", .source = "package p\nfunc f() { if x; { } }\n" },
        .{ .marker = ";", .source = "package p\nfunc f() { if ; { } }\n" },
        .{ .marker = ";", .source = "package p\nfunc f() { if x := 1; { } }\n" },
        .{ .marker = "\n{", .source = "package p\nfunc f() {\n\tif x\n{ }\n}\n" },
        .{ .marker = "\n{", .source = "package p\nfunc f() {\n\tif x := 1\n{ }\n}\n" },
        .{ .marker = "\n{", .source = "package p\nfunc f() {\n\tif a { } else if y\n{ }\n}\n" },
        .{ .marker = "\n*/", .source = "package p\nfunc f() {\n\tif x /*\n*/ { }\n}\n" },
    };

    for (cases) |case| {
        _ = try machine.parse(case.source);

        const diagnostics = machine.tree.diagnostic_slice();

        try std.testing.expectEqual(@as(usize, 1), diagnostics.len);

        const expected = std.mem.find(u8, case.source, case.marker).?;

        try std.testing.expectEqual(expected, diagnostics[0].span.offset);
    }
}

test "multi-argument field brackets parse as type instances matching go/parser" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const Case = struct {
        kind: Kind.Diagnostic.Kind,
        marker: []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .kind = .unexpected_token,
            .marker = "int)",
            .source = "package p\n\nvar x func(x [a, b]int)\n",
        },
        .{
            .kind = .unexpected_token,
            .marker = "(1)",
            .source = "package p\n\nvar x func(f[int, string](1))\n",
        },
        .{
            .kind = .unexpected_token,
            .marker = "int }",
            .source = "package p\n\ntype S struct{ f [a, b]int }\n",
        },
        .{
            .kind = .missing_parameter_name,
            .marker = "Q [a",
            .source = "package p\n\nfunc g[P any, Q [a, b]int]() {}\n",
        },
        .{
            .kind = .unexpected_token,
            .marker = "(1).f",
            .source = "package p\n\nfunc f() any { return [4]func()(f[int, p.T](1).f) }\n",
        },
        .{
            .kind = .unexpected_token,
            .marker = "int)",
            .source = "package p\n\nvar x func(x [1, 2]int)\n",
        },
        .{
            .kind = .unexpected_token,
            .marker = "int)",
            .source = "package p\n\nvar x func(x [a + b, c]int)\n",
        },
        .{
            .kind = .unexpected_token,
            .marker = "int)",
            .source = "package p\n\nvar x func(x [a, b,]int)\n",
        },
        .{
            .kind = .unexpected_token,
            .marker = ",]int",
            .source = "package p\n\nvar x func(x [a,]int)\n",
        },
        .{
            .kind = .unexpected_token,
            .marker = ", b]int",
            .source = "package p\n\ntype S struct{ a, f [a, b]int }\n",
        },
        .{
            .kind = .expected_type,
            .marker = ") {}",
            .source = "package p\n\nfunc f(x []) {}\n",
        },
        .{
            .kind = .expected_type,
            .marker = "}",
            .source = "package p\n\ntype S struct{ x [] }\n",
        },
        .{
            .kind = .missing_parameter_name,
            .marker = "P [a",
            .source = "package p\n\nfunc g[P [a]~int]() {}\n",
        },
        .{
            .kind = .unexpected_token,
            .marker = "...int",
            .source = "package p\n\nfunc f(x [a]...int) {}\n",
        },
        .{
            .kind = .unexpected_token,
            .marker = "int) m",
            .source = "package p\n\nfunc (r [a, b]int) m() {}\n",
        },
        .{
            .kind = .unexpected_token,
            .marker = "int) { return",
            .source = "package p\n\nfunc f() (x [a, b]int) { return }\n",
        },
        .{
            .kind = .missing_parameter_name,
            .marker = "t[0]",
            .source = "package p\n\ntype t [t[0]] t\n",
        },
        .{
            .kind = .expected_type,
            .marker = "1])",
            .source = "package p\n\nfunc f(a.b[1]) {}\n",
        },
        .{
            .kind = .expected_type,
            .marker = "1])",
            .source = "package p\n\nfunc f(*a[1]) {}\n",
        },
        .{
            .kind = .expected_type,
            .marker = "1])",
            .source = "package p\n\nfunc f(x a[1]) {}\n",
        },
        .{
            .kind = .unexpected_token,
            .marker = ":b",
            .source = "package p\n\nfunc f(x [a:b]) {}\n",
        },
    };

    for (cases) |case| {
        _ = try machine.parse(case.source);

        const diagnostics = machine.tree.diagnostic_slice();

        try require(diagnostics.len > 0, "\"{s}\" reported no error", .{case.source});

        const expected = std.mem.find(u8, case.source, case.marker).?;

        try std.testing.expectEqual(expected, diagnostics[0].span.offset);
        try std.testing.expectEqual(case.kind, diagnostics[0].kind);
    }

    try expect_accepted(machine, &.{
        "package p\nvar x func(x [f(1, 2)]int)\n",
        "package p\nvar x func(x [map[int]int{1: 2, 3: 4}]int)\n",
        "package p\nvar x func(x [a, b])\n",
        "package p\nvar x func(x [a, b,])\n",
        "package p\nvar x func(x [a,])\n",
        "package p\ntype S struct{ f [a, b] }\n",
        "package p\ntype S struct{ f [a, b] `tag` }\n",
        "package p\nfunc f(x [1, 2]) {}\n",
        "package p\nfunc f(x [a[1:2]]) {}\n",
        "package p\nfunc g[P [a]int | string]() {}\n",
    });

    _ = try machine.parse("package p\nvar x func(x [a, b]int)\n");

    var has_index_list = false;

    for (machine.tree.slice()) |node| {
        if (node.kind == .index_list_expr) has_index_list = true;
    }

    try std.testing.expect(has_index_list);

    _ = try machine.parse("package p\nvar x func(x [f(1, 2)]int)\n");

    var has_array = false;

    for (machine.tree.slice()) |node| {
        if (node.kind == .array_type) has_array = true;
    }

    try std.testing.expect(has_array);
}

test "a file without a package clause keeps its declarations" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const Case = struct {
        offsets: []const u32,
        source: []const u8,
    };

    const cases = [_]Case{
        .{ .offsets = &.{ 0, 9 }, .source = "func work() {\n\tvalues := 1\n}\n" },
        .{ .offsets = &.{ 0, 7 }, .source = "import \"fmt\"\n\nfunc f() {}\n" },
        .{ .offsets = &.{ 0, 7 }, .source = "type T struct{}\n\nvar x T\n" },
        .{ .offsets = &.{ 0, 8 }, .source = "const a = 1\n" },
        .{ .offsets = &.{ 0, 4, 7 }, .source = "var (\n\ta int\n)\n" },
        .{
            .offsets = &.{ 6, 11, 12 },
            .source = "// c\n\nfunc (r *R) f(a int) int {\n\treturn a\n}\n",
        },
    };

    var kinds: [32]Kind = undefined;

    for (cases) |case| {
        const packaged = try gpa.print("package p\n{s}", .{case.source});
        defer gpa.free(packaged);

        _ = try machine.parse(packaged);
        try std.testing.expectEqual(@as(usize, 0), machine.tree.diagnostic_slice().len);

        const count = machine.tree.count();

        for (machine.tree.slice(), kinds[0..count]) |node, *kind| kind.* = node.kind;

        try std.testing.expectEqual(Kind.file, kinds[0]);
        try std.testing.expectEqual(Kind.ident, kinds[1]);

        _ = try machine.parse(case.source);

        const diagnostics = machine.tree.diagnostic_slice();

        try std.testing.expectEqual(case.offsets.len, diagnostics.len);

        for (case.offsets, diagnostics) |offset, diagnostic| {
            try std.testing.expectEqual(offset, diagnostic.span.offset);
        }

        try std.testing.expectEqual(count - 1, machine.tree.count());
        try std.testing.expectEqual(Kind.file, machine.tree.at(0).kind);

        for (machine.tree.slice()[1..], kinds[2..count]) |node, kind| {
            try std.testing.expectEqual(kind, node.kind);
        }
    }
}

test "imports after non-import declarations report at the import keyword" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const Case = struct {
        count: u32,
        marker: []const u8,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .count = 1,
            .marker = "import \"fmt\"",
            .source = "package p\n\nvar x int\n\nimport \"fmt\"\n",
        },
        .{
            .count = 1,
            .marker = "import \"fmt\"",
            .source = "package p\n\nfunc f() {}\n\nimport \"fmt\"\n",
        },
        .{
            .count = 1,
            .marker = "import ()",
            .source = "package p\n\nconst c = 1\n\nimport ()\n",
        },
        .{
            .count = 1,
            .marker = "import \"fmt\"",
            .source = "package p\n\ntype T int\n\nimport \"fmt\"\n",
        },
        .{
            .count = 1,
            .marker = "import \"b\"",
            .source = "package p\n\nimport \"a\"\n\nvar x int\n\nimport \"b\"\n",
        },
        .{
            .count = 1,
            .marker = "import \"fmt\"",
            .source = "package p\n\nvar x int; import \"fmt\"\n",
        },
        .{
            .count = 1,
            .marker = "import \"fmt\"",
            .source = "package p\n\nvar x int\n/* c */\nimport \"fmt\"\n",
        },
        .{
            .count = 1,
            .marker = "import \"a\"",
            .source = "package p\n\nvar x int\nimport \"a\"\nimport \"b\"\n",
        },
    };

    for (cases) |case| {
        _ = try machine.parse(case.source);

        const diagnostics = machine.tree.diagnostic_slice();

        try std.testing.expectEqual(case.count, diagnostics.len);

        const expected = std.mem.find(u8, case.source, case.marker).?;

        try std.testing.expectEqual(expected, diagnostics[0].span.offset);
        try std.testing.expectEqual(Kind.Diagnostic.Kind.invalid_import, diagnostics[0].kind);
    }

    const repeated = "package p\nvar x int\nimport \"a\"\nvar y int\nimport \"b\"\n";

    _ = try machine.parse(repeated);

    const repeated_diagnostics = machine.tree.diagnostic_slice();

    try std.testing.expectEqual(@as(usize, 2), repeated_diagnostics.len);
    try std.testing.expectEqual(
        std.mem.find(u8, repeated, "import \"a\"").?,
        repeated_diagnostics[0].span.offset,
    );
    try std.testing.expectEqual(
        std.mem.find(u8, repeated, "import \"b\"").?,
        repeated_diagnostics[1].span.offset,
    );
    try std.testing.expectEqual(Kind.Diagnostic.Kind.invalid_import, repeated_diagnostics[0].kind);
    try std.testing.expectEqual(Kind.Diagnostic.Kind.invalid_import, repeated_diagnostics[1].kind);

    try expect_accepted(machine, &.{
        "package p\nimport \"a\"\nimport \"b\"\nvar x int\n",
        "package p\nimport ()\nimport (\n\t\"a\"\n\t\"b\"\n)\nfunc f() {}\n",
        "package p; import \"fmt\"\n",
        "package p\n/* c */\nimport \"fmt\"\n",
    });
}

test "control headers handle newline clauses and typed function literals" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_accepted(machine, &.{
        "package p\nfunc f() {\n\tif t\n\t(s) {\n\t}\n}\n",
        "package p\nfunc f() {\n\tfor i := 0\n\ti < 3\n\ti++ {\n\t}\n}\n",
        "package p\nfunc f() {\n\tswitch x := 1\n\tx {\n\t}\n}\n",
        "package p\nfunc f() {\n\tif func() func() { return nil } {\n\t\tg()\n\t}\n}\n",
        "package p\nfunc f() {\n\tif func() func() { return nil } { g() }\n}\n",
        "package p\nfunc f() {\n\tfor func() func() { return nil } {\n\t\tg()\n\t}\n}\n",
        "package p\nfunc f() {\n\tswitch func() func() { return nil } {\n\t}\n}\n",
        "package p\nfunc f() {\n\tif func() struct{} { return struct{}{} } {\n\t\tg()\n\t}\n}\n",
        "package p\nfunc f() {\n\tif func() map[int]int { return nil } {\n\t\tg()\n\t}\n}\n",
        "package p\nfunc f() {\n\tif x := func() func() { return nil }; x != nil {\n" ++
            "\t\tg()\n\t}\n}\n",
        "package p\nfunc f() {\n\tif func() func() { return nil } != nil {\n\t\tg()\n\t}\n}\n",
        "package p\nfunc f() {\n\tif func() <-chan func() { return nil } { g() }\n}\n",
        "package p\nfunc f() {\n\tif &struct{ a int }{1} != nil { g() }\n}\n",
        "package p\nfunc f() {\n\tif []func(){func() {}}[0] != nil { g() }\n}\n",
        "package p\nfunc f() {\n\tif chan struct{} {}\n\tif chan func() {}\n}\n",
    });

    try expect_rejected(machine, &.{
        "package p\ntype T struct{}\nfunc f() { if T{} == T{} {} }\n",
        "package p\nfunc f() {\n\tif true\n\t{\n\t}\n}\n",
    });
}

test "receive-only channel conversions re-associate nested arrows into chan_type nodes" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source = "package p\nvar v = (<-chan <-chan <-chan int)(nil)\n";

    _ = try machine.parse(source);
    try std.testing.expectEqual(@as(usize, 0), machine.tree.diagnostic_slice().len);

    var channel_count: u32 = 0;

    for (machine.tree.slice()) |node| {
        if (node.kind != .chan_type) continue;

        try std.testing.expectEqual(Kind.arrow, machine.raw.get(node.token_start));
        channel_count += 1;
    }

    try std.testing.expectEqual(@as(u32, 3), channel_count);

    try expect_accepted(machine, &.{
        "package p\nfunc f(x any) { _ = <-chan <-chan int(x) }\n",
        "package p\nvar v = (<-chan <-chan chan<- int)(nil)\n",
        "package p\nvar v = (chan<- <-chan int)(nil)\n",
    });

    try expect_rejected(machine, &.{
        "package p\nvar v = (<-chan<- int)(nil)\n",
        "package p\nvar v = (<-<-chan int)(nil)\n",
    });
}

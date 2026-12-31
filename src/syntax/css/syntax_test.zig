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
const scan = @import("../../text.zig").scan;
const oracle = @import("../../testing/oracle.zig");
const oracle_names = @import("../testing/names.zig");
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
            error.Truncated => return false,
        };

        raw_of(Kind, machine.tokens.slice(), &machine.raw) catch |err| switch (err) {
            error.Truncated => return false,
        };

        assert(machine.raw.count() == machine.tokens.count());

        return true;
    }

    fn parse(machine: *Machine, source: []const u8) !Structure {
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

            if (node.kind == .stylesheet) {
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

        assert(std.mem.findScalar(Kind, &kinds, .stylesheet) == null);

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
    invariants,
    tokens,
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

const Escape = struct {
    source: []const u8,
    kind: []const u8,
    name: []const u8,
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

const alphabet = "abc-_09 \t\n\r(){}[]:;,.#@!%&*+/<>=~^|$?'\"\\mediahoverpxcalcurl" ++
    "\x00\xff\xc3\xa9";

const diagnostic_count_max: u32 = 0x0000_0400;
const event_count_max: u32 = 0x000C_0000;
const every_category = [_][]const u8{ "grammar", "not-css", "shape" };
const file_count_max: u32 = 1 << 20;
const fixture_root = "tests/fixtures/css";
const golden_root = "tests/fixtures/golden-css";
const node_count_max: u32 = 0x0004_0000;
const none: u32 = std.math.maxInt(u32);
const not_css = [_][]const u8{"not-css"};
const raw_count_max: u32 = 0x0004_0000;
const report_lines_max: u32 = 24;
const report_shown_max: u32 = 3;
const residue_name = "residue-css.json";
const skipped = [_]Kind{.error_node};
const soup_bytes_max: u32 = 512;
const soup_round_count: u32 = 512;
const source_bytes_max: u32 = 1 << 24;
const suite = "syntax_css";
const token_count_max: u32 = 0x0004_0000;

const statements = [_][]const u8{
    "at_rule",
    "block",
    "call_expression",
    "class_selector",
    "declaration",
    "descendant_selector",
    "feature_query",
    "id_selector",
    "media_statement",
    "plain_value",
    "property_name",
    "pseudo_class_selector",
    "rule_set",
    "selectors",
    "tag_name",
};

const unrepresented = [_][]const u8{ "comment", "escape_sequence", "js_comment", "string_content" };

fn corpus_fixtures(gpa: std.mem.Allocator) !corpus.Files {
    const root = corpus.named(.root) orelse return error.SkipZigTest;
    const found = try corpus.collect(gpa, root, source_bytes_max, corpus_selected);

    assert(root.len > 0);
    assert(found.slice().len <= file_count_max);

    return found;
}

fn corpus_selected(basename: []const u8) bool {
    assert(basename.len > 0);

    return std.mem.eql(u8, std.Io.Dir.path.extension(basename), ".css");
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
            assert((shared.golden == null) == (check == .tokens or check == .invariants));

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
                .tokens => {
                    try require(machine.run(fixture.source), "{s} overran", .{fixture.name});

                    for (machine.raw.const_slice(), 0..) |kind, position| {
                        try require(
                            kind != .error_token,
                            "{s} lexes token {d} to an ErrorToken",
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

    try census_matches(machine, golden.ast.items, &.{
        .name = fixture.name,
        .source = fixture.source,
    });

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

fn census_matches(
    machine: *const Machine,
    rows: []const Row,
    options: *const struct { name: []const u8, source: []const u8 },
) !void {
    assert(options.source.len <= std.math.maxInt(u32));
    assert(rows.len <= std.math.maxInt(u32));

    const held = machine.census();
    const expected = census_of(options.source, rows);

    assert(options.name.len > 0);
    assert(held.len == expected.len);

    try require(
        std.meta.eql(held, expected),
        "{s} counts its statements differently: {any} against {any}",
        .{ options.name, held, expected },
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

    var escaped_end: u32 = 0;

    for (rows) |row| {
        if (names_contain(&unrepresented, row.name)) continue;

        if (std.mem.eql(u8, row.name, "class_name")) {
            const text = source[row.offset..row.end];
            const escaped = std.mem.findScalar(u8, text, '\\') != null;

            if (escaped) escaped_end = row.end;
        }

        if (std.mem.eql(u8, row.name, "identifier")) {
            if (row.offset < escaped_end) continue;
        }

        if (std.mem.eql(u8, row.name, "stylesheet")) {
            try found.append(gpa, .{ .name = row.name, .offset = 0, .end = length });

            continue;
        }

        if (row.offset >= row.end) continue;

        if (std.mem.eql(u8, row.name, "at_keyword")) {
            if (folded_at_rule_name(source, row) != null) continue;
        }

        const name = if (std.mem.eql(u8, row.name, "at_rule"))
            folded_at_rule_name(source, row) orelse row.name
        else
            row.name;

        try found.append(gpa, .{
            .name = name,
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
        if (comment.end != range.end) continue;
        if (comment.offset <= range.offset) continue;
        return comment;
    }

    return null;
}

fn is_comment(name: []const u8) bool {
    assert(name.len > 0);
    assert(name.len < std.math.maxInt(u32));

    if (std.mem.eql(u8, name, "comment")) return true;
    return std.mem.eql(u8, name, "js_comment");
}

fn folded_at_rule_name(source: []const u8, row: Row) ?[]const u8 {
    assert(row.offset <= row.end);
    assert(row.end <= source.len);

    if (row.offset >= row.end) return null;
    if (source[row.offset] != '@') return null;

    var end = row.offset + 1;

    while (end < row.end) : (end += 1) {
        const byte = source[end];
        const part = std.ascii.isAlphanumeric(byte) or byte == '-' or byte == '_';
        if (!part) break;
    }

    const keyword = source[row.offset + 1 .. end];
    if (std.ascii.eqlIgnoreCase(keyword, "charset")) return "charset_statement";
    if (std.ascii.eqlIgnoreCase(keyword, "import")) return "import_statement";
    if (std.ascii.eqlIgnoreCase(keyword, "keyframes")) return "keyframes_statement";
    if (std.ascii.eqlIgnoreCase(keyword, "media")) return "media_statement";
    if (std.ascii.eqlIgnoreCase(keyword, "namespace")) return "namespace_statement";
    if (std.ascii.eqlIgnoreCase(keyword, "supports")) return "supports_statement";
    return null;
}

fn census_of(source: []const u8, rows: []const Row) Census {
    assert(source.len <= std.math.maxInt(u32));
    assert(rows.len <= std.math.maxInt(u32));

    var found: Census = @splat(0);
    var counted: u32 = 0;

    for (rows) |row| {
        const name = if (std.mem.eql(u8, row.name, "at_rule"))
            folded_at_rule_name(source, row) orelse row.name
        else
            row.name;

        const index = statement_index(name) orelse continue;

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

fn escape_named(rows: []const Row, case: *const Escape) bool {
    assert(case.kind.len > 0);
    assert(case.name.len > 0);
    assert(rows.len <= std.math.maxInt(u32));

    for (rows) |row| {
        if (!std.mem.eql(u8, row.name, case.kind)) continue;
        if (std.mem.eql(u8, case.source[row.offset..row.end], case.name)) return true;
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

test "the lexer is total over the fixtures" {
    const gpa = std.testing.allocator;
    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    try require(found.slice().len > 0, "{s} holds no source", .{fixture_root});

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (found.slice()) |*fixture| {
        try require(machine.run(fixture.source), "{s} overran", .{fixture.name});

        const errors = std.mem.countScalar(Kind, machine.raw.const_slice(), .error_token);

        try require(errors == 0, "{s} lexes to an ErrorToken", .{fixture.name});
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

test "the lexer is total on byte soup" {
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

test "the lexer runs the corpus without an unclaimed byte" {
    const gpa = std.testing.allocator;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &not_css);
    defer carried.deinit(gpa);

    const no_golden: ?[]const u8 = null;
    const counted = try corpus_checked(.tokens, gpa, &carried, no_golden, found.slice());

    try require(
        counted.compared >= floor.corpus_classify_css,
        "the corpus lost its CSS files: {d} classified, floor {d}",
        .{ counted.compared, floor.corpus_classify_css },
    );
}

test "the tree holds its invariants over the corpus" {
    const gpa = std.testing.allocator;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &not_css);
    defer carried.deinit(gpa);

    const no_golden: ?[]const u8 = null;

    _ = try corpus_checked(.invariants, gpa, &carried, no_golden, found.slice());
}

test "the stylesheet below front matter parses as if the block were blank" {
    const gpa = std.testing.allocator;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var compared: u32 = 0;
    var rows: std.ArrayList(Row) = .empty;
    defer rows.deinit(gpa);

    for (found.slice()) |*fixture| {
        const start = scan.mark_width(fixture.source);
        const end = scan.front_matter_end(fixture.source, start) orelse continue;
        const length: u32 = @intCast(fixture.source.len);
        const blank = try gpa.dupe(u8, fixture.source);
        defer gpa.free(blank);

        @memset(blank[start..end], ' ');
        rows.clearRetainingCapacity();

        _ = try machine.parse(blank);

        const fault_count = machine.tree.diagnostic_slice().len;

        try machine.walk(gpa, length);
        try rows.appendSlice(gpa, machine.held.items);

        _ = try machine.parse(fixture.source);

        try machine.walk(gpa, length);
        try std.testing.expectEqual(fault_count, machine.tree.diagnostic_slice().len);

        const agrees = rows_equal(&.{ .held = machine.held.items, .expected = rows.items });

        try require(agrees, "{s} parses differently below its front matter", .{fixture.name});

        compared += 1;
    }

    try require(
        compared >= floor.corpus_front_matter_css,
        "the corpus lost its CSS front matter: {d} compared, floor {d}",
        .{ compared, floor.corpus_front_matter_css },
    );
}

test "a pseudo element without a name is an error" {
    const gpa = std.testing.allocator;
    const sources = [_][]const u8{ "::;", "::;z:;" };

    const named = [_][]const u8{
        "a::before {\n    color: red;\n}\n",
        "p::first-line {\n    color: red;\n}\n",
        "a::-moz-selection {\n    color: red;\n}\n",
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

    for (named) |source| {
        try std.testing.expectEqual(Structure.complete, try machine.parse(source));

        try require(
            machine.tree.diagnostic_slice().len == 0,
            "\"{s}\" reported an error",
            .{source},
        );
    }
}

test "an escape continues the name it stands in" {
    const gpa = std.testing.allocator;

    const cases = [_]Escape{
        .{
            .source = "#workbench\\.editor\\.settings2:focus {}\n",
            .kind = "id_name",
            .name = "workbench\\.editor\\.settings2",
        },
        .{
            .source = "img[src$=\\#gh-light-mode-only] {}\n",
            .kind = "plain_value",
            .name = "\\#gh-light-mode-only",
        },
        .{
            .source = "a { font-family: Font Awesome\\ 5 Brands; }\n",
            .kind = "plain_value",
            .name = "Awesome\\ 5",
        },
        .{
            .source = "a { font-family: \\5FAE\\8F6F, Arial; }\n",
            .kind = "plain_value",
            .name = "\\5FAE\\8F6F",
        },
        .{ .source = ".\\31 0 {}\n", .kind = "class_name", .name = "\\31 0" },
        .{ .source = "\\31 0 {}\n", .kind = "tag_name", .name = "\\31 0" },
    };

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (cases) |case| {
        try std.testing.expectEqual(Structure.complete, try machine.parse(case.source));

        try require(
            machine.tree.diagnostic_slice().len == 0,
            "\"{s}\" reported an error",
            .{case.source},
        );

        try machine.walk(gpa, @intCast(case.source.len));

        try require(
            escape_named(machine.held.items, &case),
            "\"{s}\" holds no {s} over \"{s}\"",
            .{ case.source, case.kind, case.name },
        );
    }
}

test "a keyframes name may open with an escape" {
    const gpa = std.testing.allocator;
    const source = "@keyframes \\@mymove {\n    from {\n        top: 0;\n    }\n}\n";
    const case: Escape = .{ .source = source, .kind = "keyframes_name", .name = "\\@mymove" };
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(Structure.complete, try machine.parse(source));
    try require(machine.tree.diagnostic_slice().len == 0, "\"{s}\" reported an error", .{source});
    try machine.walk(gpa, @intCast(source.len));
    try require(escape_named(machine.held.items, &case), "\"{s}\" names no keyframes", .{source});
}

test "a namespaced attribute name holds its prefix and its name" {
    const gpa = std.testing.allocator;
    const source = "[foo|att=val] {}\n[*|att] {}\n[|att] {}\n[att] {}\n";
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(Structure.complete, try machine.parse(source));
    try require(machine.tree.diagnostic_slice().len == 0, "\"{s}\" reported an error", .{source});
    try machine.walk(gpa, @intCast(source.len));

    var tags: std.ArrayList([]const u8) = .empty;
    defer tags.deinit(gpa);

    var universal_count: u32 = 0;

    for (machine.held.items) |row| {
        const text = source[row.offset..row.end];

        if (std.mem.eql(u8, row.name, "tag_name")) {
            try tags.append(gpa, text);
        }

        if (std.mem.eql(u8, row.name, "universal_selector")) {
            try std.testing.expectEqualStrings("*", text);

            universal_count += 1;
        }
    }

    try std.testing.expectEqual(1, universal_count);
    try std.testing.expectEqual(4, tags.items.len);
    try std.testing.expectEqualStrings("foo", tags.items[0]);

    for (tags.items[1..]) |tag| {
        try std.testing.expectEqualStrings("att", tag);
    }
}

test "a plain value ends at a multi byte space" {
    const gpa = std.testing.allocator;
    const sources = [_][]const u8{ "a:i:\u{feff}:", "a:i: :" };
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

        try census_matches(machine, golden.ast.items, &.{
            .name = fixture.name,
            .source = fixture.source,
        });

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
        compared >= floor.fixture_walk_css,
        "the CSS fixtures lost a walk: {d} compared, floor {d}",
        .{ compared, floor.fixture_walk_css },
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
    const named: u32 = counted.compared + @as(u32, @intCast(carried.fixtures.items.len));

    try require(
        named >= floor.corpus_census_css,
        "the corpus lost its CSS files: {d} named, {d} abstained, floor {d}",
        .{ named, counted.abstained, floor.corpus_census_css },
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
        named >= floor.corpus_walk_css,
        "the corpus lost its CSS files: {d} named, {d} abstained, floor {d}",
        .{ named, counted.abstained, floor.corpus_walk_css },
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

test "a syntax error names the kind it found" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse("a { color; }");

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);

    const held = machine.tree.diagnostic_slice()[0];

    try std.testing.expectEqual(null, held.expected_kind(Kind));
    try std.testing.expectEqual(Kind.semicolon, held.found_kind(Kind).?);
}

fn expect_rejected(sources: []const []const u8) !void {
    assert(sources.len > 0);

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (sources) |source| {
        assert(source.len <= source_bytes_max);

        _ = try machine.parse(source);

        try require(
            machine.tree.diagnostic_slice().len > 0,
            "\"{s}\" parsed without an error",
            .{source},
        );
    }
}

fn expect_accepted(sources: []const []const u8) !void {
    assert(sources.len > 0);

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (sources) |source| {
        assert(source.len <= source_bytes_max);

        try std.testing.expectEqual(Structure.complete, try machine.parse(source));

        try require(
            machine.tree.diagnostic_slice().len == 0,
            "\"{s}\" reported an error",
            .{source},
        );
    }
}

test "an unclosed block bracket or parenthesis is an error" {
    try expect_rejected(&.{
        "a { color: red",
        "@media screen {",
        "@keyframes k { from {a:b}",
        "@keyframes k {",
        "a{b:f(x",
        "a{b:[x",
        "a{b:(x",
        "[a{}",
        "[a=b",
        "[a=b{}",
        "a:not(b{}",
        "a:nth-child(2n+1",
        "@media (min-width: 1px",
        "@media (width >= 600px",
        "@supports selector(a",
        "@supports (display: grid",
        "@supports font-tech(color-COLRv1",
        "a{b:f(x;} c{d:e}",
        "a { --x: { color: red;",
    });

    try expect_accepted(&.{
        "a { color: red }",
        "@media screen { a { b: c } }",
        "@media (width >= 600px) { a { b: c } }",
        "@media (400px <= width <= 1000px) { a { b: c } }",
        "@container test (0 <= width < 300px) { a { b: c } }",
        "@keyframes k { from {a:b} }",
        "a{b:f(x)}",
        "a{b:[x]}",
        "a:not(.b, #c[d=\"e\"]) { f: g }",
    });
}

test "an unterminated string comment or raw string newline is an error" {
    try expect_rejected(&.{
        "a{b:\"x}",
        "a{content:\"abc",
        "/* x",
        "/*/",
        "a{b:c}/*",
        "a{b:'x\ny'}",
        "a{b:'x\r\ny'}",
        "a{b:'x\ry'}",
        "a{b:'x\x0cy'}",
        "a{b:'x\\\\\ny'}",
        "a{b:\"x\\\"",
        "a{b:\"x\\",
        "a{--x:\"unclosed}",
        "a{b:url(\"unclosed)}",
        "a{b:\"\\41\n\ny\"}",
    });

    try expect_accepted(&.{
        "a{b:'x\\\ny'}",
        "a{b:'x\\\r\ny'}",
        "a{b:'x\\\ry'}",
        "a{b:'x\\\x0cy'}",
        "a{b:'x\\\\\\\ny'}",
        "a{b:\"x\\\\\"}",
        "a{b:\"\\41\ny\"}",
        "/* ok */ a{b:\"ok\"}",
        "/**/ a{b:\"\"}",
    });
}

test "a top level selector without a block is an error" {
    try expect_rejected(&.{
        "b",
        "a{}b",
        "a{} .x",
        "a{}\n#main > p",
        "@media screen{a{}} p",
        ".",
        ":(",
        "a, b",
        "a @media screen {}",
    });

    try expect_accepted(&.{
        "",
        "   \n",
        "/* only a comment */",
        "@charset \"utf-8\";",
        "@import \"x.css\";",
        "@namespace svg url(http://www.w3.org/2000/svg);",
        "a { color: red; } /* trailing */",
    });
}

test "an at mark without an adjacent name is an error" {
    try expect_rejected(&.{
        "@;",
        "@{}",
        "@ {}",
        "@\"x\";",
        "@ media screen { a { b: c } }",
        "@ import \"x\";",
        "@/**/media screen { a { b: c } }",
        "@\nmedia screen { a { b: c } }",
        "@",
        "@123 {}",
        "@\\\n{}",
        "a { @; }",
        "a { @ media {} }",
    });

    try expect_accepted(&.{
        "@\\",
        "@\\61 b{}",
        "@-\\61 b{}",
        "@-\\61 b;",
        "@-\\31 x{}",
        "@-\\-x{}",
        "a{@-\\61 b;}",
        "@media screen { a { b: c } }",
        "@import \"x.css\";",
        "@-webkit-keyframes k { from { a: b; } }",
        "@media/**/screen { a { b: c } }",
    });

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse("@ media screen { a { b: c } }");

    for (machine.tree.slice()) |node| {
        try std.testing.expect(node.kind != .media_statement);
    }

    _ = try machine.parse("@ import \"x\";");

    for (machine.tree.slice()) |node| {
        try std.testing.expect(node.kind != .import_statement);
    }
}

test "a space after a selector mark or inside an attribute matcher is an error" {
    try expect_rejected(&.{
        ". foo{b:c}",
        ".\nfoo{b:c}",
        "# foo{b:c}",
        "a: hover{b:c}",
        "a:: before{b:c}",
        "[a | = b]{c:d}",
        "[a * = b]{c:d}",
        "[a ~ = b]{c:d}",
        "[a ^ = b]{c:d}",
        "[a $ = b]{c:d}",
        "a: /**/hover{b:c}",
        "a:/**/ hover{b:c}",
        ". /**/foo{b:c}",
        "a. foo{b:c}",
        "#/**/foo{b:c}",
        "ns| a{c:d}",
        "*| a{c:d}",
        "| a{c:d}",
        "ns|/**/ a{c:d}",
        "x{ns| a{c:d}}",
        "[ns| a]{c:d}",
        "[ns |a]{c:d}",
        "[| a]{c:d}",
        ".a|b{c:d}",
        "a|.b{c:d}",
        "a|b|c{c:d}",
        "a { &: hover { b: c } }",
    });

    try expect_accepted(&.{
        "a:/**/hover{b:c}",
        "a::/**/before{b:c}",
        "./**/foo{b:c}",
        "a |b{b:c}",
        "a>*|b{b:c}",
        "ns/**/|/**/a{b:c}",
        "[ |a]{b:c}",
        "[ns|/**/a]{b:c}",
        "a:/**//**/hover{b:c}",
        "[a |= b]{c:d}",
        "[a *= b]{c:d}",
        "[a ~= b]{c:d}",
        "[foo|att=val]{c:d}",
        "[*|att]{c:d}",
        "[|att]{c:d}",
        ".foo{b:c}",
        "#foo{b:c}",
        "a:hover{b:c}",
        "a::before{b:c}",
    });
}

test "a stray semicolon inside a block is accepted and at top level is an error" {
    try expect_accepted(&.{
        "a{;}",
        "a{display:flex;;}",
        "a{b:c; ; d:e}",
        "@font-face{;font-family:x}",
        "@media screen { a{b:c}; }",
        "@media screen { ; a{b:c} }",
        "a{&:hover{b:c};}",
        "a{;;;}",
        "@keyframes k { from { ; opacity: 0;; } }",
    });

    try expect_rejected(&.{
        "; a{b:c}",
        ";",
        "a{color;}",
        "a{:hover;}",
    });
}

test "a supports condition accepts general functions alongside selector" {
    try expect_accepted(&.{
        "@supports font-tech(color-COLRv1) { a { b: c } }",
        "@supports font-format(opentype) { a { b: c } }",
        "@supports not font-tech(variations) { a { b: c } }",
        "@supports (display: grid) and font-format(woff2) { a { b: c } }",
        "@supports at-rule(@layer) { a { b: c } }",
        "@supports env(safe-area-inset-top) { a { b: c } }",
        "@supports font-tech(color-COLRv1) and (display: grid) { a { b: c } }",
        "@supports (font-tech(color-COLRv1)) { a { b: c } }",
        "@supports not(display: grid) { a { b: c } }",
        "@import url(x.css) supports(font-tech(color-COLRv1));",
        "@import url(x.css) supports((display: grid) and font-tech(color-COLRv1));",
        "@import url(x.css) supports(display: grid);",
        "@container style(color: blue) { a { b: c } }",
    });

    try expect_rejected(&.{
        "@supports font-tech(color-COLRv1",
        "@import url(x.css) supports(display: grid",
    });
}

test "a bang must end a declaration as case-insensitive important" {
    try expect_rejected(&.{
        "a{b:c!}",
        "a{b:c !ie}",
        "a{b:c !default}",
        "a{b:c !importantx}",
        "a{b:c !important!important}",
        "a{b:c !important d}",
        "a{b:!important c}",
        "a{--x:!}",
        "a{--x:1 !default}",
    });

    try expect_accepted(&.{
        "a{b:c !important}",
        "a{b:c !IMPORTANT}",
        "a{b:c !Important;}",
        "a{b:c ! important}",
        "a{--x:1 !important}",
    });
}

test "a custom property value may open with a colon while a plain property may not" {
    try expect_accepted(&.{
        "a{--a::b}",
        "a{--x:: 1}",
        "a{--x::0x}",
        ":root{--sel::hover}",
        "a{--a: :b}",
    });

    try expect_rejected(&.{
        "a{b::c}",
        "a{b:: 1}",
    });

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse("a{--a::b}");

    var declarations: u32 = 0;

    for (machine.tree.slice()) |node| {
        if (node.kind == .declaration) declarations += 1;
    }

    try std.testing.expectEqual(1, declarations);
}

test "uppercase at rules parse with their specialized statement kinds" {
    try expect_accepted(&.{
        "@CHARSET \"utf-8\";",
        "@IMPORT url(x.css);",
        "@KEYFRAMES k { FROM { a: b; } TO { a: c; } }",
        "@-WEBKIT-KEYFRAMES k { from { a: b; } }",
        "@MEDIA screen AND (min-width: 1px) { a { b: c; } }",
        "@NAMESPACE svg url(http://www.w3.org/2000/svg);",
        "@SUPPORTS SELECTOR(a > b) AND (NOT (display: none)) { a { b: c; } }",
    });

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse("@IMPORT url(x.css);\n@KEYFRAMES k { FROM { a: b; } }\n@MEDIA screen {}");

    var imports: u32 = 0;
    var keyframes: u32 = 0;
    var media: u32 = 0;

    for (machine.tree.slice()) |node| {
        if (node.kind == .import_statement) imports += 1;
        if (node.kind == .keyframes_statement) keyframes += 1;
        if (node.kind == .media_statement) media += 1;
    }

    try std.testing.expectEqual(1, imports);
    try std.testing.expectEqual(1, keyframes);
    try std.testing.expectEqual(1, media);
}

test "html comment markers are ignored at top level and rejected inside blocks" {
    try expect_accepted(&.{
        "<!-- a{b:c} -->",
        "a{b:c}\n-->\n<!--\nd{e:f}",
        "<!--",
        "-->",
        "<!-- -->",
    });

    try expect_rejected(&.{
        "@media screen { <!-- a{b:c} --> }",
        "a { <!-- b: c; }",
        "a { --> b: c; }",
    });
}

test "a nested at rule keeps delimiters in its prelude and attaches its block" {
    try expect_accepted(&.{
        "a{@x .cls;}",
        "a{@x > b;}",
        "a{@x @y;}",
        "a{@x + {b:c}}",
        "a{@x .cls {b:c}}",
        "a{@x * b;}",
        "a{@x & b;}",
        "a{@x | b;}",
        "a{@x ~ b;}",
        "a{@x / b;}",
        "a{@x = b;}",
        "a{@x ? b;}",
    });

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse("a{@x .cls {b:c}}");

    var at_rules: u32 = 0;
    var rule_sets: u32 = 0;

    for (machine.tree.slice()) |node| {
        if (node.kind == .at_rule) at_rules += 1;
        if (node.kind == .rule_set) rule_sets += 1;
    }

    try std.testing.expectEqual(1, at_rules);
    try std.testing.expectEqual(1, rule_sets);
}

test "an invalid unquoted url records an error and recovers before the next rule" {
    try expect_rejected(&.{
        "a{b:url(a'b)} c{d:e}",
        "a{b:url(a(b)} c{d:e}",
        "a{b:url(x y)}",
        "a{b:url(a\"b)}",
        "a{b:url(a\x01b)}",
        "a{b:url(a\x7fb)}",
        "a{b:url(a(b))}",
        "a{b:url(a\\\nb)}",
    });

    try expect_accepted(&.{
        "a{b:url(foo.png)}",
        "a{b:url(  https://example.com/a.png  )}",
        "a{b:url(a\\ b.png)}",
        "a{b:url(\"a'b\")}",
        "a{b:url('a\"b')}",
        "a{b:url()}",
        "a{b:URL(foo.png)}",
    });

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for ([_][]const u8{ "a{b:url(a'b)} c{d:e}", "a{b:url(a(b)} c{d:e}" }) |source| {
        _ = try machine.parse(source);

        var rule_sets: u32 = 0;

        for (machine.tree.slice()) |node| {
            if (node.kind == .rule_set) rule_sets += 1;
        }

        try std.testing.expectEqual(2, rule_sets);
        try std.testing.expect(machine.tree.diagnostics.count() > 0);
    }
}

test "an attribute selector requires a valid name and value" {
    try expect_rejected(&.{
        "[]{c:d}",
        "[=b]{c:d}",
        "[a=]{c:d}",
        "[a b]{c:d}",
        "[a|b|c]{c:d}",
        "[a=1]{c:d}",
        "[a=1px]{c:d}",
        "[a=#b]{c:d}",
        "[a=(b)]{c:d}",
        "[a=b x]{c:d}",
        "[a=b c]{c:d}",
        "[a=b+c]{c:d}",
        "[a=b.c]{c:d}",
    });

    try expect_accepted(&.{
        "[a]{c:d}",
        "[ns|a]{c:d}",
        "[*|a]{c:d}",
        "[|a]{c:d}",
        "[a=b]{c:d}",
        "[a=\"b\"]{c:d}",
        "[a='1px']{c:d}",
        "[a=b i]{c:d}",
        "[a=b I]{c:d}",
        "[a=\"b\" s]{c:d}",
        "[a=\"b\" S]{c:d}",
        "[a\\:b=c]{c:d}",
    });
}

test "a selector mark requires a valid following name" {
    try expect_rejected(&.{
        ".{c:d}",
        "a.{c:d}",
        "#{c:d}",
        "a#{c:d}",
        "a:{c:d}",
        ":{c:d}",
        "a::{c:d}",
        "a:hover:{c:d}",
        "a:::before{c:d}",
        "ns|{c:d}",
        "a#1{c:d}",
        "a#\"x\"{c:d}",
        "a::\"x\"{c:d}",
        "a::1{c:d}",
    });

    try expect_accepted(&.{
        ".a{c:d}",
        "a#x{c:d}",
        "a:hover{c:d}",
        "a::before{c:d}",
        "ns|a{c:d}",
        "ns|*{c:d}",
        "a#\\31{c:d}",
        "a.\\31{c:d}",
    });
}

test "empty selectors trailing commas dangling combinators and top level leading combinators fail" {
    try expect_rejected(&.{
        "{c:d}",
        "a,{c:d}",
        ",a{c:d}",
        "a,,b{c:d}",
        "a>{c:d}",
        "a + {c:d}",
        "a>>b{c:d}",
        "a > > b{c:d}",
        "a~~b{c:d}",
        "a++b{c:d}",
        ">a{c:d}",
        "+a{c:d}",
        "~a{c:d}",
    });

    try expect_accepted(&.{
        "x { > a { c: d } }",
        "x { + a { c: d } }",
        "x { ~ a { c: d } }",
        "a:has(> b) { c: d }",
        "|a { c: d }",
        "*|a { c: d }",
    });
}

test "an plus b and unforgiving pseudo class arguments are validated" {
    try expect_rejected(&.{
        ":nth-child(){c:d}",
        ":nth-child(2 n){c:d}",
        ":nth-child(2n+){c:d}",
        ":nth-child(n-){c:d}",
        ":nth-child(2n 1){c:d}",
        ":nth-child(++1){c:d}",
        ":nth-child(x){c:d}",
        ":nth-child(1.5){c:d}",
        ":nth-child(- n+3){c:d}",
        ":nth-child(2n+1 of ){c:d}",
        ":nth-child(2n+1 of a,){c:d}",
        ":nth-last-child(2n+){c:d}",
        ":nth-of-type(){c:d}",
        ":nth-of-type(2 n){c:d}",
        ":nth-of-type(2n+1 of a){c:d}",
        ":nth-last-of-type(x){c:d}",
        ":not(){c:d}",
        ":not(a,){c:d}",
        ":not(,a){c:d}",
        ":host(){c:d}",
        ":lang(){c:d}",
        ":dir(){c:d}",
        "::part(){c:d}",
    });

    try expect_accepted(&.{
        ":nth-child(odd){c:d}",
        ":nth-child(EVEN){c:d}",
        ":nth-child(3){c:d}",
        ":nth-child(+3){c:d}",
        ":nth-child(-3){c:d}",
        ":nth-child(2n){c:d}",
        ":nth-child(2n+1){c:d}",
        ":nth-child(2n-1){c:d}",
        ":nth-child(2n + 1){c:d}",
        ":nth-child(2n - 1){c:d}",
        ":nth-child(-n+3){c:d}",
        ":nth-child(+n-1){c:d}",
        ":nth-child(2n- 1){c:d}",
        ":nth-child(2n+1 of .a, .b){c:d}",
        ":nth-child(2 of .a){c:d}",
        ":nth-of-type(odd){c:d}",
        ":nth-of-type(2n+1){c:d}",
        ":nth-of-type(n + 1){c:d}",
        ":nth-of-type(-n + 3){c:d}",
        ":nth-of-type(+n - 1){c:d}",
        ":nth-of-type(n - 1){c:d}",
        ":nth-last-of-type(+n+3){c:d}",
        ":not(.a, .b){c:d}",
        ":host{c:d}",
        ":host(.a){c:d}",
        ":lang(en){c:d}",
        ":dir(rtl){c:d}",
        "::part(btn){c:d}",
        ":is(){c:d}",
        ":where(){c:d}",
    });
}

test "a quoted string is rejected as a selector" {
    try expect_rejected(&.{
        "\"x\"{c:d}",
        "a \"x\"{c:d}",
        "x{a \"x\"{c:d}}",
        "'x'{c:d}",
    });
}

test "a statement at rule requires its terminating semicolon" {
    try expect_rejected(&.{
        "@charset \"utf-8\"\na{b:c}",
        "@namespace svg url(x)\na{b:c}",
        "@import url(\"a.css\")\n@import url(\"b.css\");",
        "@import \"a.css\" {}",
        "@layer a\n@layer b;",
        "a{}@namespace svg url(x);",
    });

    try expect_accepted(&.{
        "@charset \"utf-8\";\na{b:c}",
        "@namespace svg url(http://www.w3.org/2000/svg);\na{b:c}",
        "@import url(\"a.css\");\n@import url(\"b.css\");",
        "@layer a;\n@layer b;",
        "@layer a, b;",
        "@layer a { b { c: d; } }",
        "a { @apply flex; }",
        "a { @apply flex }",
        "@charset \"utf-8\"",
        "@import \"a.css\"",
        "@import \"a.css\" screen",
        "@import url(\"foo.css\")\n",
        "@layer a",
        "@layer a /**/",
        "@namespace svg url(x)",
        "@custom-media --x (a)",
    });
}

test "media and supports require a block while statement layer does not" {
    try expect_rejected(&.{
        "@media screen;",
        "@media;",
        "@media screen",
        "@supports (a:b);",
        "@supports (a:b)",
    });

    try expect_accepted(&.{
        "@media screen { a { b: c; } }",
        "@media { a { b: c; } }",
        "@supports (a:b) { a { b: c; } }",
        "@layer a;",
        "@layer a.b, c;",
    });
}

test "call arguments and groups reject unmatched delimiters while accepting css component values" {
    try expect_rejected(&.{
        "a{b:f(])}",
        "a{b:f(a]b)}",
        "a{b:f(a{b)}",
        "a{b:f(a}b)}",
        "a{b:f([a)b])}",
        "a{b:f((a]b))}",
        "a{b:f(x;} c{d:e}",
        "a{b:(a]b)}",
        "a{b:[a)b]}",
        "a{b:(a{b)}",
        "a{b:(a}b)}",
        "a{b:[a{b]}",
        "a{b:]}",
        "a{b:)}",
        "a{b:a{b}}",
        "@custom (a]b) {}",
        "@custom (a}b) {}",
        "@custom (a{b) {}",
    });

    try expect_accepted(&.{
        "a{b:calc(100% - 2px)}",
        "a{b:rgb(255 0 0 / 50%)}",
        "a{b:var(--x, 1px)}",
        "a{b:url(../img/logo.png)}",
        "a{b:url(data:image/svg+xml;base64,ABC=)}",
        "a{b:url(foo/{id}.png)}",
        "a{width:attr(br type(<length>+))}",
        "a{background:attr(bg type(<color>#))}",
        "a{margin:attr(data-margin type(<percentage> | <number> | auto))}",
        "a{aspect-ratio:attr(data-ar type(*))}",
        "a{width:if(media(width > 600px): 10px; else: 20px)}",
        "a{b:f(a > b)}",
        "a{color:color(red l(+ 20%))}",
        "a{color:color(red red(- 20))}",
        "a{b:f(a{b})}",
        "a{b:(a > b)}",
        "a{b:(+ 20%)}",
        "a{b:(a{b})}",
        "a{b:[a > b]}",
        "a{b:f(@x)}",
        "a{b:f(.)}",
        "a{b:f(=)}",
        "@supports at-rule(@layer) { a { b: c; } }",
        "@supports (--element(\".minwidth\", { \"minWidth\": 300 })) { a { b: c; } }",
        "@for $x from ($var1 + $var1) through ($var2 + $var2) {}",
        "@function func ( $arg , $arg1 , $arg2 : 10 , $args ... ) { @return \"Func\"; }",
        "@mixin mix ( $arg , $arg1 , $arg2 : 10 , $args ... ) {}",
        "@mixin selector($param: \"value\") {}",
        "@while ($i > 0) {}",
        "@while (($i) > (0)) {}",
        "@each $animal in ((puma), (sea-slug)) {}",
        "@each $element, $size in (h1: 20px, h2: 16px, h3: 14px) {}",
    });
}

test "a misplaced import is rejected while one after charset or statement layer passes" {
    try expect_rejected(&.{
        "a{} @import \"x.css\";",
        "a{@import \"x.css\";}",
        "@media screen{@import \"x.css\";}",
        "@layer base { a { color: red; } }\n@import \"x.css\";",
        "@namespace svg url(http://www.w3.org/2000/svg);\n@import \"x.css\";",
    });

    try expect_accepted(&.{
        "@charset \"utf-8\";\n@import \"x.css\";",
        "@layer reset, base;\n@import \"x.css\";",
        "@charset \"utf-8\";\n@layer reset;\n@import \"a.css\";\n@import \"b.css\";\na { b: c; }",
        "<!-- @import \"x.css\"; -->",
    });
}

test "malformed media queries are rejected and valid level 4 queries pass" {
    try expect_rejected(&.{
        "@media : {a{b:c}}",
        "@media color: green {a{b:c}}",
        "@media and screen {a{b:c}}",
        "@media only {a{b:c}}",
        "@media not {a{b:c}}",
        "@media screen screen {a{b:c}}",
        "@media (min-width:1px) (max-width:2px) {a{b:c}}",
        "@media (a) and or (b) {a{b:c}}",
        "@media (min-width: ) {a{b:c}}",
        "@media (>= 600px) {a{b:c}}",
        "@media (width >=) {a{b:c}}",
        "@media (400px <= width >= 1000px) {a{b:c}}",
        "@media (width < = 600px) {a{b:c}}",
        "@media @x {a{b:c}}",
        "@media ! {a{b:c}}",
        "@media \"x\" {a{b:c}}",
        "@media 1px {a{b:c}}",
        "@media () {a{b:c}}",
        "@media screen, {a{b:c}}",
        "@media , screen {a{b:c}}",
        "@media (a) and (b) or (c) {a{b:c}}",
        "@media not (a) and (b) {a{b:c}}",
        "@media screen or (color) {a{b:c}}",
        "@media only (min-width: 1px) {a{b:c}}",
    });

    try expect_accepted(&.{
        "@media {a{b:c}}",
        "@media screen {a{b:c}}",
        "@media not screen {a{b:c}}",
        "@media only screen {a{b:c}}",
        "@media not screen and (color) {a{b:c}}",
        "@media screen and (min-width: 1px) and (max-width: 2px) {a{b:c}}",
        "@media (color) {a{b:c}}",
        "@media not (color) {a{b:c}}",
        "@media (min-width: 1px) or (max-width: 2px) {a{b:c}}",
        "@media ((min-width: 1px) and (max-width: 2px)) or (color) {a{b:c}}",
        "@media screen and (not (color)) {a{b:c}}",
        "@media (width >= 600px) {a{b:c}}",
        "@media (400px <= width <= 1000px) {a{b:c}}",
        "@media (calc(400px + 1px) <= width <= calc(1000px + 1px)) {a{b:c}}",
        "@media screen, print {a{b:c}}",
    });
}

test "malformed supports conditions are rejected and valid level 3 and 5 forms pass" {
    try expect_rejected(&.{
        "@supports display:grid {a{b:c}}",
        "@supports {a{b:c}}",
        "@supports not {a{b:c}}",
        "@supports (a:b) and {a{b:c}}",
        "@supports (a:b) or {a{b:c}}",
        "@supports not (a:b) and (c:d) {a{b:c}}",
        "@supports (a:b) and (c:d) or (e:f) {a{b:c}}",
        "@supports \"x\" {a{b:c}}",
        "@supports (a:b) and(c:d) {a{b:c}}",
        "@supports (a]b) {a{b:c}}",
        "@supports [a] {a{b:c}}",
        "@supports url(x) {a{b:c}}",
        "@supports (a:b) (c:d) {a{b:c}}",
        "@supports (a:b) and not (c:d) {a{b:c}}",
        "@supports only (a:b) {a{b:c}}",
    });

    try expect_accepted(&.{
        "@supports (display: grid) {a{b:c}}",
        "@supports not (display: grid) {a{b:c}}",
        "@supports not(not(transform-origin: 2px)) {a{b:c}}",
        "@supports (display: grid) and (not (display: inline-grid)) {a{b:c}}",
        "@supports ((display: grid) and (color: red)) or (display: flex) {a{b:c}}",
        "@supports (--foo: green) {a{b:c}}",
        "@supports (--foo: ) {a{b:c}}",
        "@supports () {a{b:c}}",
        "@supports (display: ) {a{b:c}}",
        "@supports (a) {a{b:c}}",
        "@supports (a b) {a{b:c}}",
        "@supports not (a) {a{b:c}}",
        "@supports (--x) {a{b:c}}",
        "@supports ((a)) {a{b:c}}",
        "@supports (a) or (b) {a{b:c}}",
        "@supports (display: grid !important) {a{b:c}}",
        "@supports selector() {a{b:c}}",
        "@supports selector(\"x\") {a{b:c}}",
        "@supports selector(a,b) {a{b:c}}",
        "@supports (a{b}) {a{b:c}}",
        "@supports (\\64 isplay:grid) {a{b:c}}",
        "@supports (a:b) \\61nd (c:d) {a{b:c}}",
        "@supports \\6eot (a:b) {a{b:c}}",
        "@supports selector(a > b) {a{b:c}}",
        "@supports font-tech(color-COLRv1) and font-format(woff2) {a{b:c}}",
    });
}

test "import namespace charset and layer preludes match their grammars" {
    try expect_rejected(&.{
        "@import;",
        "@import u;",
        "@import 1px;",
        "@import \"a\" \"b\";",
        "@import url(a) url(b);",
        "@import foo(x.css);",
        "@import \"a\" layer(x) layer(y);",
        "@import \"a\" layer layer;",
        "@import \"a\" supports(a:b) supports(c:d);",
        "@import \"a\" supports(a:b) layer(x);",
        "@import \"a\" layer();",
        "@import \"a\" layer(a b);",
        "@import \"a\" layer(a.);",
        "@import \"a\" layer(1);",
        "@namespace 1;",
        "@namespace;",
        "@namespace svg;",
        "@namespace foo(x);",
        "@charset;",
        "@charset utf-8;",
        "@layer;",
        "@layer a b;",
        "@layer a,;",
        "@layer , a;",
        "@layer 1;",
        "@layer a.;",
        "@layer .a;",
        "@layer a .b;",
        "@layer a, b { c { d: e; } }",
    });

    try expect_accepted(&.{
        "@import \"a.css\";",
        "@import url(a.css);",
        "@import \"a.css\" layer;",
        "@import \"a.css\" layer(theme);",
        "@import \"a.css\" layer(framework.theme);",
        "@import \"a.css\" supports(display: grid);",
        "@import \"a.css\" layer(base) supports(display: grid) screen and (min-width: 1px);",
        "@import \"a.css\" screen, print;",
        "@namespace \"http://example.com\";",
        "@namespace svg url(http://www.w3.org/2000/svg);",
        "@charset \"utf-8\";",
        "@layer a;",
        "@layer a.b, c.d;",
        "@layer a.b { c { d: e; } }",
        "@layer { c { d: e; } }",
    });
}

test "a hex escape takes css whitespace and stops before unicode spaces" {
    try expect_accepted(&.{
        ".a\\41\nb{color:red}",
        ".a\\41\r\nb{color:red}",
        ".a\\41\rb{color:red}",
        ".a\\41\x0cb{color:red}",
        ".a\\41\tb{color:red}",
        ".a\\41 b{color:red}",
    });

    try expect_rejected(&.{
        ".a\\41\u{00a0}b{color:red}",
        ".a\\41\u{3000}b{color:red}",
    });

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const cases = [_]Escape{
        .{ .source = ".a\\41\nb{color:red}", .kind = "class_name", .name = "a\\41\nb" },
        .{ .source = ".a\\41\r\nb{color:red}", .kind = "class_name", .name = "a\\41\r\nb" },
        .{ .source = ".a\\41\rb{color:red}", .kind = "class_name", .name = "a\\41\rb" },
        .{ .source = ".a\\41\x0cb{color:red}", .kind = "class_name", .name = "a\\41\x0cb" },
    };

    for (cases) |case| {
        try std.testing.expectEqual(Structure.complete, try machine.parse(case.source));
        try require(machine.tree.diagnostic_slice().len == 0, "\"{s}\" errored", .{case.source});
        try machine.walk(gpa, @intCast(case.source.len));

        try require(
            escape_named(machine.held.items, &case),
            "\"{s}\" holds no {s} over \"{s}\"",
            .{ case.source, case.kind, case.name },
        );
    }
}

test "a value accepts a trailing number dot and an asterisk component value" {
    try expect_accepted(&.{
        "a { b: 1.; }",
        "a { b: 1.e1; }",
        "a { b: 1.E1; }",
        "a { b: 0.e60; }",
        "a { b: [*]; }",
        "a { b: f([*]); }",
        "a { b: *; }",
        "a{b: . ;}",
        "a{b:a > b}",
        "a{b:=}",
        "a{b:#}",
        "a{b:# c}",
        "a{b:c #}",
        "a{b:c # d;e:f}",
        "a{--x:#}",
        "a{--x:f(#)}",
        "a{--x:#;b:c}",
        "a{--x:(#) #}",
        "@media screen{a{--x:#}}",
        "@utility text-* { line-height: --modifier(--line-height-*, [length], [*]); }",
    });

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse("a{--x:#;b:c}");

    var declarations: u32 = 0;

    for (machine.tree.slice()) |node| {
        if (node.kind == .declaration) declarations += 1;

        try std.testing.expect(node.kind != .color_value);
    }

    try std.testing.expectEqual(2, declarations);
}

test "an unknown at rule prelude takes any balanced component values" {
    try expect_accepted(&.{
        "@scope (.a) {}",
        "@scope (.a) to (.b) {a{b:c}}",
        "@x ($a) {}",
        "@while ($i > 0) {a{b:c}}",
        "@each $animal in ((puma), (sea-slug, black)) {a{b:c}}",
        "@foo (\"one\");",
        "@foo (a:b;c) [d] {e:f}",
        "@include button($a: 1px, $b...);",
        "a{@x #;}",
        "a{@x # ;b:c}",
        "a{@x a #;}",
        "@media screen{@x #;}",
        "@x #;",
    });

    try expect_rejected(&.{
        "@scope (.a {}",
        "@x ([)] {}",
        "@foo {a{b:c}",
        "a{@x (;}",
    });
}

test "an unquoted url body is one token whatever characters it holds" {
    try expect_accepted(&.{
        "a{b:url(http://a.com/*/x.png)}",
        "a{b:url(a[b)}",
        "a{b:url(img/[1.png)}",
        "a{b:url(a{b);c:d}",
        "a{b:url(//x/*y*/z)}",
        "a{b:URL( a;b )}",
        "@font-face{src:url(a#b?c=d&e)}",
    });

    try expect_rejected(&.{
        "a{b:url(a(b)}",
        "a{b:url(a'b)}",
        "a{b:url(a b)}",
    });
}

test "important and supports declarations follow the grammar with escapes" {
    try expect_accepted(&.{
        "a{b:c \\!important}",
        "a{color:red ! imp\\6f rtant}",
        "a{color:red!\\49MPORTANT;c:d}",
        "a{--x:red !\\69mportant}",
        "@supports (--x::b){a{b:c}}",
        "@supports not (--x::b){a{b:c}}",
        "@supports (--x: :b){a{b:c}}",
        "@supports (--x:{}){a{b:c}}",
        "a{--x::b}",
    });

    try expect_rejected(&.{
        "a{color:red !impor\\74 ance}",
        "a{color:red ! important x}",
        "a{b:c !important!important}",
        "@supports (a:b) and (c:d) or (e:f){}",
    });
}

test "a leading combinator needs a rule that it can be relative to" {
    try expect_accepted(&.{
        "@scope{> b{c:d}}",
        "@media screen{a{> b{c:d}}}",
        "a{@media screen{> b{c:d}}}",
        "a{@supports (a:b){+ b{c:d}}}",
        "a{@layer x{~ b{c:d}}}",
        "a{@container (a){> b{c:d}}}",
    });

    try expect_rejected(&.{
        "@media screen{> b{c:d}}",
        "@supports (a:b){+ b{c:d}}",
        "@layer x{~ b{c:d}}",
        "@container (width){> b{c:d}}",
        "@media screen{@supports (a:b){> b{c:d}}}",
        "> b{c:d}",
    });
}

test "only is and where forgive an invalid selector in their list" {
    try expect_accepted(&.{
        "a:is(..b, c){c:d}",
        "a:where(>){c:d}",
        "a:is(){c:d}",
        "a:is(# foo){c:d}",
        "a:is(1, .b){c:d}",
    });

    try expect_rejected(&.{
        "a:not(..b){c:d}",
        "a:not(){c:d}",
        "a:not(>b){c:d}",
        "a:has(..b){c:d}",
    });
}

test "media and container conditions follow their grammar with escapes" {
    try expect_accepted(&.{
        "@media (100px < width < 200px){}",
        "@media (width <= 100px) and (height>1px){}",
        "@media (100px >= width > 50px){}",
        "@media (min-width:calc(1px + 2px)){}",
        "@media (width < clamp(1px, 2%, 3px)){}",
        "@media (aspect-ratio: 16 / 9){}",
        "@media \\0screen{}",
        "@media screen\\9{}",
        "@media \\73 creen \\61nd (color){}",
        "@media scr\\65 en, print{}",
        "@media \\6eot screen{}",
        "@media foo(bar){}",
        "@media not (width){}",
        "@media screen and not (width){}",
        "@container (width > 400px) and (style(--x)){}",
        "@container name not (width > 1px){}",
    });

    try expect_rejected(&.{
        "@media (100px < width > 200px){}",
        "@media (100px = width < 200px){}",
        "@media (100px < 200px){}",
        "@media (width <> 1px){}",
        "@media (width > ){}",
        "@media (width : ){}",
        "@media screen or print{}",
        "@media \\61nd{}",
        "@media not and{}",
        "@media screen \\6fr (color){}",
        "@container{}",
        "@container (a) and (b) or (c){}",
        "@container not{}",
    });
}

test "import and layer preludes follow their grammar with escapes" {
    try expect_accepted(&.{
        "@import url(a[b.css);",
        "@layer \\61;",
        "@layer a\\.b, a.\\31;",
        "@layer a.b{c{d:e}}",
        "@import \"a\" layer(\\61);",
        "@import \"a\" layer(a.b) supports(display:grid !important) screen;",
        "@import \"a\" supports(--x::b);",
        "@import \"a\" supports((a:b) and (c:d)) (color);",
        "@import \"a\" \\6cayer;",
    });

    try expect_rejected(&.{
        "@layer a. b;",
        "@layer a.b.;",
        "@layer .a;",
        "@layer a b;",
        "@layer a,b{c{d:e}}",
        "@layer \"a\";",
        "@import \"a\" layer(a b);",
        "@import \"a\" layer();",
        "@import \"a\" supports();",
        "@import a.css;",
        "@import \"a\" screen or print;",
        "a{}@import \"b\";",
        "@layer x{}@import \"b\";",
        "@namespace x url(y);@import \"b\";",
        "a{@import \"b\";}",
    });
}

test "a type selector stands first in its compound and a declaration needs a colon" {
    try expect_rejected(&.{
        "x{a[b]c{c:d}}",
        "x{*a{c:d}}",
        "x{y{a*{c:d}}}",
        "x{**{c:d}}",
        "@media screen{a[b]c{c:d}}",
        "x{.b*{c:d}}",
        "x{a:hover b.c d[e]f{c:d}}",
        "a{+color:red;}",
        "a{*+color:red;}",
        "a{b:c;+d:e;}",
        "a{*zoom:1;}",
        "a{color;b:c}",
    });
}

test "diagnostics come out in source order at one per token" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const Fault = struct { found: ?Kind, offset: u32 };

    const cases = [_]struct { faults: []const Fault, source: []const u8 }{
        .{
            .faults = &.{
                .{ .found = .url, .offset = 8 },
                .{ .found = .paren_close, .offset = 13 },
            },
            .source = "a{b:url(c'(d));e:f}",
        },
        .{
            .faults = &.{ .{ .found = .url, .offset = 8 }, .{ .found = .semicolon, .offset = 17 } },
            .source = "a{b:url(a b);+c:d;}",
        },
        .{
            .faults = &.{
                .{ .found = .brace_open, .offset = 2 },
                .{ .found = .dot, .offset = 6 },
                .{ .found = .comment, .offset = 9 },
            },
            .source = "a.{}b..{}/*",
        },
        .{
            .faults = &.{.{ .found = null, .offset = 7 }},
            .source = "a{b:(c}",
        },
    };

    for (cases) |case| {
        _ = try machine.parse(case.source);

        const held = machine.tree.diagnostic_slice();

        try std.testing.expectEqual(case.faults.len, held.len);

        for (case.faults, held) |wanted_fault, diagnostic| {
            const found = if (wanted_fault.found) |kind| kind.to_u16() else null;

            try std.testing.expectEqual(found, diagnostic.found);
            try std.testing.expectEqual(wanted_fault.offset, diagnostic.span.offset);
        }
    }
}

test "the body of an unknown at rule needs only balance and a colon in each statement" {
    try expect_accepted(&.{
        "@theme { --color-*: initial; --*: initial; --a: b; }",
        "@layer base { @theme { --a-*: initial; } }",
        "@if $media == phone { $k: .15625; } @else if $media { $k: .08803; }",
        "@define-mixin icon $network { .icon.is-$(network):hover { color: $color; } }",
        "@mixin a($b: 1) { $c: d; &-e { f: g; } @media $q { h: i; } }",
        "@x { ; a { b: c; ; } }",
        "@utility x { > b { c: d; } }",
    });

    try expect_rejected(&.{
        "@x { b; }",
        "@x { a { b c; } }",
        "@x { a: (b; }",
        "@x { a: b) }",
        "@x { a { b: c }",
        "@x { a: 'b\n; }",
        "a { --color-*: initial; }",
        "@font-face { *a: b; }",
        "@-moz-document url-prefix() { > b { c: d } }",
    });
}

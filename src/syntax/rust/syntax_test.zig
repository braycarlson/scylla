const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Edition = @import("edition.zig").Edition;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const Random = @import("../../testing/random.zig");
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const blank_end = @import("lex.zig").blank_end;
const corpus = @import("../../testing/corpus.zig");
const environment = @import("../../testing/environment.zig");
const floor = @import("../../testing/floor.zig");
const lex_for = @import("lex.zig").lex_for;
const raw_of = @import("../raw.zig").raw_of;
const oracle = @import("../../testing/oracle.zig");
const oracle_names = @import("../testing/names.zig");
const stripe = @import("../../testing/stripe.zig");
const scan = @import("../../text.zig").scan;
const tally = @import("../../testing/tally.zig");
const trivia = @import("../trivia.zig");
const Events = EventsType(Kind);
const Node = Tree.Node;
const Row = oracle.Row;
const Tree = TreeType(Kind);

pub const Machine = struct {
    attributes: std.ArrayList(Row),
    comments: std.ArrayList(Span),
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

        machine.held.deinit(gpa);
        machine.expected.deinit(gpa);
        machine.comments.deinit(gpa);
        machine.attributes.deinit(gpa);
        machine.tree.deinit(gpa);
        machine.tokens.deinit(gpa);
        machine.raw.deinit(gpa);
        machine.events.deinit(gpa);
        gpa.destroy(machine);
    }

    fn complete(machine: *Machine, source: []const u8) bool {
        assert(source.len <= std.math.maxInt(u32));

        return machine.complete_for(source, .default);
    }

    fn complete_for(machine: *Machine, source: []const u8, edition: Edition) bool {
        assert(source.len <= std.math.maxInt(u32));

        machine.tokens.clear();

        lex_for(source, &machine.tokens, edition) catch |err| switch (err) {
            error.Truncated => return false,
        };

        assert(!machine.tokens.items.full() or machine.tokens.count() > 0);

        return true;
    }

    fn run(machine: *Machine, source: []const u8) bool {
        assert(source.len <= std.math.maxInt(u32));

        return machine.run_for(source, .default);
    }

    fn run_for(machine: *Machine, source: []const u8, edition: Edition) bool {
        assert(source.len <= std.math.maxInt(u32));

        machine.tokens.clear();

        lex_for(source, &machine.tokens, edition) catch |err| switch (err) {
            error.Truncated => assert(machine.tokens.items.full()),
        };

        raw_of(Kind, machine.tokens.slice(), &machine.raw) catch |err| switch (err) {
            error.Truncated => return false,
        };

        assert(machine.raw.count() == machine.tokens.count());

        return true;
    }

    fn invalid(machine: *const Machine) ?u32 {
        const raw = machine.raw.const_slice();

        assert(raw.len == machine.tokens.count());

        const position = std.mem.findScalar(Kind, raw, .error_token) orelse return null;

        assert(raw[position] == .error_token);

        return @intCast(position);
    }

    fn parse(machine: *Machine, source: []const u8) !Structure {
        assert(source.len <= std.math.maxInt(u32));

        return machine.parse_for(source, .default);
    }

    pub fn parse_for(machine: *Machine, source: []const u8, edition: Edition) !Structure {
        assert(source.len <= std.math.maxInt(u32));

        try require(machine.run_for(source, edition), "the source overran its tokens", .{});

        assert(machine.raw.count() == machine.tokens.count());
        assert(machine.events.count() <= event_count_max);

        return machine.parser.build_for(
            source,
            machine.tokens.slice(),
            machine.raw.const_slice(),
            &machine.events,
            &machine.tree,
            edition,
        );
    }

    fn walk(machine: *Machine, gpa: std.mem.Allocator, length: u32) !void {
        const tokens = machine.tokens.slice();

        assert(tokens.len == machine.raw.count());
        if (tokens.len > 0) assert(tokens[tokens.len - 1].end() <= length);

        machine.held.clearRetainingCapacity();

        if (machine.tree.count() == 0) return;

        for (machine.tree.slice(), 0..) |node, index| {
            if (std.mem.findScalar(Kind, &skipped, node.kind) != null) continue;

            if (node.kind == .generics) {
                if (!machine.parameters_held(@intCast(index))) continue;
            }

            const span = machine.printed_span(node);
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

    fn parameters_held(machine: *const Machine, node: u32) bool {
        assert(node < machine.tree.count());
        assert(machine.tree.kind_at(node) == .generics);

        var child = machine.tree.child_first_of(node);

        for (0..machine.tree.count()) |_| {
            const held = child orelse return false;

            switch (machine.tree.kind_at(held)) {
                .const_param, .lifetime_param, .type_param => return true,
                else => {},
            }

            child = machine.tree.sibling_next_of(held);
        }

        return false;
    }

    fn printed_span(machine: *const Machine, node: Tree.Node) Span {
        assert(node.token_start <= node.token_end);

        const tokens = machine.tokens.slice();
        const span = node.span(Token, tokens);
        const parameter = node.kind == .lifetime_param or node.kind == .type_param;
        if (!parameter) return span;
        if (node.token_end < node.token_start + 2) return span;
        if (machine.raw.const_slice()[node.token_end - 1] != .colon) return span;

        const end = tokens[node.token_end - 2].end();

        assert(end > span.offset);
        assert(end < span.end());

        return .{ .offset = span.offset, .length = end - span.offset };
    }

    fn comments_find(machine: *Machine, gpa: std.mem.Allocator) !void {
        const raw = machine.raw.const_slice();
        const tokens = machine.tokens.slice();

        assert(raw.len == tokens.len);

        machine.comments.clearRetainingCapacity();

        for (raw, tokens) |kind, token| {
            switch (kind) {
                .comment, .doc_comment => try machine.comments.append(gpa, .{
                    .offset = token.offset,
                    .length = token.length,
                }),
                else => {},
            }
        }

        const comments = machine.comments.items;

        assert(comments.len <= raw.len);
        if (comments.len > 1) assert(comments[0].end() <= comments[1].offset);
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
        try machine.comments_find(gpa);
        try machine.wanted(gpa, source, rows);

        assert(machine.held.items.len <= machine.tree.count());
        assert(machine.expected.items.len <= rows.len);

        return rows_equal(&.{ .held = machine.held.items, .expected = machine.expected.items });
    }

    fn wanted(
        machine: *Machine,
        gpa: std.mem.Allocator,
        source: []const u8,
        rows: []const Row,
    ) !void {
        assert(source.len <= std.math.maxInt(u32));
        assert(rows.len <= std.math.maxInt(u32));

        const comments = machine.comments.items;
        const found = &machine.expected;
        const length: u32 = @intCast(source.len);

        try attributes_gather(gpa, rows, &machine.attributes);
        found.clearRetainingCapacity();

        const attributes = machine.attributes.items;

        for (rows) |row| {
            if (std.mem.eql(u8, row.name, "File")) {
                try found.append(gpa, .{ .name = row.name, .offset = 0, .end = length });

                continue;
            }

            if (row.offset >= row.end) continue;
            if (comment_covers(source, comments, row)) continue;

            const start = start_of(source, comments, attributes, rows.len, row);

            try found.append(gpa, .{ .name = row.name, .offset = start, .end = row.end });
        }

        Row.sort_slice(found.items);

        assert(found.items.len <= rows.len);
        if (found.items.len > 1) assert(!Row.less_than({}, &found.items[1], &found.items[0]));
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
    root: ?[]const u8,
};

const CorpusTally = struct {
    abstained: u32,
    compared: u32,
    differing: u32,
};

const Construct = struct {
    name: []const u8,
    source: []const u8,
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

const Walked = enum {
    abstained,
    differs,
    matches,
};

const alphabet = "abc_09 \t\n\r()[]{}:,.=+-*/%<>!&|^~@;'\"\\#?$fnletmatchimplusewhere" ++
    "\x00\xff\xc3\xa9";

const alphabet_length: u32 = 66;
const diagnostic_count_max: u32 = 0x0000_0400;
const event_count_max: u32 = 0x0030_0000;
const every_category = [_][]const u8{ "not-rust", "shape" };
const file_count_max: u32 = 1 << 20;
const fixture_root = "tests/fixtures/rust";
const golden_root = "tests/fixtures/golden-rust";
const node_count_max: u32 = 0x0010_0000;
const none: u32 = std.math.maxInt(u32);
const not_rust = [_][]const u8{"not-rust"};
const raw_count_max: u32 = 0x0010_0000;
const report_lines_max: u32 = 24;
const report_shown_max: u32 = 3;
const residue_name = "residue-rust.json";
const skipped = [_]Kind{.error_node};
const soup_bytes_max: u32 = 512;
const soup_round_count: u32 = 512;
const source_bytes_max: u32 = 1 << 24;
const suite = "syntax_rust";
const token_count_max: u32 = 0x0010_0000;

const statements = [_][]const u8{
    "ImplItemConst",
    "ImplItemFn",
    "ImplItemType",
    "ItemConst",
    "ItemEnum",
    "ItemExternCrate",
    "ItemFn",
    "ItemForeignMod",
    "ItemImpl",
    "ItemMacro",
    "ItemMod",
    "ItemStatic",
    "ItemStruct",
    "ItemTrait",
    "ItemType",
    "ItemUnion",
    "ItemUse",
    "TraitItemConst",
    "TraitItemFn",
    "TraitItemType",
};

const constructs = [_]Construct{
    .{ .name = "a const trait bound", .source = "trait Held: const Other {}\n" },
    .{
        .name = "a bracketed const bound",
        .source = "fn held<T>()\nwhere\n    T: [const] Default,\n{\n}\n",
    },
    .{ .name = "an auto trait", .source = "auto trait Held {}\n" },
    .{ .name = "a const trait impl", .source = "impl const Other for Thing {}\n" },
    .{ .name = "a declarative macro", .source = "pub macro held($item:item) {}\n" },
    .{
        .name = "a declarative macro with rules",
        .source = "macro held {\n    () => {};\n}\n",
    },
    .{
        .name = "a const parameter default",
        .source = "struct Held<const WIDE: bool = false> {\n    held: bool,\n}\n",
    },
    .{
        .name = "a safe foreign function",
        .source = "unsafe extern \"C\" {\n    pub safe fn held(value: u32);\n}\n",
    },
    .{ .name = "a const extern function", .source = "pub const extern \"C\" fn held() {}\n" },
    .{
        .name = "a nested const unsafe function",
        .source = "fn held() {\n    const unsafe fn inner(value: usize) {}\n}\n",
    },
    .{
        .name = "a full range in a for header",
        .source = "fn held() {\n    for index in .. {}\n}\n",
    },
    .{
        .name = "a const closure",
        .source = "fn held() {\n    let counted = const || 1;\n}\n",
    },
    .{
        .name = "a trailing where clause on an associated type",
        .source = "impl Held for Thing {\n    type Value = u32\n    where\n" ++
            "        Self: Sized;\n}\n",
    },
    .{
        .name = "a frontmatter behind a shebang",
        .source = "#!/usr/bin/env cargo\n---cargo\n[package]\nedition = \"2024\"\n---\n" ++
            "fn held() {}\n",
    },
    .{
        .name = "a break before a block in a condition",
        .source = "fn held() {\n    if break {}\n    while break {}\n}\n",
    },
    .{
        .name = "closures behind a binder and coroutine qualifiers",
        .source = "fn held() {\n    let counted = for<'a> move || 1;\n    static move || {};\n" ++
            "    async move || {};\n    let _ = static async || {};\n}\n",
    },
    .{
        .name = "a tuple index written before a spaced dot",
        .source = "fn held() {\n    x.0. await;\n    x.0. call();\n}\n",
    },
    .{
        .name = "default items and members",
        .source = "default unsafe impl Held for Thing {\n    default fn held() {}\n" ++
            "    default type Value = u32;\n}\n",
    },
    .{
        .name = "trait objects led by a lifetime, a binder, or a parenthesized bound",
        .source = "type Held = 'static + Other;\ntype Boxed = Box<Other + 'static>;\n" ++
            "type Bound = for<'a> Other<'a> + Send;\nfn held<T: (Copy) + (?Sized)>() {}\n",
    },
    .{ .name = "a self path parameter", .source = "fn held(self::Thing: Thing) {}\n" },
    .{
        .name = "a variadic parameter with a pattern",
        .source = "unsafe extern \"C\" {\n    fn held(value: u32, _: ...);\n}\n",
    },
    .{
        .name = "safe and unsafe foreign statics",
        .source = "unsafe extern {\n    pub safe static mut COUNTED: i32;\n" ++
            "    pub unsafe static HELD: u8;\n}\n",
    },
    .{
        .name = "a const item with a where clause",
        .source = "const HELD<T>: u32 = 0\nwhere\n    T: Copy;\n",
    },
    .{
        .name = "an attributed return value",
        .source = "fn held() -> u32 {\n    return #[allow(unused)] 1;\n}\n",
    },
    .{ .name = "a const impl block", .source = "const impl<T: [const] Clone> Held<T> {}\n" },
    .{
        .name = "a const bound after a binder",
        .source = "fn held(f: impl for<'a> [const] FnOnce(&'a u32)) {}\n",
    },
    .{
        .name = "super let, do yeet, and become",
        .source = "fn held() {\n    super let value = 1;\n    do yeet;\n    become held();\n}\n",
    },
    .{
        .name = "a builtin deref pattern",
        .source = "fn held() {\n    let builtin # deref(_) = 1;\n}\n",
    },
    .{ .name = "keyword field names", .source = "fn held() {\n    x.self;\n    x.Self;\n}\n" },
    .{
        .name = "field defaults, unsafe fields, rooted use trees, and dotted range patterns",
        .source = "struct Held {\n    f: f32 = 0.0,\n    unsafe c: u8,\n}\nuse std::{::io, *};\n" ++
            "fn held() {\n    match 1 {\n        0 ... 9 => (),\n        _ => (),\n    }\n}\n",
    },
    .{
        .name = "gen blocks and functions",
        .source = "gen fn held() {}\nasync gen fn other() {}\nfn third() {\n" ++
            "    gen { yield 1; };\n    async gen move { yield 1; };\n}\n",
    },
    .{
        .name = "return type notation and parenthesized bindings",
        .source = "fn held<T>()\nwhere\n    T::method(..): Send,\n{\n}\n" ++
            "type Held = Iter<Item(T): Clone, Item::<T> = u8>;\n" ++
            "type Boxed = Box<Fn::(i32) -> ()>;\n",
    },
    .{
        .name = "an impl restriction and a typed try block",
        .source = "pub impl(crate) unsafe trait Held {}\nimpl () {}\n" ++
            "fn held() {\n    let _ = try bikeshed T<U> {};\n}\n",
    },
    .{
        .name = "mut restrictions on record and tuple fields",
        .source = "struct Foo { mut(super) unsafe i: i32 }\n" ++
            "struct Bar(pub(crate) mut(super) i32);\n" ++
            "struct Baz { pub mut(self) i: i32, mut(in crate) j: u8 }\n",
    },
    .{
        .name = "unnamed enum variants",
        .source = "enum Held {\n    A,\n    _,\n    _ = ..,\n    _(u8),\n    _ { a: u8 },\n}\n",
    },
    .{
        .name = "an impl restriction before const, unsafe and auto",
        .source = "impl(crate) const trait Held {}\nimpl(self) unsafe auto trait Other {}\n",
    },
};

comptime {
    assert(alphabet.len == alphabet_length);
    assert(alphabet_length < soup_bytes_max);
}

fn corpus_fixtures(gpa: std.mem.Allocator) !corpus.Files {
    const root = corpus.named(.root) orelse return error.SkipZigTest;
    const found = try corpus.collect(gpa, root, source_bytes_max, corpus_selected);

    assert(root.len > 0);
    assert(found.slice().len <= file_count_max);

    return found;
}

fn corpus_selected(basename: []const u8) bool {
    assert(basename.len > 0);

    return std.mem.eql(u8, std.Io.Dir.path.extension(basename), ".rs");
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

fn gap_blank(source: []const u8, gap: Span) bool {
    assert(gap.end() <= source.len);

    const mark: u32 = if (gap.offset == 0) @min(scan.mark_width(source), gap.length) else 0;
    const start = gap.offset + mark;

    return blank_end(source[0..gap.end()], start) == gap.end();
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

const Bounds = struct {
    end: u32,
    offset: u32,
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
            gap_blank(named.source, gap.span),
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

            const edition = Edition.resolve_file(std.testing.io, worker.shared.root, &.{
                .name_path = fixture.name,
                .source = fixture.source,
            });

            if (!machine.complete_for(fixture.source, edition)) return;

            switch (check) {
                .census => {
                    const root = worker.shared.golden.?;

                    switch (try census_against_corpus(
                        worker.gpa,
                        machine,
                        root,
                        fixture,
                        edition,
                    )) {
                        .abstained => counted.abstained += 1,
                        .compared => counted.compared += 1,
                    }
                },
                .classify => try worker.visit_classify(fixture, edition, counted),
                .invariants => {
                    _ = try machine.parse_for(fixture.source, edition);

                    try invariants_hold(machine, fixture.name);
                    try tally.agree(&.{
                        .name = fixture.name,
                        .suite = suite,
                        .test_name = "invariants",
                    });
                },
                .walk => try worker.visit_walk(fixture, edition, counted),
            }
        }

        fn visit_classify(
            worker: *CorpusWorker,
            fixture: *const Fixture,
            edition: Edition,
            counted: *Tally,
        ) !void {
            const machine = worker.machine;

            assert(fixture.name.len > 0);
            assert(counted.differing <= counted.compared);

            try require(
                machine.run_for(fixture.source, edition),
                "{s} overran",
                .{fixture.name},
            );

            const invalid = machine.invalid();

            try require(
                invalid == null,
                "{s} classifies token {?d} to an ErrorToken",
                .{ fixture.name, invalid },
            );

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
        }

        fn visit_walk(
            worker: *CorpusWorker,
            fixture: *const Fixture,
            edition: Edition,
            counted: *Tally,
        ) !void {
            assert(fixture.name.len > 0);
            assert(counted.differing <= counted.compared);

            const root = worker.shared.golden.?;
            const no_differing: ?*Differing = null;

            switch (try walk_against_corpus(
                worker.gpa,
                worker.machine,
                root,
                fixture,
                edition,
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

    const shared: CorpusShared = .{
        .carried = carried,
        .golden = golden,
        .root = corpus.named(.root),
    };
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

    const corpus_root = corpus.named(.root);

    for (found) |*fixture| {
        if (carried.contains(fixture.name)) continue;

        const edition = Edition.resolve_file(std.testing.io, corpus_root, &.{
            .name_path = fixture.name,
            .source = fixture.source,
        });

        if (!machine.complete_for(fixture.source, edition)) continue;

        _ = try walk_against_corpus(gpa, machine, root, fixture, edition, &differing);
    }

    assert(differing.count == counted.differing);

    try differing_fail(&differing, counted.compared);
}

fn diverges(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
    edition: Edition,
) !bool {
    var golden: oracle.Golden = undefined;
    if (!try oracle.golden(gpa, &.{ .name = fixture.name, .root = root }, &golden)) return true;
    defer golden.deinit(gpa);

    assert(root.len > 0);
    assert(fixture.name.len > 0);

    if (golden.broken) return true;
    if (!machine.run_for(fixture.source, edition)) return true;
    if (machine.invalid() != null) return true;

    _ = try machine.parse_for(fixture.source, edition);

    const matches = try machine.walk_matches(gpa, fixture.source, golden.ast.items);
    return !matches;
}

fn census_against_corpus(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
    edition: Edition,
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

    _ = try machine.parse_for(fixture.source, edition);

    try census_matches(machine, golden.ast.items, fixture.name);
    try tally.agree(&.{ .name = fixture.name, .suite = suite, .test_name = "census" });

    return .compared;
}

fn walk_against_corpus(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
    edition: Edition,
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

    _ = try machine.parse_for(fixture.source, edition);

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

fn comment_covers(source: []const u8, comments: []const Span, row: Row) bool {
    assert(row.offset < row.end);
    assert(source.len <= std.math.maxInt(u32));
    assert(comments.len <= std.math.maxInt(u32));

    const comment = comment_before(comments, row.offset) orelse return false;
    const end = comment.end();
    const returned = end < source.len and source[end] == '\r';

    assert(comment.offset <= row.offset);
    assert(end <= source.len);

    return row.end <= end + @intFromBool(returned);
}

fn start_of(
    source: []const u8,
    comments: []const Span,
    attributes: []const Row,
    row_count: usize,
    row: Row,
) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(comments.len <= std.math.maxInt(u32));
    assert(row.offset < row.end);

    const expression = std.mem.startsWith(u8, row.name, "Expr");
    var start = row.offset;

    assert(attributes.len <= row_count);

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

    return start;
}

fn past_attributes(
    source: []const u8,
    attributes: []const Row,
    row_count: usize,
    bounds: Bounds,
) u32 {
    assert(bounds.offset < none);
    assert(bounds.end < none);

    var held = bounds.offset;

    assert(attributes.len <= row_count);
    assert(source.len <= std.math.maxInt(u32));

    for (0..row_count) |_| {
        const found = attribute_at(attributes, .{ .offset = held, .end = bounds.end }) orelse {
            return held;
        };

        held = blank_skipped(source, .{ .offset = found.end, .end = bounds.end });
    }

    return held;
}

fn attribute_at(attributes: []const Row, bounds: Bounds) ?Row {
    assert(attributes.len <= std.math.maxInt(u32));
    assert(bounds.offset < none);

    const first = std.sort.partitionPoint(Row, attributes, bounds.offset, attribute_before);

    assert(first <= attributes.len);
    if (first > 0) assert(attributes[first - 1].offset < bounds.offset);

    for (attributes[first..]) |attribute| {
        if (attribute.offset != bounds.offset) return null;
        if (attribute.end <= bounds.end) return attribute;
    }

    return null;
}

fn attribute_before(offset: u32, attribute: Row) bool {
    assert(attribute.offset <= attribute.end);

    return attribute.offset < offset;
}

fn advanced(source: []const u8, comments: []const Span, bounds: Bounds) u32 {
    assert(bounds.offset < none);
    assert(bounds.end < none);

    var held = bounds.offset;

    assert(source.len <= std.math.maxInt(u32));
    assert(comments.len <= raw_count_max);

    for (0..comments.len + 1) |_| {
        const comment = comment_at(comments, held) orelse break;

        held = blank_skipped(source, .{ .offset = comment.end(), .end = bounds.end });
    }

    return held;
}

fn comment_at(comments: []const Span, offset: u32) ?Span {
    assert(comments.len <= std.math.maxInt(u32));
    assert(offset < none);

    const comment = comment_before(comments, offset) orelse return null;

    assert(comment.offset <= offset);
    assert(comment.length > 0);

    if (comment.contains(offset)) return comment;
    return null;
}

fn comment_before(comments: []const Span, offset: u32) ?Span {
    assert(comments.len <= std.math.maxInt(u32));
    assert(offset < none);

    const after = std.sort.partitionPoint(Span, comments, offset, comment_started);

    assert(after <= comments.len);
    if (after < comments.len) assert(comments[after].offset > offset);

    if (after == 0) return null;
    return comments[after - 1];
}

fn comment_started(offset: u32, comment: Span) bool {
    assert(comment.length <= std.math.maxInt(u32) - comment.offset);

    return comment.offset <= offset;
}

fn blank_skipped(source: []const u8, bounds: Bounds) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(bounds.offset < none);
    assert(bounds.end < none);

    var held = bounds.offset;

    while (held < bounds.end) : (held += 1) {
        if (!scan.is_ascii_whitespace(source[held])) break;
    }

    assert(held >= bounds.offset);
    if (held < bounds.end) assert(!scan.is_ascii_whitespace(source[held]));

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

fn rows_contain(rows: []const Row, held: Row) bool {
    assert(held.name.len > 0);
    assert(held.offset <= held.end);
    assert(rows.len <= std.math.maxInt(u32));

    for (rows) |row| {
        if (Row.order(.{ .left = &row, .right = &held }) == .eq) return true;
    }

    return false;
}

fn rows_named(rows: []const Row, name: []const u8) u32 {
    var found: u32 = 0;

    assert(name.len > 0);
    assert(rows.len <= node_count_max);

    for (rows) |row| {
        if (std.mem.eql(u8, row.name, name)) found += 1;
    }

    assert(found <= rows.len);

    return found;
}

fn row_at(rows: []const Row, name: []const u8, offset: u32) ?Row {
    assert(name.len > 0);
    assert(rows.len <= node_count_max);

    for (rows) |row| {
        if (row.offset != offset) continue;
        if (std.mem.eql(u8, row.name, name)) return row;
    }

    return null;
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

fn walk_require(condition: bool, rows: []const Row, comptime message: []const u8) !void {
    comptime assert(message.len > 0);
    assert(rows.len <= node_count_max);

    if (condition) return;

    std.debug.print(message ++ "\n", .{});

    for (rows) |row| {
        std.debug.print("  {s} {d} {d}\n", .{ row.name, row.offset, row.end });
    }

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

test "a foreign module in a body closes with its function" {
    const gpa = std.testing.allocator;

    const source = "fn outer() {\n    unsafe extern \"C\" {\n        fn signal(number: i32) -> " ++
        "usize;\n    }\n}\n\nfn filler() {}\n";

    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse(source);

    try machine.walk(gpa, length);

    const walk = machine.held.items;
    const outer = row_at(walk, "ItemFn", 0);

    try walk_require(outer != null, walk, "the outer function is a node");

    try walk_require(
        outer.?.end < length,
        walk,
        "the foreign module carried the function to the end of the file",
    );

    try walk_require(
        rows_named(walk, "ItemForeignMod") > 0,
        walk,
        "the foreign module is a node of its own",
    );

    try walk_require(
        rows_named(walk, "ItemFn") == 2,
        walk,
        "the outer function and the filler each stand alone",
    );

    try walk_require(
        rows_named(walk, "ForeignItemFn") > 0,
        walk,
        "the foreign declaration is its own node",
    );
}

test "classify runs the corpus without an unclaimed byte" {
    const gpa = std.testing.allocator;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &not_rust);
    defer carried.deinit(gpa);

    const no_golden: ?[]const u8 = null;
    const counted = try corpus_checked(.classify, gpa, &carried, no_golden, found.slice());

    try require(
        counted.compared >= floor.corpus_classify_rust,
        "the corpus lost its Rust files: {d} classified, floor {d}",
        .{ counted.compared, floor.corpus_classify_rust },
    );
}

test "the tree holds its invariants over the corpus" {
    const gpa = std.testing.allocator;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &not_rust);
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

test "a precise capture is one bound" {
    const gpa = std.testing.allocator;
    const source = "fn held<T>() -> impl Iterator<Item = T> + use<T> { core::iter::empty() }\n";
    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(Structure.complete, try machine.parse(source));
    try machine.walk(gpa, length);

    const capture: Row = .{ .name = "PreciseCapture", .offset = 42, .end = 48 };
    const walk = machine.held.items;

    try walk_require(rows_contain(walk, capture), walk, "the precise capture is one node");
}

test "a statement macro, a rest, a leading bar, and an inner arm attribute walk as syn does" {
    const gpa = std.testing.allocator;

    const source = "struct S(pub (A, u32));\n" ++
        "fn f(x: u8) -> u8 {\n" ++
        "    match x {\n" ++
        "        #![allow(unused)]\n" ++
        "        (..) => {}\n" ++
        "        | 1 => {}\n" ++
        "        _ => {}\n" ++
        "    }\n" ++
        "    quote! { a }.into()\n" ++
        "}\n";

    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(Structure.complete, try machine.parse(source));
    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);
    try machine.walk(gpa, length);

    const walk = machine.held.items;
    const tuple: Row = .{ .name = "TypeTuple", .offset = 13, .end = 21 };
    const rest: Row = .{ .name = "PatTuple", .offset = 92, .end = 96 };
    const arm: Row = .{ .name = "Arm", .offset = 92, .end = 102 };
    const bar: Row = .{ .name = "PatOr", .offset = 111, .end = 114 };
    const call: Row = .{ .name = "ExprMethodCall", .offset = 147, .end = 166 };
    const invoked: Row = .{ .name = "ExprMacro", .offset = 147, .end = 159 };

    try walk_require(rows_contain(walk, tuple), walk, "a pub field holds a tuple type");
    try walk_require(rows_named(walk, "VisRestricted") == 0, walk, "pub (A, u32) is plain pub");
    try walk_require(rows_contain(walk, rest), walk, "a lone rest in parens is a tuple pattern");
    try walk_require(rows_contain(walk, arm), walk, "the first arm opens past the inner attribute");
    try walk_require(rows_contain(walk, bar), walk, "a leading bar opens an or-pattern");
    try walk_require(rows_contain(walk, call), walk, "a brace macro the dot follows is a receiver");
    try walk_require(rows_contain(walk, invoked), walk, "the brace macro is an expression");
}

test "a brace macro, an unsafe default, and a parameter without a name keep their nodes" {
    const gpa = std.testing.allocator;

    const source = "fn f() { y as A<B! {a}>; }\n" ++
        "struct S<const N: u8 = unsafe { c }>;\n" ++
        "type F = fn(&mut : B);\n";

    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(Structure.complete, try machine.parse(source));
    try std.testing.expectEqual(1, machine.tree.diagnostic_slice().len);
    try machine.walk(gpa, length);

    const walk = machine.held.items;
    const cast: Row = .{ .name = "ExprCast", .offset = 9, .end = 23 };
    const invoked: Row = .{ .name = "TypeMacro", .offset = 16, .end = 22 };
    const parameter: Row = .{ .name = "ConstParam", .offset = 36, .end = 62 };
    const fallback: Row = .{ .name = "ExprUnsafe", .offset = 50, .end = 62 };
    const unnamed: Row = .{ .name = "BareFnArg", .offset = 77, .end = 85 };

    try walk_require(rows_contain(walk, cast), walk, "the cast takes the whole generic type");
    try walk_require(rows_contain(walk, invoked), walk, "the brace macro is the argument");
    try walk_require(rows_contain(walk, parameter), walk, "the default ends the parameter");
    try walk_require(rows_contain(walk, fallback), walk, "the unsafe block is the default");
    try walk_require(rows_contain(walk, unnamed), walk, "a missing name keeps the parameter");
}

test "a trait alias opens its own item" {
    const gpa = std.testing.allocator;
    const source = "trait Held = Clone + Send;\n";
    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(Structure.complete, try machine.parse(source));
    try machine.walk(gpa, length);

    const alias: Row = .{ .name = "ItemTraitAlias", .offset = 0, .end = 26 };
    const walk = machine.held.items;

    try walk_require(rows_contain(walk, alias), walk, "the trait alias is an item");
    try walk_require(rows_named(walk, "ItemTrait") == 0, walk, "the trait alias is no trait");
}

test "every recent construct parses without an error" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (constructs) |construct| {
        const outcome = try machine.parse(construct.source);
        const errors = machine.tree.diagnostic_slice();

        try require(outcome == .complete, "{s} does not parse whole", .{construct.name});
        try require(errors.len == 0, "{s} parses with {any}", .{ construct.name, errors });
        try require(machine.invalid() == null, "{s} classifies to an error", .{construct.name});
    }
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
        compared >= floor.fixture_walk_rust,
        "the Rust fixtures lost a walk: {d} compared, floor {d}",
        .{ compared, floor.fixture_walk_rust },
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
        counted.compared >= floor.corpus_census_rust,
        "the corpus lost its Rust files: {d} counted, {d} abstained, floor {d}",
        .{ counted.compared, counted.abstained, floor.corpus_census_rust },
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
        named >= floor.corpus_walk_rust,
        "the corpus lost its Rust files: {d} named, {d} abstained, floor {d}",
        .{ named, counted.abstained, floor.corpus_walk_rust },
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
            try diverges(gpa, machine, golden_root, fixture, .default),
            "{s} matches its golden and needs no residue row",
            .{fixture.name},
        );
    }

    const held = corpus.named(.golden) orelse return error.SkipZigTest;
    const corpus_root = corpus.named(.root);
    var found_corpus = try corpus_fixtures(gpa);
    defer found_corpus.deinit(gpa);

    for (found_corpus.slice()) |*fixture| {
        if (!carried.contains(fixture.name)) continue;

        const edition = Edition.resolve_file(std.testing.io, corpus_root, &.{
            .name_path = fixture.name,
            .source = fixture.source,
        });

        if (!machine.complete_for(fixture.source, edition)) continue;

        try named.append(gpa, fixture.name);

        try require(
            try diverges(gpa, machine, held, fixture, edition),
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

    _ = try machine.parse("struct S { a i32 }");

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);

    const held = machine.tree.diagnostic_slice()[0];

    try std.testing.expectEqual(Kind.colon, held.expected_kind(Kind).?);
    try std.testing.expectEqual(Kind.identifier, held.found_kind(Kind).?);

    const ended_source = "impl S";

    _ = try machine.parse(ended_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);

    const ended = machine.tree.diagnostic_slice()[0];

    try std.testing.expectEqual(ended_source.len, ended.span.end());
    try std.testing.expectEqual(1, ended.span.length);

    try std.testing.expectEqual(Kind.brace_open, ended.expected_kind(Kind).?);
    try std.testing.expectEqual(null, ended.found_kind(Kind));
}

test "a reference type takes no bounds and a generic list needs its closing angle" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const broken = [_][]const u8{
        "struct Bar<'a> { w: &'a dyn Foo + Send }",
        "fn f(x: *const dyn Foo + Send) {}",
        "fn main() { if x as u32 < 4 {} }",
        "fn main() { let y: Foo<4 = v; }",
    };

    for (broken) |source| {
        _ = try machine.parse(source);

        try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    }

    const held = [_][]const u8{
        "struct Bar<'a> { w: &'a (dyn Foo + Send), v: Box<dyn Foo + Send> }",
        "fn main() { let y = x as Foo <u8>; let z: Vec< u8 > = v; let w: Vec<u8>= v; }",
        "fn f<T: Foo + Send>(x: impl Foo + Send) {}",
    };

    for (held) |source| {
        _ = try machine.parse(source);

        try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);
    }
}

test "a match arm needs a pattern and the arrow after it" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const broken = [_][]const u8{
        "fn f() { match x { y } }",
        "fn f() { match x { {} => 1, } }",
        "fn f() { match x { A => 1, {} } }",
        "fn f() { match x { & => 1, } }",
    };

    for (broken) |source| {
        _ = try machine.parse(source);

        try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    }

    _ = try machine.parse("fn f() { match x { A | B => 1, &_ => {} } }");

    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);
}

test "an unnamed variant, a binding without a type, and a where clause on a static are errors" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const broken = [_][]const u8{
        "enum Held {#[attr]}\n",
        "fn held() -> impl Iterator<Item = , Item = > {}\n",
        "static HELD: u32 = 0\nwhere\n    u32: Copy;\n",
        "const HELD = 0;\n",
        "const mut HELD: u32 = 0;\n",
        "static _: i32 = 5;\n",
        "static HELD<i32>: u32 = 0;\n",
        "type Held = *();\n",
        "type Held = <()>;\n",
        "const _: [&];\n",
        "use crate::;\n",
        "unsafe async fn held() {}\n",
    };

    for (broken) |source| {
        _ = try machine.parse(source);

        try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    }
}

test "a postfix after an open range ends the closure, and a spaced tuple index splits its dot" {
    const gpa = std.testing.allocator;
    const source = "fn f() {\n    || 1.. .method();\n    x.0. await;\n}\n";
    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(Structure.complete, try machine.parse(source));
    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);
    try machine.walk(gpa, length);

    const walk = machine.held.items;
    const call: Row = .{ .name = "ExprMethodCall", .offset = 13, .end = 29 };
    const closure: Row = .{ .name = "ExprClosure", .offset = 13, .end = 19 };
    const awaited: Row = .{ .name = "ExprAwait", .offset = 35, .end = 45 };
    const field: Row = .{ .name = "ExprField", .offset = 35, .end = 38 };

    try walk_require(rows_contain(walk, call), walk, "the method call takes the closure");
    try walk_require(rows_contain(walk, closure), walk, "the closure ends with its range");
    try walk_require(rows_contain(walk, awaited), walk, "the await reads the field");
    try walk_require(rows_contain(walk, field), walk, "the field index stops before the dot");
}

test "an unsafe attribute is checked and keeps its contents as plain tokens" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const plain = "#[a(b = \"c\" + d(e))]\nfn f() {}\n";
    const wrapped = "#[unsafe(b = \"c\" + d(e))]\nfn f() {}\n";

    try std.testing.expectEqual(Structure.complete, try machine.parse(plain));
    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);
    try machine.walk(gpa, plain.len);

    const wanted = try gpa.dupe(Row, machine.held.items);
    defer gpa.free(wanted);

    try std.testing.expectEqual(Structure.complete, try machine.parse(wrapped));
    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);
    try machine.walk(gpa, wrapped.len);

    const found = machine.held.items;

    try std.testing.expectEqual(wanted.len, found.len);

    const offset: u32 = wrapped.len - plain.len;

    for (wanted, found) |*held, *row| {
        const start = if (held.offset > 2) held.offset + offset else held.offset;

        try std.testing.expectEqualStrings(held.name, row.name);
        try std.testing.expectEqual(start, row.offset);
        try std.testing.expectEqual(held.end + offset, row.end);
    }
}

test "a tuple index behind a commented dot splits, and an awaited loop keeps its pattern" {
    const gpa = std.testing.allocator;
    const source = "fn f() {\n    x. /* c */ 0.1;\n    for await y in x {}\n}\n";
    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(Structure.complete, try machine.parse(source));
    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);
    try machine.walk(gpa, length);

    const walk = machine.held.items;
    const field: Row = .{ .name = "ExprField", .offset = 13, .end = 27 };
    const inner: Row = .{ .name = "ExprField", .offset = 13, .end = 25 };
    const loop: Row = .{ .name = "ExprForLoop", .offset = 33, .end = 52 };
    const pattern: Row = .{ .name = "PatIdent", .offset = 43, .end = 44 };

    try walk_require(rows_contain(walk, field), walk, "the outer field takes the second index");
    try walk_require(rows_contain(walk, inner), walk, "the inner field ends at the first index");
    try walk_require(rows_contain(walk, loop), walk, "the loop starts at its keyword");
    try walk_require(rows_contain(walk, pattern), walk, "the pattern starts behind the await");
}

test "a closure needs the bar that closes its parameters" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const broken = [_][]const u8{
        "fn held() { let sum = |left left + 1; }\n",
        "fn held() { let sum = |left, right; }\n",
        "fn held() { let sum = |left: u32 { left }; }\n",
    };

    for (broken) |source| {
        _ = try machine.parse(source);

        try std.testing.expect(machine.tree.diagnostic_slice().len > 0);

        const first = machine.tree.diagnostic_slice()[0];

        try std.testing.expectEqual(Kind.@"or", first.expected_kind(Kind).?);
    }

    const whole = "fn held() { let sum = |left, right: u32,| left; let one = move || 1; }\n";

    _ = try machine.parse(whole);

    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);
}

test "unclosed delimiters, open literals, and missing operands are errors" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const broken = [_][]const u8{
        "fn held() {\n",
        "use std::{error::Error;\n",
        "fn held() { foo!(bar } }\n",
        "fn held() {}\n/* open",
        "fn held() { let x = \"open; }\n",
        "fn held() { 1 + }\n",
        "fn held() { (a, , b); }\n",
        "type Held = Held<0, ,T>;\n",
        "fn held() { 0..=; }\n",
        "fn held(a: A) {\n    a.\n}\n",
    };

    for (broken) |source| {
        _ = try machine.parse(source);

        try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    }
}

test "statements that run together or lose their parts are errors" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const broken = [_][]const u8{
        "fn held() { let _ = match x { _ => 1 } else { return }; }\n",
        "fn held() {#[attr]}\n",
        "fn held() {\n    foo(1)\n    return 92;\n}\n",
        "fn held() { S { field = foo }; }\n",
        "fn held() { let _ = async {} }\n",
        "fn held() { || -> () unsafe { () }; }\n",
        "fn held() { ..z = 2; }\n",
        "#![]\n",
        "#![p = ]\n",
        "#![p::]\n",
        "#![unsafe]\n",
        "struct Held<const N: i32 = i32::MAX>;\n",
        "fn held<T>() where T: ?for<'a> Sized {}\n",
        "fn held() {}\n/// documents nothing\n",
        "macro_rules! held { () => {} };\n",
    };

    for (broken) |source| {
        _ = try machine.parse(source);

        try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    }

    _ = try machine.parse("fn held() {\n    'outer: loop {}\n    let x = 1;\n    x\n}\n");

    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);
}

test "a restriction names a scope and a field takes it before unsafe, as rustc reads it" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const broken = [_][]const u8{
        "struct Foo { unsafe mut(super) i: i32 }\n",
        "struct S(mut i32);\n",
        "struct S { mut i: i32 }\n",
        "struct S { mut() i: i32 }\n",
        "struct S { mut(foo) i: i32 }\n",
        "struct S { mut(crate::m) i: i32 }\n",
        "struct S(mut(self) unsafe i32);\n",
        "struct S { mut(super) pub i: i32 }\n",
        "impl(foo) trait T {}\n",
        "impl(crate::m) trait T {}\n",
        "unsafe impl(crate) trait T {}\n",
        "struct S { _ = .. }\n",
        "struct S { _: u8 }\n",
    };

    for (broken) |source| {
        _ = try machine.parse(source);

        try require(
            machine.tree.diagnostic_slice().len > 0,
            "\"{s}\" parsed without an error",
            .{source},
        );
    }
}

fn expect_broken_for(machine: *Machine, edition: Edition, sources: []const []const u8) !void {
    assert(sources.len > 0);
    assert(machine.raw.capacity() == raw_count_max);

    for (sources) |source| {
        const outcome = try machine.parse_for(source, edition);
        const diagnostics = machine.tree.diagnostic_slice();

        try require(outcome == .complete, "\"{s}\" failed to parse whole", .{source});
        try require(
            diagnostics.len > 0,
            "\"{s}\" ({s}) parsed without an error",
            .{ source, edition.name() },
        );
    }
}

fn expect_clean_for(machine: *Machine, edition: Edition, sources: []const []const u8) !void {
    assert(sources.len > 0);
    assert(machine.raw.capacity() == raw_count_max);

    for (sources) |source| {
        const outcome = try machine.parse_for(source, edition);
        const diagnostics = machine.tree.diagnostic_slice();

        try require(outcome == .complete, "\"{s}\" failed to parse whole", .{source});
        try require(
            diagnostics.len == 0,
            "\"{s}\" ({s}) reported {any}",
            .{ source, edition.name(), diagnostics },
        );
    }
}

test "edition gating covers 2015 through 2024 keywords prefixes and trait params" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_clean_for(machine, .r2015, &.{
        "fn f() { let async = 1; let await = 2; let dyn = 3; let try = 4; let gen = 5; }\n",
        "extern crate async;\n",
        "type A0 = dyn;\n",
        "type A1 = dyn Copy;\n",
        "trait T { fn f(u8); fn g(&u8, mut x: u8); }\n",
        "fn f() { m!(f\"x\"); m!(#\"x\"#); m!(## a); }\n",
    });

    try expect_broken_for(machine, .r2015, &.{
        "fn f() { async move {}; }\n",
        "trait Foo { fn foo([a, b]: [i32; 2]) {} }\n",
    });

    try expect_clean_for(machine, .r2018, &.{
        "fn f() { let gen = 1; }\n",
        "fn f() { m!(f\"x\"); m!(#\"x\"#); }\n",
    });
    try expect_broken_for(machine, .r2018, &.{
        "fn f() { let try = 1; }\n",
        "trait T { fn f(u8); }\n",
    });

    try expect_clean_for(machine, .r2021, &.{
        "fn f() { let gen = 1; let s = c\"a\"; m!(#\"x\"#); m!(## a); }\n",
        "fn f<'r#a>(x: &'r#a u8) -> &'r#a u8 { x }\n",
    });
    try expect_broken_for(machine, .r2021, &.{
        "fn f() { m!(f\"x\"); }\n",
        "fn f() { m!(k#foo); }\n",
    });

    try expect_broken_for(machine, .r2024, &.{
        "fn f() { let gen = 1; }\n",
        "fn f() { m!(#\"x\"#); }\n",
        "fn f() { m!(## a); }\n",
        "trait T { fn f(u8); }\n",
    });
}

test "raw lifetimes raw identifiers reserved prefixes stray chars and reserved keywords" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_clean_for(machine, .r2024, &.{
        "fn f<'r#a, 'r#fn>(x: &'r#a u8) -> &'r#a u8 { x }\n",
        "fn f() { 'r#loop: loop { break 'r#loop; } }\n",
        "fn f() { let r#fn = 1; let r#async = 2; let r#gen = 3; let r#abstract = 4; }\n",
        "fn f() { m!(r#foo#bar); m!(r#foo\"bar\"); m!(cr\"a\"); }\n",
    });

    try expect_broken_for(machine, .r2024, &.{
        "fn f<'r#_>() {}\n",
        "fn f<'r#self>() {}\n",
        "fn f<'r#Self>() {}\n",
        "fn f<'r#crate>() {}\n",
        "fn f<'r#super>() {}\n",
        "fn f() { let s = rb\"x\"; }\n",
        "fn f() { let s = c'x'; }\n",
        "fn f() { let s = br'x'; }\n",
        "fn f() { m!(f\"x\"); }\n",
        "fn f() { m!(k#foo); }\n",
        "fn f() { m!('foo#bar); }\n",
        "#[derive(PartialEq, Eq# Hash)]\nstruct S;\n",
        "fn f() { let r#_ = 1; }\n",
        "fn f() { let r#self = 1; }\n",
        "fn f() { let r#crate = 1; }\n",
        "fn f() { let r#super = 1; }\n",
        "fn f() { let r#Self = 1; }\n",
        "fn f() { let x = r#'a; }\n",
        "fn f() { let ' = 1; }\n",
        "fn f() { let \u{2192} = 1; }\n",
        "fn f<'>() {}\n",
        "fn f() { m!(\\); }\n",
        "fn f() { m!(`); }\n",
        "fn f() { println!(\u{201c}hello\u{201d}); }\n",
        "fn f() { mk_leaf('!); }\n",
        "fn f() { let abstract = 1; }\n",
        "fn f() { let become = 1; }\n",
        "fn f() { let box = 1; }\n",
        "fn f() { let do = 1; }\n",
        "fn f() { let final = 1; }\n",
        "fn f() { let macro = 1; }\n",
        "fn f() { let override = 1; }\n",
        "fn f() { let priv = 1; }\n",
        "fn f() { let typeof = 1; }\n",
        "fn f() { let unsized = 1; }\n",
        "fn f() { let virtual = 1; }\n",
        "fn f() { let try = 1; }\n",
        "fn f() { let gen = 1; }\n",
    });
}

test "literal validation catches invalid numbers suffixes escapes and bare carriage returns" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_clean_for(machine, .r2024, &.{
        "fn f() { let _ = 1u7; let _ = 0x1e1; let _ = 1.5e-3f32; let _ = t.0; }\n",
        "extern \"C\" fn f() {}\n",
        "// a\rb\n/* a\rb */\nfn f() { let _ = \"a\r\nb\"; let _ = \"\\\n  a\"; }\n",
    });

    try expect_broken_for(machine, .r2024, &.{
        "fn f() { let n = 0b102; }\n",
        "fn f() { let n = 0o78; }\n",
        "fn f() { let n = 0x; }\n",
        "fn f() { let n = 0b_; }\n",
        "fn f() { let n = 1e; }\n",
        "fn f() { let n = 1e+; }\n",
        "fn f() { let n = 0b1.0; }\n",
        "fn f() { let n = 0x1.5; }\n",
        "fn f() { let n = 0o7e1; }\n",
        "fn f() { let s = \"x\"_; }\n",
        "fn f() { let n = t.0u8; }\n",
        "extern \"C\"suffix fn f() {}\n",
        "fn f() { let s = \"\\q\"; }\n",
        "fn f() { let s = \"\\x80\"; }\n",
        "fn f() { let c = '\\x'; }\n",
        "fn f() { let s = \"\\u{110000}\"; }\n",
        "fn f() { let s = \"\\u{41\"; }\n",
        "fn f() { let s = b\"\\u{41}\"; }\n",
        "fn f() { let s = b\"\u{00e9}\"; }\n",
        "fn f() { let s = c\"a\\0b\"; }\n",
        "fn f() { let c = '\\n\\n'; }\n",
        "fn f() { let c = '\t'; }\n",
        "fn f() { let s = \"a\rb\"; }\n",
        "/// a\rb\nfn f() {}\n",
    });
}

test "unterminated literals comments and unclosed or mismatched delimiters report at opener" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const SingleCase = struct {
        kind: Kind.Diagnostic.Kind,
        message: []const u8,
        offset: u32,
        source: []const u8,
    };

    const singles = [_]SingleCase{
        .{
            .kind = .unterminated_literal,
            .message = "Unterminated literal",
            .offset = 21,
            .source = "fn f() {\n    let s = \"abc;\n}\n",
        },
        .{
            .kind = .unterminated_literal,
            .message = "Unterminated literal",
            .offset = 21,
            .source = "fn f() {\n    let s = r#\"abc\n",
        },
        .{
            .kind = .unterminated_literal,
            .message = "Unterminated literal",
            .offset = 13,
            .source = "fn f() { let ' = 1; }\n",
        },
        .{
            .kind = .unterminated_comment,
            .message = "Unterminated block comment",
            .offset = 0,
            .source = "/* x\nfn f() {}\n",
        },
        .{
            .kind = .unclosed_delimiter,
            .message = "Unclosed delimiter",
            .offset = 7,
            .source = "fn f() {\n    let x = 1;\n",
        },
        .{
            .kind = .invalid_character,
            .message = "Invalid character",
            .offset = 13,
            .source = "fn f() { let \u{2192} = 1; }\n",
        },
        .{
            .kind = .invalid_character,
            .message = "Invalid character",
            .offset = 12,
            .source = "fn f() { m!(\\); }\n",
        },
        .{
            .kind = .unknown_prefix,
            .message = "Unknown prefix",
            .offset = 17,
            .source = "fn f() { let s = rb\"x\"; }\n",
        },
    };

    for (singles) |case| {
        _ = try machine.parse(case.source);

        const diagnostics = machine.tree.diagnostic_slice();

        try std.testing.expect(diagnostics.len > 0);
        try std.testing.expectEqual(case.offset, diagnostics[0].span.offset);
        try std.testing.expectEqual(case.kind, diagnostics[0].kind);
        try std.testing.expectEqualStrings(case.message, diagnostics[0].kind.message());
    }

    const PairCase = struct { closer: u32, opener: u32, source: []const u8 };

    const pairs = [_]PairCase{
        .{ .closer = 18, .opener = 14, .source = "fn f() {\n    g(1;\n}\n" },
        .{ .closer = 19, .opener = 15, .source = "fn f() {\n    m!(a;\n}\n\nfn g() {}\n" },
        .{ .closer = 14, .opener = 8, .source = "#[derive(Debug]\nstruct S;\n\nfn g() {}\n" },
    };

    for (pairs) |case| {
        _ = try machine.parse(case.source);

        const diagnostics = machine.tree.diagnostic_slice();

        try std.testing.expect(diagnostics.len >= 2);
        try std.testing.expectEqual(case.opener, diagnostics[0].span.offset);
        try std.testing.expectEqual(Kind.Diagnostic.Kind.unclosed_delimiter, diagnostics[0].kind);
        try std.testing.expectEqual(case.closer, diagnostics[1].span.offset);
        try std.testing.expectEqual(Kind.Diagnostic.Kind.unmatched_bracket, diagnostics[1].kind);
    }
}

test "const items in blocks final fn qualified range patterns and token-split bounds parse clean" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_clean_for(machine, .r2024, &.{
        "fn f() { const impl T for S {} const trait U {} const unsafe impl T for S {} }\n",
        "fn f() { const unsafe trait U {} const auto trait V {} }\n",
        "trait T { final fn f() {} }\nimpl S { final fn g() {} }\n",
        "fn f(x: u8) { match x { 0..=<S as T>::C => {} ..=<S>::C => {} _ => {} } }\n",
        "struct TokenSplit<T: Clone += ()>(T);\ntrait T { type A: Clone += (); }\n",
        "type Foo<T>= u8;\ntrait Bar<T>= Clone;\n",
        "extern crate self as foo;\nfn f() -> impl Sized + use<Self> { 0 }\n",
    });

    try expect_broken_for(machine, .r2024, &.{
        "struct S<T: += ()>;\n",
        "struct S<T += ()>;\n",
        "struct S<T;\n",
        "type F = for<'a fn();\n",
        "fn f() -> impl Sized + use<T { 0 }\n",
    });
}

test "member names unary-missing-lhs chained comparisons plain names and attributes are enforced" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_clean_for(machine, .r2024, &.{
        "fn f() { let _ = x.self; let _ = x.Self; let _ = x.self(); let _ = x.await; }\n",
        "fn f() { let _ = (a < b) == c; let _ = a < b && b < c; }\n",
        "#[unsafe(no_mangle)]\n#[cfg(all())]\n#[doc = \"x\"]\nfn f() { #![allow(unused)] }\n",
    });

    try expect_broken_for(machine, .r2024, &.{
        "fn f() { x.mut(); }\n",
        "fn f() { let _ = x._; }\n",
        "fn f() { x.await(); }\n",
        "fn f() { x.use(); }\n",
        "fn f() { let _ = / 1; }\n",
        "fn f() { let _ = = 1; }\n",
        "fn f() { let _ = +1; }\n",
        "fn f() { let _ = ++i; }\n",
        "fn f() { let _ = => > x; }\n",
        "fn f() { let _ = a < b < c; }\n",
        "fn f() { let _ = a == b == c; }\n",
        "fn () {}\n",
        "fn f() { let mut = 0; }\n",
        "mod crate;\n",
        "struct Self;\n",
        "use _::a;\n",
        "use a as fn;\n",
        "struct S { fn: u8 }\n",
        "fn f(s: S) { let S { fn: x } = s; }\n",
        "#\nfn f() {}\n",
        "#[123]\nfn f() {}\n",
        "#[a b]\nfn f() {}\n",
        "#[a = 1 2]\nfn f() {}\n",
        "#[::]\nfn f() {}\n",
    });
}

test "semicolons types match commas macros labels lifetimes and let chains are enforced" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_clean_for(machine, .r2024, &.{
        "macro_rules! foo { () => {} }\nmacro_rules! {}\nmacro_rules! ();\n",
        "fn f() { m! {}; 'a: loop { break 'a; } 'b: { 1 }; }\n",
        "fn f<'a>(x: &'a u8, y: &'static u8, z: &'_ u8) {}\n",
        "fn f() { match x { 1 => 'a: loop {} 2 => try {} 3 => #[allow(unused)] {} _ => 0 } }\n",
        "fn f() { if let Some(x) = a && let Some(y) = b && x == y {} }\n",
        "fn f() { if let true = a == b {} }\n",
        "fn f() { match x { _ if let Some(y) = z && y > 0 => {} _ => {} } }\n",
        "fn f() { let Some(x) = (a && b) else { return; }; }\n",
    });

    try expect_broken_for(machine, .r2024, &.{
        "use a::b\nfn f() {}\n",
        "struct S\nfn f() {}\n",
        "struct S(u8)\nfn f() {}\n",
        "type T = u8\nfn f() {}\n",
        "trait T = Copy\nfn f() {}\n",
        "m!()\nfn f() {}\n",
        "m! {};\n",
        "struct S { a: , }\n",
        "fn f() -> {}\n",
        "type F = async fn();\n",
        "fn f() { match x { 1 => 2 3 => 4 } }\n",
        "fn f() { match x { 1 => { a }.foo() 2 => 3 } }\n",
        "fn f() { match x { 1 => foo! {} 2 => 3 } }\n",
        "fn f() { match x { 1 => S { a: 1 } 2 => 3 } }\n",
        "foo! bar {}\n",
        "std::macro_rules! foo {}\n",
        "fn f() { foo! ; }\n",
        "fn f() { x y!(); }\n",
        "fn f() { 'a loop {} }\n",
        "fn f() { 'a: 1; }\n",
        "fn f() { let x = &'a [1, 2]; }\n",
        "fn f() { 'a: if true {} }\n",
        "fn f<'fn>() {}\n",
        "fn f() { 'loop: loop {} }\n",
        "fn f() { '_: loop {} }\n",
        "fn f() { let x = (let y = 1); }\n",
        "fn f() { if (let Some(x) = y) {} }\n",
        "fn f() { if let Some(x) = a || b {} }\n",
        "fn f() { if let Some(x) = a..b {} }\n",
        "fn f() { let Some(x) = a && b else { return; }; }\n",
        "fn f() { let Some(x) = a || b else { return; }; }\n",
        "fn f() { if let Some(x) {} }\n",
        "fn f() { while let Some(x) {} }\n",
    });
}

test "member item restrictions left-arrow fn qualifiers struct rest and for binders" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_clean_for(machine, .r2024, &.{
        "fn f(a: i32, b: i32) -> bool { a < -b }\n",
        "fn f() { g::<-1>(); }\ntype T = S<-1>;\n",
        "const async gen unsafe extern \"C\" fn f() {}\n",
        "fn f() { let S { a, .. } = s; let S { .. } = s; }\n",
        "impl for<'a> fn(&'a u8) {}\nimpl Copy for for<'a> fn(&'a u8) {}\n",
        "fn f<'a>() where 'a: {}\nfn f<T>() where T: {}\n",
        "fn f<T: Iterator>() where <T as Iterator>::Item: Copy, <Vec<T>>::Item: Copy {}\n",
    });

    try expect_broken_for(machine, .r2024, &.{
        "struct S; impl S { static X: u8 = 1; }\n",
        "trait T { static X: u8; }\n",
        "extern \"C\" { const X: u8; }\n",
        "default extern crate std;\n",
        "fn f(a: i32, b: i32) -> bool { a<-b }\n",
        "fn f(a: i32, b: i32) -> bool { a <-b }\n",
        "fn f() { let _ = (a <- b); }\n",
        "async async fn f() {}\n",
        "const const fn f() {}\n",
        "unsafe unsafe fn f() {}\n",
        "pub extern extern \"C\" fn f() {}\n",
        "gen async fn f() {}\n",
        "unsafe extern \"C\" { safe unsafe fn f(); }\n",
        "unsafe extern \"C\" { unsafe safe fn f(); }\n",
        "fn f() { let S { .., } = s; }\n",
        "fn f() { let S { a, .., } = s; }\n",
        "fn f() { let S { .., a } = s; }\n",
        "fn f() { let S { #[cfg(any())] .. } = s; }\n",
        "impl for S {}\n",
        "impl<T> for S {}\n",
        "impl X for for Y {}\n",
        "type T = for X;\n",
        "fn f<'a>() where 'a {}\n",
        "type A<'a> where 'a = u8;\n",
        "fn f<T: Iterator>() where <T>::Item: Copy {}\n",
        "fn f<T>() where <Self>::Item: Copy {}\n",
        "fn f<T>() where <'a> T: 'a {}\n",
    });
}

test "trait bounds associated lifetimes ranges arrays subscripts casts and method paths" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_clean_for(machine, .r2024, &.{
        "fn f<T: (Copy) + (?Sized) + (for<'a> Fn(&'a u8)) + Send>() {}\n",
        "type A = Box<(Auto) + Auto>;\nfn f() { bar::<Item = 'a + Copy>(); }\n",
        "fn f() { let _ = (a..).start; let _ = (a..b)..c; let _ = a..b + 1; }\n",
        "fn f() { let _ = || 1.. + 1; let _ = || 1..?; return 1.. + 1; }\n",
        "fn f() { let _ = [1; 2]; let _ = [1, 2,]; let _ = a[(1, 2)]; }\n",
        "fn f() { let _ = a as u8 + 1; let _ = a as u8 as u16; let _ = (a as u8).f(); }\n",
        "fn f() { let _ = a as *const [u8]; let _ = x.f::<u8>(); }\n",
    });

    try expect_broken_for(machine, .r2024, &.{
        "fn f<T: ?>() {}\n",
        "fn f<T: const>() {}\n",
        "fn f<T: async>() {}\n",
        "fn f<T: for<'a>>() {}\n",
        "fn f<T: ?Sized + ?>() {}\n",
        "fn f(x: Box<dyn Send + ('static)>) {}\n",
        "type X<'a> = (?'a) +;\n",
        "type A = Box<(dyn Auto) + Auto>;\n",
        "type A = Box<((Auto)) + Auto>;\n",
        "type A = Box<(Auto + Auto) + Auto>;\n",
        "type A = Box<(Auto +) + Auto>;\n",
        "fn f() { bar::<Item = 'a>(); }\n",
        "fn f() { let x = a.. as u8; }\n",
        "fn f() { let x = a.. == b; }\n",
        "fn f() { let x = a.. + 1; }\n",
        "fn f() { let x = a..?; }\n",
        "fn f() { let x = 0.. .4; }\n",
        "fn f() { let x = &buf[0.. .4]; }\n",
        "fn f() { let x = a..b..c; }\n",
        "fn f() { let x = ..a..b; }\n",
        "fn f() { let x = .. == b; }\n",
        "fn f() { let x = [1, 2; 3]; }\n",
        "fn f() { let x = [1; 2; 3]; }\n",
        "fn f() { let x = [1; 2, 3]; }\n",
        "fn f() { let x = a[1, 2]; }\n",
        "fn f() { let x = a[1,]; }\n",
        "fn f() { let x = a as u8.f(); }\n",
        "fn f() { let x = a as u8[0]; }\n",
        "fn f() { let x = a as u8?; }\n",
        "fn f() { let x = a as u8.0; }\n",
        "fn f() { let x = a as fn() (); }\n",
        "fn f() { x.f::g(); }\n",
        "fn f() { x.f::u8>(); }\n",
        "fn f() { x.f::<u8>; }\n",
    });
}

test "continue for-in closures root-paths fields self removed-patterns pub-macro and ranges" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_clean_for(machine, .r2024, &.{
        "fn f() { loop { continue; continue 'a; break x; break 'a x; } }\n",
        "fn f() { for x in 0..10 {} let _ = move |x| x; let _ = move || 1; }\n",
        "fn f() { let _ = S { 0: 1, a: 2, b, ..base }; }\n",
        "struct S; impl S { fn f(self: Box<Self>) {} fn g(mut self: Box<Self>) {} }\n",
        "pub macro m() {}\nfn f(x: u8) { match x { 1.. => {} 1..=5 => {} _ => {} } }\n",
    });

    try expect_broken_for(machine, .r2024, &.{
        "fn f() { loop { continue x; } }\n",
        "fn f() { loop { continue continue; } }\n",
        "fn f() { for x 0..10 {} }\n",
        "fn f() { let c = move x| x; }\n",
        "fn f() { ::; }\n",
        "::!(x);\n",
        "fn f() { let x = ::; }\n",
        "impl :: for X {}\n",
        "fn f() { let s = S { ?: 1 }; }\n",
        "fn f() { let s = S { @: 1 }; }\n",
        "fn f() { let s = S { fn: 1 }; }\n",
        "fn f() { let s = S { 0u8: 1 }; }\n",
        "struct S; impl S { fn f(x: i32, &self) {} }\n",
        "struct S; impl S { fn f(&self: Self) {} }\n",
        "struct S; impl S { fn f(&mut self: Self) {} }\n",
        "fn f() { let box x = b; }\n",
        "fn f() { let const { 1 } = 1; }\n",
        "fn f(x: u8) { match x { 0..=const { 5 } => {} _ => {} } }\n",
        "pub m!();\n",
        "struct S; impl S { pub m!(); }\n",
        "trait T { pub m!(); }\n",
        "pub macro_rules! m { () => {} }\n",
        "fn f() { pub m!(); }\n",
        "fn f(x: u8) { match x { 1..= => {} _ => {} } }\n",
        "fn f() { if let 1..==3 = 1 {} }\n",
    });
}

test "missing commas in enum struct tuple and param lists report at the offending token" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const enum_source = "fn main() {\n    enum E { A B }\n    let x = 1;\n}\n";

    _ = try machine.parse(enum_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    try std.testing.expectEqual(@as(u32, 27), machine.tree.diagnostic_slice()[0].span.offset);

    const struct_source = "struct Baz { inner: dyn fn () }\n";

    _ = try machine.parse(struct_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    try std.testing.expectEqual(@as(u32, 24), machine.tree.diagnostic_slice()[0].span.offset);

    const tuple_source = "struct S(u8 where u8: X);\n";

    _ = try machine.parse(tuple_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    try std.testing.expectEqual(@as(u32, 12), machine.tree.diagnostic_slice()[0].span.offset);

    const parameter_source = "fn f(a: u8 -> u8) {}\n";

    _ = try machine.parse(parameter_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    try std.testing.expectEqual(@as(u32, 11), machine.tree.diagnostic_slice()[0].span.offset);

    const arrow_source = "fn f(a: i32, b: i32) -> bool { a<-b }\n";

    _ = try machine.parse(arrow_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    try std.testing.expectEqual(@as(u32, 32), machine.tree.diagnostic_slice()[0].span.offset);
}

test "nightly expressions items types bounds and patterns parse cleanly" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_clean_for(machine, .r2024, &.{
        "fn f() { let x = builtin # offset_of(S, a); }\n",
        "fn f() { let x = builtin # type_ascribe(a, u8) + 1; }\n",
        "fn f() { builtin # asm(\"\", fn = const 0); }\n",
        "fn f() { let r = &pin mut x; let c = &pin const x; let d = &&pin mut x; }\n",
        "fn f() { let y = x.match { _ => 1 }; }\n",
        "fn f() { let y = x.match { #![allow(unused)] _ => y }.match { _ => 1 }.foo(); }\n",
        "fn f() { x.match { _ => () } let a = 1; }\n",
        "fn f() { match z { _ => x.match { _ => () } _ => () } }\n",
        "fn f() { let c = use || x; let d = use |a| a; }\n",
        "fn f() { let _ = static use || {}; let _ = async use || {}; }\n",
        "fn f() { let _ = const use || {}; let _ = static async use || {}; }\n",
        "fn f() { let _ = for<'a> use || {}; let _ = async use {}; let _ = gen use {}; }\n",
        "struct S<const N: u8 = #[attr] 11>;\n",
        "struct S<const N: u8 = #[a] #[b] { 11 }>;\n",
        "const { assert!(true); }\n",
        "pub const { assert!(true); }\n",
        "fn f<T>() where #[cfg(all())] T: Copy {}\n",
        "fn f<'a>() where #[cfg(all())] 'a: 'static {}\n",
        "reuse a::b;\npub reuse a::b as c;\nreuse a::*;\nreuse a::{b, c as d};\n",
        "reuse <S as Tr<u8>>::foo::<i32> as bar { self.0 }\n",
        "impl Tr for S { reuse to_reuse::foo; default reuse a::b { self.0 } }\n",
        "trait Tr { reuse to_reuse::foo; }\n",
        "fn f() { reuse a::b; let reuse = 1; reuse; reuse(1); }\n",
        "fn f(x: &pin mut u8, y: &pin const u8) {}\n",
        "fn f<'a>(x: &'a pin mut u8, y: &'a pin const u8) {}\n",
        "impl S { fn f(&pin mut self) {} fn g<'a>(&'a pin const self) {} }\n",
        "fn f(x: &pin mut u8) { let &pin mut y = x; let &pin const z = x; }\n",
        "type T = unsafe<'a> &'a u8;\ntype U = unsafe<> u8;\n",
        "trait Tr: !SuperA {}\nfn f<T: !Send + (!Sync)>() {}\n",
        "fn f(x: Result<u8, !>) { match x { Ok(y) => {} Err(!) } }\n",
        "fn f(x: Result<u8, !>) { match x { Err(!), Ok(y) => {} } }\n",
        "fn f(x: !) { match x { ! if true, } }\n",
        "fn f() { let mut ref x = 1; let mut ref mut y = 2; }\n",
        "fn f(s: S) { let S { mut ref x } = s; }\n",
    });

    try expect_broken_for(machine, .r2024, &.{
        "fn f() { let r = &pin x; }\n",
        "fn f() { let y = x.match; }\n",
        "fn f() { let _ = use move || {}; }\n",
        "fn f() { let _ = use async || {}; }\n",
        "struct S<const N: u8 = #[attr]>;\n",
        "impl S { const { assert!(true); } }\n",
        "trait T { const { assert!(true); } }\n",
        "const { assert!(true); };\n",
        "fn f<T>() where #[cfg(all())] {}\n",
        "fn f<T: !for<'a> Tr<'a>>() {}\n",
        "fn f<T: for<'a> !Tr<'a>>() {}\n",
        "fn f() { let mut mut x = 1; }\n",
        "fn f() { let ref ref x = 1; }\n",
        "fn f(x: Result<u8, !>) { match x { Err(!) Ok(y) => {} } }\n",
        "fn f(x: u8) { match x { 1, _ => {} } }\n",
    });

    const where_missing = "fn f<T>() where #[cfg(all())] {}\n";

    _ = try machine.parse(where_missing);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    try std.testing.expectEqual(@as(u32, 16), machine.tree.diagnostic_slice()[0].span.offset);
}

test "struct base comma inherent impl modifiers and default item restrictions" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_clean_for(machine, .r2024, &.{
        "fn f() { let s = S { a: 1, ..x }; let t = S { a: 1, .. }; let u = S { .. }; }\n",
        "struct S; unsafe impl Send for S {} default impl Send for S {} impl !Send for S {}\n",
        "struct S; const impl S {} impl const S {} impl ! {}\n",
        "impl S { default fn f() {} default extern \"C\" fn g() {} default const X: u8 = 1; }\n",
        "impl S { default type T = u8; }\ndefault const unsafe impl Tr for S {}\n",
    });

    try expect_broken_for(machine, .r2024, &.{
        "fn f() { let s = S { ..x, }; }\n",
        "fn f() { let s = S { ..x, a: 1 }; }\n",
        "fn f() { let s = S { a: 1, ..x, }; }\n",
        "fn f() { let s = S { .., }; }\n",
        "struct S; unsafe impl S {}\n",
        "struct S; default impl S {}\n",
        "struct S; default unsafe impl S {}\n",
        "struct S; impl !S {}\n",
        "impl !() {}\n",
        "default extern crate foo;\n",
        "default extern \"C\" {}\n",
        "default unsafe extern \"C\" {}\n",
        "default unsafe trait T {}\n",
        "default const trait T {}\n",
        "default auto trait T {}\n",
        "default const unsafe trait T {}\n",
        "default const { 1 }\n",
        "unsafe extern \"C\" { default safe static X: u8; }\n",
    });

    const comma_source = "fn f() { let s = S { ..x, a: 1 }; }\n";

    _ = try machine.parse(comma_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    try std.testing.expectEqual(@as(u32, 21), machine.tree.diagnostic_slice()[0].span.offset);

    const default_source = "default unsafe extern \"C\" {}\n";

    _ = try machine.parse(default_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    try std.testing.expectEqual(@as(u32, 0), machine.tree.diagnostic_slice()[0].span.offset);
}

test "closure binders statement starters range ends and unclosed expression groups" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_clean_for(machine, .r2024, &.{
        "fn f() { let _ = for<T> |x: T| x; let _ = for<T: Copy> |x: T| x; }\n",
        "fn f() { let _ = for<const N: usize> || {}; let _ = for<#[a] 'a> || {}; }\n",
        "fn f() { for <Foo as T>::Bar in x {} for <Foo<u8>>::Bar in x {} }\n",
        "fn f() { use || {}; use |x| x; static use || {}; static move || {}; }\n",
        "fn f() { let _ = static async || {}; use foo::bar; }\n",
        "fn f() { x..if c { a } else { b }.foo(); x..if c { a } else { b }?; }\n",
        "fn f() { x..{ a }.foo() + 1; let r = x..{ a }[n]; y = x..{ a }[n]; (x..{ a }[n]); }\n",
    });

    try expect_broken_for(machine, .r2024, &.{
        "fn f() { for <Foo>::Bar in x {} }\n",
        "fn f() { for <Self>::Bar in x {} }\n",
        "fn f() { static async || {}; }\n",
        "fn f() { static async move || {}; }\n",
        "fn f() { use move || {}; }\n",
        "fn f() { use async || {}; }\n",
        "fn f() { x..if c { a } else { b }[n]; }\n",
        "fn f() { ..if c { a } else { b }[n]; }\n",
        "fn f() { x..{ a }[n]; }\n",
        "fn f() { x..match y { _ => a }(1); }\n",
        "fn f() { x..=if c { a } else { b } - 1; }\n",
        "fn f() { x..loop {} as u8; }\n",
        "fn f() { match z { _ => x..{ a }[n] } }\n",
        "fn f() {\n    let x = (1 ; 2);\n}\n",
        "fn f() -> u32 {\n    g(1, 2}\n)\n",
        "fn f() { let x = (1, 2}; }\n",
        "fn f() { let x = [1, 2}; }\n",
        "fn f() { let x = S { ..g( }; }\n",
    });

    const binder_source = "fn f() { for <Foo>::Bar in x {} }\n";

    _ = try machine.parse(binder_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    try std.testing.expectEqual(@as(u32, 18), machine.tree.diagnostic_slice()[0].span.offset);

    const static_async_source = "fn f() { static async || {}; }\n";

    _ = try machine.parse(static_async_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    try std.testing.expectEqual(@as(u32, 16), machine.tree.diagnostic_slice()[0].span.offset);

    const range_source = "fn f() { x..{ a }[n]; }\n";

    _ = try machine.parse(range_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    try std.testing.expectEqual(@as(u32, 17), machine.tree.diagnostic_slice()[0].span.offset);

    const semi_source = "fn f() {\n    let x = (1 ; 2);\n}\n";

    _ = try machine.parse(semi_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);
    try std.testing.expectEqual(@as(u32, 24), machine.tree.diagnostic_slice()[0].span.offset);
}

const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const BraceFormatterError = @import("formatters.zig").BraceFormatterError;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const EventsType = @import("../syntax.zig").tree.EventsType;
const Formatter = @import("odin.zig").Formatter;
const Input = @import("odin.zig").Input;
const Kind = @import("../syntax.zig").odin.Kind;
const Options = @import("print.zig").Options;
const Parser = @import("../syntax.zig").odin.parse.Parser;
const Span = @import("../stdx.zig").bounded.Span;
const Structure = @import("../syntax.zig").tree.Structure;
const Token = @import("../syntax.zig").Token;
const Tokens = @import("../syntax.zig").Tokens;
const TreeType = @import("../syntax.zig").tree.TreeType;
const corpus = @import("../testing/corpus.zig");
const environment = @import("../testing/environment.zig");
const floor = @import("../testing/floor.zig");
const lex = @import("../syntax.zig").lex.lex;
const oracle = @import("../testing/oracle.zig");
const raw_of = @import("../syntax.zig").raw.raw_of;
const stripe = @import("../testing/stripe.zig");
const walk = @import("walk.zig");
const Events = EventsType(Kind);
const HeldError = BraceFormatterError || error{Truncated};
const Tree = TreeType(Kind);

const Held = struct {
    events: *Events,
    formatter: Formatter,
    parser: *Parser,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    fn init(held: *Held, gpa: std.mem.Allocator) !void {
        return held.init_sized(gpa, out_bytes_max);
    }

    fn init_sized(held: *Held, gpa: std.mem.Allocator, scratch_bytes_max: u32) !void {
        assert(scratch_bytes_max > 0);

        held.events = try gpa.create(Events);
        errdefer gpa.destroy(held.events);

        try held.events.init(gpa, event_count_max);
        errdefer held.events.deinit(gpa);

        held.formatter = try .init(gpa, .{
            .element_count_max = element_count_max,
            .scratch_bytes_max = scratch_bytes_max,
        });

        errdefer held.formatter.deinit(gpa);

        held.parser = try gpa.create(Parser);
        errdefer gpa.destroy(held.parser);

        held.raw = try .init(gpa, token_count_max);
        errdefer held.raw.deinit(gpa);

        held.tokens = try .init(gpa, token_count_max);
        errdefer held.tokens.deinit(gpa);

        held.tree = try .init(gpa, .{
            .diagnostic_count_max = diagnostic_count_max,
            .node_count_max = node_count_max,
        });

        assert(held.raw.capacity() == held.tokens.items.capacity());
        assert(held.tree.count() == 0);
    }

    fn deinit(held: *Held, gpa: std.mem.Allocator) void {
        assert(held.raw.capacity() == token_count_max);
        assert(held.tokens.items.capacity() == token_count_max);

        held.tree.deinit(gpa);
        held.tokens.deinit(gpa);
        held.raw.deinit(gpa);
        gpa.destroy(held.parser);
        held.formatter.deinit(gpa);
        held.events.deinit(gpa);
        gpa.destroy(held.events);
        held.* = undefined;
    }

    fn format(held: *Held, source: []const u8, out: *Buffer) HeldError!void {
        assert(source.len <= std.math.maxInt(u32));
        assert(options.tabs);

        return held.format_with(source, options, out);
    }

    fn format_with(
        held: *Held,
        source: []const u8,
        custom: Options,
        out: *Buffer,
    ) HeldError!void {
        assert(source.len <= std.math.maxInt(u32));
        assert(custom.line_width > 0);

        held.lexed_of(source);

        try raw_of(Kind, held.tokens.slice(), &held.raw);

        const outcome = held.parsed(source);
        var input = held.input_of(source, outcome);

        input.options = custom;

        assert(input.tokens.len == input.raw.len);

        return held.formatter.format(&input, out);
    }

    fn range(
        held: *Held,
        source: []const u8,
        lines: walk.LineRange,
        out: *Buffer,
    ) HeldError!Span {
        assert(lines.first <= lines.last);
        assert(source.len <= std.math.maxInt(u32));

        held.lexed_of(source);

        try raw_of(Kind, held.tokens.slice(), &held.raw);

        const outcome = held.parsed(source);
        const input = held.input_of(source, outcome);

        assert(input.tokens.len == input.raw.len);

        return held.formatter.range(&input, lines, out);
    }

    fn input_of(held: *const Held, source: []const u8, outcome: Structure) Input {
        assert(held.raw.count() == held.tokens.count());
        assert(source.len <= std.math.maxInt(u32));
        if (outcome == .complete) assert(held.tree.count() > 0);

        return .{
            .options = options,
            .outcome = outcome,
            .raw = held.raw.const_slice(),
            .source = source,
            .tokens = held.tokens.slice(),
            .tree = &held.tree,
        };
    }

    fn parsed(held: *Held, source: []const u8) Structure {
        const tokens = held.tokens.slice();
        const raw = held.raw.const_slice();

        assert(tokens.len == raw.len);
        assert(source.len <= std.math.maxInt(u32));

        return held.parser.build(source, tokens, raw, held.events, &held.tree);
    }

    fn lexed_of(held: *Held, source: []const u8) void {
        assert(source.len <= std.math.maxInt(u32));

        held.tokens.clear();

        lex(.of(.odin), source, &held.tokens) catch |err| switch (err) {
            error.Truncated => assert(held.tokens.items.full()),
        };

        assert(held.tokens.count() <= token_count_max);
    }

    fn classified(held: *Held, source: []const u8) void {
        assert(source.len <= std.math.maxInt(u32));

        held.lexed_of(source);

        raw_of(Kind, held.tokens.slice(), &held.raw) catch unreachable;

        assert(held.raw.count() == held.tokens.count());
        assert(held.raw.count() <= token_count_max);
    }

    fn words(held: *Held, arena: std.mem.Allocator, source: []const u8) ![]const []const u8 {
        assert(source.len <= std.math.maxInt(u32));

        held.lexed_of(source);

        const lexed = held.tokens.slice();
        var listed: std.ArrayList([]const u8) = try .initCapacity(arena, lexed.len);

        for (lexed) |token| {
            const structural = token.kind == .block_end or token.kind == .block_start or
                token.kind == .newline;

            if (structural) continue;
            if (token.length == 0) continue;

            listed.appendAssumeCapacity(word_of(token, source));
        }

        assert(listed.items.len <= lexed.len);
        assert(listed.capacity >= lexed.len);

        return listed.items;
    }

    fn kinds(
        held: *Held,
        gpa: std.mem.Allocator,
        source: []const u8,
        found: *std.ArrayList(Kind),
    ) !void {
        assert(source.len <= std.math.maxInt(u32));

        held.classified(source);

        const raw = held.raw.const_slice();

        found.clearRetainingCapacity();
        try found.ensureTotalCapacity(gpa, raw.len);

        for (raw) |kind| {
            if (kinds_skipped(kind)) continue;

            found.appendAssumeCapacity(kind);
        }

        assert(found.items.len <= raw.len);
        assert(raw.len == held.tokens.count());
    }

    fn comments(
        held: *Held,
        gpa: std.mem.Allocator,
        source: []const u8,
        text: *std.ArrayList(u8),
        ends: *std.ArrayList(u32),
    ) !void {
        assert(source.len <= std.math.maxInt(u32));

        held.classified(source);

        const raw = held.raw.const_slice();
        const tokens = held.tokens.slice();

        assert(raw.len == tokens.len);

        text.clearRetainingCapacity();
        ends.clearRetainingCapacity();

        for (raw, tokens) |kind, token| {
            if (kind != .comment) continue;

            try text.appendSlice(gpa, std.mem.trimEnd(u8, token.text(source), ascii_whitespace));
            try ends.append(gpa, @intCast(text.items.len));
        }

        assert(ends.items.len <= raw.len);
        assert(text.items.len <= source.len);
    }
};

const Twice = struct {
    first: Buffer,
    held: Held,
    second: Buffer,

    fn init(twice: *Twice, gpa: std.mem.Allocator) !void {
        return twice.init_sized(gpa, out_bytes_max);
    }

    fn init_sized(twice: *Twice, gpa: std.mem.Allocator, scratch_bytes_max: u32) !void {
        assert(scratch_bytes_max > 0);

        twice.first = try .init(gpa, scratch_bytes_max);
        errdefer twice.first.deinit(gpa);

        try twice.held.init_sized(gpa, scratch_bytes_max);
        errdefer twice.held.deinit(gpa);

        twice.second = try .init(gpa, scratch_bytes_max);

        assert(twice.first.empty());
        assert(twice.second.empty());
    }

    fn deinit(twice: *Twice, gpa: std.mem.Allocator) void {
        assert(twice.first.capacity() > 0);
        assert(twice.first.capacity() == twice.second.capacity());

        twice.second.deinit(gpa);
        twice.held.deinit(gpa);
        twice.first.deinit(gpa);
        twice.* = undefined;
    }

    fn expect_stable(twice: *Twice, source: []const u8) !void {
        assert(source.len > 0);
        assert(twice.first.capacity() > 0);

        const first = twice.held.format(source, &twice.first);

        try require(is_complete(first), "{s} is not formatted", .{source});

        const once = twice.first.const_slice();
        const second = twice.held.format(once, &twice.second);

        try require(is_complete(second), "{s} is not formatted twice", .{source});
        try expect_text("is not idempotent", &.{
            .actual = twice.second.const_slice(),
            .expected = once,
            .name = source,
        });
    }

    fn expect_exact(
        twice: *Twice,
        pair: *const struct { expected: []const u8, name: []const u8, source: []const u8 },
    ) !void {
        assert(pair.name.len > 0);
        assert(pair.source.len > 0);

        return twice.expect_exact_with(options, &.{
            .expected = pair.expected,
            .name = pair.name,
            .source = pair.source,
        });
    }

    fn expect_exact_with(
        twice: *Twice,
        custom: Options,
        pair: *const struct { expected: []const u8, name: []const u8, source: []const u8 },
    ) !void {
        assert(pair.name.len > 0);
        assert(pair.source.len <= std.math.maxInt(u32));
        assert(custom.line_width > 0);

        const first = twice.held.format_with(pair.source, custom, &twice.first);

        try require(is_complete(first), "{s} is not formatted", .{pair.name});

        const once = twice.first.const_slice();

        try expect_text("is not what odinfmt writes", &.{
            .actual = once,
            .expected = pair.expected,
            .name = pair.name,
        });

        const second = twice.held.format_with(once, custom, &twice.second);

        try require(is_complete(second), "{s} is not formatted twice", .{pair.name});
        try expect_text("is not idempotent", &.{
            .actual = twice.second.const_slice(),
            .expected = once,
            .name = pair.name,
        });
    }
};

const RelationsWorker = struct {
    arena: std.heap.ArenaAllocator,
    gpa: std.mem.Allocator,
    relations: Relations,
    shared: Shared,
    twice: Twice,

    pub const Item = Fixture;

    pub const Shared = struct {
        dropping: *const oracle.Residue,
        unstable: *const oracle.Residue,
    };

    pub const Tally = struct { dropping: u32 = 0, unstable: u32 = 0 };
    pub const weight = Fixture.weight;

    pub fn init(worker: *RelationsWorker, gpa: std.mem.Allocator, shared: *const Shared) !void {
        assert(shared.unstable.fixtures.items.len <= file_count_max);

        try worker.twice.init(gpa);

        worker.arena = .init(gpa);
        worker.gpa = gpa;
        worker.relations = .empty;
        worker.shared = shared.*;

        assert(worker.twice.first.empty());
    }

    pub fn deinit(worker: *RelationsWorker, gpa: std.mem.Allocator) void {
        assert(worker.twice.first.capacity() == out_bytes_max);

        worker.relations.deinit(gpa);
        worker.twice.deinit(gpa);
        worker.arena.deinit();
        worker.* = undefined;
    }

    pub fn visit(worker: *RelationsWorker, fixture: *const Fixture, tally: *Tally) !void {
        assert(fixture.name.len > 0);
        assert(tally.unstable <= file_count_max);

        const twice = &worker.twice;

        twice.held.format(fixture.source, &twice.first) catch |err| switch (err) {
            error.DepthExceeded, error.OutputExhausted, error.SourceInvalid, error.Truncated => {
                return;
            },
        };

        const once = twice.first.const_slice();

        _ = worker.arena.reset(.retain_capacity);

        const arena = worker.arena.allocator();

        const pair: WordPair = .{
            .after = try twice.held.words(arena, once),
            .before = try twice.held.words(arena, fixture.source),
        };

        var counts: WordCounts = .empty;

        try counts.ensureTotalCapacity(arena, @intCast(pair.after.len + pair.before.len + 2));

        const word = word_unbalanced(&counts, &pair);

        if (worker.shared.dropping.contains(fixture.name)) {
            try require(word != null, "{s} drops no word and needs no row", .{fixture.name});

            tally.dropping += 1;
        } else if (word) |held| {
            std.debug.print("{s} lost or gained {s}\n", .{ fixture.name, held });

            return error.TestUnexpectedResult;
        } else {}

        try worker.relations.expect_comments(worker.gpa, &twice.held, fixture, once);

        const second = twice.held.format(once, &twice.second);

        try require(is_complete(second), "{s}", .{fixture.name});

        if (worker.shared.unstable.contains(fixture.name)) {
            try require(
                !std.mem.eql(u8, once, twice.second.const_slice()),
                "{s} is a fixed point and needs no row",
                .{fixture.name},
            );

            tally.unstable += 1;

            return;
        }

        try expect_text("is not idempotent", &.{
            .actual = twice.second.const_slice(),
            .expected = once,
            .name = fixture.name,
        });
    }
};

const Relations = struct {
    comments_after: std.ArrayList(u8),
    comments_before: std.ArrayList(u8),
    ends_after: std.ArrayList(u32),
    ends_before: std.ArrayList(u32),
    kinds_after: std.ArrayList(Kind),
    kinds_before: std.ArrayList(Kind),

    const empty: Relations = .{
        .comments_after = .empty,
        .comments_before = .empty,
        .ends_after = .empty,
        .ends_before = .empty,
        .kinds_after = .empty,
        .kinds_before = .empty,
    };

    fn deinit(relations: *Relations, gpa: std.mem.Allocator) void {
        assert(relations.ends_after.items.len <= relations.ends_after.capacity);
        assert(relations.ends_before.items.len <= relations.ends_before.capacity);

        relations.comments_before.deinit(gpa);
        relations.comments_after.deinit(gpa);
        relations.kinds_before.deinit(gpa);
        relations.kinds_after.deinit(gpa);
        relations.ends_before.deinit(gpa);
        relations.ends_after.deinit(gpa);
        relations.* = undefined;
    }

    fn expect_kinds(
        relations: *Relations,
        gpa: std.mem.Allocator,
        held: *Held,
        fixture: *const Fixture,
        once: []const u8,
    ) !void {
        assert(once.len <= std.math.maxInt(u32));

        try held.kinds(gpa, fixture.source, &relations.kinds_before);
        try held.kinds(gpa, once, &relations.kinds_after);

        const before = relations.kinds_before.items;
        const after = relations.kinds_after.items;

        assert(before.len <= fixture.source.len);
        assert(after.len <= once.len);

        try require(
            kinds_kept(&.{ .after = after, .before = before }),
            "{s} lost or gained a token",
            .{fixture.name},
        );
    }

    fn expect_comments(
        relations: *Relations,
        gpa: std.mem.Allocator,
        held: *Held,
        fixture: *const Fixture,
        once: []const u8,
    ) !void {
        assert(once.len <= std.math.maxInt(u32));

        try held.comments(gpa, fixture.source, &relations.comments_before, &relations.ends_before);
        try held.comments(gpa, once, &relations.comments_after, &relations.ends_after);

        const before = relations.comments_before.items;
        const after = relations.comments_after.items;

        assert(before.len <= fixture.source.len);
        assert(after.len <= once.len);

        try expect_text("lost a comment", &.{
            .actual = after,
            .expected = before,
            .name = fixture.name,
        });
    }

    fn expect_comment_ends(relations: *const Relations, fixture: *const Fixture) !void {
        const before = relations.ends_before.items;
        const after = relations.ends_after.items;

        assert(before.len <= fixture.source.len);
        assert(std.mem.eql(u8, relations.comments_before.items, relations.comments_after.items));

        try require(std.mem.eql(u32, before, after), "{s} lost a comment", .{fixture.name});
    }
};

const FilePath = struct {
    name: []const u8,
    root: []const u8,
};

const NestedShape = struct {
    close: []const u8,
    depth: u32,
    inner: []const u8,
    open: []const u8,
    prefix: []const u8,
    suffix: []const u8,
};

const TextCheck = struct {
    actual: []const u8,
    expected: []const u8,
    name: []const u8,
};

const WordCounts = std.StringHashMapUnmanaged(i64);

const WordPair = struct {
    after: []const []const u8,
    before: []const []const u8,
};

const Fixture = corpus.File;
const LayoutCase = struct { expected: []const u8, source: []const u8 };
const ascii_whitespace = " \t\n\x0c\r";
const dump_variable = "SCYLLA_FORMAT_DUMP";
const element_count_max: u32 = 1 << 18;
const diagnostic_count_max: u32 = 1 << 12;
const event_count_max: u32 = 1 << 20;
const every_category = [_][]const u8{ "odinfmt-absent", "odinfmt-dropped-directive" };
const extension = ".odin";
const file_count_max: u32 = 1 << 20;
const fixture_count_min: u32 = 4;
const fixture_root = "tests/fixtures/odin";
const golden_root = "tests/fixtures/golden-odinfmt";
const node_count_max: u32 = 1 << 18;

const options: Options = .{
    .indent_width = Options.default.indent_width,
    .line_width = Options.default.line_width,
    .tabs = true,
};

const deep_bytes_max: u32 = 1 << 25;
const out_bytes_max: u32 = 1 << 22;
const layout_case_count_min: u32 = 540;
const layout_golden = "tests/fixtures/golden-odinfmt-layout.json";
const path_bytes_max: u32 = 4096;
const relations_name = "residue-relations-odin.json";
const residue_name = "residue-format-odin.json";
const skipped_names = [_][]const u8{ "dedent", "indent", "newline" };
const source_bytes_max: u32 = 1 << 28;
const token_count_max: u32 = 1 << 18;
const words_added = [_][]const u8{ ":", "_" };
const words_free = [_][]const u8{ "(", ")", ",", ";" };

fn build_nested(gpa: std.mem.Allocator, shape: *const NestedShape) ![]u8 {
    assert(shape.depth > 0);
    assert(shape.open.len > 0);

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);

    try out.appendSlice(gpa, shape.prefix);

    for (0..shape.depth) |_| {
        try out.appendSlice(gpa, shape.open);
    }

    try out.appendSlice(gpa, shape.inner);

    for (0..shape.depth) |_| {
        try out.appendSlice(gpa, shape.close);
    }

    try out.appendSlice(gpa, shape.suffix);

    return out.toOwnedSlice(gpa);
}

fn kinds_skipped(kind: Kind) bool {
    assert(kind.is_token());

    const name = kind.name();

    assert(name.len > 0);

    for (skipped_names) |skipped| {
        if (std.mem.eql(u8, name, skipped)) return true;
    }

    return false;
}

fn word_count(counts: *WordCounts, word: []const u8, amount: i64) void {
    assert(@abs(amount) == 1);
    assert(word.len > 0);

    const is_joined = std.mem.eql(u8, word, ":=");

    if (is_joined) {
        for ([_][]const u8{ ":", "=" }) |part| {
            const entry = counts.getOrPutAssumeCapacity(part);

            entry.value_ptr.* = amount + if (entry.found_existing) entry.value_ptr.* else 0;
        }

        return;
    }

    const entry = counts.getOrPutAssumeCapacity(word);

    entry.value_ptr.* = amount + if (entry.found_existing) entry.value_ptr.* else 0;
}

fn word_unbalanced(counts: *WordCounts, pair: *const WordPair) ?[]const u8 {
    assert(pair.after.len <= token_count_max);
    assert(pair.before.len <= token_count_max);

    for (pair.after) |word| {
        if (!is_comment(word)) word_count(counts, word, 1);
    }

    for (pair.before) |word| {
        if (!is_comment(word)) word_count(counts, word, -1);
    }

    var rows = counts.iterator();

    for (0..counts.count()) |_| {
        const row = rows.next().?;
        const word = row.key_ptr.*;

        if (row.value_ptr.* == 0) continue;
        if (is_word_in(&words_free, word)) continue;

        if (row.value_ptr.* > 0) {
            if (is_word_in(&words_added, word)) continue;
        }

        return word;
    }

    return null;
}

fn is_comment(word: []const u8) bool {
    assert(word.len > 0);

    for ([_][]const u8{ "#!", "/*", "//" }) |mark| {
        if (std.mem.startsWith(u8, word, mark)) return true;
    }

    return false;
}

fn is_word_in(words: []const []const u8, wanted: []const u8) bool {
    assert(wanted.len > 0);
    assert(words.len > 0);

    for (words) |word| {
        if (std.mem.eql(u8, word, wanted)) return true;
    }

    return false;
}

fn word_of(token: Token, source: []const u8) []const u8 {
    assert(token.length > 0);
    assert(token.end() <= source.len);

    if (token.kind == .string) return "<string>";
    return token.text(source);
}

fn lines_of(bytes: []const u8, lines: walk.LineRange) []const u8 {
    assert(lines.first <= lines.last);
    assert(bytes.len <= std.math.maxInt(u32));

    var line: u32 = 0;
    var start: usize = 0;
    var end: usize = bytes.len;

    for (bytes, 0..) |byte, offset| {
        if (byte != '\n') continue;

        line += 1;

        if (line == lines.first) start = offset + 1;

        if (line == lines.last + 1) {
            end = offset + 1;

            break;
        }
    }

    assert(start <= end);

    return bytes[start..end];
}

fn dumped(root: []const u8) !bool {
    const io = std.testing.io;

    assert(root.len > 0);

    var directory = std.Io.Dir.cwd().openDir(io, root, .{ .iterate = true }) catch |err| {
        switch (err) {
            error.FileNotFound, error.NotDir => return false,
            else => return err,
        }
    };

    defer directory.close(io);

    var iterator = directory.iterate();
    const entry = try iterator.next(io);

    if (entry) |held| assert(held.name.len > 0);

    return entry != null;
}

fn fixtures(gpa: std.mem.Allocator) !std.ArrayList(Fixture) {
    const io = std.testing.io;
    var found: std.ArrayList(Fixture) = .empty;
    errdefer fixtures_free(gpa, &found);

    var directory = try std.Io.Dir.cwd().openDir(io, fixture_root, .{ .iterate = true });
    defer directory.close(io);

    var iterator = directory.iterate();

    for (0..file_count_max) |_| {
        const entry = try iterator.next(io) orelse break;
        if (!std.mem.eql(u8, std.Io.Dir.path.extension(entry.name), extension)) continue;

        const limit: std.Io.Limit = .limited(source_bytes_max);
        const source = try directory.readFileAlloc(io, entry.name, gpa, limit);
        errdefer gpa.free(source);

        const name = try gpa.dupe(u8, entry.name);
        errdefer gpa.free(name);

        try found.append(gpa, .{ .name = name, .source = source });
    }

    std.mem.sort(Fixture, found.items, {}, fixture_less_than);

    try require(found.items.len > fixture_count_min, "{s} holds too few fixtures", .{fixture_root});

    assert(found.items.len <= file_count_max);
    assert(fixture_less_than({}, found.items[0], found.items[1]));

    return found;
}

fn corpus_selected(basename: []const u8) bool {
    assert(basename.len > 0);

    return std.mem.eql(u8, std.Io.Dir.path.extension(basename), extension);
}

fn fixtures_free(gpa: std.mem.Allocator, found: *std.ArrayList(Fixture)) void {
    assert(found.items.len <= found.capacity);
    assert(found.items.len <= file_count_max);

    for (found.items) |fixture| {
        gpa.free(fixture.name);
        gpa.free(fixture.source);
    }

    found.deinit(gpa);
    found.* = undefined;
}

fn fixture_less_than(context: void, left: Fixture, right: Fixture) bool {
    _ = context;

    assert(left.name.len > 0);
    assert(right.name.len > 0);

    return std.mem.lessThan(u8, left.name, right.name);
}

fn read_under(gpa: std.mem.Allocator, location: *const FilePath) ![]u8 {
    assert(location.root.len > 0);
    assert(location.name.len > 0);

    var path_buffer: [path_bytes_max]u8 = undefined;
    const path = try std.mem.print(&path_buffer, "{s}/{s}", .{ location.root, location.name });
    const limit: std.Io.Limit = .limited(source_bytes_max);

    assert(path.len > location.name.len);

    return std.Io.Dir.cwd().readFileAlloc(std.testing.io, path, gpa, limit);
}

fn write_under(location: *const FilePath, data: []const u8) !void {
    assert(location.root.len <= std.math.maxInt(u32));
    assert(location.name.len > 0);
    assert(data.len <= std.math.maxInt(u32));

    var path_buffer: [path_bytes_max]u8 = undefined;
    const path = try std.mem.print(&path_buffer, "{s}/{s}", .{ location.root, location.name });

    assert(path.len == location.root.len + location.name.len + 1);

    try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = path, .data = data });
}

fn is_complete(result: HeldError!void) bool {
    if (std.meta.isError(result)) return false;

    return true;
}

fn is_refused(result: HeldError!void) bool {
    if (!std.meta.isError(result)) return false;

    result catch |err| switch (err) {
        error.DepthExceeded, error.OutputExhausted, error.Truncated => return false,
        error.SourceInvalid => return true,
    };

    return false;
}

fn require(condition: bool, comptime format: []const u8, arguments: anytype) !void {
    comptime assert(format.len > 0);
    comptime assert(@typeInfo(@TypeOf(arguments)) == .@"struct");

    if (condition) return;

    std.debug.print(format ++ "\n", arguments);

    return error.TestUnexpectedResult;
}

fn expect_text(comptime message: []const u8, check: *const TextCheck) !void {
    comptime assert(message.len > 0);
    assert(check.name.len > 0);
    assert(check.expected.len <= std.math.maxInt(u32));
    assert(check.actual.len <= std.math.maxInt(u32));

    if (std.mem.eql(u8, check.expected, check.actual)) return;

    std.debug.print("{s} " ++ message ++ "\n", .{check.name});

    return std.testing.expectEqualStrings(check.expected, check.actual);
}

fn kinds_kept(pair: *const struct { after: []const Kind, before: []const Kind }) bool {
    assert(pair.before.len <= std.math.maxInt(u32));
    assert(pair.after.len <= std.math.maxInt(u32));

    var left: usize = 0;
    var right: usize = 0;
    const steps_max = pair.before.len + pair.after.len + 1;

    for (0..steps_max) |_| {
        const has_left = left < pair.before.len;
        const has_right = right < pair.after.len;
        if (!has_left) {
            if (!has_right) return true;
        }

        const matched = has_left and has_right and pair.before[left] == pair.after[right];

        if (matched) {
            left += 1;
            right += 1;

            continue;
        }

        if (has_left) {
            if (pair.before[left] == .semicolon) {
                left += 1;

                continue;
            }

            if (pair.before[left] == .comma) {
                left += 1;

                continue;
            }
        }

        if (has_right) {
            if (pair.after[right] == .comma) {
                right += 1;

                continue;
            }
        }

        return false;
    }

    return false;
}

fn expect_words(name: []const u8, pair: *const WordPair) !void {
    assert(pair.before.len <= std.math.maxInt(u32));
    assert(pair.after.len <= std.math.maxInt(u32));
    assert(name.len > 0);

    var left: usize = 0;
    var right: usize = 0;
    const steps_max = pair.before.len + pair.after.len + 1;

    for (0..steps_max) |_| {
        const has_left = left < pair.before.len;
        const has_right = right < pair.after.len;

        if (!has_left) {
            if (!has_right) return;
        }

        const same = has_left and has_right and
            std.mem.eql(u8, pair.before[left], pair.after[right]);

        if (same) {
            left += 1;
            right += 1;

            continue;
        }

        if (has_left) {
            const skip_left = std.mem.eql(u8, pair.before[left], ";") or
                std.mem.eql(u8, pair.before[left], ",");

            if (skip_left) {
                left += 1;

                continue;
            }
        }

        if (has_right) {
            if (std.mem.eql(u8, pair.after[right], ",")) {
                right += 1;

                continue;
            }
        }

        const before_word = if (has_left) pair.before[left] else "<eof>";
        const after_word = if (has_right) pair.after[right] else "<eof>";
        const message = "{s} split, joined, lost, or gained a word: `{s}` became `{s}`\n";

        std.debug.print(message, .{ name, before_word, after_word });

        return error.TestUnexpectedResult;
    }
}

test "formatting formatted output changes nothing" {
    const gpa = std.testing.allocator;
    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |fixture| {
        twice.held.format(fixture.source, &twice.first) catch |err| switch (err) {
            error.DepthExceeded, error.OutputExhausted, error.Truncated => return err,
            error.SourceInvalid => continue,
        };

        const once = twice.first.const_slice();
        const second = twice.held.format(once, &twice.second);

        try require(is_complete(second), "{s}", .{fixture.name});
        try expect_text("is not idempotent", &.{
            .actual = twice.second.const_slice(),
            .expected = once,
            .name = fixture.name,
        });
    }
}

test "formatting keeps every token it was given" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var relations: Relations = .empty;
    defer relations.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |*fixture| {
        held.format(fixture.source, &out) catch |err| switch (err) {
            error.DepthExceeded, error.OutputExhausted, error.Truncated => return err,
            error.SourceInvalid => continue,
        };

        try relations.expect_kinds(gpa, &held, fixture, out.const_slice());
    }
}

test "formatting keeps every comment it was given" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var relations: Relations = .empty;
    defer relations.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |*fixture| {
        held.format(fixture.source, &out) catch |err| switch (err) {
            error.DepthExceeded, error.OutputExhausted, error.Truncated => return err,
            error.SourceInvalid => continue,
        };

        try relations.expect_comments(gpa, &held, fixture, out.const_slice());
        try relations.expect_comment_ends(fixture);
    }
}

test "a dump writes the formatted fixtures" {
    const gpa = std.testing.allocator;
    var root_bytes: [environment.value_bytes_max]u8 = undefined;
    const root = environment.get(dump_variable, &root_bytes) orelse return;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |fixture| {
        held.format(fixture.source, &out) catch |err| switch (err) {
            error.DepthExceeded, error.OutputExhausted, error.Truncated => return err,
            error.SourceInvalid => continue,
        };

        try write_under(&.{ .name = fixture.name, .root = root }, out.const_slice());
    }
}

test "the formatted output matches the oracle modulo residue" {
    const gpa = std.testing.allocator;
    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    if (!try dumped(golden_root)) return;

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    var compared: u32 = 0;

    for (found.items) |fixture| {
        if (carried.contains(fixture.name)) continue;

        const outcome = held.format(fixture.source, &out);
        const refused = "{s} is refused and no residue row names it";

        try require(is_complete(outcome), refused, .{fixture.name});

        const golden = try read_under(gpa, &.{ .name = fixture.name, .root = golden_root });
        defer gpa.free(golden);

        const message = "diverges from odinfmt and no residue row names it";
        const check: TextCheck = .{
            .actual = out.const_slice(),
            .expected = golden,
            .name = fixture.name,
        };

        try expect_text(message, &check);

        compared += 1;
    }

    try require(
        compared >= floor.fixture_format_odin,
        "the Odin fixtures lost a formatting: {d} compared, floor {d}",
        .{ compared, floor.fixture_format_odin },
    );
}

test "every residue row names a fixture that diverges" {
    const gpa = std.testing.allocator;
    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    if (!try dumped(golden_root)) return;

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    for (carried.fixtures.items) |name| {
        const source = try read_under(gpa, &.{ .name = name, .root = fixture_root });
        defer gpa.free(source);

        held.format(source, &out) catch |err| switch (err) {
            error.DepthExceeded, error.OutputExhausted, error.Truncated => return err,
            error.SourceInvalid => continue,
        };

        const golden = try read_under(gpa, &.{ .name = name, .root = golden_root });
        defer gpa.free(golden);

        const diverged = !std.mem.eql(u8, out.const_slice(), golden);

        try require(diverged, "{s} matches odinfmt and needs no residue row", .{name});
    }
}

test "a file that does not parse is refused" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try std.testing.expectError(error.SourceInvalid, held.format("main :: proc( {\n", &out));
    try std.testing.expect(out.empty());
}

test "a line continuation does not break the statement it joins" {
    const gpa = std.testing.allocator;

    const source = "package p\n\nf :: proc() {\n\tif a == 1 \\\n\t|| b == 2 {\n" ++
        "\t\tc := 3\n\t}\n}\n";

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.expect_stable(source);
}

test "an unclosed triple quoted string is refused" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "\"\"\"",
        "\"\"\"\n",
        "```",
        "\"\"\"\"\"\"\"\"\"\"\"\"\"\"\"",
    };

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    for (sources) |source| {
        const outcome = held.format(source, &out);

        try require(is_refused(outcome), "{s} is not refused", .{source});
    }
}

test "a closed triple quoted string still formats" {
    const gpa = std.testing.allocator;
    const source = "package main\n\nmain :: proc() {\n\t" ++
        "text := \"\"\"\n\t\ta\n\t\tb\n\t\t\"\"\"\n}\n";
    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.expect_stable(source);
}

test "a mark that was apart from its name is not glued to it" {
    const gpa = std.testing.allocator;
    const invalid = "@\x0c@\x0c\xc0";
    const valid = "package main\n\n@ private\nx :: 1\n";
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    const refused = held.format(invalid, &out);

    try require(is_refused(refused), "{s} is not refused", .{invalid});

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.expect_stable(valid);
}

test "a mark written against its name stays against it" {
    const gpa = std.testing.allocator;
    const source = "package main\n\n@(private)\nmain :: proc() {\n\t#partial switch x {\n\t}\n}\n";
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format(source, &out);

    const formatted = out.const_slice();

    try require(std.mem.find(u8, formatted, "@(private)") != null, "{s}", .{formatted});
    try require(std.mem.find(u8, formatted, "#partial switch") != null, "{s}", .{formatted});
}

test "a build tag keeps no blank between itself and the comment it trails" {
    const gpa = std.testing.allocator;

    const valid = [_][]const u8{
        "#+build linux // only there\npackage main\n",
        "#+private //x\npackage main\n",
    };

    const invalid = "#+//&";
    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    for (valid) |source| {
        try twice.expect_stable(source);
    }

    const refused = twice.held.format(invalid, &twice.first);

    try require(is_refused(refused), "{s} is not refused", .{invalid});
}

test "a block comment that never closes its nesting is refused" {
    const gpa = std.testing.allocator;
    const sources = [_][]const u8{ "/*/*/", "x/*/*/", "/* /*" };
    const closed = [_][]const u8{ "package main\n/* a */\n", "package main\n/* /* b */ */\n" };
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    for (sources) |source| {
        const outcome = held.format(source, &out);

        try require(is_refused(outcome), "{s} is not refused", .{source});
    }

    for (closed) |source| {
        const outcome = held.format(source, &out);

        try require(is_complete(outcome), "{s} is not formatted", .{source});
    }
}

test "a dot apart from a digit is not glued into a number" {
    const gpa = std.testing.allocator;
    const source = "d.\x0c0";
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    const outcome = held.format(source, &out);

    try require(is_refused(outcome), "{s} is not refused", .{source});
    try std.testing.expect(out.empty());
}

test "a dot written against its field stays against it" {
    const gpa = std.testing.allocator;
    const source = "package main\n\nmain :: proc() {\n\tx := held . field\n\ty := held.other\n}\n";
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format(source, &out);

    const formatted = out.const_slice();

    try require(std.mem.find(u8, formatted, "held.field") != null, "{s}", .{formatted});
    try require(std.mem.find(u8, formatted, "held.other") != null, "{s}", .{formatted});
}

test "a range reads back the lines it names" {
    const gpa = std.testing.allocator;
    const source = "package main\n\nmain :: proc() {\nx:=1\n}\n";
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var whole: Buffer = try .init(gpa, out_bytes_max);
    defer whole.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format(source, &whole);

    const formatted = whole.const_slice();
    const span = try held.range(source, .{ .first = 3, .last = 4 }, &out);

    try std.testing.expectEqualStrings(formatted, out.const_slice());
    try std.testing.expectEqualStrings(
        lines_of(formatted, .{ .first = 3, .last = 4 }),
        span.text(out.const_slice()),
    );
}

test "the three relations hold over the corpus" {
    const gpa = std.testing.allocator;
    const root = corpus.named(.root) orelse return error.SkipZigTest;
    var files = try corpus.collect(gpa, root, source_bytes_max, corpus_selected);
    defer files.deinit(gpa);

    var dropping = try oracle.residue_of(gpa, relations_name, &.{"odinfmt-dropped-token"});
    defer dropping.deinit(gpa);

    var unstable = try oracle.residue_of(gpa, relations_name, &.{"reference-unstable"});
    defer unstable.deinit(gpa);

    const shared: RelationsWorker.Shared = .{ .dropping = &dropping, .unstable = &unstable };
    var tally: RelationsWorker.Tally = .{};

    try stripe.run(RelationsWorker, gpa, &shared, files.slice(), &tally);
    try std.testing.expectEqual(dropping.fixtures.items.len, tally.dropping);
    try std.testing.expectEqual(unstable.fixtures.items.len, tally.unstable);
}

test "formatting keeps every word it was given" {
    const gpa = std.testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |fixture| {
        held.format(fixture.source, &out) catch |err| switch (err) {
            error.DepthExceeded, error.OutputExhausted, error.Truncated => return err,
            error.SourceInvalid => continue,
        };

        _ = arena.reset(.retain_capacity);

        const before = try held.words(arena.allocator(), fixture.source);
        const after = try held.words(arena.allocator(), out.const_slice());

        try expect_words(fixture.name, &.{ .after = after, .before = before });
    }
}

test "an asm template is refused and an asm group formats like a procedure group" {
    const gpa = std.testing.allocator;
    const template = "package p\n\nf :: asm(a: i32) -> (r: i32) [x: i32 = %eax, #pure] {\n" ++
        ".loop:\n\tmov x, [%rsp + a*8 - 16]:u64\n\tjmp .loop\n}\n";
    const group = "package p\n\nf :: proc {\n\ta,\n\tb,\n}\n\ng :: asm {\n\tf,\n}\n";
    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    const outcome = twice.held.format(template, &twice.first);

    try require(is_refused(outcome), "{s} is formatted", .{template});
    try require(twice.first.empty(), "{s} wrote output", .{template});

    try twice.expect_stable(group);

    const message = "is not what the formatter writes";
    const check: TextCheck = .{
        .actual = twice.first.const_slice(),
        .expected = group,
        .name = "asm group",
    };

    try expect_text(message, &check);
}

test "a stray byte order mark is refused instead of stripped" {
    const gpa = std.testing.allocator;
    const sources = [_][]const u8{
        "package p\n\nx :: 1 \xef\xbb\xbf+ 2\n",
        "package p\n\n\xef\xbb\xbfx :: 1\n",
    };

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    for (sources) |source| {
        const outcome = held.format(source, &out);

        try require(is_refused(outcome), "{s} was formatted", .{source});
        try require(out.empty(), "{s} wrote output", .{source});
    }
}

test "block braces space before openings without trailing interior space" {
    const gpa = std.testing.allocator;
    const source = "package p\n\nf :: proc(){g()}\n\nh :: proc() {\n" ++
        "\tif b{x = 1}\n\twhen true{y :: 1}\n\tif true{\n\t}\n\tswitch v{}\n}\n\n" ++
        "S :: struct #packed{}\nE :: enum u8{}\nU :: union #no_nil{}\n" ++
        "B :: bit_field u8{}\nforeign lib{}\n";
    const expected = "package p\n\nf :: proc() {g()}\n\nh :: proc() {\n" ++
        "\tif b {x = 1}\n\twhen true {y :: 1}\n\tif true {\n\t}\n\tswitch v {}\n}\n\n" ++
        "S :: struct #packed {}\nE :: enum u8 {}\nU :: union #no_nil {}\n" ++
        "B :: bit_field u8 {}\nforeign lib {}\n";

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.expect_exact(&.{ .expected = expected, .name = "block braces", .source = source });
}

test "binary operator continuations join when fitting and indent when broken" {
    const gpa = std.testing.allocator;
    const source = "package p\n\nf :: proc() {\n" ++
        "\tx := b &&\n\t\tb\n" ++
        "\tif a &&\n\t   b {\n\t\tg()\n\t}\n" ++
        "\tlong_result := very_long_first_operand_name &&\n" ++
        "\t\tvery_long_second_operand_name &&\n" ++
        "\t\tvery_long_third_operand_name\n}\n";
    const expected = "package p\n\nf :: proc() {\n" ++
        "\tx := b && b\n" ++
        "\tif a && b {\n\t\tg()\n\t}\n" ++
        "\tlong_result :=\n\t\tvery_long_first_operand_name &&\n" ++
        "\t\tvery_long_second_operand_name &&\n" ++
        "\t\tvery_long_third_operand_name\n}\n";

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.expect_exact(&.{
        .expected = expected,
        .name = "binary continuations",
        .source = source,
    });
}

test "typed constant declarations space their second colon" {
    const gpa = std.testing.allocator;
    const source = "package p\n\nLimit: int : 3\nSpaced : int : 3\nTight: int: 3\n" ++
        "Poly :: proc($T: typeid) {}\n\nf :: proc() {\n\tLocal: int : 1\n\tx: int = 1\n}\n";
    const expected = "package p\n\nLimit: int : 3\nSpaced: int : 3\nTight: int : 3\n" ++
        "Poly :: proc($T: typeid) {}\n\nf :: proc() {\n\tLocal: int : 1\n\tx: int = 1\n}\n";

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.expect_exact(&.{
        .expected = expected,
        .name = "typed constant colons",
        .source = source,
    });
}

test "prefix pointer carets space after keywords while dereferences stay tight" {
    const gpa = std.testing.allocator;
    const source = "package p\n\nP :: distinct ^int\nQ :: #type ^int\n\n" ++
        "f :: proc(p: ^int, q: ^^int, r: ^[]^int, m: [^]int, a: any) -> ^int {\n" ++
        "\tswitch v in a {\n\tcase ^int:\n\t\t_ = p^\n\t\t_ = q^^\n" ++
        "\t\t_ = p^ + 1\n\t\t_ = (^int)(p)^\n\t}\n\treturn ^int(p)\n}\n";

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.expect_exact(&.{ .expected = source, .name = "pointer carets", .source = source });
}

test "type bodies compound literals and switch cases expand and align" {
    const gpa = std.testing.allocator;
    const source = "package p\n\n" ++
        "S :: struct { a: int, b: f32 }\n" ++
        "S2 :: struct { x, y: int, z: f32 }\n" ++
        "E :: enum { A, B }\n" ++
        "E2 :: enum { Alpha = 1, Beta = 2 }\n" ++
        "U :: union { int, f32 }\n" ++
        "BF :: bit_field u8 { a: u8 | 4, b: u8 | 4 }\n\n" ++
        "f :: proc() {\n" ++
        "\tp := S{a = 1, b = 2}\n" ++
        "\tq := S{1, 2}\n" ++
        "\tm := matrix[2, 2]f32{1, 2, 3, 4}\n" ++
        "\tswitch e {\n" ++
        "\tcase .A: x = 1\n" ++
        "\tcase .B: // keep on case line\n\t\tx = 2\n" ++
        "\tcase n > len(xs):\n\t\tx = 3\n" ++
        "\t}\n}\n";
    const expected = "package p\n\n" ++
        "S :: struct {\n\ta: int,\n\tb: f32,\n}\n" ++
        "S2 :: struct {\n\tx, y: int,\n\tz:    f32,\n}\n" ++
        "E :: enum {\n\tA,\n\tB,\n}\n" ++
        "E2 :: enum {\n\tAlpha = 1,\n\tBeta  = 2,\n}\n" ++
        "U :: union {\n\tint,\n\tf32,\n}\n" ++
        "BF :: bit_field u8 {\n\ta: u8 | 4,\n\tb: u8 | 4,\n}\n\n" ++
        "f :: proc() {\n" ++
        "\tp := S {\n\t\ta = 1,\n\t\tb = 2,\n\t}\n" ++
        "\tq := S{1, 2}\n" ++
        "\tm := matrix[2, 2]f32{\n\t\t1, 2,\n\t\t3, 4,\n\t}\n" ++
        "\tswitch e {\n" ++
        "\tcase .A:\n\t\tx = 1\n" ++
        "\tcase .B:\n\t\t// keep on case line\n\t\tx = 2\n" ++
        "\tcase n > len(xs):\n\t\tx = 3\n" ++
        "\t}\n}\n";

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.expect_exact(&.{
        .expected = expected,
        .name = "expand and align",
        .source = source,
    });
}

test "line width controls call and compound literal wrapping" {
    const gpa = std.testing.allocator;
    const source = "package p\n\n" ++
        "init_buf :: proc(b: ^Buffer, len, cap: int, " ++
        "allocator := context.allocator, loc := #caller_location) {\n" ++
        "\talpha_beta_gamma(first_arg, second_arg)\n" ++
        "\tvery_long_procedure_call_name(" ++
        "first_argument_name, second_argument_name, third_argument_name)\n" ++
        "}\n";
    const expected_88 = "package p\n\n" ++
        "init_buf :: proc(\n\tb: ^Buffer,\n\tlen, cap: int,\n" ++
        "\tallocator := context.allocator,\n\tloc := #caller_location,\n) {\n" ++
        "\talpha_beta_gamma(first_arg, second_arg)\n" ++
        "\tvery_long_procedure_call_name(\n" ++
        "\t\tfirst_argument_name,\n" ++
        "\t\tsecond_argument_name,\n" ++
        "\t\tthird_argument_name,\n" ++
        "\t)\n}\n";
    const expected_40 = "package p\n\n" ++
        "init_buf :: proc(\n\tb: ^Buffer,\n\tlen, cap: int,\n" ++
        "\tallocator := context.allocator,\n\tloc := #caller_location,\n) {\n" ++
        "\talpha_beta_gamma(\n\t\tfirst_arg,\n\t\tsecond_arg,\n\t)\n" ++
        "\tvery_long_procedure_call_name(\n" ++
        "\t\tfirst_argument_name,\n" ++
        "\t\tsecond_argument_name,\n" ++
        "\t\tthird_argument_name,\n" ++
        "\t)\n}\n";

    const narrow: Options = .{
        .indent_width = Options.default.indent_width,
        .line_width = 40,
        .tabs = true,
    };

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.expect_exact(&.{
        .expected = expected_88,
        .name = "line width 88",
        .source = source,
    });

    try twice.expect_exact_with(narrow, &.{
        .expected = expected_40,
        .name = "line width 40",
        .source = source,
    });
}

test "blank lines cap at two trailing semicolons strip and labels join" {
    const gpa = std.testing.allocator;
    const source = "package p\n\n\n\nA :: 1\n\n\nB :: 2\n\nf :: proc() {\n" ++
        "\tx := 1;\n\ty := 2; z := 3;\n" ++
        "\tfor i := 0; i < 10; i += 1 {\n\t}\n" ++
        "\tif ok := true; ok {\n\t}\n" ++
        "\ts: bit_set[E; u8]\n\ta: [dynamic; 4]int\n" ++
        "\tloop:\n\tfor {\n\t\tbreak loop;\n\t}\n" ++
        "\touter:\n\t// before loop\n\tfor {\n\t\tbreak outer\n\t}\n}\n";
    const expected = "package p\n\n\nA :: 1\n\n\nB :: 2\n\nf :: proc() {\n" ++
        "\tx := 1\n\ty := 2; z := 3\n" ++
        "\tfor i := 0; i < 10; i += 1 {\n\t}\n" ++
        "\tif ok := true; ok {\n\t}\n" ++
        "\ts: bit_set[E;u8]\n\ta: [dynamic; 4]int\n\n" ++
        "\tloop: for {\n\t\tbreak loop\n\t}\n\n" ++
        "\t// before loop\n\touter: for {\n\t\tbreak outer\n\t}\n}\n";

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.expect_exact(&.{
        .expected = expected,
        .name = "blanks semis labels",
        .source = source,
    });
}

test "comments before switch cases dedent to the case level" {
    const gpa = std.testing.allocator;
    const source = "package p\n\nf :: proc(x: int) {\n\tswitch x {\n" ++
        "\t\t// before first case\n\tcase 0:\n\t\ta()\n" ++
        "\t\t\t// deeply indented before second case\n\tcase 1:\n\t\tb()\n" ++
        "\t\t// body indented before third case\n\tcase 2:\n\t\tc()\n" ++
        "\t// already at case indent\n\tcase 3:\n\t\td()\n" ++
        "\t\t// before closing brace of switch\n\t}\n" ++
        "\tif true {\n\t\t// before closing brace of if\n\t}\n}\n";
    const expected = "package p\n\nf :: proc(x: int) {\n\tswitch x {\n" ++
        "\t// before first case\n\tcase 0:\n\t\ta()\n" ++
        "\t// deeply indented before second case\n\tcase 1:\n\t\tb()\n" ++
        "\t// body indented before third case\n\tcase 2:\n\t\tc()\n" ++
        "\t// already at case indent\n\tcase 3:\n\t\td()\n" ++
        "\t// before closing brace of switch\n\t}\n" ++
        "\tif true {\n\t\t// before closing brace of if\n\t}\n}\n";

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.expect_exact(&.{
        .expected = expected,
        .name = "switch case comments",
        .source = source,
    });
}

test "deeply nested odin inputs format cleanly at every parser depth shape" {
    const gpa = std.testing.allocator;

    const stable_shapes = [_]NestedShape{
        .{
            .prefix = "package p\n\nf :: proc() {\n",
            .open = "{\n",
            .inner = "x := 1\n",
            .close = "}\n",
            .suffix = "}\n",
            .depth = 4_096,
        },
        .{
            .prefix = "package p\n\nf :: proc() {\n",
            .open = "{",
            .inner = "x := 1",
            .close = "}",
            .suffix = "\n}\n",
            .depth = 4_096,
        },
        .{
            .prefix = "package p\n\nf :: proc() {\n",
            .open = "if true {\n",
            .inner = "x := 1\n",
            .close = "}\n",
            .suffix = "}\n",
            .depth = 2_081,
        },
        .{
            .prefix = "package p\n\nf :: proc() {\n\tx := ",
            .open = "(",
            .inner = "1",
            .close = ")",
            .suffix = "\n}\n",
            .depth = 518,
        },
        .{
            .prefix = "package p\n\nf :: proc() {\n",
            .open = "_ = proc() {\n",
            .inner = "x := 1\n",
            .close = "}\n",
            .suffix = "}\n",
            .depth = 267,
        },
        .{
            .prefix = "package p\n\nf :: proc() {\n\tx := ",
            .open = "{",
            .inner = "1",
            .close = "}",
            .suffix = "\n}\n",
            .depth = 643,
        },
        .{
            .prefix = "package p\n\nT :: ",
            .open = "struct { a: ",
            .inner = "int",
            .close = " }",
            .suffix = "\n",
            .depth = 468,
        },
        .{
            .prefix = "package p\n\n",
            .open = "/*",
            .inner = " nested ",
            .close = "*/",
            .suffix = "\nx :: 1\n",
            .depth = 4_096,
        },
    };

    var twice: Twice = undefined;

    try twice.init_sized(gpa, deep_bytes_max);
    defer twice.deinit(gpa);

    for (stable_shapes) |shape| {
        const source = try build_nested(gpa, &shape);
        defer gpa.free(source);

        try twice.expect_stable(source);
    }
}

test "nesting past the formatter depth bound reports depth exceeded" {
    const gpa = std.testing.allocator;
    const over_depth = @import("brace.zig").nest_depth_max + 1;

    const deep_shapes = [_]NestedShape{
        .{
            .prefix = "package p\n\nf :: proc() {\n",
            .open = "{\n",
            .inner = "x := 1\n",
            .close = "}\n",
            .suffix = "}\n",
            .depth = over_depth,
        },
        .{
            .prefix = "package p\n\nf :: proc() {\n",
            .open = "{",
            .inner = "x := 1",
            .close = "}",
            .suffix = "\n}\n",
            .depth = over_depth,
        },
        .{
            .prefix = "package p\n\nf :: proc() {\n\tx := ",
            .open = "(",
            .inner = "1",
            .close = ")",
            .suffix = "\n}\n",
            .depth = over_depth,
        },
    };

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    for (deep_shapes) |shape| {
        const source = try build_nested(gpa, &shape);
        defer gpa.free(source);

        try std.testing.expectError(error.DepthExceeded, held.format(source, &out));
        try std.testing.expect(out.empty());
    }
}

test "every recorded layout is what odinfmt writes" {
    const gpa = std.testing.allocator;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();

    const arena = arena_state.allocator();

    const bytes = try std.Io.Dir.cwd().readFileAlloc(
        std.testing.io,
        layout_golden,
        arena,
        .limited(1 << 22),
    );

    const parsed = try std.json.parseFromSlice([]const LayoutCase, arena, bytes, .{
        .ignore_unknown_fields = false,
    });
    const cases = parsed.value;

    try std.testing.expect(cases.len >= layout_case_count_min);

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    for (cases) |*case| {
        try twice.expect_exact(&.{
            .expected = case.expected,
            .name = case.source,
            .source = case.source,
        });
    }
}

test "code that odinfmt drops or breaks is kept" {
    const gpa = std.testing.allocator;

    const cases = [_]LayoutCase{
        .{
            .expected = "package p\n\nf :: proc(a: int, #const b: int) {}\n",
            .source = "package p\n\nf :: proc(a: int, #const b: int) {}\n",
        },
        .{
            .expected = "package p\n\nf :: proc() {\n\t#unroll(4) for i in 0 ..< 8 {}\n}\n",
            .source = "package p\n\nf :: proc() {\n\t#unroll(4) for i in 0..<8 {}\n}\n",
        },
        .{
            .expected = "package p\n\nf :: proc() -> int {\n\t#no_bounds_check return a[1]\n}\n",
            .source = "package p\n\nf :: proc() -> int {\n\t#no_bounds_check return a[1]\n}\n",
        },
        .{
            .expected = "package p\n\nf :: proc() {\n\t#bounds_check #no_type_assert x := 1\n}\n",
            .source = "package p\n\nf :: proc() {\n\t#bounds_check #no_type_assert x := 1\n}\n",
        },
        .{
            .expected = "package p\n\nf :: proc(\n) -> map[Some_Key_Type_With_A_Long_Name]" ++
                "Some_Value_Type_With_A_Name_That_Goes_Past_The_Width_Of_A_Line {\n}\n",
            .source = "package p\n\nf :: proc() -> map[Some_Key_Type_With_A_Long_Name]" ++
                "Some_Value_Type_With_A_Name_That_Goes_Past_The_Width_Of_A_Line {\n}\n",
        },
        .{
            .expected = "package p\n\nf :: proc(\n) ->  /* c */int {return 1}\n",
            .source = "package p\n\nf :: proc() -> /* c */ int {return 1}\n",
        },
        .{
            .expected = "package p\n\nf :: proc() {\n" ++
                "\tx :=\n\t\ta | // ca\n\t\tb | // cb\n\t\tc // cc\n}\n",
            .source = "package p\n\nf :: proc() {\n" ++
                "\tx := a | // ca\n\t\tb | // cb\n\t\tc // cc\n}\n",
        },
        .{
            .expected = "package p\n\nf :: proc() {\n" ++
                "\tx := a + // ca\n\t\t// own\n\t\tb\n}\n",
            .source = "package p\n\nf :: proc() {\n" ++
                "\tx := a + // ca\n\t\t// own\n\t\tb\n}\n",
        },
        .{
            .expected = "package p\n\nf :: proc() {\n" ++
                "\tif a && // ca\n\t   b {\n\t}\n}\n",
            .source = "package p\n\nf :: proc() {\n" ++
                "\tif a && // ca\n\t\tb {\n\t}\n}\n",
        },
        .{
            .expected = "package p\n\nf :: proc() {\n" ++
                "\tx := - -1 + + +2\n}\n",
            .source = "package p\n\nf :: proc() {\n" ++
                "\tx := - -1 + + +2\n}\n",
        },
        .{
            .expected = "package p\n\nf :: proc() -> int {\n\tif a do b() // c\n" ++
                "\telse do c()\n}\n",
            .source = "package p\n\nf :: proc() -> int {\n\tif a do b() // c\n" ++
                "\telse do c()\n}\n",
        },
        .{
            .expected = "package p\n\nf :: proc() -> int {\n\tif a do b() /* c */\n" ++
                "\telse do c()\n}\n",
            .source = "package p\n\nf :: proc() -> int {\n\tif a do b() /* c */\n" ++
                "\telse do c()\n}\n",
        },
    };

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    for (&cases) |*case| {
        try twice.expect_exact(&.{
            .expected = case.expected,
            .name = case.source,
            .source = case.source,
        });
    }
}

test "a comment inside an expression stays on the line of its statement" {
    const gpa = std.testing.allocator;

    const cases = [_]LayoutCase{
        .{
            .expected = "package p\n\nf :: proc() -> int {\n\treturn  /* c */g()\n}\n",
            .source = "package p\n\nf :: proc() -> int {\n\treturn /* c */ g()\n}\n",
        },
        .{
            .expected = "package p\n\nf :: proc() -> int {\n" ++
                "\tx := #force_inline  /* c */g()\n}\n",
            .source = "package p\n\nf :: proc() -> int {\n" ++
                "\tx := #force_inline /* c */ g()\n}\n",
        },
        .{
            .expected = "package p\n\nf :: proc() -> int {\n\tx: [] /* c */int\n}\n",
            .source = "package p\n\nf :: proc() -> int {\n\tx: [/* c */]int\n}\n",
        },
        .{
            .expected = "package p\n\nf :: proc() -> int {\n\tx = a[1] /* c */^\n}\n",
            .source = "package p\n\nf :: proc() -> int {\n\tx = a[1 /* c */]^\n}\n",
        },
        .{
            .expected = "package p\n\nf :: proc() -> int {\n" ++
                "\tx := #force_inline  /* c */g()\n}\n",
            .source = "package p\n\nf :: proc() -> int {\n" ++
                "\tx := # /* c */ force_inline g()\n}\n",
        },
        .{
            .expected = "package p\n\nf :: proc(\n\t#no_alias  /* c */a, b: ^T,\n) {}\n",
            .source = "package p\n\nf :: proc(# /* c */ no_alias a, b: ^T) {}\n",
        },
        .{
            .expected = "package p\n\nf :: proc(\n\t#any_int a,  /* c */b, c: int,\n) {}\n",
            .source = "package p\n\n" ++
                "f :: proc(#any_int a, # /* c */ any_int b, c: int) {}\n",
        },
        .{
            .expected = "package p\n\nforeign import lib  /* c */\"system:c\"\n",
            .source = "package p\n\nforeign import /* c */ lib \"system:c\"\n",
        },
        .{
            .expected = "package p\n\nA :: struct #align  /* c */(4) {\n\ta: int,\n}\n",
            .source = "package p\n\nA :: struct #align /* c */ (4) {\n\ta: int,\n}\n",
        },
    };

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    for (&cases) |*case| {
        try twice.expect_exact(&.{
            .expected = case.expected,
            .name = case.source,
            .source = case.source,
        });
    }
}

test "a procedure group keeps the condition of a member" {
    const gpa = std.testing.allocator;
    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.expect_exact(&.{
        .expected = "package p\n\nclear :: proc {\n" ++
            "\tclear_map where MAP_ENABLED,\n\tclear_array,\n}\n",
        .name = "a condition behind a member",
        .source = "package p\n\nclear :: proc{clear_map where MAP_ENABLED, clear_array}\n",
    });
}

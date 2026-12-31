const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const BraceFormatterError = @import("formatters.zig").BraceFormatterError;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const EventsType = @import("../syntax.zig").tree.EventsType;
const Formatter = @import("go.zig").Formatter;
const Input = @import("go.zig").Input;
const Kind = @import("../syntax.zig").go.Kind;
const Options = @import("print.zig").Options;
const Parser = @import("../syntax.zig").go.parse.Parser;
const Span = @import("../stdx.zig").bounded.Span;
const Structure = @import("../syntax.zig").tree.Structure;
const Token = @import("../syntax.zig").Token;
const Tokens = @import("../syntax.zig").Tokens;
const TreeType = @import("../syntax.zig").tree.TreeType;
const corpus = @import("../testing/corpus.zig");
const environment = @import("../testing/environment.zig");
const floor = @import("../testing/floor.zig");
const lex = @import("../syntax.zig").lex.lex;
const raw_of = @import("../syntax.zig").raw.raw_of;
const oracle = @import("../testing/oracle.zig");
const stripe = @import("../testing/stripe.zig");
const walk = @import("walk.zig");
const Events = EventsType(Kind);
const HeldError = BraceFormatterError || error{Truncated};
const Tree = TreeType(Kind);

pub const Held = struct {
    events: *Events,
    formatter: Formatter,
    parser: *Parser,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    pub fn init(held: *Held, gpa: std.mem.Allocator) !void {
        held.events = try gpa.create(Events);
        errdefer gpa.destroy(held.events);

        try held.events.init(gpa, event_count_max);
        errdefer held.events.deinit(gpa);

        held.formatter = try .init(gpa, .{
            .element_count_max = element_count_max,
            .scratch_bytes_max = out_bytes_max,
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

    pub fn deinit(held: *Held, gpa: std.mem.Allocator) void {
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

    fn classified(held: *Held, source: []const u8) error{Truncated}!void {
        assert(source.len <= std.math.maxInt(u32));

        held.tokens.clear();

        lex(.of(.go), source, &held.tokens) catch |err| switch (err) {
            error.Truncated => assert(held.tokens.items.full()),
        };

        try raw_of(Kind, held.tokens.slice(), &held.raw);

        assert(held.raw.count() == held.tokens.count());
        assert(held.raw.count() <= token_count_max);
    }

    fn comments(held: *Held, arena: std.mem.Allocator, source: []const u8) ![]const []const u8 {
        assert(source.len <= std.math.maxInt(u32));

        held.classified(source) catch unreachable;

        const raw = held.raw.const_slice();
        const tokens = held.tokens.slice();

        assert(raw.len == tokens.len);

        var listed: std.ArrayList([]const u8) = .empty;

        for (raw, tokens) |kind, token| {
            if (kind != .comment) continue;

            const text = token.text(source);
            if (constraining(text)) continue;

            var split = std.mem.tokenizeAny(u8, bodied(text), ascii_whitespace);

            for (0..text.len) |_| {
                const word = split.next() orelse break;

                try listed.append(arena, word);
            }
        }

        assert(listed.items.len <= source.len);

        return listed.items;
    }

    pub fn format(held: *Held, source: []const u8, out: *Buffer) HeldError!void {
        assert(source.len <= std.math.maxInt(u32));

        try held.classified(source);

        const outcome = held.parsed(source);
        const input = held.input_of(source, outcome);

        assert(input.tokens.len == input.raw.len);
        assert(input.source.ptr == source.ptr);

        return held.formatter.format(&input, out);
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

    fn kinds(held: *Held, arena: std.mem.Allocator, source: []const u8) ![]const Kind {
        assert(source.len <= std.math.maxInt(u32));

        held.classified(source) catch unreachable;

        const raw = held.raw.const_slice();
        const tokens = held.tokens.slice();

        assert(raw.len == tokens.len);

        var found: std.ArrayList(Kind) = try .initCapacity(arena, raw.len);
        var commented = false;

        for (raw, tokens) |kind, token| {
            if (kinds_skipped(kind)) continue;

            const comment = kind == .comment;

            if (comment) {
                if (constraining(token.text(source))) continue;
                if (commented) continue;
            }

            found.appendAssumeCapacity(kind);
            commented = comment;
        }

        assert(found.items.len <= raw.len);

        return found.items;
    }

    fn parsed(held: *Held, source: []const u8) Structure {
        const tokens = held.tokens.slice();
        const raw = held.raw.const_slice();

        assert(tokens.len == raw.len);
        assert(source.len <= std.math.maxInt(u32));

        return held.parser.build(source, tokens, raw, held.events, &held.tree);
    }

    fn range(
        held: *Held,
        source: []const u8,
        lines: walk.LineRange,
        out: *Buffer,
    ) HeldError!Span {
        assert(lines.first <= lines.last);
        assert(source.len <= std.math.maxInt(u32));

        try held.classified(source);

        const outcome = held.parsed(source);
        const input = held.input_of(source, outcome);

        assert(input.tokens.len == input.raw.len);

        return held.formatter.range(&input, lines, out);
    }

    fn words(held: *Held, arena: std.mem.Allocator, source: []const u8) ![]const []const u8 {
        assert(source.len <= std.math.maxInt(u32));

        held.classified(source) catch unreachable;

        const tokens = held.tokens.slice();
        var listed: std.ArrayList([]const u8) = try .initCapacity(arena, tokens.len);

        for (tokens) |token| {
            const structural = token.kind == .block_end or token.kind == .block_start or
                token.kind == .newline;

            if (structural) continue;
            if (token.length == 0) continue;

            listed.appendAssumeCapacity(word_of(token, source));
        }

        assert(listed.items.len <= tokens.len);
        assert(listed.capacity >= tokens.len);

        return listed.items;
    }
};

const Twice = struct {
    first: Buffer,
    held: Held,
    second: Buffer,

    fn init(twice: *Twice, gpa: std.mem.Allocator) !void {
        twice.first = try .init(gpa, out_bytes_max);
        errdefer twice.first.deinit(gpa);

        try twice.held.init(gpa);
        errdefer twice.held.deinit(gpa);

        twice.second = try .init(gpa, out_bytes_max);

        assert(twice.first.empty());
        assert(twice.second.empty());
    }

    fn deinit(twice: *Twice, gpa: std.mem.Allocator) void {
        assert(twice.first.capacity() == out_bytes_max);
        assert(twice.second.capacity() == out_bytes_max);

        twice.second.deinit(gpa);
        twice.held.deinit(gpa);
        twice.first.deinit(gpa);
        twice.* = undefined;
    }
};

const Fixture = corpus.File;

const RelationsWorker = struct {
    arena: std.heap.ArenaAllocator,
    residue: *const oracle.Residue,
    twice: Twice,

    pub const Item = Fixture;
    pub const Shared = struct { residue: *const oracle.Residue };
    pub const Tally = struct { settling: u32 = 0 };
    pub const weight = Fixture.weight;

    pub fn init(worker: *RelationsWorker, gpa: std.mem.Allocator, shared: *const Shared) !void {
        assert(shared.residue.fixtures.items.len <= file_count_max);

        worker.arena = .init(gpa);
        errdefer worker.arena.deinit();

        worker.residue = shared.residue;

        try worker.twice.init(gpa);

        assert(worker.twice.first.empty());
    }

    pub fn deinit(worker: *RelationsWorker, gpa: std.mem.Allocator) void {
        assert(worker.twice.first.capacity() == out_bytes_max);

        worker.twice.deinit(gpa);
        worker.arena.deinit();
        worker.* = undefined;
    }

    pub fn visit(worker: *RelationsWorker, fixture: *const Fixture, tally: *Tally) !void {
        assert(fixture.name.len > 0);
        assert(tally.settling <= file_count_max);

        const twice = &worker.twice;

        twice.held.format(fixture.source, &twice.first) catch |err| switch (err) {
            error.DepthExceeded, error.OutputExhausted, error.SourceInvalid, error.Truncated => {
                return;
            },
        };

        _ = worker.arena.reset(.retain_capacity);

        const allocator = worker.arena.allocator();
        const once = twice.first.const_slice();
        const before = try twice.held.kinds(allocator, fixture.source);
        const after = try twice.held.kinds(allocator, once);
        const tokens_kept = try kept(allocator, &.{ .before = before, .after = after });

        try require(tokens_kept, "{s} lost a token", .{fixture.name});
        try expect_sorted_comments(allocator, &twice.held, fixture, once);

        const second = twice.held.format(once, &twice.second);

        try require(is_complete(second), "{s}", .{fixture.name});

        if (worker.residue.contains(fixture.name)) {
            const twice_out = twice.second.const_slice();

            try require(
                !std.mem.eql(u8, once, twice_out),
                "{s} is a fixed point and needs no residue row",
                .{fixture.name},
            );

            const third = twice.held.format(twice_out, &twice.first);

            try require(is_complete(third), "{s}", .{fixture.name});
            try expect_text("does not settle on pass three", &.{
                .name = fixture.name,
                .expected = twice_out,
                .actual = twice.first.const_slice(),
            });

            tally.settling += 1;

            return;
        }

        try expect_text("is not idempotent", &.{
            .name = fixture.name,
            .expected = once,
            .actual = twice.second.const_slice(),
        });
    }
};

const ContainsCase = struct {
    source: []const u8,
    needle: []const u8,
};

const FilePath = struct {
    root: []const u8,
    name: []const u8,
};

pub const FormatCase = struct {
    source: []const u8,
    wanted: []const u8,
};

const KindPair = struct {
    before: []const Kind,
    after: []const Kind,
};

const LineRange = struct {
    first: u32,
    last: u32,
};

const TextCheck = struct {
    name: []const u8,
    expected: []const u8,
    actual: []const u8,
};

const WordCheck = struct {
    name: []const u8,
    before: []const []const u8,
    after: []const []const u8,
};

const ascii_whitespace = " \t\n\x0c\r";
const declaring_words = [_][]const u8{ "const ", "func ", "type ", "var " };
const dump_variable = "SCYLLA_FORMAT_DUMP";
const element_count_max: u32 = 1 << 18;
const diagnostic_count_max: u32 = 1 << 12;
const event_count_max: u32 = 1 << 20;

const every_category = [_][]const u8{
    "gofmt-declaration-context",
    "gofmt-import-grouping",
    "gofmt-operator-precedence-spacing",
};

const extension = ".go";
const file_count_max: u32 = 1 << 20;
const fixture_count_min: u32 = 4;
const fixture_root = "tests/fixtures/go";
const golden_root = "tests/fixtures/golden-gofmt";
const node_count_max: u32 = 1 << 18;

const options: Options = .{
    .indent_width = 8,
    .line_width = Options.default.line_width,
    .tabs = true,
};

pub const out_bytes_max: u32 = 1 << 22;
const path_bytes_max: u32 = 4096;
const residue_name = "residue-format-go.json";
const residue_relations_categories = [_][]const u8{"gofmt-two-pass"};
const residue_relations_name = "residue-relations-go.json";
const skipped_names = [_][]const u8{ "dedent", "indent", "newline" };
const source_bytes_max: u32 = 1 << 28;
const token_count_max: u32 = 1 << 18;

fn bodied(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    const opened = std.mem.startsWith(u8, text, "//") or std.mem.startsWith(u8, text, "/*");
    const held = if (opened) text["//".len..] else text;
    const closed = std.mem.endsWith(u8, held, "*/");
    const body = if (closed) held[0 .. held.len - "*/".len] else held;

    assert(held.len <= text.len);
    assert(body.len <= held.len);

    return body;
}

fn constraining(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    const held = std.mem.trimStart(u8, text, ascii_whitespace);

    assert(held.len <= text.len);

    if (std.mem.startsWith(u8, held, "//go:build")) return true;
    if (!std.mem.startsWith(u8, held, "//")) return false;

    const rest = std.mem.trimStart(u8, held["//".len..], ascii_whitespace);

    assert(rest.len < held.len);

    return std.mem.startsWith(u8, rest, "+build");
}

fn corpus_selected(basename: []const u8) bool {
    assert(basename.len > 0);

    return std.mem.eql(u8, std.Io.Dir.path.extension(basename), extension);
}

fn declares(line: []const u8) bool {
    assert(line.len <= std.math.maxInt(u32));

    for (declaring_words) |word| {
        if (std.mem.startsWith(u8, line, word)) return true;
    }

    return false;
}

fn droppable(kind: Kind) bool {
    if (!kind.is_token()) return false;

    return switch (kind) {
        .comma, .paren_close, .paren_open, .semicolon => true,
        else => false,
    };
}

fn expect_containing(case: *const ContainsCase) !void {
    const gpa = std.testing.allocator;

    assert(case.source.len > 0);
    assert(case.needle.len > 0);

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format(case.source, &out);

    const formatted = out.const_slice();
    const contained = std.mem.find(u8, formatted, case.needle) != null;

    try require(contained, "{s}", .{formatted});
}

fn expect_formatted(case: *const FormatCase) !void {
    const gpa = std.testing.allocator;

    assert(case.source.len > 0);
    assert(case.wanted.len > 0);

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format(case.source, &out);
    try std.testing.expectEqualStrings(case.wanted, out.const_slice());

    var again: Buffer = try .init(gpa, out_bytes_max);
    defer again.deinit(gpa);

    try held.format(case.wanted, &again);
    try std.testing.expectEqualStrings(case.wanted, again.const_slice());
}

fn expect_kinds(
    arena: std.mem.Allocator,
    held: *Held,
    fixture: *const Fixture,
    formatted: []const u8,
) !void {
    assert(formatted.len <= std.math.maxInt(u32));

    const before = try held.kinds(arena, fixture.source);
    const after = try held.kinds(arena, formatted);
    const head_before = try held.kinds(arena, fixture.source[0..imports_end(fixture.source)]);
    const head_after = try held.kinds(arena, formatted[0..imports_end(formatted)]);
    const split_before: u32 = @intCast((try sequenced(arena, before[0..head_before.len])).len);
    const split_after: u32 = @intCast((try sequenced(arena, after[0..head_after.len])).len);
    const order_before = try sequenced(arena, before);
    const order_after = try sequenced(arena, after);
    const settled_before = try settled(Kind, arena, order_before, split_before, kind_less_than);
    const settled_after = try settled(Kind, arena, order_after, split_after, kind_less_than);

    assert(settled_before.len <= before.len);
    assert(settled_after.len <= after.len);

    const same = std.mem.eql(Kind, settled_before, settled_after);

    if (!same) std.debug.print("{s} lost or gained a token\n", .{fixture.name});

    try std.testing.expectEqualSlices(Kind, settled_before, settled_after);

    const comments_kept = comments_of(before) == comments_of(after);

    try require(comments_kept, "{s} lost or gained a comment", .{fixture.name});
}

fn expect_settled_words(
    arena: std.mem.Allocator,
    held: *Held,
    fixture: *const Fixture,
    formatted: []const u8,
) !void {
    assert(formatted.len <= std.math.maxInt(u32));

    const before = try held.words(arena, fixture.source);
    const after = try held.words(arena, formatted);
    const head_before = try held.words(arena, fixture.source[0..imports_end(fixture.source)]);
    const head_after = try held.words(arena, formatted[0..imports_end(formatted)]);
    const split_before: u32 = @intCast(head_before.len);
    const split_after: u32 = @intCast(head_after.len);
    const settled_before = try settled([]const u8, arena, before, split_before, word_less_than);
    const settled_after = try settled([]const u8, arena, after, split_after, word_less_than);
    const message = "split, joined, lost, or gained a word";

    assert(settled_before.len == before.len);
    assert(settled_after.len == after.len);

    try expect_words(message, &.{
        .name = fixture.name,
        .before = settled_before,
        .after = settled_after,
    });
}

fn expect_sorted_comments(
    arena: std.mem.Allocator,
    held: *Held,
    fixture: *const Fixture,
    once: []const u8,
) !void {
    assert(once.len <= std.math.maxInt(u32));

    const before = try held.comments(arena, fixture.source);
    const after = try held.comments(arena, once);
    const before_count: u32 = @intCast(before.len);
    const after_count: u32 = @intCast(after.len);
    const sorted_before = try settled([]const u8, arena, before, before_count, word_less_than);
    const sorted_after = try settled([]const u8, arena, after, after_count, word_less_than);
    const joined_before = try std.mem.join(arena, " ", sorted_before);
    const joined_after = try std.mem.join(arena, " ", sorted_after);

    assert(sorted_before.len == before.len);
    assert(sorted_after.len == after.len);

    try expect_text("lost a comment", &.{
        .name = fixture.name,
        .expected = joined_before,
        .actual = joined_after,
    });
}

fn expect_stable_containing(case: *const ContainsCase) !void {
    const gpa = std.testing.allocator;

    assert(case.source.len > 0);
    assert(case.needle.len > 0);

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.held.format(case.source, &twice.first);

    const once = twice.first.const_slice();
    const contained = std.mem.find(u8, once, case.needle) != null;

    try require(contained, "{s}", .{once});
    try twice.held.format(once, &twice.second);
    try std.testing.expectEqualStrings(once, twice.second.const_slice());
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

fn expect_words(comptime message: []const u8, check: *const WordCheck) !void {
    comptime assert(message.len > 0);
    assert(check.name.len > 0);
    assert(check.before.len <= std.math.maxInt(u32));
    assert(check.after.len <= std.math.maxInt(u32));

    const shared = @min(check.before.len, check.after.len);

    assert(shared <= check.before.len);

    for (0..shared) |index| {
        if (std.mem.eql(u8, check.before[index], check.after[index])) continue;

        const changed = "{s} " ++ message ++ ": word {d} `{s}` became `{s}`\n";

        std.debug.print(changed, .{ check.name, index, check.before[index], check.after[index] });

        return error.TestUnexpectedResult;
    }

    try require(
        check.before.len == check.after.len,
        "{s} " ++ message ++ ": {d} words became {d}",
        .{ check.name, check.before.len, check.after.len },
    );
}

fn fixture_less_than(context: void, left: Fixture, right: Fixture) bool {
    _ = context;

    assert(left.name.len > 0);
    assert(right.name.len > 0);

    return std.mem.lessThan(u8, left.name, right.name);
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

fn imports_end(source: []const u8) usize {
    assert(source.len <= std.math.maxInt(u32));

    var lines = std.mem.splitScalar(u8, source, '\n');
    var offset: usize = 0;

    for (0..source.len + 1) |_| {
        const line = lines.next() orelse break;
        if (declares(line)) return offset;

        offset += line.len + 1;
    }

    assert(offset == source.len + 1);

    return source.len;
}

fn kept(arena: std.mem.Allocator, kinds: *const KindPair) !bool {
    assert(kinds.before.len <= std.math.maxInt(u32));
    assert(kinds.after.len <= std.math.maxInt(u32));

    const held = try sequenced(arena, kinds.before);
    const printing = try sequenced(arena, kinds.after);
    var printed: usize = 0;
    var source: usize = 0;

    for (0..held.len) |_| {
        if (printed == printing.len) break;

        if (held[source] == printing[printed]) {
            printed += 1;
            source += 1;

            continue;
        }

        if (!droppable(held[source])) return false;

        source += 1;
    }

    for (held[source..]) |kind| {
        if (!droppable(kind)) break;

        source += 1;
    }

    assert(source <= held.len);
    assert(printed <= printing.len);

    return source == held.len and printed == printing.len;
}

fn kind_less_than(context: void, left: Kind, right: Kind) bool {
    _ = context;

    assert(left.is_token());
    assert(right.is_token());

    return @backingInt(left) < @backingInt(right);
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

fn lines_of(bytes: []const u8, range: LineRange) []const u8 {
    assert(range.first <= range.last);
    assert(bytes.len <= std.math.maxInt(u32));

    var line: u32 = 0;
    var start: usize = 0;
    var end: usize = bytes.len;

    for (bytes, 0..) |byte, offset| {
        if (byte != '\n') continue;

        line += 1;

        if (line == range.first) start = offset + 1;

        if (line == range.last + 1) {
            end = offset + 1;

            break;
        }
    }

    assert(start <= end);

    return bytes[start..end];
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

fn comments_of(kinds: []const Kind) usize {
    assert(kinds.len <= std.math.maxInt(u32));

    var count: usize = 0;

    for (kinds) |kind| {
        if (kind == .comment) count += 1;
    }

    assert(count <= kinds.len);

    return count;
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

fn outcome_name(result: HeldError!void) []const u8 {
    result catch |err| return @errorName(err);

    return "complete";
}

fn require(condition: bool, comptime format: []const u8, arguments: anytype) !void {
    comptime assert(format.len > 0);
    comptime assert(@typeInfo(@TypeOf(arguments)) == .@"struct");

    if (condition) return;

    std.debug.print(format ++ "\n", arguments);

    return error.TestUnexpectedResult;
}

fn sequenced(arena: std.mem.Allocator, kinds: []const Kind) ![]const Kind {
    assert(kinds.len <= std.math.maxInt(u32));

    var listed: std.ArrayList(Kind) = try .initCapacity(arena, kinds.len);

    for (kinds) |kind| {
        if (kind == .comment) continue;

        listed.appendAssumeCapacity(kind);
    }

    assert(listed.items.len <= kinds.len);
    assert(listed.capacity >= kinds.len);

    return listed.items;
}

fn settled(
    comptime T: type,
    arena: std.mem.Allocator,
    items: []const T,
    split: u32,
    comptime less_than: fn (void, T, T) bool,
) ![]const T {
    assert(items.len <= std.math.maxInt(u32));
    assert(split < std.math.maxInt(u32));

    const bound = @min(@as(usize, split), items.len);
    const sorted = try arena.dupe(T, items);

    std.mem.sort(T, sorted[0..bound], {}, less_than);

    assert(sorted.len == items.len);
    assert(bound <= sorted.len);

    return sorted;
}

fn word_less_than(context: void, left: []const u8, right: []const u8) bool {
    _ = context;

    assert(left.len > 0);
    assert(right.len > 0);

    return std.mem.lessThan(u8, left, right);
}

fn word_of(token: Token, source: []const u8) []const u8 {
    assert(token.length > 0);
    assert(token.end() <= source.len);

    if (token.kind == .string) return "<string>";
    return token.text(source);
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

test "formatting formatted output changes nothing" {
    const gpa = std.testing.allocator;
    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |fixture| {
        const first = twice.held.format(fixture.source, &twice.first);

        try require(is_complete(first), "{s}", .{fixture.name});

        const once = twice.first.const_slice();
        const second = twice.held.format(once, &twice.second);

        try require(is_complete(second), "{s}", .{fixture.name});
        try expect_text("is not idempotent", &.{
            .name = fixture.name,
            .expected = once,
            .actual = twice.second.const_slice(),
        });
    }
}

test "formatting keeps every token it was given" {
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

    for (found.items) |*fixture| {
        try held.format(fixture.source, &out);

        _ = arena.reset(.retain_capacity);

        try expect_kinds(arena.allocator(), &held, fixture, out.const_slice());
    }
}

test "formatting keeps every comment it was given" {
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
        try held.format(fixture.source, &out);

        _ = arena.reset(.retain_capacity);

        const before = try held.comments(arena.allocator(), fixture.source);
        const after = try held.comments(arena.allocator(), out.const_slice());

        try expect_words("lost a comment", &.{
            .name = fixture.name,
            .before = before,
            .after = after,
        });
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
        try held.format(fixture.source, &out);
        try write_under(&.{ .root = root, .name = fixture.name }, out.const_slice());
    }
}

test "the formatted output matches the oracle modulo residue" {
    const gpa = std.testing.allocator;
    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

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

        try held.format(fixture.source, &out);

        const golden = try read_under(gpa, &.{ .root = golden_root, .name = fixture.name });
        defer gpa.free(golden);

        const message = "diverges from gofmt and no residue row names it";

        try expect_text(message, &.{
            .name = fixture.name,
            .expected = golden,
            .actual = out.const_slice(),
        });

        compared += 1;
    }

    try require(
        compared >= floor.fixture_format_go,
        "the Go fixtures lost a formatting: {d} compared, floor {d}",
        .{ compared, floor.fixture_format_go },
    );
}

test "every residue row names a fixture that diverges" {
    const gpa = std.testing.allocator;
    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    for (carried.fixtures.items) |name| {
        const source = try read_under(gpa, &.{ .root = fixture_root, .name = name });
        defer gpa.free(source);

        try held.format(source, &out);

        const golden = try read_under(gpa, &.{ .root = golden_root, .name = name });
        defer gpa.free(golden);

        const diverged = !std.mem.eql(u8, out.const_slice(), golden);

        try require(diverged, "{s} matches gofmt and needs no residue row", .{name});
    }
}

test "a file that does not parse is refused" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try std.testing.expectError(error.SourceInvalid, held.format("func f( {\n", &out));
    try std.testing.expect(out.empty());
}

test "a source that never closes a string or a comment is refused" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "package packa/*iex",
        "package fixtUre/* ",
        "package p\n\nfunc f() {\n\ts := \"open\n}\n",
    };

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    for (sources) |source| {
        const outcome = held.format(source, &out);

        try require(is_refused(outcome), "{s} for \"{s}\"", .{ outcome_name(outcome), source });
    }
}

test "alignment leaves a block comment the text it was given" {
    const gpa = std.testing.allocator;

    const source = "package p\n\n" ++
        "func f() {\n" ++
        "\t/* 0 = block */\n" ++
        "\t/* 8 = stream */\n" ++
        "\ta := 1\n" ++
        "\tbb := 2\n" ++
        "}\n";

    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format(source, &out);

    const before = try held.comments(arena.allocator(), source);
    const after = try held.comments(arena.allocator(), out.const_slice());

    try std.testing.expectEqualDeep(before, after);
}

test "alignment leaves the bytes of a raw string alone" {
    const source = "package i\n\n" ++
        "func run() {\n" ++
        "\ttext := `n*/\n" ++
        "\t_ =\n" ++
        "\t=  =_ =`\n" ++
        "}\n";

    try expect_containing(&.{ .source = source, .needle = "`n*/\n\t_ =\n\t=  =_ =`" });
}

test "a quoted backtick does not open a raw string for alignment" {
    const source = "package i\n\n" ++
        "var (\n" ++
        "\ttick = \"`\"\n" ++
        "\tone = 1\n" ++
        "\tlonger = 2\n" ++
        ")\n";

    try expect_stable_containing(&.{ .source = source, .needle = "one    = 1" });
}

test "a comment above an empty statement stays on its own line" {
    const source = "package p\n\n" ++
        "func f() {\n" ++
        "\tx := 1 // c\n" ++
        "\t;\n" ++
        "\t_ = x\n" ++
        "}\n";

    try expect_stable_containing(&.{ .source = source, .needle = "\tx := 1 // c\n" });
}

test "a blank line between the comments of an otherwise empty body is kept" {
    const source = "package p\n\n" ++
        "func f() {\n" ++
        "\t// a\n\n" ++
        "\t// b\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a channel arrow beside a unary minus formats twice" {
    const gpa = std.testing.allocator;
    const sources = [_][]const u8{ "package i\nfunc {m<--l:}", "package i\nfunc {m<--\nn:}" };
    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    for (sources) |source| {
        twice.held.format(source, &twice.first) catch |err| switch (err) {
            error.DepthExceeded, error.OutputExhausted, error.Truncated => return err,
            error.SourceInvalid => continue,
        };

        const once = twice.first.const_slice();
        const second = twice.held.format(once, &twice.second);

        try require(is_complete(second), "{s}", .{once});
        try std.testing.expectEqualStrings(once, twice.second.const_slice());
    }
}

test "a channel send keeps its unary minus apart" {
    const source = "package i\n\n" ++
        "func run(c chan int, x int) {\n" ++
        "\tc <--x\n" ++
        "}\n";

    try expect_containing(&.{ .source = source, .needle = "c <- -x" });
}

test "a range reads back the lines it names" {
    const gpa = std.testing.allocator;
    const source = "package main\n\nfunc f() {\nx := 1\n_ = x\n}\n";
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var whole: Buffer = try .init(gpa, out_bytes_max);
    defer whole.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format(source, &whole);

    const formatted = whole.const_slice();
    const span = try held.range(source, .{ .first = 1, .last = 2 }, &out);

    try std.testing.expectEqualStrings(formatted, out.const_slice());
    try std.testing.expectEqualStrings(
        lines_of(formatted, .{ .first = 1, .last = 2 }),
        span.text(out.const_slice()),
    );
}

test "the three relations hold over the corpus" {
    const gpa = std.testing.allocator;
    const root = corpus.named(.root) orelse return error.SkipZigTest;
    var files = try corpus.collect(gpa, root, source_bytes_max, corpus_selected);
    defer files.deinit(gpa);

    var residue = try oracle.residue_of(
        gpa,
        residue_relations_name,
        &residue_relations_categories,
    );

    defer residue.deinit(gpa);

    var tally: RelationsWorker.Tally = .{};

    try stripe.run(RelationsWorker, gpa, &.{ .residue = &residue }, files.slice(), &tally);
    try std.testing.expectEqual(residue.fixtures.items.len, tally.settling);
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

    for (found.items) |*fixture| {
        try held.format(fixture.source, &out);

        _ = arena.reset(.retain_capacity);

        try expect_settled_words(arena.allocator(), &held, fixture, out.const_slice());
    }
}

test "a field comment takes no column of its own" {
    const source = "package p\n\n" ++
        "type T struct {\n" ++
        "\tA int `x` // a\n" ++
        "\tBcd string // b\n" ++
        "\tEf bool `yy` // e\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "type T struct {\n" ++
        "\tA   int    `x` // a\n" ++
        "\tBcd string // b\n" ++
        "\tEf  bool   `yy` // e\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a field type takes a column only where a cell stands past it" {
    const source = "package p\n\n" ++
        "type A struct {\n" ++
        "\tA int\n" ++
        "\tBcd string\n" ++
        "}\n\n" ++
        "type B struct {\n" ++
        "\tA int // a\n" ++
        "\tBcd string // b\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "type A struct {\n" ++
        "\tA   int\n" ++
        "\tBcd string\n" ++
        "}\n\n" ++
        "type B struct {\n" ++
        "\tA   int    // a\n" ++
        "\tBcd string // b\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a statement that reads like a field takes no type column" {
    const source = "package p\n\n" ++
        "func f() {\n" ++
        "\tline1 := \"one\"\n" ++
        "\trestData := \"two\"\n" ++
        "\tuse(line1 + \"lib\" + restData)\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "an operator that would glue into a longer one keeps its blanks" {
    const source = "package p\n\n" ++
        "func f(x, y, z int) {\n" ++
        "\tif x & ^(y|z) != 0 {\n" ++
        "\t}\n" ++
        "\t_ = x&y + z\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a comment under a continuation stands where the source put it" {
    const source = "package p\n\n" ++
        "const q = \"\" +\n" ++
        "\t\"a\" +\n" ++
        "\t\"\"\n" ++
        "\t// the run's own remark\n\n" ++
        "func f() {\n" ++
        "\tskip := 1 +\n" ++
        "\t\t2 +\n" ++
        "\t\t3\n" ++
        "\t// the statement's remark\n" ++
        "\tskip += 4\n" ++
        "\theld := 1 +\n" ++
        "\t\t2\n" ++
        "\t\t// the run's own remark\n" ++
        "\theld += 3\n" ++
        "\t_ = held\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = source });
}

test "a spec group gives its type a column of its own" {
    const source = "package p\n\n" ++
        "const (\n" ++
        "RecvDir ChanDir = 1 << iota // one\n" ++
        "SendDir // two\n" ++
        "BothDir = RecvDir | SendDir // three\n" ++
        ")\n";

    const wanted = "package p\n\n" ++
        "const (\n" ++
        "\tRecvDir ChanDir             = 1 << iota // one\n" ++
        "\tSendDir                                 // two\n" ++
        "\tBothDir = RecvDir | SendDir             // three\n" ++
        ")\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a spec whose comment is a block comment holds the name column open" {
    const source = "package p\n\n" ++
        "const (\n" ++
        "C_NONE = iota\n" ++
        "C_REGP /* even gpr pair */\n" ++
        "C_LONGNAME /* long */\n" ++
        ")\n";

    const wanted = "package p\n\n" ++
        "const (\n" ++
        "\tC_NONE     = iota\n" ++
        "\tC_REGP     /* even gpr pair */\n" ++
        "\tC_LONGNAME /* long */\n" ++
        ")\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a line of two elements takes the key column and ends the run" {
    const source = "package p\n\n" ++
        "var x = T{\n" ++
        "Name: \"a\",\n" ++
        "Mode: 0644,\n" ++
        "Uid: 1000, Gid: 1000,\n" ++
        "Uname: \"b\",\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "var x = T{\n" ++
        "\tName: \"a\",\n" ++
        "\tMode: 0644,\n" ++
        "\tUid:  1000, Gid: 1000,\n" ++
        "\tUname: \"b\",\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a line that closes the literal it stands in still holds a key" {
    const source = "package p\n\n" ++
        "var z = Dialer{\n" ++
        "KeepAlive: def,\n" ++
        "KeepAliveConfig: cfg}\n";

    const wanted = "package p\n\n" ++
        "var z = Dialer{\n" ++
        "\tKeepAlive:       def,\n" ++
        "\tKeepAliveConfig: cfg}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment column ends at the element that spells its own lines" {
    const source = "package p\n\n" ++
        "var decoders = []decoder{\n" ++
        "func(b *buffer) error { return decodeA(b) }, // one\n" ++
        "func(b *buffer) error { return decodeBB(b) }, // two\n" ++
        "func(b *buffer) error { // three spans lines\n" ++
        "return nil\n" ++
        "},\n" ++
        "}\n\n" ++
        "func f(edit E, src string) {\n" ++
        "if edit.Start > 0 && src[edit.Start-1] != 'x' || // not at line start\n" ++
        "edit.End > 0 && src[edit.End-1] != 'y' { // partial insert\n" ++
        "goto expand // slow path\n" ++
        "}\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "var decoders = []decoder{\n" ++
        "\tfunc(b *buffer) error { return decodeA(b) },  // one\n" ++
        "\tfunc(b *buffer) error { return decodeBB(b) }, // two\n" ++
        "\tfunc(b *buffer) error { // three spans lines\n" ++
        "\t\treturn nil\n" ++
        "\t},\n" ++
        "}\n\n" ++
        "func f(edit E, src string) {\n" ++
        "\tif edit.Start > 0 && src[edit.Start-1] != 'x' || // not at line start\n" ++
        "\t\tedit.End > 0 && src[edit.End-1] != 'y' { // partial insert\n" ++
        "\t\tgoto expand // slow path\n" ++
        "\t}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a spec group reads its binary operators at the declarations own depth" {
    const source = "package p\n\n" ++
        "const (\n" ++
        "lineBits, lineMax = 20, 1<<lineBits - 2\n" ++
        "_, _ uint64 = 2 * iota, 1 << iota\n" ++
        ")\n";

    const wanted = "package p\n\n" ++
        "const (\n" ++
        "\tlineBits, lineMax        = 20, 1<<lineBits - 2\n" ++
        "\t_, _              uint64 = 2 * iota, 1 << iota\n" ++
        ")\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a doc comment writes its indented run as a block of its own" {
    const source = "package p\n\n" ++
        "//Doc says what f does.\n" ++
        "//\n" ++
        "// ParamFlags\n" ++
        "//   0 ParamFeedsIfOrSwitch\n" ++
        "// <endpropsdump>\n" ++
        "func f() {}\n\n" ++
        "// Held is a value.\n" ++
        "//   - a list item the printer lays out itself\n" ++
        "//   - a second item\n" ++
        "var Held = 1\n\n" ++
        "//go:noinline\n" ++
        "func g() {}\n";

    const wanted = "package p\n\n" ++
        "// Doc says what f does.\n" ++
        "//\n" ++
        "// ParamFlags\n" ++
        "//\n" ++
        "//\t0 ParamFeedsIfOrSwitch\n" ++
        "//\n" ++
        "// <endpropsdump>\n" ++
        "func f() {}\n\n" ++
        "// Held is a value.\n" ++
        "//   - a list item the printer lays out itself\n" ++
        "//   - a second item\n" ++
        "var Held = 1\n\n" ++
        "//go:noinline\n" ++
        "func g() {}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a field name spelled outside ascii still opens a column" {
    const source = "package p\n\n" ++
        "type parameters struct {\n" ++
        "k, l int // dimensions of A\n" ++
        "\xCE\xB7 int // bound for secret coefficients\n" ++
        "\xCE\xB31 int // log of gamma\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "type parameters struct {\n" ++
        "\tk, l int // dimensions of A\n" ++
        "\t\xCE\xB7    int // bound for secret coefficients\n" ++
        "\t\xCE\xB31   int // log of gamma\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a line of two elements takes the comment column and ends the run" {
    const source = "package p\n\n" ++
        "var der = []byte{\n" ++
        "0x30, 6, // SEQUENCE\n" ++
        "0x02, 1, // INTEGER, 1 byte\n" ++
        "0xff, // -1\n" ++
        "0x02, 1, // INTEGER, 1 byte\n" ++
        "3,\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "var der = []byte{\n" ++
        "\t0x30, 6, // SEQUENCE\n" ++
        "\t0x02, 1, // INTEGER, 1 byte\n" ++
        "\t0xff,    // -1\n" ++
        "\t0x02, 1, // INTEGER, 1 byte\n" ++
        "\t3,\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a key run is ranked by the width of the key rather than its column" {
    const source = "package p\n\n" ++
        "func f() {\n" ++
        "want := map[string]int{\n" ++
        "\"Package path: \" + mainPkgPath + \"/dep\": 0,\n" ++
        "\"Func: Dep1\": 0,\n" ++
        "\"Func: PDep\": 0,\n" ++
        "}\n" ++
        "_ = want\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "func f() {\n" ++
        "\twant := map[string]int{\n" ++
        "\t\t\"Package path: \" + mainPkgPath + \"/dep\": 0,\n" ++
        "\t\t\"Func: Dep1\":                            0,\n" ++
        "\t\t\"Func: PDep\":                            0,\n" ++
        "\t}\n" ++
        "\t_ = want\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a body brace column reads through a signatures block comment" {
    const source = "package p\n\n" ++
        "func (T1) m /* ERROR \"already declared\" */ () {}\n" ++
        "func (T2) m(io.Writer) {}\n";

    const wanted = "package p\n\n" ++
        "func (T1) m /* ERROR \"already declared\" */ () {}\n" ++
        "func (T2) m(io.Writer)                        {}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an embedded field holds its tag in a column of its own" {
    const source = "package p\n\n" ++
        "type LayerOne struct {\n" ++
        "Value *float64 `xml:\"value,omitempty\"`\n" ++
        "*LayerTwo `xml:\",omitempty\"`\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "type LayerOne struct {\n" ++
        "\tValue     *float64 `xml:\"value,omitempty\"`\n" ++
        "\t*LayerTwo `xml:\",omitempty\"`\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a body of one member stays on the line the source wrote it on" {
    const source = "package p\n\n" ++
        "type A interface{ M() }\n" ++
        "type B interface{ M(); N() }\n" ++
        "type C struct{ x int }\n" ++
        "type D struct{}\n" ++
        "type E struct{ x int /* c */ }\n" ++
        "type F interface{ *P | []P | chan P | map[string]P }\n" ++
        "type G interface{ *P | []P | chan P }\n" ++
        "type H struct{ abcdefghij int; }\n" ++
        "type I struct{ aaaaaaaaaaaaaaaaaaaaaaaaaaaa int }\n";

    const wanted = "package p\n\n" ++
        "type A interface{ M() }\n" ++
        "type B interface {\n" ++
        "\tM()\n" ++
        "\tN()\n" ++
        "}\n" ++
        "type C struct{ x int }\n" ++
        "type D struct{}\n" ++
        "type E struct {\n" ++
        "\tx int /* c */\n" ++
        "}\n" ++
        "type F interface {\n" ++
        "\t*P | []P | chan P | map[string]P\n" ++
        "}\n" ++
        "type G interface{ *P | []P | chan P }\n" ++
        "type H struct{ abcdefghij int }\n" ++
        "type I struct{ aaaaaaaaaaaaaaaaaaaaaaaaaaaa int }\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a block comment closes up against the separator and the close past it" {
    const source = "package p\n\n" ++
        "func f() {\n" ++
        "_ = append(nil /* one */ , s)\n" ++
        "_ = T{ /* two */ }\n" ++
        "_ = T{a, b /* three */ }\n" ++
        "_ = g(a /* four */ )\n" ++
        "_ = h( /* five */ )\n" ++
        "x = y /* six */ * 10\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "func f() {\n" ++
        "\t_ = append(nil /* one */, s)\n" ++
        "\t_ = T{ /* two */ }\n" ++
        "\t_ = T{a, b /* three */}\n" ++
        "\t_ = g(a /* four */)\n" ++
        "\t_ = h( /* five */ )\n" ++
        "\tx = y /* six */ * 10\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a files build constraints are written from the expression they spell" {
    const source = "// Package doc.\n\n" ++
        "//go:build linux && go1.2 || windows\n" ++
        "// +build !bad\n" ++
        "// +build !worse\n\n" ++
        "package p\n";

    const wanted = "// Package doc.\n\n" ++
        "//go:build (linux && go1.2) || windows\n" ++
        "// +build linux,go1.2 windows\n\n" ++
        "package p\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a key run ends above a value that spells its own lines" {
    const source = "package p\n\n" ++
        "var held = &command{\n" ++
        "UsageLine: \"one two\",\n" ++
        "Short: \"short text\",\n" ++
        "Long: `first line\n" ++
        "second line\n" ++
        "`,\n" ++
        "Name: \"n\",\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "var held = &command{\n" ++
        "\tUsageLine: \"one two\",\n" ++
        "\tShort:     \"short text\",\n" ++
        "\tLong: `first line\n" ++
        "second line\n" ++
        "`,\n" ++
        "\tName: \"n\",\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a line directive the source began at column zero keeps that column" {
    const source = "package p\n\n" ++
        "func main() {\n" ++
        "if flag {\n" ++
        "//line fmthello.go:999\n" ++
        "x()\n" ++
        "//go:noinline\n" ++
        "y()\n" ++
        "}\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "func main() {\n" ++
        "\tif flag {\n" ++
        "//line fmthello.go:999\n" ++
        "\t\tx()\n" ++
        "\t\t//go:noinline\n" ++
        "\t\ty()\n" ++
        "\t}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a line directive the source indented takes the blocks own column" {
    const source = "package p\n\n" ++
        "func main() {\n" ++
        "if flag {\n" ++
        "\t\t//line a.go:9\n" ++
        "x()\n" ++
        "}\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "func main() {\n" ++
        "\tif flag {\n" ++
        "\t\t//line a.go:9\n" ++
        "\t\tx()\n" ++
        "\t}\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a keyword takes the blank a parenthesis past it owes" {
    const source = "package p\n\n" ++
        "const(\n" ++
        "\tA = 1\n" ++
        ")\n\n" ++
        "func f() int { return(1) }\n\n" ++
        "type _ interface {\n" ++
        "\tfunc(int) int\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "const (\n" ++
        "\tA = 1\n" ++
        ")\n\n" ++
        "func f() int { return (1) }\n\n" ++
        "type _ interface {\n" ++
        "\tfunc(int) int\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a body brace takes the blank a comment ahead of it leaves" {
    const source = "package p\n\n" ++
        "func a() int { return 0 /* c */}\n\n" ++
        "func b() { g(1 /* c */) }\n";

    const wanted = "package p\n\n" ++
        "func a() int { return 0 /* c */ }\n\n" ++
        "func b() { g(1 /* c */) }\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a signature word inside a bracket hugs its own parenthesis" {
    const source = "package p\n\n" ++
        "type _ interface {\n" ++
        "\tfunc()\n" ++
        "}\n\n" ++
        "func (t T) m() int { return 0 }\n";

    const wanted = "package p\n\n" ++
        "type _ interface {\n" ++
        "\tfunc()\n" ++
        "}\n\n" ++
        "func (t T) m() int { return 0 }\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a close standing ahead of an open takes no blank from it" {
    const source = "package p\n\n" ++
        "func a[P any] (x P) P { return x }\n\n" ++
        "var u = struct{ a int } {a: 1}\n";

    const wanted = "package p\n\n" ++
        "func a[P any](x P) P { return x }\n\n" ++
        "var u = struct{ a int }{a: 1}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment reached across a specs own column stands against the name" {
    const source = "package p\n\n" ++
        "type (\n" ++
        "\tT0 int\n" ++
        "\tT1 /* note */ T1\n" ++
        ")\n\n" ++
        "const (\n" ++
        "\tC1 /* note */\n" ++
        ")\n";

    const wanted = "package p\n\n" ++
        "type (\n" ++
        "\tT0 int\n" ++
        "\tT1/* note */ T1\n" ++
        ")\n\n" ++
        "const (\n" ++
        "\tC1 /* note */\n" ++
        ")\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "default options still indent go with tabs" {
    const gpa = std.testing.allocator;
    const source = "package p\nfunc f() {\ng()\n}\n";
    const wanted = "package p\n\nfunc f() {\n\tg()\n}\n";
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    try held.classified(source);

    const outcome = held.parsed(source);

    const input: Input = .{
        .options = Options.default,
        .outcome = outcome,
        .raw = held.raw.const_slice(),
        .source = source,
        .tokens = held.tokens.slice(),
        .tree = &held.tree,
    };

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.formatter.format(&input, &out);
    try std.testing.expectEqualStrings(wanted, out.const_slice());
}

test "broken lists, returns, unary comments, and broken operands keep gofmt indentation" {
    const source = "package p\n\n" ++
        "func lists() {\n" ++
        "\t_ = g(\n" ++
        "\t\ta,\n" ++
        "\t\tb) + h(\n" ++
        "\t\tc,\n" ++
        "\t\td)\n" ++
        "}\n\n" ++
        "func returns() (int, int) {\n" ++
        "\treturn 1,\n" ++
        "\t\t2\n" ++
        "}\n\n" ++
        "func returns_calls() (int, int) {\n" ++
        "\treturn h(\n" ++
        "\t\t1,\n" ++
        "\t), h(\n" ++
        "\t\t2,\n" ++
        "\t)\n" ++
        "}\n\n" ++
        "func unaries() {\n" ++
        "\t_ = ! // c\n" ++
        "\t\ta\n" ++
        "\t_ = & // c\n" ++
        "\t\ta\n" ++
        "}\n\n" ++
        "func operands() {\n" ++
        "\t_ = (a +\n" ++
        "\t\tb) +\n" ++
        "\t\tc\n" ++
        "\tg(h(\n" ++
        "\t\ta,\n" ++
        "\t), b)\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "func lists() {\n" ++
        "\t_ = g(\n" ++
        "\t\ta,\n" ++
        "\t\tb) + h(\n" ++
        "\t\tc,\n" ++
        "\t\td)\n" ++
        "}\n\n" ++
        "func returns() (int, int) {\n" ++
        "\treturn 1,\n" ++
        "\t\t2\n" ++
        "}\n\n" ++
        "func returns_calls() (int, int) {\n" ++
        "\treturn h(\n" ++
        "\t\t\t1,\n" ++
        "\t\t), h(\n" ++
        "\t\t\t2,\n" ++
        "\t\t)\n" ++
        "}\n\n" ++
        "func unaries() {\n" ++
        "\t_ = ! // c\n" ++
        "\ta\n" ++
        "\t_ = & // c\n" ++
        "\ta\n" ++
        "}\n\n" ++
        "func operands() {\n" ++
        "\t_ = (a +\n" ++
        "\t\tb) +\n" ++
        "\t\tc\n" ++
        "\tg(h(\n" ++
        "\t\ta,\n" ++
        "\t), b)\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "function type conversions are wrapped in parentheses" {
    const source = "package p\n\n" ++
        "var f0 = func() int(f)\n" ++
        "var f1 = func(int) (int)(f)\n" ++
        "var f2 = func() chan int(x)\n" ++
        "var f3 = func() int /* c */ (f)\n";

    const wanted = "package p\n\n" ++
        "var f0 = (func() int)(f)\n" ++
        "var f1 = (func(int) int)(f)\n" ++
        "var f2 = (func() chan int)(x)\n" ++
        "var f3 = (func() int) /* c */ (f)\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "line breaks gofmt drops after equals, keywords, unary ops, and brackets are joined" {
    const source = "package p\n\n" ++
        "var s =\n\t`raw`\n" ++
        "const c =\n1\n" ++
        "var a, b =\n1, 2\n" ++
        "var i uint64 =\na +\nb\n" ++
        "var d = // c\n\t1\n" ++
        "type T struct\n{}\n" ++
        "func\nf() {\n" ++
        "\tgo\n\tg()\n" ++
        "\tdefer\n\tg()\n" ++
        "\tx := &\n\ty\n" ++
        "\tz := *\n\tp\n" ++
        "\t_ = a[\n\ti]\n" ++
        "\t_ = a[i:\n\tj]\n" ++
        "\t_ = T[\n\tint]{}\n" ++
        "\t_ = y.(\n\tT)\n" ++
        "\t_ = (\n\ty)\n" ++
        "\t_ = map[\n\tint]int{}\n" ++
        "\t_ = [\n\t2]int{}\n" ++
        "\tif true {\n\t} else\n\t{\n\t}\n" ++
        "\t_, _ = x, z\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "var s = `raw`\n\n" ++
        "const c = 1\n\n" ++
        "var a, b = 1, 2\n" ++
        "var i uint64 = a +\n\tb\n" ++
        "var d = // c\n1\n\n" ++
        "type T struct{}\n\n" ++
        "func f() {\n" ++
        "\tgo g()\n" ++
        "\tdefer g()\n" ++
        "\tx := &y\n" ++
        "\tz := *p\n" ++
        "\t_ = a[i]\n" ++
        "\t_ = a[i:j]\n" ++
        "\t_ = T[int]{}\n" ++
        "\t_ = y.(T)\n" ++
        "\t_ = (y)\n" ++
        "\t_ = map[int]int{}\n" ++
        "\t_ = [2]int{}\n" ++
        "\tif true {\n" ++
        "\t} else {\n" ++
        "\t}\n" ++
        "\t_, _ = x, z\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "punctuation spacing, ellipsis, receive channels, and doubled operators match gofmt" {
    const source = "package p\n\n" ++
        "var c <- chan int\n" ++
        "type T <-chan int\n" ++
        "var s [] <-chan int\n" ++
        "type F func(... int)\n" ++
        "var ar = [...] int{1}\n" ++
        "func f1(a ...int) { g(a ...) }\n" ++
        "func f2(b...int) { g(f() ...) }\n" ++
        "func f3(c ... int) { g(c...) }\n" ++
        "func ops(c chan int, d chan int) {\n" ++
        "\t_ = f() .x\n" ++
        "\t_ = a[0] .x\n" ++
        "\t_ = T{} .x\n" ++
        "\t_ = f() [0]\n" ++
        "\t_ = f() ()\n" ++
        "\t_ = (*T) (x)\n" ++
        "\t_ = a. (T)\n" ++
        "\t_ = s[len(x) :]\n" ++
        "\t_ = s[1: -1]\n" ++
        "\t_ = s[: +copy(a, b)]\n" ++
        "\t_ = T{f() : 1}\n" ++
        "\ta[i] ++\n" ++
        "\tvar p [] *T\n" ++
        "\tvar m map[string] *Box\n" ++
        "\tvar fn = []func(int) {f}\n" ++
        "\t_ = a**b\n" ++
        "\t_ = y^^z\n" ++
        "\t_ = a***b\n" ++
        "\tc<-<-d\n" ++
        "\tvar ch chan<-<-chan int\n" ++
        "\tvar pp **int\n" ++
        "\t_, _, _, _, _ = p, m, fn, ch, pp\n" ++
        "}\n";

    const wanted = "package p\n\n" ++
        "var c <-chan int\n\n" ++
        "type T <-chan int\n\n" ++
        "var s []<-chan int\n\n" ++
        "type F func(...int)\n\n" ++
        "var ar = [...]int{1}\n\n" ++
        "func f1(a ...int) { g(a...) }\n" ++
        "func f2(b ...int) { g(f()...) }\n" ++
        "func f3(c ...int) { g(c...) }\n" ++
        "func ops(c chan int, d chan int) {\n" ++
        "\t_ = f().x\n" ++
        "\t_ = a[0].x\n" ++
        "\t_ = T{}.x\n" ++
        "\t_ = f()[0]\n" ++
        "\t_ = f()()\n" ++
        "\t_ = (*T)(x)\n" ++
        "\t_ = a.(T)\n" ++
        "\t_ = s[len(x):]\n" ++
        "\t_ = s[1:-1]\n" ++
        "\t_ = s[:+copy(a, b)]\n" ++
        "\t_ = T{f(): 1}\n" ++
        "\ta[i]++\n" ++
        "\tvar p []*T\n" ++
        "\tvar m map[string]*Box\n" ++
        "\tvar fn = []func(int){f}\n" ++
        "\t_ = a * *b\n" ++
        "\t_ = y ^ ^z\n" ++
        "\t_ = a * **b\n" ++
        "\tc <- <-d\n" ++
        "\tvar ch chan<- <-chan int\n" ++
        "\tvar pp **int\n" ++
        "\t_, _, _, _, _ = p, m, fn, ch, pp\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "one-line body width, multi-line signatures, and inline struct width match gofmt" {
    const source = "package p\n\n" ++
        "func hasPort(s string ) bool { return strings . LastIndex ( s , \":\" ) > " ++
        "strings . LastIndex ( s , \"]\" ) }\n" ++
        "func wide() int { return g(a01,a02,a03,a04,a05,a06,a07,a08,a09,a10," ++
        "a11,a12,a13,a14,a15,a16,a17,a18,a19) }\n" ++
        "func multi(\n\ta int,\n) {}\n" ++
        "func emptyMulti(\n) {}\n" ++
        "type S1 struct{ a int \"tag\" }\n" ++
        "type S2 struct{ a int `json:\"a\"` }\n" ++
        "type I1 interface{ Method(a, b, c int) (string, error) }\n" ++
        "type S3 struct{ f func(a, b, c int) (string, error) }\n" ++
        "type S4 struct{ A , B , C , D , E , F , G , H , I , J , K string }\n";

    const wanted = "package p\n\n" ++
        "func hasPort(s string) bool { return strings.LastIndex(s, \":\") > " ++
        "strings.LastIndex(s, \"]\") }\n" ++
        "func wide() int {\n" ++
        "\treturn g(a01, a02, a03, a04, a05, a06, a07, a08, a09, a10, " ++
        "a11, a12, a13, a14, a15, a16, a17, a18, a19)\n" ++
        "}\n" ++
        "func multi(\n\ta int,\n) {\n}\n" ++
        "func emptyMulti() {\n}\n\n" ++
        "type S1 struct {\n\ta int \"tag\"\n}\n" ++
        "type S2 struct {\n\ta int `json:\"a\"`\n}\n" ++
        "type I1 interface {\n\tMethod(a, b, c int) (string, error)\n}\n" ++
        "type S3 struct {\n\tf func(a, b, c int) (string, error)\n}\n" ++
        "type S4 struct{ A, B, C, D, E, F, G, H, I, J, K string }\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "single-line header expanding over lines keeps a short one-line body on first pass" {
    const gpa = std.testing.allocator;
    const source = "package p\n\n" ++
        "func commentedSig(q struct{ a int /* a very very very very long comment here " ++
        "pushing line over 100 */ }) { return }\n" ++
        "func _[P any, Q interface{ int | ~P /* a very very very very long comment here " ++
        "pushing line over 100 */ }]() {}\n";

    const pass_one = "package p\n\n" ++
        "func commentedSig(q struct {\n" ++
        "\ta int /* a very very very very long comment here pushing line over 100 */\n" ++
        "}) { return }\n" ++
        "func _[P any, Q interface {\n" ++
        "\tint | ~P /* a very very very very long comment here pushing line over 100 */\n" ++
        "}]() {}\n";

    const pass_two = "package p\n\n" ++
        "func commentedSig(q struct {\n" ++
        "\ta int /* a very very very very long comment here pushing line over 100 */\n" ++
        "}) {\n\treturn\n}\n" ++
        "func _[P any, Q interface {\n" ++
        "\tint | ~P /* a very very very very long comment here pushing line over 100 */\n" ++
        "}]() {\n}\n";

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format(source, &out);
    try std.testing.expectEqualStrings(pass_one, out.const_slice());

    var again: Buffer = try .init(gpa, out_bytes_max);
    defer again.deinit(gpa);

    try held.format(pass_one, &again);
    try std.testing.expectEqualStrings(pass_two, again.const_slice());
}

test "semicolons, empty braces, block comments after semicolons, and brace breaks match gofmt" {
    const source = "package p;\n" ++
        "var a = []int{\n}\n" ++
        "type Foo struct {\n\n}\n" ++
        "type Bar interface {\n\n}\n" ++
        "var x = struct {\n\n}{}\n" ++
        "func f() { g()\n}\n" ++
        "func h() {\n\tg() }\n" ++
        "var (v1 = 1\n\tv2 = 2\n)\n" ++
        "type T struct { A int\n\tB int\n}\n" ++
        "type T0 struct /* c */ {\n}\n" ++
        "func clauses() {\n" ++
        "\tfor ; x; {\n\t}\n" ++
        "\tfor ;; {\n\t}\n" ++
        "\tfor i := 0;; i++ {\n\t}\n" ++
        "\tfor; i < 10; i++ {\n\t}\n" ++
        "\tif ; false {\n\t}\n" ++
        "\tswitch ; {\n\tcase true:\n\t\treturn\n\t}\n" ++
        "\tg(); /* c */ h()\n" ++
        "}\n" ++
        "var tail int; // c\n";

    const wanted = "package p\n\n" ++
        "var a = []int{}\n\n" ++
        "type Foo struct {\n}\n" ++
        "type Bar interface {\n}\n\n" ++
        "var x = struct {\n}{}\n\n" ++
        "func f() {\n\tg()\n}\n" ++
        "func h() {\n\tg()\n}\n\n" ++
        "var (\n\tv1 = 1\n\tv2 = 2\n)\n\n" ++
        "type T struct {\n\tA int\n\tB int\n}\n" ++
        "type T0 struct /* c */ {\n\n}\n\n" ++
        "func clauses() {\n" ++
        "\tfor x {\n\t}\n" ++
        "\tfor {\n\t}\n" ++
        "\tfor i := 0; ; i++ {\n\t}\n" ++
        "\tfor ; i < 10; i++ {\n\t}\n" ++
        "\tif false {\n\t}\n" ++
        "\tswitch {\n\tcase true:\n\t\treturn\n\t}\n" ++
        "\tg() /* c */\n" ++
        "\th()\n" ++
        "}\n\n" ++
        "var tail int // c\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "deep nesting, long else if chains, and deep binary spacing format cleanly" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var chain: Buffer = try .init(gpa, 1 << 16);
    defer chain.deinit(gpa);

    try chain.push("package p\n\nfunc f(x int) int {\n\tif x == 0 {\n\t\treturn 0\n");

    for (1..520) |_| {
        try chain.push("\t} else if x == 1 {\n\t\treturn a + b*c\n");
    }

    try chain.push("\t}\n\treturn 0\n}\n");
    try held.format(chain.const_slice(), &out);
    try std.testing.expect(std.mem.find(u8, out.const_slice(), "return a + b*c") != null);

    var parens: Buffer = try .init(gpa, 1 << 12);
    defer parens.deinit(gpa);

    try parens.push("package p\n\nvar x = ");

    for (0..129) |_| try parens.push("(");

    try parens.push("1");

    for (0..129) |_| try parens.push(")");

    try parens.push("\n");
    try held.format(parens.const_slice(), &out);
    try std.testing.expectEqualStrings("package p\n\nvar x = (1)\n", out.const_slice());

    var clauses: Buffer = try .init(gpa, 1 << 12);
    defer clauses.deinit(gpa);

    try clauses.push("package p\n\nfunc g(a bool) {\n\tif ");

    for (0..70) |_| try clauses.push("(");

    try clauses.push("a");

    for (0..70) |_| try clauses.push(")");

    try clauses.push(" {\n\t}\n}\n");
    try held.format(clauses.const_slice(), &out);
    try std.testing.expectEqualStrings(
        "package p\n\nfunc g(a bool) {\n\tif a {\n\t}\n}\n",
        out.const_slice(),
    );
}

test "deeply nested composite literals format without refusal" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var source: Buffer = try .init(gpa, 1 << 14);
    defer source.deinit(gpa);

    try source.push("package p\n\nvar x = ");

    for (0..253) |_| try source.push("[]any{");

    try source.push("1");

    for (0..253) |_| try source.push("}");

    try source.push("\n");

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format(source.const_slice(), &out);
    try std.testing.expectEqualStrings(source.const_slice(), out.const_slice());
}

fn expect_two_pass(first: *const FormatCase, second: []const u8) !void {
    const gpa = std.testing.allocator;

    assert(first.source.len > 0);
    assert(first.wanted.len > 0);
    assert(second.len > 0);

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format(first.source, &out);
    try std.testing.expectEqualStrings(first.wanted, out.const_slice());

    try held.format(first.wanted, &out);
    try std.testing.expectEqualStrings(second, out.const_slice());

    try held.format(second, &out);
    try std.testing.expectEqualStrings(second, out.const_slice());
}

test "carriage returns are stripped inside raw strings and comments" {
    const cases = [_]FormatCase{
        .{
            .source = "package p\n\nvar s = `a\r\nb`\n",
            .wanted = "package p\n\nvar s = `a\nb`\n",
        },
        .{
            .source = "package p\n\n// Important\r: rbase\nvar x = 1\n",
            .wanted = "package p\n\n// Important: rbase\nvar x = 1\n",
        },
        .{
            .source = "//go:build linux\r && darwin\n\npackage p\n",
            .wanted = "//go:build linux && darwin\n\npackage p\n",
        },
        .{
            .source = "package p\n\n/* a *\r/ b */\nvar x = 1\n",
            .wanted = "package p\n\n/* a *\r/ b */\nvar x = 1\n",
        },
        .{
            .source = "package p\n\n/* a *\r\r/ b */\nvar x = 1\n",
            .wanted = "package p\n\n/* a *\r/ b */\nvar x = 1\n",
        },
    };

    for (&cases) |*case| try expect_formatted(case);

    try expect_two_pass(
        &.{
            .source = "package p\r\n\r\n/* a\r\nb */\r\nvar x = `a\r\nb`\r\nvar y = 1\r\n",
            .wanted = "package p\n\n/* a\nb */\nvar x = `a\nb`\nvar y = 1\n",
        },
        "package p\n\n/*\n\ta\n\nb\n*/\nvar x = `a\nb`\nvar y = 1\n",
    );
}

test "top-level comments after the last declaration take a blank line" {
    const cases = [_]FormatCase{
        .{
            .source = "package p\n\nfunc f() {}\n// tail\n",
            .wanted = "package p\n\nfunc f() {}\n\n// tail\n",
        },
        .{
            .source = "package p\n\nvar x = 1\n// tail\n",
            .wanted = "package p\n\nvar x = 1\n\n// tail\n",
        },
        .{
            .source = "package p\n\nimport \"fmt\"\n// tail\n",
            .wanted = "package p\n\nimport \"fmt\"\n\n// tail\n",
        },
        .{
            .source = "package p\n// tail\n",
            .wanted = "package p\n\n// tail\n",
        },
        .{
            .source = "package p\n\nfunc f() {}\n/* tail */\n",
            .wanted = "package p\n\nfunc f() {}\n\n/* tail */\n",
        },
        .{
            .source = "package p\n\nfunc f() {} // end\n// tail\n",
            .wanted = "package p\n\nfunc f() {} // end\n// tail\n",
        },
    };

    for (&cases) |*case| try expect_formatted(case);
}

test "doc comments format lists, headings, links, smart quotes, and directives" {
    const cases = [_]FormatCase{
        .{
            .source = "// F does x.\n//  - a\n//  - b\npackage p\n",
            .wanted = "// F does x.\n//   - a\n//   - b\npackage p\n",
        },
        .{
            .source = "// ---\n//   b\npackage p\n",
            .wanted = "// ---\n//\n//\tb\npackage p\n",
        },
        .{
            .source = "// -a\n//   b\npackage p\n",
            .wanted = "// -a\n//\n//\tb\npackage p\n",
        },
        .{
            .source = "// Steps:\n//  1) one\n//  2) two\npackage p\n",
            .wanted = "// Steps:\n//  1. one\n//  2. two\npackage p\n",
        },
        .{
            .source = "// Intro.\n//\n// Section Title\n//\n// Body.\npackage p\n",
            .wanted = "// Intro.\n//\n// # Section Title\n//\n// Body.\npackage p\n",
        },
        .{
            .source = "// See [Go].\n//\n// [Unused]: https://example.com\n" ++
                "// [Go]: https://go.dev\npackage p\n",
            .wanted = "// See [Go].\n//\n// [Go]: https://go.dev\n//\n" ++
                "// [Unused]: https://example.com\npackage p\n",
        },
        .{
            .source = "// Say ``hi'' at https://example.com/a''b.\npackage p\n",
            .wanted = "// Say \xe2\x80\x9chi\xe2\x80\x9d at " ++
                "https://example.com/a''b.\npackage p\n",
        },
        .{
            .source = "package p\n\n// Do not remove.\n//   - a\n//\n" ++
                "//go:linkname x\n//go:nosplit\n// c\nfunc x() {}\n",
            .wanted = "package p\n\n// Do not remove.\n//   - a\n//\n// c\n//\n" ++
                "//go:linkname x\n//go:nosplit\nfunc x() {}\n",
        },
    };

    for (&cases) |*case| try expect_formatted(case);

    try expect_two_pass(
        &.{
            .source = "//go:build ignore\n// +build ignore\n// Ignored package\npackage nested\n",
            .wanted = "//go:build ignore\n// +build ignore\n\n" ++
                "// Ignored package\n//\npackage nested\n",
        },
        "//go:build ignore\n// +build ignore\n\n// Ignored package\npackage nested\n",
    );
}

test "block doc comments and column-1 body comments are reformatted" {
    const cases = [_]FormatCase{
        .{
            .source = "/*  Package p does x.\nmore\n*/\npackage p\n",
            .wanted = "/*\n\tPackage p does x.\n\nmore\n*/\npackage p\n",
        },
        .{
            .source = "package p\n\n/*\nFoo does x.\n  code\n*/\nfunc Foo() {}\n",
            .wanted = "package p\n\n/*\nFoo does x.\n\n\tcode\n*/\nfunc Foo() {}\n",
        },
        .{
            .source = "/*  single line  */\npackage p\n",
            .wanted = "/*  single line  */\npackage p\n",
        },
        .{
            .source = "/*\n * Foo does x.\n *   code\n */\npackage p\n",
            .wanted = "/*\n * Foo does x.\n *   code\n */\npackage p\n",
        },
        .{
            .source = "/*\n\n*/\npackage p\n",
            .wanted = "/*\n */\npackage p\n",
        },
        .{
            .source = "package p\n\nfunc f() {\n/*\nFoo\n  code\n*/\ng()\n}\n",
            .wanted = "package p\n\nfunc f() {\n\t/*\n\t   Foo\n\n\t   \tcode\n\t*/\n\tg()\n}\n",
        },
        .{
            .source = "package p\n\nfunc f() {\n// a\n//   b\ng()\n}\n",
            .wanted = "package p\n\nfunc f() {\n\t// a\n\t//\n\t//\tb\n\tg()\n}\n",
        },
        .{
            .source = "package p\n\nfunc f() {\n/// a\n//\ng()\n}\n",
            .wanted = "package p\n\nfunc f() {\n\t// / a\n\tg()\n}\n",
        },
        .{
            .source = "package p\n\nfunc f() {\n//\n//\ng()\n}\n",
            .wanted = "package p\n\nfunc f() {\n\tg()\n}\n",
        },
    };

    for (&cases) |*case| try expect_formatted(case);
}

test "block comments strip common prefixes and trailing whitespace" {
    const cases = [_]FormatCase{
        .{
            .source = "package p\n\nfunc f() {\n        /*\n           a\n" ++
                "        */\n\tg()\n}\n",
            .wanted = "package p\n\nfunc f() {\n\t/*\n\t   a\n\t*/\n\tg()\n}\n",
        },
        .{
            .source = "package p\n\nfunc f() {\n    /* x\n       y */\n\tg()\n}\n",
            .wanted = "package p\n\nfunc f() {\n\t/* x\n\t   y */\n\tg()\n}\n",
        },
        .{
            .source = "package p\n\nfunc f() {\n\tg() /* a  \nb */\n}\n",
            .wanted = "package p\n\nfunc f() {\n\tg() /* a\n\tb */\n}\n",
        },
        .{
            .source = "/*\n * a\n  * b\n */\n\npackage main\n",
            .wanted = "/*\n * a\n  * b\n*/\n\npackage main\n",
        },
        .{
            .source = "package p\n\n/* a\xc2\xa0\nb */\n\nvar x = 1\n",
            .wanted = "package p\n\n/* a\nb */\n\nvar x = 1\n",
        },
    };

    for (&cases) |*case| try expect_formatted(case);
}

test "closing paren, continuation, switch, select, and case comment indentation" {
    const cases = [_]FormatCase{
        .{
            .source = "package p\n\nconst (\n\ta = 1\n// c\n)\n",
            .wanted = "package p\n\nconst (\n\ta = 1\n\n// c\n)\n",
        },
        .{
            .source = "package p\n\nvar _ = f(\n\ta,\n// c\n)\n",
            .wanted = "package p\n\nvar _ = f(\n\ta,\n\n// c\n)\n",
        },
        .{
            .source = "package p\n\nfunc f() {\n\tconst (\n\t\ta = 1\n\t// c\n\t)\n}\n",
            .wanted = "package p\n\nfunc f() {\n\tconst (\n\t\ta = 1\n\t// c\n\t)\n}\n",
        },
        .{
            .source = "package p\n\nimport (\n\t\"unsafe\"\n// c\n)\n",
            .wanted = "package p\n\nimport (\n\t\"unsafe\"\n\t// c\n)\n",
        },
        .{
            .source = "package p\n\nfunc f() {\n\tx := a.\n\t\tb()\n// c\n\tg(x)\n}\n",
            .wanted = "package p\n\nfunc f() {\n\tx := a.\n\t\tb()\n\t\t// c\n\tg(x)\n}\n",
        },
        .{
            .source = "package p\n\nfunc f() {\n\tswitch {\n// c\n\t}\n" ++
                "\tselect {\n\t\t// d\n\t}\n}\n",
            .wanted = "package p\n\nfunc f() {\n\tswitch {\n\t// c\n\t}\n" ++
                "\tselect {\n\t// d\n\t}\n}\n",
        },
        .{
            .source = "package p\n\nfunc f(x int) {\n\tswitch x {\n\t\t// before\n" ++
                "\tcase 1:\n\t\ta()\n// c\n\tcase 2:\n\t\tb()\n\t}\n}\n",
            .wanted = "package p\n\nfunc f(x int) {\n\tswitch x {\n\t// before\n" ++
                "\tcase 1:\n\t\ta()\n\t\t// c\n\tcase 2:\n\t\tb()\n\t}\n}\n",
        },
        .{
            .source = "package p\n\nfunc f(x, y int) {\n\tswitch x {\n\tcase 1:\n" ++
                "\t\tswitch y {\n\t\tcase 1:\n\t\t\ta()\n\t// c\n\t\tcase 2:\n\t\t\tb()\n" ++
                "\t\t}\n\t}\n}\n",
            .wanted = "package p\n\nfunc f(x, y int) {\n\tswitch x {\n\tcase 1:\n" ++
                "\t\tswitch y {\n\t\tcase 1:\n\t\t\ta()\n\t\t\t// c\n\t\tcase 2:\n\t\t\tb()\n" ++
                "\t\t}\n\t}\n}\n",
        },
    };

    for (&cases) |*case| try expect_formatted(case);
}

test "unpositioned tokens, spacing after comments, commas, and struct braces" {
    const cases = [_]FormatCase{
        .{
            .source = "package p\n\nfunc f(a bool) {\n\tif a {\n\t} /* c */ else {\n\t}\n}\n",
            .wanted = "package p\n\nfunc f(a bool) {\n\tif a {\n\t} else /* c */ {\n\t}\n}\n",
        },
        .{
            .source = "package p\n\nfunc f(xs []int) {\n\tfor k := /* c */ range xs {\n" ++
                "\t\t_ = k\n\t}\n}\n",
            .wanted = "package p\n\nfunc f(xs []int) {\n\tfor k := range /* c */ xs {\n" ++
                "\t\t_ = k\n\t}\n}\n",
        },
        .{
            .source = "package p\n\nvar c <- /* c */ chan int\n",
            .wanted = "package p\n\nvar c <-chan /* c */ int\n",
        },
        .{
            .source = "package p\n\nfunc f(b []byte) []byte {\n" ++
                "\tfor i := 0 /* c */; i < 10; i++ {\n\t}\n\treturn b[ /* c */:]\n}\n",
            .wanted = "package p\n\nfunc f(b []byte) []byte {\n" ++
                "\tfor i := 0; /* c */ i < 10; i++ {\n\t}\n\treturn b[: /* c */]\n}\n",
        },
        .{
            .source = "package p\n\ntype node /* c */ [T any] struct{}\n" ++
                "type A /* c */ [P any] /* c */ = int\n",
            .wanted = "package p\n\ntype node /* c */ [T any] struct{}\n" ++
                "type A /* c */ [P any] = /* c */ int\n",
        },
        .{
            .source = "package p\n\nfunc f(ch chan int, v int) {\n\tch /* c */ <- v\n" ++
                "\tselect {\n\tcase ch /* c */ <- v:\n\t}\n\t/* c */ <- ch\n}\n",
            .wanted = "package p\n\nfunc f(ch chan int, v int) {\n\tch /* c */ <- v\n" ++
                "\tselect {\n\tcase ch /* c */ <- v:\n\t}\n\t/* c */ <-ch\n}\n",
        },
        .{
            .source = "package p\n\nfunc f() {\n\tg(a, /* c */ b)\n" ++
                "\tg(/* x= */ true, /* y= */ false)\n" ++
                "\tg(\n\t\ttrue /* c */,\n\t\tfalse /* d */,\n\t)\n}\n",
            .wanted = "package p\n\nfunc f() {\n\tg(a /* c */, b)\n" ++
                "\tg( /* x= */ true /* y= */, false)\n" ++
                "\tg(\n\t\ttrue,  /* c */\n\t\tfalse, /* d */\n\t)\n}\n",
        },
        .{
            .source = "package p\n\ntype S struct{ /* c */ a, b uint64 }\n" ++
                "type T struct{ /* c */}\ntype I interface{ /* c */}\n" ++
                "type (\n\tU struct{ /* c */ a int }\n\tV int\n)\n",
            .wanted = "package p\n\ntype S struct { /* c */\n\ta, b uint64\n}\n" ++
                "type T struct { /* c */\n}\ntype I interface { /* c */\n}\n" ++
                "type (\n\tU struct { /* c */\n\t\ta int\n\t}\n\tV int\n)\n",
        },
    };

    for (&cases) |*case| try expect_formatted(case);
}

test "crlf doc comments stay untouched on pass one like gofmt" {
    try expect_two_pass(
        &.{
            .source = "package p\r\n\r\n//a\r\nvar x = 1\r\n",
            .wanted = "package p\n\n//a\nvar x = 1\n",
        },
        "package p\n\n// a\nvar x = 1\n",
    );

    try expect_two_pass(
        &.{
            .source = "// Example\r\n//   code\r\npackage p\r\n",
            .wanted = "// Example\n//   code\npackage p\n",
        },
        "// Example\n//\n//\tcode\npackage p\n",
    );

    try expect_formatted(&.{
        .source = "package p\n\n//a\r\n//b\nvar x = 1\n",
        .wanted = "package p\n\n// a\n// b\nvar x = 1\n",
    });

    try expect_two_pass(
        &.{
            .source = "/*\nFoo\n  code\n*/\r\npackage p\n",
            .wanted = "/*\nFoo\n  code\n*/\npackage p\n",
        },
        "/*\nFoo\n\n\tcode\n*/\npackage p\n",
    );
}

test "imports past 256 specs and import delimiter comments" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var source: Buffer = try .init(gpa, 1 << 14);
    defer source.deinit(gpa);

    var wanted: Buffer = try .init(gpa, 1 << 14);
    defer wanted.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try source.push("package p\n\nimport (\n");
    try wanted.push("package p\n\nimport (\n");

    for (0..300) |step| {
        var line: [16]u8 = undefined;

        try source.push(try std.mem.print(&line, "\t\"p{d:0>3}\"\n", .{299 - step}));
        try wanted.push(try std.mem.print(&line, "\t\"p{d:0>3}\"\n", .{step}));
    }

    try source.push("\t\"p000\"\n)\n");
    try wanted.push(")\n");

    try held.format(source.const_slice(), &out);
    try std.testing.expectEqualStrings(wanted.const_slice(), out.const_slice());

    const cases = [_]FormatCase{
        .{
            .source = "package p\n\nimport (\n\t\"fmt\"\n) // c\n\n" ++
                "var s = `\n\t\"b\"\n\t\"a\"\n`\n",
            .wanted = "package p\n\nimport (\n\t\"fmt\"\n) // c\n\n" ++
                "var s = `\n\t\"b\"\n\t\"a\"\n`\n",
        },
        .{
            .source = "package p\n\nimport ( // c\n\t\"os\"\n\t\"fmt\"\n)\n",
            .wanted = "package p\n\nimport ( // c\n\t\"fmt\"\n\t\"os\"\n)\n",
        },
        .{
            .source = "package p\n\nimport ( /* c */\n\t\"os\"\n\t\"fmt\"\n)\n",
            .wanted = "package p\n\nimport ( /* c */\n\t\"fmt\"\n\t\"os\"\n)\n",
        },
    };

    for (&cases) |*case| try expect_formatted(case);
}

test "build constraints past 43 terms or 32 lines and trailing tokens" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var source: Buffer = try .init(gpa, 1 << 14);
    defer source.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try source.push("// +build");

    for (0..44) |index| {
        var term: [8]u8 = undefined;

        try source.push(try std.mem.print(&term, " t{d}", .{index}));
    }

    try source.push("\n\npackage p\n");
    try held.format(source.const_slice(), &out);
    try std.testing.expect(std.mem.find(u8, out.const_slice(), "//go:build t0 ||") != null);
    try std.testing.expect(std.mem.find(u8, out.const_slice(), "error:") == null);

    source.clear();

    for (0..33) |index| {
        var line: [20]u8 = undefined;

        try source.push(try std.mem.print(&line, "// +build tag{d}\n", .{index}));
    }

    try source.push("\npackage p\n");
    try held.format(source.const_slice(), &out);
    try std.testing.expect(std.mem.find(u8, out.const_slice(), "//go:build tag0 &&") != null);

    const cases = [_]FormatCase{
        .{
            .source = "//go:build linux foo\n\npackage p\n",
            .wanted = "//go:build linux\n\npackage p\n",
        },
        .{
            .source = "//go:build linux)\n\npackage p\n",
            .wanted = "//go:build linux\n\npackage p\n",
        },
        .{
            .source = "//go:build linux || darwin windows\n\npackage p\n",
            .wanted = "//go:build linux || darwin\n\npackage p\n",
        },
        .{
            .source = "//go:build !linux !darwin\n\npackage p\n",
            .wanted = "//go:build !linux\n\npackage p\n",
        },
        .{
            .source = "//go:build (linux\n\npackage p\n",
            .wanted = "//go:build (linux\n\npackage p\n",
        },
        .{
            .source = "//go:build linux &&\n\npackage p\n",
            .wanted = "//go:build linux &&\n\npackage p\n",
        },
    };

    for (&cases) |*case| try expect_formatted(case);
}

test "lone function type parameters, array instantiated results, and labeled empty statements" {
    const cases = [_]FormatCase{
        .{
            .source = "package p\n\nfunc f[P *C,]() {}\ntype T[P *C,] int\n",
            .wanted = "package p\n\nfunc f[P *C]() {}\n\ntype T[P *C,] int\n",
        },
        .{
            .source = "package p\n\nfunc f() [4]T[int] { return [4]T[int]{} }\n" ++
                "func g() [N]T[int, T] { return [N]T[int, T]{} }\n" ++
                "var h func() [4]T[int, T]\n" ++
                "func k() [4][4]T[int, T] { return [4][4]T[int, T]{} }\n",
            .wanted = "package p\n\nfunc f() [4]T[int]    { return [4]T[int]{} }\n" ++
                "func g() [N]T[int, T] { return [N]T[int, T]{} }\n\n" ++
                "var h func() [4]T[int, T]\n\n" ++
                "func k() [4][4]T[int, T] { return [4][4]T[int, T]{} }\n",
        },
        .{
            .source = "package p\n\nfunc f() {\nL:\n\t;\n}\n",
            .wanted = "package p\n\nfunc f() {\nL:\n}\n",
        },
        .{
            .source = "package p\n\nfunc f() {\nL:\n\n\t;\n}\n",
            .wanted = "package p\n\nfunc f() {\nL:\n}\n",
        },
        .{
            .source = "package p\n\nfunc f() {\nL:\n\t// c\n\t;\n}\n",
            .wanted = "package p\n\nfunc f() {\nL:\n\t// c\n\n}\n",
        },
    };

    for (&cases) |*case| try expect_formatted(case);

    try expect_two_pass(
        &.{
            .source = "package p\n\nfunc f() {\nL:\n\t;\n\n}\n",
            .wanted = "package p\n\nfunc f() {\nL:\n\n}\n",
        },
        "package p\n\nfunc f() {\nL:\n}\n",
    );
}

test "slice colons, type assertions, increments, raw string comments, empty groups, and lists" {
    const cases = [_]FormatCase{
        .{
            .source = "package p\n\nfunc g() {\n" ++
                "\t_ = a[1:2][b+1 : c]\n" ++
                "\t_ = f(a[1:2])[b+1 : c]\n" ++
                "\t_ = a[1:2].y[b+1 : c]\n" ++
                "\t_ = a[:][b+1 : c]\n" ++
                "\t_ = a[b+1 : T{k: 1}.v]\n" ++
                "\t_ = a[f(T{k: 1})+1 : c]\n" ++
                "\t_ = a[b+1 : map[int]int{1: 2}[1]]\n" ++
                "}\n",
            .wanted = "package p\n\nfunc g() {\n" ++
                "\t_ = a[1:2][b+1 : c]\n" ++
                "\t_ = f(a[1:2])[b+1 : c]\n" ++
                "\t_ = a[1:2].y[b+1 : c]\n" ++
                "\t_ = a[:][b+1 : c]\n" ++
                "\t_ = a[b+1 : T{k: 1}.v]\n" ++
                "\t_ = a[f(T{k: 1})+1 : c]\n" ++
                "\t_ = a[b+1 : map[int]int{1: 2}[1]]\n" ++
                "}\n",
        },
        .{
            .source = "package p\n\nfunc g() {\n" ++
                "\tx.y+z--\n" ++
                "\t*p+q++\n" ++
                "\tf(a+b).x++\n" ++
                "\tx = y & a(b^c).(T)\n" ++
                "\tx = a[b+1:c].(T) + 1\n" ++
                "\tx = f(a[b+1:c].(T), 1)\n" ++
                "}\n",
            .wanted = "package p\n\nfunc g() {\n" ++
                "\tx.y+z--\n" ++
                "\t*p+q++\n" ++
                "\tf(a+b).x++\n" ++
                "\tx = y & a(b^c).(T)\n" ++
                "\tx = a[b+1:c].(T) + 1\n" ++
                "\tx = f(a[b+1:c].(T), 1)\n" ++
                "}\n",
        },
        .{
            .source = "package p\n\nvar (\n" ++
                "\ta  = `one\ntwo` // c\n" ++
                "\tbb = 1 // d\n" ++
                ")\n\nconst (\n" ++
                "\ta  = `one\ntwo` /* c */\n" ++
                "\tbb = 1 // d\n" ++
                ")\n\nvar (\n" ++
                "\ta, b = 2, `one\ntwo` // c\n" ++
                "\tcc   = 1 // d\n" ++
                ")\n",
            .wanted = "package p\n\nvar (\n" ++
                "\ta = `one\ntwo` // c\n" ++
                "\tbb = 1 // d\n" ++
                ")\n\nconst (\n" ++
                "\ta = `one\ntwo` /* c */\n" ++
                "\tbb = 1 // d\n" ++
                ")\n\nvar (\n" ++
                "\ta, b = 2, `one\ntwo` // c\n" ++
                "\tcc = 1 // d\n" ++
                ")\n",
        },
        .{
            .source = "package p\n\nconst (\n\t// c\n)\n\n" ++
                "var (\n\t/* a */ /* b */\n)\n\n" ++
                "func g() {\n\tvar (\n\t\t// c\n\t)\n}\n",
            .wanted = "package p\n\nconst (\n// c\n)\n\n" ++
                "var (\n/* a */ /* b */\n)\n\n" ++
                "func g() {\n\tvar (\n\t// c\n\t)\n}\n",
        },
        .{
            .source = "package p\n\nfunc g() {\n" ++
                "\tf(a, b,\n\t)\n" ++
                "\tx := []int{1, 2,\n\t}\n" ++
                "\t_ = x\n" ++
                "\th(f(a, b,\n\t))\n" ++
                "\tf(a...,\n\t)\n" ++
                "\tf(\n\t\ta, b,\n\t)\n" ++
                "\tf(a,\n\t\tb,\n\t)\n" ++
                "}\n\nvar (\n" ++
                "\tx = T{a: 1,\n\t}\n" ++
                "\ty T[int, string,\n\t]\n" ++
                "\tz T[int,\n\t]\n" ++
                ")\n\nfunc q(a, b int,\n) {}\n",
            .wanted = "package p\n\nfunc g() {\n" ++
                "\tf(a, b)\n" ++
                "\tx := []int{1, 2}\n" ++
                "\t_ = x\n" ++
                "\th(f(a, b))\n" ++
                "\tf(a...,\n\t)\n" ++
                "\tf(\n\t\ta, b,\n\t)\n" ++
                "\tf(a,\n\t\tb,\n\t)\n" ++
                "}\n\nvar (\n" ++
                "\tx = T{a: 1}\n" ++
                "\ty T[int, string]\n" ++
                "\tz T[int]\n" ++
                ")\n\nfunc q(a, b int,\n) {\n}\n",
        },
    };

    for (&cases) |*case| try expect_formatted(case);
}

test "index after closing brace and one-line header width with types and empty func literals" {
    const cases = [_]FormatCase{
        .{
            .source = "package p\n\nfunc g() { _ = T{}[0] }\n\n" ++
                "var v = func() int { return []int{1}[0] }\n\n" ++
                "func h() { _ = T{}[a:b] }\n\nfunc k() {\n" ++
                "\tx := []int{1}[0] <= 7\n" ++
                "\ta := T{}[0] + 1\n" ++
                "\tfor ; ; []map[int]int{}[0][0] = 0 {\n\t}\n" ++
                "\t_, _ = x, a\n}\n",
            .wanted = "package p\n\nfunc g() { _ = T{}[0] }\n\n" ++
                "var v = func() int { return []int{1}[0] }\n\n" ++
                "func h() { _ = T{}[a:b] }\n\nfunc k() {\n" ++
                "\tx := []int{1}[0] <= 7\n" ++
                "\ta := T{}[0] + 1\n" ++
                "\tfor ; ; []map[int]int{}[0][0] = 0 {\n\t}\n" ++
                "\t_, _ = x, a\n}\n",
        },
        .{
            .source = "package p\n\nfunc (r *T) M(a chan func()) " ++
                "(func(struct{ a interface{ M() } }) map[T[int, any]]func(...T), error) {}\n",
            .wanted = "package p\n\nfunc (r *T) M(a chan func()) " ++
                "(func(struct{ a interface{ M() } }) map[T[int, any]]func(...T), error) {}\n",
        },
        .{
            .source = "package p\n\nfunc (r *T) M(a []*int, b func(), c func(int) int, " ++
                "d string, e string, f string, g string, h xxxxx) {}\n" ++
                "func (r *T) N(a []*int, b func(), c func(int) int, " ++
                "d string, e string, f string, g string, h xxxxxx) {}\n",
            .wanted = "package p\n\nfunc (r *T) M(a []*int, b func(), c func(int) int, " ++
                "d string, e string, f string, g string, h xxxxx) {}\n" ++
                "func (r *T) N(a []*int, b func(), c func(int) int, " ++
                "d string, e string, f string, g string, h xxxxxx) {\n}\n",
        },
        .{
            .source = "package p\n\nfunc (r *T) M(a interface{ M() }, b struct{ x int }, " ++
                "c string, d string, e string, f string, g xxx) {}\n" ++
                "func (r *T) N(a interface{ M() }, b struct{ x int }, " ++
                "c string, d string, e string, f string, g xxxx) {}\n",
            .wanted = "package p\n\nfunc (r *T) M(a interface{ M() }, b struct{ x int }, " ++
                "c string, d string, e string, f string, g xxx) {}\n" ++
                "func (r *T) N(a interface{ M() }, b struct{ x int }, " ++
                "c string, d string, e string, f string, g xxxx) {\n}\n",
        },
        .{
            .source = "package p\n\nfunc g() {\n\tswitch {\n" ++
                "\tcase f(func() int { return f(func() {}, func() {}, " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx) }):\n" ++
                "\tcase f(func() int { return f(func() {}, func() {}, " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx) }):\n" ++
                "\t}\n}\n",
            .wanted = "package p\n\nfunc g() {\n\tswitch {\n" ++
                "\tcase f(func() int { return f(func() {}, func() {}, " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx) }):\n" ++
                "\tcase f(func() int {\n" ++
                "\t\treturn f(func() {}, func() {}, " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx)\n" ++
                "\t}):\n" ++
                "\t}\n}\n",
        },
    };

    for (&cases) |*case| try expect_formatted(case);
}

test "line directives, single-spec groups, doc comments, and trailing semicolons" {
    const cases = [_]FormatCase{
        .{
            .source = "package p\n\nfunc f() {\n/*line foo.go:1*/\n\tg()\n}\n",
            .wanted = "package p\n\nfunc f() {\n\t/*line foo.go:1*/\n\tg()\n}\n",
        },
        .{
            .source = "package p\n\nfunc f() {\n//line foo.go:1\n\tg()\n}\n",
            .wanted = "package p\n\nfunc f() {\n//line foo.go:1\n\tg()\n}\n",
        },
        .{
            .source = "package p\n\nvar (\n\ta,\n\tb int\n)\n\nconst (\n\tc,\n\td = 1, 2\n)\n",
            .wanted = "package p\n\nvar (\n\ta,\n\tb int\n)\n\nconst (\n\tc,\n\td = 1, 2\n)\n",
        },
        .{
            .source = "package p\n\nfunc f() {\n\tvar (\n\t\ta,\n\t\tb int\n\t)\n" ++
                "\t_, _ = a, b\n}\n",
            .wanted = "package p\n\nfunc f() {\n\tvar (\n\t\ta,\n\t\tb int\n\t)\n" ++
                "\t_, _ = a, b\n}\n",
        },
        .{
            .source = "package p\n\nvar (\n\ta,\n\tb,\n\tc int = 1,\n\t\t2,\n\t\t3\n)\n",
            .wanted = "package p\n\nvar (\n\ta,\n\tb,\n\tc int = 1,\n\t\t2,\n\t\t3\n)\n",
        },
        .{
            .source = "package p\n\nvar a,\n\tb int\n",
            .wanted = "package p\n\nvar a,\n\tb int\n",
        },
        .{
            .source = "package p\n\nfunc f() {\nif x { // trailing\n// a\n//   b\ng()\n}\n}\n",
            .wanted = "package p\n\nfunc f() {\n\tif x { // trailing\n\t\t// a\n\t\t//\n" ++
                "\t\t//\tb\n\t\tg()\n\t}\n}\n",
        },
        .{
            .source = "package p\n\nvar t = []T{\n{1}, // one\n//  two\n{2},\n}\n",
            .wanted = "package p\n\nvar t = []T{\n\t{1}, // one\n\t// two\n\t{2},\n}\n",
        },
        .{
            .source = "package p\n\nfunc f() {\nx := 1 // trailing\n// a\n//   b\ng()\n}\n",
            .wanted = "package p\n\nfunc f() {\n\tx := 1 // trailing\n\t// a\n\t//\n" ++
                "\t//\tb\n\tg()\n}\n",
        },
        .{ .source = "package p;\n", .wanted = "package p\n" },
        .{ .source = "package p\n\nimport \"fmt\";\n", .wanted = "package p\n\nimport \"fmt\"\n" },
        .{ .source = "package p\n\nvar x int;\n", .wanted = "package p\n\nvar x int\n" },
        .{ .source = "package p\n\ntype T int;\n", .wanted = "package p\n\ntype T int\n" },
        .{ .source = "package p\n\nfunc f() {};\n", .wanted = "package p\n\nfunc f() {}\n" },
        .{ .source = "package p\n\nvar x int;", .wanted = "package p\n\nvar x int\n" },
        .{
            .source = "package p\n\nvar x int; // c\n",
            .wanted = "package p\n\nvar x int // c\n",
        },
        .{
            .source = "package p\n\nvar x int /* a */; // c\n",
            .wanted = "package p\n\nvar x int /* a */ // c\n",
        },
    };

    for (&cases) |*case| try expect_formatted(case);
}

test "receive-only channels format tightly in declarations, conversions, calls, and type args" {
    const cases = [_]FormatCase{
        .{
            .source = "package p\n\nvar c <- chan int\nfunc f(c <- chan int) {}\n" ++
                "type T <- chan int\nvar d []<- chan int\nvar e = make(<- chan int)\n" ++
                "var r5 <-chan (<-chan int) = (<-chan <-chan int)(nil)\n" ++
                "var r6 = (<-chan <-chan chan int)(nil)\n" ++
                "const s = f[<-chan <-chan error]\n" ++
                "var v = f[<-chan struct{}, <-chan <-chan any](x)\n" ++
                "var x = make(<-chan <-chan int)\n" ++
                "func g(y any) {\n\tgo f[(chan (<-chan int)), <-chan <-chan error](\"s\")()\n" ++
                "\tswitch {\n\tcase new(<-chan <-chan error), \"s\":\n\t}\n" ++
                "\t_ = <-chan <-chan int(y)\n}\n",
            .wanted = "package p\n\nvar c <-chan int\n\nfunc f(c <-chan int) {}\n\n" ++
                "type T <-chan int\n\nvar d []<-chan int\nvar e = make(<-chan int)\n" ++
                "var r5 <-chan (<-chan int) = (<-chan <-chan int)(nil)\n" ++
                "var r6 = (<-chan <-chan chan int)(nil)\n\n" ++
                "const s = f[<-chan <-chan error]\n\n" ++
                "var v = f[<-chan struct{}, <-chan <-chan any](x)\n" ++
                "var x = make(<-chan <-chan int)\n\n" ++
                "func g(y any) {\n\tgo f[(chan (<-chan int)), <-chan <-chan error](\"s\")()\n" ++
                "\tswitch {\n\tcase new(<-chan <-chan error), \"s\":\n\t}\n" ++
                "\t_ = <-chan<- chan int(y)\n}\n",
        },
    };

    for (&cases) |*case| try expect_formatted(case);
}

test "one-line nested struct or interface width and inline block comments after semicolons" {
    const cases = [_]FormatCase{
        .{
            .source = "package p\n\ntype i1 interface{ m() map[interface{ i }]int }\n" ++
                "type i2 interface{ m() map[struct{ i }]intxxx }\n" ++
                "type i3 struct{ m map[interface{ i }]intxxxxxxx }\n" ++
                "type i4 struct{ m map[struct{ i }]intxxxxxxxxxx }\n" ++
                "type a1 struct{ m struct{ b interface{ M() } } }\n" ++
                "type a2 struct{ m (interface{ ~int | int }) }\n" ++
                "type a3 interface{ ~int | interface{ ~int | int } }\n" ++
                "type T[P any] interface{ ~int | T[<-chan int, struct{}] }\n" ++
                "func _() { type i interface{ m() map[interface{ i }]int } }\n",
            .wanted = "package p\n\ntype i1 interface{ m() map[interface{ i }]int }\n" ++
                "type i2 interface{ m() map[struct{ i }]intxxx }\n" ++
                "type i3 struct{ m map[interface{ i }]intxxxxxxx }\n" ++
                "type i4 struct{ m map[struct{ i }]intxxxxxxxxxx }\n" ++
                "type a1 struct{ m struct{ b interface{ M() } } }\n" ++
                "type a2 struct{ m (interface{ ~int | int }) }\n" ++
                "type a3 interface{ ~int | interface{ ~int | int } }\n" ++
                "type T[P any] interface{ ~int | T[<-chan int, struct{}] }\n\n" ++
                "func _() { type i interface{ m() map[interface{ i }]int } }\n",
        },
        .{
            .source = "package p\n\ntype S1 struct{ a int \"tag\" }\n" ++
                "type S2 struct{ a int `json:\"a\"` }\n" ++
                "type I1 interface{ Method(a, b, c int) (string, error) }\n" ++
                "type S3 struct{ m map[interface{ i }]intxxxxxxxx }\n",
            .wanted = "package p\n\ntype S1 struct {\n\ta int \"tag\"\n}\ntype S2 struct {\n" ++
                "\ta int `json:\"a\"`\n}\ntype I1 interface {\n" ++
                "\tMethod(a, b, c int) (string, error)\n}\ntype S3 struct {\n" ++
                "\tm map[interface{ i }]intxxxxxxxx\n}\n",
        },
        .{
            .source = "package p\n\nfunc f() {\n" ++
                "\tcheck(\"foo.go\", 20); /*line :30:1*/ check(\":30\", 1)\n" ++
                "\tcheck(\"??\", 10); /*line foo.go:20*/ check(\"foo.go\", 20)\n}\n",
            .wanted = "package p\n\nfunc f() {\n" ++
                "\tcheck(\"foo.go\", 20) /*line :30:1*/\n\tcheck(\":30\", 1)\n" ++
                "\tcheck(\"??\", 10) /*line foo.go:20*/\n\tcheck(\"foo.go\", 20)\n}\n",
        },
    };

    for (&cases) |*case| try expect_formatted(case);

    try expect_two_pass(
        &.{
            .source = "package p\n\nfunc f() {\n\tf(); /* c */ ggggggg(); /* d */ h()\n}\n",
            .wanted = "package p\n\nfunc f() {\n\tf() /* c */\n\tggggggg() /* d */\n\th()\n}\n",
        },
        "package p\n\nfunc f() {\n\tf()       /* c */\n\tggggggg() /* d */\n\th()\n}\n",
    );

    try expect_two_pass(
        &.{
            .source = "package p\n\nvar a = 1; /* c */ var bbbbbb = 2; /* d */ var c = 3\n",
            .wanted = "package p\n\nvar a = 1 /* c */\nvar bbbbbb = 2 /* d */\nvar c = 3\n",
        },
        "package p\n\nvar a = 1      /* c */\nvar bbbbbb = 2 /* d */\nvar c = 3\n",
    );
}

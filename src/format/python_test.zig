const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const Defaults = @import("python.zig").Defaults;
const EventsType = @import("../syntax.zig").tree.EventsType;
const Formatter = @import("python.zig").Formatter;
const FormatterError = @import("formatters.zig").FormatterError;
const Index = @import("../text.zig").line_index.LineIndex;
const Input = @import("python.zig").Input;
const Kind = @import("../syntax.zig").python.Kind;
const LineEnding = @import("../text.zig").line_ending.LineEnding;
const Parser = @import("../syntax.zig").python.parse.Parser;
const PragmaAt = @import("pragma.zig").PragmaAt;
const Pragmas = @import("pragma.zig").Pragmas;
const QuotePreference = @import("python.zig").QuotePreference;
const Span = @import("../stdx.zig").bounded.Span;
const Structure = @import("../syntax.zig").tree.Structure;
const Token = @import("../syntax.zig").Token;
const Tokens = @import("../syntax.zig").Tokens;
const TreeType = @import("../syntax.zig").tree.TreeType;
const raw_of = @import("../syntax.zig").raw.raw_of;
const corpus = @import("../testing/corpus.zig");
const environment = @import("../testing/environment.zig");
const floor = @import("../testing/floor.zig");
const lex = @import("../syntax.zig").lex.lex;
const oracle = @import("../testing/oracle.zig");
const stripe = @import("../testing/stripe.zig");
const Events = EventsType(Kind);
const HeldError = FormatterError || error{ Overflow, Truncated };
const Tree = TreeType(Kind);

pub const Case = struct {
    source: []const u8,
    stub: bool = false,
    wanted: ?[]const u8 = null,
};

pub const Runner = struct {
    held: Held,
    out: Buffer,

    pub fn init(runner: *Runner, gpa: std.mem.Allocator) !void {
        try runner.held.init(gpa);
        errdefer runner.held.deinit(gpa);

        runner.out = try .init(gpa, arena_bytes_max);

        assert(runner.out.empty());
        assert(runner.held.raw.capacity() == token_count_max);
    }

    pub fn deinit(runner: *Runner, gpa: std.mem.Allocator) void {
        assert(runner.out.capacity() == arena_bytes_max);
        assert(runner.held.raw.capacity() == token_count_max);

        runner.out.deinit(gpa);
        runner.held.deinit(gpa);
        runner.* = undefined;
    }

    pub fn format(runner: *Runner, source: []const u8) HeldError![]const u8 {
        assert(source.len <= std.math.maxInt(u32));

        runner.out.clear();

        try runner.held.format(source, &runner.out);

        assert(runner.out.count() <= arena_bytes_max);

        return runner.out.const_slice();
    }
};

const Held = struct {
    defaults: Defaults,
    events: *Events,
    formatter: Formatter,
    index: Index,
    parser: *Parser,
    pragmas: Pragmas,
    raw: ArrayType(Kind),
    stub: bool,
    tokens: Tokens,
    tree: Tree,

    fn init(held: *Held, gpa: std.mem.Allocator) !void {
        held.events = try gpa.create(Events);
        errdefer gpa.destroy(held.events);

        try held.events.init(gpa, event_count_max);
        errdefer held.events.deinit(gpa);

        held.formatter = try .init(gpa, .{
            .arena_bytes_max = arena_bytes_max,
            .element_count_max = element_count_max,
        });

        errdefer held.formatter.deinit(gpa);

        held.index = try .init(gpa, line_count_max);
        errdefer held.index.deinit(gpa);

        held.parser = try gpa.create(Parser);
        errdefer gpa.destroy(held.parser);

        held.pragmas = try .init(gpa, pragma_count_max);
        errdefer held.pragmas.deinit(gpa);

        held.raw = try .init(gpa, token_count_max);
        errdefer held.raw.deinit(gpa);

        held.tokens = try .init(gpa, token_count_max);
        errdefer held.tokens.deinit(gpa);

        held.tree = try .init(gpa, .{
            .diagnostic_count_max = diagnostic_count_max,
            .node_count_max = node_count_max,
        });

        held.defaults = Input.defaults;
        held.stub = false;

        assert(held.raw.capacity() == held.tokens.items.capacity());
        assert(held.tree.count() == 0);
    }

    fn deinit(held: *Held, gpa: std.mem.Allocator) void {
        assert(held.raw.capacity() == token_count_max);
        assert(held.tokens.items.capacity() == token_count_max);

        held.tree.deinit(gpa);
        held.tokens.deinit(gpa);
        held.raw.deinit(gpa);
        held.pragmas.deinit(gpa);
        gpa.destroy(held.parser);
        held.index.deinit(gpa);
        held.formatter.deinit(gpa);
        held.events.deinit(gpa);
        gpa.destroy(held.events);
        held.* = undefined;
    }

    fn format(held: *Held, source: []const u8, out: *Buffer) HeldError!void {
        assert(source.len <= std.math.maxInt(u32));

        try held.format_pass(source, out);

        if (held.formatter.settled) return;

        const passed = try held.formatter.take_output(out);

        assert(passed.len > 0);

        return held.format_pass(passed, out);
    }

    fn format_pass(held: *Held, source: []const u8, out: *Buffer) HeldError!void {
        assert(source.len <= std.math.maxInt(u32));

        held.lexed_of(source);

        try held.index.build(source);
        try held.pragmas.scan(source, held.tokens.slice(), &held.index);
        try raw_of(Kind, held.tokens.slice(), &held.raw);

        const outcome = held.parsed(source);
        const pragmas = held.pragmas.const_slice();
        const input = held.input_of(source, outcome, pragmas, &held.defaults);

        assert(pragmas.len <= pragma_count_max);
        assert(input.tokens.len == input.raw.len);

        return held.formatter.format(&input, out);
    }

    fn input_of(
        held: *const Held,
        source: []const u8,
        outcome: Structure,
        pragmas: []const PragmaAt,
        defaults: *const Defaults,
    ) Input {
        assert(held.raw.count() == held.tokens.count());
        assert(source.len <= std.math.maxInt(u32));
        assert(pragmas.len <= std.math.maxInt(u32));
        if (outcome == .complete) assert(held.tree.count() > 0);

        return .{
            .line_ending = defaults.line_ending,
            .magic_trailing_comma = defaults.magic_trailing_comma,
            .options = .default,
            .outcome = outcome,
            .pragmas = pragmas,
            .python_version = defaults.python_version,
            .quote = defaults.quote,
            .raw = held.raw.const_slice(),
            .source = source,
            .stub = held.stub,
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

        lex(.of(.python), source, &held.tokens) catch |err| switch (err) {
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

            listed.appendAssumeCapacity(try word_of(arena, token, source));
        }

        assert(listed.items.len <= lexed.len);

        const found = try words_found(arena, listed.items);

        assert(found.len <= listed.items.len);

        return found;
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
            switch (kind) {
                .comment, .dedent, .indent => {},
                else => found.appendAssumeCapacity(kind),
            }
        }

        assert(found.items.len <= raw.len);
        assert(raw.len == held.tokens.count());
    }

    fn comments(
        held: *Held,
        gpa: std.mem.Allocator,
        source: []const u8,
        found: *std.ArrayList(u8),
    ) !void {
        assert(source.len <= std.math.maxInt(u32));

        held.classified(source);

        const raw = held.raw.const_slice();
        const tokens = held.tokens.slice();

        assert(raw.len == tokens.len);

        found.clearRetainingCapacity();

        for (raw, tokens) |kind, token| {
            if (kind != .comment) continue;

            const text = std.mem.trimEnd(u8, token.text(source), ascii_whitespace);

            try comment(gpa, text, found);
            try found.append(gpa, '\n');
        }

        assert(found.items.len <= source.len + raw.len);
    }
};

const Tuned = struct {
    held: Held,
    lexed: Tokens,
    out: Buffer,
    scratch: Buffer,

    fn init(tuned: *Tuned, gpa: std.mem.Allocator) !void {
        try tuned.held.init(gpa);
        errdefer tuned.held.deinit(gpa);

        tuned.lexed = try .init(gpa, token_count_max);
        errdefer tuned.lexed.deinit(gpa);

        tuned.out = try .init(gpa, tuned_bytes_max);
        errdefer tuned.out.deinit(gpa);

        tuned.scratch = try .init(gpa, tuned_bytes_max);

        assert(tuned.out.empty());
        assert(tuned.scratch.capacity() == tuned_bytes_max);
    }

    fn deinit(tuned: *Tuned, gpa: std.mem.Allocator) void {
        assert(tuned.out.capacity() == tuned_bytes_max);
        assert(tuned.scratch.capacity() == tuned_bytes_max);

        tuned.scratch.deinit(gpa);
        tuned.out.deinit(gpa);
        tuned.lexed.deinit(gpa);
        tuned.held.deinit(gpa);
        tuned.* = undefined;
    }

    fn prepare(tuned: *Tuned, source: []const u8) Structure {
        assert(source.len <= std.math.maxInt(u32));

        const held = &tuned.held;

        held.tree.clear();

        held.classified(source);
        held.index.build(source) catch unreachable;

        held.pragmas.scan(source, held.tokens.slice(), &held.index) catch |err| switch (err) {
            error.Overflow => std.debug.panic("the pragma table overflowed", .{}),
        };

        assert(held.index.count() > 0);
        assert(held.pragmas.count() <= pragma_count_max);

        return held.parsed(source);
    }

    fn formatted(
        tuned: *Tuned,
        source: []const u8,
        line_ending: LineEnding,
        magic_trailing_comma: bool,
        quote: QuotePreference,
    ) ![]const u8 {
        assert(source.len <= std.math.maxInt(u32));

        const outcome = tuned.prepare(source);

        const defaults: Defaults = .{
            .line_ending = line_ending,
            .magic_trailing_comma = magic_trailing_comma,
            .quote = quote,
        };

        const pragmas = tuned.held.pragmas.const_slice();
        const input = tuned.held.input_of(source, outcome, pragmas, &defaults);

        try tuned.held.formatter.format(&input, &tuned.out);

        assert(tuned.out.count() <= tuned_bytes_max);
        assert(input.source.ptr == source.ptr);

        return tuned.out.const_slice();
    }

    fn ranged(tuned: *Tuned, source: []const u8, range: Span) FormatterError!Ranged {
        assert(range.end() <= source.len);

        const outcome = tuned.prepare(source);
        const pragmas = tuned.held.pragmas.const_slice();
        const input = tuned.held.input_of(source, outcome, pragmas, &Input.defaults);
        const formatter = &tuned.held.formatter;

        const span = try formatter.format_range(
            &input,
            range,
            .{ .out = &tuned.out, .scratch = &tuned.scratch },
            &tuned.lexed,
        );

        assert(span.end() <= source.len);

        return .{ .text = tuned.out.const_slice(), .span = span };
    }
};

const Twice = struct {
    first: Buffer,
    held: Held,
    second: Buffer,

    fn init(twice: *Twice, gpa: std.mem.Allocator) !void {
        twice.first = try .init(gpa, arena_bytes_max);
        errdefer twice.first.deinit(gpa);

        try twice.held.init(gpa);
        errdefer twice.held.deinit(gpa);

        twice.second = try .init(gpa, arena_bytes_max);

        assert(twice.first.empty());
        assert(twice.second.empty());
    }

    fn deinit(twice: *Twice, gpa: std.mem.Allocator) void {
        assert(twice.first.capacity() == arena_bytes_max);
        assert(twice.second.capacity() == arena_bytes_max);

        twice.second.deinit(gpa);
        twice.held.deinit(gpa);
        twice.first.deinit(gpa);
        twice.* = undefined;
    }
};

const RelationsWorker = struct {
    gpa: std.mem.Allocator,
    relations: Relations,
    twice: Twice,

    pub const Item = Fixture;
    pub const Shared = struct {};
    pub const Tally = struct { formatted: u32, refused: u32 };
    pub const weight = Fixture.weight;

    pub fn init(worker: *RelationsWorker, gpa: std.mem.Allocator, shared: *const Shared) !void {
        assert(@TypeOf(shared.*) == Shared);

        try worker.twice.init(gpa);

        worker.gpa = gpa;
        worker.relations = .empty;

        assert(worker.twice.first.empty());
    }

    pub fn deinit(worker: *RelationsWorker, gpa: std.mem.Allocator) void {
        assert(worker.twice.first.capacity() == arena_bytes_max);

        worker.relations.deinit(gpa);
        worker.twice.deinit(gpa);
        worker.* = undefined;
    }

    pub fn visit(worker: *RelationsWorker, fixture: *const Fixture, tally: *Tally) !void {
        assert(fixture.name.len > 0);
        assert(@TypeOf(tally.*) == Tally);

        const twice = &worker.twice;

        twice.held.format(fixture.source, &twice.first) catch {
            tally.refused += 1;

            return;
        };

        tally.formatted += 1;

        const once = twice.first.const_slice();

        try worker.relations.expect_kinds(worker.gpa, &twice.held, fixture, once);
        try worker.relations.expect_comments(worker.gpa, &twice.held, fixture, once);

        const second = twice.held.format(once, &twice.second);

        try require(is_complete(second), "{s}", .{fixture.name});

        if (difference_first(&.{
            .left = once,
            .right = twice.second.const_slice(),
        })) |difference| {
            std.debug.print("{s} is not idempotent at line {d}:\n{s}\n{s}\n", .{
                fixture.name,
                difference.line,
                difference.left,
                difference.right,
            });

            return error.TestUnexpectedResult;
        }
    }
};

const Relations = struct {
    comments_after: std.ArrayList(u8),
    comments_before: std.ArrayList(u8),
    kinds_after: std.ArrayList(Kind),
    kinds_before: std.ArrayList(Kind),

    const empty: Relations = .{
        .comments_after = .empty,
        .comments_before = .empty,
        .kinds_after = .empty,
        .kinds_before = .empty,
    };

    fn deinit(relations: *Relations, gpa: std.mem.Allocator) void {
        assert(relations.kinds_after.items.len <= relations.kinds_after.capacity);
        assert(relations.kinds_before.items.len <= relations.kinds_before.capacity);

        relations.kinds_before.deinit(gpa);
        relations.kinds_after.deinit(gpa);
        relations.comments_before.deinit(gpa);
        relations.comments_after.deinit(gpa);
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

        assert(relations.kinds_before.items.len <= fixture.source.len);
        assert(relations.kinds_after.items.len <= once.len);

        const kept = preserved(&.{
            .printed = relations.kinds_after.items,
            .source = relations.kinds_before.items,
        });

        try require(kept, "{s} lost a token or gained one that is not a comma", .{fixture.name});
    }

    fn expect_comments(
        relations: *Relations,
        gpa: std.mem.Allocator,
        held: *Held,
        fixture: *const Fixture,
        once: []const u8,
    ) !void {
        assert(once.len <= std.math.maxInt(u32));

        try held.comments(gpa, fixture.source, &relations.comments_before);
        try held.comments(gpa, once, &relations.comments_after);

        assert(relations.comments_before.items.len <= fixture.source.len);
        assert(relations.comments_after.items.len <= once.len);

        const before = relations.comments_before.items;
        const after = relations.comments_after.items;

        try expect_text(&.{
            .actual = after,
            .expected = before,
            .message = "lost a comment",
            .name = fixture.name,
        });
    }
};

const Difference = struct {
    line: u32,
    left: []const u8,
    right: []const u8,
};

const Fixture = corpus.File;

const KindsPair = struct {
    printed: []Kind,
    source: []Kind,
};

const Ranged = struct {
    text: []const u8,
    span: Span,
};

const RelativePath = struct {
    name: []const u8,
    root: []const u8,
};

const TextCheck = struct {
    actual: []const u8,
    expected: []const u8,
    message: []const u8,
    name: []const u8,
};

const TextPair = struct {
    left: []const u8,
    right: []const u8,
};

const WordsPair = struct {
    after: []const []const u8,
    before: []const []const u8,
};

const arena_bytes_max: u32 = 1 << 22;
const ascii_whitespace = " \t\n\x0c\r";
const element_count_max: u32 = 1 << 18;
const diagnostic_count_max: u32 = 1 << 12;
const event_count_max: u32 = 1 << 20;

const every_category = [_][]const u8{
    "literal-normalisation",
    "redundant-parentheses",
    "statement-separator",
    "verbatim-format-string",
};

const file_count_max: u32 = 1 << 20;
const fixture_count_min: u32 = 8;
const fixture_root = "tests/fixtures/python";
const golden_root = "tests/fixtures/golden-ruff-format";
const line_count_max: u32 = 1 << 14;
const line_width_max: u32 = 88;
const node_count_max: u32 = 1 << 18;
const path_bytes_max: u32 = 4096;
const pragma_count_max: u32 = 1 << 10;
const report_variable = "SCYLLA_REPORT";
const residue_name = "residue-format-python.json";
const source_bytes_max: u32 = 1 << 28;
const token_count_max: u32 = 1 << 18;
const tuned_bytes_max: u32 = 1 << 16;

fn plain(tuned: *Tuned, source: []const u8, quote: QuotePreference) ![]const u8 {
    assert(source.len > 0);
    assert(source.len <= tuned_bytes_max);

    return tuned.formatted(source, .line_feed, true, quote);
}

fn applied(tuned: *Tuned, buffer: []u8, source: []const u8, range: Span) ![]const u8 {
    assert(range.end() <= source.len);
    assert(buffer.len >= source.len);

    const held = try tuned.ranged(source, range);
    const before = source[0..held.span.offset];
    const after = source[held.span.end()..];

    return std.mem.print(buffer, "{s}{s}{s}", .{ before, held.text, after });
}

fn lines_fit(text: []const u8, width: u32) bool {
    assert(width > 0);
    assert(text.len <= std.math.maxInt(u32));

    var lines = std.mem.splitScalar(u8, text, '\n');

    for (0..text.len + 1) |_| {
        const line = lines.next() orelse break;

        assert(line.len <= text.len);

        if (line.len > width) return false;
    }

    return true;
}

fn word_of(arena: std.mem.Allocator, token: Token, source: []const u8) ![]const u8 {
    assert(token.length > 0);
    assert(token.end() <= source.len);

    return switch (token.kind) {
        .string => "<string>",
        .number => number(arena, token.text(source)),
        else => token.text(source),
    };
}

fn words_found(arena: std.mem.Allocator, held: []const []const u8) ![]const []const u8 {
    assert(held.len <= std.math.maxInt(u32));

    var found: std.ArrayList([]const u8) = try .initCapacity(arena, held.len);

    for (held, 0..) |word, index| {
        assert(word.len > 0);

        const next: []const u8 = if (index + 1 < held.len) held[index + 1] else "";
        const closed = next.len == 1 and std.mem.findScalar(u8, ")]}", next[0]) != null;
        const trailing = std.mem.eql(u8, word, ",") and closed;
        const grouping = std.mem.eql(u8, word, "(") or std.mem.eql(u8, word, ")");

        if (trailing) continue;
        if (grouping) continue;
        if (std.mem.eql(u8, word, ";")) continue;

        const last: []const u8 = if (found.items.len > 0) found.items[found.items.len - 1] else "";
        const joined = std.mem.eql(u8, word, "<string>") and std.mem.eql(u8, last, "<string>");
        if (joined) continue;

        const leaning = std.mem.eql(u8, last, ".") and std.ascii.isDigit(word[0]);

        if (leaning) {
            const dotted = try std.mem.concat(arena, u8, &.{ ".", word });

            found.items[found.items.len - 1] = try number(arena, dotted);

            continue;
        }

        assert(found.items.len <= index);

        found.appendAssumeCapacity(word);
    }

    assert(found.items.len <= held.len);

    return found.items;
}

fn number(arena: std.mem.Allocator, text: []const u8) ![]const u8 {
    assert(text.len > 0);

    const held = try arena.alloc(u8, text.len);

    _ = std.ascii.lowerString(held, text);

    const at = std.mem.findScalar(u8, held, '.') orelse return held;
    const before = held[0..at];
    const after = held[at + 1 ..];
    const leading = if (before.len == 0) "0" else before;
    const trailing = if (after.len == 0) "0" else after;
    const found = try std.mem.concat(arena, u8, &.{ leading, ".", trailing });

    assert(found.len >= held.len);
    assert(found[leading.len] == '.');

    return found;
}

fn comment(gpa: std.mem.Allocator, text: []const u8, found: *std.ArrayList(u8)) !void {
    assert(text.len <= std.math.maxInt(u32));

    const length = found.items.len;
    const spaced = std.mem.startsWith(u8, text, "# ");

    if (spaced) {
        try found.append(gpa, '#');
        try found.appendSlice(gpa, text[2..]);
    } else {
        try found.appendSlice(gpa, text);
    }

    assert(found.items.len >= length);
    if (spaced) assert(found.items.len + 1 == length + text.len);
}

fn difference_first(pair: *const TextPair) ?Difference {
    assert(pair.left.len <= std.math.maxInt(u32));
    assert(pair.right.len <= std.math.maxInt(u32));

    const line_count = @max(
        std.mem.countScalar(u8, pair.left, '\n'),
        std.mem.countScalar(u8, pair.right, '\n'),
    );

    assert(line_count <= pair.left.len + pair.right.len);

    var first = std.mem.splitScalar(u8, pair.left, '\n');
    var second = std.mem.splitScalar(u8, pair.right, '\n');

    for (0..line_count + 1) |index| {
        const held = first.next() orelse "";
        const other = second.next() orelse "";

        if (!std.mem.eql(u8, held, other)) {
            assert(index <= line_count);

            return .{ .line = @intCast(index + 1), .left = held, .right = other };
        }
    }

    return null;
}

fn strung(kind: Kind) bool {
    if (!kind.is_token()) return false;

    return switch (kind) {
        .f_string_end,
        .f_string_middle,
        .f_string_start,
        .string_bytes,
        .string_format,
        .string_plain,
        => true,
        else => false,
    };
}

fn collapsed(kinds: []Kind) []Kind {
    assert(kinds.len <= std.math.maxInt(u32));

    var count: usize = 0;

    for (0..kinds.len) |index| {
        const kind = kinds[index];

        assert(count <= index);

        if (!strung(kind)) {
            kinds[count] = kind;
            count += 1;

            continue;
        }

        if (count > 0) {
            if (strung(kinds[count - 1])) continue;
        }

        kinds[count] = .string_plain;
        count += 1;
    }

    assert(count <= kinds.len);

    return kinds[0..count];
}

fn preserved(pair: *const KindsPair) bool {
    assert(pair.source.len <= std.math.maxInt(u32));
    assert(pair.printed.len <= std.math.maxInt(u32));

    const before = collapsed(pair.source);
    const after = collapsed(pair.printed);
    var held: usize = 0;

    for (after) |kind| {
        held = preserved_skip(before, held, kind);

        assert(held <= before.len);

        if (held < before.len) {
            if (before[held] == kind) {
                held += 1;

                continue;
            }
        }

        const added = switch (kind) {
            .comma, .newline, .paren_close, .paren_open => true,
            else => false,
        };

        if (!added) return false;
    }

    const tail: ?Kind = null;

    held = preserved_skip(before, held, tail);

    assert(held <= before.len);

    return held == before.len;
}

fn preserved_skip(before: []const Kind, start: usize, wanted: ?Kind) usize {
    assert(start <= before.len);
    if (wanted) |held| assert(held.is_token());

    for (before[start..], start..) |kind, position| {
        assert(position < before.len);

        if (wanted) |held| {
            if (kind == held) return position;
        }

        const dropped = switch (kind) {
            .newline, .paren_close, .paren_open, .semicolon => true,
            else => false,
        };

        if (!dropped) return position;
    }

    return before.len;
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
        if (!std.mem.eql(u8, std.Io.Dir.path.extension(entry.name), ".py")) continue;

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

    return std.mem.eql(u8, std.Io.Dir.path.extension(basename), ".py");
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

fn read_under(gpa: std.mem.Allocator, relative: *const RelativePath) ![]u8 {
    assert(relative.root.len > 0);
    assert(relative.name.len > 0);

    var path_buffer: [path_bytes_max]u8 = undefined;
    const path = try std.mem.print(&path_buffer, "{s}/{s}", .{ relative.root, relative.name });
    const limit: std.Io.Limit = .limited(source_bytes_max);

    assert(path.len > relative.name.len);

    return std.Io.Dir.cwd().readFileAlloc(std.testing.io, path, gpa, limit);
}

fn report(tally: RelationsWorker.Tally) !void {
    assert(tally.formatted < std.math.maxInt(u32));
    assert(tally.refused < std.math.maxInt(u32));

    var path_bytes: [environment.value_bytes_max]u8 = undefined;
    const path = environment.get(report_variable, &path_bytes) orelse return;
    const arguments = .{ tally.formatted, tally.refused };
    var buffer: [path_bytes_max]u8 = undefined;
    const text = try std.mem.print(&buffer, "formatted {d}, refused {d}\n", arguments);

    assert(path.len > 0);
    assert(text.len > 0);

    try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = path, .data = text });
}

fn is_complete(result: HeldError!void) bool {
    if (std.meta.isError(result)) return false;

    return true;
}

fn require(condition: bool, comptime format: []const u8, arguments: anytype) !void {
    comptime assert(format.len > 0);
    comptime assert(@typeInfo(@TypeOf(arguments)) == .@"struct");

    if (condition) return;

    std.debug.print(format ++ "\n", arguments);

    return error.TestUnexpectedResult;
}

fn expect_text(check: *const TextCheck) !void {
    assert(check.message.len > 0);
    assert(check.name.len > 0);
    assert(check.expected.len <= std.math.maxInt(u32));
    assert(check.actual.len <= std.math.maxInt(u32));

    if (std.mem.eql(u8, check.expected, check.actual)) return;

    std.debug.print("{s} {s}\n", .{ check.name, check.message });

    return std.testing.expectEqualStrings(check.expected, check.actual);
}

fn expect_words(name: []const u8, pair: *const WordsPair) !void {
    assert(pair.before.len <= std.math.maxInt(u32));
    assert(pair.after.len <= std.math.maxInt(u32));

    const length = @min(pair.before.len, pair.after.len);

    assert(name.len > 0);
    assert(length <= pair.before.len);

    for (0..length) |index| {
        if (std.mem.eql(u8, pair.before[index], pair.after[index])) continue;

        const message = "{s} split, joined, lost, or gained a word: word {d} `{s}` became `{s}`\n";

        std.debug.print(message, .{ name, index, pair.before[index], pair.after[index] });

        return error.TestUnexpectedResult;
    }

    try require(
        pair.before.len == pair.after.len,
        "{s} split, joined, lost, or gained a word: {d} words became {d}",
        .{ name, pair.before.len, pair.after.len },
    );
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

        try expect_text(&.{
            .actual = twice.second.const_slice(),
            .expected = once,
            .message = "is not idempotent",
            .name = fixture.name,
        });
    }
}

test "a one element tuple holding a broken collection gets one comma" {
    const gpa = std.testing.allocator;
    const source = "a = (\n    (\n        None,\n        1,\n    ),\n)\n";
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, arena_bytes_max);
    defer out.deinit(gpa);

    try held.format(source, &out);
    try std.testing.expect(std.mem.find(u8, out.const_slice(), ",,") == null);
    try std.testing.expectEqualStrings(source, out.const_slice());
}

test "an empty collection ending a call is no magic trailing comma" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "self.assertEqual(Child.check(), [])\n";

    try std.testing.expectEqualStrings(source, try runner.format(source));
    try std.testing.expectEqualStrings(source, try runner.format(source));
}

test "a comment after the trailing comma keeps the comma before it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "from a import (\n    b,\n    c,  # note\n)\n";

    try std.testing.expectEqualStrings(source, try runner.format(source));
    try std.testing.expectEqualStrings(source, try runner.format(source));
}

test "a comment on a line of its own keeps that line" {
    const gpa = std.testing.allocator;
    const source = "x = [\n    1,\n    2,\n    # note\n]\n";
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, arena_bytes_max);
    defer out.deinit(gpa);

    try held.format(source, &out);

    const once = out.const_slice();

    try require(std.mem.find(u8, once, "2,\n") != null, "{s}", .{once});
    try require(std.mem.find(u8, once, "# note\n]") != null, "{s}", .{once});
}

test "a one line suite holding a semicolon stays on its line" {
    const gpa = std.testing.allocator;
    const source = "def f(t):\n    if t: a = 1; b = 2\n    else: a = 3; b = 4\n";
    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.held.format(source, &twice.first);

    const once = twice.first.const_slice();

    try twice.held.format(once, &twice.second);
    try std.testing.expectEqualStrings(once, twice.second.const_slice());
}

test "a multiline string leaves the column its last line ends at" {
    const gpa = std.testing.allocator;

    const source = "def f():\n    try:\n        pass\n    except:\n        if d:\n" ++
        "            print(\"\"\"\nIf you would like to see debugging output,\n" ++
        "try: %s -d5\n\"\"\" % sys.argv[0])\n";

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.held.format(source, &twice.first);

    const once = twice.first.const_slice();

    try require(std.mem.find(u8, once, "sys.argv[0]") != null, "{s}", .{once});

    try twice.held.format(once, &twice.second);
    try std.testing.expectEqualStrings(once, twice.second.const_slice());
}

test "a format off region leaves the indentation it found" {
    const gpa = std.testing.allocator;

    const source = "def f(a):\n    if a:\n        # note\n        # fmt: off\n        x = (\n" ++
        "            1 or\n            2\n        )\n        # fmt: on\n        if x:\n" ++
        "            return x\n\n    return 0\n";

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.held.format(source, &twice.first);

    const once = twice.first.const_slice();

    try std.testing.expectEqualStrings(source, once);

    try twice.held.format(once, &twice.second);
}

test "formatting keeps every token it was given" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, arena_bytes_max);
    defer out.deinit(gpa);

    var relations: Relations = .empty;
    defer relations.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |*fixture| {
        try held.format(fixture.source, &out);
        try relations.expect_kinds(gpa, &held, fixture, out.const_slice());
    }
}

test "formatting keeps every comment it was given" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, arena_bytes_max);
    defer out.deinit(gpa);

    var relations: Relations = .empty;
    defer relations.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |*fixture| {
        try held.format(fixture.source, &out);
        try relations.expect_comments(gpa, &held, fixture, out.const_slice());
    }
}

test "the formatted output matches the oracle modulo residue" {
    const gpa = std.testing.allocator;
    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, arena_bytes_max);
    defer out.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    var compared: u32 = 0;

    for (found.items) |fixture| {
        if (carried.contains(fixture.name)) continue;

        try held.format(fixture.source, &out);

        const golden = try read_under(gpa, &.{ .name = fixture.name, .root = golden_root });
        defer gpa.free(golden);

        const message = "diverges from ruff and no residue row names it";

        try expect_text(&.{
            .actual = out.const_slice(),
            .expected = golden,
            .message = message,
            .name = fixture.name,
        });

        compared += 1;
    }

    try require(
        compared >= floor.fixture_format_python,
        "the Python fixtures lost a formatting: {d} compared, floor {d}",
        .{ compared, floor.fixture_format_python },
    );
}

test "every residue row names a fixture that diverges" {
    const gpa = std.testing.allocator;
    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, arena_bytes_max);
    defer out.deinit(gpa);

    for (carried.fixtures.items) |name| {
        const source = try read_under(gpa, &.{ .name = name, .root = fixture_root });
        defer gpa.free(source);

        try held.format(source, &out);

        const golden = try read_under(gpa, &.{ .name = name, .root = golden_root });
        defer gpa.free(golden);

        const diverged = !std.mem.eql(u8, out.const_slice(), golden);

        try require(diverged, "{s} matches ruff and needs no residue row", .{name});
    }
}

test "a file that does not parse is refused" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, arena_bytes_max);
    defer out.deinit(gpa);

    try std.testing.expectError(error.SourceInvalid, held.format("def f(:\n", &out));
    try std.testing.expect(out.empty());
}

test "a file that assigns to or deletes what no target names is refused" {
    const gpa = std.testing.allocator;

    const refused = [_][]const u8{
        "del a == b\n",
        "f() = 1\n",
        "a, f() = 1, 2\n",
        "del [a, *b]\n",
        "for f() in a:\n    pass\n",
        "with a as f():\n    pass\n",
        "x = [a for f() in b]\n",
    };

    const formatted = [_][]const u8{
        "del a, b\n",
        "a.b, c[0], *d = e\n",
        "(a), [b, *c] = d\n",
        "x = f(), g()\n",
    };

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, arena_bytes_max);
    defer out.deinit(gpa);

    for (refused) |source| {
        out.clear();
        try std.testing.expectError(error.SourceInvalid, held.format(source, &out));
    }

    for (formatted) |source| {
        out.clear();
        try held.format(source, &out);
    }
}

test "a range reads back the lines it names" {
    const gpa = std.testing.allocator;
    const source = "x=1\ny=2\nz=3\n";
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, arena_bytes_max);
    defer out.deinit(gpa);

    held.classified(source);

    const outcome = held.parsed(source);
    const input = held.input_of(source, outcome, &.{}, &Input.defaults);
    const span = try held.formatter.range(&input, .{ .first = 1, .last = 1 }, &out);

    try std.testing.expectEqualStrings("x = 1\ny = 2\nz = 3\n", out.const_slice());
    try std.testing.expectEqualStrings("y = 2\n", span.text(out.const_slice()));
}

test "the three relations hold over the corpus" {
    const gpa = std.testing.allocator;
    const root = corpus.named(.root) orelse return error.SkipZigTest;
    var files = try corpus.collect(gpa, root, source_bytes_max, corpus_selected);
    defer files.deinit(gpa);

    var tally: RelationsWorker.Tally = .{ .formatted = 0, .refused = 0 };

    try stripe.run(RelationsWorker, gpa, &.{}, files.slice(), &tally);
    try report(tally);
}

test "a single quoted file stays single quoted under that preference" {
    const gpa = std.testing.allocator;
    const source = "held = 'text'\nother = \"text\"\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(
        "held = 'text'\nother = 'text'\n",
        try plain(&tuned, source, .single),
    );

    try std.testing.expectEqualStrings(
        "held = \"text\"\nother = \"text\"\n",
        try plain(&tuned, source, .double),
    );

    try std.testing.expectEqualStrings(
        "held = 'text'\nother = \"text\"\n",
        try plain(&tuned, source, .preserve),
    );
}

test "a string holding the wanted quote stays as the author wrote it" {
    const gpa = std.testing.allocator;
    const source = "held = \"it's\"\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings("held = \"it's\"\n", try plain(&tuned, source, .single));
}

test "a magic trailing comma breaks its bracket until it is turned off" {
    const gpa = std.testing.allocator;
    const source = "held = [\n    1,\n]\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    const kept = try tuned.formatted(source, .line_feed, true, .double);

    try std.testing.expectEqualStrings("held = [\n    1,\n]\n", kept);

    const joined = try tuned.formatted(source, .line_feed, false, .double);

    try std.testing.expectEqualStrings("held = [1]\n", joined);
}

test "a carriage return line feed file writes every line that way" {
    const gpa = std.testing.allocator;
    const source = "x = 1\ny   =   2\nz = 3\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    const held = try tuned.formatted(source, .carriage_return_line_feed, true, .double);

    try std.testing.expectEqualStrings("x = 1\r\ny = 2\r\nz = 3\r\n", held);
}

test "a line break inside a string takes the ending once" {
    const gpa = std.testing.allocator;
    const carriage = "x = \"\"\"a\r\nb\"\"\"\r\n";
    const feed = "x = \"\"\"a\nb\"\"\"\n";
    const crlf: LineEnding = .carriage_return_line_feed;
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(
        "x = \"\"\"a\r\nb\"\"\"\r\n",
        try tuned.formatted(carriage, crlf, true, .double),
    );

    try std.testing.expectEqualStrings(
        "x = \"\"\"a\r\nb\"\"\"\r\n",
        try tuned.formatted(feed, crlf, true, .double),
    );

    try std.testing.expectEqualStrings(
        "x = \"\"\"a\nb\"\"\"\n",
        try tuned.formatted(carriage, .line_feed, true, .double),
    );

    try std.testing.expectEqualStrings(
        "x = \"\"\"a\nb\"\"\"\n",
        try tuned.formatted(feed, .line_feed, true, .double),
    );
}

test "a stub owes no blank to the clause that continues its statement" {
    const gpa = std.testing.allocator;
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(
        "if X:\n\n    def f(a) -> int: ...\nelse:\n    pass\n",
        try plain(&tuned, "if X:\n    def f(a) -> int: ...\nelse:\n    pass\n", .double),
    );

    try std.testing.expectEqualStrings(
        "try:\n\n    class C: ...\nexcept E:\n    pass\nfinally:\n    pass\n",
        try plain(
            &tuned,
            "try:\n    class C: ...\nexcept E:\n    pass\nfinally:\n    pass\n",
            .double,
        ),
    );

    try std.testing.expectEqualStrings(
        "if X:\n\n    def f(a) -> int: ...\n\n\nelse:\n    pass\n",
        try plain(&tuned, "if X:\n    def f(a) -> int: ...\n\n\nelse:\n    pass\n", .double),
    );

    try std.testing.expectEqualStrings(
        "if X:\n\n    def f(a) -> int: ...\n\n\ny = 1\n",
        try plain(&tuned, "if X:\n    def f(a) -> int: ...\ny = 1\n", .double),
    );
}

test "a sole multiline string takes the hug a call gives it and no other bracket" {
    const gpa = std.testing.allocator;
    const hugged = "g(\n    a,\n    html=dedent(\"\"\"\n    <p>x</p>\"\"\"),\n)\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(hugged, try plain(&tuned, hugged, .double));

    try std.testing.expectEqualStrings(
        "g(\n    a,\n    html=(\n        \"\"\"\n    <p>x</p>\"\"\"\n    ),\n)\n",
        try plain(&tuned, "g(\n    a,\n    html=(\"\"\"\n    <p>x</p>\"\"\"),\n)\n", .double),
    );

    try std.testing.expectEqualStrings(
        "x = t[\n    \"\"\"\n<p>x</p>\"\"\"\n]\n",
        try plain(&tuned, "x = t[\"\"\"\n<p>x</p>\"\"\"]\n", .double),
    );

    try std.testing.expectEqualStrings(
        "x = [\n    \"\"\"\n<p>x</p>\"\"\"\n]\n",
        try plain(&tuned, "x = [\"\"\"\n<p>x</p>\"\"\"]\n", .double),
    );
}

test "a multiline format string respaces every field and keeps its own lines" {
    const gpa = std.testing.allocator;
    const nested = "x = f\"\"\"\nhead {g('''\nz''')} mid\nend\"\"\"\n";
    const nested_broken = "x = f\"\"\"\nhead {\n    g('''\nz''')\n} mid\nend\"\"\"\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(
        "x = f\"\"\"\nhead {a + b} mid\n{\"-\" * 40}\nend\"\"\"\n",
        try plain(&tuned, "x = f\"\"\"\nhead {a+b} mid\n{'-'*40}\nend\"\"\"\n", .double),
    );

    try std.testing.expectEqualStrings(
        "x = rf\"\"\"\n{\"-\" * 40}\\d\nend\"\"\"\n",
        try plain(&tuned, "x = rf\"\"\"\n{'-'*40}\\d\nend\"\"\"\n", .double),
    );

    try std.testing.expectEqualStrings(nested_broken, try plain(&tuned, nested, .double));
}

test "a value that is one bracket pair never takes the optional pair" {
    const gpa = std.testing.allocator;
    const commented = "  # added to allow handlers to be removed in reverse of order initialized\n";
    const values = [_][]const u8{ "[]", "()", "{}", "not []", "-[]", "([])" };
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    for (values) |value| {
        var source_buffer: [path_bytes_max]u8 = undefined;
        var wanted_buffer: [path_bytes_max]u8 = undefined;

        const source = try std.mem.print(&source_buffer, "_handlerList = {s}{s}", .{
            value,
            commented,
        });

        const size = std.mem.replacementSize(u8, source, "([])", "[]");

        _ = std.mem.replace(u8, source, "([])", "[]", &wanted_buffer);

        try std.testing.expectEqualStrings(
            wanted_buffer[0..size],
            try plain(&tuned, source, .double),
        );
    }

    try std.testing.expectEqualStrings(
        "_handlerList = (\n    [] + x\n)" ++ commented,
        try plain(&tuned, "_handlerList = [] + x" ++ commented, .double),
    );

    try std.testing.expectEqualStrings(
        "_handlerList = (\n    call()\n)" ++ commented,
        try plain(&tuned, "_handlerList = call()" ++ commented, .double),
    );
}

test "a bare tuple value wider than the line takes the pair one element to a line" {
    const gpa = std.testing.allocator;
    const wide = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbb";
    const narrow = "self._connection = host, HTTPSConnection(a)\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(
        "self._connection = (\n    host,\n    HTTPSConnection(" ++ wide ++ "),\n)\n",
        try plain(&tuned, "self._connection = host, HTTPSConnection(" ++ wide ++ ")\n", .double),
    );

    try std.testing.expectEqualStrings(narrow, try plain(&tuned, narrow, .double));

    try std.testing.expectEqualStrings(
        "p = q = (\n    host,\n    HTTPSConnection(" ++ wide ++ "),\n)\n",
        try plain(&tuned, "p = q = host, HTTPSConnection(" ++ wide ++ ")\n", .double),
    );
}

test "a comment run trailing an import keeps the gap the source gave it" {
    const gpa = std.testing.allocator;
    const run = "from a import b\n# one\n# two\n\nx = 1\n";
    const split = "from a import b\n# one\n\n# two\nx = 1\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(run, try plain(&tuned, run, .double));

    try std.testing.expectEqualStrings(
        "from a import b\n\n# remark\nx = 1\n",
        try plain(&tuned, "from a import b\n# remark\nx = 1\n", .double),
    );

    try std.testing.expectEqualStrings(split, try plain(&tuned, split, .double));
}

test "a statement a redundant semicolon ends owes the next one no blank" {
    const gpa = std.testing.allocator;
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(
        "x = 1\ny = 2\n",
        try plain(&tuned, "x = 1;\n\ny = 2\n", .double),
    );

    try std.testing.expectEqualStrings(
        "x = 1\ny = 2\nz = 3\n",
        try plain(&tuned, "x = 1; y = 2;\n\nz = 3\n", .double),
    );

    try std.testing.expectEqualStrings(
        "def g():\n    x = 1\n    y = 2\n",
        try plain(&tuned, "def g():\n    x = 1;\n\n    y = 2\n", .double),
    );

    try std.testing.expectEqualStrings(
        "x = 1\n\n\ndef f():\n    pass\n",
        try plain(&tuned, "x = 1;\n\ndef f():\n    pass\n", .double),
    );

    try std.testing.expectEqualStrings(
        "from a import b\n\nx = 1\n",
        try plain(&tuned, "from a import b;\n\nx = 1\n", .double),
    );
}

test "a stub body reads through the semicolon that ends it" {
    const gpa = std.testing.allocator;
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(
        "def f(): ...\n\n\nx = 1\n",
        try plain(&tuned, "def f(): ...;\nx = 1\n", .double),
    );

    try std.testing.expectEqualStrings(
        "def f(): ...\n\n\nx = 1\n",
        try plain(&tuned, "def f():\n    ...;\nx = 1\n", .double),
    );

    try std.testing.expectEqualStrings(
        "def f(): ...  # r\n\n\nx = 1\n",
        try plain(&tuned, "def f(): ...;  # r\nx = 1\n", .double),
    );

    try std.testing.expectEqualStrings(
        "def f():\n    ...\n    x = 1\n",
        try plain(&tuned, "def f(): ...; x = 1\n", .double),
    );
}

test "a bare tuple statement takes the pair the source left off" {
    const gpa = std.testing.allocator;
    const wide = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings("(call(a),)\n", try plain(&tuned, "call(a),\n", .double));

    try std.testing.expectEqualStrings(
        "call(a), other\n",
        try plain(&tuned, "call(a), other\n", .double),
    );

    try std.testing.expectEqualStrings(
        "(\n    call(" ++ wide ++ "),\n    other_" ++ wide ++ ",\n)\n",
        try plain(&tuned, "call(" ++ wide ++ "), other_" ++ wide ++ "\n", .double),
    );

    const deleted = "del " ++ wide ++ ", bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccc\n";

    const listed = "del (\n    " ++ wide ++ ",\n    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "    ccccccccccccccccc,\n)\n";

    try std.testing.expectEqualStrings(listed, try plain(&tuned, deleted, .double));
    try std.testing.expectEqualStrings(listed, try plain(&tuned, listed, .double));
}

test "a multiline string an operator follows takes the pair around it" {
    const gpa = std.testing.allocator;
    const alone = "x = \"\"\"\nabc\"\"\"\n";
    const tupled = "x = \"\"\"\nabc\"\"\" % (a, b)\n";
    const called = "x = \"\"\"\nabc\"\"\".strip()\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(alone, try plain(&tuned, alone, .double));

    try std.testing.expectEqualStrings(
        "x = (\n    \"\"\"\nabc\"\"\"\n    % name\n)\n",
        try plain(&tuned, "x = \"\"\"\nabc\"\"\" % name\n", .double),
    );

    try std.testing.expectEqualStrings(
        "x = (\n    name\n    + \"\"\"\nabc\"\"\"\n)\n",
        try plain(&tuned, "x = name + \"\"\"\nabc\"\"\"\n", .double),
    );

    try std.testing.expectEqualStrings(tupled, try plain(&tuned, tupled, .double));
    try std.testing.expectEqualStrings(called, try plain(&tuned, called, .double));
}

test "a format string joined onto a plain one measures at its joined width" {
    const gpa = std.testing.allocator;

    const source = "class C:\n" ++
        "    _make.__func__.__doc__ = (f'Make a new {typename} object from a" ++
        " sequence '\n                              'or iterable')\n";

    const wanted = "class C:\n" ++
        "    _make.__func__.__doc__ = f\"Make a new {typename} object from a" ++
        " sequence or iterable\"\n";

    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(wanted, try plain(&tuned, source, .double));
}

test "a triple quoted format string keeps a quote that ends one of its parts" {
    const gpa = std.testing.allocator;
    const quoted = "script = f'''\n   tell application \"{name}\"\n   '''\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(quoted, try plain(&tuned, quoted, .double));

    try std.testing.expectEqualStrings(
        "script = f\"\"\"\n   tell application\n   \"\"\"\n",
        try plain(&tuned, "script = f'''\n   tell application\n   '''\n", .double),
    );

    try std.testing.expectEqualStrings(
        "script = f\"\"\"\n   tell \"x\" here {name}\n   \"\"\"\n",
        try plain(&tuned, "script = f'''\n   tell \"x\" here {name}\n   '''\n", .double),
    );

    try std.testing.expectEqualStrings(
        "script = f\"\"\"\n   tell {d[\"k\"]} here\n   \"\"\"\n",
        try plain(&tuned, "script = f'''\n   tell {d[\"k\"]} here\n   '''\n", .double),
    );

    try std.testing.expectEqualStrings(
        "script = \"\"\"\n   tell application \"x\"\n   \"\"\"\n",
        try plain(&tuned, "script = '''\n   tell application \"x\"\n   '''\n", .double),
    );
}

test "a one element tuple in a replacement field takes the pair" {
    const gpa = std.testing.allocator;
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(
        "x = f\"{(a,)}\"\n",
        try plain(&tuned, "x = f\"{a,}\"\n", .double),
    );

    try std.testing.expectEqualStrings(
        "x = f\"{(a,):>10}\"\n",
        try plain(&tuned, "x = f\"{a,:>10}\"\n", .double),
    );

    try std.testing.expectEqualStrings(
        "x = f\"{(a,)!r}\"\n",
        try plain(&tuned, "x = f\"{a,!r}\"\n", .double),
    );

    try std.testing.expectEqualStrings(
        "x = f\"{a, b}\"\n",
        try plain(&tuned, "x = f\"{a, b}\"\n", .double),
    );

    try std.testing.expectEqualStrings(
        "x = f\"{d[a, b]}\"\n",
        try plain(&tuned, "x = f\"{d[a, b]}\"\n", .double),
    );

    try std.testing.expectEqualStrings(
        "x = f\"{a,=}\"\n",
        try plain(&tuned, "x = f\"{a,=}\"\n", .double),
    );
}

test "an operator ahead of a concatenation keeps the line the first part opens" {
    const gpa = std.testing.allocator;

    const source = "f(\n    g(\"Manual porting required\") + \"\\n\"\n" ++
        "    \"  Your migrations contained functions that must be manually \"\n" ++
        "    \"copied over.\"\n)\n";

    const tailed = "raise E(\n" ++
        "    \"  * At least one of the expected database tables is missing.\\n\"\n" ++
        "    \"Hint: Look at the output of 'django-admin sqlflush'. \"\n" ++
        "    \"That's the SQL this command wasn't able to run.\"\n" ++
        "    % (connection.settings_dict[\"NAME\"],)\n)\n";

    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(source, try plain(&tuned, source, .double));
    try std.testing.expectEqualStrings(tailed, try plain(&tuned, tailed, .double));
}

test "a format string part records the element level a plain one records" {
    const gpa = std.testing.allocator;

    const source = "f(\n    f\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\\n\"\n" ++
        "    f\"  See the comment at the top of the squashed migration for details.\\n\"\n" ++
        "    + black_warning,\n)\n";

    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(source, try plain(&tuned, source, .double));

    try std.testing.expectEqualStrings(
        "f(\n    f\"aaabbb\" + w,\n)\n",
        try plain(&tuned, "f(\n    f\"aaa\"\n    f\"bbb\"\n    + w,\n)\n", .double),
    );
}

test "a wrap head inside a bracket measures from the element it stands in" {
    const gpa = std.testing.allocator;

    const source = "d = {\n    \"__hash__\": default_hash,\n" ++
        "    \"__str__\": lambda self: f\"{type(self).__name__}\",\n" ++
        "    \"__fspath__\": lambda self: f\"{type(self).__name__}" ++
        "/{self._extract_mock_name()}/{id(self)}\",\n}\n";

    const wanted = "d = {\n    \"__hash__\": default_hash,\n" ++
        "    \"__str__\": lambda self: f\"{type(self).__name__}\",\n" ++
        "    \"__fspath__\": lambda self: (\n        f\"{type(self).__name__}" ++
        "/{self._extract_mock_name()}/{id(self)}\"\n    ),\n}\n";

    const called = "item = make_objecttreeitem(\n    str(key) + \" =\",\n    value,\n" ++
        "    lambda value, key=key, object_=self.object: setattr(object_, key, value),\n)\n";

    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(wanted, try plain(&tuned, source, .double));
    try std.testing.expectEqualStrings(called, try plain(&tuned, called, .double));
}

test "a lambda body ends where the comprehension clause after it opens" {
    const gpa = std.testing.allocator;

    const source = "g = f(\n    (\n" ++
        "        lambda addrinfo=addrinfo: self._connect_sock(exceptions," ++
        " addrinfo, laddr_infos)\n        for addrinfo in infos\n    ),\n    delay,\n)\n";

    const awaited = "async def q():\n    g = (\n        self._connect_sock(\n" ++
        "            exceptions, addrinfo, laddr_infos, aaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        "        )\n        async for addrinfo in infos\n    )\n";

    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(source, try plain(&tuned, source, .double));
    try std.testing.expectEqualStrings(awaited, try plain(&tuned, awaited, .double));
}

test "a doubled pair of grouping parentheses collapses to one" {
    const gpa = std.testing.allocator;
    const quoted = "def f():\n    return \"%s=%s\" % ((quote(k, safe), quote(v, safe)))\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(
        "def f():\n    if (a) or (b):\n        return\n",
        try plain(&tuned, "def f():\n    if (a) or ((b)):\n        return\n", .double),
    );

    try std.testing.expectEqualStrings("x = a\n", try plain(&tuned, "x = (((a)))\n", .double));
    try std.testing.expectEqualStrings("f((a))\n", try plain(&tuned, "f((a))\n", .double));
    try std.testing.expectEqualStrings(quoted, try plain(&tuned, quoted, .double));
}

test "a concatenation the head cannot hold parts from its operator" {
    const gpa = std.testing.allocator;

    const held = "def f():\n    self.assertTrue(\n        template_name in template_names,\n" ++
        "        msg_prefix + \"Template '%s' was not a template used to render\"\n" ++
        "        \" the response. Actual template(s) used: %s\"\n" ++
        "        % (template_name, \", \".join(template_names)),\n    )\n";

    const parted = "x = Label(\n    self.frame,\n" ++
        "    text=\"Key bindings are specified using Tkinter keysyms as\\n\"\n" ++
        "    + \"in these samples: <Control-f>, <Shift-F2>, <F12>,\\n\"\n" ++
        "    \"<Control-space>, <Meta-less>, <Control-Alt-Shift-X>.\\n\",\n)\n";

    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(held, try plain(&tuned, held, .double));
    try std.testing.expectEqualStrings(parted, try plain(&tuned, parted, .double));
}

test "a return annotation drops the pair the source wrapped it in" {
    const gpa = std.testing.allocator;

    const source = "def iter_attrs() -> (\n" ++
        "    Iterable[Tuple[str, Any, Optional[Callable[[Any], str]]," ++
        " Held, Moreeee]]\n):\n    pass\n";

    const wanted = "def iter_attrs() -> Iterable[\n" ++
        "    Tuple[str, Any, Optional[Callable[[Any], str]]," ++
        " Held, Moreeee]\n]:\n    pass\n";

    const commented = "def f() -> (  # r\n    int\n):\n    pass\n";
    const parameters = "def f(\n    a,\n    b,\n):\n    pass\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(wanted, try plain(&tuned, source, .double));

    try std.testing.expectEqualStrings(
        "def f() -> int:\n    pass\n",
        try plain(&tuned, "def f() -> (int):\n    pass\n", .double),
    );

    try std.testing.expectEqualStrings(commented, try plain(&tuned, commented, .double));
    try std.testing.expectEqualStrings(parameters, try plain(&tuned, parameters, .double));
}

test "only a definition head owes the magic comma its line opens with" {
    const gpa = std.testing.allocator;

    const chained = "async def q():\n    async for s in SimpleModel.objects.prefetch_related(\n" ++
        "        Prefetch(\"relatedmodel_set\", to_attr=\"prefetched_relatedmodel\")\n" ++
        "    ).aiterator(chunk_size=2000):\n        pass\n";

    const parameters = "async def q(\n    a,\n    b,\n):\n    pass\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(chained, try plain(&tuned, chained, .double));
    try std.testing.expectEqualStrings(parameters, try plain(&tuned, parameters, .double));
}

test "a parted list owes its separator ahead of an own line comment" {
    const gpa = std.testing.allocator;
    const listed = "__all__ = [\n    \"walk\",\n    # Do not include _structure().\n]\n";
    const lone = "x = [\n    a\n    # remark\n]\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(
        "f(\n    a,\n    b,\n    # remark\n)\n",
        try plain(&tuned, "f(\n    a,\n    b\n    # remark\n)\n", .double),
    );

    try std.testing.expectEqualStrings(
        "f(\n    a,\n    b,\n    # one\n    # two\n)\n",
        try plain(&tuned, "f(\n    a,\n    b\n    # one\n    # two\n)\n", .double),
    );

    try std.testing.expectEqualStrings(listed, try plain(&tuned, listed, .double));
    try std.testing.expectEqualStrings(lone, try plain(&tuned, lone, .double));
}

test "an operator after a concatenation keeps the comment that rides it" {
    const gpa = std.testing.allocator;

    const held = "f(\n    r\"(^[ \\t]*)\"  # at beginning\n" ++
        "    r\"(?![ \\t]*(?:\" +  # not followed by\n    # pattern matching\n" ++
        "    r\"|\".join(k for k in kw) + r\")\\b))\",\n    other,\n)\n";

    const wanted = "f(\n    r\"(^[ \\t]*)\"  # at beginning\n" ++
        "    r\"(?![ \\t]*(?:\" +  # not followed by\n    # pattern matching\n" ++
        "    r\"|\".join(k for k in kw)\n    + r\")\\b))\",\n    other,\n)\n";

    const lone = "x = (\n    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa +  # remark\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n)\n";

    const parted = "x = (\n    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  # remark\n" ++
        "    + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n)\n";

    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(wanted, try plain(&tuned, held, .double));
    try std.testing.expectEqualStrings(parted, try plain(&tuned, lone, .double));
}

test "a binary value leading with a spanning string omits the pair alone" {
    const gpa = std.testing.allocator;

    const paired = "def f():\n    if p:\n        result = result + \"\"\"\n<tr><td>%s</td>\"\"\"" ++
        " % (cls, marginalia, gap)\n";

    const wanted = "def f():\n    if p:\n        result = (\n            result\n" ++
        "            + \"\"\"\n<tr><td>%s</td>\"\"\"\n            % (cls, marginalia, gap)\n" ++
        "        )\n";

    const bare = "def f():\n    if p:\n        result = \"\"\"\n<tr><td>%s</td>\"\"\"" ++
        " % (cls, marginalia, gap)\n";

    const nested = "def f():\n    if p:\n        result = result + self.section(\n" ++
        "            \"MODULE REFERENCE\",\n            docloc\n            + \"\"\"\n\n" ++
        "The following documentation is generated.\n\"\"\",\n        )\n";

    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(wanted, try plain(&tuned, paired, .double));
    try std.testing.expectEqualStrings(bare, try plain(&tuned, bare, .double));
    try std.testing.expectEqualStrings(nested, try plain(&tuned, nested, .double));
}

test "a docstring holding an escaped newline keeps every line it was given" {
    const gpa = std.testing.allocator;
    const escaped = "def f():\n    \"\"\"head \\\n        rest.\n        tail.\n    \"\"\"\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(escaped, try plain(&tuned, escaped, .double));

    try std.testing.expectEqualStrings(
        "def f():\n    \"\"\"head.\n        mid \\\\\n        rest.   \n    \"\"\"\n",
        try plain(
            &tuned,
            "def f():\n    '''head.\n        mid \\\\\n        rest.   \n    '''\n",
            .double,
        ),
    );

    try std.testing.expectEqualStrings(
        "def f():\n    \"\"\"head.\n    mid \\t dle.\n    tail.\n    \"\"\"\n",
        try plain(
            &tuned,
            "def f():\n    \"\"\"head.\n        mid \\t dle.\n        tail.\n    \"\"\"\n",
            .double,
        ),
    );
}

test "a single quoted docstring is requoted and reindented together" {
    const gpa = std.testing.allocator;
    const source = "def f():\n    '''doc\n        more\n      '''\n";
    const doubled = "def f():\n    \"\"\"doc\n    more\n    \"\"\"\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    try std.testing.expectEqualStrings(doubled, try plain(&tuned, source, .double));
    try std.testing.expectEqualStrings(doubled, try plain(&tuned, source, .single));

    try std.testing.expectEqualStrings(
        "def f():\n    '''doc\n    more\n    '''\n",
        try plain(&tuned, source, .preserve),
    );

    try std.testing.expectEqualStrings(
        "def f():\n    '''Doc.'''\n",
        try plain(&tuned, "def f():\n    u'''Doc.'''\n", .preserve),
    );

    try std.testing.expectEqualStrings(
        "def f():\n    \"doc\"\n",
        try plain(&tuned, "def f():\n    'doc'\n", .single),
    );

    try std.testing.expectEqualStrings(
        "def f():\n    \"\"\"say \"hi\"\n    x\"\"\"\n",
        try plain(&tuned, "def f():\n    '''say \"hi\"\n    x'''\n", .double),
    );
}

test "a dot after a decimal literal takes the parentheses that make it an attribute" {
    const gpa = std.testing.allocator;
    const source = "x = 3 .real\ny = a . b\nz = (3).real\nw = 3.5.real\nv = 0x1 .real\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    const held = try tuned.formatted(source, .line_feed, true, .double);

    try std.testing.expectEqualStrings(
        "x = (3).real\ny = a.b\nz = (3).real\nw = (3.5).real\nv = 0x1.real\n",
        held,
    );
}

test "a format off region is reproduced byte for byte" {
    const gpa = std.testing.allocator;
    const source = "# fmt: off\nmatrix = [\n    1,  0,\n    0,  1,\n]\n# fmt: on\nheld   =   1\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    const held = try tuned.formatted(source, .line_feed, true, .double);

    try std.testing.expectEqualStrings(
        "# fmt: off\nmatrix = [\n    1,  0,\n    0,  1,\n]\n# fmt: on\nheld = 1\n",
        held,
    );
}

test "a format skip statement is reproduced and the next one is not" {
    const gpa = std.testing.allocator;
    const source = "held   =   1  # fmt: skip\nother   =   2\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    const held = try tuned.formatted(source, .line_feed, true, .double);

    try std.testing.expectEqualStrings("held   =   1  # fmt: skip\nother = 2\n", held);
}

test "a range over the middle statement changes only that statement" {
    const gpa = std.testing.allocator;
    const source = "x = 1\ny   =   2\nz = 3\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    const ranged = try tuned.ranged(source, .{ .offset = 8, .length = 1 });

    try std.testing.expectEqualStrings("y   =   2\n", ranged.span.text(source));
    try std.testing.expectEqualStrings("y = 2\n", ranged.text);
}

test "a range edit applied to the file matches ruff" {
    const gpa = std.testing.allocator;
    const bracketed: Span = .{ .offset = 4, .length = 1 };
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    var buffer: [path_bytes_max]u8 = undefined;

    try std.testing.expectEqualStrings(
        "x=1\nprint(y)\nz=3\n",
        try applied(&tuned, &buffer, "x=1\nprint( y )\nz=3\n", bracketed),
    );

    try std.testing.expectEqualStrings(
        "x=1\nresult = call(a, b)\ny=2\n",
        try applied(&tuned, &buffer, "x=1\nresult = call(\n    a, b\n)\ny=2\n", .{
            .offset = 20,
            .length = 1,
        }),
    );

    try std.testing.expectEqualStrings(
        "x=1\n@dec\ndef f(a):\n    pass\ny=2\n",
        try applied(&tuned, &buffer, "x=1\n@dec\ndef f( a ):\n    pass\ny=2\n", .{
            .offset = 10,
            .length = 1,
        }),
    );

    try std.testing.expectEqualStrings(
        "x=1\nprint(y)  # note\nz=3\n",
        try applied(&tuned, &buffer, "x=1\nprint( y )  # note\nz=3\n", bracketed),
    );
}

test "a range over two statements covers both" {
    const gpa = std.testing.allocator;
    const source = "x   =   1\ny   =   2\nz = 3\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    const ranged = try tuned.ranged(source, .{ .offset = 0, .length = 12 });

    try std.testing.expectEqualStrings("x   =   1\ny   =   2\n", ranged.span.text(source));
    try std.testing.expectEqualStrings("x = 1\ny = 2\n", ranged.text);
}

test "a range that meets no statement reports none" {
    const gpa = std.testing.allocator;
    const source = "x = 1\n";
    var tuned: Tuned = undefined;

    try tuned.init(gpa);
    defer tuned.deinit(gpa);

    const refused = tuned.ranged(source, .{ .offset = 6, .length = 0 });

    try std.testing.expectError(error.SourceInvalid, refused);
}

test "formatting keeps every word it was given" {
    const gpa = std.testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, arena_bytes_max);
    defer out.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |fixture| {
        try held.format(fixture.source, &out);

        _ = arena.reset(.retain_capacity);

        const before = try held.words(arena.allocator(), fixture.source);
        const after = try held.words(arena.allocator(), out.const_slice());

        try expect_words(fixture.name, &.{ .after = after, .before = before });
    }
}

test "a statement drops the parentheses that only group its operand" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "while (i > 0):\n    pass\nif (a and b):\n    pass\nelif (c):\n    pass\n" ++
        "assert (x), (y)\nfor (i, row) in (held):\n    pass\n";

    const wanted = "while i > 0:\n    pass\nif a and b:\n    pass\nelif c:\n    pass\n" ++
        "assert x, y\nfor i, row in held:\n    pass\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a pair the grammar wants is kept" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "u = (v := 10)\n\n\ndef f():\n    return (a, b)\n    return (a,)\n" ++
        "    return ()\n    return (x for x in y)\n    return (a)[0]\n";

    try std.testing.expectEqualStrings(source, try runner.format(source));
    try std.testing.expectEqualStrings(source, try runner.format(source));
}

test "a pair the line needs back is kept" {
    const gpa = std.testing.allocator;

    const source = "def f():\n" ++
        "    if (aaaaaaaaaaaaaaaaaaaaaaaaa and bbbbbbbbbbbbbbbbbbbbbbbbbbbb and " ++
        "cccccccccccccccccccccc):\n        pass\n";

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, arena_bytes_max);
    defer out.deinit(gpa);

    try held.format(source, &out);
    try require(lines_fit(out.const_slice(), line_width_max), "{s}", .{out.const_slice()});
}

test "a format field leaves the literal a value the parentheses may hold" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "def f(context, name):\n" ++
        "    context[\"widget\"][\"attrs\"][\"aria-describedby\"] = " ++
        "f\"plain_{name}_value_that_is_long12\"\n";

    const wanted = "def f(context, name):\n" ++
        "    context[\"widget\"][\"attrs\"][\"aria-describedby\"] = (\n" ++
        "        f\"plain_{name}_value_that_is_long12\"\n    )\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a bare tuple takes the parentheses the reference writes around it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "__all__ = \"BaseProactorEventLoop\",\na = 1, 2\nb = 1,\nd = \"x\", \"y\",\n" ++
        "\n\ndef g():\n    return 1,\n\n\ndef h():\n    return bytes([1, 2, 3, 4]),\n";

    const wanted = "__all__ = (\"BaseProactorEventLoop\",)\na = 1, 2\nb = (1,)\nd = (\n" ++
        "    \"x\",\n    \"y\",\n)\n\n\ndef g():\n    return (1,)\n\n\ndef h():\n" ++
        "    return (bytes([1, 2, 3, 4]),)\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a value takes the parentheses the reference writes where no bracket parts it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "def f():\n" ++
        "    aaaaaaaaaaaaaaaaaaa = salted_hmac(key_salt, self.password, secret=secret, " ++
        "alg=\"x\").hex()\n" ++
        "    ccccccccccccccccccc = salted_hmac(key_salt, self.password, " ++
        "sec=secret).hexdigest().upper()\n" ++
        "    ddddddddddddddddddd = " ++
        "alpha.beta.gamma.delta.epsilon.zeta.eta.theta.iota.kappa.lambdaa.mu\n" ++
        "    ggggggggggggggggggg = await " ++
        "cls.get_model_class().objects.filter(expire=now()).adelete_now()\n" ++
        "    frame_no_here = ((time - self.start_time) * self.speed) / (self.interval / 1000.0) " ++
        "+ off\n" ++
        "    response_ab_c = await sync_to_async(response.render, " ++
        "thread_sensitive=True_value_xyz)()\n" ++
        "    hhhhhhhhhhhhhhhhhhh = some_dictionary_name[\"a key that is long\"][\"another key " ++
        "here\"][\"m\"]\n";

    const wanted = "def f():\n    aaaaaaaaaaaaaaaaaaa = salted_hmac(\n" ++
        "        key_salt, self.password, secret=secret, alg=\"x\"\n    ).hex()\n" ++
        "    ccccccccccccccccccc = (\n" ++
        "        salted_hmac(key_salt, self.password, sec=secret).hexdigest().upper()\n    )\n" ++
        "    ddddddddddddddddddd = (\n" ++
        "        alpha.beta.gamma.delta.epsilon.zeta.eta.theta.iota.kappa.lambdaa.mu\n    )\n" ++
        "    ggggggggggggggggggg = (\n" ++
        "        await cls.get_model_class().objects.filter(expire=now()).adelete_now()\n    )\n" ++
        "    frame_no_here = ((time - self.start_time) * self.speed) / (\n" ++
        "        self.interval / 1000.0\n    ) + off\n    response_ab_c = await sync_to_async(\n" ++
        "        response.render, thread_sensitive=True_value_xyz\n    )()\n" ++
        "    hhhhhhhhhhhhhhhhhhh = some_dictionary_name[\"a key that is long\"][\n" ++
        "        \"another key here\"\n    ][\"m\"]\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a header takes the parentheses its condition needs and closes them on the colon" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "def f():\n" ++
        "    if caller_frame and not caller_frame.f_trace and caller_frame is not " ++
        "self.botframe_x:\n        pass\n" ++
        "    if " ++
        "some_object.attribute_one.attribute_two.attribute_three.attribute_four.attr_fivex:\n" ++
        "        pass\n" ++
        "    while some_dictionary[\"a key that is long\"][\"another key here\"][\"and one more " ++
        "key!!\"]:\n        pass\n" ++
        "    return long_call_name(argument_one, argument_two, argument_three_here), " ++
        "False_value_x\n";

    const wanted = "def f():\n    if (\n        caller_frame\n" ++
        "        and not caller_frame.f_trace\n        and caller_frame is not self.botframe_x\n" ++
        "    ):\n        pass\n" ++
        "    if " ++
        "some_object.attribute_one.attribute_two.attribute_three.attribute_four.attr_fivex:\n" ++
        "        pass\n" ++
        "    while some_dictionary[\"a key that is long\"][\"another key here\"][\n" ++
        "        \"and one more key!!\"\n    ]:\n        pass\n    return long_call_name(\n" ++
        "        argument_one, argument_two, argument_three_here\n    ), False_value_x\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a word that opens a statement takes the pair its own operand needs" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "async def f():\n" ++
        "    assert " ++
        "some_object.attribute_one.attribute_two.attribute_three.attribute_four.attrxyz\n" ++
        "    assert some_object.attribute_one.attribute_two.attribute_three.attrxy, \"a message " ++
        "ok!\"\n" ++
        "    await " ++
        "some_object.attribute_one.attribute_two.attribute_three.attribute_four.attribxyz\n" ++
        "    with " ++
        "some_object.attribute_one.attribute_two.attribute_three.attribute_four.attribxyz:\n" ++
        "        pass\n" ++
        "    with GzipFile(filename=filename, mode=\"wb\", compresslevel=6, fileobj=buf) as " ++
        "zfile_ab:\n        pass\n";

    const wanted = "async def f():\n    assert (\n" ++
        "        " ++
        "some_object.attribute_one.attribute_two.attribute_three.attribute_four.attrxyz\n    )\n" ++
        "    assert some_object.attribute_one.attribute_two.attribute_three.attrxy, (\n" ++
        "        \"a message ok!\"\n    )\n    await (\n" ++
        "        " ++
        "some_object.attribute_one.attribute_two.attribute_three.attribute_four.attribxyz\n" ++
        "    )\n    with (\n" ++
        "        " ++
        "some_object.attribute_one.attribute_two.attribute_three.attribute_four.attribxyz\n" ++
        "    ):\n        pass\n    with GzipFile(\n" ++
        "        filename=filename, mode=\"wb\", compresslevel=6, fileobj=buf\n" ++
        "    ) as zfile_ab:\n        pass\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a docstring a comment stands above owes the comment below it a cap" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "#!/bin/sh\n\"\"\"Doc.\"\"\"\n# a remark\n\n\nimport os\n";
    const wanted = "#!/bin/sh\n\"\"\"Doc.\"\"\"\n# a remark\n\nimport os\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a join takes the quote that spells its parts with the fewest backslashes" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "def f(self, bits):\n" ++
        "    a = '\"count\" in %r tag expected exactly ' \"one keyword argument.\"\n" ++
        "    b = \"No handlers could be found for logger\" \" \\\"%s\\\"\\n\" % self.name\n" ++
        "    c = \"plain part one \" \"and plain part two\"\n";

    const wanted = "def f(self, bits):\n" ++
        "    a = '\"count\" in %r tag expected exactly one keyword argument.'\n" ++
        "    b = 'No handlers could be found for logger \"%s\"\\n' % self.name\n" ++
        "    c = \"plain part one and plain part two\"\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a format field is written with the spacing the expression it holds takes" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "def f(a, b, ip_str, x, width, items):\n    p = f\"{a+1}\"\n" ++
        "    q = f\"{f(a,b)}\"\n" ++
        "    r = f\"{ip_str[:45]}({len(ip_str)-90} chars elided){ip_str[-45:]}\"\n" ++
        "    s = f\"{-a}\"\n    t = f\"{not a}\"\n    v = f\"{f(a=1,b=2)}\"\n    w = f\"{x=}\"\n" ++
        "    y = f\"{x!r}\"\n    z = f\"{x:{width}}\"\n    aa = f\"{a.b.c(d)[e]}\"\n" ++
        "    ac = f\"{ {'k': 1} }\"\n    ad = f\"{a**2}\"\n    ah = f\"{(lambda q: q+1)}\"\n" ++
        "    ai = f'{a<b and c>=d}'\n";

    const wanted = "def f(a, b, ip_str, x, width, items):\n    p = f\"{a + 1}\"\n" ++
        "    q = f\"{f(a, b)}\"\n" ++
        "    r = f\"{ip_str[:45]}({len(ip_str) - 90} chars elided){ip_str[-45:]}\"\n" ++
        "    s = f\"{-a}\"\n    t = f\"{not a}\"\n    v = f\"{f(a=1, b=2)}\"\n" ++
        "    w = f\"{x=}\"\n    y = f\"{x!r}\"\n    z = f\"{x:{width}}\"\n" ++
        "    aa = f\"{a.b.c(d)[e]}\"\n    ac = f\"{ {'k': 1} }\"\n    ad = f\"{a**2}\"\n" ++
        "    ah = f\"{(lambda q: q + 1)}\"\n    ai = f\"{a < b and c >= d}\"\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a join is measured with the separator the group holding it owes" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "held = {\n    \"key\": {\n" ++
        "        \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n" ++
        "        \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\n    },\n}\n";

    const wanted = "held = {\n    \"key\": {\n" ++
        "        " ++
        "\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\n" ++
        "    },\n}\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a join the separator takes past the width parts where it stands" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "held = {\n    \"key\": {\n" ++
        "        \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n" ++
        "        \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\n    },\n}\n";

    try std.testing.expectEqualStrings(source, try runner.format(source));
    try std.testing.expectEqualStrings(source, try runner.format(source));
}

test "a comment under a module docstring keeps the one line it owes" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "\"\"\"Doc.\"\"\"\n\n# note\n\n\nimport sys\n";
    const wanted = "\"\"\"Doc.\"\"\"\n\n# note\n\nimport sys\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a pair holding a product is no unpacking and goes" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "def f():\n    return (a * b)\n";
    const wanted = "def f():\n    return a * b\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a comment past the statement keeps the pair it owes" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "def g(new_args, field):\n    new_args[field] = (\n        \"X\" * 250\n" ++
        "    )  # a value that runs the line it stands on well past the width it answers to.\n";

    try std.testing.expectEqualStrings(source, try runner.format(source));
    try std.testing.expectEqualStrings(source, try runner.format(source));
}

test "a pair whose head fits goes and the bracket it holds parts" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "def h():\n" ++
        "    cfile = (importlib.util.cache_from_source(fullname_value, " ++
        "optimization=option_value))\n";

    const wanted = "def h():\n" ++
        "    cfile = importlib.util.cache_from_source(fullname_value, " ++
        "optimization=option_value)\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a pair whose head runs past the width stays" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "def i(task_backends):\n    if True:\n" ++
        "        task_backends._settings = task_backends.settings = (\n" ++
        "            task_backends.configure_settings(None)\n        )\n";

    try std.testing.expectEqualStrings(source, try runner.format(source));
    try std.testing.expectEqualStrings(source, try runner.format(source));
}

test "an import list takes the parentheses the width needs and no others" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "from _csv import Error, writer, reader, register_dialect, " ++
        "unregister_dialect, get_dialect\nfrom x import (a, b)\n";

    const wanted = "from _csv import (\n    Error,\n    writer,\n    reader,\n" ++
        "    register_dialect,\n    unregister_dialect,\n    get_dialect,\n)\n" ++
        "from x import a, b\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "an import list of one name takes the separator it parts with" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "def f():\n    if True:\n        if True:\n            if True:\n" ++
        "                if True:\n                    if True:\n" ++
        "                        if True:\n                            if True:\n" ++
        "                                from pip._vendor.rich._win32_console import " ++
        "LegacyWindowsTerm\n";

    const wanted = "def f():\n    if True:\n        if True:\n            if True:\n" ++
        "                if True:\n                    if True:\n" ++
        "                        if True:\n                            if True:\n" ++
        "                                from pip._vendor.rich._win32_console import (\n" ++
        "                                    LegacyWindowsTerm,\n" ++
        "                                )\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a dict entrys break goes into the value the key leaves room for" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "d = {\n" ++
        "    \"%s__pkXXX\" % self.content_type_field_name: " ++
        "ContentType.objects.db_manager(usingxxxx),\n" ++
        "    \"%s__inXX\" % GeoColumn.table_name_col(): [\"gis_neighborhoodxxx\", " ++
        "\"gis_householdxxxx\"],\n" ++
        "    \"_prefetch_related_val_%sXX\" % f.attnamex: \"%s.%s\" % (qn(join_table), " ++
        "qn(source_col)),\n" ++
        "    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaXX\" % " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbb: cc,\n" ++
        "    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaXXX\" % bbbbbbbbbbbbbbbbbbbbbbbbb: " ++
        "ccccccccccccccccccccc,\n}\n";

    const wanted = "d = {\n" ++
        "    \"%s__pkXXX\" % self.content_type_field_name: ContentType.objects.db_manager(\n" ++
        "        usingxxxx\n    ),\n    \"%s__inXX\" % GeoColumn.table_name_col(): [\n" ++
        "        \"gis_neighborhoodxxx\",\n        \"gis_householdxxxx\",\n    ],\n" ++
        "    \"_prefetch_related_val_%sXX\" % f.attnamex: \"%s.%s\"\n" ++
        "    % (qn(join_table), qn(source_col)),\n" ++
        "    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaXX\"\n" ++
        "    % bbbbbbbbbbbbbbbbbbbbbbbbb: cc,\n    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaXXX\"\n" ++
        "    % bbbbbbbbbbbbbbbbbbbbbbbbb: ccccccccccccccccccccc,\n}\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a trailing comment run past a closed block takes the gap the source wrote" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "if x:\n\n    def held():\n        return 1\n\nelse:\n\n    def held():\n" ++
        "        return 2\n\n#\n# a run the blank below detaches\n#\n\nclass S:\n    pass\n\n\n" ++
        "def other():\n    return 3\n\n# a run that leads the statement below\ny = 2\n";

    const wanted = "if x:\n\n    def held():\n        return 1\n\nelse:\n\n    def held():\n" ++
        "        return 2\n\n#\n# a run the blank below detaches\n#\n\n\nclass S:\n    pass\n\n" ++
        "\ndef other():\n    return 3\n\n\n# a run that leads the statement below\ny = 2\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "an element a comment defers opens its groups at an f string too" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "a = [\n    (x, y),\n    # a remark\n    f\"aaa\" if PYPY else \"0-0-0\",\n" ++
        "]\n";

    try std.testing.expectEqualStrings(source, try runner.format(source));
    try std.testing.expectEqualStrings(source, try runner.format(source));
}

test "a target list takes the pair the values own wrap leaves no room for" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "class C:\n    def f(self, chunk):\n        try:\n" ++
        "            wFormatTag, self._nchannels, self._framerate, dwAvgBytesPerSec, " ++
        "wBlockAlign = struct.unpack_from(\"<HHLLH\", chunk.read(14))\n" ++
        "        except struct.error:\n            raise EOFError from None\n" ++
        "        wFormatTag, self._nchannels, wBlockAlign = struct.unpack_from(\"<HHLLH\", " ++
        "chunk)\n";

    const wanted = "class C:\n    def f(self, chunk):\n        try:\n            (\n" ++
        "                wFormatTag,\n                self._nchannels,\n" ++
        "                self._framerate,\n                dwAvgBytesPerSec,\n" ++
        "                wBlockAlign,\n" ++
        "            ) = struct.unpack_from(\"<HHLLH\", chunk.read(14))\n" ++
        "        except struct.error:\n            raise EOFError from None\n" ++
        "        wFormatTag, self._nchannels, wBlockAlign = struct.unpack_from(\"<HHLLH\", " ++
        "chunk)\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a unary prefixs power operand takes the parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "a = -2**31\nb = ~a ** 2\nc = -256 ** (digits - 1)\nd = -(-1) ** self._sign\n" ++
        "e = 2**31\nf = a**-b\ng = -2**31 + 1\nh = not a**2\n";

    const wanted = "a = -(2**31)\nb = ~(a**2)\nc = -(256 ** (digits - 1))\n" ++
        "d = -((-1) ** self._sign)\ne = 2**31\nf = a**-b\ng = -(2**31) + 1\nh = not (a**2)\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a unary power operand inside a larger expression takes the parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "x = -a**b, c\nlo, hi = -2**1024, 2**1024\nv = a != +c ** -a\n" ++
        "v = x - c ** ~m ** -a\nv = +c ** -a\n";

    const wanted = "x = -(a**b), c\nlo, hi = -(2**1024), 2**1024\nv = a != +(c**-a)\n" ++
        "v = x - c ** ~(m**-a)\nv = +(c**-a)\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a targets last bracket parts where the values own head runs past the width" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "obj.fields[\"groups\"].help_text = \"These groups give the users the " ++
        "different rights they hold\"\n" ++
        "obj.fieldsandmore[\"groups\"] = \"These groups give the users the different rights " ++
        "they hold\"\n" ++
        "obj.fields[\"action\"].choices = " ++
        "self.get_the_action_choices_for_this_given_location(request)\n" ++
        "obj.fields[\"action\"].choices = " ++
        "self.get_the_action_choices_for_this_given_location_and_more(request)\n";

    const wanted = "obj.fields[\n    \"groups\"\n" ++
        "].help_text = \"These groups give the users the different rights they hold\"\n" ++
        "obj.fieldsandmore[\"groups\"] = (\n" ++
        "    \"These groups give the users the different rights they hold\"\n)\n" ++
        "obj.fields[\"action\"].choices = self.get_the_action_choices_for_this_given_location(\n" ++
        "    request\n)\nobj.fields[\n    \"action\"\n" ++
        "].choices = self.get_the_action_choices_for_this_given_location_and_more(request)\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a chains pair stands at the last target whose own head fits" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "self.hideid = self.keypressid = self.listupdateid = self.winconfigid = " ++
        "self.keyreleaseid = self.doubleclickid = None\n" ++
        "real_test_settings[\"USER\"] = real_settings[\"USER\"] = test_settings[\"USER\"] = (\n" ++
        "    self.connection.settings_dict[\"USER\"]\n) = parameters[\"user\"]\n";

    const wanted = "self.hideid = self.keypressid = self.listupdateid = self.winconfigid = (\n" ++
        "    self.keyreleaseid\n) = self.doubleclickid = None\n" ++
        "real_test_settings[\"USER\"] = real_settings[\"USER\"] = test_settings[\n    \"USER\"\n" ++
        "] = self.connection.settings_dict[\"USER\"] = parameters[\"user\"]\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a wrapped tuple breaks each element only when the element does not fit" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "if x:\n" ++
        "    aaaa_aaaa_aaaa_aaaa_aaaa, bbbb_bbbb_bbbb_bbbb_bbbb = xxxxxxxxxxxxxxxxxx + ptr_fi" ++
        "eld.byte_offset, xxxxxxxxxxxxxxxxxx + len_field.byte_offset\n";

    const wanted = "if x:\n" ++
        "    aaaa_aaaa_aaaa_aaaa_aaaa, bbbb_bbbb_bbbb_bbbb_bbbb = (\n" ++
        "        xxxxxxxxxxxxxxxxxx + ptr_field.byte_offset,\n" ++
        "        xxxxxxxxxxxxxxxxxx + len_field.byte_offset,\n" ++
        "    )\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a comparison closing on a multiline string keeps the pair it breaks in" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "assert (result == \"\"\"a\nb\"\"\")\n",
            .wanted = "assert (\n    result\n    == \"\"\"a\nb\"\"\"\n)\n",
        },
        .{
            .source = "x = (f(result) == \"\"\"a\nb\"\"\")\n",
            .wanted = "x = (\n    f(result)\n    == \"\"\"a\nb\"\"\"\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a prefix on a multiline string takes no pair" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "assert not \"\"\"a\nb\"\"\"\n" },
        .{ .source = "assert (not \"\"\"a\nb\"\"\")\n", .wanted = "assert not \"\"\"a\nb\"\"\"\n" },
        .{ .source = "x = ~\"\"\"a\nb\"\"\"\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a multiline string leads its operator only where ruff lets it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = \"\"\"a\nb\"\"\" and f(x)\n",
            .wanted = "x = (\n    \"\"\"a\nb\"\"\"\n    and f(x)\n)\n",
        },
        .{ .source = "x = \"\"\"a\nb\"\"\" == f(x) == g(y)\n" },
        .{
            .source = "x = \"\"\"a\nb\"\"\".format(a) + f(x)\n",
            .wanted = "x = (\n    \"\"\"a\nb\"\"\".format(a)\n    + f(x)\n)\n",
        },
        .{ .source = "x = not \"\"\"a\nb\"\"\" == f(x)\n" },
        .{
            .source = "x = \"\"\"a\nb\"\"\" ** 2\n",
            .wanted = "x = (\n    \"\"\"a\nb\"\"\"\n    ** 2\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an arithmetic expression statement takes the pair its width needs" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa >> bbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbb\n",
            .wanted = "(\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "    >> bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n)\n",
        },
        .{ .source = "x = 1\na + b\n" },
        .{ .source = "if x:\n    a + b\n" },
        .{
            .source = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa * bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbb\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda body that spans lines keeps the pairs ruff gives it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (lambda: \"\"\"a\nb\"\"\")\n",
            .wanted = "x = lambda: (\n    \"\"\"a\nb\"\"\"\n)\n",
        },
        .{
            .source = "assert (lambda: \"\"\"a\nb\"\"\")\n",
            .wanted = "assert (\n    lambda: (\n        \"\"\"a\nb\"\"\"\n    )\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a pair that leaves the head past the width is not taken" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "xxxxxx = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb(c)\n",
            .wanted = "xxxxxx = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb(\n    c\n)\n",
        },
        .{
            .source = "assert x, aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaa.bbbbbbbbbbbbbbbbbbb(c)\n",
            .wanted = "assert x, (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbb" ++
                "bbbbbbbb" ++
                "b(\n        c\n    )\n)\n",
        },
        .{
            .source = "with aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.b" ++
                "bbbbbbbbbbbbbbbbbb(c) as f:\n    pass\n",
            .wanted = "with (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbb" ++
                "bbbbbbbb" ++
                "b(\n        c\n    ) as f\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comparison holding a multiline call keeps its pair" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "assert f(\"\"\"a\nb\"\"\") == y\n";
    const wanted = "assert (\n    f(\"\"\"a\nb\"\"\")\n    == y\n)\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a broken power spaces its operator and splits inside a pair" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ** bbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n",
            .wanted = "x = (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "    ** bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n)\n",
        },
        .{
            .source = "x = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ** bbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)\n",
            .wanted = "x = (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "    ** bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n)\n",
        },
        .{
            .source = "x = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.b(c).d ** bbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbb)\n",
            .wanted = "x = (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.b(c).d\n" ++
                "    ** bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a negated power breaks inside the parentheses it takes" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = -aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb ** 2\n",
            .wanted = "x = -(\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb**2" ++
                "\n)\n",
        },
        .{
            .source = "x = not aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb ** 2\n",
            .wanted = "x = not (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb**2" ++
                "\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an operator whose right side opens with a comment stands alone" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (\n    aaaa +  # comment\n    # leading\n    bbbb\n)\n",
            .wanted = "x = (\n    aaaa  # comment\n    +\n    # leading\n    bbbb\n)\n",
        },
        .{
            .source = "x = (\n    aaaa +  # c1\n    # c2\n    # c3\n    bbbb\n)\n",
            .wanted = "x = (\n    aaaa  # c1\n    +\n    # c2\n    # c3\n    bbbb\n)\n",
        },
        .{
            .source = "x = (\n    aaaa and  # comment\n    # leading\n    bbbb\n)\n",
            .wanted = "x = (\n    aaaa  # comment\n    and\n    # leading\n    bbbb\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an escaped concatenation joins before another that ends the file without a newline" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "('a''e\\x1f')('' '')", .wanted = "(\"ae\\x1f\")(\"\")\n" },
        .{ .source = "('a''e\\x1f')['' '']", .wanted = "(\"ae\\x1f\")[\"\"]\n" },
        .{ .source = "('a''e\\x1f') + ('' '')", .wanted = "(\"ae\\x1f\") + (\"\")\n" },
        .{ .source = "x = 'a' 'b\\n'; f('' '')", .wanted = "x = \"ab\\n\"\nf(\"\")\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a concatenation a comment interrupts keeps its parts" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (\n    \"a\" \"b\" +  # comment\n    # leading\n    bbbb + cccc\n)\n",
            .wanted = "x = (\n" ++
                "    \"a\"\n    \"b\" +  # comment\n    # leading\n    bbbb\n    + cccc\n)\n",
        },
        .{
            .source = "x = (\n    \"a\" \"b\" +\n    # leading\n    bbbb\n)\n",
            .wanted = "x = (\n    \"a\"\n    \"b\" +\n    # leading\n    bbbb\n)\n",
        },
        .{
            .source = "x = (\n    y + \"a\" \"b\"  # comment\n)\n",
            .wanted = "x = (\n    y + \"ab\"  # comment\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a for target breaks first when its line runs past the width" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n" ++
                "    if x:\n" ++
                "        for key, value in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbb" ++
                "bbbbbbbb" ++
                "bbbbb.items():\n            pass\n",
            .wanted = "def f():\n" ++
                "    if x:\n" ++
                "        for (\n" ++
                "            key,\n" ++
                "            value,\n" ++
                "        ) in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbb" ++
                ".items()" ++
                ":\n            pass\n",
        },
        .{
            .source = "def f():\n" ++
                "    if x:\n" ++
                "        for path in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbb[cccccccccccccccc]:\n            pass\n",
            .wanted = "def f():\n" ++
                "    if x:\n" ++
                "        for (\n" ++
                "            path\n" ++
                "        ) in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbb[" ++
                "\n            cccccccccccccccc\n        ]:\n            pass\n",
        },
        .{
            .source = "def f():\n" ++
                "    if x:\n" ++
                "        for (a, b), value in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.b" ++
                "bbbbbbbb" ++
                "bbbbbbbb.items():\n            pass\n",
            .wanted = "def f():\n" ++
                "    if x:\n" ++
                "        for (\n" ++
                "            (a, b),\n" ++
                "            value,\n" ++
                "        ) in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbb" ++
                ".items()" ++
                ":\n            pass\n",
        },
        .{
            .source = "def f():\n" ++
                "    if x:\n" ++
                "        for key, value in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbb:\n            pass\n",
            .wanted = "def f():\n" ++
                "    if x:\n" ++
                "        for (\n" ++
                "            key,\n" ++
                "            value,\n" ++
                "        ) in (\n" ++
                "            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "\n        ):\n            pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a for target drops its parentheses unless it breaks" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n" ++
                "    if x:\n" ++
                "        for (key, value) in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bb" ++
                "bbbbbbbb" ++
                "bbbbbbb.items():\n            pass\n",
            .wanted = "def f():\n" ++
                "    if x:\n" ++
                "        for (\n" ++
                "            key,\n" ++
                "            value,\n" ++
                "        ) in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbb" ++
                ".items()" ++
                ":\n            pass\n",
        },
        .{
            .source = "def f():\n" ++
                "    if x:\n" ++
                "        for (key, value) in zip(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbb):\n            pass\n",
            .wanted = "def f():\n" ++
                "    if x:\n" ++
                "        for key, value in zip(\n" ++
                "            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
                "            bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n        ):\n          " ++
                "  pass\n",
        },
        .{
            .source = "def f():\n" ++
                "    if x:\n" ++
                "        for (key) in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbb.items():\n            pass\n",
            .wanted = "def f():\n" ++
                "    if x:\n" ++
                "        for key in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbb.items():\n            pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a for iterable takes the pair only when the target cannot break" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n" ++
                "    if x:\n" ++
                "        for x in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbb" ++
                "bbbbbbbb" ++
                "bbbb():\n            pass\n",
            .wanted = "def f():\n" ++
                "    if x:\n" ++
                "        for x in (\n" ++
                "            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbb" ++
                "bbbbbbb(" ++
                ")\n        ):\n            pass\n",
        },
        .{
            .source = "def f():\n" ++
                "    if x:\n" ++
                "        for x in \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbb" ++
                "bbbbbbbb" ++
                "bbbbb\":\n            pass\n",
            .wanted = "def f():\n" ++
                "    if x:\n" ++
                "        for x in (\n" ++
                "            \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "\"\n        ):\n            pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a bare return annotation takes the pair unless its bracket fits" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f() -> aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbb[c]:\n    pass\n",
            .wanted = "def f() -> (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "b[\n        c\n    ]\n):\n    pass\n",
        },
        .{
            .source = "def f() -> list[aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb]:\n    pass\n",
            .wanted = "def f() -> list[\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n]:\n    pass\n",
        },
        .{
            .source = "def f() -> aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbb(c):\n    pass\n",
            .wanted = "def f() -> (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "b(\n        c\n    )\n):\n    pass\n",
        },
        .{
            .source = "def f() -> aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | bbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | None:\n    pass\n",
            .wanted = "def f() -> (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "    | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    | None\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a walrus breaks ahead of its operator when its head runs long" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "if y := aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbb(c):\n    pass\n",
            .wanted = "if (\n" ++
                "    y\n" ++
                "    := aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbb(\n        c\n    )\n):\n    pass\n",
        },
        .{
            .source = "if (y := f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)):\n    pass\n",
            .wanted = "if y := f(\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n):\n    pass\n",
        },
        .{
            .source = "if (yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy := aaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbb):\n    pass\n",
            .wanted = "if (\n" ++
                "    yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy\n" ++
                "    := aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbb\n):\n    pa" ++
                "ss\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a leading bracket keeps the pair unless what follows it fits" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "if (a + b) and aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:\n    pass\n",
            .wanted = "if (\n" ++
                "    (a + b)\n" ++
                "    and aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbb\n):\n    pass\n",
        },
        .{
            .source = "if [a, b] and aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb:\n    pass\n",
            .wanted = "if (\n" ++
                "    [a, b]\n" ++
                "    and aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbb\n):\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a match guard takes the pair it needs" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "match x:\n" ++
                "    case 1 if aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbb(c):\n        pass\n",
            .wanted = "match x:\n" ++
                "    case 1 if (\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "b(\n            c\n        )\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n" ++
                "    case 1 if f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb):\n        pass\n",
            .wanted = "match x:\n" ++
                "    case 1 if f(\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n    ):\n       " ++
                " pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a case pattern takes the pair and sheds the redundant one" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "match x:\n" ++
                "    case aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "b | cccccccccccc:\n        pass\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "\n        | cccccccccccc\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n" ++
                "    case aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbb:\n        pass\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n    ):\n       " ++
                " pass\n",
        },
        .{
            .source = "case(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)\n",
            .wanted = "case(\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n)\n",
        },
        .{
            .source = "match x:\n    case (-1 + 2j):\n        pass\n",
            .wanted = "match x:\n    case -1 + 2j:\n        pass\n",
        },
        .{ .source = "match x:\n    case (a,):\n        pass\n" },
        .{
            .source = "match x:\n    case (1 | 2):\n        pass\n",
            .wanted = "match x:\n    case 1 | 2:\n        pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an over-long match subject wraps the way a returned value does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "match aaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb, cccccccccccccccccccccccc:\n    case _:\n        pass\n",
            .wanted = "match (\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
                "    cccccccccccccccccccccccc,\n):\n    case _:\n        pass\n",
        },
        .{
            .source = "match some_function_name(aaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccc):\n    case _:\n        pass\n",
            .wanted = "match some_function_name(\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccc" ++
                "\n" ++
                "):\n    case _:\n        pass\n",
        },
        .{ .source = "match a, b:\n    case _:\n        pass\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an as pattern or an or pattern takes parentheses whenever it expands" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "match x:\n" ++
                "    case aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbcc as yyyyy:\n        pass\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbcc as yyyyy\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n" ++
                "    case (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbb as yyyyy):\n        pass\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbb as yyyyy\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n" ++
                "    case aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bb | ccc" ++
                "ccccccccccccccccccccccc:\n        pass\n",
            .wanted = "match x:\n" ++
                "    case (\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "        | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "        | cccccccccccccccccccccccccc\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n" ++
                "    case Cccccccccccccccccccccc(aaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbb" ++
                "b, ccccc" ++
                "ccccc) as yyyyy:\n        pass\n",
            .wanted = "match x:\n" ++
                "    case Cccccccccccccccccccccc(\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbb, cccccccccc\n" ++
                "    ) as yyyyy:\n        pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a guard takes parentheses even when the header before it overflows" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "match x:\n" ++
                "    case aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbbbb if cond:\n        pass\n",
            .wanted = "match x:\n" ++
                "    case aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbbbb if (\n        cond\n    ):\n        pass\n",
        },
        .{
            .source = "match x:\n" ++
                "    case aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbbbb if f(x):\n        pass\n",
            .wanted = "match x:\n" ++
                "    case aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbbbb if (\n        f(x)\n    ):\n        pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an over-long global or nonlocal continues with backslashes" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n" ++
                "    global aaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbb, cccccccccccccccccccc, ddddd" ++
                "dddddddd" ++
                "ddddddddd, eeeeeeeeeeeeeeee\n",
            .wanted = "def f():\n" ++
                "    global \\\n" ++
                "        aaaaaaaaaaaaaaaa, \\\n" ++
                "        bbbbbbbbbbbbbbbbbbbbb, \\\n" ++
                "        cccccccccccccccccccc, \\\n" ++
                "        dddddddddddddddddddddd, \\\n        eeeeeeeeeeeeeeee\n",
        },
        .{
            .source = "def f():\n" ++
                "    def g():\n" ++
                "        nonlocal aaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbb, cccccccccccccccccccc," ++
                " ddddddd" ++
                "ddddddddddddddd\n",
            .wanted = "def f():\n" ++
                "    def g():\n" ++
                "        nonlocal \\\n" ++
                "            aaaaaaaaaaaaaaaa, \\\n" ++
                "            bbbbbbbbbbbbbbbbbbbbb, \\\n" ++
                "            cccccccccccccccccccc, \\\n            dddddddddddddddddddddd\n",
        },
        .{
            .source = "global aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb  # c\n",
        },
        .{
            .source = "global a, b\n" ++
                "global aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaa" ++
                "aaaaaaaaaaa\n",
            .wanted = "global a, b\n" ++
                "global \\\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaa" ++
                "aaaaaaaa\n",
        },
        .{
            .source = "def f():\n" ++
                "    global aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbb; x = 1\n",
            .wanted = "def f():\n" ++
                "    global \\\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, \\\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    x = 1\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a parenthesized string that opens a body is its docstring" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n    (\"\"\"Docstring here.\"\"\")\n    return 1\n",
            .wanted = "def f():\n    \"\"\"Docstring here.\"\"\"\n    return 1\n",
        },
        .{
            .source = "class C:\n    (\n        \"doc\"\n    )\n    x = 1\n",
            .wanted = "class C:\n    \"doc\"\n\n    x = 1\n",
        },
        .{
            .source = "(\"\"\"Module doc.\"\"\")\nimport os\n",
            .wanted = "\"\"\"Module doc.\"\"\"\n\nimport os\n",
        },
        .{
            .source = "def f():\n    (  # c\n        \"doc\"\n    )\n    return 1\n",
            .wanted = "def f():\n    # c\n    \"doc\"\n    return 1\n",
        },
        .{
            .source = "def f():\n    (\"doc\" \"concat\")\n",
            .wanted = "def f():\n    \"docconcat\"\n",
        },
        .{ .source = "def f(): (\"doc\")\n", .wanted = "def f():\n    \"doc\"\n" },
        .{
            .source = "class C:\n    ((\"doc\"))\n    x = 1\n",
            .wanted = "class C:\n    \"doc\"\n\n    x = 1\n",
        },
        .{ .source = "def f():\n    x = 1\n    (\"not a doc\")\n" },
        .{ .source = "def f():\n    (\"doc\").strip()\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda whose body spans lines takes parentheses around it in a header" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "assert lambda: \"\"\"a\nb\"\"\"\n",
            .wanted = "assert (\n    lambda: (\n        \"\"\"a\nb\"\"\"\n    )\n)\n",
        },
        .{
            .source = "if lambda: \"\"\"a\nb\"\"\":\n    pass\n",
            .wanted = "if (\n    lambda: (\n        \"\"\"a\nb\"\"\"\n    )\n):\n    pass\n",
        },
        .{
            .source = "assert a, lambda: \"\"\"a\nb\"\"\"\n",
            .wanted = "assert a, (\n    lambda: (\n        \"\"\"a\nb\"\"\"\n    )\n)\n",
        },
        .{
            .source = "assert a, (lambda: \"\"\"a\nb\"\"\")\n",
            .wanted = "assert a, (\n    lambda: (\n        \"\"\"a\nb\"\"\"\n    )\n)\n",
        },
        .{
            .source = "while lambda: \"\"\"a\nb\"\"\":\n    pass\n",
            .wanted = "while (\n" ++
                "    lambda: (\n        \"\"\"a\nb\"\"\"\n    )\n):\n    pass\n",
        },
        .{
            .source = "for a in lambda: \"\"\"a\nb\"\"\":\n    pass\n",
            .wanted = "for a in (\n" ++
                "    lambda: (\n        \"\"\"a\nb\"\"\"\n    )\n):\n    pass\n",
        },
        .{
            .source = "if x:\n    pass\nelif lambda: \"\"\"a\nb\"\"\":\n    pass\n",
            .wanted = "if x:\n" ++
                "    pass\nelif (\n    lambda: (\n        \"\"\"a\nb\"\"\"\n    )\n):\n    pass\n",
        },
        .{
            .source = "match x:\n    case y if lambda: \"\"\"a\nb\"\"\":\n        pass\n",
            .wanted = "match x:\n" ++
                "    case y if (\n" ++
                "        lambda: (\n            \"\"\"a\nb\"\"\"\n        )\n    ):\n        pas" ++
                "s\n",
        },
        .{
            .source = "assert lambda: \"\"\"a\nb\"\"\", \"message\"\n",
            .wanted = "assert (\n" ++
                "    lambda: (\n        \"\"\"a\nb\"\"\"\n    )\n), \"message\"\n",
        },
        .{ .source = "assert lambda: x\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an over-long lambda in a header takes the pair around the whole lambda" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "assert aaaaaaaaaaaaaaaaaa, lambda: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n",
            .wanted = "assert aaaaaaaaaaaaaaaaaa, (\n" ++
                "    lambda: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbb" ++
                "\n)\n",
        },
        .{
            .source = "assert lambda: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbb, \"m\"\n",
            .wanted = "assert (\n" ++
                "    lambda: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbb" ++
                "\n), \"m\"\n",
        },
        .{
            .source = "while lambda: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbb:\n    pass\n",
            .wanted = "while (\n" ++
                "    lambda: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbb" ++
                "\n):\n    pass\n",
        },
        .{
            .source = "for x in lambda: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbb:\n    pass\n",
            .wanted = "for x in (\n" ++
                "    lambda: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbb" ++
                "\n):\n    pass\n",
        },
        .{
            .source = "match x:\n" ++
                "    case y if lambda: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbb:\n        pass\n",
            .wanted = "match x:\n" ++
                "    case y if (\n" ++
                "        lambda: (\n" ++
                "            bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbb" ++
                "\n        )\n    ):\n        pass\n",
        },
        .{
            .source = "def f():\n" ++
                "    if q:\n" ++
                "        for aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb in l" ++
                "ambda: q" ++
                ":  # trailing comment\n            pass\n        else:\n            pass\n",
            .wanted = "def f():\n" ++
                "    if q:\n" ++
                "        for aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb in (" ++
                "\n" ++
                "            lambda: q\n" ++
                "        ):  # trailing comment\n            pass\n        else:\n            pa" ++
                "ss\n",
        },
        .{ .source = "assert a, lambda: b\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a parenthesized value with only a trailing comment loses its pair when it fits" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = (\n    a  # comment\n)\n", .wanted = "x = a  # comment\n" },
        .{ .source = "x = (\n    \"ab\"  # comment\n)\n", .wanted = "x = \"ab\"  # comment\n" },
        .{ .source = "x = (\n    a.b  # comment\n)\n" },
        .{
            .source = "x = (\n    \"a\" \"b\"  # comment\n)\n",
            .wanted = "x = \"ab\"  # comment\n",
        },
        .{
            .source = "x = (\n    f\"x{a}\"  # comment\n)\n",
            .wanted = "x = f\"x{a}\"  # comment\n",
        },
        .{ .source = "x = (\n    [a]  # comment\n)\n", .wanted = "x = [a]  # comment\n" },
        .{
            .source = "def g():\n    return (\n    a  # comment\n)\n",
            .wanted = "def g():\n    return a  # comment\n",
        },
        .{
            .source = "def g():\n    assert (\n    a  # comment\n)\n",
            .wanted = "def g():\n    assert (\n        a  # comment\n    )\n",
        },
        .{
            .source = "def g():\n    x += (\n    a  # comment\n)\n",
            .wanted = "def g():\n    x += a  # comment\n",
        },
        .{
            .source = "x = (\n" ++
                "    40  # a very long comment that pushes the unwrapped line past the line widt" ++
                "h limit" ++
                "\n)\n",
            .wanted = "x = 40  # a very long comment that pushes the unwrapped line past th" ++
                "e line width limit\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment riding an inner opening bracket leaves the outer pair free to go" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (\n    \"a\" \"b\" % (  # comment\n        bbbb\n    )\n)\n",
            .wanted = "x = \"ab\" % (  # comment\n    bbbb\n)\n",
        },
        .{
            .source = "x = (\n    \"a\" \"b\".format(  # comment\n        bbbb\n    )\n)\n",
            .wanted = "x = \"ab\".format(  # comment\n    bbbb\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "scouted lambda and comment shapes format stably and keep what the source means" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = core_schema.typed_dict_field(\n" ++
                "    core_schema.any_schema(), serialization_exclude_if=lambda x:" ++
                " isinstance(x, int) and x >= 2 and bbbbbbbbbbbbbbb\n" ++
                ")\n",
            .wanted = "x = core_schema.typed_dict_field(\n" ++
                "    core_schema.any_schema(),\n" ++
                "    serialization_exclude_if=lambda x: (\n" ++
                "        isinstance(x, int) and x >= 2 and bbbbbbbbbbbbbbb\n" ++
                "    ),\n" ++
                ")\n",
        },
        .{
            .source = "def f():\n" ++
                "    return  # prevent recursion on a definition that was already" ++
                " visited and more words\n",
        },
        .{
            .source = "def f():\n" ++
                "    if x:\n" ++
                "        from mypy.server.deps import merge_dependencies  # Lazy " ++
                "import to speed up startup\n",
            .wanted = "def f():\n" ++
                "    if x:\n" ++
                "        from mypy.server.deps import (\n" ++
                "            merge_dependencies,\n" ++
                "        )  # Lazy import to speed up startup\n",
        },
        .{
            .source = "print(f'{x = }')\n" ++
                "print(f'{d[\"k\"] = }')\n",
            .wanted = "print(f\"{x = }\")\n" ++
                "print(f'{d[\"k\"] = }')\n",
        },
        .{
            .source = "if (\n" ++
                "    aaa  # c1\n" ++
                "    **\n" ++
                "    # own line\n" ++
                "    bbb\n" ++
                "):\n" ++
                "    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "scouted message and chain shapes format stably and keep what the source means" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def test():\n" ++
                "    InnerModel.__pydantic_complete__ = True  # pyright: ignore[r" ++
                "eportAttributeAccessIssue]\n",
        },
        .{
            .source = "assert len(args) == 1, f\"The type key of core schemas must be a " ++
                "Literal form with a single {x}\"\n",
            .wanted = "assert len(args) == 1, (\n" ++
                "    f\"The type key of core schemas must be a Literal form with a" ++
                " single {x}\"\n" ++
                ")\n",
        },
        .{
            .source = "msg = (r'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' rf\"bbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb\")\n",
            .wanted = "msg = (\n" ++
                "    r\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\" rf\"bbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbb\"\n" ++
                ")\n",
        },
        .{
            .source = "def f():\n" ++
                "    if spec is not None:\n" ++
                "        with self.file_context(file_node, options, info):\n" ++
                "            ok = ok and dataclasses_plugin.DataclassTransformer(" ++
                "defn, defn, spec, self).transform()\n" ++
                "\n" ++
                "    return ok\n" ++
                "\n" ++
                "\n" ++
                "x = a().b\n",
            .wanted = "def f():\n" ++
                "    if spec is not None:\n" ++
                "        with self.file_context(file_node, options, info):\n" ++
                "            ok = (\n" ++
                "                ok\n" ++
                "                and dataclasses_plugin.DataclassTransformer(\n" ++
                "                    defn, defn, spec, self\n" ++
                "                ).transform()\n" ++
                "            )\n" ++
                "\n" ++
                "    return ok\n" ++
                "\n" ++
                "\n" ++
                "x = a().b\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "httpx session expressions format the way ruff does and hold their output" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = against(config, \"mysql\") and ((config.db.dialect._is_maria" ++
                "db and config.db.dialect.server_version_info_long >= (10, 2)))\n",
            .wanted = "x = against(config, \"mysql\") and (\n" ++
                "    config.db.dialect._is_mariadb\n" ++
                "    and config.db.dialect.server_version_info_long >= (10, 2)\n" ++
                ")\n",
        },
        .{
            .source = "x = T\"a {b}\"\n" ++
                "y = tr\"a\\\\b\"\n",
            .wanted = "x = t\"a {b}\"\n" ++
                "y = rt\"a\\\\b\"\n",
        },
        .{
            .source = "x = \"\\N{em dash}\" + f\"{a}\\N{greek small letter pi}\"\n",
            .wanted = "x = \"\\N{EM DASH}\" + f\"{a}\\N{GREEK SMALL LETTER PI}\"\n",
        },
        .{
            .source = "if flip := (self.step < 0):\n" ++
                "    pass\n",
        },
        .{
            .source = "a.iloc[:5, f.columns.get_loc(\"A\")] = x[a.b:c, d]\n" ++
                "ser[lambda x: \"A\"] = -1\n",
            .wanted = "a.iloc[:5, f.columns.get_loc(\"A\")] = x[a.b : c, d]\n" ++
                "ser[lambda x: \"A\"] = -1\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "httpx session lambda bodies and annotations format the way ruff does and hold their output" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n" ++
                "    return succeeds_if(\n" ++
                "        lambda config: (\n" ++
                "            config.db.dialect.insert_null_pk_still_autoincrements\n" ++
                "        )\n" ++
                "    )\n",
            .wanted = "def f():\n" ++
                "    return succeeds_if(\n" ++
                "        lambda config: config.db.dialect.insert_null_pk_still_autoincrements\n" ++
                "    )\n",
        },
        .{
            .source = "class A:\n" ++
                "    previousSibling: _DocumentChildren | _ElementChildren | _DocumentFragmentCh" ++
                "ildr" ++
                "en | None\n" ++
                "    x: (int) = 5\n" ++
                "    value: Any  # Note: bytes if _CT == c_char, str if _CT == c_wchar, unavaila" ++
                "ble " ++
                "otherwise\n",
            .wanted = "class A:\n" ++
                "    previousSibling: (\n" ++
                "        _DocumentChildren | _ElementChildren | _DocumentFragmentChildren | None" ++
                "\n" ++
                "    )\n" ++
                "    x: int = 5\n" ++
                "    value: Any  # Note: bytes if _CT == c_char, str if _CT == c_wchar, unavaila" ++
                "ble " ++
                "otherwise\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "httpx session headers and bodies format the way ruff does and hold their output" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def a(self, call: CallExpr, fullname: str) -> None | tuple[list[" ++
                "str], list[Type], list[Expression], str, list[TypeVarLikeType], bool]:\n" ++
                "    pass\n",
            .wanted = "def a(\n" ++
                "    self, call: CallExpr, fullname: str\n" ++
                ") -> (\n" ++
                "    None\n" ++
                "    | tuple[list[str], list[Type], list[Expression], str, list[TypeVarLikeType]" ++
                ", bo" ++
                "ol]\n" ++
                "):\n" ++
                "    pass\n",
        },
        .{
            .source = "def f():\n" ++
                "    with self._config_wrapper_stack.push(config_wrapper), self._ns_resolver.pus" ++
                "h(cl" ++
                "s_value):\n" ++
                "        pass\n",
            .wanted = "def f():\n" ++
                "    with (\n" ++
                "        self._config_wrapper_stack.push(config_wrapper),\n" ++
                "        self._ns_resolver.push(cls_value),\n" ++
                "    ):\n" ++
                "        pass\n",
        },
        .{
            .source = "assert_type(np.where([True, True, False]), tuple[npt.Arr" ++
                "ay1D[np.intp],])\n",
        },
        .{
            .source = "getter = operator.itemgetter(*cls.__pydantic_fields__.key" ++
                "s()) if cls.__pydantic_fields__ else lambda _: 0\n",
            .wanted = "getter = (\n" ++
                "    operator.itemgetter(*cls.__pydantic_fields__.keys())\n" ++
                "    if cls.__pydantic_fields__\n" ++
                "    else lambda _: 0\n" ++
                ")\n",
        },
        .{
            .source = "class A(B):\n" ++
                "# comment\n" ++
                "    def f(self) -> None:\n" ++
                "        pass\n",
            .wanted = "class A(B):\n" ++
                "    # comment\n" ++
                "    def f(self) -> None:\n" ++
                "        pass\n",
        },
        .{
            .source = "def f():\n" ++
                "    \"\"\" \"\"\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "httpx session concatenations and format-off regions format the way ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "raise ValueError(\n" ++
                "    f\"Length of ascending ({len(ascending)})\"  # type: ignore[arg-type]\n" ++
                "    f\" != length of by ({len(by)})\"\n" ++
                ")\n",
        },
        .{
            .source = "def t():\n" ++
                "    # fmt: off\n" ++
                "    class M:\n" ++
                "        def bar(self):\n" ++
                "            pass\n" ++
                "\n" ++
                "        a: int\n" ++
                "    # fmt: on\n" ++
                "    assert M\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "httpx session assert comments and stubs format the way ruff does and hold their output" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def test():\n" ++
                "    assert a._double_x == 4  # Ensure properties with leading underscores work " ++
                "fine" ++
                " and don't become private attributes\n",
            .wanted = "def test():\n" ++
                "    assert (\n" ++
                "        a._double_x == 4\n" ++
                "    )  # Ensure properties with leading underscores work fine and don't become " ++
                "priv" ++
                "ate attributes\n",
        },
        .{
            .source = "def f(): ...\n" ++
                "def g(): ...\n" ++
                "\n" ++
                "class A: ...\n" ++
                "class B:\n" ++
                "    x: int\n" ++
                "    def h(self): ...\n" ++
                "\n" ++
                "    y: int\n" ++
                "if sys.version_info >= (3, 8):\n" ++
                "    ...\n" ++
                "else:\n" ++
                "    class C: ...\n" ++
                "z: int\n",
            .stub = true,
            .wanted = "def f(): ...\n" ++
                "def g(): ...\n" ++
                "\n" ++
                "class A: ...\n" ++
                "\n" ++
                "class B:\n" ++
                "    x: int\n" ++
                "    def h(self): ...\n" ++
                "\n" ++
                "    y: int\n" ++
                "\n" ++
                "if sys.version_info >= (3, 8): ...\n" ++
                "else:\n" ++
                "    class C: ...\n" ++
                "\n" ++
                "z: int\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        runner.held.stub = case.stub;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "pydantic and fastapi decorators and lambda entries format the way ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "class A:\n" ++
                "    x = 1\n" ++
                "\n" ++
                "    @property\n" ++
                "# c\n" ++
                "    def f(self):\n" ++
                "        pass\n",
            .wanted = "class A:\n" ++
                "    x = 1\n" ++
                "\n" ++
                "    @property\n" ++
                "    # c\n" ++
                "    def f(self):\n" ++
                "        pass\n",
        },
        .{
            .source = "_object_setattr = {\n" ++
                "    \"validate_assignment\": lambda model, name, val: model.__pydantic_validato" ++
                "r__.vali" ++
                "date_assignment(model, name, val),\n" ++
                "}\n",
            .wanted = "_object_setattr = {\n" ++
                "    \"validate_assignment\": lambda model, name, val: (\n" ++
                "        model.__pydantic_validator__.validate_assignment(model, name, val)\n" ++
                "    ),\n" ++
                "}\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "pydantic and fastapi annotations, defaults and subscripts format the way ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "class A:\n" ++
                "    get_pydantic_core_schema: Callable[[Any, GetCoreSchemaHandler], CoreSchema]" ++
                " | None " ++
                "= None\n" ++
                "    get_pydantic: Callable[[Any, X], CoreSchema] | None = some_function_name_lo" ++
                "ng_long_" ++
                "xxx\n",
            .wanted = "class A:\n" ++
                "    get_pydantic_core_schema: (\n" ++
                "        Callable[[Any, GetCoreSchemaHandler], CoreSchema] | None\n" ++
                "    ) = None\n" ++
                "    get_pydantic: Callable[[Any, X], CoreSchema] | None = (\n" ++
                "        some_function_name_long_long_xxx\n" ++
                "    )\n",
        },
        .{
            .source = "async def read_items(q: str | None = Query(default=None, min_lengt" ++
                "h=3, max_length=50, pattern=\"^fixedquery$\")):\n" ++
                "    pass\n",
            .wanted = "async def read_items(\n" ++
                "    q: str | None = Query(\n" ++
                "        default=None, min_length=3, max_length=50, pattern=\"^fixedquery$\"\n" ++
                "    ),\n" ++
                "):\n" ++
                "    pass\n",
        },
        .{
            .source = "typedefs[\"complex_long_double\"] = \"typedef union { struct {lo" ++
                "ng double r,i;}; npy_clongdouble _npy; } complex_long_double;\"\n",
            .wanted = "typedefs[\"complex_long_double\"] = (\n" ++
                "    \"typedef union { struct {long double r,i;}; npy_clongdouble _npy; } comple" ++
                "x_long_d" ++
                "ouble;\"\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "pydantic and fastapi pragmas and fields format the way ruff does and hold their output" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n" ++
                "    if x:\n" ++
                "        if y:\n" ++
                "            output += f\"ERROR: objects in {module_name}.__all__ but not in ref" ++
                "guide::" ++
                "\\n\\n\"  # noqa: E501\n",
            .wanted = "def f():\n" ++
                "    if x:\n" ++
                "        if y:\n" ++
                "            output += (\n" ++
                "                f\"ERROR: objects in {module_name}.__all__ but not in refguide:" ++
                ":\\n\\n" ++
                "\"  # noqa: E501\n" ++
                "            )\n",
        },
        .{
            .source = "a = f\"{1.:f} {0XFF}\"\n" ++
                "b = [x for x, in q]\n",
            .wanted = "a = f\"{1.0:f} {0xFF}\"\n" ++
                "b = [x for (x,) in q]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "pydantic and fastapi logic and comments format the way ruff does and hold their output" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "class A:\n" ++
                "    def f(self):\n" ++
                "        is_non_unique_col = selected_obj.ndimxxxxx and selected_obj.columns.nun" ++
                "ique() <" ++
                " len(selected_obj.c)\n" ++
                "        is_non_unique_colxxxxxxxxxxxxxxxxxxxxxx = selected_obj.columns.nunique(" ++
                ") < len(" ++
                "selected_obj.c)\n",
            .wanted = "class A:\n" ++
                "    def f(self):\n" ++
                "        is_non_unique_col = (\n" ++
                "            selected_obj.ndimxxxxx\n" ++
                "            and selected_obj.columns.nunique() < len(selected_obj.c)\n" ++
                "        )\n" ++
                "        is_non_unique_colxxxxxxxxxxxxxxxxxxxxxx = selected_obj.columns.nunique(" ++
                ") < len(" ++
                "\n" ++
                "            selected_obj.c\n" ++
                "        )\n",
        },
        .{
            .source = "x = Annotated[\n" ++
                "    TV, mapped_column(info={\"hi\": \"there\"})  # type: ignore\n" ++
                "]\n" ++
                "\n" ++
                "\n" ++
                "def f(value):\n" ++
                "    return (\n" ++
                "        isinstance(value, dict)\n" ++
                "        or isinstance(value, Mapping)\n" ++
                "        # only do immutabledict\n" ++
                "    )\n",
            .wanted = "x = Annotated[\n" ++
                "    TV, mapped_column(info={\"hi\": \"there\"})  # type: ignore\n" ++
                "]\n" ++
                "\n" ++
                "\n" ++
                "def f(value):\n" ++
                "    return (\n" ++
                "        isinstance(value, dict) or isinstance(value, Mapping)\n" ++
                "        # only do immutabledict\n" ++
                "    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "pydantic and fastapi concatenations, stubs and templates format the way ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "class A:\n" ++
                "    def test(self):\n" ++
                "        self.assert_compile(\n" ++
                "            schema.CreateTable(t),\n" ++
                "            \"CREATE TABLE t (x INTEGER, y INTEGER GENERATED \"\n" ++
                "            \"ALWAYS AS (x + 2)%s)\" % text,\n" ++
                "        )\n",
        },
        .{
            .source = "class A: ...\n" ++
                "class B: ...\n" ++
                "\n" ++
                "\n" ++
                "def f():\n" ++
                "    sub = (\n" ++
                "        Sub.model_construct()\n" ++
                "    )  # Create a Sub instance without triggering validation (e.g., using model" ++
                "_constru" ++
                "ct)\n" ++
                "    required_label_name = effective_name = (\n" ++
                "        fallback_label_name\n" ++
                "    ) = c._tq_label_xxxxxxxxxxxxxxxxxxxx\n",
            .wanted = "class A: ...\n" ++
                "\n" ++
                "\n" ++
                "class B: ...\n" ++
                "\n" ++
                "\n" ++
                "def f():\n" ++
                "    sub = Sub.model_construct()  # Create a Sub instance without triggering val" ++
                "idation " ++
                "(e.g., using model_construct)\n" ++
                "    required_label_name = effective_name = fallback_label_name = (\n" ++
                "        c._tq_label_xxxxxxxxxxxxxxxxxxxx\n" ++
                "    )\n",
        },
        .{
            .source = "a = call(\n" ++
                "    t\"SELECT id, name FROM users WHERE id >= {min_id} \"\n" ++
                "    t\"AND id <= {max_id}\"\n" ++
                ")\n" ++
                "b = call(t\"a {x!r:>{w}} \" t\"b {y}\")\n",
            .wanted = "a = call(t\"SELECT id, name FROM users WHERE id >= {min_id} AND id" ++
                " <= {max_id}\")\n" ++
                "b = call(t\"a {x!r:>{w}} b {y}\")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "pydantic and fastapi yields format the way ruff does and hold their output" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "def f():\n" ++
        "    if a:\n" ++
        "        if b:\n" ++
        "            if c:\n" ++
        "                if d:\n" ++
        "                    yield stub_parameter_stub_arg_variable_name_is_not_keyword_onlyxxxx" ++
        "xx\n" ++
        "                    yield stub_parameter.stub_arg_variable_name.is_not_keyword_onlyxxxx" ++
        "x\n" ++
        "                    yield stub_parameter_stub_arg + variable_name_is_not_keyword_onlyxx" ++
        "xx\n" ++
        "                    yield stub_parameter_stub_arg(variable_name_is_not_keyword_onlyxxxx" ++
        "x)\n" ++
        "                    yield stub_parameter.stub_arg_variable_name.is_not_keyword_onlyxx()" ++
        "\n" ++
        "                    x = yield \"stub parameter {stub_arg.variable.name} is not keyword-" ++
        "only\"\n";

    const wanted = "def f():\n" ++
        "    if a:\n" ++
        "        if b:\n" ++
        "            if c:\n" ++
        "                if d:\n" ++
        "                    yield stub_parameter_stub_arg_variable_name_is_not_keyword_onlyxxxx" ++
        "xx\n" ++
        "                    yield stub_parameter.stub_arg_variable_name.is_not_keyword_onlyxxxx" ++
        "x\n" ++
        "                    yield (\n" ++
        "                        stub_parameter_stub_arg + variable_name_is_not_keyword_onlyxxxx" ++
        "\n" ++
        "                    )\n" ++
        "                    yield stub_parameter_stub_arg(\n" ++
        "                        variable_name_is_not_keyword_onlyxxxxx\n" ++
        "                    )\n" ++
        "                    yield stub_parameter.stub_arg_variable_name.is_not_keyword_onlyxx()" ++
        "\n" ++
        "                    x = yield \"stub parameter {stub_arg.variable.name} is not keyword-" ++
        "only\"\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "pydantic and fastapi with items format the way ruff does and hold their output" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "def f(self):\n" ++
        "    with get_handle(\n" ++
        "        self._fname,\n" ++
        "        \"wb\",\n" ++
        "        compression=self._compression,\n" ++
        "    ) as self.handles:\n" ++
        "        pass\n" ++
        "def f(self):\n" ++
        "    with (\n" ++
        "        get_handle(\n" ++
        "            self._fname,\n" ++
        "            \"wb\",\n" ++
        "        ) as self.handles\n" ++
        "    ):\n" ++
        "        pass\n" ++
        "    with open_the_file_with_a_long_name(path_to_the_file_xxxxxxxxxxxxxxxxxxxxx) as hand" ++
        "le_name:\n" ++
        "        pass\n" ++
        "    with a.b.c.d.eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ++
        "eeeeeeeeeee as x:\n" ++
        "        pass\n" ++
        "    with aaaaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb(ccccccc" ++
        "cccccc) as x:\n" ++
        "        pass\n" ++
        "    if x:\n" ++
        "        with autocommit_iso_logging_engine.execution_options(\n" ++
        "            isolation_level=testing.db.dialect.default_isolation_level\n" ++
        "        ).connect() as conn:\n" ++
        "            conn.begin()\n";

    const wanted = "def f(self):\n" ++
        "    with get_handle(\n" ++
        "        self._fname,\n" ++
        "        \"wb\",\n" ++
        "        compression=self._compression,\n" ++
        "    ) as self.handles:\n" ++
        "        pass\n" ++
        "\n" ++
        "\n" ++
        "def f(self):\n" ++
        "    with get_handle(\n" ++
        "        self._fname,\n" ++
        "        \"wb\",\n" ++
        "    ) as self.handles:\n" ++
        "        pass\n" ++
        "    with open_the_file_with_a_long_name(\n" ++
        "        path_to_the_file_xxxxxxxxxxxxxxxxxxxxx\n" ++
        "    ) as handle_name:\n" ++
        "        pass\n" ++
        "    with (\n" ++
        "        a.b.c.d.eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ++
        "eeeeeeeeee as x\n" ++
        "    ):\n" ++
        "        pass\n" ++
        "    with aaaaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb(\n" ++
        "        ccccccccccccc\n" ++
        "    ) as x:\n" ++
        "        pass\n" ++
        "    if x:\n" ++
        "        with autocommit_iso_logging_engine.execution_options(\n" ++
        "            isolation_level=testing.db.dialect.default_isolation_level\n" ++
        "        ).connect() as conn:\n" ++
        "            conn.begin()\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "a parenthesized string value keeps the string statement after it apart" {
    const gpa = std.testing.allocator;

    const source = "JsonValue: TypeAlias = 'list[JsonValue] | dict[str, JsonValue] | str | bo" ++
        "ol | int | float | None'\n" ++
        "\"\"\"A `JsonValue` is used to represent a value that can be serialized to JSON.\"\"\"\n";

    const wanted = "JsonValue: TypeAlias = (\n" ++
        "    \"list[JsonValue] | dict[str, JsonValue] | str | bool | int | float | None\"\n" ++
        ")\n" ++
        "\"\"\"A `JsonValue` is used to represent a value that can be serialized to JSON.\"\"\"\n";

    var worker: RelationsWorker = undefined;

    try worker.init(gpa, &.{});
    defer worker.deinit(gpa);

    var runner: Runner = undefined;

    try runner.init(gpa);
    defer runner.deinit(gpa);

    const fixture: Fixture = .{ .name = "aliased.py", .source = source };
    var tally: RelationsWorker.Tally = .{ .formatted = 0, .refused = 0 };

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try worker.visit(&fixture, &tally);
    try std.testing.expectEqual(1, tally.formatted);
    try std.testing.expectEqual(0, tally.refused);
}

test "an implicit concatenation keeps its parts where a comment holds them" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (\n" ++
                "    \"aaa\"\n" ++
                "    \"bbb\"  # c\n" ++
                ")\n",
        },
        .{
            .source = "u = (\n" ++
                "    \"aaa\"\n" ++
                "    \"bbb\"\n" ++
                "    \"ccc\"  # c\n" ++
                "    \"ddd\"\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an implicit concatenation in a call or a list keeps its parts where a comment holds them" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "f(\n" ++
                "    a,\n" ++
                "    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n" ++
                "    \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"  # c\n" ++
                ")\n",
            .wanted = "f(\n" ++
                "    a,\n" ++
                "    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n" ++
                "    \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",  # c\n" ++
                ")\n",
        },
        .{
            .source = "x = [\n" ++
                "    \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"\n" ++
                "    \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"  # c\n" ++
                "]\n",
        },
        .{
            .source = "def f():\n" ++
                "    g(\n" ++
                "        a,  # xx\n" ++
                "        \"NOT (EXISTS (SELECT 1 FROM nodes AS nodes_1 \"\n" ++
                "        \"WHERE nodes.id = nodes_1.parent_id)) aaaaaaaaaaaaaaaa\",\n" ++
                "        b,\n" ++
                "    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a format string field that spans lines keeps its comments and specs the way ruff writes it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = f\"\"\"{\n" ++
                "    a  # c\n" ++
                "}\"\"\"\n",
        },
        .{
            .source = "x = f\"\"\"{  # c\n" ++
                "    a\n" ++
                "}\"\"\"\n",
        },
        .{
            .source = "x = f\"\"\"{a:>10\n" ++
                "}\"\"\"\n",
            .wanted = "x = f\"\"\"{\n" ++
                "    a:>10\n" ++
                "}\"\"\"\n",
        },
        .{
            .source = "x = f\"\"\"{\n" ++
                "    a!r\n" ++
                "}\"\"\"\n",
            .wanted = "x = f\"\"\"{a!r}\"\"\"\n",
        },
        .{
            .source = "call(f\"\"\"abc {\n" ++
                "    xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
                "}\"\"\")\n",
            .wanted = "call(\n" ++
                "    f\"\"\"abc {\n" ++
                "        xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n" ++
                "    }\"\"\"\n" ++
                ")\n",
        },
        .{
            .source = "call(f\"\"\"abc {\n" ++
                "    x\n" ++
                "}\"\"\")\n",
            .wanted = "call(f\"\"\"abc {x}\"\"\")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a format string field that spans lines joins or holds the way ruff writes it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "variable_name = f\"\"\"a fairly long literal prefix that tak" ++
                "es room {\n" ++
                "    {\"a\": 1}[\"a\"]\n" ++
                "} suffix\"\"\"\n",
            .wanted = "variable_name = (\n" ++
                "    f\"\"\"a fairly long literal prefix that takes room { {" ++
                "\"a\": 1}[\"a\"] } suffix\"\"\"\n" ++
                ")\n",
        },
        .{
            .source = "variable_name = f\"\"\"a fairly long literal prefix that tak" ++
                "es room {\n" ++
                "    {\"a\": 1}[\"a\"]\n" ++
                "} suffix and a lot more text that will never fit in any widt" ++
                "h at all\"\"\"\n",
        },
        .{ .source = "x = f\"{ {1: 2}[1]}\"\n", .wanted = "x = f\"{ {1: 2}[1] }\"\n" },
        .{ .source = "x = f\"{x + {1}}\"\n" },
        .{ .source = "x = f\"{ {1},}\"\n", .wanted = "x = f\"{({1},)}\"\n" },
        .{
            .source = "x = f\"\"\"head {g('''\n" ++
                "z''')} mid\"\"\"\n",
            .wanted = "x = f\"\"\"head {\n" ++
                "    g('''\n" ++
                "z''')\n" ++
                "} mid\"\"\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a format string field that spans lines in a raise or return is a group ruff writes" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "class C:\n" ++
                "    def f(self):\n" ++
                "        if x:\n" ++
                "            raise Error(f\"\"\"message {\"the values returne" ++
                "d appear to be\" if uncertain else \"this datatype produces" ++
                "\"\n" ++
                "} end\"\"\")\n",
            .wanted = "class C:\n" ++
                "    def f(self):\n" ++
                "        if x:\n" ++
                "            raise Error(\n" ++
                "                f\"\"\"message {\n" ++
                "                    \"the values returned appear to be\"\n" ++
                "                    if uncertain\n" ++
                "                    else \"this datatype produces\"\n" ++
                "                } end\"\"\"\n" ++
                "            )\n",
        },
        .{
            .source = "def f():\n" ++
                "    return f\"\"\"{\n" ++
                "    self.dialect.type_compiler_instance.process(dbapi_type, " ++
                "identifier_preparer=self.preparer)\n" ++
                "}\"\"\"\n",
            .wanted = "def f():\n" ++
                "    return f\"\"\"{\n" ++
                "        self.dialect.type_compiler_instance.process(\n" ++
                "            dbapi_type, identifier_preparer=self.preparer\n" ++
                "        )\n" ++
                "    }\"\"\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a format string that heads a statement keeps its trailers" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const source = "f'{a}'(x)\nf'{a=}'(2.5 for x in b)\nf'{a}'.b(c)\nf'{a}'[0]\nf'{a}' (x)\nf'{a" ++
        "}'(\n    x)\n";

    const wanted = "f\"{a}\"(x)\nf\"{a=}\"(2.5 for x in b)\nf\"{a}\".b(c)\nf\"{a}\"[0]\n" ++
        "f\"{a}\"(x)\nf\"{a}\"(x)\n";

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "an operator ahead of a commented operand stands alone in any element" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = [\n" ++
                "    aaaa or\n" ++
                "    # comment\n" ++
                "    bbbb\n" ++
                "    for a in b\n" ++
                "]\n",
            .wanted = "x = [\n" ++
                "    aaaa\n" ++
                "    or\n" ++
                "    # comment\n" ++
                "    bbbb\n" ++
                "    for a in b\n" ++
                "]\n",
        },
        .{
            .source = "x = (\n" ++
                "    aaaa or\n" ++
                "    # comment\n" ++
                "    bbbb,\n" ++
                "    cccc\n" ++
                ")\n",
            .wanted = "x = (\n" ++
                "    aaaa\n" ++
                "    or\n" ++
                "    # comment\n" ++
                "    bbbb,\n" ++
                "    cccc,\n" ++
                ")\n",
        },
        .{
            .source = "x = (\n" ++
                "    aaaa if bbbb or\n" ++
                "    # comment\n" ++
                "    dddd else cccc\n" ++
                ")\n",
            .wanted = "x = (\n" ++
                "    aaaa\n" ++
                "    if bbbb\n" ++
                "    or\n" ++
                "    # comment\n" ++
                "    dddd\n" ++
                "    else cccc\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a conditional keyword follows the comments its operand leads" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (\n" ++
                "    aaaa if\n" ++
                "    # comment\n" ++
                "    bbbb else cccc\n" ++
                ")\n",
            .wanted = "x = (\n" ++
                "    aaaa\n" ++
                "    # comment\n" ++
                "    if bbbb\n" ++
                "    else cccc\n" ++
                ")\n",
        },
        .{
            .source = "x = (\n" ++
                "    aaaa if bbbb else\n" ++
                "    # comment\n" ++
                "    cccc\n" ++
                ")\n",
            .wanted = "x = (\n" ++
                "    aaaa\n" ++
                "    if bbbb\n" ++
                "    # comment\n" ++
                "    else cccc\n" ++
                ")\n",
        },
        .{
            .source = "x = (\n" ++
                "    aaaa if  # comment\n" ++
                "    bbbb else cccc\n" ++
                ")\n",
            .wanted = "x = (\n" ++
                "    aaaa\n" ++
                "    # comment\n" ++
                "    if bbbb\n" ++
                "    else cccc\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a conditional keyword follows stacked comments and comments within a call argument" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (\n" ++
                "    aaaa if  # first\n" ++
                "    # second\n" ++
                "    bbbb else cccc\n" ++
                ")\n",
            .wanted = "x = (\n" ++
                "    aaaa\n" ++
                "    # first\n" ++
                "    # second\n" ++
                "    if bbbb\n" ++
                "    else cccc\n" ++
                ")\n",
        },
        .{
            .source = "call(\n" ++
                "    aaaa if\n" ++
                "    # comment\n" ++
                "    bbbb else cccc,\n" ++
                "    eeee,\n" ++
                ")\n",
            .wanted = "call(\n" ++
                "    aaaa\n" ++
                "    # comment\n" ++
                "    if bbbb\n" ++
                "    else cccc,\n" ++
                "    eeee,\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a parenthesized subscript at either end of an expression is no pair to split" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n" ++
                "    if x:\n" ++
                "        result_value_name = None | (tuple[list[str]," ++
                " list[Type], list[Expression], str, list[TypeVarLikeType]])\n",
            .wanted = "def f():\n" ++
                "    if x:\n" ++
                "        result_value_name = (\n" ++
                "            None\n" ++
                "            | (\n" ++
                "                tuple[\n" ++
                "                    list[str], list[Type]," ++
                " list[Expression], str, list[TypeVarLikeType]\n" ++
                "                ]\n" ++
                "            )\n" ++
                "        )\n",
        },
        .{
            .source = "def f():\n" ++
                "    if x:\n" ++
                "        result_value_name = (tuple[list[str], list[Type]," ++
                " list[Expression], str, list[TypeVarLikeType]]) | None\n",
            .wanted = "def f():\n" ++
                "    if x:\n" ++
                "        result_value_name = (\n" ++
                "            (tuple[list[str], list[Type], list[Expression]," ++
                " str, list[TypeVarLikeType]])\n" ++
                "            | None\n" ++
                "        )\n",
        },
        .{
            .source = "def f() -> None | (tuple[list[str], list[Type]," ++
                " list[Expression], str, list[TypeVarLikeType], bool]):\n" ++
                "    pass\n",
            .wanted = "def f() -> (\n" ++
                "    None\n" ++
                "    | (tuple[list[str], list[Type], list[Expression], str," ++
                " list[TypeVarLikeType], bool])\n" ++
                "):\n" ++
                "    pass\n",
        },
        .{
            .source = "def f(\n" ++
                "    a,\n" ++
                ") -> function_call(list[str], list[Type], list[Expression]," ++
                " str, list[TypeVarLike]) | None:\n" ++
                "    pass\n",
            .wanted = "def f(\n" ++
                "    a,\n" ++
                ") -> (\n" ++
                "    function_call(list[str], list[Type], list[Expression]," ++
                " str, list[TypeVarLike])\n" ++
                "    | None\n" ++
                "):\n" ++
                "    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a name return annotation takes the pair its trailing comment needs" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "class BasePattern:\n" ++
                "    def optimize(self) -> BasePattern: ...  # sic," ++
                " subclasses are free to optimize themselves into different" ++
                " patterns\n",
            .stub = true,
            .wanted = "class BasePattern:\n" ++
                "    def optimize(\n" ++
                "        self,\n" ++
                "    ) -> (\n" ++
                "        BasePattern\n" ++
                "    ): ...  # sic, subclasses are free to optimize" ++
                " themselves into different patterns\n",
        },
        .{
            .source = "class BasePattern:\n" ++
                "    def optimize(self) -> BasePattern:  # sic, subclasses" ++
                " are free to optimize themselves into different patterns\n" ++
                "        pass\n",
            .wanted = "class BasePattern:\n" ++
                "    def optimize(\n" ++
                "        self,\n" ++
                "    ) -> (\n" ++
                "        BasePattern\n" ++
                "    ):  # sic, subclasses are free to optimize themselves" ++
                " into different patterns\n" ++
                "        pass\n",
        },
        .{
            .source = "class A:\n" ++
                "    def optimize(self) -> BasePattern:  # sic, subclasses" ++
                " are free to optimize themselves into differe more\n" ++
                "        pass\n",
            .wanted = "class A:\n" ++
                "    def optimize(\n" ++
                "        self,\n" ++
                "    ) -> (\n" ++
                "        BasePattern\n" ++
                "    ):  # sic, subclasses are free to optimize themselves" ++
                " into differe more\n" ++
                "        pass\n",
        },
        .{
            .source = "class A:\n" ++
                "    def optimize(self) ->" ++
                " AbcdefghijAbcdefghijAbcdefghijAbcdefghijAbcdefghijAbcdefghi" ++
                "jAbcdefghijAbcdefghi:\n" ++
                "        pass\n",
            .wanted = "class A:\n" ++
                "    def optimize(\n" ++
                "        self,\n" ++
                "    ) -> (\n" ++
                "        AbcdefghijAbcdefghijAbcdefghijAbcdefghijAbcdefghijAb" ++
                "cdefghijAbcdefghijAbcdefghi\n" ++
                "    ):\n" ++
                "        pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        runner.held.stub = case.stub;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "comments inside a comprehension, argument, key or lambda break the levels ruff expands" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f(arrs):\n" ++
                "    return [\n" ++
                "        arr\n" ++
                "        if len(arr.categories)  # c\n" ++
                "        else b\n" ++
                "        for arr in arrs\n" ++
                "    ]\n",
        },
        .{
            .source = "foo(\n" ++
                "    aaa\n" ++
                "    + bbb  # c\n" ++
                "    + ccc,\n" ++
                "    d,\n" ++
                ")\n",
        },
        .{
            .source = "expected_output = {\n" ++
                "    (0, 6): \"           col1\\n\"\n" ++
                "    \"0  9.999000e-08\\n\"\n" ++
                "    \"1  1.000000e-07\\n\"\n" ++
                "    \"2  1.000100e-07\\n\"\n" ++
                "    \"3  2.000000e-07\\n\",\n" ++
                "}\n",
        },
        .{
            .source = "x = (\n" ++
                "    lambda q: aaa  # c\n" ++
                "    + bbb\n" ++
                ")\n",
            .wanted = "x = lambda q: (\n" ++
                "    aaa  # c\n" ++
                "    + bbb\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "joins inside a nested call, display, chain or operand break the levels ruff expands" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (\n" ++
                "    foo(\n" ++
                "        aaa,  # c\n" ++
                "        bbb,\n" ++
                "    )\n" ++
                ")\n",
            .wanted = "x = foo(\n" ++
                "    aaa,  # c\n" ++
                "    bbb,\n" ++
                ")\n",
        },
        .{
            .source = "add_froms = {f for f in new_froms.values() if isinstance(f," ++
                " Join)}.difference(all_the_froms).difference(existing_from_obj)\n",
            .wanted = "add_froms = {f for f in new_froms.values() if isinstance(f," ++
                " Join)}.difference(\n" ++
                "    all_the_froms\n" ++
                ").difference(existing_from_obj)\n",
        },
        .{
            .source = "foo(\n" ++
                "    sess.query(T).filter(T.value == True)  # noqa\n" ++
                "    .order_by(T.id).all(),\n" ++
                ")\n",
            .wanted = "foo(\n" ++
                "    sess.query(T)\n" ++
                "    .filter(T.value == True)  # noqa\n" ++
                "    .order_by(T.id)\n" ++
                "    .all(),\n" ++
                ")\n",
        },
        .{
            .source = "x = (\n" ++
                "    aaa\n" ++
                "    or (  # short\n" ++
                "        bbb\n" ++
                "        and ccc\n" ++
                "    )\n" ++
                ")\n",
            .wanted = "x = aaa or (  # short\n" ++
                "    bbb and ccc\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after a unary operator follows its operand the way ruff writes it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "z = (-  # c\n    a**b)\n", .wanted = "z = -(a**b)  # c\n" },
        .{ .source = "z = (not  # c\n    a**b)\n", .wanted = "z = not (a**b)  # c\n" },
        .{
            .source = "x = (-  # c\n    a**b, c)\n",
            .wanted = "x = (\n    -(a**b),  # c\n    c,\n)\n",
        },
        .{
            .source = "x = [-  # c\n    a**b, c]\n",
            .wanted = "x = [\n    -(a**b),  # c\n    c,\n]\n",
        },
        .{ .source = "z = (-  # c\n    a)\n", .wanted = "z = -a  # c\n" },
        .{ .source = "z = (not  # c\n    a)\n", .wanted = "z = not a  # c\n" },
        .{ .source = "z = (~  # c\n    a)\n", .wanted = "z = ~a  # c\n" },
        .{ .source = "z = (+  # c\n    a)\n", .wanted = "z = +a  # c\n" },
        .{ .source = "x = [-  # c\n    a, b]\n", .wanted = "x = [\n    -a,  # c\n    b,\n]\n" },
        .{ .source = "f(-  # c\n    a)\n", .wanted = "f(\n    -a  # c\n)\n" },
        .{
            .source = "x = [-  # c\n    a,  # d\n    b]\n",
            .wanted = "x = [\n    -a,  # c  # d\n    b,\n]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after await or yield rides the parentheses ruff gives the operand" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "async def g():\n    z = (await  # c\n        a)\n",
            .wanted = "async def g():\n    z = await (  # c\n        a\n    )\n",
        },
        .{
            .source = "def g():\n    (yield  # c\n        a)\n",
            .wanted = "def g():\n" ++
                "    (\n" ++
                "        yield (  # c\n" ++
                "            a\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "def g():\n    (yield from  # c\n        a)\n",
            .wanted = "def g():\n" ++
                "    (\n" ++
                "        yield from (  # c\n" ++
                "            a\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "def g():\n    f((yield  # c\n        a))\n",
            .wanted = "def g():\n" ++
                "    f(\n" ++
                "        (\n" ++
                "            yield (  # c\n" ++
                "                a\n" ++
                "            )\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "def g():\n    return (yield  # c\n        a)\n",
            .wanted = "def g():\n" ++
                "    return (\n" ++
                "        yield (  # c\n" ++
                "            a\n" ++
                "        )\n" ++
                "    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after an unpacking star becomes the comment ahead of the element" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "f(*  # c\n  a)\n", .wanted = "f(\n    # c\n    *a\n)\n" },
        .{ .source = "f(**  # c\n  a)\n", .wanted = "f(\n    # c\n    **a\n)\n" },
        .{ .source = "x = {**  # c\n    a}\n", .wanted = "x = {\n    # c\n    **a\n}\n" },
        .{
            .source = "x = (lambda *  # c\n    a: 1)\n",
            .wanted = "x = (\n    lambda\n    # c\n    *a: 1\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after a unary operator in a slice, lambda body, return or with item holds" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = a[-  # c\n    b:c]\n", .wanted = "x = a[\n    -b  # c\n    :c\n]\n" },
        .{ .source = "x = (lambda: -  # c\n    a)\n", .wanted = "x = lambda: (\n    -a  # c\n)\n" },
        .{
            .source = "def f():\n    return (-  # c\n        a)\n",
            .wanted = "def f():\n    return -a  # c\n",
        },
        .{
            .source = "x = [not  # c\n    a, b]\n",
            .wanted = "x = [\n    not a,  # c\n    b,\n]\n",
        },
        .{
            .source = "with (-  # c\n    a) as f, g:\n    pass\n",
            .wanted = "with (\n    (\n        -a  # c\n    ) as f,\n    g,\n):\n    pass\n",
        },
        .{
            .source = "with (-  # c\n    a) as f:\n    pass\n",
            .wanted = "with -a as f:  # c\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after a unary operator takes the layout ruff settles on when its first pass moves" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "z = (-  # c\n" ++
                "    cccccccccccccccccccccccccccccccccccccccc" ++
                "ccccccccccccccccccccccccccccccccccccccccc)\n",
            .wanted = "z = (\n" ++
                "    -ccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccccccccccccccccccccccccc\n" ++
                ")  # c\n",
        },
        .{
            .source = "if (-  # c\n" ++
                "    ccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccc):\n" ++
                "    pass\n",
            .wanted = "if (\n" ++
                "    -cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "ccccc\n" ++
                "):  # c\n" ++
                "    pass\n",
        },
        .{
            .source = "z = ((-  # c\n" ++
                "    ccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccccccccccccccccccccccc))\n",
            .wanted = "z = (\n" ++
                "    -ccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccccccccccccccccccccccccc\n" ++
                ")  # c\n",
        },
        .{
            .source = "match (-  # c\n" ++
                "    cccccccccccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccccccccccccccccccccccccc):\n" ++
                "    case _:\n" ++
                "        pass\n",
            .wanted = "match (\n" ++
                "    -cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                "cccccc\n" ++
                "):  # c\n" ++
                "    case _:\n" ++
                "        pass\n",
        },
        .{
            .source = "z = (-  # c1\n    # c2\n    a**b)\n",
            .wanted = "z = -(  # c1\n    # c2\n    a**b\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after a unary operator on an operand past the width stays where ruff puts it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "z = (-  # c\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)\n",
            .wanted = "z = -aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  # c\n",
        },
        .{
            .source = "z = (-  # c\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb(x))\n",
            .wanted = "z = -bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb(  # c\n" ++
                "    x\n" ++
                ")\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a yield value of an assignment drops the parentheses ruff drops" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "def g():\n    x = (yield a)\n", .wanted = "def g():\n    x = yield a\n" },
        .{ .source = "def g():\n    x = (yield)\n", .wanted = "def g():\n    x = yield\n" },
        .{
            .source = "def g():\n    x = (yield a, b)\n",
            .wanted = "def g():\n    x = yield a, b\n",
        },
        .{
            .source = "def g():\n    x: int = (yield a)\n",
            .wanted = "def g():\n    x: int = yield a\n",
        },
        .{ .source = "def g():\n    x += (yield a)\n", .wanted = "def g():\n    x += yield a\n" },
        .{
            .source = "def g():\n    x = (yield a  # c\n    )\n",
            .wanted = "def g():\n    x = yield a  # c\n",
        },
        .{ .source = "def g():\n    x = (  # c\n        yield a\n    )\n" },
        .{
            .source = "def g():\n" ++
                "    x = (yield aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)\n",
            .wanted = "def g():\n" ++
                "    x = (\n" ++
                "        yield aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "        + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    )\n",
        },
        .{ .source = "def g():\n    (yield a)\n" },
        .{ .source = "def g():\n    return (yield a)\n" },
        .{
            .source = "def g():\n    x = (yield  # c\n    )\n",
            .wanted = "def g():\n    x = yield  # c\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after yield in an assignment rides the parentheses ruff gives the operand" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def g():\n    x = (yield  # c\n        a)\n",
            .wanted = "def g():\n    x = yield (  # c\n        a\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield from  # c\n        a)\n",
            .wanted = "def g():\n    x = yield from (  # c\n        a\n    )\n",
        },
        .{
            .source = "def g():\n    x += (yield  # c\n        a)\n",
            .wanted = "def g():\n    x += yield (  # c\n        a\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield from  # c1\n        # c2\n        a)\n",
            .wanted = "def g():\n    x = yield from (  # c1\n        # c2\n        a\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a long yield from operand wraps after the from keyword" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def g():\n" ++
                "    yield from aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n",
            .wanted = "def g():\n" ++
                "    yield from (\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "        + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    )\n",
        },
        .{
            .source = "def g():\n" ++
                "    x = yield from aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n",
        },
        .{
            .source = "def g():\n" ++
                "    x = yield from f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)\n",
            .wanted = "def g():\n" ++
                "    x = yield from f(\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment between yield and from moves behind the from keyword" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def g():\n    (yield  # c\n        from a)\n",
            .wanted = "def g():\n" ++
                "    (\n" ++
                "        yield from (  # c\n" ++
                "            a\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "def g():\n    return (yield  # c\n        from a)\n",
            .wanted = "def g():\n" ++
                "    return (\n" ++
                "        yield from (  # c\n" ++
                "            a\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "def g():\n    f((yield  # c\n        from a))\n",
            .wanted = "def g():\n" ++
                "    f(\n" ++
                "        (\n" ++
                "            yield from (  # c\n" ++
                "                a\n" ++
                "            )\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "def g():\n    x = (yield  # c\n        from a)\n",
            .wanted = "def g():\n    x = yield from (  # c\n        a\n    )\n",
        },
        .{
            .source = "def g():\n    x += (yield  # c\n        from a)\n",
            .wanted = "def g():\n    x += yield from (  # c\n        a\n    )\n",
        },
        .{
            .source = "def g():\n    x = [(yield  # c\n        from a), b]\n",
            .wanted = "def g():\n" ++
                "    x = [\n" ++
                "        (\n" ++
                "            yield from (  # c\n" ++
                "                a\n" ++
                "            )\n" ++
                "        ),\n" ++
                "        b,\n" ++
                "    ]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment between yield and from rides the parentheses ruff gives each operand" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def g():\n    x = (yield  # type: ignore\n        from a)\n",
            .wanted = "def g():\n    x = yield from (  # type: ignore\n        a\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield  # c\n        from [a, b])\n",
            .wanted = "def g():\n    x = yield from (  # c\n        [a, b]\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield  # c\n        from a.b(c))\n",
            .wanted = "def g():\n    x = yield from (  # c\n        a.b(c)\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield  # c\n        from a + b)\n",
            .wanted = "def g():\n    x = yield from (  # c\n        a + b\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "own-line comments between yield and from move inside the parentheses after from" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def g():\n    x = (yield\n        # c\n        from a)\n",
            .wanted = "def g():\n    x = yield from (\n        # c\n        a\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield  # c\n        from  # d\n        a)\n",
            .wanted = "def g():\n    x = yield from (  # c\n        # d\n        a\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield\n        # c\n        # d\n        from a)\n",
            .wanted = "def g():\n" ++
                "    x = yield from (\n" ++
                "        # c\n" ++
                "        # d\n" ++
                "        a\n" ++
                "    )\n",
        },
        .{
            .source = "def g():\n    x = (yield  # c\n\n        # d\n        from a)\n",
            .wanted = "def g():\n    x = yield from (  # c\n        # d\n        a\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield\n        # c\n        from  # d\n        a)\n",
            .wanted = "def g():\n" ++
                "    x = yield from (\n" ++
                "        # c\n" ++
                "        # d\n" ++
                "        a\n" ++
                "    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after yield or await before a parenthesized operand trails the keyword" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def g():\n    (yield  # c\n        (a))\n",
            .wanted = "def g():\n    (\n        yield # c\n        (a)\n    )\n",
        },
        .{
            .source = "def g():\n    (yield from  # c\n        (a))\n",
            .wanted = "def g():\n    (\n        yield from # c\n        (a)\n    )\n",
        },
        .{
            .source = "def g():\n    (yield  # c\n        from (a))\n",
            .wanted = "def g():\n    (\n        yield from # c\n        (a)\n    )\n",
        },
        .{
            .source = "async def g():\n    (await  # c\n        (a))\n",
            .wanted = "async def g():\n    (\n        await # c\n        (a)\n    )\n",
        },
        .{
            .source = "def g():\n    f((yield  # c\n        (a)))\n",
            .wanted = "def g():\n" ++
                "    f(\n" ++
                "        (\n" ++
                "            yield # c\n" ++
                "            (a)\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "async def g():\n    f(await  # c\n        (a))\n",
            .wanted = "async def g():\n    f(\n        await # c\n        (a)\n    )\n",
        },
        .{
            .source = "async def g():\n    x = [await  # c\n        (a), b]\n",
            .wanted = "async def g():\n" ++
                "    x = [\n" ++
                "        await # c\n" ++
                "        (a),\n" ++
                "        b,\n" ++
                "    ]\n",
        },
        .{
            .source = "def g():\n    return (yield  # c\n        (a))\n",
            .wanted = "def g():\n    return (\n        yield # c\n        (a)\n    )\n",
        },
        .{
            .source = "async def g():\n    f(k=await  # c\n        (a))\n",
            .wanted = "async def g():\n    f(\n        k=await # c\n        (a)\n    )\n",
        },
        .{
            .source = "async def g():\n    f(-await  # c\n        (a))\n",
            .wanted = "async def g():\n    f(\n        -await # c\n        (a)\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "comments after yield before a parenthesized operand stack below the keyword" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def g():\n    f((yield\n        # c\n        (a)))\n",
            .wanted = "def g():\n" ++
                "    f(\n" ++
                "        (\n" ++
                "            yield # c\n" ++
                "            (a)\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "def g():\n    f((yield\n        # c\n        # d\n        (a)))\n",
            .wanted = "def g():\n" ++
                "    f(\n" ++
                "        (\n" ++
                "            yield # c\n" ++
                "            # d\n" ++
                "            (a)\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "def g():\n    f((yield  # c\n        # d\n        (a)))\n",
            .wanted = "def g():\n" ++
                "    f(\n" ++
                "        (\n" ++
                "            yield # c\n" ++
                "            # d\n" ++
                "            (a)\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "def g():\n    f((yield  # c\n\n        # d\n        (a)))\n",
            .wanted = "def g():\n" ++
                "    f(\n" ++
                "        (\n" ++
                "            yield # c\n" ++
                "            # d\n" ++
                "            (a)\n" ++
                "        )\n" ++
                "    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "comments around from before a parenthesized operand stack below yield from" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def g():\n    f((yield from\n        # c\n        (a)))\n",
            .wanted = "def g():\n" ++
                "    f(\n" ++
                "        (\n" ++
                "            yield from # c\n" ++
                "            (a)\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "def g():\n    f((yield  # c\n        from  # d\n        (a)))\n",
            .wanted = "def g():\n" ++
                "    f(\n" ++
                "        (\n" ++
                "            yield from # c\n" ++
                "            # d\n" ++
                "            (a)\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "def g():\n    f((yield\n        # c\n        from (a)))\n",
            .wanted = "def g():\n" ++
                "    f(\n" ++
                "        (\n" ++
                "            yield from # c\n" ++
                "            (a)\n" ++
                "        )\n" ++
                "    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a pragma or a second comment after await before a parenthesized operand stays below it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "async def g():\n    f(await  # type: ignore\n        (a))\n",
            .wanted = "async def g():\n" ++
                "    f(\n" ++
                "        await # type: ignore\n" ++
                "        (a)\n" ++
                "    )\n",
        },
        .{
            .source = "async def g():\n    (await  # c\n        # d\n        (a))\n",
            .wanted = "async def g():\n" ++
                "    (\n" ++
                "        await # c\n" ++
                "        # d\n" ++
                "        (a)\n" ++
                "    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a parenthesized operand after a commented await keeps the layout ruff gives it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "async def g():\n    f(await  # c\n        (a  # d\n        ))\n",
            .wanted = "async def g():\n" ++
                "    f(\n" ++
                "        await # c\n" ++
                "        (\n" ++
                "            a  # d\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "async def g():\n    f(await  # c\n        (  # d\n        a))\n",
            .wanted = "async def g():\n" ++
                "    f(\n" ++
                "        await # c\n" ++
                "        (  # d\n" ++
                "            a\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "async def g():\n    f(await  # c\n        ((a)))\n",
            .wanted = "async def g():\n    f(\n        await # c\n        (a)\n    )\n",
        },
        .{
            .source = "async def g():\n    f(await  # c\n        (yield))\n",
            .wanted = "async def g():\n    f(\n        await # c\n        (yield)\n    )\n",
        },
        .{
            .source = "async def g():\n    f(await  # c\n        (yield a, b))\n",
            .wanted = "async def g():\n" ++
                "    f(\n" ++
                "        await # c\n" ++
                "        (yield a, b)\n" ++
                "    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a parenthesized expression after a commented await stays below the keyword" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "async def g():\n    f(await  # c\n        (lambda a, b: 1))\n",
            .wanted = "async def g():\n" ++
                "    f(\n" ++
                "        await # c\n" ++
                "        (lambda a, b: 1)\n" ++
                "    )\n",
        },
        .{
            .source = "async def g():\n    f(await  # c\n        (a := 1))\n",
            .wanted = "async def g():\n    f(\n        await # c\n        (a := 1)\n    )\n",
        },
        .{
            .source = "async def g():\n    f(await  # c\n        (a if b else c))\n",
            .wanted = "async def g():\n" ++
                "    f(\n" ++
                "        await # c\n" ++
                "        (a if b else c)\n" ++
                "    )\n",
        },
        .{
            .source = "async def g():\n    f(await  # c\n        (a), b)\n",
            .wanted = "async def g():\n" ++
                "    f(\n" ++
                "        await # c\n" ++
                "        (a),\n" ++
                "        b,\n" ++
                "    )\n",
        },
        .{
            .source = "async def g():\n    f(await  # c\n        (a) ** 2)\n",
            .wanted = "async def g():\n" ++
                "    f(\n" ++
                "        await # c\n" ++
                "        (a)\n" ++
                "        ** 2\n" ++
                "    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented await before a tuple or generator rides new parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "async def g():\n    f(await  # c\n        (a, b))\n",
            .wanted = "async def g():\n" ++
                "    f(\n" ++
                "        await (  # c\n" ++
                "            (a, b)\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "async def g():\n    f(await  # c\n        (a,))\n",
            .wanted = "async def g():\n" ++
                "    f(\n" ++
                "        await (  # c\n" ++
                "            (a,)\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "async def g():\n    f(await  # c\n        ())\n",
            .wanted = "async def g():\n" ++
                "    f(\n" ++
                "        await (  # c\n" ++
                "            ()\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "async def g():\n    f(await  # c\n        ((a), b))\n",
            .wanted = "async def g():\n" ++
                "    f(\n" ++
                "        await (  # c\n" ++
                "            ((a), b)\n" ++
                "        )\n" ++
                "    )\n",
        },
        .{
            .source = "async def g():\n    f(await  # c\n        (x for x in y))\n",
            .wanted = "async def g():\n" ++
                "    f(\n" ++
                "        await (  # c\n" ++
                "            (x for x in y)\n" ++
                "        )\n" ++
                "    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment after yield or await rides new parentheses around an operand led by one" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def g():\n    x = (yield  # c\n        (a), b)\n",
            .wanted = "def g():\n    x = yield (  # c\n        (a),\n        b,\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield  # c\n        (a).b)\n",
            .wanted = "def g():\n    x = yield (  # c\n        (a).b\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield from  # c\n        (a)(b))\n",
            .wanted = "def g():\n    x = yield from (  # c\n        (a)(b)\n    )\n",
        },
        .{
            .source = "async def g():\n    x = (await  # c\n        (a).b)\n",
            .wanted = "async def g():\n    x = await (  # c\n        (a).b\n    )\n",
        },
        .{
            .source = "async def g():\n    x = (await  # c\n        (a)[b])\n",
            .wanted = "async def g():\n    x = await (  # c\n        (a)[b]\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield  # c\n        (a) + b)\n",
            .wanted = "def g():\n    x = yield (  # c\n        (a) + b\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield from  # c\n        (a) + b)\n",
            .wanted = "def g():\n    x = yield from (  # c\n        (a) + b\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield  # c\n        from (a).b)\n",
            .wanted = "def g():\n    x = yield from (  # c\n        (a).b\n    )\n",
        },
        .{
            .source = "def g():\n    (yield  # c\n        (a).b)\n",
            .wanted = "def g():\n" ++
                "    (\n" ++
                "        yield (  # c\n" ++
                "            (a).b\n" ++
                "        )\n" ++
                "    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented yield or await keeps the parentheses ruff drops around a parenthesized value" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def g():\n    x = (yield  # c\n        (a))\n",
            .wanted = "def g():\n    x = (\n        yield # c\n        (a)\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield from  # c\n        (a))\n",
            .wanted = "def g():\n    x = (\n        yield from # c\n        (a)\n    )\n",
        },
        .{
            .source = "def g():\n    x += (yield from  # c\n        (a))\n",
            .wanted = "def g():\n    x += (\n        yield from # c\n        (a)\n    )\n",
        },
        .{
            .source = "def g():\n    x: int = (yield  # c\n        (a))\n",
            .wanted = "def g():\n    x: int = (\n        yield # c\n        (a)\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield\n        # c\n        (a))\n",
            .wanted = "def g():\n    x = (\n        yield # c\n        (a)\n    )\n",
        },
        .{
            .source = "def g():\n    x = (yield  # c\n        from (a))\n",
            .wanted = "def g():\n    x = (\n        yield from # c\n        (a)\n    )\n",
        },
        .{
            .source = "async def g():\n    x = (await  # c\n        (a))\n",
            .wanted = "async def g():\n    x = (\n        await # c\n        (a)\n    )\n",
        },
        .{
            .source = "async def g():\n    return (await  # c\n        (a))\n",
            .wanted = "async def g():\n    return (\n        await # c\n        (a)\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "trailing whitespace inside a comment goes the way ruff strips it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = 1  # c   \n", .wanted = "x = 1  # c\n" },
        .{ .source = "x = 1\n# c \t \ny = 2\n", .wanted = "x = 1\n# c\ny = 2\n" },
        .{ .source = "x = 1  # c\x0c\n", .wanted = "x = 1  # c\n" },
        .{ .source = "x = 1  # c\u{a0}\u{3000}\n", .wanted = "x = 1  # c\n" },
        .{ .source = "x = 1  #   \n#\u{a0}\ny = 2\n", .wanted = "x = 1  #\n#\ny = 2\n" },
        .{
            .source = "x = [\n    a,  # c   \n    # d\t\n    b,\n]\n",
            .wanted = "x = [\n    a,  # c\n    # d\n    b,\n]\n",
        },
        .{
            .source = "if a:  # c   \n    x = 1  # d   \nelse:  # e   \n    # f   \n    pass\n",
            .wanted = "if a:  # c\n    x = 1  # d\nelse:  # e\n    # f\n    pass\n",
        },
        .{
            .source = "def f():\n" ++
                "    x = yield (  # c   \n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbb\n" ++
                "    )\n",
            .wanted = "def f():\n" ++
                "    x = yield (  # c\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbb\n" ++
                "    )\n",
        },
        .{ .source = "x = (-  # c   \na)\n", .wanted = "x = -a  # c\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "the trailing whitespace of a comment takes no columns of its line" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddd  # cccc ccccccc   \n",
            .wanted = "x = dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddd  # cccc ccccccc\n",
        },
        .{
            .source = "x = ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddd  # cccc cccccccc   \n",
            .wanted = "x = ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddd  # cccc cccccccc\n",
        },
        .{
            .source = "def f():\n" ++
                "    return dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "d  #" ++
                " c     \n",
            .wanted = "def f():\n" ++
                "    return dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "d  #" ++
                " c\n",
        },
        .{
            .source = "for x in ddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddddd, b:  # c      \n" ++
                "    pass\n",
            .wanted = "for x in ddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddddd, b:  # c\n" ++
                "    pass\n",
        },
        .{
            .source = "x = f'''{a}\n" ++
                "''' + ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd  #" ++
                " cccccc      \n",
            .wanted = "x = (\n" ++
                "    f\"\"\"{a}\n" ++
                "\"\"\"\n" ++
                "    + ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\n" ++
                ")  # cccccc\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment's unbroken space becomes the space ruff writes after the hash" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = 1  #\u{a0}c\n", .wanted = "x = 1  # c\n" },
        .{ .source = "x = 1  #\u{a0}\u{a0}c\n", .wanted = "x = 1  # \u{a0}c\n" },
        .{ .source = "x = 1  #\u{a0} c\n", .wanted = "x = 1  #  c\n" },
        .{ .source = "x = 1  #\u{a0}type: ignore\n", .wanted = "x = 1  # \u{a0}type: ignore\n" },
        .{ .source = "x = 1  #| c\n" },
        .{ .source = "x = 1  #c   \n", .wanted = "x = 1  # c\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a pragma takes no columns of the line its parentheses leave" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddd.b)  # noqa: E501\n",
            .wanted = "x = dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddd.b  # noqa: E501\n",
        },
        .{
            .source = "x = (ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddd + b)  # type: ignore\n",
            .wanted = "x = dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddd + b  # type: ignore\n",
        },
        .{
            .source = "def f():\n" ++
                "    return (ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dd.b)" ++
                "  # type: ignore\n",
            .wanted = "def f():\n" ++
                "    return dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "d.b " ++
                " # type: ignore\n",
        },
        .{
            .source = "x = (ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddd.b)  #\u{a0}type: ignore\n",
            .wanted = "x = dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddd.b  # \u{a0}type: ignore\n",
        },
        .{
            .source = "x = (dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddd.b)  # cccc: ignore\n",
            .wanted = "x = (\n" ++
                "    ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd.b\n" ++
                ")  # cccc: ignore\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "the markers of a suppressed region lose the trailing whitespace its lines keep" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "# fmt: off   \nx  =  1  # c   \n# d   \n# fmt: on   \ny  =  2\n",
            .wanted = "# fmt: off\nx  =  1  # c   \n# d   \n# fmt: on\ny = 2\n",
        },
        .{
            .source = "def f():\n" ++
                "    # fmt: off   \n" ++
                "    x  =  1  # c   \n" ++
                "    # fmt: on   \n" ++
                "    y  =  2\n",
            .wanted = "def f():\n" ++
                "    # fmt: off\n" ++
                "    x  =  1  # c   \n" ++
                "    # fmt: on\n" ++
                "    y = 2\n",
        },
        .{
            .source = "# fmt: off   \nx  =  1   \ny  =  2   \n",
            .wanted = "# fmt: off\nx  =  1   \ny  =  2\n",
        },
        .{
            .source = "x  =  [1,  # c   \n   2]  # fmt: skip   \n",
            .wanted = "x  =  [1,  # c   \n   2]  # fmt: skip\n",
        },
        .{ .source = "x  =  1 #fmt: skip   \n", .wanted = "x  =  1  # fmt: skip\n" },
        .{
            .source = "if  a :  # fmt: skip   \n    x  =  1\n",
            .wanted = "if  a :  # fmt: skip\n    x = 1\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an own-line skip marker leaves the statement after it to the formatter" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "# fmt: skip   \nx  =  1\n", .wanted = "# fmt: skip\nx = 1\n" },
        .{
            .source = "def f():\n    # fmt: skip\n    x  =  1\n    y  =  2\n",
            .wanted = "def f():\n    # fmt: skip\n    x = 1\n    y = 2\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comma or colon after a comment moves ahead of the comment" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = [a  # c\n    , b]\n", .wanted = "x = [\n    a,  # c\n    b,\n]\n" },
        .{ .source = "x = {a  # c\n    : 1}\n", .wanted = "x = {\n    a:  # c\n    1\n}\n" },
        .{
            .source = "def f(a, *  # c\n      , b):\n    pass\n",
            .wanted = "def f(\n    a,\n    *,  # c\n    b,\n):\n    pass\n",
        },
        .{
            .source = "def f(a, /  # c\n      , b):\n    pass\n",
            .wanted = "def f(\n    a,\n    /,  # c\n    b,\n):\n    pass\n",
        },
        .{ .source = "f(a  # c\n, b)\n", .wanted = "f(\n    a,  # c\n    b,\n)\n" },
        .{
            .source = "x = [a  # c\n for a in b]\n",
            .wanted = "x = [\n    a  # c\n    for a in b\n]\n",
        },
        .{ .source = "x[a  # c\n, b]\n", .wanted = "x[\n    a,  # c\n    b,\n]\n" },
        .{ .source = "x = [a\n# c\n, b]\n", .wanted = "x = [\n    a,\n    # c\n    b,\n]\n" },
        .{
            .source = "from a import (b  # c\n, d)\n",
            .wanted = "from a import (\n    b,  # c\n    d,\n)\n",
        },
        .{
            .source = "class A(B  # c\n, C):\n    pass\n",
            .wanted = "class A(\n    B,  # c\n    C,\n):\n    pass\n",
        },
        .{ .source = "f(a=b  # c\n, d=e)\n", .wanted = "f(\n    a=b,  # c\n    d=e,\n)\n" },
        .{ .source = "x = [a, b  # c\n,]\n", .wanted = "x = [\n    a,\n    b,  # c\n]\n" },
        .{
            .source = "x = {a: [b  # c\n, d]}\n",
            .wanted = "x = {\n    a: [\n        b,  # c\n        d,\n    ]\n}\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment in a lambda header moves where ruff lays it out" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "x = (lambda  # c\n    : 1)\n", .wanted = "x = lambda: (  # c\n    1\n)\n" },
        .{
            .source = "x = (lambda a, b  # c\n: a)\n",
            .wanted = "x = lambda a, b: (  # c\n    a\n)\n",
        },
        .{ .source = "x = (lambda a:  # c\nb)\n", .wanted = "x = lambda a: (  # c\n    b\n)\n" },
        .{
            .source = "x = (lambda a\n# c\n: a)\n",
            .wanted = "x = lambda a: (\n    # c\n    a\n)\n",
        },
        .{
            .source = "x = (lambda  # c\na=f(b): 1)\n",
            .wanted = "x = (\n    lambda  # c\n    a=f(b): 1\n)\n",
        },
        .{
            .source = "x = (lambda a=f(b  # c\n    ): 1)\n",
            .wanted = "x = (\n    lambda a=f(\n        b  # c\n    ): 1\n)\n",
        },
        .{
            .source = "x = (lambda a=f(  # c\nb): 1)\n",
            .wanted = "x = (\n    lambda a=f(  # c\n        b\n    ): 1\n)\n",
        },
        .{
            .source = "return (lambda a=f(  # c\nb): 1)\n",
            .wanted = "return (\n    lambda a=f(  # c\n        b\n    ): 1\n)\n",
        },
        .{
            .source = "x = lambda a=f(  # c\n b), c=1: 1\n",
            .wanted = "x = (\n    lambda a=f(  # c\n        b\n    ),\n    c=1: 1\n)\n",
        },
        .{
            .source = "x = (lambda a=f  # c\n(b): 1)\n",
            .wanted = "x = (\n    lambda a=f(b): 1  # c\n)\n",
        },
        .{
            .source = "x = (lambda a=(b)  # c\n: c)\n",
            .wanted = "x = lambda a=(b): (  # c\n    c\n)\n",
        },
        .{
            .source = "x = (lambda a: lambda b  # c\n: c)\n",
            .wanted = "x = lambda a: (\n    lambda b: (  # c\n        c\n    )\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comment among lambda parameters puts each parameter on its own line" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x = (lambda a  # c\n, b, c: 1)\n",
            .wanted = "x = (\n    lambda a,  # c\n    b,\n    c: 1\n)\n",
        },
        .{
            .source = "x = (lambda a, b,\n# c\nc: 1)\n",
            .wanted = "x = (\n    lambda a,\n    b,\n    # c\n    c: 1\n)\n",
        },
        .{
            .source = "x = (lambda a, *, b  # c\n, c: 1)\n",
            .wanted = "x = (\n    lambda a,\n    *,\n    b,  # c\n    c: 1\n)\n",
        },
        .{
            .source = "x = (lambda a, /, b  # c\n, c: 1)\n",
            .wanted = "x = (\n    lambda a,\n    /,\n    b,  # c\n    c: 1\n)\n",
        },
        .{
            .source = "x = (lambda a,  # c\n *b, c: 1)\n",
            .wanted = "x = (\n    lambda a,  # c\n    *b,\n    c: 1\n)\n",
        },
        .{
            .source = "x = (lambda a, b=  # c\n1: a + b)\n",
            .wanted = "x = (\n    lambda a,\n    b=  # c\n    1: a + b\n)\n",
        },
        .{
            .source = "f(lambda a=f(  # c\n b), c=1: 1)\n",
            .wanted = "f(\n    lambda a=f(  # c\n        b\n    ),\n    c=1: 1\n)\n",
        },
        .{
            .source = "x = [lambda a=[  # c\n b], c=1: 1]\n",
            .wanted = "x = [\n    lambda a=[  # c\n        b\n    ],\n    c=1: 1\n]\n",
        },
        .{
            .source = "x = (lambda a=lambda b  # c\n, c: 1: 2)\n",
            .wanted = "x = (\n    lambda a=lambda b,  # c\n    c: 1: 2\n)\n",
        },
        .{
            .source = "x = (lambda  # c\na, b: 1)\n",
            .wanted = "x = (\n    lambda  # c\n    a, b: 1\n)\n",
        },
        .{
            .source = "x = (lambda\n# c\na, b, c: 1)\n",
            .wanted = "x = (\n    lambda\n    # c\n    a, b, c: 1\n)\n",
        },
        .{
            .source = "lambda a=f(  # c\n b), c=1: 1\n",
            .wanted = "lambda a=f(  # c\n    b\n), c=1: 1\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented tuple element wraps the tuple" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "z = (a  # c\n), b\n",
            .wanted = "z = (\n    (\n        a  # c\n    ),\n    b,\n)\n",
        },
        .{
            .source = "z = b, (a  # c\n)\n",
            .wanted = "z = (\n    b,\n    (\n        a  # c\n    ),\n)\n",
        },
        .{ .source = "return (a  # c\n), b\n", .wanted = "return (\n    a  # c\n), b\n" },
        .{
            .source = "for x in (a  # c\n), b:\n    pass\n",
            .wanted = "for x in (\n    (\n        a  # c\n    ),\n    b,\n):\n    pass\n",
        },
        .{
            .source = "z[(a  # c\n), b]\n",
            .wanted = "z[\n    (\n        a  # c\n    ),\n    b,\n]\n",
        },
        .{
            .source = "z = ((a  # c\n), b), d\n",
            .wanted = "z = (\n    (\n        (\n            a  # c\n        ),\n        b,\n" ++
                "    ),\n    d,\n)\n",
        },
        .{
            .source = "z = (a\n# c\n), b\n",
            .wanted = "z = (\n    (\n        a\n        # c\n    ),\n    b,\n)\n",
        },
        .{
            .source = "z = (  # c\na), b\n",
            .wanted = "z = (\n    (  # c\n        a\n    ),\n    b,\n)\n",
        },
        .{ .source = "(a  # c\n), b\n", .wanted = "(\n    (\n        a  # c\n    ),\n    b,\n)\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lone with target after a call keeps the layout ruff gives it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "with a(b,).c as d:\n    pass\n",
            .wanted = "with a(\n    b,\n).c as d:\n    pass\n",
        },
        .{
            .source = "with -a(  # c\nb).c as d:\n    pass\n",
            .wanted = "with -a(  # c\n    b\n).c as d:\n    pass\n",
        },
        .{
            .source = "with (a(b,).c as d):\n    pass\n",
            .wanted = "with a(\n    b,\n).c as d:\n    pass\n",
        },
        .{
            .source = "with a(b,).c(d).e as g:\n    pass\n",
            .wanted = "with (\n    a(\n        b,\n    )\n    .c(d)\n    .e as g\n):\n" ++
                "    pass\n",
        },
        .{
            .source = "with ~a(b,).c as d:\n    pass\n",
            .wanted = "with (\n    ~a(\n        b,\n    ).c as d\n):\n    pass\n",
        },
        .{
            .source = "with a + b(c,).d as e:\n    pass\n",
            .wanted = "with (\n    a\n    + b(\n        c,\n    ).d as e\n):\n    pass\n",
        },
        .{
            .source = "with a(b,) + c as d:\n    pass\n",
            .wanted = "with (\n    a(\n        b,\n    )\n    + c as d\n):\n    pass\n",
        },
        .{
            .source = "async def f():\n    with await a(b,).c as d:\n        pass\n",
            .wanted = "async def f():\n    with await a(\n        b,\n    ).c as d:\n" ++
                "        pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a unary operand holding a comment takes the parentheses ruff gives it" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "z = -aaa[  # c\n    bbb\n]\n",
            .wanted = "z = (\n    -aaa[  # c\n        bbb\n    ]\n)\n",
        },
        .{
            .source = "z = ~(b  # c\n).real\n",
            .wanted = "z = (\n    ~(\n        b  # c\n    ).real\n)\n",
        },
        .{
            .source = "z = ~(b  # c\n).real.imag\n",
            .wanted = "z = (\n    ~(\n        b  # c\n    ).real.imag\n)\n",
        },
        .{ .source = "z = -(b  # c\n).real\n", .wanted = "z = -(\n    b  # c\n).real\n" },
        .{ .source = "z = (- -  # c\na[b])\n", .wanted = "z = (\n    --a[b]  # c\n)\n" },
        .{ .source = "z = (not not  # c\na)\n", .wanted = "z = (\n    not not a  # c\n)\n" },
        .{ .source = "z = (-  # c\n-a[b])\n", .wanted = "z = --a[b]  # c\n" },
        .{
            .source = "with -a[  # c\nb]:\n    pass\n",
            .wanted = "with (\n    -a[  # c\n        b\n    ]\n):\n    pass\n",
        },
        .{
            .source = "with -a(  # c\nb).c as d:\n    pass\n",
            .wanted = "with -a(  # c\n    b\n).c as d:\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an operand ending in brackets that hold only a comment takes parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "z = d + a(  # c\n)\n", .wanted = "z = (\n    d\n    + a(  # c\n    )\n)\n" },
        .{
            .source = "z = d + -a(  # c\n)\n",
            .wanted = "z = (\n    d\n    + -a(  # c\n    )\n)\n",
        },
        .{ .source = "z = d + [  # c\n]\n", .wanted = "z = (\n    d\n    + [  # c\n    ]\n)\n" },
        .{
            .source = "z = d + a(b)(  # c\n)\n",
            .wanted = "z = (\n    d\n    + a(b)(  # c\n    )\n)\n",
        },
        .{ .source = "z = a(  # c\n)\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a magic trailing comma inside an operand keeps the parentheses of the value" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "z = a(b,) + c\n",
            .wanted = "z = (\n    a(\n        b,\n    )\n    + c\n)\n",
        },
        .{
            .source = "z = c + a(b,).c\n",
            .wanted = "z = (\n    c\n    + a(\n        b,\n    ).c\n)\n",
        },
        .{
            .source = "z = -a(b,) + c\n",
            .wanted = "z = (\n    -a(\n        b,\n    )\n    + c\n)\n",
        },
        .{
            .source = "z = ~a(b,) + c\n",
            .wanted = "z = (\n    ~a(\n        b,\n    )\n    + c\n)\n",
        },
        .{
            .source = "return (a(b,) + c)\n",
            .wanted = "return (\n    a(\n        b,\n    )\n    + c\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a commented yield tuple moves its parentheses onto the tuple" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n    x = (yield a,  # c\n        b)\n",
            .wanted = "def f():\n    x = yield (\n        a,  # c\n        b,\n    )\n",
        },
        .{
            .source = "def f():\n    x = (yield a,\n    # c\n    b)\n",
            .wanted = "def f():\n    x = yield (\n        a,\n        # c\n        b,\n" ++
                "    )\n",
        },
        .{
            .source = "def f():\n    return (yield a,  # c\n        b)\n",
            .wanted = "def f():\n    return (\n        yield (\n            a,  # c\n" ++
                "            b,\n        )\n    )\n",
        },
        .{
            .source = "def f():\n    x: y = (yield a,  # c\n        b)\n",
            .wanted = "def f():\n    x: y = yield (\n        a,  # c\n        b,\n    )\n",
        },
        .{
            .source = "def f():\n    x += (yield a,  # c\n        b)\n",
            .wanted = "def f():\n    x += yield (\n        a,  # c\n        b,\n    )\n",
        },
        .{
            .source = "def f():\n    (yield a,  # c\n        b)\n",
            .wanted = "def f():\n    (\n        yield (\n            a,  # c\n" ++
                "            b,\n        )\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a long chain of assignment targets formats as ruff lays it out" {
    const gpa = std.testing.allocator;
    const target_count: u32 = 2000;
    const run_count: u32 = 12;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var wanted: std.ArrayList(u8) = .empty;
    defer wanted.deinit(gpa);

    for (0..target_count) |index| {
        const wrapped = index > 0 and index % run_count == 0;

        try source.appendSlice(gpa, "held = ");
        try wanted.appendSlice(gpa, if (wrapped) "(\n    held\n) = " else "held = ");
    }

    try source.appendSlice(gpa, "1\n");
    try wanted.appendSlice(gpa, "1\n");

    var runner: Runner = undefined;

    try runner.init(gpa);
    defer runner.deinit(gpa);

    try std.testing.expectEqualStrings(wanted.items, try runner.format(source.items));
    try std.testing.expectEqualStrings(wanted.items, try runner.format(wanted.items));
}

test "an unsplittable value wraps the target as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "for x in (-dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddddd):\n    pass\n",
            .wanted = "for (\n    x\n" ++
                ") in -ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddd:" ++
                "\n    pass\n",
        },
        .{
            .source = "for x.y in -dddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddddddd:\n    pass\n",
        },
        .{
            .source = "x = y = -ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "ddddddddddddddddddddd\n",
            .wanted = "x = (\n    y\n" ++
                ") = -dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddd\n",
        },
        .{
            .source = "x = y.z = -ddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddddddddddddddddddddddd\n",
        },
        .{
            .source = "def f():\n" ++
                "    x = y = -dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd" ++
                "dddddddd" ++
                "d\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a long yield value parenthesizes the whole yield as ruff does" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n" ++
                "    x = yield aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n",
            .wanted = "def f():\n    x = (\n" ++
                "        yield aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "        + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    )\n",
        },
        .{
            .source = "def f():\n" ++
                "    x = yield from aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n",
            .wanted = "def f():\n    x = (\n" ++
                "        yield from aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "        + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    )\n",
        },
        .{
            .source = "def f():\n" ++
                "    x = yield aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa if c else bbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n",
            .wanted = "def f():\n    x = (\n" ++
                "        yield aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n        if c" ++
                "\n" ++
                "        else bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    )\n",
        },
        .{
            .source = "def f():\n" ++
                "    x += yield aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n",
            .wanted = "def f():\n    x += (\n" ++
                "        yield aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "        + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    )\n",
        },
        .{
            .source = "def f():\n" ++
                "    x: y = yield aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa + bbbbbbbbb" ++
                "bbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n",
            .wanted = "def f():\n    x: y = (\n" ++
                "        yield aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "        + bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a one line case body moves onto its own indented line" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "match x:\n    case [a, b]: pass\n",
            .wanted = "match x:\n    case [a, b]:\n        pass\n",
        },
        .{
            .source = "match x:\n    case [a, b]: x = 1; y = 2\n",
            .wanted = "match x:\n    case [a, b]:\n        x = 1\n        y = 2\n",
        },
        .{
            .source = "match x:\n    case a if a > 0: return a\n",
            .wanted = "match x:\n    case a if a > 0:\n        return a\n",
        },
        .{ .source = "case: int = 1\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a string after a module docstring and a comment keeps one blank line" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "'''a'''\n\n# c\n\n\"\"\"b\"\"\"\n",
            .wanted = "\"\"\"a\"\"\"\n\n# c\n\n\"\"\"b\"\"\"\n",
        },
        .{
            .source = "'''a'''\n# c\n\n\"\"\"b\"\"\"\n",
            .wanted = "\"\"\"a\"\"\"\n# c\n\n\"\"\"b\"\"\"\n",
        },
        .{
            .source = "'''a'''\n\n# c\n\"\"\"b\"\"\"\n",
            .wanted = "\"\"\"a\"\"\"\n\n# c\n\"\"\"b\"\"\"\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a stub body before an own line outer comment still collapses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def get() -> int:\n    ...\n\n# c\ndef get_all() -> int:\n    ...\n",
            .wanted = "def get() -> int: ...\n\n\n# c\ndef get_all() -> int: ...\n",
        },
        .{
            .source = "def get() -> int:\n    ...  # t\n\n# c\ndef get_all() -> int:\n    ...\n",
            .wanted = "def get() -> int: ...  # t\n\n\n# c\ndef get_all() -> int: ...\n",
        },
        .{
            .source = "class C:\n    def get(self) -> int:\n        ...\n\n    # c\n" ++
                "    def get_all(self) -> int:\n        ...\n",
            .wanted = "class C:\n    def get(self) -> int: ...\n\n    # c\n" ++
                "    def get_all(self) -> int: ...\n",
        },
        .{
            .source = "class C:\n    def get(self) -> int:\n        ...\n\n# outer\nx = 1\n",
            .wanted = "class C:\n    def get(self) -> int: ...\n\n\n# outer\nx = 1\n",
        },
        .{
            .source = "def get() -> int:\n    ...\n    # inside\n\ndef get_all() -> int:\n    .." ++
                ".\n",
            .wanted = "def get() -> int:\n    ...\n    # inside\n\n\ndef get_all() -> int: ...\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a blank line after a commented parameter list is kept" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f(\n    a,\n    # c\n    b=1,\n    ):\n\n    x = 1\n",
            .wanted = "def f(\n    a,\n    # c\n    b=1,\n):\n\n    x = 1\n",
        },
        .{
            .source = "class C(\n    A,\n    # c\n    B,\n    ):\n\n    x = 1\n",
            .wanted = "class C(\n    A,\n    # c\n    B,\n):\n    x = 1\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a trailing fmt off or chained fmt skip suppresses its statement" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "z  =  3  # fmt: off\ny  =  4\n", .wanted = "z  =  3  # fmt: off\ny = 4\n" },
        .{ .source = "z  =  3 # fmt: off\ny  =  4\n", .wanted = "z  =  3  # fmt: off\ny = 4\n" },
        .{ .source = "x  =  [1,2]  # c # fmt: skip\n" },
        .{ .source = "x  =  [1,2]  # fmt: skip # c\n" },
        .{ .source = "x  =  1  # type: ignore  # fmt: skip\n" },
        .{
            .source = "x  =  (\n    1  +  2\n)  # fmt: off\ny  =  4\n",
            .wanted = "x  =  (\n    1  +  2\n)  # fmt: off\ny = 4\n",
        },
        .{
            .source = "x = (\n    1  +  2  # fmt: skip\n)\n",
            .wanted = "x = (\n    1 + 2  # fmt: skip\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a suppressed region at block start keeps block indentation and clears blank lines" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "def f():\n    # fmt: off\n    # c\n    x  =  1\n    # fmt: on\n" },
        .{ .source = "def f():\n    # fmt: off\n    # c\n    # fmt: on\n    x = 1\n" },
        .{
            .source = "def f():\n    # fmt: off\n    x  =  1\n    \n    y  =  2\n    # fmt: on\n",
            .wanted = "def f():\n    # fmt: off\n    x  =  1\n\n    y  =  2\n    # fmt: on\n",
        },
        .{
            .source = "def f():\n    # fmt: off\n    x  =  1\n      \n    y  =  2\n    # fmt: on\n",
        },
        .{ .source = "# fmt: off\nx  =  1\n    \ny  =  2\n# fmt: on\n" },
        .{ .source = "def f():\n    # fmt: off\n    s = \"\"\"\n  \n    \"\"\"\n    # fmt: on\n" },
        .{
            .source = "def f():\n  # fmt: off\n  x  =  1\n  \n    \n  y  =  2\n  # fmt: on\n",
            .wanted = "def f():\n    # fmt: off\n    x  =  1\n\n      \n    y  =  2\n    # fmt: " ++
                "on\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a lambda inside a lambda parameter default keeps the outer header active" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "f = lambda x=lambda: 1, y=2: 0\n" },
        .{
            .source = "f = lambda x = lambda: 1, y = 2: 0\n",
            .wanted = "f = lambda x=lambda: 1, y=2: 0\n",
        },
        .{ .source = "f = lambda x=(lambda: 1), y=2: 0\n" },
        .{ .source = "f = lambda a=lambda b=1: b, c=2: 0\n" },
        .{ .source = "f = lambda a=lambda b=lambda c=1: c, d=2: b, e=3: a\n" },
        .{ .source = "f = lambda x=a[1 + 2 : 3], y=2: x\n" },
        .{ .source = "f = lambda x={1: 2}, y=3: x\n" },
        .{ .source = "f = lambda x=g(lambda a=1: a, b=2), y=3: x\n" },
        .{ .source = "def f(x: Callable = lambda a=lambda: 1, b=2: a, y: int = 3):\n    pass\n" },
        .{ .source = "g(lambda x=lambda: 1, y=2: 0, z=3)\n" },
        .{ .source = "x = a[lambda b=lambda: 1, c=2: b : 1]\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a docstring closing quote counts trailing backslashes and escapes before quotes" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "def f():\n    \"\"\"a\\\\\"\"\"\n" },
        .{ .source = "def f():\n    \"\"\"a\\\\\\\\\"\"\"\n" },
        .{ .source = "def f():\n    r\"\"\"a\\\\\"\"\"\n" },
        .{ .source = "def f():\n    \"\"\"a\\ \"\"\"\n" },
        .{ .source = "def f():\n    r\"\"\"a\\ \"\"\"\n" },
        .{ .source = "def f():\n    \"\"\"a\\\"\"\"\"\n" },
        .{ .source = "def f():\n    \"\"\"a\\\\\\\"\"\"\"\n" },
        .{ .source = "def f():\n    \"\"\"a\\\\\" \"\"\"\n" },
        .{ .source = "def f():\n    r\"\"\"a\\\"\"\"\"\n" },
        .{ .source = "def f():\n    \"\"\"First.\n\n    Last \"quoted\\\"\"\"\"\n" },
        .{ .source = "def f():\n    \"\"\"First.\n\n    Last\\\\\"\"\"\n" },
        .{ .source = "def f():\n    \"\"\"\n    a\" \"\"\"\n" },
        .{ .source = "def f():\n    \"\"\"\n    a\\\"\"\"\"\n" },
        .{ .source = "def f():\n    \"\"\"\n    a\\ \"\"\"\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a docstring drops a redundant u prefix on reindented and escaped paths" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n    u\"\"\"Doc.\"\"\"\n",
            .wanted = "def f():\n    \"\"\"Doc.\"\"\"\n",
        },
        .{
            .source = "class A:\n    U\"\"\"Doc.\"\"\"\n",
            .wanted = "class A:\n    \"\"\"Doc.\"\"\"\n",
        },
        .{ .source = "def f():\n    u'''Doc.'''\n", .wanted = "def f():\n    \"\"\"Doc.\"\"\"\n" },
        .{ .source = "def f():\n    u\"Doc.\"\n", .wanted = "def f():\n    \"Doc.\"\n" },
        .{
            .source = "def f():\n    u\"\"\"a\nb\"\"\"\n",
            .wanted = "def f():\n    \"\"\"a\n    b\"\"\"\n",
        },
        .{
            .source = "def f():\n    u\"\"\"a\\x00\"\"\"\n",
            .wanted = "def f():\n    \"\"\"a\\x00\"\"\"\n",
        },
        .{
            .source = "def f():\n    u\"\"\"Doc.\\\n    Body.\"\"\"\n",
            .wanted = "def f():\n    \"\"\"Doc.\\\n    Body.\"\"\"\n",
        },
        .{
            .source = "def f():\n    U'''Doc.\\\n    Body.'''\n",
            .wanted = "def f():\n    \"\"\"Doc.\\\n    Body.\"\"\"\n",
        },
        .{
            .source = "def f():\n    u'''a\"\"\"\\\nb'''\n",
            .wanted = "def f():\n    '''a\"\"\"\\\nb'''\n",
        },
        .{
            .source = "def f():\n    u\"\"\"   \"\"\"\n",
            .wanted = "def f():\n    \"\"\" \"\"\"\n",
        },
        .{ .source = "def f():\n    r\"\"\"Doc.\"\"\"\n" },
        .{ .source = "def f():\n    R\"\"\"Doc.\"\"\"\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a docstring expands leading tabs to eight-column stops when reindenting" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n    \"\"\"Doc.\n\n\tTab line.\n    Space line.\n    \"\"\"\n",
            .wanted = "def f():\n    \"\"\"Doc.\n\n        Tab line.\n" ++
                "    Space line.\n    \"\"\"\n",
        },
        .{
            .source = "def f():\n    \"\"\"Doc.\n\n    Line.\n    \tTabbed.\n    \"\"\"\n",
            .wanted = "def f():\n    \"\"\"Doc.\n\n    Line.\n        Tabbed.\n    \"\"\"\n",
        },
        .{
            .source = "def f():\n    \"\"\"Doc.\n\n \tSpaceTab.\n    FourSpaces.\n    \"\"\"\n",
            .wanted = "def f():\n    \"\"\"Doc.\n\n        SpaceTab.\n" ++
                "    FourSpaces.\n    \"\"\"\n",
        },
        .{
            .source = "def f():\n    \"\"\"Doc.\n\n\t  TabTwo.\n    Four.\n    \"\"\"\n",
            .wanted = "def f():\n    \"\"\"Doc.\n\n          TabTwo.\n    Four.\n    \"\"\"\n",
        },
        .{
            .source = "def f():\n    \"\"\"Doc.\n\n\tOne.\n\t\tTwo.\n    \"\"\"\n",
            .wanted = "def f():\n    \"\"\"Doc.\n\n    One.\n            Two.\n    \"\"\"\n",
        },
        .{ .source = "def f():\n    \"\"\"Doc.\n\n    a\tb\n    \"\"\"\n" },
        .{
            .source = "def f():\n    '''Doc.\n\n\tLast\"'''\n",
            .wanted = "def f():\n    '''Doc.\n\n    Last\"'''\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a riding comment does not capture an opening bracket from the next statement" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "a = 0, 1  # c\n(x)\n" },
        .{ .source = "x = a.b  # c\n(y)\n" },
        .{ .source = "x = a + b  # c\n[y]\n" },
        .{ .source = "del a, b  # c\n(x)\n" },
        .{ .source = "a = 0, 1  # c\n\n(x)\n" },
        .{ .source = "x = -a  # c\n(y)\n" },
        .{ .source = "async def f():\n    await a  # c\n    (y)\n" },
        .{ .source = "f = lambda: a  # c\n(y)\n" },
        .{
            .source = "def f():\n    x = a.b  # c\n(y)\n",
            .wanted = "def f():\n    x = a.b  # c\n\n\n(y)\n",
        },
        .{
            .source = "x = (\n    a.b  # c\n    (y)\n)\n",
            .wanted = "x = a.b(y)  # c\n",
        },
        .{
            .source = "x = (\n    a.b  # c\n    [y]\n)\n",
            .wanted = "x = a.b[y]  # c\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "fmt off regions respect logical lines and dedents" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "def f():\n    # fmt: off\n    y = (b,\nc)\n" },
        .{ .source = "# fmt: off\ny = [\n# fmt: on\n1,2]\n" },
        .{
            .source = "def f():\n    # fmt: off\n    y = a + \\\nb\nx = 1\n",
            .wanted = "def f():\n    # fmt: off\n    y = a + \\\nb\n\n\nx = 1\n",
        },
        .{
            .source = "def f():\n  # fmt: off\n  x = [\n    1,\n  ]\n  # fmt: on\n  return x\n",
            .wanted = "def f():\n    # fmt: off\n    x = [\n    1,\n  ]\n" ++
                "    # fmt: on\n    return x\n",
        },
        .{
            .source = "def f():\n  # fmt: off\n  x = a + \\\n    b\n  y = 2\n  # fmt: on\n",
            .wanted = "def f():\n    # fmt: off\n    x = a + \\\n    b\n" ++
                "    y = 2\n    # fmt: on\n",
        },
        .{
            .source = "def f():\n    # fmt: off\n    return  1\n    # fmt: on\n" ++
                "def g():\n    pass\n",
            .wanted = "def f():\n    # fmt: off\n    return  1\n    # fmt: on\n\n\n" ++
                "def g():\n    pass\n",
        },
        .{
            .source = "class A:\n    def f(self):\n        # fmt: off\n" ++
                "        return  1\n        # fmt: on\n    def g(self):\n        pass\n",
            .wanted = "class A:\n    def f(self):\n        # fmt: off\n" ++
                "        return  1\n        # fmt: on\n\n    def g(self):\n        pass\n",
        },
        .{ .source = "def f():\n    # fmt: off\n    return  1\n    # fmt: on\n    x = 1\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "inline bodies, stubs and comments preserve block boundaries and blank lines" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "class A: x = 1\n    # c\n",
            .wanted = "class A:\n    x = 1\n    # c\n",
        },
        .{
            .source = "if a: b\n    # c\nd\n",
            .wanted = "if a:\n    b\n    # c\nd\n",
        },
        .{
            .source = "for x in y:\n    for z in w: f(z)\n        # c\n",
            .wanted = "for x in y:\n    for z in w:\n        f(z)\n        # c\n",
        },
        .{
            .source = "def f(): ...\n    # c\nx = 1\n",
            .wanted = "def f():\n    ...\n    # c\n\n\nx = 1\n",
        },
        .{
            .source = "def f(): ...\n    # c\nx = 1\n",
            .stub = true,
            .wanted = "def f():\n    ...\n    # c\n\nx = 1\n",
        },
        .{
            .source = "class A:\n    if X:\n        def f(self): ...\n    def g(self): ...\n",
            .wanted = "class A:\n    if X:\n\n        def f(self): ...\n\n" ++
                "    def g(self): ...\n",
        },
        .{
            .source = "if X:\n    def f(): ...\ndef g(): ...\n",
            .wanted = "if X:\n\n    def f(): ...\n\n\ndef g(): ...\n",
        },
        .{
            .source = "@overload\ndef f(a: int) -> int:  # c\n    ...\n" ++
                "@overload\ndef f(a: str) -> str: ...\n",
        },
        .{ .source = "def f(): (...)\n" },
        .{ .source = "def f():\n    (...)\n", .wanted = "def f(): (...)\n" },
        .{ .source = "class A:\n    (...)\n", .wanted = "class A: (...)\n" },
        .{
            .source = "def f():\n    (...)\ndef g():\n    (...)\n",
            .stub = true,
            .wanted = "def f(): (...)\ndef g(): (...)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        runner.held.stub = case.stub;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "branch comments, definition leaders and non-docstring strings keep ruff blanks" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "if x:\n    import a\n    # c\nelse:\n    pass\n" },
        .{ .source = "if x:\n    import a\n    # c\nelif y:\n    pass\n" },
        .{ .source = "try:\n    import a\n    # c\nexcept Exception:\n    pass\n" },
        .{
            .source = "class A:\n    x = 1\n        # c\n    def g(self):\n        pass\n",
            .wanted = "class A:\n    x = 1\n\n    # c\n    def g(self):\n        pass\n",
        },
        .{
            .source = "class A:\n    def f(self):\n        pass\n# MYPY:\n" ++
                "    @dec\n    def g(self):\n        pass\n",
            .wanted = "class A:\n    def f(self):\n        pass\n\n    # MYPY:\n" ++
                "    @dec\n    def g(self):\n        pass\n",
        },
        .{
            .source = "if x:\n    def f():\n        pass\n# c\nelif y:\n    pass\n",
            .wanted = "if x:\n\n    def f():\n        pass\n# c\nelif y:\n    pass\n",
        },
        .{
            .source = "if x:\n    def f():\n        pass\n\n# c\nelif y:\n    pass\n",
            .wanted = "if x:\n\n    def f():\n        pass\n\n# c\nelif y:\n    pass\n",
        },
        .{ .source = "def f():\n\n    \"xx\" in d\n" },
        .{ .source = "def f():\n\n    \"a\".format(x)\n" },
        .{ .source = "def f():\n\n    \"a\" + x\n" },
        .{ .source = "def f():\n\n    \"doc\"\n", .wanted = "def f():\n    \"doc\"\n" },
        .{
            .source = "if x:\n    y: int\nelse:\n    # c\n\n    def f(): ...\n",
            .stub = true,
        },
        .{
            .source = "if x:\n    a; b\n    # c\nelse:\n    pass\n",
            .wanted = "if x:\n    a\n    b\n# c\nelse:\n    pass\n",
        },
        .{
            .source = "if x:\n    a; b\n        # c\nelse:\n    pass\n",
            .wanted = "if x:\n    a\n    b\n# c\nelse:\n    pass\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        runner.held.stub = case.stub;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

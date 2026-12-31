const std = @import("std");
const assert = std.debug.assert;
const Blocks = @import("../syntax.zig").markup.blocks.Blocks;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const Formatter = @import("markup.zig").Formatter;
const FormatterError = @import("formatters.zig").FormatterError;
const Index = @import("../text.zig").line_index.LineIndex;
const Input = @import("markup.zig").Input;
const Kind = @import("../syntax.zig").markup.Kind;
const RawTextTag = @import("../syntax.zig").markup.Vocabulary.RawTextTag;
const TagSpecification = @import("../syntax.zig").markup.Vocabulary.TagSpecification;
const Tokens = @import("../syntax.zig").markup.tokens.Tokens;
const Tree = @import("../syntax.zig").markup.tree.Tree;
const Vocabulary = @import("../syntax.zig").markup.Vocabulary;
const blocks = @import("../syntax.zig").markup.blocks;
const corpus = @import("../testing/corpus.zig");
const diagnose = @import("../syntax.zig").markup.diagnose;
const django = @import("../syntax.zig").markup.django;
const floor = @import("../testing/floor.zig");
const lexer = @import("../syntax.zig").markup.lex;
const markup_testing = @import("../syntax/testing/markup.zig");
const markup_tree = @import("../syntax.zig").markup.tree;
const scan = @import("../text.zig").scan;
const stripe = @import("../testing/stripe.zig");
const HeldError = FormatterError || error{Truncated};

const Held = struct {
    formatter: Formatter,
    index: Index,
    map: Blocks,
    tokens: Tokens,
    tree: Tree,

    fn init(held: *Held, gpa: std.mem.Allocator) !void {
        held.formatter = try .init(gpa, .{
            .element_count_max = element_count_max,
            .line_count_max = line_count_max,
            .scratch_bytes_max = out_bytes_max,
        });

        errdefer held.formatter.deinit(gpa);

        held.index = try .init(gpa, line_count_max);
        errdefer held.index.deinit(gpa);

        held.map = try .init(gpa, tag_count_max);
        errdefer held.map.deinit(gpa);

        held.tokens = try .init(gpa, token_count_max);
        errdefer held.tokens.deinit(gpa);

        held.tree = try .init(gpa, .{
            .diagnostic_count_max = diagnostic_count_max,
            .node_count_max = node_count_max,
        });

        assert(held.tokens.count() == 0);
        assert(held.index.count() == 1);
    }

    fn deinit(held: *Held, gpa: std.mem.Allocator) void {
        assert(held.tokens.capacity() == token_count_max);
        assert(held.index.capacity() == line_count_max);

        held.tree.deinit(gpa);
        held.tokens.deinit(gpa);
        held.map.deinit(gpa);
        held.index.deinit(gpa);
        held.formatter.deinit(gpa);
        held.* = undefined;
    }

    fn built(held: *Held, source: []const u8) error{Truncated}!Input {
        assert(source.len < std.math.maxInt(u32));

        return held.built_with(source, &markup_testing.raw_text_tags);
    }

    fn built_with(
        held: *Held,
        source: []const u8,
        raw_text_tags: []const RawTextTag,
    ) error{Truncated}!Input {
        assert(source.len < std.math.maxInt(u32));
        assert(raw_text_tags.len <= std.math.maxInt(u32));

        held.tokens.clear();

        try held.index.build(source);
        try lexer.lex_with(source, &held.tokens, raw_text_tags);

        const tokens = held.tokens.slice();
        const structure = blocks.build(&held.map, source, tokens, &block_vocabulary);
        if (structure != .complete) return error.Truncated;

        _ = markup_tree.build(source, tokens, &held.tree);

        diagnose(std.testing.allocator, source, tokens, &held.tree) catch return error.Truncated;

        assert(held.tree.count() > 0);

        return .{
            .index = &held.index,
            .map = &held.map,
            .options = .default,
            .source = source,
            .tokens = held.tokens.slice(),
            .tree = &held.tree,
        };
    }

    fn format(held: *Held, source: []const u8, out: *Buffer) HeldError!void {
        assert(source.len < std.math.maxInt(u32));

        const input = try held.built(source);

        assert(input.source.len == source.len);

        return held.formatter.format(&input, out);
    }

    fn kinds(held: *Held, arena: std.mem.Allocator, source: []const u8) ![]const Row {
        assert(source.len <= std.math.maxInt(u32));

        try lexer.lex_with(source, &held.tokens, &markup_testing.raw_text_tags);

        var rows: std.ArrayList(Row) = .empty;

        for (held.tokens.slice()) |token| {
            if (token.kind == .whitespace) continue;

            const bytes = try compacted(arena, token.text(source));

            if (token.kind == .text) {
                if (bytes.len == 0) continue;
            }

            try rows.append(arena, .{ .bytes = bytes, .kind = token.kind });
        }

        assert(rows.items.len <= held.tokens.count());

        return rows.items;
    }

    fn comments(held: *Held, arena: std.mem.Allocator, source: []const u8) ![]const []const u8 {
        assert(source.len <= std.math.maxInt(u32));

        try lexer.lex_with(source, &held.tokens, &markup_testing.raw_text_tags);

        var found: std.ArrayList([]const u8) = .empty;

        for (held.tokens.slice()) |token| {
            switch (token.kind) {
                .comment_text, .html_comment_open => {},
                else => continue,
            }

            try found.append(arena, std.mem.trim(u8, token.text(source), ascii_whitespace));
        }

        assert(found.items.len <= held.tokens.count());

        return found.items;
    }
};

const RelationsWorker = struct {
    arena: std.heap.ArenaAllocator,
    first: Buffer,
    held: Held,
    second: Buffer,

    pub const Item = corpus.File;
    pub const Shared = struct {};
    pub const Tally = struct { compared: u32 };
    pub const weight = corpus.File.weight;

    pub fn init(worker: *RelationsWorker, gpa: std.mem.Allocator, shared: *const Shared) !void {
        assert(@TypeOf(shared.*) == Shared);

        worker.arena = .init(gpa);
        errdefer worker.arena.deinit();

        worker.first = try .init(gpa, out_bytes_max);
        errdefer worker.first.deinit(gpa);

        try worker.held.init(gpa);
        errdefer worker.held.deinit(gpa);

        worker.second = try .init(gpa, out_bytes_max);

        assert(worker.first.empty());
        assert(worker.second.empty());
    }

    pub fn deinit(worker: *RelationsWorker, gpa: std.mem.Allocator) void {
        assert(worker.first.capacity() == out_bytes_max);
        assert(worker.second.capacity() == out_bytes_max);

        worker.second.deinit(gpa);
        worker.held.deinit(gpa);
        worker.first.deinit(gpa);
        worker.arena.deinit();
        worker.* = undefined;
    }

    pub fn visit(worker: *RelationsWorker, file: *const corpus.File, tally: *Tally) !void {
        assert(file.name.len > 0);
        assert(file.source.len <= std.math.maxInt(u32));

        worker.held.format(file.source, &worker.first) catch |err| switch (err) {
            error.OutputExhausted, error.SourceInvalid, error.Truncated => return,
        };

        _ = worker.arena.reset(.retain_capacity);

        const arena = worker.arena.allocator();
        const once = worker.first.const_slice();

        const formatted: FormattedFile = .{
            .name = file.name,
            .once = once,
            .source = file.source,
        };

        try expect_tokens_kept(&worker.held, arena, &formatted);
        try expect_comments_kept(&worker.held, arena, &formatted);
        try expect_idempotent(&worker.held, &formatted, &worker.second);

        tally.compared += 1;
    }
};

const FormattedFile = struct {
    name: []const u8,
    once: []const u8,
    source: []const u8 = "",
};

const NamedCheck = struct {
    held: bool,
    name: []const u8,
};

const Row = struct {
    bytes: []const u8,
    kind: Kind,
};

const RowPair = struct {
    after: []const Row,
    before: []const Row,
};

const TextListPair = struct {
    after: []const []const u8,
    before: []const []const u8,
};

const ascii_whitespace = " \t\n\x0c\r";

const block_vocabulary: Vocabulary = .{
    .dialect = .html,
    .end_prefix = "end",
    .extends_tags = &.{},
    .only_word = null,
    .raw_text_tags = &markup_testing.raw_text_tags,
    .specifications = &specifications,
    .template_imports = &.{},
};

const element_count_max: u32 = 1 << 18;
const diagnostic_count_max: u32 = 1 << 12;
const fixture_count_min: u32 = 300;
const fixture_root = "tests/fixtures/templates";
const line_count_max: u32 = 1 << 16;
const node_count_max: u32 = 1 << 17;
const out_bytes_max: u32 = 1 << 22;
const refusal_count: u32 = 22;
const source_bytes_max: u32 = 1 << 28;

const specifications = [_]TagSpecification{
    .{ .intermediates = &.{.{ .name = "empty" }}, .name = "for" },
    .{
        .intermediates = &.{
            .{ .name = "elif", .repeats = true },
            .{ .name = "else" },
        },
        .name = "if",
    },
    .{ .intermediates = &.{.{ .name = "else" }}, .name = "ifequal" },
    .{ .intermediates = &.{.{ .name = "else" }}, .name = "ifnotequal" },
    .{ .intermediates = &.{.{ .name = "plural" }}, .name = "blocktranslate" },
};

const tag_count_max: u32 = 1 << 14;
const token_count_max: u32 = 1 << 18;

fn fixtures(gpa: std.mem.Allocator) !corpus.Files {
    var files = try corpus.collect(
        gpa,
        fixture_root,
        source_bytes_max,
        markup_testing.template_selected,
    );

    errdefer files.deinit(gpa);

    if (files.slice().len <= fixture_count_min) {
        std.debug.print("{d} fixture templates under {s}\n", .{ files.slice().len, fixture_root });

        return error.TestUnexpectedResult;
    }

    return files;
}

fn compacted(arena: std.mem.Allocator, text: []const u8) ![]const u8 {
    assert(text.len < std.math.maxInt(u32));

    var bytes: std.ArrayList(u8) = try .initCapacity(arena, text.len);

    for (text) |byte| {
        if (scan.is_ascii_whitespace(byte)) continue;

        bytes.appendAssumeCapacity(byte);
    }

    assert(bytes.items.len <= text.len);

    return bytes.items;
}

fn rows_equal(pair: *const RowPair) bool {
    if (pair.before.len != pair.after.len) return false;

    for (pair.before, pair.after) |left, right| {
        if (left.kind != right.kind) return false;
        if (!std.mem.eql(u8, left.bytes, right.bytes)) return false;
    }

    return true;
}

fn texts_equal(pair: *const TextListPair) bool {
    if (pair.before.len != pair.after.len) return false;

    for (pair.before, pair.after) |left, right| {
        if (!std.mem.eql(u8, left, right)) return false;
    }

    return true;
}

fn is_complete(result: HeldError!void) bool {
    if (std.meta.isError(result)) return false;

    return true;
}

fn is_refused(result: HeldError!void) bool {
    if (!std.meta.isError(result)) return false;

    result catch |err| switch (err) {
        error.OutputExhausted, error.Truncated => return false,
        error.SourceInvalid => return true,
    };

    return false;
}

fn expect_named(comptime message: []const u8, check: *const NamedCheck) !void {
    comptime assert(message.len > 0);
    assert(check.name.len > 0);

    if (check.held) return;

    std.debug.print("{s} " ++ message ++ "\n", .{check.name});

    return error.TestUnexpectedResult;
}

fn expect_tokens_kept(
    held: *Held,
    arena: std.mem.Allocator,
    file: *const FormattedFile,
) !void {
    assert(file.name.len > 0);
    assert(file.once.len < std.math.maxInt(u32));
    assert(file.source.len <= std.math.maxInt(u32));

    const before = try held.kinds(arena, file.source);
    const after = try held.kinds(arena, file.once);
    const check: NamedCheck = .{
        .held = rows_equal(&.{ .after = after, .before = before }),
        .name = file.name,
    };

    try expect_named("lost or gained a token", &check);
}

fn expect_comments_kept(
    held: *Held,
    arena: std.mem.Allocator,
    file: *const FormattedFile,
) !void {
    assert(file.name.len > 0);
    assert(file.once.len < std.math.maxInt(u32));
    assert(file.source.len <= std.math.maxInt(u32));

    const before = try held.comments(arena, file.source);
    const after = try held.comments(arena, file.once);
    const check: NamedCheck = .{
        .held = texts_equal(&.{ .after = after, .before = before }),
        .name = file.name,
    };

    try expect_named("lost a comment", &check);
}

fn expect_idempotent(held: *Held, file: *const FormattedFile, second: *Buffer) !void {
    assert(file.name.len > 0);
    assert(file.once.len < std.math.maxInt(u32));

    const outcome = held.format(file.once, second);

    try expect_named("refuses its own output", &.{
        .held = is_complete(outcome),
        .name = file.name,
    });

    if (std.mem.eql(u8, file.once, second.const_slice())) return;

    std.debug.print("{s} is not idempotent\n", .{file.name});

    return std.testing.expectEqualStrings(file.once, second.const_slice());
}

test "the three relations hold over the corpus" {
    const gpa = std.testing.allocator;
    const root = corpus.named(.root) orelse return error.SkipZigTest;
    var files = try corpus.collect(gpa, root, source_bytes_max, markup_testing.template_selected);
    defer files.deinit(gpa);

    try std.testing.expect(files.slice().len > 0);

    var tally: RelationsWorker.Tally = .{ .compared = 0 };

    try stripe.run(RelationsWorker, gpa, &.{}, files.slice(), &tally);

    if (tally.compared >= floor.corpus_format_markup) return;

    std.debug.print(
        "{d} corpus templates formatted, floor {d}\n",
        .{ tally.compared, floor.corpus_format_markup },
    );

    return error.TestUnexpectedResult;
}

test "formatting formatted output changes nothing" {
    const gpa = std.testing.allocator;
    var first: Buffer = try .init(gpa, out_bytes_max);
    defer first.deinit(gpa);

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var second: Buffer = try .init(gpa, out_bytes_max);
    defer second.deinit(gpa);

    var files = try fixtures(gpa);
    defer files.deinit(gpa);

    for (files.slice()) |file| {
        held.format(file.source, &first) catch |err| switch (err) {
            error.OutputExhausted => return err,
            error.SourceInvalid, error.Truncated => continue,
        };

        try expect_idempotent(
            &held,
            &.{ .name = file.name, .once = first.const_slice() },
            &second,
        );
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

    var files = try fixtures(gpa);
    defer files.deinit(gpa);

    for (files.slice()) |file| {
        held.format(file.source, &out) catch |err| switch (err) {
            error.OutputExhausted => return err,
            error.SourceInvalid, error.Truncated => continue,
        };

        _ = arena.reset(.retain_capacity);

        const formatted: FormattedFile = .{
            .name = file.name,
            .once = out.const_slice(),
            .source = file.source,
        };

        try expect_tokens_kept(&held, arena.allocator(), &formatted);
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

    var files = try fixtures(gpa);
    defer files.deinit(gpa);

    for (files.slice()) |file| {
        held.format(file.source, &out) catch |err| switch (err) {
            error.OutputExhausted => return err,
            error.SourceInvalid, error.Truncated => continue,
        };

        _ = arena.reset(.retain_capacity);

        const allocator = arena.allocator();
        const formatted: FormattedFile = .{
            .name = file.name,
            .once = out.const_slice(),
            .source = file.source,
        };

        try expect_comments_kept(&held, allocator, &formatted);
    }
}

test "a comment or verbatim body keeps the lines Django reads from it" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    const raw_text_tags = [_]RawTextTag{
        .{ .body = .comment, .end = "endcomment", .name = "comment", .stage = .parser },
        .{ .body = .text, .end = "endverbatim", .name = "verbatim", .stage = .lexer },
    };

    const cases = [_][2][]const u8{
        .{
            "<div>\n<p>\n{% comment %}\n  a\n     b\n{% endcomment %}\n</p>\n</div>\n",
            "<div>\n    <p>\n        {% comment %}\n  a\n     b\n{% endcomment %}\n" ++
                "    </p>\n</div>\n",
        },
        .{
            "<div>\n<p>\n{% verbatim %}\n  a\n     b\n{% endverbatim %}\n</p>\n</div>\n",
            "<div>\n    <p>\n        {% verbatim %}\n  a\n     b\n{% endverbatim %}\n" ++
                "    </p>\n</div>\n",
        },
    };

    for (cases) |case| {
        const input = try held.built_with(case[0], &raw_text_tags);

        try held.formatter.format(&input, &out);
        try std.testing.expectEqualStrings(case[1], out.const_slice());
    }
}

test "a file that does not parse is refused" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try std.testing.expectError(error.SourceInvalid, held.format("<div>\n", &out));
    try std.testing.expect(out.empty());
    try std.testing.expectError(error.SourceInvalid, held.format("{{ a \n", &out));
    try std.testing.expect(out.empty());
}

test "a range reads back the lines it names" {
    const gpa = std.testing.allocator;
    const source = "<div>\n<p>a</p>\n</div>\n";
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    const input = try held.built(source);
    const span = try held.formatter.range(&input, .{ .first = 1, .last = 1 }, &out);

    try std.testing.expectEqualStrings("<div>\n    <p>a</p>\n</div>\n", out.const_slice());
    try std.testing.expectEqualStrings("    <p>a</p>\n", span.text(out.const_slice()));
}

test "content after the body is formatted and a stray closing tag is refused" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var once: Buffer = try .init(gpa, out_bytes_max);
    defer once.deinit(gpa);

    var twice: Buffer = try .init(gpa, out_bytes_max);
    defer twice.deinit(gpa);

    const formatted = [_][]const u8{
        "<html><head></head><body><p>a</p></body><script src=\"x\"></script></html>",
        "<html><body><p>a</p></body></html><p>b</p>",
        "<html><body><p>a</p></body>text</html>",
    };

    for (formatted) |source| {
        try held.format(source, &once);
        try held.format(once.const_slice(), &twice);

        try std.testing.expectEqualStrings(once.const_slice(), twice.const_slice());
        try std.testing.expect(std.mem.countScalar(u8, once.const_slice(), '\n') > 0);
    }

    const refused = [_][]const u8{
        "<body><p>a</p></body></div>",
        "<html><body></body><p>b</p></div></html>",
        "<form><form></form>",
    };

    for (refused) |source| {
        try std.testing.expectError(error.SourceInvalid, held.format(source, &once));
    }
}

test "the refusal set holds its count" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var files = try fixtures(gpa);
    defer files.deinit(gpa);

    var refused: u32 = 0;

    for (files.slice()) |file| {
        if (!is_refused(held.format(file.source, &out))) continue;

        refused += 1;
    }

    try std.testing.expectEqual(refusal_count, refused);
}

test "blocktranslate without trimmed, multiline attributes, and django verbatim stay verbatim" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var second: Buffer = try .init(gpa, out_bytes_max);
    defer second.deinit(gpa);

    const cases = [_][2][]const u8{
        .{
            "<div>\n{% blocktranslate %}\nHello\n{% endblocktranslate %}\n</div>\n",
            "<div>\n    {% blocktranslate %}\nHello\n{% endblocktranslate %}\n</div>\n",
        },
        .{
            "<div>\n{% blocktranslate with a=x %}\nHello {{ a }}\n{% plural %}\n" ++
                "Hellos {{ a }}\n{% endblocktranslate %}\n</div>\n",
            "<div>\n    {% blocktranslate with a=x %}\nHello {{ a }}\n{% plural %}\n" ++
                "Hellos {{ a }}\n{% endblocktranslate %}\n</div>\n",
        },
        .{
            "<div>\n{% blocktrans %}\nHello\n{% endblocktrans %}\n</div>\n",
            "<div>\n    {% blocktrans %}\nHello\n{% endblocktrans %}\n</div>\n",
        },
        .{
            "<div>\n{% blocktranslate asvar trimmed %}\nHello\n{% endblocktranslate %}\n</div>\n",
            "<div>\n    {% blocktranslate asvar trimmed %}\nHello\n{% endblocktranslate %}\n" ++
                "</div>\n",
        },
        .{
            "<div>\n{% blocktranslate trimmed %}\nHello\n{% endblocktranslate %}\n</div>\n",
            "<div>\n    {% blocktranslate trimmed %}\n        Hello\n" ++
                "    {% endblocktranslate %}\n</div>\n",
        },
        .{
            "<section>\n<input value=\"a\n   b\">\n</section>\n",
            "<section>\n    <input value=\"a\n   b\">\n</section>\n",
        },
        .{
            "<section>\n<input value='a\n   b'>\n</section>\n",
            "<section>\n    <input value='a\n   b'>\n</section>\n",
        },
        .{
            "<div>\n<p>\n{% verbatim %}\n  a\n     b\n{% endverbatim %}\n</p>\n</div>\n",
            "<div>\n    <p>\n        {% verbatim %}\n  a\n     b\n{% endverbatim %}\n" ++
                "    </p>\n</div>\n",
        },
    };

    for (cases) |case| {
        const input = try built_django(&held, case[0]);

        try held.formatter.format(&input, &out);
        try std.testing.expectEqualStrings(case[1], out.const_slice());

        const again = try built_django(&held, out.const_slice());

        try held.formatter.format(&again, &second);
        try std.testing.expectEqualStrings(case[1], second.const_slice());
    }
}

fn built_django(held: *Held, source: []const u8) error{Truncated}!Input {
    assert(source.len < std.math.maxInt(u32));

    held.tokens.clear();

    try held.index.build(source);
    try lexer.lex_dialect(source, &held.tokens, django.vocabulary.raw_text_tags, .django);

    const tokens = held.tokens.slice();
    const structure = blocks.build(&held.map, source, tokens, &django.vocabulary);
    if (structure != .complete) return error.Truncated;

    _ = markup_tree.build_paired(source, tokens, &held.tree, .django, &held.map);

    assert(held.tree.count() > 0);

    return .{
        .index = &held.index,
        .map = &held.map,
        .options = .default,
        .source = source,
        .tokens = held.tokens.slice(),
        .tree = &held.tree,
    };
}

test "markup formatting preserves CRLF and honors explicit line endings" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    const crlf_in = "<div>\r\n<p>x</p>\r\n</div>\r\n";
    const crlf_out = "<div>\r\n    <p>x</p>\r\n</div>\r\n";
    const lf_in = "<div>\n<p>x</p>\n</div>\n";
    const lf_out = "<div>\n    <p>x</p>\n</div>\n";
    const cr_out = "<div>\r    <p>x</p>\r</div>\r";
    const auto_crlf = try held.built(crlf_in);

    try held.formatter.format(&auto_crlf, &out);
    try std.testing.expectEqualStrings(crlf_out, out.const_slice());

    var force_lf = try held.built(crlf_in);

    force_lf.line_ending = .line_feed;

    try held.formatter.format(&force_lf, &out);
    try std.testing.expectEqualStrings(lf_out, out.const_slice());

    var force_crlf = try held.built(lf_in);

    force_crlf.line_ending = .carriage_return_line_feed;

    try held.formatter.format(&force_crlf, &out);
    try std.testing.expectEqualStrings(crlf_out, out.const_slice());

    var force_cr = try held.built(lf_in);

    force_cr.line_ending = .carriage_return;

    try held.formatter.format(&force_cr, &out);
    try std.testing.expectEqualStrings(cr_out, out.const_slice());

    const crlf_attribute_in = "<section>\r\n<input value=\"a\r\n   b\">\r\n</section>\r\n";
    const crlf_attribute_out = "<section>\r\n    <input value=\"a\r\n   b\">\r\n</section>\r\n";
    const attribute_input = try built_django(&held, crlf_attribute_in);

    try held.formatter.format(&attribute_input, &out);
    try std.testing.expectEqualStrings(crlf_attribute_out, out.const_slice());
}

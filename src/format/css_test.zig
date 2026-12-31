const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const EventsType = @import("../syntax.zig").tree.EventsType;
const Formatter = @import("css.zig").Formatter;
const FormatterError = @import("formatters.zig").FormatterError;
const Input = @import("css.zig").Input;
const Kind = @import("../syntax.zig").css.Kind;
const Parser = @import("../syntax.zig").css.parse.Parser;
const Span = @import("../stdx.zig").bounded.Span;
const Structure = @import("../syntax.zig").tree.Structure;
const Tokens = @import("../syntax.zig").Tokens;
const TreeType = @import("../syntax.zig").tree.TreeType;
const corpus = @import("../testing/corpus.zig");
const cursors = @import("css.zig").cursors;
const environment = @import("../testing/environment.zig");
const floor = @import("../testing/floor.zig");
const lex = @import("../syntax.zig").lex.lex;
const raw_of = @import("../syntax.zig").raw.raw_of;
const oracle = @import("../testing/oracle.zig");
const stripe = @import("../testing/stripe.zig");
const walk = @import("walk.zig");
const Events = EventsType(Kind);
const HeldError = FormatterError || error{Truncated};
const Tree = TreeType(Kind);

const Held = struct {
    events: *Events,
    formatter: Formatter,
    parser: *Parser,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    fn init(held: *Held, gpa: std.mem.Allocator) !void {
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
        if (!held.lexed_of(source)) return error.Truncated;

        const input = held.input_of(source, held.parsed(source));

        assert(input.tokens.len == input.raw.len);
        assert(input.source.len == source.len);

        return held.formatter.format(&input, out);
    }

    fn range(
        held: *Held,
        source: []const u8,
        lines: walk.LineRange,
        out: *Buffer,
    ) HeldError!Span {
        if (!held.lexed_of(source)) return error.Truncated;

        const input = held.input_of(source, held.parsed(source));

        assert(input.tokens.len == input.raw.len);
        assert(lines.first <= lines.last);

        return held.formatter.range(&input, lines, out);
    }

    fn input_of(held: *const Held, source: []const u8, outcome: Structure) Input {
        assert(held.raw.count() == held.tokens.count());
        assert(source.len <= std.math.maxInt(u32));
        if (outcome == .complete) assert(held.tree.count() > 0);

        return .{
            .options = .default,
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

    fn lexed_of(held: *Held, source: []const u8) bool {
        assert(source.len <= std.math.maxInt(u32));

        held.tokens.clear();

        lex(.of(.css), source, &held.tokens) catch |err| switch (err) {
            error.Truncated => return false,
        };

        raw_of(Kind, held.tokens.slice(), &held.raw) catch |err| switch (err) {
            error.Truncated => return false,
        };

        assert(held.raw.count() == held.tokens.count());
        assert(held.tokens.count() <= token_count_max);

        return true;
    }

    fn classified(held: *Held, source: []const u8) void {
        assert(source.len <= std.math.maxInt(u32));

        const lexed = held.lexed_of(source);

        assert(lexed);
        assert(held.raw.count() <= token_count_max);
    }

    fn words(held: *Held, arena: std.mem.Allocator, source: []const u8) ![]const []const u8 {
        assert(source.len <= std.math.maxInt(u32));

        const complete = held.lexed_of(source);

        assert(complete);

        const lexed = held.tokens.slice();
        var listed: std.ArrayList([]const u8) = try .initCapacity(arena, lexed.len);

        for (lexed) |token| {
            const structural = token.kind == .block_end or token.kind == .block_start or
                token.kind == .newline;

            if (structural) continue;
            if (token.length == 0) continue;

            const word: []const u8 = if (token.kind == .string) "<string>" else token.text(source);

            listed.appendAssumeCapacity(word);
        }

        assert(listed.items.len <= lexed.len);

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

        const tokens = held.tokens.slice();
        var exponent_reach: u32 = 0;

        for (raw, tokens, 0..) |kind, token, index| {
            if (kind == .newline) continue;
            if (token.offset < exponent_reach) continue;

            found.appendAssumeCapacity(kind);

            if (kind != .dot) continue;
            if (index == 0) continue;
            if (raw[index - 1] != .number) continue;
            if (tokens[index - 1].end() != token.offset) continue;

            exponent_reach = exponent_reach_of(source, token.end());
        }

        assert(found.items.len <= raw.len);
        assert(raw.len == held.tokens.count());
    }

    fn comments(held: *Held, gpa: std.mem.Allocator, source: []const u8, found: *Comments) !void {
        assert(source.len <= std.math.maxInt(u32));

        held.classified(source);

        const raw = held.raw.const_slice();
        const tokens = held.tokens.slice();

        assert(raw.len == tokens.len);

        found.bytes.clearRetainingCapacity();
        found.ends.clearRetainingCapacity();

        for (raw, tokens) |kind, token| {
            if (kind != .comment) continue;

            const text = std.mem.trimEnd(u8, token.text(source), ascii_whitespace);

            try commented(gpa, text, &found.bytes);
            try found.ends.append(gpa, @intCast(found.bytes.items.len));
        }

        assert(found.ends.items.len <= raw.len);
    }
};

const Comments = struct {
    bytes: std.ArrayList(u8),
    ends: std.ArrayList(u32),

    const empty: Comments = .{
        .bytes = .empty,
        .ends = .empty,
    };

    fn deinit(held: *Comments, gpa: std.mem.Allocator) void {
        assert(held.bytes.items.len <= held.bytes.capacity);
        assert(held.ends.items.len <= held.ends.capacity);

        held.ends.deinit(gpa);
        held.bytes.deinit(gpa);
        held.* = undefined;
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

    fn expect_stable(twice: *Twice, source: []const u8) ![]const u8 {
        assert(source.len <= std.math.maxInt(u32));

        try twice.held.format(source, &twice.first);

        const once = twice.first.const_slice();

        try twice.held.format(once, &twice.second);
        try std.testing.expectEqualStrings(once, twice.second.const_slice());

        assert(once.len == twice.second.count());

        return once;
    }
};

const RelationsWorker = struct {
    gpa: std.mem.Allocator,
    relations: Relations,
    twice: Twice,

    pub const Item = Fixture;
    pub const Shared = struct {};
    pub const Tally = struct {};
    pub const weight = Fixture.weight;

    pub fn init(worker: *RelationsWorker, gpa: std.mem.Allocator, shared: *const Shared) !void {
        assert(@TypeOf(shared.*) == Shared);

        try worker.twice.init(gpa);

        worker.gpa = gpa;
        worker.relations = .empty;

        assert(worker.twice.first.empty());
    }

    pub fn deinit(worker: *RelationsWorker, gpa: std.mem.Allocator) void {
        assert(worker.twice.first.capacity() == out_bytes_max);

        worker.relations.deinit(gpa);
        worker.twice.deinit(gpa);
        worker.* = undefined;
    }

    pub fn visit(worker: *RelationsWorker, fixture: *const Fixture, tally: *Tally) !void {
        assert(fixture.name.len > 0);
        assert(@TypeOf(tally.*) == Tally);

        const twice = &worker.twice;

        twice.held.format(fixture.source, &twice.first) catch |err| switch (err) {
            error.OutputExhausted, error.SourceInvalid, error.Truncated => return,
        };

        const once = twice.first.const_slice();

        try worker.relations.expect_kinds(worker.gpa, &twice.held, fixture, once);
        try worker.relations.expect_comments(worker.gpa, &twice.held, fixture, once);

        const second = twice.held.format(once, &twice.second);

        try require(is_complete(second), "{s}", .{fixture.name});
        try expect_text("is not idempotent", &.{
            .actual = twice.second.const_slice(),
            .expected = once,
            .name = fixture.name,
        });
    }
};

const Relations = struct {
    comments_after: Comments,
    comments_before: Comments,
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

        const kept_all = preserved(&.{
            .after = relations.kinds_after.items,
            .before = relations.kinds_before.items,
        });

        try require(kept_all, "{s} lost or gained a token", .{fixture.name});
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

        const before = relations.comments_before.bytes.items;
        const after = relations.comments_after.bytes.items;

        assert(before.len <= fixture.source.len);
        assert(after.len <= once.len);

        try expect_text("lost a comment", &.{
            .actual = after,
            .expected = before,
            .name = fixture.name,
        });
    }

    fn expect_comment_list(
        relations: *Relations,
        gpa: std.mem.Allocator,
        held: *Held,
        fixture: *const Fixture,
        once: []const u8,
    ) !void {
        assert(once.len <= std.math.maxInt(u32));

        try relations.expect_comments(gpa, held, fixture, once);

        const before = relations.comments_before.ends.items;
        const after = relations.comments_after.ends.items;

        assert(before.len <= fixture.source.len);
        assert(after.len <= once.len);

        try require(std.mem.eql(u32, before, after), "{s} lost a comment", .{fixture.name});
    }
};

const FilePath = struct {
    name: []const u8,
    root: []const u8,
};

const Fixture = corpus.File;

const FormatCase = struct {
    source: []const u8,
    wanted: []const u8,
};

const KindCursor = struct {
    after: []const Kind,
    before: []const Kind,
    held: u32,
    index: u32,
};

const KindPair = struct {
    after: []const Kind,
    before: []const Kind,
};

const Taken = struct {
    after: u32,
    before: u32,
};

const TextCheck = struct {
    actual: []const u8,
    expected: []const u8,
    name: []const u8,
};

const WordPair = struct {
    after: []const []const u8,
    before: []const []const u8,
};

const ascii_whitespace = " \t\n\x0c\r";
const dump_variable = "SCYLLA_FORMAT_DUMP";
const element_count_max: u32 = 1 << 18;
const diagnostic_count_max: u32 = 1 << 12;
const event_count_max: u32 = 1 << 20;

const every_category = [_][]const u8{
    "biome-line-breaking",
    "biome-value-syntax",
};

const file_count_max: u32 = 1 << 20;
const fixture_count_min: u32 = 4;
const fixture_root = "tests/fixtures/css";
const golden_root = "tests/fixtures/golden-biome-css";
const node_count_max: u32 = 1 << 18;
const out_bytes_max: u32 = 1 << 22;
const path_bytes_max: u32 = 4096;
const residue_name = "residue-format-css.json";
const source_bytes_max: u32 = 1 << 28;
const token_count_max: u32 = 1 << 18;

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

fn expect_scanned(held: *Held, source: []const u8) !void {
    assert(source.len > 0);
    assert(source.len <= std.math.maxInt(u32));

    held.classified(source);

    for (held.raw.const_slice(), held.tokens.slice()) |kind, token| {
        const found = switch (kind) {
            .comment => cursors.comment_stop(source, token.offset),
            .identifier => cursors.name_end(source, token.offset),
            .text => cursors.string_end(source, token.offset),
            else => continue,
        };

        try std.testing.expectEqual(token.end(), found);
    }
}

fn expect_related(source: []const u8) ![]const u8 {
    assert(source.len > 0);

    const gpa = std.testing.allocator;
    const fixture: Fixture = .{ .name = "related.css", .source = source };
    const twice = try gpa.create(Twice);
    defer gpa.destroy(twice);

    try twice.init(gpa);
    defer twice.deinit(gpa);

    var relations: Relations = .empty;
    defer relations.deinit(gpa);

    const once = try twice.expect_stable(source);

    try relations.expect_kinds(gpa, &twice.held, &fixture, once);
    try relations.expect_comments(gpa, &twice.held, &fixture, once);

    return gpa.dupe(u8, once);
}

fn commented(gpa: std.mem.Allocator, text: []const u8, found: *std.ArrayList(u8)) !void {
    assert(text.len <= std.math.maxInt(u32));

    const length = found.items.len;

    if (!starred(text)) {
        try found.appendSlice(gpa, text);

        return;
    }

    var lines = std.mem.splitScalar(u8, text, '\n');

    try found.appendSlice(gpa, lines.first());

    for (0..text.len) |_| {
        const line = lines.next() orelse break;

        try found.append(gpa, '\n');
        try found.appendSlice(gpa, std.mem.trim(u8, line, ascii_whitespace));
    }

    assert(found.items.len >= length);
    assert(found.items.len <= length + text.len);
}

fn starred(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    var lines = std.mem.splitScalar(u8, text, '\n');
    if (!std.mem.startsWith(u8, lines.first(), "/**")) return false;
    if (std.mem.findScalar(u8, text, '\n') == null) return false;

    for (0..text.len) |_| {
        const line = lines.next() orelse break;
        const trimmed = std.mem.trimStart(u8, line, ascii_whitespace);
        if (!std.mem.startsWith(u8, trimmed, "*")) return false;
    }

    assert(text.len > 3);

    return true;
}

fn preserved(pair: *const KindPair) bool {
    assert(pair.before.len <= std.math.maxInt(u32));
    assert(pair.after.len <= std.math.maxInt(u32));

    var held: u32 = 0;
    var index: u32 = 0;

    for (0..pair.after.len + pair.before.len) |_| {
        if (index >= pair.after.len) break;

        const cursor: KindCursor = .{
            .after = pair.after,
            .before = pair.before,
            .held = held,
            .index = index,
        };
        const taken = taken_of(&cursor) orelse return false;

        assert(taken.after + taken.before > 0);

        held += taken.before;
        index += taken.after;
    }

    assert(held <= pair.before.len);

    return held == pair.before.len;
}

fn taken_of(cursor: *const KindCursor) ?Taken {
    assert(cursor.index < cursor.after.len);
    assert(cursor.held <= cursor.before.len);

    if (cursor.held < cursor.before.len) {
        if (counted(cursor)) |taken| return .{ .after = taken, .before = 1 };
    }

    if (quoted_escape(cursor)) |taken| {
        return .{ .after = 1, .before = taken };
    }

    if (swapped(cursor)) return .{ .after = 2, .before = 2 };
    if (undotted(cursor)) return .{ .after = 1, .before = 2 };

    const kept_one = cursor.held < cursor.before.len and kept(cursor);
    if (kept_one) return .{ .after = 1, .before = 1 };
    if (is_empty_statement(cursor)) return .{ .after = 0, .before = 1 };
    if (cursor.after[cursor.index] != .semicolon) return null;
    return .{ .after = 1, .before = 0 };
}

fn undotted(cursor: *const KindCursor) bool {
    assert(cursor.held <= cursor.before.len);
    assert(cursor.index < cursor.after.len);

    const dotted = kind_is(cursor.before, cursor.held, .number) and
        kind_is(cursor.before, cursor.held + 1, .dot);

    return dotted and
        collapsed(cursor.after[cursor.index]) == .number and
        !kind_is(cursor.after, cursor.index + 1, .dot);
}

fn swapped(cursor: *const KindCursor) bool {
    assert(cursor.before.len <= std.math.maxInt(u32));
    assert(cursor.held < std.math.maxInt(u32));
    assert(cursor.after.len <= std.math.maxInt(u32));
    assert(cursor.index < std.math.maxInt(u32));

    const comma = kind_is(cursor.before, cursor.held, .comma) and
        kind_is(cursor.before, cursor.held + 1, .comment);

    return comma and
        kind_is(cursor.after, cursor.index, .comment) and
        kind_is(cursor.after, cursor.index + 1, .comma);
}

fn counted(cursor: *const KindCursor) ?u32 {
    assert(cursor.held < cursor.before.len);
    assert(cursor.index < cursor.after.len);

    const before = cursor.before;
    const after = cursor.after;
    const held = cursor.held;
    const index = cursor.index;
    const named_before = index > 0 and is_name(after[index - 1]);
    const signed = is_sign(after[index]) and kind_is(after, index + 1, .number) and named_before;
    const signs = signed and before[held] == .number;
    if (signs) return 2;

    const operated = kind_is_sign(after, index + 1) and kind_is(after, index + 2, .number);
    const before_split = kind_is_sign(before, held + 1) and kind_is(before, held + 2, .number);
    const stepped = is_name(after[index]) and operated and !before_split and
        !kind_is(before, held + 1, .number);
    const steps = stepped and before[held] == .identifier;
    if (steps) return 3;
    return null;
}

fn quoted_escape(cursor: *const KindCursor) ?u32 {
    assert(cursor.index < cursor.after.len);
    assert(cursor.held <= cursor.before.len);

    const before = cursor.before;
    const after = cursor.after;
    const held = cursor.held;
    const index = cursor.index;
    const operated = index > 0 and is_attribute_operator(after[index - 1]);
    const quoted = after[index] == .text and operated;
    if (!quoted) return null;

    var taken: u32 = 0;
    var escaped = false;

    for (before[held..]) |kind| {
        const follows = taken == 0 or before[held + taken - 1] == .escape;
        const named = kind == .identifier or kind == .number or kind == .unit;
        const stops = kind != .escape and !(follows and named);
        if (stops) break;

        if (kind == .escape) escaped = true;

        taken += 1;
    }

    assert(taken <= before.len - held);

    if (!escaped) return null;
    return taken;
}

fn kept(cursor: *const KindCursor) bool {
    assert(cursor.held < cursor.before.len);
    assert(cursor.index < cursor.after.len);

    const source = cursor.before[cursor.held];
    const printed = cursor.after[cursor.index];

    if (collapsed(source) == collapsed(printed)) return true;

    if (is_name(source)) {
        if (is_name(printed)) return true;
    }

    const operated = cursor.index > 0 and is_attribute_operator(cursor.after[cursor.index - 1]);
    return source == .identifier and printed == .text and operated;
}

fn collapsed(kind: Kind) Kind {
    assert(kind.is_token());

    if (kind == .float) return .number;
    return kind;
}

fn is_attribute_operator(kind: Kind) bool {
    if (!kind.is_token()) return false;

    return switch (kind) {
        .bar_equal, .caret_equal, .dollar_equal, .equal, .star_equal, .tilde_equal => true,
        else => false,
    };
}

fn exponent_reach_of(source: []const u8, offset: u32) u32 {
    assert(offset <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const text = source[offset..];
    const marked = text.len > 1 and std.ascii.toLower(text[0]) == 'e';
    if (!marked) return offset;

    const signed = text[1] == '+' or text[1] == '-';
    const digits = text[1 + @as(u32, @intFromBool(signed)) ..];
    const rest = std.mem.trimStart(u8, digits, "0123456789");
    if (rest.len == digits.len) return offset;

    const reach: u32 = @intCast(source.len - rest.len);

    assert(reach > offset + 1);
    assert(reach <= source.len);

    return reach;
}

fn is_empty_statement(cursor: *const KindCursor) bool {
    assert(cursor.held <= cursor.before.len);
    assert(cursor.index < cursor.after.len);

    if (!kind_is(cursor.before, cursor.held, .semicolon)) return false;

    var depth: u32 = 0;
    var follows = true;
    var at = cursor.held;

    while (at > 0) {
        at -= 1;

        const kind = cursor.before[at];
        if (kind == .comment) continue;

        if (follows) {
            const ends = kind == .brace_close or kind == .brace_open or kind == .semicolon;
            if (!ends) return false;
        }

        follows = false;

        switch (kind) {
            .brace_close, .brace_open => if (depth == 0) return true,
            .bracket_close, .paren_close => depth += 1,
            .bracket_open, .paren_open => {
                if (depth == 0) return false;

                depth -= 1;
            },
            else => {},
        }
    }

    return false;
}

fn is_name(kind: Kind) bool {
    if (!kind.is_token()) return false;

    return kind == .identifier or kind == .unit;
}

fn is_sign(kind: Kind) bool {
    if (!kind.is_token()) return false;

    return kind == .minus or kind == .plus;
}

fn kind_is(kinds: []const Kind, at: u32, wanted: Kind) bool {
    if (at >= kinds.len) return false;
    assert(wanted.is_token());

    return kinds[at] == wanted;
}

fn kind_is_sign(kinds: []const Kind, at: u32) bool {
    if (at >= kinds.len) return false;
    return is_sign(kinds[at]);
}

fn worded(pair: *const WordPair) bool {
    assert(pair.before.len <= std.math.maxInt(u32));
    assert(pair.after.len <= std.math.maxInt(u32));

    var held: usize = 0;

    for (pair.after, 0..) |word, index| {
        const attributed = index > 0 and is_attribute_word(pair.after[index - 1]);
        const quoted = std.mem.eql(u8, word, "<string>") and attributed;
        const matched = held < pair.before.len and
            (std.mem.eql(u8, pair.before[held], word) or quoted);

        if (matched) {
            held += 1;

            continue;
        }

        if (!std.mem.eql(u8, word, ";")) return false;
    }

    assert(held <= pair.before.len);

    return held == pair.before.len;
}

fn is_attribute_word(word: []const u8) bool {
    assert(word.len <= std.math.maxInt(u32));

    const operators = [_][]const u8{ "*=", "=", "^=", "|=", "~=", "$=" };

    for (operators) |operator| {
        if (std.mem.eql(u8, word, operator)) return true;
    }

    return false;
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

    return bytes[start..end];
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
        if (!std.mem.eql(u8, std.Io.Dir.path.extension(entry.name), ".css")) continue;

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

    return std.mem.eql(u8, std.Io.Dir.path.extension(basename), ".css");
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

test "formatting formatted output changes nothing" {
    const gpa = std.testing.allocator;
    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |fixture| {
        twice.held.format(fixture.source, &twice.first) catch |err| switch (err) {
            error.OutputExhausted, error.Truncated => return err,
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
            error.OutputExhausted, error.Truncated => return err,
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
            error.OutputExhausted, error.Truncated => return err,
            error.SourceInvalid => continue,
        };

        try relations.expect_comment_list(gpa, &held, fixture, out.const_slice());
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
            error.OutputExhausted, error.Truncated => return err,
            error.SourceInvalid => continue,
        };

        var path_buffer: [path_bytes_max]u8 = undefined;
        const path = try std.mem.print(&path_buffer, "{s}/{s}", .{ root, fixture.name });
        const file: std.Io.Dir.WriteFileOptions = .{ .sub_path = path, .data = out.const_slice() };

        assert(path.len > fixture.name.len);

        try std.Io.Dir.cwd().writeFile(std.testing.io, file);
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

        const outcome = held.format(fixture.source, &out);
        const refused = "{s} is refused and no residue row names it";

        try require(is_complete(outcome), refused, .{fixture.name});

        const golden = try read_under(gpa, &.{ .name = fixture.name, .root = golden_root });
        defer gpa.free(golden);

        const message = "diverges from biome and no residue row names it";
        const check: TextCheck = .{
            .actual = out.const_slice(),
            .expected = golden,
            .name = fixture.name,
        };

        try expect_text(message, &check);

        compared += 1;
    }

    try require(
        compared >= floor.fixture_format_css,
        "the CSS fixtures lost a formatting: {d} compared, floor {d}",
        .{ compared, floor.fixture_format_css },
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
        const source = try read_under(gpa, &.{ .name = name, .root = fixture_root });
        defer gpa.free(source);

        held.format(source, &out) catch |err| switch (err) {
            error.OutputExhausted, error.Truncated => return err,
            error.SourceInvalid => continue,
        };

        const golden = try read_under(gpa, &.{ .name = name, .root = golden_root });
        defer gpa.free(golden);

        const diverged = !std.mem.eql(u8, out.const_slice(), golden);

        try require(diverged, "{s} matches biome and needs no residue row", .{name});
    }
}

test "a file that does not parse is refused" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try std.testing.expectError(error.SourceInvalid, held.format("a {\n", &out));
    try std.testing.expect(out.empty());
}

test "a source that never closes a string or a comment is refused" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "\"",
        "' ",
        "/* ",
        "a { content: \"x; }\n",
        "a { content: 'x }\n",
    };

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    for (sources) |source| {
        try require(is_refused(held.format(source, &out)), "{s}", .{source});
    }
}

test "an escaped quote in a selector opens no string" {
    const gpa = std.testing.allocator;
    const source = ".tw\\:bg-\\[url\\(\\'x.png\\'\\)\\] { background: url(a.png); }\n";
    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    const once = try twice.expect_stable(source);

    try std.testing.expect(std.mem.find(u8, once, "background: url(a.png)") != null);
}

test "a trailing escape reads the same with or without a final newline" {
    const gpa = std.testing.allocator;
    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    try twice.held.format("@gin ol\\", &twice.first);
    try twice.held.format("@gin ol\\\n", &twice.second);
    try std.testing.expectEqualStrings(twice.first.const_slice(), twice.second.const_slice());
}

test "an escape stays inside the name it continues" {
    const cases = [_][2][]const u8{
        .{
            "#workbench\\.editor\\.settings2:focus { outline: none; }\n",
            "#workbench\\.editor\\.settings2:focus {\n    outline: none;\n}\n",
        },
        .{
            ".x img[src$=\\#gh-light-mode-only] { display: none; }\n",
            ".x img[src$=\"\\#gh-light-mode-only\"] {\n    display: none;\n}\n",
        },
        .{
            "@font-face { font-family: Font Awesome\\ 5 Brands; }\n",
            "@font-face {\n    font-family: Font Awesome\\ 5 Brands;\n}\n",
        },
        .{
            "a { font-family: \\5FAE\\8F6F\\96C5\\9ED1, Arial; }\n",
            "a {\n    font-family: \\5FAE\\8F6F\\96C5\\9ED1, Arial;\n}\n",
        },
        .{
            "[data-x=\\31 0] { color: red; }\n",
            "[data-x=\"\\31 0\"] {\n    color: red;\n}\n",
        },
        .{
            ".\\31 0 { color: red; }\n",
            ".\\31 0 {\n    color: red;\n}\n",
        },
        .{
            "\\31 0 { color: red; }\n",
            "\\31 0 {\n    color: red;\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "a byte order mark is a selector of no width the first selector joins" {
    const gpa = std.testing.allocator;

    const cases = [_][2][]const u8{
        .{
            "\xef\xbb\xbf  body{color:red}",
            "\xef\xbb\xbfbody {\n    color: red;\n}\n",
        },
        .{
            "\xef\xbb\xbf/* c */\na, b{color:red}",
            "\xef\xbb\xbf/* c */ a,\nb {\n    color: red;\n}\n",
        },
        .{
            "\xef\xbb\xbf/*--\nd\n--*/\nbody\n{color:red}\n",
            "\xef\xbb\xbf    /*--\nd\n--*/ body {\n    color: red;\n}\n",
        },
        .{
            "\xef\xbb\xbf/* c\n*/ a > b ~ c + d e{color:red}",
            "\xef\xbb\xbf    /* c\n*/ a\n    > b\n    ~ c\n    + d\n    e {\n    color: red;\n}\n",
        },
        .{
            "\xef\xbb\xbf/**\n * doc\n */\nbody{color:red}\n",
            "\xef\xbb\xbf    /**\n     * doc\n     */ body {\n    color: red;\n}\n",
        },
        .{
            "\xef\xbb\xbf/* c */\n\n/* d */\n\nbody{color:red}",
            "\xef\xbb\xbf    /* c */ /* d */\n\n    body {\n    color: red;\n}\n",
        },
        .{
            "\xef\xbb\xbf .aaaaaaaaaaaaaaaaaaaaa .bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb " ++
                ".cccccccccccccccccccccccccccccccc .ddddddddd{color:red}",
            "\xef\xbb\xbf    .aaaaaaaaaaaaaaaaaaaaa\n" ++
                "    .bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
                "    .cccccccccccccccccccccccccccccccc\n    .ddddddddd {\n    color: red;\n}\n",
        },
    };

    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    for (cases) |case| {
        const once = try twice.expect_stable(case[0]);

        try std.testing.expectEqualStrings(case[1], once);
    }
}

test "a descendant combinator before a pseudo class survives" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format("div :hover { color: red; }\n", &out);

    const spaced = std.mem.startsWith(u8, out.const_slice(), "div :hover");

    try require(spaced, "{s}", .{out.const_slice()});

    try held.format("div:hover { color: red; }\n", &out);

    const tight = std.mem.startsWith(u8, out.const_slice(), "div:hover");

    try require(tight, "{s}", .{out.const_slice()});
}

test "a declaration loses the space before its colon" {
    const gpa = std.testing.allocator;
    const source = "a { color : red; --held : blue; }\n";
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format(source, &out);

    const formatted = out.const_slice();

    try require(std.mem.find(u8, formatted, "color: red") != null, "{s}", .{formatted});
    try require(std.mem.find(u8, formatted, "--held: blue") != null, "{s}", .{formatted});
}

test "a dropped byte between two tokens writes no space before a comma" {
    const gpa = std.testing.allocator;
    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    const once = try twice.expect_stable("a{b:2e%\xef\xbb\xbf,c}");

    try std.testing.expectEqualStrings("a {\n    b: 2e%, c;\n}\n", once);
}

test "a dot run a selector wrote tight stays tight" {
    const gpa = std.testing.allocator;
    var twice: Twice = undefined;

    try twice.init(gpa);
    defer twice.deinit(gpa);

    const once = try twice.expect_stable("a{a:b...}");

    try std.testing.expectEqualStrings("a {\n    a: b...;\n}\n", once);
}

test "an at rule above a pseudo class selector is refused when invalid" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try std.testing.expectError(error.SourceInvalid, held.format("@charset\nh :(\"\")", &out));
}

test "a hash with no name inside a block is refused" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "{#}h:;",
        "{#} h:;\n",
        "{}{#}h:;",
    };

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    for (sources) |source| {
        try std.testing.expectError(error.SourceInvalid, held.format(source, &out));
    }
}

test "an item in a block with no property and no block of its own is refused" {
    const gpa = std.testing.allocator;
    const sources = [_][]const u8{
        "a:b...",
        "a:b;",
        "a{*zoom:1}",
        "a{+b:c;}",
        "a{:}",
        "a{::}",
        "a{b}",
        "{:}",
    };

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    for (sources) |source| {
        try std.testing.expectError(error.SourceInvalid, held.format(source, &out));
    }
}

test "a declaration holding a block of its own is refused" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "a {\n    --x: {\n        color: red;\n    };\n}\n",
        "a {\n    --x: { color: red; }\n}\n",
    };

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    for (sources) |source| {
        try std.testing.expectError(error.SourceInvalid, held.format(source, &out));
    }

    const data = "a {\n    background: url(data:image/png;base64,AAAA);\n}\n";

    try held.format(data, &out);
}

test "an unquoted url keeps every byte it was given" {
    const sources = [_][]const u8{
        "a {\n    background: url(data:image/png;base64,AAAA);\n}\n",
        "a {\n    background: url(a/*b*/c);\n}\n",
        "a {\n    background: url(http://a.com/*/x.png);\n}\n",
        "a {\n    background: url(a[b), url(img/[1.png);\n}\n",
        "a {\n    background: url(//a{b;c:d}#e);\n}\n",
        "@import url(a[b.css);\n",
        "@import url(https://fonts.googleapis.com/css?family=Roboto:100,300,400&display=swap);\n",
        "a {\n    background: url(https://example.com/some/quite,long,url.jpg);\n}\n",
    };

    for (sources) |source| {
        try expect_formatted(&.{ .source = source, .wanted = source });
    }

    const spaced = "a {\n    background: url( \"x\" );\n}\n";

    try expect_formatted(&.{ .source = spaced, .wanted = "a {\n    background: url(\"x\");\n}\n" });
}

test "an at sign before a number or dot is refused" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    for ([_][]const u8{ "@1..", "@..1" }) |source| {
        try std.testing.expectError(error.SourceInvalid, held.format(source, &out));
    }
}

test "an id selector still takes the name written against it" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format("#main { color: #fff; }\n", &out);

    const formatted = out.const_slice();

    try require(std.mem.find(u8, formatted, "#main") != null, "{s}", .{formatted});
    try require(std.mem.find(u8, formatted, "#fff") != null, "{s}", .{formatted});
}

test "a range reads back the lines it names" {
    const gpa = std.testing.allocator;
    const source = ".a{\ncolor:red;\n}\n";
    const lines: walk.LineRange = .{ .first = 1, .last = 2 };
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var whole: Buffer = try .init(gpa, out_bytes_max);
    defer whole.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    try held.format(source, &whole);

    const formatted = whole.const_slice();
    const span = try held.range(source, lines, &out);

    try std.testing.expectEqualStrings(formatted, out.const_slice());
    try std.testing.expectEqualStrings(lines_of(formatted, lines), span.text(out.const_slice()));
}

test "the three relations hold over the corpus" {
    const gpa = std.testing.allocator;
    const root = corpus.named(.root) orelse return error.SkipZigTest;
    var files = try corpus.collect(gpa, root, source_bytes_max, corpus_selected);
    defer files.deinit(gpa);

    var tally: RelationsWorker.Tally = .{};

    try stripe.run(RelationsWorker, gpa, &.{}, files.slice(), &tally);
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
            error.OutputExhausted, error.Truncated => return err,
            error.SourceInvalid => continue,
        };

        _ = arena.reset(.retain_capacity);

        const before = try held.words(arena.allocator(), fixture.source);
        const after = try held.words(arena.allocator(), out.const_slice());
        const message = "{s} split, joined, lost, or gained a word";

        try require(worded(&.{ .after = after, .before = before }), message, .{fixture.name});
    }
}

test "a slash in a value parts from what it stands between" {
    const source = "a {\n    font: normal 16px/1 codicon;\n    grid-area: 1/2/3/4;\n" ++
        "    background: url(a/b.png);\n}\n";

    const wanted = "a {\n    font: normal 16px / 1 codicon;\n    grid-area: 1 / 2 / 3 / 4;\n" ++
        "    background: url(a/b.png);\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a star led comment is written under the column it opens on" {
    const source = "a {\n\t/**\n\t * held\n\t */\n\tcolor: red;\n\t/*\n\t * held\n\t */\n" ++
        "\tmargin: 0;\n}\n";

    const wanted = "a {\n    /**\n     * held\n     */\n    color: red;\n" ++
        "    /*\n\t * held\n\t */\n    margin: 0;\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a child count takes the one form the reference writes" {
    const source = "a:nth-last-child(n+3),\nb:nth-child(2N-1),\nc:nth-of-type(odd) {\n" ++
        "    color: red;\n}\n";

    const wanted = "a:nth-last-child(n + 3),\nb:nth-child(2n - 1),\nc:nth-of-type(odd) {\n" ++
        "    color: red;\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a custom property fills its value where a named one parts it" {
    const source = "a {\n    --held-shadow-value: inset 0 1px 0 rgba(255, 255, 255, 0.15), " ++
        "0 1px 1px rgba(0, 0, 0, 0.075);\n    box-shadow: inset 0 1px 0 rgba(255, 255, 255, " ++
        "0.15), 0 1px 1px rgba(0, 0, 0, 0.075);\n}\n";

    const wanted = "a {\n    --held-shadow-value:\n        inset 0 1px 0 rgba(255, 255, 255, " ++
        "0.15), 0 1px 1px rgba(0, 0, 0, 0.075);\n    box-shadow:\n        inset 0 1px 0 " ++
        "rgba(255, 255, 255, 0.15),\n        0 1px 1px rgba(0, 0, 0, 0.075);\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a commented rule of two compounds parts them at its own level" {
    const source = "/* held */\n.aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
        ".bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb {\n    color: red;\n}\n";

    const wanted = "/* held */\n.aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
        ".bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb {\n    color: red;\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment past a declaration counts toward the width its value parts at" {
    const source = "a {\n    zoom: var(--zoom-factor); /* helps to position the menu " ++
        "properly when counter zooming */\n}\n";

    const wanted = "a {\n    zoom: var(\n        --zoom-factor\n    ); /* helps to position " ++
        "the menu properly when counter zooming */\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a star in a value parts and a known at rule is lowercased" {
    const source = "@IMporT url(\"held.css\");\na {\n" ++
        "    padding-right: calc(var(--held-font-size)*0.5);\n}\n";

    const wanted = "@import url(\"held.css\");\na {\n" ++
        "    padding-right: calc(var(--held-font-size) * 0.5);\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a value of several components indents the call it holds one level in" {
    const source = ".a {\n    border-image: linear-gradient(90deg, " ++
        "var(--aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa), var(--bbbbbbbbbbbbbbbbbb)) 1;\n}\n";

    const wanted = ".a {\n    border-image: linear-gradient(\n            90deg,\n" ++
        "            var(--aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa),\n" ++
        "            var(--bbbbbbbbbbbbbbbbbb)\n        )\n        1;\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a layer parts at its own call and the layer past it opens a line" {
    const source = ".a {\n    background:\n        radial-gradient(ellipse 128% 102% at 100% " ++
        "100%, color-mix(in srgb, var(--vscode-agentsGradient-tintColor) 9%, transparent) " ++
        "0%, transparent 60%),\n        var(--vscode-agents-background);\n}\n";

    const wanted = ".a {\n    background:\n        radial-gradient(\n" ++
        "            ellipse 128% 102% at 100% 100%,\n" ++
        "            color-mix(in srgb, var(--vscode-agentsGradient-tintColor) 9%, " ++
        "transparent)\n                0%,\n            transparent 60%\n        ),\n" ++
        "        var(--vscode-agents-background);\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "an argument is measured without the comma it ends on" {
    const source = ".a {\n    border-image: linear-gradient(90deg, " ++
        "var(--vscode-editorGutter-addedBackground) var(--inline-chat-frame-progress), " ++
        "var(--vscode-button-background)) 1;\n}\n";

    const wanted = ".a {\n    border-image: linear-gradient(\n            90deg,\n" ++
        "            var(--vscode-editorGutter-addedBackground) " ++
        "var(--inline-chat-frame-progress),\n            var(--vscode-button-background)\n" ++
        "        )\n        1;\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a compound parts at the pseudo that runs past the next break" {
    const source = ".input-group > :not(:first-child):not(.dropdown-menu):not(.valid-tooltip)" ++
        ":not(.valid-feedback):not(.invalid-tooltip):not(.invalid-feedback) {\n" ++
        "    margin-left: 0;\n}\n";

    const wanted = ".input-group\n    > :not(:first-child):not(.dropdown-menu):not(" ++
        ".valid-tooltip):not(\n        .valid-feedback\n    ):not(.invalid-tooltip)" ++
        ":not(.invalid-feedback) {\n    margin-left: 0;\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a rules own brace takes a blank whatever the source wrote" {
    const source = "@keyframes held {\n    0%{\n        opacity: 0;\n    }\n}\n";
    const wanted = "@keyframes held {\n    0% {\n        opacity: 0;\n    }\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a calc parts a parenthesised operand and the operator rides the line it closes" {
    const source = ".d {\n    width: calc(var(--aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) - 1px);\n}\n.e {\n    width: calc((var(" ++
        "--aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) - var(--bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
        ")) / 2);\n}\n";

    const wanted = ".d {\n    width: calc(\n        var(\n            --aaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n        ) -\n" ++
        "        1px\n    );\n}\n.e {\n    width: calc(\n        (\n            var(" ++
        "--aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) -\n            var(--bbbbbbbbbbbbbbbbbbbbb" ++
        "bbbbbbbbbbbbb)\n        ) /\n        2\n    );\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a compound parts every pseudo argument the line does not hold" {
    const source = ".chat-rich-link:is([data-chat-rich-link-kind=\"session\"], " ++
        "[data-chat-rich-link-kind=\"chat\"]):is([data-chat-rich-link-status=\"pending\"], " ++
        "[data-chat-rich-link-status=\"warning\"], [data-chat-rich-link-status=\"error\"]) " ++
        ".chat-rich-link-primary-status {\n    display: inline-flex;\n}\n.a {\n    .b {\n" ++
        "        > .monaco-scrollable-element:has(.chat-used-context-list." ++
        "chat-thinking-collapsible:not(.chat-thinking-streaming)) {\n" ++
        "            overflow: hidden;\n        }\n    }\n}\n";

    const wanted = ".chat-rich-link:is(\n        [data-chat-rich-link-kind=\"session\"],\n" ++
        "        [data-chat-rich-link-kind=\"chat\"]\n    ):is(\n" ++
        "        [data-chat-rich-link-status=\"pending\"],\n" ++
        "        [data-chat-rich-link-status=\"warning\"],\n" ++
        "        [data-chat-rich-link-status=\"error\"]\n    )\n" ++
        "    .chat-rich-link-primary-status {\n    display: inline-flex;\n}\n.a {\n    .b {\n" ++
        "        > .monaco-scrollable-element:has(\n" ++
        "                .chat-used-context-list.chat-thinking-collapsible:not(\n" ++
        "                        .chat-thinking-streaming\n                    )\n" ++
        "            ) {\n            overflow: hidden;\n        }\n    }\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a brace past a trailing comment keeps the line the comment ends" {
    const source = "#monaco-workbench-editor-drop-overlay " ++
        ".editor-group-overlay-drop-into-prompt i /* Style keybinding */ {\n" ++
        "    padding: 0 8px;\n}\n";

    const wanted = "#monaco-workbench-editor-drop-overlay\n" ++
        "    .editor-group-overlay-drop-into-prompt\n    i /* Style keybinding */ {\n" ++
        "    padding: 0 8px;\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a commented rule joins its first two compounds only under a named head" {
    const source = "/* The stroke lives on the fill. */\n:is(.hc-black, .hc-light)" ++
        ".modern-ui-tabs.monaco-workbench .part.editor > .content .editor-group-container > " ++
        ".title {\n    outline: none;\n}\n/* The stroke lives on the fill. */\n" ++
        ".aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa .bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb " ++
        ".ccccccccccccccccccccccc {\n    outline: none;\n}\n";

    const wanted = "/* The stroke lives on the fill. */\n:is(.hc-black, .hc-light)" ++
        ".modern-ui-tabs.monaco-workbench\n    .part.editor\n    > .content\n" ++
        "    .editor-group-container\n    > .title {\n    outline: none;\n}\n" ++
        "/* The stroke lives on the fill. */\n" ++
        ".aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa .bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "    .ccccccccccccccccccccccc {\n    outline: none;\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a value holding a slash opens the line under the property it names" {
    const source = ".a {\n    background: url(\"../../../../browser/media/code-icon.svg\") " ++
        "center / contain no-repeat;\n}\n.b {\n    .c {\n        font: normal normal normal " ++
        "calc(var(--vscode-testing-coverage-lineHeight) / 2) / 1 codicon;\n    }\n}\n";

    const wanted = ".a {\n    background:\n" ++
        "        url(\"../../../../browser/media/code-icon.svg\") " ++
        "center / contain no-repeat;\n}\n.b {\n    .c {\n        font:\n            normal " ++
        "normal normal calc(var(--vscode-testing-coverage-lineHeight) / 2) / 1\n" ++
        "            codicon;\n    }\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a paired compounds pseudo argument steps one level from the rule" {
    const source = "/* remark */\n.aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:not(" ++
        ".bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb) .ccc {\n    a: 1;\n}\n" ++
        ".aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:not(" ++
        ".bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb) .ccc {\n    a: 1;\n}\n";

    const wanted = "/* remark */\n" ++
        ".aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:not(\n" ++
        "    .bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n)\n.ccc {\n    a: 1;\n}\n" ++
        ".aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:not(\n" ++
        "        .bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    )\n    .ccc {\n    a: 1;\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a blank line inside a selector list is dropped" {
    try expect_formatted(&.{
        .source = ".a,\n\n.b {\n    color: red;\n}\n",
        .wanted = ".a,\n.b {\n    color: red;\n}\n",
    });
}

test "a selector past a comment inside a list opens one level in" {
    const source = ".head,\n/* one */\n.a .b .c,\n/* two */\n.d,\n/* three */\n.e .f {\n" ++
        "    color: red;\n}\n";

    const wanted = ".head,\n/* one */\n    .a .b\n    .c,\n/* two */\n    .d,\n/* three */\n" ++
        ".e .f {\n    color: red;\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment standing inside a value writes no break and counts toward the width" {
    const source = "body {\n    background: #d3d6d8 /*url(\"does.not.exist.png\")*/ " ++
        "url(/static/cached/img/relative.png);\n}\nbody {\n    background: #d3d6d8 /*u*/ " ++
        "url(/static/img/rel.png);\n}\n";

    const wanted = "body {\n    background: #d3d6d8 /*url(\"does.not.exist.png\")*/\n" ++
        "        url(/static/cached/img/relative.png);\n}\nbody {\n    background: #d3d6d8 " ++
        "/*u*/ url(/static/img/rel.png);\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a selectors own separator stands past the comment that trails it" {
    const source = ".monaco-list:focus .selected .monaco-icon-label, /* list */\n" ++
        ".monaco-list:focus .selected .monaco-icon-label::after {\n    color: inherit;\n}\n";

    const wanted = ".monaco-list:focus .selected .monaco-icon-label /* list */,\n" ++
        ".monaco-list:focus .selected .monaco-icon-label::after {\n    color: inherit;\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a layers own call stands at the level the layer opens on" {
    const source = ".a {\n    cursor: image-set(url(\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\") 1x, url(\"bbbbbbbbbbbb\") 2x) 5 8, text;\n" ++
        "}\n";

    const wanted = ".a {\n    cursor:\n        image-set(\n            url(\"aaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\")\n                1x," ++
        "\n            url(\"bbbbbbbbbbbb\") 2x\n        )\n        5 8,\n        text;\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a grid shorthand keeps the lines the source gave its value" {
    const source = ".b {\n    grid-template-areas:\n    \"x y\"\n    \"z w\";\n    grid-area:\n" ++
        "        one\n        two;\n}\n";

    const wanted = ".b {\n    grid-template-areas:\n        \"x y\"\n        \"z w\";\n" ++
        "    grid-area: one two;\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a custom property past the fill cap keeps the lines the source gave it" {
    const source = ":root {\n    --wide:\n        aaaaaaaaaa,\n        bbbbbbbbbb,\n" ++
        "        cccccccccc,\n        dddddddddd,\n        eeeeeeeeee,\n        ffffffffff,\n" ++
        "        gggggggggg,\n        hhhhhhhhhh,\n        iiiiiiiiii,\n        jjjjjjjjjj,\n" ++
        "        kkkkkkkkkk,\n        llllllllll,\n        mmmmmmmmmm;\n    --slim:\n" ++
        "        aa,\n        bb,\n        cc;\n}\n";

    const wanted = ":root {\n    --wide:\n        aaaaaaaaaa,\n        bbbbbbbbbb,\n" ++
        "        cccccccccc,\n        dddddddddd,\n        eeeeeeeeee,\n        ffffffffff,\n" ++
        "        gggggggggg,\n        hhhhhhhhhh,\n        iiiiiiiiii,\n        jjjjjjjjjj,\n" ++
        "        kkkkkkkkkk,\n        llllllllll,\n        mmmmmmmmmm;\n" ++
        "    --slim: aa, bb, cc;\n}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a long custom property opens its value and breaks only the call that overflows" {
    const source = ":host {\n" ++
        "  --x: inset 4px 4px 0px 0px var(--shadow-light),\n" ++
        "    inset -4px -4px 0px 0px var(--shadow-darker), 4px 0px 0px 0px " ++
        "var(--border-color),\n" ++
        "    0px 4px 0px 0px var(--border-color), -4px 0px 0px 0px " ++
        "var(--border-color);\n" ++
        "}\n";

    const wanted = ":host {\n" ++
        "    --x:\n" ++
        "        inset 4px 4px 0px 0px var(--shadow-light),\n" ++
        "        inset -4px -4px 0px 0px var(--shadow-darker), 4px 0px 0px 0px var(\n" ++
        "            --border-color\n" ++
        "        ),\n" ++
        "        0px 4px 0px 0px var(--border-color), -4px 0px 0px 0px " ++
        "var(--border-color);\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a grid template opens its value only when a later track starts a line" {
    const source = ".a {\n" ++
        "  grid-template-columns: [full-start] minmax(1em, 1fr)\n" ++
        "    [main-start] minmax(0, 40em) [main-end] minmax(1em, 1fr) [full-end] " ++
        "minmax(1em, 1fr) [last];\n" ++
        "  grid-template-rows:\n" ++
        "    repeat(2, 1fr);\n" ++
        "}\n";

    const wanted = ".a {\n" ++
        "    grid-template-columns:\n" ++
        "        [full-start] minmax(1em, 1fr)\n" ++
        "        [main-start] minmax(0, 40em) [main-end] minmax(1em, 1fr) [full-end] " ++
        "minmax(\n" ++
        "            1em,\n" ++
        "            1fr\n" ++
        "        ) [last];\n" ++
        "    grid-template-rows: repeat(2, 1fr);\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a kept value line closing its block takes the semicolon" {
    const source = ":host {\n" ++
        "  --shadow:\n" ++
        "    inset 4px 4px 0px 0px var(--shadow-light),\n" ++
        "    inset -4px -4px 0px 0px aaaaaaaaaaaaaaa, 4px 0px 0px 0px " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "    0px 4px 0px 0px var(--border-color), -4px 0px 0px 0px " ++
        "var(--border-color)\n" ++
        "}\n";

    const wanted = ":host {\n" ++
        "    --shadow:\n" ++
        "        inset 4px 4px 0px 0px var(--shadow-light),\n" ++
        "        inset -4px -4px 0px 0px aaaaaaaaaaaaaaa, 4px 0px 0px 0px " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "        0px 4px 0px 0px var(--border-color), -4px 0px 0px 0px " ++
        "var(--border-color);\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a kept value line breaks an overflowing call one argument per line" {
    const source = ":host {\n" ++
        "  --shadow:\n" ++
        "    inset 4px 4px 0px 0px var(--shadow-light), /* one */\n" ++
        "    inset -4px -4px 0px 0px var(--shadow-dark), 4px 0px 0px color-mix(in " ++
        "srgb, #fff 20%, red),\n" ++
        "    0px 4px 0px 0px var(--border-color), -4px 0px 0px 0px " ++
        "var(--border-color);\n" ++
        "}\n";

    const wanted = ":host {\n" ++
        "    --shadow:\n" ++
        "        inset 4px 4px 0px 0px var(--shadow-light), /* one */\n" ++
        "        inset -4px -4px 0px 0px var(--shadow-dark), 4px 0px 0px color-mix(\n" ++
        "            in srgb,\n" ++
        "            #fff 20%,\n" ++
        "            red\n" ++
        "        ),\n" ++
        "        0px 4px 0px 0px var(--border-color), -4px 0px 0px 0px " ++
        "var(--border-color);\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a value under the size threshold fills where a long list keeps its lines" {
    const source = ".a {\n" ++
        "  --x: a b c d e f g h i j k l m n o p q r s t u v w x y z aa bb cc dd ee " ++
        "ff gg hh ii jj kk, ll;\n" ++
        "  --z: 1px 2px 3px red, 1px 2px 3px blue, 4px 5px 6px green, 7px 8px 9px " ++
        "yellow, 1px 1px 1px black;\n" ++
        "  font-family: aaaaaaa, bbbbbbbb, cccccccc, dddddddd, eeeeeee, ffffffff,\n" ++
        "     gggggggg, hhhhhhhh, iiiiiiii, jjjjjjjj, kkkkkkk, llllllll, mmmmmmm;\n" ++
        "}\n";

    const wanted = ".a {\n" ++
        "    --x:\n" ++
        "        a b c d e f g h i j k l m n o p q r s t u v w x y z aa bb cc dd ee " ++
        "ff gg hh ii\n" ++
        "        jj kk,\n" ++
        "        ll;\n" ++
        "    --z:\n" ++
        "        1px 2px 3px red, 1px 2px 3px blue, 4px 5px 6px green, 7px 8px 9px " ++
        "yellow,\n" ++
        "        1px 1px 1px black;\n" ++
        "    font-family:\n" ++
        "        aaaaaaa, bbbbbbbb, cccccccc, dddddddd, eeeeeee, ffffffff,\n" ++
        "        gggggggg, hhhhhhhh, iiiiiiii, jjjjjjjj, kkkkkkk, llllllll, " ++
        "mmmmmmm;\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a kept value line normalises its numbers and colours" {
    const source = ":host {\n" ++
        "  --shadow:\n" ++
        "    inset .5px 4px 0px 0px #FFFFFF,\n" ++
        "    inset -4px -4.50px 0px 0px var(--shadow-dark), 4px 0px 0px 0px " ++
        "var(--border-color),\n" ++
        "    0px 4px 0px 0px var(--border-color), -4px 0px 0px 0px " ++
        "var(--border-color);\n" ++
        "}\n";

    const wanted = ":host {\n" ++
        "    --shadow:\n" ++
        "        inset 0.5px 4px 0px 0px #ffffff,\n" ++
        "        inset -4px -4.5px 0px 0px var(--shadow-dark), 4px 0px 0px 0px var(\n" ++
        "            --border-color\n" ++
        "        ),\n" ++
        "        0px 4px 0px 0px var(--border-color), -4px 0px 0px 0px " ++
        "var(--border-color);\n" ++
        "}\n";

    try expect_formatted(&.{ .source = source, .wanted = wanted });
}

test "a comment past a comma in an at rule prelude stays past it" {
    const cases = [_][2][]const u8{
        .{
            "@media /* c69 */ screen /* c70 */ , /* c71 */ print /* c72 */ {}\n",
            "@media /* c69 */ screen /* c70 */, /* c71 */ print /* c72 */ {\n}\n",
        },
        .{ "@import url(x) a, /* c */ b;\n", "@import url(x) a, /* c */ b;\n" },
        .{ "/* lead */ @media a, /* c */ b {}\n", "/* lead */ @media a, /* c */ b {\n}\n" },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "a comment that closes a call stands against the paren" {
    const cases = [_][2][]const u8{
        .{ "a { width: calc(1px /* c */); }\n", "a {\n    width: calc(1px /* c */);\n}\n" },
        .{ "@media (min-width: 1px /* c */) {}\n", "@media (min-width: 1px /* c */) {\n}\n" },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "only a name is quoted as an attribute value" {
    const gpa = std.testing.allocator;

    try expect_formatted(&.{ .source = "a[id=--x] {}\n", .wanted = "a[id=\"--x\"] {\n}\n" });
    try expect_formatted(&.{ .source = "a[id=b\\ c] {}\n", .wanted = "a[id=\"b\\ c\"] {\n}\n" });

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    const sources = [_][]const u8{ "a[id=func(\"foo\")] {\n}\n", "a[data-x=1] {\n}\n" };

    for (sources) |source| {
        try std.testing.expectError(error.SourceInvalid, held.format(source, &out));
    }
}

test "a substring match in an at rule prelude keeps its operator whole" {
    const gpa = std.testing.allocator;
    const source = "@custom-selector :--icon i[class^='icon-'], i[ class *= ' icon-' ];\n";
    const once = try expect_related(source);
    defer gpa.free(once);

    try require(std.mem.find(u8, once, "* =") == null, "{s}", .{once});
    try require(std.mem.find(u8, once, "*=") != null, "{s}", .{once});
}

test "a value line that opens onto a comment reads as one line" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "@font-face {\n    src: /* comment 16 */ local(/* comment 17 */ \"Prettier\" " ++
            "/* comment 18 */), /* comment 19 */\n        /* comment 20 */ " ++
            "url(\"http://prettier.com/font.woff\") /* comment 21 */ ; /* comment 22 */\n}\n",
        ".foo {/* comment 23 */color/* comment 24 */:/* comment 25 */blue" ++
            "/* comment 26 */;/* comment 27 */transform/* comment 28 */:/* comment 29 */" ++
            "translate(/* comment 30 */10px/* comment 31 */)/* comment 32 */;/* comment 33 */}\n",
        "/* comment 11 */ @import /* comment 12 */\n    /* comment 13 */ url(\"bluish.css\") " ++
            "/* comment 14 */\n    /* comment 15 */ projection /* comment 16 */,\n" ++
            "    /* comment 17 */ tv /* comment 18 */; /* comment 19 */\n",
    };

    for (sources) |source| {
        gpa.free(try expect_related(source));
    }
}

test "a comment alone on a line inside a declaration leaves the declaration joined" {
    const gpa = std.testing.allocator;

    const source = ".foo {\n    /* comment 46 */ color  /* comment 47 */\n    /* comment 48 */\n" ++
        "    /* comment 49 */ :  /* comment 50 */\n    /* comment 51 */\n" ++
        "    /* comment 52 */ blue  /* comment 53 */\n    /* comment 54 */\n" ++
        "    /* comment 55 */ ;  /* comment 56 */\n}\n";

    gpa.free(try expect_related(source));
}

test "a value past a comment is read as a value" {
    const cases = [_][2][]const u8{
        .{ "a { margin: 1px /* c */ .5em; }\n", "a {\n    margin: 1px /* c */ 0.5em;\n}\n" },
        .{ "@media /* c */ (min-width: .5em) {}\n", "@media /* c */ (min-width: 0.5em) {\n}\n" },
        .{
            "/* c */ @MEDIA (min-width: 10PX) and (max-width: 2E3px) {}\n",
            "/* c */ @media (min-width: 10px) and (max-width: 2e3px) {\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "a long selector list and a long colon value format in linear time" {
    const gpa = std.testing.allocator;
    const count: u32 = 20_000;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out = try Buffer.init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var selectors: std.ArrayList(u8) = .empty;
    defer selectors.deinit(gpa);

    try selectors.appendSlice(gpa, "a");

    for (1..count) |_| try selectors.appendSlice(gpa, ",a");

    try selectors.appendSlice(gpa, "{b:c}\n");

    try held.format(selectors.items, &out);

    try std.testing.expect(std.mem.startsWith(u8, out.const_slice(), "a,\na,\n"));
    try std.testing.expect(std.mem.endsWith(u8, out.const_slice(), "a {\n    b: c;\n}\n"));

    var pairs: std.ArrayList(u8) = .empty;
    defer pairs.deinit(gpa);

    try pairs.appendSlice(gpa, "a{b:c");

    for (1..count) |_| try pairs.appendSlice(gpa, " b:c");

    try pairs.appendSlice(gpa, "}\n");

    try held.format(pairs.items, &out);

    try std.testing.expect(std.mem.startsWith(u8, out.const_slice(), "a {\n    b: c b:c"));
    try std.testing.expect(std.mem.endsWith(u8, out.const_slice(), "b:c;\n}\n"));
}

test "nested selector functions and media queries keep exact comma and colon rules" {
    const cases = [_][2][]const u8{
        .{
            "a:not(x,y),b:is(p,q){color:red}\n",
            "a:not(x, y),\nb:is(p, q) {\n    color: red;\n}\n",
        },
        .{
            "@media (min-width:1px),(max-width:2px){a{color:red}}\n",
            "@media (min-width: 1px), (max-width: 2px) {\n    a {\n        color: red;\n    }\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "an important flag is spaced and lowercased" {
    const cases = [_][2][]const u8{
        .{
            "a{display:none!important}\n",
            "a {\n    display: none !important;\n}\n",
        },
        .{
            "a{color:red !IMPORTANT}\n",
            "a {\n    color: red !important;\n}\n",
        },
        .{
            "a{margin:0!Important;padding:10px!IMPORTANT;content:\"x\"!important}\n",
            "a {\n    margin: 0 !important;\n    padding: 10px !important;\n" ++
                "    content: \"x\" !important;\n}\n",
        },
        .{
            "a{color:red ! IMPORTANT;width:calc(1px)!IMPORTANT}\n",
            "a {\n    color: red !important;\n    width: calc(1px) !important;\n}\n",
        },
        .{
            "a{background:url(foo!BAR.png)!IMPORTANT}\n",
            "a {\n    background: url(foo!BAR.png) !important;\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "html comment delimiters stay glued without disturbing combinators" {
    const gpa = std.testing.allocator;

    const cases = [_][2][]const u8{
        .{
            "\t<!-- /* comment */ -->\n\n\th1.svelte-xyz {\n\t\tcolor: red;\n\t}\n",
            "<!-- /* comment */ -->\n\nh1.svelte-xyz {\n    color: red;\n}\n",
        },
        .{
            "<!--\na { color: red; }\n-->\n",
            "<!--\na {\n    color: red;\n}\n-->\n",
        },
        .{
            "<!---->\na { color: red; }\n",
            "<!---->\na {\n    color: red;\n}\n",
        },
        .{
            ".a-->.b { color: red; }\n",
            ".a-- > .b {\n    color: red;\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
        gpa.free(try expect_related(case[0]));
    }
}

test "a comma before a pseudo colon inside a functional selector takes a space" {
    const cases = [_][2][]const u8{
        .{
            "a:is(:hover,:focus) { color: red; }\n",
            "a:is(:hover, :focus) {\n    color: red;\n}\n",
        },
        .{
            "a:is(.b,::before) { color: red; }\n",
            "a:is(.b, ::before) {\n    color: red;\n}\n",
        },
        .{
            "a:not(:first-child,:last-child) { color: red; }\n",
            "a:not(:first-child, :last-child) {\n    color: red;\n}\n",
        },
        .{
            "a { --x:; --y:,; }\n",
            "a {\n    --x: ;\n    --y: ,;\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "combinators inside functional selectors take spaces" {
    const cases = [_][2][]const u8{
        .{
            "a:not(.b>.c) { color: red; }\n",
            "a:not(.b > .c) {\n    color: red;\n}\n",
        },
        .{
            "a:has(.b~.c) { color: red; }\n",
            "a:has(.b ~ .c) {\n    color: red;\n}\n",
        },
        .{
            "a:has(.b+.c) { color: red; }\n",
            "a:has(.b + .c) {\n    color: red;\n}\n",
        },
        .{
            "a:has(>b,+c,~d) { color: red; }\n",
            "a:has(> b, + c, ~ d) {\n    color: red;\n}\n",
        },
        .{
            "a:has(  >  .b  ,  +  .c  ,  ~  .d  ) { color: red; }\n",
            "a:has(> .b, + .c, ~ .d) {\n    color: red;\n}\n",
        },
        .{
            "a:is(.a>.b+.c~.d) { color: red; }\n",
            "a:is(.a > .b + .c ~ .d) {\n    color: red;\n}\n",
        },
        .{
            "a:where(.a>.b, .c+.d) { color: red; }\n",
            "a:where(.a > .b, .c + .d) {\n    color: red;\n}\n",
        },
        .{
            "a:has(:is(.b>.c)>.d) { color: red; }\n",
            "a:has(:is(.b > .c) > .d) {\n    color: red;\n}\n",
        },
        .{
            "a:not([a~=b]>.c) { color: red; }\n",
            "a:not([a~=\"b\"] > .c) {\n    color: red;\n}\n",
        },
        .{
            "a:nth-child(2n+1 of .b>.c) { color: red; }\n",
            "a:nth-child(2n + 1 of .b > .c) {\n    color: red;\n}\n",
        },
        .{
            "a:nth-child(+n), a:nth-child(+3) { width: calc(100% + 2px); " ++
                "transform: translate(+10px); }\n",
            "a:nth-child(+n),\na:nth-child(+3) {\n    width: calc(100% + 2px);\n" ++
                "    transform: translate(+10px);\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "range operators inside media and container queries take spaces" {
    const cases = [_][2][]const u8{
        .{
            "@media (width>=600px) { a { color: red; } }\n",
            "@media (width >= 600px) {\n    a {\n        color: red;\n    }\n}\n",
        },
        .{
            "@media (400px<=width<=700px) { a { color: red; } }\n",
            "@media (400px <= width <= 700px) {\n    a {\n        color: red;\n    }\n}\n",
        },
        .{
            "@media (height<400px) { a { color: red; } }\n",
            "@media (height < 400px) {\n    a {\n        color: red;\n    }\n}\n",
        },
        .{
            "@container (width>400px) { a { color: red; } }\n",
            "@container (width > 400px) {\n    a {\n        color: red;\n    }\n}\n",
        },
        .{
            "@media (width=600px) { a { color: red; } }\n",
            "@media (width = 600px) {\n    a {\n        color: red;\n    }\n}\n",
        },
        .{
            "@container sidebar (400px<=width<800px) { a { color: red; } }\n",
            "@container sidebar (400px <= width < 800px) {\n    a {\n        color: red;\n" ++
                "    }\n}\n",
        },
        .{
            "@media ((width>=600px) and (height<=800px)) { a { color: red; } }\n",
            "@media ((width >= 600px) and (height <= 800px)) {\n    a {\n" ++
                "        color: red;\n    }\n}\n",
        },
        .{
            "@import url(\"a.css\") (width>=600px);\n",
            "@import url(\"a.css\") (width >= 600px);\n",
        },
        .{
            "/* c */ @media (width>=600px) { a { color: red; } }\n",
            "/* c */ @media (width >= 600px) {\n    a {\n        color: red;\n    }\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "spaces around attribute selector operators are removed" {
    const cases = [_][2][]const u8{
        .{
            "a[ href = \"x\" ] { color: red; }\n",
            "a[href=\"x\"] {\n    color: red;\n}\n",
        },
        .{
            "a[href =\"x\"] { color: red; }\n",
            "a[href=\"x\"] {\n    color: red;\n}\n",
        },
        .{
            "a[href= x] { color: red; }\n",
            "a[href=\"x\"] {\n    color: red;\n}\n",
        },
        .{
            "a[href ~= \"y\"] { color: red; }\n",
            "a[href~=\"y\"] {\n    color: red;\n}\n",
        },
        .{
            "a[href ^= \"z\" i] { color: red; }\n",
            "a[href^=\"z\" i] {\n    color: red;\n}\n",
        },
        .{
            "a[href |= \"a\" S] { color: red; }\n",
            "a[href|=\"a\" s] {\n    color: red;\n}\n",
        },
        .{
            "a[href $= \"b\"] { color: red; }\n",
            "a[href$=\"b\"] {\n    color: red;\n}\n",
        },
        .{
            "a[href *= \"c\"] { color: red; }\n",
            "a[href*=\"c\"] {\n    color: red;\n}\n",
        },
        .{
            "a[ data-x = \\31 0 ] { color: red; }\n",
            "a[data-x=\"\\31 0\"] {\n    color: red;\n}\n",
        },
        .{
            "a[href=\"x\"i] { color: red; }\n",
            "a[href=\"x\" i] {\n    color: red;\n}\n",
        },
        .{
            "a[ns|href = \"x\"] { color: red; }\n",
            "a[ns|href=\"x\"] {\n    color: red;\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "import supports conditions space colons and wide imports break cleanly" {
    const cases = [_][2][]const u8{
        .{
            "@import url(\"theme.css\") supports(display:grid);\n",
            "@import url(\"theme.css\") supports(display: grid);\n",
        },
        .{
            "@import url(\"theme.css\") supports((display:grid) and (color:red));\n",
            "@import url(\"theme.css\") supports((display: grid) and (color: red));\n",
        },
        .{
            "@import url(\"theme.css\") supports(selector(a:hover));\n",
            "@import url(\"theme.css\") supports(selector(a:hover));\n",
        },
        .{
            "@container style(--foo:bar) { a { color: red; } }\n",
            "@container style(--foo: bar) {\n    a {\n        color: red;\n    }\n}\n",
        },
        .{
            "@import url(\"theme.css\") layer(theme) screen and (min-width: 600px) and " ++
                "(max-width: 900px) and (x: y);\n",
            "@import url(\"theme.css\") layer(theme)\n    screen and (min-width: 600px) " ++
                "and (max-width: 900px) and (x: y);\n",
        },
        .{
            "@import url(\"theme.css\") layer(theme) supports(display: grid) screen and " ++
                "(min-width: 600px) and (max-width: 900px);\n",
            "@import url(\"theme.css\") layer(theme) supports(display: grid)\n    screen " ++
                "and (min-width: 600px) and (max-width: 900px);\n",
        },
        .{
            "@import url(\"very-long-path-to-some-theme-stylesheet.css\") " ++
                "layer(very-long-layer-name) supports(display: grid) screen;\n",
            "@import url(\"very-long-path-to-some-theme-stylesheet.css\") " ++
                "layer(very-long-layer-name)\n    supports(display: grid) screen;\n",
        },
        .{
            "@import url(\"theme.css\") (min-width: 100px) and (max-width: 200px), " ++
                "(min-width: 300px) and (max-width: 400px), print;\n",
            "@import url(\"theme.css\")\n    (min-width: 100px) and (max-width: 200px),\n" ++
                "    (min-width: 300px) and (max-width: 400px), print;\n",
        },
        .{
            "@import url(\"theme.css\") layer(theme) screen and (min-width: 600px) and " ++
                "(max-width: 900);\n",
            "@import url(\"theme.css\") layer(theme) screen and (min-width: 600px) and " ++
                "(max-width: 900);\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "strings pick the quote style needing fewer escapes" {
    const cases = [_][2][]const u8{
        .{
            "a::after{content:\"\\\"\\\"'\"}\n",
            "a::after {\n    content: '\"\"\\'';\n}\n",
        },
        .{
            "a::after{content:'a\\\"b'}\n",
            "a::after {\n    content: 'a\\\"b';\n}\n",
        },
        .{
            "a::after{content:'hello'}\n",
            "a::after {\n    content: \"hello\";\n}\n",
        },
        .{
            "a::after{content:\"a\\\"b\"}\n",
            "a::after {\n    content: 'a\"b';\n}\n",
        },
        .{
            "a::after{content:'a\"\\'b'}\n",
            "a::after {\n    content: \"a\\\"'b\";\n}\n",
        },
        .{
            "a::after{content:\"a\\\\\\\"b\"}\n",
            "a::after {\n    content: 'a\\\\\"b';\n}\n",
        },
        .{
            "a::after{content:\"a\\\"\\\"\\\\'b\"}\n",
            "a::after {\n    content: 'a\"\"\\\\\\'b';\n}\n",
        },
        .{
            "a::after{content:\"a\\\"\\\"\\'b\"}\n",
            "a::after {\n    content: 'a\"\"\\'b';\n}\n",
        },
        .{
            "a::after{content:'a\\\"\\'b'}\n",
            "a::after {\n    content: \"a\\\"'b\";\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "a leading comment before a grid declaration keeps its value lines" {
    const cases = [_][2][]const u8{
        .{
            "a {\n  /* c */\n  grid-template-columns:\n    [a] 1fr\n    [b] 1fr;\n}\n",
            "a {\n    /* c */\n    grid-template-columns:\n        [a] 1fr\n" ++
                "        [b] 1fr;\n}\n",
        },
        .{
            "a {\n  /* c1 */\n  /* c2 */\n  grid-template-columns:\n    [wide-start] 1fr\n" ++
                "    [main-start] 500px\n    [main-end] 1fr\n    [wide-end];\n}\n",
            "a {\n    /* c1 */\n    /* c2 */\n    grid-template-columns:\n" ++
                "        [wide-start] 1fr\n        [main-start] 500px\n" ++
                "        [main-end] 1fr\n        [wide-end];\n}\n",
        },
        .{
            "a {\n  /* c */ grid-template-columns:\n    [a] 1fr\n    [b] 1fr;\n}\n",
            "a {\n    /* c */ grid-template-columns:\n        [a] 1fr\n" ++
                "        [b] 1fr;\n}\n",
        },
        .{
            "div {\n  /* c */\n  GRID:\n    [top] 1fr\n    [middle] 1fr;\n}\n",
            "div {\n    /* c */\n    GRID:\n        [top] 1fr\n        [middle] 1fr;\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "a wide media query list fills across commas" {
    const cases = [_][2][]const u8{
        .{
            "@media (min-width: 100px) and (max-width: 200px), " ++
                "(min-width: 300px) and (max-width: 400px), print {}\n",
            "@media (min-width: 100px) and (max-width: 200px),\n" ++
                "    (min-width: 300px) and (max-width: 400px), print {\n}\n",
        },
        .{
            "a { @media (min-width: 100px) and (max-width: 200px), " ++
                "(min-width: 300px) and (max-width: 400px), print { color: red; } }\n",
            "a {\n    @media (min-width: 100px) and (max-width: 200px),\n" ++
                "        (min-width: 300px) and (max-width: 400px), print {\n" ++
                "        color: red;\n    }\n}\n",
        },
        .{
            "@media all and (-webkit-min-device-pixel-ratio: 1.5), " ++
                "all and (-o-min-device-pixel-ratio: 3/2), " ++
                "all and (min--moz-device-pixel-ratio: 1.5), " ++
                "all and (min-device-pixel-ratio: 1.5) {}\n",
            "@media all and (-webkit-min-device-pixel-ratio: 1.5),\n" ++
                "    all and (-o-min-device-pixel-ratio: 3 / 2),\n" ++
                "    all and (min--moz-device-pixel-ratio: 1.5), " ++
                "all and (min-device-pixel-ratio: 1.5) {\n}\n",
        },
        .{
            "@media aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbb {}\n",
            "@media aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbb {\n}\n",
        },
        .{
            "@media aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbb {}\n",
            "@media aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbb {\n}\n",
        },
        .{
            "/* c */ @media (min-width: 100px) and (max-width: 200px), " ++
                "(min-width: 300px) and (max-width: 400px), print {}\n",
            "/* c */ @media (min-width: 100px) and (max-width: 200px),\n" ++
                "    (min-width: 300px) and (max-width: 400px), print {\n}\n",
        },
        .{
            "@media (min-width: 100px) and (max-width: 200px), /* c */ " ++
                "(min-width: 300px) and (max-width: 400px), print {}\n",
            "@media (min-width: 100px) and (max-width: 200px),\n" ++
                "    /* c */ (min-width: 300px) and (max-width: 400px), print {\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "carriage returns inside css comments normalize to line feeds" {
    const cases = [_][2][]const u8{
        .{
            "/* a\r\nb */\na { color: red; }\n",
            "/* a\nb */\na {\n    color: red;\n}\n",
        },
        .{
            "/* c\rd */\na { color: red; }\n",
            "/* c\nd */\na {\n    color: red;\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "front matter is kept as written above the stylesheet" {
    const rule = "a {\n    b: c;\n}\n";

    const cases = [_][2][]const u8{
        .{ "---\n---\na{b:c}\n", "---\n---\n\n" ++ rule },
        .{ "---\nx: [1,  \"y]\n---  \n\n\na{b:c}\n", "---\nx: [1,  \"y]\n---\n\n" ++ rule },
        .{ "+++\nx = 1\n+++\na{b:c}\n", "+++\nx = 1\n+++\n\n" ++ rule },
        .{ "---\nx: 1\n...\na{b:c}\n", "---\nx: 1\n...\n\n" ++ rule },
        .{ "\u{feff}---\n---\na{b:c}\n", "\u{feff}---\n---\n\n" ++ rule },
        .{ "---\n---\n@import \"x\";\n", "---\n---\n\n@import \"x\";\n" },
        .{ "---\n---\n/* c */a{b:c}\n", "---\n---\n\n/* c */ " ++ rule },
        .{ "---\nx: 1\n---", "---\nx: 1\n---\n" },
        .{ "---\nx---\na{b:c}\n", "--- x--- " ++ rule },
        .{ "a{b:c}\n---\n---\na{b:c}\n", rule ++ "--- --- " ++ rule },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }

    const gpa = std.testing.allocator;
    const formatted = try expect_related("---\nx: 1\n---\n/* c */\na{b:c}\n");
    defer gpa.free(formatted);
}

test "token preservation stays reflexive on identifier minus number expressions" {
    const same = [_]Kind{ .identifier, .minus, .number };
    const before_nth = [_]Kind{ .identifier, .paren_close };
    const after_nth = [_]Kind{ .identifier, .minus, .number, .paren_close };

    try std.testing.expect(preserved(&.{ .after = &same, .before = &same }));
    try std.testing.expect(preserved(&.{ .after = &after_nth, .before = &before_nth }));

    const gpa = std.testing.allocator;
    const formatted = try expect_related("a { width: calc(x - 1); }\n");
    defer gpa.free(formatted);
}

test "the token relation allows a dropped trailing dot and no other loss" {
    const number_dot = [_]Kind{ .number, .dot, .semicolon };

    try std.testing.expect(preserved(&.{
        .after = &.{ .number, .semicolon },
        .before = &number_dot,
    }));
    try std.testing.expect(preserved(&.{ .after = &number_dot, .before = &number_dot }));
    try std.testing.expect(!preserved(&.{ .after = &.{.semicolon}, .before = &number_dot }));

    try std.testing.expect(!preserved(&.{
        .after = &.{ .identifier, .semicolon },
        .before = &.{ .identifier, .dot, .semicolon },
    }));
    try std.testing.expect(!preserved(&.{
        .after = &.{ .number, .semicolon },
        .before = &.{ .number, .dot, .identifier, .semicolon },
    }));

    try std.testing.expectEqual(4, exponent_reach_of("1.e1;", 2));
    try std.testing.expectEqual(5, exponent_reach_of("1.E+1", 2));
    try std.testing.expectEqual(2, exponent_reach_of("1.em", 2));
    try std.testing.expectEqual(2, exponent_reach_of("1.e+", 2));
    try std.testing.expectEqual(2, exponent_reach_of("1.", 2));
}

test "the token relation allows a dropped empty statement and no other separator" {
    const block = [_]Kind{ .identifier, .brace_open };
    const pair = [_]Kind{ .identifier, .colon, .identifier };
    const ends = [_]Kind{.semicolon};
    const closes = [_]Kind{ .semicolon, .brace_close };
    const kept_all = block ++ pair ++ ends ++ pair ++ closes;
    const call = block ++ pair ++ [_]Kind{.paren_open};
    const call_end = [_]Kind{.paren_close} ++ closes;
    const name = [_]Kind{.identifier};

    const allowed = [_][]const Kind{
        &(block ++ ends ++ pair ++ ends ++ pair ++ closes),
        &(block ++ pair ++ ends ++ ends ++ pair ++ closes),
        &(block ++ pair ++ ends ++ pair ++ ends ++ ends ++ closes),
    };

    const refused = [_][]const Kind{
        &(block ++ pair ++ ends ++ pair ++ [_]Kind{ .semicolon, .comma, .brace_close }),
        &(block ++ pair ++ [_]Kind{ .semicolon, .colon } ++ pair ++ closes),
    };

    for (allowed) |before| {
        try std.testing.expect(preserved(&.{ .after = &kept_all, .before = before }));
    }

    for (refused) |before| {
        try std.testing.expect(!preserved(&.{ .after = &kept_all, .before = before }));
    }

    try std.testing.expect(!preserved(&.{
        .after = &(call ++ name ++ ends ++ name ++ call_end),
        .before = &(call ++ name ++ ends ++ ends ++ name ++ call_end),
    }));
    try std.testing.expect(!preserved(&.{
        .after = &(block ++ pair ++ pair ++ closes),
        .before = &kept_all,
    }));
}

test "a wildcard star and a bare trailing dot follow biome" {
    try expect_formatted(&.{ .source = "a{b:1.}", .wanted = "a {\n    b: 1;\n}\n" });
    try expect_formatted(&.{ .source = "a{b:1.e1}", .wanted = "a {\n    b: 1e1;\n}\n" });

    try expect_formatted(&.{
        .source = "a{b:-1.px 1. 2.}",
        .wanted = "a {\n    b: -1px 1 2;\n}\n",
    });

    try expect_formatted(&.{
        .source = "a{b:calc(1.*2)}",
        .wanted = "a {\n    b: calc(1 * 2);\n}\n",
    });

    try expect_formatted(&.{
        .source = "a{b:1.% 1.abc 1.e}",
        .wanted = "a {\n    b: 1.% 1.abc 1.e;\n}\n",
    });

    try expect_formatted(&.{ .source = "a{b:[*]}", .wanted = "a {\n    b: [*];\n}\n" });
    try expect_formatted(&.{ .source = "a{b:f([ * ])}", .wanted = "a {\n    b: f([*]);\n}\n" });

    try expect_formatted(&.{
        .source = "a{b:[a *] [* a] [a*b]}",
        .wanted = "a {\n    b: [a *] [* a] [a * b];\n}\n",
    });

    try expect_formatted(&.{
        .source = "a{b:calc(1px*2)}",
        .wanted = "a {\n    b: calc(1px * 2);\n}\n",
    });

    try expect_formatted(&.{
        .source = "a{line-height:--modifier(--line-height-*, [length], [*])}",
        .wanted = "a {\n    line-height: --modifier(--line-height-*, [length], [*]);\n}\n",
    });

    try expect_formatted(&.{
        .source = "@utility tab-*{tab-size:--value(--tab-size-*,integer);}",
        .wanted = "@utility tab-* {\n    tab-size: --value(--tab-size-*, integer);\n}\n",
    });
}

test "an exponent loses its plus sign and its leading zeros" {
    try expect_formatted(&.{ .source = "a{b:1E+3px}", .wanted = "a {\n    b: 1e3px;\n}\n" });
    try expect_formatted(&.{ .source = "a{b:1e-03}", .wanted = "a {\n    b: 1e-3;\n}\n" });

    try expect_formatted(&.{
        .source = "a{b:1.0e+10 1e0 1e-0px}",
        .wanted = "a {\n    b: 1e10 1 1px;\n}\n",
    });
}

test "only a query rule spaces the colon inside its parentheses" {
    try expect_formatted(&.{
        .source = "@if ((a)==(b)){c{d:e}}",
        .wanted = "@if ((a)==(b)) {\n    c {\n        d: e;\n    }\n}\n",
    });

    try expect_formatted(&.{
        .source = "@custom-variant dark (&:where(.dark,.dark *));",
        .wanted = "@custom-variant dark (&:where(.dark, .dark *));\n",
    });

    try expect_formatted(&.{
        .source = "@custom-variant any (&:hover);",
        .wanted = "@custom-variant any (&:hover);\n",
    });

    try expect_formatted(&.{
        .source = "@custom-media --x (min-width:1px);",
        .wanted = "@custom-media --x (min-width:1px);\n",
    });

    try expect_formatted(&.{
        .source = "@media (a:b){c{d:e}}",
        .wanted = "@media (a: b) {\n    c {\n        d: e;\n    }\n}\n",
    });

    try expect_formatted(&.{
        .source = "@container x (a:b){c{d:e}}",
        .wanted = "@container x (a: b) {\n    c {\n        d: e;\n    }\n}\n",
    });

    try expect_formatted(&.{
        .source = "@supports (a:b) and (c:d){e{f:g}}",
        .wanted = "@supports (a: b) and (c: d) {\n    e {\n        f: g;\n    }\n}\n",
    });
}

test "a semicolon or a brace inside a call or a bracket stays in the value" {
    const cases = [_][2][]const u8{
        .{
            "a{b:f(a;b)}\n",
            "a {\n    b: f(a; b);\n}\n",
        },
        .{
            "a{b:f({a})}\n",
            "a {\n    b: f({a});\n}\n",
        },
        .{
            "a{b:f({a:b;c:d})}\n",
            "a {\n    b: f({a:b; c:d});\n}\n",
        },
        .{
            "a {\n    b: f(a; b);\n}\n",
            "a {\n    b: f(a; b);\n}\n",
        },
        .{
            "a {\n    --x: (b; c);\n}\n",
            "a {\n    --x: (b; c);\n}\n",
        },
        .{
            "a {\n    --x: [1, {\"b\": 2}];\n}\n",
            "a {\n    --x: [1, {\"b\": 2}];\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "a comment inside a compound selector stays tight" {
    const cases = [_][2][]const u8{
        .{
            "a:/**/hover{b:c}\n",
            "a:/**/hover {\n    b: c;\n}\n",
        },
        .{
            "a::/**/before{b:c}\n",
            "a::/**/before {\n    b: c;\n}\n",
        },
        .{
            "a:/* x */hover{b:c}\n",
            "a:/* x */hover {\n    b: c;\n}\n",
        },
        .{
            "a:not(:/**/hover){b:c}\n",
            "a:not(:/**/hover) {\n    b: c;\n}\n",
        },
        .{
            "x{&:/**/hover{b:c}}\n",
            "x {\n    &:/**/hover {\n        b: c;\n    }\n}\n",
        },
        .{
            ".a/**/.b{c:d}\n",
            ".a/**/.b {\n    c: d;\n}\n",
        },
        .{
            "#a/**/.b{c:d}\n",
            "#a/**/.b {\n    c: d;\n}\n",
        },
        .{
            ".a/**//* x */.b{c:d}\n",
            ".a/**//* x */.b {\n    c: d;\n}\n",
        },
        .{
            ".a /**/ .b{c:d}\n",
            ".a /**/ .b {\n    c: d;\n}\n",
        },
        .{
            "@supports selector(.a/**/.b){c{d:e}}\n",
            "@supports selector(.a/**/.b) {\n    c {\n        d: e;\n    }\n}\n",
        },
        .{
            "@import \"x\" layer(a/**/.b) supports(selector(.c/**/.d)) (e/**/:/**/f);\n",
            "@import \"x\" layer(a/**/.b) supports(selector(.c/**/.d)) (e /**/: /**/ f);\n",
        },
        .{
            "@page a/**/:first{b:c}\n",
            "@page a/**/:first {\n    b: c;\n}\n",
        },
        .{
            "@scope (.a/**/.b){c{d:e}}\n",
            "@scope (.a/**/.b) {\n    c {\n        d: e;\n    }\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "a comment after the name of an at-rule is spaced from the prelude" {
    const cases = [_][2][]const u8{
        .{
            "@page/**/:first{b:c}\n",
            "@page /**/ :first {\n    b: c;\n}\n",
        },
        .{
            "@page/**/*{b:c}\n",
            "@page /**/ * {\n    b: c;\n}\n",
        },
        .{
            "@scope/**/(.a){c{d:e}}\n",
            "@scope /**/ (.a) {\n    c {\n        d: e;\n    }\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "a line break that ends an escape is written as a space" {
    const cases = [_][2][]const u8{
        .{
            "a{b:c\\41\nd}\n",
            "a {\n    b: c\\41 d;\n}\n",
        },
        .{
            "a{b:f(c\\41\nd)}\n",
            "a {\n    b: f(c\\41 d);\n}\n",
        },
        .{
            ":root{--a\\41\nb:1}\n",
            ":root {\n    --a\\41 b: 1;\n}\n",
        },
        .{
            ".a\\41\nb{color:red}\n",
            ".a\\41 b {\n    color: red;\n}\n",
        },
        .{
            ".a\\41\r\nb{color:red}\n",
            ".a\\41 b {\n    color: red;\n}\n",
        },
        .{
            "@keyframes a\\41\nb{0%{c:d}}\n",
            "@keyframes a\\41 b {\n    0% {\n        c: d;\n    }\n}\n",
        },
        .{
            "a{b:c\\41\n}\n",
            "a {\n    b: c\\41;\n}\n",
        },
        .{
            "a{b:c\\41\n,d}\n",
            "a {\n    b: c\\41, d;\n}\n",
        },
        .{
            "a{b:f(c\\41\n)}\n",
            "a {\n    b: f(c\\41);\n}\n",
        },
        .{
            "a{b\\41\n:c}\n",
            "a {\n    b\\41: c;\n}\n",
        },
        .{
            ".a\\41\n .b{c:d}\n",
            ".a\\41  .b {\n    c: d;\n}\n",
        },
        .{
            "a{b:c\\41\n d}\n",
            "a {\n    b: c\\41  d;\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "an escaped parenthesis keeps the space past it" {
    const cases = [_][2][]const u8{
        .{
            ".a\\( .b{c:d}\n",
            ".a\\( .b {\n    c: d;\n}\n",
        },
        .{
            ".a\\(\n.b{c:d}\n",
            ".a\\( .b {\n    c: d;\n}\n",
        },
        .{
            ".a\\( > .b{c:d}\n",
            ".a\\( > .b {\n    c: d;\n}\n",
        },
        .{
            "a{b:c\\( d}\n",
            "a {\n    b: c\\( d;\n}\n",
        },
        .{
            "a{b:c\\(\nd,e}\n",
            "a {\n    b:\n        c\\( d,\n        e;\n}\n",
        },
        .{
            "a{b:f(c\\( d)}\n",
            "a {\n    b: f(c\\( d);\n}\n",
        },
        .{
            ":not(.a\\( .b){c:d}\n",
            ":not(.a\\( .b) {\n    c: d;\n}\n",
        },
        .{
            "@container a\\( (b:c){d{e:f}}\n",
            "@container a\\( (b: c) {\n    d {\n        e: f;\n    }\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "combinators inside a selector condition take spaces" {
    const cases = [_][2][]const u8{
        .{
            "@supports selector(a:has(>b)){a{c:d}}\n",
            "@supports selector(a:has(> b)) {\n    a {\n        c: d;\n    }\n}\n",
        },
        .{
            "@supports selector(a:not(.b>.c)){a{c:d}}\n",
            "@supports selector(a:not(.b > .c)) {\n    a {\n        c: d;\n    }\n}\n",
        },
        .{
            "@supports selector(a:is(.b~.c)){a{c:d}}\n",
            "@supports selector(a:is(.b ~ .c)) {\n    a {\n        c: d;\n    }\n}\n",
        },
        .{
            "a{@supports selector(a:has(>b)){c:d}}\n",
            "a {\n    @supports selector(a:has(> b)) {\n        c: d;\n    }\n}\n",
        },
        .{
            "@supports selector(*|*){a{b:c}}\n",
            "@supports selector(*|*) {\n    a {\n        b: c;\n    }\n}\n",
        },
        .{
            "@supports selector( a>b ){a{b:c}}\n",
            "@supports selector(a > b) {\n    a {\n        b: c;\n    }\n}\n",
        },
        .{
            "@supports selector(A>B){a{b:c}}\n",
            "@supports selector(A > B) {\n    a {\n        b: c;\n    }\n}\n",
        },
        .{
            "@scope (.a,.b>.c) to (.d>.e,.f){a{c:d}}\n",
            "@scope (.a, .b > .c) to (.d > .e, .f) {\n    a {\n        c: d;\n    }\n}\n",
        },
        .{
            "@scope(.a>.b)to(.c>.d){a{c:d}}\n",
            "@scope (.a > .b) to (.c > .d) {\n    a {\n        c: d;\n    }\n}\n",
        },
        .{
            "@supports selector(a||b){c{d:e}}\n",
            "@supports selector(a || b) {\n    c {\n        d: e;\n    }\n}\n",
        },
        .{
            "@supports not selector(a>b){c{d:e}}\n",
            "@supports not selector(a > b) {\n    c {\n        d: e;\n    }\n}\n",
        },
        .{
            "@supports (selector(a>b)){c{d:e}}\n",
            "@supports (selector(a > b)) {\n    c {\n        d: e;\n    }\n}\n",
        },
        .{
            "@supports selector(a>b) and (c:d){c{d:e}}\n",
            "@supports selector(a > b) and (c: d) {\n    c {\n        d: e;\n    }\n}\n",
        },
        .{
            "@supports selector(a:nth-child(2N+1 of .a>.b)){c{d:e}}\n",
            "@supports selector(a:nth-child(2n + 1 of .a > .b)) {\n    c {\n        d: e;\n" ++
                "    }\n}\n",
        },
        .{
            "@supports selector(a:is(.b , .c~.d)){c{d:e}}\n",
            "@supports selector(a:is(.b, .c ~ .d)) {\n    c {\n        d: e;\n    }\n}\n",
        },
        .{
            "@import url(x.css) supports(selector(a:has(>b)));\n",
            "@import url(x.css) supports(selector(a:has(> b)));\n",
        },
        .{
            "@import url(x.css) layer(a) supports(selector(a>b)) screen;\n",
            "@import url(x.css) layer(a) supports(selector(a > b)) screen;\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "the branches of a condition part at their separators" {
    const cases = [_][2][]const u8{
        .{
            "a{b:if(media(width<=700px):1px;else:2px)}\n",
            "a {\n    b: if(media(width <= 700px): 1px; else: 2px);\n}\n",
        },
        .{
            "a{b:if(style(--a:b):c;)}\n",
            "a {\n    b: if(style(--a: b): c);\n}\n",
        },
        .{
            "a{b:if(media(print) and style(--a:b):c;else:d)}\n",
            "a {\n    b: if(media(print) and style(--a: b): c; else: d);\n}\n",
        },
        .{
            "a{b:if(style(--a: b): c; style(--d: e): f; else: g) solid red}\n",
            "a {\n    b: if(style(--a: b): c; style(--d: e): f; else: g) solid red;\n}\n",
        },
        .{
            "a{b:1px if(style(--a:b):c;else:g)}\n",
            "a {\n    b: 1px if(style(--a: b): c; else: g);\n}\n",
        },
        .{
            "a{b:calc(1px + if(style(--a:b):2px;else:3px))}\n",
            "a {\n    b: calc(1px + if(style(--a: b): 2px; else: 3px));\n}\n",
        },
        .{
            "a{b:if(style(--a:b):if(style(--c:d):1;else:2);else:3)}\n",
            "a {\n    b: if(style(--a: b): if(style(--c: d): 1; else: 2); else: 3);\n}\n",
        },
        .{
            "a{b:if(/* x */style(--a:b):c;/* y */else:d)}\n",
            "a {\n    b: if(/* x */ style(--a: b): c; /* y */ else: d);\n}\n",
        },
        .{
            "a{b:if(\nstyle(--a:b):c;\nelse:d\n)}\n",
            "a {\n    b: if(style(--a: b): c; else: d);\n}\n",
        },
        .{
            "a{b:if(media(400px<width<600px):c;else:d)}\n",
            "a {\n    b: if(media(400px < width < 600px): c; else: d);\n}\n",
        },
        .{
            "a{b:if(media(width=600px):c;else:d)}\n",
            "a {\n    b: if(media(width = 600px): c; else: d);\n}\n",
        },
        .{
            "a{b:if(supports(selector(a>b)):c;else:d)}\n",
            "a {\n    b: if(supports(selector(a > b)): c; else: d);\n}\n",
        },
        .{
            "a{b:if(else:c;)}\n",
            "a {\n    b: if(else: c);\n}\n",
        },
        .{
            "a{b:if(style(--a:b):;else:d)}\n",
            "a {\n    b: if(style(--a: b): ; else: d);\n}\n",
        },
        .{
            "a{b:if(style(--a:b): c d;else:d e)}\n",
            "a {\n    b: if(style(--a: b): c d; else: d e);\n}\n",
        },
        .{
            "a{b:if(style(--a:b): c,d;else:d,e)}\n",
            "a {\n    b: if(style(--a: b): c, d; else: d, e);\n}\n",
        },
        .{
            "a{b:if(style(--a:b):c;else:d), e}\n",
            "a {\n    b: if(style(--a: b): c; else: d), e;\n}\n",
        },
        .{
            "a{b:if(else: aaaaaaaaaaaaaaaaaaaaaaaaaaaaa bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb " ++
                "ccccccccccccccccccccccccc)}\n",
            "a {\n    b: if(\n        else: aaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n            ccccccccccccccccccccccccc;\n" ++
                "    );\n}\n",
        },
        .{
            "a{b:if(else: aaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "ccccccccccccccccccccccccc)}\n",
            "a {\n    b: if(\n        else:\n            aaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n            ccccccccccccccccccccccccc;\n" ++
                "    );\n}\n",
        },
        .{
            "a{b:if(style(--a:b): aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ccccccccccccccccccccccccc ddddddd; else: " ++
                "c)}\n",
            "a {\n    b: if(\n        style(--a: b): aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n       " ++
                "     bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ccccccccccccccccccccccccc ddddddd;\n" ++
                "        else: c;\n    );\n}\n",
        },
        .{
            "a{b:if(style(--a:b): f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) g(" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,ccccccccccccccccccccccccc,ddddddd); else: " ++
                "c)}\n",
            "a {\n    b: if(\n        style(--a: b): f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)\n    " ++
                "        g(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccccccccccccccc, " ++
                "ddddddd);\n        else: c;\n    );\n}\n",
        },
        .{
            "a{b:if(style(--a:b): calc(1px + " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa*bbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb); else: c)}\n",
            "a {\n    b: if(\n        style(--a: b): calc(\n            1px +\n" ++
                "            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa *\n" ++
                "            bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n        );\n" ++
                "        else: c;\n    );\n}\n",
        },
        .{
            "a{b:if(style(--a:b) and style(--c:d) and style(--e:f) and style(--g:h) and style(" ++
                "--i:j) and style(--k:l) and style(--m:n): c; else: d)}\n",
            "a {\n    b: if(\n        style(--a: b) and style(--c: d) and style(--e: f) and " ++
                "style(--g: h) and style(\n            --i: j\n" ++
                "        ) and style(--k: l) and style(--m: n): c;\n        else: d;\n    );\n" ++
                "}\n",
        },
        .{
            "a{b:if(not style(--a:b): cccccccccccccccccccccccccc;style(--c:d): " ++
                "ddddddddddddddddddddddddddddd; else: eeeeeeeeeeeee)}\n",
            "a {\n    b: if(\n        not style(--a: b): cccccccccccccccccccccccccc;\n" ++
                "        style(--c: d): ddddddddddddddddddddddddddddd;\n" ++
                "        else: eeeeeeeeeeeee;\n    );\n}\n",
        },
        .{
            "a{b:if(style(--a:b):c;else:d),if(style(--a:b):cccccccccccccccccccccccccccccccccc;" ++
                "else:ddddddddddddddddddddddddddd)}\n",
            "a {\n    b:\n        if(style(--a: b): c; else: d),\n        if(\n" ++
                "            style(--a: b): cccccccccccccccccccccccccccccccccc;\n" ++
                "            else: ddddddddddddddddddddddddddd;\n        );\n}\n",
        },
        .{
            "a{b:if(style(--a:b):c;/* x */else:d)}\n",
            "a {\n    b: if(style(--a: b): c; /* x */ else: d);\n}\n",
        },
        .{
            "a{b:if(style(--a:b):/* x */c;else:d)}\n",
            "a {\n    b: if(style(--a: b): /* x */ c; else: d);\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "a value ending in a comma is normalized in one pass" {
    const cases = [_][2][]const u8{
        .{
            "a{b:#FFF,}\n",
            "a {\n    b: #fff,;\n}\n",
        },
        .{
            "a{b:2E,}\n",
            "a {\n    b: 2e,;\n}\n",
        },
        .{
            "@theme{--color-*:initial;--*: initial;--font-a-*:b}\n",
            "@theme {\n    --color-*: initial;\n    --*: initial;\n    --font-a-*: b;\n}\n",
        },
        .{
            "@theme inline{--color-*:initial}\n",
            "@theme inline {\n    --color-*: initial;\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "a string carried onto the next line keeps its text" {
    const cases = [_][2][]const u8{
        .{
            "a{content:\"x\\\nb:#FFF  D\";color:red}\n",
            "a {\n    content: \"x\\\nb:#FFF  D\";\n    color: red;\n}\n",
        },
        .{
            "a{content:\"x\\\nb:1.0PX 'q'\";color:red}\n",
            "a {\n    content: \"x\\\nb:1.0PX 'q'\";\n    color: red;\n}\n",
        },
        .{
            "a{content:\"x\\\n/* c\";color:red}\n",
            "a {\n    content: \"x\\\n/* c\";\n    color: red;\n}\n",
        },
        .{
            "a{content:\"x\\\nb\" \"c\\\nd\";color:red}\n",
            "a {\n    content: \"x\\\nb\"\n        \"c\\\nd\";\n    color: red;\n}\n",
        },
        .{
            "a{content:'x\\\nb';color:red}\n",
            "a {\n    content: \"x\\\nb\";\n    color: red;\n}\n",
        },
        .{
            "a{content:\"x\\\nb\"/* c */}\n",
            "a {\n    content: \"x\\\nb\"; /* c */\n}\n",
        },
        .{
            "a{b:w,url(\"x\\\ny\") z v}\n",
            "a {\n    b:\n        w,\n        url(\"x\\\ny\")\n        z v;\n}\n",
        },
        .{
            "a{b:'x\\\n\"y'}\n",
            "a {\n    b: 'x\\\n\"y';\n}\n",
        },
        .{
            "a{b:\"x\\\n   y  \"}\n",
            "a {\n    b: \"x\\\n   y  \";\n}\n",
        },
        .{
            "a{b:\"x\\\n}\";c:1.0PX}\n",
            "a {\n    b: \"x\\\n}\";\n    c: 1px;\n}\n",
        },
        .{
            "a{b:\"x\\\n\\\ny\"}\n",
            "a {\n    b: \"x\\\n\\\ny\";\n}\n",
        },
        .{
            "a{b:\"\\\n\",c}\n",
            "a {\n    b:\n        \"\\\n\",\n        c;\n}\n",
        },
        .{
            "@import url(\"x\\\ny\") layer(a) supports(b:c) screen;\n",
            "@import url(\"x\\\ny\")\n    layer(a) supports(b: c) screen;\n",
        },
        .{
            "a{b:z \"x\\\ny\" \"u\\\nv\" w}\n",
            "a {\n    b: z\n        \"x\\\ny\"\n        \"u\\\nv\"\n        w;\n}\n",
        },
        .{
            "a{b:z,\"x\\\ny\",w}\n",
            "a {\n    b:\n        z,\n        \"x\\\ny\",\n        w;\n}\n",
        },
        .{
            "a{b:f(\"x\\\ny\") z}\n",
            "a {\n    b: f(\n            \"x\\\ny\"\n        )\n        z;\n}\n",
        },
        .{
            "a{b:f(g(\"x\\\ny\"),w)}\n",
            "a {\n    b: f(\n        g(\n            \"x\\\ny\"\n        ),\n        w\n    );\n" ++
                "}\n",
        },
        .{
            "a{grid-template-areas:\"x\\\ny\" \"z\"}\n",
            "a {\n    grid-template-areas: \"x\\\ny\" \"z\";\n}\n",
        },
        .{
            "a{b:\"x\\\ny\"!important}\n",
            "a {\n    b: \"x\\\ny\" !important;\n}\n",
        },
        .{
            "a{--b:\"x\\\ny\",z}\n",
            "a {\n    --b:\n        \"x\\\ny\",\n        z;\n}\n",
        },
        .{
            "@media (--a:'x\\\n1.0PX #FFF'){b{c:d}}\n",
            "@media (--a: \"x\\\n1.0PX #FFF\") {\n    b {\n        c: d;\n    }\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "a comment keeps its place beside a comma and a break" {
    const cases = [_][2][]const u8{
        .{
            "a{b:1/**/px}\n",
            "a {\n    b: 1 /**/ px;\n}\n",
        },
        .{
            ".a, /* x\ny */ .b{c:d}\n",
            ".a,\n/* x\ny */ .b {\n    c: d;\n}\n",
        },
        .{
            "x{&:hover, /* x */ &:focus{c:d}}\n",
            "x {\n    &:hover,\n    /* x */ &:focus {\n        c: d;\n    }\n}\n",
        },
        .{
            "a{b:c, /* x */\nd}\n",
            "a {\n    b: c, /* x */ d;\n}\n",
        },
        .{
            "a{b:f(c,/* x */d)}\n",
            "a {\n    b: f(c, /* x */ d);\n}\n",
        },
        .{
            "a{b:f( /* x */ c)}\n",
            "a {\n    b: f(/* x */ c);\n}\n",
        },
        .{
            "a{b:1px/* x */2px}\n",
            "a {\n    b: 1px /* x */ 2px;\n}\n",
        },
        .{
            "a{b:c/* x */,/* y */d}\n",
            "a {\n    b: c /* x */, /* y */ d;\n}\n",
        },
        .{
            ".a, /* x */\n/* y */\n.b{c:d}\n",
            ".a /* x */,\n/* y */\n    .b {\n    c: d;\n}\n",
        },
        .{
            ".a /* w */, /* x */ .b{c:d}\n",
            ".a /* w */,\n/* x */ .b {\n    c: d;\n}\n",
        },
        .{
            ".a, /* x */ .b, /* y */\n.c{d:e}\n",
            ".a,\n/* x */ .b /* y */,\n.c {\n    d: e;\n}\n",
        },
        .{
            ".a, /* x */\n\n.b{c:d}\n",
            ".a /* x */,\n.b {\n    c: d;\n}\n",
        },
        .{
            "a:not(.a,\n/* x */ .b){c:d}\n",
            "a:not(.a, /* x */ .b) {\n    c: d;\n}\n",
        },
        .{
            "a{b:c, /* x */\nd, /* y */\ne}\n",
            "a {\n    b: c, /* x */ d, /* y */ e;\n}\n",
        },
        .{
            "a{b:c d,\n/* x */\ne f}\n",
            "a {\n    b:\n        c d,\n        /* x */\n        e f;\n}\n",
        },
        .{
            "a{b:c d, e f, /* x */ g h}\n",
            "a {\n    b:\n        c d,\n        e f, /* x */\n        g h;\n}\n",
        },
        .{
            "a{b:f(c,\n/* x */\nd)}\n",
            "a {\n    b: f(\n        c,\n        /* x */\n        d\n    );\n}\n",
        },
        .{
            "a{b:f(/* x */\nc)}\n",
            "a {\n    b: f(/* x */ c);\n}\n",
        },
        .{
            "a{b:c\n/* x */\n}\n",
            "a {\n    b: c;\n    /* x */\n}\n",
        },
        .{
            "a{b:c /* x */ /* y */\n}\n",
            "a {\n    b: c; /* x */ /* y */\n}\n",
        },
        .{
            "a{\n  background-image:\n    url(a),\n    /* y */\n    url(b);\n}\n",
            "a {\n    background-image:\n        url(a),\n        /* y */\n        url(b);\n}\n",
        },
        .{
            "a{\n  transition: a 1s, /* x */\n    b 2s; /* y */\n}\n",
            "a {\n    transition:\n        a 1s, /* x */\n        b 2s; /* y */\n}\n",
        },
        .{
            "a{\n  src: url(a) format(\"woff2\"), /* x */\n" ++
                "       url(b) format(\"woff\"); /* y */\n}\n",
            "a {\n    src:\n        url(a) format(\"woff2\"), /* x */\n" ++
                "        url(b) format(\"woff\"); /* y */\n}\n",
        },
        .{
            "a{\n  b: f(\n    /* x */\n    c,\n    d\n  );\n}\n",
            "a {\n    b: f(\n        /* x */\n        c,\n        d\n    );\n}\n",
        },
        .{
            "a{\n  font-family: a,\n    b, /* x */\n    c;\n}\n",
            "a {\n    font-family: a, b, /* x */ c;\n}\n",
        },
        .{
            ".a\n/* x */\n.b{c:d}\n",
            ".a /* x */ .b {\n    c: d;\n}\n",
        },
        .{
            "a{b:e c /* x\ny */ d f}\n",
            "a {\n    b: e\n        c /* x\ny */\n        d f;\n}\n",
        },
        .{
            "a{b:e c, d /* x\ny */ f, g}\n",
            "a {\n    b:\n        e c,\n        d /* x\ny */\n        f,\n        g;\n}\n",
        },
        .{
            "a{b:e, /* x\ny */ d, g}\n",
            "a {\n    b:\n        e, /* x\ny */\n        d, g;\n}\n",
        },
        .{
            "a{b:e, d,\n/* x */\ng, h}\n",
            "a {\n    b:\n        e, d,\n        /* x */\n        g,\n        h;\n}\n",
        },
        .{
            "a{b:e, d f, /* x */\n/* y */\ng, h}\n",
            "a {\n    b:\n        e,\n        d f, /* x */\n        /* y */\n        g,\n" ++
                "        h;\n}\n",
        },
        .{
            "a{b:e /* x\ny */ !important;}\n",
            "a {\n    b: e /* x\ny */ !important;\n}\n",
        },
        .{
            ".a /* x\ny */ .b{c:d}\n",
            ".a\n    /* x\ny */ .b {\n    c: d;\n}\n",
        },
        .{
            ".a /* x\ny */{c:d}\n",
            ".a /* x\ny */ {\n    c: d;\n}\n",
        },
        .{
            "@media a /* x\ny */ and (b:c){d{e:f}}\n",
            "@media a /* x\ny */ and (b: c) {\n    d {\n        e: f;\n    }\n}\n",
        },
        .{
            "@import \"x\" a, /* x */\nb;\n",
            "@import \"x\" a /* x */, b;\n",
        },
        .{
            "a{b:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, /* x */ " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccc}\n",
            "a {\n    b:\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, /* x */\n" ++
                "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccc;\n}\n",
        },
        .{
            "a{b:aaaaaaaaaaaaaaaaaaaaaaaaa, /* " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx */ bbb, " ++
                "ccc}\n",
            "a {\n    b:\n        aaaaaaaaaaaaaaaaaaaaaaaaa, /* " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx */\n" ++
                "        bbb, ccc;\n}\n",
        },
        .{
            "a{b:aaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
                "/* xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx */\n" ++
                "bbb, ccc}\n",
            "a {\n    b:\n        aaaaaaaaaaaaaaaaaaaaaaaaa,\n        /* " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx */\n" ++
                "        bbb,\n        ccc;\n}\n",
        },
        .{
            "a{b:f(aaaaaaaaaaaaaaaaaaaaaaaaa, /* " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx */ ddd);" ++
                "}\n",
            "a {\n    b: f(\n        aaaaaaaaaaaaaaaaaaaaaaaaa,\n        /* " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx */ ddd\n" ++
                "    );\n}\n",
        },
        .{
            "a{b:aaaaaaaaaaaaaaaaaaaaaaaaa c, /* " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx */ bbbbbbbbbbbbbbbb d, " ++
                "ccccccccccc}\n",
            "a {\n    b:\n        aaaaaaaaaaaaaaaaaaaaaaaaa c, /* " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx */\n" ++
                "        bbbbbbbbbbbbbbbb d,\n        ccccccccccc;\n}\n",
        },
        .{
            "a{b:aaaaaaaa,bbbbbbbbbbbb,cccccccccccccc,ddddddddddddd,eeeeeeeeeee, /* " ++
                "xxxxxxxxxxxx */ ffffffffff,ggggggggg,hhhhhhhh}\n",
            "a {\n    b:\n        aaaaaaaa, bbbbbbbbbbbb, cccccccccccccc, ddddddddddddd,\n" ++
                "        eeeeeeeeeee, /* xxxxxxxxxxxx */ ffffffffff, ggggggggg, hhhhhhhh;\n}\n",
        },
        .{
            "a{b:aaaaaaaa,bbbbbbbbbbbb,cccccccccccccc,ddddddddddddd,eeeeeeeeeee,\n" ++
                "/* xxxxxxxxxxxx */ ffffffffff,ggggggggg,hhhhhhhh}\n",
            "a {\n    b:\n" ++
                "        aaaaaaaa, bbbbbbbbbbbb, cccccccccccccc, ddddddddddddd, eeeeeeeeeee,\n" ++
                "        /* xxxxxxxxxxxx */ ffffffffff, ggggggggg, hhhhhhhh;\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "a selector list keeps its empty selectors" {
    const cases = [_][2][]const u8{
        .{
            "@m{{a:b}}",
            "@m {\n    {\n        a: b;\n    }\n}\n",
        },
        .{
            "@m{{}}",
            "@m {\n    {\n    }\n}\n",
        },
        .{
            "@m{a:b;{c:d}}",
            "@m {\n    a: b;\n    {\n        c: d;\n    }\n}\n",
        },
        .{
            "@m{/* x */{a:b}}",
            "@m {\n    /* x */ {\n        a: b;\n    }\n}\n",
        },
        .{
            "@m{\n/* x */\n{a:b}}",
            "@m {\n    /* x */\n    {\n        a: b;\n    }\n}\n",
        },
        .{
            "@m{,{a:b}}",
            "@m {\n    ,\n    {\n        a: b;\n    }\n}\n",
        },
        .{
            "@m{a,{a:b}}",
            "@m {\n    a,\n    {\n        a: b;\n    }\n}\n",
        },
        .{
            "@m{a,\n{a:b}}",
            "@m {\n    a,\n    {\n        a: b;\n    }\n}\n",
        },
        .{
            "@m{a,/* x */{a:b}}",
            "@m {\n    a,\n    /* x */ {\n        a: b;\n    }\n}\n",
        },
        .{
            "@m{a,,b{a:b}}",
            "@m {\n    a,\n    ,\n    b {\n        a: b;\n    }\n}\n",
        },
        .{
            "@m{,,{a:b}}",
            "@m {\n    ,\n    ,\n    {\n        a: b;\n    }\n}\n",
        },
        .{
            "@keyframes x{0%{a:b}{c:d}}",
            "@keyframes x {\n    0% {\n        a: b;\n    }\n    {\n        c: d;\n    }\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "a comment past an opening bracket stays beside the text it touches" {
    const cases = [_][2][]const u8{
        .{
            ":not(/* a */b){c:d}",
            ":not(/* a */b) {\n    c: d;\n}\n",
        },
        .{
            ":not(\n/* a */b){c:d}",
            ":not(/* a */b) {\n    c: d;\n}\n",
        },
        .{
            ":not(/* a */ b){c:d}",
            ":not(/* a */ b) {\n    c: d;\n}\n",
        },
        .{
            ":not(/* a\n*/b){c:d}",
            ":not(\n        /* a\n*/b\n    ) {\n    c: d;\n}\n",
        },
        .{
            ":not(b/* a */){c:d}",
            ":not(b /* a */) {\n    c: d;\n}\n",
        },
        .{
            ":has(/* x */> b){c:d}",
            ":has(/* x */> b) {\n    c: d;\n}\n",
        },
        .{
            ":has(/* x\n*/> b){c:d}",
            ":has(\n        /* x\n*/> b\n    ) {\n    c: d;\n}\n",
        },
        .{
            ":nth-child(/* a */3){c:d}",
            ":nth-child(/* a */3) {\n    c: d;\n}\n",
        },
        .{
            ":nth-child(/* x\n*/3){c:d}",
            ":nth-child(\n        /* x\n*/3\n    ) {\n    c: d;\n}\n",
        },
        .{
            ":nth-child(/* x\n*/+3n-2){c:d}",
            ":nth-child(\n        /* x\n*/+3n - 2\n    ) {\n    c: d;\n}\n",
        },
        .{
            ":nth-child(/* x */ 2N+1 of .a){c:d}",
            ":nth-child(/* x */ 2n + 1 of .a) {\n    c: d;\n}\n",
        },
        .{
            ":nth-child(/* x */EVEN){c:d}",
            ":nth-child(/* x */even) {\n    c: d;\n}\n",
        },
        .{
            ":is(/* x\n*/*){c:d}",
            ":is(\n        /* x\n*/*\n    ) {\n    c: d;\n}\n",
        },
        .{
            ":lang(/* x\n*/en, /* y\n*/\"fr\"){c:d}",
            ":lang(\n        /* x\n*/en,\n        /* y\n*/ \"fr\"\n    ) {\n    c: d;\n}\n",
        },
        .{
            "[/**/x]{c:d}",
            "[/**/x] {\n    c: d;\n}\n",
        },
        .{
            "[ /**/x]{c:d}",
            "[/**/x] {\n    c: d;\n}\n",
        },
        .{
            "[x /**/]{c:d}",
            "[x /**/] {\n    c: d;\n}\n",
        },
        .{
            "[/* x\n*/a]{c:d}",
            "[/* x\n*/a] {\n    c: d;\n}\n",
        },
        .{
            "a{b:[ /**/ x ]}",
            "a {\n    b: [/**/ x];\n}\n",
        },
        .{
            "a{b:(\n/**/\n)}",
            "a {\n    b: (\n        /**/\n    );\n}\n",
        },
        .{
            "a{b:g(a\n/**/\n)}",
            "a {\n    b: g(a /**/);\n}\n",
        },
        .{
            "a{b:[a\n/**/\n]}",
            "a {\n    b: [a /**/];\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "a comment before a comparison keeps the condition spaced" {
    const cases = [_][2][]const u8{
        .{
            "@media a,/**/(b>1px){c{d:e}}",
            "@media a, /**/ (b > 1px) {\n    c {\n        d: e;\n    }\n}\n",
        },
        .{
            "@media /**/(b>1px){c{d:e}}",
            "@media /**/ (b > 1px) {\n    c {\n        d: e;\n    }\n}\n",
        },
        .{
            "@media (a:b) and/**/(c>1px){d{e:f}}",
            "@media (a: b) and /**/ (c > 1px) {\n    d {\n        e: f;\n    }\n}\n",
        },
        .{
            "@container /**/(b>1px){c{d:e}}",
            "@container /**/ (b > 1px) {\n    c {\n        d: e;\n    }\n}\n",
        },
        .{
            "@media (h>/**/=1px){a{b:c}}",
            "@media (h >/**/= 1px) {\n    a {\n        b: c;\n    }\n}\n",
        },
        .{
            "@media (h>/* a */1px){a{b:c}}",
            "@media (h > /* a */ 1px) {\n    a {\n        b: c;\n    }\n}\n",
        },
        .{
            "@media (1px</* a *//* b */=w){a{b:c}}",
            "@media (1px </* a *//* b */= w) {\n    a {\n        b: c;\n    }\n}\n",
        },
        .{
            "a{b:if(media(w>/**/=1px):c;else:d)}",
            "a {\n    b: if(media(w >/**/= 1px): c; else: d);\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "a grid value keeps its own lines past comments and blank lines" {
    const cases = [_][2][]const u8{
        .{
            "a{grid:/**/\n\"a\"\n\"b\";c:d}",
            "a {\n    grid:\n        /**/\n        \"a\"\n        \"b\";\n    c: d;\n}\n",
        },
        .{
            "a{grid:/* x */ \"a\"\n\"b\"}",
            "a {\n    grid:\n        /* x */ \"a\"\n        \"b\";\n}\n",
        },
        .{
            "a{grid:\"a\" /* x */\n\"b\"}",
            "a {\n    grid:\n        \"a\" /* x */\n        \"b\";\n}\n",
        },
        .{
            "a{grid:\"a\"\n/**/\n\"b\";c:d}",
            "a {\n    grid:\n        \"a\"\n        /**/\n        \"b\";\n    c: d;\n}\n",
        },
        .{
            "a{grid:\"a\"\n\"b\"\n/**/;c:d}",
            "a {\n    grid:\n        \"a\"\n        \"b\"\n        /**/;\n    c: d;\n}\n",
        },
        .{
            "a{grid:\"a\"\n\"b\"\n/**/}",
            "a {\n    grid:\n        \"a\"\n        \"b\";\n    /**/\n}\n",
        },
        .{
            "a{grid:a\n\nb}",
            "a {\n    grid:\n        a\n        b;\n}\n",
        },
        .{
            "a{grid:\n\na\n\nb}",
            "a {\n    grid:\n        a\n        b;\n}\n",
        },
        .{
            "a{grid-template-areas:\"a\"\n\n\"b\"\n\n/* c */\n\n\"d\";}",
            "a {\n    grid-template-areas:\n        \"a\"\n        \"b\"\n        /* c */\n\n  " ++
                "      \"d\";\n}\n",
        },
        .{
            "a{grid-template-areas:\"a\"\n\"b\"\n\n!important;}",
            "a {\n    grid-template-areas:\n        \"a\"\n        \"b\" !important;\n}\n",
        },
        .{
            "a{grid-template-areas:\"a\"\n\"b\"\n\n;}",
            "a {\n    grid-template-areas:\n        \"a\"\n        \"b\";\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "a long value opens the same way past a leading comment" {
    const cases = [_][2][]const u8{
        .{
            "a{--x:/**/ var() 100deg,x-y \"x{y}\" 0a,100%,-3em none cubic-bezier(1vh,none),Aria" ++
                "l -.25vh,ff(ED-y) RED}",
            "a {\n    --x:\n        /**/ var() 100deg, x-y \"x{y}\" 0a, 100%, -3em none cubic-b" ++
                "ezier(1vh, none),\n        Arial -0.25vh, ff(ED-y) RED;\n}\n",
        },
        .{
            "a{--x:/**/ vvvvv 100deg, x-y \"xxyyzzzzzz\" 0a, 100%, -3em none cubic-bezier(1vh, " ++
                "b331 0 none), Arial -0.25vh, ff RED;}",
            "a {\n    --x:\n        /**/ vvvvv 100deg, x-y \"xxyyzzzzzz\" 0a, 100%,\n        -3" ++
                "em none cubic-bezier(1vh, b331 0 none), Arial -0.25vh, ff RED;\n}\n",
        },
        .{
            "a{b:/* cccc */vvvvv aaaaaaaaaaaaaaaaaaaaaa,bbbbbbbbbbbbbbbbbbbbbbbbbbbb,cccccccccc" ++
                "cccccccc,ddddddddddddddd,eeeeeeeeeee}",
            "a {\n    b:\n        /* cccc */ vvvvv aaaaaaaaaaaaaaaaaaaaaa,\n        bbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbb,\n        cccccccccccccccccc,\n        ddddddddddddddd,\n   " ++
                "     eeeeeeeeeee;\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "a branch with nothing in it takes no separator" {
    const cases = [_][2][]const u8{
        .{
            "a{b:if(;/**/)}",
            "a {\n    b: if(; /**/);\n}\n",
        },
        .{
            "a{b:if(\n/**/\n)}",
            "a {\n    b: if(\n        /**/\n    );\n}\n",
        },
        .{
            "a{b:if(a:b;\n/**/\n)}",
            "a {\n    b: if(a: b /**/);\n}\n",
        },
        .{
            "a{b:if((::(a)))}",
            "a {\n    b: if((:: (a)));\n}\n",
        },
        .{
            "a{b:if((:;(a)))}",
            "a {\n    b: if((:; (a)));\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });
    }
}

test "an empty statement in a block of declarations is dropped" {
    const cases = [_][2][]const u8{
        .{
            "a{b:c;;d:e}",
            "a {\n    b: c;\n    d: e;\n}\n",
        },
        .{
            "a{;b:c}",
            "a {\n    b: c;\n}\n",
        },
        .{
            "a{;}",
            "a {\n}\n",
        },
        .{
            "a{b:c;;}",
            "a {\n    b: c;\n}\n",
        },
        .{
            "a{b{c:d};e:f}",
            "a {\n    b {\n        c: d;\n    }\n    e: f;\n}\n",
        },
        .{
            "a{b{c:d};}",
            "a {\n    b {\n        c: d;\n    }\n}\n",
        },
        .{
            "a{b:c;/* x */;d:e}",
            "a {\n    b: c; /* x */\n    d: e;\n}\n",
        },
        .{
            "a{b:c;; /* x */ d:e}",
            "a {\n    b: c; /* x */\n    d: e;\n}\n",
        },
        .{
            "a{;/* x */}",
            "a {\n    /* x */\n}\n",
        },
        .{
            "a{b:c;\n;\nd:e}",
            "a {\n    b: c;\n    d: e;\n}\n",
        },
        .{
            "a{b:c;\n;\n;\nd:e}",
            "a {\n    b: c;\n    d: e;\n}\n",
        },
        .{
            "a{b:c;\n\n;\n;\nd:e}",
            "a {\n    b: c;\n\n    d: e;\n}\n",
        },
        .{
            "a{b:c;\n;\n\nd:e}",
            "a {\n    b: c;\n\n    d: e;\n}\n",
        },
        .{
            "a{b:c\n\n;\nd:e}",
            "a {\n    b: c;\n    d: e;\n}\n",
        },
        .{
            "a{@media x{;b:c;;d:e}}",
            "a {\n    @media x {\n        b: c;\n        d: e;\n    }\n}\n",
        },
        .{
            "@page{;@top-left{;a:b;};c:d}",
            "@page {\n    @top-left {\n        a: b;\n    }\n    c: d;\n}\n",
        },
        .{
            "@font-face{;a:b;;c:d}",
            "@font-face {\n    a: b;\n    c: d;\n}\n",
        },
        .{
            "@keyframes x{from{;a:b;;c:d}}",
            "@keyframes x {\n    from {\n        a: b;\n        c: d;\n    }\n}\n",
        },
        .{
            "@unknown{;a:b;;{c:d}}",
            "@unknown {\n    a: b;\n    {\n        c: d;\n    }\n}\n",
        },
        .{
            "@media x{a{b:c};}",
            "@media x {\n    a {\n        b: c;\n    }\n}\n",
        },
        .{
            "@media x{a{b:c;;}}",
            "@media x {\n    a {\n        b: c;\n    }\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "an empty statement in a list of rules stays before a rule" {
    const cases = [_][2][]const u8{
        .{
            "@media x{;a{b:c}}",
            "@media x {\n    ;\n    a {\n        b: c;\n    }\n}\n",
        },
        .{
            "@media x{a{b:c};d{e:f}}",
            "@media x {\n    a {\n        b: c;\n    }\n    ;\n    d {\n        e: f;\n    }\n}\n",
        },
        .{
            "@media x{a{b:c};;d{e:f}}",
            "@media x {\n    a {\n        b: c;\n    }\n    ;\n    ;\n    d {\n        e: f;\n " ++
                "   }\n}\n",
        },
        .{
            "@media x{a{b:c};@layer y;d{e:f}}",
            "@media x {\n    a {\n        b: c;\n    }\n    ;\n    @layer y;\n    d {\n        " ++
                "e: f;\n    }\n}\n",
        },
        .{
            "@layer x{;a{b:c}}",
            "@layer x {\n    ;\n    a {\n        b: c;\n    }\n}\n",
        },
        .{
            "@-webkit-keyframes x{;from{a:b}}",
            "@-webkit-keyframes x {\n    ;\n    from {\n        a: b;\n    }\n}\n",
        },
        .{
            "@supports (a:b){@media x{;c{d:e}}}",
            "@supports (a: b) {\n    @media x {\n        ;\n        c {\n            d: e;\n   " ++
                "     }\n    }\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "an at rule name and its clauses stand a space apart" {
    const cases = [_][2][]const u8{
        .{
            "@media(a:b){c{d:e}}",
            "@media (a: b) {\n    c {\n        d: e;\n    }\n}\n",
        },
        .{
            "@media(a:b)and (c:d){e{f:g}}",
            "@media (a: b) and (c: d) {\n    e {\n        f: g;\n    }\n}\n",
        },
        .{
            "@media(a:b),(c:d){e{f:g}}",
            "@media (a: b), (c: d) {\n    e {\n        f: g;\n    }\n}\n",
        },
        .{
            "@supports(a:b){c{d:e}}",
            "@supports (a: b) {\n    c {\n        d: e;\n    }\n}\n",
        },
        .{
            "@container(a>1px){c{d:e}}",
            "@container (a > 1px) {\n    c {\n        d: e;\n    }\n}\n",
        },
        .{
            "@container a(b>1px){c{d:e}}",
            "@container a(b>1px) {\n    c {\n        d: e;\n    }\n}\n",
        },
        .{
            "@media not(a:b){c{d:e}}",
            "@media not(a:b) {\n    c {\n        d: e;\n    }\n}\n",
        },
        .{
            "@page:first{a:b}",
            "@page :first {\n    a: b;\n}\n",
        },
        .{
            "@page a:first{a:b}",
            "@page a:first {\n    a: b;\n}\n",
        },
        .{
            "@import\"x\";",
            "@import \"x\";\n",
        },
        .{
            "@import\"x\"screen;",
            "@import \"x\" screen;\n",
        },
        .{
            "@import url(x)screen;",
            "@import url(x) screen;\n",
        },
        .{
            "@import url(x)layer(a)supports(b:c)screen;",
            "@import url(x) layer(a) supports(b: c) screen;\n",
        },
        .{
            "@import\"x\"/* a */screen;",
            "@import \"x\" /* a */ screen;\n",
        },
        .{
            "@namespace a\"x\";",
            "@namespace a \"x\";\n",
        },
        .{
            "@keyframes\"x\"{from{a:b}}",
            "@keyframes \"x\" {\n    from {\n        a: b;\n    }\n}\n",
        },
        .{
            "@custom-selector:--x a;",
            "@custom-selector :--x a;\n",
        },
        .{
            "@charset\"x\";",
            "@charset\"x\";\n",
        },
        .{
            "@unknown\"x\";",
            "@unknown\"x\";\n",
        },
        .{
            "@unknown(a:b){c:d}",
            "@unknown(a:b) {\n    c: d;\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "the keywords of a selector are lowercased" {
    const cases = [_][2][]const u8{
        .{
            ":nth-child(EVEN){a:b}",
            ":nth-child(even) {\n    a: b;\n}\n",
        },
        .{
            ":nth-child( Odd ){a:b}",
            ":nth-child(odd) {\n    a: b;\n}\n",
        },
        .{
            ":nth-child(ODD of .A,B){a:b}",
            ":nth-child(odd of .A, B) {\n    a: b;\n}\n",
        },
        .{
            "A:NTH-LAST-CHILD(2N+1){b:c}",
            "A:nth-last-child(2n + 1) {\n    b: c;\n}\n",
        },
        .{
            "A:NOT(B,:HOVER){b:c}",
            "A:not(B, :HOVER) {\n    b: c;\n}\n",
        },
        .{
            "A:IS(:HAS(> B)){b:c}",
            "A:is(:has(> B)) {\n    b: c;\n}\n",
        },
        .{
            "A:-WEBKIT-ANY(B){b:c}",
            "A:-webkit-any(B) {\n    b: c;\n}\n",
        },
        .{
            "A:HOVER::BEFORE{b:c}",
            "A:HOVER::BEFORE {\n    b: c;\n}\n",
        },
        .{
            "A::SLOTTED(B){b:c}",
            "A::SLOTTED(B) {\n    b: c;\n}\n",
        },
        .{
            "A:GLOBAL(.B){b:c}",
            "A:GLOBAL(.B) {\n    b: c;\n}\n",
        },
        .{
            "@supports selector(A:NOT(B)){c{b:c}}",
            "@supports selector(A:not(B)) {\n    c {\n        b: c;\n    }\n}\n",
        },
        .{
            "@keyframes x{FROM{a:b}TO{a:b}}",
            "@keyframes x {\n    from {\n        a: b;\n    }\n    to {\n        a: b;\n    }\n}\n",
        },
        .{
            "@keyframes x{From,50%{a:b}To{a:b}}",
            "@keyframes x {\n    from,\n    50% {\n        a: b;\n    }\n    to {\n        a: b" ++
                ";\n    }\n}\n",
        },
        .{
            "@-WEBKIT-KEYFRAMES X{FROM{a:b}}",
            "@-webkit-keyframes X {\n    from {\n        a: b;\n    }\n}\n",
        },
        .{
            "@layer x{@keyframes y{FROM{b:c}}FROM{b:c}}",
            "@layer x {\n    @keyframes y {\n        from {\n            b: c;\n        }\n    " ++
                "}\n    FROM {\n        b: c;\n    }\n}\n",
        },
        .{
            "@media x{FROM{b:c}}",
            "@media x {\n    FROM {\n        b: c;\n    }\n}\n",
        },
        .{
            "@keyframes x{FROM{b:c}}TO{b:c}",
            "@keyframes x {\n    from {\n        b: c;\n    }\n}\nTO {\n    b: c;\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "a composed class list stays on one line" {
    const cases = [_][2][]const u8{
        .{
            "a{composes:selector from \"a/long/file/path/exceeding/the/maximum/length/forcing/a" ++
                "/line-wrap/file.css\"}",
            "a {\n    composes: selector from \"a/long/file/path/exceeding/the/maximum/length/f" ++
                "orcing/a/line-wrap/file.css\";\n}\n",
        },
        .{
            "a{composes:aaaaaaaaaaaaaaaaaaaaa   bbbbbbbbbbbbbbbbbbbbbbbbbb\nccccccccccccccccccc" ++
                "ccccc ddddddddddddddddd\nfrom   'global'}",
            "a {\n    composes: aaaaaaaaaaaaaaaaaaaaa bbbbbbbbbbbbbbbbbbbbbbbbbb cccccccccccccc" ++
                "cccccccccc ddddddddddddddddd from \"global\";\n}\n",
        },
        .{
            "a{COMPOSES:aaaaaaaaaaaaaaaaaaaaaaaa bbbbbbbbbbbbbbbbbbbbbbbbbb ccccccccccccccccccc" ++
                "ccccc ddddddddddddddddd}",
            "a {\n    COMPOSES: aaaaaaaaaaaaaaaaaaaaaaaa bbbbbbbbbbbbbbbbbbbbbbbbbb ccccccccccc" ++
                "ccccccccccccc ddddddddddddddddd;\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "an nth expression stays with the first compound past it" {
    const cases = [_][2][]const u8{
        .{
            ":nth-child(2n+1 of .aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa .bbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb){c:d}",
            ":nth-child(\n        2n + 1 of .aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n   " ++
                "         .bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    ) {\n    c: d;\n}\n",
        },
        .{
            ":nth-child(2n+1 of .aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, .bbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbb){c:d}",
            ":nth-child(\n        2n + 1 of .aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n  " ++
                "      .bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n    ) {\n    c: d;\n}\n",
        },
        .{
            ":nth-last-child(even of :is(.aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,.bbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbb)){c:d}",
            ":nth-last-child(\n        even of :is(\n                .aaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaa,\n                .bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n " ++
                "           )\n    ) {\n    c: d;\n}\n",
        },
        .{
            ":nth-child(/* x\n*/2n+1 of .a, .b){c:d}",
            ":nth-child(\n        /* x\n*/2n + 1 of .a,\n        .b\n    ) {\n    c: d;\n}\n",
        },
        .{
            ":nth-child(2n+1/* x\n*/){c:d}",
            ":nth-child(\n        2n + 1 /* x\n*/\n    ) {\n    c: d;\n}\n",
        },
        .{
            ":nth-child(2n+1 of /* x\n*/ .a){c:d}",
            ":nth-child(\n        2n + 1 of /* x\n*/ .a\n    ) {\n    c: d;\n}\n",
        },
        .{
            ":nth-child(2n/* a */+/* b */1){c:d}",
            ":nth-child(2n /* a */ + /* b */ 1) {\n    c: d;\n}\n",
        },
        .{
            ":nth-child(2n+/* a */1){c:d}",
            ":nth-child(2n + /* a */ 1) {\n    c: d;\n}\n",
        },
    };

    for (cases) |case| {
        try expect_formatted(&.{ .source = case[0], .wanted = case[1] });

        std.testing.allocator.free(try expect_related(case[0]));
    }
}

test "the scanner ends strings, comments and names where the lexer does" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "a{b:\"c\\\"d\" 'e\\\\' \"f\\\ng\"}\n",
        "/* a */b/**/{c:d/* \" */}/***/\n",
        ".a\\:b\\/c #d\\,e{--f\\(g:h\\)}\n",
        ".\\31 0 .a\\41\tb .c\\00004122{d:e}\n",
        "a{b:-c --d _e \u{e9}\u{4e2d}f -\\31 g}\n",
        "a{b:url(c) url(\"d\") f(-g,1.0PX)}\n",
    };

    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    for (found.items) |*fixture| {
        try expect_scanned(&held, fixture.source);
    }

    for (sources) |source| {
        try expect_scanned(&held, source);
    }
}

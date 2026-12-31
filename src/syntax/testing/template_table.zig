const std = @import("std");
const assert = std.debug.assert;
const Span = @import("../../stdx.zig").bounded.Span;

pub const Tables = struct {
    depth: u32,
    source: []const u8,
    tagged: [depth_max]bool,

    pub fn init(source: []const u8) Tables {
        assert(source.len <= std.math.maxInt(u32));

        return .{ .depth = 0, .source = source, .tagged = @splat(false) };
    }

    pub fn closing(tables: *Tables, kind: []const u8, span: Span) bool {
        assert(kind.len > 0);
        assert(span.end() <= tables.source.len);

        if (std.mem.eql(u8, kind, "template_start")) {
            assert(tables.depth < depth_max);

            tables.tagged[tables.depth] = table_tagged(tables.source[0..span.offset]);
            tables.depth += 1;

            return false;
        }

        if (std.mem.eql(u8, kind, "template_end")) {
            tables.depth -|= 1;

            return false;
        }

        if (!std.mem.eql(u8, kind, "template_chars")) return false;
        if (!tables.held()) return false;
        if (!std.mem.startsWith(u8, tables.source[span.end()..], "`")) return false;
        return std.mem.trim(u8, span.text(tables.source), blanks ++ "\n").len == 0;
    }

    pub fn collect(
        tables: *Tables,
        arena: std.mem.Allocator,
        texts: *std.ArrayList([]const u8),
        kind: []const u8,
        span: Span,
    ) error{OutOfMemory}!void {
        assert(kind.len > 0);
        assert(span.end() <= tables.source.len);

        if (tables.closing(kind, span)) return;
        if (!std.mem.eql(u8, kind, "template_chars")) return;

        const spelled = span.text(tables.source);
        const heads = std.mem.endsWith(u8, tables.source[0..span.offset], "`");

        try texts.append(
            arena,
            if (tables.held()) try cells_trimmed(arena, spelled, heads) else spelled,
        );
    }

    fn held(tables: *const Tables) bool {
        assert(tables.depth <= depth_max);
        assert(tables.source.len <= std.math.maxInt(u32));

        return tables.depth > 0 and tables.tagged[tables.depth - 1];
    }
};

const blanks = " \t\r";
const depth_max: u32 = 256;
const tags: []const []const u8 = &.{ ".each", ".for" };

fn cells_trimmed(
    arena: std.mem.Allocator,
    spelled: []const u8,
    heads: bool,
) error{OutOfMemory}![]const u8 {
    assert(spelled.len <= std.math.maxInt(u32));

    var kept: std.ArrayList(u8) = try .initCapacity(arena, spelled.len);
    var lines = std.mem.splitScalar(u8, spelled, '\n');
    var line_index: u32 = 0;
    var started = false;

    while (lines.next()) |line| : (line_index += 1) {
        assert(line_index <= spelled.len);

        const inner = (heads or line_index > 0) and lines.peek() != null;
        const blank = std.mem.trim(u8, line, blanks).len == 0;
        const dropped = inner and blank;
        if (dropped) continue;

        if (started) kept.appendAssumeCapacity('\n');

        started = true;

        var cells = std.mem.splitScalar(u8, line, '|');
        var cell_index: u32 = 0;

        while (cells.next()) |cell| : (cell_index += 1) {
            assert(cell_index <= line.len);

            if (cell_index > 0) kept.appendAssumeCapacity('|');

            kept.appendSliceAssumeCapacity(std.mem.trim(u8, cell, blanks));
        }
    }

    assert(kept.items.len <= spelled.len);

    return kept.items;
}

fn table_tagged(before: []const u8) bool {
    assert(before.len <= std.math.maxInt(u32));

    const callee = arguments_dropped(std.mem.trimEnd(u8, before, blanks ++ "\n"));

    assert(callee.len <= before.len);

    for (tags) |tag| {
        if (std.mem.endsWith(u8, callee, tag)) return true;
    }

    return false;
}

fn arguments_dropped(spelled: []const u8) []const u8 {
    assert(spelled.len <= std.math.maxInt(u32));

    if (!std.mem.endsWith(u8, spelled, ">")) return spelled;

    var depth: u32 = 0;
    var index = spelled.len;

    while (index > 0) {
        index -= 1;

        const arrow = index > 0 and spelled[index] == '>' and spelled[index - 1] == '=';
        if (arrow) continue;

        depth += @intFromBool(spelled[index] == '>');
        depth -= @intFromBool(spelled[index] == '<');

        if (depth == 0) return spelled[0..index];
    }

    assert(index == 0);

    return spelled;
}

fn texts_of(arena: std.mem.Allocator, source: []const u8) ![]const u8 {
    assert(source.len <= std.math.maxInt(u32));

    var tables: Tables = .init(source);
    const open: u32 = @intCast(std.mem.findScalar(u8, source, '`').?);
    const close: u32 = @intCast(source.len - 1);

    assert(source[close] == '`');

    var texts: std.ArrayList([]const u8) = .empty;

    try tables.collect(
        arena,
        &texts,
        "template_start",
        .{ .length = 1, .offset = open },
    );
    try tables.collect(
        arena,
        &texts,
        "template_chars",
        .{ .length = close - open - 1, .offset = open + 1 },
    );

    assert(texts.items.len == 1);

    return texts.items[0];
}

test "the cells of a table are compared without the blanks around them" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();

    const arena = arena_state.allocator();

    try std.testing.expectEqualStrings(
        try texts_of(arena, "test.each`\n  a | b c\n  1|2\n`"),
        try texts_of(arena, "test.each`\n    a   | b c\n    1   | 2\n`"),
    );

    try std.testing.expectEqualStrings(
        try texts_of(arena, "test.each<A<B>, () => C>`\n a|b\n`"),
        try texts_of(arena, "test.each<A<B>, () => C>`\n    a | b\n`"),
    );

    try std.testing.expectEqualStrings(
        try texts_of(arena, "test.each`\n a | b\n\n c`"),
        try texts_of(arena, "test.each`\n    a | b\n    c`"),
    );

    try std.testing.expectEqualStrings(
        try texts_of(arena, "test.each`a | b\n c`"),
        try texts_of(arena, "test.each`\n    a | b\n    c`"),
    );

    const edited = try texts_of(arena, "test.each`\n a | bc\n 1 | 2\n`");
    const spaced = try texts_of(arena, "test.each`\n a | b c\n 1 | 2\n`");

    try std.testing.expect(!std.mem.eql(u8, edited, spaced));
}

test "the text of a template that is no table is compared as written" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();

    const arena = arena_state.allocator();

    try std.testing.expectEqualStrings("\n a | b\n", try texts_of(arena, "css`\n a | b\n`"));
    try std.testing.expectEqualStrings(" a | b", try texts_of(arena, "f<A>` a | b`"));
    try std.testing.expectEqualStrings(" a | b", try texts_of(arena, "x = ` a | b`"));
}

test "only the blank text before the closing backtick of a table is passed over" {
    const source = "test.each`a\n` css`\n`";
    var tables: Tables = .init(source);

    try std.testing.expect(!tables.closing("template_start", .{ .length = 1, .offset = 9 }));
    try std.testing.expect(!tables.closing("template_chars", .{ .length = 2, .offset = 10 }));
    try std.testing.expect(tables.closing("template_chars", .{ .length = 1, .offset = 11 }));
    try std.testing.expect(!tables.closing("template_chars", .{ .length = 1, .offset = 10 }));
    try std.testing.expect(!tables.closing("template_end", .{ .length = 1, .offset = 12 }));
    try std.testing.expect(!tables.closing("template_start", .{ .length = 1, .offset = 17 }));
    try std.testing.expect(!tables.closing("template_chars", .{ .length = 1, .offset = 18 }));
}

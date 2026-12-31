const std = @import("std");
const assert = std.debug.assert;
const bounded = @import("../stdx.zig").bounded;
const LineIndex = @import("../text.zig").line_index.LineIndex;
const scan = @import("../text.zig").scan;
const Buffer = bounded.Buffer;
const Span = bounded.Span;

pub const Cache = struct {
    issued: u64,
    slots: bounded.ArrayType(Cached),

    pub const Capacity = struct {
        open_count_max: u32,
        token_count_max: u32,
        uri_bytes_max: u32,
    };

    pub const Query = struct {
        result_id: []const u8,
        uri: []const u8,
    };

    pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!Cache {
        assert(capacity.open_count_max > 0);
        assert(capacity.token_count_max > 0);
        assert(capacity.uri_bytes_max < std.math.maxInt(u32));

        var slots = try bounded.ArrayType(Cached).init(gpa, capacity.open_count_max);
        errdefer cache_slots_deinit(&slots, gpa);

        for (0..capacity.open_count_max) |_| {
            var data = try bounded.ArrayType(Encoded).init(gpa, capacity.token_count_max);
            errdefer data.deinit(gpa);

            const uri = try Buffer.init(gpa, capacity.uri_bytes_max);

            slots.push(.{ .data = data, .result_id = 0, .uri = uri });
        }

        assert(slots.full());

        return .{ .issued = 0, .slots = slots };
    }

    pub fn deinit(cache: *Cache, gpa: std.mem.Allocator) void {
        assert(cache.slots.full());

        cache_slots_deinit(&cache.slots, gpa);
        cache.* = undefined;
    }

    pub fn matching(cache: *const Cache, query: *const Query) ?[]const Encoded {
        assert(query.uri.len <= std.math.maxInt(u32));

        if (query.uri.len == 0) return null;

        const at = cache.slot_of(query.uri) orelse return null;
        const held = &cache.slots.const_slice()[at];
        if (held.result_id == 0) return null;
        if (!spells(held.result_id, query.result_id)) return null;
        return held.data.const_slice();
    }

    pub fn remember(cache: *Cache, uri: []const u8, data: []const Encoded) u64 {
        assert(uri.len > 0);
        assert(data.len <= std.math.maxInt(u32));

        cache.issued += 1;

        const at = cache.slot_of(uri) orelse cache.slot_of("") orelse return cache.issued;
        const held = &cache.slots.slice()[at];

        held.result_id = 0;
        held.uri.clear();
        held.data.clear();

        if (data.len > held.data.capacity()) return cache.issued;

        held.uri.push(uri) catch |err| switch (err) {
            error.Overflow => {
                held.uri.clear();

                return cache.issued;
            },
        };

        for (data) |token| held.data.push(token);

        held.result_id = cache.issued;

        assert(held.data.count() == data.len);

        return cache.issued;
    }

    pub fn remove(cache: *Cache, uri: []const u8) void {
        assert(uri.len > 0);

        const at = cache.slot_of(uri) orelse return;
        const held = &cache.slots.slice()[at];

        held.result_id = 0;
        held.uri.clear();
        held.data.clear();

        assert(held.uri.empty());
    }

    fn slot_of(cache: *const Cache, uri: []const u8) ?u32 {
        assert(cache.slots.count() > 0);
        assert(uri.len <= std.math.maxInt(u32));

        for (cache.slots.const_slice(), 0..) |*held, index| {
            if (std.mem.eql(u8, held.uri.const_slice(), uri)) {
                assert(index < cache.slots.const_slice().len);

                return @intCast(index);
            }
        }

        return null;
    }
};

const Cached = struct {
    data: bounded.ArrayType(Encoded),
    result_id: u64,
    uri: Buffer,
};

pub const Diff = struct {
    after: []const Encoded,
    before: []const Encoded,
};

pub const Buffers = struct {
    out: *bounded.ArrayType(Token),
    scratch: *bounded.ArrayType(Token),
};

pub const Edit = struct {
    delete_count: u32,
    inserted_end: u32,
    inserted_start: u32,
    start: u32,
};

pub const EncodeOptions = struct {
    encoding: LineIndex.Encoding = .utf16,
    multiline: bool = false,
};

pub const Encoded = struct {
    delta_line: u32,
    delta_start: u32,
    kind: u32,
    length: u32,
    modifiers: u32,
};

pub const Token = struct {
    kind: u32,
    modifiers: u32,
    span: Span,
};

const Emitted = struct {
    kind: u32,
    length: u32,
    modifiers: u32,
    start: LineIndex.Point,
};

const EncodeContext = struct {
    encoding: LineIndex.Encoding,
    index: *const LineIndex,
    source: []const u8,
};

const LineRange = struct {
    end: LineIndex.Point,
    start: LineIndex.Point,
};

pub const Error = error{Overflow};

const TestEncoded = struct {
    line: u32,
    start: u32,
};

const TestToken = struct {
    end: u32,
    kind: u32,
    modifiers: u32,
    start: u32,
};

pub const fields: u32 = 5;
const test_open_count_max: u32 = 2;
const test_token_count_max: u32 = 64;
const test_uri_bytes_max: u32 = 256;

comptime {
    assert(@sizeOf(EncodeOptions) <= 16);
    assert(fields == 5);
}

fn cache_slots_deinit(slots: *bounded.ArrayType(Cached), gpa: std.mem.Allocator) void {
    for (slots.slice()) |*held| {
        held.data.deinit(gpa);
        held.uri.deinit(gpa);
    }

    slots.deinit(gpa);
}

pub fn dedup_by_span(out: *bounded.ArrayType(Token)) void {
    const tokens = out.slice();
    var write: usize = 0;
    var previous: ?Span = null;

    for (0..tokens.len) |index| {
        const token = tokens[index];
        const repeated = if (previous) |span| std.meta.eql(span, token.span) else false;

        if (repeated) {
            assert(write > 0);

            dedup_by_span_merge(&tokens[write - 1], token);

            continue;
        }

        previous = token.span;
        tokens[write] = token;
        write += 1;
    }

    assert(write <= tokens.len);

    out.truncate(@intCast(write));
}

fn dedup_by_span_merge(kept: *Token, token: Token) void {
    assert(std.meta.eql(kept.span, token.span));

    if (kept.modifiers != 0) return;
    if (token.modifiers == 0) return;

    kept.* = token;
}

pub fn edit_of(diff: *const Diff) ?Edit {
    const before = diff.before;
    const after = diff.after;

    assert(before.len <= std.math.maxInt(u32));
    assert(after.len <= std.math.maxInt(u32));

    const shortest = @min(before.len, after.len);
    var head: usize = 0;

    while (head < shortest) : (head += 1) {
        if (!std.meta.eql(before[head], after[head])) break;
    }

    var tail: usize = 0;

    while (tail < shortest - head) : (tail += 1) {
        if (!std.meta.eql(before[before.len - tail - 1], after[after.len - tail - 1])) break;
    }

    const deleted = before.len - head - tail;
    const inserted_end = after.len - tail;

    if (deleted == 0) {
        if (inserted_end <= head) return null;
    }

    assert(head <= inserted_end);

    return .{
        .delete_count = @as(u32, @intCast(deleted)) * fields,
        .inserted_end = @intCast(inserted_end),
        .inserted_start = @intCast(head),
        .start = @as(u32, @intCast(head)) * fields,
    };
}

pub fn encode(
    tokens: []const Token,
    index: *const LineIndex,
    source: []const u8,
    out: *bounded.ArrayType(Encoded),
    options: EncodeOptions,
) Error!void {
    assert(tokens.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));

    out.clear();

    const context: EncodeContext = .{
        .encoding = options.encoding,
        .index = index,
        .source = source,
    };

    var cursor: LineIndex.Cursor = .init(options.encoding);
    var previous: LineIndex.Point = .{ .line = 0, .character = 0 };
    var overflowed = false;

    for (tokens) |token| {
        const start = cursor.point_clamped(index, source, token.span.offset);
        const end = cursor.point_clamped(index, source, token.span.end());

        assert(start.line <= end.line);

        const range: LineRange = .{ .end = end, .start = start };

        const pushed = if (end.line == start.line)
            encode_whole(&context, token, range, out, &previous)
        else if (options.multiline)
            encode_whole(&context, token, range, out, &previous)
        else
            encode_multiline(&context, token, range, out, &previous);

        if (!pushed) overflowed = true;
    }

    if (overflowed) return error.Overflow;
}

fn encode_whole(
    context: *const EncodeContext,
    token: Token,
    range: LineRange,
    out: *bounded.ArrayType(Encoded),
    previous: *LineIndex.Point,
) bool {
    assert(range.start.line <= range.end.line);
    assert(token.span.length <= std.math.maxInt(u32) - token.span.offset);

    const length = token_length(context, token.span, range);
    if (length == 0) return true;

    return encode_push(out, previous, .{
        .kind = token.kind,
        .length = length,
        .modifiers = token.modifiers,
        .start = range.start,
    });
}

fn encode_multiline(
    context: *const EncodeContext,
    token: Token,
    range: LineRange,
    out: *bounded.ArrayType(Encoded),
    previous: *LineIndex.Point,
) bool {
    assert(range.start.line < range.end.line);
    assert(range.end.line < context.index.count());

    var ok = true;

    for (range.start.line..range.end.line + 1) |line_usize| {
        const line: u32 = @intCast(line_usize);
        const start_char = if (line == range.start.line) range.start.character else 0;

        const end_char = if (line == range.end.line)
            range.end.character
        else
            line_character_count(context, line);

        const length = end_char -| start_char;
        if (length == 0) continue;

        const pushed = encode_push(out, previous, .{
            .kind = token.kind,
            .length = length,
            .modifiers = token.modifiers,
            .start = .{ .character = start_char, .line = line },
        });

        if (!pushed) ok = false;
    }

    return ok;
}

fn encode_push(
    out: *bounded.ArrayType(Encoded),
    previous: *LineIndex.Point,
    emitted: Emitted,
) bool {
    assert(emitted.length > 0);
    assert(emitted.start.line >= previous.line);

    if (out.full()) return false;

    const delta_line = emitted.start.line - previous.line;

    const delta_start = if (delta_line == 0)
        emitted.start.character -| previous.character
    else
        emitted.start.character;

    out.push(.{
        .delta_line = delta_line,
        .delta_start = delta_start,
        .kind = emitted.kind,
        .length = emitted.length,
        .modifiers = emitted.modifiers,
    });

    previous.* = emitted.start;

    return true;
}

fn line_character_count(context: *const EncodeContext, line: u32) u32 {
    assert(line < context.index.count());
    assert(context.source.len <= std.math.maxInt(u32));

    const span = context.index.line_span(line, context.source);
    return context.index.point_clamped(context.source, span.end(), context.encoding).character;
}

fn token_length(context: *const EncodeContext, span: Span, range: LineRange) u32 {
    assert(context.source.len <= std.math.maxInt(u32));
    assert(span.length <= std.math.maxInt(u32) - span.offset);
    assert(range.start.line <= range.end.line);

    if (range.end.line == range.start.line) {
        const length = range.end.character -| range.start.character;

        assert(length <= context.source.len);

        return length;
    }

    const source_length: u32 = @intCast(context.source.len);
    const start_line = context.index.line_span(range.start.line, context.source);
    const end_line = context.index.line_span(range.end.line, context.source);
    const raw_start = @min(span.offset, source_length);
    const raw_end = @min(span.end(), source_length);
    const start_byte = std.math.clamp(raw_start, start_line.offset, start_line.end());
    const end_byte = std.math.clamp(raw_end, end_line.offset, end_line.end());

    assert(start_byte <= end_byte);

    const length = context.encoding.count(context.source[start_byte..end_byte]);

    assert(length <= end_byte - start_byte);

    return length;
}

pub fn normalised(buffers: Buffers) Error!void {
    assert(buffers.scratch.capacity() > 0);
    assert(buffers.out.capacity() > 0);

    retain_non_empty(buffers.out);
    std.mem.sortUnstable(Token, buffers.out.slice(), {}, less_by_start_then_end);
    dedup_by_span(buffers.out);

    return resolve_overlaps(buffers);
}

pub fn resolve_overlaps(buffers: Buffers) Error!void {
    assert(buffers.scratch.capacity() > 0);
    assert(buffers.out.capacity() > 0);

    buffers.scratch.clear();
    std.mem.sortUnstable(Token, buffers.out.slice(), {}, less_by_start_then_widest);

    var overflowed = false;
    const tokens = buffers.out.const_slice();

    for (tokens, 0..) |token, at| {
        if (token.span.length == 0) continue;

        var cut = token.span.offset;

        for (tokens[at + 1 ..]) |inner| {
            if (inner.span.offset >= token.span.end()) break;
            if (inner.span.length == 0) continue;

            if (cut < inner.span.offset) {
                push_cut(
                    buffers.scratch,
                    token,
                    Span.between(.{ .start = cut, .stop = inner.span.offset }),
                ) catch {
                    overflowed = true;
                };
            }

            cut = @max(cut, inner.span.end());

            if (cut >= token.span.end()) break;
        }

        if (cut < token.span.end()) {
            push_cut(
                buffers.scratch,
                token,
                Span.between(.{ .start = cut, .stop = token.span.end() }),
            ) catch {
                overflowed = true;
            };
        }
    }

    std.mem.sortUnstable(Token, buffers.scratch.slice(), {}, less_by_start_then_end);
    buffers.out.clear();

    for (buffers.scratch.const_slice()) |token| {
        if (buffers.out.full()) {
            overflowed = true;
        } else {
            buffers.out.push(token);
        }
    }

    assert(buffers.out.count() <= buffers.scratch.count());

    if (overflowed) return error.Overflow;
}

pub fn retain_non_empty(out: *bounded.ArrayType(Token)) void {
    const tokens = out.slice();
    var write: usize = 0;

    for (0..tokens.len) |index| {
        const token = tokens[index];
        if (token.span.length == 0) continue;

        tokens[write] = token;
        write += 1;
    }

    assert(write <= tokens.len);

    out.truncate(@intCast(write));
}

fn less_by_start_then_end(context: void, left: Token, right: Token) bool {
    _ = context;
    assert(left.span.length <= std.math.maxInt(u32) - left.span.offset);
    assert(right.span.length <= std.math.maxInt(u32) - right.span.offset);

    if (left.span.offset != right.span.offset) return left.span.offset < right.span.offset;
    return left.span.end() < right.span.end();
}

fn less_by_start_then_widest(context: void, left: Token, right: Token) bool {
    _ = context;
    assert(left.span.length <= std.math.maxInt(u32) - left.span.offset);
    assert(right.span.length <= std.math.maxInt(u32) - right.span.offset);

    if (left.span.offset != right.span.offset) return left.span.offset < right.span.offset;
    return left.span.end() > right.span.end();
}

fn push_cut(out: *bounded.ArrayType(Token), token: Token, span: Span) Error!void {
    assert(span.length > 0);

    if (out.full()) return error.Overflow;
    assert(token.span.length <= std.math.maxInt(u32) - token.span.offset);

    out.push(.{
        .kind = token.kind,
        .modifiers = token.modifiers,
        .span = span,
    });
}

pub fn spells(issued: u64, quoted: []const u8) bool {
    assert(quoted.len <= std.math.maxInt(u32));

    const read = scan.decimal_read(quoted) orelse return false;

    return read == issued;
}

fn test_encoded(given: TestEncoded) Encoded {
    assert(given.line < std.math.maxInt(u32));
    assert(given.start < std.math.maxInt(u32));

    return .{
        .delta_line = given.line,
        .delta_start = given.start,
        .kind = 0,
        .length = 1,
        .modifiers = 0,
    };
}

fn test_token(given: TestToken) Token {
    assert(given.start < std.math.maxInt(u32));
    assert(given.end < std.math.maxInt(u32));
    assert(given.kind < std.math.maxInt(u32));
    assert(given.modifiers < std.math.maxInt(u32));

    return .{
        .kind = given.kind,
        .modifiers = given.modifiers,
        .span = Span.between(.{ .start = given.start, .stop = given.end }),
    };
}

test "a remembered set reads back under the id it was issued" {
    const gpa = std.testing.allocator;
    var held = try Cache.init(gpa, .{
        .open_count_max = test_open_count_max,
        .token_count_max = test_token_count_max,
        .uri_bytes_max = test_uri_bytes_max,
    });

    defer held.deinit(gpa);

    const data = [_]Encoded{
        test_encoded(.{ .line = 0, .start = 0 }),
        test_encoded(.{ .line = 1, .start = 0 }),
    };

    try std.testing.expectEqual(@as(u64, 1), held.remember("file:///one.html", &data));

    const query_first: Cache.Query = .{ .result_id = "1", .uri = "file:///one.html" };
    const query_second: Cache.Query = .{ .result_id = "2", .uri = "file:///one.html" };
    const quoted = held.matching(&query_first) orelse return error.TestUnexpectedResult;

    try std.testing.expectEqualSlices(Encoded, &data, quoted);

    _ = held.remember("file:///one.html", &.{test_encoded(.{ .line = 0, .start = 1 })});

    try std.testing.expect(held.matching(&query_first) == null);
    try std.testing.expect(held.matching(&query_second) != null);

    held.remove("file:///one.html");

    try std.testing.expect(held.matching(&query_second) == null);
}

test "a full cache still issues ids but remembers nothing new" {
    const gpa = std.testing.allocator;

    var held = try Cache.init(gpa, .{
        .open_count_max = test_open_count_max,
        .token_count_max = test_token_count_max,
        .uri_bytes_max = test_uri_bytes_max,
    });

    defer held.deinit(gpa);

    const token = [_]Encoded{test_encoded(.{ .line = 0, .start = 0 })};

    try std.testing.expectEqual(@as(u64, 1), held.remember("file:///a", &token));
    try std.testing.expectEqual(@as(u64, 2), held.remember("file:///b", &token));
    try std.testing.expectEqual(@as(u64, 3), held.remember("file:///c", &token));
    try std.testing.expect(held.matching(&.{ .result_id = "3", .uri = "file:///c" }) == null);
    try std.testing.expect(held.matching(&.{ .result_id = "1", .uri = "file:///a" }) != null);

    held.remove("file:///a");

    try std.testing.expectEqual(@as(u64, 4), held.remember("file:///c", &token));
    try std.testing.expect(held.matching(&.{ .result_id = "4", .uri = "file:///c" }) != null);
}

test "a set wider than the slot is not remembered" {
    const gpa = std.testing.allocator;

    const data = [_]Encoded{
        test_encoded(.{ .line = 0, .start = 0 }),
        test_encoded(.{ .line = 1, .start = 0 }),
        test_encoded(.{ .line = 2, .start = 0 }),
    };

    const wide_capacity: Cache.Capacity = .{
        .open_count_max = 1,
        .token_count_max = 2,
        .uri_bytes_max = test_uri_bytes_max,
    };

    var held = try Cache.init(gpa, wide_capacity);
    defer held.deinit(gpa);

    try std.testing.expectEqual(@as(u64, 1), held.remember("file:///a", &data));
    try std.testing.expect(held.matching(&.{ .result_id = "1", .uri = "file:///a" }) == null);
    try std.testing.expect(held.matching(&.{ .result_id = "0", .uri = "" }) == null);

    try std.testing.expectEqual(@as(u64, 2), held.remember("file:///a", data[0..2]));

    const exact = held.matching(&.{ .result_id = "2", .uri = "file:///a" }) orelse {
        return error.TestUnexpectedResult;
    };

    try std.testing.expectEqualSlices(Encoded, data[0..2], exact);

    try std.testing.expectEqual(@as(u64, 3), held.remember("file:///a", &data));
    try std.testing.expect(held.matching(&.{ .result_id = "2", .uri = "file:///a" }) == null);
    try std.testing.expect(held.matching(&.{ .result_id = "3", .uri = "file:///a" }) == null);

    try std.testing.expectEqual(@as(u64, 4), held.remember("file:///b", data[0..1]));

    const reused = held.matching(&.{ .result_id = "4", .uri = "file:///b" }) orelse {
        return error.TestUnexpectedResult;
    };

    try std.testing.expectEqualSlices(Encoded, data[0..1], reused);

    const narrow_capacity: Cache.Capacity = .{
        .open_count_max = 1,
        .token_count_max = 2,
        .uri_bytes_max = 4,
    };

    var narrow = try Cache.init(gpa, narrow_capacity);
    defer narrow.deinit(gpa);

    try std.testing.expectEqual(@as(u64, 1), narrow.remember("file:///long", data[0..2]));
    try std.testing.expect(narrow.matching(&.{ .result_id = "1", .uri = "file:///long" }) == null);
}

test "two sets that differ name one run" {
    const same = [_]Encoded{
        test_encoded(.{ .line = 0, .start = 0 }),
        test_encoded(.{ .line = 1, .start = 0 }),
    };

    try std.testing.expectEqual(@as(?Edit, null), edit_of(&.{ .after = &same, .before = &same }));

    const before = [_]Encoded{
        test_encoded(.{ .line = 0, .start = 0 }),
        test_encoded(.{ .line = 1, .start = 0 }),
        test_encoded(.{ .line = 2, .start = 0 }),
    };

    const after = [_]Encoded{
        test_encoded(.{ .line = 0, .start = 0 }),
        test_encoded(.{ .line = 1, .start = 5 }),
        test_encoded(.{ .line = 2, .start = 0 }),
    };

    try std.testing.expectEqual(
        @as(?Edit, .{ .delete_count = 5, .inserted_end = 2, .inserted_start = 1, .start = 5 }),
        edit_of(&.{ .after = &after, .before = &before }),
    );

    try std.testing.expectEqual(
        @as(?Edit, .{ .delete_count = 0, .inserted_end = 2, .inserted_start = 1, .start = 5 }),
        edit_of(&.{ .after = before[0..2], .before = before[0..1] }),
    );

    try std.testing.expectEqual(
        @as(?Edit, .{ .delete_count = 5, .inserted_end = 1, .inserted_start = 1, .start = 5 }),
        edit_of(&.{ .after = before[0..1], .before = before[0..2] }),
    );
}

test "an id spells itself in decimal" {
    try std.testing.expect(spells(1, "1"));
    try std.testing.expect(spells(0, "0"));
    try std.testing.expect(spells(1_234, "1234"));
    try std.testing.expect(!spells(12, "1"));
    try std.testing.expect(!spells(1, "01"));
}

test "tokens encode as deltas and handle multi line spans" {
    const gpa = std.testing.allocator;
    const source = "x = \"\"\"one\ntwo\"\"\" + y\n";
    var index = try LineIndex.init(gpa, 8);
    defer index.deinit(gpa);

    var out = try bounded.ArrayType(Encoded).init(gpa, 8);
    defer out.deinit(gpa);

    try index.build(source);

    const tokens = [_]Token{
        test_token(.{ .end = 1, .kind = 1, .modifiers = 0, .start = 0 }),
        test_token(.{ .end = 17, .kind = 2, .modifiers = 1, .start = 4 }),
        test_token(.{ .end = 21, .kind = 3, .modifiers = 0, .start = 20 }),
    };

    try encode(&tokens, &index, source, &out, .{ .encoding = .utf16, .multiline = false });

    const expected_split = [_]Encoded{
        .{ .delta_line = 0, .delta_start = 0, .kind = 1, .length = 1, .modifiers = 0 },
        .{ .delta_line = 0, .delta_start = 4, .kind = 2, .length = 6, .modifiers = 1 },
        .{ .delta_line = 1, .delta_start = 0, .kind = 2, .length = 6, .modifiers = 1 },
        .{ .delta_line = 0, .delta_start = 9, .kind = 3, .length = 1, .modifiers = 0 },
    };

    try std.testing.expectEqualSlices(Encoded, &expected_split, out.const_slice());

    try encode(&tokens, &index, source, &out, .{ .encoding = .utf16, .multiline = true });

    const expected_whole = [_]Encoded{
        .{ .delta_line = 0, .delta_start = 0, .kind = 1, .length = 1, .modifiers = 0 },
        .{ .delta_line = 0, .delta_start = 4, .kind = 2, .length = 13, .modifiers = 1 },
        .{ .delta_line = 1, .delta_start = 9, .kind = 3, .length = 1, .modifiers = 0 },
    };

    try std.testing.expectEqualSlices(Encoded, &expected_whole, out.const_slice());

    var narrow = try bounded.ArrayType(Encoded).init(gpa, 2);
    defer narrow.deinit(gpa);

    const narrow_result = encode(
        &tokens,
        &index,
        source,
        &narrow,
        .{ .encoding = .utf16, .multiline = false },
    );

    try std.testing.expectError(error.Overflow, narrow_result);
    try std.testing.expectEqual(@as(u32, 2), narrow.count());
}

test "multi line encoding handles empty lines crlf and unicode widths" {
    const gpa = std.testing.allocator;
    const blank_source = "/* a\n\n b */\nz";
    var index = try LineIndex.init(gpa, 8);
    defer index.deinit(gpa);

    var out = try bounded.ArrayType(Encoded).init(gpa, 8);
    defer out.deinit(gpa);

    try index.build(blank_source);

    const blank_tokens = [_]Token{
        test_token(.{ .end = 11, .kind = 5, .modifiers = 0, .start = 0 }),
        test_token(.{ .end = 13, .kind = 6, .modifiers = 0, .start = 12 }),
    };

    try encode(
        &blank_tokens,
        &index,
        blank_source,
        &out,
        .{ .encoding = .utf16, .multiline = false },
    );

    const expected_blank = [_]Encoded{
        .{ .delta_line = 0, .delta_start = 0, .kind = 5, .length = 4, .modifiers = 0 },
        .{ .delta_line = 2, .delta_start = 0, .kind = 5, .length = 5, .modifiers = 0 },
        .{ .delta_line = 1, .delta_start = 0, .kind = 6, .length = 1, .modifiers = 0 },
    };

    try std.testing.expectEqualSlices(Encoded, &expected_blank, out.const_slice());

    try encode(
        &blank_tokens,
        &index,
        blank_source,
        &out,
        .{ .encoding = .utf16, .multiline = true },
    );

    const expected_blank_whole = [_]Encoded{
        .{ .delta_line = 0, .delta_start = 0, .kind = 5, .length = 11, .modifiers = 0 },
        .{ .delta_line = 3, .delta_start = 0, .kind = 6, .length = 1, .modifiers = 0 },
    };

    try std.testing.expectEqualSlices(Encoded, &expected_blank_whole, out.const_slice());

    const wide_source = "a\u{1F600}\r\n\u{1F600}b";

    try index.build(wide_source);

    const wide_tokens = [_]Token{
        test_token(.{ .end = @intCast(wide_source.len), .kind = 2, .modifiers = 0, .start = 0 }),
    };

    try encode(
        &wide_tokens,
        &index,
        wide_source,
        &out,
        .{ .encoding = .utf16, .multiline = false },
    );

    const expected_utf16_split = [_]Encoded{
        .{ .delta_line = 0, .delta_start = 0, .kind = 2, .length = 3, .modifiers = 0 },
        .{ .delta_line = 1, .delta_start = 0, .kind = 2, .length = 3, .modifiers = 0 },
    };

    try std.testing.expectEqualSlices(Encoded, &expected_utf16_split, out.const_slice());

    try encode(
        &wide_tokens,
        &index,
        wide_source,
        &out,
        .{ .encoding = .utf16, .multiline = true },
    );

    try std.testing.expectEqual(@as(u32, 1), out.count());
    try std.testing.expectEqual(@as(u32, 8), out.get(0).length);

    try encode(
        &wide_tokens,
        &index,
        wide_source,
        &out,
        .{ .encoding = .utf8, .multiline = true },
    );

    try std.testing.expectEqual(@as(u32, @intCast(wide_source.len)), out.get(0).length);

    try encode(
        &wide_tokens,
        &index,
        wide_source,
        &out,
        .{ .encoding = .utf32, .multiline = true },
    );

    try std.testing.expectEqual(@as(u32, 6), out.get(0).length);
}

test "a normalised table is sorted deduplicated and cut around overlapping spans" {
    const gpa = std.testing.allocator;
    var out = try bounded.ArrayType(Token).init(gpa, 16);
    defer out.deinit(gpa);

    var scratch = try bounded.ArrayType(Token).init(gpa, 16);
    defer scratch.deinit(gpa);

    out.push(test_token(.{ .end = 10, .kind = 1, .modifiers = 0, .start = 0 }));
    out.push(test_token(.{ .end = 4, .kind = 2, .modifiers = 0, .start = 2 }));
    out.push(test_token(.{ .end = 6, .kind = 9, .modifiers = 0, .start = 6 }));
    out.push(test_token(.{ .end = 4, .kind = 2, .modifiers = 1, .start = 2 }));
    out.push(test_token(.{ .end = 12, .kind = 3, .modifiers = 0, .start = 8 }));

    try normalised(.{ .out = &out, .scratch = &scratch });

    const expected = [_][3]u32{ .{ 0, 2, 1 }, .{ 2, 4, 2 }, .{ 4, 8, 1 }, .{ 8, 12, 3 } };

    try std.testing.expectEqual(expected.len, out.count());

    for (expected, out.const_slice()) |want, token| {
        const held = [3]u32{ token.span.offset, token.span.end(), token.kind };

        try std.testing.expectEqual(want, held);
    }

    try std.testing.expectEqual(@as(u32, 1), out.get(1).modifiers);
}

test "partial overlaps produce strictly disjoint spans matching byte coverage oracle" {
    const gpa = std.testing.allocator;
    var out = try bounded.ArrayType(Token).init(gpa, 32);
    defer out.deinit(gpa);

    var scratch = try bounded.ArrayType(Token).init(gpa, 32);
    defer scratch.deinit(gpa);

    const cases = [_][]const TestToken{
        &.{
            .{ .end = 10, .kind = 1, .modifiers = 0, .start = 0 },
            .{ .end = 15, .kind = 2, .modifiers = 0, .start = 5 },
        },
        &.{
            .{ .end = 10, .kind = 1, .modifiers = 0, .start = 0 },
            .{ .end = 12, .kind = 2, .modifiers = 0, .start = 3 },
            .{ .end = 8, .kind = 3, .modifiers = 0, .start = 5 },
        },
        &.{
            .{ .end = 10, .kind = 1, .modifiers = 0, .start = 0 },
            .{ .end = 8, .kind = 2, .modifiers = 0, .start = 2 },
            .{ .end = 12, .kind = 3, .modifiers = 0, .start = 5 },
        },
        &.{
            .{ .end = 10, .kind = 1, .modifiers = 0, .start = 0 },
            .{ .end = 6, .kind = 2, .modifiers = 0, .start = 2 },
            .{ .end = 8, .kind = 3, .modifiers = 0, .start = 4 },
        },
        &.{
            .{ .end = 10, .kind = 1, .modifiers = 0, .start = 0 },
            .{ .end = 4, .kind = 2, .modifiers = 0, .start = 0 },
            .{ .end = 14, .kind = 3, .modifiers = 0, .start = 6 },
        },
    };

    for (cases) |case| {
        out.clear();

        var reference_sorted: [8]Token = undefined;

        for (case, 0..) |given, index| {
            const token = test_token(given);

            out.push(token);
            reference_sorted[index] = token;
        }

        std.mem.sortUnstable(Token, reference_sorted[0..case.len], {}, less_by_start_then_widest);

        try normalised(.{ .out = &out, .scratch = &scratch });

        var expected_kind: [20]?u32 = @splat(null);

        for (reference_sorted[0..case.len]) |token| {
            for (token.span.offset..token.span.end()) |byte| expected_kind[byte] = token.kind;
        }

        var actual_kind: [20]?u32 = @splat(null);
        var end_previous: u32 = 0;

        for (out.const_slice()) |token| {
            try std.testing.expect(token.span.length > 0);
            try std.testing.expect(token.span.offset >= end_previous);

            for (token.span.offset..token.span.end()) |byte| {
                try std.testing.expectEqual(@as(?u32, null), actual_kind[byte]);

                actual_kind[byte] = token.kind;
            }

            end_previous = token.span.end();
        }

        try std.testing.expectEqualSlices(?u32, &expected_kind, &actual_kind);
    }
}

test "normalised partial overlaps encode without shared characters" {
    const gpa = std.testing.allocator;
    const source = "0123456789abcde";
    var index = try LineIndex.init(gpa, 8);
    defer index.deinit(gpa);

    try index.build(source);

    var raw = try bounded.ArrayType(Token).init(gpa, 8);
    defer raw.deinit(gpa);

    var scratch = try bounded.ArrayType(Token).init(gpa, 8);
    defer scratch.deinit(gpa);

    var encoded = try bounded.ArrayType(Encoded).init(gpa, 8);
    defer encoded.deinit(gpa);

    raw.push(test_token(.{ .end = 10, .kind = 1, .modifiers = 0, .start = 0 }));
    raw.push(test_token(.{ .end = 15, .kind = 2, .modifiers = 0, .start = 5 }));

    try normalised(.{ .out = &raw, .scratch = &scratch });
    try encode(
        raw.const_slice(),
        &index,
        source,
        &encoded,
        .{ .encoding = .utf16, .multiline = false },
    );

    const expected = [_]Encoded{
        .{ .delta_line = 0, .delta_start = 0, .kind = 1, .length = 5, .modifiers = 0 },
        .{ .delta_line = 0, .delta_start = 5, .kind = 2, .length = 10, .modifiers = 0 },
    };

    try std.testing.expectEqualSlices(Encoded, &expected, encoded.const_slice());

    var line: u32 = 0;
    var column: u32 = 0;
    var covered_end: u32 = 0;

    for (encoded.const_slice()) |item| {
        if (item.delta_line > 0) {
            line += item.delta_line;
            column = item.delta_start;
        } else {
            column += item.delta_start;
        }

        try std.testing.expectEqual(@as(u32, 0), line);
        try std.testing.expect(column >= covered_end);
        try std.testing.expect(item.length > 0);

        covered_end = column + item.length;
    }

    try std.testing.expectEqual(@as(u32, 15), covered_end);
}

test "a table that outgrows its scratch reports the loss" {
    const gpa = std.testing.allocator;
    var out = try bounded.ArrayType(Token).init(gpa, 4);
    defer out.deinit(gpa);

    var scratch = try bounded.ArrayType(Token).init(gpa, 2);
    defer scratch.deinit(gpa);

    out.push(test_token(.{ .end = 10, .kind = 1, .modifiers = 0, .start = 0 }));
    out.push(test_token(.{ .end = 4, .kind = 2, .modifiers = 0, .start = 2 }));
    out.push(test_token(.{ .end = 8, .kind = 3, .modifiers = 0, .start = 6 }));

    try std.testing.expectError(error.Overflow, normalised(.{ .out = &out, .scratch = &scratch }));
    try std.testing.expectEqual(@as(u32, 2), out.count());
}

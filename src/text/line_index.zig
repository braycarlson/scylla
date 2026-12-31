const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Random = @import("../testing/random.zig");
const Span = @import("../stdx.zig").bounded.Span;
const scan = @import("scan.zig");

pub const LineIndex = struct {
    starts: ArrayType(u32),

    pub const CapacityError = error{Truncated};

    pub const Cursor = struct {
        encoding: Encoding,
        offset: u32,
        point: Point,

        pub fn init(encoding: Encoding) Cursor {
            return .{ .encoding = encoding, .offset = 0, .point = .{ .line = 0, .character = 0 } };
        }

        pub fn point_clamped(
            cursor: *Cursor,
            index: *const LineIndex,
            source: []const u8,
            offset: u32,
        ) Point {
            assert(source.len <= std.math.maxInt(u32));
            assert(cursor.offset <= source.len);

            const at: u32 = @intCast(@min(offset, source.len));
            const line = index.line_of(at);
            const span = index.line_span(line, source);
            const end = std.math.clamp(at, span.offset, span.end());
            const is_ahead = cursor.offset >= span.offset and cursor.offset <= end;
            const is_reached = is_ahead and cursor.point.line == line;
            const start = if (is_reached) cursor.offset else span.offset;
            const base = if (is_reached) cursor.point.character else 0;
            const character = base + cursor.encoding.count(source[start..end]);
            const point: Point = .{ .line = line, .character = character };
            const is_split = end < source.len and is_continuation(source[end]);

            if (!is_split) {
                cursor.offset = end;
                cursor.point = point;
            }

            assert(character <= end - span.offset);

            return point;
        }
    };

    pub const Encoding = enum {
        utf16,
        utf32,
        utf8,

        pub fn count(encoding: Encoding, text: []const u8) u32 {
            assert(text.len <= std.math.maxInt(u32));

            var units: u32 = 0;
            var offset: usize = 0;

            while (offset < text.len) {
                if (std.ascii.isAscii(text[offset])) {
                    const length = ascii_length(text[offset..]);

                    units += length;
                    offset += length;
                } else {
                    const character_bytes = character_length(text, offset);

                    assert(character_bytes <= text.len - offset);

                    units += encoding.width(character_bytes);
                    offset += character_bytes;
                }
            }

            assert(offset == text.len);
            assert(units <= text.len);

            return units;
        }

        pub fn name(encoding: Encoding) []const u8 {
            const result: []const u8 = switch (encoding) {
                .utf16 => "utf-16",
                .utf32 => "utf-32",
                .utf8 => "utf-8",
            };

            assert(std.mem.startsWith(u8, result, "utf-"));

            return result;
        }

        pub fn of(text: []const u8) ?Encoding {
            assert(text.len <= std.math.maxInt(u32));

            const names = std.StaticStringMap(Encoding).initComptime(.{
                .{ "utf-16", .utf16 },
                .{ "utf-32", .utf32 },
                .{ "utf-8", .utf8 },
            });

            const found = names.get(text);

            if (found) |held| assert(std.mem.eql(u8, held.name(), text));

            return found;
        }

        pub fn width(encoding: Encoding, character_bytes: u32) u32 {
            assert(character_bytes >= 1);
            assert(character_bytes <= 4);

            return switch (encoding) {
                .utf16 => if (character_bytes == 4) 2 else 1,
                .utf32 => 1,
                .utf8 => character_bytes,
            };
        }
    };

    pub const Plan = struct {
        added: u32,
        first: u32,
        last: u32,
        prefix_break: bool,
        suffix_newline: bool,
    };

    pub const Point = struct {
        line: u32,
        character: u32,
    };

    pub const Range = struct {
        start: Point,
        end: Point,
    };

    pub fn init(gpa: std.mem.Allocator, line_count_max: u32) std.mem.Allocator.Error!LineIndex {
        assert(line_count_max > 0);

        var index: LineIndex = .{ .starts = try .init(gpa, line_count_max) };

        index.clear();

        assert(index.count() == 1);
        assert(index.capacity() == line_count_max);

        return index;
    }

    pub fn deinit(index: *LineIndex, gpa: std.mem.Allocator) void {
        assert(index.starts.capacity() > 0);
        assert(index.starts.get(0) == 0);

        index.starts.deinit(gpa);
        index.* = undefined;
    }

    pub fn build(index: *LineIndex, source: []const u8) CapacityError!void {
        assert(source.len <= std.math.maxInt(u32));

        index.clear();

        for (0..source.len) |offset| {
            if (!is_line_break_at(source, offset)) continue;

            if (index.starts.full()) {
                index.clear();

                return error.Truncated;
            }

            index.starts.push(@intCast(offset + 1));
        }

        assert(index.count() > 0);
        assert(index.starts.get(0) == 0);
    }

    pub fn line_count_of(source: []const u8) u64 {
        assert(source.len <= std.math.maxInt(u32));

        var total: u64 = 1;

        for (0..source.len) |offset| {
            if (is_line_break_at(source, offset)) total += 1;
        }

        assert(total <= source.len + 1);

        return total;
    }

    pub fn capacity(index: *const LineIndex) u32 {
        assert(index.starts.count() <= index.starts.capacity());

        return index.starts.capacity();
    }

    pub fn clear(index: *LineIndex) void {
        index.starts.clear();
        index.starts.push(0);

        assert(index.count() == 1);
    }

    pub fn count(index: *const LineIndex) u32 {
        const line_count = index.starts.count();

        assert(line_count > 0);
        assert(line_count <= index.starts.capacity());

        return line_count;
    }

    pub fn line_end(index: *const LineIndex, line: u32, source: []const u8) u32 {
        assert(line < index.count());
        assert(source.len <= std.math.maxInt(u32));

        if (line + 1 < index.count()) {
            assert(index.starts.get(line + 1) <= source.len);

            return index.starts.get(line + 1);
        }

        assert(line + 1 == index.count());

        return @intCast(source.len);
    }

    pub fn line_of(index: *const LineIndex, offset: u32) u32 {
        assert(offset < std.math.maxInt(u32));

        const starts = index.starts.const_slice();
        const after = std.sort.partitionPoint(u32, starts, offset, starts_at_or_before);

        assert(after > 0);
        assert(after <= starts.len);

        const line: u32 = @intCast(after - 1);

        assert(index.starts.get(line) <= offset);

        return line;
    }

    pub fn line_start(index: *const LineIndex, line: u32) u32 {
        assert(line < index.count());

        const start = index.starts.get(line);

        assert(start <= index.starts.get(index.count() - 1));

        return start;
    }

    fn line_start_after_mark(index: *const LineIndex, line: u32, source: []const u8) u32 {
        assert(line < index.count());
        assert(source.len <= std.math.maxInt(u32));

        const start = index.starts.get(line);
        if (line > 0) return start;

        assert(start == 0);

        return start + scan.mark_width(source);
    }

    pub fn line_span(index: *const LineIndex, line: u32, source: []const u8) Span {
        assert(line < index.count());
        assert(source.len <= std.math.maxInt(u32));

        const start = index.line_start_after_mark(line, source);

        const end: u32 = if (line + 1 < index.count())
            terminator_start(source, .{
                .newline = index.starts.get(line + 1) - 1,
                .start = start,
            })
        else
            @intCast(source.len);

        assert(start <= end);
        assert(end <= source.len);

        return Span.between(.{ .start = start, .stop = end });
    }

    pub fn line_span_terminated(index: *const LineIndex, line: u32, source: []const u8) Span {
        assert(line < index.count());
        assert(source.len <= std.math.maxInt(u32));

        const start = index.line_start_after_mark(line, source);

        const end: u32 = if (line + 1 < index.count())
            index.starts.get(line + 1)
        else
            @intCast(source.len);

        assert(start <= end);
        assert(end <= source.len);

        return Span.between(.{ .start = start, .stop = end });
    }

    fn terminator_of(index: *const LineIndex, line: u32, source: []const u8) []const u8 {
        assert(line < index.count());
        assert(source.len <= std.math.maxInt(u32));

        const span = index.line_span(line, source);
        const terminated = index.line_span_terminated(line, source);

        assert(span.end() <= terminated.end());

        const result = source[span.end()..terminated.end()];

        assert(result.len <= 2);

        return result;
    }

    pub fn spliced_line_count(
        index: *const LineIndex,
        replaced: Span,
        options: *const struct { inserted: []const u8, source: []const u8 },
    ) u64 {
        assert(options.source.len <= std.math.maxInt(u32));
        assert(replaced.length <= std.math.maxInt(u32) - replaced.offset);
        assert(replaced.end() <= options.source.len);
        assert(options.inserted.len <= std.math.maxInt(u32));

        return index.splice_metrics(replaced, &.{
            .inserted = options.inserted,
            .source = options.source,
        }).line_count;
    }

    pub fn splice_plan(
        index: *const LineIndex,
        replaced: Span,
        options: *const struct { inserted: []const u8, source: []const u8 },
    ) ?Plan {
        assert(options.source.len <= std.math.maxInt(u32));
        assert(replaced.length <= std.math.maxInt(u32) - replaced.offset);
        assert(replaced.end() <= options.source.len);
        assert(options.inserted.len <= std.math.maxInt(u32));

        const metrics = index.splice_metrics(replaced, &.{
            .inserted = options.inserted,
            .source = options.source,
        });

        if (metrics.line_count > index.capacity()) return null;
        return metrics.plan;
    }

    fn splice_metrics(
        index: *const LineIndex,
        replaced: Span,
        options: *const struct { inserted: []const u8, source: []const u8 },
    ) SpliceMetrics {
        assert(options.source.len <= std.math.maxInt(u32));
        assert(replaced.end() <= options.source.len);
        assert(options.inserted.len <= std.math.maxInt(u32));

        const start = replaced.offset;
        const end = replaced.end();
        const starts = index.starts.const_slice();
        const prefix_cr = start > 0 and options.source[start - 1] == '\r';
        const suffix_newline = scan.byte_at(options.source, end) == '\n';

        const first = if (prefix_cr)
            std.sort.partitionPoint(u32, starts, start, starts_strictly_before)
        else
            std.sort.partitionPoint(u32, starts, start, starts_at_or_before);

        const last = std.sort.partitionPoint(u32, starts, end, starts_at_or_before);

        const after_prefix_newline = if (options.inserted.len > 0)
            options.inserted[0] == '\n'
        else
            suffix_newline;

        const prefix_break = prefix_cr and !after_prefix_newline;

        const added: u32 = @as(u32, @intFromBool(prefix_break)) +
            inserted_break_count(options.inserted, suffix_newline);

        assert(first <= last);
        assert(first > 0);
        assert(last <= index.count());

        const line_count: u64 = @as(u64, first) + added + (index.count() - last);

        return .{
            .line_count = line_count,
            .plan = .{
                .added = added,
                .first = @intCast(first),
                .last = @intCast(last),
                .prefix_break = prefix_break,
                .suffix_newline = suffix_newline,
            },
        };
    }

    pub fn splice_apply(
        index: *LineIndex,
        replaced: Span,
        inserted: []const u8,
        plan: *const Plan,
    ) void {
        assert(replaced.length <= std.math.maxInt(u32) - replaced.offset);
        assert(inserted.len <= std.math.maxInt(u32));

        const start = replaced.offset;
        const end = replaced.end();

        assert(start <= end);
        assert(plan.first <= plan.last);
        assert(plan.first > 0);

        const delta = @as(i64, @intCast(inserted.len)) - @as(i64, end - start);

        index.starts.shift_tail(.{ .from = plan.last, .to = plan.first + plan.added });

        var cursor = plan.first;

        if (plan.prefix_break) {
            index.starts.buffer[cursor] = start;
            cursor += 1;
        }

        for (0..inserted.len) |position| {
            if (!inserted_breaks_at(inserted, position, plan.suffix_newline)) continue;

            index.starts.buffer[cursor] = start + @as(u32, @intCast(position)) + 1;
            cursor += 1;
        }

        assert(cursor == plan.first + plan.added);

        for (index.starts.slice()[cursor..]) |*offset| {
            offset.* = @intCast(@as(i64, offset.*) + delta);
        }

        assert(index.starts.get(0) == 0);
    }

    fn offset_clamped(
        index: *const LineIndex,
        source: []const u8,
        position: Point,
        encoding: Encoding,
    ) u32 {
        assert(source.len <= std.math.maxInt(u32));

        const line = @min(position.line, index.count() - 1);
        const span = index.line_span(line, source);
        const text = source[span.offset..span.end()];
        var offset = span.offset;
        var units: u32 = 0;
        var cursor: usize = 0;

        assert(line < index.count());

        while (cursor < text.len) {
            if (units >= position.character) break;

            const character_bytes = character_length(text, cursor);

            units += encoding.width(character_bytes);
            offset += character_bytes;
            cursor += character_bytes;
        }

        assert(offset >= span.offset);
        assert(offset <= span.end());
        assert(cursor <= text.len);

        const length: u32 = @intCast(source.len);
        return @min(offset, length);
    }

    pub fn point_clamped(
        index: *const LineIndex,
        source: []const u8,
        offset: u32,
        encoding: Encoding,
    ) Point {
        assert(source.len <= std.math.maxInt(u32));
        assert(offset < std.math.maxInt(u32));

        const at: u32 = @intCast(@min(offset, source.len));
        const line = index.line_of(at);
        const span = index.line_span(line, source);
        const end = std.math.clamp(at, span.offset, span.end());
        const held = source[span.offset..end];
        const character = encoding.count(held);

        assert(line < index.count());
        assert(character <= held.len);

        return .{ .line = line, .character = character };
    }

    pub fn offset_of(
        index: *const LineIndex,
        source: []const u8,
        position: Point,
        encoding: Encoding,
    ) ?u32 {
        if (position.line >= index.count()) return null;
        assert(source.len <= std.math.maxInt(u32));

        const span = index.line_span(position.line, source);
        const text = slice_of(source, .{ .end = span.end(), .start = span.offset });
        var units: u32 = 0;
        var cursor: u32 = 0;

        while (cursor < text.len) {
            if (units == position.character) {
                assert(span.offset + cursor <= span.end());

                return span.offset + cursor;
            }

            if (units > position.character) return null;

            const character_bytes = character_length(text, cursor);

            units += encoding.width(character_bytes);
            cursor += character_bytes;
        }

        assert(cursor == text.len);
        assert(units <= text.len);

        if (units > position.character) return null;
        return span.end();
    }

    pub fn point_of(
        index: *const LineIndex,
        source: []const u8,
        offset: u32,
        encoding: Encoding,
    ) Point {
        assert(offset <= source.len);

        const line = index.line_of(offset);
        const span = index.line_span(line, source);

        if (offset <= span.offset) {
            if (offset < span.offset) assert(line == 0);

            return .{ .line = line, .character = 0 };
        }

        const end = @min(offset, span.end());
        const character = encoding.count(slice_of(source, .{ .end = end, .start = span.offset }));

        assert(character <= end - span.offset);

        return .{ .line = line, .character = character };
    }

    fn push(index: *LineIndex, start: u32) CapacityError!void {
        if (index.starts.full()) return error.Truncated;
        assert(start < std.math.maxInt(u32));

        index.starts.push(start);
    }

    pub fn range_of(
        index: *const LineIndex,
        source: []const u8,
        span: Span,
        encoding: Encoding,
    ) Range {
        assert(source.len <= std.math.maxInt(u32));
        assert(span.length <= std.math.maxInt(u32) - span.offset);

        const range: Range = .{
            .start = index.point_clamped(source, span.offset, encoding),
            .end = index.point_clamped(source, span.end(), encoding),
        };

        assert(range.start.line <= range.end.line);

        return range;
    }

    fn shift_tail(index: *LineIndex, shift: ArrayType(u32).Shift) CapacityError!void {
        assert(shift.from <= index.count());
        assert(shift.to < std.math.maxInt(u32));

        if (shift.to + (index.count() - shift.from) > index.capacity()) return error.Truncated;

        index.starts.shift_tail(shift);
    }

    pub fn span_of(
        index: *const LineIndex,
        source: []const u8,
        range: Range,
        encoding: Encoding,
    ) Span {
        assert(source.len <= std.math.maxInt(u32));

        const first = index.offset_clamped(source, range.start, encoding);
        const second = index.offset_clamped(source, range.end, encoding);

        assert(first <= source.len);
        assert(second <= source.len);

        return Span.between(.{ .start = @min(first, second), .stop = @max(first, second) });
    }

    pub fn validate(index: *const LineIndex, length: u32) void {
        assert(index.count() > 0);
        assert(index.starts.get(0) == 0);
        assert(index.starts.get(index.count() - 1) <= length);
    }
};

const SpliceMetrics = struct {
    line_count: u64,
    plan: LineIndex.Plan,
};

const ByteBounds = struct {
    end: u32,
    start: u32,
};

const LineBreak = struct {
    newline: u32,
    start: u32,
};

const ascii_block_bytes: u32 = 32;

fn starts_at_or_before(offset: u32, start: u32) bool {
    return start <= offset;
}

fn starts_strictly_before(offset: u32, start: u32) bool {
    return start < offset;
}

fn is_line_break_at(source: []const u8, offset: usize) bool {
    assert(offset < source.len);

    const byte = source[offset];
    if (byte == '\n') return true;
    if (byte != '\r') return false;
    if (offset + 1 == source.len) return true;
    return source[offset + 1] != '\n';
}

fn inserted_breaks_at(inserted: []const u8, offset: usize, suffix_newline: bool) bool {
    assert(offset < inserted.len);

    const byte = inserted[offset];
    if (byte == '\n') return true;
    if (byte != '\r') return false;
    if (offset + 1 < inserted.len) return inserted[offset + 1] != '\n';
    return !suffix_newline;
}

fn inserted_break_count(inserted: []const u8, suffix_newline: bool) u32 {
    assert(inserted.len <= std.math.maxInt(u32));

    var added: u32 = 0;

    for (0..inserted.len) |offset| {
        if (inserted_breaks_at(inserted, offset, suffix_newline)) added += 1;
    }

    assert(added <= inserted.len);

    return added;
}

fn ascii_length(text: []const u8) u32 {
    assert(text.len > 0);
    assert(std.ascii.isAscii(text[0]));

    var length: usize = 0;

    for (0..@divFloor(text.len, ascii_block_bytes)) |_| {
        const block: @Vector(ascii_block_bytes, u8) = text[length..][0..ascii_block_bytes].*;
        if (!std.ascii.isAscii(@reduce(.Or, block))) break;

        length += ascii_block_bytes;
    }

    for (text[length..]) |byte| {
        if (!std.ascii.isAscii(byte)) break;

        length += 1;
    }

    assert(length > 0);
    assert(length <= text.len);

    return @intCast(length);
}

fn character_length(text: []const u8, offset: usize) u32 {
    assert(offset < text.len);

    const rest = text[offset..];
    const result = sequence_length(rest);

    assert(result >= 1);
    assert(result <= 4);
    assert(result <= rest.len);

    return result;
}

fn sequence_length(rest: []const u8) u32 {
    assert(rest.len > 0);

    return switch (rest[0]) {
        0x00...0x7f => 1,
        0xc2...0xdf => sequence_two_length(rest),
        0xe0...0xef => sequence_three_length(rest),
        0xf0...0xf4 => sequence_four_length(rest),
        else => 1,
    };
}

fn sequence_two_length(rest: []const u8) u32 {
    assert(rest.len > 0);
    assert(rest[0] >= 0xc2);
    assert(rest[0] <= 0xdf);

    if (rest.len < 2) return 1;
    if (is_continuation(rest[1])) return 2;
    return 1;
}

fn sequence_three_length(rest: []const u8) u32 {
    assert(rest.len > 0);
    assert(rest[0] >= 0xe0);
    assert(rest[0] <= 0xef);

    const second_min: u8 = if (rest[0] == 0xe0) 0xa0 else 0x80;
    const second_max: u8 = if (rest[0] == 0xed) 0x9f else 0xbf;

    if (rest.len < 2) return 1;
    if (rest[1] < second_min) return 1;
    if (rest[1] > second_max) return 1;
    if (rest.len < 3) return 2;
    if (is_continuation(rest[2])) return 3;
    return 2;
}

fn sequence_four_length(rest: []const u8) u32 {
    assert(rest.len > 0);
    assert(rest[0] >= 0xf0);
    assert(rest[0] <= 0xf4);

    const second_min: u8 = if (rest[0] == 0xf0) 0x90 else 0x80;
    const second_max: u8 = if (rest[0] == 0xf4) 0x8f else 0xbf;

    if (rest.len < 2) return 1;
    if (rest[1] < second_min) return 1;
    if (rest[1] > second_max) return 1;
    if (rest.len < 3) return 2;
    if (!is_continuation(rest[2])) return 2;
    if (rest.len < 4) return 3;
    if (is_continuation(rest[3])) return 4;
    return 3;
}

fn is_continuation(byte: u8) bool {
    return byte >= 0x80 and byte <= 0xbf;
}

fn terminator_start(source: []const u8, line_break: LineBreak) u32 {
    assert(line_break.newline >= line_break.start);
    assert(line_break.newline < source.len);
    assert(source[line_break.newline] == '\n' or source[line_break.newline] == '\r');

    if (source[line_break.newline] == '\n') {
        if (line_break.newline > line_break.start) {
            if (source[line_break.newline - 1] == '\r') {
                assert(line_break.newline - 1 >= line_break.start);

                return line_break.newline - 1;
            }
        }
    }

    return line_break.newline;
}

fn slice_of(source: []const u8, bounds: ByteBounds) []const u8 {
    assert(bounds.start <= bounds.end);
    assert(bounds.end <= source.len);

    const text = source[bounds.start..bounds.end];

    assert(std.unicode.utf8ValidateSlice(text));

    return text;
}

fn built(source: []const u8, line_count_max: u32) !LineIndex {
    assert(source.len <= std.math.maxInt(u32));
    assert(line_count_max < std.math.maxInt(u32));

    var index: LineIndex = try .init(std.testing.allocator, line_count_max);
    errdefer index.deinit(std.testing.allocator);

    try index.build(source);

    assert(index.count() == LineIndex.line_count_of(source));

    return index;
}

fn is_boundary(source: []const u8, offset: usize) bool {
    assert(offset <= source.len);

    if (offset == source.len) return true;
    return source[offset] & 0xc0 != 0x80;
}

test LineIndex {
    const gpa = std.testing.allocator;
    const source = "one\ntwo\nthree";
    var index: LineIndex = try .init(gpa, 8);
    defer index.deinit(gpa);

    try index.build(source);

    const point = index.point_of(source, 5, .utf16);

    try std.testing.expectEqual(3, index.count());
    try std.testing.expectEqual(1, index.line_of(5));
    try std.testing.expectEqualStrings("two", index.line_span(1, source).text(source));
    try std.testing.expectEqual(LineIndex.Point{ .line = 1, .character = 1 }, point);
}

test "an empty source carries one line" {
    var index = try built("", 64);
    defer index.deinit(std.testing.allocator);

    try std.testing.expectEqual(1, index.count());
    try std.testing.expectEqual(0, index.line_start(0));
    try std.testing.expectEqual(0, index.line_end(0, ""));
}

test "a line break opens the next line" {
    const source = "one\ntwo\nthree";
    var index = try built(source, 64);
    defer index.deinit(std.testing.allocator);

    try std.testing.expectEqual(3, index.count());
    try std.testing.expectEqual(0, index.line_start(0));
    try std.testing.expectEqual(4, index.line_start(1));
    try std.testing.expectEqual(8, index.line_start(2));
    try std.testing.expectEqual(8, index.line_end(1, source));
    try std.testing.expectEqual(13, index.line_end(2, source));
}

test "a trailing break opens an empty last line" {
    var index = try built("one\n", 64);
    defer index.deinit(std.testing.allocator);

    try std.testing.expectEqual(2, index.count());
    try std.testing.expectEqual(4, index.line_start(1));
    try std.testing.expectEqual(4, index.line_end(1, "one\n"));
}

test "an offset maps to its line and column" {
    const source = "one\ntwo\n";
    var index = try built(source, 64);
    defer index.deinit(std.testing.allocator);

    const expect = std.testing.expectEqual;

    try expect(LineIndex.Point{ .line = 0, .character = 0 }, index.point_of(source, 0, .utf8));
    try expect(LineIndex.Point{ .line = 1, .character = 0 }, index.point_of(source, 4, .utf8));
    try expect(LineIndex.Point{ .line = 1, .character = 2 }, index.point_of(source, 6, .utf8));
}

test "a clamped position stops at the line and the source" {
    const source = "one\ntwo\n";
    var index = try built(source, 64);
    defer index.deinit(std.testing.allocator);

    const inside: LineIndex.Point = .{ .line = 1, .character = 1 };
    const wide: LineIndex.Point = .{ .line = 1, .character = 99 };
    const below: LineIndex.Point = .{ .line = 99, .character = 0 };

    try std.testing.expectEqual(5, index.offset_clamped(source, inside, .utf8));
    try std.testing.expectEqual(7, index.offset_clamped(source, wide, .utf8));
    try std.testing.expectEqual(8, index.offset_clamped(source, below, .utf8));
    try std.testing.expectEqual(2, index.point_clamped(source, 99, .utf8).line);
}

test "utf thirty two counts one unit a character" {
    const source = "a\u{1F600}b\n";
    const after: u32 = "a\u{1F600}".len;
    var index = try built(source, 64);
    defer index.deinit(std.testing.allocator);

    try std.testing.expectEqual(2, index.point_clamped(source, after, .utf32).character);
    try std.testing.expectEqual(3, index.point_clamped(source, after, .utf16).character);
    try std.testing.expectEqual(5, index.point_clamped(source, after, .utf8).character);
    try std.testing.expectEqual(LineIndex.Encoding.utf32, LineIndex.Encoding.of("utf-32").?);
    try std.testing.expectEqual(null, LineIndex.Encoding.of("utf-7"));
}

test "a surrogate pair counts as two utf sixteen units" {
    const source = "a\u{1F600}b\n";
    const after: u32 = "a\u{1F600}".len;
    var index = try built(source, 64);
    defer index.deinit(std.testing.allocator);

    const expect = std.testing.expectEqual;

    try expect(LineIndex.Point{ .line = 0, .character = 3 }, index.point_of(source, after, .utf16));
    try expect(LineIndex.Point{ .line = 0, .character = 5 }, index.point_of(source, after, .utf8));
}

test "a position maps back to its offset" {
    const source = "one\na\u{1F600}b\nthree";
    var index = try built(source, 64);
    defer index.deinit(std.testing.allocator);

    for (0..source.len) |offset| {
        if (!is_boundary(source, offset)) continue;

        const position = index.point_of(source, @intCast(offset), .utf16);
        const back = index.offset_of(source, position, .utf16).?;

        try std.testing.expectEqual(offset, back);
    }
}

test "a position past the last line maps to nothing" {
    const source = "one\n";
    var index = try built(source, 64);
    defer index.deinit(std.testing.allocator);

    const below: LineIndex.Point = .{ .line = 9, .character = 0 };
    const wide: LineIndex.Point = .{ .line = 0, .character = 9 };

    try std.testing.expectEqual(null, index.offset_of(source, below, .utf8));
    try std.testing.expectEqual(@as(?u32, 3), index.offset_of(source, wide, .utf8));
}

test "a column at the line end maps to the break" {
    const source = "one\ntwo";
    var index = try built(source, 64);
    defer index.deinit(std.testing.allocator);

    const end: LineIndex.Point = .{ .line = 0, .character = 3 };

    try std.testing.expectEqual(3, index.offset_of(source, end, .utf8).?);
}

test "a source with more lines than the budget is refused" {
    var index: LineIndex = try .init(std.testing.allocator, 4);
    defer index.deinit(std.testing.allocator);

    try std.testing.expectError(error.Truncated, index.build("a\nb\nc\nd\ne\nf\n"));
    try std.testing.expectEqual(1, index.count());
}

test "byte soup maps every offset back to itself" {
    const pieces = [_][]const u8{ "a", "\n", "\u{1F600}", "\u{00e4}", " " };
    var random: Random = .init(0x2B99_2DDF_A232_49D6);
    var index: LineIndex = try .init(std.testing.allocator, 1_024);
    defer index.deinit(std.testing.allocator);

    var buffer: [128 * 4]u8 = undefined;

    for (0..256) |_| {
        const piece_count = random.below(128);
        var length: usize = 0;

        for (0..piece_count) |_| {
            const piece = pieces[random.below(pieces.len)];

            @memcpy(buffer[length..][0..piece.len], piece);
            length += piece.len;
        }

        const source = buffer[0..length];

        try index.build(source);

        for (0..source.len) |offset| {
            if (!is_boundary(source, offset)) continue;

            const position = index.point_of(source, @intCast(offset), .utf16);
            const back = index.offset_of(source, position, .utf16).?;

            try std.testing.expectEqual(offset, back);
        }
    }
}

test "an offset inside the last line still names it" {
    var index = try built("one\ntwo", 64);
    defer index.deinit(std.testing.allocator);

    try std.testing.expectEqual(1, index.line_of(6));
    try std.testing.expectEqual(0, index.line_of(0));
    try std.testing.expectEqual(0, index.line_of(3));
    try std.testing.expectEqual(1, index.line_of(4));
}

test "a line span leaves its terminator outside" {
    const source = "one\r\ntwo\nthree";
    var index = try built(source, 8);
    defer index.deinit(std.testing.allocator);

    try std.testing.expectEqual(3, index.count());
    try std.testing.expectEqualStrings("one", index.line_span(0, source).text(source));
    try std.testing.expectEqualStrings("two", index.line_span(1, source).text(source));
    try std.testing.expectEqualStrings("three", index.line_span(2, source).text(source));
    try std.testing.expectEqualStrings("\r\n", index.terminator_of(0, source));
    try std.testing.expectEqualStrings("\n", index.terminator_of(1, source));
    try std.testing.expectEqualStrings("", index.terminator_of(2, source));
    const terminated = index.line_span_terminated(0, source);

    try std.testing.expectEqualStrings("one\r\n", terminated.text(source));
}

test "a first line starts after a byte order mark" {
    const source = "\xef\xbb\xbfone\ntwo";
    var index = try built(source, 8);
    defer index.deinit(std.testing.allocator);

    try std.testing.expectEqual(3, index.line_start_after_mark(0, source));
    try std.testing.expectEqual(7, index.line_start_after_mark(1, source));
    try std.testing.expectEqualStrings("one", index.line_span(0, source).text(source));
}

test "a byte order mark adds no column on the first line in any encoding" {
    const expect = std.testing.expectEqual;
    const rust = "\xef\xbb\xbffn main() { let buf = 1; }\nlet next = 2;";
    var index = try built(rust, 8);
    defer index.deinit(std.testing.allocator);

    const buffer_offset: u32 = @intCast(std.mem.find(u8, rust, "buf").?);
    const offset_next: u32 = @intCast(std.mem.find(u8, rust, "next").?);

    for ([_]LineIndex.Encoding{ .utf8, .utf16, .utf32 }) |encoding| {
        try expect(LineIndex.Point{ .line = 0, .character = 0 }, index.point_of(rust, 0, encoding));
        try expect(LineIndex.Point{ .line = 0, .character = 0 }, index.point_of(rust, 2, encoding));
        try expect(LineIndex.Point{ .line = 0, .character = 0 }, index.point_of(rust, 3, encoding));

        try expect(
            LineIndex.Point{ .line = 0, .character = 16 },
            index.point_of(rust, buffer_offset, encoding),
        );

        try expect(
            LineIndex.Point{ .line = 0, .character = 16 },
            index.point_clamped(rust, buffer_offset, encoding),
        );

        try expect(
            LineIndex.Point{ .line = 0, .character = 0 },
            index.point_clamped(rust, 0, encoding),
        );

        try expect(
            LineIndex.Point{ .line = 1, .character = 4 },
            index.point_of(rust, offset_next, encoding),
        );

        try expect(
            @as(?u32, 3),
            index.offset_of(rust, .{ .line = 0, .character = 0 }, encoding),
        );

        try expect(
            @as(?u32, buffer_offset),
            index.offset_of(rust, .{ .line = 0, .character = 16 }, encoding),
        );

        try expect(
            @as(?u32, offset_next),
            index.offset_of(rust, .{ .line = 1, .character = 4 }, encoding),
        );

        const span = Span.between(.{ .start = buffer_offset, .stop = buffer_offset + 3 });
        const range = index.range_of(rust, span, encoding);

        try expect(LineIndex.Point{ .line = 0, .character = 16 }, range.start);
        try expect(LineIndex.Point{ .line = 0, .character = 19 }, range.end);
        try expect(span, index.span_of(rust, range, encoding));
    }

    const bare = "\xef\xbb\xbf";
    var bare_index = try built(bare, 4);
    defer bare_index.deinit(std.testing.allocator);

    try expect(LineIndex.Point{ .line = 0, .character = 0 }, bare_index.point_of(bare, 0, .utf32));
    try expect(LineIndex.Point{ .line = 0, .character = 0 }, bare_index.point_of(bare, 3, .utf32));

    try expect(
        @as(?u32, 3),
        bare_index.offset_of(bare, .{ .line = 0, .character = 0 }, .utf32),
    );

    try expect(
        @as(?u32, 3),
        bare_index.offset_of(bare, .{ .line = 0, .character = 1 }, .utf32),
    );

    const wide = "\xef\xbb\xbfa\u{1F600}b\nc";
    var wide_index = try built(wide, 4);
    defer wide_index.deinit(std.testing.allocator);

    for (3..wide.len) |offset| {
        if (!is_boundary(wide, offset)) continue;

        for ([_]LineIndex.Encoding{ .utf8, .utf16, .utf32 }) |encoding| {
            const point = wide_index.point_of(wide, @intCast(offset), encoding);
            const back = wide_index.offset_of(wide, point, encoding).?;

            try expect(offset, back);
        }
    }
}

test "a splice patches the index the way a rebuild would" {
    const source = "one\ntwo\nthree\n";
    const inserted = "a\nb\n";
    var index = try built(source, 16);
    defer index.deinit(std.testing.allocator);

    const plan = index.splice_plan(Span.between(.{ .start = 4, .stop = 8 }), &.{
        .inserted = inserted,
        .source = source,
    }).?;

    index.splice_apply(Span.between(.{ .start = 4, .stop = 8 }), inserted, &plan);

    var rebuilt = try built(source[0..4] ++ inserted ++ source[8..], 16);
    defer rebuilt.deinit(std.testing.allocator);

    try std.testing.expectEqual(rebuilt.count(), index.count());

    for (0..index.count()) |position| {
        const line: u32 = @intCast(position);

        try std.testing.expectEqual(rebuilt.line_start(line), index.line_start(line));
    }
}

test "a span maps to a range and back" {
    const source = "one\ntwo\nthree";
    var index = try built(source, 64);
    defer index.deinit(std.testing.allocator);

    const range = index.range_of(source, Span.between(.{ .start = 4, .stop = 7 }), .utf16);

    try std.testing.expectEqual(LineIndex.Point{ .line = 1, .character = 0 }, range.start);
    try std.testing.expectEqual(LineIndex.Point{ .line = 1, .character = 3 }, range.end);
    try std.testing.expectEqual(
        Span.between(.{
            .start = 4,
            .stop = 7,
        }),
        index.span_of(
            source,
            range,
            .utf16,
        ),
    );
}

test "a reversed range reads as the span between its ends" {
    const source = "one\ntwo\nthree";
    var index = try built(source, 64);
    defer index.deinit(std.testing.allocator);

    const reversed: LineIndex.Range = .{
        .start = .{ .line = 1, .character = 2 },
        .end = .{ .line = 0, .character = 0 },
    };

    try std.testing.expectEqual(
        Span.between(.{
            .start = 0,
            .stop = 6,
        }),
        index.span_of(
            source,
            reversed,
            .utf16,
        ),
    );

    const past: LineIndex.Range = .{
        .start = .{ .line = 2, .character = 99 },
        .end = .{ .line = 99, .character = 99 },
    };

    try std.testing.expectEqual(
        Span.between(.{
            .start = 13,
            .stop = 13,
        }),
        index.span_of(
            source,
            past,
            .utf16,
        ),
    );
}

test "a splice past the reserved lines answers no plan" {
    const source = "one\n";
    var index = try built(source, 3);
    defer index.deinit(std.testing.allocator);

    try std.testing.expectEqual(
        null,
        index.splice_plan(
            Span.between(.{
                .start = 0,
                .stop = 0,
            }),
            &.{ .inserted = "a\nb\nc\nd\n", .source = source },
        ),
    );
}

test "a position past line content clamps without splitting crlf or jumping lines" {
    const expect = std.testing.expectEqual;
    const crlf = "ab\r\ncd\r\n";
    var crlf_index = try built(crlf, 8);
    defer crlf_index.deinit(std.testing.allocator);

    try expect(@as(?u32, 2), crlf_index.offset_of(crlf, .{ .line = 0, .character = 2 }, .utf16));
    try expect(@as(?u32, 2), crlf_index.offset_of(crlf, .{ .line = 0, .character = 3 }, .utf16));
    try expect(@as(?u32, 2), crlf_index.offset_of(crlf, .{ .line = 0, .character = 4 }, .utf16));
    try expect(@as(?u32, 2), crlf_index.offset_of(crlf, .{ .line = 0, .character = 5 }, .utf16));
    try expect(
        @as(u32, 2),
        crlf_index.offset_clamped(crlf, .{ .line = 0, .character = 3 }, .utf16),
    );
    try expect(LineIndex.Point{ .line = 0, .character = 2 }, crlf_index.point_of(crlf, 3, .utf16));

    try expect(
        LineIndex.Point{ .line = 0, .character = 2 },
        crlf_index.point_clamped(crlf, 3, .utf16),
    );

    const line_feed = "const a = 1;\nnext\n";
    var lf_index = try built(line_feed, 8);
    defer lf_index.deinit(std.testing.allocator);

    try expect(
        @as(?u32, 12),
        lf_index.offset_of(line_feed, .{ .line = 0, .character = 13 }, .utf16),
    );

    try expect(
        @as(?u32, 12),
        lf_index.offset_of(line_feed, .{ .line = 0, .character = 20 }, .utf16),
    );

    const emoji = "a\u{1F600}";
    var emoji_index = try built(emoji, 4);
    defer emoji_index.deinit(std.testing.allocator);

    try expect(
        @as(?u32, null),
        emoji_index.offset_of(emoji, .{ .line = 0, .character = 2 }, .utf16),
    );
    try expect(@as(?u32, 5), emoji_index.offset_of(emoji, .{ .line = 0, .character = 3 }, .utf16));
    try expect(@as(?u32, 5), emoji_index.offset_of(emoji, .{ .line = 0, .character = 9 }, .utf16));
}

test "a lone carriage return opens a line and strips as its terminator" {
    const expect = std.testing.expectEqual;
    const source = "a = 1\rfooBar = 2\r";
    var index = try built(source, 8);
    defer index.deinit(std.testing.allocator);

    try expect(3, index.count());
    try std.testing.expectEqualStrings("a = 1", index.line_span(0, source).text(source));
    try std.testing.expectEqualStrings("fooBar = 2", index.line_span(1, source).text(source));
    try std.testing.expectEqualStrings("", index.line_span(2, source).text(source));
    try std.testing.expectEqualStrings("\r", index.terminator_of(0, source));
    try std.testing.expectEqualStrings("\r", index.terminator_of(1, source));
    try std.testing.expectEqualStrings("", index.terminator_of(2, source));
    try expect(@as(?u32, 5), index.offset_of(source, .{ .line = 0, .character = 9 }, .utf16));
    try expect(@as(?u32, 6), index.offset_of(source, .{ .line = 1, .character = 0 }, .utf16));
    try expect(@as(?u32, 17), index.offset_of(source, .{ .line = 2, .character = 0 }, .utf16));
    try expect(@as(?u32, null), index.offset_of(source, .{ .line = 3, .character = 0 }, .utf16));
}

test "point clamped counts invalid bytes as one unit per maximal subpart" {
    const expect = std.testing.expectEqual;
    const single_invalid = "a\xffb = c";
    var single_index = try built(single_invalid, 8);
    defer single_index.deinit(std.testing.allocator);

    try expect(
        LineIndex.Point{ .line = 0, .character = 6 },
        single_index.point_clamped(single_invalid, 6, .utf16),
    );
    try expect(
        LineIndex.Point{ .line = 0, .character = 6 },
        single_index.point_clamped(single_invalid, 6, .utf32),
    );
    try expect(
        LineIndex.Point{ .line = 0, .character = 6 },
        single_index.point_clamped(single_invalid, 6, .utf8),
    );
    try expect(
        @as(u32, 6),
        single_index.offset_clamped(single_invalid, .{ .line = 0, .character = 6 }, .utf16),
    );

    const truncated_three = "s = \"\xe2\x82\" + x";
    var three_index = try built(truncated_three, 8);
    defer three_index.deinit(std.testing.allocator);

    try expect(
        LineIndex.Point{ .line = 0, .character = 9 },
        three_index.point_clamped(truncated_three, 10, .utf16),
    );
    try expect(
        LineIndex.Point{ .line = 0, .character = 9 },
        three_index.point_clamped(truncated_three, 10, .utf32),
    );
    try expect(
        LineIndex.Point{ .line = 0, .character = 10 },
        three_index.point_clamped(truncated_three, 10, .utf8),
    );
    try expect(
        @as(u32, 10),
        three_index.offset_clamped(truncated_three, .{ .line = 0, .character = 9 }, .utf16),
    );

    const multiline = "ok\n\xff\xfe x";
    var multi_index = try built(multiline, 8);
    defer multi_index.deinit(std.testing.allocator);

    try expect(
        LineIndex.Point{ .line = 1, .character = 3 },
        multi_index.point_clamped(multiline, 6, .utf32),
    );
    try expect(
        LineIndex.Point{ .line = 1, .character = 3 },
        multi_index.point_clamped(multiline, 6, .utf16),
    );
    try expect(
        @as(u32, 6),
        multi_index.offset_clamped(multiline, .{ .line = 1, .character = 3 }, .utf32),
    );

    const span = Span.between(.{ .start = 3, .stop = 6 });
    const range = multi_index.range_of(multiline, span, .utf32);

    try expect(LineIndex.Point{ .line = 1, .character = 0 }, range.start);
    try expect(LineIndex.Point{ .line = 1, .character = 3 }, range.end);
    try expect(span, multi_index.span_of(multiline, range, .utf32));
}

test "point clamped handles overlong surrogates truncated sequences and bom" {
    const expect = std.testing.expectEqual;

    const Case = struct {
        bytes: []const u8,
        offset: u32,
        utf16: u32,
        utf32: u32,
        utf8: u32,
    };

    const cases = [_]Case{
        .{ .bytes = "\xc0\x80a", .offset = 3, .utf16 = 3, .utf32 = 3, .utf8 = 3 },
        .{ .bytes = "\xe0\x80\x80a", .offset = 4, .utf16 = 4, .utf32 = 4, .utf8 = 4 },
        .{ .bytes = "\xed\xa0\x80a", .offset = 4, .utf16 = 4, .utf32 = 4, .utf8 = 4 },
        .{ .bytes = "\xe0\xa0a", .offset = 3, .utf16 = 2, .utf32 = 2, .utf8 = 3 },
        .{ .bytes = "\xf0\x90a", .offset = 3, .utf16 = 2, .utf32 = 2, .utf8 = 3 },
        .{ .bytes = "\xf0\x90\x80a", .offset = 4, .utf16 = 2, .utf32 = 2, .utf8 = 4 },
        .{ .bytes = "\xf4\x90\x80\x80a", .offset = 5, .utf16 = 5, .utf32 = 5, .utf8 = 5 },
        .{ .bytes = "a\xf0\x9f\x98\x80\xffb", .offset = 7, .utf16 = 5, .utf32 = 4, .utf8 = 7 },
        .{ .bytes = "a\xf0\x9f\x98\x80b", .offset = 3, .utf16 = 2, .utf32 = 2, .utf8 = 3 },
        .{ .bytes = "\xef\xbb\xbfa\xffb", .offset = 6, .utf16 = 3, .utf32 = 3, .utf8 = 3 },
    };

    for (cases) |case| {
        var index = try built(case.bytes, 8);
        defer index.deinit(std.testing.allocator);

        try expect(case.utf16, index.point_clamped(case.bytes, case.offset, .utf16).character);
        try expect(case.utf32, index.point_clamped(case.bytes, case.offset, .utf32).character);
        try expect(case.utf8, index.point_clamped(case.bytes, case.offset, .utf8).character);
    }
}

test "a long run of ascii counts like the characters the standard library decodes" {
    const pieces = [_][]const u8{ "a", "\u{1F600}", "\u{00e4}", "\u{20ac}", "0123456789" };
    var random: Random = .init(@as(u64, std.testing.random_seed) + 1);
    var buffer: [256 * 10]u8 = undefined;

    for (0..512) |_| {
        const is_plain_mostly = random.below(4) > 0;
        const piece_count = random.below(256);
        var length: usize = 0;

        for (0..piece_count) |_| {
            const is_plain = is_plain_mostly and random.below(32) > 0;
            const piece = if (is_plain) "a" else pieces[random.below(pieces.len)];

            @memcpy(buffer[length..][0..piece.len], piece);
            length += piece.len;
        }

        const text = buffer[0..length];
        const characters = try std.unicode.utf8CountCodepoints(text);
        const units = try std.unicode.calcUtf16LeLen(text);

        try std.testing.expectEqual(characters, LineIndex.Encoding.utf32.count(text));
        try std.testing.expectEqual(units, LineIndex.Encoding.utf16.count(text));
        try std.testing.expectEqual(length, LineIndex.Encoding.utf8.count(text));
    }
}

test "a cursor answers what a lookup from the start of the line answers" {
    const pieces = [_][]const u8{ "a", "\n", "\r\n", "\xf0\x9f", "\u{1F600}", "\u{20ac}", "\xbf" };
    var random: Random = .init(@as(u64, std.testing.random_seed) + 1);
    var index: LineIndex = try .init(std.testing.allocator, 1_024);
    defer index.deinit(std.testing.allocator);

    var buffer: [3 + 128 * 4]u8 = undefined;

    for (0..256) |round| {
        var length: usize = 0;

        if (round % 4 == 0) {
            @memcpy(buffer[0..3], "\u{feff}");
            length = 3;
        }

        for (0..random.below(128)) |_| {
            const piece = pieces[random.below(pieces.len)];

            @memcpy(buffer[length..][0..piece.len], piece);
            length += piece.len;
        }

        const source = buffer[0..length];

        try index.build(source);

        for (std.enums.values(LineIndex.Encoding)) |encoding| {
            var cursor: LineIndex.Cursor = .init(encoding);
            var offset: u32 = 0;

            for (0..64) |_| {
                offset = if (random.below(8) == 0) random.below(520) else offset + random.below(20);

                const expected = index.point_clamped(source, offset, encoding);

                try std.testing.expectEqual(
                    expected,
                    cursor.point_clamped(&index, source, offset),
                );
            }
        }
    }
}

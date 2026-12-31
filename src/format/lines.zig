const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;

pub const Lines = struct {
    cached: u32,
    starts: ArrayType(u32),

    pub fn init(gpa: std.mem.Allocator, line_count_max: u32) std.mem.Allocator.Error!Lines {
        assert(line_count_max > 0);

        const starts = try ArrayType(u32).init(gpa, line_count_max);

        assert(starts.capacity() == line_count_max);

        return .{ .cached = 0, .starts = starts };
    }

    pub fn deinit(lines: *Lines, gpa: std.mem.Allocator) void {
        assert(lines.starts.capacity() > 0);

        lines.starts.deinit(gpa);
        lines.* = undefined;
    }

    pub fn count(lines: *const Lines) u32 {
        assert(!lines.starts.empty());

        return lines.starts.count();
    }

    pub fn fill(lines: *Lines, source: []const u8) error{Overflow}!void {
        assert(source.len < offset_beyond);

        lines.cached = 0;
        lines.starts.clear();
        try lines.starts.pushed(0);

        var offset: usize = 0;

        for (0..source.len) |_| {
            const found = std.mem.findScalarPos(u8, source, offset, '\n') orelse break;

            offset = found + 1;

            if (offset >= source.len) break;

            try lines.starts.pushed(@intCast(offset));
        }

        assert(!lines.starts.empty());
    }

    fn holds(lines: *const Lines, at: struct { index: u32, offset: u32 }) bool {
        assert(at.offset < offset_beyond);

        const starts = lines.starts.const_slice();
        if (at.index >= starts.len) return false;
        if (at.offset < starts[at.index]) return false;
        if (at.index + 1 == starts.len) return true;
        return at.offset < starts[at.index + 1];
    }

    pub fn line_of(lines: *Lines, offset: u32) u32 {
        assert(offset < offset_beyond);
        assert(!lines.starts.empty());

        const index = for ([_]u32{ lines.cached, lines.cached + 1 }) |near| {
            if (lines.holds(.{ .index = near, .offset = offset })) break near;
        } else lines.search(offset);

        lines.cached = index;

        const line = index + 1;

        assert(line <= lines.starts.count());

        return line;
    }

    pub fn merge(lines: *Lines, line: u32) void {
        assert(line > 0);
        assert(line < lines.starts.count());

        const starts = lines.starts.slice();

        std.mem.copyForwards(u32, starts[line .. starts.len - 1], starts[line + 1 ..]);
        lines.starts.truncate(lines.starts.count() - 1);
        lines.cached = 0;
    }

    pub fn position_of(lines: *Lines, offset: u32) Position {
        assert(offset < offset_beyond);

        const line = lines.line_of(offset);
        const start = lines.start_of(line);

        assert(start <= offset);

        return .{ .column = offset - start + 1, .line = line, .offset = offset };
    }

    fn search(lines: *const Lines, offset: u32) u32 {
        assert(offset < offset_beyond);

        const starts = lines.starts.const_slice();
        const after = std.sort.partitionPoint(u32, starts, offset, starts_by);

        assert(after > 0);

        return @intCast(after - 1);
    }

    pub fn start_of(lines: *const Lines, line: u32) u32 {
        assert(line > 0);
        assert(line <= lines.starts.count());

        return lines.starts.get(line - 1);
    }
};

pub const Position = struct {
    column: u32,
    line: u32,
    offset: u32,

    pub const beyond: Position = .{ .column = 0, .line = offset_beyond, .offset = offset_beyond };
    pub const none: Position = .{ .column = 0, .line = 0, .offset = 0 };
    pub const start: Position = .{ .column = 1, .line = 1, .offset = 0 };

    pub fn eql(position: Position, other: Position) bool {
        if (position.offset != other.offset) return false;
        if (position.line != other.line) return false;
        return position.column == other.column;
    }

    pub fn valid(position: Position) bool {
        return position.line > 0;
    }
};

pub const offset_beyond: u32 = 1 << 30;

fn starts_by(offset: u32, start: u32) bool {
    assert(offset < offset_beyond);
    assert(start < offset_beyond);

    return start <= offset;
}

test "line_of counts newlines and leaves out the line behind the last one" {
    const gpa = std.testing.allocator;
    var lines = try Lines.init(gpa, 8);
    defer lines.deinit(gpa);

    const source = "ab\n\ncd\n";

    try lines.fill(source);
    try std.testing.expectEqual(@as(u32, 3), lines.count());

    const wanted = [_]u32{ 1, 1, 1, 2, 3, 3, 3, 3 };

    for (wanted, 0..) |line, offset| {
        try std.testing.expectEqual(line, lines.line_of(@intCast(offset)));
    }

    for (0..wanted.len) |step| {
        const offset = wanted.len - 1 - step;

        try std.testing.expectEqual(wanted[offset], lines.line_of(@intCast(offset)));
    }

    try std.testing.expectEqual(@as(u32, 2), lines.position_of(5).column);
}

test "merge joins a line with the one below it" {
    const gpa = std.testing.allocator;
    var lines = try Lines.init(gpa, 8);
    defer lines.deinit(gpa);

    try lines.fill("a\nb\nc\nd");
    lines.merge(2);

    try std.testing.expectEqual(@as(u32, 3), lines.count());
    try std.testing.expectEqual(@as(u32, 2), lines.line_of(2));
    try std.testing.expectEqual(@as(u32, 2), lines.line_of(4));
    try std.testing.expectEqual(@as(u32, 3), lines.position_of(4).column);
    try std.testing.expectEqual(@as(u32, 3), lines.line_of(6));
}

test "fill reports a source with more lines than it holds" {
    const gpa = std.testing.allocator;
    var lines = try Lines.init(gpa, 2);
    defer lines.deinit(gpa);

    try lines.fill("a\nb");

    const filled = lines.fill("a\nb\nc");

    try std.testing.expectError(error.Overflow, filled);
}

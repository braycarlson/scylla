const std = @import("std");
const assert = std.debug.assert;

pub const Shape = struct {
    closing: ?[]const u8,
    prefix_length: u32,

    pub fn line(shape: *const Shape, row: []const u8, place: Place) []const u8 {
        assert(row.len < std.math.maxInt(u32));

        if (place.is_first) return row;

        if (place.is_last) {
            if (shape.closing) |closing| return closing;
            return row[shape.prefix_length..];
        }

        if (is_blank(row)) return "";
        return row[shape.prefix_length..];
    }
};

pub const Place = struct {
    is_first: bool,
    is_last: bool,
};

const Rows = struct {
    prefix: []const u8,
    row: []const u8,
};

const blank_count_max = 3;

pub fn shape_of(text: []const u8) Shape {
    assert(std.mem.startsWith(u8, text, "/*"));
    assert(std.mem.endsWith(u8, text, "*/"));

    if (std.mem.findScalar(u8, text, '\n') == null) {
        return .{ .closing = null, .prefix_length = 0 };
    }

    const last = text[std.mem.findScalarLast(u8, text, '\n').? + 1 ..];
    var prefix = shared_prefix(text) orelse narrowed(&.{ .prefix = last, .row = last });
    const star = std.mem.findScalar(u8, prefix, '*');

    if (star) |at| {
        prefix = std.mem.cutSuffix(u8, prefix[0..at], " ") orelse prefix[0..at];
    } else {
        const row = text[0..std.mem.findScalar(u8, text, '\n').?];

        prefix = reduced(&.{ .prefix = prefix, .row = row });
    }

    const before = last[0..std.mem.find(u8, last, "*/").?];

    if (is_blank(before)) {
        const closing: []const u8 = if (star == null) "*/" else " */";

        return .{ .closing = closing, .prefix_length = @intCast(prefix.len) };
    }

    const shared = narrowed(&.{ .prefix = prefix, .row = last });

    return .{ .closing = null, .prefix_length = @intCast(shared.len) };
}

fn is_blank(text: []const u8) bool {
    assert(text.len < std.math.maxInt(u32));

    for (text) |byte| {
        if (byte > ' ') return false;
    }

    return true;
}

fn narrowed(rows: *const Rows) []const u8 {
    assert(rows.prefix.len < std.math.maxInt(u32));
    assert(rows.row.len < std.math.maxInt(u32));

    const end = @min(rows.prefix.len, rows.row.len);

    for (rows.prefix[0..end], rows.row[0..end], 0..) |byte, other, index| {
        if (byte != other) return rows.prefix[0..index];

        const is_shared = byte <= ' ' or byte == '*';

        if (!is_shared) return rows.prefix[0..index];
    }

    return rows.prefix[0..end];
}

fn reduced(rows: *const Rows) []const u8 {
    assert(rows.row.len > 1);

    const prefix = rows.prefix;

    if (is_blank(rows.row[2..])) {
        if (std.mem.cutSuffix(u8, prefix, "\t")) |held| return held;

        var rest = prefix;

        for (0..blank_count_max) |_| rest = std.mem.cutSuffix(u8, rest, " ") orelse break;
        return rest;
    }

    var end: u32 = 2;

    for (rows.row[2..]) |byte| {
        if (byte > ' ') break;

        end += 1;
    }

    const gap = rows.row[2..end];
    const rest = std.mem.cutSuffix(u8, prefix, gap) orelse return prefix;
    if (std.mem.startsWith(u8, gap, "\t")) return rest;
    return std.mem.cutSuffix(u8, rest, "  ") orelse prefix;
}

fn shared_prefix(text: []const u8) ?[]const u8 {
    assert(std.mem.findScalar(u8, text, '\n') != null);

    const start = std.mem.findScalar(u8, text, '\n').? + 1;
    const end = std.mem.findScalarLast(u8, text, '\n').?;
    if (start > end) return null;

    var prefix: ?[]const u8 = null;
    var rows = std.mem.splitScalar(u8, text[start..end], '\n');

    for (0..text.len) |_| {
        const row = rows.next() orelse break;
        if (is_blank(row)) continue;

        prefix = narrowed(&.{ .prefix = prefix orelse row, .row = row });
    }

    return prefix;
}

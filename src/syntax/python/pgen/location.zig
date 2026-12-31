const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../kind.zig").Kind;
const PythonVersion = @import("../stdlib.zig").PythonVersion;
const Shift = strings.Shift;
const Token = @import("../../token.zig");
const Tree = @import("../../tree.zig").TreeType(Kind);
const strings = @import("strings.zig");

pub const Request = struct {
    offset: u32,
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
    version: PythonVersion,
};

const Level = struct {
    end: u32,
    start: u32,
    string: u32,
};

const Placed = struct {
    column: u32,
    offset: u32,
};

const levels_max: u32 = 8;

pub fn located(request: *const Request) ?u32 {
    assert(request.offset <= request.source.len);
    assert(request.tokens.len == request.raw.len);
    assert(!request.version.at_least(.py312));

    var levels: [levels_max]Level = undefined;
    const count = levels_of(request, &levels);
    if (count == 0) return null;

    return if (request.version == .py38)
        located_by_text(request, levels[0..count])
    else
        located_by_token(request, levels[0..count]);
}

fn located_by_text(request: *const Request, levels: []const Level) u32 {
    assert(levels.len > 0);
    assert(request.version == .py38);

    const source = request.source;
    const outermost = request.tokens[levels[0].string].offset;
    const line_first = line_start(source, outermost);
    var position: Shift = .{ .columns = outermost - line_first, .lines = 0 };

    for (levels, 1..) |level, next| {
        const target = if (next < levels.len)
            request.tokens[levels[next].string].offset
        else
            request.offset;

        const string = string_text(request, level.string);

        const shift = strings.shift_of(&.{
            .field = source[level.start..level.end],
            .text = string,
        });

        const inner = strings.measure(source[level.start + 1 .. target]);

        position = .{
            .columns = if (inner.lines == 0)
                position.columns + shift.columns + 1 + inner.columns
            else
                inner.columns - 1,
            .lines = position.lines + shift.lines + inner.lines,
        };
    }

    const start = line_advance(source, .{ .lines = position.lines, .start = line_first });
    const end = line_end(source, start);
    const column_end = @min(start + position.columns, end);

    assert(column_end <= source.len);

    return column_end;
}

fn located_by_token(request: *const Request, levels: []const Level) u32 {
    assert(levels.len > 0);
    assert(request.version.at_least(.py39));

    const source = request.source;
    const outermost = literal_start(request, &levels[0]);
    var placed: Placed = .{
        .column = outermost - line_start(source, outermost),
        .offset = outermost,
    };

    for (levels, 1..) |level, next| {
        const target = if (next < levels.len)
            literal_start(request, &levels[next])
        else
            request.offset;

        const line = line_start(source, target);

        const column = if (line > level.start)
            target - line
        else if (spans_lines(request, .{ .first = level.string, .offset = target }))
            target - level.start
        else
            brace_column(request, level.start, &placed) + target - level.start;

        placed = .{ .column = column, .offset = target };
    }

    const start = line_start(source, request.offset);
    const column_end = @min(start + placed.column, line_end(source, start));

    assert(column_end <= source.len);

    return column_end;
}

fn brace_column(request: *const Request, brace: u32, literal: *const Placed) u32 {
    assert(brace > literal.offset);
    assert(brace <= request.source.len);

    const line = line_start(request.source, brace);
    const inner = brace - line;

    const column = if (line <= literal.offset)
        literal.column + brace - literal.offset
    else if (request.version == .py39)
        literal.column + inner + 1
    else
        inner;

    assert(column >= @min(inner, brace - literal.offset));

    return column;
}

fn field_end(request: *const Request, first: u32) ?u32 {
    assert(request.raw[first] == .brace_open);

    var brackets: u32 = 0;
    var strings_open: u32 = 0;

    for (request.raw[first + 1 ..], request.tokens[first + 1 ..]) |kind, token| {
        const is_outer = strings_open == 0 and brackets == 0;

        switch (kind) {
            .f_string_start => strings_open += 1,
            .f_string_end => strings_open -|= 1,
            .bang, .colon, .equal => if (is_outer) return token.offset,
            .brace_close, .bracket_close, .paren_close => {
                if (is_outer) return token.offset;
                if (strings_open == 0) brackets -= 1;
            },
            .brace_open, .bracket_open, .paren_open => {
                if (strings_open == 0) brackets += 1;
            },
            else => {},
        }
    }

    return null;
}

fn levels_of(request: *const Request, levels: *[levels_max]Level) u32 {
    assert(request.offset <= request.source.len);

    var count: u32 = 0;

    for (request.tree.slice(), 0..) |node, index| {
        if (node.kind != .formatted_value) continue;

        const start = request.tokens[node.token_start].offset;
        if (start >= request.offset) continue;

        const end = field_end(request, node.token_start) orelse continue;
        if (request.offset > end) continue;

        const string = string_of(request, @intCast(index)) orelse continue;
        const is_same = count > 0 and levels[count - 1].string == string;
        const slot = if (is_same) count - 1 else count;
        if (slot == levels_max) return 0;

        levels[slot] = .{ .end = end, .start = start, .string = string };
        count = slot + 1;
    }

    assert(count <= levels_max);

    return count;
}

fn line_advance(source: []const u8, bounds: struct { lines: u32, start: u32 }) u32 {
    assert(bounds.lines <= source.len);
    assert(bounds.start <= source.len);

    var position = bounds.start;

    for (0..bounds.lines) |_| {
        const end = line_end(source, position);
        if (end == source.len) return position;

        const is_pair = std.mem.startsWith(u8, source[end..], "\r\n");

        position = end + if (is_pair) @as(u32, 2) else 1;
    }

    assert(position <= source.len);

    return position;
}

fn line_end(source: []const u8, offset: u32) u32 {
    assert(offset <= source.len);

    return @intCast(std.mem.findAnyPos(u8, source, offset, "\r\n") orelse source.len);
}

fn line_start(source: []const u8, offset: u32) u32 {
    assert(offset <= source.len);

    const found = std.mem.findLastAny(u8, source[0..offset], "\r\n") orelse return 0;
    const start: u32 = @intCast(found + 1);

    assert(start <= offset);

    return start;
}

fn literal_start(request: *const Request, level: *const Level) u32 {
    assert(level.string < request.tokens.len);
    assert(request.tokens[level.string].offset < level.start);

    var depth: u32 = 0;
    var start = request.tokens[level.string].offset;

    for (request.raw[level.string..], request.tokens[level.string..]) |kind, token| {
        if (token.offset >= level.start) break;

        switch (kind) {
            .f_string_end => depth -= 1,
            .f_string_start => {
                if (depth == 0) start = token.offset;

                depth += 1;
            },
            else => {},
        }
    }

    assert(start < level.start);

    return start;
}

fn spans_lines(request: *const Request, bounds: struct { first: u32, offset: u32 }) bool {
    assert(bounds.first < request.tokens.len);
    assert(bounds.offset > request.tokens[bounds.first].offset);

    for (request.tokens[bounds.first..], bounds.first..) |token, index| {
        if (token.offset < bounds.offset) continue;
        if (token.offset > bounds.offset) return false;

        const is_string = switch (request.raw[index]) {
            .f_string_start, .string_bytes, .string_plain => true,
            else => false,
        };

        if (!is_string) return false;

        const text = string_text(request, @intCast(index));

        return std.mem.findAny(u8, text, "\r\n") != null;
    }

    return false;
}

fn string_of(request: *const Request, field: u32) ?u32 {
    assert(request.tree.kind_at(field) == .formatted_value);

    var held = field;

    for (0..request.tree.count()) |_| {
        held = request.tree.parent_of(held) orelse return null;

        if (request.tree.kind_at(held) != .joined_str) continue;

        const first = request.tree.at(held).token_start;
        if (request.raw[first] != .colon) return first;
    }

    unreachable;
}

fn string_text(request: *const Request, first: u32) []const u8 {
    assert(first < request.tokens.len);

    const start = request.tokens[first].offset;
    if (request.raw[first] != .f_string_start) return request.tokens[first].text(request.source);

    var depth: u32 = 0;

    for (request.raw[first..], request.tokens[first..]) |kind, token| {
        if (kind == .f_string_start) depth += 1;
        if (kind == .f_string_end) depth -= 1;
        if (depth == 0) return request.source[start..token.end()];
    }

    return request.source[start..];
}

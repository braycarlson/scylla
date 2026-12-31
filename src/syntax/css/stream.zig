const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;
const Token = @import("../token.zig");
const expression = @import("expression.zig");
const Stream = @This();

raw: []const Kind,
source: []const u8,
tokens: []const Token,

pub const Extent = struct {
    closer: ?Kind,
    deep: bool,
    end: u32,
};

pub const Range = struct {
    end: u32,
    start: u32,
};

pub const Stops = struct {
    brace_close: bool,
    brace_open: bool,
    semicolon: bool,
};

const depth_max: u32 = expression.nest_depth_max;

pub fn count(stream: *const Stream) u32 {
    assert(stream.raw.len == stream.tokens.len);
    assert(stream.raw.len < std.math.maxInt(u32));

    return @intCast(stream.raw.len);
}

pub fn kind_at(stream: *const Stream, position: u32) ?Kind {
    assert(stream.raw.len == stream.tokens.len);

    if (position >= stream.raw.len) return null;
    return stream.raw[position];
}

pub fn text_at(stream: *const Stream, position: u32) []const u8 {
    assert(position <= stream.count());

    if (position >= stream.tokens.len) return "";
    return stream.tokens[position].text(stream.source);
}

pub fn next(stream: *const Stream, from: u32) u32 {
    assert(from <= stream.count() + 1);

    var position = @min(from, stream.count());

    while (position < stream.raw.len) : (position += 1) {
        if (!is_layout(stream.raw[position])) break;
    }

    assert(position <= stream.count());

    return position;
}

pub fn adjacent(stream: *const Stream, position: u32) bool {
    assert(position <= stream.count());

    if (position == 0) return false;
    if (position >= stream.tokens.len) return false;
    return stream.tokens[position].offset == stream.tokens[position - 1].end();
}

pub fn spaced(stream: *const Stream, position: u32) bool {
    assert(position <= stream.count());

    if (position == stream.count()) return true;

    var held = position;

    while (held > 0) : (held -= 1) {
        if (!stream.adjacent(held)) return true;
        if (!is_layout(stream.raw[held - 1])) return false;
    }

    return true;
}

pub fn calls(stream: *const Stream, position: u32) bool {
    assert(position <= stream.count());

    if (stream.kind_at(position) != .identifier) return false;
    if (stream.kind_at(position + 1) != .paren_open) return false;
    return stream.adjacent(position + 1);
}

pub fn names(stream: *const Stream, position: u32, word: []const u8) bool {
    assert(position <= stream.count());
    assert(word.len > 0);

    if (stream.kind_at(position) != .identifier) return false;
    return expression.word_is(&.{ .text = stream.text_at(position), .word = word });
}

pub fn names_any(stream: *const Stream, position: u32, words: []const []const u8) bool {
    assert(position <= stream.count());
    assert(words.len > 0);

    if (stream.kind_at(position) != .identifier) return false;
    return expression.word_in_folded(words, stream.text_at(position));
}

pub fn at_named(stream: *const Stream, position: u32) bool {
    assert(position <= stream.count());

    if (stream.kind_at(position) != .at) return false;
    if (stream.kind_at(position + 1) != .identifier) return false;
    return stream.adjacent(position + 1);
}

pub fn closer(stream: *const Stream, open: u32) ?u32 {
    assert(open < stream.count());
    assert(closer_of(stream.raw[open]) != null);

    var closers: [depth_max]Kind = undefined;
    var depth: u32 = 0;

    for (stream.raw[open..], open..) |kind, index| {
        if (closer_of(kind)) |wanted| {
            if (depth == depth_max) return null;

            closers[depth] = wanted;
            depth += 1;

            continue;
        }

        if (kind != closers[depth - 1]) continue;

        depth -= 1;

        if (depth == 0) return @intCast(index);
    }

    return null;
}

pub fn extent(stream: *const Stream, from: u32, stops: Stops) Extent {
    assert(from <= stream.count());

    var closers: [depth_max]Kind = undefined;
    var depth: u32 = 0;

    for (stream.raw[from..], from..) |kind, index| {
        if (depth == 0) {
            const stopped = switch (kind) {
                .brace_close => stops.brace_close,
                .brace_open => stops.brace_open,
                .semicolon => stops.semicolon,
                else => false,
            };

            if (stopped) return .{ .closer = null, .deep = false, .end = @intCast(index) };
        }

        if (closer_of(kind)) |wanted| {
            if (depth == depth_max) {
                return .{ .closer = null, .deep = true, .end = stream.count() };
            }

            closers[depth] = wanted;
            depth += 1;

            continue;
        }

        if (depth == 0) continue;
        if (kind == closers[depth - 1]) depth -= 1;
    }

    return .{
        .closer = if (depth == 0) null else closers[depth - 1],
        .deep = false,
        .end = stream.count(),
    };
}

pub fn unmatched(stream: *const Stream, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= stream.count());

    var closers: [depth_max]Kind = undefined;
    var depth: u32 = 0;

    for (stream.raw[range.start..range.end], range.start..) |kind, index| {
        if (closer_of(kind)) |wanted| {
            if (depth == depth_max) return null;

            closers[depth] = wanted;
            depth += 1;

            continue;
        }

        if (!is_closer(kind)) continue;
        if (depth == 0) return @intCast(index);
        if (kind != closers[depth - 1]) return @intCast(index);

        depth -= 1;
    }

    return if (depth == 0) null else range.end;
}

pub fn opens_a_declaration(stream: *const Stream, start: u32) bool {
    assert(start <= stream.count());

    if (stream.kind_at(start) != .identifier) return false;

    const colon = stream.kind_at(stream.next(start + 1)) orelse return false;
    if (stream.is_custom(start)) return colon == .colon or colon == .colon_colon;
    if (colon != .colon) return false;

    const held = stream.extent(start, .{
        .brace_close = true,
        .brace_open = true,
        .semicolon = true,
    });

    return stream.kind_at(held.end) != .brace_open;
}

pub fn is_custom(stream: *const Stream, position: u32) bool {
    assert(position <= stream.count());

    if (stream.kind_at(position) != .identifier) return false;
    return expression.is_custom_name(stream.text_at(position));
}

pub fn line_comment_end(stream: *const Stream, position: u32) ?u32 {
    assert(position <= stream.count());

    if (stream.kind_at(position) != .slash) return null;
    if (stream.kind_at(position + 1) != .slash) return null;
    if (!stream.adjacent(position + 1)) return null;

    const start = stream.tokens[position].offset;
    const line_end = std.mem.findScalarPos(u8, stream.source, start, '\n');
    const stop = line_end orelse stream.source.len;
    var end = position + 1;

    while (end < stream.count()) : (end += 1) {
        if (stream.tokens[end].offset >= stop) break;
    }

    assert(end > position);

    return end;
}

pub fn is_layout(kind: Kind) bool {
    assert(kind.is_token());

    return kind == .comment or kind == .newline;
}

fn is_closer(kind: Kind) bool {
    assert(kind.is_token());

    return kind == .brace_close or kind == .bracket_close or kind == .paren_close;
}

pub fn closer_of(kind: Kind) ?Kind {
    assert(kind.is_token());

    return switch (kind) {
        .brace_open => .brace_close,
        .bracket_open => .bracket_close,
        .paren_open => .paren_close,
        else => null,
    };
}

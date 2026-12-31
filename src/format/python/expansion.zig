const std = @import("std");
const assert = std.debug.assert;
const Comment = @import("comment.zig").Comment;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const Range = @import("../python.zig").Range;
const Splits = @import("../python.zig").Splits;
const ends_operand = @import("../python.zig").ends_operand;
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const kind_parted = @import("../python.zig").kind_parted;
const power = @import("power.zig");
const priority_dot = @import("../python.zig").priority_dot;
const priority_string = @import("../python.zig").priority_string;
const suffix = @import("suffix.zig");

const Lines = struct {
    base: u32,
    closing: u32,
    depth: u32,
    ended: u32,
    held: ?Kind,
    listed: bool,
    start: ?u32,
};

const Step = enum { fits, more, overflows };

pub fn bracketed(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    var depth: u32 = 0;
    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (kind == .f_string_start) {
            scan = emitter.format_end(scan);

            continue;
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (kind != .comment) continue;
        if (depth > 0) return true;
        if (continues(emitter, .{ .start = scan, .end = range.end })) return true;
    }

    return false;
}

fn breaks_before(kind: Kind, held: ?Kind) bool {
    assert(kind.is_token());
    if (held) |token| assert(token.is_token());

    const prior = held orelse return false;
    if (kind_parted(kind, prior) > priority_dot) return true;

    const keyword = kind == .if_keyword or kind == .for_keyword or kind == .async_keyword;
    return keyword and ends_operand(prior);
}

fn comma_columns(emitter: *const Emitter, lines: *const Lines, comment: u32) u32 {
    assert(comment < lines.closing);
    assert(emitter.raw[comment] == .comment);

    const before = suffix.significant_before(emitter, comment) orelse return 0;
    if (emitter.raw[before] == .comma) return 0;
    if (is_open(emitter.raw[before])) return 0;

    const after = power.significant_after(emitter, comment) orelse return 0;
    if (emitter.raw[after] == .comma) return 1;
    if (after != lines.closing) return 0;
    return @intFromBool(lines.listed);
}

pub fn concatenated(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    var depth: u32 = 0;
    var found: u8 = 0;
    var held: Splits = .new();
    var previous: ?Kind = null;

    for (range.start..range.end) |scan| {
        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment;
        if (skipped) continue;

        if (is_close(kind)) depth -|= 1;

        if (depth == 0) {
            const priority = held.step(kind, previous);
            const operator = priority > priority_dot and priority != priority_string;
            if (operator) return false;

            found = @max(found, priority);
        }

        depth += @intFromBool(is_open(kind));
        previous = kind;
    }

    return found == priority_string;
}

fn continues(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(emitter.raw[range.start] == .comment);

    const before = suffix.significant_before(emitter, range.start) orelse return false;
    const after = power.significant_after(emitter, range.start) orelse return false;
    if (after >= range.end) return false;
    if (!is_open(emitter.raw[after])) return false;
    return ends_operand(emitter.raw[before]);
}

pub fn holds(emitter: *const Emitter, opening: u32) bool {
    assert(opening < emitter.tokens.len);
    assert(is_open(emitter.raw[opening]));

    const closing = emitter.closed_at(opening) orelse return true;
    const content = emitter.raw[opening + 1 .. closing];
    if (std.mem.findScalar(Kind, content, .comment) == null) return true;

    const dangling = emitter.rider(opening);

    var lines: Lines = .{
        .base = (emitter.indent + emitter.depth + 1) * emitter.indent_width,
        .closing = closing,
        .depth = 0,
        .ended = 0,
        .held = emitter.raw[opening],
        .listed = false,
        .start = null,
    };

    var scan = if (dangling) |comment| comment + 1 else opening + 1;

    while (scan < closing) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (is_layout(kind)) continue;

        switch (step(emitter, &lines, scan)) {
            .fits => return true,
            .more => {},
            .overflows => return false,
        }

        if (kind == .f_string_start) scan = emitter.format_end(scan);
    }

    return true;
}

fn hollow(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(is_open(emitter.raw[position]) or is_close(emitter.raw[position]));

    if (is_close(emitter.raw[position])) {
        const opening = emitter.opened_at(position) orelse return true;
        return power.significant_after(emitter, opening) == position;
    }

    const closing = emitter.closed_at(position) orelse return true;
    return power.significant_after(emitter, position) == closing;
}

fn noted(emitter: *const Emitter, lines: *Lines, comment: u32) Step {
    assert(comment < lines.closing);
    assert(emitter.raw[comment] == .comment);

    const note = Comment.at(emitter, comment);

    if (emitter.heads_line(comment)) {
        const column = lines.base + lines.depth * emitter.indent_width;
        if (reach(emitter, lines, comment - 1) > emitter.line_width) return .fits;

        lines.ended = 0;
        lines.start = null;

        if (column + note.width() > emitter.line_width) return .fits;
        return .more;
    }

    const riding = lines.start == null and lines.ended > 0;
    const width = if (riding) lines.ended else reach(emitter, lines, comment - 1);
    const trailing = width + comma_columns(emitter, lines, comment) + note.columns();

    lines.ended = 0;
    lines.start = null;

    if (width > emitter.line_width) return .fits;
    if (trailing > emitter.line_width) return .overflows;
    return .more;
}

pub fn opens(emitter: *const Emitter, first: u32) bool {
    assert(first < emitter.tokens.len);
    assert(is_open(emitter.raw[first]));

    if (!holds(emitter, first)) return false;

    const dangling = emitter.rider(first) orelse return true;
    const floor = @min(emitter.line_first_at orelse first, first);

    const head = emitter.indent * emitter.indent_width + emitter.measured(.{
        .first = floor,
        .last = first,
    });

    return head + Comment.at(emitter, dangling).columns() <= emitter.line_width;
}

fn reach(emitter: *const Emitter, lines: *const Lines, last: u32) u32 {
    assert(last < emitter.tokens.len);
    assert(lines.base > 0);

    const column = lines.base + lines.depth * emitter.indent_width;
    const from = lines.start orelse last + 1;
    const measured = if (from <= last) emitter.measured(.{ .first = from, .last = last }) else 0;
    const width = column + measured;

    assert(width >= column);

    return width;
}

fn step(emitter: *const Emitter, lines: *Lines, scan: u32) Step {
    assert(scan < lines.closing);
    assert(lines.closing < emitter.tokens.len);

    const kind = emitter.raw[scan];
    if (kind == .comment) return noted(emitter, lines, scan);

    const closed = is_close(kind) and lines.depth > 0 and !hollow(emitter, scan);
    const parted = closed or breaks_before(kind, lines.held);

    if (parted) {
        if (reach(emitter, lines, scan - 1) > emitter.line_width) return .fits;

        lines.start = null;
    }

    if (closed) lines.depth -= 1;
    if (lines.start == null) lines.start = scan;

    lines.ended = 0;
    lines.held = if (kind == .f_string_start) .f_string_end else kind;

    const nested = is_open(kind) and !hollow(emitter, scan);
    const ended = nested or kind == .comma;
    if (!ended) return .more;

    const width = reach(emitter, lines, scan);
    const listing = kind == .comma and lines.depth == 0;

    lines.depth += @intFromBool(nested);
    lines.ended = width;
    lines.listed = lines.listed or listing;
    lines.start = null;

    if (width > emitter.line_width) return .fits;
    return .more;
}

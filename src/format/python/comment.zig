const std = @import("std");
const assert = std.debug.assert;
const Emitter = @import("../python.zig").Emitter;
const Options = @import("../print.zig").Options;
const Pragma = @import("../pragma.zig").Pragma;
const Range = @import("../python.zig").Range;
const Run = @import("../python.zig").Run;
const Span = @import("../../stdx.zig").bounded.Span;
const is_close = @import("kinds.zig").is_close;
const is_layout = @import("kinds.zig").is_layout;
const is_open = @import("kinds.zig").is_open;
const scan = @import("../../text.zig").scan;
const starts_with_pragma = @import("../../syntax.zig").python.pragma.starts_with_pragma;
const text_columns = @import("../../text.zig").unicode.text_columns;
const trivia = @import("../../syntax.zig").trivia;

pub const Comment = struct {
    headed: bool,
    kept: []const u8,
    pragma: bool,
    tab: u32,

    pub fn at(emitter: *const Emitter, position: u32) Comment {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == .comment);

        var comment = of(emitter.tokens[position].text(emitter.source));

        comment.tab = emitter.indent_width;

        return comment;
    }

    pub fn of(bytes: []const u8) Comment {
        assert(bytes.len > 0);
        assert(bytes[0] == '#');

        const whole = bytes[0..scan.whitespace_scan_back(bytes, @intCast(bytes.len))];
        const pragma = starts_with_pragma(whole);
        const tab = Options.default.indent_width;
        const bare: Comment = .{ .headed = false, .kept = whole, .pragma = pragma, .tab = tab };
        if (whole.len == 1) return bare;

        const kept = switch (whole[1]) {
            ' ', '!', '#', '\'', ':', '|' => return bare,
            else => unspaced(whole[1..]),
        };

        return .{ .headed = true, .kept = kept, .pragma = pragma, .tab = tab };
    }

    pub fn columns(comment: *const Comment) u32 {
        assert(comment.kept.len > 0);

        if (comment.pragma) return 0;

        const total = gap_columns + comment.width();

        assert(total > gap_columns);

        return total;
    }

    pub fn width(comment: *const Comment) u32 {
        assert(comment.kept.len > 0);

        const lead: u32 = if (comment.headed) comment_head.len else 0;
        const total = lead + text_columns(comment.kept, comment.tab);

        assert(total > 0);

        return total;
    }
};

pub const Region = struct {
    bytes: Range,
    resumes: bool,
    tokens: Run,
};

const Indentation = struct {
    source: u32,
    target: u32,
};

const gap_columns: u32 = "  ".len;
const indent_spaces: [64]u8 = @splat(' ');
pub const comment_head = "# ";
const typed = "type:";
const unbroken_space = "\u{a0}";

fn unspaced(content: []const u8) []const u8 {
    assert(content.len > 0);
    assert(content[0] != ' ');

    if (!std.mem.startsWith(u8, content, unbroken_space)) return content;

    var blank: u32 = unbroken_space.len;

    while (blank < content.len) : (blank += unbroken_space.len) {
        if (!std.mem.startsWith(u8, content[blank..], unbroken_space)) break;
    }

    assert(blank < content.len);

    const rest = content[blank..];
    if (std.mem.startsWith(u8, rest[scan.whitespace_scan(rest, 0)..], typed)) return content;
    if (rest[0] == ' ') return rest;
    return content[unbroken_space.len..];
}

pub fn yapf_pragma(source: []const u8, span: Span) ?Pragma {
    assert(span.end() <= source.len);
    assert(span.length > 0);

    const start = trivia.comment_text_start(source, span);

    assert(start <= span.end());

    const text = std.mem.trimEnd(u8, source[start..span.end()], scan.ascii_whitespace);
    if (!std.mem.startsWith(u8, text, "yapf:")) return null;

    var read: usize = "yapf:".len;

    while (read < text.len) : (read += 1) {
        const held = text[read];
        const blank = held == ' ' or held == '\t';
        if (!blank) break;
    }

    const tail = text[read..];
    if (std.mem.eql(u8, tail, "disable")) return .format_off;
    if (std.mem.eql(u8, tail, "enable")) return .format_on;
    return null;
}

pub fn statement_pragma(
    emitter: *const Emitter,
    bounds: struct { column: u32, position: u32 },
) bool {
    assert(bounds.position < emitter.tokens.len);
    assert(emitter.raw[bounds.position] == .comment);

    if (!emitter.heads_line(bounds.position)) return false;

    if (precedes_continuation_clause(emitter, .{
        .column = bounds.column,
        .position = bounds.position,
    })) return false;

    return !follows_decorator(emitter, bounds.position);
}

fn precedes_continuation_clause(
    emitter: *const Emitter,
    bounds: struct { column: u32, position: u32 },
) bool {
    assert(bounds.position < emitter.tokens.len);
    assert(emitter.raw[bounds.position] == .comment);

    const count: u32 = @intCast(emitter.tokens.len);
    var scan_at = bounds.position + 1;

    while (scan_at < count) : (scan_at += 1) {
        const kind = emitter.raw[scan_at];
        if (is_layout(kind)) continue;
        if (kind == .comment) continue;
        if (emitter.tokens[scan_at].length == 0) continue;

        if (emitter.line_indent(emitter.tokens[scan_at].offset) != bounds.column) return false;

        return switch (kind) {
            .elif_keyword, .else_keyword, .except_keyword, .finally_keyword => true,
            .identifier => is_case_clause(emitter, scan_at),
            else => false,
        };
    }

    return false;
}

fn is_case_clause(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .identifier);

    const bytes = emitter.tokens[position].text(emitter.source);
    if (!std.mem.eql(u8, bytes, "case")) return false;

    const end = emitter.wrap_end_from(.{ .from = position + 1 });
    return end < emitter.tokens.len and emitter.raw[end] == .colon;
}

fn follows_decorator(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .comment);

    var previous: ?u32 = null;
    var scan_at = position;

    while (scan_at > 0) {
        scan_at -= 1;

        const kind = emitter.raw[scan_at];
        if (kind == .indent) return false;
        if (kind == .dedent) return false;
        if (kind == .newline) continue;
        if (kind == .comment) continue;
        if (emitter.tokens[scan_at].length == 0) continue;

        previous = scan_at;

        break;
    }

    const tail = previous orelse return false;
    var head = tail;
    var cursor = tail;

    for (0..tail + 1) |_| {
        const kind = emitter.raw[cursor];

        if (is_close(kind)) {
            const opened = emitter.opened_at(cursor) orelse break;

            head = opened;

            if (opened == 0) break;

            cursor = opened - 1;

            continue;
        }

        if (is_layout(kind)) break;

        if (kind != .comment) {
            if (emitter.tokens[cursor].length > 0) head = cursor;
        }

        if (cursor == 0) break;

        cursor -= 1;
    }

    return emitter.raw[head] == .at;
}

pub fn format_off_end(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .comment);

    const count: u32 = @intCast(emitter.tokens.len);
    const column = emitter.line_indent(emitter.tokens[position].offset);
    var at_line_start = true;
    var depth: u32 = 0;
    var last = position;
    var scan_at = position + 1;

    while (scan_at < count) : (scan_at += 1) {
        const kind = emitter.raw[scan_at];

        if (is_layout(kind)) {
            if (depth == 0) {
                if (kind == .newline) at_line_start = true;
            }

            last = scan_at;

            continue;
        }

        const line_open = depth == 0 and at_line_start;

        if (line_open) {
            const held = emitter.line_indent(emitter.tokens[scan_at].offset);
            const on = held == column and emitter.pragma_at(scan_at) == .format_on;

            if (on) {
                if (statement_pragma(emitter, .{ .column = column, .position = scan_at })) {
                    assert(scan_at <= emitter.tokens.len);

                    return scan_at;
                }
            }

            if (held < column) return last;
            if (kind != .comment) at_line_start = false;
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        last = scan_at;
    }

    assert(last < count);

    return last;
}

pub fn push_region(
    emitter: *Emitter,
    region: *const Region,
) error{Overflow}!void {
    assert(region.tokens.first <= region.tokens.last);
    assert(region.tokens.last < emitter.tokens.len);
    assert(region.bytes.start <= region.bytes.end);
    assert(region.bytes.end <= emitter.source.len);

    const body = emitter.source[region.bytes.start..region.bytes.end];

    if (emitter.indent == 0) return emitter.arena.push(body);

    const break_first = std.mem.findScalar(u8, body, '\n') orelse return emitter.arena.push(body);

    try emitter.arena.push(body[0 .. break_first + 1]);

    const indentation: Indentation = .{
        .source = emitter.line_indent(emitter.tokens[region.tokens.first].offset),
        .target = emitter.indent * emitter.indent_width,
    };

    var at_line_start = true;
    var token_at = region.tokens.first;
    var offset: u32 = region.bytes.start + @as(u32, @intCast(break_first + 1));

    while (offset < region.bytes.end) {
        const tail = emitter.source[offset..region.bytes.end];
        const broken = std.mem.findScalar(u8, tail, '\n');
        const next: u32 = if (broken) |at|
            offset + @as(u32, @intCast(at + 1))
        else
            region.bytes.end;

        const line = emitter.source[offset..next];

        while (token_at <= region.tokens.last) : (token_at += 1) {
            if (emitter.tokens[token_at].end() > offset) break;

            const kind = emitter.raw[token_at];
            const code = !is_layout(kind) and kind != .comment;

            if (kind == .newline) {
                at_line_start = true;
            } else if (code) {
                at_line_start = false;
            } else {}
        }

        const in_token = token_at <= region.tokens.last and
            emitter.tokens[token_at].offset < offset;
        const raw_line = in_token or !at_line_start;

        if (raw_line) {
            try emitter.arena.push(line);
        } else {
            try push_region_line(emitter, line, indentation, region.resumes);
        }

        offset = next;
    }

    assert(offset == region.bytes.end);
}

fn push_region_line(
    emitter: *Emitter,
    line: []const u8,
    indentation: Indentation,
    resumes: bool,
) error{Overflow}!void {
    assert(line.len > 0);
    assert(indentation.target > 0);

    const has_lf = line[line.len - 1] == '\n';
    const has_crlf = has_lf and line.len >= 2 and line[line.len - 2] == '\r';
    const ending_length: usize = if (has_crlf) 2 else if (has_lf) 1 else 0;
    const content = line[0 .. line.len - ending_length];
    const ending = line[line.len - ending_length ..];
    var stripped: usize = 0;

    while (stripped < content.len) : (stripped += 1) {
        if (stripped == indentation.source) break;

        const byte = content[stripped];
        const blank = byte == ' ' or byte == '\t';
        if (!blank) break;
    }

    const rest = content[stripped..];
    const prefixing = rest.len > 0 or (ending_length == 0 and resumes);

    if (prefixing) {
        try push_spaces(emitter, indentation.target);
        try emitter.arena.push(rest);
    }

    try emitter.arena.push(ending);
}

fn push_spaces(emitter: *Emitter, count: u32) error{Overflow}!void {
    assert(count > 0);
    assert(count <= 1024);

    var remaining = count;

    while (remaining > 0) {
        const chunk = @min(remaining, @as(u32, indent_spaces.len));

        try emitter.arena.push(indent_spaces[0..chunk]);

        remaining -= chunk;
    }
}

test "a comment keeps the text and the columns ruff counts" {
    const spaced: Comment = .of("# c \t\u{a0}");

    try std.testing.expectEqualStrings("# c", spaced.kept);
    try std.testing.expectEqual(5, spaced.columns());
    try std.testing.expect(!spaced.headed);

    const tight: Comment = .of("#c  ");

    try std.testing.expectEqualStrings("c", tight.kept);
    try std.testing.expectEqual(3, tight.width());
    try std.testing.expect(tight.headed);

    const empty: Comment = .of("#   ");

    try std.testing.expectEqualStrings("#", empty.kept);
    try std.testing.expect(!empty.headed);

    const barred: Comment = .of("#| c");

    try std.testing.expect(!barred.headed);

    const unbroken: Comment = .of("#\u{a0}c");

    try std.testing.expectEqualStrings("c", unbroken.kept);
    try std.testing.expect(unbroken.headed);

    const typed_comment: Comment = .of("#\u{a0}type: ignore");

    try std.testing.expectEqualStrings("\u{a0}type: ignore", typed_comment.kept);
    try std.testing.expect(typed_comment.pragma);
    try std.testing.expectEqual(0, typed_comment.columns());

    const wide: Comment = .of("# \u{4e2d}");

    try std.testing.expectEqual(6, wide.columns());
}

const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;

pub const Checked = struct {
    end: u32 = 0,
    held: bool = false,
    start: u32 = std.math.maxInt(u32),

    fn answers(checked: *const Checked, offset: u32) bool {
        assert(checked.start == std.math.maxInt(u32) or checked.start <= checked.end);
        assert(offset < std.math.maxInt(u32));

        return checked.start <= offset and offset <= checked.end;
    }
};

const Line = struct {
    end: u32,
    start: u32,
};

const spaces = " \t\x0b\x0c\r\n";

pub fn holds(context: *const Context, offset: u32) bool {
    const source = context.source;

    assert(context.dialect.typed());
    assert(offset <= source.len);

    const checked = context.suppressed orelse return holds_above(context, offset);

    if (!checked.answers(offset)) {
        checked.* = .{
            .end = line_end(source, offset),
            .held = holds_above(context, offset),
            .start = line_start(source, offset),
        };
    }

    return checked.held;
}

fn holds_above(context: *const Context, offset: u32) bool {
    const source = context.source;

    assert(context.dialect.typed());
    assert(offset <= source.len);

    if (file_unchecked(context)) return true;

    var limit = line_start(source, offset);
    var token = tokens_before(context, limit);

    for (0..source.len) |_| {
        if (limit == 0) return false;

        const line: Line = .{ .end = limit - 1, .start = line_start(source, limit - 1) };

        for (0..context.tokens.len) |_| {
            if (token == 0) break;
            if (context.tokens[token - 1].end() <= line.start) break;

            token -= 1;

            if (context.raw[token] != .comment) continue;
            if (directs(context.token_text(@intCast(token)))) return true;
        }

        const written = std.mem.trim(u8, source[line.start..line.end], " \t\r\x0b\x0c");
        const skipped = written.len == 0 or std.mem.startsWith(u8, written, "//");
        if (!skipped) return false;

        limit = line.start;
    }

    unreachable;
}

fn directs(comment: []const u8) bool {
    assert(comment.len >= 2);
    assert(comment.len <= std.math.maxInt(u32));

    const single = std.mem.startsWith(u8, comment, "//");
    const line = if (single) comment[2..] else line_last(comment);

    const head = if (single)
        std.mem.trimStart(u8, line, "/")
    else
        std.mem.trimStart(u8, std.mem.trimStart(u8, line, spaces), "/*");

    const directive = std.mem.trimStart(u8, head, spaces);

    if (std.mem.startsWith(u8, directive, "@ts-ignore")) return true;
    return std.mem.startsWith(u8, directive, "@ts-expect-error");
}

fn file_unchecked(context: *const Context) bool {
    assert(context.raw.len == context.tokens.len);
    assert(context.dialect.typed());

    var result = false;

    for (context.raw, context.tokens) |kind, token| {
        if (kind != .comment) return result;

        const name = pragma_name(token.text(context.source)) orelse continue;

        if (std.ascii.eqlIgnoreCase(name, "ts-nocheck")) {
            result = true;
        } else if (std.ascii.eqlIgnoreCase(name, "ts-check")) {
            result = false;
        } else {}
    }

    return result;
}

fn pragma_name(comment: []const u8) ?[]const u8 {
    assert(comment.len >= 2);
    assert(comment.len <= std.math.maxInt(u32));

    if (!std.mem.startsWith(u8, comment, "//")) return null;

    const slashed = std.mem.startsWith(u8, comment[2..], "/");
    const text = std.mem.trimStart(u8, comment[if (slashed) 3 else 2..], spaces);
    if (!std.mem.startsWith(u8, text, "@")) return null;

    const end = std.mem.findAny(u8, text, spaces ++ ":") orelse text.len;
    return text[1..end];
}

fn line_end(source: []const u8, offset: u32) u32 {
    assert(offset <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const found = std.mem.findAnyPos(u8, source, offset, "\r\n") orelse source.len;

    assert(found >= offset);

    return @intCast(found);
}

fn line_last(comment: []const u8) []const u8 {
    assert(comment.len >= 2);
    assert(comment.len <= std.math.maxInt(u32));

    const start = line_start(comment, @intCast(comment.len));

    return comment[start..];
}

fn line_start(source: []const u8, offset: u32) u32 {
    assert(offset <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const found = std.mem.findLastAny(u8, source[0..offset], "\r\n") orelse return 0;
    assert(found < offset);

    return @intCast(found + 1);
}

fn tokens_before(context: *const Context, offset: u32) u32 {
    assert(offset <= context.source.len);
    assert(context.raw.len == context.tokens.len);

    var low: u32 = 0;
    var high: u32 = @intCast(context.tokens.len);

    for (0..33) |_| {
        if (low == high) return low;

        const middle = low + (high - low) / 2;

        if (context.tokens[middle].offset < offset) {
            low = middle + 1;
        } else {
            high = middle;
        }
    }

    unreachable;
}

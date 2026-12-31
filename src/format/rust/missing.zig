const std = @import("std");
const assert = std.debug.assert;
const Builder = @import("text.zig").Builder;
const Context = @import("context.zig").Context;
const Indent = @import("shape.zig").Indent;
const Range = @import("unit.zig").Range;
const Slice = @import("classes.zig").Slice;
const Slices = @import("classes.zig").Slices;
const is_blank = @import("text.zig").is_blank;
const is_last_block = @import("comment.zig").is_last_block;
const line_last_width = @import("text.zig").line_last_width;
const newline_count = @import("text.zig").newline_count;
const trim = @import("text.zig").trim;
const trim_end = @import("text.zig").trim_end;
const whitespace_at = @import("text.zig").whitespace_at;
pub const Last = enum { bare, indented, whole };

pub const Missing = struct {
    context: *const Context,
    end: u32,
    indent: Indent,
    last: Last,
    out: *Builder,
    start: u32,

    fn code_push(missing: *const Missing, status: *Status, slice: *const Slice) Error!void {
        const text = missing.gap();
        const end = slice.start + slice.text.len;
        const fenced = missing.front();

        assert(status.line_start <= end);

        var at = slice.start;

        for (slice.text) |_| {
            if (at == fenced.start) at = @max(at, fenced.end);
            if (at >= end) break;

            const space = whitespace_at(text, at);
            const trails = space > 0 and status.space == null;

            if (text[at] == '\n') {
                const line = text[status.line_start .. status.space orelse at];
                const keeps = line.len > 0 and missing.context.unit.definition;
                if (keeps) try missing.out.break_set(.written);

                try missing.out.push(line);
                try missing.out.push_byte('\n');

                status.line_start = at + 1;
                status.space = null;
            } else if (trails) {
                status.space = at;
            } else {
                status.space = null;
            }

            at += @max(space, 1);
        }

        const rest = trim(text[status.line_start..end]);

        status.line_start = end;
        if (rest.len == 0) return;

        try missing.out.push_indent(missing.context.config(), missing.indent);
        try missing.out.push(rest);
    }

    fn comment_push(missing: *const Missing, status: *Status, slice: *const Slice) Error!void {
        const config = missing.context.config();
        const text = missing.gap();
        const before = byte_before(missing.context.unit.source, missing.start + slice.start);
        const breaks = before == null or before == '{' or before == '\n';
        const end = slice.start + slice.text.len;

        assert(slice.comment);
        assert(end <= text.len);

        if (breaks) {
            if (before == '{') try missing.out.push_byte('\n');

            try missing.out.push_indent(config, missing.indent);
            try missing.out.push(try rewritten(missing.context, slice.text, missing.indent));
        } else if (std.mem.startsWith(u8, text, "\n")) {
            try missing.out.push_byte(' ');

            const width = line_last_width(missing.out.done(), config.tab_spaces);
            const indent: Indent = .of_width(config, width);

            try missing.out.push(try rewritten(missing.context, slice.text, indent));
        } else {
            try missing.out.push_byte(' ');
            try beside_push(missing.context, missing.out, slice.text, missing.indent);
        }

        status.line_start = end;
        status.space = null;

        const rest = std.mem.trimStart(u8, text[end..], " \t");
        const lined = rest.len > 0 and (rest[0] == '\n' or rest[0] == '\r');
        const settled = lined and is_last_block(slice.text);
        if (settled) return;

        try missing.out.push_byte('\n');
    }

    fn front(missing: *const Missing) Range {
        const held = missing.context.unit.front();
        const inside = missing.start <= held.start and held.end <= missing.end;

        assert(held.start <= held.end);

        if (!inside) return .{ .end = 0, .start = 0 };

        return .{ .end = held.end - missing.start, .start = held.start - missing.start };
    }

    fn gap(missing: *const Missing) []const u8 {
        assert(missing.start <= missing.end);

        return missing.context.unit.slice(.{ .end = missing.end, .start = missing.start });
    }

    pub fn push(missing: *const Missing) Error!void {
        assert(missing.start <= missing.end);

        if (missing.start == missing.end) {
            if (missing.out.length > 0) try missing.push_last(&.{ .last = "", .whole = "" });

            return;
        }

        const held = missing.gap();

        if (is_blank(held)) {
            if (held.len == missing.context.unit.source.len) return;

            try spaces_push(missing.out, newline_count(held));
            try missing.push_last(&.{ .last = "", .whole = held });

            return;
        }

        var slices: Slices = .init_behind(held, missing.front().end);
        var status: Status = .{ .line_start = 0, .space = null };

        for (0..held.len + 1) |_| {
            const slice = slices.next() orelse break;

            if (slice.comment) {
                try missing.comment_push(&status, &slice);
                continue;
            }

            const count = newline_count(slice.text);
            const blank = count > 0 and is_blank(slice.text);

            if (blank) {
                try spaces_push(missing.out, count);
                status.line_start = slice.start + slice.text.len;
            } else {
                try missing.code_push(&status, &slice);
            }
        }

        try missing.push_last(&.{ .last = held[status.line_start..], .whole = held });
    }

    fn push_last(
        missing: *const Missing,
        options: *const struct { last: []const u8, whole: []const u8 },
    ) Error!void {
        assert(options.last.len <= options.whole.len);

        if (missing.last == .whole) return missing.out.push(options.last);

        try missing.out.push(trim_end(options.last));

        const lined = options.last.len == options.whole.len and missing.out.length > 0;
        if (lined) try missing.out.push_byte('\n');
        if (missing.last == .bare) return;

        try missing.out.push_indent(missing.context.config(), missing.indent);
    }
};

const Error = error{Exhausted};

const Status = struct {
    line_start: usize,
    space: ?usize,
};

const newlines_least: u32 = 1;
const newlines_most: u32 = 2;

pub fn beside_push(
    context: *const Context,
    out: *Builder,
    comment: []const u8,
    indent: Indent,
) Error!void {
    assert(comment.len > 0);
    assert(indent.valid());

    const end = std.mem.findScalar(u8, comment, '\n') orelse comment.len;

    try out.push(comment[0..end]);

    if (end + 1 >= comment.len) return;

    try out.push_line(context.config(), indent);
    try out.push(try rewritten(context, comment[end + 1 ..], indent));
}

fn byte_before(source: []const u8, offset: usize) ?u8 {
    assert(offset <= source.len);

    const held = std.mem.trimEnd(u8, source[0..offset], " \t");
    if (held.len == 0) return null;

    return held[held.len - 1];
}

pub fn rewritten(context: *const Context, comment: []const u8, indent: Indent) Error![]const u8 {
    assert(comment.len > 0);
    assert(indent.valid());

    return context.commenter().rewritten(comment, &.{
        .doc = false,
        .indent = indent,
    }) catch |failure| switch (failure) {
        error.Exhausted => error.Exhausted,
        error.Unfit => comment,
    };
}

pub fn spaces_push(out: *Builder, count: u32) Error!void {
    assert(count <= std.math.maxInt(u32) / 2);

    const held = out.done();
    const kept = std.mem.trimEnd(u8, held, "\n").len;
    const offset: u32 = @intCast(held.len - kept);

    assert(offset <= held.len);

    const wanted = std.math.clamp(count +| offset, newlines_least, newlines_most);

    try out.push_repeated('\n', wanted -| offset);
}

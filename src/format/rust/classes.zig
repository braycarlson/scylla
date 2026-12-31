const std = @import("std");
const assert = std.debug.assert;
const Break = @import("text.zig").Break;
const Shape = @import("shape.zig").Shape;
const text_module = @import("text.zig");
const whitespace_at = text_module.whitespace_at;
const width_of = text_module.width_of;

pub const Class = enum {
    comment,
    comment_end,
    comment_start,
    comment_string,
    comment_string_end,
    comment_string_start,
    normal,
    string,
    string_end,
    string_start,

    pub fn inside_comment(class: Class) bool {
        return switch (class) {
            .comment, .comment_string, .comment_string_end, .comment_string_start => true,
            else => false,
        };
    }

    pub fn is_comment(class: Class) bool {
        return switch (class) {
            .comment_end, .comment_start => true,
            else => class.inside_comment(),
        };
    }

    pub fn is_commented_string(class: Class) bool {
        return class == .comment_string or class == .comment_string_start;
    }

    pub fn is_string(class: Class) bool {
        return class == .string or class == .string_start;
    }
};

pub const Classes = struct {
    at: usize,
    status: Status,
    text: []const u8,

    pub const Item = struct {
        at: usize,
        class: Class,
    };

    const Status = union(enum) {
        block_comment: u32,
        block_comment_closing: u32,
        block_comment_opening: u32,
        char,
        char_escape,
        line_comment,
        normal,
        raw_prefix: u32,
        raw_string: u32,
        raw_suffix: u32,
        string,
        string_escape,
        string_in_comment: u32,
    };

    pub fn init(text: []const u8) Classes {
        return .{ .at = 0, .status = .normal, .text = text };
    }

    fn closes_raw(classes: *const Classes, sharps: u32) bool {
        assert(sharps > 0);
        assert(classes.at <= classes.text.len);

        const rest = classes.text[classes.at..];
        if (rest.len < sharps) return false;

        return for (rest[0..sharps]) |byte| {
            if (byte != '#') break false;
        } else true;
    }

    pub fn next(classes: *Classes) ?Item {
        assert(classes.at <= classes.text.len);

        if (classes.at == classes.text.len) return null;

        const at = classes.at;
        const byte = classes.text[at];

        classes.at += 1;

        const class: Class = switch (classes.status) {
            .normal => classes.next_normal(byte),
            .block_comment,
            .block_comment_closing,
            .block_comment_opening,
            .line_comment,
            .string_in_comment,
            => classes.next_comment(byte),
            .char, .char_escape => classes.next_char(byte),
            .raw_prefix, .raw_string, .raw_suffix => classes.next_raw(byte),
            .string, .string_escape => classes.next_string(byte),
        };

        assert(classes.at == at + 1);

        return .{ .at = at, .class = class };
    }

    fn next_char(classes: *Classes, byte: u8) Class {
        assert(classes.status == .char or classes.status == .char_escape);

        classes.status = if (classes.status == .char_escape) .char else switch (byte) {
            '\\' => .char_escape,
            '\'' => .normal,
            else => .char,
        };

        assert(classes.status != .string);

        return .normal;
    }

    fn next_comment(classes: *Classes, byte: u8) Class {
        assert(classes.at > 0);

        const peeked = classes.peek(0);
        const closes = byte == '*' and peeked == '/';

        switch (classes.status) {
            .block_comment => |depth| {
                const opens = byte == '/' and peeked == '*';

                if (closes) {
                    classes.status = .{ .block_comment_closing = depth -| 1 };
                } else if (opens) {
                    classes.status = .{ .block_comment_opening = depth + 1 };
                } else if (byte == '"') {
                    classes.status = .{ .string_in_comment = depth };
                } else {
                    assert(classes.status == .block_comment);
                }

                return .comment;
            },
            .block_comment_closing => |depth| {
                classes.status = if (depth == 0) .normal else .{ .block_comment = depth };

                return if (depth == 0) .comment_end else .comment;
            },
            .block_comment_opening => |depth| {
                classes.status = .{ .block_comment = depth };

                return .comment;
            },
            .line_comment => {
                if (byte != '\n') return .comment;

                classes.status = .normal;

                return .comment_end;
            },
            .string_in_comment => |depth| {
                if (byte == '"') {
                    classes.status = .{ .block_comment = depth };
                } else if (closes) {
                    classes.status = .{ .block_comment_closing = depth -| 1 };

                    return .comment;
                } else {
                    assert(classes.status == .string_in_comment);
                }

                return .comment_string;
            },
            else => unreachable,
        }
    }

    fn next_normal(classes: *Classes, byte: u8) Class {
        assert(classes.status == .normal);
        assert(classes.at > 0);

        switch (byte) {
            '"' => {
                classes.status = .string;

                return .string;
            },
            '\'' => {
                if (classes.quotes_char()) classes.status = .char;
            },
            '/' => {
                const peeked = classes.peek(0);

                if (peeked == '*') {
                    classes.status = .{ .block_comment_opening = 1 };

                    return .comment_start;
                }

                if (peeked == '/') {
                    classes.status = .line_comment;

                    return .comment_start;
                }
            },
            'r' => {
                if (classes.opens_raw()) {
                    classes.status = .{ .raw_prefix = 0 };

                    return .string;
                }
            },
            else => {},
        }

        return .normal;
    }

    fn next_raw(classes: *Classes, byte: u8) Class {
        assert(classes.at > 0);

        switch (classes.status) {
            .raw_prefix => |sharps| {
                classes.status = switch (byte) {
                    '#' => .{ .raw_prefix = sharps + 1 },
                    '"' => .{ .raw_string = sharps },
                    else => .normal,
                };

                return .string;
            },
            .raw_string => |sharps| {
                if (byte != '"') return .string;

                if (sharps == 0) {
                    classes.status = .normal;

                    return .normal;
                }

                if (classes.closes_raw(sharps)) classes.status = .{ .raw_suffix = sharps };

                return .string;
            },
            .raw_suffix => |sharps| {
                const more = byte == '#' and sharps > 1;

                classes.status = if (more) .{ .raw_suffix = sharps - 1 } else .normal;

                return if (more) .string else .normal;
            },
            else => unreachable,
        }
    }

    fn next_string(classes: *Classes, byte: u8) Class {
        assert(classes.status == .string or classes.status == .string_escape);

        classes.status = if (classes.status == .string_escape) .string else switch (byte) {
            '"' => .normal,
            '\\' => .string_escape,
            else => .string,
        };

        assert(classes.status != .char);

        return .string;
    }

    fn opens_raw(classes: *const Classes) bool {
        assert(classes.at <= classes.text.len);

        for (classes.text[classes.at..]) |byte| {
            if (byte == '"') return true;
            if (byte != '#') return false;
        }

        return false;
    }

    fn peek(classes: *const Classes, ahead: u32) u8 {
        assert(classes.at <= classes.text.len);
        assert(ahead <= 8);

        const at = classes.at + ahead;

        return if (at < classes.text.len) classes.text[at] else 0;
    }

    fn quotes_char(classes: *const Classes) bool {
        assert(classes.at <= classes.text.len);

        const byte = classes.peek(0);
        if (byte == '\\') return true;
        if (byte == 0) return false;

        const width = std.math.clamp(@as(u32, @clz(~byte)), 1, 4);

        assert(width <= 4);

        return classes.peek(width) == '\'';
    }
};

pub const LineClasses = struct {
    classes: Classes,

    pub const Line = struct {
        class: Class,
        ending: Break,
        text: []const u8,
    };

    pub fn init(text: []const u8) LineClasses {
        assert(text.len <= std.math.maxInt(u32));

        return .{ .classes = .init(text) };
    }

    fn class_over(pair: *const struct { first: Class, last: Class }) Class {
        const held: Class = switch (pair.first) {
            .comment => if (pair.last == .comment_string) .comment_string_start else pair.last,
            .comment_string => if (pair.last == .comment) .comment_string_end else pair.last,
            .normal => if (pair.last == .string) .string_start else pair.last,
            .string => if (pair.last == .normal) .string_end else pair.last,
            else => pair.last,
        };

        assert(held.is_comment() == pair.last.is_comment());

        return held;
    }

    pub fn next(lines: *LineClasses) ?Line {
        const classes = &lines.classes;

        assert(classes.at <= classes.text.len);

        const first = classes.next() orelse return null;
        var item = first;

        for (first.at..classes.text.len) |_| {
            if (classes.text[item.at] == '\n') break;

            item = classes.next() orelse break;
        }

        const broken = classes.text[item.at] == '\n';
        const end = if (broken) item.at else classes.at;
        const line = classes.text[first.at..end];

        if (broken) {
            const ending: Break = .of(line);

            return .{
                .class = class_over(&.{ .first = first.class, .last = item.class }),
                .ending = ending,
                .text = line[0 .. line.len - ending.returns()],
            };
        }

        return .{
            .class = item.class,
            .ending = .plain,
            .text = std.mem.cutSuffix(u8, line, "\r") orelse line,
        };
    }
};

pub const Slice = struct {
    comment: bool,
    start: u32,
    text: []const u8,
};

pub const Slices = struct {
    comment_last: bool,
    end: usize,
    front: u32,
    text: []const u8,

    pub fn init(text: []const u8) Slices {
        assert(text.len <= std.math.maxInt(u32));

        return .init_behind(text, 0);
    }

    pub fn init_behind(text: []const u8, front: u32) Slices {
        assert(front <= text.len);
        assert(text.len <= std.math.maxInt(u32));

        return .{ .comment_last = true, .end = 0, .front = front, .text = text };
    }

    pub fn next(slices: *Slices) ?Slice {
        assert(slices.end <= slices.text.len);

        if (slices.end == slices.text.len) return null;

        const start = slices.end;
        const from = @max(start, slices.front);
        const rest = slices.text[from..];
        const end = if (rest.len > 0) from + slices.slice_end(rest) else from;

        slices.comment_last = !slices.comment_last;
        slices.end = end;

        assert(start <= end);

        return .{
            .comment = slices.comment_last,
            .start = @intCast(start),
            .text = slices.text[start..end],
        };
    }

    fn slice_end(slices: *const Slices, rest: []const u8) u32 {
        assert(rest.len > 0);

        const lines = !slices.comment_last and std.mem.startsWith(u8, rest, "//");
        var classes: Classes = .init(rest);
        var space: ?usize = null;

        const end = for (0..rest.len) |_| {
            const item = classes.next() orelse break space orelse rest.len;
            const byte = rest[item.at];
            const connects = lines and (byte == ' ' or byte == '\t');

            if (connects) {
                if (space == null) space = item.at;
                continue;
            }

            if (item.class.is_comment() == slices.comment_last) {
                const length = space orelse item.at;
                const ended = length == 0 and classes.at == rest.len;

                break if (ended) rest.len else length;
            }

            space = null;
        } else space orelse rest.len;

        assert(end <= rest.len);

        return @intCast(end);
    }
};

pub const Pieces = struct {
    classes: Classes,
    held: ?Classes.Item,

    pub fn init(text: []const u8) Pieces {
        assert(text.len <= std.math.maxInt(u32));

        var classes: Classes = .init(text);
        const held = classes.next();

        return .{ .classes = classes, .held = held };
    }

    pub fn next(pieces: *Pieces) ?Slice {
        const first = pieces.held orelse return null;
        const text = pieces.classes.text;
        const comment = first.class == .comment_start;

        assert(first.at < text.len);

        var item = pieces.classes.next();

        for (first.at..text.len) |_| {
            const held = item orelse break;
            const more = if (comment) held.class.inside_comment() else !held.class.is_comment();

            if (!more) {
                if (comment) item = pieces.classes.next();
                break;
            }

            item = pieces.classes.next();
        }

        pieces.held = item;

        const end = if (item) |held| held.at else text.len;

        return .{ .comment = comment, .start = @intCast(first.at), .text = text[first.at..end] };
    }
};

const Reduced = struct {
    at: usize,
    block: bool,
    line_seen: bool,
    pieces: Pieces,
    text: []const u8,

    fn init(text: []const u8) Reduced {
        assert(text.len <= std.math.maxInt(u32));

        return .{
            .at = 0,
            .block = false,
            .line_seen = false,
            .pieces = .init(text),
            .text = "",
        };
    }

    fn next(reduced: *Reduced) ?u8 {
        const limit = reduced.pieces.classes.text.len + 1;

        for (0..limit) |_| {
            if (reduced.next_inside()) |byte| return byte;

            for (0..limit) |_| {
                const piece = reduced.pieces.next() orelse return null;
                if (!piece.comment) continue;

                reduced.at = 0;
                reduced.block = std.mem.startsWith(u8, piece.text, "/*");
                reduced.line_seen = false;
                reduced.text = comment_body(piece.text);
                break;
            }
        }

        return null;
    }

    fn next_inside(reduced: *Reduced) ?u8 {
        assert(reduced.at <= reduced.text.len);

        for (0..reduced.text.len + 1) |_| {
            const continued = reduced.block and reduced.line_seen;
            if (continued) reduced.star_skip();

            if (reduced.at >= reduced.text.len) return null;

            const byte = reduced.text[reduced.at];
            const space = whitespace_at(reduced.text, reduced.at);

            if (byte == '\n') reduced.line_seen = true;

            if (space == 0) {
                reduced.at += 1;

                return byte;
            }

            reduced.at += space;
        }

        return null;
    }

    fn space_skip(reduced: *Reduced) void {
        assert(reduced.at <= reduced.text.len);

        for (0..reduced.text.len) |_| {
            const space = whitespace_at(reduced.text, reduced.at);
            if (space == 0) break;

            reduced.at += space;
        }
    }

    fn star_skip(reduced: *Reduced) void {
        assert(reduced.block);

        reduced.space_skip();

        const starred = reduced.at < reduced.text.len and reduced.text[reduced.at] == '*';

        reduced.at += @intFromBool(starred);
    }
};

pub const Fitting = struct {
    shape: Shape,
    tab_spaces: u32,
    width_max: u32,
};

fn comment_body(comment: []const u8) []const u8 {
    assert(comment.len >= 2);
    assert(comment[0] == '/');

    if (std.mem.startsWith(u8, comment, "///")) return comment[3..];
    if (std.mem.startsWith(u8, comment, "//!")) return comment[3..];
    if (std.mem.startsWith(u8, comment, "//")) return comment[2..];

    const doubled = std.mem.startsWith(u8, comment, "/**") and
        !std.mem.startsWith(u8, comment, "/**/");

    const marked = doubled or std.mem.startsWith(u8, comment, "/*!");
    const start: u32 = if (marked) 3 else 2;
    const end = @max(start, comment.len -| 2);

    return comment[@min(start, comment.len)..@min(end, comment.len)];
}

pub fn comments_changed(pair: *const struct { after: []const u8, before: []const u8 }) bool {
    assert(pair.before.len <= std.math.maxInt(u32));
    assert(pair.after.len <= std.math.maxInt(u32));

    const commented = has_comment(pair.before) or has_comment(pair.after);
    if (!commented) return false;

    var left: Reduced = .init(pair.before);
    var right: Reduced = .init(pair.after);

    for (0..pair.before.len + 1) |_| {
        const left_byte = left.next();
        const right_byte = right.next();
        if (left_byte != right_byte) return true;
        if (left_byte == null) return false;
    }

    return false;
}

pub fn comments_resized(pair: *const struct { after: []const u8, before: []const u8 }) bool {
    assert(pair.before.len <= std.math.maxInt(u32));
    assert(pair.after.len <= std.math.maxInt(u32));

    return comments_width(pair.before) != comments_width(pair.after);
}

fn comments_width(text: []const u8) u32 {
    assert(text.len <= std.math.maxInt(u32));

    var held: Reduced = .init(text);
    var count: u32 = 0;

    for (0..text.len) |_| {
        _ = held.next() orelse break;
        count += 1;
    }

    assert(count <= text.len);

    return count;
}

pub fn ends_in_line_comment(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    var classes: Classes = .init(text);

    for (0..text.len) |_| _ = classes.next() orelse break;

    assert(classes.at == text.len);

    return classes.status == .line_comment;
}

pub fn find_comment_end(text: []const u8) ?usize {
    assert(text.len <= std.math.maxInt(u32));

    var classes: Classes = .init(text);

    for (0..text.len) |_| {
        const item = classes.next() orelse break;
        if (item.class == .normal) return item.at;
        if (item.class == .string) return item.at;
    }

    assert(classes.at == text.len);

    return if (classes.status == .normal) text.len else null;
}

pub fn find_uncommented(options: *const struct { needle: []const u8, text: []const u8 }) ?usize {
    assert(options.text.len <= std.math.maxInt(u32));
    assert(options.needle.len > 0);
    assert(options.needle.len <= 16);

    var classes: Classes = .init(options.text);
    var matched: usize = 0;

    const end = for (0..options.text.len) |_| {
        const item = classes.next() orelse break options.text.len;
        if (matched == options.needle.len) break item.at;

        const code = item.class == .normal or item.class == .string;
        const matches = code and options.text[item.at] == options.needle[matched];

        matched = if (matches) matched + 1 else 0;
    } else options.text.len;

    const start: ?usize = if (matched == options.needle.len) end - options.needle.len else null;

    if (start) |at| assert(at + options.needle.len <= options.text.len);

    return start;
}

pub fn find_uncommented_last(
    options: *const struct { needle: []const u8, text: []const u8 },
) ?usize {
    assert(options.text.len <= std.math.maxInt(u32));
    assert(options.needle.len > 0);

    var held = find_uncommented(&.{
        .needle = options.needle,
        .text = options.text,
    }) orelse return null;

    for (0..options.text.len) |_| {
        const more = find_uncommented(&.{
            .needle = options.needle,
            .text = options.text[held + 1 ..],
        }) orelse break;

        held += more + 1;
    }

    assert(held + options.needle.len <= options.text.len);

    return held;
}

pub fn fits(text: []const u8, fitting: *const Fitting) bool {
    assert(text.len <= std.math.maxInt(u32));
    assert(fitting.shape.valid());
    assert(fitting.tab_spaces > 0);

    const shape = fitting.shape;
    const whole = !has_comment(text);
    const line_most = shape.used_width() + shape.width;
    var lines: LineClasses = .init(text);
    var last: []const u8 = "";
    var line_count: u32 = 0;

    for (0..text.len + 1) |_| {
        const line = lines.next() orelse break;
        const skipped = !whole and line.class.is_comment();
        if (skipped) continue;

        const width_max = if (line_count == 0) shape.width else fitting.width_max;
        if (width_of(line.text) > width_max) return false;

        last = line.text;
        line_count += 1;
    }

    if (line_count == 0) return true;
    if (std.mem.endsWith(u8, text, "\n")) return true;
    if (line_count == 1) return true;

    return text_module.line_last_width(last, fitting.tab_spaces) <= line_most;
}

pub fn has_comment(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    var at: u32 = 0;

    const slashed = for (0..text.len) |_| {
        const slash = std.mem.findScalarPos(u8, text, at, '/') orelse break false;
        if (slash + 1 >= text.len) break false;
        if (text[slash + 1] == '/') break true;
        if (text[slash + 1] == '*') break true;

        at = @intCast(slash + 1);
    } else false;

    if (!slashed) return false;

    var classes: Classes = .init(text);

    return for (0..text.len) |_| {
        const item = classes.next() orelse break false;
        if (item.class.is_comment()) break true;
    } else false;
}

pub fn indents_next(class: Class) bool {
    if (class.is_string()) return false;
    return !class.is_commented_string();
}

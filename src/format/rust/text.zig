const std = @import("std");
const assert = std.debug.assert;
const Config = @import("shape.zig").Config;
const Indent = @import("shape.zig").Indent;
const Shape = @import("shape.zig").Shape;
const StaticAllocator = @import("../../stdx.zig").StaticAllocator;
const columns_of = @import("width.zig").columns_of;
const unicode = @import("../../text.zig").unicode;

pub const Arena = struct {
    bytes: []u8,
    used: u32,

    pub fn init(gpa: std.mem.Allocator, capacity: u32) std.mem.Allocator.Error!Arena {
        assert(capacity > 0);

        const bytes = try StaticAllocator.reserve(u8, gpa, capacity);

        assert(bytes.len == capacity);

        return .{ .bytes = bytes, .used = 0 };
    }

    pub fn deinit(arena: *Arena, gpa: std.mem.Allocator) void {
        assert(arena.bytes.len > 0);
        assert(arena.used <= arena.bytes.len);

        StaticAllocator.release(u8, gpa, arena.bytes);
        arena.* = undefined;
    }

    pub fn builder(arena: *Arena) Builder {
        assert(arena.used <= arena.bytes.len);

        return .{ .arena = arena, .capacity = 0, .length = 0, .start = arena.used };
    }

    pub fn copied(arena: *Arena, text: []const u8) error{Exhausted}![]const u8 {
        assert(arena.used <= arena.bytes.len);

        return arena.joined(&.{text});
    }

    pub fn holds(arena: *const Arena, text: []const u8) bool {
        assert(arena.used <= arena.bytes.len);

        if (text.len == 0) return false;

        const base = @intFromPtr(arena.bytes.ptr);
        const at = @intFromPtr(text.ptr);
        if (at < base) return false;

        return at < base + arena.bytes.len;
    }

    pub fn joined(arena: *Arena, parts: []const []const u8) error{Exhausted}![]const u8 {
        assert(parts.len > 0);
        assert(arena.used <= arena.bytes.len);

        var length: usize = 0;

        for (parts) |part| length += part.len;

        if (length > arena.bytes.len - arena.used) return error.Exhausted;

        const start = arena.used;
        var at: usize = start;

        for (parts) |part| {
            @memcpy(arena.bytes[at..][0..part.len], part);
            at += part.len;
        }

        arena.used = @intCast(at);

        return arena.bytes[start..at];
    }

    pub fn release(arena: *Arena, mark: u32) void {
        assert(mark <= arena.used);
        assert(arena.used <= arena.bytes.len);

        arena.used = mark;
    }

    pub fn settled(arena: *Arena, mark: u32, text: []const u8) []const u8 {
        assert(mark <= arena.used);
        assert(text.len <= arena.bytes.len);

        if (!arena.holds(text)) {
            arena.used = mark;

            return text;
        }

        const from = @intFromPtr(text.ptr) - @intFromPtr(arena.bytes.ptr);
        if (from < mark) {
            arena.used = mark;

            return text;
        }

        const target = arena.bytes[mark..][0..text.len];
        if (from > mark) @memmove(target, text);

        arena.used = @intCast(mark + text.len);

        return target;
    }
};

pub const Break = enum(u2) {
    plain,
    skipped,
    written,
    bare,

    const longest = "\r\r\r\n";

    pub fn of(line: []const u8) Break {
        assert(line.len <= std.math.maxInt(u32));

        const count = line.len - std.mem.trimEnd(u8, line, "\r").len;

        return @fromBackingInt(@intCast(@min(count, longest.len - 1)));
    }

    pub fn outer(held: Break) Break {
        return if (held == .skipped) .written else .plain;
    }

    pub fn returns(held: Break) usize {
        const count: usize = @backingInt(held);

        assert(count < longest.len);

        return count;
    }

    pub fn text(held: Break) []const u8 {
        const line_break = longest[longest.len - 1 - held.returns() ..];

        assert(line_break.len > 0);

        return line_break;
    }
};

pub const Builder = struct {
    arena: *Arena,
    capacity: u32,
    length: u32,
    start: u32,

    pub fn break_set(builder: *Builder, line_break: Break) error{Exhausted}!void {
        const held = std.mem.cutSuffix(u8, builder.done(), "\n") orelse return;
        const length = held.len - Break.of(held).returns();

        assert(length < builder.length);

        builder.truncate(@intCast(length));
        try builder.push(line_break.text());
    }

    pub fn done(builder: *const Builder) []const u8 {
        assert(builder.length <= builder.capacity);

        return builder.arena.bytes[builder.start..][0..builder.length];
    }

    pub fn ends_with(builder: *const Builder, suffix: []const u8) bool {
        assert(suffix.len > 0);
        assert(builder.length <= builder.capacity);

        return std.mem.endsWith(u8, builder.done(), suffix);
    }

    fn grow(builder: *Builder, needed: u32) error{Exhausted}!void {
        assert(needed > builder.capacity);
        assert(builder.length <= builder.capacity);

        const arena = builder.arena;
        const size: u32 = @intCast(arena.bytes.len);
        const wanted = @max(needed, builder.capacity *| 2, 64);

        if (builder.start + builder.capacity == arena.used) {
            if (needed > size - builder.start) return error.Exhausted;

            builder.capacity = @min(wanted, size - builder.start);
            arena.used = builder.start + builder.capacity;

            return;
        }

        if (needed > size - arena.used) return error.Exhausted;

        const held = builder.done();

        builder.start = arena.used;
        builder.capacity = @min(wanted, size - arena.used);
        arena.used += builder.capacity;
        @memcpy(arena.bytes[builder.start..][0..held.len], held);
    }

    pub fn push(builder: *Builder, text: []const u8) error{Exhausted}!void {
        assert(builder.length <= builder.capacity);

        if (text.len > builder.arena.bytes.len) return error.Exhausted;

        const needed = builder.length + @as(u32, @intCast(text.len));
        if (needed > builder.capacity) try builder.grow(needed);

        @memcpy(builder.arena.bytes[builder.start + builder.length ..][0..text.len], text);
        builder.length = needed;
    }

    pub fn push_all(builder: *Builder, parts: []const []const u8) error{Exhausted}!void {
        assert(parts.len > 0);

        for (parts) |part| try builder.push(part);

        assert(builder.length <= builder.capacity);
    }

    pub fn push_byte(builder: *Builder, byte: u8) error{Exhausted}!void {
        assert(builder.length <= builder.capacity);

        try builder.push(&.{byte});

        assert(builder.length > 0);
    }

    pub fn push_indent(
        builder: *Builder,
        config: *const Config,
        indent: Indent,
    ) error{Exhausted}!void {
        assert(indent.valid());
        assert(config.valid());

        if (config.hard_tabs) {
            try builder.push_repeated('\t', @divFloor(indent.block, config.tab_spaces));
            try builder.push_repeated(' ', indent.alignment);
        } else {
            try builder.push_repeated(' ', indent.width());
        }
    }

    pub fn push_line(
        builder: *Builder,
        config: *const Config,
        indent: Indent,
    ) error{Exhausted}!void {
        assert(indent.valid());
        assert(config.valid());

        try builder.push_byte('\n');
        try builder.push_indent(config, indent);
    }

    pub fn push_repeated(builder: *Builder, byte: u8, count: u32) error{Exhausted}!void {
        assert(count <= std.math.maxInt(u32) / 2);

        if (count > builder.arena.bytes.len) return error.Exhausted;

        const needed = builder.length + count;
        if (needed > builder.capacity) try builder.grow(needed);

        @memset(builder.arena.bytes[builder.start + builder.length ..][0..count], byte);
        builder.length = needed;
    }

    pub fn truncate(builder: *Builder, length: u32) void {
        assert(length <= builder.length);
        assert(builder.length <= builder.capacity);

        builder.length = length;
    }
};

pub const Lines = struct {
    at: usize,
    text: []const u8,

    pub fn init(text: []const u8) Lines {
        return .{ .at = 0, .text = text };
    }

    pub fn next(lines: *Lines) ?[]const u8 {
        assert(lines.at <= lines.text.len);

        if (lines.at == lines.text.len) return null;

        const start = lines.at;
        const end = std.mem.findScalarPos(u8, lines.text, start, '\n') orelse lines.text.len;

        lines.at = @min(end + 1, lines.text.len);

        const line = lines.text[start..end];
        if (end < lines.text.len) return std.mem.cutSuffix(u8, line, "\r") orelse line;

        return line;
    }
};

pub const Prefix = struct {
    end: u32,
    width: u32,
};

const byte_order_mark: u21 = 0xfeff;

pub fn contains(options: *const struct { needle: []const u8, text: []const u8 }) bool {
    assert(options.needle.len > 0);

    const held = std.mem.find(u8, options.text, options.needle) != null;

    if (held) assert(options.text.len >= options.needle.len);

    return held;
}

pub fn extra_offset(text: []const u8, shape: Shape) u32 {
    assert(shape.valid());
    assert(text.len <= std.math.maxInt(u32));

    const length: u32 = @intCast(text.len);
    const break_at = std.mem.findScalarLast(u8, text, '\n') orelse return length;
    const held = length -| (@as(u32, @intCast(break_at)) + 1 + shape.used_width());

    assert(held <= length);

    return held;
}

pub fn is_blank(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    const held = trim(text).len == 0;

    if (text.len == 0) assert(held);

    return held;
}

pub fn is_single_line(text: []const u8) bool {
    const held = std.mem.findScalar(u8, text, '\n') == null;

    if (text.len == 0) assert(held);

    return held;
}

fn is_space(scalar: u21) bool {
    if (scalar == byte_order_mark) return false;

    return unicode.is_whitespace(scalar) or unicode.is_line_terminator(scalar);
}

pub fn line_first(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    const end = std.mem.findScalar(u8, text, '\n') orelse return text;
    const line = text[0..end];

    return line[0 .. end - Break.of(line).returns()];
}

pub fn line_first_ends_with(text: []const u8, byte: u8) bool {
    assert(text.len <= std.math.maxInt(u32));
    assert(byte != '\n');

    const line = line_first(text);
    if (line.len == 0) return false;

    return line[line.len - 1] == byte;
}

pub fn line_first_has_comment(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    return contains(&.{ .needle = "//", .text = line_first(text) });
}

pub fn line_first_width(text: []const u8) u32 {
    assert(text.len <= std.math.maxInt(u32));

    const held = width_of(line_first(text));

    assert(held <= text.len * 3);

    return held;
}

pub fn line_last(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    const break_at = std.mem.findScalarLast(u8, text, '\n') orelse return text;

    assert(break_at < text.len);

    return text[break_at + 1 ..];
}

pub fn line_last_extendable(text: []const u8) bool {
    if (std.mem.endsWith(u8, text, "\"#")) return true;

    var end = text.len;

    for (0..text.len) |_| {
        if (end == 0) break;

        const byte = text[end - 1];

        switch (byte) {
            '\n' => return true,
            '(', ')', ']', '}', '?', '>' => end -= 1,
            else => {
                const width = whitespace_before(text, end);
                if (width == 0) return false;

                end -= width;
            },
        }
    }

    assert(end == 0);

    return true;
}

pub fn line_last_has_comment(text: []const u8) bool {
    var held: []const u8 = text;

    if (std.mem.endsWith(u8, held, "\n")) held = held[0 .. held.len - 1];

    const line = line_last(held);

    assert(line.len <= text.len);

    return contains(&.{ .needle = "//", .text = line });
}

pub fn line_last_width(text: []const u8, tab_spaces: u32) u32 {
    assert(text.len <= std.math.maxInt(u32));
    assert(tab_spaces > 0);

    const line = line_last(text);
    const prefix = prefix_of(line, tab_spaces);

    assert(prefix.end <= line.len);

    const held = prefix.width + width_of(line[prefix.end..]);

    assert(held >= prefix.width);

    return held;
}

pub fn line_last_width_used(text: []const u8, bounds: struct { offset: u32, tab_spaces: u32 }) u32 {
    assert(text.len <= std.math.maxInt(u32));
    assert(bounds.tab_spaces > 0);
    assert(bounds.offset < std.math.maxInt(u32) / 2);

    const held = if (is_single_line(text))
        bounds.offset + width_of(text)
    else
        line_last_width(text, bounds.tab_spaces);

    assert(held < std.math.maxInt(u32));

    return held;
}

pub fn newline_count(text: []const u8) u32 {
    const held = std.mem.countScalar(u8, text, '\n');

    assert(held <= text.len);

    return @intCast(held);
}

pub fn outdented(text: []const u8, options: struct { tab_spaces: u32, width: u32 }) []const u8 {
    assert(text.len <= std.math.maxInt(u32));
    assert(options.width <= std.math.maxInt(u32) / 2);
    assert(options.tab_spaces > 0);

    var left = options.width;

    const start = for (text, 0..) |byte, at| {
        const taken: u32 = switch (byte) {
            '\t' => options.tab_spaces,
            ' ' => 1,
            else => break at,
        };

        if (taken > left) break at;

        left -= taken;
    } else text.len;

    assert(start <= text.len);

    return text[start..];
}

pub fn prefix_of(line: []const u8, tab_spaces: u32) Prefix {
    assert(tab_spaces > 0);
    assert(line.len <= std.math.maxInt(u32));

    var width: u32 = 0;

    for (line, 0..) |byte, index| {
        switch (byte) {
            ' ' => width += 1,
            '\t' => width += tab_spaces,
            else => return .{ .end = @intCast(index), .width = width },
        }
    }

    return .{ .end = @intCast(line.len), .width = width };
}

pub fn starts_with_newline(text: []const u8) bool {
    if (std.mem.startsWith(u8, text, "\n")) return true;
    return std.mem.startsWith(u8, text, "\r\n");
}

pub fn trim(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    const held = trim_start(trim_end(text));

    assert(held.len <= text.len);

    return held;
}

pub fn trim_end(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    var end = text.len;

    for (0..text.len) |_| {
        const width = whitespace_before(text, end);
        if (width == 0) break;

        end -= width;
    }

    assert(end <= text.len);

    return text[0..end];
}

pub fn trim_start(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    var start: usize = 0;

    for (0..text.len) |_| {
        const width = whitespace_at(text, start);
        if (width == 0) break;

        start += width;
    }

    assert(start <= text.len);

    return text[start..];
}

pub fn trimmed_last_line_width(text: []const u8) u32 {
    assert(text.len <= std.math.maxInt(u32));

    const held = width_of(trim(line_last(text)));

    assert(held <= text.len * 3);

    return held;
}

pub fn whitespace_at(text: []const u8, at: usize) u32 {
    assert(at <= text.len);
    assert(text.len <= std.math.maxInt(u32));

    if (at == text.len) return 0;

    const byte = text[at];
    if (byte < 0x80) return @intFromBool(std.ascii.isWhitespace(byte));

    const scalar = unicode.decode(text, @intCast(at)) orelse return 0;

    return if (is_space(scalar.value)) scalar.width else 0;
}

pub fn whitespace_before(text: []const u8, end: usize) u32 {
    assert(end <= text.len);
    assert(text.len <= std.math.maxInt(u32));

    if (end == 0) return 0;

    const byte = text[end - 1];
    if (byte < 0x80) return @intFromBool(std.ascii.isWhitespace(byte));

    const scalar = unicode.decode_before(text, @intCast(end)) orelse return 0;

    return if (is_space(scalar.value)) scalar.width else 0;
}

pub fn width_of(text: []const u8) u32 {
    assert(text.len <= std.math.maxInt(u32));

    var held: u32 = 0;

    const plain = for (text) |byte| {
        switch (byte) {
            '\n' => {},
            '\r', 0x80...0xff => break false,
            else => held += 1,
        }
    } else true;

    if (!plain) held = columns_of(text);

    assert(held <= text.len);

    return held;
}

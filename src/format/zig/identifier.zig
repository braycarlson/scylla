const std = @import("std");
const assert = std.debug.assert;
const Stream = @import("stream.zig").Stream;

pub const Quote = enum(u2) {
    eagerly_unquote,
    eagerly_unquote_except_underscore,
    preserve_when_shadowing,
};

const name_bytes_max = name_bytes: {
    var longest: u32 = 0;

    for (std.zig.primitives.names.keys()) |key| {
        longest = @max(longest, @as(u32, @intCast(key.len)));
    }

    for (std.zig.Token.keywords.keys()) |key| {
        longest = @max(longest, @as(u32, @intCast(key.len)));
    }

    break :name_bytes longest;
};

pub fn identifier_written(
    stream: *Stream,
    text: []const u8,
    quote: Quote,
) error{Overflow}!void {
    assert(text.len > 0);
    assert(text.len < std.math.maxInt(u32));

    if (text[0] != '@') return stream.write(text);

    assert(text.len >= 3);

    const contents = text[2 .. text.len - 1];
    const unquoted = unquotable(contents, quote);

    if (!unquoted) try stream.write("@\"");

    try contents_written(stream, contents);

    if (!unquoted) try stream.write("\"");
}

fn unquotable(contents: []const u8, quote: Quote) bool {
    assert(contents.len < std.math.maxInt(u32));
    assert(@backingInt(quote) <= @backingInt(Quote.preserve_when_shadowing));

    if (contents.len == 0) return false;
    if (std.zig.isUnderscore(contents)) return quote == .eagerly_unquote;
    if (!symbolic(contents)) return false;

    var buffer: [name_bytes_max]u8 = undefined;
    const name = decoded(contents, &buffer) orelse return true;

    if (!std.zig.isValidId(name)) return false;
    if (std.zig.primitives.isPrimitive(name)) return quote != .preserve_when_shadowing;
    return true;
}

fn symbolic(contents: []const u8) bool {
    assert(contents.len > 0);
    assert(contents.len < std.math.maxInt(u32));

    var index: u32 = 0;

    for (0..contents.len) |_| {
        if (index >= contents.len) break;

        const start = index;
        const character = symbol_next(contents, &index) orelse return false;
        const digit = std.ascii.isDigit(character);
        const word = std.ascii.isAlphabetic(character) or character == '_';
        const symbol = digit or word;
        const leading = digit and start == 0;

        if (!symbol) return false;
        if (leading) return false;
    }

    return true;
}

fn symbol_next(contents: []const u8, at: *u32) ?u8 {
    assert(at.* < contents.len);
    assert(contents.len < std.math.maxInt(u32));

    const start = at.*;
    var index: usize = start;

    if (contents[index] != '\\') {
        at.* = start + 1;

        assert(at.* <= contents.len);

        return contents[index];
    }

    const codepoint = switch (std.zig.string_literal.parseEscapeSequence(contents, &index)) {
        .success => |scalar| scalar,
        .failure => return null,
    };

    const held = std.math.cast(u7, codepoint) orelse return null;

    at.* = @intCast(index);

    assert(at.* > start);

    return held;
}

fn decoded(contents: []const u8, buffer: *[name_bytes_max]u8) ?[]const u8 {
    assert(contents.len > 0);
    assert(buffer.len == name_bytes_max);

    var index: usize = 0;
    var count: usize = 0;

    for (0..buffer.len) |_| {
        if (index >= contents.len) break;

        if (contents[index] == '\\') {
            const parsed = std.zig.string_literal.parseEscapeSequence(contents, &index);

            buffer[count] = @intCast(parsed.success);
        } else {
            buffer[count] = contents[index];
            index += 1;
        }

        count += 1;
    }

    if (index != contents.len) return null;
    return buffer[0..count];
}

fn contents_written(stream: *Stream, bytes: []const u8) error{Overflow}!void {
    assert(bytes.len < std.math.maxInt(u32));

    var index: usize = 0;

    for (0..bytes.len) |_| {
        if (index >= bytes.len) break;

        const byte = bytes[index];

        if (byte == '\\') {
            index = try escape_written(stream, bytes, index);
        } else if (byte <= 0x7f) {
            try byte_escaped(stream, byte);
            index += 1;
        } else {
            try stream.write(&.{byte});
            index += 1;
        }
    }

    assert(index == bytes.len);
}

fn escape_written(stream: *Stream, bytes: []const u8, start: usize) error{Overflow}!usize {
    assert(start < bytes.len);
    assert(bytes[start] == '\\');

    var index = start;
    const parsed = std.zig.string_literal.parseEscapeSequence(bytes, &index);
    const sequence = bytes[start..index];

    assert(index > start);

    switch (parsed) {
        .success => |codepoint| {
            if (codepoint <= 0x7f) {
                try byte_escaped(stream, @intCast(codepoint));
            } else {
                try stream.write(sequence);
            }
        },
        .failure => {
            try stream.write("\\");
            try stream.write(sequence);
        },
    }

    return index;
}

fn byte_escaped(stream: *Stream, byte: u8) error{Overflow}!void {
    assert(byte <= 0x7f);

    var bytes: [4]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&bytes);

    std.zig.stringEscape(&.{byte}, &writer) catch unreachable;

    try stream.write(writer.buffered());
}

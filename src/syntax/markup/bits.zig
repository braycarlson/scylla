const std = @import("std");
const assert = std.debug.assert;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("token.zig").Token;

pub const Bits = struct {
    end: u32,
    mode: Mode,
    position: u32,
    source: []const u8,
    unterminated: bool = false,

    pub const Mode = enum {
        smart,
        words,
    };

    pub fn init(source: []const u8, span: Span, mode: Mode) Bits {
        assert(span.end() <= source.len);
        assert(source.len <= std.math.maxInt(u32));

        return .{
            .end = span.end(),
            .mode = mode,
            .position = span.offset,
            .source = source,
            .unterminated = false,
        };
    }

    pub fn next(bits: *Bits) ?Span {
        assert(bits.end <= bits.source.len);
        assert(bits.position <= bits.end);

        bits.skip_space();

        if (bits.position >= bits.end) return null;

        const start = bits.position;
        var stop = bits.next_raw(start);

        if (bits.mode == .smart) {
            const piece = bits.source[start..stop];

            if (translation_sentinel(piece)) |sentinel| {
                if (!std.mem.endsWith(u8, piece, &sentinel)) {
                    stop = bits.join_translation(stop, sentinel);
                }
            }
        }

        bits.position = stop;

        assert(bits.position > start);
        assert(bits.position <= bits.end);

        return .between(.{ .start = start, .stop = bits.position });
    }

    fn skip_space(bits: *Bits) void {
        assert(bits.position <= bits.end);
        assert(bits.end <= bits.source.len);

        for (bits.position..bits.end) |_| {
            const length = space_prefix_length(bits.source[bits.position..bits.end]);
            if (length == 0) break;

            bits.position += length;
        }
    }

    fn next_raw(bits: *const Bits, start: u32) u32 {
        assert(start < bits.end);
        assert(bits.end <= bits.source.len);

        const smart = bits.mode == .smart;
        const range: Range = .{ .start = start, .end = bits.end };
        const quoted = if (smart) quoted_run_end(bits.source, range) else null;

        return quoted orelse word_end(bits.source, range);
    }

    fn join_translation(bits: *Bits, after: u32, sentinel: [2]u8) u32 {
        assert(after <= bits.end);
        assert(sentinel[1] == ')');

        var stop = after;
        bits.position = after;

        for (after..bits.end + 1) |_| {
            bits.skip_space();

            if (bits.position >= bits.end) {
                bits.unterminated = true;

                return stop;
            }

            const piece_start = bits.position;
            const piece_end = bits.next_raw(piece_start);

            stop = piece_end;
            bits.position = piece_end;

            if (std.mem.endsWith(u8, bits.source[piece_start..piece_end], &sentinel)) {
                return stop;
            }
        }

        bits.unterminated = true;

        return stop;
    }

    pub fn count(bits: *const Bits) u32 {
        assert(bits.position <= bits.end);

        var copy = bits.*;
        var held: u32 = 0;

        for (0..bits.end - bits.position + 1) |_| {
            if (copy.next() == null) break;

            held += 1;
        }

        assert(held <= bits.end - bits.position);

        return held;
    }
};

pub const Range = struct {
    start: u32,
    end: u32,
};

const CaptureQuery = struct {
    name: []const u8,
    source: []const u8,
};

const capturing_tag_names = [_][]const u8{
    "firstof",
    "get_media_prefix",
    "get_static_prefix",
    "now",
    "static",
    "trans",
    "translate",
    "url",
    "widthratio",
};

const silent_tag_names = [_][]const u8{
    "autoescape",
    "block",
    "cache",
    "comment",
    "elif",
    "else",
    "empty",
    "endautoescape",
    "endblock",
    "endcache",
    "endcomment",
    "endfilter",
    "endfor",
    "endif",
    "endifchanged",
    "endlanguage",
    "endlocalize",
    "endlocaltime",
    "endpartialdef",
    "endspaceless",
    "endtimezone",
    "endverbatim",
    "endwith",
    "extends",
    "filter",
    "for",
    "get_admin_log",
    "get_available_languages",
    "get_current_language",
    "get_current_language_bidi",
    "get_current_timezone",
    "get_flatpages",
    "get_language_info",
    "get_language_info_list",
    "if",
    "ifchanged",
    "language",
    "load",
    "localize",
    "localtime",
    "partialdef",
    "regroup",
    "resetcycle",
    "spaceless",
    "timezone",
    "verbatim",
    "with",
};

pub const python_spaces = [_][]const u8{
    "\t",
    "\n",
    "\x0b",
    "\x0c",
    "\r",
    "\x1c",
    "\x1d",
    "\x1e",
    "\x1f",
    " ",
    "\u{85}",
    "\u{a0}",
    "\u{1680}",
    "\u{2000}",
    "\u{2001}",
    "\u{2002}",
    "\u{2003}",
    "\u{2004}",
    "\u{2005}",
    "\u{2006}",
    "\u{2007}",
    "\u{2008}",
    "\u{2009}",
    "\u{200a}",
    "\u{2028}",
    "\u{2029}",
    "\u{202f}",
    "\u{205f}",
    "\u{3000}",
};

pub fn arguments_of(source: []const u8, contents: Span, mode: Bits.Mode) Bits {
    assert(contents.end() <= source.len);
    assert(contents.length > 0);

    var bits: Bits = .init(source, contents, mode);
    const name = bits.next();

    assert(name != null);

    return bits;
}

pub fn contents_of(tokens: []const Token, source: []const u8, range: Range) Span {
    assert(range.start < range.end);
    assert(range.end <= tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    const open = tokens[range.start];
    const last = tokens[range.end - 1];

    const closing = switch (last.kind) {
        .comment_close, .tag_close, .variable_close => true,
        else => false,
    };

    const closed = closing and range.end - 1 > range.start;
    const stop = if (closed) last.offset else last.end();

    assert(open.end() <= stop);

    const inner: Span = .between(.{ .start = open.end(), .stop = stop });
    const trimmed = trim_space(inner.text(source));
    const offset: u32 = @intCast(@intFromPtr(trimmed.ptr) - @intFromPtr(source.ptr));
    const held: Span = .{ .length = @intCast(trimmed.len), .offset = offset };

    assert(held.offset >= inner.offset);
    assert(held.end() <= inner.end());

    return held;
}

fn quoted_run_end(source: []const u8, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end <= source.len);

    var position = plain_run_end(source, range);
    var matched = false;

    for (range.start..range.end + 1) |_| {
        if (position >= range.end) break;

        const byte = source[position];
        const quoted = byte == '"' or byte == '\'';

        if (!quoted) break;

        const closed = quoted_end(source, .{ .start = position, .end = range.end }) orelse break;

        position = plain_run_end(source, .{ .start = closed, .end = range.end });
        matched = true;
    }

    assert(position <= range.end);

    if (!matched) return null;
    return position;
}

fn plain_run_end(source: []const u8, range: Range) u32 {
    assert(range.start <= range.end);
    assert(range.end <= source.len);

    var position = range.start;

    for (range.start..range.end) |_| {
        if (position >= range.end) break;

        const byte = source[position];
        const quoted = byte == '"' or byte == '\'';

        if (quoted) break;
        if (space_prefix_length(source[position..range.end]) > 0) break;

        position += 1;
    }

    assert(position <= range.end);

    return position;
}

pub fn is_silent_tag(tokens: []const Token, source: []const u8, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    const held = contents_of(tokens, source, range);
    if (held.length == 0) return true;

    var bits: Bits = .init(source, held, .smart);
    const first = bits.next() orelse return true;
    const name = first.text(source);

    if (is_silent_tag_name(name)) return true;

    return is_capturing_tag(&.{ .name = name, .source = source }, &bits);
}

pub fn is_silent_tag_name(name: []const u8) bool {
    assert(silent_tag_names.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    for (silent_tag_names) |held| {
        if (std.mem.eql(u8, held, name)) return true;
    }

    return false;
}

fn is_capturing_tag(query: *const CaptureQuery, arguments: *const Bits) bool {
    assert(query.name.len > 0);
    assert(query.source.len <= std.math.maxInt(u32));
    assert(arguments.position <= arguments.end);

    var bits = arguments.*;
    var prev2: []const u8 = "";
    var prev1: []const u8 = "";
    var last: []const u8 = "";
    var count: u32 = 0;

    for (0..bits.end - bits.position + 1) |_| {
        const bit = bits.next() orelse break;

        prev2 = prev1;
        prev1 = last;
        last = bit.text(query.source);
        count += 1;
    }

    if (std.mem.eql(u8, query.name, "cycle")) {
        return count >= 3 and std.mem.eql(u8, prev2, "as") and std.mem.eql(u8, last, "silent");
    }

    if (count < 2) return false;
    if (!std.mem.eql(u8, prev1, "as")) return false;

    for (capturing_tag_names) |held| {
        if (std.mem.eql(u8, held, query.name)) return true;
    }

    return false;
}

pub fn literal_plain(text: []const u8) bool {
    assert(text.len >= 2);
    assert(text[0] == '"' or text[0] == '\'');

    const quote = text[0];
    var position: usize = 1;

    for (0..text.len) |_| {
        if (position + 1 >= text.len) break;

        if (text[position] != '\\') {
            position += 1;

            continue;
        }

        const escaped = text[position + 1];

        if (escaped == quote) return false;
        if (escaped == '\\') return false;

        position += 2;
    }

    return true;
}

pub fn quoted_end(source: []const u8, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end <= source.len);

    const quote = source[range.start];

    assert(quote == '"' or quote == '\'');

    var position = range.start + 1;

    for (range.start..range.end) |_| {
        if (position >= range.end) return null;

        const byte = source[position];

        if (byte == quote) {
            assert(position < range.end);

            return position + 1;
        }

        if (byte == '\\') {
            if (position + 1 >= range.end) return null;
            if (source[position + 1] == '\n') return null;

            position += 2;
        } else {
            position += 1;
        }
    }

    return null;
}

fn translation_sentinel(piece: []const u8) ?[2]u8 {
    assert(piece.len <= std.math.maxInt(u32));

    if (piece.len < 3) return null;
    if (piece[0] != '_') return null;
    if (piece[1] != '(') return null;

    return switch (piece[2]) {
        '"', '\'' => .{ piece[2], ')' },
        else => null,
    };
}

fn word_end(source: []const u8, range: Range) u32 {
    assert(range.start < range.end);
    assert(range.end <= source.len);

    var position = range.start;

    for (range.start..range.end) |_| {
        if (position >= range.end) break;
        if (space_prefix_length(source[position..range.end]) > 0) break;

        position += 1;
    }

    assert(position > range.start);

    return position;
}

pub fn trim_space(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    var start: usize = 0;
    var stop: usize = text.len;

    for (0..text.len) |_| {
        const length = space_prefix_length(text[start..stop]);
        if (length == 0) break;

        start += length;
    }

    for (0..text.len) |_| {
        const length = space_suffix_length(text[start..stop]);
        if (length == 0) break;

        stop -= length;
    }

    assert(start <= stop);
    assert(stop <= text.len);

    return text[start..stop];
}

pub fn space_prefix_length(text: []const u8) u32 {
    assert(text.len <= std.math.maxInt(u32));

    for (python_spaces) |space| {
        if (std.mem.startsWith(u8, text, space)) {
            assert(space.len <= text.len);

            return @intCast(space.len);
        }
    }

    return 0;
}

fn space_suffix_length(text: []const u8) u32 {
    assert(text.len <= std.math.maxInt(u32));

    for (python_spaces) |space| {
        if (std.mem.endsWith(u8, text, space)) {
            assert(space.len <= text.len);

            return @intCast(space.len);
        }
    }

    return 0;
}

fn split_test(source: []const u8, mode: Bits.Mode, expected: []const []const u8) !void {
    assert(source.len <= std.math.maxInt(u32));
    assert(expected.len <= source.len);

    var bits: Bits = .init(source, .{ .length = @intCast(source.len), .offset = 0 }, mode);
    var index: u32 = 0;

    for (0..source.len + 1) |_| {
        const bit = bits.next() orelse break;

        try std.testing.expect(index < expected.len);
        try std.testing.expectEqualStrings(expected[index], bit.text(source));

        index += 1;
    }

    try std.testing.expectEqual(expected.len, index);
}

test "a smart split keeps quoted runs whole as Django does" {
    try split_test("include 'a b.html' with x=\"c d\"", .smart, &.{
        "include",
        "'a b.html'",
        "with",
        "x=\"c d\"",
    });
    try split_test("a'b c'd\"e", .smart, &.{ "a'b c'd", "\"e" });
    try split_test("'b c", .smart, &.{ "'b", "c" });
    try split_test("_(\"a b\")|upper", .smart, &.{"_(\"a b\")|upper"});
    try split_test("firstof _(\"a\")|upper _(\"b\")", .smart, &.{
        "firstof",
        "_(\"a\")|upper _(\"b\")",
    });
    try split_test("a\u{a0}b\x1cc", .smart, &.{ "a", "b", "c" });
    try split_test("block \"a b\"", .words, &.{ "block", "\"a", "b\"" });

    const broken = "firstof title _(\"Untitled\")|upper";
    var bits: Bits = .init(broken, .{ .length = broken.len, .offset = 0 }, .smart);

    const ended = for (0..broken.len) |_| {
        if (bits.next() == null) break true;
    } else false;

    try std.testing.expect(ended);
    try std.testing.expect(bits.unterminated);
}

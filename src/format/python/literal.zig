const std = @import("std");
const assert = std.debug.assert;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const QuotePreference = @import("../python.zig").QuotePreference;
const scan = @import("../../text.zig").scan;

pub const Edges = struct {
    head: u32,
    tail: u32,
};

pub const EscapeMode = struct {
    raw: bool,
    unicode: bool,
};

const Escapes = struct {
    alone: u32,
    held: u32,
};

const Prefix = struct {
    written: [2]u8,
    count: u32,

    pub fn slice(prefix: *const Prefix) []const u8 {
        assert(prefix.count <= prefix.written.len);

        const letters = prefix.written[0..prefix.count];

        for (letters) |letter| assert(std.ascii.isAlphabetic(letter));

        return letters;
    }
};

const Quotes = struct {
    opening: u8,
    wanted: u8,
};

const RequoteFlags = struct {
    format: bool,
    raw: bool,
};

const Requoting = struct {
    quote: []const u8,
    body: []const u8,
    rewrites: bool,
};

pub const Spelling = struct {
    body: []const u8,
    prefix: Prefix,
    quote: []const u8,
    raw: bool,
    rewrites: bool,
    unicode: bool,

    pub fn of(bytes: []const u8, preference: QuotePreference) ?Spelling {
        assert(bytes.len <= std.math.maxInt(u32));

        const edges = body_edges(bytes) orelse return null;
        const at = prefix_of(bytes);
        const marks = bytes[0..at];
        const raw = std.mem.findAny(u8, marks, "Rr") != null;
        const format = std.mem.findAny(u8, marks, "FTft") != null;
        const written = bytes[at..edges.head];
        const requoted = requoting(bytes[at..], .{ .format = format, .raw = raw }, preference);
        const escapes = !format and !raw and written.len == 1;

        assert(written.len == 1 or written.len == triple_double.len);

        return .{
            .body = bytes[edges.head..edges.tail],
            .prefix = prefix_written(marks),
            .quote = if (requoted) |held| held.quote else written,
            .raw = raw,
            .rewrites = if (requoted) |held| held.rewrites else escapes,
            .unicode = std.mem.findAny(u8, marks, "Bb") == null,
        };
    }

    pub fn chaperoned(spelling: *const Spelling, written: []const u8) bool {
        assert(spelling.quote.len > 0);
        assert(written.len <= std.math.maxInt(u32));

        if (odd_slashes(written)) return true;
        if (spelling.quote.len == 1) return false;
        return unescaped_quote_end(written, spelling.quote[0]);
    }

    pub fn write(
        spelling: *const Spelling,
        out: *Buffer,
        text: []const u8,
    ) error{Overflow}!void {
        assert(spelling.quote.len > 0);
        assert(text.len <= spelling.body.len);

        if (spelling.rewrites) {
            return quoted_body(out, text, spelling.quote[0], spelling.unicode);
        }

        return escaped(out, text, .{ .raw = spelling.raw, .unicode = spelling.unicode });
    }

    fn length(spelling: *const Spelling) u32 {
        assert(spelling.quote.len > 0);
        assert(spelling.body.len <= std.math.maxInt(u32));

        const quotes: u32 = @intCast(spelling.quote.len * 2);

        const body: u32 = if (spelling.rewrites)
            quoted_body_length(spelling.body, spelling.quote[0], spelling.unicode)
        else
            @intCast(spelling.body.len);

        assert(spelling.prefix.count + quotes + body < std.math.maxInt(u32));

        return spelling.prefix.count + quotes + body;
    }
};

const double = "\"";
const single = "'";
pub const triple_double = "\"\"\"";
pub const triple_single = "'''";

pub fn body_edges(text: []const u8) ?Edges {
    assert(text.len <= std.math.maxInt(u32));

    const prefix = prefix_of(text);
    if (prefix == text.len) return null;

    const quote = text[prefix];
    const quoting = quote == '"' or quote == '\'';
    if (!quoting) return null;

    const run = [3]u8{ quote, quote, quote };
    const width: u32 = if (std.mem.startsWith(u8, text[prefix..], &run)) 3 else 1;
    const head = prefix + width;

    assert(text.len >= width);

    const tail: u32 = @intCast(text.len - width);
    if (tail < head) return null;
    if (std.mem.findNone(u8, text[tail..], run[0..1]) != null) return null;

    assert(head <= tail);

    return .{ .head = head, .tail = tail };
}

pub fn body_escaped(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    const edges = body_edges(text) orelse return false;

    assert(edges.head <= edges.tail);
    assert(edges.tail <= text.len);

    var escaping = false;

    for (text[edges.head..edges.tail]) |byte| {
        if (byte == '\n') {
            if (escaping) return true;
        }

        switch (byte) {
            ' ', '\t', '\r', 0x0c => {},
            else => escaping = byte == '\\',
        }
    }

    return false;
}

fn triple_clashes(body: []const u8, wanted: u8) bool {
    assert(body.len <= std.math.maxInt(u32));
    assert(wanted == '"' or wanted == '\'');

    var index: usize = 0;
    var quotes: u32 = 0;

    while (index < body.len) {
        const byte = body[index];

        if (byte == '\\') {
            quotes = 0;
            index += 2;

            continue;
        }

        if (byte == wanted) {
            quotes += 1;

            if (quotes == 3) return true;
        } else {
            quotes = 0;
        }

        index += 1;
    }

    return quotes > 0;
}

pub fn odd_slashes(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    const kept = std.mem.trimEnd(u8, text, "\\");
    const slashes = text.len - kept.len;

    assert(slashes <= text.len);
    if (slashes > 0) assert(text[text.len - 1] == '\\');

    return slashes % 2 == 1;
}

pub fn unescaped_quote_end(body: []const u8, quote: u8) bool {
    assert(body.len <= std.math.maxInt(u32));
    assert(quote == '"' or quote == '\'');

    if (body.len == 0) return false;
    if (body[body.len - 1] != quote) return false;
    return !odd_slashes(body[0 .. body.len - 1]);
}

pub fn prefix_of(bytes: []const u8) u32 {
    assert(bytes.len <= std.math.maxInt(u32));

    var held: u32 = 0;

    for (bytes) |byte| {
        if (!std.ascii.isAlphabetic(byte)) break;

        held += 1;
    }

    assert(held <= bytes.len);
    if (held < bytes.len) assert(!std.ascii.isAlphabetic(bytes[held]));

    return held;
}

pub fn prefix_written(prefix: []const u8) Prefix {
    assert(prefix.len <= std.math.maxInt(u32));

    var held: Prefix = .{ .written = .{ 0, 0 }, .count = 0 };

    if (std.mem.findAny(u8, prefix, "Rr")) |at| {
        held.written[held.count] = prefix[at];
        held.count += 1;
    }

    if (std.mem.findAny(u8, prefix, "BFTbft")) |at| {
        held.written[held.count] = std.ascii.toLower(prefix[at]);
        held.count += 1;
    }

    assert(held.count <= held.written.len);
    assert(held.count <= prefix.len);

    return held;
}

fn escape_width(bytes: []const u8, offset: u32, unicode: bool) u32 {
    assert(offset < bytes.len);
    assert(bytes[offset] == '\\');

    const marker = scan.byte_at(bytes, offset + 1) orelse return 0;
    if (marker == 'N') return if (unicode) named_width(bytes, offset) else 0;

    const digits: u32 = switch (marker) {
        'U' => if (unicode) 8 else return 0,
        'u' => if (unicode) 4 else return 0,
        'x' => 2,
        else => return 0,
    };

    const end = offset +| 2 +| digits;
    if (end > bytes.len) return 0;

    for (bytes[offset + 2 .. end]) |byte| {
        if (!std.ascii.isHex(byte)) return 0;
    }

    assert(end - offset <= 10);

    return end - offset;
}

fn named_width(bytes: []const u8, offset: u32) u32 {
    assert(offset + 1 < bytes.len);
    assert(bytes[offset + 1] == 'N');

    const open = offset + 2;
    if (scan.byte_at(bytes, open) != '{') return 0;

    var at = open + 1;

    while (at < bytes.len) : (at += 1) {
        const byte = bytes[at];

        if (byte == '}') {
            if (at - open < 3) return 0;
            assert(at + 1 - offset <= bytes.len);

            return at + 1 - offset;
        }

        const named = std.ascii.isAlphanumeric(byte) or byte == ' ' or byte == '-';
        if (!named) return 0;
    }

    return 0;
}

pub fn other_quote(quote: u8) u8 {
    assert(quote == '"' or quote == '\'');

    const other: u8 = if (quote == '"') '\'' else '"';

    assert(other != quote);
    assert(other == '"' or other == '\'');

    return other;
}

pub fn preferring(quote: u8) QuotePreference {
    assert(quote != 0);

    const preference: QuotePreference = if (quote == '"') .double else .single;

    if (preference == .single) assert(quote != '"');

    return preference;
}

pub fn relettered(
    out: *Buffer,
    bytes: []const u8,
    preference: QuotePreference,
) error{Overflow}!void {
    assert(bytes.len <= std.math.maxInt(u32));

    const spelling = Spelling.of(bytes, preference) orelse return out.push(bytes);
    const start = out.count();

    try out.push(spelling.prefix.slice());
    try out.push(spelling.quote);
    try spelling.write(out, spelling.body);
    try out.push(spelling.quote);

    assert(out.count() - start == relettered_length(bytes, preference));
}

pub fn relettered_length(bytes: []const u8, preference: QuotePreference) u32 {
    assert(bytes.len <= std.math.maxInt(u32));

    const spelling = Spelling.of(bytes, preference) orelse return @intCast(bytes.len);
    const spelled = spelling.length();

    assert(spelled >= spelling.quote.len * 2);

    return spelled;
}

pub fn unescaped(body: []const u8, quote: u8) bool {
    assert(body.len <= std.math.maxInt(u32));

    var held: usize = 0;

    for (0..body.len) |_| {
        if (held >= body.len) break;

        if (body[held] == '\\') {
            held += 2;

            continue;
        }

        if (body[held] == quote) return true;

        held += 1;
    }

    assert(held >= body.len);
    assert(held <= body.len + 1);

    return false;
}

pub fn escapes_of(body: []const u8, quote: u8) u32 {
    assert(body.len <= std.math.maxInt(u32));
    assert(quote == '"' or quote == '\'');

    const other = other_quote(quote);
    var count: u32 = 0;
    var held: usize = 0;

    for (0..body.len) |_| {
        if (held >= body.len) break;

        if (body[held] != '\\') {
            count += @intFromBool(body[held] == quote);
            held += 1;

            continue;
        }

        const next: ?u8 = if (held + 1 < body.len) body[held + 1] else null;

        count += @intFromBool(next != other);
        held += 2;
    }

    assert(held >= body.len);
    assert(count <= body.len);

    return count;
}

pub fn quoted_body(
    out: *Buffer,
    body: []const u8,
    quote: u8,
    unicode: bool,
) error{Overflow}!void {
    assert(body.len <= std.math.maxInt(u32));
    assert(quote == '"' or quote == '\'');

    const other = other_quote(quote);
    const start = out.count();
    var held: usize = 0;

    for (0..body.len) |_| {
        if (held >= body.len) break;

        if (body[held] != '\\') {
            if (body[held] == quote) try out.push("\\");

            try out.push(body[held .. held + 1]);
            held += 1;

            continue;
        }

        const width = escape_width(body, @intCast(held), unicode);

        if (width > 0) {
            try escape_normalized(out, body[held..][0..width]);
            held += width;

            continue;
        }

        if (held + 1 == body.len) {
            try out.push("\\");
            held += 1;

            break;
        }

        if (body[held + 1] == other) {
            try out.push(body[held + 1 .. held + 2]);
        } else {
            try out.push(body[held .. held + 2]);
        }

        held += 2;
    }

    assert(held == body.len);
    assert(out.count() - start == quoted_body_length(body, quote, unicode));
}

pub fn quoted_body_length(body: []const u8, quote: u8, unicode: bool) u32 {
    assert(body.len <= std.math.maxInt(u32));
    assert(quote == '"' or quote == '\'');

    const other = other_quote(quote);
    var held: usize = 0;
    var length: u32 = 0;

    for (0..body.len) |_| {
        if (held >= body.len) break;

        if (body[held] != '\\') {
            length += 1 + @as(u32, @intFromBool(body[held] == quote));
            held += 1;

            continue;
        }

        const width = escape_width(body, @intCast(held), unicode);

        if (width > 0) {
            length += width;
            held += width;

            continue;
        }

        if (held + 1 == body.len) {
            length += 1;
            held += 1;

            break;
        }

        length += if (body[held + 1] == other) 1 else 2;
        held += 2;
    }

    assert(held == body.len);
    assert(length <= 2 * body.len);

    return length;
}

pub fn quoted_braced(
    out: *Buffer,
    body: []const u8,
    quote: u8,
    unicode: bool,
) error{Overflow}!void {
    assert(body.len <= std.math.maxInt(u32));
    assert(quote == '"' or quote == '\'');

    const start = out.count();
    var braces: u32 = 0;
    var from: usize = 0;
    var held: usize = 0;

    for (0..body.len) |_| {
        if (held >= body.len) break;

        if (body[held] == '\\') {
            held += escape_skip(body, @intCast(held), unicode);

            continue;
        }

        const brace = body[held] == '{' or body[held] == '}';

        held += 1;

        if (brace) {
            try quoted_body(out, body[from..held], quote, unicode);
            try out.push(body[held - 1 .. held]);

            braces += 1;
            from = held;
        }
    }

    try quoted_body(out, body[from..], quote, unicode);

    assert(from <= body.len);
    assert(braces == braces_of(body, unicode));
    assert(out.count() - start == quoted_body_length(body, quote, unicode) + braces);
}

fn escape_skip(body: []const u8, offset: u32, unicode: bool) u32 {
    assert(offset < body.len);
    assert(body[offset] == '\\');

    const width = escape_width(body, offset, unicode);
    const doubled = offset + 1 < body.len and body[offset + 1] == '\\';

    if (width > 0) return width;
    if (doubled) return 2;
    return 1;
}

pub fn braces_of(body: []const u8, unicode: bool) u32 {
    assert(body.len <= std.math.maxInt(u32));

    var braces: u32 = 0;
    var held: usize = 0;

    for (0..body.len) |_| {
        if (held >= body.len) break;

        if (body[held] == '\\') {
            held += escape_skip(body, @intCast(held), unicode);

            continue;
        }

        braces += @intFromBool(body[held] == '{' or body[held] == '}');
        held += 1;
    }

    assert(braces <= body.len);

    return braces;
}

fn escape_normalized(out: *Buffer, escape: []const u8) error{Overflow}!void {
    assert(escape.len > 2);
    assert(escape[0] == '\\');

    const named = escape[1] == 'N';

    try out.push(escape[0..2]);

    for (escape[2..]) |byte| {
        try out.push_byte(if (named) std.ascii.toUpper(byte) else std.ascii.toLower(byte));
    }
}

fn requoting(
    rest: []const u8,
    flags: RequoteFlags,
    preference: QuotePreference,
) ?Requoting {
    if (preference == .preserve) return null;

    const wanted = preference.byte();

    if (rest.len < 2) return null;
    if (std.mem.startsWith(u8, rest, triple_double)) return tripled(rest, wanted, flags.format);
    if (std.mem.startsWith(u8, rest, triple_single)) return tripled(rest, wanted, flags.format);

    const opening = rest[0];
    const quoting = opening == '"' or opening == '\'';
    if (!quoting) return null;

    const body = rest[1 .. rest.len - 1];
    const quotes: Quotes = .{ .opening = opening, .wanted = wanted };
    if (flags.raw) return requoting_raw(body, quotes);

    const held = escapes_of(body, wanted);
    const alone = escapes_of(body, other_quote(wanted));
    const quote = requoting_quote(quotes, .{ .alone = alone, .held = held });
    const found = std.mem.findScalar(u8, body, quote) != null;
    const clashes = flags.format and quote != opening and found;
    if (clashes) return null;

    const written: []const u8 = if (quote == '"') double else single;

    assert(written[0] == quote);

    return .{ .quote = written, .body = body, .rewrites = true };
}

fn requoting_raw(body: []const u8, quotes: Quotes) ?Requoting {
    assert(quotes.opening == '"' or quotes.opening == '\'');
    assert(quotes.wanted == '"' or quotes.wanted == '\'');

    if (quotes.opening == quotes.wanted) return null;
    if (unescaped(body, quotes.wanted)) return null;

    const written: []const u8 = if (quotes.wanted == '"') double else single;
    return .{ .quote = written, .body = body, .rewrites = false };
}

fn requoting_quote(quotes: Quotes, escapes: Escapes) u8 {
    assert(quotes.opening == '"' or quotes.opening == '\'');
    assert(quotes.wanted == '"' or quotes.wanted == '\'');

    const other = other_quote(quotes.wanted);

    if (quotes.opening == quotes.wanted) {
        if (escapes.alone < escapes.held) return other;
        return quotes.wanted;
    }

    if (escapes.held <= escapes.alone) return quotes.wanted;
    return other;
}

fn fielded_quote(body: []const u8, wanted: u8) bool {
    assert(body.len <= std.math.maxInt(u32));

    var depth: u32 = 0;
    var held: usize = 0;
    var quotes: u32 = 0;

    for (0..body.len) |_| {
        if (held >= body.len) break;

        const byte = body[held];

        if (depth > 0) {
            depth -= @intFromBool(byte == '}');
            depth += @intFromBool(byte == '{');
            held += 1;

            continue;
        }

        const doubled = byte == '{' and held + 1 < body.len and body[held + 1] == '{';
        const skips = byte == '\\' or doubled;

        if (skips) {
            held += 2;
            quotes = 0;

            continue;
        }

        if (byte == '{') {
            if (quotes > 0) return true;

            depth = 1;
            held += 1;

            continue;
        }

        quotes = if (byte == wanted) quotes + 1 else 0;
        held += 1;
    }

    assert(held >= body.len);
    assert(quotes <= body.len);

    return false;
}

fn tripled(rest: []const u8, wanted: u8, format: bool) ?Requoting {
    assert(wanted == '"' or wanted == '\'');

    const quote: []const u8 = if (wanted == '"') triple_double else triple_single;
    if (std.mem.startsWith(u8, rest, quote)) return null;
    if (rest.len < 6) return null;

    const body = rest[3 .. rest.len - 3];
    if (triple_clashes(body, wanted)) return null;

    if (format) {
        if (fielded_quote(body, wanted)) return null;
    }

    assert(body.len + 6 == rest.len);

    return .{ .quote = quote, .body = body, .rewrites = false };
}

pub fn escaped(out: *Buffer, bytes: []const u8, mode: EscapeMode) error{Overflow}!void {
    assert(bytes.len <= std.math.maxInt(u32));

    if (mode.raw) return out.push(bytes);

    var held: usize = 0;

    for (0..bytes.len) |_| {
        if (held >= bytes.len) break;

        if (bytes[held] != '\\') {
            try out.push(bytes[held .. held + 1]);
            held += 1;

            continue;
        }

        const width = escape_width(bytes, @intCast(held), mode.unicode);

        if (width == 0) {
            const step = @min(2, bytes.len - held);

            try out.push(bytes[held .. held + step]);
            held += step;

            continue;
        }

        try escape_normalized(out, bytes[held..][0..width]);
        held += width;
    }

    assert(held == bytes.len);
}

fn mantissa(out: *Buffer, bytes: []const u8) error{Overflow}!void {
    assert(bytes.len <= std.math.maxInt(u32));

    const at = std.mem.findScalar(u8, bytes, '.') orelse return out.push(bytes);
    const before = bytes[0..at];
    const after = bytes[at..];
    const leading: []const u8 = if (before.len == 0) "0" else before;
    const trailing: []const u8 = if (after.len == 1) "0" else after[1..];

    assert(after[0] == '.');
    assert(leading.len > 0);

    try out.push(leading);
    try out.push(".");
    try out.push(trailing);
}

pub fn numbered(out: *Buffer, bytes: []const u8) error{Overflow}!void {
    assert(bytes.len <= std.math.maxInt(u32));

    const based = bytes.len > 2 and bytes[0] == '0' and std.ascii.isAlphabetic(bytes[1]);
    if (based) return numbered_based(out, bytes);

    const last: ?u8 = if (bytes.len == 0) null else bytes[bytes.len - 1];
    const complex = last == 'J' or last == 'j';
    const body = if (complex) bytes[0 .. bytes.len - 1] else bytes;
    const suffix: []const u8 = if (complex) "j" else "";

    assert(body.len + suffix.len == bytes.len);

    const at = std.mem.findAny(u8, body, "Ee") orelse {
        try mantissa(out, body);

        return out.push(suffix);
    };

    const held = body[at + 1 ..];
    const exponent = if (std.mem.startsWith(u8, held, "+")) held[1..] else held;

    try mantissa(out, body[0..at]);
    try out.push("e");
    try out.push(exponent);
    try out.push(suffix);
}

fn numbered_based(out: *Buffer, bytes: []const u8) error{Overflow}!void {
    assert(bytes.len > 2);
    assert(bytes[0] == '0');

    const marker = bytes[1];
    const upper = marker == 'X' or marker == 'x';

    try out.push(&.{ '0', std.ascii.toLower(marker) });

    for (bytes[2..]) |byte| {
        try out.push_byte(if (upper) std.ascii.toUpper(byte) else byte);
    }
}

test "a body edge sits past the prefix and inside the quotes" {
    try std.testing.expectEqual(@as(?Edges, .{ .head = 5, .tail = 6 }), body_edges("rb'''x'''"));
    try std.testing.expectEqual(@as(?Edges, .{ .head = 1, .tail = 2 }), body_edges("'x'"));
    try std.testing.expectEqual(@as(?Edges, .{ .head = 1, .tail = 1 }), body_edges("''"));
    try std.testing.expectEqual(@as(?Edges, null), body_edges("abc"));
    try std.testing.expectEqual(@as(?Edges, null), body_edges("'x\""));
}

test "a backslash ahead of a line break marks the body escaped" {
    try std.testing.expect(body_escaped("'''a\\\nb'''"));
    try std.testing.expect(body_escaped("'''a\\ \nb'''"));
    try std.testing.expect(!body_escaped("'''a\nb'''"));
    try std.testing.expect(!body_escaped("abc"));
}

test "an unescaped trailing quote ignores quotes preceded by an odd run of backslashes" {
    try std.testing.expect(!unescaped_quote_end("", '"'));
    try std.testing.expect(unescaped_quote_end("a\"", '"'));
    try std.testing.expect(!unescaped_quote_end("a\\\"", '"'));
    try std.testing.expect(unescaped_quote_end("a\\\\\"", '"'));
    try std.testing.expect(!unescaped_quote_end("a\\\\\\\"", '"'));
    try std.testing.expect(!unescaped_quote_end("a'", '"'));
    try std.testing.expect(unescaped_quote_end("a'", '\''));
    try std.testing.expect(!unescaped_quote_end("a\\'", '\''));
}

test "an odd run of trailing backslashes escapes what follows" {
    try std.testing.expect(odd_slashes("a\\"));
    try std.testing.expect(!odd_slashes("a\\\\"));
    try std.testing.expect(!odd_slashes(""));
}

test "a prefix keeps its raw letter and lowers its kind letter" {
    try std.testing.expectEqual(@as(u32, 2), prefix_of("Rb'x'"));
    try std.testing.expectEqual(@as(u32, 0), prefix_of("'x'"));

    const raw_bytes = prefix_written("Rb");

    try std.testing.expectEqualStrings("Rb", raw_bytes.written[0..raw_bytes.count]);

    const swapped = prefix_written("BR");

    try std.testing.expectEqualStrings("Rb", swapped.written[0..swapped.count]);

    const plain = prefix_written("u");

    try std.testing.expectEqual(@as(u32, 0), plain.count);

    const format = prefix_written("F");

    try std.testing.expectEqualStrings("f", format.written[0..format.count]);
}

test "an escape width counts the hexadecimal digits it carries" {
    try std.testing.expectEqual(@as(u32, 4), escape_width("\\x41", 0, true));
    try std.testing.expectEqual(@as(u32, 6), escape_width("\\u00e9", 0, true));
    try std.testing.expectEqual(@as(u32, 10), escape_width("\\U0001F600", 0, true));
    try std.testing.expectEqual(@as(u32, 0), escape_width("\\x4", 0, true));
    try std.testing.expectEqual(@as(u32, 0), escape_width("\\xZZ", 0, true));
    try std.testing.expectEqual(@as(u32, 0), escape_width("\\n", 0, true));
    try std.testing.expectEqual(@as(u32, 4), escape_width("\\x41", 0, false));
    try std.testing.expectEqual(@as(u32, 0), escape_width("\\u00e9", 0, false));
    try std.testing.expectEqual(@as(u32, 0), escape_width("\\U0001F600", 0, false));
}

test "a named escape spans its braces and only outside bytes" {
    try std.testing.expectEqual(@as(u32, 8), escape_width("\\N{DASH}", 0, true));
    try std.testing.expectEqual(@as(u32, 25), escape_width("\\N{greek small letter pi}", 0, true));
    try std.testing.expectEqual(@as(u32, 0), escape_width("\\N{DASH}", 0, false));
    try std.testing.expectEqual(@as(u32, 0), escape_width("\\N{A}", 0, true));
    try std.testing.expectEqual(@as(u32, 0), escape_width("\\N{DA_SH}", 0, true));
    try std.testing.expectEqual(@as(u32, 0), escape_width("\\N{DASH", 0, true));
    try std.testing.expectEqual(@as(u32, 0), escape_width("\\NDASH", 0, true));
}

test "the quote helpers agree on every preference" {
    try std.testing.expectEqual(@as(u8, '\''), other_quote('"'));
    try std.testing.expectEqual(@as(u8, '"'), other_quote('\''));
    try std.testing.expectEqual(QuotePreference.double, preferring('"'));
    try std.testing.expectEqual(QuotePreference.single, preferring('\''));
    try std.testing.expectEqual(@as(u8, '"'), QuotePreference.double.byte());
    try std.testing.expectEqual(@as(u8, 0), QuotePreference.preserve.byte());
    try std.testing.expectEqual(@as(u8, '\''), QuotePreference.single.byte());
}

test "a relettered string lowers its kind letter and swaps its quote" {
    var out: Buffer = try .init(std.testing.allocator, 64);
    defer out.deinit(std.testing.allocator);

    const cases = [_]struct { []const u8, QuotePreference, []const u8 }{
        .{ "Rb'x'", .double, "Rb\"x\"" },
        .{ "F'a\\'b'", .double, "f\"a'b\"" },
        .{ "U'x'", .preserve, "'x'" },
        .{ "'''x'''", .double, "\"\"\"x\"\"\"" },
        .{ "'say \"hi\"'", .double, "'say \"hi\"'" },
    };

    for (cases) |case| {
        out.clear();

        try relettered(&out, case[0], case[1]);
        try std.testing.expectEqualStrings(case[2], out.const_slice());
    }
}

test "an escape count skips the escapes of the other quote" {
    try std.testing.expect(!unescaped("a\\\"b", '"'));
    try std.testing.expect(unescaped("a\"b", '"'));
    try std.testing.expectEqual(@as(u32, 2), escapes_of("a\"b\\'c\\\"", '"'));
}

test "a quoted body escapes the new quote and drops the old escape" {
    var out: Buffer = try .init(std.testing.allocator, 64);
    defer out.deinit(std.testing.allocator);

    const cases = [_]struct { []const u8, []const u8 }{
        .{ "say \"hi\"", "say \\\"hi\\\"" },
        .{ "a\\'b", "a'b" },
        .{ "\\xAB", "\\xab" },
        .{ "ab\\", "ab\\" },
        .{ "\\n", "\\n" },
    };

    for (cases) |case| {
        out.clear();

        try quoted_body(&out, case[0], '"', true);
        try std.testing.expectEqualStrings(case[1], out.const_slice());
    }
}

test "a requoting picks the quote that needs the fewer escapes" {
    const held = "a\"\\'\\'";

    const found = [_]struct { []const u8, bool, Requoting }{
        .{ "'it'", false, .{ .quote = double, .body = "it", .rewrites = true } },
        .{ "'say \"hi\"'", false, .{ .quote = single, .body = "say \"hi\"", .rewrites = true } },
        .{ "\"a\"", false, .{ .quote = double, .body = "a", .rewrites = true } },
        .{ "'" ++ held ++ "'", false, .{ .quote = double, .body = held, .rewrites = true } },
        .{ "'''x'''", false, .{ .quote = triple_double, .body = "x", .rewrites = false } },
        .{ "'x'", true, .{ .quote = double, .body = "x", .rewrites = false } },
    };

    for (found) |case| {
        const result = requoting(case[0], .{ .format = false, .raw = case[1] }, .double);

        try std.testing.expectEqualDeep(@as(?Requoting, case[2]), result);
    }

    const raw_only: RequoteFlags = .{ .format = false, .raw = true };
    const plain_flags: RequoteFlags = .{ .format = false, .raw = false };
    const format_flags: RequoteFlags = .{ .format = true, .raw = false };

    try std.testing.expectEqual(@as(?Requoting, null), requoting("\"a\"", raw_only, .double));
    try std.testing.expectEqual(@as(?Requoting, null), requoting("'x\"'", raw_only, .double));
    try std.testing.expectEqual(@as(?Requoting, null), requoting("x", plain_flags, .double));
    try std.testing.expectEqual(@as(?Requoting, null), requoting("'x'", plain_flags, .preserve));

    const clashing = requoting("'" ++ held ++ "'", format_flags, .double);

    try std.testing.expectEqual(@as(?Requoting, null), clashing);
}

test "a field quote counts the quotes ahead of a replacement field" {
    try std.testing.expect(fielded_quote("a\"{x}", '"'));
    try std.testing.expect(!fielded_quote("a{x}\"", '"'));
    try std.testing.expect(!fielded_quote("\"{{x}}", '"'));
}

test "a tripled string takes the wanted triple quote" {
    const fielded = "'''a\"{x}'''";
    const plain = tripled("'''abc'''", '"', false);
    const loose = tripled(fielded, '"', false);
    const plain_wanted: ?Requoting = .{ .quote = triple_double, .body = "abc", .rewrites = false };
    const loose_wanted: ?Requoting = .{
        .quote = triple_double,
        .body = "a\"{x}",
        .rewrites = false,
    };

    try std.testing.expectEqualDeep(plain_wanted, plain);
    try std.testing.expectEqualDeep(loose_wanted, loose);
    try std.testing.expectEqual(@as(?Requoting, null), tripled("\"\"\"abc\"\"\"", '"', false));
    try std.testing.expectEqual(@as(?Requoting, null), tripled("'''ab\"'''", '"', false));
    try std.testing.expectEqual(@as(?Requoting, null), tripled(fielded, '"', true));
}

test "an escape keeps its backslash and lowers its digits" {
    var out: Buffer = try .init(std.testing.allocator, 64);
    defer out.deinit(std.testing.allocator);

    try escaped(&out, "a\\XB\\xAB\\", .{ .raw = false, .unicode = true });
    try std.testing.expectEqualStrings("a\\XB\\xab\\", out.const_slice());

    out.clear();

    try escaped(&out, "\\xAB", .{ .raw = true, .unicode = true });
    try std.testing.expectEqualStrings("\\xAB", out.const_slice());

    out.clear();
    try escaped(&out, "\\N{em dash}\\uABCD", .{ .raw = false, .unicode = true });
    try std.testing.expectEqualStrings("\\N{EM DASH}\\uabcd", out.const_slice());

    out.clear();
    try escaped(&out, "\\N{em dash}\\uABCD\\xAB", .{ .raw = false, .unicode = false });
    try std.testing.expectEqualStrings("\\N{em dash}\\uABCD\\xab", out.const_slice());
}

test "a number writes the zero on each side of a bare point and lowers its marks" {
    var out: Buffer = try .init(std.testing.allocator, 64);
    defer out.deinit(std.testing.allocator);

    const cases = [_]struct { []const u8, []const u8 }{
        .{ "0XABcd", "0xABCD" },
        .{ "0o17", "0o17" },
        .{ "0B101", "0b101" },
        .{ "1E+5", "1e5" },
        .{ "1.5J", "1.5j" },
        .{ ".5e-3j", "0.5e-3j" },
        .{ "10", "10" },
        .{ "0e5", "0e5" },
    };

    for (cases) |case| {
        out.clear();

        try numbered(&out, case[0]);
        try std.testing.expectEqualStrings(case[1], out.const_slice());
    }

    const mantissas = [_]struct { []const u8, []const u8 }{
        .{ ".5", "0.5" },
        .{ "5.", "5.0" },
        .{ "5", "5" },
        .{ "1.25", "1.25" },
    };

    for (mantissas) |case| {
        out.clear();

        try mantissa(&out, case[0]);
        try std.testing.expectEqualStrings(case[1], out.const_slice());
    }
}

test "a writer past its buffer reports the overflow" {
    const gpa = std.testing.allocator;
    var narrow: Buffer = try .init(gpa, 2);
    defer narrow.deinit(gpa);

    var short: Buffer = try .init(gpa, 3);
    defer short.deinit(gpa);

    try std.testing.expectError(error.Overflow, numbered(&narrow, "12345"));

    narrow.clear();

    try std.testing.expectError(error.Overflow, quoted_body(&narrow, "a\\'b", '"', true));
    try std.testing.expectError(error.Overflow, relettered(&short, "Rb'x'", .double));
}

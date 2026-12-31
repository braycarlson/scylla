const std = @import("std");
const assert = std.debug.assert;
const Range = Stream.Range;
const Stream = @import("stream.zig");
const expression = @import("expression.zig");

const Prefix = struct {
    next: u32,
    tail: Tail,
};

const Tail = enum {
    done,
    sign,
    unsigned,
};

const Word = struct {
    signed: bool,
    text: []const u8,
};

const word_bytes_max: u32 = 64;

pub fn nth_error(stream: *const Stream, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= stream.count());

    const first = stream.next(range.start);
    if (first >= range.end) return range.end;

    const keyword = stream.names(first, "even") or stream.names(first, "odd");
    const alone = keyword or stream.raw[first] == .number;

    if (alone) {
        const second = stream.next(first + 1);
        if (second >= range.end) return null;
    }

    const prefix = prefix_of(stream, .{ .end = range.end, .start = first }) orelse return first;
    const offset = stream.next(prefix.next);

    if (offset >= range.end) return if (prefix.tail == .unsigned) range.end else null;

    const held: Range = .{ .end = range.end, .start = offset };

    return switch (prefix.tail) {
        .done => offset,
        .sign => signed_error(stream, held),
        .unsigned => unsigned_error(stream, held),
    };
}

fn prefix_of(stream: *const Stream, range: Range) ?Prefix {
    assert(range.start < range.end);
    assert(range.end <= stream.count());

    const first = range.start;

    switch (stream.raw[first]) {
        .identifier => {
            const word: Word = .{ .signed = true, .text = stream.text_at(first) };
            const tail = tail_of(&word) orelse return null;

            return .{ .next = first + 1, .tail = tail };
        },
        .number, .plus => {
            const name = first + 1;
            if (name >= range.end) return null;
            if (!stream.adjacent(name)) return null;

            const named = stream.raw[name] == .identifier or stream.raw[name] == .unit;

            if (!named) return null;

            const word: Word = .{ .signed = false, .text = stream.text_at(name) };
            const tail = tail_of(&word) orelse return null;

            return .{ .next = name + 1, .tail = tail };
        },
        else => return null,
    }
}

fn tail_of(word: *const Word) ?Tail {
    assert(word.text.len > 0);
    assert(word.text.len <= std.math.maxInt(u32));

    var bytes: [word_bytes_max]u8 = undefined;
    var text = expression.name_decoded(word.text, &bytes) orelse return null;

    if (word.signed) {
        if (text.len > 0) {
            if (text[0] == '-') text = text[1..];
        }
    }

    if (text.len == 0) return null;
    if (std.ascii.toLower(text[0]) != 'n') return null;
    if (text.len == 1) return .sign;
    if (text[1] != '-') return null;
    if (text.len == 2) return .unsigned;

    for (text[2..]) |byte| {
        if (!std.ascii.isDigit(byte)) return null;
    }

    return .done;
}

fn signed_error(stream: *const Stream, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end <= stream.count());

    const next = stream.next(range.start + 1);

    switch (stream.raw[range.start]) {
        .minus, .plus => {
            if (next >= range.end) return range.end;
            return unsigned_error(stream, .{ .end = range.end, .start = next });
        },
        .number => {
            if (!has_sign(stream.text_at(range.start))) return range.start;
            return if (next < range.end) next else null;
        },
        else => return range.start,
    }
}

fn unsigned_error(stream: *const Stream, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end <= stream.count());

    if (stream.raw[range.start] != .number) return range.start;
    if (has_sign(stream.text_at(range.start))) return range.start;

    const next = stream.next(range.start + 1);
    return if (next < range.end) next else null;
}

fn has_sign(text: []const u8) bool {
    assert(text.len > 0);

    return text[0] == '+' or text[0] == '-';
}

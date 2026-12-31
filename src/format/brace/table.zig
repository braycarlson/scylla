const std = @import("std");
const assert = std.debug.assert;
const Span = @import("../../stdx.zig").bounded.Span;
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const walk = @import("../walk.zig");
const Emitter = core.Emitter;

pub const Table = struct {
    close: u32,
    first: u32,
    hole: u32,
    open: u32,
    placeholder: u32,

    pub const empty: Table = .{
        .close = 0,
        .first = 0,
        .hole = 0,
        .open = 0,
        .placeholder = 0,
    };
};

const Cursor = struct {
    cell: u32 = 0,
    column: u32 = 0,
};

const base_words: []const []const u8 = &.{
    "describe",
    "fdescribe",
    "fit",
    "ftest",
    "it",
    "test",
    "xdescribe",
    "xit",
    "xtest",
};

const blanks = " \t\r\n";
const column_max: u32 = 64;
const failing_words: []const []const u8 = &.{ "failing", "fails" };
const link_max: u32 = 8;

const link_words: []const []const u8 = &.{
    "concurrent",
    "failing",
    "fails",
    "only",
    "sequential",
    "skip",
    "todo",
};

const separator = " | ";
const table_words: []const []const u8 = &.{ "each", "for" };

pub fn holds(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.table.open <= emitter.table.close);

    if (position <= emitter.table.open) return false;
    return position < emitter.table.close;
}

pub fn written(emitter: *Emitter, position: u32) error{Overflow}!bool {
    assert(position < emitter.count);
    assert(emitter.table.open <= emitter.table.close);

    if (emitter.table.close == 0) return opened(emitter, position);
    if (position == emitter.table.close) return closed(emitter, position);
    if (position < emitter.table.hole) return false;

    const text = emitter.tokens[position].span();

    if (position == emitter.table.hole) {
        try emitter.document.push(.{ .chunk = text });

        emitter.document.set_flattened(false);

        return true;
    }

    if (walk.substituting(emitter.source, emitter.tokens[position])) {
        emitter.table.hole = emitter.brackets.close_of(position) orelse return false;

        try emitter.document.push(.{ .chunk = text });

        emitter.document.set_flattened(true);

        return true;
    }

    try chunked(emitter, position);

    return true;
}

fn opened(emitter: *Emitter, position: u32) error{Overflow}!bool {
    assert(position < emitter.count);
    assert(emitter.table.close == 0);

    const close = shaped(emitter, position) orelse return false;

    assert(close > position);

    try emitter.document.push(.{ .chunk = emitter.tokens[position].span() });

    emitter.table = .{
        .close = close,
        .first = emitter.document.count(),
        .hole = 0,
        .open = position,
        .placeholder = emitter.arena.count(),
    };

    try emitter.document.push(.indent);
    try emitter.document.push(.hard_line);

    return true;
}

fn closed(emitter: *Emitter, position: u32) error{Overflow}!bool {
    assert(position == emitter.table.close);
    assert(!emitter.document.flattened);

    try settled(emitter);

    emitter.table = .empty;

    try emitter.document.push(.dedent);
    try emitter.document.push(.hard_line);
    try emitter.document.push(.{ .chunk = emitter.tokens[position].span() });

    return true;
}

fn chunked(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(holds(emitter, position));
    assert(position + 1 < emitter.count);

    const heads = position == emitter.table.open + 1;

    if (heads) {
        try headed(emitter, position);
    } else {
        const text = emitter.tokens[position].text(emitter.source);
        const parted = std.mem.findScalar(u8, text, '|') != null;
        if (parted) return placed(emitter);
    }

    if (position + 1 == emitter.table.close) return;

    try emitter.document.push(.hard_line);
}

fn headed(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position == emitter.table.open + 1);
    assert(position < emitter.table.close);

    const token = emitter.tokens[position];
    const text = token.text(emitter.source);
    var cells = std.mem.splitScalar(u8, text, '|');

    for (0..column_max) |index| {
        const cell = cells.next() orelse break;
        const trimmed = std.mem.trim(u8, cell, blanks);

        assert(trimmed.len > 0);

        if (index > 0) try placed(emitter);

        const offset: u32 = @intCast(trimmed.ptr - emitter.source.ptr);

        try emitter.document.push(.{
            .chunk = .{ .offset = offset, .length = @intCast(trimmed.len) },
        });
    }

    assert(cells.peek() == null);
}

fn placed(emitter: *Emitter) error{Overflow}!void {
    assert(emitter.table.close > 0);
    assert(emitter.table.placeholder <= emitter.arena.count());

    try emitter.document.push(.{ .chunk_arena = placeholder_of(emitter) });
}

fn placeholder_of(emitter: *const Emitter) Span {
    assert(emitter.table.close > 0);
    assert(emitter.table.placeholder <= emitter.arena.count());

    return .{ .offset = emitter.table.placeholder, .length = 0 };
}

fn settled(emitter: *Emitter) error{Overflow}!void {
    assert(emitter.table.close > 0);
    assert(emitter.table.first < emitter.document.count());

    var widths: [column_max]u32 = @splat(0);
    var cursor: Cursor = .{};

    for (emitter.table.first..emitter.document.count()) |held| {
        const index: u32 = @intCast(held);

        if (placeheld(emitter, index)) {
            widths[cursor.column] = @max(widths[cursor.column], cursor.cell);
        }

        cursor = stepped(emitter, cursor, index);
    }

    cursor = .{};

    for (emitter.table.first..emitter.document.count()) |held| {
        const index: u32 = @intCast(held);
        const following = stepped(emitter, cursor, index);

        if (placeheld(emitter, index)) {
            const offset = emitter.arena.count();

            for (cursor.cell..widths[cursor.column]) |_| try emitter.arena.push_byte(' ');

            try emitter.arena.push(separator);

            const length = emitter.arena.count() - offset;

            emitter.document.replace(
                index,
                .{ .chunk_arena = .{ .offset = offset, .length = length } },
            );
        }

        cursor = following;
    }
}

fn placeheld(emitter: *const Emitter, index: u32) bool {
    assert(index < emitter.document.count());
    assert(emitter.table.placeholder <= emitter.arena.count());

    const element = emitter.document.elements_slice()[index];
    return element.eql(.{ .chunk_arena = placeholder_of(emitter) });
}

fn stepped(emitter: *const Emitter, cursor: Cursor, index: u32) Cursor {
    assert(cursor.column < column_max);
    assert(index < emitter.document.count());

    if (emitter.document.elements_slice()[index] == .hard_line) return .{};
    if (placeheld(emitter, index)) return .{ .column = cursor.column + 1 };

    const width = columns(emitter, index);
    return .{ .cell = cursor.cell + width, .column = cursor.column };
}

fn columns(emitter: *const Emitter, index: u32) u32 {
    assert(index < emitter.document.count());
    assert(emitter.source.len <= std.math.maxInt(u32));

    return switch (emitter.document.elements_slice()[index]) {
        .chunk, .starred, .verbatim => |span| spelled(emitter.source, span),
        .chunk_arena, .joined, .verbatim_arena => |span| spelled(
            emitter.arena.const_slice(),
            span,
        ),
        .space => 1,
        .text => |text| switch (text.source) {
            .arena, .suffix, .suffix_pragma => spelled(emitter.arena.const_slice(), text.span),
            .document => spelled(emitter.source, text.span),
            .literal => text.span.length,
        },
        else => 0,
    };
}

fn spelled(bytes: []const u8, span: Span) u32 {
    assert(span.end() <= bytes.len);
    assert(bytes.len <= std.math.maxInt(u32));

    return walk.columns(bytes, .{ .from = span.offset, .to = span.end() });
}

fn shaped(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.document.flattened) return null;
    if (!tmpl.template_walked(emitter, open)) return null;
    if (!tagged(emitter, open)) return null;

    const close = tmpl.template_body(emitter, open) orelse return null;
    const count = header_columns(emitter, open + 1) orelse return null;
    if (!rows_shaped(emitter, .{ .close = close, .open = open + 1 }, count)) return null;
    return close;
}

fn tagged(emitter: *const Emitter, tick: u32) bool {
    assert(tick < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const last = emit.back_of(emitter, tick) orelse return false;
    const typed = walk.eql(emitter.tokens[last].text(emitter.source), ">");
    const angle = if (typed) tern.angle_opening(emitter, last) orelse return false else tick;
    const name = if (typed) emit.back_of(emitter, angle) orelse return false else last;
    if (!word_listed(table_words, emitter.tokens[name].text(emitter.source))) return false;

    var failing = false;
    var scan = name;

    for (0..link_max) |_| {
        const dot = emit.back_of(emitter, scan) orelse return false;
        if (!emitter.tokens[dot].is_punctuation(.dot)) return false;

        scan = emit.back_of(emitter, dot) orelse return false;

        const text = emitter.tokens[scan].text(emitter.source);

        if (word_listed(base_words, text)) {
            const described = failing and walk.eql(text, "describe");
            if (described) return false;

            const before = emit.back_of(emitter, scan) orelse return true;
            return !emit.is_dot(emitter, before);
        }

        if (!word_listed(link_words, text)) return false;

        failing = failing or word_listed(failing_words, text);
    }

    return false;
}

fn header_columns(emitter: *const Emitter, header: u32) ?u32 {
    assert(header > 0);
    assert(header < emitter.count);

    const token = emitter.tokens[header];
    if (token.kind != .string) return null;

    const text = token.text(emitter.source);
    const title = std.mem.trim(u8, text, blanks);
    if (title.len == 0) return null;
    if (std.mem.findAny(u8, title, "\r\n") != null) return null;

    const tail = std.mem.trimStart(u8, text, blanks)[title.len..];
    if (std.mem.findScalar(u8, tail, '\n') == null) return null;

    var cells = std.mem.splitScalar(u8, title, '|');
    var count: u32 = 0;

    for (0..column_max) |_| {
        const cell = cells.next() orelse break;
        if (std.mem.trim(u8, cell, blanks).len == 0) return null;

        count += 1;
    }

    if (cells.peek() != null) return null;

    assert(count > 0);

    return count;
}

fn rows_shaped(emitter: *const Emitter, pair: core.Pair, count: u32) bool {
    assert(pair.open < pair.close);
    assert(count > 0);

    var column: u32 = 0;
    var scan = pair.open + 1;

    for (pair.open..pair.close) |_| {
        if (scan == pair.close) return column == 0;
        if (!walk.substituting(emitter.source, emitter.tokens[scan])) return false;

        const shut = emitter.brackets.close_of(scan) orelse return false;
        if (!cell_shaped(emitter, .{ .close = shut, .open = scan })) return false;

        column += 1;

        if (column == count) column = 0;

        scan = shut + 1;

        if (scan == pair.close) return column == 0;

        const text = emitter.tokens[scan].text(emitter.source);
        const trimmed = std.mem.trim(u8, text, blanks);
        const lined = std.mem.findScalar(u8, text, '\n') != null;
        const parted = trimmed.len == 0 and (lined or scan + 1 == pair.close);
        const joined = walk.eql(trimmed, "|") and !lined;
        const passes = if (column == 0) parted else joined;
        if (!passes) return false;

        scan += 1;
    }

    return false;
}

fn cell_shaped(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const from = emitter.tokens[pair.open].end();
    const to = emitter.tokens[pair.close].offset;
    const text = emitter.source[from..to];
    if (std.mem.trim(u8, text, blanks).len == 0) return false;
    if (std.mem.findScalar(u8, text, '\n') != null) return false;

    for (pair.open + 1..pair.close) |held| {
        const scan: u32 = @intCast(held);
        const token = emitter.tokens[scan];
        const word = token.text(emitter.source);
        if (walk.eql(word, "class")) return false;
        if (token.kind != .block_start) continue;
        if (walk.substituting(emitter.source, token)) continue;

        const before = emit.back_of(emitter, scan) orelse return false;
        const prior = emitter.tokens[before];
        const bodied = prior.is_punctuation(.paren_close) or
            walk.eql(prior.text(emitter.source), "=>");
        if (!bodied) continue;
        if (emit.ahead_of(emitter, scan) != emitter.brackets.close_of(scan)) return false;
    }

    return true;
}

fn word_listed(words: []const []const u8, text: []const u8) bool {
    assert(words.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (walk.eql(word, text)) return true;
    }

    return false;
}

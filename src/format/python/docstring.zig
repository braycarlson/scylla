const std = @import("std");
const assert = std.debug.assert;
const Brackets = @import("../python.zig").Brackets;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const Comment = @import("comment.zig").Comment;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const QuotePreference = @import("../python.zig").QuotePreference;
const Run = @import("../python.zig").Run;
const Span = @import("../../stdx.zig").bounded.Span;
const Spelling = @import("literal.zig").Spelling;
const body_escaped = @import("literal.zig").body_escaped;
const byte_at = @import("../../text.zig").scan.byte_at;
const byte_order_mark = @import("../../text.zig").scan.byte_order_mark;
const concat = @import("concat.zig");
const ends_line = @import("../python.zig").ends_line;
const is_layout = @import("../python.zig").is_layout;
const line_break_width = @import("../../text.zig").scan.line_break_width;
const odd_slashes = @import("literal.zig").odd_slashes;
const vertical = @import("blank.zig");
const whitespace_scan = @import("../../text.zig").scan.whitespace_scan;
const whitespace_scan_back = @import("../../text.zig").scan.whitespace_scan_back;
const whitespace_width = @import("../../text.zig").scan.whitespace_width;

const Indentation = struct {
    columns: u32,
    length: u32,

    fn of(line: []const u8) Indentation {
        assert(line.len <= @divFloor(std.math.maxInt(u32), tab_columns));

        const spaces = run_length(line, ' ');
        const tabs = run_length(line[spaces..], '\t');
        const aligned = run_length(line[spaces + tabs ..], ' ');
        const end = spaces + tabs + aligned;
        const tabbed = byte_at(line, end) == '\t';

        if (tabs == 0) return .{ .columns = spaces, .length = spaces };

        if (aligned == 0) {
            return .{
                .columns = (@divFloor(spaces, tab_columns) + tabs) * tab_columns,
                .length = end,
            };
        }

        const columns = spaces + tabs * tab_columns + aligned;
        const smart = spaces == 0 and !tabbed;
        if (smart) return .{ .columns = columns, .length = end };
        return mixed(line, .{ .columns = columns, .length = end });
    }

    fn mixed(line: []const u8, opening: Indentation) Indentation {
        assert(opening.length <= line.len);
        assert(opening.length <= opening.columns);

        var held = opening;

        for (opening.length..line.len) |_| {
            if (held.length >= line.len) break;

            const tab = line[held.length] == '\t';
            const width = space_width(line, held.length);
            if (width == 0) break;

            held.columns += if (tab) tab_columns - held.columns % tab_columns else width;
            held.length += width;
        }

        assert(held.length <= held.columns);

        return held;
    }

    fn shared(body: []const u8) ?Indentation {
        assert(body.len <= @divFloor(std.math.maxInt(u32), tab_columns));

        var held: ?Indentation = null;
        var offset = line_stop(body, 0);

        for (0..body.len) |_| {
            if (offset == body.len) break;

            const start = offset + line_break_width(body, offset);

            offset = line_stop(body, start);

            const line = body[start..offset];
            if (lead_width(line) == line.len) continue;

            const found: Indentation = .of(line);
            const narrower = if (held) |least| found.columns < least.columns else true;
            if (narrower) held = found;
        }

        assert(offset == body.len);

        return held;
    }
};

const IndentedLine = struct {
    bytes: []const u8,
    shared: Indentation,
};

const tab_columns: u32 = 8;

pub fn emit(emitter: *Emitter, span: Span) error{Overflow}!void {
    assert(span.length > 0);
    assert(span.end() <= emitter.source.len);

    const bytes = span.text(emitter.source);
    const preference: QuotePreference = if (emitter.quote == .preserve) .preserve else .double;
    const offset = emitter.arena.count();

    const spelling = Spelling.of(bytes, preference) orelse {
        return emitter.document.push(.{ .verbatim = span });
    };

    try emitter.arena.push(spelling.prefix.slice());
    try emitter.arena.push(spelling.quote);

    if (body_escaped(bytes)) {
        try spelling.write(emitter.arena, spelling.body);
    } else {
        try reindented(emitter, &spelling);
    }

    try emitter.arena.push(spelling.quote);

    const held: Span = .{ .offset = offset, .length = emitter.arena.count() - offset };

    return emitter.document.push(.{ .verbatim_arena = held });
}

fn reindented(emitter: *Emitter, spelling: *const Spelling) error{Overflow}!void {
    assert(spelling.quote.len > 0);
    assert(spelling.body.len <= emitter.source.len);

    const arena = emitter.arena;
    const body = spelling.body;
    const opening = trimmed(body[0..line_stop(body, 0)]);
    const first = opening[lead_width(opening)..];
    const shared: ?Indentation = .shared(body);
    const start = arena.count();
    const quoted = !spelling.rewrites and first.len > 0 and first[0] == spelling.quote[0];

    if (quoted) try arena.push(" ");

    try spelling.write(arena, first);

    if (shared) |held| try reindented_lines(emitter, spelling, held);

    const blank = shared == null and first.len == 0 and body.len > 0;
    const spaced = blank or spelling.chaperoned(arena.const_slice()[start..]);

    if (spaced) try arena.push(" ");
}

fn reindented_lines(
    emitter: *Emitter,
    spelling: *const Spelling,
    shared: Indentation,
) error{Overflow}!void {
    assert(shared.length <= shared.columns);
    assert(emitter.indent_width > 0);

    const body = spelling.body;
    const width = emitter.indent * emitter.indent_width;
    var offset = line_stop(body, 0);

    assert(offset < body.len);

    for (0..body.len) |_| {
        if (offset == body.len) break;

        const start = offset + line_break_width(body, offset);

        offset = line_stop(body, start);

        const line = trimmed(body[start..offset]);

        try emitter.arena.push("\n");

        if (line.len > 0) {
            try spaced_out(emitter.arena, width);
            try reindented_line(emitter, spelling, &.{ .bytes = line, .shared = shared });
        } else if (offset == body.len) {
            try spaced_out(emitter.arena, width);
        } else {
            assert(offset < body.len);
        }
    }

    assert(offset == body.len);
}

fn reindented_line(
    emitter: *Emitter,
    spelling: *const Spelling,
    line: *const IndentedLine,
) error{Overflow}!void {
    assert(line.bytes.len > 0);
    assert(line.shared.length <= line.shared.columns);

    const lead = lead_width(line.bytes);
    const spaced = std.mem.findNone(u8, line.bytes[0..lead], " ") == null;

    if (spaced) {
        assert(line.shared.length <= lead);

        return spelling.write(emitter.arena, line.bytes[line.shared.length..]);
    }

    const held: Indentation = .of(line.bytes);

    assert(held.columns >= line.shared.columns);

    try spaced_out(emitter.arena, held.columns - line.shared.columns);

    return spelling.write(emitter.arena, line.bytes[lead..]);
}

fn spaced_out(arena: *Buffer, count: u32) error{Overflow}!void {
    assert(count <= std.math.maxInt(u32) / 2);

    const start = arena.count();

    for (0..count) |_| try arena.push(" ");

    assert(arena.count() - start == count);
}

fn run_length(bytes: []const u8, wanted: u8) u32 {
    assert(bytes.len <= std.math.maxInt(u32));
    assert(wanted == ' ' or wanted == '\t');

    return @intCast(std.mem.findNone(u8, bytes, &.{wanted}) orelse bytes.len);
}

fn line_stop(body: []const u8, offset: u32) u32 {
    assert(offset <= body.len);

    const stop: u32 = @intCast(std.mem.findAnyPos(u8, body, offset, "\n\r") orelse body.len);

    assert(stop >= offset);

    return stop;
}

fn space_width(line: []const u8, offset: u32) u32 {
    assert(offset < line.len);

    const marked = std.mem.startsWith(u8, line[offset..], byte_order_mark);
    if (marked) return 0;

    const width = whitespace_width(line, offset);

    assert(offset + width <= line.len);

    return width;
}

fn lead_width(line: []const u8) u32 {
    assert(line.len <= std.math.maxInt(u32));

    const stop = whitespace_scan(line, 0);
    const marked = std.mem.find(u8, line[0..stop], byte_order_mark) orelse return stop;

    assert(marked < stop);

    return @intCast(marked);
}

fn trimmed(line: []const u8) []const u8 {
    assert(line.len <= std.math.maxInt(u32));

    const start = whitespace_scan_back(line, @intCast(line.len));
    const marked = std.mem.findLast(u8, line[start..], byte_order_mark) orelse {
        return line[0..start];
    };
    const stop = start + marked + byte_order_mark.len;

    assert(stop <= line.len);

    return line[0..stop];
}

pub fn starts_docstring(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const count: u32 = @intCast(emitter.tokens.len);
    var scan = position;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        const indentation = kind == .dedent or kind == .indent;
        if (indentation) return false;

        const skipped = is_layout(kind) or kind == .comment;
        if (!skipped) break;
    }

    if (scan >= count) return false;
    if (emitter.raw[scan] == .paren_open) return parens(emitter, scan) != null;
    if (emitter.raw[scan] != .string_plain) return false;

    while (scan < count) : (scan += 1) {
        if (emitter.raw[scan] != .string_plain) break;
    }

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (kind == .comment) continue;
        return ends_line(kind) or is_layout(kind);
    }

    return true;
}

pub fn documents(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    if (docstring_open(emitter, run) != null) return true;
    if (!emitter.starting) return false;
    return documents_between(emitter, run);
}

pub fn documented(emitter: *Emitter, run: Run) void {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    const tail = emitter.rider(run.last) orelse run.last;

    emitter.documented = emitter.indent == 0 or classes_above(emitter, run.first);
    emitter.documented_past = emitter.indent == 0 and vertical.comments_trail(emitter, tail);
}

pub fn extent(emitter: *const Emitter, run: Run) Run {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    const open_at = docstring_open(emitter, run) orelse return run;
    const close_at = parens(emitter, open_at).?;

    return nested_parens(emitter, .{ .open_at = open_at, .close_at = close_at });
}

pub fn extent_parted(emitter: *const Emitter, last: u32) ?Run {
    assert(last < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    var first = last;

    for (0..last) |_| {
        const prior = emitter.prior_token_before(first) orelse break;
        const ended = std.mem.findScalar(Kind, emitter.raw[prior + 1 .. first], .newline) != null;
        const joins = emitter.raw[prior] == .string_plain and !ended;
        if (!joins) break;

        first = prior;
    }

    if (first == last) return null;

    const held = nested_parens(emitter, .{ .open_at = first, .close_at = last });
    if (!documents_between(emitter, held)) return null;
    return held;
}

pub fn wrap_parted(
    emitter: *Emitter,
    bounds: struct { position: u32, stop: u32 },
) error{Overflow}!bool {
    assert(bounds.position < bounds.stop);
    assert(bounds.stop <= emitter.tokens.len);

    const run = parted(emitter, bounds.position) orelse return false;

    try emitter.wrapping(&.{ .end = bounds.stop, .from = bounds.position, .heads = true });

    if (concat.parts_broken(emitter, run)) try emitter.document.push(.broken);

    return true;
}

fn parted(emitter: *const Emitter, first: u32) ?Run {
    assert(first < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.raw[first] != .string_plain) return null;

    const last = emitter.concat_end(first) orelse return null;
    const run: Run = .{ .first = first, .last = last };
    const plain = std.mem.findNone(Kind, emitter.raw[first .. last + 1], &.{.string_plain}) == null;
    if (!plain) return null;
    if (concat.joined_end(emitter, run) == last) return null;
    if (!documents_between(emitter, run)) return null;
    return run;
}

fn parted_breaks(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    if (run.first == run.last) return false;
    if (concat.joined_end(emitter, run) == run.last) return false;
    if (concat.parts_broken(emitter, run)) return true;
    if (concat.run_multiline(emitter, run)) return true;

    const count: u32 = @intCast(emitter.tokens.len);
    const close_at = emitter.next_token(.{ .end = count, .start = run.last }) orelse run.last;
    const noted = if (emitter.rider(close_at)) |at| Comment.at(emitter, at).columns() else 0;
    const width = emitter.indent * emitter.indent_width + emitter.measured(run);

    return width + noted > emitter.line_width;
}

pub fn joined(emitter: *Emitter, span: Span) error{Overflow}!Span {
    assert(span.length > 1);
    assert(span.end() <= emitter.arena.count());

    const offset = emitter.arena.count();
    const bytes = span.text(emitter.arena.const_slice());
    const quote = bytes[0..1];
    const opening = trimmed(bytes[1 .. bytes.len - 1]);
    const body = opening[lead_width(opening)..];

    try emitter.arena.push(quote);
    try emitter.arena.push(body);

    if (odd_slashes(body)) try emitter.arena.push(" ");

    try emitter.arena.push(quote);

    return .{ .offset = offset, .length = emitter.arena.count() - offset };
}

fn docstring_open(emitter: *const Emitter, run: Run) ?u32 {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    var back = run.first;

    while (back > 0) {
        back -= 1;

        const kind = emitter.raw[back];
        if (is_layout(kind)) continue;
        if (kind == .comment) continue;
        if (kind != .paren_open) return null;

        const close_at = parens(emitter, back) orelse return null;

        assert(close_at > run.last);

        if (emitter.next_token(.{
            .end = close_at + 1,
            .start = run.last,
        }) != close_at) return null;

        return back;
    }

    return null;
}

pub fn parens(emitter: *const Emitter, open_at: u32) ?u32 {
    assert(open_at < emitter.tokens.len);
    assert(emitter.raw[open_at] == .paren_open);

    const count: u32 = @intCast(emitter.tokens.len);
    var depth: u32 = 1;
    var scan = emitter.next_token(.{ .end = count, .start = open_at }) orelse return null;

    for (0..count) |_| {
        const kind = emitter.raw[scan];

        if (kind != .comment) {
            if (kind != .paren_open) break;
        }

        if (kind == .paren_open) depth += 1;

        scan = emitter.next_token(.{ .end = count, .start = scan }) orelse return null;
    }

    if (emitter.raw[scan] != .string_plain) return null;

    var run: Run = .{ .first = scan, .last = scan };

    for (0..count) |_| {
        if (emitter.raw[scan] != .string_plain) break;

        run.last = scan;
        scan = emitter.next_token(.{ .end = count, .start = scan }) orelse return null;
    }

    if (emitter.raw[scan] != .paren_close) return null;
    if (parted_breaks(emitter, run)) return null;

    for (1..depth) |_| {
        scan = emitter.next_token(.{ .end = count, .start = scan }) orelse return null;
        if (emitter.raw[scan] != .paren_close) return null;
    }

    const nested = nested_parens(emitter, .{ .open_at = open_at, .close_at = scan });
    if (!documents_between(emitter, nested)) return null;
    return scan;
}

fn nested_parens(emitter: *const Emitter, brackets: Brackets) Run {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);

    const count: u32 = @intCast(emitter.tokens.len);
    var span: Run = .{ .first = brackets.open_at, .last = brackets.close_at };

    for (0..count) |_| {
        var back = span.first;

        while (back > 0) {
            back -= 1;

            const kind = emitter.raw[back];

            if (!is_layout(kind)) {
                if (kind != .comment) break;
            }
        }

        const after = emitter.next_token(.{ .end = count, .start = span.last }) orelse break;

        if (back == span.first) break;
        if (emitter.raw[back] != .paren_open) break;
        if (emitter.raw[after] != .paren_close) break;

        span = .{ .first = back, .last = after };
    }

    return span;
}

pub fn documents_between(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    const count: u32 = @intCast(emitter.tokens.len);
    var scan = run.last + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (kind == .comment) continue;
        if (ends_line(kind)) break;
        if (!is_layout(kind)) return false;

        break;
    }

    var back = run.first;

    while (back > 0) {
        back -= 1;

        const kind = emitter.raw[back];
        const skipped = is_layout(kind) or kind == .comment;
        if (skipped) continue;
        return kind == .colon and defines(emitter, back);
    }

    return true;
}

pub fn classes_above(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    var back = position;

    while (back > 0) {
        back -= 1;

        const kind = emitter.raw[back];
        const skipped = is_layout(kind) or kind == .comment;
        if (skipped) continue;
        return kind == .colon and opens_class(emitter, back);
    }

    return false;
}

fn opens_class(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .colon);

    return emitter.raw[emitter.line_opener_at(position + 1)] == .class_keyword;
}

fn defines(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .colon);

    return emitter.opens_definition(emitter.line_opener_at(position + 1));
}

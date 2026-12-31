const std = @import("std");
const assert = std.debug.assert;
const Brackets = @import("../python.zig").Brackets;
const Comment = @import("comment.zig").Comment;
const Document = @import("../ir.zig").Document;
const Element = @import("../ir.zig").Element;
const Emitter = @import("../python.zig").Emitter;
const Frame = @import("../python.zig").Frame;
const Kind = @import("../python.zig").Kind;
const QuotePreference = @import("../python.zig").QuotePreference;
const Range = @import("../python.zig").Range;
const Run = @import("../python.zig").Run;
const Source = @import("../ir.zig").Source;
const Span = @import("../../stdx.zig").bounded.Span;
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const comment_head = @import("comment.zig").comment_head;
const ends_operand = @import("kinds.zig").ends_operand;
const format_nest_max = @import("../python.zig").format_nest_max;
const format_quote = @import("field.zig").format_quote;
const group_depth_max = @import("../ir.zig").group_depth_max;
const is_augmented = @import("../python.zig").is_augmented;
const is_close = @import("../python.zig").is_close;
const is_layout = @import("kinds.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const other_quote = @import("literal.zig").other_quote;
const power = @import("power.zig");
const preferring = @import("literal.zig").preferring;
const prefix_of = @import("literal.zig").prefix_of;
const prefix_written = @import("literal.zig").prefix_written;
const quote_spelling = @import("field.zig").quote_spelling;
const quoted_body = @import("literal.zig").quoted_body;
const refielded = @import("field.zig").refielded;
const respaced = @import("field.zig").respaced;
const respecified = @import("field.zig").respecified;
const slice = @import("slice.zig");
const suffix = @import("suffix.zig");
const suffix_held_max = @import("../print.zig").suffix_held_max;
const text_columns = @import("../../text.zig").unicode.text_columns;
const triple_double = @import("literal.zig").triple_double;
const triple_single = @import("literal.zig").triple_single;
pub const Refit = @import("field.zig").Refit;

const Flags = packed struct(u8) {
    converted: bool = false,
    floats: bool = false,
    raw: bool = false,
    requote: bool = false,
    spaced: bool = false,
    specced: bool = false,
    specification: bool = false,
    tripled: bool = false,
};

const Floated = struct {
    own_line: bool,
    token: u32,
};

pub const Formatted = struct {
    close: u32,
    end: u32,
    flags: Flags,
    flat: bool,
    open: u32,
    quote: u8,
    stop: u32,
    tupled: Tupled,

    pub const idle: Formatted = .{
        .close = none,
        .end = none,
        .flags = .{},
        .flat = false,
        .open = none,
        .quote = 0,
        .stop = none,
        .tupled = .none,
    };

    pub fn active(formatted: *const Formatted) bool {
        if (formatted.end == none) assert(formatted.close == none);

        return formatted.end != none;
    }

    pub fn floats(formatted: *const Formatted) bool {
        if (!formatted.active()) assert(!formatted.flags.floats);

        return formatted.flags.floats;
    }
};

pub const Nesting = struct {
    count: u32,
    depth: u32,
    floated: [floated_max]Floated,
    floated_count: u32,
    formats: [format_nest_max]Formatted,
    held_from: u32,

    pub const empty: Nesting = .{
        .count = 0,
        .depth = 0,
        .floated = @splat(.{ .own_line = false, .token = 0 }),
        .floated_count = 0,
        .formats = @splat(.idle),
        .held_from = none,
    };

    fn push(nesting: *Nesting, formatted: *const Formatted) error{Overflow}!void {
        assert(formatted.active());
        assert(nesting.count <= format_nest_max);

        if (nesting.count == format_nest_max) return error.Overflow;

        nesting.formats[nesting.count] = formatted.*;
        nesting.count += 1;
    }

    fn pop(nesting: *Nesting) Formatted {
        assert(nesting.count <= format_nest_max);

        if (nesting.count == 0) return .idle;

        nesting.count -= 1;

        const formatted = nesting.formats[nesting.count];

        assert(formatted.active());

        return formatted;
    }
};

const Level = struct {
    call: bool,
    commas: u32,
    kind: Kind,
    parameters: u32,
};

const Lone = enum { best, never, none };

const Tuple = struct {
    first: u32,
    magic: bool,
    single: bool,
    trailed: bool,
};

pub const Tupled = enum(u8) { grouped, none, single };
const floated_max: u32 = 12;
const none: u32 = std.math.maxInt(u32);

comptime {
    assert(floated_max + 4 <= suffix_held_max);
}

pub fn wrapped(emitter: *Emitter, position: u32, kind: Kind) error{Overflow}!bool {
    assert(position < emitter.tokens.len);
    assert(emitter.wrap == null);
    assert(kind.is_token());

    switch (try lone(emitter, position, kind)) {
        .best => {
            try emitter.wrap_line(position);

            return true;
        },
        .never => return true,
        .none => return false,
    }
}

fn lone(emitter: *Emitter, position: u32, kind: Kind) error{Overflow}!Lone {
    assert(kind.is_token());
    assert(position < emitter.tokens.len);

    const assigns = kind == .equal or kind == .return_keyword or is_augmented(kind);
    const first = position + 1;

    if (!assigns) return .none;
    if (emitter.depth > 0) return .none;
    if (first >= emitter.tokens.len) return .none;
    if (emitter.raw[first] != .f_string_start) return .none;

    const end = emitter.wrap_end(position);

    assert(position < end);
    assert(end <= emitter.tokens.len);

    if (first >= end) return .none;

    const last = emitter.fstring_end(first) orelse return .none;

    assert(first < last);
    assert(emitter.raw[last] == .f_string_end);

    const run: Run = .{ .first = first, .last = last };

    if (last + 1 != end) return .none;
    if (!multiline(emitter, run)) return .none;
    if (lined(emitter, run)) return .none;

    const offset = emitter.arena.count();
    defer emitter.arena.truncate(offset);

    if (!try refielded(emitter, run, 0, false)) return .none;

    const text = emitter.arena.const_slice()[offset..];
    const width = text_columns(text, emitter.indent_width);
    const comment = if (emitter.rider(last)) |at| Comment.at(emitter, at).columns() else 0;
    const inner = (emitter.indent + 1) * emitter.indent_width;
    if (inner + width + comment > emitter.line_width) return .never;
    return .best;
}

pub fn preference(emitter: *const Emitter, bytes: []const u8) QuotePreference {
    assert(bytes.len > 0);

    const held = emitter.formatted;
    const rest = bytes[prefix_of(bytes)..];

    const tripled_string = std.mem.startsWith(u8, rest, triple_double) or
        std.mem.startsWith(u8, rest, triple_single);

    if (held.active()) assert(held.quote == '"' or held.quote == '\'');

    if (held.close == none) return emitter.quote;
    if (format_depth(emitter) > 1) return .preserve;

    const kept = closes_tripled(emitter) and !tripled_string;
    if (kept) return emitter.quote;
    return preferring(other_quote(held.quote));
}

pub fn field_enclosed(emitter: *const Emitter) bool {
    const held = emitter.formatted;

    if (held.close != none) assert(held.active());

    return held.close != none;
}

fn format_depth(emitter: *const Emitter) u32 {
    const held = emitter.formatted;
    const nesting = &emitter.marks.nesting;

    assert(nesting.count <= format_nest_max);

    var depth: u32 = @intFromBool(held.active() and emitter.raw[held.end] == .f_string_end);

    for (nesting.formats[0..nesting.count]) |formatted| {
        depth += @intFromBool(emitter.raw[formatted.end] == .f_string_end);
    }

    assert(depth <= format_nest_max + 1);

    return depth;
}

pub fn refitted(emitter: *Emitter, run: Run) error{Overflow}!Refit {
    assert(run.first <= run.last);
    assert(emitter.raw[run.first] == .f_string_start);

    const quote = imposed(emitter, run.first) orelse {
        return respaced(emitter, run, field_enclosed(emitter));
    };

    return reimposed(emitter, run, quote);
}

fn imposed(emitter: *const Emitter, position: u32) ?u8 {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .f_string_start);

    const held = emitter.formatted;
    if (held.close == none) return null;

    const spelling = emitter.tokens[position].text(emitter.source);
    if (format_depth(emitter) > 1) return spelling[prefix_of(spelling)];

    const kept = closes_tripled(emitter) and !tripled(emitter, position);
    if (kept) return null;
    return other_quote(held.quote);
}

fn reimposed(emitter: *Emitter, run: Run, quote: u8) error{Overflow}!Refit {
    assert(run.first < run.last);
    assert(quote == '"' or quote == '\'');

    const token = emitter.tokens[run.first];
    const spelling = emitter.source[token.offset..token.end()];
    const at = prefix_of(spelling);
    const prefix = prefix_written(spelling[0..at]);
    const triple = tripled(emitter, run.first);
    const bytes = emitter.source[token.offset..emitter.tokens[run.last].end()];
    const offset = emitter.arena.count();

    try emitter.arena.push(prefix.written[0..prefix.count]);
    try emitter.arena.push(quote_spelling(quote, triple));

    if (!try refielded(emitter, run, quote, true)) {
        emitter.arena.truncate(offset);

        return .failed;
    }

    try emitter.arena.push(quote_spelling(quote, triple));

    const fitted = emitter.written(offset, bytes) orelse return .kept;
    return .{ .fitted = fitted };
}

fn closes_tripled(emitter: *const Emitter) bool {
    const held = emitter.formatted;

    assert(held.active());
    assert(held.quote == '"' or held.quote == '\'');

    return held.flags.tripled;
}

fn requoted(emitter: *const Emitter) bool {
    const held = emitter.formatted;

    assert(held.active());
    assert(held.quote == '"' or held.quote == '\'');

    return held.flags.requote;
}

fn opening_quote(emitter: *const Emitter, run: Run) []const u8 {
    assert(run.first < run.last);
    assert(emitter.raw[run.first] == .f_string_start);

    const token = emitter.tokens[run.first];
    const spelling = emitter.source[token.offset..token.end()];
    const at = prefix_of(spelling);
    const rest = spelling[at..];
    const triple = rest.len == triple_double.len;

    if (imposed(emitter, run.first)) |quote| return quote_spelling(quote, triple);

    const wanted = emitter.quote.byte();
    if (wanted == 0) return rest;

    const preferred: u8 = if (triple) '"' else wanted;
    const quote = format_quote(emitter, run.first, preferred, true);
    if (quote == 0) return rest;
    return quote_spelling(quote, triple);
}

pub fn lined(emitter: *const Emitter, run: Run) bool {
    assert(run.first < run.last);
    assert(emitter.raw[run.first] == .f_string_start);

    for (run.first..run.last + 1) |scan| {
        const kind = emitter.raw[scan];
        if (kind == .comment) return true;

        if (kind == .f_string_middle) {
            const bytes = emitter.tokens[scan].text(emitter.source);
            if (std.mem.findScalar(u8, bytes, '\n') != null) return true;
        }
    }

    const layout_multiline = multiline(emitter, run);
    const triple = tripled(emitter, run.first);
    var scan = run.first + 1;

    for (run.first..run.last) |_| {
        if (scan >= run.last) return false;

        if (emitter.raw[scan] != .brace_open) {
            scan += 1;

            continue;
        }

        const close = field_close(emitter, .{ .end = run.last, .start = scan }) orelse return false;
        const brackets: Brackets = .{ .close_at = close, .open_at = scan };
        const stop = field_stop(emitter, brackets);
        const debugged = emitter.raw[stop] == .equal;
        const field_range: Range = .{ .end = stop, .start = scan };
        const multiline_field = triple or has_newline(emitter, field_range);
        const flat = !layout_multiline or !multiline_field;
        const tuple = tuple_of(emitter, field_range, flat);
        const magic = if (tuple) |held| held.magic else false;

        if (magic) return true;

        if (!flat) {
            if (magic_within(emitter, brackets)) return true;
        }

        if (debugged) {
            const offset = emitter.tokens[scan].offset;
            const bytes = emitter.source[offset..emitter.tokens[close].offset];
            if (std.mem.findScalar(u8, bytes, '\n') != null) return true;
        }

        scan = close + 1;
    }

    return false;
}

fn magic_within(emitter: *const Emitter, brackets: Brackets) bool {
    var depth: u32 = 0;
    var levels: [bracket_depth_max]Level = undefined;
    var previous: Kind = .brace_open;

    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.open_at] == .brace_open);

    if (!emitter.magic_trailing_comma) return false;

    for (brackets.open_at + 1..brackets.close_at) |index| {
        const kind = emitter.raw[index];
        const skipped = kind == .comment or is_layout(kind);
        if (skipped) continue;

        const prior = previous;
        previous = kind;

        if (is_open(kind)) {
            if (depth == bracket_depth_max) return false;

            levels[depth] = .{
                .call = ends_operand(prior),
                .commas = 0,
                .kind = kind,
                .parameters = 0,
            };
            depth += 1;

            continue;
        }

        if (is_close(kind)) {
            if (depth == 0) return false;

            depth -= 1;

            const level = levels[depth];
            const tupled = level.kind == .paren_open and !level.call and level.commas == 1;
            const indexed = level.kind == .bracket_open and level.call and level.commas == 1;
            const trailed = prior == .comma and !tupled and !indexed;

            if (trailed) return true;

            continue;
        }

        if (depth == 0) continue;

        const top = &levels[depth - 1];

        if (kind == .lambda_keyword) top.parameters += 1;
        if (kind == .colon) top.parameters -|= 1;

        if (kind == .comma) {
            if (top.parameters == 0) top.commas += 1;
        }
    }

    return false;
}

pub fn broken(emitter: *const Emitter, run: Run) bool {
    assert(run.first < run.last);
    assert(emitter.raw[run.first] == .f_string_start);

    const literal = tripled(emitter, run.first);
    var scan = run.first + 1;

    for (run.first..run.last) |_| {
        if (scan >= run.last) return false;

        const field = emitter.raw[scan] == .brace_open;

        const last = if (field)
            field_close(emitter, .{ .end = run.last, .start = scan }) orelse return false
        else
            scan;

        const counted = field or literal;

        if (counted) {
            const bytes = emitter.source[emitter.tokens[scan].offset..emitter.tokens[last].end()];
            if (std.mem.findScalar(u8, bytes, '\n') != null) return true;
        }

        scan = last + 1;
    }

    return false;
}

pub fn multiline(emitter: *const Emitter, run: Run) bool {
    assert(run.first < run.last);
    assert(emitter.raw[run.first] == .f_string_start);

    var scan = run.first + 1;

    for (run.first..run.last) |_| {
        if (scan >= run.last) return false;

        if (emitter.raw[scan] != .brace_open) {
            scan += 1;

            continue;
        }

        const close = field_close(emitter, .{ .end = run.last, .start = scan }) orelse return false;
        const offset = emitter.tokens[scan].offset;
        const bytes = emitter.source[offset..emitter.tokens[close].end()];
        if (std.mem.findScalar(u8, bytes, '\n') != null) return true;

        assert(close > scan);

        scan = close + 1;
    }

    return false;
}

fn tripled(emitter: *const Emitter, position: u32) bool {
    assert(emitter.raw[position] == .f_string_start);

    const token = emitter.tokens[position];
    const spelling = emitter.source[token.offset..token.end()];
    const rest = spelling[prefix_of(spelling)..];

    assert(rest.len > 0);

    return std.mem.eql(u8, rest, triple_double) or std.mem.eql(u8, rest, triple_single);
}

fn field_close(emitter: *const Emitter, range: Range) ?u32 {
    var depth: u32 = 0;

    assert(range.start < range.end);
    assert(emitter.raw[range.start] == .brace_open);

    for (range.start..range.end) |scan| {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;

        if (is_close(kind)) {
            if (depth == 0) return null;

            depth -= 1;

            if (depth == 0) {
                assert(scan < range.end);

                return @intCast(scan);
            }
        }
    }

    return null;
}

fn field_stop(emitter: *const Emitter, brackets: Brackets) u32 {
    var depth: u32 = 0;

    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.close_at] == .brace_close);

    for (brackets.open_at + 1..brackets.close_at) |scan| {
        const kind = emitter.raw[scan];

        if (depth == 0) {
            switch (kind) {
                .bang, .colon, .equal => {
                    assert(scan < emitter.raw.len);

                    return @intCast(scan);
                },
                else => {},
            }
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
    }

    return brackets.close_at;
}

pub fn opens(emitter: *Emitter, run: Run) error{Overflow}!void {
    assert(run.first < emitter.tokens.len);
    assert(run.last < emitter.tokens.len);

    const token = emitter.tokens[run.first];
    const spelling = emitter.source[token.offset..token.end()];
    const at = prefix_of(spelling);
    const prefix = prefix_written(spelling[0..at]);
    const quote = opening_quote(emitter, run);
    const offset = emitter.arena.count();

    assert(emitter.raw[run.last] == .f_string_end);
    assert(quote.len == spelling.len - at);

    const inherited = emitter.formatted.active() and emitter.formatted.flags.floats;

    if (emitter.formatted.active()) {
        try emitter.marks.nesting.push(&emitter.formatted);
    } else {
        emitter.marks.nesting.depth = emitter.depth;
        emitter.marks.nesting.floated_count = 0;
    }

    try emitter.arena.push(prefix.written[0..prefix.count]);
    try emitter.arena.push(quote);

    const written: Span = .{ .offset = offset, .length = emitter.arena.count() - offset };

    try emitter.document.push(.{ .text = .{ .source = .arena, .span = written } });

    emitter.formatted = .idle;
    emitter.formatted.end = run.last;
    emitter.formatted.quote = quote[0];
    emitter.formatted.flags = .{
        .floats = inherited,
        .raw = std.mem.findAny(u8, spelling[0..at], "Rr") != null,
        .requote = emitter.source[emitter.tokens[run.last].offset] != quote[0],
        .tripled = emitter.tokens[run.last].length == triple_double.len,
    };
    emitter.at_previous = run.first;
    emitter.previous = .f_string_start;
    emitter.suppress_space = false;

    assert(emitter.formatted.active());
}

pub fn piece(emitter: *Emitter, position: u32, kind: Kind) error{Overflow}!bool {
    assert(kind.is_token());

    const held = emitter.formatted;

    assert(held.active());
    assert(position <= held.end);

    if (position == held.end) {
        if (held.flags.specification) {
            emitter.formatted = emitter.marks.nesting.pop();

            assert(emitter.formatted.close == position);

            try headed(emitter, position, kind);
            try field_closes(emitter, position, true);

            return true;
        }

        try headed(emitter, position, kind);
        try spelled(emitter, position);

        emitter.at_previous = position;
        emitter.formatted = emitter.marks.nesting.pop();
        emitter.previous = .f_string_end;
        emitter.suppress_space = false;

        if (emitter.formatted.active()) {
            if (lands_after(emitter, position)) {
                try floated_pushes(emitter);
                try emitter.document.push(.broken);
            }
        } else {
            try flush_floated(emitter);
        }

        if (suffix.held(emitter, position)) |comment_at| {
            try suffix.hold(emitter, .{ .comment = comment_at, .target = position });
        }

        return true;
    }

    if (held.close != none) return field_piece(emitter, position, kind);

    try headed(emitter, position, kind);

    if (kind == .brace_open) {
        try field_opens(emitter, position);
    } else {
        assert(kind == .f_string_middle);

        try spelled(emitter, position);

        emitter.previous = .f_string_middle;
    }

    return true;
}

fn field_piece(emitter: *Emitter, position: u32, kind: Kind) error{Overflow}!bool {
    const held = emitter.formatted;

    assert(held.close != none);
    assert(position < held.end);

    if (position == held.close) {
        if (held.tupled != .none) try tuple_closes(emitter);

        try headed(emitter, position, kind);
        try field_closes(emitter, position, true);

        return true;
    }

    if (kind == .comment) {
        if (held.flags.floats) {
            if (float_comment(emitter, position)) return true;
        }

        if (held.tupled != .none) {
            if (ends_tuple(emitter, position)) try tuple_closes(emitter);
        }

        if (converts_early(emitter, position)) try converts(emitter);

        return false;
    }

    if (kind == .comma) {
        if (held.flags.floats) {
            if (try float_trailing_comma(emitter, position)) return true;
        }
    }

    if (position != held.stop) return false;
    if (held.tupled != .none) try tuple_closes(emitter);
    if (kind == .bang) return conversion(emitter, position);

    try headed(emitter, position, kind);

    if (std.mem.findScalar(Kind, emitter.raw[position..held.close], .brace_open) != null) {
        try specification_opens(emitter, position);

        return true;
    }

    if (try specified(emitter, .{ .end = held.close, .start = position })) {
        try field_closes(emitter, held.close, false);

        emitter.until = held.close + 1;
    } else {
        emitter.until = held.close;
    }

    return true;
}

pub fn field_ends(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);

    const held = emitter.formatted;
    if (held.close == none) return false;
    return position == held.close or position == held.stop;
}

fn ends_tuple(emitter: *const Emitter, position: u32) bool {
    const held = emitter.formatted;

    assert(emitter.raw[position] == .comment);
    assert(held.tupled != .none);

    if (position > held.stop) return false;

    for (emitter.raw[position + 1 .. held.stop]) |kind| {
        const skipped = kind == .comment or is_layout(kind);
        if (!skipped) return false;
    }

    return true;
}

fn tuple_of(emitter: *const Emitter, range: Range, flat: bool) ?Tuple {
    assert(range.start < range.end);
    assert(emitter.raw[range.start] == .brace_open);

    var commas: u32 = 0;
    var depth: u32 = 0;
    var first: ?u32 = null;
    var last: u32 = range.start;

    for (range.start + 1..range.end) |index| {
        const kind = emitter.raw[index];
        const skipped = kind == .comment or is_layout(kind);
        if (skipped) continue;

        if (first == null) first = @intCast(index);

        last = @intCast(index);

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;
        if (kind == .comma) commas += 1;
    }

    const head = first orelse return null;
    if (commas == 0) return null;
    if (emitter.raw[head] == .yield_keyword) return null;

    const trailed = emitter.raw[last] == .comma;
    const single = commas == 1 and trailed;
    const kept = !emitter.formatted.flags.floats and !flat;

    return .{
        .first = head,
        .magic = trailed and !single and kept and emitter.magic_trailing_comma,
        .single = single,
        .trailed = trailed and !single,
    };
}

fn tuple_opens(emitter: *Emitter, position: u32, tuple: Tuple) error{Overflow}!void {
    assert(position < tuple.first);

    const from = @max(emitter.until, position + 1);

    assert(from <= tuple.first);

    for (from..tuple.first) |index| {
        if (emitter.raw[index] != .comment) continue;

        try emitter.texted(@intCast(index), false);
        try emitter.document.push(.hard_line);
    }

    emitter.until = tuple.first;
    emitter.formatted.tupled = if (tuple.single) .single else .grouped;

    const open = emitter.document.literal_span(emitter.parentheses.head);
    const literal: Element = .{ .text = .{ .source = .literal, .span = open } };

    try emitter.document.push(.group_open);
    try emitter.document.push(if (tuple.single) literal else .{ .if_broken = open });
    try emitter.document.push(.indent_broken);
    try emitter.document.push(if (tuple.magic) .hard_line else .soft_line);
    try emitter.starts_element(tuple.first - 1, .brace_open, emitter.frame().priority);
}

fn tuple_closes(emitter: *Emitter) error{Overflow}!void {
    const held = emitter.formatted;

    assert(held.tupled != .none);
    assert(emitter.depth > 0);

    try emitter.ends_element(0);

    const owed = held.tupled == .grouped and !emitter.frame().trailed;

    if (owed) {
        const comma = emitter.document.literal_span(emitter.literals.comma);

        try emitter.document.push(.{ .if_broken = comma });
    }

    const close = emitter.document.literal_span(emitter.parentheses.close);
    const literal: Element = .{ .text = .{ .source = .literal, .span = close } };

    try emitter.document.push(.dedent_broken);
    try emitter.document.push(.soft_line);
    try emitter.document.push(if (held.tupled == .single) literal else .{ .if_broken = close });
    try emitter.document.push(.group_close);

    emitter.frames[emitter.depth - 1].trailed = true;
    emitter.formatted.tupled = .none;
}

fn converts_early(emitter: *const Emitter, position: u32) bool {
    const held = emitter.formatted;

    assert(emitter.raw[position] == .comment);
    assert(held.close != none);

    if (held.flags.converted) return false;
    if (held.stop >= held.close) return false;
    if (emitter.raw[held.stop] != .bang) return false;
    if (position > held.stop) return false;

    for (emitter.raw[position + 1 .. held.stop]) |kind| {
        const skipped = kind == .comment or is_layout(kind);
        if (!skipped) return false;
    }

    return true;
}

fn converts(emitter: *Emitter) error{Overflow}!void {
    const held = emitter.formatted;
    const name = held.stop + 1;

    assert(emitter.raw[held.stop] == .bang);
    assert(name < held.close);

    try emitter.document.push(element_of(emitter, emitter.tokens[held.stop].span()));
    try emitter.document.push(element_of(emitter, emitter.tokens[name].span()));

    emitter.formatted.flags.converted = true;
}

fn conversion(emitter: *Emitter, position: u32) error{Overflow}!bool {
    assert(position == emitter.formatted.stop);
    assert(emitter.raw[position] == .bang);

    const held = emitter.formatted;
    const name = position + 1;

    assert(name < held.close);

    if (!held.flags.converted) {
        try headed(emitter, position, .bang);
        try converts(emitter);
    }

    emitter.at_previous = name;
    emitter.previous = emitter.raw[name];
    emitter.until = name + 1;
    emitter.formatted.flags.converted = false;
    emitter.formatted.stop = specification_of(emitter, .{ .end = held.close, .start = position });

    return true;
}

fn specification_of(emitter: *const Emitter, range: Range) u32 {
    assert(range.start <= range.end);
    assert(emitter.raw[range.end] == .brace_close);

    if (emitter.raw[range.start] != .bang) return range.start;

    for (range.start + 2..range.end) |index| {
        const kind = emitter.raw[index];
        const skipped = kind == .comment or is_layout(kind);
        if (skipped) continue;
        if (kind != .colon) return range.end;

        assert(index < range.end);

        return @intCast(index);
    }

    return range.end;
}

fn headed(emitter: *Emitter, position: u32, kind: Kind) error{Overflow}!void {
    const own_line = emitter.pending_break or emitter.previous == null;

    assert(emitter.raw[position] == kind);
    assert(emitter.formatted.active());

    try emitter.heading(position, kind, own_line);

    emitter.starting = own_line;
}

fn spelled(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.tokens.len);

    const span = emitter.tokens[position].span();

    assert(span.end() <= emitter.source.len);
    assert(emitter.formatted.active());

    emitter.at_previous = position;

    if (span.length == 0) return;

    const held = emitter.formatted;
    const triple = closes_tripled(emitter);
    const verbatim = held.flags.raw or triple;
    const closing = !held.flags.specification and position == held.end;
    const plain = !requoted(emitter) or (!closing and verbatim);
    if (plain) return emitter.document.push(element_of(emitter, span));

    const offset = emitter.arena.count();

    if (closing) {
        try emitter.arena.push(quote_spelling(held.quote, triple));
    } else {
        try quoted_body(emitter.arena, span.text(emitter.source), held.quote, true);
    }

    const written: Span = .{ .offset = offset, .length = emitter.arena.count() - offset };
    const breaks = std.mem.findScalar(u8, written.text(emitter.arena.const_slice()), '\n') != null;

    if (breaks) return emitter.document.push(.{ .verbatim_arena = written });
    return emitter.document.push(.{ .text = .{ .source = .arena, .span = written } });
}

fn specified(emitter: *Emitter, range: Range) error{Overflow}!bool {
    assert(range.start < range.end);
    assert(emitter.raw[range.start] == .colon);

    const held = emitter.formatted;
    const quote: u8 = if (requoted(emitter)) held.quote else 0;
    const offset = emitter.arena.count();

    if (try respecified(emitter, range, quote, held.flags.raw)) {
        const ended = emitter.arena.const_slice()[emitter.arena.count() - 1] == '\n';

        if (ended) try emitter.arena.push("}");

        const written: Span = .{ .offset = offset, .length = emitter.arena.count() - offset };
        const bytes = written.text(emitter.arena.const_slice());
        const breaks = std.mem.findScalar(u8, bytes, '\n') != null;
        const element: Element = if (breaks)
            .{ .verbatim_arena = written }
        else
            .{ .text = .{ .source = .arena, .span = written } };

        try emitter.document.push(element);

        emitter.at_previous = range.start;
        emitter.previous = .f_string_middle;

        return ended;
    }

    emitter.arena.truncate(offset);

    return specified_verbatim(emitter, range);
}

fn specified_verbatim(emitter: *Emitter, range: Range) error{Overflow}!bool {
    assert(range.start < range.end);

    const offset = emitter.tokens[range.start].offset;
    const spelled_end = emitter.tokens[range.end - 1].end();
    const ended = emitter.source[spelled_end - 1] == '\n';
    const end = if (ended) emitter.tokens[range.end].end() else spelled_end;
    const span: Span = .{ .offset = offset, .length = end - offset };

    assert(span.length > 0);

    try emitter.document.push(element_of(emitter, span));

    emitter.at_previous = range.start;
    emitter.previous = .f_string_middle;

    return ended;
}

fn field_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.tokens.len);

    const end = emitter.formatted.end;
    const close = field_close(emitter, .{ .end = end, .start = position }) orelse {
        return error.Overflow;
    };
    const brackets: Brackets = .{ .close_at = close, .open_at = position };
    const stop = field_stop(emitter, brackets);

    assert(position < close);
    assert(stop <= close);

    if (emitter.raw[stop] == .equal) return field_verbatim(emitter, brackets);

    if (emitter.depth == bracket_depth_max) return error.Overflow;

    const field_range: Range = .{ .end = stop, .start = position };

    const riding = if (emitter.formatted.flags.floats)
        leading_comment(emitter, field_range)
    else
        emitter.rider(position);

    const flat = field_flat(emitter, field_range);
    const tuple = tuple_of(emitter, field_range, flat);
    var frame: Frame = .new();

    frame.kind = .paren_open;
    frame.priority = emitter.priority_between(.{ .end = stop, .start = position + 1 });

    if (tuple) |held| {
        frame.magic = held.magic;
        frame.magic_source = held.trailed;
        frame.sole = true;
    }

    emitter.frames[emitter.depth] = frame;
    emitter.depth += 1;
    emitter.formatted.close = close;
    emitter.formatted.flat = flat;
    emitter.formatted.open = position;

    const leading = emitter.raw[position + 1] == .brace_open;

    emitter.formatted.flags.spaced = leading and stop == close;
    emitter.formatted.flags.specced = specced(emitter, .{ .end = close, .start = stop });
    emitter.formatted.stop = stop;

    const receives = receiving(emitter, brackets);

    try emitter.document.push(.group_open);
    try emitter.text(position, false);

    if (emitter.marks.nesting.floated_count > 0) try floated_lands(emitter, receives);
    if (riding) |comment_at| try emitter.rides(comment_at);

    const breaks = riding != null or receives;
    const spacing: Element = if (breaks) .hard_line else if (leading) .line else .soft_line;

    try emitter.document.push(.indent);
    try emitter.document.push(spacing);

    if (tuple) |held| return tuple_opens(emitter, position, held);

    try emitter.document.push(.group_open);
    try emitter.starts_element(position, .brace_open, frame.priority);
}

fn floated_lands(emitter: *Emitter, receives: bool) error{Overflow}!void {
    assert(emitter.formatted.active());
    assert(emitter.marks.nesting.floated_count > 0);

    if (receives) return floated_pushes(emitter);
    if (!slice_bounded(emitter, true)) return;

    try floated_pushes(emitter);
    try emitter.document.push(.broken);

    emitter.suffixes.held = false;
}

fn field_verbatim(emitter: *Emitter, brackets: Brackets) error{Overflow}!void {
    assert(brackets.open_at < brackets.close_at);

    const offset = emitter.tokens[brackets.open_at].offset;
    const span: Span = .{
        .offset = offset,
        .length = emitter.tokens[brackets.close_at].end() - offset,
    };

    assert(emitter.raw[brackets.close_at] == .brace_close);

    try emitter.document.push(element_of(emitter, span));

    emitter.at_previous = brackets.close_at;
    emitter.previous = .brace_close;
    emitter.until = brackets.close_at + 1;
}

fn field_closes(emitter: *Emitter, position: u32, braced: bool) error{Overflow}!void {
    const held = emitter.formatted;

    assert(position == held.close);
    assert(emitter.depth > 0);

    try emitter.ends_element(0);

    const frame = emitter.frame();
    const started = emitter.starting;
    const closes = !frame.sole and !frame.hollow and !frame.commented;
    const owed = suffix.owed(emitter, position) or slice_bounded(emitter, false);

    emitter.depth -= 1;

    if (closes) try emitter.document.push(.group_close);
    if (owed) try emitter.document.push(.broken);

    try emitter.document.push(.dedent);

    if (!started) {
        if (!held.flags.specced) {
            const spacing: Element = if (held.flags.spaced) .line else .soft_line;

            try emitter.document.push(spacing);
        }
    }

    if (braced) {
        try emitter.text(position, false);
    } else {
        emitter.at_previous = position;
        emitter.previous = .brace_close;
    }

    try emitter.document.push(.group_close);

    emitter.formatted.close = none;
    emitter.formatted.flat = false;
    emitter.formatted.open = none;
    emitter.formatted.flags.converted = false;
    emitter.formatted.tupled = .none;
    emitter.formatted.flags.spaced = false;
    emitter.formatted.flags.specced = false;
    emitter.formatted.stop = none;
}

fn slice_bounded(emitter: *const Emitter, opening: bool) bool {
    const nesting = &emitter.marks.nesting;
    var held = emitter.formatted;
    var index = nesting.count;
    var from = held.close;

    assert(held.close != none);
    assert(index <= format_nest_max);

    for (0..nesting.count) |_| {
        if (!flat_through(emitter, .{ .end = held.end, .start = from })) return false;

        index -= 1;

        const outer = nesting.formats[index];

        if (held.flags.specification) {
            assert(held.end == outer.close);
        } else {
            if (!outer.flags.specced) return false;
            if (!flat_through(emitter, .{ .end = outer.close, .start = held.end })) return false;
        }

        held = outer;
        from = outer.close;
    }

    assert(!held.flags.specification);

    if (!flat_through(emitter, .{ .end = held.end, .start = from })) return false;

    const target: slice.At = .{ .depth = nesting.depth, .position = held.end };
    if (opening) return slice.receives(emitter, target);
    if (slice.reaches(emitter, target)) return true;
    if (nesting.floated_count == 0) return false;
    return slice.suffixed(emitter, target);
}

fn flat_through(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end < emitter.raw.len);

    var scan = range.start + 1;

    for (range.start..range.end) |_| {
        if (scan >= range.end) return true;

        const kind = emitter.raw[scan];

        if (kind == .comment) return false;

        if (kind == .f_string_middle) {
            const bytes = emitter.tokens[scan].text(emitter.source);
            if (std.mem.findScalar(u8, bytes, '\n') != null) return false;
        }

        if (kind == .f_string_start) {
            const end = emitter.fstring_end(scan) orelse return false;
            if (multiline(emitter, .{ .first = scan, .last = end })) return false;

            scan = end + 1;

            continue;
        }

        if (is_open(kind)) {
            const close = opened_close(emitter, .{ .end = range.end, .start = scan }) orelse {
                return false;
            };

            scan = close + 1;

            continue;
        }

        scan += 1;
    }

    return true;
}

fn opened_close(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(is_open(emitter.raw[range.start]));

    const next = power.significant_after(emitter, range.start) orelse return null;
    if (is_close(emitter.raw[next])) return next;
    if (emitter.raw[range.start] != .brace_open) return null;

    const close = field_close(emitter, range) orelse return null;
    const stop = field_stop(emitter, .{ .close_at = close, .open_at = range.start });
    if (emitter.raw[stop] != .equal) return null;
    return close;
}

fn specification_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    const held = emitter.formatted;

    assert(position == held.stop);
    assert(emitter.raw[position] == .colon);
    assert(held.open < position);

    try emitter.text(position, false);

    const outer_multiline = held.flags.tripled or
        has_newline(emitter, .{ .end = position, .start = held.open });
    const floats = held.flags.floats or !outer_multiline;
    const specification_floats = floats and
        float_fits(emitter, .{ .end = held.close, .start = position });

    try emitter.marks.nesting.push(&held);

    emitter.formatted = .idle;
    emitter.formatted.end = held.close;
    emitter.formatted.quote = held.quote;
    emitter.formatted.flags = .{
        .floats = specification_floats,
        .raw = held.flags.raw,
        .requote = held.flags.requote,
        .specification = true,
        .tripled = held.flags.tripled,
    };
}

fn field_flat(emitter: *const Emitter, range: Range) bool {
    const held = emitter.formatted;
    const nesting = &emitter.marks.nesting;

    assert(range.start < range.end);
    assert(held.active());

    const inherited = held.flags.specification and nesting.count > 0 and
        nesting.formats[nesting.count - 1].flat;

    if (inherited) return true;
    if (held.flags.tripled) return false;
    return !has_newline(emitter, range);
}

fn has_newline(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end < emitter.tokens.len);

    const start = emitter.tokens[range.start].offset;
    const stop = emitter.tokens[range.end].offset;

    return std.mem.findScalar(u8, emitter.source[start..stop], '\n') != null;
}

fn float_fits(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end < emitter.tokens.len);

    var comments: u32 = 0;

    for (emitter.raw[range.start..range.end]) |kind| {
        if (kind == .comment) comments += 1;
    }

    const limit: u32 = if (emitter.suffixes.held) 4 else floated_max;
    return emitter.marks.nesting.floated_count + comments <= limit;
}

fn float_comment(emitter: *Emitter, position: u32) bool {
    const held = emitter.formatted;

    assert(emitter.raw[position] == .comment);
    assert(held.flags.floats);

    const own_line = emitter.heads_line(position);

    if (own_line) {
        if (has_code_before(emitter, .{ .end = held.close, .start = position })) return false;
    }

    const count = emitter.marks.nesting.floated_count;
    if (count == floated_max) return false;

    emitter.marks.nesting.floated[count] = .{ .own_line = own_line, .token = position };
    emitter.marks.nesting.floated_count = count + 1;

    return true;
}

fn float_trailing_comma(emitter: *Emitter, position: u32) error{Overflow}!bool {
    const held = emitter.formatted;

    assert(emitter.raw[position] == .comma);
    assert(held.flags.floats);

    if (held.tupled == .none) return false;
    if (position >= held.stop) return false;
    if (has_code_before(emitter, .{ .end = held.stop, .start = position })) return false;

    if (held.tupled == .single) {
        try emitter.text(position, false);
    } else {
        const comma = emitter.document.literal_span(emitter.literals.comma);

        try emitter.document.push(.{ .if_broken = comma });

        emitter.at_previous = position;
        emitter.previous = .comma;
    }

    emitter.frames[emitter.depth - 1].trailed = true;

    return true;
}

fn leading_comment(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(emitter.raw[range.start] == .brace_open);

    for (range.start + 1..range.end) |index| {
        const kind = emitter.raw[index];
        if (is_layout(kind)) continue;
        if (kind != .comment) return null;

        const at: u32 = @intCast(index);
        if (!emitter.heads_line(at)) return null;
        if (!has_code_before(emitter, .{ .end = range.end, .start = at })) return null;

        assert(at > range.start);
        assert(emitter.raw[at] == .comment);

        return at;
    }

    return null;
}

fn has_code_before(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    for (emitter.raw[range.start + 1 .. range.end]) |kind| {
        if (kind == .comment) continue;
        if (is_layout(kind)) continue;
        return true;
    }

    return false;
}

fn flush_floated(emitter: *Emitter) error{Overflow}!void {
    assert(!emitter.formatted.active());
    assert(emitter.marks.nesting.floated_count <= floated_max);

    if (emitter.marks.nesting.floated_count == 0) return;

    try floated_pushes(emitter);

    const enclosed = emitter.depth > 0 or emitter.wrap != null;

    if (enclosed) try emitter.document.push(.broken);

    emitter.marks.nesting.held_from = emitter.document.count();
}

fn floated_pushes(emitter: *Emitter) error{Overflow}!void {
    const count = emitter.marks.nesting.floated_count;

    assert(count > 0);
    assert(count <= floated_max);

    emitter.marks.nesting.floated_count = 0;

    for (emitter.marks.nesting.floated[0..count]) |item| {
        if (item.own_line) {
            try push_floated_own_line(emitter, item.token);
        } else {
            try suffix.push(emitter, item.token);
        }
    }

    assert(emitter.marks.nesting.floated_count == 0);
}

fn receiving(emitter: *Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.open_at] == .brace_open);

    if (emitter.formatted.flags.floats) return false;
    if (std.mem.findScalar(Kind, emitter.raw[brackets.open_at..brackets.close_at], .comment) ==
        null) return false;

    const from = emitter.marks.nesting.held_from;
    const held = from != none and !newline_since(emitter.document, from);

    emitter.marks.nesting.held_from = none;

    return held or emitter.marks.nesting.floated_count > 0;
}

fn newline_since(document: *const Document, from: u32) bool {
    const elements = document.elements_slice();

    assert(from <= elements.len);
    assert(elements.len <= std.math.maxInt(u32));

    var breakable: [group_depth_max]bool = undefined;
    var forced: [group_depth_max]bool = undefined;
    var depth: u32 = 0;

    for (elements[from..]) |element| {
        switch (element) {
            .blank_line, .choice, .filled, .hard_line => return true,
            .line, .soft_line => {
                if (depth == 0) return true;

                breakable[depth - 1] = true;
            },
            .broken => {
                if (depth > 0) forced[depth - 1] = true;
            },
            .group_open => {
                if (depth == group_depth_max) return true;

                breakable[depth] = false;
                forced[depth] = false;
                depth += 1;
            },
            .group_close => {
                if (depth == 0) continue;

                depth -= 1;

                const settled = forced[depth] and breakable[depth];
                if (settled) return true;
                if (depth > 0) forced[depth - 1] = forced[depth - 1] or forced[depth];
            },
            else => {},
        }
    }

    return std.mem.findScalar(bool, breakable[0..depth], true) != null;
}

fn lands_after(emitter: *const Emitter, end: u32) bool {
    const held = emitter.formatted;

    assert(emitter.raw[end] == .f_string_end);
    assert(held.close != none);

    if (held.flags.floats) return false;
    if (emitter.marks.nesting.floated_count == 0) return false;
    if (!held.flags.specced) return true;

    const count: u32 = @intCast(emitter.tokens.len);
    const last = power.trailed_end(emitter, end) orelse end;
    const after = emitter.next_token(.{ .end = count, .start = last }) orelse return true;
    if (emitter.raw[after] == .comment) return true;
    return after != held.stop;
}

fn push_floated_own_line(emitter: *Emitter, comment: u32) error{Overflow}!void {
    assert(comment < emitter.tokens.len);
    assert(emitter.raw[comment] == .comment);

    const noted = Comment.at(emitter, comment);
    const offset = emitter.arena.count();
    const source: Source = if (noted.pragma) .suffix_pragma else .suffix;

    try emitter.arena.push_byte('\n');

    if (noted.headed) try emitter.arena.push(comment_head);

    try emitter.arena.push(noted.kept);

    const span: Span = .{ .offset = offset, .length = emitter.arena.count() - offset };

    emitter.suffixes.held = true;

    try emitter.document.push(.{ .text = .{ .source = source, .span = span } });
}

fn specced(emitter: *const Emitter, range: Range) bool {
    var depth: u32 = 0;

    assert(range.start <= range.end);
    assert(emitter.raw[range.end] == .brace_close);

    for (range.start..range.end) |scan| {
        const kind = emitter.raw[scan];

        if (depth == 0) {
            if (kind == .colon) return true;
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
    }

    return false;
}

fn element_of(emitter: *const Emitter, span: Span) Element {
    assert(span.end() <= emitter.source.len);

    const bytes = span.text(emitter.source);

    assert(span.length > 0);

    if (std.mem.findScalar(u8, bytes, '\n') != null) {
        if (bytes[bytes.len - 1] == '\n') return .{ .chunk = span };
        return .{ .verbatim = span };
    }

    return .{ .text = .{ .source = .document, .span = span } };
}

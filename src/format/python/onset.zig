const std = @import("std");
const assert = std.debug.assert;
const Brackets = @import("../python.zig").Brackets;
const Comment = @import("comment.zig").Comment;
const Emitter = @import("../python.zig").Emitter;
const Head = @import("../python.zig").Head;
const Kind = @import("../python.zig").Kind;
const Lambda = @import("lambda.zig").Lambda;
const Measure = @import("../python.zig").Measure;
const Origin = @import("lambda.zig").Origin;
const Range = @import("../python.zig").Range;
const Run = @import("../python.zig").Run;
const Splits = @import("../python.zig").Splits;
const WidthScope = @import("../python.zig").WidthScope;
const assignment = @import("assignment.zig");
const blank_between = @import("blank.zig").between;
const concat = @import("concat.zig");
const elided = @import("elided.zig");
const encloses = @import("head.zig").encloses;
const expansion = @import("expansion.zig");
const forces_break = @import("head.zig").forces_break;
const item = @import("item.zig");
const message_opening = @import("elided.zig").message_opening;
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const columns = @import("width.zig").columns;
const ends_line = @import("../python.zig").ends_line;
const ends_operand = @import("../python.zig").ends_operand;
const is_augmented = @import("../python.zig").is_augmented;
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const is_string_start = @import("../python.zig").is_string_start;
const is_unary = @import("../python.zig").is_unary;
const kind_parted = @import("../python.zig").kind_parted;
const wrap_end_stops = @import("../python.zig").wrap_end_stops;
const opens_suite = @import("../python.zig").opens_suite;
const operator_split = @import("statement.zig").operator_split;
const parenthesizable = @import("annotation.zig").parenthesizable;
const power = @import("power.zig");
const priority_comma = @import("../python.zig").priority_comma;
const priority_dot = @import("../python.zig").priority_dot;
const priority_logic = @import("../python.zig").priority_logic;
const run_commented = @import("head.zig").commented;
const slice = @import("slice.zig");
const spanned = @import("spanned.zig");
const spread_column = @import("head.zig").spread_column;
const stub_file = @import("stub.zig");
const suffix = @import("suffix.zig");
const token_columns = @import("width.zig").token_columns;
pub const Scoped = @import("../python.zig").Scoped;
pub const Annotation = struct { first: u32, last: u32, rest: u32 };
pub const AtomParens = struct { close_at: u32, end_close: u32, pairs: u32 };
pub const AwaitWrap = struct { bound: u32, end: u32, position: u32 };
pub const IterableSplit = struct { close_at: u32, in_at: u32 };
pub const Layout = enum { best_fit, expands, never, optional };
pub const ReturnReset = struct { open_at: u32, scan: u32 };
const AwaitedTarget = struct { close_at: u32, for_at: u32, in_at: u32 };
const Body = struct { first: u32, open_at: u32, pairs: u32, stop: u32 };
const Breaking = enum { listed, single };
const Commented = enum { forced, quiet, riding };
const Iterable = struct { first: u32, last: u32 };
const Split = struct { count: u32, found: u8 };
const TargetBreak = struct { dropped: u32, end: u32, first: u32, last: u32 };
const TargetOverflow = struct { at: u32, dropped: u32, end: u32, first: u32, tail: u32 };

const WidthStep = union(enum) {
    advance: u32,
    done: bool,
};

const colon_columns: u32 = ":".len;
const enclosing_columns: u32 = "()".len;
const fluent_count_min: u32 = 2;
const paren_columns: u32 = "(".len;
const pattern_closing_columns: u32 = ") ".len;
const returns_opening = ") -> ";
const spacer_columns: u32 = " ".len;
const target_closing_columns: u32 = ") in ".len;

pub fn wrap_arithmetic(emitter: *Emitter, range: Range) error{Overflow}!void {
    assert(range.start < range.end);
    assert(emitter.wrap == null);

    if (!arithmetic(emitter, range)) return;

    const contents = emitter.contents_from(range, false) orelse return;
    if (!contents.held) return;

    const holding = !contents.commented or
        expansion.bracketed(emitter, range) or
        emitter.holds_from(.{ .close_at = range.end, .from = range.start });

    if (!holding) return;

    const bound = emitter.bound_from(range);
    if (omits_arithmetic(emitter, .{ .end = bound, .start = range.start })) return;

    return emitter.wrapping(&.{
        .end = range.end,
        .from = range.start,
        .heads = true,
    });
}

fn omits_arithmetic(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    const split = operator_split(emitter, range);
    if (split.count > 1) return false;
    if (slice.suffix_bounded(emitter, range)) return false;

    if (spanned.spans_from(emitter, range)) {
        return spanned.spans_head(emitter, range, split.found);
    }

    if (parenthesized_first(emitter, range)) {
        return emitter.omits_head(.{
            .close_at = range.end,
            .first = range.start,
            .trailing = trailing_columns(emitter, range.end),
        });
    }

    return emitter.omits_tail(.{ .end = range.end, .start = range.start });
}

pub fn arithmetic(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    if (emitter.raw[range.start] == .not_keyword) return false;

    var depth: u32 = 0;
    var found: u8 = 0;
    var top: ?Kind = null;
    var previous: ?Kind = null;
    var splits: Splits = .new();
    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment;
        if (skipped) continue;

        if (depth == 0) {
            if (kind == .lambda_keyword) return false;

            const literal = is_string_start(kind);

            if (!literal) {
                const priority = splits.step(kind, previous);

                if (priority > found) {
                    found = priority;
                    top = kind;
                }
            }
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        previous = kind;
    }

    const held = top orelse return false;

    return switch (held) {
        .bar, .caret, .greater_greater, .less_less, .minus, .plus => true,
        else => false,
    };
}

pub fn wrap_target(emitter: *Emitter, range: Range) error{Overflow}!void {
    assert(range.start < range.end);
    assert(emitter.raw[range.start] == .for_keyword);

    if (emitter.wrap != null) return;
    if (emitter.raw[range.end] != .in_keyword) return;

    const first = emitter.next_token(range) orelse return;
    const last = emitter.prior_token(range) orelse return;
    const enclosed = emitter.raw[first] == .paren_open and emitter.closed_at(first) == last;
    if (enclosed) return;

    const target: TargetBreak = .{ .dropped = 0, .end = range.end, .first = first, .last = last };
    const breaking = target_breaking(emitter, target) orelse return;

    switch (breaking) {
        .listed => return emitter.wrapping(&.{
            .end = range.end,
            .from = range.start + 1,
            .previous = .for_keyword,
            .sole = true,
            .tuple = true,
        }),
        .single => {
            try emitter.wrapping(&.{
                .end = range.end,
                .from = range.start + 1,
                .previous = .for_keyword,
                .tuple = true,
            });
            try emitter.document.push(.broken);
        },
    }
}

pub fn target_kept(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.open_at] == .paren_open);

    const count: u32 = @intCast(emitter.tokens.len);
    const elisions = emitter.elided[0..emitter.elisions];

    var end = emitter.next_token(.{
        .end = count,
        .start = brackets.close_at,
    }) orelse return true;

    for (0..bracket_depth_max) |_| {
        if (std.mem.findScalar(u32, elisions, end) == null) break;

        end = emitter.next_token(.{
            .end = count,
            .start = end,
        }) orelse return true;
    }

    if (emitter.raw[end] != .in_keyword) return true;

    const first = emitter.next_token(.{
        .end = brackets.close_at,
        .start = brackets.open_at,
    }) orelse return true;

    const last = emitter.prior_token(.{
        .end = brackets.close_at,
        .start = brackets.open_at,
    }) orelse return true;

    const target: TargetBreak = .{
        .dropped = enclosing_columns,
        .end = end,
        .first = first,
        .last = last,
    };

    return target_breaking(emitter, target) != null;
}

fn target_forced(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.open_at] == .paren_open);

    if (emitter.magic_trailing_comma) {
        if (emitter.magic_of(brackets.open_at, false)) return true;
    }

    return run_commented(emitter, .{ .first = brackets.open_at + 1, .last = brackets.close_at });
}

fn target_breaking(emitter: *const Emitter, target: TargetBreak) ?Breaking {
    assert(target.first <= target.last);
    assert(target.last < target.end);

    const at = emitter.line_first_at orelse return null;
    const flat = emitter.indent * emitter.indent_width;
    const iterable = iterable_columns(emitter, target.end) orelse return null;
    const tail = flat + iterable + 1;

    const overflow: TargetOverflow = .{
        .at = at,
        .dropped = target.dropped,
        .end = target.end,
        .first = target.first,
        .tail = tail,
    };

    if (!target_overflows(emitter, &overflow)) return null;
    if (emitter.listed_line(.{ .from = target.first, .stop = target.last + 1 })) return .listed;

    const measured = flat + emitter.indent_width + emitter.measured(.{
        .first = target.first,
        .last = target.last,
    });

    const closing = flat + target_closing_columns + iterable;

    if (measured > emitter.line_width) return null;
    if (closing > emitter.line_width) return null;
    return .single;
}

fn target_overflows(emitter: *const Emitter, overflow: *const TargetOverflow) bool {
    assert(overflow.at <= overflow.first);
    assert(overflow.first < overflow.end);
    assert(overflow.dropped < std.math.maxInt(u32));
    assert(overflow.tail > 0);

    const flat = emitter.indent * emitter.indent_width;
    const lead = overflow.dropped / 2;
    var leading = lead;
    var start = overflow.at;
    var scan = overflow.first;

    for (0..bracket_depth_max) |_| {
        const opening = opening_of(emitter, .{ .end = overflow.end, .start = scan }) orelse break;

        if (flat + (emitter.measured(.{
            .first = start,
            .last = opening,
        }) -| leading) > emitter.line_width) return true;

        const close = emitter.closed_at(opening) orelse return false;

        assert(close < overflow.end);

        leading = 0;
        start = close;
        scan = close + 1;
    }

    const trailing = leading + overflow.dropped - lead;

    const width = (emitter.measured(.{
        .first = start,
        .last = overflow.end,
    }) -| trailing) + overflow.tail;

    return width > emitter.line_width;
}

fn iterable_columns(emitter: *const Emitter, in_at: u32) ?u32 {
    assert(in_at < emitter.tokens.len);
    assert(emitter.raw[in_at] == .in_keyword);

    const colon = header_colon(emitter, in_at) orelse return null;
    const iterable = iterable_of(emitter, .{ .end = colon, .start = in_at }) orelse return null;
    const tail = colon_columns + comment_columns(emitter, colon);
    const run: Run = .{ .first = iterable.first, .last = iterable.last };

    return assignment.reaches(emitter, run, tail) orelse paren_columns;
}

pub fn comment_columns(emitter: *const Emitter, colon: u32) u32 {
    assert(colon < emitter.tokens.len);
    assert(emitter.raw[colon] == .colon);

    const comment = colon + 1;
    if (comment == emitter.tokens.len) return 0;
    if (emitter.raw[comment] != .comment) return 0;
    return Comment.at(emitter, comment).columns();
}

pub fn rider_columns(emitter: *const Emitter, opening: u32) u32 {
    assert(opening < emitter.tokens.len);
    assert(is_open(emitter.raw[opening]) or is_unary(emitter.raw[opening]));

    const comment = emitter.rider(opening) orelse return 0;
    return Comment.at(emitter, comment).columns();
}

pub fn iterable_omits(emitter: *const Emitter, open_at: u32) ?bool {
    assert(open_at < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.depth > 0) return null;

    const floor = emitter.line_first_at orelse return null;
    var in_at = open_at;

    for (0..bracket_depth_max) |_| {
        if (emitter.raw[in_at] != .paren_open) break;

        in_at = emitter.prior_token(.{ .end = in_at, .start = floor }) orelse return null;
    }

    if (in_at == open_at) return null;
    if (emitter.raw[in_at] != .in_keyword) return null;

    const for_at = loop_keyword(emitter) orelse return null;
    if (emitter.wrap_end(for_at) != in_at) return null;
    return !iterable_breaks(emitter, in_at);
}

pub fn iterable_column(emitter: *const Emitter, in_at: u32) ?u32 {
    assert(in_at < emitter.tokens.len);
    assert(emitter.raw[in_at] == .in_keyword);

    if (emitter.depth > 0) return null;

    const for_at = loop_keyword(emitter) orelse return null;
    const first = emitter.next_token(.{ .end = in_at, .start = for_at }) orelse return null;
    const last = emitter.prior_token(.{ .end = in_at, .start = for_at }) orelse return null;
    const enclosed = emitter.raw[first] == .paren_open and emitter.closed_at(first) == last;

    const broken = if (enclosed)
        target_kept(emitter, .{ .close_at = last, .open_at = first })
    else
        target_breaking(emitter, .{
            .dropped = 0,
            .end = in_at,
            .first = first,
            .last = last,
        }) != null;

    if (!broken) return null;

    const column = emitter.indent * emitter.indent_width + target_closing_columns;

    assert(column >= target_closing_columns);

    return column;
}

pub fn iterable_splits(emitter: *const Emitter, split: IterableSplit) bool {
    assert(split.in_at < emitter.tokens.len);
    assert(emitter.raw[split.in_at] == .in_keyword);
    assert(split.close_at <= split.in_at);

    const for_at = loop_keyword(emitter) orelse return false;
    if (emitter.wrap_end(for_at) != split.in_at) return false;

    const target: AwaitedTarget = .{
        .close_at = split.close_at,
        .for_at = for_at,
        .in_at = split.in_at,
    };

    if (awaited_target(emitter, target)) return true;

    const colon = header_colon(emitter, split.in_at) orelse return false;
    const iterable = iterable_of(emitter, .{ .end = colon, .start = split.in_at }) orelse {
        return false;
    };

    const run: Run = .{ .first = iterable.first, .last = iterable.last };

    if (concat.joined_end(emitter, run) == iterable.last) {
        const prefix = iterable_prefix(emitter, .{
            .end = split.in_at,
            .start = for_at,
        }) orelse return false;

        return prefix + paren_columns > emitter.line_width;
    }

    return iterable_breaks(emitter, split.in_at);
}

fn awaited_target(emitter: *const Emitter, target: AwaitedTarget) bool {
    assert(target.for_at < target.in_at);
    assert(target.close_at <= target.in_at);

    const first = emitter.next_token(.{
        .end = target.in_at,
        .start = target.for_at,
    }) orelse return false;

    if (emitter.raw[first] != .paren_open) return false;
    if (emitter.closed_at(first) != target.close_at) return false;

    if (emitter.prior_token(.{
        .end = target.in_at,
        .start = target.for_at,
    }) != target.close_at) return false;

    const colon = header_colon(emitter, target.in_at) orelse return false;
    const iterable = iterable_of(emitter, .{ .end = colon, .start = target.in_at }) orelse {
        return false;
    };

    if (!assignment.fitted(emitter, .{ .first = iterable.first, .last = iterable.last })) {
        return false;
    }

    return target_kept(emitter, .{ .close_at = target.close_at, .open_at = first });
}

pub fn iterable_wraps(emitter: *const Emitter, in_at: u32) bool {
    assert(in_at < emitter.tokens.len);
    assert(emitter.raw[in_at] == .in_keyword);

    const colon = header_colon(emitter, in_at) orelse return false;
    const first = emitter.next_token(.{ .end = colon, .start = in_at }) orelse return false;
    const last = emitter.prior_token(.{ .end = colon, .start = in_at }) orelse return false;
    if (encloses(emitter, .{ .first = first, .last = last })) return false;
    return iterable_breaks(emitter, in_at);
}

fn iterable_breaks(emitter: *const Emitter, in_at: u32) bool {
    assert(in_at < emitter.tokens.len);
    assert(emitter.raw[in_at] == .in_keyword);

    const for_at = loop_keyword(emitter) orelse return false;
    if (emitter.wrap_end(for_at) != in_at) return false;

    const colon = header_colon(emitter, in_at) orelse return false;
    const iterable = iterable_of(emitter, .{ .end = colon, .start = in_at }) orelse return false;
    const prefix = iterable_prefix(emitter, .{ .end = in_at, .start = for_at }) orelse return false;
    const tail = colon_columns + comment_columns(emitter, colon);

    return assignment.parenthesizes(emitter, .{
        .column = prefix,
        .noted = tail,
        .run = .{ .first = iterable.first, .last = iterable.last },
    });
}

fn iterable_of(emitter: *const Emitter, range: Range) ?Iterable {
    assert(range.start < range.end);
    assert(emitter.raw[range.end] == .colon);

    var first = emitter.next_token(range) orelse return null;
    var last = emitter.prior_token(range) orelse return null;

    for (0..bracket_depth_max) |_| {
        if (!encloses(emitter, .{ .first = first, .last = last })) break;
        if (emitter.binds(first)) break;

        const inner = emitter.next_token(.{ .end = last, .start = first }) orelse return null;

        last = emitter.prior_token(.{ .end = last, .start = first }) orelse return null;
        first = inner;
    }

    assert(first <= last);

    return .{ .first = first, .last = last };
}

fn loop_keyword(emitter: *const Emitter) ?u32 {
    const at = emitter.line_first_at orelse return null;
    const count: u32 = @intCast(emitter.tokens.len);

    const keyword = if (emitter.raw[at] == .async_keyword) emitter.next_token(.{
        .end = count,
        .start = at,
    }) else at;

    const for_at = keyword orelse return null;
    if (emitter.raw[for_at] != .for_keyword) return null;
    return for_at;
}

fn iterable_prefix(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(emitter.raw[range.end] == .in_keyword);

    const at = emitter.line_first_at orelse return null;
    const flat = emitter.indent * emitter.indent_width;
    const closing = flat + target_closing_columns;
    const first = emitter.next_token(range) orelse return null;
    const last = emitter.prior_token(range) orelse return null;
    const enclosed = emitter.raw[first] == .paren_open and emitter.closed_at(first) == last;

    if (enclosed) {
        const brackets: Brackets = .{ .close_at = last, .open_at = first };
        const kept = target_kept(emitter, brackets) or target_forced(emitter, brackets);

        if (kept) {
            assert(closing < std.math.maxInt(u32));

            return closing;
        }
    } else {
        if (emitter.tupled_line(.{ .from = range.start + 1, .stop = range.end })) {
            assert(closing < std.math.maxInt(u32));

            return closing;
        }

        const target: TargetBreak = .{
            .dropped = 0,
            .end = range.end,
            .first = first,
            .last = last,
        };

        if (target_breaking(emitter, target) != null) {
            assert(closing < std.math.maxInt(u32));

            return closing;
        }
    }

    const iterated = iterable_columns(emitter, range.end) orelse paren_columns;
    const paired = enclosed and !emitter.elides_at(first);
    const dropped = if (paired) enclosing_columns else 0;

    const run: Run = if (enclosed)
        .{ .first = first + 1, .last = last - 1 }
    else
        .{ .first = first, .last = last };

    const spread = spread_column(emitter, &.{
        .dropped = dropped,
        .end = range.end,
        .floor = at,
        .reserved = spacer_columns + iterated,
        .run = run,
    });

    const reached = flat + emitter.measured(.{ .first = at, .last = range.end }) - dropped;
    const returned = (spread orelse reached) + spacer_columns;

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn opening_of(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end < emitter.tokens.len);

    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (kind == .f_string_start) {
            scan = emitter.format_end(scan);

            continue;
        }

        if (!is_open(kind)) continue;

        const inner = emitter.next_token(.{ .end = range.end, .start = scan }) orelse return null;
        if (!is_close(emitter.raw[inner])) return scan;
    }

    return null;
}

fn header_colon(emitter: *const Emitter, in_at: u32) ?u32 {
    assert(in_at < emitter.tokens.len);
    assert(emitter.raw[in_at] == .in_keyword);

    const count: u32 = @intCast(emitter.tokens.len);
    var depth: u32 = 0;
    var scan = in_at + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        const top_comment = depth == 0 and kind == .comment;
        if (top_comment) return null;
        if (kind == .newline) return null;

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        if (depth == 0) {
            if (kind == .colon) {
                assert(scan <= emitter.tokens.len);

                return scan;
            }
        }
    }

    return null;
}

pub fn unwraps_comment(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);

    const comment = emitter.prior_token(.{
        .end = brackets.close_at,
        .start = brackets.open_at,
    }) orelse return false;

    if (emitter.raw[comment] != .comment) return false;

    const first = emitter.next_token(.{
        .end = comment,
        .start = brackets.open_at,
    }) orelse return false;

    const last = emitter.prior_token(.{
        .end = comment,
        .start = brackets.open_at,
    }) orelse return false;

    const gap = emitter.source[emitter.tokens[last].end()..emitter.tokens[comment].offset];
    if (std.mem.findScalar(u8, gap, '\n') != null) return false;

    for (first..comment) |scan| {
        if (emitter.raw[scan] == .comment) return false;
    }

    const at = emitter.line_first_at orelse return false;
    const tail = Comment.at(emitter, comment).columns();

    const head = emitter.indent * emitter.indent_width + emitter.measured(.{
        .first = at,
        .last = brackets.open_at - 1,
    });

    const run: Run = .{ .first = first, .last = last };
    const joined = concat.joined_end(emitter, run) == last;

    const length = if (joined)
        elided.joined_columns(emitter, run)
    else
        emitter.measured(run);

    const body = length + tail;
    const flat = head + 1 + body;
    const fits = flat <= emitter.line_width;
    const kind = emitter.raw[first];
    if (is_open(kind)) return fits and emitter.closed_at(first) == last;

    if (!fits) {
        const nested = (emitter.indent + 1) * emitter.indent_width + body;
        if (nested <= emitter.line_width) return false;
    }

    if (first == last) return atomic(kind);
    if (!is_string_start(kind)) return false;
    return unwraps_strings(emitter, run, comment, joined);
}

fn unwraps_strings(emitter: *const Emitter, run: Run, comment: u32, joined: bool) bool {
    assert(run.first < run.last);
    assert(run.last < comment);
    assert(comment < emitter.tokens.len);

    var scan = run.first;

    for (run.first..comment) |_| {
        if (scan > run.last) break;

        const held = emitter.raw[scan];

        if (!is_layout(held)) {
            if (!is_string_start(held)) return false;

            if (held == .f_string_start) scan = emitter.format_end(scan);
        }

        scan += 1;
    }

    if (scan != run.last + 1) return false;
    if (emitter.part_end(run.first) == run.last) return true;
    if (concat.trailed(emitter, run)) return false;
    return joined;
}

pub fn inlined_atom_parens(emitter: *const Emitter, open_at: u32) ?AtomParens {
    assert(open_at < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.raw[open_at] != .paren_open) return null;

    const close_at = emitter.closed_at(open_at) orelse return null;
    const count: u32 = @intCast(emitter.tokens.len);
    const elisions = emitter.elided[0..emitter.elisions];
    var after = emitter.next_token(.{ .end = count, .start = close_at }) orelse return null;

    for (0..bracket_depth_max) |_| {
        if (std.mem.findScalar(u32, elisions, after) == null) break;

        after = emitter.next_token(.{ .end = count, .start = after }) orelse return null;
    }

    if (emitter.raw[after] != .comment) return null;
    if (emitter.heads_line(after)) return null;

    var inner_open = open_at;
    var inner_close = close_at;
    var pairs: u32 = 1;

    for (0..bracket_depth_max) |_| {
        const first = emitter.next_token(.{
            .end = inner_close,
            .start = inner_open,
        }) orelse return null;

        const last = emitter.prior_token(.{
            .end = inner_close,
            .start = inner_open,
        }) orelse return null;

        const nested_pair = emitter.raw[first] == .paren_open and emitter.closed_at(first) == last;

        if (nested_pair) {
            inner_open = first;
            inner_close = last;
            pairs += 1;

            continue;
        }

        if (!single_line_atom(emitter, .{ .first = first, .last = last })) return null;

        return .{ .close_at = close_at, .end_close = close_at, .pairs = pairs };
    }

    return null;
}

fn single_line_atom(emitter: *const Emitter, pair: struct { first: u32, last: u32 }) bool {
    assert(pair.first <= pair.last);
    assert(pair.last < emitter.tokens.len);

    const kind = emitter.raw[pair.first];
    const fstr = kind == .f_string_start and emitter.format_end(pair.first) == pair.last;
    const plain = pair.first == pair.last and atomic(kind);
    const matched = plain or fstr;
    if (!matched) return false;

    const start = emitter.tokens[pair.first].offset;
    const end = emitter.tokens[pair.last].end();
    const bytes = emitter.source[start..end];
    return std.mem.findScalar(u8, bytes, '\n') == null;
}

fn atomic(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .false_keyword,
        .identifier,
        .none_keyword,
        .number_binary,
        .number_complex,
        .number_float,
        .number_hexadecimal,
        .number_integer,
        .number_octal,
        .string_bytes,
        .string_plain,
        .true_keyword,
        => true,
        else => false,
    };
}

pub fn lambda_enclosed(emitter: *const Emitter, position: u32, kind: Kind) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == kind);

    const count: u32 = @intCast(emitter.tokens.len);
    const open_at = emitter.next_token(.{ .end = count, .start = position }) orelse return false;
    if (emitter.raw[open_at] != .paren_open) return false;

    const close_at = emitter.closed_at(open_at) orelse return false;
    const end = emitter.wrap_end(position);
    if (emitter.prior_token(.{ .end = end, .start = position }) != close_at) return false;

    return lambda_header(emitter, open_at, .paren_open) == emitter.prior_token(.{
        .end = close_at,
        .start = open_at,
    });
}

pub fn lambda_header(emitter: *const Emitter, position: u32, kind: Kind) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == kind);

    switch (kind) {
        .assert_keyword,
        .comma,
        .elif_keyword,
        .if_keyword,
        .in_keyword,
        .paren_open,
        .raise_keyword,
        .while_keyword,
        .with_keyword,
        => {},
        .at => if (emitter.line_first_at != position) return null,
        .from_keyword => {
            const assigned = assignment.yields(emitter, position);
            const yielded_from = delegates(emitter, position) and !assigned;
            const headed = yielded_from or emitter.line_first == .raise_keyword;
            if (!headed) return null;
        },
        .yield_keyword => if (assignment.yields(emitter, position)) return null,
        else => return null,
    }

    if (kind != .paren_open) {
        if (emitter.depth > 0) return null;
    }

    const count: u32 = @intCast(emitter.tokens.len);
    const lambda_at = emitter.next_token(.{ .end = count, .start = position }) orelse return null;
    if (emitter.raw[lambda_at] != .lambda_keyword) return null;

    const colon = lambda_colon(emitter, .{ .end = count, .start = lambda_at }) orelse return null;

    const end = if (kind == .paren_open)
        emitter.closed_at(position) orelse return null
    else
        rider_trimmed(emitter, .{
            .end = emitter.wrap_end_from(.{ .from = colon + 1, .head = kind }),
            .start = colon,
        });

    if (end <= colon + 1) return null;

    const range: Range = .{ .end = end, .start = lambda_at };
    const spans = spanned.lambda_spans(emitter, range);

    if (!spans) {
        if (kind == .paren_open) return null;

        const held = Lambda.at(emitter, range) orelse return null;
        if (held.omits(emitter)) return null;
    }

    return emitter.prior_token(.{ .end = end, .start = lambda_at });
}

pub fn rider_trimmed(emitter: *const Emitter, range: Range) u32 {
    assert(range.start < emitter.tokens.len);
    assert(range.end <= emitter.tokens.len);

    if (range.end <= range.start + 1) return range.end;

    const last = emitter.prior_token(range) orelse return range.end;
    if (emitter.raw[last] != .comment) return range.end;
    if (emitter.heads_line(last)) return range.end;
    return last;
}

pub fn lambda_omits(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(emitter.raw[range.start] == .lambda_keyword);

    const colon = lambda_colon(emitter, range) orelse return false;
    const end = emitter.wrap_end_from(.{ .from = colon + 1, .head = .lambda_keyword });
    const body_end = @min(end, range.end);
    if (body_end <= colon + 1) return false;

    var open_at = colon;
    var stop = body_end;

    for (0..bracket_depth_max) |_| {
        const first = emitter.next_token(.{ .end = stop, .start = open_at }) orelse return false;
        const last = emitter.prior_token(.{ .end = stop, .start = open_at }) orelse return false;
        if (!encloses(emitter, .{ .first = first, .last = last })) break;
        if (emitter.listed_line(.{ .from = first + 1, .stop = last })) break;
        if (emitter.tupled_line(.{ .from = first + 1, .stop = last })) break;

        open_at = first;
        stop = last;
    }

    return emitter.omits_body(.{ .end = stop, .start = open_at });
}

pub fn lambda_colon(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(emitter.raw[range.start] == .lambda_keyword);

    var depth: u32 = 0;
    var colon = range.start + 1;
    var pending: u32 = 1;

    while (colon < range.end) : (colon += 1) {
        const held = emitter.raw[colon];
        if (held == .newline) return null;

        if (depth == 0) {
            if (held == .lambda_keyword) pending += 1;
            if (held == .colon) pending -= 1;
            if (pending == 0) return colon;
        }

        if (is_open(held)) depth += 1;
        if (is_close(held)) depth -|= 1;
    }

    return null;
}

pub fn raise_wraps(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(emitter.raw[range.start] == .raise_keyword);
    assert(emitter.raw[range.end] == .from_keyword);

    const flat = emitter.indent * emitter.indent_width;
    const lambdaed = lambda_header(emitter, range.end, .from_keyword) != null;
    const cause = lambdaed or (value_gates(emitter, range.end) and emitter.wraps_cause(range.end));

    if (!cause) {
        const opening = cause_bracket(emitter, range.end) orelse return true;

        return flat + emitter.measured(.{
            .first = range.start,
            .last = opening,
        }) > emitter.line_width;
    }

    const width = flat + emitter.measured(.{ .first = range.start, .last = range.end }) + " (".len;

    return width > emitter.line_width;
}

fn cause_bracket(emitter: *const Emitter, from_at: u32) ?u32 {
    assert(from_at < emitter.tokens.len);
    assert(emitter.raw[from_at] == .from_keyword);

    const count: u32 = @intCast(emitter.tokens.len);
    var scan = from_at + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (ends_line(kind)) return null;
        if (kind == .comment) return null;

        if (kind == .f_string_start) {
            scan = emitter.format_end(scan);

            continue;
        }

        if (await_breaks(emitter, scan)) {
            assert(scan < count);

            return scan;
        }
    }

    return null;
}

pub fn continues(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const kind = emitter.raw[position];
    const named = kind == .global_keyword or kind == .nonlocal_keyword;
    if (!named) return false;
    if (emitter.line_first_at != position) return false;

    const count: u32 = @intCast(emitter.tokens.len);
    const keyword = emitter.tokens[position];

    var width = emitter.indent * emitter.indent_width +
        token_columns(emitter, keyword);

    for (position + 1..count) |scan| {
        const lexeme = emitter.tokens[scan];

        switch (emitter.raw[scan]) {
            .identifier => width += 1 + token_columns(emitter, lexeme),
            .comma => width += 1,
            .comment => return false,
            else => break,
        }
    }

    return width > emitter.line_width;
}

pub fn wrap_pattern(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .identifier);

    if (emitter.wrap != null) return;
    if (emitter.depth > 0) return;
    if (emitter.line_first_at != position) return;

    const bytes = emitter.tokens[position].text(emitter.source);

    if (std.mem.eql(u8, bytes, "match")) {
        if (!soft_header(emitter, position)) return;
        return wrap_subject(emitter, position);
    }

    if (!std.mem.eql(u8, bytes, "case")) return;

    const end = pattern_end(emitter, position) orelse return;
    if (end == position + 1) return;

    if (emitter.raw[end] == .if_keyword) {
        const reached = guard_reached(emitter, .{ .first = position, .last = end });
        if (reached <= emitter.line_width) return;
    }

    if (emitter.listed_line(.{ .from = position + 1, .stop = end })) {
        if (!emitter.wraps_wide(end)) return;
        if (sequence_rides(emitter, .{ .close_at = end, .open_at = position })) return;

        return emitter.wrapping(&.{
            .end = end,
            .from = position + 1,
            .sole = true,
            .tuple = true,
        });
    }

    const inner: Range = .{ .end = end, .start = position + 1 };
    const contents = emitter.contents_from(inner, false) orelse return;
    if (!contents.held) return;
    if (contents.commented) return;
    if (!emitter.wrap_rides(end)) return;

    if (!pattern_expands(emitter, inner)) {
        const bound = emitter.bound_from(inner);
        if (emitter.omits(.{ .end = bound, .start = position })) return;
    }

    return emitter.wrapping(&.{ .end = end, .from = position + 1 });
}

fn sequence_rides(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);

    const flat = emitter.indent * emitter.indent_width;
    var start = brackets.open_at;

    for (brackets.open_at..brackets.close_at) |_| {
        const opening = emitter.primary_bracket(.{
            .close_at = brackets.close_at,
            .open_at = start,
        }) orelse break;

        const reached = emitter.measured(.{ .first = start, .last = opening });
        if (flat + reached + rider_columns(emitter, opening) > emitter.line_width) return false;

        start = emitter.closed_at(opening) orelse return false;
    }

    if (start == brackets.open_at) return false;

    const rest: Run = .{ .first = start, .last = brackets.close_at };
    const guarded = emitter.raw[rest.last] == .if_keyword;
    const reached = if (guarded) guard_reached(emitter, rest) else flat + emitter.measured(rest);
    return reached <= emitter.line_width;
}

pub fn guard_reached(emitter: *const Emitter, run: Run) u32 {
    assert(run.first < run.last);
    assert(emitter.raw[run.last] == .if_keyword);

    const opening: u32 = " (".len;
    const indent = emitter.indent * emitter.indent_width;
    const width = indent + emitter.measured(run) + opening;

    assert(width > opening);

    return width;
}

pub fn cased(emitter: *const Emitter) bool {
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.line_first != .identifier) return false;

    const at = emitter.line_first_at orelse return false;
    const bytes = emitter.tokens[at].text(emitter.source);

    return std.mem.eql(u8, bytes, "case");
}

pub fn pattern_expands(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    if (pattern_captures(emitter, range)) return true;
    if (!pattern_alternates(emitter, range)) return false;
    return !pattern_omittable(emitter, range);
}

fn pattern_captures(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    var name_at: ?u32 = null;

    for (range.start..range.end) |scan| {
        const kind = emitter.raw[scan];
        if (is_layout(kind)) continue;
        if (kind != .identifier) return false;
        if (name_at != null) return false;

        name_at = @intCast(scan);
    }

    const at = name_at orelse return false;
    return !std.mem.eql(u8, emitter.tokens[at].text(emitter.source), "_");
}

fn pattern_alternates(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    var alternates = false;
    var depth: u32 = 0;

    for (range.start..range.end) |scan| {
        const kind = emitter.raw[scan];

        if (depth == 0) {
            if (kind == .comma) return false;

            alternates = alternates or kind == .as_keyword or kind == .bar;
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
    }

    return alternates;
}

fn pattern_omittable(emitter: *const Emitter, range: Range) bool {
    assert(range.start > 0);
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    var bars: u32 = 0;
    var bracketed = false;
    var depth: u32 = 0;
    var end_first: ?u32 = null;
    var end_last = range.end;
    var start_last = range.start;

    for (range.start..range.end) |index| {
        const scan: u32 = @intCast(index);
        const kind = emitter.raw[scan];

        if (depth == 0) {
            const parted = kind == .bar or kind == .as_keyword;

            if (is_open(kind)) bracketed = true;

            if (parted) {
                if (end_first == null) end_first = scan;
            }

            if (kind == .bar) {
                bars += 1;
                start_last = scan + 1;
            }

            if (kind == .as_keyword) end_last = scan;
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
    }

    if (!bracketed) return false;
    if (bars > 1) return false;

    const leading: Range = .{ .end = range.end, .start = range.start - 1 };
    const leads = emitter.next_token(leading) orelse range.start;

    const first = is_open(emitter.raw[leads]) and pattern_bracketed(emitter, .{
        .end = end_first orelse range.end,
        .start = range.start,
    });

    return first or pattern_bracketed(emitter, .{ .end = end_last, .start = start_last });
}

fn pattern_bracketed(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    var last = range.end;

    while (last > range.start) {
        last -= 1;

        if (!is_layout(emitter.raw[last])) break;
    } else return false;

    if (!is_close(emitter.raw[last])) return false;

    const open_at = emitter.opened_at(last) orelse return false;
    if (open_at + 1 == last) return false;
    if (open_at == range.start) return true;

    const prior = emitter.part_before(open_at) orelse return true;
    if (prior < range.start) return true;
    if (emitter.raw[prior] != .identifier) return true;
    return pattern_positioned(emitter, .{ .close_at = last, .open_at = open_at });
}

fn pattern_positioned(emitter: *const Emitter, brackets: Brackets) bool {
    assert(is_open(emitter.raw[brackets.open_at]));
    assert(is_close(emitter.raw[brackets.close_at]));

    const inside: Range = .{ .end = brackets.close_at, .start = brackets.open_at };
    const first = emitter.next_token(inside) orelse return false;
    if (emitter.raw[first] != .identifier) return true;

    const second = emitter.next_token(.{ .end = brackets.close_at, .start = first });
    return if (second) |at| emitter.raw[at] != .equal else true;
}

fn wrap_subject(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .identifier);

    const end = emitter.wrap_end(position);
    if (end == position + 1) return;

    const tuple = emitter.tupled_line(.{ .from = position + 1, .stop = end });

    if (!tuple) {
        if (!emitter.wraps(position, false)) return;
    }

    const sole = emitter.listed_line(.{ .from = position + 1, .stop = end });

    return emitter.wrapping(&.{
        .end = end,
        .from = position + 1,
        .previous = .return_keyword,
        .sole = sole,
        .tuple = tuple,
    });
}

fn pattern_end(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .identifier);

    const count: u32 = @intCast(emitter.tokens.len);
    var depth: u32 = 0;
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (kind == .newline) return null;

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        if (depth == 0) {
            const ends = kind == .colon or kind == .if_keyword;

            if (ends) {
                assert(scan <= emitter.tokens.len);

                return scan;
            }
        }
    }

    return null;
}

pub fn opens_parameters(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .paren_open);

    const first = emitter.line_first_at orelse return false;
    if (first >= position) return false;

    const asynchronous = emitter.raw[first] == .async_keyword;
    const following = emitter.next_token(.{ .end = position, .start = first }) orelse return false;
    const keyword = if (asynchronous) following else first;
    if (emitter.raw[keyword] != .def_keyword) return false;

    const name = emitter.next_token(.{ .end = position, .start = keyword }) orelse return false;
    if (emitter.raw[name] != .identifier) return false;

    const after = emitter.next_token(.{ .end = position + 1, .start = name }) orelse return false;
    if (after == position) return true;
    if (emitter.raw[after] != .bracket_open) return false;

    const closed = emitter.closed_at(after) orelse return false;
    if (closed >= position) return false;
    return emitter.next_token(.{ .end = position + 1, .start = closed }) == position;
}

pub fn annotates_return(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.depth <= bracket_depth_max);

    const floor = emitter.line_first_at orelse return false;
    var depth: u32 = 0;
    var scan = position;

    while (scan > floor) {
        scan -= 1;

        const kind = emitter.raw[scan];

        if (is_close(kind)) depth += 1;
        if (is_open(kind)) depth -|= 1;

        if (depth == 0) {
            if (kind == .arrow) return true;
        }
    }

    return false;
}

pub fn guards(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.depth <= bracket_depth_max);

    if (emitter.depth > 0) return false;
    if (emitter.raw[position] != .if_keyword) return false;
    return cased(emitter);
}

pub fn guards_scoped(emitter: *const Emitter, scoped: Scoped) bool {
    assert(scoped.start < scoped.end);
    assert(scoped.end <= emitter.tokens.len);

    const held = emitter.prior_token_before(scoped.start) orelse scoped.start;
    return guards(emitter, if (scoped.dropped == scoped.start) held else scoped.start);
}

pub fn hollows(emitter: *const Emitter, scoped: Scoped) bool {
    assert(scoped.start < scoped.end);
    assert(scoped.end <= emitter.tokens.len);

    const parenthesized = emitter.messages(scoped.start) or guards_scoped(emitter, scoped);
    if (!parenthesized) return false;

    const range: Range = .{ .end = scoped.end, .start = scoped.start };
    const first = emitter.next_token(range) orelse return false;
    const last = emitter.prior_token(range) orelse return false;
    const whole = is_open(emitter.raw[first]) and emitter.closed_at(first) == last;
    if (whole) return false;
    return item.hollow(emitter, .{ .end = scoped.end, .start = first });
}

pub fn names_walrus(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.walrus) return false;
    if (emitter.raw[position] != .identifier) return false;

    if (emitter.depth == 0) {
        if (emitter.wrap == null) return false;
    }

    const count: u32 = @intCast(emitter.tokens.len);
    const after = emitter.next_token(.{ .end = count, .start = position }) orelse return false;

    return emitter.raw[after] == .colon_equal;
}

pub fn returns_bare(emitter: *const Emitter, arrow_at: u32) bool {
    assert(arrow_at < emitter.tokens.len);
    assert(emitter.raw[arrow_at] == .arrow);

    const closing = emitter.prior_token_before(arrow_at) orelse return false;
    if (emitter.raw[closing] != .paren_close) return false;

    const opening = emitter.prior_token_before(closing) orelse return false;
    return emitter.raw[opening] == .paren_open;
}

pub fn returns_wrap(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(emitter.raw[range.start] == .arrow);

    const first = emitter.next_token(range) orelse return false;
    const last = emitter.prior_token(range) orelse return false;
    const enclosed = emitter.raw[first] == .paren_open and emitter.closed_at(first) == last;
    if (enclosed) return false;

    const bare = returns_bare(emitter, range.start);
    const column = returns_column(emitter, range.start, bare);
    const span: Annotation = .{ .first = first, .last = last, .rest = last + 1 };

    return switch (returns_layout(emitter, .{ .first = first, .last = last }, bare)) {
        .best_fit => returns_fitted(emitter, span),
        .expands => true,
        .never => false,
        .optional => !returns_expanded(emitter, span, column),
    };
}

pub fn returns_expands(emitter: *const Emitter, open_at: u32) bool {
    assert(open_at < emitter.tokens.len);
    assert(emitter.raw[open_at] == .paren_open);

    const count: u32 = @intCast(emitter.tokens.len);
    const close_at = emitter.closed_at(open_at) orelse return false;
    const arrow_at = emitter.next_token(.{ .end = count, .start = close_at }) orelse return false;
    if (emitter.raw[arrow_at] != .arrow) return false;
    if (emitter.next_token(.{ .end = close_at, .start = open_at }) == null) return false;

    const annotation = returns_annotation(emitter, arrow_at) orelse return false;
    const run: Run = .{ .first = annotation.first, .last = annotation.last };
    const range: Range = .{ .end = run.last + 1, .start = run.first };
    if (slice.floats_bound(emitter, range)) return false;
    if (slice.suffix_bounded(emitter, range)) return false;

    const layout = returns_layout(emitter, run, false);
    const hugged = layout == .best_fit or layout == .optional;
    if (!hugged) return false;
    if (!returns_bracketed(emitter, run, true)) return false;
    if (returns_spanned(emitter, run)) return false;

    const commented = returns_commented(emitter, run);
    if (commented == .forced) return false;

    if (commented == .riding) {
        if (layout != .best_fit) return false;
    }

    const start = returns_start(emitter, arrow_at);
    return returns_expanded(emitter, annotation, start);
}

pub fn resets_return(emitter: *const Emitter, reset: ReturnReset) bool {
    assert(reset.scan < emitter.tokens.len);
    assert(reset.open_at < emitter.tokens.len);

    if (!emitter.marks.wide_return) return false;
    if (emitter.raw[reset.scan] != .paren_close) return false;
    if (reset.scan >= reset.open_at) return false;

    const next = emitter.next_token(.{
        .end = reset.open_at,
        .start = reset.scan,
    }) orelse return false;

    return emitter.raw[next] == .arrow;
}

pub fn lambda_hugged_over(emitter: *const Emitter, scoped: Scoped) bool {
    assert(scoped.start < scoped.end);
    assert(scoped.end <= emitter.tokens.len);
    if (scoped.dropped) |held| assert(held < emitter.tokens.len);

    const arrow = header_arrow(emitter);

    const bare = emitter.depth == 0 and emitter.wrap == null and arrow != null and
        arrow.? < scoped.start;

    if (bare) return false;

    const brackets: Brackets = .{ .close_at = scoped.end, .open_at = scoped.start };
    const opening = emitter.primary_bracket(brackets) orelse return false;
    if (!emitter.hugs_literal(opening, true)) return false;

    const inner = emitter.next_token(.{ .end = scoped.end, .start = opening }) orelse return false;
    const end = emitter.part_end(inner) orelse return false;
    const start = emitter.tokens[inner].offset;
    const stop = emitter.tokens[end].end();
    const literal = emitter.source[start..stop];
    const line = std.mem.findAny(u8, literal, "\n\r") orelse return false;
    const line_end = start + @as(u32, @intCast(line));
    const line_width = columns(emitter, .{ .from = start, .to = line_end });

    return !emitter.omits_width(&.{
        .dropped = scoped.dropped,
        .extra = line_width,
        .open_at = scoped.start,
        .opening = opening,
    });
}

pub fn returns_layout(emitter: *const Emitter, run: Run, bare: bool) Layout {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    const end = run.last + 1;
    const range: Range = .{ .end = end, .start = run.first };
    const hollowed = bare and item.hollow(emitter, range);
    if (hollowed) return .expands;
    const split = returns_split(emitter, range);

    if (split.found > priority_dot) {
        if (split.count > 1) return .expands;
        if (item.hollow(emitter, range)) return .expands;
        if (operand_parenthesized(emitter, run.last)) return .optional;
        if (parenthesized_first(emitter, range)) return .optional;
        if (spanned.spans_head(emitter, range, split.found)) return .never;
        return .expands;
    }

    if (multiline_root(emitter, range) != null) return .optional;

    const fluent = split.found == priority_dot and split.count > 1;
    if (fluent) return .expands;

    const root = returns_root(emitter, range) orelse return .never;
    const kind = emitter.raw[root];

    if (kind == .lambda_keyword) {
        return lambda_layout(emitter, .{ .first = root, .last = run.last });
    }
    if (kind == .await_keyword) return .never;
    if (kind == .yield_keyword) return .never;
    if (is_open(kind)) return .never;
    if (spans_lines(emitter, root)) return .never;

    const subscripted = emitter.raw[run.last] == .bracket_close and run.last > root;

    if (!bare) {
        const annotated = subscripted and !is_unary(emitter.raw[run.first]);

        if (annotated) {
            if (unjoined_concat(emitter, .{ .first = root, .last = run.last })) return .optional;
            return .never;
        }

        if (subscript_rides(emitter, run.last)) return .expands;
        return .best_fit;
    }

    if (!returns_bracketed(emitter, .{ .first = root, .last = run.last }, false)) return .expands;
    if (!inverted(emitter, .{ .end = root, .start = run.first })) return .optional;
    if (subscripted) return .expands;
    if (!returns_called(emitter, run.last)) return .expands;
    return .optional;
}

fn unjoined_concat(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    if (!is_string_start(emitter.raw[run.first])) return false;

    const end = emitter.concat_end(run.first) orelse return false;
    if (end >= run.last) return false;
    return concat.joined_end(emitter, .{ .first = run.first, .last = end }) == null;
}

pub fn returns_expanded(emitter: *const Emitter, span: Annotation, start: u32) bool {
    assert(span.first <= span.last);
    assert(span.last < span.rest);
    assert(start > 0);

    const lambdaed = emitter.raw[span.first] == .lambda_keyword;
    const body = if (lambdaed) lambda_body(emitter, .{
        .first = span.first,
        .last = span.last,
    }) else null;
    const flat = emitter.indent * emitter.indent_width;
    var from = span.first;
    var opened: u32 = 0;
    var width = start;
    var scan = span.first;

    while (scan <= span.last) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (kind == .f_string_start) {
            scan = emitter.format_end(scan);

            continue;
        }

        if (!is_open(kind)) continue;

        const stripped = if (body) |held| scan >= held.open_at and scan < held.first else false;

        if (stripped) {
            opened += 1;

            continue;
        }

        const close_at = emitter.closed_at(scan) orelse return false;

        if (emitter.filled(.{ .ceiling = close_at, .position = scan })) {
            width += emitter.measured(.{
                .first = from,
                .last = scan,
            }) + rider_columns(emitter, scan) - opened;

            if (width > emitter.line_width) return false;

            from = close_at;
            opened = 0;
            width = flat;
        }

        scan = close_at;
    }

    const pairs = if (body) |held| held.pairs else 0;

    width += emitter.measured(.{
        .first = from,
        .last = span.last,
    }) + line_rest(emitter, span.rest) - opened - pairs;

    return width <= emitter.line_width;
}

pub fn returns_column(emitter: *const Emitter, arrow_at: u32, bare: bool) u32 {
    assert(arrow_at < emitter.tokens.len);
    assert(emitter.raw[arrow_at] == .arrow);

    if (bare) return returns_start(emitter, arrow_at);

    const opening: u32 = returns_opening.len;
    const column = emitter.indent * emitter.indent_width + opening;

    assert(column >= opening);

    return column;
}

fn returns_start(emitter: *const Emitter, arrow_at: u32) u32 {
    assert(arrow_at < emitter.tokens.len);
    assert(emitter.raw[arrow_at] == .arrow);

    const flat = emitter.indent * emitter.indent_width;
    const floor = emitter.line_first_at orelse arrow_at + 1;
    const headed = floor <= arrow_at;

    const start = if (headed)
        flat + emitter.measured(.{ .first = floor, .last = arrow_at }) + spacer_columns
    else
        emitter.line_width + 1;

    assert(start > flat or start > emitter.line_width);

    return start;
}

fn returns_annotation(emitter: *const Emitter, arrow_at: u32) ?Annotation {
    assert(arrow_at < emitter.tokens.len);
    assert(emitter.raw[arrow_at] == .arrow);

    const bound = emitter.bound_from(.{ .end = emitter.wrap_end(arrow_at), .start = arrow_at + 1 });
    const first = emitter.next_token(.{ .end = bound, .start = arrow_at }) orelse return null;
    const last = emitter.prior_token(.{ .end = bound, .start = arrow_at }) orelse return null;
    const enclosed = emitter.raw[first] == .paren_open and emitter.closed_at(first) == last;
    if (!enclosed) return .{ .first = first, .last = last, .rest = bound };

    const inner_first = emitter.next_token(.{ .end = last, .start = first }) orelse return null;

    const inner_last = emitter.prior_token(.{
        .end = last,
        .start = inner_first,
    }) orelse inner_first;

    return .{ .first = inner_first, .last = inner_last, .rest = last + 1 };
}

fn returns_split(emitter: *const Emitter, range: Range) Split {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    var count: u32 = 0;
    var depth: u32 = 0;
    var found: u8 = 0;
    var previous: ?Kind = null;
    var splits: Splits = .new();
    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment;
        if (skipped) continue;

        if (depth == 0) {
            const priority = concat.string_parted(emitter, scan, splits.step(kind, previous));

            if (priority > found) {
                found = priority;
                count = 0;
            }

            const counted = priority > 0 and priority == found;

            if (counted) count += 1;
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        previous = kind;
    }

    assert(count <= range.end - range.start);

    return .{ .count = count, .found = found };
}

fn returns_commented(emitter: *const Emitter, run: Run) Commented {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    var commented: Commented = .quiet;
    var depth: u32 = 0;
    var scan = run.first;

    while (scan <= run.last) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        if (depth > 0) continue;
        if (kind != .comment) continue;
        if (emitter.heads_line(scan)) return .forced;

        const next = emitter.next_token(.{
            .end = run.last + 1,
            .start = scan,
        }) orelse return .forced;

        const trailer = switch (emitter.raw[next]) {
            .bracket_open, .dot, .paren_open => true,
            else => false,
        };

        if (!trailer) return .forced;

        commented = .riding;
    }

    return commented;
}

fn returns_root(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    var scan = range.start;

    for (range.start..range.end) |_| {
        const kind = emitter.raw[scan];
        const prefixed = is_unary(kind) or kind == .comment;

        if (!prefixed) {
            assert(scan < range.end);

            return scan;
        }

        scan = emitter.next_token(.{ .end = range.end, .start = scan }) orelse return null;
    }

    return null;
}

fn returns_called(emitter: *const Emitter, last: u32) bool {
    assert(last < emitter.tokens.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.raw[last] != .paren_close) return false;

    const opening = emitter.opened_at(last) orelse return false;
    if (!emitter.filled(.{ .ceiling = last, .position = opening })) return false;

    const before = emitter.prior_token_before(opening) orelse return false;
    return ends_operand(emitter.raw[before]);
}

fn lambda_layout(emitter: *const Emitter, run: Run) Layout {
    assert(run.first <= run.last);
    assert(emitter.raw[run.first] == .lambda_keyword);

    const body = lambda_body(emitter, run) orelse return .expands;
    if (lambda_trailed(emitter, body)) return .expands;

    const split = returns_split(emitter, .{ .end = body.stop + 1, .start = body.first });
    if (split.found > priority_dot) return .expands;

    const fluent = split.found == priority_dot and split.count > 1;
    const kind = emitter.raw[body.first];
    const prefixed = is_unary(kind) or kind == .await_keyword or kind == .lambda_keyword;

    if (fluent) return .expands;
    if (prefixed) return .expands;
    if (!is_close(emitter.raw[body.stop])) return .expands;
    return .optional;
}

fn lambda_body(emitter: *const Emitter, run: Run) ?Body {
    assert(run.first <= run.last);
    assert(emitter.raw[run.first] == .lambda_keyword);

    const end = run.last + 1;
    const colon_at = lambda_colon(emitter, .{ .end = end, .start = run.first }) orelse return null;
    const open_at = emitter.next_token(.{ .end = end, .start = colon_at }) orelse return null;
    var body: Body = .{ .first = open_at, .open_at = open_at, .pairs = 0, .stop = run.last };

    for (0..bracket_depth_max) |_| {
        if (!encloses(emitter, .{ .first = body.first, .last = body.stop })) break;

        const inner = emitter.next_token(.{
            .end = body.stop,
            .start = body.first,
        }) orelse return null;

        body.stop = emitter.prior_token(.{ .end = body.stop, .start = inner }) orelse inner;
        body.first = inner;
        body.pairs += 1;
    }

    assert(body.first <= body.stop);

    return body;
}

fn lambda_trailed(emitter: *const Emitter, body: Body) bool {
    assert(body.first <= body.stop);
    assert(body.stop < emitter.tokens.len);

    if (emitter.raw[body.first] != .paren_open) return false;
    if (emitter.closed_at(body.first) != body.stop) return false;

    const inner = emitter.next_token(.{
        .end = body.stop,
        .start = body.first,
    }) orelse return false;

    if (emitter.priority_between(.{ .end = body.stop, .start = inner }) >= priority_comma) {
        return false;
    }

    var depth: u32 = 0;
    var scan = inner + 1;

    while (scan < body.stop) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        if (depth > 0) continue;
        if (kind != .comment) continue;
        if (emitter.heads_line(scan)) continue;
        if (!concat.callee_rides(emitter, scan)) return true;
    }

    return false;
}

pub fn returns_lambda_fits(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);

    const arrow_at = header_arrow(emitter) orelse return false;
    if (arrow_at > brackets.open_at) return false;

    const arrow_range: Range = .{ .end = brackets.open_at, .start = arrow_at };
    const lambda_at = returns_lambda(emitter, arrow_range) orelse return false;
    const lambda_range: Range = .{ .end = brackets.open_at, .start = lambda_at };
    const colon_at = lambda_colon(emitter, lambda_range) orelse return false;

    const after = emitter.next_token(.{
        .end = brackets.open_at + 1,
        .start = colon_at,
    }) orelse return false;

    if (emitter.raw[after] != .paren_open) return false;

    const annotation = returns_annotation(emitter, arrow_at) orelse return false;
    if (annotation.last < brackets.close_at) return false;

    const body = lambda_body(emitter, .{ .first = lambda_at, .last = annotation.last }) orelse {
        return false;
    };
    const stripped = brackets.open_at >= body.open_at and brackets.open_at < body.first;
    if (!stripped) return false;

    const flat = (emitter.indent + 1) * emitter.indent_width;
    const measured = emitter.measured(.{ .first = lambda_at, .last = annotation.last });
    const width = flat + measured - body.pairs * enclosing_columns;

    return width <= emitter.line_width;
}

fn returns_lambda(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(emitter.raw[range.start] == .arrow);

    const after = emitter.next_token(range) orelse return null;
    const wrapped = emitter.raw[after] == .paren_open;
    const first = if (wrapped) emitter.next_token(.{ .end = range.end, .start = after }) else after;
    const lambda_at = first orelse return null;
    if (emitter.raw[lambda_at] != .lambda_keyword) return null;
    return lambda_at;
}

pub fn header_arrow(emitter: *const Emitter) ?u32 {
    assert(emitter.tokens.len == emitter.raw.len);

    const count: u32 = @intCast(emitter.tokens.len);
    const first = emitter.line_first_at orelse return null;
    const asynchronous = emitter.raw[first] == .async_keyword;
    const following = emitter.next_token(.{ .end = count, .start = first }) orelse return null;
    const keyword = if (asynchronous) following else first;
    if (emitter.raw[keyword] != .def_keyword) return null;

    const name = emitter.next_token(.{ .end = count, .start = keyword }) orelse return null;
    var open_at = emitter.next_token(.{ .end = count, .start = name }) orelse return null;

    if (emitter.raw[open_at] == .bracket_open) {
        const typed = emitter.closed_at(open_at) orelse return null;

        open_at = emitter.next_token(.{ .end = count, .start = typed }) orelse return null;
    }

    if (emitter.raw[open_at] != .paren_open) return null;

    const close_at = emitter.closed_at(open_at) orelse return null;
    const arrow_at = emitter.next_token(.{ .end = count, .start = close_at }) orelse return null;
    if (emitter.raw[arrow_at] != .arrow) return null;
    return arrow_at;
}

fn subscript_rides(emitter: *const Emitter, last: u32) bool {
    assert(last < emitter.tokens.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.raw[last] != .bracket_close) return false;

    const opening = emitter.opened_at(last) orelse return false;
    return emitter.rider(opening) != null;
}

fn inverted(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end < emitter.tokens.len);

    for (range.start..range.end) |position| {
        if (emitter.raw[position] == .tilde) return true;
    }

    return false;
}

fn spans_lines(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const kind = emitter.raw[position];
    if (!is_string_start(kind)) return false;

    const start = emitter.tokens[position].offset;
    const formatted = kind == .f_string_start;
    const last = if (formatted) emitter.format_end(position) else position;
    const stop = emitter.tokens[last].end();

    return std.mem.findScalar(u8, emitter.source[start..stop], '\n') != null;
}

fn returns_spanned(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    var scan = run.first;

    while (scan <= run.last) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) {
            scan = emitter.closed_at(scan) orelse return false;

            continue;
        }

        if (spans_lines(emitter, scan)) return true;
        if (kind == .f_string_start) scan = emitter.format_end(scan);
    }

    return false;
}

fn returns_bracketed(emitter: *const Emitter, run: Run, filled: bool) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    var scan = run.first;

    while (scan <= run.last) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (kind == .f_string_start) {
            scan = emitter.format_end(scan);

            continue;
        }

        if (!is_open(kind)) continue;
        if (!filled) return true;

        const close_at = emitter.closed_at(scan) orelse return false;
        if (emitter.filled(.{ .ceiling = close_at, .position = scan })) return true;

        scan = close_at;
    }

    return false;
}

pub fn returns_fitted(emitter: *const Emitter, span: Annotation) bool {
    assert(span.first <= span.last);
    assert(span.last < span.rest);

    for (span.first..span.last + 1) |position| {
        const kind = emitter.raw[position];
        if (is_open(kind)) return false;
        if (kind == .f_string_start) return false;
    }

    const flat = emitter.indent * emitter.indent_width;

    const inner = flat + emitter.indent_width + emitter.measured(.{
        .first = span.first,
        .last = span.last,
    });

    const closing = flat + paren_columns + line_rest(emitter, span.rest);

    return inner <= emitter.line_width and closing <= emitter.line_width;
}

pub fn parenthesized_first(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    const kind = emitter.raw[range.start];
    if (!is_open(kind)) return false;
    if (!emitter.filled(.{ .ceiling = range.end, .position = range.start })) return false;
    if (kind != .paren_open) return true;

    const closing = emitter.closed_at(range.start) orelse return false;
    const brackets: Brackets = .{ .close_at = closing, .open_at = range.start };
    return !power.subscript_parenthesized(emitter, brackets);
}

pub fn multiline_head(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    const root = chain_root(emitter, range) orelse return false;
    if (emitter.raw[root] != .paren_open) return false;

    const close_at = emitter.closed_at(root) orelse return false;
    if (close_at >= range.end) return false;

    const next = emitter.next_token(.{ .end = range.end, .start = close_at }) orelse return false;
    if (emitter.raw[next] != .dot) return false;

    const brackets: Brackets = .{ .close_at = close_at, .open_at = root };
    if (!parenthesized_expression(emitter, brackets)) return false;
    return value_trailed(emitter, brackets);
}

pub fn chain_omits(emitter: *const Emitter, scoped: Scoped) ?bool {
    assert(scoped.start < scoped.end);
    assert(scoped.end <= emitter.tokens.len);
    if (scoped.dropped) |held| assert(held < emitter.tokens.len);

    if (never_chain(emitter, .{ .end = scoped.end, .start = scoped.start + 1 })) return true;
    return head_omits(emitter, scoped);
}

fn head_omits(emitter: *const Emitter, scoped: Scoped) ?bool {
    assert(scoped.start < scoped.end);
    assert(scoped.end <= emitter.tokens.len);
    if (scoped.dropped) |held| assert(held < emitter.tokens.len);

    if (emitter.depth > 0) return null;

    const root = multiline_root(emitter, .{
        .end = scoped.end,
        .start = scoped.start + 1,
    }) orelse return null;
    const floor = emitter.line_first_at orelse return null;
    const enclosed = scoped.dropped == scoped.start;
    const head = if (enclosed) scoped.start -| 1 else scoped.start;
    const rest = if (enclosed) scoped.end + 1 else scoped.end;
    const flat = emitter.indent * emitter.indent_width;
    const start = flat + emitter.measured(.{ .first = floor, .last = head }) + spacer_columns;

    const first = emitter.next_token(.{
        .end = scoped.end,
        .start = scoped.start,
    }) orelse return null;

    const last = emitter.prior_token(.{ .end = scoped.end, .start = root }) orelse return null;

    assert(first <= root);

    return returns_expanded(emitter, .{ .first = first, .last = last, .rest = rest }, start);
}

pub fn multiline_root(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    if (!multiline_head(emitter, range)) return null;

    const root = chain_root(emitter, range).?;
    const count = chain_count(emitter, .{ .end = range.end, .start = root }) orelse return null;
    if (count >= fluent_count_min) return null;
    return root;
}

fn never_chain(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    const root = chain_root(emitter, range) orelse return false;
    if (!is_open(emitter.raw[root])) return false;
    if (multiline_head(emitter, range)) return false;

    const count = chain_count(emitter, .{ .end = range.end, .start = root }) orelse return false;
    return count < fluent_count_min;
}

fn chain_count(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(is_open(emitter.raw[range.start]));

    const close_at = emitter.closed_at(range.start) orelse return null;
    if (close_at >= range.end) return null;

    const last = emitter.prior_token(.{ .end = range.end, .start = close_at }) orelse return null;
    const paired = emitter.raw[range.start] == .paren_open;
    const brackets: Brackets = .{ .close_at = close_at, .open_at = range.start };
    var called = paired and parenthesized_expression(emitter, brackets);
    var count: u32 = 0;
    var scan = close_at;

    for (close_at..last) |_| {
        if (scan >= last) break;

        const next = emitter.next_token(.{ .end = range.end, .start = scan }) orelse return null;

        switch (emitter.raw[next]) {
            .dot => {
                const name = emitter.next_token(.{
                    .end = range.end,
                    .start = next,
                }) orelse return null;

                if (emitter.raw[name] != .identifier) return null;

                count += @intFromBool(called);
                called = false;
                scan = name;
            },
            .bracket_open, .paren_open => {
                called = true;
                scan = emitter.closed_at(next) orelse return null;
            },
            else => return null,
        }
    }

    if (scan != last) return null;

    assert(count <= last - close_at);

    return count;
}

fn chain_root(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    var scan = range.start;
    var held: ?Kind = null;

    for (range.start..range.end) |_| {
        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or emitter.tokens[scan].length == 0;

        if (!skipped) {
            const delegating = kind == .from_keyword and held == .yield_keyword;
            const yielding = kind == .yield_keyword or delegating;
            const prefixed = is_unary(kind) or kind == .await_keyword or yielding;

            if (!prefixed) {
                assert(scan < range.end);

                return scan;
            }

            held = kind;
        }

        scan = emitter.next_token(.{ .end = range.end, .start = scan }) orelse return null;
    }

    return null;
}

pub fn parenthesized_expression(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.open_at] == .paren_open);

    var depth: u32 = 0;
    var held = false;
    var lambdas: u32 = 0;

    for (emitter.raw[brackets.open_at + 1 .. brackets.close_at]) |kind| {
        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        held = held or !(is_layout(kind) or kind == .comment);
        if (depth > 0) continue;

        switch (kind) {
            .colon => lambdas -|= 1,
            .comma => if (lambdas == 0) return false,
            .for_keyword => return false,
            .lambda_keyword => lambdas += 1,
            else => {},
        }
    }

    return held;
}

fn value_trailed(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.close_at] == .paren_close);

    var opening = brackets.open_at;
    var scan = brackets.close_at;

    for (brackets.open_at..brackets.close_at) |_| {
        scan = emitter.prior_token(.{ .end = scan, .start = opening }) orelse return false;

        const kind = emitter.raw[scan];

        if (kind == .comment) {
            if (!emitter.heads_line(scan)) return true;

            continue;
        }

        if (kind != .paren_close) return false;

        const inner = emitter.opened_at(scan) orelse return false;
        if (emitter.next_token(.{ .end = scan, .start = opening }) != inner) return false;
        if (!parenthesized_expression(emitter, .{ .close_at = scan, .open_at = inner })) {
            return false;
        }

        opening = inner;
    }

    return false;
}

pub fn returns_overlong(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);

    const flat = emitter.indent * emitter.indent_width;

    const inner = if (brackets.open_at + 1 < brackets.close_at)
        emitter.measured(.{ .first = brackets.open_at + 1, .last = brackets.close_at - 1 })
    else
        0;

    const dropped = lambda_pairs(emitter, brackets) * enclosing_columns;
    const rest = line_rest(emitter, brackets.close_at + 1);
    const width = flat + returns_opening.len + inner - dropped + rest;

    return width > emitter.line_width;
}

fn lambda_pairs(emitter: *const Emitter, brackets: Brackets) u32 {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);

    const first = emitter.next_token(.{
        .end = brackets.close_at,
        .start = brackets.open_at,
    }) orelse return 0;

    if (emitter.raw[first] != .lambda_keyword) return 0;

    const last = emitter.prior_token(.{ .end = brackets.close_at, .start = first }) orelse return 0;
    const body = lambda_body(emitter, .{ .first = first, .last = last }) orelse return 0;
    return body.pairs;
}

pub fn trailing_columns(emitter: *const Emitter, rest: u32) u32 {
    assert(rest <= emitter.tokens.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (rest == emitter.tokens.len) return 0;

    const width: u32 = switch (emitter.raw[rest]) {
        .colon => colon_columns + body_rest(emitter, rest),
        .comment => Comment.at(emitter, rest).columns(),
        else => 0,
    };

    assert(width < std.math.maxInt(u32));

    return width;
}

fn line_rest(emitter: *const Emitter, from: u32) u32 {
    assert(from <= emitter.tokens.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const count: u32 = @intCast(emitter.tokens.len);
    var width: u32 = 0;
    var scan = from;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        const lexeme = emitter.tokens[scan];

        if (kind == .newline) break;
        if (is_layout(kind)) continue;
        if (lexeme.length == 0) continue;

        if (kind == .comment) {
            width += Comment.at(emitter, scan).columns();

            break;
        }

        const spaced: u32 = @intFromBool(kind != .colon);

        width += token_columns(emitter, lexeme) + spaced;

        if (kind == .colon) {
            width += body_rest(emitter, scan);

            break;
        }
    }

    assert(width < std.math.maxInt(u32));

    return width;
}

pub fn body_rest(emitter: *const Emitter, colon_at: u32) u32 {
    assert(colon_at < emitter.tokens.len);
    assert(emitter.raw[colon_at] == .colon);

    const count: u32 = @intCast(emitter.tokens.len);
    const next = emitter.next_token(.{ .end = count, .start = colon_at }) orelse return 0;
    const kind = emitter.raw[next];

    if (kind == .comment) {
        if (emitter.heads_line(next)) return 0;
        return Comment.at(emitter, next).columns();
    }

    if (!stub_file.collapses(emitter)) return 0;

    const body = stub_file.inline_body(emitter, colon_at) orelse
        stub_file.body_at(emitter, colon_at) orelse
        return 0;

    if (body.commented_header) return 0;

    if (body.parenthesized) {
        const opening: u32 = " (".len;
        const riding = emitter.rider(body.open_paren);
        const noted = if (riding) |at| Comment.at(emitter, at).columns() else 0;

        assert(noted < std.math.maxInt(u32) - opening);

        return opening + noted;
    }

    if (kind != .ellipsis) return 0;

    const stub: u32 = " ...".len;

    const trailer = emitter.next_token(.{
        .end = count,
        .start = body.end_token,
    }) orelse return stub;
    if (emitter.raw[trailer] != .comment) return stub;
    if (emitter.heads_line(trailer)) return stub;

    const width = stub + Comment.at(emitter, trailer).columns();

    assert(width >= stub);

    return width;
}

fn operand_parenthesized(emitter: *const Emitter, last: u32) bool {
    assert(last < emitter.tokens.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const kind = emitter.raw[last];
    if (!is_close(kind)) return false;

    const opening = emitter.opened_at(last) orelse return false;

    const called = if (emitter.prior_token_before(opening)) |before|
        ends_operand(emitter.raw[before])
    else
        false;

    if (kind == .bracket_close) return !called;
    if (kind != .paren_close) return true;
    if (called) return true;
    return !power.subscript_parenthesized(emitter, .{ .close_at = last, .open_at = opening });
}

pub fn soft_headed(emitter: *const Emitter) bool {
    assert(emitter.tokens.len == emitter.raw.len);

    const at = emitter.at_previous orelse return false;
    const first = emitter.line_first_at orelse return false;
    if (first >= at) return false;
    if (!soft_header(emitter, first)) return false;

    for (first + 1..at) |scan| {
        const kind = emitter.raw[scan];
        if (is_layout(kind)) continue;
        if (kind != .paren_open) return false;
    }

    return true;
}

pub fn virtual_end(emitter: *const Emitter, position: u32, kind: Kind) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == kind);

    if (kind == .for_keyword) {
        if (emitter.depth > 0) return single_target(emitter, position);
    }

    if (emitter.wrap != null) return null;
    if (emitter.formatted.active()) return null;
    return awaited_annotation(emitter, position, kind);
}

fn awaited_annotation(emitter: *const Emitter, position: u32, kind: Kind) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == kind);

    if (emitter.depth > 0) return null;

    const arrow = kind == .arrow;

    if (!arrow) {
        const colon = kind == .colon and !emitter.lambdas(position) and
            annotation_colon(emitter, position);

        if (!colon) return null;
    }

    const count: u32 = @intCast(emitter.tokens.len);
    const first = emitter.next_token(.{ .end = count, .start = position }) orelse return null;
    if (emitter.raw[first] != .await_keyword) return null;

    const end = power.primary_end(emitter, first) orelse return null;
    const after = emitter.next_kind(end);

    if (arrow) {
        if (after != .colon) return null;
        return end;
    }

    const ending = after orelse return end;

    return switch (ending) {
        .comment, .equal, .newline, .semicolon => end,
        else => null,
    };
}

pub fn annotation_colon(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .colon);

    if (emitter.depth > 0) return false;
    if (emitter.lambdas(position)) return false;

    const at_first = emitter.line_first_at orelse return false;
    const first = emitter.raw[at_first];

    if (at_first >= position) return false;
    if (opens_suite(first)) return false;
    if (first == .lambda_keyword) return false;

    if (at_first + 1 != position) {
        if (soft_header(emitter, at_first)) return false;
    }

    return true;
}

pub fn with_target(emitter: *const Emitter, scoped: Scoped) ?bool {
    assert(scoped.start < scoped.end);
    assert(scoped.end <= emitter.tokens.len);
    if (scoped.dropped) |held| assert(held < emitter.tokens.len);

    var as_at: ?u32 = null;
    var bracketed = false;
    var depth: u32 = 0;
    var scan = scoped.start + 1;

    while (scan < scoped.end) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (kind == .f_string_start) {
            scan = emitter.format_end(scan);

            continue;
        }

        if (is_open(kind)) {
            if (as_at == null) bracketed = true;

            depth += 1;
        }

        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;
        if (kind == .comma) return null;

        if (kind == .as_keyword) as_at = scan;
    }

    const held = as_at orelse return null;
    if (held == scoped.start + 1) return null;
    if (!bracketed) return with_overflows(emitter, scoped);
    if (item.paired(emitter, .{ .end = held, .start = scoped.start })) return true;
    const range: Range = .{ .end = held, .start = scoped.start + 1 };
    if (!item.omittable(emitter, range)) return false;
    if (item.hollow(emitter, range)) return false;
    return with_spreads(emitter, scoped);
}

fn with_overflows(emitter: *const Emitter, scoped: Scoped) bool {
    assert(scoped.start < scoped.end);
    assert(scoped.end <= emitter.tokens.len);

    const range: Range = .{ .end = scoped.end, .start = scoped.start + 1 };
    if (suffix.floated_within(emitter, range) == null) return false;
    return !emitter.holds_from(.{ .close_at = range.end, .from = range.start });
}

fn with_spreads(emitter: *const Emitter, scoped: Scoped) bool {
    assert(scoped.start < scoped.end);
    assert(scoped.end <= emitter.tokens.len);

    var opening: ?u32 = null;
    var scan = scoped.start + 1;

    while (scan < scoped.end) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (kind == .f_string_start) {
            scan = emitter.format_end(scan);

            continue;
        }

        if (!is_open(kind)) continue;

        const closing = emitter.closed_at(scan) orelse return false;

        if (item.occupied(emitter, .{ .close_at = closing, .open_at = scan })) {
            if (!expansion.holds(emitter, scan)) return false;

            opening = scan;
        }

        scan = closing;
    }

    const open_last = opening orelse return false;
    const closer = emitter.closed_at(open_last) orelse return false;
    const last = emitter.prior_token(.{ .end = scoped.end, .start = closer - 1 }) orelse closer;
    const rest = scoped.end + @intFromBool(scoped.dropped != null);
    const flat = emitter.indent * emitter.indent_width;
    const tail = flat + emitter.measured(.{ .first = closer, .last = last }) +
        trailing_columns(emitter, rest);

    if (tail > emitter.line_width) return false;

    return omits_width(emitter, &.{
        .dropped = scoped.dropped,
        .open_at = scoped.start,
        .opening = open_last,
    });
}

pub fn annotated_wrap(emitter: *const Emitter, position: u32, kind: Kind) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == kind);

    if (kind != .colon) return null;
    if (!annotation_colon(emitter, position)) return null;

    const equal_at = annotation_end(emitter, position) orelse return null;
    if (equal_at == position + 1) return null;

    const range: Range = .{ .end = equal_at, .start = position };
    const first = emitter.next_token(range) orelse return null;
    const last = emitter.prior_token(range) orelse return null;
    if (!parenthesizable(emitter, .{ .first = first, .last = last })) return null;

    const splits = assignment.splits_annotation(emitter, equal_at) orelse
        !emitter.omits(.{ .end = equal_at, .start = position });

    return if (splits) equal_at else null;
}

fn annotation_end(emitter: *const Emitter, colon: u32) ?u32 {
    assert(colon < emitter.tokens.len);
    assert(emitter.raw[colon] == .colon);

    const count: u32 = @intCast(emitter.tokens.len);
    var depth: u32 = 0;
    var scan = colon + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (kind == .newline) return null;
        if (kind == .semicolon) return null;

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;
        if (kind == .comment) return null;

        if (kind == .equal) {
            assert(scan <= emitter.tokens.len);

            return scan;
        }
    }

    return null;
}

pub fn annotation_only(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .colon);

    if (!annotation_colon(emitter, position)) return false;

    const count: u32 = @intCast(emitter.tokens.len);
    var depth: u32 = 0;
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (kind == .newline) return true;
        if (kind == .semicolon) return true;

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;
        if (kind == .equal) return false;
    }

    return true;
}

pub fn soft_header(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.line_first_at != position) return false;

    if (emitter.line_soft) assert(emitter.raw[position] == .identifier);

    return emitter.line_soft;
}

pub fn soft_header_from(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.raw[position] != .identifier) return false;

    const bytes = emitter.tokens[position].text(emitter.source);
    const soft = std.mem.eql(u8, bytes, "case") or std.mem.eql(u8, bytes, "match");
    if (!soft) return false;

    const end = emitter.wrap_end_from(.{ .from = position + 1 });
    return end < emitter.tokens.len and emitter.raw[end] == .colon;
}

pub fn omits_head(emitter: *const Emitter, head: Head) bool {
    assert(head.first < head.close_at);
    assert(is_open(emitter.raw[head.first]));
    assert(head.trailing < std.math.maxInt(u32));

    var closing = emitter.closed_at(head.first) orelse return true;

    const last = emitter.prior_token(.{
        .end = head.close_at,
        .start = head.first,
    }) orelse return true;

    if (closing >= last) return true;
    if (!expansion.opens(emitter, head.first)) return false;

    const flat = emitter.indent * emitter.indent_width;
    var scan = closing + 1;

    while (scan < last) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (kind == .f_string_start) {
            scan = emitter.format_end(scan);

            continue;
        }

        if (!is_open(kind)) continue;
        if (!emitter.filled(.{ .ceiling = head.close_at, .position = scan })) continue;

        const segment = flat + emitter.measured(.{
            .first = closing,
            .last = scan,
        }) + rider_columns(emitter, scan);

        if (segment > emitter.line_width) return false;

        const close_next = emitter.closed_at(scan) orelse return false;

        assert(close_next <= last);

        closing = close_next;
        scan = close_next;
    }

    return flat + emitter.measured(.{
        .first = closing,
        .last = last,
    }) + head.trailing <= emitter.line_width;
}

pub fn message_comma(emitter: *const Emitter, open_at: u32) ?u32 {
    assert(open_at < emitter.tokens.len);
    assert(emitter.depth <= bracket_depth_max);

    if (emitter.line_first != .assert_keyword) return null;
    if (emitter.depth > 0) return null;

    const kind = emitter.raw[open_at];
    if (kind == .comma) return open_at;
    if (kind != .paren_open) return null;

    const floor = emitter.line_first_at orelse return null;
    var prior = emitter.prior_token(.{ .end = open_at, .start = floor }) orelse return null;

    for (0..bracket_depth_max) |_| {
        if (!emitter.elides_at(prior)) break;

        prior = emitter.prior_token(.{ .end = prior, .start = floor }) orelse return null;
    }

    return if (emitter.raw[prior] == .comma) prior else null;
}

fn message_column(emitter: *const Emitter, comma: u32) ?u32 {
    assert(emitter.raw[comma] == .comma);
    assert(emitter.line_first == .assert_keyword);

    const first = emitter.line_first_at orelse return null;
    const last = emitter.prior_token(.{ .end = comma, .start = first }) orelse return null;
    const flat = emitter.indent * emitter.indent_width;
    const reached = flat + emitter.measured(.{ .first = first, .last = last });
    const overflows = reached + message_opening.len > emitter.line_width;
    const broken = overflows or forces_break(emitter, .{ .end = comma, .start = first });
    if (!broken) return null;

    const headed = message_headed(emitter, .{ .end = comma, .start = first });

    const column = if (headed) flat + paren_columns else spread_column(emitter, &.{
        .dropped = 0,
        .end = last,
        .floor = first,
        .reserved = message_opening.len,
        .run = .{ .first = first, .last = last },
    }) orelse return null;

    assert(column >= flat);

    return column;
}

fn message_headed(emitter: *const Emitter, range: Range) bool {
    assert(emitter.raw[range.start] == .assert_keyword);
    assert(emitter.raw[range.end] == .comma);

    const tested = emitter.next_token(range) orelse return false;
    if (emitter.raw[tested] != .lambda_keyword) return emitter.wraps(range.start, false);
    if (lambda_header(emitter, range.start, .assert_keyword) != null) return true;
    return !lambda_omits(emitter, .{ .end = range.end, .start = tested });
}

pub fn resumption(emitter: *const Emitter) ?Origin {
    assert(emitter.depth <= bracket_depth_max);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.depth > 0) return null;
    if (emitter.wrap != null) return null;

    const origin = emitter.marks.origin orelse return null;
    const floor = emitter.line_first_at orelse return null;
    return if (origin.first > floor) origin else null;
}

pub fn settles(emitter: *Emitter, position: u32) void {
    assert(position < emitter.tokens.len);
    assert(emitter.depth == 0);

    const settled = switch (emitter.raw[position]) {
        .comma => message_origin(emitter, position),
        .if_keyword => guard_origin(emitter, position),
        .in_keyword => iterable_origin(emitter, position),
        else => value_origin(emitter, position),
    };

    if (settled) |origin| emitter.marks.origin = origin;
}

fn message_origin(emitter: *const Emitter, comma: u32) ?Origin {
    assert(emitter.raw[comma] == .comma);
    assert(emitter.depth == 0);

    if (emitter.line_first != .assert_keyword) return null;

    const first = emitter.line_first_at orelse return null;
    if (emitter.wrap_end(first) != comma) return null;

    const column = message_column(emitter, comma) orelse return null;
    return .{ .column = column, .first = comma };
}

fn guard_origin(emitter: *const Emitter, guard_at: u32) ?Origin {
    assert(emitter.raw[guard_at] == .if_keyword);
    assert(emitter.depth == 0);

    if (!guards(emitter, guard_at)) return null;

    const first = emitter.line_first_at orelse return null;
    const flat = emitter.indent * emitter.indent_width;

    if (emitter.marks.wrapped > first) {
        return .{ .column = flat + pattern_closing_columns, .first = guard_at };
    }

    const brackets: Brackets = .{ .close_at = guard_at, .open_at = first };
    const close_at = pattern_broken(emitter, brackets) orelse return null;
    return .{ .column = flat, .first = close_at };
}

fn pattern_broken(emitter: *const Emitter, brackets: Brackets) ?u32 {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.close_at] == .if_keyword);

    const flat = emitter.indent * emitter.indent_width;
    var broken: ?u32 = null;
    var first = brackets.open_at;
    var start = brackets.open_at;

    for (brackets.open_at..brackets.close_at) |_| {
        const opening = emitter.primary_bracket(.{
            .close_at = brackets.close_at,
            .open_at = start,
        }) orelse break;

        if (emitter.drops(opening)) {
            start = opening;

            continue;
        }

        const close_at = emitter.closed_at(opening) orelse break;

        const next = emitter.primary_bracket(.{
            .close_at = brackets.close_at,
            .open_at = close_at,
        });

        const reached = if (next) |at|
            flat + emitter.measured(.{ .first = first, .last = at })
        else
            guard_reached(emitter, .{ .first = first, .last = brackets.close_at });

        const inside: Range = .{ .end = close_at, .start = opening };
        const breaks = reached > emitter.line_width or forces_break(emitter, inside);

        if (breaks) {
            broken = close_at;
            first = close_at;
        }

        start = close_at;
    }

    return broken;
}

fn iterable_origin(emitter: *const Emitter, in_at: u32) ?Origin {
    assert(emitter.raw[in_at] == .in_keyword);
    assert(emitter.depth == 0);

    const for_at = loop_keyword(emitter) orelse return null;
    if (emitter.wrap_end(for_at) != in_at) return null;

    const range: Range = .{ .end = in_at, .start = for_at };
    const column = iterable_prefix(emitter, range) orelse return null;
    return origin_after(emitter, .{ .column = column, .operator = in_at });
}

fn value_origin(emitter: *const Emitter, equal_at: u32) ?Origin {
    assert(equal_at < emitter.tokens.len);
    assert(emitter.depth == 0);

    if (!assignment.assigns(emitter, equal_at)) return null;

    const column = assignment.settled_column(emitter, equal_at) orelse return null;
    return origin_after(emitter, .{ .column = column, .operator = equal_at });
}

fn origin_after(emitter: *const Emitter, options: struct { column: u32, operator: u32 }) ?Origin {
    assert(options.operator < emitter.tokens.len);
    assert(options.column >= emitter.indent * emitter.indent_width);

    const count: u32 = @intCast(emitter.tokens.len);

    const first = emitter.next_token(.{
        .end = count,
        .start = options.operator,
    }) orelse return null;

    return .{ .column = options.column, .first = first };
}

pub fn omits_width(emitter: *const Emitter, scope: *const WidthScope) bool {
    assert(scope.open_at < emitter.tokens.len);
    assert(scope.opening < emitter.tokens.len);
    assert(is_open(emitter.raw[scope.opening]) or is_unary(emitter.raw[scope.opening]));
    if (scope.dropped) |held| assert(held < emitter.tokens.len);
    assert(scope.extra < std.math.maxInt(u32));

    const start = emitter.element_start(scope.open_at) orelse return false;
    const flat = emitter.indent * emitter.indent_width;
    var held: ?Kind = null;
    var scan = start;
    var width = emitter.element_indent(start);

    if (resumption(emitter)) |origin| {
        scan = origin.first;
        width = origin.column;
    }

    while (scan <= scope.opening) {
        if (width_skips(emitter, scope, scan)) {
            scan += 1;

            continue;
        }

        if (width_resets(emitter, .{ .open_at = scope.open_at, .scan = scan }, held)) {
            width = flat;
            held = null;
        }

        const blank: u32 = if (held) |prior|
            @intFromBool(blank_between(emitter, prior, scan))
        else
            0;

        if (concat.string_run(emitter, .{ .first = scan, .last = scope.opening })) |stringed| {
            width = stringed.spanned orelse width + stringed.width + blank;
            held = stringed.held;
            scan = stringed.last + 1;

            continue;
        }

        width = width_after_token(emitter, .{ .blank = blank, .scan = scan, .width = width });

        if (scan == scope.opening) {
            return width + scope.extra + rider_columns(emitter, scope.opening) <=
                emitter.line_width;
        }

        if (shortcut_bracket(emitter, scope, .{ .scan = scan, .width = width })) |step| {
            switch (step) {
                .done => |fits| return fits,
                .advance => |close_at| {
                    width = flat;
                    held = null;
                    scan = close_at;

                    continue;
                },
            }
        }

        held = emitter.raw[scan];
        scan += 1;
    }

    return false;
}

fn width_after_token(
    emitter: *const Emitter,
    bounds: struct { blank: u32, scan: u32, width: u32 },
) u32 {
    assert(bounds.scan < emitter.tokens.len);
    assert(bounds.width < std.math.maxInt(u32));
    assert(bounds.blank <= 1);

    const lexeme = emitter.tokens[bounds.scan];
    const bytes: Range = .{ .end = lexeme.end(), .start = lexeme.offset };

    const next = emitter.spanned_from(bytes) orelse
        bounds.width + token_columns(emitter, lexeme) + bounds.blank;

    assert(next < std.math.maxInt(u32));

    return next;
}

fn width_skips(emitter: *const Emitter, scope: *const WidthScope, scan: u32) bool {
    assert(scan < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (scan == scope.dropped) return true;
    if (emitter.drops(scan)) return true;
    if (is_layout(emitter.raw[scan])) return true;
    return emitter.tokens[scan].length == 0;
}

fn width_resets(
    emitter: *const Emitter,
    bounds: struct { open_at: u32, scan: u32 },
    held: ?Kind,
) bool {
    assert(bounds.open_at < emitter.tokens.len);
    assert(bounds.scan < emitter.tokens.len);

    const closed = bounds.scan < bounds.open_at and is_close(emitter.raw[bounds.scan]) and
        held == .comma;

    if (closed) return true;
    return resets_return(emitter, .{ .open_at = bounds.open_at, .scan = bounds.scan });
}

fn shortcut_bracket(
    emitter: *const Emitter,
    scope: *const WidthScope,
    bounds: struct { scan: u32, width: u32 },
) ?WidthStep {
    assert(bounds.scan < scope.opening);
    assert(bounds.width < std.math.maxInt(u32));

    if (bounds.scan <= scope.open_at) return null;
    if (!is_open(emitter.raw[bounds.scan])) return null;

    const next = emitter.next_token(.{
        .end = scope.opening,
        .start = bounds.scan,
    }) orelse scope.opening;

    if (is_close(emitter.raw[next])) return null;

    if (bounds.width + rider_columns(emitter, bounds.scan) > emitter.line_width) {
        return .{ .done = false };
    }

    const close_at = emitter.closed_at(bounds.scan) orelse return .{ .done = false };
    if (close_at >= scope.opening) return .{ .done = true };
    return .{ .advance = close_at };
}

pub fn single_target(emitter: *const Emitter, for_at: u32) ?u32 {
    assert(for_at < emitter.tokens.len);
    assert(emitter.raw[for_at] == .for_keyword);

    const count: u32 = @intCast(emitter.tokens.len);
    var separator_at: ?u32 = null;
    var depth: u32 = 0;
    var last = for_at;
    var scan = for_at + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (is_layout(kind)) return null;
        if (kind == .comment) return null;

        if (depth == 0) {
            if (kind == .in_keyword) break;
            if (is_close(kind)) return null;
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -= 1;

        if (depth == 0) {
            if (kind == .comma) {
                if (separator_at != null) return null;

                separator_at = scan;
            }
        }

        last = scan;
    }

    if (scan == count) return null;

    const held = separator_at orelse return null;
    return if (last == held) held else null;
}

pub fn ridden(emitter: *const Emitter, position: u32) u8 {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .comment);

    const next = emitter.part_after(position) orelse return 0;
    if (emitter.raw[next] != .not_keyword) return emitter.interruption(next);

    const operand = emitter.part_before(next) orelse return 0;
    return kind_parted(.not_keyword, emitter.raw[operand]);
}

pub fn trailer_interruption(emitter: *const Emitter, position: u32) u8 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const kind = emitter.raw[position];
    const trailer = kind == .dot or kind == .paren_open or kind == .bracket_open;
    if (!trailer) return 0;

    const prior = emitter.prior_token_before(position) orelse return 0;
    if (emitter.raw[prior] != .comment) return 0;
    if (!emitter.heads_line(prior)) return 0;

    const operand = emitter.part_before(position) orelse return 0;
    if (!ends_operand(emitter.raw[operand])) return 0;
    return priority_dot;
}

pub fn comment_inside(emitter: *const Emitter, comment: u32, head: ?Kind) bool {
    assert(comment < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (concat.inlines_value_comment(emitter, comment, head)) return true;
    if (head != .lambda_keyword) return false;
    if (emitter.raw[comment] != .comment) return false;

    const prior = emitter.prior_token_before(comment) orelse return false;
    if (emitter.raw[prior] == .colon) return false;

    const count: u32 = @intCast(emitter.tokens.len);
    var scan = comment + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (kind == .comment) continue;
        if (is_layout(kind)) return false;

        const forward = kind == .async_keyword and emitter.next_kind(scan) == .for_keyword;
        const clause = kind == .for_keyword or forward;

        return !wrap_end_stops(head, kind, clause, 2);
    }

    return false;
}

pub fn comments_body(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    var depth: u32 = 0;
    var scan = range.start + 1;

    while (scan < range.end) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;
        if (kind != .comment) continue;

        if (suffix.trailer(emitter, scan)) {
            if (suffix.lifts(emitter, .{ .end = range.end, .start = range.start + 1 })) continue;
        }

        if (comment_inside(emitter, scan, .lambda_keyword)) return true;
    }

    return false;
}

pub fn delegated(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.raw[position] != .yield_keyword) return false;

    const operand = power.significant_after(emitter, position) orelse return false;
    return emitter.raw[operand] == .from_keyword;
}

pub fn delegates(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.raw[position] != .from_keyword) return false;

    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        if (is_layout(kind)) continue;
        if (kind == .comment) continue;
        return kind == .yield_keyword;
    }

    return false;
}

pub fn await_gates(emitter: *const Emitter) bool {
    assert(emitter.tokens.len == emitter.raw.len);
    assert(emitter.depth <= bracket_depth_max);

    if (emitter.depth > 0) return false;

    const await_at = emitter.at_previous orelse return false;
    const first = emitter.line_first_at orelse return false;

    assert(emitter.raw[await_at] == .await_keyword);
    assert(first <= await_at);

    if (await_headed(emitter.raw[first])) return false;
    if (soft_header(emitter, first)) return false;

    const prior = suffix.significant_before(emitter, await_at);
    const held: ?Kind = if (prior) |at| emitter.raw[at] else null;
    const leading = held == .from_keyword or held == .raise_keyword or held == .yield_keyword;
    const caused = held == .from_keyword and emitter.line_first == .raise_keyword;

    if (caused) {
        if (!cause_wraps(emitter, .{ .end = prior.?, .start = first })) return false;
    }

    if (leading) return await_whole(emitter, await_at);
    if (emitter.line_first == .raise_keyword) return false;
    if (await_assigned(emitter, .{ .end = await_at, .start = first })) return false;
    return !arithmetic(emitter, .{ .end = statement_end(emitter, await_at), .start = first });
}

fn cause_wraps(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(emitter.raw[range.end] == .from_keyword);

    const wrapped = emitter.marks.wrapped > range.start and emitter.marks.wrapped < range.end;
    const before = suffix.significant_before(emitter, range.end) orelse return true;
    const kind = emitter.raw[before];
    const opening = if (is_close(kind)) emitter.opened_at(before) else null;
    const filled = if (opening) |at| power.significant_after(emitter, at) != before else false;
    const broken = wrapped or filled;
    if (!broken) return true;

    const flat = emitter.indent * emitter.indent_width;
    return flat + ") ".len + await_rest(emitter, range.end) > emitter.line_width;
}

fn await_headed(kind: Kind) bool {
    assert(kind.is_token());

    const result = opens_suite(kind) or kind == .assert_keyword or kind == .del_keyword or
        kind == .return_keyword;

    if (result) assert(!ends_operand(kind));

    return result;
}

fn await_whole(emitter: *const Emitter, await_at: u32) bool {
    assert(await_at < emitter.tokens.len);
    assert(emitter.raw[await_at] == .await_keyword);

    var last = power.primary_end(emitter, await_at) orelse return false;

    for (0..emitter.tokens.len) |_| {
        const after = power.significant_after(emitter, last) orelse return true;

        if (emitter.drops(after)) {
            last = after;

            continue;
        }

        const kind = emitter.raw[after];
        if (kind == .semicolon) return true;
        return kind == .from_keyword and emitter.line_first == .raise_keyword;
    }

    return true;
}

fn await_assigned(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end < emitter.tokens.len);

    var depth: u32 = 0;
    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (depth == 0) {
            const binding = kind == .colon or kind == .colon_equal or kind == .equal or
                kind == .yield_keyword or is_augmented(kind);

            if (binding) return true;
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
    }

    return false;
}

fn statement_end(emitter: *const Emitter, from: u32) u32 {
    assert(from < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const count: u32 = @intCast(emitter.tokens.len);
    var scan = from;

    while (scan < count) : (scan += 1) {
        if (ends_line(emitter.raw[scan])) break;
    }

    assert(scan <= count);

    return scan;
}

pub fn await_wraps(emitter: *const Emitter, wrap: AwaitWrap) bool {
    assert(wrap.position < wrap.bound);
    assert(wrap.bound <= wrap.end);
    assert(wrap.end <= emitter.tokens.len);

    if (emitter.raw[wrap.position] != .await_keyword) return false;
    if (await_closing_fits(emitter, wrap.end)) return false;
    return await_concat_multiline(emitter, .{ .end = wrap.bound, .start = wrap.position + 1 });
}

pub fn await_fits(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    if (!emitter.primary_between(.{ .from = range.start + 1, .to = range.end })) return false;
    if (await_concat_multiline(emitter, .{ .end = range.end, .start = range.start + 1 })) {
        return true;
    }
    return await_closing_fits(emitter, range.end);
}

pub fn await_closing_fits(emitter: *const Emitter, end: u32) bool {
    assert(end > 0);
    assert(end <= emitter.tokens.len);

    const flat = emitter.indent * emitter.indent_width;
    const closing = flat + paren_columns + await_rest(emitter, end);

    return closing <= emitter.line_width;
}

pub fn await_concat_multiline(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    var first = emitter.next_token(.{
        .end = range.end,
        .start = range.start -| 1,
    }) orelse return false;

    if (first < range.start) first = range.start;

    var last = emitter.prior_token(.{ .end = range.end, .start = first }) orelse first;

    for (0..bracket_depth_max) |_| {
        if (!encloses(emitter, .{ .first = first, .last = last })) break;

        first = emitter.next_token(.{ .end = last, .start = first }) orelse return false;
        last = emitter.prior_token(.{ .end = last, .start = first }) orelse first;
    }

    if (!is_string_start(emitter.raw[first])) return false;

    const run_end = emitter.concat_end(first) orelse return false;
    if (run_end > last) return false;

    const concat_run: Run = .{ .first = first, .last = run_end };
    if (concat.joined_end(emitter, concat_run) != run_end) return true;

    if (run_end < last) {
        const found = concat.callee(emitter, concat_run, emitter.indent) orelse return true;
        return !found.joins;
    }

    const nested = (emitter.indent + 1) * emitter.indent_width;
    const joined = elided.joined_columns(emitter, concat_run);
    return nested + joined > emitter.line_width;
}

fn await_rest(emitter: *const Emitter, end: u32) u32 {
    assert(end > 0);
    assert(end <= emitter.tokens.len);

    const count: u32 = @intCast(emitter.tokens.len);
    var measure: Measure = .{ .held = emitter.raw[end - 1], .scan = end, .width = 0 };
    var noted: u32 = 0;
    var scan = end;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (ends_line(kind)) break;

        if (kind == .comment) {
            noted = Comment.at(emitter, scan).columns();

            break;
        }

        if (kind == .f_string_start) {
            scan = emitter.format_end(scan);

            continue;
        }

        if (await_breaks(emitter, scan)) {
            scan += 1;

            break;
        }
    }

    emitter.measure_through(&measure, scan - 1);

    const width = measure.width + noted;

    assert(width < std.math.maxInt(u32));

    return width;
}

fn await_breaks(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (!is_open(emitter.raw[position])) return false;
    if (emitter.drops(position)) return false;

    const close_at = emitter.closed_at(position) orelse return false;
    return emitter.next_token(.{ .end = close_at + 1, .start = position }) != close_at;
}

pub fn raise_gates(emitter: *const Emitter) bool {
    assert(emitter.tokens.len == emitter.raw.len);
    assert(emitter.depth <= bracket_depth_max);

    if (emitter.depth > 0) return false;
    if (emitter.line_first != .raise_keyword) return false;

    const keyword = emitter.at_previous orelse return false;
    return value_gates(emitter, keyword);
}

pub fn decorator_gates(emitter: *const Emitter) bool {
    assert(emitter.tokens.len == emitter.raw.len);
    assert(emitter.depth <= bracket_depth_max);

    if (emitter.depth > 0) return false;

    const keyword = emitter.at_previous orelse return false;
    if (emitter.line_first_at != keyword) return false;
    return value_gates(emitter, keyword);
}

pub fn yield_gates(emitter: *const Emitter) bool {
    assert(emitter.tokens.len == emitter.raw.len);
    assert(emitter.depth <= bracket_depth_max);

    if (emitter.depth > 0) return true;

    const keyword = emitter.at_previous orelse return true;
    return value_gates(emitter, keyword);
}

fn value_gates(emitter: *const Emitter, keyword: u32) bool {
    assert(keyword < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const end = emitter.wrap_end(keyword);
    if (end <= keyword) return false;

    const value = raise_operand(emitter, .{ .end = end, .start = keyword }) orelse return false;

    if (!emitter.primary_between(.{ .from = value, .to = end })) return true;
    if (multiline_head(emitter, .{ .end = end, .start = value })) return true;

    const split = emitter.splits_from(.{ .end = end, .start = value });

    if (split.found == 0) return false;
    if (split.found != priority_dot) return true;
    return split.count > 1;
}

fn raise_operand(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    var scan = power.significant_after(emitter, range.start) orelse return null;

    while (scan < range.end) {
        const kind = emitter.raw[scan];
        const prefixed = is_unary(kind) or kind == .await_keyword;
        if (!prefixed) return scan;

        scan = power.significant_after(emitter, scan) orelse return null;
    }

    return null;
}

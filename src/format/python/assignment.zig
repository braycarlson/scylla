const std = @import("std");
const assert = std.debug.assert;
const Annotation = @import("annotation.zig").Annotation;
const Bounds = @import("head.zig").Bounds;
const Brackets = @import("../python.zig").Brackets;
const Comment = @import("comment.zig").Comment;
const Emitter = @import("../python.zig").Emitter;
const Laid = @import("annotation.zig").Laid;
const Range = @import("../python.zig").Range;
const Run = @import("../python.zig").Run;
const Target = @import("head.zig").Target;
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const bracket_from = @import("head.zig").bracket_from;
const commented = @import("head.zig").commented;
const concat = @import("concat.zig");
const elided = @import("elided.zig");
const encloses = @import("head.zig").encloses;
const ends_line = @import("../python.zig").ends_line;
const ends_operand = @import("../python.zig").ends_operand;
const forces_break = @import("head.zig").forces_break;
const is_augmented = @import("../python.zig").is_augmented;
const is_close = @import("../python.zig").is_close;
const is_number = @import("../python.zig").is_number;
const is_open = @import("../python.zig").is_open;
const is_string_start = @import("../python.zig").is_string_start;
const is_unary = @import("../python.zig").is_unary;
const onset = @import("onset.zig");
const opens_suite = @import("../python.zig").opens_suite;
const operator_columns = @import("annotation.zig").operator_columns;
const parenthesizable = @import("head.zig").parenthesizable;
const part_of = @import("head.zig").part_of;
const power = @import("power.zig");
const priority_dot = @import("../python.zig").priority_dot;
const slice = @import("slice.zig");
const spreads = @import("head.zig").spreads;
const suffix = @import("suffix.zig");
const target_of = @import("head.zig").target_of;

const Break = struct {
    column: u32,
    line_at: u32,
    parted: bool = false,
    split_at: ?u32,
    value: ?Fit,
};

const Fit = enum { bare, flat, pair };

pub const Layout = struct {
    column: u32,
    noted: u32,
    run: Run,
};

const Margins = struct {
    column: u32,
    noted: u32,
    resumed: u32,
};

pub const Settled = struct {
    elisions: u32,
    equal_at: u32,
    floor: u32,
    found: ?Break,
    indent: u32,
};

const Operand = struct {
    first: u32,
    last: u32,
    noted: u32,
};

const Shape = enum {
    atom,
    fixed,
    prefixed,
    trailed,
};

const Value = struct {
    first: u32,
    last: u32,
    noted: u32,
    shape: Shape,
};

pub const Valued = struct {
    equal_at: ?u32,
    floor: u32,
};

const blank_columns: u32 = " ".len;
const closing_columns: u32 = ")".len;
const paren_columns: u32 = "(".len;

pub fn omits(emitter: *const Emitter, open_at: u32) ?bool {
    assert(open_at < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.depth > 0) return null;
    if (emitter.marks.lambdas.active()) return null;

    const equal_at = value_operator(emitter, open_at) orelse return null;
    if (emitter.target_end(equal_at + 1) != null) return true;

    const found = breaks(emitter, equal_at) orelse return null;
    const value = found.value orelse return null;
    return equal_at != open_at or value == .bare;
}

pub fn omits_resumed(emitter: *const Emitter, open_at: u32) bool {
    assert(open_at < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.depth > 0) return false;
    if (emitter.marks.lambdas.active()) return false;

    const equal_at = value_operator(emitter, open_at) orelse return false;
    const found = breaks(emitter, equal_at) orelse return false;
    return resumes(emitter, &found) and found.value == .bare;
}

fn resumes(emitter: *const Emitter, found: *const Break) bool {
    assert(found.column > 0);
    assert(found.line_at < emitter.tokens.len);

    const floor = emitter.line_first_at orelse return false;
    return found.line_at > floor;
}

pub fn value_operator(emitter: *const Emitter, open_at: u32) ?u32 {
    assert(open_at < emitter.tokens.len);
    assert(emitter.depth == 0);

    const floor = emitter.line_first_at orelse return null;
    var equal_at = open_at;

    for (0..bracket_depth_max) |_| {
        if (emitter.raw[equal_at] != .paren_open) break;

        equal_at = emitter.prior_token(.{ .end = equal_at, .start = floor }) orelse return null;
    }

    return if (assigns(emitter, equal_at)) equal_at else null;
}

pub fn wraps_value(emitter: *const Emitter, equal_at: u32) ?bool {
    assert(equal_at < emitter.tokens.len);
    assert(emitter.depth == 0);

    if (emitter.marks.lambdas.active()) return null;
    if (!assigns(emitter, equal_at)) return null;

    const found = breaks(emitter, equal_at) orelse return null;
    const value = found.value orelse return null;
    return value != .bare;
}

fn breaks(emitter: *const Emitter, equal_at: u32) ?Break {
    assert(equal_at < emitter.tokens.len);
    assert(assigns(emitter, equal_at));

    const floor = emitter.line_first_at orelse return null;
    if (floor >= equal_at) return null;

    const elisions = emitter.elided_line.count;
    const indent = emitter.indent;

    if (emitter.marks.settled) |held| {
        const same = held.equal_at == equal_at and held.floor == floor and
            held.elisions == elisions and held.indent == indent;

        if (same) return held.found;
    }

    const found = breaks_of(emitter, .{ .equal_at = equal_at, .floor = floor });

    emitter.marks.settled = .{
        .elisions = elisions,
        .equal_at = equal_at,
        .floor = floor,
        .found = found,
        .indent = indent,
    };

    return found;
}

fn breaks_of(emitter: *const Emitter, bounds: Bounds) ?Break {
    assert(bounds.floor < bounds.equal_at);
    assert(assigns(emitter, bounds.equal_at));

    const target = target_of(emitter, bounds) orelse return null;
    if (target.annotation) |*held| return annotated(emitter, held, bounds.equal_at);

    const value = value_of(emitter, bounds.equal_at) orelse {
        return deferred_break(emitter, &target, bounds);
    };

    var found = if (target.rightward)
        value_first(emitter, &target, &value)
    else
        target_first(emitter, &target, &value);

    if (parts_target(emitter, &value, bounds)) {
        found.parted = true;
        found.value = .pair;
    }

    return found;
}

pub fn splits_annotation(emitter: *const Emitter, equal_at: u32) ?bool {
    assert(equal_at < emitter.tokens.len);
    assert(assigns(emitter, equal_at));

    if (emitter.depth > 0) return false;
    if (emitter.marks.lambdas.active()) return false;

    const found = breaks(emitter, equal_at) orelse return null;
    return found.split_at == equal_at;
}

pub fn parenthesizes(emitter: *const Emitter, layout: Layout) bool {
    assert(layout.run.first <= layout.run.last);
    assert(layout.run.last < emitter.tokens.len);
    assert(layout.column >= emitter.indent * emitter.indent_width);
    assert(layout.noted < std.math.maxInt(u32));

    const shape = shape_of(emitter, layout.run) orelse return false;
    if (shape == .fixed) return false;

    const value: Value = .{
        .first = layout.run.first,
        .last = layout.run.last,
        .noted = layout.noted,
        .shape = .prefixed,
    };

    return fit_of(emitter, &value, layout.column) == .pair;
}

pub fn splits(emitter: *const Emitter, close_at: u32) bool {
    assert(close_at < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.depth > 0) return false;
    if (emitter.marks.lambdas.active()) return false;
    if (slice.trailed_chain(emitter, close_at)) return true;

    const operator = operator_from(emitter, close_at) orelse return false;
    const iterated = emitter.raw[operator] == .in_keyword;
    const split: onset.IterableSplit = .{ .close_at = close_at, .in_at = operator };
    if (iterated) return onset.iterable_splits(emitter, split);

    const found = breaks(emitter, operator) orelse return false;
    if (found.split_at == close_at) return true;
    if (found.split_at != operator) return false;
    return full_annotation_close(emitter, .{ .close_at = close_at, .equal_at = operator });
}

pub fn stays(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.depth > 0) return false;
    if (emitter.marks.lambdas.active()) return false;

    const equal_at = lambda_operator(emitter) orelse return false;
    if (position > equal_at) return false;

    const found = breaks(emitter, equal_at) orelse return false;
    return found.split_at == null and found.line_at <= position;
}

pub fn lambda_operator(emitter: *const Emitter) ?u32 {
    assert(emitter.depth == 0);
    assert(emitter.tokens.len == emitter.raw.len);

    const floor = emitter.line_first_at orelse return null;

    if (emitter.marks.valued) |held| {
        if (held.floor == floor) return held.equal_at;
    }

    const equal_at = lambda_operator_from(emitter, floor);

    emitter.marks.valued = .{ .equal_at = equal_at, .floor = floor };

    return equal_at;
}

fn lambda_operator_from(emitter: *const Emitter, floor: u32) ?u32 {
    assert(floor < emitter.tokens.len);
    assert(emitter.depth == 0);

    const count: u32 = @intCast(emitter.tokens.len);
    var operator: ?u32 = null;
    var scan = floor;

    for (floor..count) |_| {
        if (scan >= count) return null;

        const kind = emitter.raw[scan];
        if (ends_line(kind)) return null;
        if (kind == .comment) return null;
        if (kind == .lambda_keyword) return operator;

        if (assigns(emitter, scan)) operator = scan;

        const led = operator != null and operator != scan and kind != .paren_open;
        if (led) operator = null;

        const skipped = is_open(kind) and operator == null;
        scan = if (skipped) emitter.closed_at(scan) orelse return null else scan;
        scan += 1;
    }

    return null;
}

fn full_annotation_close(
    emitter: *const Emitter,
    bounds: struct { close_at: u32, equal_at: u32 },
) bool {
    assert(bounds.close_at < emitter.tokens.len);
    assert(bounds.equal_at < emitter.tokens.len);

    if (emitter.raw[bounds.close_at] != .paren_close) return false;
    if (emitter.raw[bounds.equal_at] != .equal) return false;

    if (emitter.next_token(.{
        .end = bounds.equal_at + 1,
        .start = bounds.close_at,
    }) != bounds.equal_at) {
        return false;
    }

    const open_at = emitter.opened_at(bounds.close_at) orelse return false;
    const prior = emitter.prior_token_before(open_at) orelse return false;
    return emitter.raw[prior] == .colon and onset.annotation_colon(emitter, prior);
}

pub fn reaches(emitter: *const Emitter, run: Run, noted: u32) ?u32 {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);
    assert(noted < std.math.maxInt(u32));

    const shape = shape_of(emitter, run) orelse return null;
    const value: Value = .{ .first = run.first, .last = run.last, .noted = noted, .shape = shape };

    return reach_of(emitter, &value);
}

fn operator_from(emitter: *const Emitter, close_at: u32) ?u32 {
    assert(close_at < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const count: u32 = @intCast(emitter.tokens.len);
    var scan = close_at + @intFromBool(is_close(emitter.raw[close_at]));

    assert(scan <= count);

    for (close_at..count) |_| {
        if (scan >= count) return null;

        const kind = emitter.raw[scan];
        if (ends_line(kind)) return null;
        if (kind == .comment) return null;
        if (kind == .in_keyword) return scan;

        if (kind == .colon) {
            const first = emitter.line_first_at;
            const soft = first != null and onset.soft_header(emitter, first.?);
            const header = opens_suite(emitter.line_first) or soft;
            if (header) return null;
        }

        if (is_open(kind)) {
            const closing = emitter.closed_at(scan) orelse return null;
            const vacant = emitter.next_token(.{ .end = count, .start = scan }) == closing;

            if (vacant) {
                scan = closing;
            } else {
                if (!redundant(emitter, .{ .close_at = closing, .open_at = scan })) return null;
            }
        }

        if (assigns(emitter, scan)) {
            const end = emitter.target_end(scan + 1) orelse return scan;
            const part = part_of(emitter, .{ .end = end, .start = scan + 1 });
            if (parenthesizable(emitter, .{ .first = part.first, .last = part.last })) return null;

            scan = part.first;

            continue;
        }

        scan += 1;
    }

    return null;
}

fn redundant(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(is_open(emitter.raw[brackets.open_at]));

    const run: Run = .{ .first = brackets.open_at, .last = brackets.close_at };
    if (!encloses(emitter, run)) return false;

    const prior = emitter.prior_token_before(brackets.open_at) orelse return false;
    if (is_open(emitter.raw[prior])) return true;
    if (emitter.raw[prior] != .colon) return false;
    if (!onset.annotation_colon(emitter, prior)) return false;

    const next = emitter.next_kind(brackets.close_at) orelse return false;
    return next == .equal;
}

pub fn wraps_target(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(assigns(emitter, range.end));

    if (emitter.depth > 0) return false;
    if (emitter.marks.lambdas.active()) return false;

    const part = part_of(emitter, range);

    return parenthesizable(emitter, .{ .first = part.first, .last = part.last });
}

pub fn yields(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const floor = emitter.line_first_at orelse return false;
    var scan = position;

    for (0..bracket_depth_max) |_| {
        scan = emitter.prior_token(.{ .end = scan, .start = floor }) orelse return false;

        switch (emitter.raw[scan]) {
            .paren_open, .yield_keyword => continue,
            else => return assigns(emitter, scan),
        }
    }

    return false;
}

pub fn assigns(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const kind = emitter.raw[position];
    return kind == .equal or is_augmented(kind);
}

fn target_first(emitter: *const Emitter, target: *const Target, value: *const Value) Break {
    assert(target.column > 0);
    assert(value.first <= value.last);

    const overlong = target.column + reach_of(emitter, value) > emitter.line_width;
    const split = if (overlong) target.split else null;
    const column = if (split) |held| held.column else target.column;
    const parted = split == null and parts_strings(emitter, value, column);

    return .{
        .column = column,
        .line_at = if (split) |held| held.close_at else target.line_at,
        .split_at = if (split) |held| held.close_at else null,
        .value = if (parted) .pair else fit_of(emitter, value, column),
    };
}

fn parts_target(emitter: *const Emitter, value: *const Value, bounds: Bounds) bool {
    assert(value.first <= value.last);
    assert(bounds.floor < bounds.equal_at);

    const run: Run = .{ .first = value.first, .last = value.last };
    if (concat.joined_end(emitter, run) != value.last) return false;

    const start = target_start(emitter, bounds);
    return slice.comments_held(emitter, .{ .end = bounds.equal_at, .start = start });
}

fn parts_strings(emitter: *const Emitter, value: *const Value, column: u32) bool {
    assert(value.first <= value.last);
    assert(column < std.math.maxInt(u32));

    if (value.shape == .fixed) return false;
    if (column + paren_columns <= emitter.line_width) return false;

    const run: Run = .{ .first = value.first, .last = value.last };
    return concat.joined_end(emitter, run) == value.last;
}

fn value_first(emitter: *const Emitter, target: *const Target, value: *const Value) Break {
    assert(target.rightward);
    assert(value.first <= value.last);

    const led = value.shape == .fixed or value.shape == .prefixed;
    if (led) return target_first(emitter, target, value);

    const limit = emitter.line_width;
    const reach = reach_of(emitter, value);
    const overlong = target.column + reach > limit;
    const flat: Laid = .{
        .column = target.column,
        .line_at = target.line_at,
        .split_at = null,
    };

    const own: Laid = if (target.split) |held|
        .{ .column = held.column, .line_at = held.close_at, .split_at = held.close_at }
    else
        flat;

    if (target.broken) return fitted_break(if (overlong) &own else &flat, .bare);

    const foreign = !target.owned and overlong;
    const laid = if (foreign) &own else &flat;

    if (laid.column + reach <= limit) return fitted_break(laid, fit_flat(emitter, value));
    if (laid.column + paren_columns <= limit) return fitted_break(laid, .pair);

    const parted = target.split == null and parts_strings(emitter, value, own.column);
    return fitted_break(&own, if (parted) .pair else .bare);
}

fn target_start(emitter: *const Emitter, bounds: Bounds) u32 {
    assert(bounds.floor < bounds.equal_at);
    assert(bounds.equal_at < emitter.raw.len);

    var depth: u32 = 0;
    var start = bounds.floor;

    for (emitter.raw[bounds.floor..bounds.equal_at], bounds.floor..) |kind, index| {
        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;
        if (kind == .equal) start = @intCast(index + 1);
    }

    assert(start <= bounds.equal_at);

    return start;
}

fn deferred_break(emitter: *const Emitter, target: *const Target, bounds: Bounds) Break {
    assert(target.column > 0);
    assert(assigns(emitter, bounds.equal_at));

    const overlong = target.column + paren_columns > emitter.line_width;
    const split = if (overlong) target.split else null;

    const laid: Laid = .{
        .column = if (split) |held| held.column else target.column,
        .line_at = if (split) |held| held.close_at else target.line_at,
        .split_at = if (split) |held| held.close_at else null,
    };

    const resumed = laid.line_at > bounds.floor;

    const bare = resumed and
        holds_flat(emitter, .{ .column = laid.column, .equal_at = bounds.equal_at });

    return fitted_break(&laid, if (bare) .bare else null);
}

fn annotated(emitter: *const Emitter, annotation: *const Annotation, equal_at: u32) Break {
    assert(annotation.run.last < equal_at);
    assert(assigns(emitter, equal_at));

    const wrapped: Laid = .{
        .column = emitter.indent * emitter.indent_width + closing_columns + operator_columns,
        .line_at = equal_at,
        .split_at = equal_at,
    };

    const value = value_of(emitter, equal_at) orelse {
        const laid = annotation.laid(emitter, paren_columns) orelse wrapped;
        const resumed = laid.line_at > annotation.line_at;
        const bare = resumed and
            holds_flat(emitter, .{ .column = laid.column, .equal_at = equal_at });
        return fitted_break(&laid, if (bare) .bare else null);
    };

    const joined = concat.joined_end(emitter, .{ .first = value.first, .last = value.last });
    const best = value.shape == .atom or value.shape == .trailed or joined == value.last;

    if (!best) {
        const laid = annotation.laid(emitter, reach_of(emitter, &value)) orelse wrapped;
        return fitted_break(&laid, fit_of(emitter, &value, laid.column));
    }

    if (annotation.laid(emitter, flat_reach(emitter, &value))) |laid| {
        return fitted_break(&laid, fit_flat(emitter, &value));
    }

    if (value.shape == .trailed) {
        if (annotation.laid(emitter, reach_of(emitter, &value))) |laid| {
            return fitted_break(&laid, .bare);
        }
    }

    if (annotation.laid(emitter, paren_columns)) |laid| return fitted_break(&laid, .pair);

    const parted = joined == value.last and annotation.whole and !annotation.forced;
    if (parted) return fitted_break(&annotation.laid_flat(emitter), .pair);
    return fitted_break(&wrapped, .bare);
}

fn fitted_break(laid: *const Laid, value: ?Fit) Break {
    assert(laid.column > 0);
    assert(laid.column < std.math.maxInt(u32));

    return .{
        .column = laid.column,
        .line_at = laid.line_at,
        .split_at = laid.split_at,
        .value = value,
    };
}

fn flat_reach(emitter: *const Emitter, value: *const Value) u32 {
    assert(value.first <= value.last);
    assert(value.last < emitter.tokens.len);

    const run: Run = .{ .first = value.first, .last = value.last };
    const joined = concat.joined_end(emitter, run) == value.last;
    const opening = if (joined) null else spread_opening(emitter, run);
    const spread: Run = .{ .first = run.first, .last = opening orelse run.last };
    const riding = if (opening) |held|
        onset.rider_columns(emitter, held) + floated_columns(emitter, value)
    else
        value.noted;

    const width = riding + if (joined)
        elided.joined_columns(emitter, run)
    else
        emitter.measured(spread);

    assert(width > 0);

    return width;
}

fn spread_opening(emitter: *const Emitter, run: Run) ?u32 {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    var scan = run.first;

    for (run.first..run.last + 1) |_| {
        if (scan > run.last) break;

        const opening = bracket_from(emitter, .{ .first = scan, .last = run.last }) orelse break;
        const closing = emitter.closed_at(opening) orelse break;
        if (spreads(emitter, .{ .close_at = closing, .open_at = opening })) return opening;

        scan = closing + 1;
    }

    return null;
}

fn holds_flat(emitter: *const Emitter, options: struct { column: u32, equal_at: u32 }) bool {
    assert(assigns(emitter, options.equal_at));
    assert(options.column < std.math.maxInt(u32));

    const operand = operand_of(emitter, options.equal_at) orelse return false;
    if (forces_break(emitter, .{ .end = operand.last + 1, .start = operand.first })) return false;

    const width = emitter.measured(.{ .first = operand.first, .last = operand.last });
    return options.column + width + operand.noted <= emitter.line_width;
}

fn fit_flat(emitter: *const Emitter, value: *const Value) Fit {
    assert(value.first <= value.last);
    assert(value.last < emitter.tokens.len);

    const opening = bracket_from(emitter, .{ .first = value.first, .last = value.last });
    return if (opening == null) .flat else .bare;
}

fn fit_of(emitter: *const Emitter, value: *const Value, column: u32) Fit {
    assert(value.first <= value.last);
    assert(column < std.math.maxInt(u32));

    if (value.shape == .fixed) return .bare;

    const limit = emitter.line_width;
    const value_run: Run = .{ .first = value.first, .last = value.last };
    if (slice.interrupts(emitter, value_run)) return .bare;

    if (concat.joined_end(emitter, value_run) == value.last) {
        const joined = elided.joined_columns(emitter, value_run);
        if (column + joined + value.noted <= limit) return .flat;
        if (column + paren_columns > limit) return .bare;
        return .pair;
    }

    const flat = emitter.indent * emitter.indent_width;
    const nested = flat + emitter.indent_width;
    const floated = floated_columns(emitter, value);
    const trailing = value.noted -| floated;
    const closing = if (value.shape == .atom) 0 else trailing;

    if (lines_fit(emitter, value, .{
        .column = column + floated,
        .noted = trailing,
        .resumed = flat,
    })) return fit_flat(emitter, value);

    if (column + paren_columns > limit) return .bare;
    if (flat + paren_columns + closing > limit) return .bare;

    if (lines_fit(emitter, value, .{
        .column = nested + floated,
        .noted = trailing - closing,
        .resumed = nested,
    })) return .pair;

    return .bare;
}

fn floated_columns(emitter: *const Emitter, value: *const Value) u32 {
    assert(value.first <= value.last);
    assert(value.last < emitter.tokens.len);

    return suffix.floated_columns(emitter, .{ .end = value.last + 1, .start = value.first });
}

fn lines_fit(emitter: *const Emitter, value: *const Value, margins: Margins) bool {
    assert(value.first <= value.last);
    assert(margins.resumed <= margins.column);
    assert(margins.noted <= value.noted);

    var scan = value.first;
    var width = margins.column;

    for (value.first..value.last + 1) |_| {
        const opening = bracket_from(emitter, .{ .first = scan, .last = value.last }) orelse {
            const total = width + emitter.measured(.{
                .first = scan,
                .last = value.last,
            }) + margins.noted;

            return total <= emitter.line_width;
        };

        const riding = onset.rider_columns(emitter, opening);
        width += emitter.measured(.{ .first = scan, .last = opening }) + riding;

        if (width > emitter.line_width) return false;

        scan = emitter.closed_at(opening) orelse return false;
        width = margins.resumed;
    }

    return true;
}

fn reach_of(emitter: *const Emitter, value: *const Value) u32 {
    assert(value.first <= value.last);
    assert(value.last < emitter.tokens.len);

    const value_run: Run = .{ .first = value.first, .last = value.last };

    if (concat.joined_end(emitter, value_run) == value.last) return paren_columns;

    const opening = bracket_from(emitter, value_run);
    const awaited = if (opening) |held| fitted_reach(emitter, held, value) else null;
    if (awaited) |width| return width;

    const reached = opening orelse value.last;

    const trailing = if (opening) |held|
        onset.rider_columns(emitter, held) + floated_columns(emitter, value)
    else
        value.noted;

    assert(reached <= value.last);

    return emitter.measured(.{ .first = value.first, .last = reached }) + trailing;
}

fn fitted_reach(emitter: *const Emitter, opening: u32, value: *const Value) ?u32 {
    assert(value.first <= opening);
    assert(opening <= value.last);

    if (emitter.raw[opening] != .paren_open) return null;
    if (emitter.closed_at(opening) != value.last) return null;

    const await_at = emitter.prior_token_before(opening) orelse return null;
    if (await_at < value.first) return null;
    if (emitter.raw[await_at] != .await_keyword) return null;

    const part = part_of(emitter, .{ .end = value.last + 1, .start = opening });
    if (!bare_primary(emitter, .{ .first = part.first, .last = part.last })) return null;

    const head = emitter.measured(.{ .first = value.first, .last = await_at }) + blank_columns;

    const width = head + emitter.measured(.{
        .first = part.first,
        .last = part.last,
    }) + value.noted;

    assert(width > head);

    return width;
}

pub fn fitted(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    const value: Value = .{ .first = run.first, .last = run.last, .noted = 0, .shape = .fixed };
    const opening = bracket_from(emitter, run) orelse return false;
    return fitted_reach(emitter, opening, &value) != null;
}

pub fn awaited_pairs(emitter: *const Emitter, brackets: Brackets) ?u32 {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.open_at] == .paren_open);

    const part = part_of(emitter, .{ .end = brackets.close_at + 1, .start = brackets.open_at });
    if (part.pairs == 0) return null;
    if (!bare_primary(emitter, .{ .first = part.first, .last = part.last })) return null;

    assert(part.first > brackets.open_at);

    return part.pairs;
}

pub fn resumed_column(emitter: *const Emitter, operator: u32) ?u32 {
    assert(operator < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.depth > 0) return null;
    if (emitter.marks.lambdas.active()) return null;
    if (!assigns(emitter, operator)) return null;

    const found = breaks(emitter, operator) orelse return null;
    if (!resumes(emitter, &found)) return null;

    assert(found.column > 0);

    return found.column;
}

pub fn settled_column(emitter: *const Emitter, equal_at: u32) ?u32 {
    assert(equal_at < emitter.tokens.len);
    assert(assigns(emitter, equal_at));

    const found = breaks(emitter, equal_at) orelse return null;
    return if (resumes(emitter, &found)) found.column else null;
}

pub fn value_column(emitter: *const Emitter, operator: u32) ?u32 {
    assert(operator < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.depth > 0) return null;
    if (emitter.marks.lambdas.active()) return null;
    if (!assigns(emitter, operator)) return null;

    const found = breaks(emitter, operator) orelse return null;

    assert(found.column > 0);

    return found.column;
}

fn bare_primary(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    const head = emitter.raw[run.first];
    const named = head == .identifier or is_string_start(head);
    const end = if (head == .f_string_start) emitter.format_end(run.first) else run.first;
    if (end == run.last) return named or is_number(head);
    if (!named) return false;

    var scan = end;

    for (end..run.last + 1) |_| {
        const dot = emitter.next_token(.{ .end = run.last + 1, .start = scan }) orelse return false;
        if (emitter.raw[dot] != .dot) return false;

        const name = emitter.next_token(.{ .end = run.last + 1, .start = dot }) orelse return false;
        if (emitter.raw[name] != .identifier) return false;
        if (name == run.last) return true;

        scan = name;
    }

    return false;
}

fn value_of(emitter: *const Emitter, equal_at: u32) ?Value {
    assert(equal_at < emitter.tokens.len);
    assert(assigns(emitter, equal_at));

    const operand = operand_of(emitter, equal_at) orelse return null;
    const run: Run = .{ .first = operand.first, .last = operand.last };
    if (commented(emitter, run)) return null;

    return .{
        .first = operand.first,
        .last = operand.last,
        .noted = operand.noted,
        .shape = shape_of(emitter, run) orelse return null,
    };
}

fn operand_of(emitter: *const Emitter, equal_at: u32) ?Operand {
    assert(equal_at < emitter.tokens.len);
    assert(assigns(emitter, equal_at));

    const end = value_end(emitter, equal_at) orelse return null;
    var first = emitter.next_token(.{ .end = end, .start = equal_at }) orelse return null;
    var last = emitter.prior_token(.{ .end = end, .start = equal_at }) orelse return null;

    for (0..bracket_depth_max) |_| {
        if (!encloses(emitter, .{ .first = first, .last = last })) break;
        if (emitter.binds(first)) break;

        first = emitter.next_token(.{ .end = last, .start = first }) orelse return null;
        last = emitter.prior_token(.{ .end = last, .start = first }) orelse first;
    }

    const trailed = end < emitter.tokens.len and emitter.raw[end] == .comment;

    return .{
        .first = first,
        .last = last,
        .noted = if (trailed) Comment.at(emitter, end).columns() else 0,
    };
}

fn value_end(emitter: *const Emitter, equal_at: u32) ?u32 {
    assert(equal_at < emitter.tokens.len);
    assert(assigns(emitter, equal_at));

    const count: u32 = @intCast(emitter.tokens.len);
    var depth: u32 = 0;
    var pending: u32 = 0;

    for (equal_at + 1..count) |position| {
        const kind = emitter.raw[position];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;

        const chained = kind == .equal and pending == 0;
        if (chained) return null;

        if (kind == .lambda_keyword) pending += 1;
        if (kind == .colon) pending -|= 1;

        const ended = ends_line(kind) or kind == .comment;
        if (!ended) continue;

        assert(position < count);

        return @intCast(position);
    }

    return count;
}

fn shape_of(emitter: *const Emitter, run: Run) ?Shape {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    const kind = emitter.raw[run.first];
    if (kind == .yield_keyword) return yielded(emitter, run);
    if (concat.joined_end(emitter, run) == run.last) return .prefixed;
    if (multiline(emitter, run)) return null;
    if (onset.multiline_head(emitter, .{ .end = run.last + 1, .start = run.first })) return null;
    if (is_open(kind)) return .fixed;

    var operand = run.first;

    for (run.first..run.last) |_| {
        const prefix = is_unary(emitter.raw[operand]) or emitter.raw[operand] == .await_keyword;
        if (!prefix) break;

        operand = emitter.next_token(.{ .end = run.last + 1, .start = operand }) orelse return null;
    }

    if (operand != run.first) {
        if (is_open(emitter.raw[operand])) return .fixed;
        return .prefixed;
    }

    if (kind == .ellipsis) return .prefixed;

    const end = if (kind == .f_string_start) emitter.format_end(run.first) else run.first;
    if (end == run.last) return .atom;
    return .trailed;
}

fn multiline(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    if (emitter.raw[run.first] == .lambda_keyword) return true;

    const callee_end = concat.callee_joins(emitter, run);
    const from = if (callee_end) |end| end + 1 else run.first;
    const split = emitter.splits_from(.{ .end = run.last + 1, .start = from });
    const chained = split.found == priority_dot and split.count > 1;
    if (split.found > priority_dot) return true;
    if (chained) return true;

    var depth: u32 = 0;

    for (emitter.raw[run.first .. run.last + 1], run.first..) |kind, index| {
        if (is_close(kind)) depth -|= 1;

        if (depth == 0) {
            const position: u32 = @intCast(index);
            const end = if (kind == .f_string_start) emitter.format_end(position) else position;
            const start = emitter.tokens[position].offset;
            const bytes = emitter.source[start..emitter.tokens[end].end()];
            if (std.mem.findScalar(u8, bytes, '\n') != null) return true;
        }

        if (is_open(kind)) depth += 1;
    }

    return false;
}

fn yielded(emitter: *const Emitter, run: Run) ?Shape {
    assert(run.first <= run.last);
    assert(emitter.raw[run.first] == .yield_keyword);

    var operand = emitter.next_token(.{
        .end = run.last + 1,
        .start = run.first,
    }) orelse return .fixed;

    if (emitter.raw[operand] == .from_keyword) {
        operand = emitter.next_token(.{ .end = run.last + 1, .start = operand }) orelse return null;
    }

    if (emitter.raw[operand] == .comment) return null;

    const inner: Run = .{ .first = operand, .last = run.last };
    if (encloses(emitter, inner)) return .fixed;

    if (emitter.raw[operand] == .lambda_keyword) {
        if (onset.lambda_omits(emitter, .{ .end = run.last + 1, .start = operand })) return .fixed;
    }

    if (multiline(emitter, inner)) return null;
    if (onset.multiline_head(emitter, .{ .end = run.last + 1, .start = operand })) return null;
    return .fixed;
}

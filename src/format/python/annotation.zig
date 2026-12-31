const std = @import("std");
const assert = std.debug.assert;
const Emitter = @import("../python.zig").Emitter;
const Range = @import("../python.zig").Range;
const Run = @import("../python.zig").Run;
const bracket_from = @import("head.zig").bracket_from;
const ends_operand = @import("../python.zig").ends_operand;
const forces_break = @import("head.zig").forces_break;
const is_close = @import("../python.zig").is_close;
const is_unary = @import("../python.zig").is_unary;
const onset = @import("onset.zig");
const part_of = @import("head.zig").part_of;
const power = @import("power.zig");
const priority_dot = @import("../python.zig").priority_dot;
const slice = @import("slice.zig");
const spreads = @import("head.zig").spreads;

pub const Annotation = struct {
    column: u32,
    forced: bool,
    line_at: u32,
    run: Run,
    whole: bool,

    pub fn of(emitter: *const Emitter, run: Run, line: Line) Annotation {
        assert(run.first <= run.last);
        assert(line.at < run.first);
        assert(line.column < std.math.maxInt(u32));

        const whole = !omits(emitter, run);

        return .{
            .column = line.column,
            .forced = whole and forces_break(emitter, .{ .end = run.last + 1, .start = run.first }),
            .line_at = line.at,
            .run = run,
            .whole = whole,
        };
    }

    pub fn laid(annotation: *const Annotation, emitter: *const Emitter, tail: u32) ?Laid {
        assert(annotation.run.first <= annotation.run.last);
        assert(tail < std.math.maxInt(u32));

        if (!annotation.whole) return annotation.laid_open(emitter, tail);
        if (annotation.forced) return null;

        const flat = annotation.laid_flat(emitter);
        if (flat.column + tail > emitter.line_width) return null;
        return flat;
    }

    pub fn laid_flat(annotation: *const Annotation, emitter: *const Emitter) Laid {
        assert(annotation.whole);
        assert(annotation.run.last < emitter.tokens.len);

        return .{
            .column = annotation.column + emitter.measured(annotation.run) + operator_columns,
            .line_at = annotation.line_at,
            .split_at = null,
        };
    }

    fn laid_open(annotation: *const Annotation, emitter: *const Emitter, tail: u32) ?Laid {
        assert(!annotation.whole);
        assert(annotation.run.last < emitter.tokens.len);
        assert(tail < std.math.maxInt(u32));

        const flat = emitter.indent * emitter.indent_width;
        const last = annotation.run.last;
        const limit = emitter.line_width;
        var opening = bracket_from(emitter, annotation.run) orelse return null;
        var column = annotation.column;
        var line_at = annotation.line_at;
        var start = annotation.run.first;
        const head = emitter.measured(.{ .first = start, .last = opening });
        if (column + head + onset.rider_columns(emitter, opening) > limit) return null;

        for (annotation.run.first..last + 1) |_| {
            const closing = emitter.closed_at(opening) orelse return null;

            const next = if (closing == last)
                null
            else
                bracket_from(emitter, .{ .first = closing + 1, .last = last });

            const through = next orelse last;

            const trailing = if (next) |held|
                onset.rider_columns(emitter, held)
            else
                operator_columns + tail;

            const rest = flat + emitter.measured(.{ .first = closing, .last = through });
            if (rest + trailing > limit) return null;

            const width = column + emitter.measured(.{ .first = start, .last = through });
            const forced = spreads(emitter, .{ .close_at = closing, .open_at = opening });
            const broken = forced or width + trailing > limit;

            if (broken) {
                column = flat;
                line_at = closing;
                start = closing;
            }

            opening = next orelse return .{
                .column = if (broken) rest + operator_columns else width + operator_columns,
                .line_at = line_at,
                .split_at = if (broken) closing else null,
            };
        }

        return null;
    }
};

pub const Laid = struct {
    column: u32,
    line_at: u32,
    split_at: ?u32,
};

pub const Line = struct {
    at: u32,
    column: u32,
};

pub const operator_columns: u32 = " = ".len;

pub fn parenthesizable(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    const range: Range = .{ .end = run.last + 1, .start = run.first };
    if (emitter.splits_from(range).found > priority_dot) return true;
    if (!is_unary(emitter.raw[run.first])) return false;
    return splittable(emitter, run);
}

fn splittable(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    const end = run.last + 1;
    var operand = run.first;

    for (run.first..end) |_| {
        if (!is_unary(emitter.raw[operand])) break;

        operand = emitter.next_token(.{ .end = end, .start = operand }) orelse return false;
    }

    const part = part_of(emitter, .{ .end = end, .start = operand });
    if (bracket_from(emitter, .{ .first = part.first, .last = part.last }) != null) return true;

    const split = emitter.splits_from(.{ .end = part.last + 1, .start = part.first });
    return split.found > priority_dot;
}

fn omits(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    const range: Range = .{ .end = run.last + 1, .start = run.first };
    const split = emitter.splits_from(range);
    if (split.count > 1) return false;
    if (slice.suffix_bounded(emitter, range)) return false;

    const inverted = emitter.raw[run.first] == .tilde;
    const loose = split.found <= priority_dot and !inverted;
    if (loose) return bracket_from(emitter, run) != null;

    if (onset.parenthesized_first(emitter, range)) return true;
    return parenthesized_last(emitter, run);
}

fn parenthesized_last(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    const kind = emitter.raw[run.last];
    if (!is_close(kind)) return false;

    const opening = emitter.opened_at(run.last) orelse return false;
    if (opening < run.first) return false;
    if (!emitter.filled(.{ .ceiling = run.last + 1, .position = opening })) return false;
    if (kind == .brace_close) return true;

    const prior = if (opening == run.first) null else emitter.prior_token_before(opening);
    const called = if (prior) |held| ends_operand(emitter.raw[held]) else false;
    if (kind == .bracket_close) return !called;
    if (called) return true;
    return !power.subscript_parenthesized(emitter, .{ .close_at = run.last, .open_at = opening });
}

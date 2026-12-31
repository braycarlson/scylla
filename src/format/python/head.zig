const std = @import("std");
const assert = std.debug.assert;
const Annotation = annotation.Annotation;
const Brackets = @import("../python.zig").Brackets;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const Measure = @import("../python.zig").Measure;
const Range = @import("../python.zig").Range;
const Run = @import("../python.zig").Run;
const annotation = @import("annotation.zig");
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const concat = @import("concat.zig");
const ends_operand = @import("../python.zig").ends_operand;
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const is_string_start = @import("../python.zig").is_string_start;
const is_unary = @import("../python.zig").is_unary;
const kind_joined = @import("kinds.zig").kind_joined;
const priority_comma = @import("../python.zig").priority_comma;

pub const Bounds = struct {
    equal_at: u32,
    floor: u32,
};

pub const Target = struct {
    annotation: ?Annotation,
    broken: bool,
    column: u32,
    line_at: u32,
    owned: bool,
    rightward: bool,
    split: ?Split,
};

pub const Split = struct {
    close_at: u32,
    column: u32,
};

const Spread = struct {
    dropped: u32,
    end: u32,
    floor: u32,
    reserved: u32,
    run: Run,
};

const Part = struct {
    first: u32,
    last: u32,
    pairs: u32,
};

const PairCount = struct {
    end: u32,
    pairs: u32,
    start: u32,
};

const Settle = struct {
    added: u32,
    position: u32,
};

const Unit = struct {
    close_at: u32,
    forced: bool,
    lead: u32,
    owned: bool,
    spare: u32,
};

const Head = struct {
    annotation: ?Annotation,
    base_at: u32,
    broken: bool,
    emitter: *const Emitter,
    equal_at: u32,
    lead: u32,
    measure: Measure,
    spare: u32,
    unit: ?Unit,

    fn enter(head: *Head, operator: ?u32, range: Range) void {
        if (operator) |held| assert(held < range.start);
        assert(range.start < range.end);
        assert(range.end <= head.equal_at);

        const emitter = head.emitter;

        head.broken = false;

        if (head.unit) |*unit| unit.owned = false;

        const held_at = operator orelse return head.enter_first(range);
        const part = part_of(emitter, range);
        const run: Run = .{ .first = part.first, .last = part.last };
        const counted: PairCount = .{ .end = range.end, .pairs = part.pairs, .start = range.start };
        const annotated = emitter.raw[held_at] == .colon;
        if (annotated) return head.enter_annotation(held_at, run, counted);

        if (parenthesizable(emitter, run)) {
            head.settle(.{ .added = opening_columns, .position = held_at });

            if (singular(emitter, range)) head.lead += pair_columns;

            return head.pair(counted);
        }

        head.spares(part.pairs);
        head.brackets(run);
        head.spares(part.pairs);
    }

    fn enter_annotation(head: *Head, held_at: u32, run: Run, counted: PairCount) void {
        assert(held_at < run.first);
        assert(run.first <= run.last);
        assert(counted.start <= run.first);

        const emitter = head.emitter;
        const awaited = emitter.raw[run.first] == .await_keyword and
            emitter.primary_between(.{ .from = run.first + 1, .to = run.last + 1 });
        if (awaited) return head.enter_awaited(held_at, counted);

        if (annotation.parenthesizable(emitter, run)) {
            head.settle(.{ .added = opening_columns, .position = held_at });

            const width = head.lead + head.measured_to(held_at) + spacer_columns;
            const column = head.indented() + width - head.spare;

            head.annotation = .of(emitter, run, .{ .at = head.base_at, .column = column });

            return head.pair(counted);
        }

        head.spares(counted.pairs);
        head.brackets(run);
        head.spares(counted.pairs);

        if (!is_unary(emitter.raw[run.first])) return;
        if (head.unit) |*unit| unit.owned = false;
    }

    fn enter_awaited(head: *Head, held_at: u32, counted: PairCount) void {
        assert(held_at < counted.start);
        assert(counted.start < counted.end);

        const range: Range = .{ .end = counted.end, .start = counted.start };
        const close_at = head.emitter.prior_token(range) orelse counted.start;

        if (counted.pairs == 0) {
            head.lead += pair_columns;
        } else {
            head.spare += (counted.pairs - 1) * pair_columns;
        }

        head.settle(.{ .added = opening_columns, .position = held_at });

        head.unit = .{
            .close_at = close_at,
            .forced = false,
            .lead = closing_columns,
            .owned = false,
            .spare = 0,
        };
    }

    fn enter_first(head: *Head, range: Range) void {
        assert(range.start < range.end);
        assert(range.end <= head.equal_at);

        const emitter = head.emitter;
        const last = emitter.prior_token(range) orelse range.start;
        const run: Run = .{ .first = range.start, .last = last };
        if (!listed(emitter, run)) return head.brackets(run);
        if (singular(emitter, range)) head.lead += pair_columns;

        head.pair(.{ .end = range.end, .pairs = 0, .start = range.start });
    }

    fn brackets(head: *Head, run: Run) void {
        assert(run.first <= run.last);
        assert(run.last < head.equal_at);

        var scan = run.first;

        for (run.first..run.last + 1) |_| {
            if (scan > run.last) break;

            const span: Run = .{ .first = scan, .last = run.last };
            const opening = bracket_from(head.emitter, span) orelse break;
            const closing = head.emitter.closed_at(opening) orelse break;

            head.settle(.{ .added = 0, .position = opening });

            head.unit = .{
                .close_at = closing,
                .forced = spreads(head.emitter, .{ .close_at = closing, .open_at = opening }),
                .lead = 0,
                .owned = true,
                .spare = 0,
            };

            scan = closing + 1;
        }
    }

    fn pair(head: *Head, counted: PairCount) void {
        assert(counted.start <= counted.end);
        assert(counted.end <= head.equal_at);
        assert(counted.pairs <= bracket_depth_max);

        const emitter = head.emitter;
        const range: Range = .{ .end = counted.end, .start = counted.start };
        const forced = forces_break(emitter, range) or tuple_spreads(emitter, range);

        head.spare += counted.pairs * pair_columns;

        head.unit = .{
            .close_at = counted.end,
            .forced = forced,
            .lead = closing_columns,
            .owned = true,
            .spare = 0,
        };
    }

    fn part_end(head: *const Head, first: u32) ?u32 {
        assert(first < head.equal_at);
        assert(head.equal_at < head.emitter.tokens.len);

        var depth: u32 = 0;

        for (first..head.equal_at + 1) |index| {
            const position: u32 = @intCast(index);
            const kind = head.emitter.raw[position];

            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -|= 1;
            if (depth > 0) continue;
            if (kind == .comment) return null;

            const ended = position == head.equal_at or kind == .colon or kind == .equal;
            if (!ended) continue;

            assert(position <= head.equal_at);

            return position;
        }

        return null;
    }

    fn settle(head: *Head, target_point: Settle) void {
        assert(target_point.position >= head.base_at);
        assert(target_point.position < head.equal_at);
        assert(target_point.added <= opening_columns);

        const unit = head.unit orelse return;
        const width = head.lead + head.measured_to(target_point.position) + target_point.added;
        const overlong = head.indented() + width - head.spare > head.emitter.line_width;
        const breaks = unit.forced or overlong;
        if (!breaks) return;

        head.base_at = unit.close_at;
        head.measure = .{ .held = null, .scan = unit.close_at, .width = 0 };
        head.broken = unit.owned;
        head.lead = unit.lead;
        head.spare = unit.spare;
    }

    fn measured_to(head: *Head, position: u32) u32 {
        assert(position >= head.base_at);
        assert(position < head.emitter.tokens.len);

        if (head.measure.scan > position + 1) return head.emitter.measured(.{
            .first = head.base_at,
            .last = position,
        });

        head.emitter.measure_through(&head.measure, position);

        assert(head.measure.scan > position);

        return head.measure.width;
    }

    fn spares(head: *Head, count: u32) void {
        assert(count <= bracket_depth_max);
        assert(head.base_at < head.equal_at);

        head.spare += count;

        if (head.unit) |*unit| unit.spare += count;
    }

    fn indented(head: *const Head) u32 {
        assert(head.emitter.indent_width > 0);
        assert(head.emitter.indent <= bracket_depth_max);

        return head.emitter.indent * head.emitter.indent_width;
    }

    fn target(head: *const Head, rightward: bool) Target {
        assert(head.base_at < head.equal_at);
        assert(head.equal_at < head.emitter.tokens.len);

        const width = head.emitter.measured(.{
            .first = head.base_at,
            .last = head.equal_at,
        }) + spacer_columns;

        const column = head.indented() + head.lead + width - head.spare;

        const unit = head.unit orelse return .{
            .annotation = head.annotation,
            .broken = false,
            .column = column,
            .line_at = head.base_at,
            .owned = false,
            .rightward = rightward,
            .split = null,
        };

        const tail = head.emitter.measured(.{
            .first = unit.close_at,
            .last = head.equal_at,
        }) + spacer_columns;

        const resumed = head.indented() + unit.lead + tail - unit.spare;

        return .{
            .annotation = head.annotation,
            .broken = head.broken or (unit.forced and unit.owned),
            .column = if (unit.forced) resumed else column,
            .line_at = if (unit.forced) unit.close_at else head.base_at,
            .owned = unit.owned,
            .rightward = rightward,
            .split = .{ .close_at = unit.close_at, .column = resumed },
        };
    }
};

const closing_columns: u32 = ") ".len;
const opening_columns: u32 = " (".len;
const pair_columns: u32 = "()".len;
const spacer_columns: u32 = " ".len;

pub fn target_of(emitter: *const Emitter, bounds: Bounds) ?Target {
    assert(bounds.floor < bounds.equal_at);
    assert(bounds.equal_at < emitter.tokens.len);

    var head: Head = .{
        .annotation = null,
        .base_at = bounds.floor,
        .broken = false,
        .emitter = emitter,
        .equal_at = bounds.equal_at,
        .lead = 0,
        .measure = .{ .held = null, .scan = bounds.floor, .width = 0 },
        .spare = 0,
        .unit = null,
    };

    var first = bounds.floor;
    var operator: ?u32 = null;

    for (bounds.floor..bounds.equal_at) |_| {
        const end = head.part_end(first) orelse return null;

        head.enter(operator, .{ .end = end, .start = first });

        if (end == bounds.equal_at) return head.target(is_rightward(&head, operator, first));

        operator = end;
        first = emitter.next_token(.{ .end = bounds.equal_at, .start = end }) orelse return null;
    }

    return null;
}

fn is_rightward(head: *const Head, operator: ?u32, first: u32) bool {
    assert(first < head.equal_at);
    if (operator) |held_at| assert(held_at < first);

    const emitter = head.emitter;

    if (operator) |held_at| {
        if (emitter.raw[held_at] == .equal) return true;

        const unit = head.unit orelse return false;
        return unit.owned;
    }

    const last = emitter.prior_token(.{ .end = head.equal_at, .start = first }) orelse first;
    const run: Run = .{ .first = first, .last = last };
    if (listed(emitter, run)) return true;
    if (encloses(emitter, run)) return false;
    return is_close(emitter.raw[last]);
}

pub fn part_of(emitter: *const Emitter, range: Range) Part {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    var part: Part = .{
        .first = range.start,
        .last = emitter.prior_token(range) orelse range.start,
        .pairs = 0,
    };

    for (0..bracket_depth_max) |_| {
        if (!encloses(emitter, .{ .first = part.first, .last = part.last })) break;

        const inner = emitter.next_token(.{ .end = part.last, .start = part.first }) orelse break;
        const last = emitter.prior_token(.{ .end = part.last, .start = part.first }) orelse break;

        part.pairs += @intFromBool(!emitter.drops(part.first));
        part.first = inner;
        part.last = last;
    }

    assert(part.first <= part.last);

    return part;
}

pub fn parenthesizable(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    if (listed(emitter, run)) return true;

    for (emitter.raw[run.first .. run.last + 1]) |kind| {
        if (is_open(kind)) return false;
    }

    return true;
}

pub fn commented(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    if (emitter.raw[run.first] == .comment) return true;

    var depth: u32 = 0;

    for (emitter.raw[run.first .. run.last + 1]) |kind| {
        const noted = depth == 0 and kind == .comment;
        if (noted) return true;

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
    }

    return false;
}

fn listed(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    var depth: u32 = 0;

    for (emitter.raw[run.first .. run.last + 1]) |kind| {
        const separates = depth == 0 and kind == .comma;
        if (separates) return true;

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
    }

    return false;
}

pub fn encloses(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    if (emitter.raw[run.first] != .paren_open) return false;
    if (emitter.closed_at(run.first) != run.last) return false;

    const inner = emitter.next_token(.{ .end = run.last, .start = run.first }) orelse return false;
    const inner_range: Range = .{ .end = run.last, .start = inner };
    if (emitter.priority_between(inner_range) >= priority_comma) return false;
    if (commented(emitter, .{ .first = inner, .last = run.last - 1 })) return false;

    var depth: u32 = 0;

    for (emitter.raw[inner..run.last]) |kind| {
        const named = depth == 0 and kind == .colon_equal;
        if (named) return false;

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
    }

    return true;
}

pub fn forces_break(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    const held = emitter.raw[range.start..range.end];
    if (std.mem.findScalar(Kind, held, .comment) != null) return true;
    return expands(emitter, range);
}

pub fn expands(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    var formatted: u32 = 0;

    for (range.start..range.end) |index| {
        const position: u32 = @intCast(index);
        const kind = emitter.raw[position];

        if (is_layout(kind)) continue;
        if (kind == .f_string_end) formatted -|= 1;

        if (formatted == 0) {
            if (parts_expand(emitter, position)) return true;
            if (magic_expands(emitter, position)) return true;
        }

        if (kind == .f_string_start) formatted += 1;

        const bytes = emitter.tokens[position].text(emitter.source);
        if (std.mem.findScalar(u8, bytes, '\n') != null) return true;
    }

    return false;
}

pub fn magic_expands(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (!emitter.magic_trailing_comma) return false;
    if (!is_open(emitter.raw[position])) return false;

    const prior = emitter.part_before(position) orelse return emitter.magic_of(position, false);
    const softened = emitter.heads_softly(prior);
    return emitter.magic_of(position, !softened and ends_operand(emitter.raw[prior]));
}

fn parts_expand(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (!is_string_start(emitter.raw[position])) return false;

    if (emitter.prior_token_before(position)) |prior| {
        if (kind_joined(emitter.raw[prior])) return false;
    }

    const end = emitter.concat_end(position) orelse return false;
    const run: Run = .{ .first = position, .last = end };
    if (!concat.parts_broken(emitter, run)) return false;
    return concat.joined_end(emitter, run) == null;
}

fn singular(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    if (!emitter.tupled_line(.{ .from = range.start, .stop = range.end })) return false;
    return !emitter.listed_line(.{ .from = range.start, .stop = range.end });
}

fn tuple_spreads(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    if (!emitter.magic_trailing_comma) return false;
    if (!emitter.tupled_line(.{ .from = range.start, .stop = range.end })) return false;
    return emitter.listed_line(.{ .from = range.start, .stop = range.end });
}

pub fn spreads(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(is_open(emitter.raw[brackets.open_at]));

    return forces_break(emitter, .{ .end = brackets.close_at, .start = brackets.open_at });
}

pub fn spread_column(emitter: *const Emitter, spread: *const Spread) ?u32 {
    assert(spread.floor <= spread.run.first);
    assert(spread.run.last <= spread.end);
    assert(spread.dropped <= pair_columns);
    assert(spread.reserved < std.math.maxInt(u32));

    const flat = emitter.indent * emitter.indent_width;
    var base = spread.floor;
    var dropped = spread.dropped;
    var opened = bracket_kept(emitter, spread.run);

    for (spread.run.first..spread.run.last + 1) |_| {
        const opening = opened orelse break;
        const closing = emitter.closed_at(opening) orelse return null;
        const rest: Run = .{ .first = closing + 1, .last = spread.run.last };

        opened = if (rest.first <= rest.last) bracket_kept(emitter, rest) else null;

        const stop = opened orelse spread.end;
        const reserved = if (opened == null) spread.reserved else 0;
        const reached = emitter.measured(.{ .first = base, .last = stop }) + reserved;
        const overflows = flat + reached - dropped > emitter.line_width;
        const breaks = overflows or
            spreads(emitter, .{ .close_at = closing, .open_at = opening });

        if (breaks) {
            base = closing;
            dropped = spread.dropped / 2;
        }
    }

    if (base == spread.floor) return null;

    const column = flat + emitter.measured(.{ .first = base, .last = spread.end }) - dropped;

    assert(column >= flat);

    return column;
}

fn bracket_kept(emitter: *const Emitter, run: Run) ?u32 {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    var scan = run.first;

    for (run.first..run.last + 1) |_| {
        const opening = bracket_from(emitter, .{ .first = scan, .last = run.last }) orelse {
            return null;
        };

        if (!emitter.drops(opening)) return opening;
        if (opening == run.last) return null;

        scan = opening + 1;
    }

    return null;
}

pub fn bracket_from(emitter: *const Emitter, run: Run) ?u32 {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    var scan = run.first;

    for (run.first..run.last + 1) |_| {
        if (scan > run.last) break;

        const kind = emitter.raw[scan];

        if (kind == .f_string_start) {
            scan = emitter.format_end(scan) + 1;

            continue;
        }

        if (is_open(kind)) {
            const inner = emitter.next_token(.{
                .end = run.last + 1,
                .start = scan,
            }) orelse return null;

            if (!is_close(emitter.raw[inner])) {
                assert(scan >= run.first);
                assert(scan <= run.last);

                return scan;
            }
        }

        scan += 1;
    }

    return null;
}

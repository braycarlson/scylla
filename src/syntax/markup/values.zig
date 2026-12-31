const std = @import("std");
const assert = std.debug.assert;
const Decisions = @import("decisions.zig").Decisions;
const Guard = @import("decisions.zig").Guard;
const VariableSet = @import("decisions.zig").VariableSet;
const Random = @import("../../testing/random.zig");

pub const Bound = struct {
    inclusive: bool,
    value: f64,
};

pub const Interval = struct {
    high: f64 = std.math.inf(f64),
    high_open: bool = false,
    integral: bool = false,
    low: f64 = -std.math.inf(f64),
    low_open: bool = false,

    pub fn point(value: f64) Interval {
        assert(!std.math.isNan(value));

        return .{ .high = value, .low = value };
    }

    fn above(interval: *const Interval, bound: *const Bound) Interval {
        assert(interval.low <= interval.high);
        assert(!std.math.isNan(bound.value));

        var held = interval.*;

        if (interval.integral) {
            const floor = @floor(bound.value);
            const low = if (bound.inclusive) floor + 1 else @ceil(bound.value);

            held.low = @max(held.low, low);

            return held;
        }

        const tighter = bound.value > held.low or
            (bound.value == held.low and bound.inclusive);

        if (tighter) {
            held.low = bound.value;
            held.low_open = bound.inclusive;
        }

        return held;
    }

    fn below(interval: *const Interval, bound: *const Bound) Interval {
        assert(interval.low <= interval.high);
        assert(!std.math.isNan(bound.value));

        var held = interval.*;

        if (interval.integral) {
            const ceiling = @ceil(bound.value);
            const high = if (bound.inclusive) @floor(bound.value) else ceiling - 1;

            held.high = @min(held.high, high);

            return held;
        }

        const tighter = bound.value < held.high or
            (bound.value == held.high and !bound.inclusive);

        if (tighter) {
            held.high = bound.value;
            held.high_open = !bound.inclusive;
        }

        return held;
    }

    fn holds(interval: *const Interval, value: f64) bool {
        assert(!std.math.isNan(value));
        if (interval.integral) assert(!interval.low_open);

        if (interval.integral) {
            if (@floor(value) != value) return false;
        }

        if (value < interval.low) return false;
        if (value > interval.high) return false;

        const under = value == interval.low and interval.low_open;
        if (under) return false;

        const over = value == interval.high and interval.high_open;
        if (over) return false;
        return true;
    }

    fn is_empty(interval: *const Interval) bool {
        if (interval.low > interval.high) return true;
        if (interval.low < interval.high) return false;
        return interval.low_open or interval.high_open;
    }

    fn is_point(interval: *const Interval, value: f64) bool {
        assert(!std.math.isNan(value));
        assert(!interval.is_empty());

        return interval.low == value and interval.high == value;
    }

    fn truth(interval: *const Interval) ?bool {
        assert(!interval.is_empty());

        if (interval.is_point(0)) return false;
        if (!interval.holds(0)) return true;
        return null;
    }

    fn without_zero(interval: *const Interval) Interval {
        assert(!std.math.isNan(interval.low));
        assert(!std.math.isNan(interval.high));

        var held = interval.*;

        if (held.low == 0) {
            if (held.integral) held.low = 1 else held.low_open = true;
        }

        if (held.high == 0) {
            if (held.integral) held.high = -1 else held.high_open = true;
        }

        return held;
    }
};

pub const Literal = union(enum) {
    none,
    number: f64,
    text: Text,

    pub const Text = struct {
        empty: bool,
        hash: u64,
        leading: bool = false,
        number: ?f64 = null,
    };

    pub fn truth(literal: *const Literal) bool {
        return switch (literal.*) {
            .none => false,
            .number => |value| value != 0,
            .text => |text| !text.empty,
        };
    }
};

pub const Order = struct {
    above: Guard,
    below: Guard,
};

pub const Reference = struct {
    identity: u64,
    link: Link = .none,
    varying: bool = false,

    pub const Link = union(enum) {
        count,
        length: Guard,
        none,
        truth: Guard,
    };

    pub fn guard_slot(reference: *Reference) ?*Guard {
        return switch (reference.link) {
            .count, .none => null,
            .length, .truth => |*guard| guard,
        };
    }
};

pub const Values = struct {
    buckets: [bucket_count]u16,
    cell_count: u32,
    cells: [cell_count_max]Cell,
    decisions: Decisions,
    owners: [variable_count_max]u16,
    value_count: u32,
    values: [value_count_max]Value,

    const Cell = struct {
        guard: Guard,
        next: u16,
        shape: Shape,
        truth: ?bool,
    };

    const Shape = union(enum) {
        any,
        none,
        number: Interval,
        text: u64,
    };

    const Value = struct {
        cell_first: u16,
        identity: u64,
        next: u16,
        varying: bool,
    };

    pub fn reset(values: *Values) void {
        values.cell_count = 1;
        values.value_count = 1;
        values.decisions.reset();

        assert(values.cell_count < cell_count_max);
        assert(values.value_count < value_count_max);
    }

    pub fn truthy(values: *Values, reference: *const Reference) Guard {
        const index = values.value_of(reference) orelse return .never;

        assert(index < values.value_count);

        var held: Guard = .never;
        var cursor = values.values[index].cell_first;

        for (0..cell_count_max) |_| {
            if (cursor == 0) break;

            const next = values.cells[cursor].next;

            if (values.cell_truthy(.{ .cursor = cursor, .index = index })) {
                held = values.decisions.either(.{ held, values.cells[cursor].guard });
            }

            cursor = next;
        }

        return held;
    }

    pub fn equal(values: *Values, reference: *const Reference, literal: *const Literal) Guard {
        const index = values.value_of(reference) orelse return .never;

        assert(index < values.value_count);

        if (values.literal_known(index, literal)) |held| return held;

        var held: Guard = .never;
        var cursor = values.values[index].cell_first;

        for (0..cell_count_max) |_| {
            if (cursor == 0) break;

            const next = values.cells[cursor].next;
            const taken = values.cell_equal(.{ .cursor = cursor, .index = index }, literal);

            held = values.decisions.either(.{ held, taken });
            cursor = next;
        }

        return held;
    }

    pub fn order(values: *Values, reference: *const Reference, bound: *const Bound) Order {
        var held: Order = .{ .above = .never, .below = .never };
        const index = values.value_of(reference) orelse return held;

        assert(index < values.value_count);

        values.numbers_open(index);

        var cursor = values.values[index].cell_first;

        for (0..cell_count_max) |_| {
            if (cursor == 0) break;

            const next = values.cells[cursor].next;
            const split = values.cell_order(.{ .cursor = cursor, .index = index }, bound);

            held.above = values.decisions.either(.{ held.above, split.above });
            held.below = values.decisions.either(.{ held.below, split.below });
            cursor = next;
        }

        return held;
    }

    pub fn guards_forward(values: *Values) void {
        assert(values.cell_count <= cell_count_max);
        assert(values.value_count <= value_count_max);

        for (values.cells[1..values.cell_count]) |*cell| {
            cell.guard = values.decisions.forward(cell.guard);
        }
    }

    pub fn guards_mark(values: *Values) void {
        assert(values.cell_count <= cell_count_max);
        assert(values.value_count <= value_count_max);

        for (values.cells[1..values.cell_count]) |*cell| values.decisions.mark(cell.guard);
    }

    fn value_of(values: *Values, reference: *const Reference) ?u16 {
        assert(values.value_count <= value_count_max);

        if (values.value_count == 1) values.buckets = @splat(0);

        const bucket: usize = @intCast(reference.identity % bucket_count);
        var cursor = values.buckets[bucket];

        for (0..value_count_max) |_| {
            if (cursor == 0) break;

            const held = &values.values[cursor];

            if (held.identity == reference.identity) {
                if (reference.varying) held.varying = true;

                return cursor;
            }

            cursor = held.next;
        }

        if (values.value_count == value_count_max) {
            values.decisions.exhausted = true;

            return null;
        }

        const index: u16 = @intCast(values.value_count);

        values.values[index] = .{
            .cell_first = 0,
            .identity = reference.identity,
            .next = values.buckets[bucket],
            .varying = reference.varying,
        };
        values.buckets[bucket] = index;
        values.value_count += 1;
        values.cells_open(index, reference.link);

        assert(index < values.value_count);

        return index;
    }

    fn cells_open(values: *Values, index: u16, link: Reference.Link) void {
        assert(index > 0);
        assert(values.values[index].cell_first == 0);

        const some: Shape = .{ .number = .{ .integral = true, .low = 1 } };

        const truth = switch (link) {
            .count => .always,
            .length, .truth => |guard| guard,
            .none => {
                values.cell_add(index, &.{
                    .guard = .always,
                    .next = 0,
                    .shape = .any,
                    .truth = null,
                });

                return;
            },
        };
        const counted = link == .count or link == .length;
        const falsy = values.decisions.except(.{ .drop = truth, .of = .always });

        values.cell_add(index, &.{
            .guard = truth,
            .next = 0,
            .shape = if (counted) some else .any,
            .truth = true,
        });
        values.cell_add(index, &.{
            .guard = falsy,
            .next = 0,
            .shape = if (counted) .{ .number = .point(0) } else .any,
            .truth = false,
        });
    }

    fn cell_add(values: *Values, index: u16, cell: *const Cell) void {
        assert(index < values.value_count);
        assert(values.cell_count <= cell_count_max);

        if (!cell.guard.possible()) return;

        if (values.cell_count == cell_count_max) {
            values.decisions.exhausted = true;

            return;
        }

        const position: u16 = @intCast(values.cell_count);

        values.cells[position] = cell.*;
        values.cells[position].next = values.values[index].cell_first;
        values.values[index].cell_first = position;
        values.cell_count += 1;
    }

    fn variable_of(values: *Values, index: u16) Guard {
        assert(index > 0);
        assert(index < values.value_count);

        const position = values.decisions.variable_count;

        if (position < variable_count_max) values.owners[position] = index;

        return values.decisions.variable();
    }

    pub fn varying_set(values: *const Values) VariableSet {
        assert(values.decisions.variable_count <= variable_count_max);

        var held: VariableSet = .empty;

        for (values.owners[0..values.decisions.variable_count], 0..) |owner, position| {
            assert(owner < values.value_count);

            if (values.values[owner].varying) held.set(position);
        }

        return held;
    }

    fn cell_truthy(values: *Values, options: struct { cursor: u16, index: u16 }) bool {
        assert(options.cursor > 0);
        assert(options.cursor < values.cell_count);
        assert(options.index < values.value_count);

        const cell = values.cells[options.cursor];

        if (!cell.guard.possible()) return false;
        if (cell.truth) |truth| return truth;

        const split = values.variable_of(options.index);

        values.cell_add(options.index, &.{
            .guard = values.decisions.except(.{ .drop = split, .of = cell.guard }),
            .next = 0,
            .shape = if (cell.shape == .number) .{ .number = .point(0) } else cell.shape,
            .truth = false,
        });
        values.cells[options.cursor].guard = values.decisions.both(.{ cell.guard, split });
        values.cells[options.cursor].truth = true;

        if (cell.shape == .number) {
            values.cells[options.cursor].shape.number = cell.shape.number.without_zero();
        }

        return true;
    }

    fn literal_known(values: *Values, index: u16, literal: *const Literal) ?Guard {
        assert(index > 0);
        assert(index < values.value_count);

        var held: ?Guard = null;
        var cursor = values.values[index].cell_first;

        for (0..cell_count_max) |_| {
            if (cursor == 0) break;

            const cell = &values.cells[cursor];

            const same = switch (cell.shape) {
                .any => false,
                .none => literal.* == .none,
                .number => |*interval| literal.* == .number and interval.is_point(literal.number),
                .text => |hash| literal.* == .text and literal.text.hash == hash,
            };

            if (same) held = values.decisions.either(.{ held orelse .never, cell.guard });

            cursor = cell.next;
        }

        return held;
    }

    fn cell_equal(
        values: *Values,
        options: struct { cursor: u16, index: u16 },
        literal: *const Literal,
    ) Guard {
        assert(options.cursor > 0);
        assert(options.cursor < values.cell_count);
        assert(options.index < values.value_count);

        const cell = values.cells[options.cursor];

        if (!cell.guard.possible()) return .never;
        if (!cell_admits(&cell, literal)) return .never;

        const split = values.variable_of(options.index);
        const taken = values.decisions.both(.{ cell.guard, split });
        const rest = values.decisions.except(.{ .drop = split, .of = cell.guard });

        values.cell_add(options.index, &.{
            .guard = taken,
            .next = 0,
            .shape = switch (literal.*) {
                .none => .none,
                .number => |value| .{ .number = .point(value) },
                .text => |text| .{ .text = text.hash },
            },
            .truth = literal.truth(),
        });
        values.cells[options.cursor].guard = rest;

        if (cell.shape == .number) {
            values.cell_puncture(
                .{ .cursor = options.cursor, .index = options.index },
                literal.number,
            );
        }

        return taken;
    }

    fn cell_puncture(
        values: *Values,
        options: struct { cursor: u16, index: u16 },
        value: f64,
    ) void {
        assert(options.cursor < values.cell_count);
        assert(values.cells[options.cursor].shape == .number);
        assert(options.index < values.value_count);

        const cell = values.cells[options.cursor];
        const above = cell.shape.number.above(&.{ .inclusive = true, .value = value });
        const below = cell.shape.number.below(&.{ .inclusive = false, .value = value });

        assert(!above.is_empty() or !below.is_empty());

        if (above.is_empty()) return values.cell_narrow(options.cursor, &below, cell.guard);
        if (below.is_empty()) return values.cell_narrow(options.cursor, &above, cell.guard);

        const split = values.variable_of(options.index);

        values.cell_add(options.index, &.{
            .guard = values.decisions.except(.{ .drop = split, .of = cell.guard }),
            .next = 0,
            .shape = .{ .number = above },
            .truth = cell.truth orelse above.truth(),
        });
        values.cell_narrow(options.cursor, &below, values.decisions.both(.{ cell.guard, split }));
    }

    fn cell_narrow(values: *Values, cursor: u16, interval: *const Interval, guard: Guard) void {
        assert(cursor < values.cell_count);
        assert(!interval.is_empty());

        const cell = &values.cells[cursor];

        cell.guard = guard;
        cell.shape = .{ .number = interval.* };
        cell.truth = cell.truth orelse interval.truth();
    }

    fn numbers_open(values: *Values, index: u16) void {
        assert(index > 0);
        assert(index < values.value_count);

        var cursor = values.values[index].cell_first;

        for (0..cell_count_max) |_| {
            if (cursor == 0) break;

            const next = values.cells[cursor].next;

            if (values.cells[cursor].shape == .any) {
                values.cell_number(.{ .cursor = cursor, .index = index });
            }

            cursor = next;
        }
    }

    fn cell_number(values: *Values, options: struct { cursor: u16, index: u16 }) void {
        assert(options.cursor < values.cell_count);
        assert(values.cells[options.cursor].shape == .any);
        assert(options.index < values.value_count);

        const cell = &values.cells[options.cursor];

        if (cell.truth == false) {
            if (values.literal_known(options.index, &.{ .number = 0 }) == null) {
                cell.shape = .{ .number = .point(0) };
            }

            return;
        }

        cell.shape = .{ .number = .{} };

        var known = values.values[options.index].cell_first;

        for (0..cell_count_max) |_| {
            if (known == 0) break;

            const held = values.cells[known];

            if (held.shape == .number) {
                if (held.shape.number.low == held.shape.number.high) {
                    values.numbers_puncture(options.index, held.shape.number.low);
                }
            }

            known = held.next;
        }
    }

    fn numbers_puncture(values: *Values, index: u16, value: f64) void {
        assert(index < values.value_count);
        assert(!std.math.isNan(value));

        var cursor = values.values[index].cell_first;

        for (0..cell_count_max) |_| {
            if (cursor == 0) break;

            const cell = values.cells[cursor];

            if (cell.shape == .number) {
                const interval = &cell.shape.number;
                const admitted = cell_admits(&cell, &.{ .number = value });
                const punctured = admitted and interval.low < interval.high;

                if (punctured) {
                    values.cell_puncture(.{ .cursor = cursor, .index = index }, value);
                }
            }

            cursor = cell.next;
        }
    }

    fn cell_order(
        values: *Values,
        options: struct { cursor: u16, index: u16 },
        bound: *const Bound,
    ) Order {
        assert(options.cursor > 0);
        assert(options.cursor < values.cell_count);
        assert(options.index < values.value_count);

        const cell = values.cells[options.cursor];

        if (!cell.guard.possible()) return .{ .above = .never, .below = .never };
        if (cell.shape != .number) return .{ .above = .never, .below = .never };

        var above = cell.shape.number.above(bound);
        var below = cell.shape.number.below(bound);

        if (cell.truth == true) {
            above = above.without_zero();
            below = below.without_zero();
        }

        if (above.is_empty()) {
            if (!below.is_empty()) values.cell_narrow(options.cursor, &below, cell.guard);

            return .{ .above = .never, .below = cell.guard };
        }

        if (below.is_empty()) {
            values.cell_narrow(options.cursor, &above, cell.guard);

            return .{ .above = cell.guard, .below = .never };
        }

        const split = values.variable_of(options.index);
        const lower = values.decisions.both(.{ cell.guard, split });
        const upper = values.decisions.except(.{ .drop = split, .of = cell.guard });

        values.cell_add(options.index, &.{
            .guard = upper,
            .next = 0,
            .shape = .{ .number = above },
            .truth = cell.truth orelse above.truth(),
        });
        values.cell_narrow(options.cursor, &below, lower);

        return .{ .above = upper, .below = lower };
    }
};

const bucket_count: u32 = 1 << 11;
const cell_count_max: u32 = 1 << 13;
const value_count_max: u32 = 1 << 12;
const variable_count_max = @import("decisions.zig").variable_count_max;

fn cell_admits(cell: *const Values.Cell, literal: *const Literal) bool {
    if (cell.truth) |truth| {
        if (truth != literal.truth()) return false;
    }

    return switch (cell.shape) {
        .any => true,
        .none, .text => false,
        .number => |*interval| literal.* == .number and interval.holds(literal.number),
    };
}

fn sampled_expect(values: *Values, random: *Random, counted: bool) !void {
    values.reset();

    var asked: [question_count]Question = undefined;
    var ordered = false;

    for (&asked) |*question| {
        question.* = questions[random.below(questions.len)];

        if (question.is_order()) ordered = true;
    }

    const list: Reference = .{ .identity = 1 };
    const reference: Reference = .{
        .identity = 2,
        .link = if (counted) .{ .length = values.truthy(&list) } else .none,
    };
    var guards: [question_count]Guard = undefined;

    for (&asked, &guards) |*question, *guard| guard.* = question.guard(values, &reference);

    const sampling: Sampling = .{ .asked = &asked, .counted = counted };

    for (0..1 << question_count) |wanted| {
        var joined: Guard = .always;

        for (guards, 0..) |guard, position| {
            joined = if (wanted >> @intCast(position) & 1 == 1)
                values.decisions.both(.{ joined, guard })
            else
                values.decisions.except(.{ .drop = guard, .of = joined });
        }

        const numeric = sampling.reached_by(@intCast(wanted), &samples_numeric);
        const other = sampling.reached_by(@intCast(wanted), &samples_other);

        if (numeric) try std.testing.expect(joined.possible());

        const unordered = other and !ordered;
        if (unordered) try std.testing.expect(joined.possible());

        if (joined.possible()) try std.testing.expect(numeric or other);
    }
}

test "tests of one value allow the answers some value gives and no others" {
    const gpa = std.testing.allocator;
    const values = try gpa.create(Values);
    defer gpa.destroy(values);

    var random: Random = .init(0x0DDB_1A9F_4C1D_9CF3);

    for (0..512) |_| {
        try sampled_expect(values, &random, false);
        try sampled_expect(values, &random, true);
    }
}

const Question = union(enum) {
    above: Bound,
    below: Bound,
    equal: Literal,
    truthy,

    fn answer(question: *const Question, value: *const Literal) bool {
        return switch (question.*) {
            .above => |bound| switch (value.*) {
                .number => |held| if (bound.inclusive) held > bound.value else held >= bound.value,
                .none, .text => false,
            },
            .below => |bound| switch (value.*) {
                .number => |held| if (bound.inclusive) held <= bound.value else held < bound.value,
                .none, .text => false,
            },
            .equal => |literal| std.meta.eql(literal, value.*),
            .truthy => value.truth(),
        };
    }

    fn guard(question: *const Question, values: *Values, reference: *const Reference) Guard {
        return switch (question.*) {
            .above => |*bound| values.order(reference, bound).above,
            .below => |*bound| values.order(reference, bound).below,
            .equal => |literal| values.equal(reference, &literal),
            .truthy => values.truthy(reference),
        };
    }

    fn is_order(question: *const Question) bool {
        return question.* == .above or question.* == .below;
    }
};

const question_count: u32 = 5;

const questions = [_]Question{
    .truthy,
    .{ .equal = .none },
    .{ .equal = .{ .number = 0 } },
    .{ .equal = .{ .number = 1 } },
    .{ .equal = .{ .number = 3 } },
    .{ .equal = .{ .text = .{ .empty = true, .hash = 1 } } },
    .{ .equal = .{ .text = .{ .empty = false, .hash = 2 } } },
    .{ .equal = .{ .text = .{ .empty = false, .hash = 3 } } },
    .{ .above = .{ .inclusive = false, .value = 0 } },
    .{ .above = .{ .inclusive = true, .value = 1 } },
    .{ .above = .{ .inclusive = true, .value = 2.5 } },
    .{ .below = .{ .inclusive = false, .value = 1 } },
    .{ .below = .{ .inclusive = true, .value = 3 } },
    .{ .below = .{ .inclusive = true, .value = 0 } },
};

const samples_numeric = [_]Literal{
    .{ .number = -1 },
    .{ .number = 0 },
    .{ .number = 0.5 },
    .{ .number = 1 },
    .{ .number = 2 },
    .{ .number = 2.5 },
    .{ .number = 2.75 },
    .{ .number = 3 },
    .{ .number = 4 },
};

const samples_other = [_]Literal{
    .none,
    .{ .text = .{ .empty = true, .hash = 1 } },
    .{ .text = .{ .empty = false, .hash = 2 } },
    .{ .text = .{ .empty = false, .hash = 3 } },
    .{ .text = .{ .empty = false, .hash = 4 } },
    .{ .text = .{ .empty = true, .hash = 5 } },
};

const Sampling = struct {
    asked: []const Question,
    counted: bool,

    fn answers(sampling: *const Sampling, value: *const Literal) u32 {
        assert(sampling.asked.len <= question_count);

        var held: u32 = 0;

        for (sampling.asked, 0..) |*question, position| {
            if (question.answer(value)) held |= @as(u32, 1) << @intCast(position);
        }

        assert(held < @as(u32, 1) << question_count);

        return held;
    }

    fn reached_by(sampling: *const Sampling, wanted: u32, samples: []const Literal) bool {
        assert(samples.len > 0);
        assert(wanted < @as(u32, 1) << @intCast(sampling.asked.len));

        for (samples) |*value| {
            if (sampling.counted) {
                if (value.* != .number) continue;
                if (value.number < 0) continue;
                if (@floor(value.number) != value.number) continue;
            }

            if (sampling.answers(value) == wanted) return true;
        }

        return false;
    }
};

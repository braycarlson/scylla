const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Kind = @import("../python.zig").Kind;
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const ends_operand = kinds.ends_operand;
const is_close = kinds.is_close;
const is_open = kinds.is_open;
const is_string_start = kinds.is_string_start;
const is_unary = kinds.is_unary;
const kind_joined = kinds.kind_joined;
const kind_parted = kinds.kind_parted;
const kinds = @import("kinds.zig");
const priority_comparator = @import("../python.zig").priority_comparator;
const stops_chain = kinds.stops_chain;

const Level = struct {
    last: u32,
    logical: bool,
    marked: bool,
    negated: bool,
    signed: bool,
    targeting: bool,

    const fresh: Level = .{
        .last = 0,
        .logical = false,
        .marked = false,
        .negated = false,
        .signed = false,
        .targeting = false,
    };

    const sign: Level = .{
        .last = 0,
        .logical = false,
        .marked = false,
        .negated = false,
        .signed = true,
        .targeting = false,
    };
};

const Segment = struct {
    first: u32,
    inner: u8,
    last: u32,
    outer: u8,

    const empty: Segment = .{ .first = 0, .inner = 0, .last = 0, .outer = 0 };
};

const Walk = struct {
    count: u32,
    levels: *ArrayType(u32),
    raw: []const Kind,
    stack: [level_count_max]Level,

    fn run(walk: *Walk) error{Overflow}!void {
        assert(walk.count == 1);
        assert(walk.levels.count() == walk.raw.len);

        var previous: Kind = .newline;

        for (walk.raw, 0..) |kind, index| {
            if (kind == .comment) continue;
            if (kind == .dedent) continue;
            if (kind == .indent) continue;

            try walk.step(@intCast(index), previous);

            previous = kind;
        }

        walk.stops(.newline);

        if (walk.count > 1) return error.Overflow;
    }

    fn top(walk: *Walk) *Level {
        assert(walk.count > 0);
        assert(walk.count <= level_count_max);

        return &walk.stack[walk.count - 1];
    }

    fn enter(walk: *Walk, level: Level) error{Overflow}!void {
        assert(walk.count <= level_count_max);
        if (walk.count == level_count_max) return error.Overflow;

        walk.stack[walk.count] = level;
        walk.count += 1;
    }

    fn leave(walk: *Walk) error{Overflow}!void {
        assert(walk.count > 0);
        if (walk.count == 1) return error.Overflow;

        walk.settle(false);
        walk.count -= 1;

        assert(walk.count > 0);
    }

    fn link(walk: *Walk, position: u32) void {
        assert(position < walk.raw.len);
        assert(walk.top().last <= position);

        walk.levels.slice()[position] = walk.top().last;
        walk.top().last = position + 1;
    }

    fn step(walk: *Walk, position: u32, previous: Kind) error{Overflow}!void {
        assert(position < walk.raw.len);

        const kind = walk.raw[position];

        if (is_string_start(kind)) {
            if (kind_joined(previous)) walk.joins(position);
            return;
        }

        if (kind_joined(previous)) walk.trails(kind);
        if (is_open(kind)) return walk.enter(.fresh);

        if (is_close(kind)) {
            walk.leaves_signs();

            return walk.leave();
        }

        if (stops_chain(kind)) return walk.stops(kind);
        return walk.operates(position, previous);
    }

    fn joins(walk: *Walk, position: u32) void {
        assert(is_string_start(walk.raw[position]));

        const last = walk.top().last;

        if (last > 0) {
            if (is_string_start(walk.raw[last - 1])) return;
        }

        walk.link(position);
        walk.top().marked = true;
    }

    fn trails(walk: *Walk, kind: Kind) void {
        assert(!is_string_start(kind));

        if (!is_open(kind)) {
            if (kind != .dot) return;
        }

        const last = walk.top().last;
        if (last == 0) return;
        if (!is_string_start(walk.raw[last - 1])) return;

        walk.top().last = walk.levels.const_slice()[last - 1];
        walk.levels.slice()[last - 1] = 0;
    }

    fn operates(walk: *Walk, position: u32, previous: Kind) error{Overflow}!void {
        assert(position < walk.raw.len);

        const kind = walk.raw[position];
        const priority = kind_parted(kind, previous);

        if (kind == .and_keyword) return walk.combines();
        if (kind == .or_keyword) return walk.combines();

        const targeted = kind == .in_keyword and walk.top().targeting;

        if (targeted) {
            walk.settle(false);
            walk.top().* = .fresh;

            return;
        }

        if (priority > 0) {
            if (kind == .dot) return;
            if (kind != .star_star) walk.leaves_signs();

            return walk.link(position);
        }

        if (!is_unary(kind)) return;
        if (previous == .is_keyword) return;

        if (kind == .not_keyword) {
            walk.settle(false);
            walk.top().logical = false;
            walk.top().negated = true;

            return;
        }

        const top_level = walk.top();
        const repeated = top_level.signed and top_level.last == 0 and is_unary(previous);
        if (repeated) return;

        return walk.enter(.sign);
    }

    fn combines(walk: *Walk) void {
        walk.leaves_signs();

        const logical = !walk.top().negated;

        walk.settle(logical);
        walk.top().logical = true;
        walk.top().negated = false;

        assert(walk.top().last == 0);
    }

    fn stops(walk: *Walk, kind: Kind) void {
        assert(stops_chain(kind));

        walk.leaves_signs();
        walk.settle(false);
        walk.top().* = .fresh;
        walk.top().targeting = kind == .for_keyword;

        assert(walk.top().last == 0);
    }

    fn leaves_signs(walk: *Walk) void {
        assert(walk.count > 0);

        while (walk.top().signed) {
            assert(walk.count > 1);

            walk.settle(false);
            walk.count -= 1;
        }

        assert(!walk.top().signed);
    }

    fn settle(walk: *Walk, logical: bool) void {
        const level = walk.top();
        const strung = level.marked and !level.logical and !logical;
        var followed = false;
        var last = level.last;

        while (last > 0) {
            const marker = is_string_start(walk.raw[last - 1]);
            const raising = strung and !marker;

            last = if (raising) walk.raises(last, followed) else walk.unlinks(last);
            followed = marker;
        }

        level.last = 0;
        level.marked = false;

        assert(walk.top().last == 0);
    }

    fn unlinks(walk: *Walk, last: u32) u32 {
        assert(last > 0);
        assert(last <= walk.raw.len);

        const next = walk.levels.const_slice()[last - 1];

        assert(next < last);

        walk.levels.slice()[last - 1] = 0;

        return next;
    }

    fn raises(walk: *Walk, last: u32, followed: bool) u32 {
        assert(last > 0);
        assert(!is_string_start(walk.raw[last - 1]));

        const segment = walk.segment_from(last, followed);
        const raised = @max(segment.inner, segment.outer);
        var scan = last;

        for (0..walk.raw.len) |_| {
            const next = walk.levels.const_slice()[scan - 1];
            const ends = scan == segment.first or scan == segment.last;
            const held = priority_at(walk.raw[scan - 1]);
            const lifted = ends or held == segment.inner;

            walk.levels.slice()[scan - 1] = if (lifted) raised else 0;
            scan = next;

            if (scan == 0) break;
            if (is_string_start(walk.raw[scan - 1])) break;
        }

        assert(scan < last);

        return scan;
    }

    fn segment_from(walk: *const Walk, last: u32, followed: bool) Segment {
        assert(last > 0);
        assert(!is_string_start(walk.raw[last - 1]));

        const links = walk.levels.const_slice();
        var segment: Segment = .empty;
        var scan = last;

        for (0..walk.raw.len) |_| {
            const next = links[scan - 1];
            const leads = next > 0 and is_string_start(walk.raw[next - 1]);
            const trails_segment = scan == last and followed;
            const priority = priority_at(walk.raw[scan - 1]);

            if (leads) segment.first = scan;
            if (trails_segment) segment.last = scan;

            const edge = leads or trails_segment;

            if (edge) {
                segment.outer = @max(segment.outer, priority);
            } else {
                segment.inner = @max(segment.inner, priority);
            }

            if (leads) break;
            if (next == 0) break;

            scan = next;
        }

        assert(segment.inner > 0 or segment.outer > 0);

        return segment;
    }
};

pub const level_count_max = 2 * bracket_depth_max;

pub fn levels_index(raw: []const Kind, levels: *ArrayType(u32)) void {
    assert(raw.len < std.math.maxInt(u32));

    levels.clear();

    if (raw.len > levels.capacity()) return;

    for (raw) |_| levels.push(0);

    var walk: Walk = .{
        .count = 1,
        .levels = levels,
        .raw = raw,
        .stack = @splat(.fresh),
    };

    walk.run() catch return levels.clear();

    assert(levels.count() == raw.len);
}

fn priority_at(kind: Kind) u8 {
    assert(!is_string_start(kind));

    const worded = kind == .in_keyword or kind == .not_keyword;
    const priority = if (worded) priority_comparator else kind_parted(kind, .identifier);

    assert(priority > 0);
    assert(priority <= priority_comparator);

    return priority;
}

test "each segment between concatenations breaks at its loosest operator" {
    const gpa = std.testing.allocator;
    const operators = [_]Kind{ .equal_equal, .minus, .bar, .plus, .slash, .star, .star_star };
    var levels: ArrayType(u32) = try .init(gpa, 3 * Flat.operand_max);
    defer levels.deinit(gpa);

    var source: std.Random.DefaultPrng = .init(std.testing.random_seed);
    const random = source.random();

    for (0..1 << 10) |_| {
        var flat: Flat = .{
            .concats = @splat(false),
            .operand_count = random.intRangeAtMost(u32, 1, Flat.operand_max),
            .operators = @splat(.plus),
        };

        for (&flat.concats) |*concat| concat.* = random.uintLessThan(u32, 3) == 0;
        for (&flat.operators) |*held| held.* = operators[random.uintLessThan(u32, operators.len)];

        var raw: [3 * Flat.operand_max]Kind = undefined;
        const spelled = flat.spelled(&raw);
        var operator: u32 = 0;

        levels_index(spelled, &levels);

        try std.testing.expectEqual(spelled.len, levels.count());

        for (spelled, levels.const_slice()) |kind, level| {
            const operand = kind == .identifier or kind == .string_plain;

            operator += @intFromBool(!operand);

            const expected = if (operand) 0 else flat.expected(operator);

            try std.testing.expectEqual(expected, level);
        }
    }
}

const Flat = struct {
    concats: [operand_max]bool,
    operators: [operand_max]Kind,
    operand_count: u32,

    const operand_max = 8;

    fn spelled(flat: *const Flat, out: *[3 * operand_max]Kind) []const Kind {
        assert(flat.operand_count > 0);
        assert(flat.operand_count <= operand_max);

        var count: u32 = 0;

        for (0..flat.operand_count) |index| {
            if (index > 0) {
                out[count] = flat.operators[index];
                count += 1;
            }

            const kind: Kind = if (flat.concats[index]) .string_plain else .identifier;
            const parts: u32 = if (flat.concats[index]) 2 else 1;

            for (0..parts) |_| {
                out[count] = kind;
                count += 1;
            }
        }

        return out[0..count];
    }

    fn expected(flat: *const Flat, operator: u32) u8 {
        assert(operator > 0);
        assert(operator < flat.operand_count);

        const bound = std.mem.findScalar(bool, flat.concats[0..flat.operand_count], true) != null;
        if (!bound) return 0;

        var first = operator;
        var last = operator;

        while (first > 1) : (first -= 1) {
            if (flat.concats[first - 1]) break;
        }

        while (last + 1 < flat.operand_count) : (last += 1) {
            if (flat.concats[last]) break;
        }

        var highest: u8 = 0;
        var inner: u8 = 0;

        for (first..last + 1) |index| {
            const priority = priority_at(flat.operators[index]);
            const edge = flat.edges(@intCast(index));

            highest = @max(highest, priority);
            if (!edge) inner = @max(inner, priority);
        }

        const raised = flat.edges(operator) or priority_at(flat.operators[operator]) == inner;

        assert(highest > 0);

        return if (raised) highest else 0;
    }

    fn edges(flat: *const Flat, operator: u32) bool {
        assert(operator > 0);
        assert(operator < flat.operand_count);

        return flat.concats[operator - 1] or flat.concats[operator];
    }
};

test "brackets, signs, boolean operators and imbalance bound the segments" {
    const gpa = std.testing.allocator;
    const text: Kind = .string_plain;
    var levels: ArrayType(u32) = try .init(gpa, 16);
    defer levels.deinit(gpa);

    levels_index(&.{ .identifier, .star, .paren_open, text, text, .paren_close }, &levels);

    try std.testing.expectEqualSlices(u32, &(@as([6]u32, @splat(0))), levels.const_slice());

    levels_index(&.{ .minus, text, text, .star_star, .identifier, .plus, .identifier }, &levels);

    try std.testing.expectEqual(0, levels.const_slice()[5]);
    try std.testing.expect(levels.const_slice()[3] > 0);

    levels_index(&.{ text, text, .plus, .identifier, .or_keyword, .identifier }, &levels);

    try std.testing.expectEqual(0, levels.const_slice()[2]);

    levels_index(&.{ .identifier, .star, .comment, text, text, .plus, .identifier }, &levels);

    const sum = kind_parted(.plus, .identifier);

    try std.testing.expectEqual(sum, levels.const_slice()[5]);

    levels_index(&.{ text, text, .plus, .identifier, .paren_close }, &levels);

    try std.testing.expect(levels.empty());
}

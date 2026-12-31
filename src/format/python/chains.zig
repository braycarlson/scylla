const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const Range = @import("../python.zig").Range;
const Rewrite = @import("rewrite.zig").Rewrite;
const Run = @import("../python.zig").Run;
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const ends_line = kinds.ends_line;
const forces_break = @import("head.zig").forces_break;
const is_close = kinds.is_close;
const is_layout = kinds.is_layout;
const is_open = kinds.is_open;
const iterates = @import("concat.zig").iterates;
const kinds = @import("kinds.zig");
const negates = @import("statement.zig").negates;
const slice = @import("slice.zig");
const stops_chain = kinds.stops_chain;
const suffix = @import("suffix.zig");

pub const Chains = struct {
    levels: []const u32,
    openers: []const u32,
    rows: [row_count]Row,

    pub const empty: Chains = .{ .levels = &.{}, .openers = &.{}, .rows = @splat(.fresh(0)) };

    pub fn over(rewrite: *const Rewrite) Chains {
        return .{
            .levels = rewrite.levels.const_slice(),
            .openers = rewrite.openers.const_slice(),
            .rows = @splat(.fresh(0)),
        };
    }

    pub fn raised(chains: *const Chains, position: u32, priority: u8) u8 {
        if (chains.levels.len == 0) return priority;

        assert(position < chains.levels.len);

        if (chains.levels[position] == 0) return priority;

        const result: u8 = @intCast(chains.levels[position]);

        assert(result >= priority);

        return result;
    }
};

pub const Edge = struct {
    comment: ?u32,
    position: u32,
};

const Forced = struct {
    result: bool,
    run: Run,
};

const Row = struct {
    ahead: Interval,
    ahead_comment: ?u32,
    back: Interval,
    back_comment: ?u32,
    forced: ?Forced,
    guard: ?u32,
    guarded: Interval,
    opener: u32,
    stop: Interval,

    fn fresh(opener: u32) Row {
        return .{
            .ahead = .empty,
            .ahead_comment = null,
            .back = .empty,
            .back_comment = null,
            .forced = null,
            .guard = null,
            .guarded = .empty,
            .opener = opener,
            .stop = .empty,
        };
    }
};

const Interval = struct {
    first: u32,
    last: u32,

    const empty: Interval = .{ .first = 1, .last = 0 };

    fn holds(interval: Interval, position: u32) bool {
        return interval.first <= position and position <= interval.last;
    }

    fn starts(interval: Interval, position: u32) bool {
        if (interval.first > interval.last) return false;
        return interval.first == position;
    }

    fn ends(interval: Interval, position: u32) bool {
        if (interval.first > interval.last) return false;
        return interval.last == position;
    }
};

pub const row_count = 1 << 6;

pub fn openers_index(raw: []const Kind, openers: *ArrayType(u32)) void {
    assert(raw.len < std.math.maxInt(u32));

    var depth: u32 = 0;
    var stack: [bracket_depth_max]u32 = @splat(0);

    openers.clear();

    for (raw, 0..) |kind, index| {
        const crowded = openers.full() or depth == bracket_depth_max;
        const unopened = is_close(kind) and depth == 0;
        const unindexed = crowded or unopened;

        if (unindexed) return openers.clear();
        if (is_close(kind)) depth -= 1;

        openers.push(if (depth == 0) 0 else stack[depth - 1] + 1);

        if (is_open(kind)) {
            const position: u32 = @intCast(index);

            stack[depth] = position;
            depth += 1;
        }
    }

    assert(openers.count() == raw.len);
}

fn row_of(emitter: *const Emitter, position: u32) ?*Row {
    assert(position < emitter.raw.len);

    const held = &emitter.marks.chains;
    if (held.openers.len == 0) return null;

    assert(held.openers.len == emitter.raw.len);

    const opener = held.openers[position];
    const row = &held.rows[opener % row_count];

    if (row.opener != opener) row.* = .fresh(opener);

    return row;
}

pub fn edge_ahead(emitter: *const Emitter, position: u32) Edge {
    assert(position < emitter.raw.len);
    assert(!stops_chain(emitter.raw[position]));

    const row = row_of(emitter, position);
    const known: Interval = if (row) |held| held.ahead else .empty;
    if (known.holds(position)) return .{ .comment = row.?.ahead_comment, .position = known.last };

    var comment: ?u32 = null;
    var depth: u32 = 0;
    var edge = position;

    for (emitter.raw[position + 1 ..], position + 1..) |kind, index| {
        const scan: u32 = @intCast(index);

        if (depth == 0) {
            if (kind == .comment) comment = scan;
            if (comment != null) break;
            if (is_close(kind)) break;
            if (stops_chain(kind)) break;

            if (known.starts(scan)) {
                comment = row.?.ahead_comment;
                edge = known.last;

                break;
            }
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -= 1;
        if (kind != .comment) edge = scan;
    }

    if (row) |held| {
        held.ahead = .{ .first = position, .last = edge };
        held.ahead_comment = comment;
    }

    assert(edge >= position);

    return .{ .comment = comment, .position = edge };
}

pub fn edge_back(emitter: *const Emitter, position: u32) Edge {
    assert(position < emitter.raw.len);
    assert(!stops_chain(emitter.raw[position]));

    const row = row_of(emitter, position);
    const known: Interval = if (row) |held| held.back else .empty;
    if (known.holds(position)) return .{ .comment = row.?.back_comment, .position = known.first };

    var comment: ?u32 = null;
    var depth: u32 = 0;
    var edge = position;
    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];

        if (depth == 0) {
            if (kind == .comment) comment = scan;
            if (comment != null) break;
            if (is_open(kind)) break;
            if (stops_chain(kind)) break;

            if (known.ends(scan)) {
                comment = row.?.back_comment;
                edge = known.first;

                break;
            }
        }

        if (is_close(kind)) depth += 1;
        if (is_open(kind)) depth -= 1;
        if (kind != .comment) edge = scan;
    }

    if (row) |held| {
        held.back = .{ .first = edge, .last = position };
        held.back_comment = comment;
    }

    assert(edge <= position);

    return .{ .comment = comment, .position = edge };
}

pub fn forced(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    const row = row_of(emitter, run.first);

    if (row) |held| {
        if (held.forced) |known| {
            if (std.meta.eql(known.run, run)) return known.result;
        }
    }

    const chain: Run = .{ .first = operand_first(emitter, run), .last = run.last };
    const range: Range = .{ .end = chain.last + 1, .start = chain.first };
    const floats = suffix.floated_within(emitter, range) != null or interrupted(emitter, chain);
    const result = floats or breaks(emitter, range);

    if (row) |held| held.forced = .{ .result = result, .run = run };

    return result;
}

fn operand_first(emitter: *const Emitter, run: Run) u32 {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    var depth: u32 = 0;
    var first = run.first;

    for (run.first..run.last) |index| {
        const position: u32 = @intCast(index);
        const kind = emitter.raw[position];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;

        const leads = guards(emitter, position) or iterates(emitter, position);
        if (leads) first = position + 1;
    }

    assert(first <= run.last);

    return first;
}

fn breaks(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    var depth: u32 = 0;
    var start = range.start;

    for (range.start..range.end) |index| {
        const position: u32 = @intCast(index);
        const kind = emitter.raw[position];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        const leveled = kind == .comment and depth == 0;
        if (!leveled) continue;
        if (forces_break(emitter, .{ .end = position, .start = start })) return true;

        start = position + 1;
    }

    return forces_break(emitter, .{ .end = range.end, .start = start });
}

fn interrupted(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    if (emitter.marks.bound.len == 0) return false;

    const floor = emitter.line_first_at orelse return false;
    if (floor >= run.first) return false;

    const before: Range = .{ .end = run.first, .start = floor };
    const anchor = suffix.floated_within(emitter, before) orelse return false;
    if (emitter.wrap != null) {
        if (anchor < emitter.marks.wrapped) return false;
    }

    if (!suffix.levelled(emitter, .{ .end = run.first, .start = anchor })) return false;
    if (slice.floats_bound(emitter, before)) return false;
    return slice.floats_bound(emitter, .{ .end = run.last + 1, .start = floor });
}

pub fn guard_back(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const row = row_of(emitter, position);
    const known: Interval = if (row) |held| held.guarded else .empty;
    if (known.holds(position)) return row.?.guard;

    var bound = position;
    var depth: u32 = 0;
    var found: ?u32 = null;

    while (bound > 0) {
        const scan = bound - 1;
        const kind = emitter.raw[scan];

        if (depth == 0) {
            if (guards(emitter, scan)) found = scan;
            if (found != null) break;
            if (bounds(kind)) break;

            if (known.ends(scan)) {
                bound = known.first;
                found = row.?.guard;

                break;
            }
        }

        if (is_close(kind)) depth += 1;
        if (is_open(kind)) depth -= 1;

        bound = scan;
    }

    if (row) |held| {
        held.guard = found;
        held.guarded = .{ .first = bound, .last = position };
    }

    if (found) |at| assert(at < position);

    return found;
}

fn guards(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);

    const kind = emitter.raw[position];
    if (kind == .not_keyword) return negates(emitter, position);

    const result = kind == .and_keyword or kind == .or_keyword;

    if (result) assert(!is_layout(kind));

    return result;
}

fn bounds(kind: Kind) bool {
    assert(kind.is_token());

    const result = is_layout(kind) or is_open(kind) or stops_chain(kind);

    if (result) assert(!is_close(kind));

    return result;
}

pub fn stop_ahead(emitter: *const Emitter, from: u32) u32 {
    assert(from < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const row = row_of(emitter, from);
    const known: Interval = if (row) |held| held.stop else .empty;

    if (known.holds(from)) {
        if (from < known.last) return known.last;
    }

    var depth: u32 = 0;
    var stop: u32 = @intCast(emitter.raw.len);

    for (emitter.raw[from + 1 ..], from + 1..) |kind, index| {
        if (depth == 0) {
            const scan: u32 = @intCast(index);

            if (stops(kind)) {
                stop = scan;

                break;
            }

            if (known.starts(scan)) {
                stop = known.last;

                break;
            }
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -= 1;
    }

    if (row) |held| held.stop = .{ .first = from, .last = stop };

    assert(stop > from);

    return stop;
}

pub fn stops(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .and_keyword,
        .as_keyword,
        .async_keyword,
        .colon,
        .comma,
        .else_keyword,
        .for_keyword,
        .if_keyword,
        .or_keyword,
        => true,
        else => is_close(kind) or ends_line(kind),
    };

    if (result) assert(!is_open(kind));

    return result;
}

fn opener_walked(raw: []const Kind, position: u32) u32 {
    assert(position < raw.len);

    var depth: u32 = @intFromBool(is_close(raw[position]));
    var scan = position;

    while (scan > 0) {
        scan -= 1;

        if (is_close(raw[scan])) depth += 1;

        if (is_open(raw[scan])) {
            if (depth == 0) break;

            depth -= 1;
        }
    } else {
        assert(depth == 0);

        return 0;
    }

    assert(is_open(raw[scan]));

    return scan + 1;
}

test "the opener index names the bracket a backward walk reaches" {
    const gpa = std.testing.allocator;
    const pairs = [_][2]Kind{
        .{ .brace_open, .brace_close },
        .{ .bracket_open, .bracket_close },
        .{ .paren_open, .paren_close },
    };

    var openers: ArrayType(u32) = try .init(gpa, 1 << 8);
    defer openers.deinit(gpa);

    var random: std.Random.DefaultPrng = .init(std.testing.random_seed);
    var raw: [1 << 8]Kind = @splat(.comma);

    for (0..1 << 6) |_| {
        var count: u32 = 0;
        var depth: u32 = 0;
        var closers: [1 << 8]Kind = @splat(.comma);

        while (count + depth < raw.len) : (count += 1) {
            switch (random.random().uintLessThan(u32, 4)) {
                0 => {
                    if (count + depth + 2 > raw.len) break;

                    const pair = pairs[random.random().uintLessThan(u32, pairs.len)];

                    raw[count] = pair[0];
                    closers[depth] = pair[1];
                    depth += 1;
                },
                1 => {
                    if (depth == 0) {
                        raw[count] = .identifier;
                    } else {
                        depth -= 1;
                        raw[count] = closers[depth];
                    }
                },
                else => raw[count] = .identifier,
            }
        }

        while (depth > 0) : (count += 1) {
            depth -= 1;
            raw[count] = closers[depth];
        }

        openers_index(raw[0..count], &openers);

        try std.testing.expectEqual(count, openers.count());

        for (openers.const_slice(), 0..) |opener, index| {
            try std.testing.expectEqual(opener_walked(raw[0..count], @intCast(index)), opener);
        }
    }
}

test "an unbalanced bracket or a full index leaves the opener index empty" {
    const gpa = std.testing.allocator;
    var openers: ArrayType(u32) = try .init(gpa, 2);
    defer openers.deinit(gpa);

    openers_index(&.{ .paren_open, .paren_close }, &openers);

    try std.testing.expectEqualSlices(u32, &.{ 0, 0 }, openers.const_slice());

    openers_index(&.{.paren_close}, &openers);

    try std.testing.expect(openers.empty());

    openers_index(&.{ .paren_open, .identifier, .paren_close }, &openers);

    try std.testing.expect(openers.empty());
}

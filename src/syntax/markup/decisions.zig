const std = @import("std");
const assert = std.debug.assert;
const Random = @import("../../testing/random.zig");

pub const Guard = enum(u16) {
    never = 0,
    always = 1,
    _,

    pub fn is_node(guard: Guard) bool {
        return @backingInt(guard) < node_count_max;
    }

    pub fn possible(guard: Guard) bool {
        return guard != .never;
    }
};

pub const VariableSet = std.StaticBitSet(variable_count_max);

pub const Decisions = struct {
    buckets: [bucket_count]u16,
    cached: [cached_count]Cached,
    exhausted: bool,
    forwards: [node_count_max]Guard,
    frames: [variable_count_max + 1]Frame,
    marks: std.StaticBitSet(node_count_max),
    node_count: u32,
    nodes: [node_count_max]Node,
    pinned: ?bool,
    step_count: u32,
    variable_count: u32,

    pub const Difference = struct {
        drop: Guard,
        of: Guard,
    };

    const Cached = struct {
        left: Guard,
        operation: Operation,
        result: Guard,
        right: Guard,
    };

    const Frame = struct {
        low: Guard,
        pair: [2]Guard,
        stage: Stage,
        variable: u16,
    };

    const Node = struct {
        high: Guard,
        low: Guard,
        next: u16,
        variable: u16,
    };

    const Operation = enum {
        both,
        either,
        except,
        unused,
    };

    const Stage = enum {
        opened,
        low,
        high,
    };

    pub fn reset(decisions: *Decisions) void {
        const terminal: Node = .{
            .high = .never,
            .low = .never,
            .next = 0,
            .variable = variable_terminal,
        };

        decisions.exhausted = false;
        decisions.node_count = terminal_count;
        decisions.nodes[0] = terminal;
        decisions.nodes[1] = terminal;
        decisions.pinned = null;
        decisions.step_count = 0;
        decisions.variable_count = 0;

        assert(decisions.nodes[0].variable > variable_count_max);
        assert(decisions.node_count < node_count_max);
    }

    pub fn both(decisions: *Decisions, pair: [2]Guard) Guard {
        assert(decisions.node_count >= terminal_count);
        assert(pair[0].is_node());
        assert(pair[1].is_node());

        const held = decisions.combine(.both, pair);

        if (pair[0] == .never) assert(held == .never);

        return held;
    }

    pub fn either(decisions: *Decisions, pair: [2]Guard) Guard {
        assert(decisions.node_count >= terminal_count);
        assert(pair[0].is_node());
        assert(pair[1].is_node());

        const held = decisions.combine(.either, pair);

        if (pair[0] == .always) assert(held == .always);

        return held;
    }

    pub fn except(decisions: *Decisions, difference: Difference) Guard {
        assert(decisions.node_count >= terminal_count);
        assert(difference.of.is_node());
        assert(difference.drop.is_node());

        const held = decisions.combine(.except, .{ difference.of, difference.drop });

        if (difference.drop == .always) assert(held == .never);

        return held;
    }

    pub fn covers(decisions: *Decisions, difference: Difference) bool {
        assert(decisions.node_count >= terminal_count);
        assert(decisions.node_count <= node_count_max);
        assert(difference.of.is_node());
        assert(difference.drop.is_node());

        return !decisions.except(difference).possible();
    }

    pub fn overlap(decisions: *Decisions, pair: [2]Guard) bool {
        assert(decisions.node_count >= terminal_count);
        assert(decisions.node_count <= node_count_max);
        assert(pair[0].is_node());
        assert(pair[1].is_node());

        return decisions.both(pair).possible();
    }

    pub fn variable(decisions: *Decisions) Guard {
        assert(decisions.variable_count <= variable_count_max);
        assert(decisions.node_count >= terminal_count);

        if (decisions.pinned) |held| return if (held) .always else .never;

        if (decisions.variable_count == variable_count_max) {
            decisions.exhausted = true;

            return .never;
        }

        if (decisions.variable_count == 0) decisions.tables_clear();

        const index = decisions.variable_count;

        decisions.variable_count += 1;

        return decisions.node_of(&.{
            .high = .always,
            .low = .never,
            .next = 0,
            .variable = @intCast(index),
        });
    }

    fn tables_clear(decisions: *Decisions) void {
        assert(decisions.variable_count == 0);
        assert(decisions.node_count == terminal_count);

        decisions.buckets = @splat(0);
        decisions.cache_clear();
    }

    fn cache_clear(decisions: *Decisions) void {
        assert(decisions.node_count >= terminal_count);
        assert(cached_count > 0);

        decisions.cached = @splat(.{
            .left = .never,
            .operation = .unused,
            .result = .never,
            .right = .never,
        });
    }

    fn combine(decisions: *Decisions, operation: Operation, pair: [2]Guard) Guard {
        assert(operation != .unused);
        assert(pair[0].is_node());
        assert(pair[1].is_node());

        if (settled(operation, pair)) |held| return held;
        if (decisions.exhausted) return .never;

        const frames = &decisions.frames;
        var depth: u32 = 1;
        var result: Guard = .never;

        frames[0] = .{ .low = .never, .pair = pair, .stage = .opened, .variable = 0 };

        for (0..iteration_count_max) |_| {
            if (depth == 0) break;

            const frame = &frames[depth - 1];

            switch (frame.stage) {
                .opened => {
                    if (decisions.known(operation, frame.pair)) |held| {
                        result = held;
                        depth -= 1;

                        continue;
                    }

                    if (!decisions.step_spend()) return .never;

                    frame.variable = decisions.variable_first(frame.pair);
                    frame.stage = .low;
                    frames[depth] = decisions.cofactor(frame, .low);
                    depth += 1;
                },
                .low => {
                    frame.low = result;
                    frame.stage = .high;
                    frames[depth] = decisions.cofactor(frame, .high);
                    depth += 1;
                },
                .high => {
                    result = decisions.node_of(&.{
                        .high = result,
                        .low = frame.low,
                        .next = 0,
                        .variable = frame.variable,
                    });

                    decisions.remember(operation, frame.pair, result);
                    depth -= 1;
                },
            }
        } else unreachable;

        return result;
    }

    fn step_spend(decisions: *Decisions) bool {
        assert(decisions.step_count <= step_count_max);

        if (decisions.step_count == step_count_max) decisions.exhausted = true;
        if (decisions.exhausted) return false;

        decisions.step_count += 1;

        assert(decisions.step_count <= step_count_max);

        return true;
    }

    fn variable_first(decisions: *const Decisions, pair: [2]Guard) u16 {
        assert(pair[0].is_node());
        assert(pair[1].is_node());

        const left = decisions.nodes[@backingInt(pair[0])].variable;
        const right = decisions.nodes[@backingInt(pair[1])].variable;
        const held = @min(left, right);

        assert(held < decisions.variable_count);
        assert(held != variable_terminal);

        return held;
    }

    fn cofactor(decisions: *const Decisions, frame: *const Frame, side: enum { low, high }) Frame {
        assert(frame.variable < decisions.variable_count);

        var pair = frame.pair;

        for (&pair) |*held| {
            const node = &decisions.nodes[@backingInt(held.*)];

            assert(node.variable >= frame.variable);

            if (node.variable != frame.variable) continue;

            held.* = switch (side) {
                .high => node.high,
                .low => node.low,
            };
        }

        return .{ .low = .never, .pair = pair, .stage = .opened, .variable = 0 };
    }

    fn known(decisions: *const Decisions, operation: Operation, pair: [2]Guard) ?Guard {
        assert(operation != .unused);
        assert(pair[0].is_node());
        assert(pair[1].is_node());

        if (settled(operation, pair)) |held| return held;

        const key = ordered(operation, pair);
        const cached = &decisions.cached[cached_index(operation, key)];

        if (cached.operation != operation) return null;
        if (cached.left != key[0]) return null;
        if (cached.right != key[1]) return null;

        assert(@backingInt(cached.result) < decisions.node_count);

        return cached.result;
    }

    fn remember(
        decisions: *Decisions,
        operation: Operation,
        pair: [2]Guard,
        result: Guard,
    ) void {
        assert(operation != .unused);
        assert(@backingInt(result) < decisions.node_count);
        assert(pair[0].is_node());
        assert(pair[1].is_node());

        const key = ordered(operation, pair);

        decisions.cached[cached_index(operation, key)] = .{
            .left = key[0],
            .operation = operation,
            .result = result,
            .right = key[1],
        };
    }

    fn node_of(decisions: *Decisions, wanted: *const Node) Guard {
        assert(wanted.variable < variable_count_max);
        assert(decisions.variable_count > 0);

        if (wanted.low == wanted.high) return wanted.low;

        const bucket = bucket_index(wanted);
        var cursor = decisions.buckets[bucket];

        for (0..decisions.node_count) |_| {
            if (cursor == 0) break;

            const held = &decisions.nodes[cursor];

            if (held.variable == wanted.variable) {
                if (held.low == wanted.low) {
                    if (held.high == wanted.high) return @fromBackingInt(cursor);
                }
            }

            cursor = held.next;
        }

        if (decisions.node_count == node_count_max) {
            decisions.exhausted = true;

            return .never;
        }

        const index: u16 = @intCast(decisions.node_count);

        decisions.nodes[index] = .{
            .high = wanted.high,
            .low = wanted.low,
            .next = decisions.buckets[bucket],
            .variable = wanted.variable,
        };
        decisions.buckets[bucket] = index;
        decisions.node_count += 1;

        return @fromBackingInt(index);
    }

    pub fn revive(decisions: *Decisions) void {
        assert(decisions.step_count <= step_count_max);

        decisions.exhausted = false;
        decisions.step_count = 0;

        assert(!decisions.exhausted);
    }

    pub fn crowded(decisions: *const Decisions) bool {
        assert(decisions.node_count <= node_count_max);
        assert(node_count_crowded < node_count_max);

        return decisions.node_count > node_count_crowded;
    }

    pub fn marking_begin(decisions: *Decisions) void {
        assert(decisions.node_count >= terminal_count);
        assert(decisions.node_count <= node_count_max);

        decisions.marks = .empty;
        decisions.marks.set(@backingInt(Guard.never));
        decisions.marks.set(@backingInt(Guard.always));
    }

    pub fn mark(decisions: *Decisions, guard: Guard) void {
        assert(@backingInt(guard) < decisions.node_count);
        assert(decisions.node_count <= node_count_max);

        decisions.marks.set(@backingInt(guard));
    }

    fn marks_spread(decisions: *Decisions, count: u32) void {
        assert(count <= decisions.node_count);

        var index = count;

        for (0..count) |_| {
            index -= 1;

            if (index < terminal_count) break;
            if (!decisions.marks.isSet(index)) continue;

            const node = &decisions.nodes[index];

            assert(@backingInt(node.low) < index);
            assert(@backingInt(node.high) < index);

            decisions.marks.set(@backingInt(node.low));
            decisions.marks.set(@backingInt(node.high));
        }
    }

    pub fn collect(decisions: *Decisions) void {
        assert(decisions.marks.isSet(@backingInt(Guard.always)));

        const count = decisions.node_count;

        decisions.marks_spread(count);
        decisions.buckets = @splat(0);
        decisions.cache_clear();
        decisions.forwards[0] = .never;
        decisions.forwards[1] = .always;
        decisions.node_count = terminal_count;

        for (terminal_count..count) |index| {
            if (!decisions.marks.isSet(index)) continue;

            const node = decisions.nodes[index];

            decisions.forwards[index] = decisions.node_of(&.{
                .high = decisions.forwards[@backingInt(node.high)],
                .low = decisions.forwards[@backingInt(node.low)],
                .next = 0,
                .variable = node.variable,
            });
        }

        assert(decisions.node_count <= count);
    }

    pub fn forward(decisions: *const Decisions, guard: Guard) Guard {
        assert(decisions.marks.isSet(@backingInt(guard)));

        const held = decisions.forwards[@backingInt(guard)];

        assert(@backingInt(held) < decisions.node_count);

        return held;
    }

    pub fn support(decisions: *Decisions, guard: Guard) VariableSet {
        assert(@backingInt(guard) < decisions.node_count);

        const count = @as(u32, @backingInt(guard)) + 1;
        var held: VariableSet = .empty;

        decisions.marking_begin();
        decisions.mark(guard);
        decisions.marks_spread(count);

        for (terminal_count..@max(count, terminal_count)) |index| {
            if (decisions.marks.isSet(index)) held.set(decisions.nodes[index].variable);
        }

        assert(held.count() <= decisions.variable_count);

        return held;
    }

    pub fn exists(decisions: *Decisions, guard: Guard, dropped: *const VariableSet) Guard {
        assert(@backingInt(guard) < decisions.node_count);

        const count = @as(u32, @backingInt(guard)) + 1;

        if (count <= terminal_count) return guard;

        decisions.marking_begin();
        decisions.mark(guard);
        decisions.marks_spread(count);
        decisions.forwards[0] = .never;
        decisions.forwards[1] = .always;

        for (terminal_count..count) |index| {
            if (!decisions.marks.isSet(index)) continue;

            const node = decisions.nodes[index];
            const high = decisions.forwards[@backingInt(node.high)];
            const low = decisions.forwards[@backingInt(node.low)];

            decisions.forwards[index] = if (dropped.isSet(node.variable))
                decisions.either(.{ low, high })
            else
                decisions.node_of(&.{
                    .high = high,
                    .low = low,
                    .next = 0,
                    .variable = node.variable,
                });

            if (decisions.exhausted) return .never;
        }

        return decisions.forwards[count - 1];
    }
};

const bucket_bits = 15;
const bucket_count: u32 = 1 << bucket_bits;
const cached_bits = 13;
const cached_count: u32 = 1 << cached_bits;
const iteration_count_max: u32 = 4 * step_count_max;
const node_count_crowded: u32 = node_count_max / 4 * 3;
const node_count_max: u32 = 1 << 15;
const step_count_max: u32 = 1 << 22;
const terminal_count: u32 = 2;
pub const variable_count_max: u32 = 1 << 13;
const variable_terminal: u16 = std.math.maxInt(u16);
const hash_multiplier: u64 = 0x9E37_79B9_7F4A_7C15;

fn settled(operation: Decisions.Operation, pair: [2]Guard) ?Guard {
    assert(operation != .unused);
    assert(pair[0].is_node());
    assert(pair[1].is_node());

    const left = pair[0];
    const right = pair[1];

    switch (operation) {
        .both => {
            if (left == .never) return .never;
            if (right == .never) return .never;
            if (left == .always) return right;
            if (right == .always) return left;
            if (left == right) return left;
        },
        .either => {
            if (left == .always) return .always;
            if (right == .always) return .always;
            if (left == .never) return right;
            if (right == .never) return left;
            if (left == right) return left;
        },
        .except => {
            if (left == .never) return .never;
            if (right == .always) return .never;
            if (right == .never) return left;
            if (left == right) return .never;
        },
        .unused => unreachable,
    }

    return null;
}

fn ordered(operation: Decisions.Operation, pair: [2]Guard) [2]Guard {
    assert(operation != .unused);
    assert(pair[0].is_node());
    assert(pair[1].is_node());

    if (operation == .except) return pair;
    if (@backingInt(pair[0]) <= @backingInt(pair[1])) return pair;
    return .{ pair[1], pair[0] };
}

fn cached_index(operation: Decisions.Operation, key: [2]Guard) u32 {
    assert(operation != .unused);
    assert(key[0].is_node());

    const packed_key = @as(u64, @backingInt(operation)) << 32 |
        @as(u64, @backingInt(key[0])) << 16 |
        @backingInt(key[1]);
    const held: u32 = @intCast((packed_key *% hash_multiplier) >> (64 - cached_bits));

    assert(held < cached_count);

    return held;
}

fn bucket_index(node: *const Decisions.Node) u32 {
    assert(node.variable < variable_count_max);

    const packed_key = @as(u64, node.variable) << 32 |
        @as(u64, @backingInt(node.low)) << 16 |
        @backingInt(node.high);
    const held: u32 = @intCast((packed_key *% hash_multiplier) >> (64 - bucket_bits));

    assert(held < bucket_count);

    return held;
}

fn table_of(decisions: *const Decisions, guard: Guard) u64 {
    assert(@backingInt(guard) < decisions.node_count);

    var table: u64 = 0;

    for (0..64) |row| {
        var cursor = guard;

        for (0..checked_variable_count + 1) |_| {
            if (@backingInt(cursor) < terminal_count) break;

            const node = &decisions.nodes[@backingInt(cursor)];
            const taken = row >> @intCast(node.variable) & 1 == 1;

            cursor = if (taken) node.high else node.low;
        } else unreachable;

        if (cursor == .always) table |= @as(u64, 1) << @intCast(row);
    }

    if (guard == .always) assert(table == std.math.maxInt(u64));

    return table;
}

fn checked_step(decisions: *Decisions, random: *Random, held: *[checked_count]Checked) void {
    const left = held[random.below(checked_count)];
    const right = held[random.below(checked_count)];

    held[random.below(checked_count)] = switch (random.below(3)) {
        0 => .{
            .guard = decisions.both(.{ left.guard, right.guard }),
            .table = left.table & right.table,
        },
        1 => .{
            .guard = decisions.either(.{ left.guard, right.guard }),
            .table = left.table | right.table,
        },
        2 => .{
            .guard = decisions.except(.{ .drop = right.guard, .of = left.guard }),
            .table = left.table & ~right.table,
        },
        else => unreachable,
    };
}

fn table_quantified(table: u64, column: u32) u64 {
    assert(column < checked_variable_count);

    const shift: u6 = @intCast(@as(u32, 1) << @intCast(column));
    const high = table & checked_columns[column];
    const low = table & ~checked_columns[column];
    const held = high | high >> shift | low | low << shift;

    assert(held & table == table);

    return held;
}

test "guards combine, collect, and quantify as their truth tables do" {
    const gpa = std.testing.allocator;
    const decisions = try gpa.create(Decisions);
    defer gpa.destroy(decisions);

    var random: Random = .init(0x51ED_270B_6996_1E71);

    for (0..8) |_| {
        decisions.reset();

        var held: [checked_count]Checked = @splat(.{ .guard = .always, .table = ~@as(u64, 0) });

        for (checked_columns, held[0..checked_columns.len]) |column, *checked| {
            checked.* = .{ .guard = decisions.variable(), .table = column };
        }

        for (0..512) |step| {
            checked_step(decisions, &random, &held);

            if (step % 128 != 127) continue;

            decisions.marking_begin();

            for (held) |checked| decisions.mark(checked.guard);

            decisions.collect();

            for (&held) |*checked| checked.guard = decisions.forward(checked.guard);
        }

        for (held) |checked| {
            const column = random.below(checked_variable_count);
            var dropped: VariableSet = .empty;

            dropped.set(column);

            const quantified = decisions.exists(checked.guard, &dropped);

            try std.testing.expectEqual(checked.table, table_of(decisions, checked.guard));
            try std.testing.expectEqual(
                table_quantified(checked.table, column),
                table_of(decisions, quantified),
            );
        }
    }
}

const Checked = struct {
    guard: Guard,
    table: u64,
};

const checked_count: u32 = 48;
const checked_variable_count: u32 = 6;

const checked_columns = [checked_variable_count]u64{
    0xAAAA_AAAA_AAAA_AAAA,
    0xCCCC_CCCC_CCCC_CCCC,
    0xF0F0_F0F0_F0F0_F0F0,
    0xFF00_FF00_FF00_FF00,
    0xFFFF_0000_FFFF_0000,
    0xFFFF_FFFF_0000_0000,
};

test "equal conditions share one guard and opposite ones cover each other" {
    const gpa = std.testing.allocator;
    const decisions = try gpa.create(Decisions);
    defer gpa.destroy(decisions);

    decisions.reset();

    const left = decisions.variable();
    const right = decisions.variable();
    const joined = decisions.both(.{ left, right });
    const kept = decisions.except(.{ .drop = right, .of = left });

    try std.testing.expectEqual(left, decisions.either(.{ joined, kept }));
    try std.testing.expect(!decisions.overlap(.{ joined, kept }));
    try std.testing.expect(decisions.covers(.{ .drop = left, .of = joined }));
    try std.testing.expect(!decisions.covers(.{ .drop = joined, .of = left }));
    try std.testing.expect(decisions.support(joined).eql(blk: {
        var wanted: VariableSet = .empty;

        wanted.set(0);
        wanted.set(1);

        break :blk wanted;
    }));
}

test "a table out of nodes says so instead of answering" {
    const gpa = std.testing.allocator;
    const decisions = try gpa.create(Decisions);
    defer gpa.destroy(decisions);

    decisions.reset();

    var parity: Guard = .never;

    for (0..variable_count_max) |_| {
        const next = decisions.variable();
        const raised = decisions.except(.{ .drop = parity, .of = next });
        const kept = decisions.except(.{ .drop = next, .of = parity });

        parity = decisions.either(.{ raised, kept });

        if (decisions.exhausted) break;
    }

    try std.testing.expect(decisions.exhausted);
    try std.testing.expect(decisions.node_count <= node_count_max);
}

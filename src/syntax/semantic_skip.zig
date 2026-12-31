const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Random = @import("../testing/random.zig");

pub fn SemanticSkipType(comptime order_count: u32) type {
    comptime assert(order_count > 0);

    return struct {
        entries: ArrayType(Entry),

        const SemanticSkip = @This();

        const Entry = struct {
            depth: u32,
            order_min: Orders,
            target: u32,
        };

        pub const Link = struct {
            orders: Orders,
            previous: u32,
        };

        pub const Orders = [order_count]u32;

        pub const Query = struct {
            order_max: u32,
            slot: u32,
        };

        pub fn init(gpa: std.mem.Allocator, count_max: u32) std.mem.Allocator.Error!SemanticSkip {
            assert(count_max > 0);
            assert(count_max < none);

            return .{ .entries = try .init(gpa, count_max) };
        }

        pub fn deinit(skip: *SemanticSkip, gpa: std.mem.Allocator) void {
            assert(skip.entries.capacity() > 0);
            assert(skip.entries.count() <= skip.entries.capacity());

            skip.entries.deinit(gpa);
            skip.* = undefined;
        }

        pub fn clear(skip: *SemanticSkip) void {
            skip.entries.clear();

            assert(skip.entries.count() == 0);
            assert(skip.entries.capacity() > 0);
        }

        pub fn count(skip: *const SemanticSkip) u32 {
            const result = skip.entries.count();

            assert(result <= skip.entries.capacity());

            return result;
        }

        pub fn past(skip: *const SemanticSkip, index: u32, query: *const Query) ?u32 {
            assert(index < skip.count());
            assert(query.slot < order_count);

            const entry = skip.entries.get(index);

            assert(entry.target == none or entry.target < index);

            return if (entry.order_min[query.slot] > query.order_max) entry.target else null;
        }

        pub fn push(skip: *SemanticSkip, link: *const Link) void {
            assert(!skip.entries.full());
            assert(link.previous == none or link.previous < skip.count());

            skip.entries.push(skip.entry_of(link));
        }

        fn depth_of(skip: *const SemanticSkip, index: u32) u32 {
            assert(index == none or index < skip.count());

            const result = if (index == none) 0 else skip.entries.get(index).depth;

            assert(result <= skip.count());

            return result;
        }

        fn entry_of(skip: *const SemanticSkip, link: *const Link) Entry {
            const previous = link.previous;

            assert(previous == none or previous < skip.count());

            const near: Entry = .{
                .depth = skip.depth_of(previous) + 1,
                .order_min = link.orders,
                .target = previous,
            };

            if (previous == none) return near;

            const first = skip.entries.get(previous);
            if (first.target == none) return near;

            const second = skip.entries.get(first.target);
            const step_first = first.depth - skip.depth_of(first.target);
            const step_second = second.depth - skip.depth_of(second.target);

            assert(step_first > 0);
            assert(step_second > 0);

            if (step_first != step_second) return near;

            var order_min = link.orders;

            for (&order_min, first.order_min, second.order_min) |*order, near_min, far_min| {
                order.* = @min(order.*, near_min, far_min);
            }

            return .{ .depth = near.depth, .order_min = order_min, .target = second.target };
        }
    };
}

const none = std.math.maxInt(u32);

test "a skip search finds the newest entry a linear walk finds" {
    const gpa = std.testing.allocator;
    const count_max = 512;
    var random: Random = .init(0x5C17);
    var skip: SemanticSkipType(3) = try .init(gpa, count_max);
    defer skip.deinit(gpa);

    for (0..64) |_| {
        var orders: [count_max][3]u32 = undefined;
        var previous: [count_max]u32 = undefined;
        var heads: [3]u32 = @splat(none);

        skip.clear();

        for (0..count_max) |index| {
            const head = &heads[random.below(heads.len)];
            const order: u32 = @intCast(index / 2 + random.below(40));

            orders[index] = .{
                order,
                @max(order, 100),
                if (random.below(16) == 0) order else none,
            };

            previous[index] = head.*;
            skip.push(&.{ .orders = orders[index], .previous = head.* });
            head.* = @intCast(index);
        }

        for (0..heads.len * 3) |round| {
            const order_max: u32 = @intCast(random.below(300));
            const slot: u32 = @intCast(round % 3);
            var linear = heads[@divFloor(round, 3)];
            var found = linear;

            for (0..count_max) |_| {
                if (linear == none) break;
                if (orders[linear][slot] <= order_max) break;

                linear = previous[linear];
            }

            for (0..count_max) |_| {
                if (found == none) break;

                if (skip.past(found, &.{ .order_max = order_max, .slot = slot })) |target| {
                    found = target;
                } else if (orders[found][slot] > order_max) {
                    found = previous[found];
                } else {
                    break;
                }
            }

            try std.testing.expectEqual(linear, found);
        }
    }
}

test "a skip search over one long chain takes few steps" {
    const gpa = std.testing.allocator;
    const count_max = 1 << 16;
    var skip: SemanticSkipType(2) = try .init(gpa, count_max);
    defer skip.deinit(gpa);

    for (0..count_max) |index| {
        const order: u32 = @intCast(index);

        skip.push(&.{
            .orders = .{ order, if (index == 0) 0 else none },
            .previous = if (index == 0) none else order - 1,
        });
    }

    for ([_]u32{ 0, 1, 1000, 32767, 32768, 65534 }) |order_max| {
        for ([_]u32{ order_max, 0 }, 0..) |expected, slot| {
            const query: SemanticSkipType(2).Query = .{
                .order_max = order_max,
                .slot = @intCast(slot),
            };
            var found: u32 = count_max - 1;
            var steps: u32 = 0;

            for (0..count_max) |_| {
                if (found <= expected) break;

                found = skip.past(found, &query) orelse found - 1;
                steps += 1;
            }

            try std.testing.expectEqual(expected, found);
            try std.testing.expect(steps <= 64);
        }
    }
}

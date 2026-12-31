const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Kind = @import("kind.zig").Kind;
const TreeType = @import("../tree.zig").TreeType;
const none = @import("../semantic.zig").none;
const Tree = TreeType(Kind);

pub const EvaluationOrder = struct {
    assign_last_node: u32,
    assign_last_value: u32,
    call_count: u32,
    calls: [permuted_call_depth_max]u32,
    shifts: *ArrayType(Shift),
    tree: *const Tree,

    pub const Shift = struct {
        call: u32,
        total: i32,

        pub const unknown: Shift = .{ .call = none, .total = shift_unknown };
    };

    pub fn init(tree: *const Tree, shifts: *ArrayType(Shift)) EvaluationOrder {
        assert(tree.count() <= shifts.capacity());

        shifts.clear();

        for (0..tree.count()) |_| shifts.push(.unknown);

        assert(shifts.count() == tree.count());

        return .{
            .assign_last_node = none,
            .assign_last_value = none,
            .call_count = 0,
            .calls = undefined,
            .shifts = shifts,
            .tree = tree,
        };
    }

    pub fn order_of(order: *EvaluationOrder, node: u32) u32 {
        if (node != none) assert(node < order.tree.count());
        if (node == none) return none;

        const count = order.tree.count();
        const position = @as(i64, node) + order.shift_total(node);

        assert(position >= 0);
        assert(position < count);

        return @intCast(position);
    }

    pub fn call_enter(order: *EvaluationOrder, node: u32) void {
        const count = order.call_count;

        assert(order.kind_of(node) == .call);
        assert(count <= permuted_call_depth_max);

        if (count == permuted_call_depth_max) return;
        if (!order.call_permuted(node)) return;

        @memset(order.shifts.slice()[node..order.subtree_end(node)], .unknown);

        order.calls[count] = node;
        order.call_count = count + 1;
    }

    pub fn call_leave(order: *EvaluationOrder, node: u32) void {
        const count = order.call_count;

        assert(order.kind_of(node) == .call);
        assert(count <= permuted_call_depth_max);

        if (count == 0) return;
        if (order.calls[count - 1] != node) return;

        order.call_count = count - 1;
    }

    pub fn assign_enter(order: *EvaluationOrder, node: u32) void {
        assert(node < order.tree.count());
        assert(order.kind_of(node) == .assign);

        if (order.tree.child_first_of(node) == null) return;

        order.assign_last_node = node;
        order.assign_last_value = order.child_last(node);
    }

    pub fn subtree_end(order: *const EvaluationOrder, node: u32) u32 {
        assert(node < none);

        const tree = order.tree;
        var held = node;

        assert(node < tree.count());

        for (0..tree.count()) |_| {
            if (tree.sibling_next_of(held)) |next| return next;

            held = tree.parent_of(held) orelse return tree.count();
        }

        return tree.count();
    }

    fn call_held(order: *const EvaluationOrder, node: u32) bool {
        assert(order.call_count <= permuted_call_depth_max);

        for (order.calls[0..order.call_count]) |held| {
            if (held == node) return true;
        }

        return false;
    }

    fn call_permuted(order: *const EvaluationOrder, node: u32) bool {
        assert(node < none);

        const tree = order.tree;
        const callee = tree.child_first_of(node) orelse return false;
        var argument = tree.sibling_next_of(callee);
        var keyworded = false;

        assert(order.kind_of(node) == .call);

        for (0..tree.count()) |_| {
            const held = argument orelse return false;

            if (tree.kind_at(held) == .keyword) {
                keyworded = true;
            } else if (keyworded) {
                return true;
            } else {}

            argument = tree.sibling_next_of(held);
        }

        return false;
    }

    fn call_shift(order: *const EvaluationOrder, pair: NodePair) i64 {
        assert(order.kind_of(pair.parent) == .call);
        assert(pair.child < none);

        const node = pair.parent;
        const child = pair.child;
        const tree = order.tree;
        const keyword = tree.kind_at(child) == .keyword;
        const end = order.subtree_end(node);
        var argument = tree.sibling_next_of(tree.child_first_of(node).?);
        var passed = false;
        var shift: i64 = 0;

        assert(tree.parent_of(child) == node);

        for (0..tree.count()) |_| {
            const held = argument orelse break;
            const next = tree.sibling_next_of(held);
            const size = @as(i64, next orelse end) - held;
            const named = tree.kind_at(held) == .keyword;

            if (held == child) {
                passed = true;
            } else if (passed) {
                if (keyword) {
                    if (!named) shift += size;
                }
            } else {
                if (!keyword) {
                    if (named) shift -= size;
                }
            }

            argument = next;
        }

        assert(passed);
        assert(@abs(shift) < end - node);

        return shift;
    }

    fn calls_open_at(order: *const EvaluationOrder, node: u32) ?u32 {
        const count = order.call_count;

        assert(count <= permuted_call_depth_max);

        for (0..count) |offset| {
            const index = count - 1 - offset;
            if (order.calls[index] != node) continue;

            const open: u32 = @intCast(index + 1);

            assert(open <= count);

            return open;
        }

        return null;
    }

    fn child_last(order: *const EvaluationOrder, node: u32) u32 {
        assert(node < none);

        const tree = order.tree;
        var held = tree.child_first_of(node).?;

        for (0..tree.count()) |_| {
            held = tree.sibling_next_of(held) orelse return held;
        }

        return held;
    }

    fn order_shift(order: *const EvaluationOrder, pair: NodePair) i64 {
        assert(pair.parent < none);
        assert(pair.child < none);

        const parent = pair.parent;
        const child = pair.child;
        const tree = order.tree;
        const first = tree.child_first_of(parent) orelse return 0;
        const second = tree.sibling_next_of(first) orelse return 0;
        const head = @as(i64, second) - first;

        assert(child >= first);
        assert(tree.parent_of(child) == parent);

        const shift: i64 = switch (order.kind_of(parent)) {
            .async_for, .aug_assign, .comprehension, .@"for", .if_exp, .named_expr => moved: {
                if (child == second) break :moved -head;
                if (child != first) break :moved 0;

                const after = tree.sibling_next_of(second) orelse order.subtree_end(parent);
                break :moved @as(i64, after) - second;
            },
            .ann_assign, .generator_exp, .list_comp, .set_comp => moved: {
                if (child == first) {
                    break :moved order.width_from(.{ .parent = parent, .start = second });
                }

                break :moved -head;
            },
            .dict_comp => moved: {
                if (tree.kind_at(second) == .comprehension) {
                    if (child == first) {
                        break :moved order.width_from(.{ .parent = parent, .start = second });
                    }

                    break :moved -head;
                }

                const third = tree.sibling_next_of(second) orelse break :moved 0;
                const entry = child == first or child == second;

                if (entry) break :moved order.width_from(.{ .parent = parent, .start = third });
                break :moved -(@as(i64, third) - first);
            },
            .assign => moved: {
                const value = if (order.assign_last_node == parent)
                    order.assign_last_value
                else
                    order.child_last(parent);

                if (child == value) break :moved -(@as(i64, value) - first);
                break :moved order.width_from(.{ .parent = parent, .start = value });
            },
            .call => moved: {
                if (child == first) break :moved 0;
                if (!order.call_held(parent)) break :moved 0;
                break :moved order.call_shift(.{ .child = child, .parent = parent });
            },
            else => 0,
        };

        assert(@abs(shift) < tree.count());

        return shift;
    }

    fn shift_known(order: *const EvaluationOrder, node: u32) ?Shift {
        assert(node < order.tree.count());

        const shift = order.shifts.get(node);
        if (shift.total == shift_unknown) return null;
        if (shift.call == none) return shift;

        return if (order.call_held(shift.call)) shift else null;
    }

    fn shift_total(order: *EvaluationOrder, node: u32) i64 {
        const count = order.tree.count();

        assert(node < count);

        var calls_open: ?u32 = null;
        var child = node;
        var total: i64 = 0;

        for (0..count) |_| {
            if (calls_open == null) {
                if (child != node) calls_open = order.calls_open_at(child);
            }

            if (order.shift_known(child)) |known| {
                total += known.total;
                if (calls_open == null) calls_open = order.calls_open_at(known.call);

                break;
            }

            const parent = order.tree.parent_of(child) orelse break;

            total += order.order_shift(.{ .child = child, .parent = parent });
            child = parent;
        }

        order.shifts_record(.{ .child = node, .parent = child }, .{
            .calls_open = calls_open orelse 0,
            .total = total,
        });

        assert(@abs(total) < count);

        return total;
    }

    fn shifts_record(order: *EvaluationOrder, path: NodePair, found: ShiftFound) void {
        assert(path.parent <= path.child);
        assert(found.calls_open <= order.call_count);

        const shifts = order.shifts.slice();
        var calls_open = found.calls_open;
        var child = path.child;
        var total = found.total;

        for (0..order.tree.count()) |_| {
            if (child == path.parent) break;

            if (calls_open > 0) {
                if (order.calls[calls_open - 1] == child) calls_open -= 1;
            }

            const call = if (calls_open > 0) order.calls[calls_open - 1] else none;

            shifts[child] = .{ .call = call, .total = @intCast(total) };

            const parent = order.tree.parent_of(child) orelse break;

            if (parent != path.parent) {
                total -= order.order_shift(.{ .child = child, .parent = parent });
            }

            child = parent;
        }
    }

    fn width_from(order: *const EvaluationOrder, range: SubtreeRange) i64 {
        assert(range.start > range.parent);

        const end = order.subtree_end(range.parent);

        assert(end > range.start);

        return end - range.start;
    }

    fn kind_of(order: *const EvaluationOrder, node: u32) Kind {
        assert(node < order.tree.count());

        const kind = order.tree.kind_at(node);

        assert(kind.is_node());

        return kind;
    }
};

const NodePair = struct {
    child: u32,
    parent: u32,
};

const ShiftFound = struct {
    calls_open: u32,
    total: i64,
};

const SubtreeRange = struct {
    parent: u32,
    start: u32,
};

const permuted_call_depth_max: u32 = 1 << 6;
const shift_unknown: i32 = std.math.minInt(i32);

const std = @import("std");
const assert = std.debug.assert;
const Assignment = @import("flow.zig").Assignment;
const Flow = @import("flow.zig").Flow;
const Kind = @import("kind.zig").Kind;
const Tree = @import("../tree.zig").TreeType(Kind);
const View = @import("ast.zig").View;
const sort = @import("../../stdx.zig").sort;

const Counted = struct {
    count: u32,
    star_first: ?u32,
    star_last: ?u32,
};

const Pair = struct {
    target: u32,
    value: u32,
};

const Range = struct {
    count: u32,
    target: u32,
    value: u32,
};

const Pairing = struct {
    ranges: [range_count_max]Range = undefined,
    ranges_count: u32 = 0,
    value: Counted = undefined,
    value_node: ?u32 = null,

    fn push(pairing: *Pairing, range: Range) void {
        assert(range.target < range.value);
        assert(pairing.ranges_count <= range_count_max);

        if (range.count == 0) return;
        if (pairing.ranges_count == range_count_max) return;

        pairing.ranges[pairing.ranges_count] = range;
        pairing.ranges_count += 1;
    }

    fn next(pairing: *Pairing, tree: *const Tree) ?Pair {
        assert(pairing.ranges_count <= range_count_max);

        if (pairing.ranges_count == 0) return null;

        const range = &pairing.ranges[pairing.ranges_count - 1];
        const pair: Pair = .{ .target = range.target, .value = range.value };

        assert(range.count > 0);

        if (range.count == 1) {
            pairing.ranges_count -= 1;
        } else {
            range.count -= 1;
            range.target = tree.sibling_next_of(pair.target).?;
            range.value = tree.sibling_next_of(pair.value).?;
        }

        return pair;
    }

    fn value_counted(pairing: *Pairing, tree: *const Tree, value: u32) Counted {
        assert(value < tree.count());
        assert(is_sequence(tree.kind_at(value)));

        if (pairing.value_node != value) {
            pairing.value = counted_of(tree, value);
            pairing.value_node = value;
        }

        return pairing.value;
    }
};

const child_count_max: u32 = 1 << 24;
const choice_count_max: u32 = 16;
const range_count_max: u32 = 4_096;
const wrapper_depth_max: u32 = 8;

pub fn collect(flow: *Flow, root: View) void {
    assert(root.node == 0);

    const tree = root.tree;
    var pairing: Pairing = .{};

    assert(flow.assignments.empty());

    for (0..tree.count()) |position| {
        const node: u32 = @intCast(position);

        switch (tree.kind_at(node)) {
            .ann_assign => annotated_collect(flow, root, node),
            .assign => assign_collect(flow, root, node, &pairing),
            .named_expr => named_collect(flow, root, node),
            else => {},
        }
    }

    sort.unstable(Assignment, flow.assignments.slice(), void, {}, assignment_before);

    assert(pairing.ranges_count == 0);
}

fn annotated_collect(flow: *Flow, root: View, node: u32) void {
    assert(root.node == 0);

    const tree = root.tree;

    assert(tree.kind_at(node) == .ann_assign);

    const target = tree.child_first_of(node) orelse return;
    const annotation = tree.sibling_next_of(target) orelse return;
    const value = tree.sibling_next_of(annotation) orelse return;

    assert(value > target);

    keep(flow, root, .{ .target = parenthesized_through(tree, target), .value = value });
}

fn named_collect(flow: *Flow, root: View, node: u32) void {
    assert(root.node == 0);

    const tree = root.tree;

    assert(tree.kind_at(node) == .named_expr);

    const target = tree.child_first_of(node) orelse return;
    const value = tree.sibling_next_of(target) orelse return;

    assert(value > target);

    keep(flow, root, .{ .target = target, .value = value });
}

fn assign_collect(flow: *Flow, root: View, node: u32, pairing: *Pairing) void {
    assert(root.node == 0);

    const tree = root.tree;

    assert(tree.kind_at(node) == .assign);
    assert(pairing.ranges_count == 0);

    const value = value_of(tree, node) orelse return;
    var target = tree.child_first_of(node);

    for (0..child_count_max) |_| {
        const held = target orelse return;
        if (held == value) return;

        pairing.push(.{ .count = 1, .target = held, .value = value });

        for (0..tree.count()) |_| {
            const pair = pairing.next(tree) orelse break;

            pair_expand(flow, root, pair, pairing);
        }

        assert(pairing.ranges_count == 0);

        target = tree.sibling_next_of(held);
    }
}

fn pair_expand(flow: *Flow, root: View, pair: Pair, pairing: *Pairing) void {
    assert(root.node == 0);
    assert(pair.target < pair.value);

    const tree = root.tree;
    const target = parenthesized_through(tree, pair.target);

    assert(target >= pair.target);

    if (!is_sequence(tree.kind_at(target))) {
        keep(flow, root, .{ .target = target, .value = pair.value });

        return;
    }

    const value = parenthesized_through(tree, pair.value);
    if (!is_sequence(tree.kind_at(value))) return;

    const targets = counted_of(tree, target);
    const values = pairing.value_counted(tree, value);

    if (targets.star_first != targets.star_last) return;

    const front = front_count_of(&.{ .targets = targets, .values = values }) orelse return;
    const back = back_count_of(&.{ .targets = targets, .values = values });

    if (back > 0) {
        pairing.push(.{
            .count = back,
            .target = child_at(tree, .{ .node = target, .skipped = targets.count - back }),
            .value = child_at(tree, .{ .node = value, .skipped = values.count - back }),
        });
    }

    if (front > 0) {
        pairing.push(.{
            .count = front,
            .target = child_at(tree, .{ .node = target, .skipped = 0 }),
            .value = child_at(tree, .{ .node = value, .skipped = 0 }),
        });
    }
}

fn front_count_of(options: *const struct { targets: Counted, values: Counted }) ?u32 {
    assert(options.targets.count <= child_count_max);
    assert(options.values.count <= child_count_max);

    if (options.values.star_first) |star| {
        return @min(star, options.targets.star_first orelse options.targets.count);
    }

    if (options.targets.star_first) |star| {
        if (options.values.count + 1 < options.targets.count) return null;

        return star;
    }

    if (options.targets.count != options.values.count) return null;

    return options.targets.count;
}

fn assignment_before(_: void, left: *const Assignment, right: *const Assignment) bool {
    assert(left.target < left.value);
    assert(right.target < right.value);

    if (left.target != right.target) return left.target < right.target;

    return left.value < right.value;
}

fn back_count_of(options: *const struct { targets: Counted, values: Counted }) u32 {
    assert(options.targets.count <= child_count_max);
    assert(options.values.count <= child_count_max);

    const front_targets = if (options.targets.star_first) |star|
        star + 1
    else if (options.values.star_first) |star|
        @min(star, options.targets.count)
    else
        options.targets.count;

    const front_values = if (options.values.star_last) |star| star + 1 else front_targets -| 1;
    const back_targets = options.targets.count - front_targets;
    const back_values = options.values.count -| front_values;
    const is_exact = options.targets.star_first == null and options.values.star_first == null;

    if (is_exact) assert(back_targets == 0);

    return @min(back_targets, back_values);
}

fn keep(flow: *Flow, root: View, pair: Pair) void {
    assert(root.node == 0);
    assert(pair.target < pair.value);

    const tree = root.tree;

    if (tree.kind_at(pair.target) != .name_node) return;

    var pending: [choice_count_max]u32 = undefined;
    var pending_count: u32 = 1;
    var is_direct = true;

    pending[0] = pair.value;

    for (0..choice_count_max) |_| {
        if (pending_count == 0) break;

        pending_count -= 1;

        const value = unwrapped(root, pending[pending_count]) orelse continue;

        switch (tree.kind_at(value)) {
            .lambda, .name_node => assignment_push(flow, .{
                .is_direct = is_direct,
                .target = pair.target,
                .value = value,
            }),
            .bool_op, .if_exp => {
                var choice = choice_first_of(tree, value);

                is_direct = false;

                for (0..choice_count_max) |_| {
                    const held = choice orelse break;
                    if (pending_count == choice_count_max) break;

                    pending[pending_count] = held;
                    pending_count += 1;
                    choice = choice_next_of(tree, .{ .choice = held, .node = value });
                }
            },
            else => {},
        }
    }
}

fn assignment_push(flow: *Flow, assignment: Assignment) void {
    assert(assignment.target < assignment.value);
    assert(flow.assignments.count() <= flow.assignments.capacity());

    if (flow.assignments.full()) {
        flow.is_truncated = true;

        return;
    }

    flow.assignments.push(assignment);
}

fn choice_first_of(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .bool_op or tree.kind_at(node) == .if_exp);

    return tree.child_first_of(node);
}

fn choice_next_of(tree: *const Tree, options: struct { choice: u32, node: u32 }) ?u32 {
    assert(options.node < options.choice);
    assert(tree.parent_of(options.choice) == options.node);

    const next = tree.sibling_next_of(options.choice) orelse return null;
    if (tree.kind_at(options.node) == .bool_op) return next;

    return tree.sibling_next_of(next);
}

fn unwrapped(root: View, start: u32) ?u32 {
    assert(root.node == 0);
    assert(start < root.tree.count());

    const tree = root.tree;
    var current = start;

    for (0..wrapper_depth_max) |_| {
        const next = switch (tree.kind_at(current)) {
            .call => wrapper_argument(root, current),
            .named_expr => tree.sibling_next_of(tree.child_first_of(current).?),
            .parenthesized => tree.child_first_of(current),
            else => return current,
        };

        current = next orelse return null;
    }

    return null;
}

fn wrapper_argument(root: View, node: u32) ?u32 {
    assert(root.node == 0);

    const tree = root.tree;

    assert(tree.kind_at(node) == .call);

    const callee = tree.child_first_of(node) orelse return null;
    const argument = tree.sibling_next_of(callee) orelse return null;
    if (tree.sibling_next_of(argument) != null) return null;

    assert(argument > callee);

    return switch (tree.kind_at(argument)) {
        .keyword, .starred => null,
        else => argument,
    };
}

fn parenthesized_through(tree: *const Tree, start: u32) u32 {
    assert(start < tree.count());

    var current = start;

    for (0..tree.count()) |_| {
        if (tree.kind_at(current) != .parenthesized) break;

        current = tree.child_first_of(current) orelse break;
    }

    assert(current >= start);

    return current;
}

fn value_of(tree: *const Tree, node: u32) ?u32 {
    assert(tree.kind_at(node) == .assign);

    var last = tree.child_first_of(node) orelse return null;
    const first = last;

    for (0..child_count_max) |_| {
        last = tree.sibling_next_of(last) orelse break;
    }

    assert(last >= first);

    return if (last == first) null else last;
}

fn child_at(tree: *const Tree, options: struct { node: u32, skipped: u32 }) u32 {
    assert(options.node < tree.count());
    assert(options.skipped <= child_count_max);

    var current = tree.child_first_of(options.node).?;

    for (0..options.skipped) |_| {
        current = tree.sibling_next_of(current).?;
    }

    assert(current > options.node);

    return current;
}

fn counted_of(tree: *const Tree, node: u32) Counted {
    assert(is_sequence(tree.kind_at(node)));

    var counted: Counted = .{ .count = 0, .star_first = null, .star_last = null };
    var child = tree.child_first_of(node);

    for (0..child_count_max) |_| {
        const held = child orelse break;

        if (tree.kind_at(held) == .starred) {
            if (counted.star_first == null) counted.star_first = counted.count;

            counted.star_last = counted.count;
        }

        counted.count += 1;
        child = tree.sibling_next_of(held);
    }

    assert(counted.count <= tree.count());

    return counted;
}

fn is_sequence(kind: Kind) bool {
    assert(kind.is_node());

    const result = kind == .list or kind == .tuple;

    if (result) assert(kind != .set);

    return result;
}

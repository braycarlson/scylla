const std = @import("std");
const assert = std.debug.assert;
const Checker = @import("checker.zig").Checker;
const Flags = @import("tasks.zig").Flags;
const Task = @import("tasks.zig").Task;
const expression = @import("expression.zig");
const identifier = @import("../identifier.zig");
const target = @import("target.zig");

pub fn argument(checker: *Checker, task: *const Task) void {
    const index = task.node;
    const node = checker.tree.at(index);
    var flags = task.flags;

    if (checker.tree.takes(index, .comma)) {
        assert(node.rule == .token);
    } else if (node.rule == .argument) {
        flags = pair(checker, task) orelse return;
    } else {
        if (is_misplaced(checker, index, flags)) return;

        checker.tasks.push(.{ .kind = .expression, .node = index });
    }

    checker.tasks.push(.{
        .anchor = task.anchor,
        .flags = flags,
        .kind = .arguments,
        .node = if (index == task.anchor) 0 else node.next,
    });
}

pub fn start(checker: *Checker, index: u32, is_class: bool) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);
    const is_list = node.rule == .arglist;
    const first = if (is_list) node.first else index;
    var item = first;

    for (0..if (is_list) node.count else 1) |_| {
        const held = checker.tree.at(item);
        const is_generator = held.rule == .argument and
            expression.has_clause(&checker.tree, .{ .index = item, .position = 1 });

        if (is_generator) {
            if (is_class) return checker.fail(item, .{ .format = "invalid syntax" });

            if (is_list) {
                return checker.fail(item, .{
                    .format = "Generator expression must be parenthesized",
                });
            }
        }

        item = held.next;
    }

    checker.tasks.push(.{ .anchor = index, .kind = .arguments, .node = first });
}

fn is_misplaced(checker: *Checker, index: u32, flags: Flags) bool {
    assert(index < checker.tree.count);

    if (!flags.has_keyword) return false;

    checker.fail(index, .{ .format = if (flags.has_unpacking)
        "positional argument follows keyword argument unpacking"
    else
        "positional argument follows keyword argument" });

    return true;
}

fn is_repeated(checker: *const Checker, options: struct { index: u32, list: u32 }) bool {
    assert(options.list < checker.tree.count);
    assert(options.index < checker.tree.count);

    const node = checker.tree.at(options.list);

    if (node.rule != .arglist) return false;

    const name = checker.text_of(checker.tree.at(options.index).first);
    var item = node.first;

    for (0..node.count) |_| {
        if (item == options.index) return false;

        const held = checker.tree.at(item);
        const is_keyword = held.rule == .argument and
            held.count == 3 and checker.tree.takes(
            checker.tree.child(.{ .parent = item, .position = 1 }),
            .equal,
        );

        if (is_keyword) {
            if (identifier.equal_for(
                &.{ .left = checker.text_of(held.first), .right = name },
                .py38,
            )) return true;
        }

        item = held.next;
    }

    unreachable;
}

fn keyword(checker: *Checker, task: *const Task) bool {
    const name = checker.tree.at(task.node).first;

    if (!target.is_name(&checker.tree, name)) {
        checker.fail(name, .{
            .format = "expression cannot contain assignment, perhaps you meant \"==\"?",
        });

        return false;
    }

    if (target.is_forbidden(checker, .{ .anchor = name, .name = name }, true)) return false;

    if (is_repeated(checker, .{ .index = task.node, .list = task.anchor })) {
        checker.fail(name, .{ .format = "keyword argument repeated" });

        return false;
    }

    checker.tasks.push(.{
        .kind = .expression,
        .node = checker.tree.child(.{ .parent = task.node, .position = 2 }),
    });

    return true;
}

fn pair(checker: *Checker, task: *const Task) ?Flags {
    const index = task.node;
    const first = checker.tree.child(.{ .parent = index, .position = 0 });
    const second = checker.tree.child(.{ .parent = index, .position = 1 });
    var flags = task.flags;

    if (expression.has_clause(&checker.tree, .{ .index = index, .position = 1 })) {
        expression.comprehension(checker, index);

        return flags;
    }

    if (checker.tree.takes(first, .star)) {
        if (flags.has_unpacking) {
            checker.fail(first, .{
                .format = "iterable argument unpacking follows keyword argument unpacking",
            });

            return null;
        }

        checker.tasks.push(.{ .kind = .expression, .node = second });
    } else if (checker.tree.takes(first, .star_star)) {
        checker.tasks.push(.{ .kind = .expression, .node = second });

        flags.has_keyword = true;
        flags.has_unpacking = true;
    } else if (checker.tree.takes(second, .colon_equal)) {
        if (is_misplaced(checker, first, flags)) return null;

        expression.named(checker, index);
    } else {
        if (!keyword(checker, task)) return null;

        flags.has_keyword = true;
    }

    return flags;
}

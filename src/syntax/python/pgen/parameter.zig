const std = @import("std");
const assert = std.debug.assert;
const Checker = @import("checker.zig").Checker;
const Flags = @import("tasks.zig").Flags;
const Task = @import("tasks.zig").Task;
const format_star = "named arguments must follow bare *";

pub fn start(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);
    const is_list = node.rule == .typedargslist or node.rule == .varargslist;

    checker.tasks.push(.{
        .anchor = index,
        .flags = .{ .is_complete = !is_list },
        .kind = .parameters,
        .node = if (is_list) node.first else index,
    });
}

pub fn step(checker: *Checker, task: *const Task) void {
    const index = task.node;
    const node = checker.tree.at(index);
    const following = if (task.flags.is_complete) 0 else node.next;
    var flags = task.flags;
    var next = following;

    if (is_parameter(checker, index)) {
        const has_default = checker.tree.takes(following, .equal);

        if (has_default) {
            const value = checker.tree.at(following).next;

            checker.tasks.push(.{ .kind = .expression, .node = value });

            next = checker.tree.at(value).next;
        }

        const is_misplaced = flags.has_default and !has_default and !flags.is_keyword_only;

        if (is_misplaced) {
            return checker.fail(task.anchor, .{
                .format = "non-default argument follows default argument",
            });
        }

        flags.has_default = flags.has_default or has_default;

        declare(checker, index, flags.is_keyword_only);
    } else if (checker.tree.takes(index, .star)) {
        next = star(checker, .{ .following = following, .index = index }) orelse return;
        flags.is_keyword_only = true;
    } else {
        assert(node.rule == .token);
    }

    checker.tasks.push(.{
        .anchor = task.anchor,
        .flags = flags,
        .kind = .parameters,
        .node = next,
    });
}

fn declare(checker: *Checker, index: u32, is_keyword_only: bool) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);

    if (node.rule == .token) {
        return checker.tasks.push(.{ .anchor = index, .kind = .forbidden, .node = index });
    }

    assert(node.rule == .tfpdef);
    assert(node.count == 3);

    const annotation = checker.tree.child(.{ .parent = index, .position = 2 });
    const name = node.first;

    if (is_keyword_only) checker.tasks.push(.{ .kind = .expression, .node = annotation });

    checker.tasks.push(.{ .anchor = name, .kind = .forbidden, .node = name });

    if (!is_keyword_only) checker.tasks.push(.{ .kind = .expression, .node = annotation });
}

fn is_parameter(checker: *const Checker, index: u32) bool {
    if (index == 0) return false;

    return checker.tree.at(index).rule == .tfpdef or checker.tree.takes(index, .name);
}

fn star(checker: *Checker, options: struct { following: u32, index: u32 }) ?u32 {
    assert(options.index < checker.tree.count);
    assert(options.following < checker.tree.count);

    if (is_parameter(checker, options.following)) {
        declare(checker, options.following, false);

        return checker.tree.at(options.following).next;
    }

    const after = if (options.following == 0) 0 else checker.tree.at(options.following).next;

    if (after == 0) {
        checker.fail(options.index, .{ .format = format_star });

        return null;
    }

    assert(checker.tree.takes(options.following, .comma));

    if (is_parameter(checker, after)) return after;

    checker.fail(after, .{ .format = format_star });

    return null;
}

const std = @import("std");
const assert = std.debug.assert;

pub const Tasks = struct {
    count: u32,
    is_full: bool,
    items: [tasks_max]Task,

    pub fn push(tasks: *Tasks, task: Task) void {
        assert(tasks.count <= tasks_max);

        if (task.node == 0) return;

        if (tasks.count == tasks_max) {
            tasks.is_full = true;

            return;
        }

        tasks.items[tasks.count] = task;
        tasks.count += 1;
    }

    pub fn pop(tasks: *Tasks) ?Task {
        if (tasks.count == 0) return null;

        tasks.count -= 1;

        return tasks.items[tasks.count];
    }

    pub fn reset(tasks: *Tasks) void {
        tasks.count = 0;
        tasks.is_full = false;
    }

    pub fn reverse(tasks: *Tasks, first: u32) void {
        assert(first <= tasks_max);

        if (first >= tasks.count) return;

        std.mem.reverse(Task, tasks.items[first..tasks.count]);
    }
};

pub const Task = struct {
    anchor: u32 = 0,
    flags: Flags = .{},
    kind: Kind,
    node: u32,
};

pub const Flags = packed struct(u8) {
    has_default: bool = false,
    has_keyword: bool = false,
    has_unpacking: bool = false,
    is_complete: bool = false,
    is_delete: bool = false,
    is_keyword_only: bool = false,
    is_sequence: bool = false,
    padding: u1 = 0,
};

pub const Kind = enum(u8) {
    alias,
    annotated,
    arguments,
    assignments,
    augmented,
    children,
    clauses,
    context,
    contexts,
    element,
    expression,
    forbidden,
    handlers,
    named,
    parameters,
    statement,
    statements,
    strings,
    targets,
    with_items,
};

const tasks_max: u32 = 1 << 14;

test "the tasks that a step adds run in the order they were pushed" {
    const tasks = try std.testing.allocator.create(Tasks);
    defer std.testing.allocator.destroy(tasks);

    tasks.reset();
    tasks.push(.{ .kind = .statement, .node = 1 });

    const first = tasks.count;

    tasks.push(.{ .kind = .statement, .node = 2 });
    tasks.push(.{ .kind = .statement, .node = 0 });
    tasks.push(.{ .kind = .statement, .node = 3 });
    tasks.reverse(first);

    for ([_]u32{ 2, 3, 1 }) |node| {
        const task = tasks.pop().?;

        try std.testing.expectEqual(node, task.node);
    }

    const rest = tasks.pop();

    try std.testing.expectEqual(null, rest);
}

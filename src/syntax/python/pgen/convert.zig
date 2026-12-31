const std = @import("std");
const assert = std.debug.assert;
const Checker = @import("checker.zig").Checker;
const Task = @import("tasks.zig").Task;
const call = @import("call.zig");
const expression = @import("expression.zig");
const parameter = @import("parameter.zig");
const statement = @import("statement.zig");
const strings = @import("strings.zig");
const target = @import("target.zig");
const steps_max: u32 = 1 << 24;

pub fn run(checker: *Checker, root: u32) void {
    assert(root < checker.tree.count);
    assert(checker.fault == null);
    assert(!checker.is_exhausted);

    checker.jobs.reset();
    checker.tasks.reset();
    checker.tasks.push(.{ .kind = .statement, .node = root });

    for (0..steps_max) |_| {
        const task = checker.tasks.pop() orelse return;
        const first = checker.tasks.count;

        step(checker, &task);

        if (checker.tasks.is_full) checker.is_exhausted = true;

        const is_ended = checker.fault != null or checker.is_exhausted;
        if (is_ended) return;

        checker.tasks.reverse(first);
    }

    checker.is_exhausted = true;
}

fn step(checker: *Checker, task: *const Task) void {
    assert(task.node > 0);
    assert(task.node < checker.tree.count);

    const node = task.node;

    switch (task.kind) {
        .alias => statement.alias(checker, node),
        .annotated => target.annotated_check(checker, .{ .index = node, .statement = task.anchor }),
        .arguments => call.argument(checker, task),
        .assignments => statement.assignment(checker, node),
        .augmented => target.augmented_check(checker, node),
        .children => expression.children(checker, node),
        .clauses => expression.clause(checker, node),
        .context => target.context(checker, task),
        .contexts => target.contexts(checker, task),
        .element => expression.element_check(checker, node),
        .expression => expression.convert(checker, node),
        .forbidden => target.forbidden_check(checker, task),
        .handlers => statement.handler(checker, node),
        .named => target.named_check(checker, node),
        .parameters => parameter.step(checker, task),
        .statement => statement.convert(checker, node),
        .statements => statement.sequence(checker, node),
        .strings => strings.proceed(checker),
        .targets => target.targets(checker, task),
        .with_items => statement.with_item(checker, node),
    }
}

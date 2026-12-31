const std = @import("std");
const assert = std.debug.assert;
const Checker = @import("checker.zig").Checker;
const Kind = @import("tasks.zig").Kind;
const Task = @import("tasks.zig").Task;
const call = @import("call.zig");
const expression = @import("expression.zig");
const parameter = @import("parameter.zig");

pub fn alias(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);

    switch (node.rule) {
        .dotted_as_name, .import_as_name => forbid(
            checker,
            checker.tree.child(.{ .parent = index, .position = 2 }),
        ),
        .dotted_name => {},
        .token => if (node.kind == .name) forbid(checker, index),
        else => unreachable,
    }

    checker.tasks.push(.{ .kind = .alias, .node = node.next });
}

pub fn assignment(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);

    if (node.next == 0) return checker.tasks.push(.{ .kind = .expression, .node = index });

    const is_yield = node.rule == .yield_expr or checker.tree.takes(index, .keyword_yield);

    if (is_yield) {
        return checker.fail(index, .{ .format = "assignment to yield expression not possible" });
    }

    assert(checker.tree.takes(node.next, .equal));

    checker.tasks.push(.{ .kind = .expression, .node = index });
    checker.tasks.push(.{ .anchor = index, .kind = .context, .node = index });
    checker.tasks.push(.{ .kind = .assignments, .node = checker.tree.at(node.next).next });
}

pub fn convert(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);

    switch (node.rule) {
        .assert_stmt, .raise_stmt, .return_stmt => {
            checker.tasks.push(.{ .kind = .children, .node = node.first });
        },
        .async_funcdef, .async_stmt => {
            push_child(checker, .{ .parent = index, .position = 1 }, .statement);
        },
        .classdef => class(checker, index),
        .decorated => {
            checker.tasks.push(.{ .kind = .statement, .node = node.first });
            push_child(checker, .{ .parent = index, .position = 1 }, .statement);
        },
        .decorator => if (node.count == 6) call.start(
            checker,
            checker.tree.child(.{ .parent = index, .position = 3 }),
            false,
        ),
        .decorators, .simple_stmt, .suite => {
            checker.tasks.push(.{ .kind = .statements, .node = node.first });
        },
        .del_stmt => checker.tasks.push(.{
            .flags = .{ .is_delete = true },
            .kind = .targets,
            .node = checker.tree.child(.{ .parent = index, .position = 1 }),
        }),
        .expr_stmt => expression_statement(checker, index),
        .for_stmt => loop(checker, index),
        .funcdef => function(checker, index),
        .global_stmt, .nonlocal_stmt => {},
        .if_stmt => condition(checker, index),
        .import_from => import_from(checker, index),
        .import_name => aliases(checker, checker.tree.child(.{ .parent = index, .position = 1 })),
        .token => switch (node.kind) {
            .keyword_break,
            .keyword_continue,
            .keyword_pass,
            .keyword_raise,
            .keyword_return,
            => {},
            else => if (expression.is_operand(&checker.tree, index)) {
                checker.tasks.push(.{ .kind = .expression, .node = index });
            },
        },
        .try_stmt => attempt(checker, index),
        .while_stmt => {
            push_child(checker, .{ .parent = index, .position = 1 }, .expression);
            push_child(checker, .{ .parent = index, .position = 3 }, .statement);

            if (node.count == 7) {
                push_child(checker, .{ .parent = index, .position = 6 }, .statement);
            }
        },
        .with_stmt => {
            push_child(checker, .{ .parent = index, .position = 1 }, .with_items);
            checker.tasks.push(.{ .kind = .statement, .node = checker.tree.last(index) });
        },
        else => checker.tasks.push(.{ .kind = .expression, .node = index }),
    }
}

fn push_child(checker: *Checker, place: struct { parent: u32, position: u32 }, kind: Kind) void {
    assert(place.parent < checker.tree.count);

    const node = checker.tree.child(.{ .parent = place.parent, .position = place.position });

    checker.tasks.push(.{ .kind = kind, .node = node });
}

pub fn handler(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);
    const is_except = node.rule == .except_clause or checker.tree.takes(index, .keyword_except);

    if (!is_except) return;

    const suite = checker.tree.at(node.next).next;

    if (node.count == 4) forbid(checker, checker.tree.child(.{ .parent = index, .position = 3 }));

    if (node.count > 1) {
        checker.tasks.push(.{
            .kind = .expression,
            .node = checker.tree.child(.{ .parent = index, .position = 1 }),
        });
    }

    checker.tasks.push(.{ .kind = .statement, .node = suite });
    checker.tasks.push(.{ .kind = .handlers, .node = checker.tree.at(suite).next });
}

pub fn sequence(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);

    const is_layout = switch (node.kind) {
        .dedent, .indent, .newline, .semicolon => true,
        else => false,
    };

    if (!is_layout) checker.tasks.push(.{ .kind = .statement, .node = index });

    checker.tasks.push(.{ .kind = .statements, .node = node.next });
}

pub fn with_item(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);

    if (checker.tree.takes(index, .colon)) return;

    if (node.rule == .with_item) {
        const target = checker.tree.child(.{ .parent = index, .position = 2 });

        checker.tasks.push(.{ .kind = .expression, .node = node.first });
        checker.tasks.push(.{ .kind = .expression, .node = target });
        checker.tasks.push(.{ .anchor = index, .kind = .context, .node = target });
    } else if (checker.tree.takes(index, .comma)) {
        assert(node.rule == .token);
    } else {
        checker.tasks.push(.{ .kind = .expression, .node = index });
    }

    checker.tasks.push(.{ .kind = .with_items, .node = node.next });
}

fn aliases(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);
    const is_list = node.rule == .dotted_as_names or node.rule == .import_as_names;

    if (is_list) return checker.tasks.push(.{ .kind = .alias, .node = node.first });

    checker.tasks.push(.{ .kind = .alias, .node = index });
}

fn attempt(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);
    var finally: u32 = 0;
    var item = checker.tree.child(.{ .parent = index, .position = 3 });
    var otherwise: u32 = 0;

    assert(node.count % 3 == 0);

    for (1..@divFloor(node.count, 3)) |_| {
        const suite = checker.tree.at(checker.tree.at(item).next).next;

        if (checker.tree.takes(item, .keyword_else)) otherwise = suite;
        if (checker.tree.takes(item, .keyword_finally)) finally = suite;

        item = checker.tree.at(suite).next;
    }

    checker.tasks.push(.{
        .kind = .statement,
        .node = checker.tree.child(.{ .parent = index, .position = 2 }),
    });

    checker.tasks.push(.{ .kind = .statement, .node = otherwise });
    checker.tasks.push(.{ .kind = .statement, .node = finally });

    checker.tasks.push(.{
        .kind = .handlers,
        .node = checker.tree.child(.{ .parent = index, .position = 3 }),
    });
}

fn class(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);
    const has_arguments = node.count == 7;
    const name = checker.tree.child(.{ .parent = index, .position = 1 });

    assert(node.count >= 4);

    if (has_arguments) {
        call.start(checker, checker.tree.child(.{ .parent = index, .position = 3 }), true);
    }

    if (checker.fault != null) return;

    checker.tasks.push(.{ .kind = .statement, .node = checker.tree.last(index) });
    checker.tasks.push(.{
        .anchor = if (has_arguments) name else checker.tree.child(.{
            .parent = index,
            .position = 3,
        }),
        .kind = .forbidden,
        .node = name,
    });
}

fn condition(c: *Checker, index: u32) void {
    assert(index < c.tree.count);

    const base = c.tasks.count;
    var item = c.tree.at(index).first;

    for (0..c.tree.at(index).count) |_| {
        if (item == 0) break;

        const following = c.tree.at(item).next;

        if (c.tree.takes(item, .keyword_else)) {
            const suite = c.tree.at(following).next;
            const last = c.tasks.count - 2;

            c.tasks.push(.{ .kind = .statement, .node = suite });

            if (!c.tasks.is_full) std.mem.rotate(Task, c.tasks.items[last..c.tasks.count], 2);

            break;
        }

        const suite = c.tree.at(c.tree.at(following).next).next;

        c.tasks.push(.{ .kind = .statement, .node = suite });
        c.tasks.push(.{ .kind = .expression, .node = following });

        item = c.tree.at(suite).next;
    }

    c.tasks.reverse(base);
}

fn expression_statement(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);
    const first = node.first;
    const second = checker.tree.child(.{ .parent = index, .position = 1 });
    const operator = checker.tree.at(second);

    if (checker.tree.takes(second, .equal)) {
        return checker.tasks.push(.{ .kind = .assignments, .node = first });
    }

    checker.tasks.push(.{ .kind = .expression, .node = first });

    if (operator.rule == .annassign) {
        checker.tasks.push(.{ .anchor = index, .kind = .annotated, .node = first });

        checker.tasks.push(.{
            .kind = .expression,
            .node = checker.tree.child(.{ .parent = second, .position = 1 }),
        });

        if (operator.count == 4) {
            checker.tasks.push(.{
                .kind = .expression,
                .node = checker.tree.child(.{ .parent = second, .position = 3 }),
            });
        }

        return;
    }

    assert(operator.rule == .token);

    checker.tasks.push(.{ .anchor = first, .kind = .context, .node = first });
    checker.tasks.push(.{ .kind = .augmented, .node = first });

    checker.tasks.push(.{
        .kind = .expression,
        .node = checker.tree.child(.{ .parent = index, .position = 2 }),
    });
}

fn forbid(checker: *Checker, name: u32) void {
    assert(name < checker.tree.count);

    checker.tasks.push(.{ .anchor = name, .kind = .forbidden, .node = name });
}

fn function(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);
    const list = checker.tree.child(.{ .parent = index, .position = 2 });

    assert(checker.tree.at(list).rule == .parameters);

    forbid(checker, checker.tree.child(.{ .parent = index, .position = 1 }));

    if (checker.tree.at(list).count == 3) {
        parameter.start(checker, checker.tree.child(.{ .parent = list, .position = 1 }));
    }

    if (checker.tree.takes(checker.tree.child(.{ .parent = index, .position = 3 }), .arrow)) {
        checker.tasks.push(.{
            .kind = .expression,
            .node = checker.tree.child(.{ .parent = index, .position = 4 }),
        });
    }

    assert(node.count >= 5);

    checker.tasks.push(.{ .kind = .statement, .node = checker.tree.last(index) });
}

fn import_from(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    var item = checker.tree.at(index).first;

    for (0..checker.tree.at(index).count) |_| {
        const is_keyword = checker.tree.takes(item, .keyword_import);

        item = checker.tree.at(item).next;

        if (is_keyword) break;
    } else unreachable;

    const node = checker.tree.at(item);

    if (checker.tree.takes(item, .star)) return;
    if (checker.tree.takes(item, .paren_left)) return aliases(checker, node.next);

    const is_trailing = node.rule == .import_as_names and node.count % 2 == 0;

    if (is_trailing) {
        return checker.fail(item, .{
            .format = "trailing comma not allowed without surrounding parentheses",
        });
    }

    aliases(checker, item);
}

fn loop(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);

    if (node.count == 9) {
        checker.tasks.push(.{
            .kind = .statement,
            .node = checker.tree.child(.{ .parent = index, .position = 8 }),
        });
    }

    checker.tasks.push(.{
        .kind = .targets,
        .node = checker.tree.child(.{ .parent = index, .position = 1 }),
    });

    checker.tasks.push(.{
        .kind = .expression,
        .node = checker.tree.child(.{ .parent = index, .position = 3 }),
    });

    checker.tasks.push(.{
        .kind = .statement,
        .node = checker.tree.child(.{ .parent = index, .position = 5 }),
    });
}

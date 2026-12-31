const std = @import("std");
const assert = std.debug.assert;
const Checker = @import("checker.zig").Checker;
const Task = @import("tasks.zig").Task;
const Tree = @import("tree.zig").Tree;
const cpython = @import("../cpython.zig");
const expression = @import("expression.zig");
const identifier = @import("../identifier.zig");
const literal = cpython.literal;

pub const Form = enum {
    attribute,
    await_expression,
    call,
    comparison,
    conditional,
    dictionary,
    dictionary_comprehension,
    ellipsis,
    f_string,
    false_constant,
    generator,
    lambda,
    list,
    list_comprehension,
    literal,
    name,
    named_expression,
    none_constant,
    operator,
    set,
    set_comprehension,
    starred,
    subscript,
    true_constant,
    tuple,
    yield_expression,

    fn text_of(form: Form) []const u8 {
        return switch (form) {
            .attribute => "attribute",
            .await_expression => "await expression",
            .call => "function call",
            .comparison => "comparison",
            .conditional => "conditional expression",
            .dictionary => "dict display",
            .dictionary_comprehension => "dict comprehension",
            .ellipsis => "Ellipsis",
            .f_string => "f-string expression",
            .false_constant => "False",
            .generator => "generator expression",
            .lambda => "lambda",
            .list => "list",
            .list_comprehension => "list comprehension",
            .literal => "literal",
            .name => "name",
            .named_expression => "named expression",
            .none_constant => "None",
            .operator => "operator",
            .set => "set display",
            .set_comprehension => "set comprehension",
            .starred => "starred",
            .subscript => "subscript",
            .true_constant => "True",
            .tuple => "tuple",
            .yield_expression => "yield expression",
        };
    }
};

const Described = struct {
    form: Form,
    node: u32,
};

const format_assign = "cannot assign to %s";
const name_bytes_max = 64;

pub fn annotated_check(checker: *Checker, options: struct { index: u32, statement: u32 }) void {
    assert(options.index < checker.tree.count);
    assert(options.statement < checker.tree.count);

    const found = describe(checker, options.index);

    switch (found.form) {
        .attribute => _ = is_forbidden(
            checker,
            .{ .anchor = options.statement, .name = attribute_name(checker, found.node) },
            true,
        ),
        .list => checker.fail(options.index, .{
            .format = "only single target (not list) can be annotated",
        }),
        .name => _ = is_forbidden(
            checker,
            .{ .anchor = options.statement, .name = found.node },
            false,
        ),
        .subscript => {},
        .tuple => checker.fail(options.index, .{
            .format = "only single target (not tuple) can be annotated",
        }),
        else => checker.fail(options.index, .{ .format = "illegal target for annotation" }),
    }
}

pub fn augmented_check(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    switch (describe(checker, index).form) {
        .attribute, .name, .subscript => {},
        else => checker.fail(index, .{ .format = "illegal expression for augmented assignment" }),
    }
}

pub fn context(checker: *Checker, task: *const Task) void {
    const found = describe(checker, task.node);
    const is_store = !task.flags.is_delete;

    switch (found.form) {
        .attribute => if (is_store) {
            _ = is_forbidden(
                checker,
                .{ .anchor = task.anchor, .name = attribute_name(checker, found.node) },
                true,
            );
        },
        .list, .tuple => checker.tasks.push(.{
            .anchor = task.anchor,
            .flags = task.flags,
            .kind = .contexts,
            .node = elements_first(&checker.tree, found.node),
        }),
        .name => if (is_store) {
            _ = is_forbidden(checker, .{ .anchor = task.anchor, .name = found.node }, false);
        },
        .starred => checker.tasks.push(.{
            .anchor = task.anchor,
            .flags = task.flags,
            .kind = .context,
            .node = checker.tree.child(.{ .parent = found.node, .position = 1 }),
        }),
        .subscript => {},
        else => checker.fail(task.anchor, .{
            .format = if (is_store) format_assign else "cannot delete %s",
            .name = found.form.text_of(),
        }),
    }
}

pub fn contexts(checker: *Checker, task: *const Task) void {
    const index = task.node;
    var held = task.*;

    if (expression.is_operand(&checker.tree, index)) {
        held.kind = .context;
        checker.tasks.push(held);
    }

    held.kind = .contexts;
    held.node = checker.tree.at(index).next;
    checker.tasks.push(held);
}

pub fn forbidden_check(checker: *Checker, task: *const Task) void {
    assert(is_name(&checker.tree, task.node));

    _ = is_forbidden(checker, .{ .anchor = task.anchor, .name = task.node }, false);
}

pub fn is_forbidden(
    checker: *Checker,
    options: struct { anchor: u32, name: u32 },
    is_full: bool,
) bool {
    assert(options.anchor < checker.tree.count);
    assert(is_name(&checker.tree, options.name));

    const text = checker.text_of(options.name);
    var buffer: [name_bytes_max]u8 = undefined;
    const written = identifier.written_for(text, &buffer, .py38) orelse text;
    const names = [_][]const u8{ "__debug__", "False", "None", "True" };

    for (names[0..if (is_full) names.len else 1]) |forbidden| {
        if (!std.mem.eql(u8, forbidden, written)) continue;

        checker.fail(options.anchor, .{ .format = format_assign, .name = forbidden });

        return true;
    }

    return false;
}

pub fn is_name(tree: *const Tree, index: u32) bool {
    assert(index < tree.count);

    return switch (tree.at(index).kind) {
        .keyword_false, .keyword_none, .keyword_true, .name => true,
        else => false,
    };
}

pub fn named_check(checker: *Checker, index: u32) void {
    assert(index < checker.tree.count);

    const found = describe(checker, checker.tree.at(index).first);

    if (found.form == .name) {
        _ = is_forbidden(checker, .{ .anchor = index, .name = found.node }, false);

        return;
    }

    checker.fail(index, .{
        .format = "cannot use assignment expressions with %s",
        .name = found.form.text_of(),
    });
}

pub fn targets(checker: *Checker, task: *const Task) void {
    const index = task.node;
    const node = checker.tree.at(index);

    if (node.rule == .exprlist) {
        var first = task.*;

        first.flags.is_sequence = true;
        first.node = node.first;
        checker.tasks.push(first);

        return;
    }

    if (expression.is_operand(&checker.tree, index)) {
        checker.tasks.push(.{ .kind = .expression, .node = index });
        checker.tasks.push(.{
            .anchor = index,
            .flags = task.flags,
            .kind = .context,
            .node = index,
        });
    }

    if (!task.flags.is_sequence) return;

    var following = task.*;

    following.node = node.next;
    checker.tasks.push(following);
}

fn atom_describe(checker: *const Checker, index: u32) Described {
    assert(index < checker.tree.count);

    const node = checker.tree.at(index);

    assert(node.rule == .atom);
    assert(node.count >= 2);

    const content = checker.tree.child(.{ .parent = index, .position = 1 });
    const held = checker.tree.at(content);

    const has_clause = held.count > 1 and
        expression.has_clause(&checker.tree, .{ .index = content, .position = 1 });

    return .{ .node = index, .form = switch (checker.tree.at(node.first).kind) {
        .brace_left => brace: {
            if (held.rule != .dictorsetmaker) {
                break :brace if (checker.tree.takes(content, .brace_right)) .dictionary else .set;
            }

            if (has_clause) break :brace .set_comprehension;

            if (expression.has_clause(&checker.tree, .{ .index = content, .position = 3 })) {
                break :brace .dictionary_comprehension;
            }

            const is_dictionary = checker.tree.takes(held.first, .star_star) or
                checker.tree.takes(
                    checker.tree.child(.{ .parent = content, .position = 1 }),
                    .colon,
                );

            break :brace if (is_dictionary) .dictionary else .set;
        },
        .bracket_left => if (has_clause) .list_comprehension else .list,
        .paren_left => if (has_clause) .generator else .tuple,
        .string => strings_form(checker, node.first),
        else => unreachable,
    } };
}

fn attribute_name(checker: *const Checker, index: u32) u32 {
    assert(index < checker.tree.count);

    const trailer = checker.tree.last(index);

    assert(checker.tree.at(trailer).rule == .trailer);

    return checker.tree.child(.{ .parent = trailer, .position = 1 });
}

pub fn describe(checker: *const Checker, index: u32) Described {
    assert(index < checker.tree.count);

    const inner = unwrapped(checker, index);
    const node = checker.tree.at(inner);

    const form: Form = switch (node.rule) {
        .atom => return atom_describe(checker, inner),
        .atom_expr => if (checker.tree.takes(node.first, .keyword_await))
            .await_expression
        else switch (checker.tree.at(checker.tree.at(checker.tree.last(inner)).first).kind) {
            .bracket_left => .subscript,
            .dot => .attribute,
            .paren_left => .call,
            else => unreachable,
        },
        .comparison => .comparison,
        .exprlist, .testlist, .testlist_star_expr => .tuple,
        .lambdef, .lambdef_nocond => .lambda,
        .namedexpr_test => .named_expression,
        .star_expr => .starred,
        .@"test" => .conditional,
        .token => token_form(checker, inner),
        .yield_expr => .yield_expression,
        else => .operator,
    };

    return .{ .form = form, .node = inner };
}

fn elements_first(tree: *const Tree, index: u32) u32 {
    assert(index < tree.count);

    const node = tree.at(index);

    if (node.rule != .atom) return node.first;

    const content = tree.child(.{ .parent = index, .position = 1 });
    const held = tree.at(content);

    return if (held.rule == .testlist_comp) held.first else content;
}

fn strings_form(checker: *const Checker, first: u32) Form {
    assert(first < checker.tree.count);

    var index = first;

    for (0..checker.tree.count) |_| {
        if (index == 0) return .literal;

        const node = checker.tree.at(index);

        assert(node.kind == .string);

        const is_format = literal.Body.of(checker.source, .{
            .end = node.end,
            .start = node.start,
        }).is_format;

        if (is_format) return .f_string;

        index = node.next;
    }

    unreachable;
}

fn token_form(checker: *const Checker, index: u32) Form {
    assert(index < checker.tree.count);

    const kind = checker.tree.at(index).kind;

    return switch (kind) {
        .ellipsis => .ellipsis,
        .keyword_false => .false_constant,
        .keyword_none => .none_constant,
        .keyword_true => .true_constant,
        .keyword_yield => .yield_expression,
        .name => .name,
        .number => .literal,
        .string => if (literal.Body.of(checker.source, .{
            .end = checker.tree.at(index).end,
            .start = checker.tree.at(index).start,
        }).is_format) .f_string else .literal,
        else => unreachable,
    };
}

fn unwrapped(checker: *const Checker, index: u32) u32 {
    assert(index < checker.tree.count);

    var inner = index;

    for (0..checker.tree.count) |_| {
        const node = checker.tree.at(inner);
        const is_group = node.rule == .atom and checker.tree.takes(node.first, .paren_left);

        if (!is_group) return inner;

        const content = checker.tree.child(.{ .parent = inner, .position = 1 });
        const is_tuple = checker.tree.at(content).rule == .testlist_comp or
            checker.tree.takes(content, .paren_right);

        if (is_tuple) return inner;

        inner = content;
    }

    unreachable;
}

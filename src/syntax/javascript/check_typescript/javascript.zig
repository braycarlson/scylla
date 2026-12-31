const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const scan = @import("scan.zig");
const Tree = TreeType(Kind);

pub fn check(context: *const Context, tree: *Tree, outcome: *Structure) void {
    assert(!context.dialect.typed());
    assert(context.tokens.len == context.raw.len);

    for (0..tree.count()) |position| {
        const index: u32 = @intCast(position);
        if (context.interrupted(tree, index)) continue;

        switch (tree.kind_at(index)) {
            .abstract_method_signature,
            .function_signature,
            .import_alias,
            .import_require_clause,
            .method_signature,
            .type_arguments,
            => {
                const start = tree.at(index).token_start;

                scan.record_early(context, tree, outcome, .invalid_typescript_syntax, start);
            },
            .field_definition, .public_field_definition => {
                check_member_optional(context, tree, outcome, index);
            },
            .method_definition => check_method_optional(context, tree, outcome, index),
            .formal_parameters => check_parameters(context, tree, outcome, index),
            .decorator => check_decorator(context, tree, outcome, index),
            else => {},
        }
    }
}

fn check_member_optional(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(!context.dialect.typed());

    const key = scan.member_key_node(tree, node) orelse return;

    const after = scan.significant_next(context, .{
        .from = tree.at(key).token_end,
        .limit = tree.at(node).token_end,
    }) orelse return;

    if (context.raw[after] == .question) {
        scan.record_early(context, tree, outcome, .invalid_typescript_syntax, after);
    }
}

fn check_method_optional(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .method_definition);

    const key = scan.member_key_node(tree, node) orelse return;
    const parameters = scan.child_of_kind(tree, node, .formal_parameters) orelse return;

    const after = scan.significant_next(context, .{
        .from = tree.at(key).token_end,
        .limit = tree.at(parameters).token_start,
    }) orelse return;

    if (context.raw[after] == .question) {
        scan.record_early(context, tree, outcome, .invalid_typescript_syntax, after);
    }
}

fn check_parameters(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .formal_parameters);

    const limit = tree.at(node).token_end;
    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse break;
        const next = tree.sibling_next_of(held);

        if (tree.kind_at(held) == .assignment_pattern) {
            check_assignment_optional(context, tree, outcome, held);
        } else {
            const end = if (next) |sibling| tree.at(sibling).token_start else limit;

            const after = scan.significant_next(context, .{
                .from = tree.at(held).token_end,
                .limit = end,
            });

            if (after) |position| {
                if (context.raw[position] == .question) {
                    scan.record_early(context, tree, outcome, .invalid_typescript_syntax, position);
                }
            }
        }

        child = next;
    }
}

fn check_assignment_optional(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .assignment_pattern);

    const left = tree.child_first_of(node) orelse return;

    const after = scan.significant_next(context, .{
        .from = tree.at(left).token_end,
        .limit = tree.at(node).token_end,
    }) orelse return;

    if (context.raw[after] == .question) {
        scan.record_early(context, tree, outcome, .invalid_typescript_syntax, after);
    }
}

fn check_decorator(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .decorator);

    const parent = tree.parent_of(node) orelse return;
    const parent_kind = tree.kind_at(parent);

    if (parent_kind == .formal_parameters) {
        const start = tree.at(node).token_start;

        scan.record_early(context, tree, outcome, .invalid_typescript_syntax, start);

        return;
    }

    if (parent_kind == .assignment_pattern) {
        const grand = tree.parent_of(parent) orelse return;

        if (tree.kind_at(grand) == .formal_parameters) {
            const start = tree.at(node).token_start;

            scan.record_early(context, tree, outcome, .invalid_typescript_syntax, start);
        }
    }
}

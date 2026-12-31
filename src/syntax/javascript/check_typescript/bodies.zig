const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const flow = @import("flow.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const Table = symbols.Table;
const Tree = TreeType(Kind);

const ReturnExpectation = enum {
    allows_empty,
    needs_value,
    never,
};

const UnionLeaf = enum {
    allows_empty,
    undefined_leaf,
    needs_value,
    never_leaf,
};

pub fn check_node(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(table.context.dialect.typed());

    switch (tree.kind_at(node)) {
        .method_definition => check_method_body(table, tree, outcome, node),
        .function_declaration,
        .function_expression,
        .generator_function,
        .generator_function_declaration,
        .arrow_function,
        => check_function_return_body(table, tree, outcome, node),
        else => {},
    }
}

fn check_method_body(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    const context = table.context;

    assert(node < tree.count());
    assert(tree.kind_at(node) == .method_definition);

    if (scan.in_ambient_context(context, tree, node)) return;

    if (scan.is_constructor_member(context, tree, node)) {
        return;
    }

    const accumulator = scan.accessor_kind(context, tree, node);

    if (accumulator == .get) {
        check_getter_body(table, tree, outcome, node);
    }

    if (accumulator != .set) {
        check_function_return_body(table, tree, outcome, node);
    }
}

fn check_function_return_body(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    const context = table.context;

    assert(node < tree.count());
    assert(context.dialect.typed());

    if (scan.in_ambient_context(context, tree, node)) return;

    if (function_is_generator(context, tree, node)) {
        return check_generator_void_return(context, tree, outcome, node);
    }

    const body = scan.child_of_kind(tree, node, .statement_block) orelse return;
    const is_async = function_is_async(context, tree, node);
    const expect = return_expectation_of(context, tree, node, is_async);
    if (expect == .allows_empty) return;

    const annotated = return_type_node(tree, node) orelse return;
    const found = flow.body_outcome(table, body, .declared) orelse
        return nodes.record_exhausted(outcome);

    if (expect == .never) {
        if (found.bare) |statement| {
            const start = tree.at(statement).token_start;

            return scan.record_semantic(context, tree, outcome, .invalid_type, start);
        }
    } else if (found.returns) {
        return;
    } else {}

    if (found.end != .yes) return;

    const start = tree.at(annotated).token_start;

    scan.record_semantic(context, tree, outcome, .invalid_type, start);
}

fn return_type_node(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());

    const annotation = scan.child_of_kind(tree, node, .type_annotation) orelse
        scan.child_of_kind(tree, node, .type_predicate_annotation) orelse return null;

    assert(annotation > node);

    return tree.child_first_of(annotation);
}

fn check_generator_void_return(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(context.dialect.typed());

    const ann = scan.child_of_kind(tree, node, .type_annotation) orelse return;
    const inner = unwrap_type_parens(tree, tree.child_first_of(ann) orelse return);
    if (tree.kind_at(inner) != .predefined_type) return;

    if (std.mem.eql(u8, context.node_text(tree, inner), "void")) {
        scan.record_semantic(context, tree, outcome, .invalid_type, tree.at(inner).token_start);
    }
}

fn function_is_generator(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.dialect.typed());

    const kind = tree.kind_at(node);
    if (kind == .generator_function) return true;
    if (kind == .generator_function_declaration) return true;
    if (kind != .method_definition) return false;

    const key = scan.member_key_node(tree, node) orelse return false;
    const start = scan.member_modifiers_start(tree, node);

    return scan.token_in_range(
        context,
        .{ .end = tree.at(key).token_start, .start = start },
        .star,
    ) != null;
}

fn function_is_async(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.dialect.typed());

    if (tree.kind_at(node) == .method_definition) {
        const key = scan.member_key_node(tree, node) orelse return false;
        const start = scan.member_modifiers_start(tree, node);

        return scan.token_in_range(
            context,
            .{ .end = tree.at(key).token_start, .start = start },
            .async_keyword,
        ) != null;
    }

    const span = tree.at(node);
    const limit = if (scan.child_of_kind(tree, node, .formal_parameters)) |parameters|
        tree.at(parameters).token_start
    else
        span.token_end;

    return scan.token_in_range(
        context,
        .{ .end = limit, .start = span.token_start },
        .async_keyword,
    ) != null;
}

fn return_expectation_of(
    context: *const Context,
    tree: *const Tree,
    node: u32,
    is_async: bool,
) ReturnExpectation {
    assert(node < tree.count());
    assert(context.dialect.typed());

    if (scan.has_child_kind(tree, node, .asserts_annotation)) return .allows_empty;
    if (scan.has_child_kind(tree, node, .type_predicate_annotation)) return .needs_value;

    const ann = scan.child_of_kind(tree, node, .type_annotation) orelse return .allows_empty;
    const raw_type = tree.child_first_of(ann) orelse return .allows_empty;
    const target = if (is_async)
        unwrap_promise_type(context, tree, raw_type) orelse return .allows_empty
    else
        raw_type;

    return classify_return_type(context, tree, target);
}

fn unwrap_promise_type(context: *const Context, tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(context.dialect.typed());

    const current = unwrap_type_parens(tree, node);
    if (tree.kind_at(current) != .generic_type) return null;

    const name = tree.child_first_of(current) orelse return null;
    if (tree.kind_at(name) != .type_identifier) return null;
    if (!std.mem.eql(u8, context.node_text(tree, name), "Promise")) return null;

    const arguments = scan.child_of_kind(tree, current, .type_arguments) orelse return null;
    const first = tree.child_first_of(arguments) orelse return null;
    if (tree.sibling_next_of(first) != null) return null;

    return first;
}

fn classify_return_type(
    context: *const Context,
    tree: *const Tree,
    node: u32,
) ReturnExpectation {
    assert(node < tree.count());
    assert(context.dialect.typed());

    const current = unwrap_type_parens(tree, node);

    return switch (tree.kind_at(current)) {
        .predefined_type => classify_predefined_return(context, tree, current),
        .literal_type => blk: {
            const inner = tree.child_first_of(current) orelse break :blk .allows_empty;
            break :blk if (tree.kind_at(inner) == .undefined) .allows_empty else .needs_value;
        },
        .array_type,
        .tuple_type,
        .object_type,
        .function_type,
        .constructor_type,
        .template_literal_type,
        .readonly_type,
        => .needs_value,
        .union_type => classify_union_return(context, tree, current),
        else => .allows_empty,
    };
}

fn classify_predefined_return(
    context: *const Context,
    tree: *const Tree,
    node: u32,
) ReturnExpectation {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .predefined_type);

    const text = context.node_text(tree, node);
    if (std.mem.eql(u8, text, "void")) return .allows_empty;
    if (std.mem.eql(u8, text, "undefined")) return .allows_empty;
    if (std.mem.eql(u8, text, "any")) return .allows_empty;
    if (std.mem.eql(u8, text, "never")) return .never;

    return .needs_value;
}

fn classify_union_return(
    context: *const Context,
    tree: *const Tree,
    root: u32,
) ReturnExpectation {
    assert(root < tree.count());
    assert(tree.kind_at(root) == .union_type);

    var descent: scan.Descent = .init(tree, root);
    var has_required = false;
    var all_never = true;

    for (0..tree.count()) |_| {
        const current = descent.next() orelse break;

        switch (tree.kind_at(current)) {
            .parenthesized_type, .union_type => continue,
            else => descent.skip(tree, current),
        }

        switch (classify_union_leaf(context, tree, current)) {
            .allows_empty => return .allows_empty,
            .needs_value => {
                has_required = true;
                all_never = false;
            },
            .never_leaf => {},
            .undefined_leaf => all_never = false,
        }
    }

    if (all_never) return .never;
    if (has_required) return .needs_value;

    return .allows_empty;
}

fn classify_union_leaf(context: *const Context, tree: *const Tree, current: u32) UnionLeaf {
    assert(current < tree.count());
    assert(context.dialect.typed());

    return switch (tree.kind_at(current)) {
        .predefined_type => blk: {
            const text = context.node_text(tree, current);
            if (std.mem.eql(u8, text, "void")) break :blk .allows_empty;
            if (std.mem.eql(u8, text, "any")) break :blk .allows_empty;
            if (std.mem.eql(u8, text, "undefined")) break :blk .undefined_leaf;
            if (std.mem.eql(u8, text, "never")) break :blk .never_leaf;
            break :blk .needs_value;
        },
        .literal_type => blk: {
            const inner = tree.child_first_of(current) orelse break :blk .allows_empty;
            break :blk if (tree.kind_at(inner) == .undefined) .undefined_leaf else .needs_value;
        },
        .array_type,
        .tuple_type,
        .object_type,
        .function_type,
        .constructor_type,
        .template_literal_type,
        .readonly_type,
        => .needs_value,
        else => .allows_empty,
    };
}

fn unwrap_type_parens(tree: *const Tree, node: u32) u32 {
    assert(node < tree.count());

    var current = node;

    for (0..tree.count()) |_| {
        if (tree.kind_at(current) != .parenthesized_type) return current;

        current = tree.child_first_of(current) orelse return current;
    }

    return current;
}

fn check_getter_body(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .method_definition);

    const body = scan.child_of_kind(tree, node, .statement_block) orelse return;

    const found = flow.body_outcome(table, body, .written) orelse
        return nodes.record_exhausted(outcome);

    if (found.returns) return;
    if (found.end != .yes) return;

    const key = scan.member_key_node(tree, node) orelse return;
    const start = tree.at(key).token_start;

    scan.record_semantic(table.context, tree, outcome, .invalid_class_member, start);
}

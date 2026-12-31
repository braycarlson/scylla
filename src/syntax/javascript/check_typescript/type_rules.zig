const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const index_keys = @import("index_keys.zig");
const parameters = @import("parameters.zig");
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const Table = symbols.Table;
const Tree = TreeType(Kind);

const TypeParamModifiers = struct {
    limit: u32,
    name_start: u32,
    rules: TypeParamRules,
    start: u32,
};

const TypeParamRules = struct {
    allow_const: bool,
    allow_variance: bool,
    is_alias: bool,
};

const EnclosingKind = enum {
    async_fn,
    generator,
};

comptime {
    for (this_container_kinds) |kind| assert(kind.is_boundary());
    for ([_]Kind{ .computed_property_name, .decorator, .index_signature }) |kind| {
        assert(kind.is_boundary());
    }
}

const this_container_kinds = [_]Kind{
    .abstract_method_signature,
    .call_signature,
    .class_static_block,
    .construct_signature,
    .enum_declaration,
    .function_declaration,
    .function_expression,
    .function_signature,
    .generator_function,
    .generator_function_declaration,
    .internal_module,
    .method_definition,
    .method_signature,
    .module,
    .program,
    .property_signature,
    .public_field_definition,
};

pub fn check_node(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    const context = table.context;

    assert(node < tree.count());
    assert(context.dialect.typed());

    switch (tree.kind_at(node)) {
        .function_type, .constructor_type => {
            check_unparenthesized_operator(context, tree, outcome, node);
        },
        .readonly_type => check_readonly_type(context, tree, outcome, node),
        .type_identifier => check_type_identifier(context, tree, outcome, node),
        .type_alias_declaration => check_intrinsic_alias(context, tree, outcome, node),
        .type_query => check_type_query(context, tree, outcome, node),
        .infer_type => check_infer_type(context, tree, outcome, node),
        .conditional_type => check_conditional_type(context, tree, outcome, node),
        .import_node => check_import_in_type(context, tree, outcome, node),
        .import_type => {
            check_import_type(context, tree, outcome, node);
            check_import_type_member(context, tree, outcome, node);
        },
        .import_attribute => check_import_attribute(context, tree, outcome, node),
        .type_arguments => check_type_arguments_comma(context, tree, outcome, node),
        .computed_property_name => check_computed_property_name(context, tree, outcome, node),
        .index_signature => check_index_signature(table, tree, outcome, node),
        .flow_maybe_type, .existential_type => {
            scan.record_early(context, tree, outcome, .invalid_type, tree.at(node).token_start);
        },
        .predefined_type => check_unique_symbol(context, tree, outcome, node),
        .tuple_type => check_tuple_type(context, tree, outcome, node),
        .lookup_type => check_lookup_type(context, tree, outcome, node),
        .optional_parameter => check_tuple_label(context, tree, outcome, node),
        .required_parameter => {
            check_rest_parameter_type(context, tree, outcome, node);
            check_tuple_label(context, tree, outcome, node);
        },
        .this_type => check_this_type(context, tree, outcome, node),
        .type_predicate, .asserts => check_predicate(context, tree, outcome, node),
        .type_parameters => check_type_parameters(table, tree, outcome, node),
        else => {},
    }
}

fn check_unparenthesized_operator(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .function_type or tree.kind_at(node) == .constructor_type);

    const parent = tree.parent_of(node) orelse return;
    const parent_kind = tree.kind_at(parent);
    const disallowed_parent = parent_kind == .index_type_query or parent_kind == .readonly_type;

    if (disallowed_parent) {
        scan.record_early(context, tree, outcome, .invalid_type, tree.at(node).token_start);
    }
}

fn check_readonly_type(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .readonly_type);

    const span = tree.at(node);

    const after = scan.significant_next(context, .{
        .from = @min(span.token_start + 1, span.token_end),
        .limit = span.token_end,
    }) orelse {
        scan.record_early(context, tree, outcome, .invalid_type, span.token_start);

        return;
    };

    const leading_op = context.raw[after] == .bar or context.raw[after] == .ampersand;

    if (leading_op) {
        scan.record_early(context, tree, outcome, .invalid_type, after);

        return;
    }

    var operand = tree.child_first_of(node) orelse {
        scan.record_early(context, tree, outcome, .invalid_type, span.token_start);

        return;
    };

    if (std.mem.eql(u8, context.token_text(span.token_start), "unique")) {
        const start = tree.at(operand).token_start;

        scan.record_semantic(context, tree, outcome, .invalid_type, start);

        return;
    }

    for (0..tree.count()) |_| {
        const kind = tree.kind_at(operand);
        const composite = kind == .union_type or kind == .intersection_type;
        if (!composite) break;

        const op_first = tree.at(operand).token_start;
        const has_leading = context.raw[op_first] == .bar or context.raw[op_first] == .ampersand;
        if (has_leading) break;

        operand = tree.child_first_of(operand) orelse break;
    }

    const leaf = tree.kind_at(operand);
    const allowed_leaf = leaf == .array_type or leaf == .tuple_type;

    if (!allowed_leaf) {
        scan.record_semantic(context, tree, outcome, .invalid_type, span.token_start);
    }
}

fn check_type_identifier(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .type_identifier);

    check_strict_type_name(context, tree, outcome, node);

    if (!std.mem.eql(u8, context.node_text(tree, node), "unique")) return;

    const parent = tree.parent_of(node) orelse return;
    const parent_kind = tree.kind_at(parent);

    switch (parent_kind) {
        .abstract_class_declaration,
        .class,
        .class_declaration,
        .extends_type_clause,
        .implements_clause,
        .infer_type,
        .interface_declaration,
        .mapped_type_clause,
        .type_alias_declaration,
        .type_parameter,
        => {
            if (tree.child_first_of(parent) == node) return;
        },
        .nested_type_identifier => {
            if (tree.child_first_of(parent) != node) return;
        },
        else => {},
    }

    scan.record_early(context, tree, outcome, .invalid_type, tree.at(node).token_start);
}

fn check_strict_type_name(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .type_identifier);

    const text = context.node_text(tree, node);
    const is_strict_word = scan.is_strict_reserved(text);

    if (!is_strict_word) {
        const is_await = scan.ident_eql_ascii(&.{ .target = "await", .text = text });
        if (!is_await) return;
    }

    if (scan.in_ambient_context(context, tree, node)) return;

    if (tree.parent_of(node)) |parent| {
        const qualified_rhs = tree.kind_at(parent) == .nested_type_identifier and
            tree.child_first_of(parent) != node;

        if (qualified_rhs) return;
    }

    const forbidden = if (is_strict_word)
        scan.in_strict_context(context, tree, node) or
            (scan.ident_eql_ascii(&.{ .target = "yield", .text = text }) and
                type_name_in_enclosing_context(context, tree, node, .generator))
    else
        scan.in_module_top_level(context, tree, node) or
            type_name_in_enclosing_context(context, tree, node, .async_fn);

    if (forbidden) {
        scan.record_early(context, tree, outcome, .invalid_identifier, tree.at(node).token_start);
    }
}

fn check_import_type_member(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .import_type);

    const parent = tree.parent_of(node) orelse return;

    switch (tree.kind_at(parent)) {
        .member_expression, .nested_identifier, .nested_type_identifier => {},
        else => return,
    }

    if (tree.child_first_of(parent) != node) return;

    const name = tree.sibling_next_of(node) orelse return;

    check_type_member_word(context, tree, outcome, name);
}

fn check_tuple_label(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .required_parameter or tree.kind_at(node) == .optional_parameter);

    const parent = tree.parent_of(node) orelse return;
    if (tree.kind_at(parent) != .tuple_type) return;

    const first = tree.child_first_of(node) orelse return;

    const label = if (tree.kind_at(first) == .rest_pattern)
        tree.child_first_of(first) orelse return
    else
        first;

    check_type_member_word(context, tree, outcome, label);
}

fn check_type_member_word(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    name: u32,
) void {
    assert(name < tree.count());
    assert(context.dialect.typed());

    const text = context.node_text(tree, name);
    const is_strict_word = scan.is_strict_reserved(text);

    if (!is_strict_word) {
        if (!scan.ident_eql_ascii(&.{ .target = "await", .text = text })) return;
    }

    if (scan.in_ambient_context(context, tree, name)) return;

    const forbidden = if (is_strict_word)
        scan.in_strict_context(context, tree, name)
    else
        scan.in_module_top_level(context, tree, name);

    if (!forbidden) return;

    const start = tree.at(name).token_start;

    if (is_tuple_label(tree, name)) {
        scan.record_semantic(context, tree, outcome, .invalid_identifier, start);
    } else {
        scan.record_early(context, tree, outcome, .invalid_identifier, start);
    }
}

fn is_tuple_label(tree: *const Tree, name: u32) bool {
    assert(name < tree.count());
    assert(tree.kind_at(name).is_node());

    var held = name;

    for (0..2) |_| {
        held = tree.parent_of(held) orelse return false;
        if (tree.kind_at(held) != .rest_pattern) break;
    }

    const list = tree.parent_of(held) orelse return false;

    return tree.kind_at(list) == .tuple_type;
}

fn type_name_in_enclosing_context(
    context: *const Context,
    tree: *const Tree,
    node: u32,
    kind: EnclosingKind,
) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .type_identifier);

    const parent = tree.parent_of(node) orelse return false;

    const anchor: u32 = switch (tree.kind_at(parent)) {
        .interface_declaration, .type_alias_declaration => blk: {
            if (tree.child_first_of(parent) != node) return false;
            break :blk parent;
        },
        .type_parameter => blk: {
            if (scan.child_of_kind(tree, parent, .type_identifier) != node) return false;
            break :blk type_parameter_enclosing_anchor(tree, parent) orelse return false;
        },
        else => return false,
    };

    return switch (kind) {
        .async_fn => scan.in_async_context(context, tree, anchor),
        .generator => scan.in_generator_context(context, tree, anchor),
    };
}

fn type_parameter_enclosing_anchor(tree: *const Tree, parameter: u32) ?u32 {
    assert(parameter < tree.count());
    assert(tree.kind_at(parameter) == .type_parameter);

    const list = tree.parent_of(parameter) orelse return null;
    if (tree.kind_at(list) != .type_parameters) return null;

    const owner = tree.parent_of(list) orelse return null;

    switch (tree.kind_at(owner)) {
        .call_signature, .construct_signature, .constructor_type, .function_type => return null,
        .method_signature => {
            const container = tree.parent_of(owner) orelse return null;
            if (tree.kind_at(container) == .object_type) return null;
        },
        else => {},
    }

    return tree.parent_of(owner);
}

fn check_intrinsic_alias(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .type_alias_declaration);

    const rhs = scan.child_last(tree, node) orelse return;
    const rhs_kind = tree.kind_at(rhs);

    if (is_bare_intrinsic_type(context, tree, rhs)) {
        if (!intrinsic_alias_allowed(context, tree, node)) {
            scan.record_semantic(context, tree, outcome, .invalid_type, tree.at(rhs).token_start);
        }

        return;
    }

    switch (rhs_kind) {
        .array_type, .intersection_type, .lookup_type, .union_type => {},
        else => return,
    }

    const first = tree.at(rhs).token_start;

    if (first < context.tokens.len) {
        if (std.mem.eql(u8, context.token_text(first), "intrinsic")) {
            const next = scan.significant_next(context, .{
                .from = first + 1,
                .limit = @intCast(context.tokens.len),
            });

            if (next) |position| {
                if (context.raw[position] != .dot) {
                    scan.record_early(context, tree, outcome, .invalid_type, first);
                }
            } else {
                scan.record_early(context, tree, outcome, .invalid_type, first);
            }
        }
    }
}

fn is_bare_intrinsic_type(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.dialect.typed());

    const kind = tree.kind_at(node);

    if (kind != .type_identifier) {
        if (kind != .predefined_type) return false;
    }

    return std.mem.eql(u8, context.node_text(tree, node), "intrinsic");
}

fn intrinsic_alias_allowed(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .type_alias_declaration);

    const name_node = scan.child_of_kind(tree, node, .type_identifier) orelse return false;
    const name = context.node_text(tree, name_node);
    const parameter_list = scan.child_of_kind(tree, node, .type_parameters);
    if (std.mem.eql(u8, name, "BuiltinIteratorReturn")) return parameter_list == null;

    const known = std.mem.eql(u8, name, "Uppercase") or
        std.mem.eql(u8, name, "Lowercase") or
        std.mem.eql(u8, name, "Capitalize") or
        std.mem.eql(u8, name, "Uncapitalize") or
        std.mem.eql(u8, name, "NoInfer");

    if (!known) return false;

    var parameter_count: u32 = 0;
    var child = tree.child_first_of(parameter_list orelse return false);

    for (0..tree.count()) |_| {
        const held = child orelse break;

        if (tree.kind_at(held) == .type_parameter) parameter_count += 1;

        child = tree.sibling_next_of(held);
    }

    return parameter_count == 1;
}

fn check_type_query(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .type_query);

    if (tree.child_first_of(node) == null) {
        scan.record_early(context, tree, outcome, .invalid_type, tree.at(node).token_start);
    }
}

fn check_infer_type(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .infer_type);

    if (!scan.has_child_kind(tree, node, .type_identifier)) {
        scan.record_early(context, tree, outcome, .invalid_type, tree.at(node).token_start);

        return;
    }

    var child = node;
    var parent = tree.parent_of(node);

    for (0..tree.count()) |_| {
        const held = parent orelse break;

        if (tree.kind_at(held) == .conditional_type) {
            if (scan.child_at(tree, .{ .node = held, .target = 1 }) == child) return;
        }

        child = held;
        parent = tree.parent_of(held);
    }

    scan.record_early(context, tree, outcome, .invalid_type, tree.at(node).token_start);
}

fn check_conditional_type(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .conditional_type);

    const check_node_id = tree.child_first_of(node) orelse return;

    const starts_with_asserts = tree.kind_at(check_node_id) == .type_identifier and
        std.mem.eql(u8, context.node_text(tree, check_node_id), "asserts");

    if (starts_with_asserts) {
        const extension = scan.significant_next(context, .{
            .from = tree.at(check_node_id).token_end,
            .limit = tree.at(node).token_end,
        });

        if (extension) |position| {
            const same_line_extends = context.raw[position] == .extends_keyword and
                !scan.line_break_between(context, .{
                    .first = tree.at(check_node_id).token_start,
                    .second = position,
                });

            if (same_line_extends) {
                scan.record_early(context, tree, outcome, .invalid_type, position);
            }
        }
    }
}

fn check_import_in_type(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .import_node);

    var current = tree.parent_of(node);

    for (0..tree.count()) |_| {
        const held = current orelse return;
        const kind = tree.kind_at(held);

        if (kind == .call_expression) return;

        const is_type = kind == .type_query or kind.category() == .type;

        if (is_type) {
            scan.record_early(context, tree, outcome, .invalid_type, tree.at(node).token_start);

            return;
        }

        const traverses = kind == .member_expression or kind == .generic_type;
        if (!traverses) return;

        current = tree.parent_of(held);
    }
}

fn check_import_type(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .import_type);

    const arguments = scan.child_of_kind(tree, node, .arguments) orelse {
        scan.record_early(context, tree, outcome, .invalid_type, tree.at(node).token_start);

        return;
    };

    const arguments_span = tree.at(arguments);

    const close = scan.significant_previous(context, .{
        .floor = arguments_span.token_start,
        .from = arguments_span.token_end,
    });

    if (close) |close_position| {
        if (context.raw[close_position] == .paren_close) {
            if (scan.significant_previous(context, .{
                .floor = arguments_span.token_start,
                .from = close_position,
            })) |previous| {
                if (context.raw[previous] == .comma) {
                    scan.record_early(context, tree, outcome, .invalid_type, previous);
                }
            }
        }
    }

    const first = tree.child_first_of(arguments) orelse {
        scan.record_early(context, tree, outcome, .invalid_type, arguments_span.token_start);

        return;
    };

    if (tree.kind_at(first) != .string_node) {
        scan.record_semantic(context, tree, outcome, .invalid_type, tree.at(first).token_start);
    }

    const second = tree.sibling_next_of(first) orelse return;

    if (tree.sibling_next_of(second) != null) {
        scan.record_early(context, tree, outcome, .invalid_type, tree.at(second).token_start);

        return;
    }

    check_import_type_options(context, tree, outcome, second);
}

fn check_import_type_options(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    options: u32,
) void {
    assert(options < tree.count());
    assert(context.dialect.typed());

    if (tree.kind_at(options) != .object) {
        scan.record_early(context, tree, outcome, .invalid_type, tree.at(options).token_start);

        return;
    }

    const entry = tree.child_first_of(options) orelse {
        scan.record_early(context, tree, outcome, .invalid_type, tree.at(options).token_start);

        return;
    };

    const invalid_entry = tree.sibling_next_of(entry) != null or tree.kind_at(entry) != .pair;

    if (invalid_entry) {
        scan.record_early(context, tree, outcome, .invalid_type, tree.at(entry).token_start);

        return;
    }

    const key = tree.child_first_of(entry) orelse return;
    const value = tree.sibling_next_of(key) orelse return;
    const is_name = tree.kind_at(key) == .property_identifier;
    const is_with = is_name and std.mem.eql(u8, context.node_text(tree, key), "with");

    if (!is_with) {
        const start = tree.at(key).token_start;
        const is_assert = is_name and std.mem.eql(u8, context.node_text(tree, key), "assert");

        if (is_assert) {
            scan.record_semantic(context, tree, outcome, .invalid_type, start);
        } else {
            scan.record_early(context, tree, outcome, .invalid_type, start);
        }

        return;
    }

    check_attributes_object(context, tree, outcome, value);
}

fn check_import_attribute(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .import_attribute);

    const object = scan.child_of_kind(tree, node, .object) orelse return;

    check_attributes_object(context, tree, outcome, object);
}

fn check_attributes_object(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    object: u32,
) void {
    assert(object < tree.count());
    assert(context.dialect.typed());

    if (tree.kind_at(object) != .object) {
        scan.record_early(context, tree, outcome, .invalid_import, tree.at(object).token_start);

        return;
    }

    var child = tree.child_first_of(object);

    for (0..tree.count()) |_| {
        const held = child orelse break;

        if (tree.kind_at(held) != .pair) {
            scan.record_early(context, tree, outcome, .invalid_import, tree.at(held).token_start);
        } else if (tree.child_first_of(held)) |key| {
            const key_kind = tree.kind_at(key);
            const valid_key = key_kind == .property_identifier or key_kind == .string_node;

            if (!valid_key) {
                const start = tree.at(key).token_start;

                scan.record_early(context, tree, outcome, .invalid_import, start);
            }
        } else {}

        child = tree.sibling_next_of(held);
    }
}

fn check_type_arguments_comma(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .type_arguments);

    const span = tree.at(node);

    const close = scan.significant_previous(context, .{
        .floor = span.token_start,
        .from = span.token_end,
    }) orelse return;

    if (context.raw[close] != .greater) return;

    const previous = scan.significant_previous(context, .{
        .floor = span.token_start,
        .from = close,
    }) orelse return;

    if (context.raw[previous] == .comma) {
        if (in_import_type_arguments(tree, node)) return;

        if (in_expression_arguments(tree, node)) {
            scan.record_semantic(context, tree, outcome, .invalid_type, previous);
        } else {
            scan.record_early(context, tree, outcome, .invalid_type, previous);
        }
    }
}

fn in_expression_arguments(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .type_arguments);

    const parent = tree.parent_of(node) orelse return false;

    switch (tree.kind_at(parent)) {
        .call_expression, .new_expression => return true,
        .instantiation_expression => {
            const owner = tree.parent_of(parent) orelse return true;

            return tree.kind_at(owner) != .type_query;
        },
        else => return false,
    }
}

fn in_import_type_arguments(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .type_arguments);

    var current: ?u32 = node;

    for (0..tree.count()) |_| {
        const held = current orelse return false;

        if (tree.kind_at(held) == .type_arguments) {
            if (is_import_type_arguments(tree, held)) return true;
        }

        current = tree.parent_of(held);
    }

    return false;
}

fn is_import_type_arguments(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .type_arguments);

    const owner = tree.parent_of(node) orelse return false;
    var held = tree.child_first_of(owner) orelse return false;

    for (0..tree.count()) |_| {
        switch (tree.kind_at(held)) {
            .import_type => return true,
            .member_expression, .nested_identifier, .nested_type_identifier => {
                held = tree.child_first_of(held) orelse return false;
            },
            else => return false,
        }
    }

    return false;
}

fn check_computed_property_name(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .computed_property_name);

    const span = tree.at(node);

    const open = scan.token_in_range(
        context,
        .{ .end = span.token_end, .start = span.token_start },
        .bracket_open,
    ) orelse return;

    const next = scan.significant_next(context, .{
        .from = open + 1,
        .limit = span.token_end,
    }) orelse return;

    if (context.raw[next] == .bracket_close) {
        scan.record_early(context, tree, outcome, .invalid_property, next);

        return;
    }

    if (!computed_name_requires_entity_or_literal(context, tree, node)) return;

    const expression = tree.child_first_of(node) orelse return;

    if (!is_computed_entity_or_literal(context, tree, expression)) {
        scan.record_semantic(context, tree, outcome, .invalid_property, span.token_start);
    }
}

fn computed_name_requires_entity_or_literal(
    context: *const Context,
    tree: *const Tree,
    node: u32,
) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .computed_property_name);

    const parent = tree.parent_of(node) orelse return false;

    return switch (tree.kind_at(parent)) {
        .abstract_method_signature,
        .method_signature,
        => scan.accessor_kind(context, tree, parent) == .none,
        .property_signature => true,
        .public_field_definition => blk: {
            const owner = tree.parent_of(parent) orelse break :blk false;
            break :blk tree.kind_at(owner) == .class_body;
        },
        .method_definition => blk: {
            const owner = tree.parent_of(parent) orelse break :blk false;
            if (tree.kind_at(owner) != .class_body) break :blk false;
            if (scan.accessor_kind(context, tree, parent) != .none) break :blk false;
            break :blk !scan.has_child_kind(tree, parent, .statement_block);
        },
        else => false,
    };
}

fn is_computed_entity_or_literal(context: *const Context, tree: *const Tree, expression: u32) bool {
    assert(expression < tree.count());
    assert(context.dialect.typed());

    return switch (tree.kind_at(expression)) {
        .string_node, .identifier_node => true,
        .number_node => !scan.is_bigint_literal(context.node_text(tree, expression)),
        .template_string => !scan.has_child_kind(tree, expression, .template_substitution),
        .unary_expression => is_signed_number_literal(context, tree, expression),
        .member_expression => is_entity_member_chain(tree, expression),
        else => false,
    };
}

fn is_signed_number_literal(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .unary_expression);

    const span = tree.at(node);
    if (span.token_start >= span.token_end) return false;

    const operator = context.raw[span.token_start];

    if (operator != .plus) {
        if (operator != .minus) return false;
    }

    const operand = tree.child_first_of(node) orelse return false;
    if (tree.kind_at(operand) != .number_node) return false;

    return !scan.is_bigint_literal(context.node_text(tree, operand));
}

fn is_entity_member_chain(tree: *const Tree, root: u32) bool {
    assert(root < tree.count());
    assert(tree.kind_at(root) == .member_expression);

    var current = root;

    for (0..tree.count()) |_| {
        const object = tree.child_first_of(current) orelse return false;
        const link = tree.sibling_next_of(object) orelse return false;
        const property = if (tree.kind_at(link) == .optional_chain)
            tree.sibling_next_of(link) orelse return false
        else
            link;

        if (tree.kind_at(property) != .property_identifier) return false;

        switch (tree.kind_at(object)) {
            .identifier_node => return true,
            .member_expression => current = object,
            else => return false,
        }
    }

    return false;
}

fn check_index_signature(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    const context = table.context;

    assert(node < tree.count());
    assert(tree.kind_at(node) == .index_signature);

    const span = tree.at(node);

    if (scan.has_child_kind(tree, node, .mapped_type_clause)) {
        const parent = tree.parent_of(node) orelse return;

        if (tree.kind_at(parent) != .object_type) {
            scan.record_early(context, tree, outcome, .invalid_type, span.token_start);
        }

        return;
    }

    const mapped_ann = scan.has_child_kind(tree, node, .opting_type_annotation) or
        scan.has_child_kind(tree, node, .adding_type_annotation) or
        scan.has_child_kind(tree, node, .omitting_type_annotation);

    if (mapped_ann) {
        scan.record_early(context, tree, outcome, .invalid_type, span.token_start);

        return;
    }

    if (span.token_start < span.token_end) {
        const first = context.raw[span.token_start];
        const signed = first == .plus or first == .minus;

        if (signed) {
            scan.record_early(context, tree, outcome, .invalid_type, span.token_start);
        }
    }

    if (!scan.has_child_kind(tree, node, .type_annotation)) {
        scan.record_early(context, tree, outcome, .invalid_type, span.token_start);
    }

    check_index_brackets(table, tree, outcome, node);
}

fn check_index_brackets(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    const context = table.context;

    assert(node < tree.count());
    assert(tree.kind_at(node) == .index_signature);

    const span = tree.at(node);

    const open = scan.token_in_range(
        context,
        .{ .end = span.token_end, .start = span.token_start },
        .bracket_open,
    ) orelse return;

    const close_from = index_parameters_end(tree, .{ .from = open + 1, .node = node });

    const close = scan.token_in_range(
        context,
        .{ .end = span.token_end, .start = close_from },
        .bracket_close,
    ) orelse return;

    if (scan.significant_previous(context, .{ .floor = open + 1, .from = close })) |before_close| {
        if (context.raw[before_close] == .comma) {
            scan.record_early(context, tree, outcome, .invalid_type, before_close);
        }
    }

    var parameter_count: u32 = 0;
    var parameter_start = open;
    var key_type: ?u32 = null;
    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse break;
        const held_span = tree.at(held);

        if (held_span.token_start > open) {
            if (held_span.token_end <= close) {
                if (tree.kind_at(held) == .identifier_node) {
                    parameter_start = if (parameter_count == 0)
                        held_span.token_start
                    else
                        parameter_start;

                    parameter_count += 1;
                } else if (key_type == null) {
                    key_type = held;
                } else {}
            }
        }

        child = tree.sibling_next_of(held);
    }

    if (parameter_count != 1) {
        scan.record_early(context, tree, outcome, .invalid_type, parameter_start);
    } else if (key_type) |type_node| {
        if (!index_keys.is_index_key(table, type_node)) {
            scan.record_semantic(context, tree, outcome, .invalid_type, parameter_start);
        }
    } else {}
}

fn index_parameters_end(tree: *const Tree, bounds: struct { from: u32, node: u32 }) u32 {
    assert(bounds.node < tree.count());
    assert(tree.kind_at(bounds.node) == .index_signature);

    var end = bounds.from;
    var child = tree.child_first_of(bounds.node);

    for (0..tree.count()) |_| {
        const held = child orelse return end;
        if (tree.kind_at(held) == .type_annotation) return end;

        end = @max(end, tree.at(held).token_end);
        child = tree.sibling_next_of(held);
    }

    return end;
}

fn check_unique_symbol(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .predefined_type);

    const span = tree.at(node);
    if (span.token_start >= span.token_end) return;
    if (!std.mem.eql(u8, context.token_text(span.token_start), "unique")) return;

    var outer = node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(outer) orelse break;
        if (tree.kind_at(parent) != .parenthesized_type) break;

        outer = parent;
    }

    const ann = tree.parent_of(outer) orelse {
        scan.record_early(context, tree, outcome, .invalid_type, span.token_start);

        return;
    };

    if (tree.kind_at(ann) != .type_annotation) {
        scan.record_semantic(context, tree, outcome, .invalid_type, span.token_start);

        return;
    }

    const declaration = tree.parent_of(ann) orelse {
        scan.record_early(context, tree, outcome, .invalid_type, span.token_start);

        return;
    };

    if (!unique_symbol_allowed_on(context, tree, declaration)) {
        scan.record_semantic(context, tree, outcome, .invalid_type, span.token_start);
    }
}

fn unique_symbol_allowed_on(context: *const Context, tree: *const Tree, declaration: u32) bool {
    assert(declaration < tree.count());
    assert(context.dialect.typed());

    return switch (tree.kind_at(declaration)) {
        .variable_declarator => blk: {
            const binding = tree.child_first_of(declaration) orelse break :blk false;
            if (tree.kind_at(binding) != .identifier_node) break :blk false;

            const parent = tree.parent_of(declaration) orelse break :blk false;
            if (tree.kind_at(parent) != .lexical_declaration) break :blk false;
            break :blk context.raw[tree.at(parent).token_start] == .const_keyword;
        },
        .property_signature => blk: {
            const key = scan.member_key_node(tree, declaration) orelse break :blk false;

            break :blk scan.word_in_range(
                context,
                .{ .end = tree.at(key).token_start, .start = tree.at(declaration).token_start },
                "readonly",
            ) != null;
        },
        .public_field_definition => blk: {
            const key = scan.member_key_node(tree, declaration) orelse break :blk false;
            const start = tree.at(declaration).token_start;
            const key_start = tree.at(key).token_start;

            const static_position = scan.token_in_range(
                context,
                .{ .end = key_start, .start = start },
                .static_keyword,
            );

            const is_readonly = scan.word_in_range(
                context,
                .{ .end = key_start, .start = start },
                "readonly",
            ) != null;

            break :blk static_position != null and is_readonly;
        },
        else => false,
    };
}

fn check_tuple_type(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .tuple_type);

    var seen_optional = false;
    var seen_open_rest = false;
    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse break;
        const kind = tree.kind_at(held);

        switch (kind) {
            .optional_parameter => {
                if (scan.has_child_kind(tree, held, .rest_pattern)) {
                    const start = tree.at(held).token_start;

                    scan.record_early(context, tree, outcome, .invalid_type, start);
                } else if (seen_open_rest) {
                    const start = tree.at(held).token_start;

                    scan.record_semantic(context, tree, outcome, .invalid_type, start);
                } else {}

                seen_optional = true;
            },
            .optional_type => {
                if (seen_open_rest) {
                    const start = tree.at(held).token_start;

                    scan.record_semantic(context, tree, outcome, .invalid_type, start);
                }

                seen_optional = true;
            },
            else => {
                if (is_tuple_rest_element(tree, held)) {
                    check_tuple_rest_element(context, tree, outcome, held, &seen_open_rest);
                } else if (seen_optional) {
                    const start = tree.at(held).token_start;

                    scan.record_semantic(context, tree, outcome, .invalid_type, start);
                } else {}
            },
        }

        child = tree.sibling_next_of(held);
    }
}

fn check_this_type(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .this_type);

    var child = tree.rise_of(node).top;

    for (0..tree.count()) |_| {
        const held = tree.parent_of(child) orelse break;

        if (is_this_container(tree, held)) {
            if (container_allows_this_type(context, tree, .{ .child = child, .container = held })) {
                return;
            }

            break;
        }

        const inner = switch (tree.kind_at(held)) {
            .computed_property_name => tree.parent_of(tree.parent_of(held) orelse break),
            .decorator => tree.parent_of(held),
            else => held,
        };

        child = tree.rise_of(inner orelse break).top;
    }

    scan.record_semantic(context, tree, outcome, .invalid_this_type, tree.at(node).token_start);
}

fn is_this_container(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node).is_node());

    const kind = tree.kind_at(node);
    if (kind == .index_signature) return !scan.has_child_kind(tree, node, .mapped_type_clause);

    return std.mem.findScalar(Kind, &this_container_kinds, kind) != null;
}

fn container_allows_this_type(
    context: *const Context,
    tree: *const Tree,
    options: struct { child: u32, container: u32 },
) bool {
    assert(options.child > options.container);
    assert(is_this_container(tree, options.container));

    const owner = tree.parent_of(options.container) orelse return false;
    const kind = tree.kind_at(options.container);

    switch (tree.kind_at(owner)) {
        .class_body => {},
        .interface_body => return true,
        else => return false,
    }

    if (kind == .class_static_block) return false;

    if (scan.is_constructor_member(context, tree, options.container)) {
        return tree.kind_at(options.child) == .statement_block;
    }

    const start = scan.member_modifiers_start(tree, options.container);
    const end = tree.at(options.container).token_end;

    const limit = if (scan.member_key_node(tree, options.container)) |key|
        tree.at(key).token_start
    else if (kind == .index_signature)
        scan.token_in_range(context, .{ .end = end, .start = start }, .bracket_open) orelse end
    else
        start;

    return scan.token_in_range(context, .{ .end = limit, .start = start }, .static_keyword) == null;
}

fn check_predicate(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .type_predicate or tree.kind_at(node) == .asserts);

    const direct_parent = tree.parent_of(node) orelse return;

    const nested_in_asserts = tree.kind_at(node) == .type_predicate and
        tree.kind_at(direct_parent) == .asserts;

    if (nested_in_asserts) return;

    const owner = predicate_owner(tree, node) orelse {
        scan.record_early(context, tree, outcome, .invalid_type, tree.at(node).token_start);

        return;
    };

    if (!predicate_owner_allowed(context, tree, owner)) {
        scan.record_early(context, tree, outcome, .invalid_type, tree.at(node).token_start);

        return;
    }

    const target = predicate_target_ident(tree, node) orelse return;
    const parameter_list = scan.child_of_kind(tree, owner, .formal_parameters) orelse return;
    const name = context.node_text(tree, target);
    if (name.len == 0) return;

    if (predicate_target_forbidden(context, tree, parameter_list, name)) {
        scan.record_semantic(context, tree, outcome, .invalid_type, tree.at(target).token_start);
    }
}

fn predicate_owner(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .type_predicate or tree.kind_at(node) == .asserts);

    const parent = tree.parent_of(node) orelse return null;

    return switch (tree.kind_at(parent)) {
        .type_predicate_annotation, .asserts_annotation => tree.parent_of(parent),
        .function_type, .constructor_type => parent,
        else => null,
    };
}

fn predicate_owner_allowed(context: *const Context, tree: *const Tree, owner: u32) bool {
    assert(owner < tree.count());
    assert(context.dialect.typed());

    return switch (tree.kind_at(owner)) {
        .arrow_function,
        .call_signature,
        .function_declaration,
        .function_expression,
        .function_signature,
        .function_type,
        .generator_function,
        .generator_function_declaration,
        => true,
        .abstract_method_signature, .method_definition, .method_signature => {
            return !scan.is_constructor_member(context, tree, owner) and
                scan.accessor_kind(context, tree, owner) == .none;
        },
        else => false,
    };
}

fn predicate_target_ident(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .type_predicate or tree.kind_at(node) == .asserts);

    const first = tree.child_first_of(node) orelse return null;
    if (tree.kind_at(first) == .identifier_node) return first;

    if (tree.kind_at(first) == .type_predicate) {
        const inner = tree.child_first_of(first) orelse return null;
        if (tree.kind_at(inner) == .identifier_node) return inner;
    }

    return null;
}

fn predicate_target_forbidden(
    context: *const Context,
    tree: *const Tree,
    parameter_list: u32,
    name: []const u8,
) bool {
    assert(parameter_list < tree.count());
    assert(name.len > 0);

    var found_in_pattern = false;
    var child = tree.child_first_of(parameter_list);

    for (0..tree.count()) |_| {
        const held = child orelse break;
        const pat = parameter_pattern(tree, held) orelse {
            child = tree.sibling_next_of(held);

            continue;
        };

        switch (tree.kind_at(pat)) {
            .identifier_node => {
                if (std.mem.eql(u8, context.node_text(tree, pat), name)) return false;
            },
            .rest_pattern => {
                if (tree.child_first_of(pat)) |rest_id| {
                    const matched = tree.kind_at(rest_id) == .identifier_node and
                        std.mem.eql(u8, context.node_text(tree, rest_id), name);

                    if (matched) return true;
                }
            },
            .array_pattern, .object_pattern => {
                if (pattern_binds_name(context, tree, pat, name)) found_in_pattern = true;
            },
            else => {},
        }

        child = tree.sibling_next_of(held);
    }

    return found_in_pattern;
}

fn parameter_pattern(tree: *const Tree, parameter: u32) ?u32 {
    assert(parameter < tree.count());
    assert(tree.kind_at(parameter).is_node());

    var child = tree.child_first_of(parameter);

    for (0..tree.count()) |_| {
        const held = child orelse return null;

        switch (tree.kind_at(held)) {
            .accessibility_modifier, .decorator, .override_modifier => {},
            else => return held,
        }

        child = tree.sibling_next_of(held);
    }

    return null;
}

fn pattern_binds_name(
    context: *const Context,
    tree: *const Tree,
    root: u32,
    name: []const u8,
) bool {
    assert(root < tree.count());
    assert(name.len > 0);

    var current = tree.child_first_of(root) orelse return false;

    for (0..tree.count()) |_| {
        const kind = tree.kind_at(current);
        const is_ident = kind == .identifier_node or kind == .shorthand_property_identifier_pattern;

        if (is_ident) {
            if (std.mem.eql(u8, context.node_text(tree, current), name)) return true;
        }

        if (tree.child_first_of(current)) |next| {
            current = next;

            continue;
        }

        current = next_in_pattern(tree, .{ .root = root, .start = current }) orelse return false;
    }

    return false;
}

fn next_in_pattern(tree: *const Tree, bounds: struct { root: u32, start: u32 }) ?u32 {
    assert(bounds.start < tree.count());
    assert(bounds.root < bounds.start);

    var held = bounds.start;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(held) orelse return null;
        const parent_kind = tree.kind_at(parent);
        const skip_rhs = (parent_kind == .assignment_pattern or
            parent_kind == .object_assignment_pattern) and
            tree.child_first_of(parent) == held;

        if (!skip_rhs) {
            if (tree.sibling_next_of(held)) |sibling| return sibling;
        }

        if (parent == bounds.root) return null;

        held = parent;
    }

    return null;
}

fn check_type_parameters(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    const context = table.context;

    assert(node < tree.count());
    assert(tree.kind_at(node) == .type_parameters);

    const owner = tree.parent_of(node) orelse return;
    const owner_kind = tree.kind_at(owner);

    const allow_variance = switch (owner_kind) {
        .abstract_class_declaration,
        .class,
        .class_declaration,
        .interface_declaration,
        => true,
        .type_alias_declaration => !parameters.alias_refuses_variance(table, owner),
        else => false,
    };

    const allow_const = owner_kind != .interface_declaration and
        owner_kind != .type_alias_declaration;

    const rules: TypeParamRules = .{
        .allow_const = allow_const,
        .allow_variance = allow_variance,
        .is_alias = owner_kind == .type_alias_declaration,
    };

    var seen_default = false;
    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse return;

        child = tree.sibling_next_of(held);

        if (tree.kind_at(held) != .type_parameter) continue;

        check_single_type_parameter(context, tree, outcome, held, rules, &seen_default);
    }

    unreachable;
}

fn check_single_type_parameter(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    type_parameter: u32,
    rules: TypeParamRules,
    seen_default: *bool,
) void {
    assert(type_parameter < tree.count());
    assert(tree.kind_at(type_parameter) == .type_parameter);

    const span = tree.at(type_parameter);
    const name = scan.child_of_kind(tree, type_parameter, .type_identifier) orelse {
        scan.record_early(context, tree, outcome, .invalid_type, span.token_start);

        return;
    };

    const name_text = context.node_text(tree, name);

    if (scan.is_predefined_name(name_text)) {
        scan.record_semantic(context, tree, outcome, .invalid_type, tree.at(name).token_start);
    }

    if (std.mem.eql(u8, name_text, "out")) {
        if (scan.child_of_kind(tree, type_parameter, .constraint)) |con| {
            const name_position = tree.at(name).token_start;
            const con_position = tree.at(con).token_start;

            if (!scan.line_break_between(context, .{
                .first = name_position,
                .second = con_position,
            })) {
                scan.record_early(context, tree, outcome, .invalid_type, con_position);
            }
        }
    }

    check_type_parameter_modifiers(
        context,
        tree,
        outcome,
        &.{
            .limit = span.token_end,
            .name_start = tree.at(name).token_start,
            .rules = rules,
            .start = span.token_start,
        },
    );

    if (scan.has_child_kind(tree, type_parameter, .default_type)) {
        seen_default.* = true;
    } else if (seen_default.*) {
        scan.record_semantic(context, tree, outcome, .invalid_type, tree.at(name).token_start);
    } else {}
}

fn check_type_parameter_modifiers(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    mods: *const TypeParamModifiers,
) void {
    assert(mods.start <= mods.name_start);
    assert(mods.name_start <= mods.limit);

    var seen_in = false;
    var seen_out = false;

    for (mods.start..mods.name_start) |index| {
        const position: u32 = @intCast(index);
        if (context.raw[position] == .comment) continue;

        if (scan.significant_next(context, .{ .from = position + 1, .limit = mods.limit })) |next| {
            if (scan.line_break_between(context, .{ .first = position, .second = next })) {
                scan.record_early(context, tree, outcome, .invalid_modifier, next);
            }
        }

        if (context.raw[position] == .in_keyword) {
            check_variance(context, tree, outcome, &mods.rules, position, seen_in or seen_out);

            seen_in = true;
        } else if (context.raw[position] == .const_keyword) {
            if (!mods.rules.allow_const) {
                scan.record_early(context, tree, outcome, .invalid_modifier, position);
            }
        } else if (std.mem.eql(u8, context.token_text(position), "out")) {
            check_variance(context, tree, outcome, &mods.rules, position, seen_out);

            seen_out = true;
        } else {}
    }
}

fn check_variance(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    rules: *const TypeParamRules,
    position: u32,
    is_misplaced: bool,
) void {
    assert(position < context.raw.len);
    assert(context.dialect.typed());

    if (is_misplaced) {
        scan.record_early(context, tree, outcome, .invalid_modifier, position);

        return;
    }

    if (rules.allow_variance) return;

    if (rules.is_alias) {
        scan.record_semantic(context, tree, outcome, .invalid_modifier, position);
    } else {
        scan.record_early(context, tree, outcome, .invalid_modifier, position);
    }
}

fn is_tuple_rest_element(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());

    const kind = tree.kind_at(node);
    if (kind == .rest_type) return true;
    if (kind != .required_parameter) return false;

    return scan.has_child_kind(tree, node, .rest_pattern);
}

fn check_tuple_rest_element(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    held: u32,
    seen_open_rest: *bool,
) void {
    assert(held < tree.count());
    assert(is_tuple_rest_element(tree, held));

    const inner = tuple_rest_inner_type(tree, held) orelse return;
    const start = tree.at(held).token_start;

    if (is_non_array_rest_type(context, tree, inner)) {
        scan.record_semantic(context, tree, outcome, .invalid_type, start);

        return;
    }

    if (is_open_array_rest(tree, inner)) {
        if (seen_open_rest.*) {
            scan.record_semantic(context, tree, outcome, .invalid_type, start);
        }

        seen_open_rest.* = true;
    }
}

fn tuple_rest_inner_type(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(is_tuple_rest_element(tree, node));

    if (tree.kind_at(node) == .rest_type) return tree.child_first_of(node);

    const ann = scan.child_of_kind(tree, node, .type_annotation) orelse return null;

    return tree.child_first_of(ann);
}

fn unwrap_type_parens_and_readonly(tree: *const Tree, node: u32) u32 {
    assert(node < tree.count());

    var current = node;

    for (0..tree.count()) |_| {
        const kind = tree.kind_at(current);

        if (kind == .parenthesized_type) {
            current = tree.child_first_of(current) orelse break;
        } else if (kind == .readonly_type) {
            current = tree.child_first_of(current) orelse break;
        } else {
            break;
        }
    }

    assert(current < tree.count());

    return current;
}

fn is_open_array_rest(tree: *const Tree, type_node: u32) bool {
    assert(type_node < tree.count());

    const inner = unwrap_type_parens_and_readonly(tree, type_node);

    return tree.kind_at(inner) == .array_type;
}

fn is_non_array_rest_type(context: *const Context, tree: *const Tree, type_node: u32) bool {
    assert(type_node < tree.count());
    assert(context.dialect.typed());

    const inner = unwrap_type_parens_and_readonly(tree, type_node);

    return switch (tree.kind_at(inner)) {
        .predefined_type => blk: {
            const span = tree.at(inner);
            if (span.token_start >= span.token_end) break :blk true;

            const text = context.token_text(span.token_start);
            if (std.mem.eql(u8, text, "any")) break :blk false;
            if (std.mem.eql(u8, text, "never")) break :blk false;

            break :blk true;
        },
        .type_identifier => std.mem.eql(u8, context.node_text(tree, inner), "bigint"),
        .object_type => !object_type_is_mapped(tree, inner),
        .literal_type,
        .template_literal_type,
        .function_type,
        .constructor_type,
        .this_type,
        => true,
        else => false,
    };
}

fn object_type_is_mapped(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .object_type);

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse return false;

        if (tree.kind_at(held) == .index_signature) {
            if (scan.has_child_kind(tree, held, .mapped_type_clause)) return true;
        }

        child = tree.sibling_next_of(held);
    }

    return false;
}

fn check_rest_parameter_type(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .required_parameter);

    const parent = tree.parent_of(node) orelse return;
    if (tree.kind_at(parent) == .tuple_type) return;
    if (!scan.has_child_kind(tree, node, .rest_pattern)) return;

    const ann = scan.child_of_kind(tree, node, .type_annotation) orelse return;
    const inner = tree.child_first_of(ann) orelse return;

    if (is_non_array_rest_type(context, tree, inner)) {
        scan.record_semantic(context, tree, outcome, .invalid_type, tree.at(inner).token_start);
    }
}

fn check_lookup_type(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .lookup_type);

    const object = tree.child_first_of(node) orelse return;
    const index = tree.sibling_next_of(object) orelse return;

    if (tree.kind_at(unwrap_type_parens_and_readonly(tree, object)) != .tuple_type) return;

    var current = index;

    for (0..tree.count()) |_| {
        if (tree.kind_at(current) != .parenthesized_type) break;

        current = tree.child_first_of(current) orelse break;
    }

    if (tree.kind_at(current) != .literal_type) return;

    const inner = tree.child_first_of(current) orelse return;
    if (tree.kind_at(inner) != .unary_expression) return;

    const span = tree.at(inner);
    if (span.token_start >= context.raw.len) return;
    if (context.raw[span.token_start] != .minus) return;

    const number = tree.child_first_of(inner) orelse return;
    if (tree.kind_at(number) != .number_node) return;

    if (is_nonzero_numeric_literal(context.node_text(tree, number))) {
        scan.record_semantic(context, tree, outcome, .invalid_type, tree.at(index).token_start);
    }
}

fn is_nonzero_numeric_literal(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len == 0) return false;
    if (scan.is_bigint_literal(text)) return false;

    const is_hex = if (text.len >= 2)
        text[0] == '0' and (text[1] == 'x' or text[1] == 'X')
    else
        false;

    const start: usize = if (is_hex) 2 else 0;

    for (text[start..]) |ch| {
        if (!is_hex) {
            if (ch == 'e') break;
            if (ch == 'E') break;
        }

        if (ch >= '1') {
            if (ch <= '9') return true;
        }

        if (is_hex) {
            if (ch >= 'a') {
                if (ch <= 'f') return true;
            }

            if (ch >= 'A') {
                if (ch <= 'F') return true;
            }
        }
    }

    return false;
}

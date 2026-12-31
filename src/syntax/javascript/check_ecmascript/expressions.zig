const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Diagnostic = @import("../../diagnostic.zig").Diagnostic;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const TrieType = @import("../trie.zig").TrieType;
const nodes = @import("nodes.zig");
const tokens = @import("tokens.zig");
const Tree = TreeType(Kind);

const Operands = struct {
    left: u32,
    right: u32,
};

const PatternItem = struct {
    container: u32,
    has_next: bool,
    item: u32,
};

const PatternStack = struct {
    depth: u32 = 0,

    fn pop(stack: *PatternStack, context: *const Context) ?u32 {
        const scratch = context.scratch;

        assert(stack.depth <= scratch.used);

        if (stack.depth == 0) return null;

        const offset = scratch.used - @sizeOf(u32);
        const item = scratch.at(u32, offset).*;

        scratch.release(offset);
        stack.depth -= 1;

        return item;
    }

    fn push(
        stack: *PatternStack,
        context: *const Context,
        outcome: *Structure,
        item: u32,
    ) void {
        assert(stack.depth <= context.scratch.used);
        assert(item < std.math.maxInt(u32));

        if (context.scratch.create(u32, item) == null) {
            nodes.record_exhausted(outcome);
        } else {
            stack.depth += 1;
        }
    }
};

const AssignedPattern = struct {
    assigned: bool align(4),
};

pub const AssignedPatterns = struct {
    kept: TrieType(AssignedPattern) = .empty,

    pub fn holds(
        patterns: *AssignedPatterns,
        context: *const Context,
        tree: *const Tree,
        start: u32,
    ) bool {
        const scratch = context.scratch;

        assert(start < tree.count());
        assert(context.tokens.len == context.raw.len);

        var child = start;
        var steps: u32 = 0;

        const assigned = for (0..tree.count()) |_| {
            if (steps > 0) {
                if (patterns.kept.first(scratch, child)) |held| break held.assigned;
            }

            switch (assignment_step(context, tree, child)) {
                .ascend => |parent| child = parent,
                .assigned => |held| break held,
            }

            steps += 1;
        } else unreachable;

        if (steps < pattern_steps_kept_min) return assigned;

        child = start;

        for (0..steps) |_| {
            const kept: AssignedPattern = .{ .assigned = assigned };

            _ = patterns.kept.insert_kept(scratch, child, kept) orelse break;

            child = tree.parent_of(child).?;
        }

        return assigned;
    }
};

const AssignmentStep = union(enum) {
    ascend: u32,
    assigned: bool,
};

const pattern_steps_kept_min: u32 = 8;

const RestMemberCheck = struct {
    assigned: bool,
    container: u32,
    container_kind: Kind,
    has_next: bool,
    item: u32,
};

const ScriptUse = enum {
    meta_property,
    super_call,
    super_property,
};

pub fn check_assignment(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    strict: bool,
) void {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (tree.parent_of(node)) |parent| {
        if (tree.kind_at(parent) == .object) return;
    }

    const lhs = tree.child_first_of(node) orelse return;
    if (context.interrupted(tree, lhs)) return;
    const kind = tree.kind_at(node);

    if (kind == .assignment_expression) {
        switch (tree.kind_at(lhs)) {
            .array, .array_pattern, .object, .object_pattern => {
                check_assignment_pattern(context, tree, outcome, lhs, strict);

                return;
            },
            else => {},
        }

        check_simple_target(context, tree, outcome, lhs, .{ .allow_call = true, .strict = strict });

        return;
    }

    assert(kind == .augmented_assignment_expression);

    const operator = nodes.binary_operator_token(context, tree, node);
    const logical = if (operator) |position| is_logical_assign_op(context.raw[position]) else false;

    check_simple_target(context, tree, outcome, lhs, .{ .allow_call = !logical, .strict = strict });
}

pub fn check_update(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    strict: bool,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .update_expression);

    const target = tree.child_first_of(node) orelse return;

    check_simple_target(context, tree, outcome, target, .{ .allow_call = true, .strict = strict });
}

pub fn check_for_in_target(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    strict: bool,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .for_in_statement);

    if (nodes.for_in_declaration_kind(context, tree, node) != null) return;

    const lhs = tree.child_first_of(node) orelse return;
    if (context.interrupted(tree, lhs)) return;

    switch (tree.kind_at(lhs)) {
        .array, .array_pattern, .object, .object_pattern => {
            check_assignment_pattern(context, tree, outcome, lhs, strict);

            return;
        },
        else => {},
    }

    check_simple_target(context, tree, outcome, lhs, .{ .allow_call = true, .strict = strict });
}

pub fn check_pattern_rest(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    assigned: bool,
) void {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const kind = tree.kind_at(node);

    assert(kind == .array_pattern or kind == .object_pattern);

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const item = child orelse break;
        const next = tree.sibling_next_of(item);

        check_pattern_member_rest(context, tree, outcome, .{
            .assigned = assigned,
            .container = node,
            .container_kind = kind,
            .has_next = next != null,
            .item = item,
        });

        child = next;
    }
}

fn check_pattern_member_rest(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    check: RestMemberCheck,
) void {
    assert(check.item < tree.count());
    assert(check.container < tree.count());

    const item_kind = tree.kind_at(check.item);

    if (item_kind == .assignment_pattern) {
        const first = tree.child_first_of(check.item) orelse return;

        if (tree.kind_at(first) == .rest_pattern) {
            const start = tree.at(first).token_start;

            nodes.record_early(context, tree, outcome, .invalid_assignment_target, start);
        }

        return;
    }

    if (item_kind != .rest_pattern) return;

    const listed: nodes.ListItem = .{ .child = check.item, .container = check.container };

    const inner = tree.child_first_of(check.item) orelse {
        const start = tree.at(check.item).token_start;

        nodes.record_early(context, tree, outcome, .invalid_assignment_target, start);

        return;
    };

    if (nodes.rest_error_position(context, tree, listed, check.has_next)) |position| {
        const named = context.dialect.typed() and check.has_next and !check.assigned;
        const start = if (named) tree.at(inner).token_start else position;

        nodes.record_early(context, tree, outcome, .rest_must_be_last, start);
    }

    const inner_kind = tree.kind_at(inner);
    const invalid_inner = inner_kind == .rest_pattern or inner_kind == .assignment_pattern;

    if (invalid_inner) {
        const start = tree.at(inner).token_start;

        nodes.record_early(context, tree, outcome, .invalid_assignment_target, start);

        return;
    }

    const plain_object = check.container_kind == .object_pattern and !check.assigned;

    if (plain_object) {
        const valid_ident = inner_kind == .identifier_node or inner_kind == .undefined;

        if (!valid_ident) {
            const start = tree.at(inner).token_start;

            nodes.record_early(context, tree, outcome, .invalid_assignment_target, start);
        }
    }
}

pub fn check_formal_parameters_rest(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    parameters: u32,
) void {
    assert(parameters < tree.count());
    assert(tree.kind_at(parameters) == .formal_parameters);

    var child = tree.child_first_of(parameters);

    for (0..tree.count()) |_| {
        const parameter = child orelse break;
        const next = tree.sibling_next_of(parameter);

        check_rest_parameter(
            context,
            tree,
            outcome,
            .{ .parameter = parameter, .parameters = parameters },
            next != null,
        );

        child = next;
    }
}

fn check_rest_parameter(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    options: struct { parameter: u32, parameters: u32 },
    has_next: bool,
) void {
    assert(options.parameter < tree.count());
    assert(options.parameters < tree.count());

    const rest = rest_node_of_parameter(tree, options.parameter) orelse return;
    const has_default = nodes.parameter_has_default(context, tree, options.parameter);

    const has_comma = nodes.has_comma_after(context, tree, .{
        .child = options.parameter,
        .container = options.parameters,
    });

    const rest_not_last = has_next or (has_comma and !context.dialect.typed());

    if (rest_not_last) {
        nodes.record_early(context, tree, outcome, .rest_must_be_last, tree.at(rest).token_start);
    } else if (has_default) {
        nodes.record_early(context, tree, outcome, .invalid_parameter, tree.at(rest).token_start);
    } else {}

    const inner = tree.child_first_of(rest) orelse return;

    if (tree.kind_at(inner) == .rest_pattern) {
        nodes.record_early(context, tree, outcome, .invalid_parameter, tree.at(inner).token_start);
    }
}

fn rest_node_of_parameter(tree: *const Tree, parameter: u32) ?u32 {
    assert(parameter < tree.count());

    switch (tree.kind_at(parameter)) {
        .rest_pattern => return parameter,
        .assignment_pattern => {
            const first = tree.child_first_of(parameter) orelse return null;
            if (tree.kind_at(first) == .rest_pattern) return first;
            return null;
        },
        .required_parameter, .optional_parameter => {},
        else => return null,
    }

    const pattern = nodes.parameter_pattern_node(tree, parameter) orelse return null;

    assert(pattern > parameter);

    if (tree.kind_at(pattern) == .rest_pattern) return pattern;
    return null;
}

pub fn check_object_literal(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .object);

    var proto_count: u32 = 0;
    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const member = child orelse break;

        switch (tree.kind_at(member)) {
            .assignment_expression, .augmented_assignment_expression => {
                const start = tree.at(member).token_start;

                nodes.record_early(context, tree, outcome, .invalid_property, start);
            },
            .pair => {
                if (pair_is_proto(context, tree, member)) {
                    proto_count += 1;

                    if (proto_count > 1) {
                        const start = tree.at(member).token_start;

                        nodes.record_early(context, tree, outcome, .duplicate_property, start);
                    }
                }
            },
            else => {},
        }

        child = tree.sibling_next_of(member);
    }
}

fn pair_is_proto(context: *const Context, tree: *const Tree, pair: u32) bool {
    assert(pair < tree.count());
    assert(tree.kind_at(pair) == .pair);

    const key = tree.child_first_of(pair) orelse return false;

    switch (tree.kind_at(key)) {
        .property_identifier, .string_node => {},
        else => return false,
    }

    return tokens.name_eql_ascii(&nodes.name_atom_of(context, tree, key), "__proto__");
}

pub fn check_call_expression(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .call_expression);

    const callee = tree.child_first_of(node) orelse return;
    const tail = nodes.child_last_of(tree, node) orelse return;
    const tail_kind = tree.kind_at(tail);

    if (tail_kind == .template_string) {
        const chained = tree.kind_at(callee) != .non_null_expression and
            nodes.is_optional_chain(context, tree, callee);

        if (chained) {
            const start = tree.at(tail).token_start;

            nodes.record_early(context, tree, outcome, .invalid_optional_chain, start);
        }

        if (is_dynamic_import_callee(context, tree, callee)) {
            nodes.record_early(context, tree, outcome, .invalid_import, tree.at(tail).token_start);
        }

        return;
    }

    if (!is_dynamic_import_callee(context, tree, callee)) return;

    const invalid_call = nodes.is_optional_chain(context, tree, node) or tail_kind != .arguments;

    if (invalid_call) {
        nodes.record_early(context, tree, outcome, .invalid_import, tree.at(node).token_start);

        return;
    }

    check_dynamic_import_arguments(context, tree, outcome, tail);
}

fn check_dynamic_import_arguments(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    arguments_node: u32,
) void {
    assert(arguments_node < tree.count());
    assert(tree.kind_at(arguments_node) == .arguments);

    var count: u32 = 0;
    var child = tree.child_first_of(arguments_node);

    for (0..tree.count()) |_| {
        const argument = child orelse break;

        if (tree.kind_at(argument) == .spread_element) {
            nodes.record_early(
                context,
                tree,
                outcome,
                .invalid_import,
                tree.at(argument).token_start,
            );
        }

        count += 1;
        child = tree.sibling_next_of(argument);
    }

    const bad_count = count == 0 or count > 2;

    if (bad_count) {
        nodes.record_early(
            context,
            tree,
            outcome,
            .invalid_import,
            tree.at(arguments_node).token_start,
        );
    }
}

pub fn check_new_expression(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .new_expression);

    const callee = tree.child_first_of(node) orelse return;

    if (nodes.is_optional_chain(context, tree, callee)) {
        record_optional_chain_error(context, tree, outcome, .invalid_optional_chain, .{
            .fallback_position = tree.at(callee).token_start,
            .node = callee,
        });
    }

    if (is_dynamic_import_callee(context, tree, callee)) {
        nodes.record_early(context, tree, outcome, .invalid_import, tree.at(callee).token_start);
    }
}

pub fn check_binary_expression(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .binary_expression);

    const op_position = nodes.binary_operator_token(context, tree, node) orelse return;
    const operator = context.raw[op_position];
    const left = tree.child_first_of(node) orelse return;
    const right = tree.sibling_next_of(left) orelse return;
    if (context.interrupted(tree, left)) return;

    switch (operator) {
        .star_star => {
            switch (tree.kind_at(left)) {
                .await_expression, .type_assertion, .unary_expression => {
                    const start = tree.at(left).token_start;

                    nodes.record_early(context, tree, outcome, .invalid_operator, start);
                },
                else => {},
            }
        },
        .ampersand_ampersand, .bar_bar, .question_question => check_operator_mix(
            context,
            tree,
            outcome,
            op_position,
            .{ .left = left, .right = right },
        ),
        else => {},
    }
}

fn check_operator_mix(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    operator: u32,
    operands: Operands,
) void {
    assert(operator < context.raw.len);
    assert(operands.left < operands.right);

    const nullish = context.raw[operator] == .question_question;
    const typed = context.dialect.typed();
    const left = logical_operator_of(context, tree, operands.left);
    const right = logical_operator_first(context, tree, operands.right);

    if (left) |held| {
        const mixed = (context.raw[held] == .question_question) != nullish;

        if (mixed) {
            const start = nodes.node_first_significant_token(context, tree, operands.left);
            const position = if (typed) start orelse operator else operator;

            nodes.record_early(context, tree, outcome, .invalid_operator, position);

            return;
        }
    }

    if (right) |held| {
        const mixed = (context.raw[held] == .question_question) != nullish;

        if (mixed) {
            const top = nodes.binary_operator_token(context, tree, operands.right) orelse held;
            const joined = context.raw[top] == .bar_bar;
            const operand = if (joined) operands.left else operands.right;
            const start = nodes.node_first_significant_token(context, tree, operand);
            const position = if (typed) start orelse held else held;

            nodes.record_early(context, tree, outcome, .invalid_operator, position);
        }
    }
}

fn logical_operator_first(context: *const Context, tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    var operator: ?u32 = null;
    var held = node;

    for (0..tree.count()) |_| {
        operator = logical_operator_of(context, tree, held) orelse return operator;
        held = tree.child_first_of(held) orelse return operator;
    }

    return operator;
}

fn logical_operator_of(context: *const Context, tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (tree.kind_at(node) != .binary_expression) return null;

    const position = nodes.binary_operator_token(context, tree, node) orelse return null;

    return switch (context.raw[position]) {
        .ampersand_ampersand, .bar_bar, .question_question => position,
        else => null,
    };
}

pub fn check_throw_statement(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .throw_statement);

    const throw_position = nodes.node_first_significant_token(context, tree, node) orelse return;
    const operand = tree.child_first_of(node) orelse {
        if (context.interrupted(tree, node)) return;

        nodes.record_early(context, tree, outcome, .invalid_statement, throw_position);

        return;
    };

    const operand_position = nodes.node_first_significant_token(context, tree, operand) orelse {
        nodes.record_early(context, tree, outcome, .invalid_statement, throw_position);

        return;
    };

    const throw_end = context.tokens[throw_position].end();
    const operand_offset = context.tokens[operand_position].offset;

    if (operand_offset >= throw_end) {
        if (tokens.has_line_terminator(context.source[throw_end..operand_offset])) {
            nodes.record_early(
                context,
                tree,
                outcome,
                .illegal_newline_after_throw,
                throw_position,
            );
        }
    }
}

pub fn check_decorator(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .decorator);

    const raw_expression = tree.child_first_of(node) orelse {
        if (context.interrupted(tree, node)) return;

        const start = nodes.position_after(context, tree.at(node).token_start);

        nodes.record_early(context, tree, outcome, .invalid_decorator, start);

        return;
    };

    if (tree.kind_at(raw_expression) == .parenthesized_expression) return;

    const expression = unwrap_decorator_typed(context, tree, raw_expression);
    const kind = tree.kind_at(expression);

    if (kind == .call_expression) {
        const callee = tree.child_first_of(expression) orelse {
            const start = tree.at(raw_expression).token_start;

            nodes.record_early(context, tree, outcome, .invalid_decorator, start);

            return;
        };

        const tail = nodes.child_last_of(tree, expression) orelse return;
        const valid = tree.kind_at(tail) == .arguments and
            !nodes.is_optional_chain(context, tree, expression) and
            is_decorator_member_chain(context, tree, callee);

        if (!valid) record_decorator_fault(context, tree, outcome, .{
            .expression = expression,
            .raw_expression = raw_expression,
        });

        return;
    }

    if (!is_decorator_member_chain(context, tree, expression)) {
        record_decorator_fault(context, tree, outcome, .{
            .expression = expression,
            .raw_expression = raw_expression,
        });
    }
}

fn record_decorator_fault(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    options: struct { expression: u32, raw_expression: u32 },
) void {
    assert(options.raw_expression < tree.count());
    assert(options.raw_expression <= options.expression);

    const start = tree.at(options.raw_expression).token_start;

    const is_semantic = context.dialect.typed() and
        is_decorator_call_chain(tree, options.expression);

    if (is_semantic) {
        nodes.record_semantic(context, tree, outcome, .invalid_decorator, start);
    } else {
        nodes.record_early(context, tree, outcome, .invalid_decorator, start);
    }
}

fn is_decorator_call_chain(tree: *const Tree, start: u32) bool {
    assert(start < tree.count());
    assert(tree.kind_at(start).is_node());

    var held = start;

    for (0..tree.count()) |_| {
        switch (tree.kind_at(held)) {
            .identifier_node, .undefined => return true,
            .this => return held != start,
            .call_expression => {
                const tail = nodes.child_last_of(tree, held) orelse return false;
                if (tree.kind_at(tail) != .arguments) return false;
            },
            .instantiation_expression, .member_expression, .non_null_expression => {},
            else => return false,
        }

        held = tree.child_first_of(held) orelse return false;
    }

    return false;
}

fn unwrap_decorator_typed(context: *const Context, tree: *const Tree, start: u32) u32 {
    assert(start < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (!context.dialect.typed()) return start;

    var held = start;

    for (0..tree.count()) |_| {
        switch (tree.kind_at(held)) {
            .instantiation_expression, .non_null_expression => {},
            else => return held,
        }

        held = tree.child_first_of(held) orelse return held;
    }

    return held;
}

fn is_decorator_member_chain(context: *const Context, tree: *const Tree, start: u32) bool {
    assert(start < tree.count());
    assert(context.tokens.len == context.raw.len);

    var held = start;

    for (0..tree.count()) |_| {
        switch (tree.kind_at(held)) {
            .identifier_node, .undefined => return true,
            .instantiation_expression, .non_null_expression => {
                if (!context.dialect.typed()) return false;

                held = tree.child_first_of(held) orelse return false;
            },
            .member_expression => {
                if (nodes.child_first_of_kind(tree, held, .optional_chain) != null) return false;
                if (nodes.node_has_direct_token(context, tree, held, .question_dot)) return false;

                held = tree.child_first_of(held) orelse return false;
            },
            else => return false,
        }
    }

    return false;
}

pub fn check_delete(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    strict: bool,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .unary_expression);

    const op_position = nodes.node_first_significant_token(context, tree, node) orelse return;
    if (context.raw[op_position] != .delete_keyword) return;

    const raw_operand = tree.child_first_of(node) orelse return;
    const operand = nodes.unwrap_parens(tree, raw_operand);
    const kind = tree.kind_at(operand);
    const strict_ident = strict and (kind == .identifier_node or kind == .undefined);

    if (strict_ident) {
        const start = tree.at(operand).token_start;

        nodes.record_early(context, tree, outcome, .invalid_strict_syntax, start);

        return;
    }

    if (kind == .member_expression) {
        const property = nodes.child_last_of(tree, operand) orelse return;

        if (tree.kind_at(property) == .private_property_identifier) {
            const start = tree.at(property).token_start;

            nodes.record_early(context, tree, outcome, .invalid_delete, start);
        }
    }
}

pub fn check_super(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    options: struct { allows_super_call: bool, allows_super_property: bool },
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .super);

    const parent = tree.parent_of(node) orelse {
        nodes.record_early(context, tree, outcome, .invalid_super, tree.at(node).token_start);

        return;
    };

    const is_first = tree.child_first_of(parent) == node;

    switch (tree.kind_at(parent)) {
        .call_expression => {
            const tail = nodes.child_last_of(tree, parent);
            const has_arguments = tail != null and tree.kind_at(tail.?) == .arguments;
            const optional = nodes.is_optional_chain(context, tree, parent);
            const invalid_call = !is_first or !has_arguments or !options.allows_super_call;

            if (optional) {
                record_optional_chain_error(context, tree, outcome, .invalid_super, .{
                    .fallback_position = tree.at(node).token_start,
                    .node = parent,
                });
            } else if (invalid_call) {
                const is_misplaced = is_first and has_arguments;

                record_super_fault(context, tree, outcome, node, is_misplaced, .super_call);
            } else {}
        },
        .member_expression, .subscript_expression => {
            const optional = nodes.is_optional_chain(context, tree, parent);
            const invalid_property = !is_first or !options.allows_super_property;

            if (optional) {
                record_optional_chain_error(context, tree, outcome, .invalid_super, .{
                    .fallback_position = tree.at(node).token_start,
                    .node = parent,
                });
            } else if (invalid_property) {
                record_super_fault(context, tree, outcome, node, is_first, .super_property);
            } else {}
        },
        else => {
            nodes.record_early(context, tree, outcome, .invalid_super, tree.at(node).token_start);
        },
    }
}

fn record_super_fault(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    is_misplaced: bool,
    use: ScriptUse,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .super);

    const start = tree.at(node).token_start;

    const is_semantic = context.dialect.typed() and
        is_misplaced and
        script_allows(context, tree, node, use);

    if (is_semantic) {
        nodes.record_semantic(context, tree, outcome, .invalid_super, start);
    } else {
        nodes.record_early(context, tree, outcome, .invalid_super, start);
    }
}

fn script_allows(
    context: *const Context,
    tree: *const Tree,
    node: u32,
    use: ScriptUse,
) bool {
    assert(node < tree.count());
    assert(context.dialect.typed());

    var held = node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(held) orelse return false;

        switch (tree.kind_at(parent)) {
            .class_static_block => return use != .super_call,
            .enum_declaration, .internal_module, .module => return use == .meta_property,
            .field_definition, .public_field_definition => {
                const equal = nodes.node_first_direct_token(context, tree, parent, .equal);

                if (equal) |position| {
                    if (tree.at(held).token_start > position) return use != .super_call;
                }
            },
            .function_declaration,
            .function_expression,
            .generator_function,
            .generator_function_declaration,
            => return use == .meta_property,
            .method_definition => {
                const kind = tree.kind_at(held);
                const is_inner = kind == .formal_parameters or kind == .statement_block;

                if (is_inner) {
                    if (use != .super_call) return true;

                    const information = nodes.class_member_information(context, tree, parent);

                    return nodes.method_is_derived_constructor(context, tree, parent, information);
                }
            },
            else => {},
        }

        held = parent;
    }

    return false;
}

pub fn check_import_node(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .import_node);

    const parent = tree.parent_of(node) orelse {
        nodes.record_early(context, tree, outcome, .invalid_import, tree.at(node).token_start);

        return;
    };

    switch (tree.kind_at(parent)) {
        .call_expression => {
            const tail = nodes.child_last_of(tree, parent);
            const ok = tree.child_first_of(parent) == node and
                tail != null and tree.kind_at(tail.?) == .arguments and
                !nodes.is_optional_chain(context, tree, parent);

            if (!ok) {
                const start = tree.at(node).token_start;

                nodes.record_early(context, tree, outcome, .invalid_import, start);
            }
        },
        .member_expression => {
            const property = nodes.child_second_of(tree, parent);
            const is_meta = property != null and
                tree.kind_at(property.?) == .property_identifier and
                std.mem.eql(u8, context.node_text(tree, property.?), "meta");
            const grand = tree.parent_of(parent);
            const in_heritage = grand != null and
                (tree.kind_at(grand.?) == .extends_clause or
                    tree.kind_at(grand.?) == .generic_type);
            const ok = is_meta and in_heritage and context.goal == .module;

            if (!ok) {
                const start = tree.at(node).token_start;

                nodes.record_early(context, tree, outcome, .invalid_import, start);
            }
        },
        .nested_identifier, .type_query => {},
        else => {
            nodes.record_early(context, tree, outcome, .invalid_import, tree.at(node).token_start);
        },
    }
}

pub fn check_meta_property(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    allows_meta_property: bool,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .meta_property);

    const first = nodes.node_first_significant_token(context, tree, node) orelse return;

    if (context.raw[first] == .new_keyword) {
        if (!allows_meta_property) {
            const start = tree.at(node).token_start;

            const is_semantic = context.dialect.typed() and
                script_allows(context, tree, node, .meta_property);

            if (is_semantic) {
                nodes.record_semantic(context, tree, outcome, .invalid_expression, start);
            } else {
                nodes.record_early(context, tree, outcome, .invalid_expression, start);
            }
        }

        return;
    }

    if (context.raw[first] != .import_keyword) return;

    if (is_import_defer(context, tree, node)) {
        const parent = tree.parent_of(node);

        const valid = if (parent) |outer| blk: {
            if (tree.kind_at(outer) != .call_expression) break :blk false;
            if (tree.child_first_of(outer) != node) break :blk false;

            const tail = nodes.child_last_of(tree, outer) orelse break :blk false;

            break :blk tree.kind_at(tail) == .arguments and
                !nodes.is_optional_chain(context, tree, outer);
        } else false;

        if (!valid) {
            nodes.record_early(context, tree, outcome, .invalid_import, tree.at(node).token_start);
        }

        return;
    }

    const allowed = context.goal == .module or
        (context.goal == .commonjs and context.dialect.typed());

    if (!allowed) {
        nodes.record_early(context, tree, outcome, .invalid_import, tree.at(node).token_start);
    }
}

fn check_simple_target(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    target: u32,
    options: struct { allow_call: bool, strict: bool },
) void {
    assert(target < tree.count());
    assert(context.tokens.len == context.raw.len);

    const held = unwrap_target(context, tree, target);

    switch (tree.kind_at(held)) {
        .identifier_node, .undefined => {
            if (options.strict) {
                if (tokens.is_eval_or_arguments(context.node_text(tree, held))) {
                    const start = tree.at(held).token_start;

                    nodes.record_early(context, tree, outcome, .invalid_strict_syntax, start);
                }
            }
        },
        .member_expression, .subscript_expression => {
            if (nodes.is_optional_chain(context, tree, held)) {
                const start = tree.at(held).token_start;

                nodes.record_early(context, tree, outcome, .invalid_assignment_target, start);
            }
        },
        .call_expression => {
            const reject = options.strict or
                context.dialect.typed() or
                !options.allow_call or
                !call_assignable(context, tree, held);

            if (reject) {
                const start = tree.at(held).token_start;

                nodes.record_early(context, tree, outcome, .invalid_assignment_target, start);
            }
        },
        else => {
            const start = tree.at(target).token_start;

            nodes.record_early(context, tree, outcome, .invalid_assignment_target, start);
        },
    }
}

fn unwrap_target(context: *const Context, tree: *const Tree, start: u32) u32 {
    assert(start < tree.count());
    assert(context.tokens.len == context.raw.len);

    var held = start;

    for (0..tree.count()) |_| {
        switch (tree.kind_at(held)) {
            .parenthesized_expression => {
                held = tree.child_first_of(held) orelse return held;
            },
            .as_expression,
            .non_null_expression,
            .satisfies_expression,
            => {
                if (!context.dialect.typed()) return held;

                held = tree.child_first_of(held) orelse return held;
            },
            .type_assertion => {
                if (!context.dialect.typed()) return held;

                held = nodes.child_last_of(tree, held) orelse return held;
            },
            else => return held,
        }
    }

    return held;
}

fn call_assignable(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .call_expression);

    const callee = tree.child_first_of(node) orelse return false;
    const tail = nodes.child_last_of(tree, node) orelse return false;

    if (tree.kind_at(tail) != .arguments) return false;
    if (nodes.is_optional_chain(context, tree, node)) return false;

    return switch (tree.kind_at(callee)) {
        .import_node => false,
        .meta_property => !is_import_defer(context, tree, callee),
        else => true,
    };
}

fn check_assignment_pattern(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    root: u32,
    strict: bool,
) void {
    assert(root < tree.count());
    assert(context.tokens.len == context.raw.len);

    var stack: PatternStack = .{};

    stack.push(context, outcome, root);

    for (0..tree.count() + 1) |_| {
        const current = stack.pop(context) orelse break;

        switch (tree.kind_at(current)) {
            .array, .array_pattern => {
                step_array_assignment(context, tree, outcome, current, &stack);
            },
            .object, .object_pattern => {
                step_object_assignment(context, tree, outcome, current, strict, &stack);
            },
            else => check_simple_target(context, tree, outcome, current, .{
                .allow_call = false,
                .strict = strict,
            }),
        }
    }
}

fn step_array_assignment(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    container: u32,
    stack: *PatternStack,
) void {
    assert(container < tree.count());
    assert(stack.depth <= context.scratch.used);

    var child = tree.child_first_of(container);

    for (0..tree.count()) |_| {
        const item = child orelse break;
        const next = tree.sibling_next_of(item);

        switch (tree.kind_at(item)) {
            .rest_pattern, .spread_element => {
                step_array_rest(
                    context,
                    tree,
                    outcome,
                    .{ .container = container, .has_next = next != null, .item = item },
                    stack,
                );
            },
            .assignment_expression, .assignment_pattern => {
                const target = tree.child_first_of(item) orelse {
                    child = next;

                    continue;
                };

                const target_kind = tree.kind_at(target);

                const invalid_target = target_kind == .rest_pattern or
                    target_kind == .spread_element;

                if (invalid_target) {
                    const target_start = tree.at(target).token_start;

                    nodes.record_early(
                        context,
                        tree,
                        outcome,
                        .invalid_assignment_target,
                        target_start,
                    );
                } else {
                    stack.push(context, outcome, target);
                }
            },
            else => stack.push(context, outcome, item),
        }

        child = next;
    }
}

fn step_array_rest(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    entry: PatternItem,
    stack: *PatternStack,
) void {
    assert(entry.container < tree.count());
    assert(entry.item < tree.count());
    assert(stack.depth <= context.scratch.used);

    const start = tree.at(entry.item).token_start;
    const listed: nodes.ListItem = .{ .child = entry.item, .container = entry.container };

    if (nodes.rest_error_position(context, tree, listed, entry.has_next)) |position| {
        nodes.record_early(context, tree, outcome, .rest_must_be_last, position);
    }

    const inner = tree.child_first_of(entry.item) orelse {
        nodes.record_early(context, tree, outcome, .invalid_assignment_target, start);

        return;
    };

    const invalid_inner = switch (tree.kind_at(inner)) {
        .rest_pattern, .spread_element, .assignment_pattern, .assignment_expression => true,
        else => false,
    };

    if (invalid_inner) {
        const inner_start = tree.at(inner).token_start;

        nodes.record_early(context, tree, outcome, .invalid_assignment_target, inner_start);
    } else {
        stack.push(context, outcome, inner);
    }
}

fn step_object_assignment(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    container: u32,
    strict: bool,
    stack: *PatternStack,
) void {
    assert(container < tree.count());
    assert(stack.depth <= context.scratch.used);

    var child = tree.child_first_of(container);

    for (0..tree.count()) |_| {
        const item = child orelse break;
        const next = tree.sibling_next_of(item);

        step_object_assignment_item(
            context,
            tree,
            outcome,
            .{ .container = container, .has_next = next != null, .item = item },
            strict,
            stack,
        );

        child = next;
    }
}

fn step_object_assignment_item(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    entry: PatternItem,
    strict: bool,
    stack: *PatternStack,
) void {
    assert(entry.container < tree.count());
    assert(entry.item < tree.count());
    assert(stack.depth <= context.scratch.used);

    const start = tree.at(entry.item).token_start;

    switch (tree.kind_at(entry.item)) {
        .rest_pattern, .spread_element => {
            const listed: nodes.ListItem = .{ .child = entry.item, .container = entry.container };

            if (nodes.rest_error_position(context, tree, listed, entry.has_next)) |position| {
                nodes.record_early(context, tree, outcome, .rest_must_be_last, position);
            }

            const inner = tree.child_first_of(entry.item) orelse {
                nodes.record_early(context, tree, outcome, .invalid_assignment_target, start);

                return;
            };

            check_simple_target(context, tree, outcome, inner, .{
                .allow_call = false,
                .strict = strict,
            });
        },
        .shorthand_property_identifier, .shorthand_property_identifier_pattern => {
            check_strict_name(context, tree, outcome, entry.item, strict);
        },
        .assignment_expression => {
            check_object_shorthand_assign(context, tree, outcome, entry.item, strict);
        },
        .object_assignment_pattern => {
            if (tree.child_first_of(entry.item)) |name| {
                check_strict_name(context, tree, outcome, name, strict);
            }
        },
        .pair, .pair_pattern => {
            if (nodes.child_second_of(tree, entry.item)) |value| {
                const value_kind = tree.kind_at(value);

                const is_assign = value_kind == .assignment_pattern or
                    value_kind == .assignment_expression;

                if (is_assign) {
                    if (tree.child_first_of(value)) |target| stack.push(context, outcome, target);
                } else {
                    stack.push(context, outcome, value);
                }
            }
        },
        else => nodes.record_early(context, tree, outcome, .invalid_assignment_target, start),
    }
}

fn check_strict_name(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    name: u32,
    strict: bool,
) void {
    assert(name < tree.count());

    const refused = strict and tokens.is_eval_or_arguments(context.node_text(tree, name));
    if (!refused) return;

    nodes.record_early(context, tree, outcome, .invalid_strict_syntax, tree.at(name).token_start);
}

fn check_object_shorthand_assign(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    item: u32,
    strict: bool,
) void {
    assert(item < tree.count());
    assert(tree.kind_at(item) == .assignment_expression);

    const name = tree.child_first_of(item) orelse {
        const start = tree.at(item).token_start;

        nodes.record_early(context, tree, outcome, .invalid_assignment_target, start);

        return;
    };

    if (tree.kind_at(name) != .shorthand_property_identifier) {
        const start = tree.at(item).token_start;

        nodes.record_early(context, tree, outcome, .invalid_assignment_target, start);

        return;
    }

    if (strict) {
        if (tokens.is_eval_or_arguments(context.node_text(tree, name))) {
            const start = tree.at(name).token_start;

            nodes.record_early(context, tree, outcome, .invalid_strict_syntax, start);
        }
    }
}

fn record_optional_chain_error(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    kind: Diagnostic.Kind,
    options: struct { fallback_position: u32, node: u32 },
) void {
    assert(options.node < tree.count());
    assert(options.fallback_position <= context.tokens.len);
    assert(!kind.includes_found());

    if (optional_chain_is_recorded(context, tree, options.node, kind)) return;

    nodes.record_early(context, tree, outcome, kind, options.fallback_position);
}

fn optional_chain_is_recorded(
    context: *const Context,
    tree: *Tree,
    node: u32,
    kind: Diagnostic.Kind,
) bool {
    assert(node < tree.count());
    assert(!kind.includes_found());

    const held = tree.at(node);
    if (held.token_end > context.tokens.len) return false;
    if (tree.diagnostics.count() == 0) return false;

    const range = context.tokens[held.token_start..held.token_end];
    const question = Kind.question_dot.to_u16();
    var known: ?*Diagnostic = null;
    var upgraded = false;

    for (range) |*token| {
        const existing = context.recorded_at(tree, token.offset) orelse continue;
        if (existing.kind != kind) continue;

        const is_first = if (known) |other| @intFromPtr(existing) < @intFromPtr(other) else true;
        if (is_first) known = existing;
    }

    for (range) |*token| {
        const existing = context.recorded_at(tree, token.offset) orelse continue;
        if (existing.kind != .unexpected_token) continue;
        if (existing.detail != 0) continue;
        if (existing.expected != null) continue;
        if (existing.found != question) continue;

        if (known) |other| {
            if (@intFromPtr(existing) > @intFromPtr(other)) continue;
        }

        existing.kind = kind;
        upgraded = true;
    }

    return upgraded or known != null;
}

fn assignment_step(context: *const Context, tree: *const Tree, child: u32) AssignmentStep {
    assert(child < tree.count());
    assert(context.tokens.len == context.raw.len);

    const parent = tree.parent_of(child) orelse return .{ .assigned = false };
    const first = tree.child_first_of(parent) == child;

    return switch (tree.kind_at(parent)) {
        .array_pattern, .object_pattern, .rest_pattern => .{ .ascend = parent },
        .assignment_expression => .{ .assigned = first },
        .assignment_pattern, .object_assignment_pattern => if (first)
            .{ .ascend = parent }
        else
            .{ .assigned = false },
        .for_in_statement => .{
            .assigned = first and nodes.for_in_declaration_kind(context, tree, parent) == null,
        },
        .pair_pattern => if (nodes.child_second_of(tree, parent) == child)
            .{ .ascend = parent }
        else
            .{ .assigned = false },
        else => .{ .assigned = false },
    };
}

fn is_dynamic_import_callee(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    return switch (tree.kind_at(node)) {
        .import_node => true,
        .meta_property => is_import_defer(context, tree, node),
        else => false,
    };
}

pub fn is_import_defer(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (tree.kind_at(node) != .meta_property) return false;

    const first = nodes.node_first_significant_token(context, tree, node) orelse return false;
    if (context.raw[first] != .import_keyword) return false;

    const end = @min(tree.at(node).token_end, @as(u32, @intCast(context.raw.len)));
    var position = end;

    while (position > first) {
        position -= 1;

        if (context.raw[position] == .comment) continue;

        const word = context.token_text(position);
        return std.mem.eql(u8, word, "defer") or std.mem.eql(u8, word, "source");
    }

    return false;
}

fn is_logical_assign_op(kind: Kind) bool {
    assert(kind.is_token());

    const result = kind == .ampersand_ampersand_equal or
        kind == .bar_bar_equal or
        kind == .question_question_equal;

    if (result) assert(kind != .equal);

    return result;
}

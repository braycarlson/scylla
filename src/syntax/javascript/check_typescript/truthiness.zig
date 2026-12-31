const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const names = @import("names.zig");
const resolve = @import("resolve.zig");
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const Table = symbols.Table;
const Tree = TreeType(Kind);
const flag = symbols.flag;

const NullishStep = union(enum) {
    operand: u32,
    value: u8,

    const sometimes: NullishStep = .{ .value = nullish_sometimes };
};

const truthy_always: u8 = 1;
const truthy_never: u8 = 2;
const truthy_sometimes: u8 = 3;
const nullish_always: u8 = 1;
const nullish_never: u8 = 2;
const nullish_sometimes: u8 = 3;

pub fn check_node(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(table.context.dialect.typed());

    switch (tree.kind_at(node)) {
        .if_statement, .while_statement => {
            if (tree.child_first_of(node)) |cond| {
                check_wrapped(table, tree, outcome, cond);
            }
        },
        .do_statement => {
            const body = tree.child_first_of(node) orelse return;
            const cond = tree.sibling_next_of(body) orelse return;

            check_wrapped(table, tree, outcome, cond);
        },
        .for_statement => {
            if (for_condition(table, tree, node)) |cond| {
                check_truthiness(table, tree, outcome, cond);
            }
        },
        .ternary_expression => {
            if (tree.child_first_of(node)) |cond| {
                check_truthiness(table, tree, outcome, cond);
            }
        },
        .unary_expression => {
            const span = tree.at(node);
            if (span.token_start >= table.context.raw.len) return;
            if (table.context.raw[span.token_start] != .bang) return;

            if (tree.child_first_of(node)) |operand| {
                check_truthiness(table, tree, outcome, operand);
            }
        },
        .binary_expression => check_binary_expression(table, tree, outcome, node),
        .sequence_expression => check_sequence_expression(table, tree, outcome, node),
        else => {},
    }
}

fn check_binary_expression(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .binary_expression);

    const left = tree.child_first_of(node) orelse return;
    const right = tree.sibling_next_of(left) orelse return;
    const operator = binary_operator(table, tree, .{ .left = left, .right = right }) orelse return;

    switch (operator) {
        .ampersand_ampersand, .bar_bar => check_truthiness(table, tree, outcome, left),
        .question_question => check_nullish_left(table, tree, outcome, left),
        .equal_equal, .bang_equal, .equal_equal_equal, .bang_equal_equal => {
            check_object_comparison(table, tree, outcome, .{
                .left = left,
                .node = node,
                .right = right,
            });

            check_nan_comparison(table, tree, outcome, node);
        },
        else => {},
    }
}

fn check_wrapped(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(table.context.dialect.typed());

    const wrapped = tree.kind_at(node) == .parenthesized_expression;
    const inner = if (wrapped) tree.child_first_of(node) orelse return else node;

    check_truthiness(table, tree, outcome, inner);
}

fn check_truthiness(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(table.context.dialect.typed());

    const semantics = syntactic_truthiness(table, tree, node);

    if (semantics != truthy_sometimes) {
        const start = tree.at(node).token_start;

        scan.record_semantic(table.context, tree, outcome, .invalid_expression, start);
    }
}

fn syntactic_truthiness(table: *const Table, tree: *const Tree, root: u32) u8 {
    assert(root < tree.count());
    assert(table.context.dialect.typed());

    var operand: ?u32 = root;
    var result: u8 = 0;

    for (0..tree.count()) |_| {
        const current = skip_outer_expressions(tree, operand orelse break);

        if (tree.kind_at(current) == .ternary_expression) {
            operand = child_after_first(tree, current) orelse return truthy_sometimes;
        } else {
            result |= truthy_leaf(table, tree, current);
            if (result == truthy_sometimes) return truthy_sometimes;

            operand = operand_after(tree, .{ .node = current, .root = root });
        }
    }

    if (result == 0) return truthy_sometimes;

    assert(result <= truthy_sometimes);

    return result;
}

fn operand_after(tree: *const Tree, options: struct { node: u32, root: u32 }) ?u32 {
    assert(options.node < tree.count());
    assert(options.node >= options.root);

    var held = options.node;

    for (0..tree.count()) |_| {
        if (held == options.root) return null;

        const parent = tree.parent_of(held).?;

        if (tree.kind_at(parent) == .ternary_expression) {
            if (tree.sibling_next_of(held)) |arm| return arm;
        }

        held = parent;
    }

    unreachable;
}

fn child_after_first(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(tree.kind_at(node).is_node());

    const first = tree.child_first_of(node) orelse return null;

    return tree.sibling_next_of(first);
}

fn truthy_leaf(table: *const Table, tree: *const Tree, node: u32) u8 {
    assert(node < tree.count());
    assert(table.context.dialect.typed());

    const result: u8 = switch (tree.kind_at(node)) {
        .number_node => blk: {
            const text = table.context.node_text(tree, node);
            if (scan.is_bigint_literal(text)) break :blk truthy_always;

            const name = names.literal_name(table.context, tree, node) orelse
                break :blk truthy_sometimes;

            const value = name.number orelse break :blk truthy_sometimes;

            if (value == 0) break :blk truthy_sometimes;

            break :blk if (value == 1) truthy_sometimes else truthy_always;
        },
        .array,
        .arrow_function,
        .class,
        .function_expression,
        .generator_function,
        .jsx_element,
        .jsx_self_closing_element,
        .object,
        .regex_node,
        => truthy_always,
        .null => truthy_never,
        .undefined => if (is_global(table, tree, node)) truthy_never else truthy_sometimes,
        .unary_expression => blk: {
            const start = tree.at(node).token_start;
            if (start < table.context.raw.len) {
                if (table.context.raw[start] == .void_keyword) break :blk truthy_never;
            }

            break :blk truthy_sometimes;
        },
        .string_node => blk: {
            const unquoted = scan.unquote_string(table.context.node_text(tree, node));
            break :blk if (unquoted.len == 0) truthy_never else truthy_always;
        },
        .template_string => blk: {
            if (scan.has_child_kind(tree, node, .template_substitution)) {
                break :blk truthy_sometimes;
            }

            const unquoted = scan.unquote_string(table.context.node_text(tree, node));
            break :blk if (unquoted.len == 0) truthy_never else truthy_always;
        },
        else => truthy_sometimes,
    };

    assert(result >= truthy_always);
    assert(result <= truthy_sometimes);

    return result;
}

fn check_nullish_left(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    left: u32,
) void {
    assert(left < tree.count());
    assert(table.context.dialect.typed());

    const target = skip_outer_expressions(tree, left);
    const semantics = syntactic_nullishness(table, tree, target);

    if (semantics != nullish_sometimes) {
        scan.record_semantic(
            table.context,
            tree,
            outcome,
            .invalid_expression,
            tree.at(target).token_start,
        );
    }
}

fn syntactic_nullishness(table: *const Table, tree: *const Tree, root: u32) u8 {
    assert(root < tree.count());
    assert(table.context.dialect.typed());

    var operand: ?u32 = root;
    var result: u8 = 0;

    for (0..tree.count()) |_| {
        const current = skip_outer_expressions(tree, operand orelse break);

        switch (nullish_step(table, tree, current)) {
            .operand => |held| operand = held,
            .value => |value| {
                result |= value;
                if (result == nullish_sometimes) return nullish_sometimes;

                operand = operand_after(tree, .{ .node = current, .root = root });
            },
        }
    }

    if (result == 0) return nullish_sometimes;

    assert(result <= nullish_sometimes);

    return result;
}

fn nullish_step(table: *const Table, tree: *const Tree, current: u32) NullishStep {
    assert(current < tree.count());
    assert(table.context.dialect.typed());

    const operand = switch (tree.kind_at(current)) {
        .await_expression,
        .call_expression,
        .subscript_expression,
        .meta_property,
        .new_expression,
        .member_expression,
        .optional_chain,
        .yield_expression,
        .this,
        .super,
        .identifier_node,
        => return .sometimes,
        .null => return .{ .value = nullish_always },
        .undefined => {
            if (is_global(table, tree, current)) return .{ .value = nullish_always };

            return .sometimes;
        },
        .augmented_assignment_expression,
        .binary_expression,
        => return nullish_operator(table, tree, current),
        .assignment_expression, .ternary_expression => child_after_first(tree, current),
        .sequence_expression => scan.child_last(tree, current),
        else => return .{ .value = nullish_never },
    };

    return .{ .operand = operand orelse return .sometimes };
}

fn nullish_operator(table: *const Table, tree: *const Tree, node: u32) NullishStep {
    assert(node < tree.count());
    assert(table.context.dialect.typed());

    const left = tree.child_first_of(node) orelse return .sometimes;
    const right = tree.sibling_next_of(left) orelse return .sometimes;

    const operator = binary_operator(table, tree, .{
        .left = left,
        .right = right,
    }) orelse return .sometimes;

    return switch (operator) {
        .ampersand_ampersand,
        .ampersand_ampersand_equal,
        .bar_bar,
        .bar_bar_equal,
        => .sometimes,
        .question_question, .question_question_equal => .{ .operand = right },
        else => .{ .value = nullish_never },
    };
}

fn check_object_comparison(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    options: struct { left: u32, node: u32, right: u32 },
) void {
    assert(options.node < tree.count());
    assert(options.left < tree.count());
    assert(options.right < tree.count());

    if (is_literal_object(tree, options.left)) {
        const start = tree.at(options.node).token_start;

        scan.record_semantic(table.context, tree, outcome, .invalid_expression, start);

        return;
    }

    if (is_literal_object(tree, options.right)) {
        const start = tree.at(options.node).token_start;

        scan.record_semantic(table.context, tree, outcome, .invalid_expression, start);
    }
}

fn check_nan_comparison(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .binary_expression);

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const operand = child orelse return;

        child = tree.sibling_next_of(operand);

        const held = scan.unwrap_parens(tree, operand);
        if (tree.kind_at(held) != .identifier_node) continue;
        if (!std.mem.eql(u8, table.context.node_text(tree, held), "NaN")) continue;
        if (!is_global(table, tree, held)) continue;

        const start = tree.at(node).token_start;

        return scan.record_semantic(table.context, tree, outcome, .invalid_expression, start);
    }
}

fn is_global(table: *const Table, tree: *const Tree, name: u32) bool {
    assert(name < tree.count());
    assert(table.context.dialect.typed());

    return switch (resolve.resolve(table, .{ .meaning = flag.value, .node = name })) {
        .none => true,
        .found, .refused, .reserved => false,
    };
}

fn is_literal_object(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());

    return switch (tree.kind_at(node)) {
        .object,
        .array,
        .regex_node,
        .function_expression,
        .generator_function,
        .class,
        => true,
        else => false,
    };
}

fn check_sequence_expression(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .sequence_expression);

    if (is_indirect_call(table, tree, node)) return;

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse break;
        const next = tree.sibling_next_of(held) orelse break;

        if (!is_side_effect_free(table, tree, held)) break;

        scan.record_semantic(
            table.context,
            tree,
            outcome,
            .invalid_expression,
            tree.at(held).token_start,
        );

        child = next;
    }
}

fn is_indirect_call(table: *const Table, tree: *const Tree, sequence: u32) bool {
    assert(sequence < tree.count());
    assert(tree.kind_at(sequence) == .sequence_expression);

    const left = tree.child_first_of(sequence) orelse return false;
    const right = tree.sibling_next_of(left) orelse return false;
    if (tree.sibling_next_of(right) != null) return false;

    if (tree.kind_at(left) != .number_node) return false;
    if (!std.mem.eql(u8, table.context.node_text(tree, left), "0")) return false;

    const parens = tree.parent_of(sequence) orelse return false;
    if (tree.kind_at(parens) != .parenthesized_expression) return false;

    const call = tree.parent_of(parens) orelse return false;
    if (tree.kind_at(call) != .call_expression) return false;
    if (tree.child_first_of(call) != parens) return false;

    const target = if (tree.kind_at(right) == .optional_chain)
        tree.child_first_of(right) orelse right
    else
        right;

    return switch (tree.kind_at(target)) {
        .member_expression, .subscript_expression => true,
        .identifier_node => std.mem.eql(u8, table.context.node_text(tree, target), "eval"),
        else => false,
    };
}

fn is_side_effect_free(table: *const Table, tree: *const Tree, root: u32) bool {
    assert(root < tree.count());
    assert(table.context.dialect.typed());

    var descent: scan.Descent = .init(tree, root);

    for (0..tree.count()) |_| {
        const current = descent.next() orelse return true;

        switch (tree.kind_at(current)) {
            .binary_expression, .parenthesized_expression => {},
            .ternary_expression => {
                const condition = tree.child_first_of(current) orelse return false;

                descent.skip(tree, condition);
            },
            else => {
                if (!leaf_is_side_effect_free(table, tree, current)) return false;

                descent.skip(tree, current);
            },
        }
    }

    return false;
}

fn leaf_is_side_effect_free(table: *const Table, tree: *const Tree, current: u32) bool {
    assert(current < tree.count());
    assert(table.context.dialect.typed());

    return switch (tree.kind_at(current)) {
        .identifier_node,
        .string_node,
        .regex_node,
        .template_string,
        .number_node,
        .true,
        .false,
        .null,
        .undefined,
        .function_expression,
        .generator_function,
        .class,
        .arrow_function,
        .array,
        .object,
        .non_null_expression,
        .jsx_self_closing_element,
        .jsx_element,
        => true,
        .call_expression => is_tagged_template_call(tree, current),
        .unary_expression => unary_is_side_effect_free(table, tree, current),
        else => false,
    };
}

fn is_tagged_template_call(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .call_expression);

    const callee = tree.child_first_of(node) orelse return false;
    const second = tree.sibling_next_of(callee) orelse return false;
    if (tree.kind_at(second) == .template_string) return true;

    const third = tree.sibling_next_of(second) orelse return false;

    return tree.kind_at(third) == .template_string;
}

fn unary_is_side_effect_free(table: *const Table, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .unary_expression);

    const start = tree.at(node).token_start;
    if (start >= table.context.raw.len) return false;

    return switch (table.context.raw[start]) {
        .typeof_keyword, .bang, .plus, .minus, .tilde => true,
        else => false,
    };
}

fn skip_outer_expressions(tree: *const Tree, node: u32) u32 {
    assert(node < tree.count());

    var current = node;

    for (0..tree.count()) |_| {
        switch (tree.kind_at(current)) {
            .parenthesized_expression,
            .as_expression,
            .satisfies_expression,
            .instantiation_expression,
            .non_null_expression,
            => {
                current = tree.child_first_of(current) orelse break;
            },
            .type_assertion => {
                const type_node = tree.child_first_of(current) orelse break;
                current = tree.sibling_next_of(type_node) orelse break;
            },
            else => break,
        }
    }

    assert(current < tree.count());

    return current;
}

fn binary_operator(
    table: *const Table,
    tree: *const Tree,
    pair: struct { left: u32, right: u32 },
) ?Kind {
    assert(pair.left < tree.count());
    assert(pair.right < tree.count());

    const position = scan.significant_next(table.context, .{
        .from = tree.at(pair.left).token_end,
        .limit = tree.at(pair.right).token_start,
    }) orelse return null;

    return table.context.raw[position];
}

fn for_condition(table: *const Table, tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .for_statement);

    const span = tree.at(node);

    const semi_one = scan.token_in_range(
        table.context,
        .{ .end = span.token_end, .start = span.token_start },
        .semicolon,
    ) orelse return null;

    const semi_two = scan.token_in_range(
        table.context,
        .{ .end = span.token_end, .start = semi_one + 1 },
        .semicolon,
    ) orelse return null;

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse return null;
        const held_span = tree.at(held);

        if (held_span.token_start > semi_one) {
            if (held_span.token_end <= semi_two) return held;
        }

        child = tree.sibling_next_of(held);
    }

    return null;
}

const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const Progress = @import("answers.zig").Progress;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const TrieType = @import("../trie.zig").TrieType;
const member_index = @import("member_index.zig");
const names = @import("names.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const resolve = @import("resolve.zig");
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const Table = symbols.Table;
const Tree = TreeType(Kind);
const flag = symbols.flag;

const MemberKind = enum {
    property,
    getter,
    setter,
    method,
};

const BindingMatch = union(enum) {
    alias,
    callable,
    const_declaration: u32,
    enum_declaration: u32,
    none,
    shadowed,
};

const PropertyKey = union(enum) {
    name: names.MemberName,
    symbol: u32,

    fn of(name: ?names.MemberName) ?PropertyKey {
        const held = name orelse return null;

        assert(held.atom.text.len <= std.math.maxInt(u32));

        return .{ .name = held };
    }

    fn of_number(value: f64) PropertyKey {
        assert(std.math.isFinite(value));

        return .{ .name = .{ .atom = .{ .is_string = false, .text = "" }, .number = value } };
    }

    fn eql(key: PropertyKey, other: PropertyKey) bool {
        assert(key != .name or !key.name.is_computed);
        assert(other != .name or !other.name.is_computed);

        return switch (key) {
            .name => |name| switch (other) {
                .name => |held| name.eql(&held),
                .symbol => false,
            },
            .symbol => |symbol| switch (other) {
                .name => false,
                .symbol => |held| symbol == held,
            },
        };
    }

    fn hash(key: PropertyKey) u32 {
        assert(key != .name or !key.name.is_computed);

        return switch (key) {
            .name => |name| name.hash(),
            .symbol => |symbol| symbol *% 0x9e3779b1,
        };
    }
};

const ObjectEntry = struct {
    kind: MemberKind align(4),
    member: u32,
};

const ObjectTable = TrieType(ObjectEntry);

const IdentifierStep = union(enum) {
    constant: Constant,
    follow: u32,
    key: PropertyKey,
    none,

    const Constant = struct {
        declarator: u32,
        initializer: u32,
    };
};

pub const EnumAnswer = struct {
    distance: [2]u32,
    kind: Outcome,
    node: u32 = symbols.none,
    previous: u32,

    const Outcome = enum(u32) {
        count,
        initializer,
        missing,
        open,
    };

    const missing: EnumAnswer = .{
        .distance = @splat(0),
        .kind = .missing,
        .previous = symbols.none,
    };
};

const EnumOptions = struct {
    computed: bool,
    enum_declaration: u32,
};

const EnumStep = union(enum) {
    follow: *const member_index.Member,
    settled: EnumAnswer.Outcome,
};

pub const OperandAnswer = struct {
    node: u32 = symbols.none,
    previous: u32,
    progress: Progress = .open,
};

const this_kinds = [_]Kind{
    .class_static_block,
    .computed_property_name,
    .enum_assignment,
    .enum_body,
    .function_declaration,
    .function_expression,
    .generator_function,
    .generator_function_declaration,
    .internal_module,
    .method_definition,
    .module,
    .public_field_definition,
};

comptime {
    for (this_kinds) |kind| assert(kind.is_boundary());
}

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
        .new_expression => check_new_type_assertion(context, tree, outcome, node),
        .non_null_expression => check_non_null_after_as(context, tree, outcome, node),
        .call_expression => check_call_expression(context, tree, outcome, node),
        .instantiation_expression => check_instantiation_super(context, tree, outcome, node),
        .with_statement => {
            scan.record_early(
                context,
                tree,
                outcome,
                .invalid_strict_syntax,
                tree.at(node).token_start,
            );
        },
        .if_statement => check_if_empty_body(context, tree, outcome, node),
        .expression_statement => check_modifier_in_statement(context, tree, outcome, node),
        .unary_expression => check_delete_operand(context, tree, outcome, node),
        .for_in_statement => check_for_in_pattern(context, tree, outcome, node),
        .lexical_declaration => check_case_using(context, tree, outcome, node),
        .this => check_this_expression(context, tree, outcome, node),
        .binary_expression => check_instanceof_instantiation(context, tree, outcome, node),
        .member_expression => check_optional_private_member(context, tree, outcome, node),
        .object => check_object_literal(table, tree, outcome, node),
        .jsx_opening_element, .jsx_self_closing_element => {
            if (context.dialect.is_tsx()) {
                check_jsx_duplicate_attributes(context, tree, outcome, node);
            }
        },
        .as_expression => check_const_assertion(context, tree, outcome, node),
        .type_assertion => {
            if (context.module_extension) {
                const start = tree.at(node).token_start;

                scan.record_semantic(context, tree, outcome, .invalid_type, start);
            }

            check_const_assertion(context, tree, outcome, node);
        },
        .arrow_function => {
            if (context.module_extension) check_mts_generic_arrow(context, tree, outcome, node);
        },
        else => {},
    }
}

fn check_const_assertion(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .as_expression or tree.kind_at(node) == .type_assertion);

    const expression_node = const_assertion_operand(context, tree, node) orelse return;
    const target = scan.unwrap_parens(tree, expression_node);

    if (!const_assertion_expression_allowed(context, tree, target)) {
        scan.record_semantic(
            context,
            tree,
            outcome,
            .invalid_type,
            tree.at(expression_node).token_start,
        );
    }
}

fn const_assertion_operand(context: *const Context, tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(context.dialect.typed());

    const first = tree.child_first_of(node) orelse return null;

    if (tree.kind_at(node) == .as_expression) {
        if (tree.sibling_next_of(first) != null) return null;

        const span = tree.at(node);

        const last = scan.significant_previous(context, .{
            .floor = tree.at(first).token_end,
            .from = span.token_end,
        }) orelse return null;

        if (context.raw[last] != .const_keyword) return null;

        return first;
    }

    if (tree.kind_at(first) != .type_arguments) return null;
    if (tree.child_first_of(first) != null) return null;

    const ta_span = tree.at(first);

    if (scan.token_in_range(
        context,
        .{ .end = ta_span.token_end, .start = ta_span.token_start },
        .const_keyword,
    ) == null) return null;

    return tree.sibling_next_of(first);
}

fn const_assertion_expression_allowed(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.dialect.typed());

    return switch (tree.kind_at(node)) {
        .array,
        .false,
        .member_expression,
        .number_node,
        .object,
        .string_node,
        .subscript_expression,
        .template_string,
        .true,
        => true,
        .unary_expression => blk: {
            const span = tree.at(node);
            if (span.token_start >= span.token_end) break :blk false;

            const operator = context.raw[span.token_start];

            if (operator != .plus) {
                if (operator != .minus) break :blk false;
            }

            const operand = tree.child_first_of(node) orelse break :blk false;

            if (tree.kind_at(operand) != .number_node) break :blk false;

            break :blk operator == .minus or !scan.is_bigint_literal(
                context.node_text(tree, operand),
            );
        },
        else => false,
    };
}

fn check_new_type_assertion(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .new_expression);

    const target = tree.child_first_of(node) orelse return;

    if (tree.kind_at(target) == .type_assertion) {
        scan.record_early(context, tree, outcome, .invalid_type, tree.at(target).token_start);
    }
}

fn check_non_null_after_as(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .non_null_expression);

    const inner = tree.child_first_of(node) orelse return;
    const kind = tree.kind_at(inner);
    const cast_expression = kind == .as_expression or kind == .satisfies_expression;

    if (cast_expression) {
        const span = tree.at(node);

        const bang = scan.significant_previous(context, .{
            .floor = span.token_start,
            .from = span.token_end,
        }) orelse
            span.token_start;

        scan.record_early(context, tree, outcome, .invalid_expression, bang);
    }
}

fn check_call_expression(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .call_expression);

    const callee = tree.child_first_of(node) orelse return;
    const callee_kind = tree.kind_at(callee);

    if (callee_kind == .super) {
        if (scan.child_of_kind(tree, node, .type_arguments)) |type_arguments| {
            scan.record_early(
                context,
                tree,
                outcome,
                .invalid_super,
                tree.at(type_arguments).token_start,
            );
        }

        return;
    }

    if (callee_kind == .import_node) {
        const arguments = scan.child_of_kind(tree, node, .arguments) orelse return;
        var count: u32 = 0;
        var child = tree.child_first_of(arguments);

        for (0..tree.count()) |_| {
            const held = child orelse break;

            count += 1;
            child = tree.sibling_next_of(held);
        }

        const bad_count = count == 0 or count > 2;

        if (bad_count) {
            scan.record_early(
                context,
                tree,
                outcome,
                .invalid_import,
                tree.at(arguments).token_start,
            );
        }
    }
}

fn check_instantiation_super(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .instantiation_expression);

    const target = tree.child_first_of(node) orelse return;

    if (tree.kind_at(target) == .super) {
        scan.record_early(context, tree, outcome, .invalid_super, tree.at(target).token_start);
    }
}

fn check_if_empty_body(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .if_statement);

    const condition = tree.child_first_of(node) orelse return;
    const consequent = tree.sibling_next_of(condition) orelse return;

    if (tree.kind_at(consequent) == .empty_statement) {
        const start = tree.at(consequent).token_start;

        scan.record_semantic(context, tree, outcome, .invalid_statement, start);
    }
}

fn check_delete_operand(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .unary_expression);

    const span = tree.at(node);
    if (span.token_start >= span.token_end) return;
    if (context.raw[span.token_start] != .delete_keyword) return;

    const raw_operand = tree.child_first_of(node) orelse return;
    const operand = scan.unwrap_parens(tree, raw_operand);
    const kind = tree.kind_at(operand);
    const valid_operand = kind == .member_expression or kind == .subscript_expression;

    if (!valid_operand) {
        const start = tree.at(raw_operand).token_start;

        scan.record_semantic(context, tree, outcome, .invalid_delete, start);
    }
}

fn check_for_in_pattern(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .for_in_statement);

    const target = tree.child_first_of(node) orelse return;
    const target_kind = tree.kind_at(target);
    const is_pattern = target_kind == .array_pattern or target_kind == .object_pattern;
    if (!is_pattern) return;

    const sibling_next = tree.sibling_next_of(target) orelse return;
    const search_start = tree.at(target).token_end;
    const search_end = tree.at(sibling_next).token_start;

    if (scan.token_in_range(
        context,
        .{ .end = search_end, .start = search_start },
        .in_keyword,
    ) != null) {
        const start = tree.at(target).token_start;

        scan.record_semantic(context, tree, outcome, .invalid_assignment_target, start);
    }
}

fn check_case_using(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .lexical_declaration);

    const parent = tree.parent_of(node) orelse return;
    const parent_kind = tree.kind_at(parent);
    const in_switch_clause = parent_kind == .switch_case or parent_kind == .switch_default;
    if (!in_switch_clause) return;

    const first = tree.at(node).token_start;
    const is_using = context.raw[first] == .await_keyword or
        std.mem.eql(u8, context.token_text(first), "using");

    if (is_using) scan.record_early(context, tree, outcome, .invalid_declaration, first);
}

fn check_this_expression(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .this);

    const direct = tree.parent_of(node) orelse return;

    switch (tree.kind_at(direct)) {
        .asserts, .type_predicate => return,
        .optional_parameter, .required_parameter => {
            if (nodes.parameter_pattern_node(tree, direct) == node) return;
        },
        else => {},
    }

    var child = tree.rise_of(node).top;
    var parent = tree.parent_of(child);

    for (0..tree.count()) |_| {
        const held = parent orelse return;
        const kind = tree.kind_at(held);

        if (kind == .computed_property_name) {
            if (is_class_computed_key(tree, held)) {
                const position = tree.at(node).token_start;

                scan.record_semantic(context, tree, outcome, .invalid_this, position);

                return;
            }
        }

        switch (kind) {
            .internal_module, .module, .enum_body, .enum_assignment => {
                const start = tree.at(node).token_start;

                scan.record_semantic(context, tree, outcome, .invalid_this, start);

                return;
            },
            else => {},
        }

        if (binds_this_for_child(tree, .{ .child = child, .parent = held })) return;

        child = tree.rise_of(held).top;
        parent = tree.parent_of(child);
    }
}

fn is_class_computed_key(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .computed_property_name);

    const member = tree.parent_of(node) orelse return false;
    const container = tree.parent_of(member) orelse return false;
    return tree.kind_at(container) == .class_body;
}

fn binds_this_for_child(tree: *const Tree, options: struct { child: u32, parent: u32 }) bool {
    assert(options.parent < tree.count());
    assert(options.child < tree.count());

    return switch (tree.kind_at(options.parent)) {
        .class_static_block,
        .function_declaration,
        .function_expression,
        .generator_function,
        .generator_function_declaration,
        => true,
        .method_definition, .public_field_definition => switch (tree.kind_at(options.child)) {
            .decorator, .computed_property_name => false,
            else => true,
        },
        else => false,
    };
}

fn check_instanceof_instantiation(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .binary_expression);

    const left = tree.child_first_of(node) orelse return;
    const right = tree.sibling_next_of(left) orelse return;

    const op = scan.significant_next(context, .{
        .from = tree.at(left).token_end,
        .limit = tree.at(right).token_start,
    }) orelse return;

    if (context.raw[op] != .instanceof_keyword) return;

    const rhs = scan.unwrap_parens(tree, right);

    if (tree.kind_at(rhs) == .instantiation_expression) {
        scan.record_semantic(context, tree, outcome, .invalid_operator, tree.at(rhs).token_start);
    }
}

fn check_optional_private_member(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .member_expression);

    const property = scan.child_last(tree, node) orelse return;
    if (tree.kind_at(property) != .private_property_identifier) return;

    if (scan.optionally_chained(tree, node)) {
        const start = tree.at(property).token_start;

        scan.record_early(context, tree, outcome, .invalid_optional_chain, start);
    }
}

fn check_object_literal(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    const context = table.context;
    const scratch = context.scratch;
    const mark = scratch.used;
    defer scratch.release(mark);

    assert(node < tree.count());
    assert(tree.kind_at(node) == .object);

    var members: ObjectTable = .empty;
    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse return;

        if (tree.kind_at(held) == .method_definition) {
            check_object_method_optional(context, tree, outcome, held);
        }

        check_object_member(table, tree, outcome, held, &members);

        child = tree.sibling_next_of(held);
    }
}

fn check_object_member(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    member: u32,
    members: *ObjectTable,
) void {
    const context = table.context;
    const scratch = context.scratch;

    assert(member < tree.count());
    assert(scratch.used <= scratch.bytes.len);

    const entry = object_member_entry(table, tree, member) orelse return;
    const kind = object_member_kind(context, tree, member);
    const hash = entry.hash();
    var held = false;
    var matches = members.find(scratch, hash);

    for (0..scratch.used + 1) |_| {
        const previous = matches.advance(scratch) orelse break;
        const key = object_member_entry(table, tree, previous.member).?;

        if (!key.eql(entry)) continue;
        if (previous.kind == kind) held = true;

        if (object_members_conflict(&.{ .first = previous.kind, .second = kind })) {
            const start = tree.at(member).token_start;

            scan.record_semantic(context, tree, outcome, .duplicate_property, start);

            break;
        }
    }

    if (held) return;

    const inserted = members.insert(scratch, hash, .{ .kind = kind, .member = member });

    if (inserted == null) nodes.record_exhausted(outcome);
}

fn check_object_method_optional(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    method: u32,
) void {
    assert(method < tree.count());
    assert(tree.kind_at(method) == .method_definition);

    const key = scan.member_key_node(tree, method) orelse return;
    const parameters = scan.child_of_kind(tree, method, .formal_parameters) orelse return;

    const after = scan.significant_next(context, .{
        .from = tree.at(key).token_end,
        .limit = tree.at(parameters).token_start,
    }) orelse return;

    if (context.raw[after] == .question) {
        scan.record_early(context, tree, outcome, .invalid_property, after);
    }
}

fn object_members_conflict(pair: *const struct { first: MemberKind, second: MemberKind }) bool {
    assert(@backingInt(pair.first) <= @backingInt(MemberKind.method));
    assert(@backingInt(pair.second) <= @backingInt(MemberKind.method));

    return switch (pair.first) {
        .property => true,
        .method => pair.second != .method,
        .getter => pair.second != .setter,
        .setter => pair.second != .getter,
    };
}

fn object_member_entry(table: *const Table, tree: *const Tree, member: u32) ?PropertyKey {
    const context = table.context;

    assert(member < tree.count());
    assert(context.tokens.len == context.raw.len);

    const key = switch (tree.kind_at(member)) {
        .method_definition => scan.member_key_node(tree, member),
        .pair => tree.child_first_of(member),
        .shorthand_property_identifier => member,
        else => null,
    };

    return static_property_key(table, tree, key orelse return null);
}

fn object_member_kind(context: *const Context, tree: *const Tree, member: u32) MemberKind {
    assert(member < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (tree.kind_at(member) != .method_definition) return .property;

    return switch (scan.accessor_kind(context, tree, member)) {
        .get => .getter,
        .none => .method,
        .set => .setter,
    };
}

fn static_property_key(table: *const Table, tree: *const Tree, key: u32) ?PropertyKey {
    const context = table.context;

    assert(key < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (tree.kind_at(key) == .computed_property_name) {
        const inner = tree.child_first_of(key) orelse return null;
        return resolve_computed_key(table, tree, inner);
    }

    if (tree.kind_at(key) == .private_property_identifier) return null;
    return .of(names.member_name(context, tree, key));
}

fn resolve_computed_key(
    table: *const Table,
    tree: *const Tree,
    root: u32,
) ?PropertyKey {
    const scratch = table.context.scratch;

    assert(root < tree.count());
    assert(table.context.tokens.len == table.context.raw.len);

    if (table.exhausted) return null;

    const operands = &table.answers_of().operands;
    var current = root;
    var last: u32 = symbols.none;

    const result: ?PropertyKey = for (0..tree.count() + 1) |_| {
        current = scan.unwrap_parens(tree, current);

        const constant = switch (resolve_computed_step(table, tree, current)) {
            .constant => |held| held,
            .follow => |expression_next| {
                current = expression_next;

                continue;
            },
            .key => |held| break held,
            .none => break null,
        };

        if (operands.first(scratch, constant.declarator)) |answer| {
            if (answer.progress == .open) break null;
            if (answer.node == symbols.none) break null;

            current = answer.node;

            continue;
        }

        const opened: OperandAnswer = .{ .previous = last };

        const answer = operands.insert_kept(scratch, constant.declarator, opened) orelse
            break null;

        current = constant.initializer;
        last = scratch.offset_of(answer);
    } else unreachable;

    operands_settle(table, .{
        .last = last,
        .node = if (result == null) symbols.none else current,
    });

    return result;
}

fn operands_settle(table: *const Table, options: struct { last: u32, node: u32 }) void {
    const scratch = table.context.scratch;

    assert(options.last == symbols.none or options.last < scratch.bytes.len);
    assert(options.node == symbols.none or options.node < table.tree.count());

    var offset = options.last;

    for (0..table.tree.count() + 1) |_| {
        if (offset == symbols.none) return;

        const answer = scratch.at(OperandAnswer, offset);

        assert(answer.progress == .open);

        answer.node = options.node;
        answer.progress = .closed;
        offset = answer.previous;
    }

    unreachable;
}

fn resolve_computed_step(
    table: *const Table,
    tree: *const Tree,
    current: u32,
) IdentifierStep {
    const context = table.context;

    assert(current < tree.count());
    assert(context.tokens.len == context.raw.len);

    switch (tree.kind_at(current)) {
        .number_node, .string_node, .template_string => {
            const name = names.literal_name(context, tree, current) orelse return .none;
            return .{ .key = .{ .name = name } };
        },
        .unary_expression => {
            const key = unary_numeric_key(context, tree, current) orelse return .none;
            return .{ .key = key };
        },
        .satisfies_expression => {
            const inner = tree.child_first_of(current) orelse return .none;
            return .{ .follow = inner };
        },
        .as_expression, .type_assertion => {
            if (const_assertion_operand(context, tree, current)) |inner| {
                return .{ .follow = inner };
            }

            const first = tree.child_first_of(current) orelse return .none;
            const second = tree.sibling_next_of(first) orelse return .none;
            const cast = tree.kind_at(current) == .type_assertion;
            const type_node = if (cast) tree.child_first_of(first) orelse return .none else second;
            const key = literal_type_key(context, tree, type_node) orelse return .none;

            return .{ .key = key };
        },
        .identifier_node => {
            return resolve_identifier_key(table, tree, current);
        },
        .member_expression, .subscript_expression => {
            const key = enum_member_key(table, tree, current) orelse return .none;
            return .{ .key = key };
        },
        else => return .none,
    }
}

fn unary_numeric_key(context: *const Context, tree: *const Tree, node: u32) ?PropertyKey {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .unary_expression);

    if (context.raw[tree.at(node).token_start] != .plus) {
        return .of(names.signed_name(context, tree, node));
    }

    const child = tree.child_first_of(node) orelse return null;
    if (tree.kind_at(child) != .number_node) return null;
    return .of(names.literal_name(context, tree, child));
}

fn type_annotation_key(
    context: *const Context,
    tree: *const Tree,
    options: struct { ann: u32, declaration: u32 },
) ?PropertyKey {
    assert(options.ann < tree.count());
    assert(tree.kind_at(options.ann) == .type_annotation);

    const type_node = tree.child_first_of(options.ann) orelse return null;

    if (is_unique_symbol_type(context, tree, type_node)) return .{ .symbol = options.declaration };
    return literal_type_key(context, tree, type_node);
}

fn resolve_identifier_key(
    table: *const Table,
    tree: *const Tree,
    ident: u32,
) IdentifierStep {
    const context = table.context;

    assert(ident < tree.count());
    assert(context.tokens.len == context.raw.len);

    const matched = lookup_lexical_binding(
        table,
        tree,
        ident,
        context.node_text(tree, ident),
    );
    const declaration = switch (matched) {
        .const_declaration => |held| held,
        else => return .none,
    };

    if (scan.child_of_kind(tree, declaration, .type_annotation)) |ann| {
        if (type_annotation_key(context, tree, .{
            .ann = ann,
            .declaration = declaration,
        })) |held| {
            return .{ .key = held };
        }

        return .none;
    }

    const init_expression = declarator_initializer(tree, declaration) orelse return .none;

    if (is_symbol_call(context, tree, init_expression)) {
        return .{ .key = .{ .symbol = declaration } };
    }

    return .{ .constant = .{ .declarator = declaration, .initializer = init_expression } };
}

fn is_unique_symbol_type(context: *const Context, tree: *const Tree, type_node: u32) bool {
    assert(type_node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const held = scan.unwrap_type_parens(tree, type_node);
    if (tree.kind_at(held) != .predefined_type) return false;

    const span = tree.at(held);
    if (span.token_start >= span.token_end) return false;
    return std.mem.eql(u8, context.token_text(span.token_start), "unique");
}

fn literal_type_key(context: *const Context, tree: *const Tree, type_node: u32) ?PropertyKey {
    assert(type_node < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (tree.kind_at(type_node) != .literal_type) return null;

    const inner = tree.child_first_of(type_node) orelse return null;

    return switch (tree.kind_at(inner)) {
        .number_node, .string_node => .of(names.literal_name(context, tree, inner)),
        .unary_expression => unary_numeric_key(context, tree, inner),
        else => null,
    };
}

fn is_symbol_call(context: *const Context, tree: *const Tree, expression: u32) bool {
    assert(expression < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (tree.kind_at(expression) != .call_expression) return false;

    const callee = tree.child_first_of(expression) orelse return false;
    if (tree.kind_at(callee) != .identifier_node) return false;
    return std.mem.eql(u8, context.node_text(tree, callee), "Symbol");
}

pub fn declarator_initializer(tree: *const Tree, declaration: u32) ?u32 {
    assert(declaration < tree.count());
    assert(tree.kind_at(declaration) == .variable_declarator);

    const target = tree.child_first_of(declaration) orelse return null;
    var child = tree.sibling_next_of(target);

    for (0..tree.count()) |_| {
        const held = child orelse return null;
        if (tree.kind_at(held) != .type_annotation) return held;

        child = tree.sibling_next_of(held);
    }

    return null;
}

fn enum_member_key(table: *const Table, tree: *const Tree, expression: u32) ?PropertyKey {
    const context = table.context;

    assert(expression < tree.count());
    assert(context.tokens.len == context.raw.len);

    const object = tree.child_first_of(expression) orelse return null;
    const property = tree.sibling_next_of(object) orelse return null;
    if (tree.kind_at(object) != .identifier_node) return null;

    switch (tree.kind_at(property)) {
        .property_identifier, .string_node => {},
        else => return null,
    }

    const member = names.member_name(context, tree, property) orelse return null;
    const symbol = switch (resolve.resolve(table, .{ .meaning = flag.value, .node = object })) {
        .found => |found| found.symbol,
        .none, .refused, .reserved => return null,
    };

    var offset = table.symbol_at(symbol).first;

    for (0..tree.count()) |_| {
        if (offset == symbols.none) return null;

        const declaration = table.declaration_at(offset);

        offset = declaration.next;

        if (declaration.flags & flag.enumeration == 0) continue;
        if (enum_member_value(table, declaration.node, member)) |key| return key;
    }

    return null;
}

fn enum_member_value(
    table: *const Table,
    enum_declaration: u32,
    member_name: names.MemberName,
) ?PropertyKey {
    const context = table.context;
    const tree = table.tree;

    assert(!table.exhausted);
    assert(tree.kind_at(enum_declaration) == .enum_declaration);

    const body = scan.child_of_kind(tree, enum_declaration, .enum_body) orelse return null;
    const member = member_index.find(table, body, &member_name) orelse return null;

    const computed = scan.in_ambient_context(context, tree, enum_declaration) and
        context.raw[tree.at(enum_declaration).token_start] != .const_keyword;

    const options: EnumOptions = .{
        .computed = computed,
        .enum_declaration = enum_declaration,
    };

    const answer = enum_answer_of(table, options, member) orelse return null;
    const distance: f64 = @bitCast(answer.distance);

    switch (answer.kind) {
        .count => return .of_number(distance),
        .initializer => {},
        .missing => return null,
        .open => unreachable,
    }

    const key = enum_initializer_key(context, tree, answer.node).?;
    if (distance == 0) return key;

    const value = switch (key) {
        .name => |name| (name.number orelse return null) + distance,
        .symbol => return null,
    };

    return if (std.math.isFinite(value)) .of_number(value) else null;
}

fn enum_answer_of(
    table: *const Table,
    options: EnumOptions,
    first: *const member_index.Member,
) ?*const EnumAnswer {
    const answers = table.answers_of();
    const scratch = table.context.scratch;
    const tree = table.tree;

    assert(first.body < tree.count());
    assert(options.enum_declaration < first.body);

    if (answers.enum_values.first(scratch, first.node)) |answer| return answer;

    var distance: f64 = 0;
    var last: u32 = symbols.none;
    var member = first;

    const settled: EnumAnswer = for (0..tree.count() + 1) |_| {
        if (answers.enum_values.first(scratch, member.node)) |answer| {
            distance += @as(f64, @bitCast(answer.distance));

            break answer.*;
        }

        const answer = answers.enum_values.insert_kept(scratch, member.node, .{
            .distance = @bitCast(distance),
            .kind = .open,
            .previous = last,
        }) orelse break .missing;

        last = scratch.offset_of(answer);
        distance += @floatFromInt(member.distance);

        switch (enum_step(table, options.enum_declaration, member)) {
            .follow => |following| {
                const refused = options.computed and member.distance > 0;
                if (refused) break .missing;

                member = following;
            },
            .settled => |kind| {
                const refused = options.computed and
                    (member.distance > 0 or kind == .count);

                if (refused) break .missing;

                break .{
                    .distance = @splat(0),
                    .kind = kind,
                    .node = member.initializer,
                    .previous = symbols.none,
                };
            },
        }
    } else unreachable;

    enum_settle(table, last, &.{
        .distance = @bitCast(distance),
        .kind = settled.kind,
        .node = settled.node,
        .previous = symbols.none,
    });

    return answers.enum_values.first(scratch, first.node);
}

fn enum_step(
    table: *const Table,
    enum_declaration: u32,
    member: *const member_index.Member,
) EnumStep {
    const context = table.context;
    const tree = table.tree;

    assert(tree.kind_at(enum_declaration) == .enum_declaration);
    assert(member.body > enum_declaration);

    const initializer = member.initializer;

    if (initializer == symbols.none) return .{ .settled = .count };
    if (enum_initializer_key(context, tree, initializer) != null) {
        return .{ .settled = .initializer };
    }

    const wanted = enum_reference(context, tree, .{
        .enum_declaration = enum_declaration,
        .initializer = initializer,
    }) orelse return .{ .settled = .missing };

    const found = member_index.find(table, member.body, &wanted) orelse
        return .{ .settled = .missing };

    if (found.node > initializer) return .{ .settled = .count };
    if (tree.descendant_last_of(found.node) >= initializer) return .{ .settled = .missing };
    return .{ .follow = found };
}

fn enum_settle(table: *const Table, last: u32, total: *const EnumAnswer) void {
    const scratch = table.context.scratch;
    const distance: f64 = @bitCast(total.distance);

    assert(total.kind != .open);
    assert(last == symbols.none or last < scratch.bytes.len);

    var offset = last;

    for (0..table.tree.count() + 1) |_| {
        if (offset == symbols.none) return;

        const answer = scratch.at(EnumAnswer, offset);

        assert(answer.kind == .open);

        const before: f64 = @bitCast(answer.distance);

        offset = answer.previous;

        answer.* = .{
            .distance = @bitCast(distance - before),
            .kind = total.kind,
            .node = total.node,
            .previous = offset,
        };
    }

    unreachable;
}

fn enum_reference(
    context: *const Context,
    tree: *const Tree,
    options: struct { enum_declaration: u32, initializer: u32 },
) ?names.MemberName {
    assert(options.enum_declaration < options.initializer);
    assert(options.initializer < tree.count());

    const held = scan.unwrap_parens(tree, options.initializer);

    switch (tree.kind_at(held)) {
        .identifier_node => return names.member_name(context, tree, held),
        .member_expression => {},
        else => return null,
    }

    const object = tree.child_first_of(held) orelse return null;
    const property = tree.sibling_next_of(object) orelse return null;
    if (tree.kind_at(object) != .identifier_node) return null;
    if (tree.kind_at(property) != .property_identifier) return null;

    const name = scan.child_of_kind(
        tree,
        options.enum_declaration,
        .identifier_node,
    ) orelse return null;

    const first = context.node_text(tree, name);
    if (!std.mem.eql(u8, first, context.node_text(tree, object))) return null;
    return names.member_name(context, tree, property);
}

fn enum_initializer_key(
    context: *const Context,
    tree: *const Tree,
    init_expression: u32,
) ?PropertyKey {
    assert(init_expression < tree.count());
    assert(context.tokens.len == context.raw.len);

    const expression = scan.unwrap_parens(tree, init_expression);

    return switch (tree.kind_at(expression)) {
        .number_node, .string_node, .template_string => blk: {
            break :blk .of(names.literal_name(context, tree, expression));
        },
        .unary_expression => unary_numeric_key(context, tree, expression),
        else => null,
    };
}

pub fn declaration_container(tree: *const Tree, declaration: u32) ?u32 {
    assert(declaration < tree.count());

    var current = tree.parent_of(declaration);

    for (0..4) |_| {
        const held = current orelse return null;

        switch (tree.kind_at(held)) {
            .ambient_declaration, .export_statement => current = tree.parent_of(held),
            else => return held,
        }
    }

    return null;
}

pub fn lookup_lexical_binding(
    table: *const Table,
    tree: *const Tree,
    origin: u32,
    name: []const u8,
) BindingMatch {
    assert(origin < tree.count());
    assert(name.len > 0);

    const symbol = switch (resolve.resolve_from(table, origin, .{
        .meaning = (flag.value | flag.alias) & ~flag.enum_member,
        .name = .{ .atom = .{ .is_string = false, .text = name } },
    })) {
        .found => |found| found.symbol,
        .none => return .none,
        .refused, .reserved => return .shadowed,
    };

    const flags = table.symbol_at(symbol).flags;

    if (flags & flag.enumeration != 0) {
        return .{ .enum_declaration = table.declaration_of(.{
            .flags = flag.enumeration,
            .symbol = symbol,
        }).?.node };
    }

    if (flags & flag.alias != 0) return .alias;
    if (flags & (flag.class | flag.function | flag.module) != 0) return .callable;

    const declaration = table.declaration_of(.{ .flags = flag.variable, .symbol = symbol }).?;
    const node = declaration.node;
    if (tree.kind_at(node) != .variable_declarator) return .shadowed;
    if (tree.child_first_of(node) != declaration.name) return .shadowed;

    const start = tree.at(tree.parent_of(node).?).token_start;
    if (table.context.raw[start] != .const_keyword) return .shadowed;
    return .{ .const_declaration = node };
}

fn check_jsx_duplicate_attributes(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    const scratch = context.scratch;
    const mark = scratch.used;
    defer scratch.release(mark);

    assert(node < tree.count());
    assert(context.dialect.is_tsx());

    var child = tree.child_first_of(node);
    var texts: names.TextTable = .empty;

    for (0..tree.count()) |_| {
        const held = child orelse return;

        child = tree.sibling_next_of(held);

        if (tree.kind_at(held) != .jsx_attribute) continue;

        const name = tree.child_first_of(held) orelse continue;

        switch (texts.keep(context, tree, name)) {
            .exhausted => return nodes.record_exhausted(outcome),
            .fresh => {},
            .repeated => {
                const start = tree.at(name).token_start;

                scan.record_early(context, tree, outcome, .duplicate_property, start);
            },
        }
    }
}

fn check_mts_generic_arrow(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .arrow_function);

    const tp_list = scan.child_of_kind(tree, node, .type_parameters) orelse return;
    const first = tree.child_first_of(tp_list) orelse return;
    if (tree.sibling_next_of(first) != null) return;
    if (tree.kind_at(first) != .type_parameter) return;
    if (scan.has_child_kind(tree, first, .constraint)) return;

    const span = tree.at(tp_list);

    const close = scan.significant_previous(context, .{
        .floor = span.token_start,
        .from = span.token_end,
    }) orelse return;

    if (context.raw[close] == .greater) {
        if (scan.significant_previous(context, .{
            .floor = span.token_start,
            .from = close,
        })) |previous| {
            if (context.raw[previous] == .comma) return;
        }
    }

    scan.record_semantic(context, tree, outcome, .invalid_type, span.token_start);
}

fn check_modifier_in_statement(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .expression_statement);

    const parent = tree.parent_of(node) orelse return;

    switch (tree.kind_at(parent)) {
        .program, .statement_block, .switch_case, .switch_default => {},
        else => return,
    }

    const span = tree.at(node);
    if (span.token_start >= span.token_end) return;
    if (!is_statement_in_modifier(context.token_text(span.token_start))) return;

    const second = scan.significant_next(context, .{
        .from = span.token_start + 1,
        .limit = span.token_end,
    }) orelse return;

    if (context.raw[second] != .in_keyword) return;
    if (scan.line_break_between(context, .{ .first = span.token_start, .second = second })) return;

    scan.record_early(context, tree, outcome, .invalid_statement, span.token_start);
}

fn is_statement_in_modifier(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    const words = [_][]const u8{
        "accessor",
        "private",
        "protected",
        "public",
        "readonly",
        "static",
    };

    for (words) |word| {
        if (std.mem.eql(u8, text, word)) return true;
    }

    return false;
}

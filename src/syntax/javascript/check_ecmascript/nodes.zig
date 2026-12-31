const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Diagnostic = @import("../../diagnostic.zig").Diagnostic;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const TrieType = @import("../trie.zig").TrieType;
const tokens = @import("tokens.zig");
const Tree = TreeType(Kind);

pub const KeyKind = enum {
    computed,
    identifier,
    none,
    number,
    private,
    string,
};

pub const ListItem = struct {
    child: u32,
    container: u32,
};

pub const MemberInfo = struct {
    is_async: bool,
    is_generator: bool,
    is_getter: bool,
    is_setter: bool,
    is_static: bool,
    key_kind: KeyKind,
    key_node: ?u32,
};

pub const LexicalKind = enum {
    await_using_declaration,
    const_declaration,
    let_declaration,
    using_declaration,
};

pub const ForInDeclKind = enum {
    await_using_declaration,
    const_declaration,
    let_declaration,
    using_declaration,
    variable_declaration,
};

pub const NamespaceState = enum(u32) {
    const_enum,
    type_only,
    value,
};

pub const NamespaceStates = TrieType(NamespaceState);

const NamespaceWalk = struct {
    const_enum_last: u32 = 0,
    context: *const Context,
    root: u32,
    tree: *const Tree,

    fn after(walk: *const NamespaceWalk, statement: u32) ?u32 {
        const tree = walk.tree;

        assert(statement > walk.root);
        assert(statement < tree.count());

        var held = statement;

        for (0..tree.count()) |_| {
            const parent = tree.parent_of(held).?;

            switch (tree.kind_at(parent)) {
                .internal_module, .module => {
                    const constant = walk.const_enum_last > parent;

                    walk.keep(parent, if (constant) .const_enum else .type_only);
                    if (parent == walk.root) return null;
                },
                .statement_block => if (tree.sibling_next_of(held)) |sibling| return sibling,
                else => {},
            }

            held = parent;
        }

        unreachable;
    }

    fn keep(walk: *const NamespaceWalk, namespace_node: u32, state: NamespaceState) void {
        const context = walk.context;

        assert(namespace_node >= walk.root);
        assert(namespace_node < walk.tree.count());

        const states = context.namespaces orelse return;

        _ = states.insert_kept(context.scratch, namespace_node, state);
    }

    fn keep_values(walk: *const NamespaceWalk, statement: u32) void {
        const tree = walk.tree;

        assert(statement > walk.root);
        assert(statement < tree.count());

        var held = statement;

        for (0..tree.count()) |_| {
            held = tree.parent_of(held).?;

            switch (tree.kind_at(held)) {
                .internal_module, .module => walk.keep(held, .value),
                else => {},
            }

            if (held == walk.root) return;
        }

        unreachable;
    }
};

pub const PatternBindings = struct {
    node: ?u32,
    root: u32,

    pub fn init(tree: *const Tree, root: u32) PatternBindings {
        assert(root < tree.count());

        return .{ .node = root, .root = root };
    }

    pub fn next(bindings: *PatternBindings, tree: *const Tree) ?u32 {
        assert(bindings.root < tree.count());

        for (0..tree.count()) |_| {
            const node = bindings.node orelse return null;

            assert(node >= bindings.root);

            bindings.node = target_first(tree, node) orelse bindings.after(tree, node);

            switch (tree.kind_at(node)) {
                .identifier_node, .shorthand_property_identifier_pattern, .undefined => return node,
                else => {},
            }
        }

        return null;
    }

    fn after(bindings: *const PatternBindings, tree: *const Tree, node: u32) ?u32 {
        assert(node >= bindings.root);
        assert(node < tree.count());

        var held = node;

        for (0..tree.count()) |_| {
            if (held == bindings.root) return null;

            const parent = tree.parent_of(held).?;

            const listed = switch (tree.kind_at(parent)) {
                .array_pattern, .formal_parameters, .object_pattern => true,
                else => false,
            };

            if (listed) {
                if (tree.sibling_next_of(held)) |sibling| return sibling;
            }

            held = parent;
        }

        return null;
    }

    fn target_first(tree: *const Tree, node: u32) ?u32 {
        assert(node < tree.count());

        const child = switch (tree.kind_at(node)) {
            .array_pattern,
            .assignment_pattern,
            .formal_parameters,
            .object_assignment_pattern,
            .object_pattern,
            .rest_pattern,
            => tree.child_first_of(node),
            .optional_parameter, .required_parameter => parameter_pattern_node(tree, node),
            .pair_pattern => child_second_of(tree, node),
            else => null,
        };

        if (child) |held| assert(held > node);

        return child;
    }
};

pub const Statements = struct {
    node: ?u32,
    root: u32,

    pub fn init(tree: *const Tree, root: u32) Statements {
        assert(root < tree.count());

        return .{ .node = root, .root = root };
    }

    pub fn next(statements: *Statements, tree: *const Tree) ?u32 {
        assert(statements.root < tree.count());

        const node = statements.node orelse return null;

        assert(node >= statements.root);

        statements.node = statement_first(tree, node) orelse statements.after(tree, node);

        return node;
    }

    fn after(statements: *const Statements, tree: *const Tree, node: u32) ?u32 {
        assert(node >= statements.root);
        assert(node < tree.count());

        var held = node;

        for (0..tree.count()) |_| {
            if (held == statements.root) return null;
            if (tree.sibling_next_of(held)) |sibling| return sibling;

            held = tree.parent_of(held).?;
        }

        return null;
    }

    pub fn descends(tree: *const Tree, child: u32) bool {
        assert(child < tree.count());
        assert(child > 0);

        const parent = tree.parent_of(child).?;

        return switch (tree.kind_at(parent)) {
            .for_in_statement => child_last_of(tree, parent) == child,
            else => |kind| holds_statements(kind),
        };
    }

    fn holds_statements(kind: Kind) bool {
        assert(kind != .for_in_statement);
        assert(!kind.is_token());

        return switch (kind) {
            .catch_clause,
            .do_statement,
            .else_clause,
            .export_statement,
            .finally_clause,
            .for_statement,
            .if_statement,
            .labeled_statement,
            .program,
            .statement_block,
            .switch_body,
            .switch_case,
            .switch_default,
            .switch_statement,
            .try_statement,
            .while_statement,
            .with_statement,
            => true,
            else => false,
        };
    }

    fn statement_first(tree: *const Tree, node: u32) ?u32 {
        assert(node < tree.count());

        const child = switch (tree.kind_at(node)) {
            .for_in_statement => child_last_of(tree, node),
            else => |kind| if (holds_statements(kind)) tree.child_first_of(node) else null,
        };

        if (child) |held| assert(held > node);

        return child;
    }
};

pub fn record_exhausted(outcome: *Structure) void {
    if (outcome.* == .complete) outcome.* = .{ .truncated = .events };

    assert(outcome.* != .complete);
}

pub fn record_early(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    kind: Diagnostic.Kind,
    position: u32,
) void {
    assert(context.tokens.len == context.raw.len);
    assert(position <= context.tokens.len);
    assert(!kind.includes_found());

    if (context.drops_diagnostic(tree)) return;

    if (position < context.tokens.len) {
        const offset = context.tokens[position].offset;
        if (offset >= context.offset_end) return;

        if (context.recorded_at(tree, offset)) |existing| {
            const placeholder = existing.kind == .unexpected_token and
                existing.detail == 0 and
                existing.expected == null;

            if (placeholder) existing.kind = kind;
            if (!context.is_semantic) existing.is_semantic = false;

            return;
        }
    }

    context.record_at(tree, outcome, kind, position);
}

pub fn record_semantic(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    kind: Diagnostic.Kind,
    position: u32,
) void {
    assert(!context.is_semantic);
    assert(position <= context.tokens.len);

    var held = context.*;
    held.is_semantic = context.dialect.typed();

    record_early(&held, tree, outcome, kind, position);
}

pub fn child_last_of(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());

    var held = tree.child_first_of(node) orelse return null;

    assert(held > node);

    for (0..tree.count()) |_| {
        held = tree.sibling_next_of(held) orelse return held;
    }

    return held;
}

pub fn child_second_of(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());

    const first = tree.child_first_of(node) orelse return null;
    const second = tree.sibling_next_of(first) orelse return null;

    assert(second > first);

    return second;
}

pub fn child_first_of_kind(tree: *const Tree, node: u32, wanted: Kind) ?u32 {
    assert(node < tree.count());
    assert(wanted.is_node());

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse return null;
        if (tree.kind_at(held) == wanted) return held;

        child = tree.sibling_next_of(held);
    }

    return null;
}

pub fn node_first_significant_token(
    context: *const Context,
    tree: *const Tree,
    node: u32,
) ?u32 {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const held = tree.at(node);
    const limit = @min(held.token_end, @as(u32, @intCast(context.raw.len)));
    var position = held.token_start;

    while (position < limit) : (position += 1) {
        if (context.raw[position] != .comment) return position;
    }

    return null;
}

pub fn position_after(context: *const Context, position: u32) u32 {
    assert(position < context.raw.len);
    assert(context.tokens.len == context.raw.len);

    for (context.raw[position + 1 ..], position + 1..) |kind, index| {
        if (kind != .comment) return @intCast(index);
    }

    return position;
}

pub fn node_first_direct_token(
    context: *const Context,
    tree: *const Tree,
    node: u32,
    wanted: Kind,
) ?u32 {
    assert(node < tree.count());
    assert(wanted.is_token());

    const held = tree.at(node);
    const limit = @min(held.token_end, @as(u32, @intCast(context.raw.len)));
    var child = tree.child_first_of(node);
    var position = held.token_start;

    for (0..limit - held.token_start + 1) |_| {
        if (position >= limit) return null;

        if (child) |child_index| {
            const child_node = tree.at(child_index);

            if (position >= child_node.token_start) {
                position = @max(position, child_node.token_end);
                child = tree.sibling_next_of(child_index);

                continue;
            }
        }

        if (context.raw[position] == wanted) return position;

        position += 1;
    }

    return null;
}

pub fn node_has_direct_token(
    context: *const Context,
    tree: *const Tree,
    node: u32,
    wanted: Kind,
) bool {
    assert(node < tree.count());
    assert(wanted.is_token());

    return node_first_direct_token(context, tree, node, wanted) != null;
}

pub fn binary_operator_token(context: *const Context, tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const left = tree.child_first_of(node) orelse return null;
    const right = tree.sibling_next_of(left) orelse return null;
    const start = tree.at(left).token_end;
    const end = @min(tree.at(right).token_start, @as(u32, @intCast(context.raw.len)));
    var position = start;

    while (position < end) : (position += 1) {
        if (context.raw[position] != .comment) return position;
    }

    return null;
}

pub fn has_comma_after(
    context: *const Context,
    tree: *const Tree,
    options: struct { child: u32, container: u32 },
) bool {
    assert(options.container < tree.count());
    assert(options.child < tree.count());

    return comma_after(context, tree, .{
        .child = options.child,
        .container = options.container,
    }) != null;
}

pub fn comma_after(context: *const Context, tree: *const Tree, item: ListItem) ?u32 {
    assert(item.child < tree.count());
    assert(item.container < tree.count());

    const child = item.child;
    const container = item.container;
    const start = tree.at(child).token_end;
    const end = @min(tree.at(container).token_end, @as(u32, @intCast(context.raw.len)));
    var position = start;

    while (position < end) : (position += 1) {
        const kind = context.raw[position];
        if (kind == .comment) continue;
        return if (kind == .comma) position else null;
    }

    return null;
}

pub fn rest_error_position(
    context: *const Context,
    tree: *const Tree,
    item: ListItem,
    has_next: bool,
) ?u32 {
    assert(item.child < tree.count());
    assert(item.container < tree.count());

    const start = tree.at(item.child).token_start;
    if (has_next) return start;

    const comma = comma_after(context, tree, item) orelse return null;

    return if (context.dialect.typed()) comma else start;
}

pub fn unwrap_parens(tree: *const Tree, start: u32) u32 {
    assert(start < tree.count());

    var held = start;

    for (0..tree.count()) |_| {
        if (tree.kind_at(held) != .parenthesized_expression) break;

        held = tree.child_first_of(held) orelse break;
    }

    assert(held < tree.count());

    return held;
}

pub fn is_optional_chain(context: *const Context, tree: *const Tree, start: u32) bool {
    assert(start < tree.count());
    assert(context.tokens.len == context.raw.len);

    var held = start;

    for (0..tree.count()) |_| {
        switch (tree.kind_at(held)) {
            .call_expression => {
                const tail = child_last_of(tree, held) orelse return false;
                if (tree.kind_at(tail) == .template_string) return false;
            },
            .member_expression => {},
            .non_null_expression, .subscript_expression => {},
            else => return false,
        }

        if (child_first_of_kind(tree, held, .optional_chain) != null) return true;
        if (node_has_direct_token(context, tree, held, .question_dot)) return true;

        held = tree.child_first_of(held) orelse return false;
    }

    return false;
}

pub fn function_body_block(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());

    const last = child_last_of(tree, node) orelse return null;

    assert(last > node);

    if (tree.kind_at(last) == .statement_block) return last;
    return null;
}

pub fn function_is_async(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const first = node_first_significant_token(context, tree, node) orelse return false;

    if (tree.kind_at(node) == .method_definition) {
        return class_member_information(context, tree, node).is_async;
    }

    return context.raw[first] == .async_keyword;
}

pub fn function_is_generator(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    switch (tree.kind_at(node)) {
        .generator_function, .generator_function_declaration => return true,
        .method_definition => return class_member_information(context, tree, node).is_generator,
        else => return false,
    }
}

pub fn function_is_simple_parameters(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const parameters = child_first_of_kind(tree, node, .formal_parameters) orelse return true;
    var child = tree.child_first_of(parameters);

    for (0..tree.count()) |_| {
        const parameter = child orelse return true;

        if (!parameter_is_simple(context, tree, parameter)) return false;

        child = tree.sibling_next_of(parameter);
    }

    return true;
}

fn parameter_is_simple(context: *const Context, tree: *const Tree, parameter: u32) bool {
    assert(parameter < tree.count());
    assert(context.tokens.len == context.raw.len);

    return switch (tree.kind_at(parameter)) {
        .identifier_node, .undefined => true,
        .optional_parameter, .required_parameter => blk: {
            if (parameter_has_default(context, tree, parameter)) break :blk false;

            const inner = parameter_pattern_node(tree, parameter) orelse break :blk true;

            break :blk switch (tree.kind_at(inner)) {
                .identifier_node, .this, .undefined => true,
                else => false,
            };
        },
        else => false,
    };
}

pub fn body_use_strict_directive(
    context: *const Context,
    tree: *const Tree,
    container: u32,
) ?u32 {
    assert(container < tree.count());
    assert(context.tokens.len == context.raw.len);

    var child = tree.child_first_of(container);

    for (0..tree.count()) |_| {
        const statement = child orelse return null;
        if (tree.kind_at(statement) != .expression_statement) return null;

        const expression = tree.child_first_of(statement) orelse return null;
        if (tree.sibling_next_of(expression) != null) return null;
        if (tree.kind_at(expression) != .string_node) return null;

        const text = context.node_text(tree, expression);
        if (tokens.is_use_strict_string(text)) return expression;

        child = tree.sibling_next_of(statement);
    }

    return null;
}

pub fn class_has_extends(context: *const Context, tree: *const Tree, class_node: u32) bool {
    assert(class_node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const heritage = child_first_of_kind(tree, class_node, .class_heritage) orelse return false;
    if (child_first_of_kind(tree, heritage, .extends_clause) != null) return true;
    return node_has_direct_token(context, tree, heritage, .extends_keyword);
}

pub fn declaration_name(tree: *const Tree, declaration: u32) ?u32 {
    assert(declaration < tree.count());
    assert(tree.kind_at(declaration).is_node());

    return switch (tree.kind_at(declaration)) {
        .abstract_class_declaration, .class_declaration => class_name_node(tree, declaration),
        .enum_declaration,
        .internal_module,
        .module,
        => child_first_of_kind(tree, declaration, .identifier_node),
        .function_declaration,
        .function_signature,
        .generator_function_declaration,
        => function_name_node(tree, declaration),
        .interface_declaration,
        .type_alias_declaration,
        => child_first_of_kind(tree, declaration, .type_identifier),
        else => null,
    };
}

pub fn method_is_derived_constructor(
    context: *const Context,
    tree: *const Tree,
    method_node: u32,
    information: MemberInfo,
) bool {
    assert(method_node < tree.count());
    assert(tree.kind_at(method_node) == .method_definition);

    if (information.is_static) return false;
    if (information.is_getter) return false;
    if (information.is_setter) return false;
    if (information.is_async) return false;
    if (information.is_generator) return false;

    const named_key = information.key_kind == .identifier or information.key_kind == .string;
    if (!named_key) return false;

    const key = information.key_node orelse return false;
    if (!tokens.name_eql_ascii(&name_atom_of(context, tree, key), "constructor")) return false;

    if (context.dialect.typed()) {
        if (!member_is_constructor(context, tree, method_node)) return false;
    }

    const body = tree.parent_of(method_node) orelse return false;
    if (tree.kind_at(body) != .class_body) return false;

    const class_node = tree.parent_of(body) orelse return false;

    return class_has_extends(context, tree, class_node);
}

pub fn class_member_information(
    context: *const Context,
    tree: *const Tree,
    member_node: u32,
) MemberInfo {
    assert(member_node < tree.count());
    assert(context.tokens.len == context.raw.len);

    var information: MemberInfo = .{
        .is_async = false,
        .is_generator = false,
        .is_getter = false,
        .is_setter = false,
        .is_static = false,
        .key_kind = .none,
        .key_node = null,
    };

    const key = member_key_node(tree, member_node) orelse return information;
    const key_start = tree.at(key).token_start;

    information.key_node = key;
    information.key_kind = switch (tree.kind_at(key)) {
        .computed_property_name => .computed,
        .number_node => .number,
        .private_property_identifier => .private,
        .property_identifier => .identifier,
        .string_node => .string,
        else => .none,
    };

    scan_member_modifiers(
        context,
        tree,
        .{ .key_start = key_start, .member_node = member_node },
        &information,
    );

    return information;
}

pub fn member_is_constructor(
    context: *const Context,
    tree: *const Tree,
    member_node: u32,
) bool {
    assert(context.dialect.typed());
    assert(member_node < tree.count());

    const information = class_member_information(context, tree, member_node);
    if (information.is_getter) return false;
    if (information.is_setter) return false;
    if (information.is_generator) return false;

    const key = information.key_node orelse return false;

    switch (information.key_kind) {
        .computed, .none, .number, .private => return false,
        .identifier => {},
        .string => {
            const end = tree.at(key).token_end;
            const limit = tree.at(member_node).token_end;
            const after = for (context.raw[end..limit]) |kind| {
                if (kind != .comment) break kind;
            } else return false;

            if (after != .paren_open) return false;
        },
    }

    return tokens.name_eql_ascii(&name_atom_of(context, tree, key), "constructor");
}

fn member_key_node(tree: *const Tree, member_node: u32) ?u32 {
    assert(member_node < tree.count());

    var child = tree.child_first_of(member_node);

    for (0..tree.count()) |_| {
        const held = child orelse return null;

        switch (tree.kind_at(held)) {
            .accessibility_modifier, .decorator, .override_modifier => {},
            else => {
                assert(held > member_node);

                return held;
            },
        }

        child = tree.sibling_next_of(held);
    }

    return null;
}

fn scan_member_modifiers(
    context: *const Context,
    tree: *const Tree,
    options: struct { key_start: u32, member_node: u32 },
    information: *MemberInfo,
) void {
    assert(options.member_node < tree.count());
    assert(options.key_start <= context.raw.len);

    const start = tree.at(options.member_node).token_start;
    var child = tree.child_first_of(options.member_node);
    var position = start;

    for (0..options.key_start - start + 1) |_| {
        if (position >= options.key_start) break;

        if (child) |child_index| {
            const child_node = tree.at(child_index);

            if (position >= child_node.token_start) {
                position = @max(position, child_node.token_end);
                child = tree.sibling_next_of(child_index);

                continue;
            }
        }

        switch (context.raw[position]) {
            .async_keyword => information.is_async = true,
            .star => information.is_generator = true,
            .static_keyword => information.is_static = true,
            .identifier => {
                const text = context.token_text(position);

                if (std.mem.eql(u8, text, "get")) {
                    information.is_getter = true;
                } else if (std.mem.eql(u8, text, "set")) {
                    information.is_setter = true;
                } else {}
            },
            else => {},
        }

        position += 1;
    }
}

pub fn parameter_pattern_node(tree: *const Tree, parameter_node: u32) ?u32 {
    assert(parameter_node < tree.count());

    var child = tree.child_first_of(parameter_node);

    for (0..tree.count()) |_| {
        const held = child orelse return null;

        switch (tree.kind_at(held)) {
            .accessibility_modifier, .decorator, .override_modifier => {},
            else => {
                assert(held > parameter_node);

                return held;
            },
        }

        child = tree.sibling_next_of(held);
    }

    return null;
}

pub fn parameter_is_this(tree: *const Tree, parameter_node: u32) bool {
    assert(parameter_node < tree.count());

    switch (tree.kind_at(parameter_node)) {
        .this => return true,
        .required_parameter, .optional_parameter => {},
        else => return false,
    }

    const pattern = parameter_pattern_node(tree, parameter_node) orelse return false;

    assert(pattern > parameter_node);

    return tree.kind_at(pattern) == .this;
}

pub fn parameter_has_default(context: *const Context, tree: *const Tree, parameter_node: u32) bool {
    assert(parameter_node < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (tree.kind_at(parameter_node) == .assignment_pattern) return true;
    return node_has_direct_token(context, tree, parameter_node, .equal);
}

pub fn lexical_kind(context: *const Context, tree: *const Tree, declaration_node: u32) LexicalKind {
    assert(declaration_node < tree.count());
    assert(tree.kind_at(declaration_node) == .lexical_declaration);

    const first = node_first_significant_token(
        context,
        tree,
        declaration_node,
    ) orelse return .let_declaration;

    return switch (context.raw[first]) {
        .const_keyword => .const_declaration,
        .let_keyword => .let_declaration,
        .await_keyword => .await_using_declaration,
        .identifier => if (std.mem.eql(u8, context.token_text(first), "using"))
            .using_declaration
        else
            .let_declaration,
        else => .let_declaration,
    };
}

pub fn for_in_declaration_kind(
    context: *const Context,
    tree: *const Tree,
    node: u32,
) ?ForInDeclKind {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .for_in_statement);

    const open = node_first_direct_token(context, tree, node, .paren_open) orelse return null;
    const child_first = tree.child_first_of(node) orelse return null;
    const child_start = tree.at(child_first).token_start;
    var position = open + 1;

    while (position < child_start) : (position += 1) {
        if (position >= context.raw.len) break;

        const kind = context.raw[position];
        if (kind == .comment) continue;

        return switch (kind) {
            .var_keyword => .variable_declaration,
            .let_keyword => .let_declaration,
            .const_keyword => .const_declaration,
            .await_keyword => .await_using_declaration,
            .identifier => if (std.mem.eql(u8, context.token_text(position), "using"))
                .using_declaration
            else
                null,
            else => null,
        };
    }

    return null;
}

pub fn name_atom_of(context: *const Context, tree: *const Tree, node: u32) tokens.NameAtom {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    return .{
        .is_string = tree.kind_at(node) == .string_node,
        .text = context.node_text(tree, node),
    };
}

pub fn function_name_node(tree: *const Tree, fn_node: u32) ?u32 {
    assert(fn_node < tree.count());

    const kind = tree.kind_at(fn_node);

    assert(kind != .arrow_function);

    var child = tree.child_first_of(fn_node);

    for (0..tree.count()) |_| {
        const held = child orelse return null;

        switch (tree.kind_at(held)) {
            .identifier_node => return held,
            .formal_parameters, .statement_block, .type_parameters => return null,
            else => {},
        }

        child = tree.sibling_next_of(held);
    }

    return null;
}

pub fn class_name_node(tree: *const Tree, class_node: u32) ?u32 {
    assert(class_node < tree.count());

    var child = tree.child_first_of(class_node);

    for (0..tree.count()) |_| {
        const held = child orelse return null;

        switch (tree.kind_at(held)) {
            .decorator => {},
            .identifier_node, .type_identifier => {
                assert(held > class_node);

                return held;
            },
            else => return null,
        }

        child = tree.sibling_next_of(held);
    }

    return null;
}

pub fn namespace_is_type_only(
    context: *const Context,
    tree: *const Tree,
    namespace_node: u32,
) bool {
    assert(namespace_node < tree.count());
    assert(context.tokens.len == context.raw.len);

    return namespace_state(context, tree, namespace_node) == .type_only;
}

pub fn namespace_state(
    context: *const Context,
    tree: *const Tree,
    namespace_node: u32,
) NamespaceState {
    assert(namespace_node < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (namespace_known(context, namespace_node)) |known| return known;

    var statement = namespace_statement_first(tree, namespace_node) orelse return .type_only;
    var walk: NamespaceWalk = .{ .context = context, .root = namespace_node, .tree = tree };

    for (0..tree.count()) |_| {
        const held = statement_unwrapped(tree, statement);
        const known = namespace_known(context, held);

        const state = known orelse
            statement_state(context, tree, .{ .held = held, .statement = statement });

        switch (state) {
            .const_enum => walk.const_enum_last = held,
            .type_only => {},
            .value => {
                walk.keep_values(statement);

                return .value;
            },
        }

        const inner = if (known == null) namespace_statement_first(tree, held) else null;

        statement = inner orelse walk.after(statement) orelse
            return if (walk.const_enum_last > namespace_node) .const_enum else .type_only;
    }

    unreachable;
}

fn namespace_known(context: *const Context, node: u32) ?NamespaceState {
    assert(context.tokens.len == context.raw.len);
    assert(node < std.math.maxInt(u32));

    const states = context.namespaces orelse return null;
    const known = states.first(context.scratch, node) orelse return null;

    return known.*;
}

fn namespace_statement_first(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());

    switch (tree.kind_at(node)) {
        .internal_module, .module => {},
        else => return null,
    }

    const block = child_first_of_kind(tree, node, .statement_block) orelse return null;

    assert(block > node);

    return tree.child_first_of(block);
}

fn statement_unwrapped(tree: *const Tree, root: u32) u32 {
    assert(root < tree.count());

    var statement = root;

    for (0..tree.count()) |_| {
        switch (tree.kind_at(statement)) {
            .ambient_declaration, .export_statement => {
                statement = child_non_decorator_first(tree, statement) orelse return statement;
            },
            .expression_statement => {
                const inner = tree.child_first_of(statement) orelse return statement;
                if (tree.kind_at(inner) != .internal_module) return statement;

                return inner;
            },
            else => return statement,
        }
    }

    unreachable;
}

fn statement_state(
    context: *const Context,
    tree: *const Tree,
    options: struct { held: u32, statement: u32 },
) NamespaceState {
    assert(options.statement <= options.held);
    assert(options.held < tree.count());

    return switch (tree.kind_at(options.held)) {
        .ambient_declaration,
        .export_clause,
        .export_statement,
        .import_statement,
        .interface_declaration,
        .internal_module,
        .module,
        .namespace_export,
        .string_node,
        .type_alias_declaration,
        => .type_only,
        .enum_declaration => blk: {
            const first = node_first_significant_token(context, tree, options.held) orelse
                break :blk .value;

            break :blk if (context.raw[first] == .const_keyword) .const_enum else .value;
        },
        .import_alias => blk: {
            const exported = tree.kind_at(options.statement) == .export_statement;

            break :blk if (exported) .value else .type_only;
        },
        else => .value,
    };
}

pub fn child_non_decorator_first(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse return null;

        if (tree.kind_at(held) != .decorator) {
            assert(held > node);

            return held;
        }

        child = tree.sibling_next_of(held);
    }

    return null;
}

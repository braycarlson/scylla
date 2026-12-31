const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Diagnostic = @import("../../diagnostic.zig").Diagnostic;
const Kind = @import("../kind.zig").Kind;
const Scratch = @import("../scratch.zig");
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const entities = @import("entities.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const Table = symbols.Table;
const Tree = TreeType(Kind);
const flag = symbols.flag;

const ParamContext = enum {
    implementation,
    constructor_implementation,
    arrow,
    signature,
    constructor_signature,
    accessor_get,
    accessor_set,
};

const ParameterSite = struct {
    index: u32,
    parameter: u32,
};

const ParamFlags = struct {
    is_optional: bool,
    has_init: bool,
    is_rest: bool,
    is_pat: bool,
    has_property_modifier: bool,
};

const CatchType = enum {
    any,
    unknown,
    unresolved,
    other,
};

const CatchFrame = struct {
    intersects: bool,
    left: ?CatchType,
    previous: u32,
    right: u32,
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
        .variable_declarator => check_variable_declarator(context, tree, outcome, node),
        .public_field_definition => check_field_definition(context, tree, outcome, node),
        .property_signature => check_bigint_key(context, tree, outcome, node),
        .pair => check_pair_bigint_key(context, tree, outcome, node),
        .method_definition, .method_signature, .abstract_method_signature => {
            check_method_member(context, tree, outcome, node);
        },
        .formal_parameters => check_formal_parameters(context, tree, outcome, node),
        .class_heritage => check_class_heritage(context, tree, outcome, node),
        .implements_clause, .extends_type_clause => {
            check_heritage_type_items(context, tree, outcome, node);
        },
        .catch_clause => check_catch_clause(context, tree, outcome, node),
        .import_statement => check_type_only_import(context, tree, outcome, node),
        .export_statement => check_type_only_export(context, tree, outcome, node),
        .import_alias => check_import_alias(table, tree, outcome, node),
        .class, .class_declaration, .abstract_class_declaration => {
            check_declared_name(context, tree, outcome, node, .type_identifier);
        },
        .interface_declaration, .type_alias_declaration => {
            check_declared_name(context, tree, outcome, node, .type_identifier);
        },
        .enum_declaration => check_declared_name(context, tree, outcome, node, .identifier_node),
        else => {},
    }
}

fn in_for_head(tree: *const Tree, declarator: u32) bool {
    assert(declarator < tree.count());
    assert(tree.kind_at(declarator) == .variable_declarator);

    const declaration = tree.parent_of(declarator) orelse return false;
    const statement = tree.parent_of(declaration) orelse return false;

    return tree.kind_at(statement) == .for_statement;
}

fn check_variable_declarator(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .variable_declarator);

    const binding = tree.child_first_of(node) orelse return;

    const after = scan.significant_next(context, .{
        .from = tree.at(binding).token_end,
        .limit = tree.at(node).token_end,
    }) orelse return;

    if (context.raw[after] != .bang) return;

    const is_refused = tree.kind_at(binding) != .identifier_node or in_for_head(tree, node);

    if (is_refused) {
        scan.record_early(context, tree, outcome, .invalid_declaration, after);

        return;
    }

    if (!scan.has_child_kind(tree, node, .type_annotation)) {
        scan.record_early(context, tree, outcome, .invalid_declaration, after);

        return;
    }

    if (declarator_has_initializer(context, tree, node)) {
        scan.record_early(context, tree, outcome, .invalid_declaration, after);

        return;
    }

    if (scan.in_ambient_context(context, tree, node)) {
        scan.record_semantic(context, tree, outcome, .invalid_declaration, after);

        return;
    }

    const parent = tree.parent_of(node) orelse return;

    if (tree.kind_at(parent) == .lexical_declaration) {
        const first = tree.at(parent).token_start;
        const kind = context.raw[first];
        const disallowed = kind == .const_keyword or
            kind == .await_keyword or
            std.mem.eql(u8, context.token_text(first), "using");

        if (disallowed) scan.record_early(context, tree, outcome, .invalid_declaration, after);
    }
}

fn declarator_has_initializer(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .variable_declarator);

    const last = scan.child_last(tree, node) orelse return false;
    const binding = tree.child_first_of(node) orelse return false;
    if (last == binding) return false;
    if (tree.kind_at(last) == .type_annotation) return false;

    const previous = scan.significant_previous(context, .{
        .floor = tree.at(node).token_start,
        .from = tree.at(last).token_start,
    }) orelse return false;

    return context.raw[previous] == .equal;
}

fn check_field_definition(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .public_field_definition);

    check_bigint_key(context, tree, outcome, node);

    const key = scan.member_key_node(tree, node) orelse return;
    const limit = tree.at(node).token_end;

    const first = scan.significant_next(context, .{
        .from = tree.at(key).token_end,
        .limit = limit,
    }) orelse return;

    if (context.raw[first] == .question) {
        const second = scan.significant_next(context, .{
            .from = first + 1,
            .limit = limit,
        }) orelse return;

        if (context.raw[second] == .bang) {
            scan.record_early(context, tree, outcome, .invalid_class_member, second);
        }

        return;
    }

    if (context.raw[first] != .bang) return;

    check_field_definite_assignment(context, tree, outcome, .{
        .bang_position = first,
        .key = key,
        .node = node,
    });
}

fn check_field_definite_assignment(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    options: struct { bang_position: u32, key: u32, node: u32 },
) void {
    assert(options.node < tree.count());
    assert(options.key < tree.count());
    assert(context.raw[options.bang_position] == .bang);

    if (!scan.has_child_kind(tree, options.node, .type_annotation)) {
        scan.record_early(context, tree, outcome, .invalid_class_member, options.bang_position);

        return;
    }

    if (field_has_initializer(context, tree, .{ .key = options.key, .node = options.node })) {
        scan.record_semantic(context, tree, outcome, .invalid_class_member, options.bang_position);

        return;
    }

    if (scan.in_ambient_context(context, tree, options.node)) {
        scan.record_early(context, tree, outcome, .invalid_class_member, options.bang_position);

        return;
    }

    const start = scan.member_modifiers_start(tree, options.node);
    const key_start = tree.at(options.key).token_start;

    const has_no_value = scan.word_in_range(
        context,
        .{ .end = key_start, .start = start },
        "abstract",
    ) != null or
        scan.word_in_range(context, .{ .end = key_start, .start = start }, "declare") != null;

    const is_static = scan.token_in_range(
        context,
        .{ .end = key_start, .start = start },
        .static_keyword,
    ) != null;

    if (has_no_value) {
        scan.record_early(context, tree, outcome, .invalid_class_member, options.bang_position);
    } else if (is_static) {
        scan.record_semantic(context, tree, outcome, .invalid_class_member, options.bang_position);
    } else {}
}

fn field_has_initializer(
    context: *const Context,
    tree: *const Tree,
    options: struct { key: u32, node: u32 },
) bool {
    assert(options.node < tree.count());
    assert(options.key < tree.count());

    const last = scan.child_last(tree, options.node) orelse return false;
    if (last == options.key) return false;
    if (tree.kind_at(last) == .type_annotation) return false;

    const previous = scan.significant_previous(context, .{
        .floor = tree.at(options.key).token_end,
        .from = tree.at(last).token_start,
    }) orelse return false;

    return context.raw[previous] == .equal;
}

fn check_bigint_key(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(context.dialect.typed());

    const key = scan.member_key_node(tree, node) orelse return;
    if (tree.kind_at(key) != .number_node) return;

    if (scan.is_bigint_literal(context.node_text(tree, key))) {
        scan.record_semantic(context, tree, outcome, .invalid_property, tree.at(key).token_start);
    }
}

fn check_pair_bigint_key(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .pair);

    const parent = tree.parent_of(node) orelse return;
    if (tree.kind_at(parent) != .object) return;

    const key = tree.child_first_of(node) orelse return;
    if (tree.kind_at(key) != .number_node) return;

    if (scan.is_bigint_literal(context.node_text(tree, key))) {
        scan.record_semantic(context, tree, outcome, .invalid_property, tree.at(key).token_start);
    }
}

fn check_method_member(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(context.dialect.typed());

    const accumulator = scan.accessor_kind(context, tree, node);

    if (accumulator != .none) {
        check_accessor_member(context, tree, outcome, node, accumulator);

        return;
    }

    if (scan.is_constructor_member(context, tree, node)) {
        check_constructor_member(context, tree, outcome, node);
    }
}

fn check_accessor_member(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    accumulator: scan.AccessorKind,
) void {
    assert(node < tree.count());
    assert(accumulator == .get or accumulator == .set);

    check_member_no_question(context, tree, outcome, node);

    if (scan.child_of_kind(tree, node, .type_parameters)) |types| {
        scan.record_early(
            context,
            tree,
            outcome,
            .invalid_class_member,
            tree.at(types).token_start,
        );
    }

    const parent = tree.parent_of(node) orelse return;

    const class_signature = tree.kind_at(node) == .method_signature and
        tree.kind_at(parent) == .class_body;

    if (class_signature) {
        if (!scan.in_ambient_context(context, tree, node)) {
            const start = tree.at(node).token_start;

            scan.record_early(context, tree, outcome, .invalid_class_member, start);
        }
    }

    const parameters = scan.child_of_kind(tree, node, .formal_parameters) orelse return;

    if (accumulator == .get) {
        if (tree.child_first_of(parameters) != null) {
            const start = tree.at(parameters).token_start;

            scan.record_early(context, tree, outcome, .invalid_parameter, start);
        }

        return;
    }

    check_setter_rules(context, tree, outcome, .{ .node = node, .parameters = parameters });
}

fn check_setter_rules(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    options: struct { node: u32, parameters: u32 },
) void {
    assert(options.node < tree.count());
    assert(tree.kind_at(options.parameters) == .formal_parameters);

    if (return_annotation_node(tree, options.node)) |returned| {
        scan.record_early(
            context,
            tree,
            outcome,
            .invalid_class_member,
            tree.at(returned).token_start,
        );
    }

    const first = tree.child_first_of(options.parameters);
    const wrong_count = first == null or tree.sibling_next_of(first.?) != null;

    if (wrong_count) {
        scan.record_early(
            context,
            tree,
            outcome,
            .invalid_parameter,
            tree.at(options.parameters).token_start,
        );
    } else {
        const parameter = first.?;

        if (tree.kind_at(parameter) == .optional_parameter) {
            const start = tree.at(parameter).token_start;

            scan.record_early(context, tree, outcome, .invalid_parameter, start);
        }

        if (parameter_has_initializer(context, tree, parameter)) {
            const start = tree.at(parameter).token_start;

            scan.record_early(context, tree, outcome, .invalid_parameter, start);
        }

        if (parameter_pattern_node(tree, parameter)) |pat| {
            if (tree.kind_at(pat) == .rest_pattern) {
                const start = tree.at(pat).token_start;

                scan.record_early(context, tree, outcome, .invalid_parameter, start);
            }
        }
    }

    if (scan.child_of_kind(tree, options.node, .statement_block)) |body| {
        check_setter_return_value(context, tree, outcome, body);
    }
}

fn check_setter_return_value(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    body: u32,
) void {
    assert(body < tree.count());
    assert(tree.kind_at(body) == .statement_block);

    var current = tree.child_first_of(body) orelse return;

    for (0..tree.count()) |_| {
        const kind = tree.kind_at(current);

        const return_with_value = kind == .return_statement and
            tree.child_first_of(current) != null;

        if (return_with_value) {
            const start = tree.at(current).token_start;

            scan.record_semantic(context, tree, outcome, .invalid_return, start);
        }

        const descend = !is_function_boundary(kind);
        const child = if (descend) tree.child_first_of(current) else null;

        if (child) |next| {
            current = next;

            continue;
        }

        current = next_within_subtree(tree, .{ .root = body, .start = current }) orelse return;
    }
}

fn is_function_boundary(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .abstract_class_declaration,
        .arrow_function,
        .class,
        .class_declaration,
        .class_static_block,
        .function_declaration,
        .function_expression,
        .generator_function,
        .generator_function_declaration,
        .method_definition,
        => true,
        else => false,
    };
}

fn next_within_subtree(tree: *const Tree, bounds: struct { root: u32, start: u32 }) ?u32 {
    assert(bounds.start < tree.count());
    assert(bounds.root < bounds.start);

    var held = bounds.start;

    for (0..tree.count()) |_| {
        if (tree.sibling_next_of(held)) |sibling| return sibling;

        const parent = tree.parent_of(held) orelse return null;
        if (parent == bounds.root) return null;

        held = parent;
    }

    return null;
}

fn check_constructor_member(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(context.dialect.typed());

    const key = scan.member_key_node(tree, node) orelse return;
    const is_ident = tree.kind_at(key) == .property_identifier;

    if (is_ident) {
        if (!std.mem.eql(u8, context.node_text(tree, key), "constructor")) {
            const key_start = tree.at(key).token_start;

            scan.record_early(context, tree, outcome, .invalid_class_member, key_start);
        }

        check_member_no_question(context, tree, outcome, node);

        if (scan.child_of_kind(tree, node, .type_parameters)) |types| {
            const start = tree.at(types).token_start;

            scan.record_early(context, tree, outcome, .invalid_class_member, start);
        }
    }

    if (return_annotation_node(tree, node)) |returned| {
        const annotated = tree.child_first_of(returned) orelse returned;
        const start = tree.at(annotated).token_start;

        scan.record_early(context, tree, outcome, .invalid_class_member, start);
    }
}

fn check_member_no_question(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(context.dialect.typed());

    const key = scan.member_key_node(tree, node) orelse return;
    const parameters = scan.child_of_kind(tree, node, .formal_parameters) orelse return;

    const after = scan.significant_next(context, .{
        .from = tree.at(key).token_end,
        .limit = tree.at(parameters).token_start,
    }) orelse return;

    if (context.raw[after] == .question) {
        scan.record_early(context, tree, outcome, .invalid_class_member, after);
    }
}

fn return_annotation_node(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(tree.kind_at(node).is_node());

    if (scan.child_of_kind(tree, node, .type_annotation)) |ann| return ann;
    if (scan.child_of_kind(tree, node, .type_predicate_annotation)) |pred| return pred;
    return scan.child_of_kind(tree, node, .asserts_annotation);
}

fn check_formal_parameters(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    parameters: u32,
) void {
    assert(parameters < tree.count());
    assert(tree.kind_at(parameters) == .formal_parameters);

    const owner = tree.parent_of(parameters) orelse return;
    const pctx = classify_parameter_owner(context, tree, owner);
    var seen_optional = false;
    var index: u32 = 0;
    var last: ?u32 = null;
    var child = tree.child_first_of(parameters);

    for (0..tree.count()) |_| {
        const held = child orelse break;
        const kind = tree.kind_at(held);
        const is_parameter = kind == .required_parameter or kind == .optional_parameter;

        if (is_parameter) {
            check_single_parameter(
                context,
                tree,
                outcome,
                pctx,
                .{ .index = index, .parameter = held },
                &seen_optional,
            );

            index += 1;
        }

        last = held;
        child = tree.sibling_next_of(held);
    }

    if (last) |parameter| {
        const item: nodes.ListItem = .{ .child = parameter, .container = parameters };

        check_rest_comma(context, tree, outcome, item);
    }
}

fn check_rest_comma(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    item: nodes.ListItem,
) void {
    assert(item.child < tree.count());
    assert(tree.kind_at(item.container) == .formal_parameters);

    const start = tree.at(item.child).token_start;
    const pattern = parameter_pattern_node(tree, item.child) orelse item.child;
    const is_rest = context.raw[start] == .dot_dot_dot or tree.kind_at(pattern) == .rest_pattern;
    if (!is_rest) return;

    const comma = nodes.comma_after(context, tree, item) orelse return;
    if (scan.in_ambient_context(context, tree, item.container)) return;

    scan.record_early(context, tree, outcome, .rest_must_be_last, comma);
}

fn classify_parameter_owner(context: *const Context, tree: *const Tree, owner: u32) ParamContext {
    assert(owner < tree.count());
    assert(context.dialect.typed());

    return switch (tree.kind_at(owner)) {
        .arrow_function => .arrow,
        .function_declaration,
        .function_expression,
        .generator_function,
        .generator_function_declaration,
        => if (scan.in_ambient_context(context, tree, owner)) .signature else .implementation,
        .method_definition => blk: {
            const accumulator = scan.accessor_kind(context, tree, owner);
            if (accumulator == .get) break :blk .accessor_get;
            if (accumulator == .set) break :blk .accessor_set;
            if (scan.in_ambient_context(context, tree, owner)) break :blk .signature;

            if (scan.is_constructor_member(context, tree, owner)) {
                break :blk .constructor_implementation;
            }

            break :blk .implementation;
        },
        .method_signature, .abstract_method_signature => blk: {
            const accumulator = scan.accessor_kind(context, tree, owner);
            if (accumulator == .get) break :blk .accessor_get;
            if (accumulator == .set) break :blk .accessor_set;
            if (scan.is_constructor_member(context, tree, owner)) break :blk .constructor_signature;
            break :blk .signature;
        },
        .construct_signature, .constructor_type => .constructor_signature,
        else => .signature,
    };
}

fn check_single_parameter(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    pctx: ParamContext,
    site: ParameterSite,
    seen_optional: *bool,
) void {
    assert(site.parameter < tree.count());
    assert(tree.kind_at(site.parameter) == .required_parameter or
        tree.kind_at(site.parameter) == .optional_parameter);

    const start = tree.at(site.parameter).token_start;
    const pattern = parameter_pattern_node(tree, site.parameter) orelse return;
    const pat_kind = tree.kind_at(pattern);

    if (!is_valid_parameter_pattern(pat_kind)) {
        scan.record_early(context, tree, outcome, .invalid_parameter, tree.at(pattern).token_start);

        return;
    }

    const flags: ParamFlags = .{
        .is_optional = tree.kind_at(site.parameter) == .optional_parameter,
        .has_init = parameter_has_initializer(context, tree, site.parameter),
        .is_rest = pat_kind == .rest_pattern,
        .is_pat = pat_kind == .array_pattern or pat_kind == .object_pattern,
        .has_property_modifier = parameter_has_property_modifier(context, tree, site.parameter),
    };

    if (pat_kind == .this) return check_this_parameter(context, tree, outcome, pctx, site, flags);

    const option_with_init = flags.is_optional and flags.has_init;

    if (option_with_init) {
        scan.record_early(context, tree, outcome, .invalid_parameter, start);
    }

    const bad_rest = flags.is_rest and (flags.is_optional or flags.has_init);

    if (bad_rest) {
        scan.record_early(context, tree, outcome, .invalid_parameter, start);
    }

    const request_after_option = seen_optional.* and !flags.is_optional and !flags.has_init and
        !flags.is_rest;

    if (request_after_option) {
        scan.record_semantic(context, tree, outcome, .invalid_parameter, start);
    }

    if (flags.is_optional) seen_optional.* = true;

    check_parameter_context_rules(
        context,
        tree,
        outcome,
        .{ .parameter = site.parameter, .pattern = pattern },
        pctx,
        flags,
    );
}

fn check_this_parameter(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    pctx: ParamContext,
    site: ParameterSite,
    flags: ParamFlags,
) void {
    assert(site.parameter < tree.count());
    assert(context.dialect.typed());

    const start = tree.at(site.parameter).token_start;
    const has_decrement = scan.has_child_kind(tree, site.parameter, .decorator);

    const forbidden_owner = pctx == .arrow or
        pctx == .constructor_implementation or
        pctx == .constructor_signature or
        pctx == .accessor_get or
        pctx == .accessor_set;

    const bad = site.index != 0 or
        forbidden_owner or
        flags.is_optional or
        flags.has_init or
        flags.has_property_modifier or
        has_decrement;

    if (bad) scan.record_early(context, tree, outcome, .invalid_parameter, start);
}

fn check_parameter_context_rules(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    options: struct { parameter: u32, pattern: u32 },
    pctx: ParamContext,
    flags: ParamFlags,
) void {
    assert(options.parameter < tree.count());
    assert(options.pattern < tree.count());

    const start = tree.at(options.parameter).token_start;
    const is_signature = pctx == .signature or pctx == .constructor_signature;

    const is_implementation = pctx == .implementation or
        pctx == .constructor_implementation or
        pctx == .arrow or
        pctx == .accessor_set;

    if (flags.has_property_modifier) {
        const invalid_property_module = pctx != .constructor_implementation or flags.is_pat or
            flags.is_rest;

        const ctor_name = tree.kind_at(options.pattern) == .identifier_node and
            std.mem.eql(u8, context.node_text(tree, options.pattern), "constructor");

        const is_plain = !flags.is_pat and !flags.is_rest;
        const in_signature = pctx == .constructor_signature and is_plain;

        if (in_signature) {
            scan.record_semantic(context, tree, outcome, .invalid_parameter, start);
        } else if (invalid_property_module) {
            scan.record_early(context, tree, outcome, .invalid_parameter, start);
        } else if (ctor_name) {
            const pat_start = tree.at(options.pattern).token_start;

            scan.record_early(context, tree, outcome, .invalid_parameter, pat_start);
        } else {}
    }

    if (is_signature) {
        if (flags.has_init) {
            scan.record_semantic(context, tree, outcome, .invalid_parameter, start);
        }

        if (flags.is_pat) check_pattern_defaults(context, tree, outcome, options.pattern);
    }

    const implementation_option_pattern = is_implementation and flags.is_optional and flags.is_pat;

    if (implementation_option_pattern) {
        scan.record_semantic(context, tree, outcome, .invalid_parameter, start);
    }
}

fn is_valid_parameter_pattern(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .array_pattern,
        .identifier_node,
        .object_pattern,
        .rest_pattern,
        .this,
        .undefined,
        => true,
        else => false,
    };
}

fn check_pattern_defaults(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    pattern: u32,
) void {
    assert(pattern < tree.count());
    assert(tree.kind_at(pattern) == .array_pattern or tree.kind_at(pattern) == .object_pattern);

    var current = tree.child_first_of(pattern) orelse return;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(current).?;
        const first = tree.child_first_of(parent) == current;

        const enters = switch (tree.kind_at(current)) {
            .array_pattern, .object_pattern, .pair_pattern, .rest_pattern => true,
            .assignment_pattern, .object_assignment_pattern => blk: {
                if (default_position(tree, current)) |position| {
                    scan.record_semantic(context, tree, outcome, .invalid_parameter, position);
                }

                break :blk true;
            },
            else => false,
        };

        const bound = first or !is_default(tree.kind_at(parent));
        const descends = enters and bound;

        if (descends) {
            if (tree.child_first_of(current)) |child| {
                current = child;

                continue;
            }
        }

        current = next_within_subtree(tree, .{ .root = pattern, .start = current }) orelse return;
    }
}

fn default_position(tree: *const Tree, element: u32) ?u32 {
    assert(element < tree.count());
    assert(is_default(tree.kind_at(element)));

    const parent = tree.parent_of(element).?;
    if (tree.kind_at(parent) != .pair_pattern) return tree.at(element).token_start;

    const target = tree.child_first_of(element) orelse return null;

    return switch (tree.kind_at(target)) {
        .identifier_node, .undefined => null,
        else => tree.at(parent).token_start,
    };
}

fn is_default(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .program);

    return kind == .assignment_pattern or kind == .object_assignment_pattern;
}

pub fn parameter_pattern_node(tree: *const Tree, parameter: u32) ?u32 {
    assert(parameter < tree.count());
    assert(tree.kind_at(parameter) == .required_parameter or
        tree.kind_at(parameter) == .optional_parameter);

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

pub fn parameter_has_property_modifier(
    context: *const Context,
    tree: *const Tree,
    parameter: u32,
) bool {
    assert(parameter < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (scan.has_child_kind(tree, parameter, .accessibility_modifier)) return true;
    if (scan.has_child_kind(tree, parameter, .override_modifier)) return true;

    var modifiers: scan.ModifierTokens = .init(tree, parameter);

    for (0..context.tokens.len) |_| {
        const position = modifiers.next(tree) orelse return false;
        if (context.raw[position] != .identifier) continue;
        if (std.mem.eql(u8, context.token_text(position), "readonly")) return true;
    }

    return false;
}

fn parameter_has_initializer(context: *const Context, tree: *const Tree, parameter: u32) bool {
    assert(parameter < tree.count());
    assert(context.tokens.len == context.raw.len);

    const pattern = parameter_pattern_node(tree, parameter) orelse return false;
    const last = scan.child_last(tree, parameter) orelse return false;
    if (last == pattern) return false;
    if (tree.kind_at(last) == .type_annotation) return false;

    const previous = scan.significant_previous(context, .{
        .floor = tree.at(pattern).token_end,
        .from = tree.at(last).token_start,
    }) orelse return false;

    return context.raw[previous] == .equal;
}

fn check_class_heritage(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .class_heritage);

    var seen_extends = false;
    var seen_implements = false;
    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse break;
        const kind = tree.kind_at(held);

        if (kind == .extends_clause) {
            const invalid_extends = seen_extends or seen_implements;

            if (invalid_extends) {
                const start = tree.at(held).token_start;

                scan.record_early(context, tree, outcome, .invalid_declaration, start);
            }

            seen_extends = true;

            check_extends_single_item(context, tree, outcome, held);
        } else if (kind == .implements_clause) {
            if (seen_implements) {
                const start = tree.at(held).token_start;

                scan.record_early(context, tree, outcome, .invalid_declaration, start);
            }

            seen_implements = true;
        } else {}

        child = tree.sibling_next_of(held);
    }
}

fn check_extends_single_item(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    clause: u32,
) void {
    assert(clause < tree.count());
    assert(tree.kind_at(clause) == .extends_clause);

    var child = tree.child_first_of(clause) orelse {
        const start = tree.at(clause).token_start;

        scan.record_early(context, tree, outcome, .invalid_declaration, start);

        return;
    };

    for (0..tree.count()) |_| {
        const next = tree.sibling_next_of(child) orelse break;

        if (scan.token_in_range(
            context,
            .{ .end = tree.at(next).token_start, .start = tree.at(child).token_end },
            .comma,
        )) |comma| {
            scan.record_early(context, tree, outcome, .invalid_declaration, comma);
        }

        child = next;
    }
}

fn check_heritage_type_items(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    clause: u32,
) void {
    assert(clause < tree.count());
    assert(tree.kind_at(clause) == .implements_clause or
        tree.kind_at(clause) == .extends_type_clause);

    var child = tree.child_first_of(clause) orelse {
        scan.record_early(context, tree, outcome, .invalid_type, tree.at(clause).token_start);

        return;
    };

    for (0..tree.count()) |_| {
        if (!is_valid_heritage_type(context, tree, .{ .clause = clause, .item = child })) {
            const start = tree.at(child).token_start;

            if (heritage_type_is_word(context, tree, child)) {
                scan.record_semantic(context, tree, outcome, .invalid_type, start);
            } else {
                scan.record_early(context, tree, outcome, .invalid_type, start);
            }
        }

        child = tree.sibling_next_of(child) orelse break;
    }
}

fn heritage_type_is_word(context: *const Context, tree: *const Tree, item: u32) bool {
    assert(item < tree.count());
    assert(context.dialect.typed());

    const span = tree.at(item);
    if (span.token_end != span.token_start + 1) return false;

    const text = context.token_text(span.token_start);
    if (!std.ascii.isAlphabetic(text[0])) return false;
    if (std.mem.eql(u8, text, "implements")) return false;
    return !std.mem.eql(u8, text, "void");
}

fn is_valid_heritage_type(
    context: *const Context,
    tree: *const Tree,
    options: struct { clause: u32, item: u32 },
) bool {
    assert(options.clause < tree.count());
    assert(options.item < tree.count());
    assert(context.dialect.typed());

    return switch (tree.kind_at(options.item)) {
        .type_identifier => heritage_type_ident_valid(context, tree, .{
            .clause = options.clause,
            .item = options.item,
        }),
        .nested_type_identifier => true,
        .predefined_type => false,
        .generic_type => blk: {
            const target = tree.child_first_of(options.item) orelse break :blk false;
            const kind = tree.kind_at(target);
            if (kind == .nested_type_identifier) break :blk true;
            if (kind != .type_identifier) break :blk false;
            break :blk !std.mem.eql(u8, context.node_text(tree, target), "implements");
        },
        else => false,
    };
}

fn heritage_type_ident_valid(
    context: *const Context,
    tree: *const Tree,
    options: struct { clause: u32, item: u32 },
) bool {
    assert(options.clause < tree.count());
    assert(options.item < tree.count());

    const text = context.node_text(tree, options.item);
    if (scan.is_predefined_name(text)) return false;
    if (!std.mem.eql(u8, text, "implements")) return true;
    if (tree.kind_at(options.clause) != .extends_type_clause) return false;
    return tree.sibling_next_of(options.item) != null;
}

fn check_type_only_import(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .import_statement);

    const span = tree.at(node);
    const clause = scan.child_of_kind(tree, node, .import_clause);
    const request = scan.child_of_kind(tree, node, .import_require_clause);
    const head_end = if (clause) |clause_node|
        tree.at(clause_node).token_start
    else if (request) |require_clause|
        tree.at(require_clause).token_start
    else
        return;

    const type_start = scan.word_in_range(
        context,
        .{ .end = head_end, .start = @min(span.token_start + 1, head_end) },
        "type",
    ) orelse return;

    if (scan.child_of_kind(tree, node, .import_attribute)) |attribute| {
        if (!is_valid_type_import_attribute(context, tree, attribute)) {
            const start = tree.at(attribute).token_start;

            scan.record_semantic(context, tree, outcome, .invalid_import, start);
        }
    }

    const held_clause = clause orelse return;
    const clause_span = tree.at(held_clause);

    const token_first = scan.significant_next(context, .{
        .from = clause_span.token_start,
        .limit = clause_span.token_end,
    });

    if (token_first) |position| {
        const deferred = context.raw[position] != .star and
            std.mem.eql(u8, context.token_text(position), "defer") and
            scan.has_child_kind(tree, held_clause, .namespace_import) and
            !scan.has_child_kind(tree, held_clause, .identifier_node);

        if (deferred) {
            scan.record_early(context, tree, outcome, .invalid_import, position);
        }
    }

    const has_default = scan.has_child_kind(tree, held_clause, .identifier_node);
    const has_named = scan.has_child_kind(tree, held_clause, .named_imports);
    const has_ns = scan.has_child_kind(tree, held_clause, .namespace_import);
    const mixed_clause = has_default and (has_named or has_ns);

    if (mixed_clause) scan.record_early(context, tree, outcome, .invalid_import, type_start);

    if (scan.child_of_kind(tree, held_clause, .named_imports)) |named| {
        check_specifiers_no_type(context, tree, outcome, named, .import_specifier);
    }
}

fn check_type_only_export(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .export_statement);

    const span = tree.at(node);
    if (span.token_start >= span.token_end) return;

    const second = scan.significant_next(context, .{
        .from = span.token_start + 1,
        .limit = span.token_end,
    }) orelse return;

    if (!std.mem.eql(u8, context.token_text(second), "type")) return;

    const third = scan.significant_next(context, .{
        .from = second + 1,
        .limit = span.token_end,
    }) orelse return;

    const is_type_export = context.raw[third] == .brace_open or context.raw[third] == .star;
    if (!is_type_export) return;

    if (scan.child_of_kind(tree, node, .import_attribute)) |attribute| {
        if (!is_valid_type_import_attribute(context, tree, attribute)) {
            const start = tree.at(attribute).token_start;

            scan.record_semantic(context, tree, outcome, .invalid_export, start);
        }
    }

    if (scan.child_of_kind(tree, node, .export_clause)) |clause| {
        check_specifiers_no_type(context, tree, outcome, clause, .export_specifier);
    }
}

fn is_valid_type_import_attribute(context: *const Context, tree: *const Tree, attribute: u32) bool {
    assert(attribute < tree.count());
    assert(tree.kind_at(attribute) == .import_attribute);

    const object = scan.child_of_kind(tree, attribute, .object) orelse return false;
    const entry = tree.child_first_of(object) orelse return false;
    if (tree.sibling_next_of(entry) != null) return false;
    if (tree.kind_at(entry) != .pair) return false;

    const key = tree.child_first_of(entry) orelse return false;
    const value = tree.sibling_next_of(key) orelse return false;
    if (tree.kind_at(key) != .string_node) return false;
    if (tree.kind_at(value) != .string_node) return false;

    const key_text = scan.unquote_string(context.node_text(tree, key));
    if (!std.mem.eql(u8, key_text, "resolution-mode")) return false;

    const value_text = scan.unquote_string(context.node_text(tree, value));
    return std.mem.eql(u8, value_text, "import") or std.mem.eql(u8, value_text, "require");
}

fn check_specifiers_no_type(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    list: u32,
    specification_kind: Kind,
) void {
    assert(list < tree.count());
    assert(specification_kind == .import_specifier or specification_kind == .export_specifier);

    var child = tree.child_first_of(list);

    for (0..tree.count()) |_| {
        const held = child orelse break;

        if (tree.kind_at(held) == specification_kind) {
            if (tree.child_first_of(held)) |name| {
                const start = tree.at(held).token_start;
                const name_start = tree.at(name).token_start;

                if (scan.word_in_range(
                    context,
                    .{ .end = name_start, .start = start },
                    "type",
                )) |position| {
                    const kind: Diagnostic.Kind = if (specification_kind == .import_specifier)
                        .invalid_import
                    else
                        .invalid_export;

                    scan.record_semantic(context, tree, outcome, kind, position);
                }
            }
        }

        child = tree.sibling_next_of(held);
    }
}

fn check_import_alias(
    table: *const Table,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    const context = table.context;

    assert(node < tree.count());
    assert(tree.kind_at(node) == .import_alias);

    const alias_name = tree.child_first_of(node) orelse return;
    const target = tree.sibling_next_of(alias_name) orelse return;
    const head = tree.at(node).token_start;

    if (scan.word_in_range(
        context,
        .{ .end = tree.at(alias_name).token_start, .start = head },
        "type",
    ) != null) {
        const start = statement_start(tree, node);

        scan.record_semantic(context, tree, outcome, .invalid_import, start);
    }

    if (tree.kind_at(target) == .generic_type) {
        scan.record_early(context, tree, outcome, .invalid_import, tree.at(target).token_start);
    }

    if (table.exhausted) return;
    if (!scan.is_predefined_name(context.node_text(tree, alias_name))) return;

    if (entities.find(table, .{ .meaning = flag.types, .root = target }) != null) {
        const start = tree.at(alias_name).token_start;

        scan.record_semantic(context, tree, outcome, .invalid_import, start);
    }
}

fn statement_start(tree: *const Tree, node: u32) u32 {
    assert(node < tree.count());
    assert(tree.kind_at(node).is_node());

    const parent = tree.parent_of(node) orelse return tree.at(node).token_start;
    const modified = if (tree.kind_at(parent) == .export_statement) parent else node;

    return tree.at(modified).token_start;
}

fn child_non_decorator_first(tree: *const Tree, parent: u32) ?u32 {
    assert(parent < tree.count());
    assert(tree.kind_at(parent).is_node());

    var child = tree.child_first_of(parent);

    for (0..tree.count()) |_| {
        const held = child orelse return null;
        if (tree.kind_at(held) != .decorator) return held;

        child = tree.sibling_next_of(held);
    }

    return null;
}

fn check_declared_name(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    name_kind: Kind,
) void {
    assert(node < tree.count());
    assert(name_kind == .type_identifier or name_kind == .identifier_node);

    const name = scan.child_of_kind(tree, node, name_kind) orelse return;

    if (scan.is_predefined_name(context.node_text(tree, name))) {
        const start = tree.at(name).token_start;

        scan.record_semantic(context, tree, outcome, .invalid_identifier, start);
    }
}

fn check_catch_clause(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .catch_clause);

    const ann = scan.child_of_kind(tree, node, .type_annotation) orelse return;
    const inner = tree.child_first_of(ann) orelse return;

    const caught = classify_catch_type(context, tree, inner) orelse
        return nodes.record_exhausted(outcome);

    if (caught == .other) {
        scan.record_early(context, tree, outcome, .invalid_type, tree.at(inner).token_start);
    }
}

fn classify_catch_type(context: *const Context, tree: *const Tree, root: u32) ?CatchType {
    const scratch = context.scratch;
    const mark = scratch.used;
    defer scratch.release(mark);

    assert(root < tree.count());
    assert(context.dialect.typed());

    var last: ?CatchType = null;
    var node = root;
    var top: u32 = Scratch.offset_none;

    for (0..tree.count() * 3 + 1) |_| {
        if (last) |held| {
            if (top == Scratch.offset_none) return held;

            const frame = scratch.at(CatchFrame, top);

            if (frame.left) |left| {
                last = combine_catch_type(!frame.intersects, &.{ .left = left, .right = held });
                scratch.release(top);
                top = frame.previous;
            } else {
                frame.left = held;
                last = null;
                node = frame.right;
            }

            continue;
        }

        node = scan.unwrap_type_parens(tree, node);

        switch (tree.kind_at(node)) {
            .intersection_type, .union_type => {
                const left = tree.child_first_of(node) orelse {
                    last = .unresolved;

                    continue;
                };

                const intersects = tree.kind_at(node) == .intersection_type;

                node = left;

                top = scratch.create(CatchFrame, .{
                    .intersects = intersects,
                    .left = null,
                    .previous = top,
                    .right = tree.sibling_next_of(left) orelse continue,
                }) orelse return null;
            },
            else => last = catch_leaf_type(context, tree, node),
        }
    }

    unreachable;
}

fn combine_catch_type(
    is_union: bool,
    pair: *const struct { left: CatchType, right: CatchType },
) CatchType {
    assert(@backingInt(pair.left) <= @backingInt(CatchType.other));
    assert(@backingInt(pair.right) <= @backingInt(CatchType.other));

    if (pair.left == .any) return .any;
    if (pair.right == .any) return .any;

    if (is_union) {
        if (pair.left == .unknown) return .unknown;
        if (pair.right == .unknown) return .unknown;
        if (pair.left == .unresolved) return .unresolved;
        if (pair.right == .unresolved) return .unresolved;

        return .other;
    }

    if (pair.left == .unresolved) return .unresolved;
    if (pair.right == .unresolved) return .unresolved;
    if (pair.left == .unknown) {
        if (pair.right == .unknown) return .unknown;
    }

    return .other;
}

fn catch_leaf_type(context: *const Context, tree: *const Tree, node: u32) CatchType {
    assert(node < tree.count());
    assert(context.dialect.typed());

    return switch (tree.kind_at(node)) {
        .predefined_type => blk: {
            const span = tree.at(node);
            if (span.token_start >= span.token_end) break :blk .other;

            const text = context.token_text(span.token_start);
            if (std.mem.eql(u8, text, "any")) break :blk .any;
            if (std.mem.eql(u8, text, "unknown")) break :blk .unknown;

            break :blk .other;
        },
        .type_identifier => if (std.mem.eql(u8, context.node_text(tree, node), "bigint"))
            .other
        else
            .unresolved,
        .literal_type,
        .template_literal_type,
        .array_type,
        .tuple_type,
        .object_type,
        .function_type,
        .constructor_type,
        .readonly_type,
        .this_type,
        .type_predicate,
        .asserts,
        => .other,
        else => .unresolved,
    };
}

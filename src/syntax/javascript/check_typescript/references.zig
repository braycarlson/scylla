const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Diagnostic = @import("../../diagnostic.zig").Diagnostic;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const entities = @import("entities.zig");
const globals = @import("globals.zig");
const names = @import("names.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const parameters = @import("parameters.zig");
const resolve = @import("resolve.zig");
const scan = @import("scan.zig");
const surroundings = @import("surroundings.zig");
const symbols = @import("symbols.zig");
const Declaration = symbols.Declaration;
const Surroundings = surroundings.Surroundings;
const Table = symbols.Table;
const Tree = TreeType(Kind);
const flag = symbols.flag;

pub const Role = enum {
    alias_target,
    default,
    namespace,
    none,
    query,
    type,
    value,
};

const climbed_kinds = [_]Kind{
    .abstract_class_declaration,
    .array_pattern,
    .class,
    .class_declaration,
    .class_static_block,
    .computed_property_name,
    .decorator,
    .interface_declaration,
    .object_pattern,
    .object_type,
    .public_field_definition,
    .type_alias_declaration,
};

comptime {
    for (climbed_kinds) |kind| assert(kind.is_boundary());
}

const Checker = struct {
    context: *const Context,
    outcome: *Structure,
    table: *const Table,
    tree: *Tree,

    fn check_alias_target(checker: *const Checker, node: u32) void {
        const table = checker.table;

        assert(node < checker.tree.count());
        assert(!table.exhausted);

        const alias = scan_alias(checker.tree, node) orelse return;
        if (alias_is_type_only(checker.context, checker.tree, alias)) return;

        const found = switch (resolve.resolve(table, .{
            .meaning = flag.namespace | flag.value,
            .node = node,
        })) {
            .found => |held| held,
            .none, .refused, .reserved => return,
        };

        const declaration = table.declaration_of(.{
            .flags = flag.alias,
            .symbol = found.symbol,
        }) orelse return;

        if (declared_type_only(checker.context, checker.tree, declaration)) {
            checker.report(.invalid_import, node);
        }
    }

    fn check_namespace(checker: *const Checker, node: u32) void {
        const table = checker.table;

        assert(node < checker.tree.count());
        assert(!table.exhausted);

        if (resolve.resolve(table, .{ .meaning = flag.namespace, .node = node }) != .none) return;
        if (globals.is_namespace(checker.context.node_text(checker.tree, node))) return;

        const found = switch (resolve.resolve(table, .{ .meaning = flag.types, .node = node })) {
            .found => |held| held,
            .none, .refused, .reserved => return,
        };

        if (table.symbol_at(found.symbol).flags & flag.alias != 0) return;

        checker.report(.invalid_type, node);
    }

    fn check_type(checker: *const Checker, node: u32) void {
        const table = checker.table;

        assert(node < checker.tree.count());
        assert(!table.exhausted);

        const text = checker.context.node_text(checker.tree, node);
        if (scan.is_predefined_name(text)) return;

        switch (resolve.resolve(table, .{ .meaning = flag.types, .node = node })) {
            .found => |held| {
                const flags = flag.type_parameter;

                const declaration = table.declaration_of(.{
                    .flags = flags,
                    .symbol = held.symbol,
                }) orelse return;

                if (!parameters.default_reads_ahead(table, .{
                    .node = node,
                    .parameter = declaration.node,
                })) return;

                return checker.report(.invalid_type, node);
            },
            .none => {},
            .refused => return checker.report(.invalid_type, node),
            .reserved => return,
        }

        if (globals.may_be_type(text)) return;

        const wanted = flag.module | flag.value;

        const found = switch (resolve.resolve(table, .{ .meaning = wanted, .node = node })) {
            .found => |held| held,
            .none, .refused, .reserved => return,
        };

        if (table.symbol_at(found.symbol).flags & flag.alias != 0) return;

        checker.report(.invalid_type, node);
    }

    fn check_value(checker: *const Checker, node: u32, role: Role) void {
        const table = checker.table;

        assert(node < checker.tree.count());
        assert(role == .default or role == .query or role == .value);

        const found = switch (resolve.resolve(table, .{ .meaning = flag.value, .node = node })) {
            .found => |held| held,
            .none => {
                if (role != .default) checker.check_missing(node, role);

                return;
            },
            .refused, .reserved => return,
        };

        if (role == .query) return;

        const symbol = table.symbol_at(found.symbol);

        if (symbol.flags & flag.value == 0) {
            if (role == .default) return;

            const alias = table.declaration_of(.{ .flags = flag.alias, .symbol = found.symbol }).?;

            checker.check_alias(node, alias);
        } else {
            checker.check_dead_zone(.{ .node = node, .symbol = found.symbol });
            checker.check_parameter(node, found);
        }

        if (is_written(checker.context, checker.tree, node)) {
            if (checker.refuses_write(found.symbol)) {
                checker.report(.invalid_assignment_target, node);
            }
        } else {
            checker.check_target(.{ .node = node, .symbol = found.symbol });
        }
    }

    fn check_alias(checker: *const Checker, node: u32, declaration: *const Declaration) void {
        const context = checker.context;
        const tree = checker.tree;

        assert(declaration.flags == flag.alias);
        assert(node < tree.count());

        if (!declared_type_only(context, tree, declaration)) return;
        if (scan.in_ambient_context(context, tree, node)) return;
        if (names_a_shape_member(context, tree, node)) return;

        checker.report(.invalid_import, node);
    }

    fn check_missing(checker: *const Checker, node: u32, role: Role) void {
        const table = checker.table;

        assert(role == .query or role == .value);
        assert(node < checker.tree.count());

        const wanted = flag.module_empty | flag.shape;

        const found = switch (resolve.resolve(table, .{ .meaning = wanted, .node = node })) {
            .found => |held| held,
            .none, .refused, .reserved => return,
        };

        const flags = table.symbol_at(found.symbol).flags;
        if (flags & (flag.alias | flag.value) != 0) return;
        if (globals.is_value(checker.context.node_text(checker.tree, node))) return;

        checker.report(if (role == .query) .invalid_type else .invalid_expression, node);
    }

    fn check_dead_zone(checker: *const Checker, options: struct { node: u32, symbol: u32 }) void {
        const context = checker.context;

        assert(options.symbol < context.scratch.used);

        const table = checker.table;
        const tree = checker.tree;
        const flags = table.symbol_at(options.symbol).flags;
        const zoned = flag.class | flag.enum_regular | flag.variable_block;

        assert(options.node < tree.count());
        assert(flags & flag.value != 0);

        if (flags & zoned == 0) return;
        if (flags & (flag.class | flag.function) == flag.class | flag.function) return;

        const wanted = flag.class | flag.enumeration | flag.variable_block;
        const declaration = table.declaration_of(.{ .flags = wanted, .symbol = options.symbol }).?;

        if (declaration.flags == flag.enum_const) {
            if (flags & flag.variable_block == 0) return;
        }

        if (scan.in_ambient_context(context, tree, declaration.node)) return;

        const usage: Usage = .{
            .context = context,
            .declaration = declaration,
            .node = options.node,
            .table = table,
            .tree = tree,
        };

        if (usage.follows_declaration()) return;

        checker.report(.invalid_identifier, options.node);
    }

    fn check_parameter(checker: *const Checker, node: u32, found: resolve.Found) void {
        const table = checker.table;
        const tree = checker.tree;

        assert(node < tree.count());
        assert(found.symbol < checker.context.scratch.used);

        if (found.deferred) return;

        const parameter = found.parameter orelse return;
        const function = parameter_function(tree, parameter);
        const symbol = table.symbol_at(found.symbol);
        if (symbol.container.kind != .locals) return;
        if (symbol.container.owner != function) return;

        const declaration = table.declaration_of(.{
            .flags = flag.variable,
            .symbol = found.symbol,
        }) orelse return;

        if (element_name(tree, parameter)) |name| {
            if (names.symbols_equal(checker.context, tree, .{ name, declaration.name })) {
                if (declares_a_field(checker.context, tree, parameter)) return;

                return checker.report(.invalid_identifier, node);
            }
        }

        if (tree.at(declaration.name).token_start <= tree.at(parameter).token_start) return;

        checker.report(.invalid_identifier, node);
    }

    fn check_target(checker: *const Checker, options: struct { node: u32, symbol: u32 }) void {
        const table = checker.table;
        const tree = checker.tree;

        assert(options.node < tree.count());
        assert(options.symbol < checker.context.scratch.used);

        var held = entities.follow(table, .{
            .meaning = flag.value,
            .symbol = options.symbol,
        }) orelse return;

        var inner = options.node;

        for (0..tree.count()) |_| {
            const flags = table.symbol_at(held).flags;

            if (flags & flag.enum_const != 0) return checker.check_const_enum(inner);

            if (flags & flag.class != 0) {
                return checker.check_construct(.{ .class = held, .node = inner });
            }

            if (flags & flag.module == 0) return;

            const parent = tree.parent_of(inner) orelse return;
            if (tree.kind_at(parent) != .member_expression) return;
            if (tree.child_first_of(parent) != inner) return;

            const property = nodes.child_last_of(tree, parent).?;
            const name = names.member_name(checker.context, tree, property) orelse return;
            const wanted = flag.module | flag.value;
            const member = table.lookup(table.exports_of(held), name, wanted) orelse return;

            held = entities.follow(table, .{ .meaning = wanted, .symbol = member }) orelse return;
            inner = parent;
        }

        unreachable;
    }

    fn check_const_enum(checker: *const Checker, node: u32) void {
        const tree = checker.tree;

        assert(node < tree.count());
        assert(node > 0);

        const parent = tree.parent_of(node).?;
        const first = tree.child_first_of(parent) == node;

        switch (tree.kind_at(parent)) {
            .export_specifier, .export_statement, .import_alias => return,
            .member_expression => if (first) return,
            .subscript_expression => if (first) {
                const index = nodes.child_last_of(tree, parent).?;
                if (!is_literal_text(tree, index)) checker.report(.invalid_expression, index);

                return;
            },
            else => {},
        }

        checker.report(.invalid_expression, node);
    }

    fn check_construct(checker: *const Checker, options: struct { class: u32, node: u32 }) void {
        const tree = checker.tree;

        assert(options.node < tree.count());
        assert(checker.table.symbol_at(options.class).flags & flag.class != 0);

        const declaration = checker.table.declaration_of(.{
            .flags = flag.class,
            .symbol = options.class,
        }).?;

        if (!class_is_abstract(tree, declaration.node)) return;

        var inner = options.node;

        for (0..tree.count()) |_| {
            const parent = tree.parent_of(inner) orelse return;

            switch (tree.kind_at(parent)) {
                .new_expression => {
                    if (tree.child_first_of(parent) == inner) {
                        checker.report(.invalid_expression, parent);
                    }

                    return;
                },
                .non_null_expression, .parenthesized_expression => inner = parent,
                else => return,
            }
        }

        unreachable;
    }

    fn refuses_write(checker: *const Checker, symbol: u32) bool {
        const table = checker.table;

        assert(symbol < checker.context.scratch.used);
        assert(!table.exhausted);

        const declaration = table.declaration_of(.{
            .flags = flag.variable,
            .symbol = symbol,
        }) orelse return true;

        return declares_constant(checker.context, checker.tree, declaration);
    }

    fn report(checker: *const Checker, kind: Diagnostic.Kind, node: u32) void {
        assert(node < checker.tree.count());
        assert(checker.context.tokens.len == checker.context.raw.len);

        const start = checker.tree.at(node).token_start;

        scan.record_semantic(checker.context, checker.tree, checker.outcome, kind, start);
    }
};

const Usage = struct {
    context: *const Context,
    declaration: *const Declaration,
    node: u32,
    table: *const Table,
    tree: *const Tree,

    fn follows_declaration(usage: *const Usage) bool {
        const tree = usage.tree;

        assert(usage.node < tree.count());
        assert(usage.declaration.node < tree.count());

        const start = tree.at(usage.node).token_start;
        if (tree.at(usage.declaration.node).token_end <= start) return true;
        if (scan.in_ambient_context(usage.context, tree, usage.node)) return true;

        const around = surroundings.around(usage.table, usage.node);
        if (around.shaped) return true;

        if (usage.declaration.flags == flag.class) {
            if (usage.decorates_the_class(&around)) return true;
        }

        const element = binding_element(tree, usage.declaration.name);
        const declared = tree.at(element orelse usage.declaration.node).token_start;

        if (declared <= start) {
            return switch (usage.declaration.flags) {
                flag.class => !usage.reads_in_class(&around),
                flag.variable_block => !usage.reads_in_variable(&around),
                else => true,
            };
        }

        const parent = tree.parent_of(usage.node).?;

        if (tree.kind_at(parent) == .export_statement) {
            if (scan.is_export_assignment(usage.context, tree, parent)) return true;
        }

        return usage.runs_later(&around);
    }

    fn reads_in_class(usage: *const Usage, around: *const Surroundings) bool {
        const tree = usage.tree;
        const class = usage.declaration.node;

        assert(usage.declaration.flags == flag.class);
        assert(class < tree.count());

        var name = around.computed;

        for (0..tree.count()) |_| {
            if (name == surroundings.none) return false;
            if (name < class) return false;
            if (class_of_member(tree, tree.parent_of(name).?) == class) return true;

            name = surroundings.around_outer(usage.table, name).computed;
        }

        unreachable;
    }

    fn decorates_the_class(usage: *const Usage, around: *const Surroundings) bool {
        const tree = usage.tree;
        const class = usage.declaration.node;

        assert(usage.declaration.flags == flag.class);
        assert(usage.node < tree.count());

        const statement = tree.parent_of(class) orelse class;
        var decorator = around.decorator;

        for (0..tree.count()) |_| {
            if (decorator == surroundings.none) return false;
            if (decorator < statement) return false;
            if (decorated_class(tree, decorator) == class) return true;

            decorator = surroundings.around_outer(usage.table, decorator).decorator;
        }

        unreachable;
    }

    fn reads_in_variable(usage: *const Usage, around: *const Surroundings) bool {
        const tree = usage.tree;
        const node = usage.declaration.node;

        assert(usage.declaration.flags == flag.variable_block);
        assert(node < tree.count());

        const element = binding_element(tree, usage.declaration.name);

        if (around.element != surroundings.none) return around.element == element;

        return switch (tree.kind_at(node)) {
            .catch_clause => false,
            .for_in_statement => blk: {
                const right = scan.child_at(tree, .{
                    .node = node,
                    .target = 1,
                }) orelse break :blk false;

                break :blk usage.runs_within(around, right);
            },
            .variable_declarator => usage.runs_within(around, node),
            else => false,
        };
    }

    fn runs_within(usage: *const Usage, around: *const Surroundings, limit: u32) bool {
        const tree = usage.tree;

        assert(limit < tree.count());
        assert(usage.node < tree.count());

        if (usage.node < limit) return false;
        if (tree.at(usage.node).token_end > tree.at(limit).token_end) return false;

        return around.deferral == surroundings.none or around.deferral <= limit;
    }

    fn runs_later(usage: *const Usage, around: *const Surroundings) bool {
        const tree = usage.tree;

        assert(usage.node < tree.count());
        assert(usage.declaration.node < tree.count());

        const stop = usage.container();

        if (around.decorator != surroundings.none) return usage.climbs_later(stop);
        if (around.initializer == surroundings.none) return false;
        if (stop > usage.node) return true;
        if (tree.at(usage.node).token_end > tree.at(stop).token_end) return true;

        return around.initializer > stop;
    }

    fn climbs_later(usage: *const Usage, stop: u32) bool {
        const tree = usage.tree;

        assert(usage.node < tree.count());
        assert(stop < tree.count());

        var inner = usage.node;

        for (0..tree.count()) |_| {
            if (inner == stop) return false;

            const parent = tree.parent_of(inner) orelse return false;

            if (symbols.is_function(tree, inner)) {
                if (resolve.invoked_at_once(tree, inner) == null) return true;
            }

            if (tree.kind_at(parent) == .public_field_definition) {
                switch (tree.kind_at(inner)) {
                    .computed_property_name, .decorator => {},
                    else => {
                        const context = usage.context;
                        if (!resolve.member_is_static(context, tree, parent)) return true;
                    },
                }
            }

            if (tree.kind_at(inner) == .decorator) {
                inner = decorated_class(tree, inner) orelse parent;
            } else {
                const top = tree.rise_of(inner).top;

                inner = if (top == inner) parent else top;
            }
        }

        unreachable;
    }

    fn container(usage: *const Usage) u32 {
        const tree = usage.tree;
        const node = usage.declaration.node;

        assert(node < tree.count());
        assert(usage.declaration.flags != 0);

        return switch (tree.kind_at(node)) {
            .catch_clause, .for_in_statement => node,
            else => symbols.scope_node(tree, node, .block),
        };
    }
};

pub fn check_node(table: *const Table, tree: *Tree, outcome: *Structure, node: u32) void {
    assert(node < tree.count());
    assert(table.context.dialect.typed());

    if (table.exhausted) return;

    const checker: Checker = .{
        .context = table.context,
        .outcome = outcome,
        .table = table,
        .tree = tree,
    };

    if (tree.kind_at(node) == .pair_pattern) {
        return parameters.check_rename(table, tree, outcome, node);
    }

    switch (role_of(table.context, tree, node)) {
        .alias_target => checker.check_alias_target(node),
        .default => checker.check_value(node, .default),
        .namespace => checker.check_namespace(node),
        .none => {},
        .query => checker.check_value(node, .query),
        .type => checker.check_type(node),
        .value => checker.check_value(node, .value),
    }
}

pub fn role_of(context: *const Context, tree: *const Tree, node: u32) Role {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    switch (tree.kind_at(node)) {
        .identifier_node => {},
        .shorthand_property_identifier => return .value,
        .shorthand_property_identifier_pattern => {
            return if (symbols.binding_owner(context, tree, node) == null) .value else .none;
        },
        .type_identifier => return role_of_type(tree, node),
        else => return .none,
    }

    if (symbols.binding_owner(context, tree, node) != null) return .none;

    const parent = tree.parent_of(node) orelse return .none;
    const first = tree.child_first_of(parent) == node;

    return switch (tree.kind_at(parent)) {
        .asserts,
        .enum_declaration,
        .import_attribute,
        .import_clause,
        .import_require_clause,
        .import_specifier,
        .internal_module,
        .meta_property,
        .module,
        .namespace_export,
        .namespace_import,
        .type_predicate,
        => .none,
        .export_specifier, .jsx_attribute, .jsx_namespace_name => .none,
        .export_statement => if (exports_value(context, tree, parent)) .default else .none,
        .function_declaration,
        .function_expression,
        .function_signature,
        .generator_function,
        .generator_function_declaration,
        => .none,
        .import_alias => if (first) .none else .alias_target,
        .index_signature => .none,
        .instantiation_expression, .member_expression, .nested_identifier => {
            return if (first) role_of_path(tree, parent) else .none;
        },
        .jsx_closing_element, .jsx_opening_element, .jsx_self_closing_element => {
            if (!first) return .none;

            return if (jsx_is_intrinsic(context, tree, node)) .none else .value;
        },
        .nested_type_identifier => .namespace,
        .optional_parameter, .required_parameter => blk: {
            if (nodes.parameter_pattern_node(tree, parent) != node) break :blk .value;

            const list = tree.parent_of(parent) orelse break :blk .none;

            break :blk if (tree.kind_at(list) == .formal_parameters) .value else .none;
        },
        .type_query => .query,
        else => .value,
    };
}

fn role_of_path(tree: *const Tree, start: u32) Role {
    assert(start < tree.count());
    assert(start > 0);

    var path = start;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(path) orelse return .none;
        const first = tree.child_first_of(parent) == path;

        switch (tree.kind_at(parent)) {
            .import_alias => return if (first) .none else .alias_target,
            .instantiation_expression, .member_expression => {
                if (!first) return .value;

                path = parent;
            },
            .internal_module, .module => return .none,
            .nested_identifier => path = parent,
            .nested_type_identifier => return .namespace,
            .type_query => return .query,
            else => {
                return if (tree.kind_at(path) == .nested_identifier) .namespace else .value;
            },
        }
    }

    unreachable;
}

fn role_of_type(tree: *const Tree, node: u32) Role {
    assert(tree.kind_at(node) == .type_identifier);
    assert(node < tree.count());

    const parent = tree.parent_of(node) orelse return .none;
    const first = tree.child_first_of(parent) == node;

    return switch (tree.kind_at(parent)) {
        .abstract_class_declaration,
        .class,
        .class_declaration,
        .interface_declaration,
        => .none,
        .infer_type,
        .mapped_type_clause,
        .type_alias_declaration,
        .type_parameter,
        => if (first) .none else .type,
        .nested_type_identifier => if (first) .namespace else .none,
        else => .type,
    };
}

fn alias_is_type_only(context: *const Context, tree: *const Tree, alias: u32) bool {
    assert(alias < tree.count());
    assert(tree.kind_at(alias) == .import_alias);

    const start = tree.at(alias).token_start;
    const name = tree.at(tree.child_first_of(alias).?).token_start;

    return scan.word_in_range(context, .{ .end = name, .start = start }, "type") != null;
}

fn binding_element(tree: *const Tree, name: u32) ?u32 {
    assert(name < tree.count());

    const parent = tree.parent_of(name) orelse return null;

    switch (tree.kind_at(parent)) {
        .array_pattern, .object_pattern => return name,
        .assignment_pattern, .object_assignment_pattern => {},
        .pair_pattern, .rest_pattern => return parent,
        else => return null,
    }

    const outer = tree.parent_of(parent) orelse return parent;

    return if (tree.kind_at(outer) == .pair_pattern) outer else parent;
}

fn class_is_abstract(tree: *const Tree, class: u32) bool {
    assert(class < tree.count());

    return tree.kind_at(class) == .abstract_class_declaration;
}

fn class_of_member(tree: *const Tree, member: u32) ?u32 {
    assert(member < tree.count());

    const body = tree.parent_of(member) orelse return null;
    if (tree.kind_at(body) != .class_body) return null;

    return tree.parent_of(body);
}

fn declared_type_only(
    context: *const Context,
    tree: *const Tree,
    declaration: *const Declaration,
) bool {
    const node = declaration.node;

    assert(node < tree.count());
    assert(declaration.flags == flag.alias);

    if (tree.kind_at(node) == .import_alias) return alias_is_type_only(context, tree, node);
    if (tree.kind_at(node) == .import_specifier) {
        const first = tree.child_first_of(node).?;
        if (tree.at(node).token_start < tree.at(first).token_start) return true;
    }

    var statement = node;

    for (0..tree.count()) |_| {
        if (tree.kind_at(statement) == .import_statement) break;

        statement = tree.parent_of(statement) orelse return false;
    }

    return entities.import_is_type_only(context, tree, statement);
}

fn declares_a_field(context: *const Context, tree: *const Tree, parameter: u32) bool {
    assert(parameter < tree.count());
    assert(context.tokens.len == context.raw.len);

    switch (tree.kind_at(parameter)) {
        .optional_parameter, .required_parameter => {},
        else => return false,
    }

    const pattern = nodes.parameter_pattern_node(tree, parameter) orelse return false;
    const start = scan.member_modifiers_start(tree, parameter);

    return scan.significant_next(context, .{
        .from = start,
        .limit = tree.at(pattern).token_start,
    }) != null;
}

fn declares_constant(
    context: *const Context,
    tree: *const Tree,
    declaration: *const Declaration,
) bool {
    const node = declaration.node;

    assert(node < tree.count());
    assert(declaration.flags & flag.variable != 0);

    switch (tree.kind_at(node)) {
        .for_in_statement => return switch (nodes.for_in_declaration_kind(context, tree, node).?) {
            .let_declaration, .variable_declaration => false,
            else => true,
        },
        .variable_declarator => {},
        else => return false,
    }

    const statement = tree.parent_of(node).?;
    if (tree.kind_at(statement) != .lexical_declaration) return false;

    return nodes.lexical_kind(context, tree, statement) != .let_declaration;
}

fn decorated_class(tree: *const Tree, decorator: u32) ?u32 {
    assert(decorator < tree.count());
    assert(tree.kind_at(decorator) == .decorator);

    const parent = tree.parent_of(decorator) orelse return null;

    switch (tree.kind_at(parent)) {
        .abstract_class_declaration, .class, .class_declaration => return parent,
        .class_body => return tree.parent_of(parent),
        .export_statement => {
            const class = scan.child_last(tree, parent).?;

            return switch (tree.kind_at(class)) {
                .abstract_class_declaration, .class, .class_declaration => class,
                else => null,
            };
        },
        .optional_parameter, .required_parameter => {
            const list = tree.parent_of(parent) orelse return null;

            return class_of_member(tree, tree.parent_of(list) orelse return null);
        },
        .public_field_definition => return class_of_member(tree, parent),
        else => return null,
    }
}

fn element_name(tree: *const Tree, element: u32) ?u32 {
    assert(element < tree.count());

    var held = switch (tree.kind_at(element)) {
        .optional_parameter, .required_parameter => nodes.parameter_pattern_node(tree, element).?,
        .pair_pattern => nodes.child_last_of(tree, element).?,
        else => element,
    };

    switch (tree.kind_at(held)) {
        .assignment_pattern, .object_assignment_pattern => held = tree.child_first_of(held).?,
        else => {},
    }

    return switch (tree.kind_at(held)) {
        .identifier_node, .shorthand_property_identifier_pattern => held,
        else => null,
    };
}

fn exports_value(context: *const Context, tree: *const Tree, statement: u32) bool {
    assert(statement < tree.count());
    assert(tree.kind_at(statement) == .export_statement);

    if (scan.is_export_assignment(context, tree, statement)) return true;
    return !scan.is_export_as_namespace(context, tree, statement);
}

fn is_literal_text(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());

    return switch (tree.kind_at(node)) {
        .string_node => true,
        .template_string => !scan.has_child_kind(tree, node, .template_substitution),
        else => false,
    };
}

pub fn is_written(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    var inner = node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(inner) orelse return false;
        const first = tree.child_first_of(parent) == inner;

        switch (tree.kind_at(parent)) {
            .array_pattern,
            .non_null_expression,
            .object_pattern,
            .parenthesized_expression,
            .rest_pattern,
            => {},
            .assignment_expression, .augmented_assignment_expression => return first,
            .assignment_pattern, .object_assignment_pattern => if (!first) return false,
            .for_in_statement => return first,
            .pair_pattern => if (first) return false,
            .update_expression => return true,
            else => return false,
        }

        inner = parent;
    }

    unreachable;
}

fn jsx_is_intrinsic(context: *const Context, tree: *const Tree, tag: u32) bool {
    assert(tree.kind_at(tag) == .identifier_node);
    assert(context.tokens.len == context.raw.len);

    const text = context.node_text(tree, tag);
    if (text.len == 0) return true;
    if (std.ascii.isLower(text[0])) return true;

    return std.mem.findScalar(u8, text, '-') != null;
}

fn names_a_shape_member(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    var inner = node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(inner) orelse return false;

        switch (tree.kind_at(parent)) {
            .member_expression => inner = parent,
            .computed_property_name => {
                const member = tree.parent_of(parent) orelse return false;
                const body = tree.parent_of(member) orelse return false;

                switch (tree.kind_at(body)) {
                    .interface_body, .object_type => return true,
                    else => return member_is_abstract(context, tree, member),
                }
            },
            else => return false,
        }
    }

    unreachable;
}

fn member_is_abstract(context: *const Context, tree: *const Tree, member: u32) bool {
    assert(member < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (tree.kind_at(member) == .abstract_method_signature) return true;

    const key = scan.member_key_node(tree, member) orelse return false;
    const start = scan.member_modifiers_start(tree, member);

    return scan.word_in_range(
        context,
        .{ .end = tree.at(key).token_start, .start = start },
        "abstract",
    ) != null;
}

fn parameter_function(tree: *const Tree, element: u32) ?u32 {
    assert(element < tree.count());

    var inner = element;

    for (0..tree.count()) |_| {
        const kind = tree.kind_at(inner);
        const parent = tree.parent_of(inner) orelse return null;
        if (kind == .formal_parameters) return parent;

        inner = parent;
    }

    unreachable;
}

fn scan_alias(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());

    var inner = node;

    for (0..tree.count()) |_| {
        if (tree.kind_at(inner) == .import_alias) return inner;

        inner = tree.parent_of(inner) orelse return null;
    }

    unreachable;
}

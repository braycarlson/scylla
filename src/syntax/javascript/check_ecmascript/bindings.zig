const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Hoisted = @import("hoisted.zig").Hoisted;
const Diagnostic = @import("../../diagnostic.zig").Diagnostic;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const names = @import("names.zig");
const nodes = @import("nodes.zig");
const tokens = @import("tokens.zig");
const type_scan = @import("../check_typescript.zig").scan;
const Tree = TreeType(Kind);

const ListContext = enum {
    block,
    function_top,
    module_top,
    script_top,
};

const BindingKind = enum(u8) {
    catch_pattern,
    catch_simple,
    class_ambient,
    class_declaration,
    enum_declaration,
    fn_plain_block,
    fn_signature,
    fn_special_block,
    fn_value,
    import_value,
    lex_other,
    namespace_type,
    namespace_value,
    parameter,

    fn is_function(kind: BindingKind) bool {
        comptime assert(@backingInt(BindingKind.fn_plain_block) > 0);
        assert(@backingInt(kind) <= @backingInt(BindingKind.parameter));

        return switch (kind) {
            .fn_plain_block, .fn_signature, .fn_special_block, .fn_value => true,
            else => false,
        };
    }
};

const BindingPair = struct {
    existing: BindingKind,
    incoming: BindingKind,
    strict: bool,
    typed: bool,

    fn beside(pair: *const BindingPair, kind: BindingKind) ?BindingKind {
        if (pair.existing == kind) return pair.incoming;
        if (pair.incoming == kind) return pair.existing;
        return null;
    }
};

const HoistedKind = enum {
    function_declaration,
    variable_declaration,
};

const Pass = enum {
    every,
    functions,
    others,

    fn holds(pass: Pass, kind: Kind) bool {
        comptime assert(Kind.function_signature != Kind.function_declaration);
        assert(kind.is_node());

        const is_function = switch (kind) {
            .function_declaration, .function_signature, .generator_function_declaration => true,
            else => false,
        };

        return switch (pass) {
            .every => true,
            .functions => is_function,
            .others => !is_function,
        };
    }
};

const HoistedScan = struct {
    include_top_functions: bool,
    root: u32,
    table: *const ScopeTable,
};

const UnwrappedStmt = struct {
    ambient: bool,
    statement: u32,
};

const ScopeTable = struct {
    duplicate_kind: Diagnostic.Kind = .duplicate_declaration,
    functions: Names = .empty,
    hoist_checked: bool = false,
    is_program: bool = false,
    names: Names = .empty,
    pass: Pass = .every,
    released: u32,
    strict: bool,
    typed: bool,

    fn init(context: *const Context, strict: bool) ScopeTable {
        assert(context.tokens.len == context.raw.len);
        assert(context.scratch.used <= context.scratch.bytes.len);

        return .{
            .released = context.scratch.used,
            .strict = strict,
            .typed = context.dialect.typed(),
        };
    }

    fn deinit(table: *ScopeTable, context: *const Context) void {
        assert(table.released <= context.scratch.used);

        context.scratch.release(table.released);
        table.* = undefined;
    }

    fn add(
        table: *ScopeTable,
        context: *const Context,
        tree: *Tree,
        outcome: *Structure,
        node: u32,
        value: ScopeValue,
    ) void {
        assert(node < tree.count());
        assert(table.released <= context.scratch.used);

        if (context.node_text(tree, node).len == 0) return;

        const kind = value.kind;
        var added = value;

        if (table.typed) {
            const clashes = !hoisted_compatible_typed(kind, .function_declaration);
            const beside = if (kind == .parameter) false else clashes;
            if (beside) added.row = table.row_beside_function(context, tree, node);
        }

        var held = false;
        var matches = table.names.find(context, tree, node);

        for (0..tree.count() + 1) |_| {
            const existing = matches.next() orelse break;

            const is_known = existing.value.kind == kind and
                existing.value.is_erased == value.is_erased;

            if (is_known) held = true;

            if (!bindings_compatible(&.{
                .existing = existing.value.kind,
                .incoming = kind,
                .strict = table.strict,
                .typed = table.typed,
            })) {
                const row = existing.value.row orelse @max(existing.name, node);
                const start = tree.at(row).token_start;
                const precedes = existing.name < node;

                if (table.clash_is_emitted(&.{
                    .earlier = if (precedes) existing.value else value,
                    .later = if (precedes) value else existing.value,
                })) {
                    nodes.record_early(context, tree, outcome, table.duplicate_kind, start);
                } else {
                    nodes.record_semantic(context, tree, outcome, table.duplicate_kind, start);
                }

                if (table.typed) {
                    if (existing.value.row == null) added.row = row;
                }
            }
        }

        const hoistable = kind != .parameter and kind != .catch_simple;
        if (hoistable) table.hoist_checked = true;
        if (held) return;

        table.names.insert(context, tree, outcome, node, added);
    }

    fn row_beside_function(
        table: *const ScopeTable,
        context: *const Context,
        tree: *const Tree,
        node: u32,
    ) ?u32 {
        assert(node < tree.count());
        assert(table.released <= context.scratch.used);

        var matches = table.functions.find(context, tree, node);
        const function = matches.next() orelse return null;

        return @max(function.name, node);
    }

    fn check_variable(
        table: *const ScopeTable,
        context: *const Context,
        tree: *Tree,
        outcome: *Structure,
        node: u32,
        hoisted: HoistedKind,
    ) void {
        assert(node < tree.count());
        assert(table.hoist_checked);

        if (context.node_text(tree, node).len == 0) return;

        const is_function = hoisted == .function_declaration;
        var rejected = if (is_function) null else table.row_beside_function(context, tree, node);

        if (rejected) |row| {
            const start = tree.at(row).token_start;

            nodes.record_semantic(context, tree, outcome, .duplicate_declaration, start);
        }

        for ([_]bool{ true, false }) |is_earlier| {
            var matches = table.names.find(context, tree, node);

            for (0..tree.count() + 1) |_| {
                const existing = matches.next() orelse break;
                const kind = existing.value.kind;
                if (kind == .parameter) continue;
                if (kind == .catch_simple) continue;

                if (table.typed) {
                    if (hoisted_compatible_typed(kind, hoisted)) continue;
                }

                const precedes = existing.name < node;
                const bound_first = if (is_function) false else precedes or kind.is_function();
                if (bound_first != is_earlier) continue;

                const row = existing.value.row orelse rejected orelse
                    @max(existing.name, node);

                const start = tree.at(row).token_start;
                const held = existing.value;
                const is_emitted = table.hoisted_clash_is_emitted(held, hoisted, precedes);

                const is_erased = if (table.typed)
                    type_scan.in_ambient_context(context, tree, node)
                else
                    false;

                const is_early = if (is_erased) false else is_emitted;

                if (is_early) {
                    nodes.record_early(context, tree, outcome, .duplicate_declaration, start);
                } else {
                    nodes.record_semantic(context, tree, outcome, .duplicate_declaration, start);
                }

                if (!table.typed) continue;
                if (existing.value.row != null) continue;

                if (is_earlier) {
                    rejected = rejected orelse row;
                } else if (rejected == null) {
                    existing.value.row = row;
                } else {}
            }
        }
    }

    fn clash_is_emitted(
        table: *const ScopeTable,
        pair: *const struct { earlier: ScopeValue, later: ScopeValue },
    ) bool {
        assert(@backingInt(pair.earlier.kind) <= @backingInt(BindingKind.parameter));
        assert(@backingInt(pair.later.kind) <= @backingInt(BindingKind.parameter));

        if (pair.earlier.is_erased) return false;
        if (pair.later.is_erased) return false;
        if (!table.typed) return true;
        if (!pair.later.merges_into_earlier()) return true;

        return switch (pair.earlier.kind) {
            .class_declaration, .fn_plain_block, .fn_special_block, .fn_value => false,
            else => true,
        };
    }

    fn hoisted_clash_is_emitted(
        table: *const ScopeTable,
        existing: ScopeValue,
        hoisted: HoistedKind,
        is_earlier: bool,
    ) bool {
        assert(table.hoist_checked);
        assert(@backingInt(existing.kind) <= @backingInt(BindingKind.parameter));

        if (existing.is_erased) return false;
        if (!table.typed) return true;
        if (!existing.merges_into_earlier()) return true;
        if (table.is_program) return false;

        return hoisted == .variable_declaration or is_earlier;
    }
};

const Names = names.TableType(ScopeValue);

const ScopeValue = struct {
    is_erased: bool align(4) = false,
    kind: BindingKind,
    row: ?u32 = null,

    fn merges_into_earlier(value: ScopeValue) bool {
        assert(@backingInt(value.kind) <= @backingInt(BindingKind.parameter));

        return value.kind == .enum_declaration or value.kind == .namespace_value;
    }
};

pub fn check_duplicate_parameters(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    fn_node: u32,
    strict: bool,
) void {
    assert(fn_node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const parameters = nodes.child_first_of_kind(tree, fn_node, .formal_parameters) orelse return;
    if (context.interrupted(tree, parameters)) return;

    const kind = tree.kind_at(fn_node);

    const disallow = strict or
        kind == .arrow_function or
        kind == .method_definition or
        !nodes.function_is_simple_parameters(context, tree, fn_node);

    if (!disallow) return;

    var table: ScopeTable = .init(context, true);
    defer table.deinit(context);

    table.duplicate_kind = .duplicate_parameter;
    table.typed = false;

    const is_erased = context.dialect.typed() and
        kind != .arrow_function and
        nodes.function_body_block(tree, fn_node) == null;

    add_pattern_to_table(
        context,
        tree,
        outcome,
        parameters,
        &table,
        .{ .is_erased = is_erased, .kind = .lex_other },
    );
}

pub fn check_let_lexical_name(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const kind = tree.kind_at(node);

    if (kind == .lexical_declaration) {
        var child = tree.child_first_of(node);

        for (0..tree.count()) |_| {
            const declaration = child orelse break;

            if (tree.kind_at(declaration) == .variable_declarator) {
                if (tree.child_first_of(declaration)) |target| {
                    reject_let_in_pattern(context, tree, outcome, target);
                }
            }

            child = tree.sibling_next_of(declaration);
        }

        return;
    }

    assert(kind == .for_in_statement);

    const declaration_kind = nodes.for_in_declaration_kind(context, tree, node) orelse return;
    if (declaration_kind == .variable_declaration) return;

    if (tree.child_first_of(node)) |target| {
        reject_let_in_pattern(context, tree, outcome, target);
    }
}

fn reject_let_in_pattern(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    pattern: u32,
) void {
    assert(pattern < tree.count());
    assert(context.tokens.len == context.raw.len);

    var targets: nodes.PatternBindings = .init(tree, pattern);

    for (0..tree.count()) |_| {
        const id_node = targets.next(tree) orelse break;

        if (tokens.ident_eql_ascii(&.{
            .target = "let",
            .text = context.node_text(tree, id_node),
        })) {
            const start = tree.at(id_node).token_start;

            nodes.record_early(context, tree, outcome, .invalid_identifier, start);
        }
    }
}

pub fn check_declaration_position(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    strict: bool,
) void {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const parent = tree.parent_of(node) orelse return;
    const parent_kind = tree.kind_at(parent);

    if (!is_single_statement_body(context, tree, .{ .child = node, .parent = parent })) return;

    const kind = tree.kind_at(node);

    if (context.dialect.typed()) {
        check_ts_declaration_position(context, tree, outcome, node, parent_kind);

        return;
    }

    if (kind != .function_declaration) {
        nodes.record_early(context, tree, outcome, .invalid_declaration, tree.at(node).token_start);

        return;
    }

    const disallowed_fn = strict or nodes.function_is_async(context, tree, node);

    if (disallowed_fn) {
        nodes.record_early(context, tree, outcome, .invalid_declaration, tree.at(node).token_start);

        return;
    }

    if (parent_kind == .if_statement) return;
    if (parent_kind == .else_clause) return;

    if (parent_kind == .labeled_statement) {
        if (label_chain_in_statement_list(tree, parent)) return;
    }

    nodes.record_early(context, tree, outcome, .invalid_declaration, tree.at(node).token_start);
}

fn check_ts_declaration_position(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    parent_kind: Kind,
) void {
    assert(node < tree.count());
    assert(context.dialect.typed());

    if (parent_kind == .labeled_statement) return;

    switch (tree.kind_at(node)) {
        .interface_declaration, .type_alias_declaration => {
            const start = tree.at(node).token_start;

            nodes.record_semantic(context, tree, outcome, .invalid_declaration, start);
        },
        .lexical_declaration => {
            const start = tree.at(node).token_start;

            nodes.record_early(context, tree, outcome, .invalid_declaration, start);
        },
        else => {},
    }
}

pub fn check_labeled_ts_body(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    labeled_node: u32,
    strict: bool,
) void {
    assert(labeled_node < tree.count());
    assert(tree.kind_at(labeled_node) == .labeled_statement);

    if (!context.dialect.typed()) return;
    if (!strict) return;

    const body = nodes.child_second_of(tree, labeled_node) orelse return;

    const forbidden = switch (tree.kind_at(body)) {
        .abstract_class_declaration,
        .ambient_declaration,
        .class_declaration,
        .enum_declaration,
        .export_statement,
        .function_declaration,
        .function_signature,
        .generator_function_declaration,
        .import_alias,
        .import_statement,
        .interface_declaration,
        .internal_module,
        .lexical_declaration,
        .module,
        .type_alias_declaration,
        .variable_declaration,
        => true,
        .expression_statement => blk: {
            const inner = tree.child_first_of(body) orelse break :blk false;
            break :blk tree.kind_at(inner) == .internal_module;
        },
        else => false,
    };

    if (!forbidden) return;

    const start = tree.at(labeled_node).token_start;

    switch (tree.kind_at(body)) {
        .abstract_class_declaration,
        .class_declaration,
        .export_statement,
        .function_declaration,
        .function_signature,
        .generator_function_declaration,
        .import_statement,
        .lexical_declaration,
        => nodes.record_early(context, tree, outcome, .invalid_declaration, start),
        else => nodes.record_semantic(context, tree, outcome, .invalid_declaration, start),
    }
}

fn is_single_statement_body(
    context: *const Context,
    tree: *const Tree,
    options: struct { child: u32, parent: u32 },
) bool {
    assert(options.parent < tree.count());
    assert(options.child < tree.count());

    return switch (tree.kind_at(options.parent)) {
        .do_statement, .else_clause, .if_statement, .labeled_statement => true,
        .while_statement, .with_statement => true,
        .for_in_statement, .for_statement => blk: {
            const close = nodes.node_first_direct_token(
                context,
                tree,
                options.parent,
                .paren_close,
            ) orelse
                break :blk false;

            break :blk tree.at(options.child).token_start > close;
        },
        else => false,
    };
}

fn label_chain_in_statement_list(tree: *const Tree, start_label: u32) bool {
    assert(start_label < tree.count());
    assert(tree.kind_at(start_label) == .labeled_statement);

    var current = start_label;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(current) orelse return true;
        const kind = tree.kind_at(parent);

        if (kind == .labeled_statement) {
            current = parent;

            continue;
        }

        return switch (kind) {
            .program, .statement_block, .switch_case, .switch_default => true,
            else => false,
        };
    }

    return false;
}

pub fn check_for_in_initializer(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    strict: bool,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .for_in_statement);

    if (!nodes.node_has_direct_token(context, tree, node, .equal)) return;

    const is_of = nodes.node_has_direct_token(context, tree, node, .of_keyword);
    const declaration_kind = nodes.for_in_declaration_kind(context, tree, node);
    const target = tree.child_first_of(node) orelse return;
    const target_kind = tree.kind_at(target);
    const plain = target_kind == .identifier_node or target_kind == .undefined;
    const valid = !is_of and
        !strict and
        !context.dialect.typed() and
        declaration_kind == .variable_declaration and
        plain;

    if (!valid) {
        const start = tree.at(target).token_start;

        nodes.record_early(context, tree, outcome, .invalid_declaration, start);
    }
}

pub fn check_using_declaration(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    allows_await_expression: bool,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .lexical_declaration);

    const lex_kind = nodes.lexical_kind(context, tree, node);
    const is_using = lex_kind == .using_declaration or lex_kind == .await_using_declaration;
    if (!is_using) return;

    if (!using_placement_allowed(context, tree, node)) {
        nodes.record_early(context, tree, outcome, .invalid_declaration, tree.at(node).token_start);
    }

    const bad_await = lex_kind == .await_using_declaration and !allows_await_expression;

    if (bad_await) {
        nodes.record_early(context, tree, outcome, .invalid_await, tree.at(node).token_start);
    }

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const declaration = child orelse break;

        if (tree.kind_at(declaration) == .variable_declarator) {
            check_using_declarator(context, tree, outcome, declaration);
        }

        child = tree.sibling_next_of(declaration);
    }
}

fn using_placement_allowed(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const parent = tree.parent_of(node) orelse return false;

    return switch (tree.kind_at(parent)) {
        .program => context.goal == .module or context.dialect.typed(),
        .statement_block => true,
        .for_statement => !is_single_statement_body(context, tree, .{
            .child = node,
            .parent = parent,
        }),
        else => false,
    };
}

fn check_using_declarator(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    declaration: u32,
) void {
    assert(declaration < tree.count());
    assert(tree.kind_at(declaration) == .variable_declarator);

    const target = tree.child_first_of(declaration) orelse return;
    const target_kind = tree.kind_at(target);
    const plain_ident = target_kind == .identifier_node or target_kind == .undefined;

    if (!plain_ident) {
        const start = tree.at(target).token_start;

        nodes.record_early(context, tree, outcome, .invalid_declaration, start);
    }

    if (!nodes.node_has_direct_token(context, tree, declaration, .equal)) {
        const start = tree.at(declaration).token_start;

        nodes.record_early(context, tree, outcome, .missing_initializer, start);
    }
}

pub fn check_missing_initializers(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    ambient: bool,
) void {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (ambient) return;

    const kind = tree.kind_at(node);
    const is_const = kind == .lexical_declaration and
        nodes.lexical_kind(context, tree, node) == .const_declaration;

    if (kind == .lexical_declaration) {
        const kind_lexical = nodes.lexical_kind(context, tree, node);
        if (kind_lexical == .using_declaration) return;
        if (kind_lexical == .await_using_declaration) return;
    }

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const declaration = child orelse break;

        if (tree.kind_at(declaration) == .variable_declarator) {
            const has_init = nodes.node_has_direct_token(context, tree, declaration, .equal) or
                context.interrupted(tree, declaration);

            if (!has_init) {
                const target = tree.child_first_of(declaration);

                const is_pattern = if (target) |pattern|
                    tree.kind_at(
                        pattern,
                    ) == .array_pattern or tree.kind_at(pattern) == .object_pattern
                else
                    false;

                const needs_init = is_const or is_pattern;

                if (needs_init) {
                    const start = tree.at(declaration).token_start;

                    nodes.record_early(context, tree, outcome, .missing_initializer, start);
                }
            }
        }

        child = tree.sibling_next_of(declaration);
    }
}

pub fn check_program_redeclarations(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    program_node: u32,
    strict: bool,
) void {
    assert(program_node < tree.count());
    assert(tree.kind_at(program_node) == .program);

    const is_module = context.goal == .module;
    var table: ScopeTable = .init(context, strict);
    defer table.deinit(context);

    table.is_program = true;

    collect_statement_list_lexicals(
        context,
        tree,
        outcome,
        program_node,
        &table,
        if (is_module) .module_top else .script_top,
    );

    scan_hoisted_variables(context, tree, outcome, program_node, &table, !is_module);
}

pub fn check_function_redeclarations(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    fn_node: u32,
    strict: bool,
) void {
    assert(fn_node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const body = nodes.function_body_block(tree, fn_node) orelse return;
    var table: ScopeTable = .init(context, strict);
    defer table.deinit(context);

    if (nodes.child_first_of_kind(tree, fn_node, .formal_parameters)) |parameters| {
        add_pattern_to_table(context, tree, outcome, parameters, &table, .{ .kind = .parameter });
    } else if (tree.kind_at(fn_node) == .arrow_function) {
        if (tree.child_first_of(fn_node)) |first| {
            const kind_first = tree.kind_at(first);
            const is_ident = kind_first == .identifier_node or kind_first == .undefined;

            if (is_ident) table.add(context, tree, outcome, first, .{ .kind = .parameter });
        }
    } else {}

    collect_statement_list_lexicals(context, tree, outcome, body, &table, .function_top);

    scan_hoisted_variables(context, tree, outcome, body, &table, true);
}

pub fn check_static_block_redeclarations(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    static_block: u32,
) void {
    assert(static_block < tree.count());
    assert(tree.kind_at(static_block) == .class_static_block);

    const body = nodes.child_first_of_kind(tree, static_block, .statement_block) orelse return;
    var table: ScopeTable = .init(context, true);
    defer table.deinit(context);

    collect_statement_list_lexicals(context, tree, outcome, body, &table, .function_top);

    scan_hoisted_variables(context, tree, outcome, body, &table, true);
}

pub fn check_block_redeclarations(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    block_node: u32,
    strict: bool,
    hoisted: *Hoisted,
) void {
    assert(block_node < tree.count());
    assert(context.tokens.len == context.raw.len);

    var table: ScopeTable = .init(context, strict);
    defer table.deinit(context);

    if (tree.kind_at(block_node) == .switch_body) {
        var child = tree.child_first_of(block_node);

        for (0..tree.count()) |_| {
            const clause = child orelse break;
            const kind = tree.kind_at(clause);
            const is_clause = kind == .switch_case or kind == .switch_default;

            if (is_clause) {
                collect_statement_list_lexicals(context, tree, outcome, clause, &table, .block);
            }

            child = tree.sibling_next_of(clause);
        }
    } else {
        collect_statement_list_lexicals(context, tree, outcome, block_node, &table, .block);
    }

    check_block_variables(context, tree, outcome, block_node, &table, hoisted);
}

pub fn check_catch_redeclarations(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    catch_node: u32,
    strict: bool,
    hoisted: *Hoisted,
) void {
    assert(catch_node < tree.count());
    assert(tree.kind_at(catch_node) == .catch_clause);

    const body = nodes.child_last_of(tree, catch_node) orelse return;
    if (tree.kind_at(body) != .statement_block) return;

    var table: ScopeTable = .init(context, strict);
    defer table.deinit(context);

    const first = tree.child_first_of(catch_node) orelse return;

    if (first != body) {
        const kind_first = tree.kind_at(first);
        const simple_ident = kind_first == .identifier_node or kind_first == .undefined;

        if (simple_ident) {
            table.add(context, tree, outcome, first, .{ .kind = .catch_simple });
        } else {
            add_pattern_to_table(
                context,
                tree,
                outcome,
                first,
                &table,
                .{ .kind = .catch_pattern },
            );
        }
    }

    collect_statement_list_lexicals(context, tree, outcome, body, &table, .block);

    check_block_variables(context, tree, outcome, body, &table, hoisted);
}

pub fn check_for_head_redeclarations(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    for_node: u32,
    strict: bool,
    hoisted: *Hoisted,
) void {
    assert(for_node < tree.count());
    assert(context.tokens.len == context.raw.len);

    var table: ScopeTable = .init(context, strict);
    defer table.deinit(context);

    const kind = tree.kind_at(for_node);

    if (kind == .for_statement) {
        const init = tree.child_first_of(for_node) orelse return;
        if (tree.kind_at(init) != .lexical_declaration) return;

        add_declarators_to_table(
            context,
            tree,
            outcome,
            init,
            &table,
            .{ .kind = .lex_other },
        );
    } else if (kind == .for_in_statement) {
        const declaration_kind = nodes.for_in_declaration_kind(
            context,
            tree,
            for_node,
        ) orelse return;

        if (declaration_kind == .variable_declaration) return;

        const target = tree.child_first_of(for_node) orelse return;

        add_pattern_to_table(context, tree, outcome, target, &table, .{ .kind = .lex_other });
    } else {
        return;
    }

    const body = nodes.child_last_of(tree, for_node) orelse return;

    check_block_variables(context, tree, outcome, body, &table, hoisted);
}

fn collect_statement_list_lexicals(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    container: u32,
    table: *ScopeTable,
    list_context: ListContext,
) void {
    assert(container < tree.count());
    assert(context.tokens.len == context.raw.len);

    const is_hoisting = table.typed and switch (tree.kind_at(container)) {
        .switch_case, .switch_default => false,
        else => true,
    };

    const passes: []const Pass = if (is_hoisting) &.{ .functions, .others } else &.{.every};

    for (passes) |pass| {
        var child = tree.child_first_of(container);

        table.pass = pass;

        for (0..tree.count()) |_| {
            const statement = child orelse break;

            collect_statement_lexicals(context, tree, outcome, statement, table, list_context);

            child = tree.sibling_next_of(statement);
        }
    }
}

fn unwrap_lexical_statement(
    context: *const Context,
    tree: *const Tree,
    root_statement: u32,
    list_context: ListContext,
) ?UnwrappedStmt {
    assert(root_statement < tree.count());
    assert(context.tokens.len == context.raw.len);

    var statement = root_statement;
    var ambient = context.ambient;

    for (0..4) |_| {
        const kind = tree.kind_at(statement);

        if (kind == .export_statement) {
            if (list_context != .module_top) return null;

            statement = child_non_decorator_first(tree, statement) orelse return null;

            continue;
        }

        if (kind == .ambient_declaration) {
            ambient = true;
            statement = child_non_decorator_first(tree, statement) orelse return null;

            continue;
        }

        if (kind == .expression_statement) {
            const inner = tree.child_first_of(statement) orelse return null;
            if (tree.kind_at(inner) != .internal_module) return null;

            statement = inner;

            continue;
        }

        if (kind == .labeled_statement) {
            const inner = unwrap_labeled_function(tree, statement) orelse return null;

            return .{ .ambient = ambient, .statement = inner };
        }

        return .{ .ambient = ambient, .statement = statement };
    }

    assert(statement < tree.count());

    return .{ .ambient = ambient, .statement = statement };
}

fn unwrap_labeled_function(tree: *const Tree, start_label: u32) ?u32 {
    assert(start_label < tree.count());
    assert(tree.kind_at(start_label) == .labeled_statement);

    var current = start_label;

    for (0..tree.count()) |_| {
        const body = nodes.child_second_of(tree, current) orelse return null;
        const kind = tree.kind_at(body);

        if (kind == .labeled_statement) {
            current = body;

            continue;
        }

        const is_fn = kind == .function_declaration or kind == .generator_function_declaration;
        if (is_fn) return body;

        return null;
    }

    return null;
}

fn collect_statement_lexicals(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    root_statement: u32,
    table: *ScopeTable,
    list_context: ListContext,
) void {
    assert(root_statement < tree.count());
    assert(context.tokens.len == context.raw.len);

    const unwrapped = unwrap_lexical_statement(
        context,
        tree,
        root_statement,
        list_context,
    ) orelse return;

    const statement = unwrapped.statement;
    if (!table.pass.holds(tree.kind_at(statement))) return;

    switch (tree.kind_at(statement)) {
        .lexical_declaration => {
            const value: ScopeValue = .{ .is_erased = unwrapped.ambient, .kind = .lex_other };

            add_declarators_to_table(context, tree, outcome, statement, table, value);
        },
        .function_declaration, .generator_function_declaration => {
            collect_function_lexical(context, tree, outcome, &unwrapped, table, list_context);
        },
        .import_statement => {
            if (list_context == .module_top) {
                collect_import_lexicals(context, tree, outcome, statement, table);
            }
        },
        else => {
            const kind = declaration_binding_kind(context, tree, &unwrapped) orelse return;
            const name = nodes.declaration_name(tree, statement) orelse return;
            const is_erased = unwrapped.ambient or kind == .fn_signature;

            table.add(context, tree, outcome, name, .{ .is_erased = is_erased, .kind = kind });
        },
    }
}

fn declaration_binding_kind(
    context: *const Context,
    tree: *const Tree,
    unwrapped: *const UnwrappedStmt,
) ?BindingKind {
    assert(unwrapped.statement < tree.count());
    assert(context.tokens.len == context.raw.len);

    return switch (tree.kind_at(unwrapped.statement)) {
        .abstract_class_declaration, .class_declaration => if (unwrapped.ambient)
            .class_ambient
        else
            .class_declaration,
        .enum_declaration => .enum_declaration,
        .function_signature => .fn_signature,
        .internal_module,
        .module,
        => if (nodes.namespace_is_type_only(context, tree, unwrapped.statement))
            .namespace_type
        else
            .namespace_value,
        else => null,
    };
}

fn child_non_decorator_first(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse return null;
        if (tree.kind_at(held) != .decorator) return held;

        child = tree.sibling_next_of(held);
    }

    return null;
}

fn collect_function_lexical(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    unwrapped: *const UnwrappedStmt,
    table: *ScopeTable,
    list_context: ListContext,
) void {
    assert(unwrapped.statement < tree.count());
    assert(context.tokens.len == context.raw.len);

    const statement = unwrapped.statement;
    const name = nodes.function_name_node(tree, statement) orelse return;

    switch (list_context) {
        .function_top, .script_top => {
            if (!table.typed) return;

            var matches = table.names.find(context, tree, name);

            if (matches.next()) |held| {
                if (held.value.kind == .parameter) return;
            }

            return table.functions.insert(context, tree, outcome, name, .{ .kind = .fn_value });
        },
        else => {},
    }

    const is_plain = tree.kind_at(statement) == .function_declaration and
        !nodes.function_is_async(context, tree, statement);

    const plain_in_block = list_context == .block and is_plain;

    const bkind: BindingKind = if (plain_in_block)
        .fn_plain_block
    else if (list_context == .module_top)
        .fn_value
    else
        .fn_special_block;

    table.add(
        context,
        tree,
        outcome,
        name,
        .{ .is_erased = unwrapped.ambient, .kind = bkind },
    );
}

fn collect_import_lexicals(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    import_statement: u32,
    table: *ScopeTable,
) void {
    assert(import_statement < tree.count());
    assert(tree.kind_at(import_statement) == .import_statement);

    if (context.dialect.typed()) {
        if (import_is_type_only(context, tree, import_statement)) return;
    }

    const clause = nodes.child_first_of_kind(tree, import_statement, .import_clause) orelse return;
    var child = tree.child_first_of(clause);

    for (0..tree.count()) |_| {
        const held = child orelse break;

        switch (tree.kind_at(held)) {
            .identifier_node => {
                table.add(context, tree, outcome, held, .{ .kind = .import_value });
            },
            .namespace_import => {
                if (nodes.child_first_of_kind(tree, held, .identifier_node)) |name| {
                    table.add(context, tree, outcome, name, .{ .kind = .import_value });
                }
            },
            .named_imports => collect_named_import_lexicals(context, tree, outcome, held, table),
            else => {},
        }

        child = tree.sibling_next_of(held);
    }
}

fn collect_named_import_lexicals(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    named: u32,
    table: *ScopeTable,
) void {
    assert(named < tree.count());
    assert(tree.kind_at(named) == .named_imports);

    var child = tree.child_first_of(named);

    for (0..tree.count()) |_| {
        const specifier = child orelse break;

        child = tree.sibling_next_of(specifier);

        if (tree.kind_at(specifier) != .import_specifier) continue;

        const type_only = context.dialect.typed() and
            specifier_is_type_only(context, tree, specifier);

        if (type_only) continue;

        const local = nodes.child_last_of(tree, specifier) orelse continue;

        if (tree.kind_at(local) == .identifier_node) {
            table.add(context, tree, outcome, local, .{ .kind = .import_value });
        }
    }
}

fn add_declarators_to_table(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    declaration_statement: u32,
    table: *ScopeTable,
    value: ScopeValue,
) void {
    assert(declaration_statement < tree.count());
    assert(context.tokens.len == context.raw.len);

    var child = tree.child_first_of(declaration_statement);

    for (0..tree.count()) |_| {
        const declaration = child orelse break;

        if (tree.kind_at(declaration) == .variable_declarator) {
            if (tree.child_first_of(declaration)) |target| {
                add_pattern_to_table(context, tree, outcome, target, table, value);
            }
        }

        child = tree.sibling_next_of(declaration);
    }
}

fn add_pattern_to_table(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    pattern: u32,
    table: *ScopeTable,
    value: ScopeValue,
) void {
    assert(pattern < tree.count());
    assert(context.tokens.len == context.raw.len);

    var targets: nodes.PatternBindings = .init(tree, pattern);

    for (0..tree.count()) |_| {
        const id_node = targets.next(tree) orelse break;

        table.add(context, tree, outcome, id_node, value);
    }
}

fn check_block_variables(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    root: u32,
    table: *const ScopeTable,
    hoisted: *Hoisted,
) void {
    const scratch = context.scratch;
    const used = scratch.used;

    assert(root < tree.count());
    assert(table.released <= used);

    if (!table.hoist_checked) return;

    hoisted.collect(context, tree);

    if (hoisted.count == 0) return;

    for (Names.inserted_from(context, table.released)) |*entry| {
        var matches = hoisted.find(context, tree, .{ .name = entry.value.name, .root = root });

        for (0..hoisted.count + 1) |_| {
            const name = matches.next() orelse break;

            _ = scratch.create(u32, name) orelse return nodes.record_exhausted(outcome);
        }
    }

    const clashing = scratch.items_from(u32, used);

    std.sort.pdq(u32, clashing, {}, std.sort.asc(u32));

    var checked: ?u32 = null;

    for (clashing) |name| {
        if (checked == name) continue;

        checked = name;
        table.check_variable(context, tree, outcome, name, .variable_declaration);
    }

    scratch.release(used);
}

fn scan_hoisted_variables(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    root: u32,
    table: *const ScopeTable,
    include_top_functions: bool,
) void {
    assert(root < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (!table.hoist_checked) return;

    const scan: HoistedScan = .{
        .include_top_functions = include_top_functions,
        .root = root,
        .table = table,
    };

    var statements: nodes.Statements = .init(tree, root);

    for (0..tree.count() + 1) |_| {
        const statement = statements.next(tree) orelse break;

        step_hoisted_variable(context, tree, outcome, statement, &scan);
    }
}

fn step_hoisted_variable(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    current: u32,
    scan: *const HoistedScan,
) void {
    assert(current < tree.count());
    assert(current >= scan.root);

    switch (tree.kind_at(current)) {
        .variable_declaration => {
            check_variable_declarators(context, tree, outcome, current, scan.table);
        },
        .for_in_statement => {
            if (nodes.for_in_declaration_kind(context, tree, current) == .variable_declaration) {
                if (tree.child_first_of(current)) |target| {
                    check_variable_pattern(context, tree, outcome, target, scan.table);
                }
            }
        },
        .function_declaration, .generator_function_declaration => {
            const top_fn = scan.include_top_functions and
                parent_unwrapping_labels(tree, current) == scan.root;

            if (top_fn) {
                if (nodes.function_name_node(tree, current)) |name| {
                    scan.table.check_variable(context, tree, outcome, name, .function_declaration);
                }
            }
        },
        else => {},
    }
}

fn check_variable_declarators(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    declaration_statement: u32,
    table: *const ScopeTable,
) void {
    assert(declaration_statement < tree.count());
    assert(tree.kind_at(declaration_statement) == .variable_declaration);

    var child = tree.child_first_of(declaration_statement);

    for (0..tree.count()) |_| {
        const declaration = child orelse break;

        if (tree.kind_at(declaration) == .variable_declarator) {
            if (tree.child_first_of(declaration)) |target| {
                check_variable_pattern(context, tree, outcome, target, table);
            }
        }

        child = tree.sibling_next_of(declaration);
    }
}

fn check_variable_pattern(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    pattern: u32,
    table: *const ScopeTable,
) void {
    assert(pattern < tree.count());
    assert(context.tokens.len == context.raw.len);

    var targets: nodes.PatternBindings = .init(tree, pattern);

    for (0..tree.count()) |_| {
        const id_node = targets.next(tree) orelse break;

        table.check_variable(context, tree, outcome, id_node, .variable_declaration);
    }
}

fn parent_unwrapping_labels(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());

    var current = tree.parent_of(node) orelse return null;

    for (0..tree.count()) |_| {
        if (tree.kind_at(current) != .labeled_statement) return current;

        current = tree.parent_of(current) orelse return null;
    }

    assert(current < tree.count());

    return current;
}

fn hoisted_compatible_typed(existing: BindingKind, hoisted: HoistedKind) bool {
    assert(@backingInt(existing) <= @backingInt(BindingKind.parameter));

    return switch (existing) {
        .import_value, .namespace_type => true,
        .class_ambient, .fn_signature, .namespace_value => hoisted == .function_declaration,
        else => false,
    };
}

fn bindings_compatible(options: *const BindingPair) bool {
    assert(@backingInt(options.existing) <= @backingInt(BindingKind.parameter));
    assert(@backingInt(options.incoming) <= @backingInt(BindingKind.parameter));

    const both_parameters = options.existing == .parameter and options.incoming == .parameter;
    if (both_parameters) return true;

    const sloppy_block_functions = !options.strict and
        options.existing == .fn_plain_block and
        options.incoming == .fn_plain_block;

    if (sloppy_block_functions) return true;
    if (!options.typed) return false;
    if (options.existing == .namespace_type) return true;
    if (options.incoming == .namespace_type) return true;

    const has_import = options.existing == .import_value or options.incoming == .import_value;
    if (has_import) return options.existing != options.incoming;

    if (options.beside(.fn_signature)) |other| {
        return other == .fn_signature or
            other == .fn_value or
            other == .fn_plain_block or
            other == .fn_special_block or
            other == .namespace_value or
            other == .class_ambient;
    }

    if (options.beside(.class_ambient)) |other| {
        return other == .fn_value or
            other == .fn_plain_block or
            other == .fn_special_block or
            other == .fn_signature or
            other == .namespace_value;
    }

    if (options.beside(.namespace_value)) |other| {
        return other == .namespace_value or
            other == .fn_value or
            other == .fn_plain_block or
            other == .fn_special_block or
            other == .class_declaration or
            other == .enum_declaration;
    }

    return options.existing == .enum_declaration and options.incoming == .enum_declaration;
}

pub fn import_is_type_only(context: *const Context, tree: *const Tree, import_statement: u32) bool {
    assert(import_statement < tree.count());
    assert(tree.kind_at(import_statement) == .import_statement);

    const clause = nodes.child_first_of_kind(tree, import_statement, .import_clause) orelse
        return false;

    const start = tree.at(import_statement).token_start;
    const end = tree.at(clause).token_start;
    var position = start;

    while (position < end) : (position += 1) {
        if (position >= context.raw.len) break;
        if (context.raw[position] != .identifier) continue;
        if (tokens.ident_eql_ascii(&.{ .target = "type", .text = context.token_text(position) })) {
            return true;
        }
    }

    return false;
}

pub fn specifier_is_type_only(context: *const Context, tree: *const Tree, specifier: u32) bool {
    assert(specifier < tree.count());
    assert(context.tokens.len == context.raw.len);

    const first = tree.child_first_of(specifier) orelse return false;
    const start = tree.at(specifier).token_start;
    const end = tree.at(first).token_start;
    var position = start;

    while (position < end) : (position += 1) {
        if (position >= context.raw.len) break;
        if (context.raw[position] != .identifier) continue;
        if (tokens.ident_eql_ascii(&.{ .target = "type", .text = context.token_text(position) })) {
            return true;
        }
    }

    return false;
}

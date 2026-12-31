const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Diagnostic = @import("../../diagnostic.zig").Diagnostic;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const bindings = @import("bindings.zig");
const names = @import("names.zig");
const nodes = @import("nodes.zig");
const tokens = @import("tokens.zig");
const Tree = TreeType(Kind);

const ExportClause = struct {
    clause: u32,
    clause_type: bool,
    has_from: bool,
};

const ExportKind = enum(u8) {
    class_ambient_export,
    class_export,
    enum_export,
    fn_export,
    fn_signature_export,
    interface_export,
    namespace_type_export,
    namespace_value_export,
    type_alias_export,
    value_export,

    fn is_erased(kind: ExportKind) bool {
        assert(@backingInt(kind) <= @backingInt(ExportKind.value_export));

        return switch (kind) {
            .class_ambient_export,
            .fn_signature_export,
            .interface_export,
            .namespace_type_export,
            .type_alias_export,
            => true,
            .class_export,
            .enum_export,
            .fn_export,
            .namespace_value_export,
            .value_export,
            => false,
        };
    }
};

const ExportNames = names.TableType(ExportValue);

const ExportValue = struct {
    is_erased: bool align(4),
    kind: ExportKind,
};

const ExportTable = struct {
    names: ExportNames = .empty,
    typed: bool,

    fn add_node(
        table: *ExportTable,
        context: *const Context,
        tree: *Tree,
        outcome: *Structure,
        node: u32,
        value: ExportValue,
    ) void {
        assert(node < tree.count());
        assert(context.goal == .module);

        if (context.node_text(tree, node).len == 0) return;

        table.insert(context, tree, outcome, .{ .name = node, .node = node, .value = value });
    }

    fn add_default(
        table: *ExportTable,
        context: *const Context,
        tree: *Tree,
        outcome: *Structure,
        node: u32,
        kind: ExportKind,
    ) void {
        assert(node < tree.count());
        assert(context.goal == .module);

        table.insert(context, tree, outcome, .{
            .name = names.name_default,
            .node = node,
            .value = .{ .is_erased = kind.is_erased(), .kind = kind },
        });
    }

    fn insert(
        table: *ExportTable,
        context: *const Context,
        tree: *Tree,
        outcome: *Structure,
        exported: Exported,
    ) void {
        assert(exported.node < tree.count());
        assert(exported.name == exported.node or exported.name == names.name_default);

        var held = false;
        var matches = table.names.find(context, tree, exported.name);

        for (0..tree.count() + 1) |_| {
            const existing = matches.next() orelse break;

            const is_known = existing.value.kind == exported.value.kind and
                existing.value.is_erased == exported.value.is_erased;

            if (is_known) held = true;

            if (!exports_compatible(table.typed, &.{
                .existing = existing.value.kind,
                .incoming = exported.value.kind,
            })) {
                const start = tree.at(exported.node).token_start;
                const is_semantic = existing.value.is_erased or exported.value.is_erased;

                if (is_semantic) {
                    nodes.record_semantic(context, tree, outcome, .duplicate_export, start);
                } else {
                    nodes.record_early(context, tree, outcome, .duplicate_export, start);
                }
            }
        }

        if (held) return;

        table.names.insert(context, tree, outcome, exported.name, exported.value);
    }
};

const Exported = struct {
    name: u32,
    node: u32,
    value: ExportValue,
};

const LocalNames = names.TableType(LocalValue);
const LocalValue = struct {
    has_value: bool align(4),
};

const LocalTable = struct {
    names: LocalNames = .empty,

    fn add(
        table: *LocalTable,
        context: *const Context,
        tree: *const Tree,
        outcome: *Structure,
        node: u32,
        value: LocalValue,
    ) void {
        assert(node < tree.count());
        assert(context.goal == .module);

        if (context.node_text(tree, node).len == 0) return;

        if (table.find(context, tree, node)) |existing| {
            if (value.has_value) existing.value.has_value = true;

            return;
        }

        table.names.insert(context, tree, outcome, node, value);
    }

    fn find(
        table: *const LocalTable,
        context: *const Context,
        tree: *const Tree,
        node: u32,
    ) ?*LocalNames.Entry {
        assert(node < tree.count());
        assert(context.goal == .module);

        var matches = table.names.find(context, tree, node);

        return matches.next();
    }
};

pub fn check_module_position(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const kind: Diagnostic.Kind = if (tree.kind_at(node) == .import_statement)
        .invalid_import
    else
        .invalid_export;

    const parent = tree.parent_of(node) orelse {
        nodes.record_early(context, tree, outcome, kind, tree.at(node).token_start);

        return;
    };

    const parent_kind = tree.kind_at(parent);

    if (!context.dialect.typed()) {
        const valid = parent_kind == .program and context.goal == .module;

        if (!valid) {
            nodes.record_early(context, tree, outcome, kind, tree.at(node).token_start);
        }

        return;
    }

    if (parent_kind == .program) {
        if (!file_allows_module_form(context, tree, node)) {
            nodes.record_early(context, tree, outcome, kind, tree.at(node).token_start);
        }

        return;
    }

    const exported_import = parent_kind == .export_statement and
        tree.kind_at(node) == .import_statement;

    if (exported_import) {
        if (nodes.child_first_of_kind(tree, node, .import_require_clause) != null) return;
    }

    if (parent_kind == .statement_block) {
        if (tree.parent_of(parent)) |grand| {
            switch (tree.kind_at(grand)) {
                .module, .internal_module, .ambient_declaration => return,
                else => {},
            }
        }
    }

    const start = tree.at(node).token_start;
    const is_declared = parent_kind == .ambient_declaration and kind == .invalid_import;

    if (is_declared) {
        nodes.record_semantic(context, tree, outcome, kind, start);
    } else {
        nodes.record_early(context, tree, outcome, kind, start);
    }
}

fn file_allows_module_form(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.dialect.typed());

    if (context.ambient) return true;

    return switch (context.goal) {
        .commonjs => !is_source_phase_import(context, tree, node),
        .module => true,
        .script => is_ts_script_module_form(context, tree, node),
    };
}

fn is_source_phase_import(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.dialect.typed());

    if (tree.kind_at(node) != .import_statement) return false;

    const clause = nodes.child_first_of_kind(tree, node, .import_clause) orelse return false;
    const child_first = tree.child_first_of(clause) orelse return false;
    const token_first = nodes.node_first_significant_token(context, tree, clause) orelse {
        return false;
    };

    if (token_first >= tree.at(child_first).token_start) return false;
    return std.mem.eql(u8, context.token_text(token_first), "source");
}

fn is_ts_script_module_form(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.dialect.typed());

    if (tree.kind_at(node) == .import_statement) {
        return nodes.child_first_of_kind(tree, node, .import_require_clause) != null;
    }

    if (nodes.node_has_direct_token(context, tree, node, .equal)) return true;

    const first = nodes.node_first_significant_token(context, tree, node) orelse return false;
    var position = first + 1;
    const limit = @min(tree.at(node).token_end, @as(u32, @intCast(context.raw.len)));

    while (position < limit) : (position += 1) {
        if (context.raw[position] == .comment) continue;
        return context.raw[position] == .identifier and
            std.mem.eql(u8, context.token_text(position), "as");
    }

    return false;
}

pub fn check_import_attribute(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .import_attribute);

    const first = nodes.node_first_significant_token(context, tree, node) orelse return;

    if (context.raw[first] != .with_keyword) {
        nodes.record_early(context, tree, outcome, .invalid_import, first);
    }

    const object = nodes.child_first_of_kind(tree, node, .object) orelse return;
    const released = context.scratch.used;
    defer context.scratch.release(released);

    var keys: LocalNames = .empty;
    var child = tree.child_first_of(object);

    for (0..tree.count()) |_| {
        const entry = child orelse break;

        check_import_attribute_entry(context, tree, outcome, entry, &keys);

        child = tree.sibling_next_of(entry);
    }
}

fn check_import_attribute_entry(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    entry: u32,
    keys: *LocalNames,
) void {
    assert(entry < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (tree.kind_at(entry) != .pair) {
        nodes.record_early(context, tree, outcome, .invalid_import, tree.at(entry).token_start);

        return;
    }

    const key = tree.child_first_of(entry) orelse return;
    const value = tree.sibling_next_of(key) orelse return;
    const key_kind = tree.kind_at(key);
    const valid_key = key_kind == .property_identifier or key_kind == .string_node;

    if (valid_key) {
        var matches = keys.find(context, tree, key);

        if (matches.next() == null) {
            keys.insert(context, tree, outcome, key, .{ .has_value = true });
        } else {
            nodes.record_early(
                context,
                tree,
                outcome,
                .duplicate_property,
                tree.at(key).token_start,
            );
        }
    } else {
        nodes.record_early(context, tree, outcome, .invalid_import, tree.at(key).token_start);
    }

    if (tree.kind_at(value) != .string_node) {
        nodes.record_early(context, tree, outcome, .invalid_import, tree.at(value).token_start);
    }
}

pub fn check_import_specifier(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    specifier: u32,
) void {
    assert(specifier < tree.count());
    assert(tree.kind_at(specifier) == .import_specifier);

    const first = tree.child_first_of(specifier) orelse return;
    const last = nodes.child_last_of(tree, specifier) orelse return;

    if (first != last) {
        if (tree.kind_at(first) == .string_node) {
            if (tokens.string_has_lone_surrogate(context.node_text(tree, first))) {
                const start = tree.at(first).token_start;

                nodes.record_early(context, tree, outcome, .invalid_import, start);
            }
        }
    }

    if (tree.kind_at(last) != .identifier_node) {
        context.record_at(tree, outcome, .expected_identifier, tree.at(last).token_start);

        return;
    }

    const text = context.node_text(tree, last);
    const bad_word = tokens.is_always_reserved(text) or
        tokens.is_strict_reserved(text) or
        tokens.ident_eql_ascii(&.{ .target = "await", .text = text });

    if (bad_word) {
        nodes.record_early(context, tree, outcome, .invalid_identifier, tree.at(last).token_start);

        return;
    }

    if (tokens.is_eval_or_arguments(text)) {
        const type_only = context.dialect.typed() and
            is_specifier_type_only(context, tree, specifier);

        if (!type_only) {
            const start = tree.at(last).token_start;

            nodes.record_early(context, tree, outcome, .invalid_identifier, start);
        }
    }
}

fn is_specifier_type_only(context: *const Context, tree: *const Tree, specifier: u32) bool {
    assert(specifier < tree.count());
    assert(context.dialect.typed());

    if (bindings.specifier_is_type_only(context, tree, specifier)) return true;

    const named = tree.parent_of(specifier) orelse return false;
    const clause = tree.parent_of(named) orelse return false;
    const statement = tree.parent_of(clause) orelse return false;
    if (tree.kind_at(statement) != .import_statement) return false;
    return bindings.import_is_type_only(context, tree, statement);
}

pub fn check_export_statement(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .export_statement);

    if (nodes.child_first_of_kind(tree, node, .namespace_export)) |ns| {
        if (nodes.child_first_of_kind(tree, ns, .string_node)) |string| {
            if (tokens.string_has_lone_surrogate(context.node_text(tree, string))) {
                const start = tree.at(string).token_start;

                nodes.record_early(context, tree, outcome, .invalid_export, start);
            }
        }

        return;
    }

    const clause = nodes.child_first_of_kind(tree, node, .export_clause) orelse return;
    const has_from = nodes.child_first_of_kind(tree, node, .string_node) != null;
    var child = tree.child_first_of(clause);

    for (0..tree.count()) |_| {
        const specifier = child orelse break;

        if (tree.kind_at(specifier) == .export_specifier) {
            check_export_specifier(context, tree, outcome, specifier, has_from);
        }

        child = tree.sibling_next_of(specifier);
    }
}

fn check_export_specifier(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    specifier: u32,
    has_from: bool,
) void {
    assert(specifier < tree.count());
    assert(tree.kind_at(specifier) == .export_specifier);

    const first = tree.child_first_of(specifier) orelse return;
    const second = tree.sibling_next_of(first);

    if (second) |exported| {
        if (tree.kind_at(exported) == .string_node) {
            if (tokens.string_has_lone_surrogate(context.node_text(tree, exported))) {
                const start = tree.at(exported).token_start;

                nodes.record_early(context, tree, outcome, .invalid_export, start);
            }
        }
    }

    if (has_from) {
        if (tree.kind_at(first) == .string_node) {
            if (tokens.string_has_lone_surrogate(context.node_text(tree, first))) {
                const start = tree.at(first).token_start;

                nodes.record_early(context, tree, outcome, .invalid_export, start);
            }
        }

        return;
    }

    if (tree.kind_at(first) != .identifier_node) {
        context.record_at(tree, outcome, .expected_identifier, tree.at(first).token_start);

        return;
    }

    const text = context.node_text(tree, first);
    const bad = tokens.is_always_reserved(text) or
        tokens.is_strict_reserved(text) or
        tokens.ident_eql_ascii(&.{ .target = "await", .text = text });

    if (bad) {
        nodes.record_early(context, tree, outcome, .invalid_identifier, tree.at(first).token_start);
    }
}

pub fn check_module_exports(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    program_node: u32,
) void {
    assert(program_node < tree.count());
    assert(tree.kind_at(program_node) == .program);

    if (context.goal != .module) return;

    const released = context.scratch.used;
    defer context.scratch.release(released);

    var locals: LocalTable = .{};
    var exports: ExportTable = .{ .typed = context.dialect.typed() };

    collect_module_locals(context, tree, outcome, program_node, &locals);
    collect_module_hoisted_variables(context, tree, outcome, program_node, &locals);

    if (outcome.* != .complete) return;

    var child = tree.child_first_of(program_node);

    for (0..tree.count()) |_| {
        const statement = child orelse break;

        const exporting = tree.kind_at(statement) == .export_statement and
            !context.interrupted(tree, statement);

        if (exporting) {
            check_module_export_statement(context, tree, outcome, statement, &exports, &locals);
        }

        child = tree.sibling_next_of(statement);
    }
}

fn check_module_export_statement(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    statement: u32,
    exports: *ExportTable,
    locals: *const LocalTable,
) void {
    assert(statement < tree.count());
    assert(tree.kind_at(statement) == .export_statement);

    if (nodes.node_has_direct_token(context, tree, statement, .default_keyword)) {
        const inner = child_non_decorator_first(tree, statement);
        const ekind: ExportKind = if (inner) |held|
            export_kind_of(context, tree, held)
        else
            .value_export;

        exports.add_default(context, tree, outcome, statement, ekind);

        return;
    }

    if (nodes.child_first_of_kind(tree, statement, .namespace_export)) |ns| {
        if (tree.child_first_of(ns)) |name| {
            exports.add_node(
                context,
                tree,
                outcome,
                name,
                .{ .is_erased = false, .kind = .value_export },
            );
        }

        return;
    }

    if (nodes.child_first_of_kind(tree, statement, .export_clause)) |clause| {
        const has_from = nodes.child_first_of_kind(tree, statement, .string_node) != null;
        const clause_type = context.dialect.typed() and
            export_clause_is_type_only(context, tree, .{
                .clause = clause,
                .statement = statement,
            });

        const information: ExportClause = .{
            .clause = clause,
            .clause_type = clause_type,
            .has_from = has_from,
        };

        check_export_clause_entries(context, tree, outcome, &information, exports, locals);

        return;
    }

    if (nodes.node_has_direct_token(context, tree, statement, .star)) return;

    if (context.dialect.typed()) {
        if (is_ts_script_module_form(context, tree, statement)) return;
    }

    const inner = child_non_decorator_first(tree, statement) orelse return;

    add_exported_declaration(context, tree, outcome, inner, exports);
}

fn check_export_clause_entries(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    information: *const ExportClause,
    exports: *ExportTable,
    locals: *const LocalTable,
) void {
    assert(information.clause < tree.count());
    assert(tree.kind_at(information.clause) == .export_clause);

    var child = tree.child_first_of(information.clause);

    for (0..tree.count()) |_| {
        const specifier = child orelse break;

        child = tree.sibling_next_of(specifier);

        if (tree.kind_at(specifier) != .export_specifier) continue;

        const local = tree.child_first_of(specifier) orelse continue;
        const exported = nodes.child_last_of(tree, specifier) orelse continue;
        const is_local = !information.has_from and tree.kind_at(local) == .identifier_node;
        const declared = if (is_local) locals.find(context, tree, local) else null;

        const is_type = information.clause_type or (context.dialect.typed() and
            bindings.specifier_is_type_only(context, tree, specifier));

        const is_erased = is_type or (context.dialect.typed() and
            declared != null and
            export_is_repeated(context, tree, declared.?, exported));

        exports.add_node(
            context,
            tree,
            outcome,
            exported,
            .{ .is_erased = is_erased, .kind = if (is_type) .type_alias_export else .value_export },
        );

        const is_undefined = is_local and declared == null and !context.faulted();
        if (!is_undefined) continue;

        const start = tree.at(local).token_start;

        if (is_type) {
            nodes.record_semantic(context, tree, outcome, .undefined_export, start);
        } else {
            nodes.record_early(context, tree, outcome, .undefined_export, start);
        }
    }
}

fn export_is_repeated(
    context: *const Context,
    tree: *const Tree,
    declared: *const LocalNames.Entry,
    exported: u32,
) bool {
    assert(exported < tree.count());
    assert(context.dialect.typed());

    if (!declared.value.has_value) return true;

    const statement = statement_of(tree, declared.name) orelse return false;
    if (tree.kind_at(statement) != .export_statement) return false;

    const is_default = nodes.node_has_direct_token(context, tree, statement, .default_keyword);
    const name = if (is_default) names.name_default else declared.name;

    return tokens.name_eql(&.{
        .first = names.name_atom(context, tree, name),
        .second = names.name_atom(context, tree, exported),
    });
}

fn statement_of(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(tree.kind_at(node).is_node());

    var held = node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(held) orelse return null;
        if (tree.kind_at(parent) == .program) return held;

        held = parent;
    }

    return null;
}

fn export_clause_is_type_only(
    context: *const Context,
    tree: *const Tree,
    options: struct { clause: u32, statement: u32 },
) bool {
    assert(options.statement < tree.count());
    assert(options.clause < tree.count());

    const start = tree.at(options.statement).token_start;
    const end = tree.at(options.clause).token_start;
    var position = start;

    while (position < end) : (position += 1) {
        if (position >= context.raw.len) break;
        if (context.raw[position] != .identifier) continue;
        if (std.mem.eql(u8, context.token_text(position), "type")) return true;
    }

    return false;
}

fn add_exported_declaration(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    root: u32,
    exports: *ExportTable,
) void {
    assert(root < tree.count());
    assert(context.tokens.len == context.raw.len);

    const is_declared = tree.kind_at(root) == .ambient_declaration;
    const is_ambient = is_declared or context.ambient;

    const declaration = if (is_declared)
        child_non_decorator_first(tree, root) orelse return
    else
        root;

    switch (tree.kind_at(declaration)) {
        .lexical_declaration, .variable_declaration => {
            add_exported_declarators(context, tree, outcome, declaration, is_ambient, exports);
        },
        else => {
            const name = nodes.declaration_name(tree, declaration) orelse return;
            const kind = export_kind_of(context, tree, root);
            const is_erased = is_ambient or kind.is_erased();

            exports.add_node(
                context,
                tree,
                outcome,
                name,
                .{ .is_erased = is_erased, .kind = kind },
            );
        },
    }
}

fn add_exported_declarators(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    declaration: u32,
    is_ambient: bool,
    exports: *ExportTable,
) void {
    assert(declaration < tree.count());
    assert(context.tokens.len == context.raw.len);

    var child = tree.child_first_of(declaration);

    for (0..tree.count()) |_| {
        const item = child orelse break;

        if (tree.kind_at(item) == .variable_declarator) {
            if (tree.child_first_of(item)) |target| {
                var targets: nodes.PatternBindings = .init(tree, target);

                for (0..tree.count()) |_| {
                    const id_node = targets.next(tree) orelse break;

                    exports.add_node(
                        context,
                        tree,
                        outcome,
                        id_node,
                        .{ .is_erased = is_ambient, .kind = .value_export },
                    );
                }
            }
        }

        child = tree.sibling_next_of(item);
    }
}

fn collect_module_locals(
    context: *const Context,
    tree: *const Tree,
    outcome: *Structure,
    program_node: u32,
    locals: *LocalTable,
) void {
    assert(program_node < tree.count());
    assert(tree.kind_at(program_node) == .program);

    var child = tree.child_first_of(program_node);

    for (0..tree.count()) |_| {
        const statement = child orelse break;

        collect_statement_local(context, tree, outcome, statement, locals);

        child = tree.sibling_next_of(statement);
    }
}

fn collect_statement_local(
    context: *const Context,
    tree: *const Tree,
    outcome: *Structure,
    root_statement: u32,
    locals: *LocalTable,
) void {
    assert(root_statement < tree.count());
    assert(context.tokens.len == context.raw.len);

    const statement = unwrap_local_statement(tree, root_statement) orelse return;

    if (context.dialect.typed()) {
        if (tree.kind_at(statement) == .statement_block) {
            if (tree.parent_of(statement)) |parent| {
                if (tree.kind_at(parent) == .ambient_declaration) {
                    collect_global_block_locals(context, tree, outcome, statement, locals);

                    return;
                }
            }
        }

        const global_module = tree.kind_at(statement) == .module and
            module_is_global(context, tree, statement);

        if (global_module) {
            if (nodes.child_first_of_kind(tree, statement, .statement_block)) |block| {
                collect_global_block_locals(context, tree, outcome, block, locals);
            }

            return;
        }
    }

    collect_unwrapped_local(context, tree, outcome, statement, locals);
}

fn unwrap_local_statement(tree: *const Tree, root_statement: u32) ?u32 {
    assert(root_statement < tree.count());

    var statement = root_statement;

    for (0..4) |_| {
        const kind = tree.kind_at(statement);
        const wrapper = kind == .export_statement or kind == .ambient_declaration;

        if (wrapper) {
            statement = child_non_decorator_first(tree, statement) orelse return null;

            continue;
        }

        if (kind == .expression_statement) {
            const inner = tree.child_first_of(statement) orelse return null;
            if (tree.kind_at(inner) != .internal_module) return null;

            statement = inner;

            continue;
        }

        break;
    }

    assert(statement < tree.count());

    return statement;
}

fn module_is_global(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .module);

    const first = nodes.node_first_significant_token(context, tree, node) orelse return false;

    return context.raw[first] == .identifier and
        std.mem.eql(u8, context.token_text(first), "global");
}

fn collect_global_block_locals(
    context: *const Context,
    tree: *const Tree,
    outcome: *Structure,
    block: u32,
    locals: *LocalTable,
) void {
    assert(block < tree.count());
    assert(tree.kind_at(block) == .statement_block);

    var child = tree.child_first_of(block);

    for (0..tree.count()) |_| {
        const member = child orelse break;

        if (unwrap_local_statement(tree, member)) |unwrapped| {
            collect_unwrapped_local(context, tree, outcome, unwrapped, locals);
        }

        child = tree.sibling_next_of(member);
    }
}

fn collect_unwrapped_local(
    context: *const Context,
    tree: *const Tree,
    outcome: *Structure,
    statement: u32,
    locals: *LocalTable,
) void {
    assert(statement < tree.count());
    assert(context.tokens.len == context.raw.len);

    switch (tree.kind_at(statement)) {
        .lexical_declaration, .variable_declaration => {
            add_declaration_locals(context, tree, outcome, statement, locals);
        },
        .import_alias => {
            if (nodes.child_first_of_kind(tree, statement, .identifier_node)) |name| {
                locals.add(context, tree, outcome, name, .{ .has_value = true });
            }
        },
        .import_statement => collect_import_locals(context, tree, outcome, statement, locals),
        .interface_declaration, .type_alias_declaration => {
            if (nodes.declaration_name(tree, statement)) |name| {
                locals.add(context, tree, outcome, name, .{ .has_value = false });
            }
        },
        else => {
            if (nodes.declaration_name(tree, statement)) |name| {
                locals.add(context, tree, outcome, name, .{ .has_value = true });
            }
        },
    }
}

fn add_declaration_locals(
    context: *const Context,
    tree: *const Tree,
    outcome: *Structure,
    declaration_statement: u32,
    locals: *LocalTable,
) void {
    assert(declaration_statement < tree.count());
    assert(context.tokens.len == context.raw.len);

    var child = tree.child_first_of(declaration_statement);

    for (0..tree.count()) |_| {
        const item = child orelse break;

        if (tree.kind_at(item) == .variable_declarator) {
            if (tree.child_first_of(item)) |target| {
                add_target_locals(context, tree, outcome, target, locals);
            }
        }

        child = tree.sibling_next_of(item);
    }
}

fn add_target_locals(
    context: *const Context,
    tree: *const Tree,
    outcome: *Structure,
    target: u32,
    locals: *LocalTable,
) void {
    assert(target < tree.count());
    assert(context.goal == .module);

    var targets: nodes.PatternBindings = .init(tree, target);

    for (0..tree.count()) |_| {
        const id_node = targets.next(tree) orelse break;

        locals.add(context, tree, outcome, id_node, .{ .has_value = true });
    }
}

fn collect_import_locals(
    context: *const Context,
    tree: *const Tree,
    outcome: *Structure,
    statement: u32,
    locals: *LocalTable,
) void {
    assert(statement < tree.count());
    assert(tree.kind_at(statement) == .import_statement);

    if (nodes.child_first_of_kind(tree, statement, .import_require_clause)) |request| {
        if (nodes.child_first_of_kind(tree, request, .identifier_node)) |name| {
            locals.add(context, tree, outcome, name, .{ .has_value = true });
        }

        return;
    }

    const clause = nodes.child_first_of_kind(tree, statement, .import_clause) orelse return;

    const is_type = context.dialect.typed() and
        bindings.import_is_type_only(context, tree, statement);
    const value: LocalValue = .{ .has_value = !is_type };
    var child = tree.child_first_of(clause);

    for (0..tree.count()) |_| {
        const held = child orelse break;

        switch (tree.kind_at(held)) {
            .identifier_node => locals.add(context, tree, outcome, held, value),
            .namespace_import => {
                if (nodes.child_first_of_kind(tree, held, .identifier_node)) |name| {
                    locals.add(context, tree, outcome, name, value);
                }
            },
            .named_imports => {
                collect_named_import_locals(context, tree, outcome, held, is_type, locals);
            },
            else => {},
        }

        child = tree.sibling_next_of(held);
    }
}

fn collect_named_import_locals(
    context: *const Context,
    tree: *const Tree,
    outcome: *Structure,
    named_imports: u32,
    is_type: bool,
    locals: *LocalTable,
) void {
    assert(named_imports < tree.count());
    assert(tree.kind_at(named_imports) == .named_imports);

    var specifier = tree.child_first_of(named_imports);

    for (0..tree.count()) |_| {
        const item = specifier orelse break;

        specifier = tree.sibling_next_of(item);

        if (tree.kind_at(item) != .import_specifier) continue;

        const local = nodes.child_last_of(tree, item) orelse continue;

        if (tree.kind_at(local) == .identifier_node) {
            const is_type_item = is_type or (context.dialect.typed() and
                bindings.specifier_is_type_only(context, tree, item));

            locals.add(context, tree, outcome, local, .{ .has_value = !is_type_item });
        }
    }
}

fn collect_module_hoisted_variables(
    context: *const Context,
    tree: *const Tree,
    outcome: *Structure,
    program_node: u32,
    locals: *LocalTable,
) void {
    assert(program_node < tree.count());
    assert(tree.kind_at(program_node) == .program);

    var statements: nodes.Statements = .init(tree, program_node);

    for (0..tree.count() + 1) |_| {
        const statement = statements.next(tree) orelse break;

        switch (tree.kind_at(statement)) {
            .for_in_statement => {
                const declared = nodes.for_in_declaration_kind(context, tree, statement);
                if (declared != .variable_declaration) continue;

                const target = tree.child_first_of(statement) orelse continue;

                add_target_locals(context, tree, outcome, target, locals);
            },
            .variable_declaration => add_declaration_locals(
                context,
                tree,
                outcome,
                statement,
                locals,
            ),
            else => {},
        }
    }
}

fn export_kind_of(context: *const Context, tree: *const Tree, node: u32) ExportKind {
    assert(node < tree.count());

    var declaration = node;
    var is_ambient = context.ambient;

    if (tree.kind_at(declaration) == .ambient_declaration) {
        is_ambient = true;
        declaration = child_non_decorator_first(tree, declaration) orelse return .value_export;
    }

    const kind = tree.kind_at(declaration);

    assert(kind.is_node());

    return switch (kind) {
        .abstract_class_declaration, .class_declaration => if (is_ambient)
            .class_ambient_export
        else
            .class_export,
        .enum_declaration => .enum_export,
        .function_declaration, .function_expression => .fn_export,
        .generator_function, .generator_function_declaration => .fn_export,
        .function_signature => .fn_signature_export,
        .interface_declaration => .interface_export,
        .internal_module, .module => if (nodes.namespace_is_type_only(context, tree, declaration))
            .namespace_type_export
        else
            .namespace_value_export,
        .type_alias_declaration => .type_alias_export,
        else => .value_export,
    };
}

fn exports_compatible(
    typed: bool,
    options: *const struct { existing: ExportKind, incoming: ExportKind },
) bool {
    assert(@backingInt(options.existing) <= @backingInt(ExportKind.value_export));
    assert(@backingInt(options.incoming) <= @backingInt(ExportKind.value_export));

    if (!typed) return false;
    if (options.existing == .interface_export) return true;
    if (options.incoming == .interface_export) return true;
    if (options.existing == .namespace_type_export) return true;
    if (options.incoming == .namespace_type_export) return true;

    const has_type_alias = options.existing == .type_alias_export or
        options.incoming == .type_alias_export;

    if (has_type_alias) return options.existing != options.incoming;

    const has_fn_signature = options.existing == .fn_signature_export or
        options.incoming == .fn_signature_export;

    if (has_fn_signature) {
        const other = if (options.existing == .fn_signature_export)
            options.incoming
        else
            options.existing;

        return other == .fn_signature_export or
            other == .fn_export or
            other == .namespace_value_export or
            other == .class_ambient_export;
    }

    const has_class_ambient = options.existing == .class_ambient_export or
        options.incoming == .class_ambient_export;

    if (has_class_ambient) {
        const other = if (options.existing == .class_ambient_export)
            options.incoming
        else
            options.existing;

        return other == .fn_export or other == .fn_signature_export or
            other == .namespace_value_export;
    }

    const has_namespace_value = options.existing == .namespace_value_export or
        options.incoming == .namespace_value_export;

    if (has_namespace_value) {
        const other = if (options.existing == .namespace_value_export)
            options.incoming
        else
            options.existing;

        return other == .namespace_value_export or
            other == .fn_export or
            other == .class_export or
            other == .enum_export;
    }

    return options.existing == .enum_export and options.incoming == .enum_export;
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

const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Diagnostic = @import("../../diagnostic.zig").Diagnostic;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const nodes = @import("../check_ecmascript.zig").nodes;
const scan = @import("scan.zig");
const Tree = TreeType(Kind);
const wrappers_max = 4;

pub fn check_file(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    module_file: bool,
) void {
    assert(context.dialect.typed());
    assert(context.tokens.len == context.raw.len);

    if (tree.count() == 0) return;

    check_module_exports(context, tree, outcome, 0);

    if (!module_file) {
        if (!context.module_extension) {
            check_script_global_names(context, tree, outcome, 0);
        }
    }

    if (!context.ambient) return;

    var child = tree.child_first_of(0);

    for (0..tree.count()) |_| {
        const held = child orelse break;

        check_dts_top_level(context, tree, outcome, held);

        child = tree.sibling_next_of(held);
    }
}

pub fn check_node(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    module_file: bool,
) void {
    assert(node < tree.count());
    assert(context.dialect.typed());

    switch (tree.kind_at(node)) {
        .ambient_declaration => check_ambient_declaration(
            context,
            tree,
            outcome,
            node,
            module_file,
        ),
        .module => check_module_declaration(context, tree, outcome, node, module_file),
        .internal_module => check_internal_module(context, tree, outcome, node),
        .expression_statement => check_bare_global(context, tree, outcome, node),
        .import_statement, .import_alias => check_import_placement(context, tree, outcome, node),
        .export_statement => check_export_statement(context, tree, outcome, node, module_file),
        .function_declaration, .generator_function_declaration, .method_definition => {
            if (scan.in_ambient_context(context, tree, node)) {
                const start = tree.at(node).token_start;

                scan.record_early(context, tree, outcome, .invalid_ambient_declaration, start);
            }
        },
        .function_signature, .method_signature, .abstract_method_signature => {
            check_signature_ambient(context, tree, outcome, node);
        },
        .lexical_declaration => check_ambient_using(context, tree, outcome, node),
        .variable_declarator => check_ambient_declarator(context, tree, outcome, node),
        .public_field_definition => check_ambient_field(context, tree, outcome, node),
        else => {},
    }
}

fn check_dts_top_level(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(context.ambient);
    assert(node < tree.count());

    switch (tree.kind_at(node)) {
        .ambient_declaration,
        .export_statement,
        .import_alias,
        .import_statement,
        .interface_declaration,
        .type_alias_declaration,
        => {},
        else => {
            const start = tree.at(node).token_start;

            scan.record_semantic(context, tree, outcome, .invalid_ambient_declaration, start);
        },
    }
}

fn check_ambient_declaration(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    module_file: bool,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .ambient_declaration);

    if (tree.parent_of(node) == null) return;
    const start = tree.at(node).token_start;

    if (!ambient_position_allowed(tree, node)) {
        scan.record_semantic(context, tree, outcome, .invalid_ambient_declaration, start);

        return;
    }

    if (nested_in_ambient(context, tree, node)) {
        scan.record_semantic(context, tree, outcome, .invalid_ambient_declaration, start);

        return;
    }

    const child = tree.child_first_of(node) orelse return;

    switch (tree.kind_at(child)) {
        .import_alias, .import_statement => {
            scan.record_semantic(context, tree, outcome, .invalid_ambient_declaration, start);
        },
        .ambient_declaration, .export_statement => {
            scan.record_early(context, tree, outcome, .invalid_ambient_declaration, start);
        },
        .statement_block => {
            const parent_kind = tree.kind_at(tree.parent_of(node).?);
            const at_top = parent_kind == .program or parent_kind == .export_statement;
            const is_module = module_file or context.module_extension;
            const is_augmentation = at_top and is_module;

            if (!is_augmentation) {
                const block_start = tree.at(child).token_start;

                const word = scan.significant_previous(context, .{
                    .floor = start,
                    .from = block_start,
                }) orelse start;

                scan.record_semantic(context, tree, outcome, .invalid_ambient_declaration, word);
            }

            check_module_not_exported(context, tree, outcome, child);

            check_ambient_block(context, tree, outcome, child, .{
                .forbid_relative = false,
                .is_global = true,
            });
        },
        else => {},
    }
}

fn ambient_position_allowed(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .ambient_declaration);

    const parent = tree.parent_of(node) orelse return false;
    const container = if (tree.kind_at(parent) == .export_statement)
        tree.parent_of(parent) orelse return false
    else
        parent;

    return is_module_body(tree, container);
}

fn nested_in_ambient(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .ambient_declaration);

    const parent = tree.parent_of(node) orelse return false;

    if (context.ambient) {
        const parent_kind = tree.kind_at(parent);
        if (parent_kind == .program) return false;

        if (parent_kind == .export_statement) {
            const grand = tree.parent_of(parent) orelse return false;
            return tree.kind_at(grand) != .program;
        }

        return true;
    }

    return scan.in_ambient_context(context, tree, parent);
}

fn check_module_declaration(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    module_file: bool,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .module);

    const start = tree.at(node).token_start;
    const name = tree.child_first_of(node) orelse return;
    const is_global = std.mem.eql(u8, context.token_text(start), "global");
    const is_always_visible = is_global or tree.kind_at(name) == .string_node;

    if (is_always_visible) {
        check_module_not_exported(context, tree, outcome, node);
    }

    if (is_global) {
        check_global_augmentation(context, tree, outcome, node, module_file);

        return;
    }

    const name_start = tree.at(name).token_start;

    if (tree.kind_at(name) != .string_node) {
        scan.record_semantic(context, tree, outcome, .namespace_keyword_required, name_start);

        return;
    }

    if (in_augmentation_body(tree, node, module_file)) {
        const body = scan.child_of_kind(tree, node, .statement_block) orelse return;

        check_ambient_block(context, tree, outcome, body, .{
            .forbid_relative = false,
            .is_global = false,
        });

        return;
    }

    const at_top = is_top_level(tree, node);
    const is_ambient = scan.in_ambient_context(context, tree, node);
    const is_misplaced = !at_top or !is_ambient;

    if (is_misplaced) {
        scan.record_semantic(context, tree, outcome, .invalid_ambient_declaration, name_start);

        if (at_top) return;
    }

    const raw_name = scan.unquote_string(context.node_text(tree, name));
    const relative_disallowed = !module_file and scan.is_relative_module_name(raw_name);

    if (relative_disallowed) {
        scan.record_semantic(context, tree, outcome, .invalid_ambient_declaration, name_start);
    }

    const body = scan.child_of_kind(tree, node, .statement_block) orelse {
        return check_shorthand_module_end(context, tree, outcome, node);
    };

    check_ambient_block(context, tree, outcome, body, .{
        .forbid_relative = !module_file,
        .is_global = false,
    });
}

fn check_module_not_exported(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(context.dialect.typed());

    var current = tree.parent_of(node) orelse return;

    for (0..wrappers_max) |_| {
        switch (tree.kind_at(current)) {
            .ambient_declaration => current = tree.parent_of(current) orelse return,
            .export_statement => {
                const start = tree.at(current).token_start;

                scan.record_semantic(context, tree, outcome, .invalid_ambient_declaration, start);

                return;
            },
            else => return,
        }
    }
}

fn check_global_augmentation(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    module_file: bool,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .module);

    if (!in_augmentation_body(tree, node, module_file)) {
        const start = tree.at(node).token_start;

        scan.record_semantic(context, tree, outcome, .invalid_ambient_declaration, start);

        return;
    }

    const body = scan.child_of_kind(tree, node, .statement_block) orelse return;

    check_ambient_block(context, tree, outcome, body, .{
        .forbid_relative = false,
        .is_global = true,
    });
}

fn in_augmentation_body(tree: *const Tree, node: u32, module_file: bool) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .module);

    if (module_file) return false;
    const parent = tree.parent_of(node) orelse return false;
    if (tree.kind_at(parent) != .statement_block) return false;

    const outer = tree.parent_of(parent) orelse return false;
    if (tree.kind_at(outer) != .module) return false;

    const outer_name = tree.child_first_of(outer) orelse return false;
    if (tree.kind_at(outer_name) != .string_node) return false;
    return is_top_level(tree, outer);
}

fn is_top_level(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .module);

    var container = tree.parent_of(node) orelse return false;

    for (0..wrappers_max) |_| {
        switch (tree.kind_at(container)) {
            .ambient_declaration, .export_statement => {
                container = tree.parent_of(container) orelse return false;
            },
            else => break,
        }
    }

    return tree.kind_at(container) == .program;
}

fn check_shorthand_module_end(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .module);

    const span = tree.at(node);

    const last = scan.significant_previous(context, .{
        .floor = span.token_start,
        .from = span.token_end,
    }) orelse return;

    if (context.raw[last] == .semicolon) return;

    const limit: u32 = @intCast(context.raw.len);

    const next = scan.significant_next(context, .{
        .from = span.token_end,
        .limit = limit,
    }) orelse return;

    const terminates = context.raw[next] == .semicolon or
        context.raw[next] == .brace_close or
        scan.line_break_between(context, .{ .first = last, .second = next });

    if (!terminates) {
        scan.record_early(context, tree, outcome, .invalid_ambient_declaration, next);
    }
}

fn check_internal_module(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .internal_module);

    const container = module_container(tree, node) orelse return;

    if (!is_module_body(tree, container)) {
        scan.record_semantic(
            context,
            tree,
            outcome,
            .invalid_declaration,
            tree.at(node).token_start,
        );
    }

    const body = scan.child_of_kind(tree, node, .statement_block) orelse return;
    const is_ambient = scan.in_ambient_context(context, tree, node);

    check_namespace_body(context, tree, outcome, body, is_ambient);
}

fn check_namespace_body(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    body: u32,
    is_ambient: bool,
) void {
    assert(body < tree.count());
    assert(tree.kind_at(body) == .statement_block);

    var child = tree.child_first_of(body);

    for (0..tree.count()) |_| {
        const held = child orelse break;
        const kind = tree.kind_at(held);

        if (is_ambient) {
            if (!is_ambient_member(tree, held)) {
                const start = tree.at(held).token_start;

                scan.record_semantic(context, tree, outcome, .invalid_ambient_declaration, start);
            }
        }

        if (kind == .import_statement) {
            const start = tree.at(held).token_start;

            scan.record_semantic(context, tree, outcome, .invalid_import, start);
        }

        if (kind == .export_statement) {
            check_namespace_export(context, tree, outcome, held, is_ambient);
        }

        child = tree.sibling_next_of(held);
    }
}

fn check_namespace_export(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    is_ambient: bool,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .export_statement);

    const start = tree.at(node).token_start;

    if (scan.child_of_kind(tree, node, .import_statement)) |imp| {
        const target = if (scan.child_of_kind(tree, imp, .import_require_clause)) |request|
            scan.child_of_kind(tree, request, .string_node) orelse request
        else
            imp;

        scan.record_semantic(context, tree, outcome, .invalid_import, tree.at(target).token_start);

        return;
    }

    if (scan.is_export_assignment(context, tree, node)) {
        if (is_ambient) {
            scan.record_semantic(context, tree, outcome, .invalid_export, start);
        } else {
            scan.record_early(context, tree, outcome, .invalid_export, start);
        }

        return;
    }

    if (scan.has_child_kind(tree, node, .namespace_export)) {
        scan.record_semantic(context, tree, outcome, .invalid_export, start);

        return;
    }

    if (scan.has_child_kind(tree, node, .export_clause)) {
        const has_from = scan.has_child_kind(tree, node, .string_node);
        const disallowed = !is_ambient or has_from;

        if (disallowed) {
            scan.record_semantic(context, tree, outcome, .invalid_export, start);
        }

        return;
    }

    const span = tree.at(node);

    if (scan.token_in_range(
        context,
        .{ .end = span.token_end, .start = span.token_start },
        .star,
    )) |star| {
        const first = tree.child_first_of(node);
        const inside_child = if (first) |child|
            star >= tree.at(child).token_start and star < tree.at(child).token_end
        else
            false;

        if (!inside_child) scan.record_semantic(context, tree, outcome, .invalid_export, start);
    }
}

fn check_ambient_block(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    body: u32,
    options: struct { forbid_relative: bool, is_global: bool },
) void {
    assert(body < tree.count());
    assert(tree.kind_at(body) == .statement_block);

    if (!options.is_global) {
        check_module_exports(context, tree, outcome, body);
    }

    var child = tree.child_first_of(body);

    for (0..tree.count()) |_| {
        const held = child orelse break;
        const kind = tree.kind_at(held);

        if (!is_ambient_member(tree, held)) {
            const start = tree.at(held).token_start;

            scan.record_semantic(context, tree, outcome, .invalid_ambient_declaration, start);
        }

        if (options.is_global) {
            if (kind == .import_statement) {
                const start = tree.at(held).token_start;

                scan.record_semantic(context, tree, outcome, .invalid_import, start);
            } else if (kind == .export_statement) {
                check_global_export(context, tree, outcome, held);
            } else {}
        }

        if (options.forbid_relative) {
            const module_statement = kind == .import_statement or kind == .export_statement;

            if (module_statement) {
                check_non_relative_specifier(context, tree, outcome, held);
            }
        }

        child = tree.sibling_next_of(held);
    }
}

fn check_global_export(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .export_statement);

    const start = tree.at(node).token_start;

    const disallowed = scan.is_export_assignment(context, tree, node) or
        scan.is_export_as_namespace(context, tree, node) or
        scan.has_child_kind(tree, node, .export_clause) or
        scan.has_child_kind(tree, node, .namespace_export);

    if (disallowed) {
        scan.record_semantic(context, tree, outcome, .invalid_export, start);

        return;
    }

    const span = tree.at(node);
    if (span.token_start >= span.token_end) return;

    const second = scan.significant_next(context, .{
        .from = span.token_start + 1,
        .limit = span.token_end,
    }) orelse return;

    const forbidden_head = context.raw[second] == .star or
        context.raw[second] == .default_keyword;

    if (forbidden_head) {
        scan.record_semantic(context, tree, outcome, .invalid_export, start);
    }
}

fn check_non_relative_specifier(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .import_statement or tree.kind_at(node) == .export_statement);

    const source_node = module_specifier_node(tree, node) orelse return;
    const raw_name = scan.unquote_string(context.node_text(tree, source_node));

    if (scan.is_relative_module_name(raw_name)) {
        const kind: Diagnostic.Kind = if (tree.kind_at(node) == .import_statement)
            .invalid_import
        else
            .invalid_export;

        scan.record_semantic(context, tree, outcome, kind, tree.at(source_node).token_start);
    }
}

fn module_specifier_node(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .import_statement or tree.kind_at(node) == .export_statement);

    if (scan.child_of_kind(tree, node, .string_node)) |direct| return direct;

    const request = scan.child_of_kind(tree, node, .import_require_clause) orelse return null;
    return scan.child_of_kind(tree, request, .string_node);
}

fn check_bare_global(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .expression_statement);

    const child = tree.child_first_of(node) orelse return;
    if (tree.sibling_next_of(child) != null) return;
    if (tree.kind_at(child) != .identifier_node) return;
    if (!std.mem.eql(u8, context.node_text(tree, child), "global")) return;

    const span = tree.at(node);

    const last = scan.significant_previous(context, .{
        .floor = span.token_start,
        .from = span.token_end,
    }) orelse return;

    if (context.raw[last] == .semicolon) return;

    if (scan.significant_previous(context, .{ .floor = 0, .from = span.token_start })) |previous| {
        if (!scan.line_break_between(context, .{ .first = previous, .second = span.token_start })) {
            if (std.mem.eql(u8, context.token_text(previous), "declare")) return;
        }
    }

    const next = scan.significant_next(context, .{
        .from = span.token_end,
        .limit = @intCast(context.tokens.len),
    }) orelse return;

    const starts_augmentation = switch (context.raw[next]) {
        .brace_open, .identifier, .export_keyword => true,
        else => false,
    };

    if (starts_augmentation) {
        const start = tree.at(child).token_start;

        scan.record_early(context, tree, outcome, .invalid_ambient_declaration, start);
    }
}

fn check_import_placement(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .import_statement or tree.kind_at(node) == .import_alias);

    const parent = tree.parent_of(node) orelse return;
    const container = if (tree.kind_at(parent) == .export_statement)
        tree.parent_of(parent) orelse return
    else
        parent;

    if (!is_module_body(tree, container)) {
        scan.record_semantic(context, tree, outcome, .invalid_import, tree.at(node).token_start);
    }
}

fn check_export_statement(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    module_file: bool,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .export_statement);

    const parent = tree.parent_of(node) orelse return;
    const start = tree.at(node).token_start;

    if (scan.is_export_as_namespace(context, tree, node)) {
        const allowed = tree.kind_at(parent) == .program and context.ambient and module_file;

        if (!allowed) {
            scan.record_semantic(context, tree, outcome, .invalid_export, start);
        }

        return;
    }

    if (!is_module_body(tree, parent)) {
        scan.record_early(context, tree, outcome, .invalid_export, start);

        return;
    }

    if (scan.is_export_assignment(context, tree, node)) {
        check_export_assignment(context, tree, outcome, node);

        return;
    }

    const span = tree.at(node);
    if (span.token_start >= span.token_end) return;

    const second = scan.significant_next(context, .{
        .from = span.token_start + 1,
        .limit = span.token_end,
    }) orelse return;

    if (context.raw[second] == .default_keyword) {
        check_export_default_ambient(context, tree, outcome, node);
    }
}

fn check_export_assignment(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .export_statement);

    if (!scan.in_ambient_context(context, tree, node)) return;

    const expression = tree.child_first_of(node) orelse return;

    if (!is_entity_expression(tree, expression)) {
        const start = tree.at(expression).token_start;

        scan.record_early(context, tree, outcome, .invalid_ambient_declaration, start);
    }
}

fn check_export_default_ambient(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .export_statement);

    if (!scan.in_ambient_context(context, tree, node)) return;

    const child = tree.child_first_of(node) orelse return;

    switch (tree.kind_at(child)) {
        .abstract_class_declaration,
        .class,
        .class_declaration,
        .function_signature,
        .identifier_node,
        .interface_declaration,
        .undefined,
        => {},
        .member_expression => {
            if (!is_entity_expression(tree, child)) {
                const start = tree.at(child).token_start;

                scan.record_early(context, tree, outcome, .invalid_ambient_declaration, start);
            }
        },
        else => {
            const start = tree.at(child).token_start;

            scan.record_semantic(context, tree, outcome, .invalid_ambient_declaration, start);
        },
    }
}

fn is_entity_expression(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node).is_node());

    var held = node;

    for (0..tree.count()) |_| {
        const kind = tree.kind_at(held);
        if (kind == .identifier_node) return true;
        if (kind == .undefined) return true;
        if (kind != .member_expression) return false;
        if (scan.has_child_kind(tree, held, .optional_chain)) return false;

        const property = scan.child_last(tree, held) orelse return false;
        if (tree.kind_at(property) != .property_identifier) return false;

        held = tree.child_first_of(held) orelse return false;
    }

    return false;
}

fn check_signature_ambient(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(context.dialect.typed());

    const span = tree.at(node);
    const limit = signature_prefix_end(tree, node);

    if (scan.token_in_range(context, .{ .end = limit, .start = span.token_start }, .star)) |star| {
        scan.record_early(context, tree, outcome, .invalid_declaration, star);
    }

    if (scan.in_ambient_context(context, tree, node)) {
        if (scan.token_in_range(
            context,
            .{ .end = limit, .start = span.token_start },
            .async_keyword,
        )) |position| {
            scan.record_early(context, tree, outcome, .invalid_ambient_declaration, position);
        }
    }
}

fn signature_prefix_end(tree: *const Tree, node: u32) u32 {
    assert(node < tree.count());
    assert(tree.at(node).token_start <= tree.at(node).token_end);

    if (tree.kind_at(node) == .function_signature) {
        if (scan.child_of_kind(tree, node, .identifier_node)) |name| {
            return tree.at(name).token_start;
        }

        if (scan.child_of_kind(tree, node, .type_parameters)) |types| {
            return tree.at(types).token_start;
        }

        if (scan.child_of_kind(tree, node, .formal_parameters)) |parameters| {
            return tree.at(parameters).token_start;
        }

        return tree.at(node).token_end;
    }

    if (scan.member_key_node(tree, node)) |key| return tree.at(key).token_start;
    return tree.at(node).token_end;
}

fn check_ambient_using(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .lexical_declaration);

    if (!scan.in_ambient_context(context, tree, node)) return;

    const span = tree.at(node);

    const first = scan.significant_next(context, .{
        .from = span.token_start,
        .limit = span.token_end,
    }) orelse return;

    const is_using = context.raw[first] == .await_keyword or
        std.mem.eql(u8, context.token_text(first), "using");

    if (!is_using) return;

    const parent = tree.parent_of(node) orelse return;
    const declared = tree.kind_at(parent) == .ambient_declaration;
    const holder = tree.parent_of(parent) orelse parent;
    const exported = declared and tree.kind_at(holder) == .export_statement;
    const modified = if (exported) holder else parent;
    const start = if (declared) tree.at(modified).token_start else first;

    scan.record_early(context, tree, outcome, .invalid_ambient_declaration, start);
}

fn check_ambient_declarator(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .variable_declarator);

    if (!scan.in_ambient_context(context, tree, node)) return;

    const init_node = declarator_initializer(context, tree, node) orelse return;
    const parent = tree.parent_of(node) orelse return;

    const is_const = tree.kind_at(parent) == .lexical_declaration and
        context.raw[tree.at(parent).token_start] == .const_keyword;

    const init_start = tree.at(init_node).token_start;
    const disallowed = !is_const or scan.has_child_kind(tree, node, .type_annotation);

    if (disallowed) {
        scan.record_semantic(context, tree, outcome, .invalid_ambient_declaration, init_start);

        return;
    }

    if (!is_ambient_const_literal(context, tree, init_node)) {
        scan.record_semantic(context, tree, outcome, .invalid_ambient_declaration, init_start);
    }
}

fn check_ambient_field(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .public_field_definition);

    if (!scan.in_ambient_context(context, tree, node)) return;

    const init_node = field_initializer(context, tree, node) orelse return;
    const key = scan.member_key_node(tree, node) orelse return;

    const readonly = scan.word_in_range(
        context,
        .{ .end = tree.at(key).token_start, .start = tree.at(node).token_start },
        "readonly",
    ) != null;

    const init_start = tree.at(init_node).token_start;
    const disallowed = !readonly or scan.has_child_kind(tree, node, .type_annotation);

    if (disallowed) {
        scan.record_early(context, tree, outcome, .invalid_ambient_declaration, init_start);

        return;
    }

    if (!is_ambient_const_literal(context, tree, init_node)) {
        scan.record_semantic(context, tree, outcome, .invalid_ambient_declaration, init_start);
    }
}

fn declarator_initializer(context: *const Context, tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .variable_declarator);

    const last = scan.child_last(tree, node) orelse return null;
    const binding = tree.child_first_of(node) orelse return null;
    if (last == binding) return null;
    if (tree.kind_at(last) == .type_annotation) return null;

    const previous = scan.significant_previous(context, .{
        .floor = tree.at(node).token_start,
        .from = tree.at(last).token_start,
    }) orelse return null;

    if (context.raw[previous] != .equal) return null;
    return last;
}

fn field_initializer(context: *const Context, tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .public_field_definition);

    const key = scan.member_key_node(tree, node) orelse return null;
    const last = scan.child_last(tree, node) orelse return null;
    if (last == key) return null;
    if (tree.kind_at(last) == .type_annotation) return null;

    const previous = scan.significant_previous(context, .{
        .floor = tree.at(key).token_end,
        .from = tree.at(last).token_start,
    }) orelse return null;

    if (context.raw[previous] != .equal) return null;
    return last;
}

fn is_ambient_const_literal(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    return switch (tree.kind_at(node)) {
        .false, .number_node, .string_node, .true => true,
        .template_string => !scan.has_child_kind(tree, node, .template_substitution),
        .unary_expression => blk: {
            const first = tree.at(node).token_start;
            if (context.raw[first] != .minus) break :blk false;

            const operand = tree.child_first_of(node) orelse break :blk false;
            break :blk tree.kind_at(operand) == .number_node;
        },
        .member_expression => is_entity_expression(tree, node),
        .subscript_expression => is_enum_subscript(tree, node),
        else => false,
    };
}

fn is_enum_subscript(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .subscript_expression);

    if (scan.has_child_kind(tree, node, .optional_chain)) return false;

    const object = tree.child_first_of(node) orelse return false;
    if (!is_entity_expression(tree, object)) return false;

    const index = tree.sibling_next_of(object) orelse return false;

    return switch (tree.kind_at(index)) {
        .string_node => true,
        .template_string => !scan.has_child_kind(tree, index, .template_substitution),
        else => false,
    };
}

fn is_ambient_member(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node).is_node());

    return switch (tree.kind_at(node)) {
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
            const inner = tree.child_first_of(node) orelse break :blk false;
            break :blk tree.kind_at(inner) == .internal_module;
        },
        else => false,
    };
}

fn module_container(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .internal_module);

    var current = tree.parent_of(node) orelse return null;

    for (0..4) |_| {
        switch (tree.kind_at(current)) {
            .ambient_declaration, .export_statement, .expression_statement => {
                current = tree.parent_of(current) orelse return null;
            },
            else => return current,
        }
    }

    return current;
}

fn is_module_body(tree: *const Tree, container: u32) bool {
    assert(container < tree.count());
    assert(tree.kind_at(container).is_node());

    const kind = tree.kind_at(container);
    if (kind == .program) return true;
    if (kind != .statement_block) return false;

    const owner = tree.parent_of(container) orelse return false;

    return switch (tree.kind_at(owner)) {
        .ambient_declaration, .internal_module, .module => true,
        else => false,
    };
}

fn check_module_exports(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    container: u32,
) void {
    assert(container < tree.count());
    assert(tree.kind_at(container) == .program or tree.kind_at(container) == .statement_block);

    var assignment_count: u32 = 0;
    var other_first: ?u32 = null;
    var child = tree.child_first_of(container);

    for (0..tree.count()) |_| {
        const held = child orelse break;

        if (tree.kind_at(held) == .export_statement) {
            if (scan.is_export_assignment(context, tree, held)) {
                assignment_count += 1;

                if (assignment_count > 1) {
                    const start = tree.at(held).token_start;

                    scan.record_semantic(context, tree, outcome, .duplicate_export, start);
                }
            } else if (export_conflicts_with_assignment(context, tree, held)) {
                if (other_first == null) other_first = tree.at(held).token_start;
            } else {}
        }

        child = tree.sibling_next_of(held);
    }

    if (assignment_count > 0) {
        if (other_first) |position| {
            scan.record_semantic(context, tree, outcome, .invalid_export, position);
        }
    }
}

fn export_conflicts_with_assignment(
    context: *const Context,
    tree: *const Tree,
    node: u32,
) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .export_statement);

    if (scan.is_export_as_namespace(context, tree, node)) return false;

    if (scan.child_of_kind(tree, node, .export_clause)) |clause| {
        return scan.has_child_kind(tree, clause, .export_specifier);
    }

    return true;
}

fn check_script_global_names(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    program: u32,
) void {
    assert(program < tree.count());
    assert(tree.kind_at(program) == .program);

    var child = tree.child_first_of(program);

    for (0..tree.count()) |_| {
        const held = child orelse break;

        check_script_top_statement(context, tree, outcome, held);

        child = tree.sibling_next_of(held);
    }
}

fn check_script_top_statement(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(context.dialect.typed());

    var target = if (tree.kind_at(node) == .ambient_declaration)
        tree.child_first_of(node) orelse return
    else
        node;

    if (tree.kind_at(target) == .expression_statement) {
        if (tree.child_first_of(target)) |inner| {
            if (tree.kind_at(inner) == .internal_module) target = inner;
        }
    }

    switch (tree.kind_at(target)) {
        .variable_declaration, .lexical_declaration => {
            check_variable_declaration_global_names(context, tree, outcome, target);
        },
        .function_declaration,
        .generator_function_declaration,
        .function_signature,
        .class_declaration,
        .abstract_class_declaration,
        .enum_declaration,
        .interface_declaration,
        .type_alias_declaration,
        .internal_module,
        => check_named_declaration_global_name(context, tree, outcome, target),
        else => check_hoisted_variable_global_names(context, tree, outcome, target),
    }
}

fn check_named_declaration_global_name(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    declaration: u32,
) void {
    assert(declaration < tree.count());
    assert(context.dialect.typed());

    var child = tree.child_first_of(declaration);

    for (0..tree.count()) |_| {
        const held = child orelse return;

        switch (tree.kind_at(held)) {
            .identifier_node, .type_identifier, .undefined => {
                check_global_binding_name(context, tree, outcome, held);

                return;
            },
            .decorator => {},
            else => return,
        }

        child = tree.sibling_next_of(held);
    }
}

fn check_variable_declaration_global_names(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    declaration: u32,
) void {
    assert(declaration < tree.count());
    assert(tree.kind_at(declaration) == .variable_declaration or
        tree.kind_at(declaration) == .lexical_declaration);

    var child = tree.child_first_of(declaration);

    for (0..tree.count()) |_| {
        const held = child orelse break;

        if (tree.kind_at(held) == .variable_declarator) {
            if (tree.child_first_of(held)) |pattern| {
                check_pattern_global_names(context, tree, outcome, pattern);
            }
        }

        child = tree.sibling_next_of(held);
    }
}

fn check_pattern_global_names(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    root: u32,
) void {
    assert(root < tree.count());
    assert(context.dialect.typed());

    var bindings: nodes.PatternBindings = .init(tree, root);

    for (0..tree.count()) |_| {
        const name = bindings.next(tree) orelse return;

        check_global_binding_name(context, tree, outcome, name);
    }
}

fn check_hoisted_variable_global_names(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    root: u32,
) void {
    assert(root < tree.count());
    assert(context.dialect.typed());

    var descent: scan.Descent = .init(tree, root);

    for (0..tree.count()) |_| {
        const current = descent.next() orelse return;

        switch (tree.kind_at(current)) {
            .catch_clause,
            .do_statement,
            .else_clause,
            .finally_clause,
            .for_statement,
            .if_statement,
            .labeled_statement,
            .statement_block,
            .switch_body,
            .switch_case,
            .switch_default,
            .switch_statement,
            .try_statement,
            .while_statement,
            .with_statement,
            => {},
            .for_in_statement => {
                const kind = nodes.for_in_declaration_kind(context, tree, current);

                if (kind == .variable_declaration) {
                    const pattern = tree.child_first_of(current).?;

                    check_pattern_global_names(context, tree, outcome, pattern);
                }
            },
            .variable_declaration => {
                check_variable_declaration_global_names(context, tree, outcome, current);
                descent.skip(tree, current);
            },
            else => descent.skip(tree, current),
        }
    }
}

fn check_global_binding_name(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(context.dialect.typed());

    const text = context.node_text(tree, node);
    const is_undefined = std.mem.eql(u8, text, "undefined");
    const is_global = is_undefined or std.mem.eql(u8, text, "globalThis");
    if (!is_global) return;

    const start = tree.at(node).token_start;
    const is_type_name = is_undefined and names_a_type(tree, node);

    if (is_type_name) {
        scan.record_early(context, tree, outcome, .invalid_identifier, start);
    } else {
        scan.record_semantic(context, tree, outcome, .invalid_identifier, start);
    }
}

fn names_a_type(tree: *const Tree, name: u32) bool {
    assert(name < tree.count());
    assert(tree.kind_at(name).is_node());

    const owner = tree.parent_of(name) orelse return false;

    return switch (tree.kind_at(owner)) {
        .abstract_class_declaration,
        .class,
        .class_declaration,
        .enum_declaration,
        .interface_declaration,
        .type_alias_declaration,
        => true,
        else => false,
    };
}

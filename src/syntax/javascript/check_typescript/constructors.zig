const std = @import("std");
const assert = std.debug.assert;
const Diagnostic = @import("../../diagnostic.zig").Diagnostic;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const resolve = @import("resolve.zig");
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const Table = symbols.Table;
const Tree = TreeType(Kind);
const flag = symbols.flag;

const Base = enum {
    absent,
    null_bound,
    null_written,
    present,
    unknown,
};

const Region = enum {
    body,
    parameters,
};

const Scan = struct {
    base: Base,
    called: ?u32 = null,
    cut: u32,
    outcome: *Structure,
    table: *const Table,
    tree: *Tree,

    fn read(held: *Scan, root: u32, region: Region) void {
        const tree = held.tree;

        assert(root < tree.count());
        assert(held.cut <= tree.count());

        const end = tree.at(root).token_end;

        held.cut = root + 1;

        for (root + 1..tree.count()) |index| {
            const node: u32 = @intCast(index);
            if (tree.at(node).token_start >= end) return;
            if (node < held.cut) continue;

            const kind = tree.kind_at(node);
            const skipped = starts_scope(kind) or updates_loop(tree, node);

            if (skipped) {
                held.cut = subtree_end(tree, node);

                continue;
            }

            switch (kind) {
                .call_expression => held.enter_call(node, region),
                .continue_statement,
                .break_statement,
                .return_statement,
                .throw_statement,
                => held.leave(node),
                .super => held.check_super(node, region),
                .this => held.check_this(node),
                else => {},
            }
        }
    }

    fn check_super(held: *Scan, node: u32, region: Region) void {
        const tree = held.tree;

        assert(tree.kind_at(node) == .super);
        assert(held.table.context.dialect.typed());

        const reported = switch (region) {
            .body => held.reads_early(node) and !is_super_call(tree, tree.parent_of(node).?),
            .parameters => true,
        };

        if (reported) held.report(.invalid_super, node);
    }

    fn check_this(held: *Scan, node: u32) void {
        const tree = held.tree;

        assert(tree.kind_at(node) == .this);
        assert(held.table.context.dialect.typed());

        if (held.reads_early(node)) held.report(.invalid_this, node);
    }

    fn enter_call(held: *Scan, node: u32, region: Region) void {
        const tree = held.tree;

        assert(tree.kind_at(node) == .call_expression);
        assert(node < tree.count());

        if (region == .parameters) return;
        if (!is_super_call(tree, node)) return;
        if (held.called != null) return;

        held.called = node;

        switch (held.base) {
            .absent, .present, .unknown => {},
            .null_bound, .null_written => held.report(.invalid_super, node),
        }
    }

    fn leave(held: *Scan, node: u32) void {
        const tree = held.tree;

        assert(node < tree.count());
        assert(held.cut <= node);

        const parent = tree.parent_of(node).?;

        switch (tree.kind_at(parent)) {
            .statement_block, .switch_case, .switch_default => {},
            else => return,
        }

        held.cut = subtree_end(tree, parent);
    }

    fn reads_early(held: *const Scan, node: u32) bool {
        const tree = held.tree;

        assert(node < tree.count());
        assert(held.cut <= node);

        if (held.base != .present) return false;

        const call = held.called orelse return true;
        return tree.at(node).token_start < tree.at(call).token_end;
    }

    fn report(held: *Scan, kind: Diagnostic.Kind, node: u32) void {
        const context = held.table.context;
        const tree = held.tree;

        assert(node < tree.count());
        assert(context.dialect.typed());

        scan.record_semantic(context, tree, held.outcome, kind, tree.at(node).token_start);
    }
};

const aliases_max: u32 = 16;

pub fn check_node(table: *const Table, tree: *Tree, outcome: *Structure, node: u32) void {
    const context = table.context;

    assert(node < tree.count());
    assert(context.dialect.typed());

    if (tree.kind_at(node) != .method_definition) return;
    if (!scan.is_constructor_member(context, tree, node)) return;
    if (scan.in_ambient_context(context, tree, node)) return;

    const body = scan.child_of_kind(tree, node, .statement_block) orelse return;
    var held: Scan = .{
        .base = base_of(table, node),
        .cut = 0,
        .outcome = outcome,
        .table = table,
        .tree = tree,
    };

    if (scan.child_of_kind(tree, node, .formal_parameters)) |list| held.read(list, .parameters);

    held.read(body, .body);

    if (held.base != .present) return;
    if (held.called != null) return;

    held.report(.invalid_super, node);
}

fn base_of(table: *const Table, constructor: u32) Base {
    const tree = table.tree;

    assert(constructor < tree.count());
    assert(tree.kind_at(constructor) == .method_definition);

    const class = tree.parent_of(tree.parent_of(constructor).?) orelse return .absent;
    const heritage = scan.child_of_kind(tree, class, .class_heritage) orelse return .absent;
    const extends = scan.child_of_kind(tree, heritage, .extends_clause) orelse return .absent;
    const base = scan.unwrap_parens(tree, tree.child_first_of(extends) orelse return .absent);

    return switch (tree.kind_at(base)) {
        .identifier_node => name_base(table, base),
        .null => .null_written,
        else => .present,
    };
}

fn name_base(table: *const Table, root: u32) Base {
    const tree = table.tree;

    assert(root < tree.count());
    assert(tree.kind_at(root) == .identifier_node);

    var name = root;

    for (0..aliases_max) |_| {
        const symbol = switch (resolve.resolve(table, .{ .meaning = flag.value, .node = name })) {
            .found => |found| found.symbol,
            .none, .refused, .reserved => return .present,
        };

        const declaration = table.declaration_of(.{
            .flags = flag.variable,
            .symbol = symbol,
        }) orelse return .present;

        const node = declaration.node;
        if (tree.child_first_of(node) != declaration.name) return .unknown;

        if (scan.child_of_kind(tree, node, .type_annotation)) |annotation| {
            return annotated_base(tree, annotation);
        }

        if (tree.kind_at(node) != .variable_declarator) return .unknown;

        const start = tree.at(tree.parent_of(node).?).token_start;
        const constant = table.context.raw[start] == .const_keyword;
        const value = scan.unwrap_parens(tree, scan.child_last(tree, node).?);

        switch (tree.kind_at(value)) {
            .identifier_node => {
                if (!constant) return .unknown;
                if (value == declaration.name) return .unknown;

                name = value;
            },
            .member_expression, .optional_chain, .subscript_expression => return .unknown,
            .null => return if (constant) .null_bound else .unknown,
            .ternary_expression => return .unknown,
            else => return .present,
        }
    }

    return .unknown;
}

fn annotated_base(tree: *const Tree, annotation: u32) Base {
    assert(annotation < tree.count());
    assert(tree.kind_at(annotation) == .type_annotation);

    const written = tree.child_first_of(annotation) orelse return .unknown;
    const held = scan.unwrap_type_parens(tree, written);

    const literal = switch (tree.kind_at(held)) {
        .literal_type => tree.child_first_of(held) orelse return .unknown,
        else => held,
    };

    return switch (tree.kind_at(literal)) {
        .conditional_type,
        .lookup_type,
        .nested_type_identifier,
        .type_identifier,
        .type_query,
        .union_type,
        => .unknown,
        .null => .null_bound,
        else => .present,
    };
}

fn is_super_call(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node).is_node());

    if (tree.kind_at(node) != .call_expression) return false;

    const callee = tree.child_first_of(node) orelse return false;
    return tree.kind_at(callee) == .super;
}

fn starts_scope(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .program);

    return switch (kind) {
        .abstract_class_declaration,
        .arrow_function,
        .class,
        .class_declaration,
        .decorator,
        .enum_declaration,
        .function_declaration,
        .function_expression,
        .generator_function,
        .generator_function_declaration,
        .interface_declaration,
        .internal_module,
        .method_definition,
        .module,
        .type_alias_declaration,
        .type_annotation,
        .type_arguments,
        .type_parameters,
        .type_query,
        => true,
        else => false,
    };
}

fn subtree_end(tree: *const Tree, node: u32) u32 {
    assert(node > 0);
    assert(node < tree.count());

    var held = node;

    for (0..tree.count()) |_| {
        if (tree.sibling_next_of(held)) |next| return next;

        held = tree.parent_of(held) orelse return tree.count();
    }

    unreachable;
}

fn updates_loop(tree: *const Tree, node: u32) bool {
    assert(node > 0);
    assert(node < tree.count());

    const parent = tree.parent_of(node).?;
    if (tree.kind_at(parent) != .for_statement) return false;

    const next = tree.sibling_next_of(node) orelse return false;
    if (tree.sibling_next_of(next) != null) return false;
    return scan.child_at(tree, .{ .node = parent, .target = 2 }) == node;
}

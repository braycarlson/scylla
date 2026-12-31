const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../kind.zig").Kind;
const TreeType = @import("../../tree.zig").TreeType;
const resolve = @import("resolve.zig");
const symbols = @import("symbols.zig");
const Table = symbols.Table;
const Tree = TreeType(Kind);
pub const none = symbols.none;

pub const Surroundings = struct {
    computed: u32 = none,
    declared: bool align(4) = false,
    decorator: u32 = none,
    deferral: u32 = none,
    element: u32 = none,
    initializer: u32 = none,
    shaped: bool align(4) = false,

    fn enter(outer: *const Surroundings, table: *const Table, node: u32) Surroundings {
        const context = table.context;
        const tree = table.tree;

        assert(node < tree.count());
        assert(outer.computed == none or outer.computed < node);

        const kind = tree.kind_at(node);
        const top = tree.rise_of(node).top;
        var result = outer.*;

        result.declared = false;

        if (tree.parent_of(top)) |parent| {
            switch (tree.kind_at(parent)) {
                .array_pattern, .object_pattern => if (outer.declared) {
                    result.element = top;
                },
                .public_field_definition => switch (tree.kind_at(top)) {
                    .computed_property_name, .decorator => {},
                    else => if (!resolve.member_is_static(context, tree, parent)) {
                        result.initializer = top;
                    },
                },
                else => {},
            }
        }

        if (is_pattern(kind)) {
            result.declared = switch (tree.kind_at(tree.parent_of(node).?)) {
                .catch_clause, .optional_parameter, .required_parameter => true,
                .variable_declarator => true,
                else => |above| if (is_pattern(above)) outer.declared else false,
            };
        }

        switch (kind) {
            .computed_property_name => result.computed = node,
            .decorator => result.decorator = node,
            .interface_declaration, .object_type, .type_alias_declaration => result.shaped = true,
            else => if (symbols.is_function(tree, node)) {
                if (resolve.invoked_at_once(tree, node) == null) {
                    result.deferral = node;
                    result.initializer = node;
                } else if (resolve.suspends(context, tree, node)) {
                    result.deferral = node;
                } else {}
            },
        }

        return result;
    }
};

const steps_kept_min: u32 = 16;

pub fn around(table: *const Table, node: u32) Surroundings {
    assert(node < table.tree.count());
    assert(!table.exhausted);

    const tree = table.tree;
    var count: u32 = 0;
    var passed: [steps_kept_min]u32 = undefined;
    var held: ?u32 = node;

    for (&passed) |*step| {
        step.* = held orelse break;
        held = outer_of(tree, step.*);
        count += 1;
    }

    var result: Surroundings = if (held) |outer| kept_around(table, outer) else .{};

    for (0..count) |index| {
        result = result.enter(table, passed[count - 1 - index]);
    }

    return result;
}

pub fn around_outer(table: *const Table, node: u32) Surroundings {
    assert(node < table.tree.count());
    assert(!table.exhausted);

    return around(table, outer_of(table.tree, node) orelse return .{});
}

fn kept_around(table: *const Table, node: u32) Surroundings {
    const kept = &table.answers_of().surroundings;
    const scratch = table.context.scratch;
    const tree = table.tree;

    assert(node < tree.count());
    assert(!table.exhausted);

    const used = scratch.used;
    defer scratch.release(used);

    var held: ?u32 = node;
    var result: Surroundings = .{};

    for (0..tree.count()) |_| {
        const inner = held orelse break;

        if (kept.first(scratch, inner)) |found| {
            result = found.*;

            break;
        }

        _ = scratch.create(u32, inner) orelse break;

        held = outer_of(tree, inner);
    }

    const passed = scratch.items_from(u32, used);

    for (0..passed.len) |index| {
        const inner = passed[passed.len - 1 - index];

        result = result.enter(table, inner);

        _ = kept.insert_kept(scratch, inner, result) orelse break;
    }

    return result;
}

fn is_pattern(kind: Kind) bool {
    comptime assert(Kind.pair_pattern.is_boundary());
    assert(kind.is_node());

    return switch (kind) {
        .array_pattern, .assignment_pattern, .object_assignment_pattern => true,
        .object_pattern, .pair_pattern, .rest_pattern => true,
        else => false,
    };
}

fn outer_of(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());

    const outer = tree.parent_of(tree.rise_of(node).top) orelse return null;

    assert(outer < node);

    return outer;
}

const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const TreeType = @import("../../tree.zig").TreeType;
const ascent = @import("ascent.zig");
const names = @import("names.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const Container = symbols.Container;
const Table = symbols.Table;
const Tree = TreeType(Kind);
const flag = symbols.flag;
const locals_of = symbols.locals_of;

pub const Found = struct {
    deferred: bool,
    parameter: ?u32,
    symbol: u32,
};

pub const Resolution = union(enum) {
    found: Found,
    none,
    refused,
    reserved,
};

const Effect = struct {
    deferred: bool,
    parameter: ?u32,
};

const FunctionPart = enum {
    body,
    decorator,
    name,
    parameter,
    return_type,
    type_parameter,
};

const Step = union(enum) {
    ascend,
    refused,
    reserved,
    symbol: u32,
};

const Climb = struct {
    deferred: bool = false,
    inner: u32,
    meaning: u32,
    member: ?u32 = null,
    name: names.MemberName,
    parameter: ?u32 = null,
    table: *const Table,

    fn from(table: *const Table, node: u32, wanted: Wanted) Climb {
        assert(node < table.tree.count());
        assert(wanted.meaning != 0);

        return .{
            .inner = table.tree.rise_of(node).top,
            .meaning = wanted.meaning,
            .name = wanted.name,
            .table = table,
        };
    }

    fn run(
        climb: *Climb,
        comptime outer_of: fn (table: *const Table, node: u32) u32,
        steps: u32,
    ) ?Resolution {
        const table = climb.table;
        const tree = table.tree;

        assert(climb.inner < tree.count());
        assert(steps > 0);

        for (0..steps) |_| {
            const scope = tree.parent_of(climb.inner) orelse return .none;

            switch (climb.step(scope)) {
                .ascend => {},
                .refused => return .refused,
                .reserved => return .reserved,
                .symbol => |symbol| return .{ .found = .{
                    .deferred = climb.deferred,
                    .parameter = climb.parameter,
                    .symbol = symbol,
                } },
            }

            const above = decorated_member(tree, .{
                .inner = climb.inner,
                .scope = scope,
            }) orelse outer_of(table, scope);

            climb.inner = tree.rise_of(above).top;
        }

        return null;
    }

    fn anchor_of(climb: *const Climb, named: *const symbols.Named) ?u32 {
        const table = climb.table;
        const tree = table.tree;

        assert(climb.inner < tree.count());
        assert(!named.scattered);

        var offset = named.first;
        var result: ?u32 = null;

        for (0..named.count) |_| {
            const symbol = table.symbol_at(offset);
            const owner = symbol.container.owner;

            offset = symbol.namesake;

            if (symbol.container.kind == .modules) continue;
            if (owner >= climb.inner) continue;
            if (climb.inner > tree.descendant_last_of(owner)) continue;

            result = @max(result orelse 0, owner);
        }

        assert(offset == symbols.none);

        return result;
    }

    fn raise(climb: *Climb, anchor: u32) void {
        assert(anchor < climb.inner);
        assert(climb.inner < climb.table.tree.count());

        const wanted: ascent.Wanted = .{ .anchor = anchor, .inner = climb.inner };
        const raised = ascent.raise(climb.table, wanted) orelse return;

        climb.deferred = climb.deferred or raised.deferred;
        climb.inner = raised.inner;
        climb.parameter = climb.parameter orelse raised.parameter;
    }

    fn step(climb: *Climb, scope: u32) Step {
        const tree = climb.table.tree;

        assert(scope < climb.inner);
        assert(climb.meaning != 0);

        switch (tree.kind_at(scope)) {
            .abstract_class_declaration,
            .class,
            .class_declaration,
            .interface_declaration,
            => return climb.step_class(scope),
            .assignment_pattern, .object_assignment_pattern => climb.enter_element(scope),
            .catch_clause,
            .class_static_block,
            .for_in_statement,
            .for_statement,
            .switch_body,
            .type_alias_declaration,
            => return climb.step_locals(scope),
            .class_body => climb.member = climb.inner,
            .computed_property_name => return climb.step_computed(scope),
            .conditional_type => {
                if (scan.child_at(tree, .{ .node = scope, .target = 2 }) == climb.inner) {
                    return climb.step_locals(scope);
                }
            },
            .enum_body => return climb.step_module(.{
                .members = flag.enum_member,
                .scope = scope,
            }),
            .extends_clause => return climb.step_extends(scope),
            .index_signature => {
                if (!symbols.is_function(tree, scope)) return climb.step_locals(scope);

                return climb.step_function(scope);
            },
            .infer_type => {
                if (climb.meaning & flag.type_parameter == 0) return .ascend;

                const conditional = climb.table.infer_conditional(scope) orelse return .ascend;
                const parameter = tree.child_first_of(scope).?;
                const held = names.symbol_name(climb.table.context, tree, parameter).?;
                if (!held.eql(&climb.name)) return .ascend;

                return climb.step_locals(conditional);
            },
            .optional_parameter, .required_parameter => climb.enter_parameter(scope),
            .pair_pattern => {
                if (tree.child_first_of(scope) != climb.inner) climb.enter_element(scope);
            },
            .program => return climb.step_program(),
            .public_field_definition => climb.enter_field(scope),
            .statement_block => return climb.step_block(scope),
            .type_query => climb.deferred = true,
            else => if (symbols.is_function(tree, scope)) return climb.step_function(scope),
        }

        return .ascend;
    }

    fn lookup(climb: *const Climb, container: Container, meaning: u32) ?u32 {
        assert(climb.name.atom.text.len <= std.math.maxInt(u32));
        assert(container.owner != symbols.none);

        if (meaning == 0) return null;

        assert(meaning & ~climb.meaning == 0);

        return climb.table.lookup(container, climb.name, meaning);
    }

    fn step_block(climb: *const Climb, scope: u32) Step {
        const tree = climb.table.tree;

        assert(tree.kind_at(scope) == .statement_block);
        assert(scope < climb.inner);

        const owner = tree.parent_of(scope) orelse return .ascend;

        switch (tree.kind_at(owner)) {
            .ambient_declaration, .internal_module, .module => {},
            .class_static_block => return .ascend,
            else => if (symbols.is_function(tree, owner)) return .ascend,
        }

        const step_local = climb.step_locals(scope);
        if (step_local != .ascend) return step_local;

        return climb.step_module(.{
            .members = ~@as(u32, flag.enum_member | flag.type_parameter),
            .scope = scope,
        });
    }

    fn step_class(climb: *const Climb, scope: u32) Step {
        const table = climb.table;
        const tree = table.tree;

        assert(scope < climb.inner);
        assert(climb.meaning != 0);

        const kind = tree.kind_at(climb.inner);
        if (kind == .decorator) return .ascend;

        if (climb.lookup(locals_of(scope), climb.meaning & flag.type_parameter)) |symbol| {
            if (climb.member) |member| {
                if (tree.parent_of(member) == climb.inner) {
                    if (member_is_static(table.context, tree, member)) return .refused;
                }
            }

            return .{ .symbol = symbol };
        }

        const itself: Container = .{ .kind = .itself, .owner = scope };

        if (climb.lookup(itself, climb.meaning & flag.class)) |symbol| {
            return .{ .symbol = symbol };
        }

        return .ascend;
    }

    fn step_computed(climb: *const Climb, scope: u32) Step {
        const tree = climb.table.tree;

        assert(tree.kind_at(scope) == .computed_property_name);
        assert(scope < climb.inner);

        const member = tree.parent_of(scope) orelse return .ascend;
        const body = tree.parent_of(member) orelse return .ascend;

        switch (tree.kind_at(body)) {
            .class_body, .interface_body => {},
            else => return .ascend,
        }

        const owner = tree.parent_of(body).?;
        const meaning = climb.meaning & flag.type_parameter;

        return if (climb.lookup(locals_of(owner), meaning) == null) .ascend else .refused;
    }

    fn step_extends(climb: *const Climb, scope: u32) Step {
        const tree = climb.table.tree;

        assert(tree.kind_at(scope) == .extends_clause);
        assert(scope < climb.inner);

        if (tree.kind_at(climb.inner) == .type_arguments) return .ascend;

        const heritage = tree.parent_of(scope) orelse return .ascend;
        const owner = tree.parent_of(heritage) orelse return .ascend;
        const meaning = climb.meaning & flag.type_parameter;

        return if (climb.lookup(locals_of(owner), meaning) == null) .ascend else .refused;
    }

    fn step_function(climb: *Climb, scope: u32) Step {
        const table = climb.table;
        const tree = table.tree;

        assert(symbols.is_function(tree, scope));
        assert(scope < climb.inner);

        const part = function_part(tree, .{ .function = scope, .inner = climb.inner });
        if (part == .decorator) return .ascend;

        if (climb.lookup(locals_of(scope), climb.meaning)) |symbol| {
            if (climb.function_uses(symbol, part)) return .{ .symbol = symbol };
        }

        const kind = tree.kind_at(scope);

        if (part != .name) {
            const body = scan.has_child_kind(tree, scope, .statement_block);
            const literal = kind == .arrow_function or kind == .function_expression or
                kind == .generator_function;

            if (literal) {
                if (invoked_at_once(tree, scope) == null) climb.deferred = true;
                if (suspends(table.context, tree, scope)) climb.deferred = true;
            } else if (body) {
                climb.deferred = true;
            } else {}
        }

        if (kind == .arrow_function) return .ascend;

        if (tree.kind_at(scope) != .index_signature) {
            if (climb.meaning & flag.variable != 0) {
                if (std.mem.eql(u8, climb.name.atom.text, "arguments")) return .reserved;
            }
        }

        const itself: Container = .{ .kind = .itself, .owner = scope };

        if (climb.lookup(itself, climb.meaning & flag.function)) |symbol| {
            return .{ .symbol = symbol };
        }

        return .ascend;
    }

    fn function_uses(climb: *const Climb, symbol: u32, part: FunctionPart) bool {
        const table = climb.table;

        assert(symbol < table.context.scratch.used);
        assert(part != .decorator);

        if (part == .body) return true;

        const flags = table.symbol_at(symbol).flags;
        const shared = climb.meaning & flags;
        var used = true;

        if (shared & flag.types != 0) {
            used = flags & flag.type_parameter != 0 and part != .name;
        }

        if (shared & flag.variable != 0) {
            const first = table.declaration_of(.{ .flags = flag.variable, .symbol = symbol }).?;
            const kind = table.tree.kind_at(first.node);
            const parameter = kind != .variable_declarator and kind != .for_in_statement;

            if (part == .parameter) {
                if (!parameter) used = false;
            } else if (flags & flag.variable_function == 0) {
                assert(part != .parameter);
            } else {
                used = part == .return_type and parameter;
            }
        }

        return used;
    }

    fn step_locals(climb: *const Climb, scope: u32) Step {
        assert(scope < climb.table.tree.count());
        assert(climb.meaning != 0);

        const symbol = climb.lookup(locals_of(scope), climb.meaning) orelse return .ascend;

        return .{ .symbol = symbol };
    }

    fn step_module(climb: *const Climb, options: struct { members: u32, scope: u32 }) Step {
        const table = climb.table;

        assert(options.scope < table.tree.count());
        assert(options.members != 0);

        const body = table.body_of(options.scope) orelse return .ascend;
        var owner = body.owner;

        for (0..body.segments) |_| {
            if (climb.lookup(owner, climb.meaning & options.members)) |symbol| {
                if (!exported_by_name(table, symbol)) return .{ .symbol = symbol };
            }

            if (owner.kind != .exports) break;

            owner = table.symbol_at(owner.owner).container;
        }

        return .ascend;
    }

    fn step_program(climb: *const Climb) Step {
        const table = climb.table;

        assert(table.tree.kind_at(0) == .program);
        assert(climb.meaning != 0);

        const step_local = climb.step_locals(0);
        if (step_local != .ascend) return step_local;

        const symbol = climb.lookup(table.global(), climb.meaning) orelse return .ascend;

        return .{ .symbol = symbol };
    }

    fn enter_element(climb: *Climb, scope: u32) void {
        const tree = climb.table.tree;

        assert(scope < climb.inner);
        assert(tree.count() > 0);

        if (climb.parameter != null) return;
        if (!in_parameter(tree, scope)) return;

        if (tree.kind_at(scope) == .pair_pattern) {
            switch (tree.kind_at(climb.inner)) {
                .array_pattern, .assignment_pattern, .object_pattern => climb.parameter = scope,
                else => {},
            }

            return;
        }

        const parent = tree.parent_of(scope).?;

        climb.parameter = if (tree.kind_at(parent) == .pair_pattern) parent else scope;
    }

    fn enter_field(climb: *Climb, scope: u32) void {
        const table = climb.table;
        const tree = table.tree;

        assert(tree.kind_at(scope) == .public_field_definition);
        assert(scope < climb.inner);

        switch (tree.kind_at(climb.inner)) {
            .computed_property_name, .decorator => return,
            else => {},
        }

        if (!member_is_static(table.context, tree, scope)) climb.deferred = true;
    }

    fn enter_parameter(climb: *Climb, scope: u32) void {
        const tree = climb.table.tree;

        assert(scope < climb.inner);
        assert(tree.count() > 0);

        if (climb.parameter != null) return;

        const list = tree.parent_of(scope) orelse return;
        if (tree.kind_at(list) != .formal_parameters) return;

        switch (tree.kind_at(climb.inner)) {
            .decorator,
            .opting_type_annotation,
            .type_annotation,
            => {},
            else => climb.parameter = scope,
        }
    }
};

pub const Wanted = struct {
    meaning: u32,
    name: names.MemberName,
};

comptime {
    for (scoping_kinds) |kind| assert(kind.is_boundary());
}

const climb_steps_min: u32 = 32;

const scoping_kinds = [_]Kind{
    .abstract_class_declaration,
    .abstract_method_signature,
    .arrow_function,
    .assignment_pattern,
    .call_signature,
    .catch_clause,
    .class,
    .class_body,
    .class_declaration,
    .class_static_block,
    .computed_property_name,
    .conditional_type,
    .construct_signature,
    .constructor_type,
    .enum_body,
    .extends_clause,
    .for_in_statement,
    .for_statement,
    .function_declaration,
    .function_expression,
    .function_signature,
    .function_type,
    .generator_function,
    .generator_function_declaration,
    .index_signature,
    .infer_type,
    .interface_declaration,
    .method_definition,
    .method_signature,
    .object_assignment_pattern,
    .optional_parameter,
    .pair_pattern,
    .program,
    .public_field_definition,
    .required_parameter,
    .statement_block,
    .switch_body,
    .type_alias_declaration,
    .type_query,
};

pub fn resolve(table: *const Table, options: struct { meaning: u32, node: u32 }) Resolution {
    const context = table.context;
    const tree = table.tree;

    assert(options.node < tree.count());
    assert(options.meaning != 0);

    if (table.exhausted) return .reserved;

    const name = names.symbol_name(context, tree, options.node) orelse return .reserved;

    return resolve_from(table, options.node, .{ .meaning = options.meaning, .name = name });
}

pub fn resolve_from(table: *const Table, node: u32, wanted: Wanted) Resolution {
    assert(node < table.tree.count());
    assert(wanted.meaning != 0);

    const nodes_count = table.tree.count();
    var climb: Climb = .from(table, node, wanted);

    if (climb.run(Table.conditional_outer, climb_steps_min)) |resolution| return resolution;

    if (std.mem.eql(u8, wanted.name.atom.text, "arguments")) {
        return climb.run(Table.conditional_outer, nodes_count).?;
    }

    const named = table.named_as(&wanted.name) orelse return .none;
    const steps = @max(climb_steps_min, named.count);

    if (named.scattered) return climb.run(Table.conditional_outer, nodes_count).?;

    for (0..nodes_count) |_| {
        if (climb.run(Table.conditional_outer, steps)) |resolution| return resolution;

        const anchor = climb.anchor_of(named) orelse return .none;

        climb.raise(anchor);
    }

    unreachable;
}

pub fn climb_from(
    table: *const Table,
    node: u32,
    wanted: Wanted,
    comptime outer_of: fn (table: *const Table, node: u32) u32,
) Resolution {
    assert(node < table.tree.count());
    assert(wanted.meaning != 0);

    var climb: Climb = .from(table, node, wanted);

    return climb.run(outer_of, table.tree.count()).?;
}

pub fn effect_of(table: *const Table, inner: u32) Effect {
    const tree = table.tree;

    assert(inner < tree.count());
    assert(inner > 0);

    var climb: Climb = .{
        .inner = inner,
        .meaning = flag.value,
        .name = .{ .atom = .{ .is_string = false, .text = "" } },
        .table = table,
    };

    const step = climb.step(tree.parent_of(inner).?);

    assert(step == .ascend);

    return .{ .deferred = climb.deferred, .parameter = climb.parameter };
}

pub fn inner_above(tree: *const Tree, inner: u32) ?u32 {
    assert(inner < tree.count());

    const scope = tree.parent_of(inner) orelse return null;
    const above = decorated_member(tree, .{ .inner = inner, .scope = scope }) orelse scope;
    const result = tree.rise_of(above).top;

    assert(result < inner);

    return result;
}

fn decorated_member(tree: *const Tree, options: struct { inner: u32, scope: u32 }) ?u32 {
    assert(options.scope < options.inner);
    assert(options.inner < tree.count());

    if (tree.kind_at(options.inner) != .decorator) return null;

    switch (tree.kind_at(options.scope)) {
        .optional_parameter, .required_parameter => {},
        else => return null,
    }

    const list = tree.parent_of(options.scope) orelse return null;

    return tree.parent_of(list);
}

fn exported_by_name(table: *const Table, symbol: u32) bool {
    assert(symbol < table.context.scratch.used);
    assert(table.context.dialect.typed());

    const held = table.symbol_at(symbol);
    if (held.flags != flag.alias) return false;

    return table.tree.kind_at(table.declaration_at(held.first).node) == .export_specifier;
}

fn function_part(tree: *const Tree, options: struct { function: u32, inner: u32 }) FunctionPart {
    assert(tree.parent_of(options.inner) == options.function);
    assert(symbols.is_function(tree, options.function));

    return switch (tree.kind_at(options.inner)) {
        .asserts_annotation,
        .opting_type_annotation,
        .type_annotation,
        .type_predicate_annotation,
        => .return_type,
        .computed_property_name => .name,
        .decorator => .decorator,
        .formal_parameters => .parameter,
        .statement_block => .body,
        .type_parameters => .type_parameter,
        else => switch (tree.kind_at(options.function)) {
            .arrow_function => .body,
            .constructor_type, .function_type => .return_type,
            .index_signature => .parameter,
            else => .name,
        },
    };
}

fn in_parameter(tree: *const Tree, element: u32) bool {
    assert(element < tree.count());
    assert(tree.count() > 0);

    var inner = element;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(inner) orelse return false;

        switch (tree.kind_at(parent)) {
            .array_pattern,
            .assignment_pattern,
            .object_assignment_pattern,
            .object_pattern,
            .pair_pattern,
            .rest_pattern,
            => inner = parent,
            .optional_parameter, .required_parameter => {
                return nodes.parameter_pattern_node(tree, parent) == inner;
            },
            else => return false,
        }
    }

    unreachable;
}

pub fn invoked_at_once(tree: *const Tree, function: u32) ?u32 {
    assert(function < tree.count());

    switch (tree.kind_at(function)) {
        .arrow_function, .function_expression, .generator_function => {},
        else => return null,
    }

    var inner = function;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(inner) orelse return null;

        switch (tree.kind_at(parent)) {
            .call_expression => return if (tree.child_first_of(parent) == inner) parent else null,
            .parenthesized_expression => inner = parent,
            else => return null,
        }
    }

    unreachable;
}

pub fn member_is_static(context: *const Context, tree: *const Tree, member: u32) bool {
    assert(member < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (tree.kind_at(member) == .class_static_block) return true;

    const start = scan.member_modifiers_start(tree, member);

    const end = if (scan.member_key_node(tree, member)) |key|
        tree.at(key).token_start
    else if (tree.child_first_of(member)) |first|
        tree.at(first).token_start
    else
        return false;

    if (start >= end) return false;
    return scan.token_in_range(context, .{ .end = end, .start = start }, .static_keyword) != null;
}

pub fn suspends(context: *const Context, tree: *const Tree, function: u32) bool {
    assert(function < tree.count());
    assert(symbols.is_function(tree, function));

    if (nodes.function_is_async(context, tree, function)) return true;
    return tree.kind_at(function) == .generator_function;
}

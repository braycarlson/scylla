const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../kind.zig").Kind;
const Progress = @import("answers.zig").Progress;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const entities = @import("entities.zig");
const globals = @import("globals.zig");
const names = @import("names.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const references = @import("references.zig");
const resolve = @import("resolve.zig");
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const Table = symbols.Table;
const Tree = TreeType(Kind);
const flag = symbols.flag;

pub const Answer = struct {
    alias: u32,
    caller: u32,
    node: u32,
    parameter: u32 = symbols.none,
    progress: Progress = .open,
    verdict: Verdict = .accepts,
};

const Verdict = enum(u32) {
    accepts,
    parameter,
    parameter_inside,
    refuses,
};

const Step = union(enum) {
    enter: u32,
    node: u32,
    parameter: u32,
    verdict: Verdict,
};

const Search = struct {
    table: *const Table,
    top: u32 = symbols.none,

    fn enter(search: *Search, alias: u32) bool {
        const scratch = search.table.context.scratch;
        const tree = search.table.tree;

        assert(tree.kind_at(alias) == .type_alias_declaration);
        assert(!search.table.exhausted);

        const variances = &search.table.answers_of().variances;

        const answer = variances.insert_kept(scratch, alias, .{
            .alias = alias,
            .caller = search.top,
            .node = scan.child_last(tree, alias).?,
        }) orelse return false;

        search.top = scratch.offset_of(answer);

        return true;
    }

    fn run(search: *Search) void {
        const table = search.table;
        const tree = table.tree;

        assert(search.top != symbols.none);
        assert(!table.exhausted);

        for (0..tree.count() * 2) |_| {
            const answer = table.context.scratch.at(Answer, search.top);

            switch (search.step(answer)) {
                .enter => |alias| if (!search.enter(alias)) return,
                .node => |node| answer.node = node,
                .parameter => |parameter| {
                    answer.parameter = parameter;
                    search.close(answer, .parameter);
                },
                .verdict => |verdict| search.close(answer, verdict),
            }

            if (search.top == symbols.none) return;
        }

        unreachable;
    }

    fn close(search: *Search, answer: *Answer, verdict: Verdict) void {
        assert(answer.progress == .open);
        assert((answer.parameter == symbols.none) == (verdict != .parameter));

        answer.progress = .closed;
        answer.verdict = verdict;
        search.top = answer.caller;
    }

    fn step(search: *const Search, answer: *const Answer) Step {
        const table = search.table;
        const tree = table.tree;
        const held = scan.unwrap_type_parens(tree, answer.node);

        assert(answer.progress == .open);
        assert(held > answer.alias);

        switch (tree.kind_at(held)) {
            .array_type,
            .index_type_query,
            .intersection_type,
            .literal_type,
            .predefined_type,
            .readonly_type,
            .template_literal_type,
            .tuple_type,
            .union_type,
            => return .{ .verdict = .refuses },
            .conditional_type, .lookup_type => {
                const first = tree.child_first_of(held) orelse return .{ .verdict = .accepts };
                const own = names_parameter(table, .{ .alias = answer.alias, .node = first });

                return .{ .verdict = if (own) .parameter_inside else .accepts };
            },
            .generic_type, .nested_type_identifier, .type_identifier => {},
            else => return .{ .verdict = .accepts },
        }

        const generic = tree.kind_at(held) == .generic_type;
        const name = if (generic)
            tree.child_first_of(held) orelse return .{ .verdict = .accepts }
        else
            held;

        const symbol = entities.find(table, .{ .meaning = flag.types, .root = name }) orelse {
            const refuses = unresolved_refuses_variance(table, name);

            return .{ .verdict = if (refuses) .refuses else .accepts };
        };

        const flags = table.symbol_at(symbol).flags & flag.types;
        const refusing = flag.class | flag.enumeration | flag.interface;
        if (flags & refusing != 0) return .{ .verdict = .refuses };

        const declaration = table.declaration_of(.{ .flags = flags, .symbol = symbol }).?.node;

        if (flags == flag.type_parameter) {
            const own = owned_by(tree, .{ .alias = answer.alias, .parameter = declaration });

            return if (own) .{ .parameter = declaration } else .{ .verdict = .refuses };
        }

        if (flags != flag.type_alias) return .{ .verdict = .accepts };

        return search.step_alias(.{ .alias = declaration, .name = name, .node = held });
    }

    fn step_alias(
        search: *const Search,
        options: struct { alias: u32, name: u32, node: u32 },
    ) Step {
        const table = search.table;
        const tree = table.tree;

        assert(tree.kind_at(options.alias) == .type_alias_declaration);
        assert(options.name >= options.node);

        const variances = &table.answers_of().variances;

        const answer = variances.first(table.context.scratch, options.alias) orelse
            return .{ .enter = options.alias };

        if (answer.progress == .open) return .{ .verdict = .refuses };

        switch (answer.verdict) {
            .accepts, .parameter_inside => return .{ .verdict = .accepts },
            .parameter => {},
            .refuses => return .{ .verdict = .refuses },
        }

        const accepts: Step = .{ .verdict = .accepts };
        const arguments = tree.sibling_next_of(options.name) orelse return accepts;
        if (options.name == options.node) return accepts;

        return .{ .node = argument_of(tree, .{
            .arguments = arguments,
            .parameter = answer.parameter,
        }) orelse return accepts };
    }
};

pub fn alias_refuses_variance(table: *const Table, alias: u32) bool {
    assert(alias < table.tree.count());
    assert(table.tree.kind_at(alias) == .type_alias_declaration);

    if (table.exhausted) return false;
    if (table.context.scratch.refused) return false;
    if (scan.child_last(table.tree, alias) == null) return true;

    const scratch = table.context.scratch;
    const variances = &table.answers_of().variances;

    if (variances.first(scratch, alias) == null) {
        var search: Search = .{ .table = table };

        if (!search.enter(alias)) return false;

        search.run();
    }

    return variances.first(scratch, alias).?.verdict != .accepts;
}

fn unresolved_refuses_variance(table: *const Table, name: u32) bool {
    const tree = table.tree;

    assert(name < tree.count());

    if (table.exhausted) return false;
    if (tree.kind_at(name) != .type_identifier) return false;

    const meaning = flag.alias | flag.types;
    if (resolve.resolve(table, .{ .meaning = meaning, .node = name }) != .none) return false;
    return globals.is_value(table.context.node_text(tree, name));
}

fn argument_of(tree: *const Tree, options: struct { arguments: u32, parameter: u32 }) ?u32 {
    assert(tree.kind_at(options.parameter) == .type_parameter);
    assert(tree.kind_at(options.arguments) == .type_arguments);

    const list = tree.parent_of(options.parameter) orelse return null;
    var argument = tree.child_first_of(options.arguments);
    var held = tree.child_first_of(list);

    for (0..tree.count()) |_| {
        const place = held orelse return null;
        if (place == options.parameter) return argument;

        argument = tree.sibling_next_of(argument orelse return null);
        held = tree.sibling_next_of(place);
    }

    unreachable;
}

fn names_parameter(table: *const Table, options: struct { alias: u32, node: u32 }) bool {
    const tree = table.tree;

    assert(options.node < tree.count());
    assert(tree.kind_at(options.alias) == .type_alias_declaration);

    var held = scan.unwrap_type_parens(tree, options.node);

    for (0..tree.count()) |_| {
        if (tree.kind_at(held) != .lookup_type) break;

        held = scan.unwrap_type_parens(tree, tree.child_first_of(held) orelse return false);
    }

    if (tree.kind_at(held) != .type_identifier) return false;

    const symbol = entities.find(table, .{
        .meaning = flag.types,
        .root = held,
    }) orelse return false;

    const parameter = table.declaration_of(.{
        .flags = flag.type_parameter,
        .symbol = symbol,
    }) orelse return false;

    return owned_by(tree, .{ .alias = options.alias, .parameter = parameter.node });
}

fn owned_by(tree: *const Tree, options: struct { alias: u32, parameter: u32 }) bool {
    assert(options.parameter < tree.count());
    assert(options.alias < tree.count());

    const list = tree.parent_of(options.parameter) orelse return false;

    return tree.parent_of(list) == options.alias;
}

pub fn default_reads_ahead(
    table: *const Table,
    options: struct { node: u32, parameter: u32 },
) bool {
    const tree = table.tree;

    assert(options.node < tree.count());
    assert(options.parameter < tree.count());

    if (tree.kind_at(options.parameter) != .type_parameter) return false;
    if (tree.at(options.parameter).token_end <= tree.at(options.node).token_start) return false;

    const list = tree.parent_of(options.parameter);
    var inner = options.node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(inner) orelse return false;

        if (parent == list) return false;

        if (tree.kind_at(parent) == .default_type) {
            const owner = tree.parent_of(parent) orelse return false;
            if (tree.parent_of(owner) == list) return true;
        }

        inner = parent;
    }

    unreachable;
}

pub fn check_rename(table: *const Table, tree: *Tree, outcome: *Structure, pair: u32) void {
    const context = table.context;

    assert(tree.kind_at(pair) == .pair_pattern);
    assert(context.dialect.typed());

    if (context.ambient) return;
    if (table.exhausted) return;

    const value = nodes.child_last_of(tree, pair) orelse return;

    const name = switch (tree.kind_at(value)) {
        .assignment_pattern => tree.child_first_of(value) orelse return,
        else => value,
    };

    switch (tree.kind_at(name)) {
        .identifier_node, .undefined => {},
        else => return,
    }

    const parameter = symbols.binding_owner(context, tree, name) orelse return;

    switch (tree.kind_at(parameter)) {
        .optional_parameter, .required_parameter => {},
        else => return,
    }

    const function = tree.parent_of(tree.parent_of(parameter).?).?;
    if (scan.has_child_kind(tree, function, .statement_block)) return;
    if (tree.kind_at(function) == .arrow_function) return;
    if (reads_parameter(table, .{ .function = function, .name = name })) return;

    scan.record_semantic(context, tree, outcome, .invalid_parameter, tree.at(name).token_start);
}

fn reads_parameter(table: *const Table, options: struct { function: u32, name: u32 }) bool {
    const tree = table.tree;

    assert(options.function < options.name);
    assert(options.name < tree.count());

    const limit = tree.at(options.function).token_end;
    const wanted = names.symbol_name(table.context, tree, options.name) orelse return true;

    for (options.function + 1..tree.count()) |position| {
        const node: u32 = @intCast(position);
        if (tree.at(node).token_start >= limit) return false;

        switch (references.role_of(table.context, tree, node)) {
            .query, .value => {},
            else => continue,
        }

        const read = names.symbol_name(table.context, tree, node) orelse continue;
        if (!read.eql(&wanted)) continue;

        const found = switch (resolve.resolve(table, .{ .meaning = flag.value, .node = node })) {
            .found => |held| held.symbol,
            .none, .refused, .reserved => continue,
        };

        const declaration = table.declaration_of(.{
            .flags = flag.variable,
            .symbol = found,
        }) orelse continue;

        if (declaration.name == options.name) return true;
    }

    return false;
}

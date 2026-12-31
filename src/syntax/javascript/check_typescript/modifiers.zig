const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const scan = @import("scan.zig");
const Tree = TreeType(Kind);

const Modifier = enum {
    public_kw,
    private_kw,
    protected_kw,
    static_kw,
    abstract_kw,
    override_kw,
    declare_kw,
    readonly_kw,
    accessor_kw,
    async_kw,
    star_kw,
    get_kw,
    set_kw,
};

const ModifierToken = struct {
    kind: Modifier,
    position: u32,
};

const MemberTarget = enum {
    class_field,
    class_method,
    class_accessor,
    class_constructor,
    class_index,
    type_property,
    type_method,
    type_index,
    object_method,
};

const modifier_list_max = 16;

pub fn check_node(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(context.dialect.typed());

    switch (tree.kind_at(node)) {
        .public_field_definition => check_class_field(context, tree, outcome, node),
        .method_definition, .method_signature, .abstract_method_signature => {
            check_method_modifiers(context, tree, outcome, node);
        },
        .property_signature => check_type_property(context, tree, outcome, node),
        .index_signature => check_index_modifiers(context, tree, outcome, node),
        .class_body => check_class_body_decorators(context, tree, outcome, node),
        .required_parameter, .optional_parameter => {
            check_parameter_modifiers(context, tree, outcome, node);
        },
        .export_statement => {
            check_exported_import(context, tree, outcome, node);
            check_split_decorators(context, tree, outcome, node);
        },
        else => {},
    }
}

fn check_class_field(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .public_field_definition);

    const key = scan.member_key_node(tree, node) orelse return;
    const prefix_start = scan.member_modifiers_start(tree, node);
    const key_start = tree.at(key).token_start;
    var items: [modifier_list_max]ModifierToken = undefined;
    const count = collect_modifiers(context, .{ .end = key_start, .start = prefix_start }, &items);

    validate_modifier_list(context, tree, outcome, items[0..count], .class_field);

    check_class_member_extras(
        context,
        tree,
        outcome,
        .{ .key = key, .node = node },
        items[0..count],
    );

    if (scan.child_of_kind(tree, node, .decorator)) |decrement| {
        const has_no_value = has_modifier(items[0..count], .abstract_kw) or
            has_modifier(items[0..count], .declare_kw);

        if (has_no_value) {
            const start = tree.at(decrement).token_start;

            scan.record_semantic(context, tree, outcome, .invalid_decorator, start);
        }
    }

    const has_accessor = has_modifier(items[0..count], .accessor_kw);

    if (has_accessor) {
        const after = scan.significant_next(context, .{
            .from = tree.at(key).token_end,
            .limit = tree.at(node).token_end,
        });

        if (after) |position| {
            if (context.raw[position] == .question) {
                scan.record_early(context, tree, outcome, .invalid_modifier, position);
            }
        }
    }
}

fn check_method_modifiers(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(context.dialect.typed());

    const parent = tree.parent_of(node) orelse return;
    const key = scan.member_key_node(tree, node) orelse return;
    const start = scan.member_modifiers_start(tree, node);
    const key_start = tree.at(key).token_start;
    var items: [modifier_list_max]ModifierToken = undefined;
    const count = collect_modifiers(context, .{ .end = key_start, .start = start }, &items);
    const target = method_target(context, tree, .{ .node = node, .parent = parent }) orelse return;

    validate_modifier_list(context, tree, outcome, items[0..count], target);

    if (tree.kind_at(parent) == .class_body) {
        check_class_member_extras(
            context,
            tree,
            outcome,
            .{ .key = key, .node = node },
            items[0..count],
        );
    }
}

fn method_target(
    context: *const Context,
    tree: *const Tree,
    options: struct { node: u32, parent: u32 },
) ?MemberTarget {
    assert(options.node < tree.count());
    assert(options.parent < options.node);

    return switch (tree.kind_at(options.parent)) {
        .class_body => blk: {
            if (scan.is_constructor_member(context, tree, options.node)) {
                break :blk .class_constructor;
            }

            if (scan.accessor_kind(context, tree, options.node) != .none) {
                break :blk .class_accessor;
            }

            break :blk .class_method;
        },
        .interface_body, .object_type => .type_method,
        .object => .object_method,
        else => null,
    };
}

fn check_type_property(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .property_signature);

    const key = scan.member_key_node(tree, node) orelse return;
    var items: [modifier_list_max]ModifierToken = undefined;

    const count = collect_modifiers(
        context,
        .{ .end = tree.at(key).token_start, .start = tree.at(node).token_start },
        &items,
    );

    validate_modifier_list(context, tree, outcome, items[0..count], .type_property);
}

fn check_index_modifiers(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .index_signature);

    const parent = tree.parent_of(node) orelse return;
    const span = tree.at(node);

    const bracket = scan.token_in_range(
        context,
        .{ .end = span.token_end, .start = span.token_start },
        .bracket_open,
    ) orelse return;

    var items: [modifier_list_max]ModifierToken = undefined;

    const count = collect_modifiers(
        context,
        .{ .end = bracket, .start = span.token_start },
        &items,
    );

    const target: MemberTarget = if (tree.kind_at(parent) == .class_body)
        .class_index
    else
        .type_index;

    validate_modifier_list(context, tree, outcome, items[0..count], target);
}

fn check_class_member_extras(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    options: struct { key: u32, node: u32 },
    items: []const ModifierToken,
) void {
    assert(options.node < tree.count());
    assert(options.key < tree.count());
    assert(items.len <= modifier_list_max);

    const private_key = tree.kind_at(options.key) == .private_property_identifier;

    for (items) |item| {
        if (item.kind == .abstract_kw) {
            if (!in_abstract_class(tree, options.node)) {
                scan.record_early(context, tree, outcome, .invalid_modifier, item.position);
            }
        }

        if (item.kind == .override_kw) {
            if (!in_derived_class(tree, options.node)) {
                scan.record_semantic(context, tree, outcome, .invalid_modifier, item.position);
            }
        }

        if (private_key) {
            const forbidden = is_accessibility(item.kind) or
                item.kind == .abstract_kw or
                item.kind == .declare_kw;

            if (forbidden) {
                scan.record_early(context, tree, outcome, .invalid_modifier, item.position);
            }
        }
    }
}

fn in_abstract_class(tree: *const Tree, member: u32) bool {
    assert(member < tree.count());
    assert(tree.kind_at(member).is_node());

    const body = tree.parent_of(member) orelse return false;
    if (tree.kind_at(body) != .class_body) return false;

    const owner = tree.parent_of(body) orelse return false;
    return tree.kind_at(owner) == .abstract_class_declaration;
}

fn in_derived_class(tree: *const Tree, member: u32) bool {
    assert(member < tree.count());
    assert(tree.kind_at(member).is_node());

    const body = tree.parent_of(member) orelse return false;
    if (tree.kind_at(body) != .class_body) return false;

    const owner = tree.parent_of(body) orelse return false;
    const heritage = scan.child_of_kind(tree, owner, .class_heritage) orelse return false;

    return scan.has_child_kind(tree, heritage, .extends_clause);
}

fn collect_modifiers(
    context: *const Context,
    bounds: struct { end: u32, start: u32 },
    buffer: *[modifier_list_max]ModifierToken,
) usize {
    assert(bounds.start <= bounds.end);
    assert(bounds.end <= context.tokens.len);

    var count: usize = 0;

    for (bounds.start..bounds.end) |index| {
        if (count < buffer.len) {
            const position: u32 = @intCast(index);
            const modifier = modifier_of_token(context, position) orelse continue;

            buffer[count] = .{ .kind = modifier, .position = position };
            count += 1;
        }
    }

    assert(count <= buffer.len);

    return count;
}

fn modifier_of_token(context: *const Context, position: u32) ?Modifier {
    assert(position < context.tokens.len);
    assert(context.tokens.len == context.raw.len);

    return switch (context.raw[position]) {
        .async_keyword => .async_kw,
        .static_keyword => .static_kw,
        .star => .star_kw,
        .identifier => modifier_of_word(context.token_text(position)),
        else => null,
    };
}

fn modifier_of_word(text: []const u8) ?Modifier {
    assert(text.len > 0);

    if (std.mem.eql(u8, text, "public")) return .public_kw;
    if (std.mem.eql(u8, text, "private")) return .private_kw;
    if (std.mem.eql(u8, text, "protected")) return .protected_kw;
    if (std.mem.eql(u8, text, "abstract")) return .abstract_kw;
    if (std.mem.eql(u8, text, "override")) return .override_kw;
    if (std.mem.eql(u8, text, "declare")) return .declare_kw;
    if (std.mem.eql(u8, text, "readonly")) return .readonly_kw;
    if (std.mem.eql(u8, text, "accessor")) return .accessor_kw;
    if (std.mem.eql(u8, text, "get")) return .get_kw;
    if (std.mem.eql(u8, text, "set")) return .set_kw;
    return null;
}

fn validate_modifier_list(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    items: []const ModifierToken,
    target: MemberTarget,
) void {
    assert(items.len <= modifier_list_max);
    assert(context.dialect.typed());

    for (items, 0..) |current, index| {
        if (!modifier_allowed(current.kind, target)) {
            if (modifier_makes_static(items, current.kind, target)) {
                scan.record_semantic(context, tree, outcome, .invalid_modifier, current.position);
            } else {
                scan.record_early(context, tree, outcome, .invalid_modifier, current.position);
            }
        }

        for (items[0..index]) |previous| {
            const repeated = previous.kind == current.kind or
                (is_accessibility(previous.kind) and is_accessibility(current.kind));

            const invalid = repeated or
                modifiers_conflict(&.{ .first = previous.kind, .second = current.kind }) or
                order_violated(&.{ .current = current.kind, .previous = previous.kind });

            if (invalid) {
                scan.record_early(context, tree, outcome, .invalid_modifier, current.position);
            }
        }
    }
}

fn modifier_makes_static(
    items: []const ModifierToken,
    modifier: Modifier,
    target: MemberTarget,
) bool {
    assert(items.len <= modifier_list_max);
    assert(!modifier_allowed(modifier, target));

    if (target != .class_constructor) return false;
    if (modifier == .static_kw) return true;
    if (modifier != .async_kw) return false;
    return has_modifier(items, .static_kw);
}

fn modifier_allowed(modifier: Modifier, target: MemberTarget) bool {
    assert(@backingInt(modifier) <= @backingInt(Modifier.set_kw));
    assert(@backingInt(target) <= @backingInt(MemberTarget.object_method));
    return switch (target) {
        .class_field => switch (modifier) {
            .public_kw, .private_kw, .protected_kw, .static_kw => true,
            .abstract_kw, .override_kw, .declare_kw, .readonly_kw, .accessor_kw => true,
            .async_kw, .star_kw, .get_kw, .set_kw => false,
        },
        .class_method => switch (modifier) {
            .public_kw, .private_kw, .protected_kw, .static_kw => true,
            .abstract_kw, .override_kw, .async_kw, .star_kw => true,
            .declare_kw, .readonly_kw, .accessor_kw, .get_kw, .set_kw => false,
        },
        .class_accessor => switch (modifier) {
            .public_kw, .private_kw, .protected_kw, .static_kw => true,
            .abstract_kw, .override_kw, .get_kw, .set_kw => true,
            .declare_kw, .readonly_kw, .accessor_kw, .async_kw, .star_kw => false,
        },
        .class_constructor => is_accessibility(modifier),
        .class_index => modifier == .static_kw or modifier == .readonly_kw,
        .type_property, .type_index => modifier == .readonly_kw,
        .type_method => modifier == .get_kw or modifier == .set_kw,
        .object_method => modifier == .async_kw or modifier == .star_kw or modifier == .get_kw or
            modifier == .set_kw,
    };
}

fn is_accessibility(modifier: Modifier) bool {
    return modifier == .public_kw or modifier == .private_kw or modifier == .protected_kw;
}

fn modifiers_conflict(options: *const struct { first: Modifier, second: Modifier }) bool {
    assert(@backingInt(options.first) <= @backingInt(Modifier.set_kw));
    assert(@backingInt(options.second) <= @backingInt(Modifier.set_kw));
    const pair = [2]Modifier{ options.first, options.second };

    for (0..2) |turn| {
        const left = pair[turn];
        const right = pair[1 - turn];

        const conflict = switch (left) {
            .private_kw, .static_kw => right == .abstract_kw,
            .async_kw => right == .abstract_kw or right == .declare_kw or right == .get_kw or
                right == .set_kw,
            .accessor_kw => right == .readonly_kw or right == .declare_kw,
            .override_kw => right == .declare_kw,
            .star_kw => right == .get_kw or right == .set_kw,
            .get_kw => right == .set_kw,
            else => false,
        };

        if (conflict) return true;
    }

    return false;
}

fn order_violated(pair: *const struct { current: Modifier, previous: Modifier }) bool {
    assert(@backingInt(pair.previous) <= @backingInt(Modifier.set_kw));
    assert(@backingInt(pair.current) <= @backingInt(Modifier.set_kw));
    if (is_accessibility(pair.current)) {
        return switch (pair.previous) {
            .static_kw, .abstract_kw, .override_kw, .readonly_kw, .accessor_kw, .async_kw => true,
            else => false,
        };
    }

    if (pair.current == .static_kw) {
        return pair.previous == .override_kw or pair.previous == .readonly_kw or
            pair.previous == .accessor_kw or pair.previous == .async_kw;
    }

    if (pair.current == .abstract_kw) {
        return pair.previous == .override_kw or pair.previous == .accessor_kw;
    }

    if (pair.current == .override_kw) {
        return pair.previous == .readonly_kw or pair.previous == .accessor_kw or
            pair.previous == .async_kw;
    }

    return false;
}

fn has_modifier(items: []const ModifierToken, target: Modifier) bool {
    assert(items.len <= modifier_list_max);

    for (items) |item| {
        if (item.kind == target) return true;
    }

    return false;
}

fn check_class_body_decorators(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    body: u32,
) void {
    assert(body < tree.count());
    assert(tree.kind_at(body) == .class_body);

    var pending_position: ?u32 = null;
    var child = tree.child_first_of(body);

    for (0..tree.count()) |_| {
        const held = child orelse break;
        const kind = tree.kind_at(held);

        if (kind == .decorator) {
            if (pending_position == null) pending_position = tree.at(held).token_start;
        } else if (pending_position) |position| {
            if (!decorated_class_member_allowed(context, tree, held)) {
                if (is_static_method(context, tree, held)) {
                    scan.record_semantic(context, tree, outcome, .invalid_decorator, position);
                } else {
                    scan.record_early(context, tree, outcome, .invalid_decorator, position);
                }
            }

            pending_position = null;
        } else {}

        child = tree.sibling_next_of(held);
    }

    if (pending_position) |position| {
        scan.record_early(context, tree, outcome, .invalid_decorator, position);
    }
}

fn decorated_class_member_allowed(
    context: *const Context,
    tree: *const Tree,
    member: u32,
) bool {
    assert(member < tree.count());
    assert(context.dialect.typed());

    return switch (tree.kind_at(member)) {
        .method_definition => !scan.is_constructor_member(context, tree, member),
        .public_field_definition => field_allows_decorator(context, tree, member),
        else => false,
    };
}

fn is_static_method(context: *const Context, tree: *const Tree, member: u32) bool {
    assert(member < tree.count());
    assert(context.dialect.typed());

    if (tree.kind_at(member) != .method_definition) return false;

    const key = scan.member_key_node(tree, member) orelse return false;
    const start = scan.member_modifiers_start(tree, member);

    return scan.token_in_range(
        context,
        .{ .end = tree.at(key).token_start, .start = start },
        .static_keyword,
    ) != null;
}

fn field_allows_decorator(context: *const Context, tree: *const Tree, member: u32) bool {
    assert(member < tree.count());
    assert(tree.kind_at(member) == .public_field_definition);

    const key = scan.member_key_node(tree, member) orelse return true;
    const start = scan.member_modifiers_start(tree, member);
    const key_start = tree.at(key).token_start;

    if (scan.word_in_range(context, .{ .end = key_start, .start = start }, "declare") != null) {
        return false;
    }

    if (scan.word_in_range(context, .{ .end = key_start, .start = start }, "abstract") != null) {
        return false;
    }

    return true;
}

fn check_parameter_modifiers(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .required_parameter or tree.kind_at(node) == .optional_parameter);

    const parent = tree.parent_of(node) orelse return;
    if (tree.kind_at(parent) != .formal_parameters) return;

    const pattern = parameter_pattern_node(tree, node) orelse return;
    var items: [modifier_list_max]ModifierToken = undefined;
    var seen_modifier = false;
    var has_decorator = false;
    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse break;
        if (held == pattern) break;

        switch (tree.kind_at(held)) {
            .decorator => {
                has_decorator = true;

                if (seen_modifier) {
                    const start = tree.at(held).token_start;

                    scan.record_early(context, tree, outcome, .invalid_decorator, start);
                }
            },
            .accessibility_modifier, .override_modifier => seen_modifier = true,
            else => {},
        }

        child = tree.sibling_next_of(held);
    }

    if (has_decorator) {
        if (!parameter_decorator_allowed(context, tree, parent)) {
            const decorator_first = scan.child_of_kind(tree, node, .decorator).?;
            const start = tree.at(decorator_first).token_start;

            scan.record_early(context, tree, outcome, .invalid_decorator, start);
        }
    }

    const count = collect_parameter_modifiers(context, tree, node, &items);

    validate_modifier_list(context, tree, outcome, items[0..count], .class_field);
    check_parameter_modifier_order_and_breaks(context, tree, outcome, node, items[0..count]);
    check_parameter_override_extends(context, tree, outcome, parent, items[0..count]);
}

fn check_parameter_override_extends(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    parameters: u32,
    items: []const ModifierToken,
) void {
    assert(parameters < tree.count());
    assert(items.len <= modifier_list_max);

    for (items) |item| {
        if (item.kind != .override_kw) continue;

        const ctor = tree.parent_of(parameters) orelse continue;

        if (!in_derived_class(tree, ctor)) {
            scan.record_semantic(context, tree, outcome, .invalid_modifier, item.position);
        }
    }
}

fn collect_parameter_modifiers(
    context: *const Context,
    tree: *const Tree,
    parameter: u32,
    buffer: *[modifier_list_max]ModifierToken,
) usize {
    assert(parameter < tree.count());
    assert(context.tokens.len == context.raw.len);

    var count: usize = 0;
    var modifiers: scan.ModifierTokens = .init(tree, parameter);

    for (0..context.tokens.len) |_| {
        const position = modifiers.next(tree) orelse break;
        const modifier = modifier_of_token(context, position) orelse continue;
        if (count == buffer.len) break;

        buffer[count] = .{ .kind = modifier, .position = position };
        count += 1;
    }

    assert(count <= buffer.len);

    return count;
}

fn check_parameter_modifier_order_and_breaks(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    parameter: u32,
    items: []const ModifierToken,
) void {
    assert(parameter < tree.count());
    assert(items.len <= modifier_list_max);

    const limit = tree.at(parameter).token_end;

    for (items) |item| {
        const next = scan.significant_next(context, .{
            .from = item.position + 1,
            .limit = limit,
        }) orelse continue;

        if (scan.line_break_between(context, .{ .first = item.position, .second = next })) {
            scan.record_early(context, tree, outcome, .invalid_modifier, next);
        }

        if (decorator_after(tree, .{
            .parameter = parameter,
            .position = item.position,
        })) |decrement_position| {
            scan.record_early(context, tree, outcome, .invalid_decorator, decrement_position);
        }
    }
}

fn decorator_after(tree: *const Tree, bounds: struct { parameter: u32, position: u32 }) ?u32 {
    assert(bounds.parameter < tree.count());
    assert(bounds.position < tree.at(bounds.parameter).token_end);

    var child = tree.child_first_of(bounds.parameter);

    for (0..tree.count()) |_| {
        const held = child orelse return null;

        if (tree.kind_at(held) == .decorator) {
            const start = tree.at(held).token_start;
            if (start > bounds.position) return start;
        }

        child = tree.sibling_next_of(held);
    }

    return null;
}

fn parameter_decorator_allowed(context: *const Context, tree: *const Tree, parameters: u32) bool {
    assert(parameters < tree.count());
    assert(tree.kind_at(parameters) == .formal_parameters);

    const owner = tree.parent_of(parameters) orelse return false;
    if (tree.kind_at(owner) != .method_definition) return false;

    const container = tree.parent_of(owner) orelse return false;
    if (tree.kind_at(container) != .class_body) return false;

    const class_node = tree.parent_of(container) orelse return false;
    if (!is_class_declaration_for_decorator(context, tree, class_node)) return false;

    return !scan.in_ambient_context(context, tree, owner);
}

fn is_class_declaration_for_decorator(
    context: *const Context,
    tree: *const Tree,
    class_node: u32,
) bool {
    assert(class_node < tree.count());
    assert(context.tokens.len == context.raw.len);

    switch (tree.kind_at(class_node)) {
        .abstract_class_declaration, .class_declaration => return true,
        .class => {
            const parent = tree.parent_of(class_node) orelse return false;
            if (tree.kind_at(parent) != .export_statement) return false;

            const parent_start = tree.at(parent).token_start;
            const class_start = tree.at(class_node).token_start;

            return scan.token_in_range(
                context,
                .{ .end = class_start, .start = parent_start },
                .default_keyword,
            ) != null;
        },
        else => return false,
    }
}

fn parameter_pattern_node(tree: *const Tree, parameter: u32) ?u32 {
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

fn check_exported_import(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .export_statement);

    const child = tree.child_first_of(node) orelse return;
    if (tree.kind_at(child) != .import_statement) return;
    if (scan.has_child_kind(tree, child, .import_require_clause)) return;

    scan.record_early(context, tree, outcome, .invalid_export, tree.at(node).token_start);
}

fn check_split_decorators(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .export_statement);

    const first = tree.child_first_of(node) orelse return;
    if (tree.kind_at(first) != .decorator) return;

    var held = first;

    for (0..tree.count()) |_| {
        if (tree.kind_at(held) != .decorator) break;

        held = tree.sibling_next_of(held) orelse return;
    }

    const trailing = scan.child_of_kind(tree, held, .decorator) orelse return;

    scan.record_semantic(
        context,
        tree,
        outcome,
        .invalid_decorator,
        tree.at(trailing).token_start,
    );
}

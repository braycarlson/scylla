const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const names = @import("names.zig");
const nodes = @import("nodes.zig");
const tokens = @import("tokens.zig");
const type_scan = @import("../check_typescript.zig").scan;
const Tree = TreeType(Kind);
pub const PrivateNames = names.TableType(PrivateDecl);
pub const PrivateDecl = struct {
    flags: u8 align(4),
    is_static: bool,
};

const ClassCheckState = struct {
    ambient: bool,
    constructor_count: u32 = 0,
    names: PrivateNames = .empty,
};

const PrivateSpec = struct {
    flag: u8,
    is_static: bool,
};

const flag_field: u8 = 1 << 0;
const flag_getter: u8 = 1 << 1;
const flag_method: u8 = 1 << 2;
const flag_setter: u8 = 1 << 3;
const flag_signature: u8 = 1 << 4;

pub fn check_class_body(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    body_node: u32,
    ambient: bool,
) void {
    assert(body_node < tree.count());
    assert(tree.kind_at(body_node) == .class_body);

    var state: ClassCheckState = .{ .ambient = ambient };
    var child = tree.child_first_of(body_node);

    for (0..tree.count()) |_| {
        const member = child orelse break;
        const kind = tree.kind_at(member);
        const interrupted = context.interrupted(tree, member);

        switch (kind) {
            .field_definition, .public_field_definition => {
                if (!interrupted) check_field_member(context, tree, outcome, member, &state);
            },
            .abstract_method_signature, .method_definition, .method_signature => {
                if (!interrupted) check_method_member(context, tree, outcome, member, &state);
            },
            else => {},
        }

        child = tree.sibling_next_of(member);
    }
}

fn check_field_member(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    member: u32,
    state: *ClassCheckState,
) void {
    assert(member < tree.count());
    assert(context.tokens.len == context.raw.len);

    const information = nodes.class_member_information(context, tree, member);
    const key = information.key_node orelse return;

    if (information.key_kind == .private) {
        const specification: PrivateSpec = .{
            .flag = flag_field,
            .is_static = information.is_static,
        };

        check_private_name(context, tree, outcome, key, specification, state);

        return;
    }

    const named_key = information.key_kind == .identifier or information.key_kind == .string;
    if (!named_key) return;

    const atom = nodes.name_atom_of(context, tree, key);

    if (tokens.name_eql_ascii(&atom, "constructor")) {
        nodes.record_early(context, tree, outcome, .invalid_class_member, tree.at(key).token_start);

        return;
    }

    const forbidden_prototype = !state.ambient and
        information.is_static and
        tokens.name_eql_ascii(&atom, "prototype");

    if (forbidden_prototype) {
        const start = tree.at(key).token_start;

        if (field_is_declared(context, tree, .{ .key_start = start, .member = member })) {
            nodes.record_semantic(context, tree, outcome, .invalid_class_member, start);
        } else {
            nodes.record_early(context, tree, outcome, .invalid_class_member, start);
        }
    }
}

fn field_is_declared(
    context: *const Context,
    tree: *const Tree,
    options: struct { key_start: u32, member: u32 },
) bool {
    assert(options.member < tree.count());
    assert(tree.at(options.member).token_start <= options.key_start);

    if (!context.dialect.typed()) return false;

    const start = type_scan.member_modifiers_start(tree, options.member);

    return type_scan.word_in_range(
        context,
        .{ .end = options.key_start, .start = start },
        "declare",
    ) != null;
}

fn check_method_member(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    member: u32,
    state: *ClassCheckState,
) void {
    assert(member < tree.count());
    assert(context.tokens.len == context.raw.len);

    const information = nodes.class_member_information(context, tree, member);
    const key = information.key_node orelse return;
    const is_signature = tree.kind_at(member) != .method_definition;

    if (information.key_kind == .private) {
        const flag: u8 = if (information.is_getter)
            flag_getter
        else if (information.is_setter)
            flag_setter
        else if (is_signature)
            flag_signature
        else
            flag_method;

        const specification: PrivateSpec = .{ .flag = flag, .is_static = information.is_static };

        check_private_name(context, tree, outcome, key, specification, state);

        return;
    }

    const named_key = information.key_kind == .identifier or information.key_kind == .string;
    if (!named_key) return;

    const atom = nodes.name_atom_of(context, tree, key);
    const is_accessor = information.is_getter or information.is_setter;

    const forbidden_prototype = information.is_static and
        !(state.ambient and is_accessor) and
        tokens.name_eql_ascii(&atom, "prototype");

    if (forbidden_prototype) {
        const start = tree.at(key).token_start;

        if (is_signature) {
            nodes.record_semantic(context, tree, outcome, .invalid_class_member, start);
        } else {
            nodes.record_early(context, tree, outcome, .invalid_class_member, start);
        }

        return;
    }

    if (tokens.name_eql_ascii(&atom, "constructor")) {
        check_constructor_named(context, tree, outcome, member, information, state);
    }
}

fn check_constructor_named(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    member: u32,
    information: nodes.MemberInfo,
    state: *ClassCheckState,
) void {
    assert(member < tree.count());
    assert(information.key_kind == .identifier or information.key_kind == .string);

    const key = information.key_node orelse return;
    const typed = context.dialect.typed();
    const is_marked = information.is_getter or information.is_setter or information.is_generator;
    const is_special = is_marked or information.is_async;
    const is_checked = !information.is_static or (typed and is_marked);
    const is_typed_string = typed and information.key_kind == .string;
    if (!is_checked) return;

    if (is_typed_string) {
        if (!nodes.member_is_constructor(context, tree, member)) return;
    }

    if (is_special) {
        const is_keyed = typed and is_marked;
        const marked = if (is_keyed) key else member;
        const start = tree.at(marked).token_start;
        const is_signature = tree.kind_at(member) != .method_definition;
        const is_semantic = information.is_static or is_signature;

        if (is_semantic) {
            nodes.record_semantic(context, tree, outcome, .invalid_class_member, start);
        } else {
            nodes.record_early(context, tree, outcome, .invalid_class_member, start);
        }

        return;
    }

    if (tree.kind_at(member) == .method_definition) {
        state.constructor_count += 1;

        if (state.constructor_count > 1) {
            const start = tree.at(key).token_start;

            nodes.record_early(context, tree, outcome, .invalid_class_member, start);
        }
    }
}

fn check_private_name(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    key: u32,
    specification: PrivateSpec,
    state: *ClassCheckState,
) void {
    assert(key < tree.count());
    assert(tree.kind_at(key) == .private_property_identifier);
    assert(specification.flag != 0);

    const text = context.node_text(tree, key);

    if (tokens.ident_eql_ascii(&.{ .target = "#constructor", .text = text })) {
        const start = tree.at(key).token_start;

        if (state.ambient) {
            nodes.record_semantic(context, tree, outcome, .invalid_private_name, start);
        } else {
            nodes.record_early(context, tree, outcome, .invalid_private_name, start);
        }
    }

    var matches = state.names.find(context, tree, key);

    if (matches.next()) |existing| {
        if (!private_pair_allowed(context.dialect.typed(), existing.value, specification)) {
            const start = tree.at(key).token_start;

            if (state.ambient) {
                nodes.record_semantic(context, tree, outcome, .duplicate_declaration, start);
            } else {
                nodes.record_early(context, tree, outcome, .duplicate_declaration, start);
            }
        }

        existing.value.flags |= specification.flag;

        return;
    }

    state.names.insert(context, tree, outcome, key, .{
        .flags = specification.flag,
        .is_static = specification.is_static,
    });
}

fn private_pair_allowed(typed: bool, existing: PrivateDecl, incoming: PrivateSpec) bool {
    assert(existing.flags != 0);
    assert(incoming.flag != 0);

    if (existing.is_static != incoming.is_static) return false;

    const accessor_pair = (existing.flags == flag_getter and incoming.flag == flag_setter) or
        (existing.flags == flag_setter and incoming.flag == flag_getter);

    if (accessor_pair) return true;

    if (!typed) return false;

    const overload_mask = flag_method | flag_signature;
    const existing_methodic = (existing.flags & ~overload_mask) == 0;
    const incoming_methodic = (incoming.flag & ~overload_mask) == 0;

    if (!existing_methodic) return false;
    if (!incoming_methodic) return false;

    const both_bodies = (existing.flags & flag_method) != 0 and incoming.flag == flag_method;

    return !both_bodies;
}

pub fn check_accessor_parameters(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    method_node: u32,
) void {
    assert(method_node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const information = nodes.class_member_information(context, tree, method_node);
    const is_accessor = information.is_getter or information.is_setter;
    if (!is_accessor) return;

    const parameters = nodes.child_first_of_kind(
        tree,
        method_node,
        .formal_parameters,
    ) orelse return;

    if (context.interrupted(tree, parameters)) return;

    var count: u32 = 0;
    var has_rest = false;
    var index: u32 = 0;
    var child = tree.child_first_of(parameters);

    for (0..tree.count()) |_| {
        const parameter = child orelse break;

        const is_this = index == 0 and context.dialect.typed() and
            nodes.parameter_is_this(tree, parameter);

        if (!is_this) {
            count += 1;

            if (is_rest_parameter(tree, parameter)) has_rest = true;
        }

        index += 1;
        child = tree.sibling_next_of(parameter);
    }

    if (information.is_getter) {
        if (count != 0) {
            const start = tree.at(parameters).token_start;

            nodes.record_early(context, tree, outcome, .invalid_parameter, start);
        }
    } else if (information.is_setter) {
        const invalid_setter = count != 1 or has_rest;

        if (invalid_setter) {
            const start = tree.at(parameters).token_start;

            nodes.record_early(context, tree, outcome, .invalid_parameter, start);
        }
    } else {}
}

fn is_rest_parameter(tree: *const Tree, parameter: u32) bool {
    assert(parameter < tree.count());

    switch (tree.kind_at(parameter)) {
        .rest_pattern => return true,
        .assignment_pattern => {
            const first = tree.child_first_of(parameter) orelse return false;
            return tree.kind_at(first) == .rest_pattern;
        },
        .required_parameter, .optional_parameter => {},
        else => return false,
    }

    const pattern = nodes.parameter_pattern_node(tree, parameter) orelse return false;

    assert(pattern > parameter);

    return tree.kind_at(pattern) == .rest_pattern;
}

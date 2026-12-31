const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const declarations = @import("declarations.zig");
const names = @import("names.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const scan = @import("scan.zig");
const Tree = TreeType(Kind);

pub const prototype_name: names.MemberName = .{
    .atom = .{ .is_string = false, .text = "prototype" },
};

const ClassEntryKind = enum {
    field,
    getter,
    setter,
    method_implementation,
    method_signature,
    parameter_property,
};

const AccessRank = enum(u2) {
    private = 0,
    protected = 1,
    public = 2,
};

const ClassEntry = struct {
    access: AccessRank,
    is_abstract: bool,
    is_static: bool,
    kind: ClassEntryKind,
    order: u32,
};

const ClassKey = struct {
    entry: ClassEntry,
    key: u32,
};

const ClassMembers = struct {
    has_abstract_property: bool = false,
    has_restricted_private: bool = false,
    table: ClassTable = .empty,
};

const ClassTable = names.MemberTableType(ClassEntry);

const MemberAccessRole = enum {
    read,
    read_write,
    write,
};

const TypeEntryKind = enum {
    property,
    getter,
    setter,
    method,
};

const TypeEntry = struct {
    kind: TypeEntryKind align(4),
    order: u32 = 0,
};

pub const TypeTable = names.MemberTableType(TypeEntry);

const IndexKeyKind = enum(u3) {
    string,
    number,
    symbol,
};

const PrivateAccessKind = enum {
    unrestricted,
    method,
    getter_only,
    setter_only,
};

const FieldInitContext = struct {
    class_name: ?[]const u8,
    members: *const ClassMembers,
    is_static: bool,
    order: u32,
};

const MergeEntry = struct {
    is_static: bool align(4),
    kind: TypeEntryKind,
    modifiers: MergeModifiers,
    order: u32,
};

const MergeModifiers = packed struct(u8) {
    is_abstract: bool = false,
    is_optional: bool = false,
    is_private: bool = false,
    is_protected: bool = false,
    is_readonly: bool = false,
    padding: u3 = 0,
};

const MergeTable = names.MemberTableType(MergeEntry);

pub const Merge = struct {
    bodies: u32 = 0,
    index_mask: u8 = 0,
    table: MergeTable = .empty,

    pub fn add(
        merge: *Merge,
        context: *const Context,
        tree: *Tree,
        outcome: *Structure,
        body: u32,
    ) void {
        assert(body < tree.count());
        assert(tree.kind_at(body) == .class_body or tree.kind_at(body) == .interface_body);

        var index_mask: u8 = 0;
        var child = tree.child_first_of(body);

        merge.bodies += 1;

        for (0..tree.count()) |_| {
            const held = child orelse break;

            child = tree.sibling_next_of(held);

            if (tree.kind_at(held) == .index_signature) {
                index_mask |= merge.add_index(context, tree, outcome, held);

                continue;
            }

            if (!merge.add_member(context, tree, outcome, held)) {
                nodes.record_exhausted(outcome);

                return;
            }
        }

        merge.index_mask |= index_mask;
    }

    fn add_index(
        merge: *const Merge,
        context: *const Context,
        tree: *Tree,
        outcome: *Structure,
        node: u32,
    ) u8 {
        assert(node < tree.count());
        assert(merge.bodies > 0);

        if (member_is_static(context, tree, node)) return 0;

        const kind = index_signature_keyword_key(context, tree, node) orelse return 0;
        const bit: u8 = @as(u8, 1) << @backingInt(kind);

        if (merge.index_mask & bit != 0) {
            const start = tree.at(node).token_start;

            scan.record_semantic(context, tree, outcome, .duplicate_declaration, start);
        }

        assert(@popCount(bit) == 1);

        return bit;
    }

    fn add_member(
        merge: *Merge,
        context: *const Context,
        tree: *Tree,
        outcome: *Structure,
        member: u32,
    ) bool {
        assert(member < tree.count());
        assert(merge.bodies > 0);

        if (tree.kind_at(member) == .method_definition) {
            if (scan.is_constructor_member(context, tree, member)) {
                return merge.add_parameters(context, tree, outcome, member);
            }
        }

        const kind = merge_entry_kind(context, tree, member) orelse return true;
        const key = scan.member_key_node(tree, member) orelse return true;

        return merge.add_entry(context, tree, outcome, key, .{
            .is_static = member_is_static(context, tree, member),
            .kind = kind,
            .modifiers = merge_modifiers(context, tree, .{ .key = key, .member = member }),
            .order = merge.bodies,
        });
    }

    fn add_parameters(
        merge: *Merge,
        context: *const Context,
        tree: *Tree,
        outcome: *Structure,
        member: u32,
    ) bool {
        assert(member < tree.count());
        assert(tree.kind_at(member) == .method_definition);

        const parameters = scan.child_of_kind(tree, member, .formal_parameters) orelse return true;
        var child = tree.child_first_of(parameters);

        for (0..tree.count()) |_| {
            const parameter = child orelse return true;

            child = tree.sibling_next_of(parameter);

            const name = parameter_property_name(context, tree, parameter) orelse continue;

            const added = merge.add_entry(context, tree, outcome, name, .{
                .is_static = false,
                .kind = .property,
                .modifiers = merge_modifiers(context, tree, .{ .key = name, .member = parameter }),
                .order = merge.bodies,
            });

            if (!added) return false;
        }

        unreachable;
    }

    fn add_entry(
        merge: *Merge,
        context: *const Context,
        tree: *Tree,
        outcome: *Structure,
        key: u32,
        entry: MergeEntry,
    ) bool {
        assert(key < tree.count());
        assert(entry.order == merge.bodies);

        const name = names.member_name(context, tree, key) orelse return true;
        var held = false;
        var matches = merge.table.find(context, tree, &name);

        for (0..tree.count() + 1) |_| {
            const previous = matches.next() orelse break;
            if (previous.value.is_static != entry.is_static) continue;
            if (previous.value.kind == entry.kind) held = true;
            if (previous.value.order == entry.order) continue;

            const start = tree.at(key).token_start;

            if (merge_entries_conflict(&.{ .next = entry.kind, .previous = previous.value.kind })) {
                scan.record_semantic(context, tree, outcome, .duplicate_declaration, start);
            } else if (merge_modifiers_differ(&.{ .next = entry, .previous = previous.value })) {
                scan.record_semantic(context, tree, outcome, .invalid_declaration, start);
            } else {}
        }

        if (held) return true;
        return merge.table.insert(context, tree, key, entry);
    }
};

pub fn check_node(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
) void {
    assert(node < tree.count());
    assert(context.dialect.typed());

    switch (tree.kind_at(node)) {
        .class_body => check_class_body(context, tree, outcome, node),
        .object_type, .interface_body => check_type_body(context, tree, outcome, node),
        .formal_parameters => check_signature_parameters(context, tree, outcome, node),
        .type_parameters => check_type_parameters(context, tree, outcome, node),
        else => {},
    }
}

fn check_type_parameters(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    list: u32,
) void {
    const scratch = context.scratch;
    const mark = scratch.used;
    defer scratch.release(mark);

    assert(list < tree.count());
    assert(tree.kind_at(list) == .type_parameters);

    var table: TypeTable = .empty;
    var child = tree.child_first_of(list);

    for (0..tree.count()) |_| {
        const parameter = child orelse return;

        child = tree.sibling_next_of(parameter);

        const key = scan.child_of_kind(tree, parameter, .type_identifier) orelse continue;
        const name = names.member_name(context, tree, key).?;
        var matches = table.find(context, tree, &name);

        if (matches.next()) |_| {
            const start = tree.at(key).token_start;

            scan.record_semantic(context, tree, outcome, .duplicate_declaration, start);

            continue;
        }

        const inserted = table.insert(context, tree, key, .{ .kind = .property });
        if (!inserted) return nodes.record_exhausted(outcome);
    }
}

fn check_class_body(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    body: u32,
) void {
    const scratch = context.scratch;
    const mark = scratch.used;
    defer scratch.release(mark);

    assert(body < tree.count());
    assert(tree.kind_at(body) == .class_body);

    var members: ClassMembers = .{};
    var index_mask: u8 = 0;
    var order: u32 = 0;
    var child = tree.child_first_of(body);

    for (0..tree.count()) |_| {
        const held = child orelse break;

        if (tree.kind_at(held) == .index_signature) {
            check_class_index_duplicate(context, tree, outcome, held, &index_mask);
        } else {
            check_class_member_duplicate(
                context,
                tree,
                outcome,
                .{ .member = held, .order = order },
                &members,
            );
        }

        order += 1;
        child = tree.sibling_next_of(held);
    }

    if (members.has_restricted_private) {
        check_private_member_accesses(context, tree, outcome, body, &members);
    }

    check_field_init_order(context, tree, outcome, body, &members);

    if (members.has_abstract_property) {
        check_abstract_accesses(context, tree, outcome, body, &members);
    }
}

fn check_class_index_duplicate(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    mask: *u8,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .index_signature);

    if (member_is_static(context, tree, node)) return;

    const key_kind = index_signature_keyword_key(context, tree, node) orelse return;
    const bit: u8 = @as(u8, 1) << @backingInt(key_kind);

    if ((mask.* & bit) == 0) {
        mask.* |= bit;
    } else {
        scan.record_semantic(
            context,
            tree,
            outcome,
            .duplicate_declaration,
            tree.at(node).token_start,
        );
    }
}

fn check_class_member_duplicate(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    options: struct { member: u32, order: u32 },
    members: *ClassMembers,
) void {
    assert(options.member < tree.count());
    assert(options.order < tree.count());

    if (tree.kind_at(options.member) == .method_definition) {
        if (scan.is_constructor_member(context, tree, options.member)) {
            add_parameter_properties(
                context,
                tree,
                outcome,
                .{ .member = options.member, .order = options.order },
                members,
            );

            return;
        }
    }

    const found = classify_class_member(context, tree, .{
        .member = options.member,
        .order = options.order,
    }) orelse return;

    add_class_entry(context, tree, outcome, found, members);
}

fn add_parameter_properties(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    options: struct { member: u32, order: u32 },
    members: *ClassMembers,
) void {
    assert(options.member < tree.count());
    assert(options.order < tree.count());
    assert(tree.kind_at(options.member) == .method_definition);

    if (!scan.has_child_kind(tree, options.member, .statement_block)) return;

    const parameters = scan.child_of_kind(tree, options.member, .formal_parameters) orelse return;
    var child = tree.child_first_of(parameters);

    for (0..tree.count()) |_| {
        const parameter = child orelse break;

        child = tree.sibling_next_of(parameter);

        const pattern = parameter_property_name(context, tree, parameter) orelse continue;

        add_class_entry(
            context,
            tree,
            outcome,
            .{
                .entry = .{
                    .access = .public,
                    .is_abstract = false,
                    .is_static = false,
                    .kind = .parameter_property,
                    .order = options.order,
                },
                .key = pattern,
            },
            members,
        );
    }
}

fn parameter_property_name(context: *const Context, tree: *const Tree, parameter: u32) ?u32 {
    assert(parameter < tree.count());
    assert(context.dialect.typed());

    switch (tree.kind_at(parameter)) {
        .optional_parameter, .required_parameter => {},
        else => return null,
    }

    const pattern = declarations.parameter_pattern_node(tree, parameter) orelse return null;
    if (tree.kind_at(pattern) != .identifier_node) return null;
    if (!declarations.parameter_has_property_modifier(context, tree, parameter)) return null;

    return pattern;
}

fn merge_entry_kind(context: *const Context, tree: *const Tree, member: u32) ?TypeEntryKind {
    assert(member < tree.count());
    assert(context.dialect.typed());

    return switch (tree.kind_at(member)) {
        .field_definition, .property_signature, .public_field_definition => .property,
        .abstract_method_signature, .method_definition, .method_signature => {
            return switch (scan.accessor_kind(context, tree, member)) {
                .get => .getter,
                .none => .method,
                .set => .setter,
            };
        },
        else => null,
    };
}

fn merge_modifiers(
    context: *const Context,
    tree: *const Tree,
    options: struct { key: u32, member: u32 },
) MergeModifiers {
    assert(options.member < tree.count());
    assert(options.key > options.member);

    const start = scan.member_modifiers_start(tree, options.member);
    const end = tree.at(options.key).token_start;

    const after = scan.significant_next(context, .{
        .from = tree.at(options.key).token_end,
        .limit = tree.at(options.member).token_end,
    });

    return .{
        .is_abstract = scan.word_in_range(
            context,
            .{ .end = end, .start = start },
            "abstract",
        ) != null,
        .is_optional = if (after) |position| context.raw[position] == .question else false,
        .is_private = scan.word_in_range(
            context,
            .{ .end = end, .start = start },
            "private",
        ) != null,
        .is_protected = scan.word_in_range(
            context,
            .{ .end = end, .start = start },
            "protected",
        ) != null,
        .is_readonly = scan.word_in_range(
            context,
            .{ .end = end, .start = start },
            "readonly",
        ) != null,
    };
}

fn merge_entries_conflict(
    pair: *const struct { next: TypeEntryKind, previous: TypeEntryKind },
) bool {
    assert(@backingInt(pair.previous) <= @backingInt(TypeEntryKind.method));
    assert(@backingInt(pair.next) <= @backingInt(TypeEntryKind.method));

    if (pair.previous == pair.next) return pair.previous == .getter or pair.previous == .setter;

    return pair.previous == .method or pair.next == .method;
}

fn merge_modifiers_differ(pair: *const struct { next: MergeEntry, previous: MergeEntry }) bool {
    assert(pair.previous.order < pair.next.order);
    assert(pair.previous.is_static == pair.next.is_static);

    if (pair.previous.kind != pair.next.kind) return false;

    return switch (pair.next.kind) {
        .getter, .setter => false,
        .method => pair.previous.modifiers.is_optional != pair.next.modifiers.is_optional,
        .property => pair.previous.modifiers != pair.next.modifiers,
    };
}

fn add_class_entry(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    found: ClassKey,
    members: *ClassMembers,
) void {
    assert(found.key < tree.count());
    assert(found.entry.order < tree.count());

    const entry = found.entry;
    const name = names.member_name(context, tree, found.key) orelse return;

    if (entry.is_static) {
        if (name.eql(&prototype_name)) check_static_prototype(context, tree, outcome, found.key);
    }

    var held = false;
    var matches = members.table.find(context, tree, &name);

    for (0..tree.count() + 1) |_| {
        const previous = matches.next() orelse break;
        if (previous.value.is_static != entry.is_static) continue;
        if (previous.value.kind == entry.kind) held = true;

        if (class_entries_conflict(&.{ .next = entry.kind, .previous = previous.value.kind })) {
            const start = tree.at(found.key).token_start;

            scan.record_semantic(context, tree, outcome, .duplicate_declaration, start);

            return;
        }

        if (accessor_pair_mismatch(&.{ .first = previous.value, .second = entry })) {
            const start = tree.at(found.key).token_start;

            scan.record_semantic(context, tree, outcome, .invalid_modifier, start);
        }
    }

    if (name.is_private) {
        if (entry.kind != .field) members.has_restricted_private = true;
    }

    if (entry.is_abstract) {
        if (!entry.is_static) {
            if (class_entry_is_property(entry.kind)) members.has_abstract_property = true;
        }
    }

    if (held) return;

    const inserted = members.table.insert(context, tree, found.key, entry);

    if (!inserted) nodes.record_exhausted(outcome);
}

fn check_static_prototype(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    key: u32,
) void {
    assert(key < tree.count());
    assert(context.dialect.typed());

    const start = tree.at(key).token_start;
    const member = tree.parent_of(key).?;

    switch (tree.kind_at(member)) {
        .field_definition, .public_field_definition => {
            const from = tree.at(member).token_start;
            const word = scan.word_in_range(context, .{ .end = start, .start = from }, "accessor");

            if (word == null) {
                if (scan.in_ambient_context(context, tree, tree.parent_of(member).?)) return;
            }
        },
        else => {},
    }

    scan.record_semantic(context, tree, outcome, .invalid_class_member, start);
}

fn class_entry_is_property(kind: ClassEntryKind) bool {
    assert(@backingInt(kind) <= @backingInt(ClassEntryKind.parameter_property));

    return switch (kind) {
        .field, .getter, .parameter_property, .setter => true,
        .method_implementation, .method_signature => false,
    };
}

fn accessor_pair_mismatch(pair: *const struct { first: ClassEntry, second: ClassEntry }) bool {
    assert(pair.first.is_static == pair.second.is_static);
    assert(pair.first.order <= pair.second.order);

    const pair_get_set = if (pair.first.kind == .getter)
        pair.second.kind == .setter
    else if (pair.first.kind == .setter)
        pair.second.kind == .getter
    else
        false;

    if (!pair_get_set) return false;

    const getter = if (pair.first.kind == .getter) pair.first else pair.second;
    const setter = if (pair.first.kind == .setter) pair.first else pair.second;

    if (@backingInt(getter.access) < @backingInt(setter.access)) return true;
    if (getter.is_abstract != setter.is_abstract) return true;

    return false;
}

fn classify_class_member(
    context: *const Context,
    tree: *const Tree,
    options: struct { member: u32, order: u32 },
) ?ClassKey {
    assert(options.member < tree.count());
    assert(context.dialect.typed());

    const kind = tree.kind_at(options.member);

    switch (kind) {
        .public_field_definition, .field_definition => {},
        .method_definition, .method_signature, .abstract_method_signature => {
            if (scan.is_constructor_member(context, tree, options.member)) return null;
        },
        else => return null,
    }

    const key = scan.member_key_node(tree, options.member) orelse return null;
    const module_start = scan.member_modifiers_start(tree, options.member);
    const key_start = tree.at(key).token_start;
    const is_abstract = kind == .abstract_method_signature or
        scan.word_in_range(
            context,
            .{ .end = key_start, .start = module_start },
            "abstract",
        ) != null;

    return .{
        .entry = .{
            .access = member_access_rank(context, .{ .end = key_start, .start = module_start }),
            .is_abstract = is_abstract,
            .is_static = member_is_static(context, tree, options.member),
            .kind = class_member_entry_kind(context, tree, options.member, kind),
            .order = options.order,
        },
        .key = key,
    };
}

fn member_access_rank(context: *const Context, bounds: struct { end: u32, start: u32 }) AccessRank {
    assert(bounds.start <= bounds.end);
    assert(bounds.end <= context.tokens.len);

    if (scan.word_in_range(
        context,
        .{ .end = bounds.end, .start = bounds.start },
        "private",
    ) != null) return .private;

    if (scan.word_in_range(
        context,
        .{ .end = bounds.end, .start = bounds.start },
        "protected",
    ) != null) return .protected;

    return .public;
}

fn class_member_entry_kind(
    context: *const Context,
    tree: *const Tree,
    member: u32,
    kind: Kind,
) ClassEntryKind {
    assert(member < tree.count());
    assert(kind == tree.kind_at(member));

    if (kind == .public_field_definition) return .field;
    if (kind == .field_definition) return .field;

    const accumulator = scan.accessor_kind(context, tree, member);
    if (accumulator == .get) return .getter;
    if (accumulator == .set) return .setter;

    if (kind == .method_definition) {
        if (scan.has_child_kind(tree, member, .statement_block)) return .method_implementation;
    }

    return .method_signature;
}

fn class_entries_conflict(
    pair: *const struct { next: ClassEntryKind, previous: ClassEntryKind },
) bool {
    assert(@backingInt(pair.previous) <= @backingInt(ClassEntryKind.parameter_property));
    assert(@backingInt(pair.next) <= @backingInt(ClassEntryKind.parameter_property));

    if (pair.previous == .getter) {
        if (pair.next == .setter) return false;
    }

    if (pair.previous == .setter) {
        if (pair.next == .getter) return false;
    }

    if (pair.previous == .method_signature) {
        if (pair.next == .method_signature) return false;
        if (pair.next == .method_implementation) return false;
    }

    if (pair.previous == .method_implementation) {
        if (pair.next == .method_signature) return false;
    }

    return true;
}

fn check_type_body(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    body: u32,
) void {
    const scratch = context.scratch;
    const mark = scratch.used;
    defer scratch.release(mark);

    assert(body < tree.count());
    assert(tree.kind_at(body) == .object_type or tree.kind_at(body) == .interface_body);

    var table: TypeTable = .empty;
    var index_mask: u8 = 0;
    var child = tree.child_first_of(body);

    for (0..tree.count()) |_| {
        const held = child orelse break;

        if (tree.kind_at(held) == .index_signature) {
            check_type_index_duplicate(context, tree, outcome, held, &index_mask);
        } else {
            check_type_member_duplicate(context, tree, outcome, held, &table);
        }

        child = tree.sibling_next_of(held);
    }
}

fn check_type_index_duplicate(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    node: u32,
    mask: *u8,
) void {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .index_signature);

    const key_kind = index_signature_keyword_key(context, tree, node) orelse return;
    const bit: u8 = @as(u8, 1) << @backingInt(key_kind);

    if ((mask.* & bit) == 0) {
        mask.* |= bit;
    } else {
        scan.record_semantic(
            context,
            tree,
            outcome,
            .duplicate_declaration,
            tree.at(node).token_start,
        );
    }
}

fn check_type_member_duplicate(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    member: u32,
    table: *TypeTable,
) void {
    assert(member < tree.count());
    assert(context.dialect.typed());

    const kind = type_member_kind(context, tree, member) orelse return;
    const key = scan.member_key_node(tree, member) orelse return;
    const name = names.member_name(context, tree, key) orelse return;
    var matches = table.find(context, tree, &name);

    for (0..tree.count() + 1) |_| {
        const previous = matches.next() orelse break;

        if (type_entries_conflict(&.{ .next = kind, .previous = previous.value.kind })) {
            const start = tree.at(key).token_start;

            scan.record_semantic(context, tree, outcome, .duplicate_declaration, start);

            return;
        }

        if (previous.value.kind == kind) return;
    }

    const inserted = table.insert(context, tree, key, .{ .kind = kind });

    if (!inserted) nodes.record_exhausted(outcome);
}

fn type_member_kind(context: *const Context, tree: *const Tree, member: u32) ?TypeEntryKind {
    assert(member < tree.count());
    assert(context.dialect.typed());

    return switch (tree.kind_at(member)) {
        .property_signature => .property,
        .method_signature => switch (scan.accessor_kind(context, tree, member)) {
            .get => .getter,
            .none => .method,
            .set => .setter,
        },
        else => null,
    };
}

fn type_entries_conflict(
    pair: *const struct { next: TypeEntryKind, previous: TypeEntryKind },
) bool {
    assert(@backingInt(pair.previous) <= @backingInt(TypeEntryKind.method));
    assert(@backingInt(pair.next) <= @backingInt(TypeEntryKind.method));

    if (pair.previous == .getter) {
        if (pair.next == .setter) return false;
    }

    if (pair.previous == .setter) {
        if (pair.next == .getter) return false;
    }

    if (pair.previous == .method) {
        if (pair.next == .method) return false;
    }

    return true;
}

fn check_signature_parameters(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    parameters: u32,
) void {
    const scratch = context.scratch;
    const mark = scratch.used;
    defer scratch.release(mark);

    assert(parameters < tree.count());
    assert(tree.kind_at(parameters) == .formal_parameters);

    const owner = tree.parent_of(parameters) orelse return;
    if (!is_bodiless_parameter_owner(tree, owner)) return;

    var bindings: nodes.PatternBindings = .init(tree, parameters);
    var texts: names.TextTable = .empty;

    for (0..tree.count()) |_| {
        const name = bindings.next(tree) orelse return;

        switch (texts.keep(context, tree, name)) {
            .exhausted => return nodes.record_exhausted(outcome),
            .fresh => {},
            .repeated => {
                const start = tree.at(name).token_start;

                scan.record_semantic(context, tree, outcome, .duplicate_parameter, start);
            },
        }
    }
}

fn is_bodiless_parameter_owner(tree: *const Tree, owner: u32) bool {
    assert(owner < tree.count());

    return switch (tree.kind_at(owner)) {
        .function_signature,
        .method_signature,
        .abstract_method_signature,
        .call_signature,
        .construct_signature,
        .function_type,
        .constructor_type,
        => true,
        .method_definition => !scan.has_child_kind(tree, owner, .statement_block),
        else => false,
    };
}

fn index_signature_keyword_key(
    context: *const Context,
    tree: *const Tree,
    node: u32,
) ?IndexKeyKind {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .index_signature);

    if (scan.has_child_kind(tree, node, .mapped_type_clause)) return null;

    const span = tree.at(node);

    const open = scan.token_in_range(
        context,
        .{ .end = span.token_end, .start = span.token_start },
        .bracket_open,
    ) orelse return null;

    const close = scan.token_in_range(
        context,
        .{ .end = span.token_end, .start = open + 1 },
        .bracket_close,
    ) orelse return null;

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse return null;
        const hspan = tree.at(held);

        if (hspan.token_start > open) {
            if (hspan.token_end <= close) {
                if (tree.kind_at(held) != .identifier_node) {
                    return keyword_key_of_type(context, tree, held);
                }
            }
        }

        child = tree.sibling_next_of(held);
    }

    return null;
}

fn keyword_key_of_type(context: *const Context, tree: *const Tree, node: u32) ?IndexKeyKind {
    assert(node < tree.count());
    assert(context.dialect.typed());

    var current = node;

    for (0..tree.count()) |_| {
        if (tree.kind_at(current) != .parenthesized_type) break;

        current = tree.child_first_of(current) orelse break;
    }

    if (tree.kind_at(current) != .predefined_type) return null;

    const text = context.token_text(tree.at(current).token_start);

    if (std.mem.eql(u8, text, "string")) return .string;
    if (std.mem.eql(u8, text, "number")) return .number;
    if (std.mem.eql(u8, text, "symbol")) return .symbol;

    return null;
}

pub fn member_is_static(context: *const Context, tree: *const Tree, member: u32) bool {
    assert(member < tree.count());
    assert(context.dialect.typed());

    const start = tree.at(member).token_start;
    const limit = if (scan.member_key_node(tree, member)) |key|
        tree.at(key).token_start
    else if (scan.token_in_range(
        context,
        .{ .end = tree.at(member).token_end, .start = start },
        .bracket_open,
    )) |open|
        open
    else
        tree.at(member).token_end;

    return scan.token_in_range(context, .{ .end = limit, .start = start }, .static_keyword) != null;
}

fn private_access_kind(
    context: *const Context,
    tree: *const Tree,
    members: *const ClassMembers,
    property: u32,
) PrivateAccessKind {
    assert(property < tree.count());
    assert(tree.kind_at(property) == .private_property_identifier);

    const name = names.member_name(context, tree, property).?;
    var matches = members.table.find(context, tree, &name);
    var has_getter = false;
    var has_setter = false;

    for (0..tree.count() + 1) |_| {
        const entry = matches.next() orelse break;

        switch (entry.value.kind) {
            .field, .parameter_property => return .unrestricted,
            .method_implementation, .method_signature => return .method,
            .getter => has_getter = true,
            .setter => has_setter = true,
        }
    }

    if (has_getter) {
        return if (has_setter) .unrestricted else .getter_only;
    }

    if (has_setter) return .setter_only;

    return .unrestricted;
}

fn check_private_member_accesses(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    body: u32,
    members: *const ClassMembers,
) void {
    assert(body < tree.count());
    assert(tree.kind_at(body) == .class_body);

    var descent: scan.Descent = .init(tree, body);

    for (0..tree.count()) |_| {
        const current = descent.next() orelse return;
        if (tree.kind_at(current) != .member_expression) continue;

        check_single_private_member(
            context,
            tree,
            outcome,
            .{ .body = body, .member_expression = current },
            members,
        );
    }
}

fn check_single_private_member(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    options: struct { body: u32, member_expression: u32 },
    members: *const ClassMembers,
) void {
    assert(options.member_expression < tree.count());
    assert(options.body < tree.count());
    assert(tree.kind_at(options.member_expression) == .member_expression);

    const property = scan.child_last(tree, options.member_expression) orelse return;
    if (tree.kind_at(property) != .private_property_identifier) return;

    const name = context.node_text(tree, property);
    const kind = private_access_kind(context, tree, members, property);
    if (kind == .unrestricted) return;

    if (private_name_shadowed_between(
        context,
        tree,
        .{ .node = options.member_expression, .outer_body = options.body },
        name,
    )) return;

    const role = member_access_role(context, tree, options.member_expression);

    switch (kind) {
        .unrestricted => {},
        .method, .getter_only => {
            if (role != .read) {
                const position = tree.at(property).token_start;

                scan.record_semantic(context, tree, outcome, .invalid_assignment_target, position);
            }
        },
        .setter_only => {
            if (role != .write) {
                const start = tree.at(options.member_expression).token_start;

                scan.record_semantic(context, tree, outcome, .invalid_expression, start);
            }
        },
    }
}

fn private_name_shadowed_between(
    context: *const Context,
    tree: *const Tree,
    options: struct { node: u32, outer_body: u32 },
    name: []const u8,
) bool {
    assert(options.node < tree.count());
    assert(options.outer_body < tree.count());

    var current = tree.parent_of(options.node);

    for (0..tree.count()) |_| {
        const held = current orelse return false;
        if (held == options.outer_body) return false;

        if (tree.kind_at(held) == .class_body) {
            if (class_body_declares_private(context, tree, held, name)) return true;
        }

        current = tree.parent_of(held);
    }

    return false;
}

fn class_body_declares_private(
    context: *const Context,
    tree: *const Tree,
    body: u32,
    name: []const u8,
) bool {
    assert(body < tree.count());
    assert(tree.kind_at(body) == .class_body);

    var child = tree.child_first_of(body);

    for (0..tree.count()) |_| {
        const held = child orelse return false;

        if (scan.member_key_node(tree, held)) |key| {
            if (tree.kind_at(key) == .private_property_identifier) {
                if (std.mem.eql(u8, context.node_text(tree, key), name)) return true;
            }
        }

        child = tree.sibling_next_of(held);
    }

    return false;
}

fn assignment_is_logical(context: *const Context, tree: *const Tree, assignment: u32) bool {
    assert(assignment < tree.count());
    assert(tree.kind_at(assignment) == .augmented_assignment_expression);

    const left = tree.at(tree.child_first_of(assignment).?);
    const limit = tree.at(assignment).token_end;

    const operator = scan.significant_next(context, .{
        .from = left.token_end,
        .limit = limit,
    }) orelse return false;

    return switch (context.raw[operator]) {
        .ampersand_ampersand_equal, .bar_bar_equal, .question_question_equal => true,
        else => false,
    };
}

fn member_access_role(
    context: *const Context,
    tree: *const Tree,
    member_expression: u32,
) MemberAccessRole {
    assert(member_expression < tree.count());
    assert(tree.kind_at(member_expression) == .member_expression);

    var current = member_expression;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(current) orelse return .read;

        switch (tree.kind_at(parent)) {
            .parenthesized_expression => current = parent,
            .assignment_expression => {
                return if (tree.child_first_of(parent) == current) .write else .read;
            },
            .augmented_assignment_expression => {
                if (tree.child_first_of(parent) != current) return .read;

                return if (assignment_is_logical(context, tree, parent)) .write else .read_write;
            },
            .update_expression => return .read_write,
            .for_in_statement => {
                return if (tree.child_first_of(parent) == current) .write else .read;
            },
            .array_pattern, .object_pattern, .rest_pattern => return .write,
            .pair_pattern => {
                return if (tree.child_first_of(parent) == current) .read else .write;
            },
            .assignment_pattern, .object_assignment_pattern => {
                return if (tree.child_first_of(parent) == current) .write else .read;
            },
            .array, .object, .spread_element => current = parent,
            .pair => {
                if (tree.child_first_of(parent) == current) return .read;
                current = parent;
            },
            else => return .read,
        }
    }

    return .read;
}

fn check_field_init_order(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    body: u32,
    members: *const ClassMembers,
) void {
    assert(body < tree.count());
    assert(tree.kind_at(body) == .class_body);

    const cls = tree.parent_of(body) orelse return;
    const class_name = class_own_name(context, tree, cls);
    var order: u32 = 0;
    var child = tree.child_first_of(body);

    for (0..tree.count()) |_| {
        const held = child orelse break;
        switch (tree.kind_at(held)) {
            .public_field_definition, .field_definition => {
                if (field_initializer_node(context, tree, held)) |init_expression| {
                    const is_static = member_is_static(context, tree, held);

                    check_initializer_field_references(
                        context,
                        tree,
                        outcome,
                        init_expression,
                        &.{
                            .class_name = class_name,
                            .members = members,
                            .is_static = is_static,
                            .order = order,
                        },
                    );
                }
            },
            .class_static_block => {
                check_initializer_field_references(
                    context,
                    tree,
                    outcome,
                    held,
                    &.{
                        .class_name = class_name,
                        .members = members,
                        .is_static = true,
                        .order = order,
                    },
                );
            },
            else => {},
        }

        order += 1;
        child = tree.sibling_next_of(held);
    }
}

fn class_own_name(context: *const Context, tree: *const Tree, cls: u32) ?[]const u8 {
    assert(cls < tree.count());
    assert(context.dialect.typed());

    const first = tree.child_first_of(cls) orelse return null;

    return switch (tree.kind_at(first)) {
        .type_identifier, .identifier_node => context.node_text(tree, first),
        else => null,
    };
}

fn field_initializer_node(context: *const Context, tree: *const Tree, field: u32) ?u32 {
    assert(field < tree.count());
    assert(context.dialect.typed());

    const key = scan.member_key_node(tree, field) orelse return null;
    const ann = scan.child_of_kind(tree, field, .type_annotation);
    const after = if (ann) |type_node| tree.at(type_node).token_end else tree.at(key).token_end;
    var child = tree.child_first_of(field);

    for (0..tree.count()) |_| {
        const held = child orelse return null;
        const start = tree.at(held).token_start;

        if (start >= after) {
            if (scan.token_in_range(context, .{ .end = start, .start = after }, .equal) != null) {
                return held;
            }
        }

        child = tree.sibling_next_of(held);
    }

    return null;
}

fn check_initializer_field_references(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    root: u32,
    information: *const FieldInitContext,
) void {
    assert(root < tree.count());
    assert(information.order < tree.count());

    var descent: scan.Descent = .init(tree, root);

    for (0..tree.count()) |_| {
        const current = descent.next() orelse return;
        const kind = tree.kind_at(current);

        if (init_walk_stops(kind)) {
            descent.skip(tree, current);
        } else if (kind == .member_expression) {
            check_field_reference_member(context, tree, outcome, current, information);
        } else {}
    }
}

fn check_field_reference_member(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    member_expression: u32,
    information: *const FieldInitContext,
) void {
    assert(information.order < tree.count());
    assert(member_expression < tree.count());
    assert(tree.kind_at(member_expression) == .member_expression);

    const raw_object = tree.child_first_of(member_expression) orelse return;
    const property = scan.child_last(tree, member_expression) orelse return;
    const property_kind = tree.kind_at(property);

    if (property_kind != .property_identifier) {
        if (property_kind != .private_property_identifier) return;
    }

    const object = unwrap_receiver(tree, raw_object);
    const object_kind = tree.kind_at(object);
    const receiver_matches = if (object_kind == .this)
        true
    else if (object_kind == .identifier_node) blk: {
        if (!information.is_static) break :blk false;
        const cname = information.class_name orelse break :blk false;
        break :blk std.mem.eql(u8, context.node_text(tree, object), cname);
    } else false;

    if (!receiver_matches) return;

    const name = names.member_name(context, tree, property) orelse return;
    var matches = information.members.table.find(context, tree, &name);

    for (0..tree.count() + 1) |_| {
        const entry = matches.next() orelse return;
        if (entry.value.kind != .field) continue;
        if (entry.value.is_static != information.is_static) continue;
        if (entry.value.order < information.order) continue;
        if (key_is_optional(context, tree, entry.key)) return;

        const start = tree.at(property).token_start;

        scan.record_semantic(context, tree, outcome, .invalid_expression, start);

        return;
    }
}

fn key_is_optional(context: *const Context, tree: *const Tree, key: u32) bool {
    assert(key < tree.count());
    assert(context.tokens.len == context.raw.len);

    const member = tree.parent_of(key) orelse return false;
    const start = tree.at(key).token_end;

    const mark = scan.significant_next(context, .{
        .from = start,
        .limit = tree.at(member).token_end,
    }) orelse
        return false;

    return context.raw[mark] == .question;
}

fn unwrap_receiver(tree: *const Tree, node: u32) u32 {
    assert(node < tree.count());

    var held = node;

    for (0..tree.count()) |_| {
        switch (tree.kind_at(held)) {
            .non_null_expression, .parenthesized_expression => {
                held = tree.child_first_of(held) orelse return held;
            },
            else => return held,
        }
    }

    unreachable;
}

fn init_walk_stops(kind: Kind) bool {
    return switch (kind) {
        .abstract_class_declaration,
        .arrow_function,
        .class,
        .class_declaration,
        .function_declaration,
        .function_expression,
        .generator_function,
        .generator_function_declaration,
        .method_definition,
        .type_annotation,
        .type_arguments,
        .type_query,
        => true,
        else => false,
    };
}

fn check_abstract_accesses(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    body: u32,
    members: *const ClassMembers,
) void {
    assert(tree.kind_at(body) == .class_body);
    assert(members.has_abstract_property);

    const class = tree.parent_of(body) orelse return;
    if (tree.kind_at(class) != .abstract_class_declaration) return;

    var child = tree.child_first_of(body);

    for (0..tree.count()) |_| {
        const member = child orelse return;

        child = tree.sibling_next_of(member);

        switch (tree.kind_at(member)) {
            .field_definition, .public_field_definition => {
                if (member_is_static(context, tree, member)) continue;

                const value = field_initializer_node(context, tree, member) orelse continue;

                check_abstract_references(context, tree, outcome, value, members);
            },
            .method_definition => {
                if (!scan.is_constructor_member(context, tree, member)) continue;
                if (!scan.has_child_kind(tree, member, .statement_block)) continue;

                const parameters = scan.child_of_kind(tree, member, .formal_parameters).?;
                const block = scan.child_of_kind(tree, member, .statement_block).?;

                check_abstract_references(context, tree, outcome, parameters, members);
                check_abstract_references(context, tree, outcome, block, members);
            },
            else => {},
        }
    }

    unreachable;
}

fn check_abstract_references(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    root: u32,
    members: *const ClassMembers,
) void {
    assert(root < tree.count());
    assert(members.has_abstract_property);

    var descent: scan.Descent = .init(tree, root);

    for (0..tree.count()) |_| {
        const node = descent.next() orelse return;

        if (init_walk_stops(tree.kind_at(node))) {
            descent.skip(tree, node);

            continue;
        }

        const name = abstract_access_node(tree, node) orelse continue;
        if (!is_abstract_property_name(context, tree, members, name)) continue;

        const start = tree.at(name).token_start;

        scan.record_semantic(context, tree, outcome, .invalid_expression, start);
    }
}

fn abstract_access_node(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());

    const parent = tree.parent_of(node) orelse return null;

    if (tree.kind_at(node) == .member_expression) {
        const object = tree.child_first_of(node).?;
        if (tree.kind_at(object) != .this) return null;

        return scan.child_last(tree, node);
    }

    if (tree.kind_at(parent) != .object_pattern) return null;

    const target = tree.parent_of(parent) orelse return null;

    switch (tree.kind_at(target)) {
        .assignment_expression, .variable_declarator => {},
        else => return null,
    }

    if (tree.child_first_of(target) != parent) return null;
    if (tree.kind_at(scan.child_last(tree, target).?) != .this) return null;

    return switch (tree.kind_at(node)) {
        .object_assignment_pattern, .pair_pattern => tree.child_first_of(node),
        .shorthand_property_identifier_pattern => node,
        else => null,
    };
}

fn is_abstract_property_name(
    context: *const Context,
    tree: *const Tree,
    members: *const ClassMembers,
    property: u32,
) bool {
    assert(property < tree.count());
    assert(members.has_abstract_property);

    const name = names.member_name(context, tree, property) orelse return false;
    var matches = members.table.find(context, tree, &name);

    for (0..tree.count() + 1) |_| {
        const entry = matches.next() orelse return false;
        if (!entry.value.is_abstract) continue;
        if (entry.value.is_static) continue;
        if (class_entry_is_property(entry.value.kind)) return true;
    }

    return false;
}

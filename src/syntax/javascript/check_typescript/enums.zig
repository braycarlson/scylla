const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Diagnostic = @import("../../diagnostic.zig").Diagnostic;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const expressions = @import("expressions.zig");
const globals = @import("globals.zig");
const member_index = @import("member_index.zig");
const names = @import("names.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const tokens = @import("../check_ecmascript.zig").tokens;
const Table = symbols.Table;
const Tree = TreeType(Kind);
const MemberTable = names.MemberTableType(Member);

const ValueKind = enum(u32) {
    none,
    number,
    string,
    unknown,
};

const Value = struct {
    kind: ValueKind,
    bits: [2]u32 = @splat(0),

    const none: Value = .{ .kind = .none };
    const string: Value = .{ .kind = .string };
    const unknown: Value = .{ .kind = .unknown };

    fn of(value: f64) Value {
        return .{ .bits = @bitCast(value), .kind = .number };
    }

    fn valid(value: Value) bool {
        if (value.kind == .number) return true;
        return value.bits[0] == 0 and value.bits[1] == 0;
    }

    fn number(value: Value) f64 {
        assert(value.kind == .number);

        return @bitCast(value.bits);
    }

    fn incremented(value: Value) Value {
        assert(value.valid());

        return switch (value.kind) {
            .none, .string => .none,
            .number => .of(value.number() + 1),
            .unknown => .unknown,
        };
    }
};

const Member = struct {
    order: u32,
    value: Value,
};

pub const Answer = struct {
    value: Value,
};

const Frame = struct {
    constant: u32 = symbols.none,
    cursor: u32 = symbols.none,
    held: Value = .none,
    location: u32,
    node: u32,
    parent: u32,
};

const Step = union(enum) {
    follow: Follow,
    push: u32,
    value: Value,

    const Follow = struct {
        constant: u32 = symbols.none,
        location: u32,
        node: u32,
    };
};

const Reference = struct {
    name: names.MemberName,
    node: u32,
};

const Position = struct {
    location: u32,
    node: u32,
};

const Enum = struct {
    ambient: bool,
    body: u32,
    constant: bool,
    context: *const Context,
    declaration: u32,
    members: MemberTable = .empty,
    order: u32 = 0,
    outcome: *Structure,
    table: *const Table,
    tree: *Tree,

    fn collect(held: *Enum) bool {
        const context = held.context;
        const tree = held.tree;

        assert(held.order == 0);
        assert(tree.kind_at(held.body) == .enum_body);

        var order: u32 = 0;
        var child = tree.child_first_of(held.body);

        for (0..tree.count()) |_| {
            const member = child orelse break;
            const key = member_key(tree, member);

            child = tree.sibling_next_of(member);
            order += 1;

            const name = names.member_name(context, tree, key) orelse continue;
            var matches = held.members.find(context, tree, &name);

            if (matches.next() != null) {
                held.report(.duplicate_declaration, key);

                continue;
            }

            const entry: Member = .{ .order = order - 1, .value = .unknown };
            const inserted = held.members.insert(context, tree, key, entry);

            if (!inserted) {
                nodes.record_exhausted(held.outcome);

                return false;
            }
        }

        return true;
    }

    fn check_members(held: *Enum) void {
        const tree = held.tree;

        assert(held.order == 0);
        assert(tree.kind_at(held.body) == .enum_body);

        var automatic: Value = .of(0);
        var child = tree.child_first_of(held.body);

        for (0..tree.count()) |_| {
            const member = child orelse break;
            const key = member_key(tree, member);
            const value = held.member_value(.{ .key = key, .member = member }, automatic);

            held.keep(key, value);

            automatic = value.incremented();
            held.order += 1;
            child = tree.sibling_next_of(member);
        }
    }

    fn keep(held: *Enum, key: u32, value: Value) void {
        assert(key < held.tree.count());
        assert(key > held.body);

        const name = names.member_name(held.context, held.tree, key) orelse return;
        var matches = held.members.find(held.context, held.tree, &name);
        const entry = matches.next() orelse return;

        if (entry.value.order == held.order) entry.value.value = value;
    }

    fn member_value(
        held: *Enum,
        options: struct { key: u32, member: u32 },
        automatic: Value,
    ) Value {
        assert(options.member < held.tree.count());
        assert(options.key >= options.member);

        if (held.tree.kind_at(options.member) == .enum_assignment) {
            const init = held.tree.sibling_next_of(options.key) orelse return .unknown;

            return held.initializer_value(init);
        }

        if (held.ambient) {
            if (!held.constant) return .none;
        }

        if (automatic.kind == .none) held.report(.invalid_declaration, options.key);
        return automatic;
    }

    fn initializer_value(held: *Enum, init: u32) Value {
        assert(init < held.tree.count());
        assert(init > held.body);

        const value = held.evaluate(init);

        const invalid = switch (value.kind) {
            .none => held.constant or held.ambient,
            .number => held.constant and !std.math.isFinite(value.number()),
            .string, .unknown => false,
        };

        if (invalid) held.report(.invalid_declaration, init);
        return value;
    }

    fn evaluate(held: *Enum, root: u32) Value {
        const scratch = held.context.scratch;
        const mark = scratch.used;
        defer scratch.release(mark);

        assert(root < held.tree.count());
        assert(mark <= scratch.bytes.len);

        var last: ?Value = null;

        var top = held.frame(&.{
            .location = held.declaration,
            .node = root,
            .parent = symbols.none,
        }) orelse return .unknown;

        for (0..held.tree.count() * 4 + 2) |_| {
            const current = scratch.at(Frame, top);

            switch (held.step(current, last)) {
                .follow => |follow| {
                    top = held.frame(&.{
                        .constant = follow.constant,
                        .location = follow.location,
                        .node = follow.node,
                        .parent = top,
                    }) orelse return .unknown;

                    last = null;
                },
                .push => |node| {
                    top = held.frame(&.{
                        .location = current.location,
                        .node = node,
                        .parent = top,
                    }) orelse return .unknown;

                    last = null;
                },
                .value => |value| {
                    if (current.constant != symbols.none) held.settle(current.constant, value);
                    if (current.parent == symbols.none) return value;

                    const parent = current.parent;

                    scratch.release(top);

                    last = value;
                    top = parent;
                },
            }
        }

        unreachable;
    }

    fn frame(held: *Enum, created: *const Frame) ?u32 {
        const scratch = held.context.scratch;

        assert(created.node < held.tree.count());
        assert(created.location < held.tree.count());
        assert(created.parent == symbols.none or created.parent < scratch.used);

        return scratch.create(Frame, created.*) orelse {
            nodes.record_exhausted(held.outcome);

            return null;
        };
    }

    fn settle(held: *Enum, constant: u32, value: Value) void {
        const constants = &held.table.answers_of().constants;
        const scratch = held.context.scratch;

        assert(constants.first(scratch, constant) == null);
        assert(held.tree.kind_at(constant) == .variable_declarator);

        if (constants.insert_kept(scratch, constant, .{ .value = value }) == null) {
            nodes.record_exhausted(held.outcome);
        }
    }

    fn step(held: *Enum, current: *Frame, last: ?Value) Step {
        const tree = held.tree;
        const node = scan.unwrap_parens(tree, current.node);
        const position: Position = .{ .location = current.location, .node = node };

        assert(node < tree.count());
        assert(node >= current.node);
        assert(last == null or last.?.valid());

        return switch (tree.kind_at(node)) {
            .binary_expression => held.step_binary(current, node, last),
            .identifier_node => if (last) |value|
                .{ .value = value }
            else
                held.identifier_value(position),
            .member_expression, .subscript_expression => if (last) |value|
                .{ .value = value }
            else
                held.access_value(position),
            .number_node => .{ .value = number_node_value(held.context, tree, node) },
            .string_node => .{ .value = .string },
            .template_string => held.step_template(current, node, last),
            .unary_expression => held.step_unary(node, last),
            else => .{ .value = .none },
        };
    }

    fn step_template(held: *Enum, current: *Frame, node: u32, last: ?Value) Step {
        const tree = held.tree;

        assert(tree.kind_at(node) == .template_string);
        assert(current.node <= node);

        if (last) |value| {
            if (value.kind == .none) return .{ .value = .none };
            if (value.kind == .unknown) current.held = .unknown;
        } else {
            current.held = .string;
        }

        var child = if (current.cursor == symbols.none)
            tree.child_first_of(node)
        else
            tree.sibling_next_of(current.cursor);

        for (0..tree.count()) |_| {
            const part = child orelse break;

            if (tree.kind_at(part) == .template_substitution) {
                const inner = tree.child_first_of(part) orelse return .{ .value = .unknown };

                current.cursor = part;

                return .{ .push = inner };
            }

            child = tree.sibling_next_of(part);
        }

        return .{ .value = current.held };
    }

    fn step_unary(held: *Enum, node: u32, last: ?Value) Step {
        const tree = held.tree;

        assert(last == null or last.?.valid());
        assert(tree.kind_at(node) == .unary_expression);
        assert(tree.at(node).token_start < held.context.raw.len);

        const value = last orelse {
            const inner = tree.child_first_of(node) orelse return .{ .value = .unknown };

            return .{ .push = inner };
        };

        const operator = held.context.raw[tree.at(node).token_start];

        switch (operator) {
            .minus, .plus, .tilde => {},
            else => return .{ .value = .none },
        }

        return .{ .value = switch (value.kind) {
            .none, .string => .none,
            .number => .of(unary_result(operator, value.number())),
            .unknown => .unknown,
        } };
    }

    fn step_binary(held: *Enum, current: *Frame, node: u32, last: ?Value) Step {
        const tree = held.tree;

        assert(current.node <= node);
        assert(last == null or last.?.valid());
        assert(tree.kind_at(node) == .binary_expression);

        const left = tree.child_first_of(node) orelse return .{ .value = .unknown };
        const right = nodes.child_last_of(tree, node) orelse return .{ .value = .unknown };
        if (left == right) return .{ .value = .unknown };

        const value = last orelse return .{ .push = left };

        if (current.cursor == symbols.none) {
            current.cursor = left;
            current.held = value;

            return .{ .push = right };
        }

        const start = nodes.binary_operator_token(held.context, tree, node) orelse
            return .{ .value = .unknown };

        const operator = binary_operator(held.context, start);

        return .{ .value = binary_value(operator, &.{ .left = current.held, .right = value }) };
    }

    fn identifier_value(held: *Enum, position: Position) Step {
        const context = held.context;
        const tree = held.tree;

        assert(tree.kind_at(position.node) == .identifier_node);
        assert(position.location < tree.count());

        const text = context.node_text(tree, position.node);
        if (text.len == 0) return .{ .value = .unknown };

        if (position.location == held.declaration) {
            const name = names.member_name(context, tree, position.node).?;

            if (held.own_member(.{ .name = name, .node = position.node })) |value| {
                return .{ .value = value };
            }

            if (held.merged_member(name)) |found| return found;
        }

        return switch (expressions.lookup_lexical_binding(held.table, tree, position.node, text)) {
            .alias => .{ .value = .unknown },
            .callable, .enum_declaration, .shadowed => .{ .value = .none },
            .const_declaration => |declarator| held.constant_value(position, declarator),
            .none => .{ .value = global_value(text) },
        };
    }

    fn constant_value(held: *Enum, position: Position, declarator: u32) Step {
        const tree = held.tree;

        assert(tree.kind_at(declarator) == .variable_declarator);
        assert(position.node < tree.count());

        if (scan.has_child_kind(tree, declarator, .type_annotation)) return .{ .value = .none };

        const initializer = expressions.declarator_initializer(tree, declarator);
        if (initializer == null) return .{ .value = .none };

        const declared = tree.at(declarator).token_end <= tree.at(position.location).token_start or
            tree.at(declarator).token_end <= tree.at(position.node).token_start;

        if (declared) {
            const constants = &held.table.answers_of().constants;

            if (constants.first(held.context.scratch, declarator)) |answer| {
                return .{ .value = answer.value };
            }

            return .{ .follow = .{
                .constant = declarator,
                .location = declarator,
                .node = initializer.?,
            } };
        }

        const container = held.container_of(position.location);
        const statement = tree.parent_of(declarator).?;
        const beside = container == expressions.declaration_container(tree, statement);

        return .{ .value = if (beside) .none else .unknown };
    }

    fn container_of(held: *const Enum, location: u32) ?u32 {
        const tree = held.tree;

        assert(location < tree.count());
        assert(held.declaration < tree.count());

        const constant = tree.kind_at(location) == .variable_declarator;
        const statement = if (constant) tree.parent_of(location).? else location;

        return expressions.declaration_container(tree, statement);
    }

    fn access_value(held: *Enum, position: Position) Step {
        const context = held.context;
        const tree = held.tree;

        assert(position.node < tree.count());
        assert(position.location < tree.count());

        const object = tree.child_first_of(position.node) orelse return .{ .value = .unknown };
        const property = nodes.child_last_of(tree, position.node).?;
        const root = access_root(tree, object) orelse return .{ .value = .none };
        const name = accessed_name(context, tree, property) orelse return .{ .value = .none };
        const text = context.node_text(tree, root);
        const builtin = globals.is_value(text) and !globals.is_namespace(text);

        return switch (expressions.lookup_lexical_binding(held.table, tree, position.node, text)) {
            .alias, .callable => .{ .value = .unknown },
            .const_declaration, .shadowed => .{ .value = .none },
            .none => .{ .value = if (builtin) .none else .unknown },
            .enum_declaration => |declaration| if (root == object)
                held.declared_value(position, declaration, name)
            else
                .{ .value = .unknown },
        };
    }

    fn declared_value(
        held: *Enum,
        position: Position,
        declaration: u32,
        name: names.MemberName,
    ) Step {
        const tree = held.tree;

        assert(position.node < tree.count());
        assert(tree.kind_at(declaration) == .enum_declaration);
        assert(name.atom.text.len <= std.math.maxInt(u32));

        if (position.location != held.declaration) {
            return held.constant_member(position, declaration, name);
        }

        if (!held.merges(declaration)) {
            return other_member(held.table, declaration, name) orelse .{ .value = .unknown };
        }

        const reference: Reference = .{ .name = name, .node = position.node };

        if (held.own_member(reference)) |value| return .{ .value = value };
        return held.merged_member(name) orelse .{ .value = .unknown };
    }

    fn constant_member(
        held: *const Enum,
        position: Position,
        declaration: u32,
        name: names.MemberName,
    ) Step {
        const tree = held.tree;

        assert(position.location != held.declaration);
        assert(tree.kind_at(declaration) == .enum_declaration);
        assert(name.atom.text.len <= held.context.source.len);

        if (declaration < position.location) {
            return other_member(held.table, declaration, name) orelse .{ .value = .unknown };
        }

        const container = held.container_of(position.location);
        const beside = container == expressions.declaration_container(tree, declaration);

        return .{ .value = if (beside) .of(0) else .unknown };
    }

    fn merged_member(held: *const Enum, name: names.MemberName) ?Step {
        const context = held.context;
        const tree = held.tree;

        assert(tree.kind_at(held.declaration) == .enum_declaration);
        assert(name.atom.text.len <= std.math.maxInt(u32));

        const ident = scan.child_of_kind(tree, held.declaration, .identifier_node) orelse
            return null;

        const text = context.node_text(tree, ident);
        if (text.len == 0) return null;

        const origin = held.declaration;

        return switch (expressions.lookup_lexical_binding(held.table, tree, origin, text)) {
            .enum_declaration => |declaration| if (declaration == held.declaration)
                null
            else
                other_member(held.table, declaration, name),
            else => null,
        };
    }

    fn merges(held: *const Enum, declaration: u32) bool {
        const tree = held.tree;

        assert(tree.kind_at(declaration) == .enum_declaration);
        assert(tree.kind_at(held.declaration) == .enum_declaration);

        if (declaration == held.declaration) return true;

        const first = scan.child_of_kind(tree, declaration, .identifier_node) orelse return false;
        const second = scan.child_of_kind(tree, held.declaration, .identifier_node) orelse
            return false;

        if (!tokens.name_eql(&.{
            .first = nodes.name_atom_of(held.context, tree, first),
            .second = nodes.name_atom_of(held.context, tree, second),
        })) return false;

        return expressions.declaration_container(tree, declaration) ==
            expressions.declaration_container(tree, held.declaration);
    }

    fn own_member(held: *Enum, reference: Reference) ?Value {
        assert(reference.node < held.tree.count());
        assert(reference.node > held.body);

        var matches = held.members.find(held.context, held.tree, &reference.name);
        const entry = matches.next() orelse return null;
        if (entry.value.order < held.order) return entry.value.value;

        held.report(.invalid_declaration, reference.node);

        return if (entry.value.order == held.order) .none else .of(0);
    }

    fn report(held: *Enum, kind: Diagnostic.Kind, node: u32) void {
        assert(node < held.tree.count());
        assert(node > held.declaration);

        const start = held.tree.at(node).token_start;

        scan.record_semantic(held.context, held.tree, held.outcome, kind, start);
    }
};

pub fn check_node(table: *const Table, tree: *Tree, outcome: *Structure, node: u32) void {
    const context = table.context;

    assert(node < tree.count());
    assert(context.dialect.typed());

    if (tree.kind_at(node) != .enum_body) return;

    const declaration = tree.parent_of(node) orelse return;
    if (tree.kind_at(declaration) != .enum_declaration) return;

    const scratch = context.scratch;
    const mark = scratch.used;
    defer scratch.release(mark);

    const first = tree.at(declaration).token_start;
    var held: Enum = .{
        .ambient = scan.in_ambient_context(context, tree, declaration),
        .body = node,
        .constant = context.raw[first] == .const_keyword,
        .context = context,
        .declaration = declaration,
        .outcome = outcome,
        .table = table,
        .tree = tree,
    };

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const member = child orelse break;

        check_key(&held, member_key(tree, member));

        child = tree.sibling_next_of(member);
    }

    if (held.collect()) held.check_members();
}

fn check_key(held: *Enum, key: u32) void {
    const context = held.context;
    const tree = held.tree;

    assert(key < tree.count());
    assert(key > held.body);

    const valid = switch (tree.kind_at(key)) {
        .property_identifier => true,
        .string_node => !names.is_numeric_name(names.literal_name(context, tree, key).?.atom),
        .computed_property_name => blk: {
            const inner = tree.child_first_of(key) orelse break :blk false;
            const name = names.literal_name(context, tree, inner) orelse break :blk false;
            break :blk name.atom.is_string and !names.is_numeric_name(name.atom);
        },
        else => false,
    };

    if (valid) return;
    if (tree.kind_at(key) != .number_node) return held.report(.invalid_declaration, key);

    const start = tree.at(key).token_start;

    scan.record_early(context, tree, held.outcome, .invalid_declaration, start);
}

fn member_key(tree: *const Tree, member: u32) u32 {
    assert(member < tree.count());
    assert(tree.kind_at(member).is_node());

    if (tree.kind_at(member) != .enum_assignment) return member;
    return tree.child_first_of(member) orelse member;
}

fn access_root(tree: *const Tree, object: u32) ?u32 {
    assert(object < tree.count());
    assert(tree.kind_at(object).is_node());

    var held = object;

    for (0..tree.count()) |_| {
        switch (tree.kind_at(held)) {
            .identifier_node => return held,
            .member_expression => held = tree.child_first_of(held) orelse return null,
            else => return null,
        }
    }

    unreachable;
}

fn accessed_name(context: *const Context, tree: *const Tree, property: u32) ?names.MemberName {
    assert(property < tree.count());
    assert(context.tokens.len == context.raw.len);

    return switch (tree.kind_at(property)) {
        .property_identifier => names.member_name(context, tree, property),
        .string_node, .template_string => names.literal_name(context, tree, property),
        else => null,
    };
}

fn other_member(table: *const Table, declaration: u32, name: names.MemberName) ?Step {
    const tree = table.tree;

    assert(tree.kind_at(declaration) == .enum_declaration);
    assert(name.atom.text.len <= table.context.source.len);

    const body = scan.child_of_kind(tree, declaration, .enum_body) orelse return null;
    const member = member_index.find(table, body, &name) orelse return null;
    if (member.key == member.node) return .{ .value = .unknown };

    const init = member.initializer;

    return switch (tree.kind_at(scan.unwrap_parens(tree, init))) {
        .number_node, .string_node => .{ .follow = .{ .location = member.node, .node = init } },
        else => .{ .value = .unknown },
    };
}

fn global_value(text: []const u8) Value {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    if (tokens.ident_eql_ascii(&.{ .target = "Infinity", .text = text })) {
        return .of(std.math.inf(f64));
    }

    if (tokens.ident_eql_ascii(&.{ .target = "NaN", .text = text })) return .of(std.math.nan(f64));
    return if (globals.is_value(text)) .none else .unknown;
}

fn number_node_value(context: *const Context, tree: *const Tree, node: u32) Value {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .number_node);

    const text = context.node_text(tree, node);
    if (scan.is_bigint_literal(text)) return .none;

    const value = names.number_value(text) orelse return .unknown;

    return .of(value);
}

fn unary_result(operator: Kind, value: f64) f64 {
    assert(operator.is_token());
    assert(!std.math.isSignalNan(value));

    return switch (operator) {
        .minus => -value,
        .plus => value,
        .tilde => @floatFromInt(~number_to_i32(value)),
        else => unreachable,
    };
}

fn binary_operator(context: *const Context, start: u32) Kind {
    assert(start < context.raw.len);
    assert(context.raw[start].is_token());

    if (context.raw[start] != .greater) return context.raw[start];

    const end = @min(start + 3, context.raw.len);
    var count: u32 = 0;

    for (context.raw[start..end]) |kind| {
        if (kind != .greater) break;

        count += 1;
    }

    return switch (count) {
        1 => .greater,
        2 => .greater_greater,
        3 => .greater_greater_greater,
        else => unreachable,
    };
}

fn binary_value(operator: Kind, pair: *const struct { left: Value, right: Value }) Value {
    assert(pair.left.valid());
    assert(operator.is_token());
    assert(pair.right.valid());

    if (pair.left.kind == .none) return .none;
    if (pair.right.kind == .none) return .none;

    const has_string = pair.left.kind == .string or pair.right.kind == .string;
    if (has_string) return if (operator == .plus) .string else .none;
    if (!operator_is_numeric(operator)) return .none;
    if (pair.left.kind == .unknown) return .unknown;
    if (pair.right.kind == .unknown) return .unknown;

    return .of(binary_result(operator, .{ pair.left.number(), pair.right.number() }));
}

fn operator_is_numeric(operator: Kind) bool {
    assert(operator.is_token());

    return switch (operator) {
        .ampersand,
        .bar,
        .caret,
        .greater_greater,
        .greater_greater_greater,
        .less_less,
        .minus,
        .percent,
        .plus,
        .slash,
        .star,
        .star_star,
        => true,
        else => false,
    };
}

fn binary_result(operator: Kind, operands: [2]f64) f64 {
    assert(operands.len == 2);
    assert(operator_is_numeric(operator));

    const left, const right = operands;
    const shift: u5 = @truncate(number_to_u32(right));

    const result: f64 = switch (operator) {
        .ampersand => @floatFromInt(number_to_i32(left) & number_to_i32(right)),
        .bar => @floatFromInt(number_to_i32(left) | number_to_i32(right)),
        .caret => @floatFromInt(number_to_i32(left) ^ number_to_i32(right)),
        .greater_greater => @floatFromInt(number_to_i32(left) >> shift),
        .greater_greater_greater => @floatFromInt(number_to_u32(left) >> shift),
        .less_less => @floatFromInt(@as(i32, @bitCast(number_to_u32(left) << shift))),
        .minus => left - right,
        .percent => remainder(.{ .left = left, .right = right }),
        .plus => left + right,
        .slash => left / right,
        .star => left * right,
        .star_star => power(.{ .left = left, .right = right }),
        else => unreachable,
    };

    assert(!std.math.isSignalNan(result));

    return result;
}

fn remainder(pair: struct { left: f64, right: f64 }) f64 {
    assert(!std.math.isSignalNan(pair.left));
    assert(!std.math.isSignalNan(pair.right));

    if (!std.math.isFinite(pair.left)) return std.math.nan(f64);
    if (std.math.isNan(pair.right)) return std.math.nan(f64);
    if (pair.right == 0) return std.math.nan(f64);
    if (std.math.isInf(pair.right)) return pair.left;

    const result = @rem(pair.left, @abs(pair.right));

    assert(@abs(result) < @abs(pair.right));

    return result;
}

fn power(pair: struct { left: f64, right: f64 }) f64 {
    assert(!std.math.isSignalNan(pair.left));
    assert(!std.math.isSignalNan(pair.right));

    if (std.math.isNan(pair.right)) return std.math.nan(f64);

    if (std.math.isInf(pair.right)) {
        if (@abs(pair.left) == 1) return std.math.nan(f64);
    }

    const result = std.math.pow(f64, pair.left, pair.right);

    if (pair.right == 0) assert(result == 1);

    return result;
}

fn number_to_u32(value: f64) u32 {
    if (!std.math.isFinite(value)) return 0;

    const wrapped = @mod(@trunc(value), 4294967296.0);

    assert(wrapped >= 0);
    assert(wrapped < 4294967296.0);

    return @intFromFloat(wrapped);
}

fn number_to_i32(value: f64) i32 {
    const wrapped = number_to_u32(value);
    const result: i32 = @bitCast(wrapped);

    assert(@as(u32, @bitCast(result)) == wrapped);

    return result;
}

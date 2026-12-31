const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../kind.zig").Kind;
const TreeType = @import("../../tree.zig").TreeType;
const names = @import("names.zig");
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const Table = symbols.Table;
const Tree = TreeType(Kind);

pub const Body = struct {
    node: u32,
};

pub const Member = struct {
    body: u32,
    distance: u32,
    initializer: u32,
    key: u32,
    node: u32,
};

const Position = struct {
    distance: u32 = 0,
    initializer: u32 = symbols.none,

    fn enter(position: *Position, tree: *const Tree, member: u32) void {
        assert(member < tree.count());
        assert(position.distance < tree.count());

        const following = tree.kind_at(tree.parent_of(member).?) == .enum_body and
            tree.child_first_of(tree.parent_of(member).?) != member;

        if (tree.kind_at(member) == .enum_assignment) {
            const key = tree.child_first_of(member).?;

            position.* = .{ .initializer = tree.sibling_next_of(key) orelse symbols.none };
        } else if (following) {
            position.distance += 1;
        } else {
            assert(position.distance == 0);
        }
    }
};

pub fn find(table: *const Table, body: u32, name: *const names.MemberName) ?*const Member {
    const scratch = table.context.scratch;

    assert(body < table.tree.count());
    assert(name.atom.text.len <= std.math.maxInt(u32));

    if (table.exhausted) return null;

    if (table.answers_of().bodies.first(scratch, body) == null) {
        if (!collect(table, body)) return null;
    }

    return lookup(table, body, name);
}

fn lookup(table: *const Table, body: u32, name: *const names.MemberName) ?*const Member {
    const scratch = table.context.scratch;
    const tree = table.tree;

    assert(body < tree.count());
    assert(!table.exhausted);

    var matches = table.answers_of().members.find(scratch, hash_of(body, name));

    for (0..tree.count() + 1) |_| {
        const member = matches.advance(scratch) orelse return null;
        if (member.body != body) continue;

        const held = names.symbol_name(table.context, tree, member.key).?;
        if (held.eql(name)) return member;
    }

    unreachable;
}

fn collect(table: *const Table, body: u32) bool {
    const answers = table.answers_of();
    const scratch = table.context.scratch;
    const tree = table.tree;

    assert(answers.bodies.first(scratch, body) == null);
    assert(body < tree.count());

    var child = tree.child_first_of(body);
    var position: Position = .{};

    for (0..tree.count()) |_| {
        const node = child orelse break;

        child = tree.sibling_next_of(node);
        position.enter(tree, node);

        const key = key_of(tree, node) orelse continue;
        const name = names.symbol_name(table.context, tree, key) orelse continue;
        if (lookup(table, body, &name) != null) continue;

        const member: Member = .{
            .body = body,
            .distance = position.distance,
            .initializer = position.initializer,
            .key = key,
            .node = node,
        };

        if (answers.members.insert_kept(scratch, hash_of(body, &name), member) == null) {
            return false;
        }
    }

    return answers.bodies.insert_kept(scratch, body, .{ .node = body }) != null;
}

fn key_of(tree: *const Tree, member: u32) ?u32 {
    assert(member < tree.count());
    assert(member > 0);

    if (tree.kind_at(tree.parent_of(member).?) != .enum_body) {
        if (tree.kind_at(member) != .property_signature) return null;

        return scan.member_key_node(tree, member);
    }

    return if (tree.kind_at(member) == .enum_assignment) tree.child_first_of(member) else member;
}

fn hash_of(body: u32, name: *const names.MemberName) u32 {
    assert(body != symbols.none);
    assert(name.atom.text.len <= std.math.maxInt(u32));

    const mixed = body *% 0x9e37_79b1;

    return name.hash() ^ (mixed ^ mixed >> 15);
}

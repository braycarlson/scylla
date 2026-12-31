const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../python.zig").Kind;
const PragmaAt = @import("../pragma.zig").PragmaAt;
const Tree = @import("../../syntax.zig").tree.TreeType(Kind);
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const is_close = @import("kinds.zig").is_close;
const is_open = @import("kinds.zig").is_open;
const opened_by = @import("kinds.zig").opened_by;

pub fn balanced(raw: []const Kind) bool {
    assert(raw.len <= std.math.maxInt(u32));

    var depth: u32 = 0;
    var stack: [bracket_depth_max]Kind = @splat(.paren_open);

    for (raw) |kind| {
        if (is_open(kind)) {
            if (depth == bracket_depth_max) return false;

            stack[depth] = kind;
            depth += 1;

            continue;
        }

        if (!is_close(kind)) continue;
        if (depth == 0) return false;
        if (stack[depth - 1] != opened_by(kind)) return false;

        depth -= 1;
    }

    assert(depth <= bracket_depth_max);
    if (raw.len == 0) assert(depth == 0);

    return depth == 0;
}

pub fn broken(raw: []const Kind, tree: *const Tree) bool {
    assert(raw.len <= std.math.maxInt(u32));
    assert(tree.count() <= tree.nodes.capacity());

    if (std.mem.findScalar(Kind, raw, .error_token) != null) return true;
    if (!balanced(raw)) return true;

    for (tree.slice()) |node| {
        if (node.kind == .error_node) return true;
    }

    return false;
}

pub fn pragmas_sorted(pragmas: []const PragmaAt) bool {
    assert(pragmas.len <= std.math.maxInt(u32));

    if (pragmas.len < 2) return true;

    for (pragmas[0 .. pragmas.len - 1], pragmas[1..]) |before, after| {
        if (before.span.offset > after.span.offset) return false;
    }

    return true;
}

pub fn invalid(tree: *const Tree) bool {
    assert(tree.count() <= tree.nodes.capacity());
    if (tree.count() > 0) assert(tree.parent_of(0) == null);

    for (tree.slice(), 0..) |node, index| {
        switch (node.kind) {
            .attribute, .list, .name_node, .parenthesized, .subscript, .tuple => continue,
            else => {},
        }

        if (targeted(tree, @intCast(index))) return true;
    }

    return false;
}

fn targeted(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.count() <= tree.nodes.capacity());

    var child = node;
    var parent = tree.parent_of(node) orelse return false;

    for (0..tree.count()) |_| {
        assert(parent < tree.count());

        switch (tree.at(parent).kind) {
            .list, .parenthesized, .starred, .tuple => {},
            else => break,
        }

        child = parent;
        parent = tree.parent_of(parent) orelse return false;
    }

    assert(child != parent);

    const statement = tree.at(parent).kind;
    const first = tree.child_first_of(parent) == child;

    const slot = switch (statement) {
        .delete => true,
        .assign => tree.sibling_next_of(child) != null,
        .async_for, .comprehension, .@"for" => first,
        .with_item => !first,
        else => false,
    };

    if (!slot) return false;
    if (tree.at(node).kind == .starred) return statement == .delete;
    return true;
}

const std = @import("std");
const assert = std.debug.assert;
const Token = @import("../syntax.zig").Token;
const TreeType = @import("../syntax.zig").tree.TreeType;
const mask = @import("mask.zig");
const solo_walk_max: u32 = 64;
const none: u32 = std.math.maxInt(u32);

pub fn holds(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    comptime rules: *const mask.RulesType(Kind),
    node: *const TreeType(Kind).Node,
) bool {
    if (!rules.soles(node.kind)) return false;
    if (node.child_first == none) return false;

    assert(node.child_first < nodes.len);

    return nodes[node.child_first].sibling_next == none;
}

pub fn led(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const mask.RulesType(Kind),
    index: u32,
) ?u32 {
    assert(index < nodes.len);
    assert(nodes.len < none);

    const node = &nodes[index];
    if (!holds(Kind, nodes, rules, node)) return null;
    if (node.parent == none) return null;
    if (node.token_start >= tokens.len) return null;

    const above = &nodes[node.parent];
    const leads = above.kind == node.kind and above.child_first == index;
    if (leads) return null;
    if (!std.mem.eql(u8, tokens[node.token_start].text(source), "|")) return null;
    return node.token_start;
}

pub fn prefixed_kind(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    comptime rules: *const mask.RulesType(Kind),
    node: *const TreeType(Kind).Node,
) Kind {
    assert(nodes.len < none);
    assert(node.token_start <= node.token_end);

    if (!rules.prefixes(node.kind)) return node.kind;
    if (node.child_first == none) return node.kind;

    const held = nodes[node.child_first].kind;
    if (rules.soles(held)) return held;
    return node.kind;
}

pub fn raised(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    comptime rules: *const mask.RulesType(Kind),
    index: u32,
) u32 {
    assert(index < nodes.len);

    var held = index;

    assert(nodes.len < none);

    for (0..solo_walk_max) |_| {
        const parent = nodes[held].parent;
        if (parent == none) break;
        if (nodes[parent].parent == none) break;
        if (!holds(Kind, nodes, rules, &nodes[parent])) break;

        held = parent;
    }

    assert(held < nodes.len);

    return held;
}

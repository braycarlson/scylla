const std = @import("std");
const assert = std.debug.assert;
const Token = @import("../syntax.zig").Token;
const TreeType = @import("../syntax.zig").tree.TreeType;
const mask = @import("mask.zig");
const walk = @import("walk.zig");
const jump_walk_max: u32 = 64;
const none: u32 = std.math.maxInt(u32);
pub const jump_heads: [3][]const u8 = .{ "return", "throw", "yield" };
pub const prefix_heads: [3][]const u8 = .{ "keyof", "readonly", "unique" };

pub fn initializer_held(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    comptime rules: *const mask.RulesType(Kind),
    index: u32,
) bool {
    assert(index < nodes.len);
    assert(nodes.len < none);

    var child = index;

    for (0..nodes.len) |_| {
        const at = nodes[child].parent;
        if (at == none) return false;

        switch (rules.initializers(nodes[at].kind)) {
            .head => return nodes[at].child_first == child,
            .head_second => return initializer_second(Kind, nodes, .{
                .child = child,
                .parent = at,
            }),
            .none => {},
            .statement => return false,
        }

        child = at;
    }

    return false;
}

fn initializer_second(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    options: struct { child: u32, parent: u32 },
) bool {
    assert(options.parent < nodes.len);
    assert(options.child < nodes.len);

    const first = nodes[options.parent].child_first;
    if (first == none) return false;
    if (first == options.child) return true;

    const second = nodes[first].sibling_next;
    if (second != options.child) return false;

    const third = nodes[second].sibling_next;
    if (third == none) return false;
    return nodes[third].sibling_next != none;
}

pub fn head_in(
    source: []const u8,
    tokens: []const Token,
    open: u32,
    words: []const []const u8,
) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(open < tokens.len);
    assert(words.len > 0);

    var scan = open;

    for (0..open) |_| {
        scan -= 1;

        const token = tokens[scan];
        const blank = token.kind == .newline or token.kind == .comment or token.length == 0;
        if (blank) continue;

        const text = token.text(source);

        for (words) |word| {
            if (walk.eql(text, word)) return true;
        }

        return false;
    }

    return false;
}

pub fn led(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const mask.RulesType(Kind),
    index: u32,
) bool {
    assert(index < nodes.len);
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const node = &nodes[index];

    assert(nodes.len < none);

    if (node.parent == none) return false;
    if (rules.parens(node.kind)) return false;
    if (!rules.jumps(node.kind, nodes[node.parent].kind)) return false;

    var held = node.child_first;

    for (0..jump_walk_max) |_| {
        if (held == none) return false;

        const inner = &nodes[held];
        if (inner.token_start != node.token_start) return false;
        if (rules.parens(inner.kind)) return led_commented(Kind, nodes, source, tokens, inner);

        held = inner.child_first;
    }

    return false;
}

fn led_commented(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    source: []const u8,
    tokens: []const Token,
    paren: *const TreeType(Kind).Node,
) bool {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));

    const inner = paren.child_first;

    assert(paren.token_start < paren.token_end);
    assert(paren.token_end <= tokens.len);

    if (inner == none) return false;

    const bounds: mask.Bounds = .{
        .from = paren.token_start + 1,
        .to = nodes[inner].token_start,
    };

    return mask.jump_commented(source, tokens, bounds);
}

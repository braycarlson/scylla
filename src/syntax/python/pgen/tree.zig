const std = @import("std");
const assert = std.debug.assert;
const Rule = @import("grammar.zig").Rule;
const cpython = @import("../cpython.zig");
const TokenKind = cpython.token.TokenKind;

pub const Tree = struct {
    count: u32,
    nodes: [nodes_max]Node,

    pub fn add(tree: *Tree, node: *const Node) error{Full}!u32 {
        assert(node.start <= node.end);
        assert(tree.count > 0);

        if (tree.count == nodes_max) return error.Full;

        const index = tree.count;

        tree.nodes[index] = node.*;
        tree.count += 1;

        return index;
    }

    pub fn at(tree: *const Tree, index: u32) *const Node {
        assert(index > 0);
        assert(index < tree.count);

        return &tree.nodes[index];
    }

    pub fn child(tree: *const Tree, bounds: struct { parent: u32, position: u32 }) u32 {
        assert(bounds.parent < tree.count);

        const held = tree.at(bounds.parent);

        assert(bounds.position < held.count);

        var index = held.first;

        for (0..bounds.position) |_| index = tree.at(index).next;

        assert(index != 0);

        return index;
    }

    pub fn last(tree: *const Tree, parent: u32) u32 {
        assert(parent < tree.count);

        return tree.child(.{ .parent = parent, .position = tree.at(parent).count - 1 });
    }

    pub fn reset(tree: *Tree) void {
        tree.count = 1;
    }

    pub fn shift(tree: *Tree, options: struct { first: u32, lines: u32 }, columns: i32) void {
        assert(options.lines < std.math.maxInt(u32));
        assert(columns < std.math.maxInt(i32));
        assert(options.first > 0);
        assert(options.first <= tree.count);

        for (tree.nodes[options.first..tree.count]) |*node| {
            if (node.line == 1) node.column += columns;

            node.line += options.lines;
        }
    }

    pub fn takes(tree: *const Tree, index: u32, kind: TokenKind) bool {
        if (index == 0) return false;

        return tree.at(index).kind == kind;
    }
};

pub const Node = struct {
    column: i32,
    count: u32 = 0,
    end: u32,
    first: u32 = 0,
    kind: TokenKind = .failed,
    line: u32,
    next: u32 = 0,
    rule: Rule = .token,
    start: u32,
};

pub const nodes_max: u32 = 1 << 17;

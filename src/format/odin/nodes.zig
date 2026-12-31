const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../../syntax.zig").odin.Kind;
const Lines = @import("../lines.zig").Lines;
const Position = @import("../lines.zig").Position;
const Token = @import("../../syntax.zig").Token;
const Tree = @import("../../syntax.zig").tree.TreeType(Kind);

pub const Nodes = struct {
    kinds: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,

    pub fn child_of(nodes: *const Nodes, node: u32, wanted: Kind) ?u32 {
        assert(node < nodes.tree.count());
        assert(wanted.is_node());

        var held = nodes.tree.child_first_of(node);

        for (0..nodes.tree.count()) |_| {
            const child = held orelse return null;
            if (nodes.tree.kind_at(child) == wanted) return child;

            held = nodes.tree.sibling_next_of(child);
        }

        return null;
    }

    fn child_behind(nodes: *const Nodes, node: u32, range: Range) ?u32 {
        assert(node < nodes.tree.count());
        assert(range.start <= nodes.tokens.len);

        const count = nodes.tree.count();
        var low = node + 1;
        var high = @min(low + 1, count);

        for (0..@bitSizeOf(u32)) |_| {
            if (high == count) break;
            if (nodes.start_of(high) >= range.start) break;

            low = high + 1;
            high = @min(high + (high - node) * 2, count);
        }

        for (0..@bitSizeOf(u32)) |_| {
            if (low >= high) break;

            const middle = low + @divFloor(high - low, 2);

            if (nodes.start_of(middle) < range.start) low = middle + 1 else high = middle;
        }

        assert(low == high);

        const parent_end = nodes.end_of(node);
        var held = low - 1;

        if (nodes.start_of(held) >= parent_end) held = nodes.tree.descendant_last_of(node);
        if (held == node) return null;

        for (node..low) |_| {
            const parent = nodes.tree.parent_of(held).?;

            if (parent == node) {
                assert(nodes.start_of(held) < range.start);

                return held;
            }

            held = parent;
        }

        unreachable;
    }

    pub fn directive_word(nodes: *const Nodes, tag: u32) []const u8 {
        assert(nodes.kind_of(tag) == .tag);

        const start = nodes.start_of(tag);

        if (nodes.is_token(start, .directive)) return nodes.token_text(start)[1..];

        const word = nodes.token_beyond(start + 1);

        return if (word < nodes.end_of(tag)) nodes.token_text(word) else "";
    }

    pub fn elements(nodes: *const Nodes, node: u32, range: Range) Elements {
        assert(node < nodes.tree.count());
        assert(range.start <= range.end);

        const child = if (nodes.child_behind(node, range)) |behind|
            nodes.tree.sibling_next_of(behind)
        else
            nodes.tree.child_first_of(node);

        return .{ .child = child, .end = range.end, .nodes = nodes };
    }

    pub fn end_of(nodes: *const Nodes, node: u32) u32 {
        assert(node < nodes.tree.count());

        return nodes.tree.at(node).token_end;
    }

    pub fn end_position(nodes: *const Nodes, lines: *Lines, token_end: u32) Position {
        assert(token_end > 0);
        assert(token_end <= nodes.tokens.len);

        const token = nodes.tokens[token_end - 1];

        assert(token.length > 0);

        var position = lines.position_of(token.end() - 1);

        position.column += 1;
        position.offset += 1;

        return position;
    }

    pub fn is_binary(nodes: *const Nodes, node: u32) bool {
        assert(node < nodes.tree.count());

        return switch (nodes.kind_of(node)) {
            .binary_expression => nodes.token_find(node, .or_else_keyword) == null,
            .in_expression, .range_expression => true,
            else => false,
        };
    }

    pub fn is_token(nodes: *const Nodes, token: u32, wanted: Kind) bool {
        assert(wanted.is_token());

        if (token >= nodes.kinds.len) return false;
        return nodes.kinds[token] == wanted;
    }

    pub fn is_directive(nodes: *const Nodes, node: u32, name: []const u8) bool {
        assert(node < nodes.tree.count());
        assert(name.len > 1);

        if (nodes.kind_of(node) != .tag) return false;
        return std.mem.eql(u8, nodes.directive_word(node), name[1..]);
    }

    pub fn kind_of(nodes: *const Nodes, node: u32) Kind {
        assert(node < nodes.tree.count());

        return nodes.tree.kind_at(node);
    }

    pub fn width_of(nodes: *const Nodes, node: u32) u32 {
        assert(node < nodes.tree.count());

        var held = nodes.unwrapped(node);
        var runes: u32 = 0;

        for (0..nodes.tree.count()) |_| {
            switch (nodes.kind_of(held)) {
                .character_node,
                .float_node,
                .identifier_node,
                .number_node,
                .string,
                => {
                    runes += runes_of(nodes.text_of(held));

                    break;
                },
                .member_expression => {
                    const name = nodes.tree.child_last_of(held) orelse break;
                    if (nodes.kind_of(name) != .identifier_node) break;

                    runes += 1 + runes_of(nodes.text_of(name));

                    const base = nodes.tree.child_first_of(held).?;
                    if (base == name) break;

                    held = nodes.unwrapped(base);
                },
                .parenthesized_expression, .pointer_type => |kind| {
                    runes += if (kind == .pointer_type) 1 else 2;

                    const inner = nodes.tree.child_first_of(held) orelse break;

                    held = nodes.unwrapped(inner);
                },
                else => break,
            }
        }

        assert(runes <= nodes.source.len);

        return runes;
    }

    pub fn operator_of(nodes: *const Nodes, node: u32) u32 {
        assert(nodes.is_binary(node));

        var child = nodes.tree.child_first_of(node).?;

        for (0..nodes.tree.count()) |_| {
            const following = nodes.tree.sibling_next_of(child) orelse break;
            const is_prefix = nodes.start_of(following) == nodes.token_beyond(nodes.end_of(child));

            if (!is_prefix) break;

            child = following;
        }

        return nodes.token_beyond(nodes.end_of(child));
    }

    pub fn position_of(nodes: *const Nodes, lines: *Lines, token: u32) Position {
        assert(token < nodes.tokens.len);

        return lines.position_of(nodes.tokens[token].offset);
    }

    pub fn start_of(nodes: *const Nodes, node: u32) u32 {
        assert(node < nodes.tree.count());

        return nodes.tree.at(node).token_start;
    }

    pub fn tag_of(nodes: *const Nodes, node: u32, name: []const u8) ?u32 {
        assert(node < nodes.tree.count());
        assert(name.len > 1);

        var child = nodes.tree.child_first_of(node);

        for (0..nodes.tree.count()) |_| {
            const held = child orelse return null;

            if (nodes.is_directive(held, name)) return held;

            child = nodes.tree.sibling_next_of(held);
        }

        return null;
    }

    pub fn text_of(nodes: *const Nodes, node: u32) []const u8 {
        assert(node < nodes.tree.count());

        const range = nodes.tree.at(node);

        assert(range.token_start < range.token_end);

        const first = nodes.tokens[range.token_start];
        const last = nodes.tokens[range.token_end - 1];

        return nodes.source[first.offset..last.end()];
    }

    pub fn token_behind(nodes: *const Nodes, token: u32) u32 {
        assert(token > 0);
        assert(token <= nodes.tokens.len);

        var held = token - 1;

        for (0..token) |_| {
            if (!is_trivia(nodes.kinds[held])) break;

            held -= 1;
        }

        assert(held < token);

        return held;
    }

    pub fn token_beyond(nodes: *const Nodes, token: u32) u32 {
        assert(token < nodes.tokens.len);

        var held = token;

        for (token..nodes.tokens.len) |_| {
            if (!is_trivia(nodes.kinds[held])) break;

            held += 1;
        }

        assert(held >= token);

        return held;
    }

    pub fn token_find(nodes: *const Nodes, node: u32, wanted: Kind) ?u32 {
        assert(node < nodes.tree.count());

        const range: Range = .{ .end = nodes.end_of(node), .start = nodes.start_of(node) };

        return nodes.token_within(node, wanted, range);
    }

    pub fn token_text(nodes: *const Nodes, token: u32) []const u8 {
        assert(token < nodes.tokens.len);

        return nodes.tokens[token].text(nodes.source);
    }

    pub fn token_within(nodes: *const Nodes, node: u32, wanted: Kind, range: Range) ?u32 {
        assert(range.start <= range.end);
        assert(range.end <= nodes.end_of(node));
        assert(wanted.is_token());

        var child = nodes.child_behind(node, range) orelse nodes.tree.child_first_of(node);
        var token = @max(nodes.start_of(node), range.start);

        for (nodes.start_of(node)..range.end) |_| {
            if (token >= range.end) return null;

            if (child) |held| {
                if (nodes.start_of(held) <= token) {
                    token = @max(token, nodes.end_of(held));
                    child = nodes.tree.sibling_next_of(held);

                    continue;
                }
            }

            if (nodes.kinds[token] == wanted) return token;

            token += 1;
        }

        return null;
    }

    pub fn unwrapped(nodes: *const Nodes, node: u32) u32 {
        assert(node < nodes.tree.count());

        var held = node;

        for (0..nodes.tree.count()) |_| {
            if (nodes.kind_of(held) != .type) return held;

            const inner = nodes.tree.child_first_of(held) orelse return held;
            if (nodes.tree.sibling_next_of(inner) != null) return held;

            held = inner;
        }

        return held;
    }
};

pub const Elements = struct {
    child: ?u32,
    end: u32,
    nodes: *const Nodes,

    pub fn next(elements: *Elements) ?Element {
        const first = elements.child orelse return null;
        const nodes = elements.nodes;

        if (nodes.start_of(first) >= elements.end) return null;

        var last = first;

        for (0..nodes.tree.count()) |_| {
            const following = nodes.tree.sibling_next_of(last) orelse break;

            assert(nodes.start_of(following) >= nodes.end_of(last));

            if (nodes.start_of(following) >= elements.end) break;
            if (nodes.is_token(nodes.token_behind(nodes.start_of(following)), .comma)) break;

            last = following;
        }

        elements.child = nodes.tree.sibling_next_of(last);

        return .{ .first = first, .last = last };
    }
};

pub const Element = struct { first: u32, last: u32 };
pub const Range = struct { end: u32, start: u32 };

fn is_trivia(kind: Kind) bool {
    return switch (kind) {
        .comment, .comment_block, .comment_tag, .newline => true,
        else => false,
    };
}

fn runes_of(text: []const u8) u32 {
    assert(text.len > 0);

    var count: u32 = 0;

    for (text) |byte| {
        if (byte & 0xc0 != 0x80) count += 1;
    }

    assert(count <= text.len);

    return count;
}

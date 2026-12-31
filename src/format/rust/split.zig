const std = @import("std");
const assert = std.debug.assert;
const Engine = @import("engine.zig").Engine;
const Kind = @import("unit.zig").Kind;
const Node = @import("unit.zig").Node;
const Syntax = @import("store.zig").Syntax;
const Token = @import("../../syntax.zig").Token;

const Class = enum {
    angle,
    bar,
    bars,
    other,
    plus,

    fn of(kind: Kind) Class {
        return switch (kind) {
            .greater_equal, .greater_greater_equal => .angle,
            .@"or" => .bar,
            .or_or => .bars,
            .plus_equal => .plus,
            else => .other,
        };
    }
};

const link_none: u32 = std.math.maxInt(u32);

fn code_from(syntax: *const Syntax, position: u32) u32 {
    assert(position <= syntax.raw.len);

    const held: u32 = for (position..syntax.raw.len) |at| {
        if (!is_trivia(syntax.raw[at])) break @intCast(at);
    } else @intCast(syntax.raw.len);

    assert(held >= position);

    return held;
}

pub fn divided(engine: *Engine, syntax: *const Syntax) error{Exhausted}!Syntax {
    assert(syntax.raw.len == syntax.tokens.len);

    if (!has_joined(syntax.raw)) return syntax.*;

    const mark = engine.indices.count();
    defer engine.indices.truncate(mark);

    const held = engine.store.mark();
    const starts = try starts_fill(engine, syntax);
    if (starts.len == 0) return syntax.*;

    try nodes_moved(engine, syntax, starts);

    return engine.store.since(held);
}

fn divided_after(syntax: *const Syntax, node: *const Node) ?u32 {
    return switch (node.kind) {
        .generics, .path_segment, .precise_capture => divided_angle(syntax, node),
        else => null,
    };
}

fn divided_angle(syntax: *const Syntax, node: *const Node) ?u32 {
    const position = code_from(syntax, node.token_end);

    assert(node.token_start < node.token_end);

    if (position == syntax.raw.len) return null;
    if (Class.of(syntax.raw[position]) != .angle) return null;

    if (node.kind == .precise_capture) {
        return if (syntax.raw[node.token_end - 1] == .greater) null else position;
    }

    if (node.child_first == link_none) return null;

    if (node.kind == .path_segment) {
        const after = code_from(syntax, syntax.nodes[node.child_first].token_end);
        if (after >= node.token_end) return null;
        if (syntax.raw[after] == .paren_open) return null;
    }

    if (syntax.raw[node.token_end - 1] != .greater) return position;

    var child = node.child_first;

    for (0..syntax.nodes.len) |_| {
        const held = &syntax.nodes[child];
        if (held.sibling_next == link_none) break;

        child = held.sibling_next;
    }

    return if (syntax.nodes[child].token_end == node.token_end) position else null;
}

fn divided_at(syntax: *const Syntax, node: *const Node, starts: []const u32) ?u32 {
    assert(starts.len == syntax.raw.len + 1);

    return switch (node.kind) {
        .assoc_type => own_from(syntax, node, node.token_start, .angle),
        .expr_closure => divided_bars(syntax, node, starts),
        .generics, .path_segment, .precise_capture => divided_angle(syntax, node),
        .field,
        .foreign_item_type,
        .impl_item_const,
        .impl_item_type,
        .item_const,
        .item_static,
        .item_type,
        .local,
        .trait_item_const,
        .trait_item_type,
        .type_param,
        => own_from(syntax, node, node.token_start, .plus),
        else => null,
    };
}

fn divided_bars(syntax: *const Syntax, node: *const Node, starts: []const u32) ?u32 {
    assert(node.kind == .expr_closure);
    assert(starts.len == syntax.raw.len + 1);

    const first = node.token_start;
    const opened = Class.of(syntax.raw[first]) == .bars and starts[first] > 0;
    const open = if (opened) first else own_from(syntax, node, first, .bar) orelse return null;
    if (own_from(syntax, node, open + 1, .bar) != null) return null;

    var child = node.child_first;

    for (0..syntax.nodes.len) |_| {
        const held = &syntax.nodes[child];
        if (held.sibling_next == link_none) break;

        child = held.sibling_next;
    }

    const body = syntax.nodes[child].token_start;

    return if (Class.of(syntax.raw[body]) == .bars) body else null;
}

fn has_joined(raw: []const Kind) bool {
    return for (raw) |kind| {
        switch (Class.of(kind)) {
            .angle, .bars, .plus => break true,
            .bar, .other => {},
        }
    } else false;
}

fn is_trivia(kind: Kind) bool {
    return kind == .comment or kind == .doc_comment;
}

fn nodes_moved(
    engine: *Engine,
    syntax: *const Syntax,
    starts: []const u32,
) error{Exhausted}!void {
    const first = engine.store.nodes.count();

    assert(starts.len == syntax.raw.len + 1);

    try engine.store.nodes_push(syntax.nodes);

    const nodes = engine.store.nodes.slice()[first..];

    for (nodes) |*node| {
        const start = node.token_start;
        const inside = start < syntax.raw.len and syntax.raw[start] == .or_or;

        node.token_start = if (inside) starts[start + 1] - 1 else starts[start];
        node.token_end = starts[node.token_end];
    }

    for (0..nodes.len) |step| {
        const index = nodes.len - 1 - step;
        const node = &nodes[index];

        if (divided_after(syntax, &syntax.nodes[index])) |position| {
            node.token_end = @max(starts[position], node.token_end) + 1;
        }

        if (node.parent == link_none) continue;

        const parent = &nodes[node.parent];

        assert(node.parent < index);

        parent.token_end = @max(parent.token_end, node.token_end);
    }
}

fn own_from(syntax: *const Syntax, node: *const Node, start: u32, wanted: Class) ?u32 {
    assert(node.token_start <= start);
    assert(node.token_start <= node.token_end);

    var child = node.child_first;
    var position = start;

    const found: ?u32 = for (node.token_start..node.token_end + 1) |_| {
        for (0..syntax.nodes.len) |_| {
            if (child == link_none) break;
            if (syntax.nodes[child].token_start > position) break;

            position = @max(position, syntax.nodes[child].token_end);
            child = syntax.nodes[child].sibling_next;
        }

        if (position >= node.token_end) break null;
        if (Class.of(syntax.raw[position]) == wanted) break position;

        position += 1;
    } else null;

    if (found) |held| assert(held < node.token_end);

    return found;
}

fn pieces_push(
    engine: *Engine,
    kind: Kind,
    token: Token,
    count: u32,
) error{Exhausted}!void {
    assert(count > 0);
    assert(token.length > count);

    const piece: Kind = switch (Class.of(kind)) {
        .angle => .greater,
        .bars => .@"or",
        .plus => .plus,
        .bar, .other => unreachable,
    };

    for (0..count) |index| {
        var held = token;

        held.length = 1;
        held.offset += @intCast(index);

        try engine.store.token_push(piece, held);
    }

    var rest = token;

    rest.length -= @intCast(count);
    rest.offset += count;

    try engine.store.token_push(rest_of(kind, count), rest);
}

fn rest_of(kind: Kind, count: u32) Kind {
    assert(count > 0);
    assert(count <= 2);

    return switch (kind) {
        .greater_equal, .plus_equal => .equal,
        .greater_greater_equal => if (count == 1) .greater_equal else .equal,
        .or_or => .@"or",
        else => unreachable,
    };
}

fn starts_fill(engine: *Engine, syntax: *const Syntax) error{Exhausted}![]const u32 {
    const mark = engine.indices.count();
    const length: u32 = @intCast(syntax.raw.len);

    assert(length > 0);

    if (engine.indices.unused_capacity() <= length) return error.Exhausted;

    for (0..length + 1) |_| engine.indices.push(0);

    const starts = engine.indices.slice()[mark..];
    var count: u32 = 0;

    for (syntax.nodes) |*node| {
        const position = divided_at(syntax, node, starts) orelse continue;

        starts[position] += 1;
        count += 1;
    }

    if (count == 0) return starts[0..0];

    const first = engine.store.tokens.count();

    for (starts, 0..) |*start, index| {
        const pieces = start.*;

        start.* = engine.store.tokens.count() - first;

        if (index == length) break;

        if (pieces > 0) {
            try pieces_push(engine, syntax.raw[index], syntax.tokens[index], pieces);
        } else {
            try engine.store.token_push(syntax.raw[index], syntax.tokens[index]);
        }
    }

    assert(starts[length] == length + count);

    return starts;
}

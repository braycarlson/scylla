const std = @import("std");
const assert = std.debug.assert;
const Token = @import("../syntax.zig").Token;
const TreeType = @import("../syntax.zig").tree.TreeType;
const cast = @import("cast.zig");
const walk = @import("walk.zig");

pub const MarkArgs = struct {
    move_after: u8,
    move_drop: u8,
    move_trail: u8,
    moves: []u8,
    source: []const u8,
    tokens: []const Token,
};

const none: u32 = std.math.maxInt(u32);

pub fn mark_trailed(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    comptime mixes: fn (Kind) bool,
    arguments: *const MarkArgs,
) void {
    assert(arguments.source.len <= std.math.maxInt(u32));
    assert(arguments.moves.len == arguments.tokens.len);

    const nodes = tree.slice();

    assert(nodes.len < none);

    for (nodes) |*node| {
        if (!mixes(node.kind)) continue;
        if (node.child_first == none) continue;

        trailed_node(Kind, nodes, node, arguments);
        after_node(Kind, nodes, node, arguments);
    }
}

fn trailed_node(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    node: *const TreeType(Kind).Node,
    arguments: *const MarkArgs,
) void {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(arguments.moves.len == arguments.tokens.len);

    const left = node.child_first;
    const right = nodes[left].sibling_next;

    if (right == none) return;
    if (nodes[right].sibling_next != none) return;

    const from = nodes[left].token_end;
    const to = nodes[right].token_start;

    if (from == 0) return;
    if (from > to) return;
    if (to > arguments.tokens.len) return;

    const anchor = from - 1;
    const operator = coded(arguments.tokens, .{ .from = from, .to = to }) orelse return;

    const blank = arguments.tokens[anchor].kind == .comment or
        arguments.tokens[anchor].kind == .newline;

    if (blank) return;
    if (arguments.moves[anchor] != 0) return;
    if (arguments.moves[operator] != 0) return;

    if (!comment_leading(arguments.source, arguments.tokens, .{
        .from = from,
        .operator = operator,
    })) return;

    arguments.moves[anchor] = arguments.move_trail;
    arguments.moves[operator] = arguments.move_drop;
}

fn after_node(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    node: *const TreeType(Kind).Node,
    arguments: *const MarkArgs,
) void {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(arguments.moves.len == arguments.tokens.len);

    const left = node.child_first;
    const right = nodes[left].sibling_next;

    if (right == none) return;
    if (nodes[right].sibling_next != none) return;

    const from = nodes[left].token_end;
    const to = nodes[right].token_start;

    if (from == 0) return;
    if (from >= to) return;
    if (to > arguments.tokens.len) return;

    const op_start, const op_end = operator_range(arguments, .{
        .from = from,
        .to = to,
    }) orelse return;

    if (comment_between(arguments.tokens, .{ .from = from, .to = op_start })) return;

    const last = trailing_block_comment(arguments, .{
        .from = op_end,
        .start_previous = op_end - 1,
        .to = to,
    }) orelse return;

    if (cast.commented(arguments.tokens[last].text(arguments.source))) return;

    const next = written_after(arguments.tokens, last) orelse return;

    if (!parted(arguments.source, .{
        .from = arguments.tokens[last].end(),
        .to = arguments.tokens[next].offset,
    })) {
        return;
    }

    if (arguments.moves[last] != 0) return;

    for (op_start..op_end) |index| {
        arguments.moves[index] = arguments.move_drop;
    }

    arguments.moves[last] = arguments.move_after;
}

fn operator_range(
    arguments: *const MarkArgs,
    bounds: struct { from: u32, to: u32 },
) ?struct { u32, u32 } {
    assert(bounds.from < bounds.to);
    assert(bounds.to <= arguments.tokens.len);

    const start = coded(arguments.tokens, .{
        .from = bounds.from,
        .to = bounds.to,
    }) orelse return null;

    if (arguments.moves[start] != 0) return null;

    var end = start + 1;

    if (walk.eql(arguments.tokens[start].text(arguments.source), ">")) {
        while (end < bounds.to) : (end += 1) {
            const held = arguments.tokens[end];
            if (held.offset != arguments.tokens[end - 1].end()) break;
            if (!walk.eql(held.text(arguments.source), ">")) break;
            if (arguments.moves[end] != 0) return null;
        }
    }

    if (coded(arguments.tokens, .{ .from = end, .to = bounds.to }) != null) return null;
    return .{ start, end };
}

fn trailing_block_comment(
    arguments: *const MarkArgs,
    bounds: struct { from: u32, start_previous: u32, to: u32 },
) ?u32 {
    assert(bounds.start_previous < bounds.from);
    assert(bounds.to <= arguments.tokens.len);

    var last: ?u32 = null;
    var previous = bounds.start_previous;

    for (bounds.from..bounds.to) |index| {
        const scan: u32 = @intCast(index);
        const token = arguments.tokens[scan];
        if (token.kind == .newline) continue;
        if (token.length == 0) continue;
        if (token.kind != .comment) break;
        if (arguments.moves[scan] != 0) return null;
        if (!std.mem.startsWith(u8, token.text(arguments.source), "/*")) break;

        if (parted(arguments.source, .{
            .from = arguments.tokens[previous].end(),
            .to = token.offset,
        })) break;

        last = scan;
        previous = scan;
    }

    return last;
}

fn coded(tokens: []const Token, bounds: struct { from: u32, to: u32 }) ?u32 {
    assert(tokens.len < none);
    assert(bounds.to <= tokens.len);

    if (bounds.from >= bounds.to) return null;

    for (bounds.from..bounds.to) |scan| {
        const token = tokens[scan];
        const blank = token.kind == .comment or token.kind == .newline or token.length == 0;
        if (!blank) return @intCast(scan);
    }

    return null;
}

fn written_after(tokens: []const Token, position: u32) ?u32 {
    assert(position < tokens.len);
    assert(tokens.len < none);

    for (position + 1..tokens.len) |scan| {
        const token = tokens[scan];
        if (token.kind == .newline) continue;
        if (token.length == 0) continue;
        return @intCast(scan);
    }

    return null;
}

fn comment_leading(
    source: []const u8,
    tokens: []const Token,
    bounds: struct { from: u32, operator: u32 },
) bool {
    assert(bounds.operator <= tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    if (bounds.from == 0) return false;
    if (bounds.from > bounds.operator) return false;

    const start = tokens[bounds.from - 1].end();

    for (bounds.from..bounds.operator) |scan| {
        const token = tokens[scan];
        if (token.kind != .comment) continue;
        if (parted(source, .{ .from = start, .to = token.offset })) return true;
    }

    return false;
}

fn comment_between(tokens: []const Token, bounds: struct { from: u32, to: u32 }) bool {
    assert(bounds.to <= tokens.len);
    assert(tokens.len < none);

    if (bounds.from >= bounds.to) return false;

    for (tokens[bounds.from..bounds.to]) |token| {
        if (token.kind == .comment) return true;
    }

    return false;
}

fn parted(source: []const u8, bounds: struct { from: u32, to: u32 }) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to <= source.len);

    return std.mem.findScalar(u8, source[bounds.from..bounds.to], '\n') != null;
}

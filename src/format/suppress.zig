const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Token = @import("../syntax.zig").Token;
const TreeType = @import("../syntax.zig").tree.TreeType;
const walk = @import("walk.zig");

pub const ClearMask = struct {
    calls: []u32,
    closes: []u16,
    flags: []u16,
    flags_ended: u16,
    flags_mask: u16,
    moves: []u8,
    moves_led: []const u8,
    moves_trailed: []const u8,
    opens: []u16,
    source: []const u8,
    tokens: []const Token,
};

pub const Range = struct {
    first: u32,
    last: u32,
};

pub const Spot = struct {
    position: u32,
    source: []const u8,
    tokens: []const Token,
};

const Target = struct {
    first: u32,
    jsx_only: bool,
};

const ascii_whitespace: []const u8 = " \t\n\x0c\r";
const none: u32 = std.math.maxInt(u32);
const suppression: []const u8 = "biome-ignore format";

pub fn mark(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    comptime members: fn (Kind) bool,
    clear: *const ClearMask,
    spans: *ArrayType(u32),
) error{Overflow}!void {
    assert(clear.flags.len == clear.tokens.len);
    assert(clear.moves.len == clear.tokens.len);
    assert(clear.source.len <= std.math.maxInt(u32));
    assert(spans.empty());

    var end_last: u32 = 0;

    for (0..clear.tokens.len) |position| {
        const at: u32 = @intCast(position);
        if (at < end_last) continue;

        const range = ranged(Kind, tree, &.{
            .position = at,
            .source = clear.source,
            .tokens = clear.tokens,
        }) orelse continue;

        assert(range.last >= range.first);

        if (!marks(spans, range)) continue;

        const flags_last = clear.flags[range.last] & clear.flags_ended;

        cleared(clear, range);

        const owes = semicolon_dropped(clear, range) or
            nested(Kind, tree.slice(), members, range);
        if (owes) clear.flags[range.last] |= flags_last;

        try spans.pushed(range.first);
        try spans.pushed(range.last);

        end_last = range.last + 1;
    }

    assert(spans.count() % 2 == 0);
}

fn cleared(clear: *const ClearMask, range: Range) void {
    assert(range.first <= range.last);
    assert(range.last < clear.tokens.len);

    const move_first = clear.moves[range.first];
    const move_last = clear.moves[range.last];
    const led = std.mem.findScalar(u8, clear.moves_led, move_first) != null;
    const trailed = std.mem.findScalar(u8, clear.moves_trailed, move_last) != null;
    var closes: u16 = 0;
    var opens: u16 = 0;

    for (range.first..range.last + 1) |held| {
        closes += clear.closes[held];
        opens += clear.opens[held];

        clear.calls[held] = 0;
        clear.closes[held] = 0;
        clear.flags[held] &= ~clear.flags_mask;
        clear.moves[held] = 0;
        clear.opens[held] = 0;
    }

    clear.closes[range.last] = closes -| opens;
    clear.opens[range.first] = opens -| closes;

    if (led) clear.moves[range.first] = move_first;
    if (trailed) clear.moves[range.last] = move_last;
}

fn semicolon_dropped(clear: *const ClearMask, range: Range) bool {
    assert(range.first <= range.last);
    assert(range.last < clear.tokens.len);

    const after = walk.following(clear.tokens, range.last + 1) orelse return false;
    if (!clear.tokens[after].is_punctuation(.semicolon)) return false;

    const dropped = clear.flags_mask & ~clear.flags_ended;
    return clear.flags[after] & dropped != 0;
}

fn nested(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    comptime members: fn (Kind) bool,
    range: Range,
) bool {
    assert(range.first <= range.last);
    assert(nodes.len <= none);

    const held = node_outermost(Kind, nodes, range.first) orelse return false;
    return !members(nodes[nodes[held].parent].kind);
}

pub fn marks(spans: *ArrayType(u32), range: Range) bool {
    assert(range.first <= range.last);
    assert(spans.count() % 2 == 0);

    for (0..spans.count()) |_| {
        const held = spans.count();
        if (held == 0) break;

        const items = spans.const_slice();
        if (items[held - 2] < range.first) return items[held - 1] < range.first;

        spans.item_count = held - 2;
    }

    return true;
}

pub fn ranged(comptime Kind: type, tree: *const TreeType(Kind), spot: *const Spot) ?Range {
    assert(spot.position < spot.tokens.len);
    assert(spot.source.len <= std.math.maxInt(u32));

    if (!starts_suppression(spot.source, spot.tokens[spot.position])) return null;
    if (trailed_range(Kind, tree, spot)) |range| return range;

    const target = suppressed_target(spot.source, spot.tokens, spot.position) orelse return null;

    if (target.jsx_only) {
        if (!walk.eql(spot.tokens[target.first].text(spot.source), "<")) return null;
    }

    const range = node_range(Kind, tree.slice(), spot.tokens, target.first) orelse return null;

    assert(range.first == target.first);
    assert(range.last >= range.first);

    return range;
}

fn trailed_range(comptime Kind: type, tree: *const TreeType(Kind), spot: *const Spot) ?Range {
    assert(spot.position < spot.tokens.len);
    assert(starts_suppression(spot.source, spot.tokens[spot.position]));

    const nodes = tree.slice();
    const before = walk.preceding(spot.tokens, spot.position) orelse return null;
    const token = spot.tokens[before];

    if (line_broken(spot.source, .{
        .from = token.end(),
        .to = spot.tokens[spot.position].offset,
    })) return null;

    if (node_ended(Kind, nodes, spot.tokens, before)) |range| return range;

    const separates = token.is_punctuation(.semicolon) or
        (token.is_punctuation(.comma) and line_ended(spot));

    if (!separates) return null;

    const last = walk.preceding(spot.tokens, before) orelse return null;
    return node_ended(Kind, nodes, spot.tokens, last);
}

fn line_ended(spot: *const Spot) bool {
    assert(spot.position < spot.tokens.len);
    assert(spot.source.len <= std.math.maxInt(u32));

    const after = walk.following(spot.tokens, spot.position + 1) orelse return true;

    return line_broken(spot.source, .{
        .from = spot.tokens[spot.position].end(),
        .to = spot.tokens[after].offset,
    });
}

fn line_broken(source: []const u8, gap: struct { from: u32, to: u32 }) bool {
    assert(gap.from <= gap.to);
    assert(gap.to <= source.len);

    return std.mem.findScalar(u8, source[gap.from..gap.to], '\n') != null;
}

pub fn resolve(spans: *ArrayType(u32), fresh: []const u32) void {
    assert(spans.count() % 2 == 0);
    assert(fresh.len <= none);

    const items = spans.slice();
    var kept: u32 = 0;

    for (0..@divExact(items.len, 2)) |index| {
        const first = fresh[items[index * 2]];
        const last = fresh[items[index * 2 + 1]];

        if (first == none) continue;
        if (last == none) continue;
        if (first > last) continue;

        if (kept > 0) assert(items[kept - 2] < first);

        items[kept] = first;
        items[kept + 1] = last;
        kept += 2;
    }

    spans.item_count = kept;

    assert(spans.count() % 2 == 0);
}

pub fn starts_suppression(source: []const u8, token: Token) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(token.end() <= source.len);

    if (token.kind != .comment) return false;

    const body = suppressed_body(token.text(source));
    return std.mem.startsWith(u8, body, suppression);
}

fn suppressed_target(source: []const u8, tokens: []const Token, position: u32) ?Target {
    assert(position < tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    const jsx_close = jsx_comment_close(source, tokens, position);
    const start = if (jsx_close) |close| close + 1 else position + 1;

    for (start..tokens.len) |held| {
        const kind = tokens[held].kind;
        const blank = kind == .newline or kind == .comment or tokens[held].length == 0;
        const text = tokens[held].text(source);
        const barred = walk.eql(text, "|") or walk.eql(text, "&");
        if (blank) continue;
        if (barred) continue;
        return .{ .first = @intCast(held), .jsx_only = jsx_close != null };
    }

    return null;
}

fn jsx_comment_close(source: []const u8, tokens: []const Token, position: u32) ?u32 {
    assert(position < tokens.len);
    assert(tokens[position].kind == .comment);

    if (!std.mem.startsWith(u8, tokens[position].text(source), "/*")) return null;

    const before = walk.written_before(tokens, position) orelse return null;
    if (tokens[before].kind != .block_start) return null;
    if (tokens[before].length != 1) return null;

    const after = walk.written_after(tokens, position) orelse return null;
    if (tokens[after].kind != .block_end) return null;
    if (tokens[after].length != 1) return null;
    return after;
}

fn suppressed_body(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    const opener = std.mem.startsWith(u8, text, "//") or std.mem.startsWith(u8, text, "/*");
    const body = if (opener) text[2..] else text;

    assert(body.len <= text.len);
    if (opener) assert(text.len >= 2);

    return std.mem.trimStart(u8, body, ascii_whitespace);
}

fn node_ended(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    tokens: []const Token,
    last: u32,
) ?Range {
    assert(last < tokens.len);
    assert(nodes.len <= none);

    const after = nodes_before(Kind, nodes, last + 1);
    if (after == 0) return null;

    var held: u32 = @intCast(after - 1);
    var outermost: ?u32 = null;

    for (0..nodes.len) |_| {
        const node = &nodes[held];
        if (node.parent == none) break;

        const end = walk.preceding(tokens, node.token_end) orelse break;
        if (end > last) break;
        if (end == last) outermost = held;

        held = node.parent;
    }

    const found = outermost orelse return null;
    if (headed(Kind, nodes, found)) return null;
    return .{ .first = nodes[found].token_start, .last = last };
}

fn headed(comptime Kind: type, nodes: []const TreeType(Kind).Node, held: u32) bool {
    assert(held < nodes.len);
    assert(nodes[held].parent != none);

    if (nodes[held].kind != .parenthesized_expression) return false;

    return switch (nodes[nodes[held].parent].kind) {
        .do_statement,
        .if_statement,
        .switch_statement,
        .while_statement,
        .with_statement,
        => true,
        else => false,
    };
}

fn nodes_before(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    first: u32,
) usize {
    assert(first < none);
    assert(nodes.len <= none);

    var low: u32 = 0;
    var high: u32 = @intCast(nodes.len);

    while (low < high) {
        const middle = low + @divFloor(high - low, 2);

        if (nodes[middle].token_start < first) {
            low = middle + 1;
        } else {
            high = middle;
        }
    }

    assert(low <= nodes.len);

    return low;
}

pub fn node_outermost(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    first: u32,
) ?u32 {
    assert(first < none);
    assert(nodes.len <= none);

    const low = nodes_before(Kind, nodes, first);

    for (nodes[low..], low..) |*node, index| {
        if (node.token_start != first) return null;

        const covers = node.parent != none and node.token_end > first;
        if (covers) return @intCast(index);
    }

    return null;
}

fn decorated(comptime Kind: type, nodes: []const TreeType(Kind).Node, first: u32) u32 {
    assert(first < nodes.len);
    assert(nodes.len <= none);

    var held = first;

    for (first..nodes.len) |_| {
        const node = &nodes[held];
        if (node.kind != .decorator) return held;
        if (node.sibling_next == none) return held;

        assert(node.sibling_next > held);

        held = node.sibling_next;
    }

    return held;
}

fn membered(comptime Kind: type, kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .class_body, .interface_body, .object_type => true,
        else => false,
    };
}

fn node_range(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    tokens: []const Token,
    first: u32,
) ?Range {
    assert(first < tokens.len);
    assert(nodes.len <= none);

    const outermost = node_outermost(Kind, nodes, first) orelse return null;
    const end = nodes[decorated(Kind, nodes, outermost)].token_end;
    if (end > tokens.len) return null;

    var last = end - 1;

    while (last > first) {
        const held = tokens[last];
        const blank = held.kind == .newline or held.kind == .comment or held.length == 0;
        if (!blank) break;

        last -= 1;
    }

    assert(last >= first);
    assert(last < tokens.len);

    if (nodes[outermost].parent != none) {
        if (membered(Kind, nodes[nodes[outermost].parent].kind)) {
            const after = walk.following(tokens, last + 1) orelse last;
            if (tokens[after].is_punctuation(.semicolon)) last = after;
        }
    }

    return .{ .first = first, .last = last };
}

const std = @import("std");
const assert = std.debug.assert;
const Token = @import("../syntax.zig").Token;
const TreeType = @import("../syntax.zig").tree.TreeType;
const brace = @import("brace.zig");
const walk = @import("walk.zig");

pub const Packed = enum {
    alternative,
    decorator,
    header,
    none,
    operator,
};

pub const Pass = struct {
    flags: []u8,
    fresh: []const u32,
    source: []const u8,
    tokens: []const Token,
};

const comment_run_max: u32 = 64;
const none: u32 = std.math.maxInt(u32);

pub fn marked(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    pass: *const Pass,
    comptime packs: fn (Kind) Packed,
) void {
    assert(nodes.len < none);
    assert(pass.fresh.len == pass.tokens.len);

    for (nodes) |*node| {
        switch (packs(node.kind)) {
            .alternative => alternated(pass, node.token_start),
            .decorator => decorated(pass, node.token_end),
            .header => headed(pass, node.token_start),
            .none => {},
            .operator => {
                if (operator_token(Kind, nodes, pass.tokens, node)) |operator| {
                    flagged(pass, operator);
                    followed(pass, operator);
                }
            },
        }
    }
}

fn alternated(pass: *const Pass, word: u32) void {
    assert(word < pass.tokens.len);
    assert(pass.fresh.len == pass.tokens.len);

    flagged(pass, word);

    const last = walk.preceding(pass.tokens, word) orelse return;
    if (pass.tokens[last].kind != .block_end) followed(pass, last);
}

fn decorated(pass: *const Pass, end: u32) void {
    assert(end > 0);
    assert(end <= pass.tokens.len);

    const coded = walk.following(pass.tokens, end) orelse return;
    const text = pass.tokens[coded].text(pass.source);

    const stated = walk.eql(text, "abstract") or walk.eql(text, "class") or
        walk.eql(text, "export");

    if (stated) return flagged(pass, coded);

    if (walk.eql(text, "@")) {
        if (!decorates_class(pass, coded)) return;
    }

    followed(pass, end - 1);
}

fn decorates_class(pass: *const Pass, at: u32) bool {
    assert(at < pass.tokens.len);
    assert(walk.eql(pass.tokens[at].text(pass.source), "@"));

    var depth: u32 = 0;
    var named = false;

    for (pass.tokens[at..]) |token| {
        const skipped = token.kind == .newline or token.kind == .comment or token.length == 0;
        if (skipped) continue;

        const text = token.text(pass.source);
        const opens = walk.is_open(token.kind) or walk.eql(text, "<");
        const closes = closing_count(token, text);
        const inside = depth > 0;

        if (closes > depth) return false;

        depth = depth - closes + @intFromBool(opens);

        const nested = opens or closes > 0 or inside;

        if (nested) {
            named = true;

            continue;
        }

        const joins = walk.eql(text, "@") or walk.eql(text, ".");
        const ended = named and !joins;
        if (ended) return walk.eql(text, "class") or walk.eql(text, "abstract");

        named = !joins;
    }

    return false;
}

fn closing_count(token: Token, text: []const u8) u32 {
    assert(text.len == token.length);
    assert(text.len > 0);

    if (walk.is_close(token.kind)) return 1;
    if (token.kind == .string) return 0;

    for (text) |byte| {
        if (byte != '>') return 0;
    }

    return @intCast(text.len);
}

fn headed(pass: *const Pass, word: u32) void {
    assert(word < pass.tokens.len);
    assert(pass.tokens.len < none);

    var depth: u32 = 0;

    for (pass.tokens[word..], word..) |token, index| {
        if (walk.is_open(token.kind)) depth += 1;

        if (walk.is_close(token.kind)) {
            if (depth <= 1) return;

            depth -= 1;
        }

        if (depth != 1) continue;
        if (token.is_punctuation(.semicolon)) followed(pass, @intCast(index));
    }
}

fn operator_token(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    tokens: []const Token,
    node: *const TreeType(Kind).Node,
) ?u32 {
    assert(nodes.len < none);
    assert(node.token_start < tokens.len);

    if (node.child_first == none) return null;

    const first = &nodes[node.child_first];
    if (first.sibling_next == none) return node.token_start;
    return walk.following(tokens, first.token_end);
}

fn followed(pass: *const Pass, held: u32) void {
    assert(held < pass.tokens.len);
    assert(pass.source.len <= std.math.maxInt(u32));

    const from = held + 1;
    const to = @min(from + comment_run_max, @as(u32, @intCast(pass.tokens.len)));
    var end = pass.tokens[held].end();

    for (pass.tokens[from..to], from..) |token, index| {
        const skipped = token.kind == .newline or token.length == 0;
        if (skipped) continue;

        flagged(pass, @intCast(index));

        const gap = pass.source[end..token.offset];

        if (token.kind != .comment) return;
        if (std.mem.findScalar(u8, gap, '\n') != null) return;

        end = token.end();
    }
}

fn flagged(pass: *const Pass, position: u32) void {
    assert(position < pass.fresh.len);
    assert(pass.fresh.len == pass.tokens.len);

    const held = pass.fresh[position];
    if (held == none) return;

    assert(held < pass.flags.len);

    pass.flags[held] |= brace.mark_packed;
}

const std = @import("std");
const assert = std.debug.assert;
const Token = @import("../syntax.zig").Token;
const TreeType = @import("../syntax.zig").tree.TreeType;
const following = walk.following;
const mask = @import("mask.zig");
const preceding = walk.preceding;
const walk = @import("walk.zig");
const list_item_max: u32 = 1 << 16;
const none: u32 = std.math.maxInt(u32);
const optional_walk_max: u32 = 128;
const statement_walk_max: u32 = 128;

pub fn chain_kept(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const mask.RulesType(Kind),
    index: u32,
    inner: *const TreeType(Kind).Node,
) bool {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));
    assert(index < nodes.len);

    const node = &nodes[index];
    const above = &nodes[node.parent];

    assert(node.parent != none);
    assert(rules.parens(node.kind));

    const forbids = if (rules.calls(above.kind)) blk: {
        if (above.child_first != index) return false;

        break :blk true;
    } else if (rules.chains(above.kind) == .postfix) blk: {
        if (postfix_linked(Kind, nodes, source, tokens, rules, node.parent)) break :blk true;
        if (!postfix_chained(Kind, nodes, rules, node.parent)) return false;

        break :blk true;
    } else blk: {
        switch (rules.chains(above.kind)) {
            .call, .member, .subscript => {},
            .none, .optional, .postfix, .template => return false,
        }

        if (chain_optional(Kind, nodes, source, tokens, rules, above)) return false;

        break :blk rules.chains(above.kind) == .call and chain_tagged(Kind, nodes, rules, above);
    };

    return chain_optional_spine(Kind, nodes, source, tokens, rules, inner, forbids);
}

fn postfix_linked(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const mask.RulesType(Kind),
    start: u32,
) bool {
    assert(start < nodes.len);
    assert(source.len <= std.math.maxInt(u32));
    assert(nodes[start].token_end <= tokens.len);
    assert(rules.chains(nodes[start].kind) == .postfix);

    var held = start;

    for (0..optional_walk_max) |_| {
        const parent_index = nodes[held].parent;
        if (parent_index == none) return false;

        const parent = &nodes[parent_index];
        if (parent.child_first != held) return false;

        switch (rules.chains(parent.kind)) {
            .call, .member, .subscript => {
                return !chain_optional(Kind, nodes, source, tokens, rules, parent);
            },
            .none => if (!rules.parens(parent.kind)) return false,
            .optional, .template => return false,
            .postfix => {},
        }

        held = parent_index;
    }

    return false;
}

fn postfix_chained(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    comptime rules: *const mask.RulesType(Kind),
    start: u32,
) bool {
    assert(start < nodes.len);
    assert(rules.chains(nodes[start].kind) == .postfix);

    var held = start;

    for (0..optional_walk_max) |_| {
        const parent_index = nodes[held].parent;
        if (parent_index == none) return false;

        const parent = &nodes[parent_index];
        if (parent.child_first != held) return false;

        if (rules.calls(parent.kind)) {
            return !(rules.links(nodes[held].kind) and
                callee_invoked(Kind, nodes, rules, &nodes[held]));
        }

        switch (rules.chains(parent.kind)) {
            .member, .postfix, .subscript => held = parent_index,
            .call => {
                if (chain_tagged(Kind, nodes, rules, parent)) return true;

                held = parent_index;
            },
            .none, .optional, .template => return false,
        }
    }

    return false;
}

fn callee_invoked(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    comptime rules: *const mask.RulesType(Kind),
    inner: *const TreeType(Kind).Node,
) bool {
    assert(inner.child_first == none or inner.child_first < nodes.len);
    assert(nodes.len < none);

    var held = inner.*;

    for (0..optional_walk_max) |_| {
        if (held.child_first == none) return false;

        const linking = rules.links(held.kind) or rules.parens(held.kind);
        if (!linking) return false;

        held = nodes[held.child_first];

        if (rules.invokes(held.kind)) return true;
    }

    return false;
}

fn chain_optional(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const mask.RulesType(Kind),
    node: *const TreeType(Kind).Node,
) bool {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    var child = node.child_first;

    assert(rules.chains(node.kind) != .none);
    assert(rules.chains(node.kind) != .optional);

    if (child == none) return false;

    if (rules.chains(node.kind) == .call) {
        const after = following(tokens, nodes[child].token_end) orelse return false;
        if (walk.eql(tokens[after].text(source), "?.")) return true;
    }

    for (0..list_item_max) |_| {
        if (child == none) return false;
        if (rules.chains(nodes[child].kind) == .optional) return true;

        assert(nodes[child].sibling_next == none or nodes[child].sibling_next < nodes.len);

        child = nodes[child].sibling_next;
    }

    return false;
}

fn chain_tagged(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    comptime rules: *const mask.RulesType(Kind),
    node: *const TreeType(Kind).Node,
) bool {
    assert(nodes.len <= std.math.maxInt(u32));

    var child = node.child_first;
    var last: u32 = none;

    assert(rules.chains(node.kind) == .call);

    for (0..list_item_max) |_| {
        if (child == none) break;

        last = child;
        child = nodes[child].sibling_next;
    }

    if (last == none) return false;

    assert(last < nodes.len);

    return rules.chains(nodes[last].kind) == .template;
}

fn chain_optional_spine(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const mask.RulesType(Kind),
    inner: *const TreeType(Kind).Node,
    forbids: bool,
) bool {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    var held = inner.*;

    assert(held.token_start <= held.token_end);

    for (0..optional_walk_max) |_| {
        if (forbids) {
            if (rules.parens(held.kind)) {
                if (inner_paren_kept(Kind, nodes, source, tokens, rules, &held)) return false;
                if (held.child_first == none) return false;

                assert(held.child_first < nodes.len);

                held = nodes[held.child_first];

                continue;
            }
        }

        switch (rules.chains(held.kind)) {
            .call, .member, .postfix, .subscript => {},
            .none, .optional, .template => return false,
        }

        if (chain_optional(Kind, nodes, source, tokens, rules, &held)) return true;
        if (held.child_first == none) return false;

        assert(held.child_first < nodes.len);

        held = nodes[held.child_first];
    }

    return false;
}

fn inner_paren_kept(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const mask.RulesType(Kind),
    paren: *const TreeType(Kind).Node,
) bool {
    assert(rules.parens(paren.kind));
    assert(nodes.len <= std.math.maxInt(u32));

    if (paren.parent == none) return false;
    if (paren.child_first == none) return false;

    const above = &nodes[paren.parent];

    switch (rules.chains(above.kind)) {
        .call, .member, .subscript => {},
        .none, .optional, .postfix, .template => return false,
    }

    if (chain_optional(Kind, nodes, source, tokens, rules, above)) return false;

    var held = nodes[paren.child_first];

    for (0..optional_walk_max) |_| {
        if (!rules.parens(held.kind)) break;
        if (held.child_first == none) return false;

        held = nodes[held.child_first];
    }

    for (0..optional_walk_max) |_| {
        switch (rules.chains(held.kind)) {
            .call, .member, .subscript => {},
            .none, .optional, .postfix, .template => return false,
        }

        if (chain_optional(Kind, nodes, source, tokens, rules, &held)) return true;
        if (held.child_first == none) return false;

        held = nodes[held.child_first];
    }

    return false;
}

pub fn destructuring_default(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    comptime rules: *const mask.RulesType(Kind),
    index: u32,
) bool {
    assert(index < nodes.len);
    assert(nodes.len < none);

    if (rules.patterns(nodes[index].kind) != .assigned) return false;

    var held = index;

    for (0..statement_walk_max) |_| {
        const parent = nodes[held].parent;
        if (parent == none) return false;

        const first = nodes[parent].child_first == held;

        switch (rules.patterns(nodes[parent].kind)) {
            .array, .container, .object, .pair, .rest => held = parent,
            .defaulted => {
                if (!first) return false;

                held = parent;
            },
            .assigned => return first,
            .caught, .none, .parameter, .parameters => return false,
        }
    }

    return false;
}

pub fn let_word_kept(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const mask.RulesType(Kind),
    index: u32,
    inner: *const TreeType(Kind).Node,
) bool {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(index < nodes.len);

    const node = &nodes[index];
    const lead = inner.token_start;

    assert(lead < tokens.len);
    assert(node.token_end > 0);

    const text = tokens[lead].text(source);

    if (walk.eql(text, "async")) {
        if (inner.token_end != lead + 1) return false;
        return async_for_of(source, tokens, .{ .end = node.token_end, .open = node.token_start });
    }

    if (!walk.eql(text, "let")) return false;
    if (for_headed(source, tokens, node.token_start)) return true;

    if (inner.token_end == lead + 1) {
        const after = following(tokens, node.token_end) orelse return false;
        return walk.eql(tokens[after].text(source), "of");
    }

    const next = following(tokens, lead + 1) orelse return false;
    if (!walk.eql(tokens[next].text(source), "[")) return false;
    return statement_leading(Kind, nodes, rules, index);
}

fn async_for_of(
    source: []const u8,
    tokens: []const Token,
    bounds: struct { end: u32, open: u32 },
) bool {
    assert(bounds.open < bounds.end);
    assert(bounds.end <= tokens.len);

    const head = preceding(tokens, bounds.open) orelse return false;
    if (!tokens[head].is_punctuation(.paren_open)) return false;

    const word = preceding(tokens, head) orelse return false;
    if (!walk.eql(tokens[word].text(source), "for")) return false;

    const after = following(tokens, bounds.end) orelse return false;
    return walk.eql(tokens[after].text(source), "of");
}

fn for_headed(source: []const u8, tokens: []const Token, open: u32) bool {
    assert(open < tokens.len);
    assert(tokens[open].is_punctuation(.paren_open));

    const head = preceding(tokens, open) orelse return false;
    if (!tokens[head].is_punctuation(.paren_open)) return false;

    const word = preceding(tokens, head) orelse return false;
    if (walk.eql(tokens[word].text(source), "for")) return true;
    return walk.eql(tokens[word].text(source), "await");
}

fn statement_leading(
    comptime Kind: type,
    nodes: []const TreeType(Kind).Node,
    comptime rules: *const mask.RulesType(Kind),
    index: u32,
) bool {
    assert(index < nodes.len);
    assert(nodes.len < none);

    var held = index;

    for (0..statement_walk_max) |_| {
        const parent = nodes[held].parent;
        if (parent == none) return false;
        if (nodes[parent].child_first != held) return false;
        if (rules.statements(nodes[parent].kind)) return true;

        held = parent;
    }

    return false;
}

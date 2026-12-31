const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Kind = @import("unit.zig").Kind;
const Node = @import("unit.zig").Node;
const Token = @import("../../syntax.zig").Token;

pub const Store = struct {
    nodes: ArrayType(Node),
    raw: ArrayType(Kind),
    tokens: ArrayType(Token),

    pub const Mark = struct {
        nodes: u32 = 0,
        tokens: u32 = 0,
    };

    pub fn init(gpa: std.mem.Allocator, token_count_max: u32) std.mem.Allocator.Error!Store {
        assert(token_count_max > 0);

        var nodes = try ArrayType(Node).init(gpa, token_count_max);
        errdefer nodes.deinit(gpa);

        var raw = try ArrayType(Kind).init(gpa, token_count_max);
        errdefer raw.deinit(gpa);

        const tokens = try ArrayType(Token).init(gpa, token_count_max);

        return .{ .nodes = nodes, .raw = raw, .tokens = tokens };
    }

    pub fn deinit(store: *Store, gpa: std.mem.Allocator) void {
        assert(store.raw.capacity() > 0);

        store.tokens.deinit(gpa);
        store.raw.deinit(gpa);
        store.nodes.deinit(gpa);
        store.* = undefined;
    }

    pub fn mark(store: *const Store) Mark {
        assert(store.raw.count() == store.tokens.count());

        return .{ .nodes = store.nodes.count(), .tokens = store.tokens.count() };
    }

    pub fn nodes_push(store: *Store, nodes: []const Node) error{Exhausted}!void {
        assert(nodes.len > 0);

        if (store.nodes.unused_capacity() < nodes.len) return error.Exhausted;

        store.nodes.push_slice(nodes);
    }

    pub fn push(store: *Store, syntax: *const Syntax) error{Exhausted}!void {
        assert(syntax.raw.len == syntax.tokens.len);

        if (store.raw.unused_capacity() < syntax.raw.len) return error.Exhausted;
        if (store.tokens.unused_capacity() < syntax.tokens.len) return error.Exhausted;

        try store.nodes_push(syntax.nodes);

        store.raw.push_slice(syntax.raw);
        store.tokens.push_slice(syntax.tokens);
    }

    pub fn since(store: *const Store, held: Mark) Syntax {
        assert(held.nodes <= store.nodes.count());
        assert(held.tokens <= store.tokens.count());

        return .{
            .nodes = store.nodes.const_slice()[held.nodes..],
            .raw = store.raw.const_slice()[held.tokens..],
            .tokens = store.tokens.const_slice()[held.tokens..],
        };
    }

    pub fn token_push(store: *Store, kind: Kind, token: Token) error{Exhausted}!void {
        assert(store.raw.count() == store.tokens.count());
        assert(token.length > 0);

        if (store.raw.full()) return error.Exhausted;
        if (store.tokens.full()) return error.Exhausted;

        store.raw.push(kind);
        store.tokens.push(token);
    }

    pub fn truncate(store: *Store, held: Mark) void {
        assert(held.nodes <= store.nodes.count());
        assert(held.tokens <= store.tokens.count());

        store.nodes.truncate(held.nodes);
        store.raw.truncate(held.tokens);
        store.tokens.truncate(held.tokens);
    }
};

pub const Syntax = struct {
    nodes: []const Node,
    raw: []const Kind,
    tokens: []const Token,

    fn code_from(syntax: *const Syntax, position: u32) ?Kind {
        assert(position <= syntax.raw.len);

        return for (syntax.raw[position..]) |kind| {
            const commented = kind == .comment or kind == .doc_comment;
            if (!commented) break kind;
        } else null;
    }

    pub fn has_attribute_dangling(syntax: *const Syntax) bool {
        assert(syntax.raw.len == syntax.tokens.len);

        return for (syntax.nodes) |*node| {
            if (node.kind != .attribute) continue;
            if (syntax.code_from(node.token_start + 1) == .bang) continue;

            const after = syntax.code_from(node.token_end) orelse break true;

            switch (after) {
                .brace_close, .bracket_close, .comma, .paren_close, .semicolon => break true,
                else => {},
            }
        } else false;
    }
};

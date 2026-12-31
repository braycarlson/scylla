const std = @import("std");
const assert = std.debug.assert;
const cpython = @import("../cpython.zig");
const grammar = @import("grammar.zig");
const tree_module = @import("tree.zig");
const Node = tree_module.Node;
const Rule = grammar.Rule;
const TokenKind = cpython.token.TokenKind;
const Tree = tree_module.Tree;

pub const Parser = struct {
    depth: u32,
    entries: [depth_max]Entry,
    expected: ?TokenKind,
    is_full: bool,

    pub fn begin(parser: *Parser, rule: Rule) void {
        assert(rule == .eval_input or rule == .file_input);

        parser.depth = 1;
        parser.entries[0] = .of(rule, &leaf_none);
        parser.expected = null;
        parser.is_full = false;
    }

    pub fn push(parser: *Parser, tree: *Tree, leaf: *const Node) Result {
        assert(leaf.kind != .failed);
        assert(parser.depth > 0);

        for (0..depth_max * 2) |_| {
            const top = &parser.entries[parser.depth - 1];

            if (grammar.arc_for(top.state, leaf.kind)) |arc| {
                top.state = arc.target;

                const rule = arc.rule orelse {
                    parser.attach(tree, leaf.*);

                    return parser.settle(tree);
                };

                if (parser.depth == depth_max) return .too_deep;

                const is_typed = rule == .func_body_suite;

                parser.entries[parser.depth] = .of(if (is_typed) .suite else rule, leaf);
                parser.depth += 1;

                continue;
            }

            const is_stuck = !grammar.is_accepting(top.state);

            if (is_stuck) {
                parser.expected = grammar.expected_in(top.state);

                return .refused;
            }

            if (parser.depth == 1) return .refused;

            parser.pop(tree);

            if (parser.has_statement()) return .retry;
        }

        unreachable;
    }

    pub fn statement_take(parser: *Parser) u32 {
        if (!parser.has_statement()) return 0;

        const root = &parser.entries[0];
        const statement = if (parser.is_full) 0 else root.last;

        root.count = 0;
        root.first = 0;
        root.last = 0;

        return statement;
    }

    fn attach(parser: *Parser, tree: *Tree, node: Node) void {
        assert(node.start <= node.end);

        if (parser.is_full) return;

        const index = tree.add(&node) catch {
            parser.is_full = true;

            return;
        };

        parser.link(tree, index);
    }

    fn has_statement(parser: *const Parser) bool {
        const root = &parser.entries[0];
        const is_held = parser.is_full or root.last != 0;

        return parser.depth == 1 and root.rule == .file_input and is_held;
    }

    fn link(parser: *Parser, tree: *Tree, index: u32) void {
        const top = &parser.entries[parser.depth - 1];

        assert(index > 0);
        assert(index < tree.count);

        if (top.last == 0) {
            top.first = index;
        } else {
            tree.nodes[top.last].next = index;
        }

        top.count += 1;
        top.last = index;
    }

    fn pop(parser: *Parser, tree: *Tree) void {
        assert(parser.depth > 1);

        const popped = parser.entries[parser.depth - 1];

        parser.depth -= 1;

        if (parser.is_full) return;

        assert(popped.count > 0);

        if (popped.count == 1) return parser.link(tree, popped.first);

        parser.attach(tree, .{
            .column = popped.column,
            .count = popped.count,
            .end = tree.at(popped.last).end,
            .first = popped.first,
            .line = popped.line,
            .rule = popped.rule,
            .start = popped.start,
        });
    }

    fn settle(parser: *Parser, tree: *Tree) Result {
        for (0..depth_max) |_| {
            const top = &parser.entries[parser.depth - 1];

            if (!grammar.is_final(top.state)) return .running;
            if (parser.depth == 1) return .accepted;

            parser.pop(tree);
        }

        unreachable;
    }
};

pub const Result = enum {
    accepted,
    refused,
    retry,
    running,
    too_deep,
};

const Entry = struct {
    column: i32,
    count: u32,
    first: u32,
    last: u32,
    line: u32,
    rule: Rule,
    start: u32,
    state: u16,

    fn of(rule: Rule, leaf: *const Node) Entry {
        assert(rule != .token);

        return .{
            .column = leaf.column,
            .count = 0,
            .first = 0,
            .last = 0,
            .line = leaf.line,
            .rule = rule,
            .start = leaf.start,
            .state = grammar.start_of(rule),
        };
    }
};

pub const depth_max: u32 = 1700;
const leaf_none: Node = .{ .column = 0, .end = 0, .line = 0, .start = 0 };

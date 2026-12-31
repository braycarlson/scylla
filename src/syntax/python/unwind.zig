const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const walk_from = @import("../tree.zig").walk_from;
const Tree = TreeType(Kind);

pub const Unwind = struct {
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
    version: PythonVersion,

    pub fn jump_span(unwind: *const Unwind, jump: u32) Span {
        assert(jump < unwind.tree.count());

        const span = unwind.span_of(jump);

        assert(is_jump(unwind.tree.kind_at(jump)));
        assert(span.end() <= unwind.source.len);

        const is_moved = unwind.version == .py39 or unwind.version == .py310;
        if (!is_moved) return span;

        const statement = unwind.statement_last_visited(jump) orelse return span;
        const column = unwind.column_of(unwind.span_of(statement).offset);
        const line = span.offset - unwind.column_of(span.offset);
        const line_end = std.mem.findScalarPos(u8, unwind.source, line, '\n') orelse
            unwind.source.len;
        const offset = @min(line + column, @as(u32, @intCast(line_end)));

        return .{ .length = span.end() -| offset, .offset = offset };
    }

    pub fn jump_first(unwind: *const Unwind, statement: u32) ?u32 {
        assert(statement < unwind.tree.count());
        assert(unwind.is_try(statement));

        var inner: u32 = 0;
        var loops: u32 = 0;
        var skipped: u32 = 0;
        var steps = walk_from(Tree, unwind.tree, statement);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            const node, const is_enter = switch (step) {
                .enter => |held| .{ held, true },
                .leave => |held| .{ held, false },
            };

            const depth = switch (unwind.tree.kind_at(node)) {
                .async_function_def, .class_def, .function_def => &inner,
                .block => if (unwind.is_loop_body(node)) &loops else continue,
                .finally_clause => if (unwind.tree.parent_of(node) == statement)
                    &skipped
                else
                    continue,
                .@"break", .@"continue" => {
                    const is_leaving = is_enter and inner + loops + skipped == 0;
                    if (is_leaving) return node;

                    continue;
                },
                .@"return" => {
                    const is_leaving = is_enter and inner + skipped == 0;
                    if (is_leaving) return node;

                    continue;
                },
                else => continue,
            };

            if (is_enter) depth.* += 1 else depth.* -= 1;
        }

        return null;
    }

    fn statement_last_visited(unwind: *const Unwind, jump: u32) ?u32 {
        assert(jump < unwind.tree.count());
        assert(unwind.tree.count() > 0);

        var child = jump;
        var found: ?u32 = null;

        for (0..unwind.tree.count()) |_| {
            const parent = unwind.tree.parent_of(child) orelse break;

            switch (unwind.tree.kind_at(parent)) {
                .async_function_def, .class_def, .function_def => break,
                .async_with, .with => {
                    if (unwind.version == .py310) found = parent;
                },
                .@"try" => {
                    const clause = unwind.child_of(parent, .finally_clause);
                    const is_unwound = clause != null and child != clause;

                    if (is_unwound) found = unwind.statement_last(clause.?) orelse found;
                },
                else => {},
            }

            child = parent;
        }

        return found;
    }

    fn statement_last(unwind: *const Unwind, clause: u32) ?u32 {
        assert(clause < unwind.tree.count());
        assert(unwind.tree.kind_at(clause) == .finally_clause);

        var node = clause;
        var found: ?u32 = null;

        for (0..unwind.tree.count()) |_| {
            node = switch (unwind.tree.kind_at(node)) {
                .async_for,
                .@"for",
                .@"if",
                .match,
                .match_case,
                .@"try",
                .@"while",
                => unwind.child_last(node) orelse break,
                .async_with, .with => if (unwind.version == .py310)
                    break
                else
                    unwind.child_last(node) orelse break,
                .block, .else_clause, .except_handler, .finally_clause => block: {
                    const last = unwind.child_last(node) orelse break;

                    if (unwind.tree.kind_at(node) == .block) found = last;

                    break :block last;
                },
                else => break,
            };
        }

        return found;
    }

    fn child_last(unwind: *const Unwind, node: u32) ?u32 {
        assert(node < unwind.tree.count());
        assert(unwind.tree.kind_at(node).is_node());

        var last = unwind.tree.child_first_of(node) orelse return null;

        for (0..unwind.tree.count()) |_| {
            last = unwind.tree.sibling_next_of(last) orelse break;
        }

        return last;
    }

    fn child_of(unwind: *const Unwind, node: u32, kind: Kind) ?u32 {
        assert(node < unwind.tree.count());
        assert(kind.is_node());

        var child = unwind.tree.child_first_of(node);

        for (0..unwind.tree.count()) |_| {
            const held = child orelse break;
            if (unwind.tree.kind_at(held) == kind) return held;

            child = unwind.tree.sibling_next_of(held);
        }

        return null;
    }

    fn column_of(unwind: *const Unwind, offset: u32) u32 {
        assert(offset <= unwind.source.len);

        const before = std.mem.findScalarLast(u8, unwind.source[0..offset], '\n');
        const start: u32 = if (before) |held| @intCast(held + 1) else 0;

        assert(start <= offset);

        return offset - start;
    }

    fn is_loop_body(unwind: *const Unwind, block: u32) bool {
        assert(unwind.tree.kind_at(block) == .block);

        const parent = unwind.tree.parent_of(block) orelse return false;

        return switch (unwind.tree.kind_at(parent)) {
            .async_for, .@"for", .@"while" => true,
            else => false,
        };
    }

    fn is_try(unwind: *const Unwind, node: u32) bool {
        assert(node < unwind.tree.count());

        const kind = unwind.tree.kind_at(node);

        return kind == .@"try" or kind == .try_star;
    }

    fn span_of(unwind: *const Unwind, node: u32) Span {
        assert(node < unwind.tree.count());

        return unwind.tree.at(node).span(Token, unwind.tokens);
    }
};

fn is_jump(kind: Kind) bool {
    assert(kind.is_node());

    return kind == .@"break" or kind == .@"continue";
}

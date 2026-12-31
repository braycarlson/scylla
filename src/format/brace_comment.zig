const std = @import("std");
const assert = std.debug.assert;
const JsKind = @import("../syntax.zig").javascript.Kind;
const Token = @import("../syntax.zig").Token;
const TreeType = @import("../syntax.zig").tree.TreeType;
const suppress = @import("suppress.zig");

pub const MarkArgs = struct {
    flags: []const u16,
    mark_drop: u16,
    move_brace: u8,
    move_drop: u8,
    moves: []u8,
    source: []const u8,
    tokens: []const Token,
};

const none: u32 = std.math.maxInt(u32);

pub fn mark(comptime Kind: type, tree: *const TreeType(Kind), arguments: *const MarkArgs) void {
    assert(arguments.flags.len == arguments.tokens.len);
    assert(arguments.moves.len == arguments.tokens.len);

    if (comptime Kind != JsKind) return;

    const nodes = tree.slice();

    for (nodes) |*node| {
        if (node.parent == none) continue;
        if (node.token_start >= arguments.tokens.len) continue;
        if (node.token_start == 0) continue;

        const parent = &nodes[node.parent];
        if (!owns_brace_comment(&.{ .child = node.kind, .parent = parent.kind })) continue;

        const brace = node.token_start;
        if (arguments.tokens[brace].kind != .block_start) continue;
        if (arguments.tokens[brace].length != 1) continue;
        if (arguments.moves[brace] != 0) continue;

        const anchor = find_anchor(arguments, .{
            .brace = brace,
            .parent_start = parent.token_start,
        }) orelse continue;

        assert(anchor < brace);
        assert(arguments.moves[anchor] == 0);

        arguments.moves[anchor] = arguments.move_brace;
        arguments.moves[brace] = arguments.move_drop;
    }
}

fn find_anchor(arguments: *const MarkArgs, options: struct { brace: u32, parent_start: u32 }) ?u32 {
    assert(options.brace < arguments.tokens.len);
    assert(options.parent_start <= options.brace);

    var has_line_comment = false;
    var scan = options.brace;

    for (0..options.brace - options.parent_start) |_| {
        scan -= 1;

        const token = arguments.tokens[scan];
        if (token.kind == .newline) continue;
        if (token.length == 0) continue;

        if (token.kind == .comment) {
            if (arguments.moves[scan] != 0) return null;
            if (suppress.starts_suppression(arguments.source, token)) return null;

            const lined = std.mem.startsWith(u8, token.text(arguments.source), "//");
            has_line_comment = has_line_comment or lined;

            continue;
        }

        if (!has_line_comment) return null;
        if (arguments.flags[scan] & arguments.mark_drop != 0) return null;
        if (arguments.moves[scan] != 0) return null;

        assert(scan < options.brace);

        return scan;
    }

    return null;
}

fn owns_brace_comment(options: *const struct { child: JsKind, parent: JsKind }) bool {
    assert(options.parent.is_node());
    assert(options.child.is_node());

    if (options.child == .statement_block) {
        return switch (options.parent) {
            .catch_clause,
            .class_static_block,
            .finally_clause,
            .function_declaration,
            .function_expression,
            .generator_function,
            .generator_function_declaration,
            .if_statement,
            .method_definition,
            .try_statement,
            .while_statement,
            => true,
            else => false,
        };
    }

    if (options.child == .class_body) {
        return switch (options.parent) {
            .abstract_class_declaration, .class, .class_declaration => true,
            else => false,
        };
    }

    if (options.child == .interface_body) return options.parent == .interface_declaration;
    return false;
}

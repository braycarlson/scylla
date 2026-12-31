const std = @import("std");
const assert = std.debug.assert;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Dialect = @import("dialect.zig").Dialect;
const Goal = @import("dialect.zig").Goal;
const Kind = @import("kind.zig").Kind;
const Recorded = @import("recorded.zig").Recorded;
const Scratch = @import("scratch.zig");
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const nodes = @import("check_ecmascript.zig").nodes;
const suppression = @import("check_ecmascript.zig").suppression;
const recorded_scan = @import("recorded.zig").scan;
const Tree = TreeType(Kind);

pub const Context = struct {
    ambient: bool,
    ambient_ranges: ?[]const Span = null,
    dialect: Dialect,
    goal: Goal,
    is_semantic: bool,
    module_extension: bool,
    namespaces: ?*nodes.NamespaceStates = null,
    offset_end: u32,
    position_end: u32,
    raw: []const Kind,
    recorded: ?*Recorded = null,
    scratch: *Scratch,
    source: []const u8,
    suppressed: ?*suppression.Checked = null,
    tokens: []const Token,

    pub fn faulted(context: *const Context) bool {
        assert(context.tokens.len == context.raw.len);

        if (context.offset_end == std.math.maxInt(u32)) return false;

        assert(context.offset_end <= context.source.len);

        return true;
    }

    pub fn interrupted(context: *const Context, tree: *const Tree, index: u32) bool {
        assert(index < tree.count());
        assert(context.tokens.len == context.raw.len);

        if (!context.faulted()) return false;

        assert(context.position_end <= context.tokens.len);

        return tree.at(index).token_end >= context.position_end;
    }

    pub fn token_text(context: *const Context, position: u32) []const u8 {
        assert(position < context.tokens.len);
        assert(context.tokens.len == context.raw.len);

        return context.tokens[position].text(context.source);
    }

    pub fn node_text(context: *const Context, tree: *const Tree, index: u32) []const u8 {
        assert(index < tree.count());
        assert(context.tokens.len == context.raw.len);

        const node = tree.at(index);
        if (node.token_start >= context.tokens.len) return "";
        if (node.token_end <= node.token_start) return "";

        const end_index = @min(node.token_end, @as(u32, @intCast(context.tokens.len)));
        const start = context.tokens[node.token_start].offset;
        const end = context.tokens[end_index - 1].end();

        assert(start <= end);
        assert(end <= context.source.len);

        return context.source[start..end];
    }

    pub fn record_at(
        context: *const Context,
        tree: *Tree,
        outcome: *Structure,
        kind: Diagnostic.Kind,
        position: u32,
    ) void {
        assert(context.tokens.len == context.raw.len);
        assert(position <= context.tokens.len);

        const ended = position >= context.tokens.len;
        const end: u32 = @intCast(context.source.len);
        const span: Span = if (ended)
            .{ .offset = end, .length = 0 }
        else
            context.tokens[position].span();
        const found: ?u16 = if (ended) null else context.raw[position].to_u16();

        record_diagnostic(context, tree, outcome, .{
            .expected = null,
            .found = found,
            .kind = kind,
            .span = span,
        });
    }

    pub fn record_span(
        context: *const Context,
        tree: *Tree,
        outcome: *Structure,
        kind: Diagnostic.Kind,
        span: Span,
        found: ?Kind,
    ) void {
        assert(span.end() <= context.source.len);
        assert(context.tokens.len == context.raw.len);

        record_diagnostic(context, tree, outcome, .{
            .expected = null,
            .found = if (found) |held| held.to_u16() else null,
            .kind = kind,
            .span = span,
        });
    }

    pub fn record_diagnostic(
        context: *const Context,
        tree: *Tree,
        outcome: *Structure,
        recorded: Diagnostic,
    ) void {
        assert(recorded.span.end() <= context.source.len);
        assert(recorded.span.length <= std.math.maxInt(u32) - recorded.span.offset);

        if (recorded.span.offset >= context.offset_end) return;

        var pushed = recorded;
        pushed.is_semantic = context.is_semantic;

        const existing = context.recorded_at(tree, pushed.span.offset);

        diagnostic_add(tree, outcome, pushed, existing);
    }

    pub fn recorded_at(context: *const Context, tree: *Tree, offset: u32) ?*Diagnostic {
        assert(offset <= context.source.len);
        assert(context.tokens.len == context.raw.len);

        const diagnostics = tree.diagnostics.slice();
        const recorded = context.recorded orelse return recorded_scan(diagnostics, offset);

        return recorded.find(context.scratch, diagnostics, offset);
    }

    pub fn drops_diagnostic(context: *const Context, tree: *const Tree) bool {
        assert(context.tokens.len == context.raw.len);

        return context.is_semantic and semantic_full(tree);
    }
};

pub fn diagnostic_add(
    tree: *Tree,
    outcome: *Structure,
    pushed: Diagnostic,
    found: ?*Diagnostic,
) void {
    assert(pushed.span.length <= std.math.maxInt(u32) - pushed.span.offset);
    assert(tree.diagnostics.capacity() > 0);

    if (pushed.is_semantic) {
        if (semantic_full(tree)) return;
    }

    if (found) |existing| {
        assert(existing.span.offset == pushed.span.offset);

        const is_semantic = existing.is_semantic and pushed.is_semantic;

        if (existing.detail == 0) {
            const replace = pushed.detail != 0 or pushed.span.length > existing.span.length;

            if (replace) existing.* = pushed;
        }

        existing.is_semantic = is_semantic;

        return;
    }

    tree.push_diagnostic(pushed) catch |err| switch (err) {
        error.Truncated => {
            assert(Diagnostic.syntax_error_first(tree.diagnostic_slice()) != null);

            if (outcome.* == .complete) outcome.* = .{ .truncated = .diagnostics };
        },
    };
}

fn semantic_full(tree: *const Tree) bool {
    const count = tree.diagnostics.count();

    assert(count <= tree.diagnostics.capacity());

    return count + 1 >= tree.diagnostics.capacity();
}

const std = @import("std");
const assert = std.debug.assert;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Shape = @import("shape.zig").Shape;
const Unit = @import("unit.zig").Unit;
const gaps_fill = @import("list.zig").gaps_fill;
const is_single_line = @import("text.zig").is_single_line;
const line_last_width = @import("text.zig").line_last_width;

pub const Clause = struct {
    end: ?u32 = null,
    node: ?u32,
    option: Option,
    shape: Shape,
    start: u32,
    terminator: []const u8,
};

pub const Option = struct {
    bare: bool = false,
    single: bool = false,
    space: Space = .newline,

    pub fn snuggled(text: []const u8, tab_spaces: u32) Option {
        assert(text.len <= std.math.maxInt(u32));
        assert(tab_spaces > 0);

        return .{ .space = if (line_last_width(text, tab_spaces) == 1) .space else .newline };
    }
};

pub const Space = enum { newline, none, space };

const Keyword = struct {
    single: bool,
    text: []const u8,
};

pub fn count_of(unit: *const Unit, node: ?u32) u32 {
    assert(node == null or unit.kind(node.?) == .where_clause);

    const clause = node orelse return 0;
    var count: u32 = 0;
    var parts = unit.parts(clause);

    assert(unit.kind(clause) == .where_clause);

    for (0..unit.nodes.len) |_| {
        _ = parts.next() orelse break;
        count += 1;
    }

    assert(count < unit.nodes.len);

    return count;
}

fn keyword_rewrite(context: *const Context, clause: *const Clause, nested: Shape) Failure!Keyword {
    const unit = context.unit;
    const node = clause.node.?;
    const shape = clause.shape;
    const keyword = unit.first(node);
    const first = unit.part(node).?;

    assert(unit.raw[keyword] == .where_keyword);
    assert(nested.valid());

    const before = try context.missing(
        .{ .end = unit.offset_of(keyword), .start = clause.start },
        shape,
    );

    const after = try context.missing(
        .{ .end = unit.outer_start(first), .start = unit.end_of(keyword) },
        shape.block_indent(context.tab()),
    );

    const start: []const u8 = switch (clause.option.space) {
        .none => "",
        .space => if (before.len == 0) " " else try context.line(shape.block().indent),
        .newline => try context.line(shape.block().indent),
    };

    const text = try context.joined(&.{
        start,
        before,
        if (before.len == 0) "" else try context.line(shape.indent),
        "where",
        if (after.len == 0) "" else try context.line(nested.indent),
        after,
    });

    return .{
        .single = clause.option.single and before.len == 0 and after.len == 0,
        .text = text,
    };
}

fn predicates_fill(context: *const Context, node: u32, shape: Shape) Failure!void {
    assert(context.unit.kind(node) == .where_clause);
    assert(shape.valid());

    const unit = context.unit;
    var parts = unit.parts(node);
    var pending = false;

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;

        const attempt = context.attempt(.predicate, part, shape, .none) catch |failure| {
            switch (failure) {
                error.Exhausted => return error.Exhausted,
                error.Pending => pending = true,
            }

            continue;
        };

        try context.items_push(.{
            .range = .{ .end = unit.offset_end(part), .start = unit.outer_start(part) },
            .text = attempt.text,
        });
    }

    if (pending) return error.Pending;
}

pub fn rewrite(context: *const Context, clause: *const Clause) Failure![]const u8 {
    assert(clause.shape.valid());

    const unit = context.unit;
    const node = clause.node orelse return "";
    if (unit.part(node) == null) return "";

    const wide = clause.shape.block().with_width_max(context.config());
    const nested = try (try wide.block_left(context.tab())).sub_width(1);
    const keyword = try keyword_rewrite(context, clause, nested);
    const mark = context.items_mark();

    try predicates_fill(context, node, nested);

    const items = context.items_from(mark);

    try gaps_fill(items, &.{
        .arena = &context.engine.arena,
        .end = clause.end orelse items[items.len - 1].range.end,
        .source = unit.source,
        .start = items[0].range.start,
        .terminator = clause.terminator,
    });

    const text = try context.listed(items, &.{
        .shape = nested,
        .tactic = .vertical,
        .trailing = if (clause.option.bare) .never else .vertical,
    });

    const single = keyword.single and is_single_line(text) and
        text.len + 6 <= clause.shape.width;

    const separator: []const u8 = if (single) " " else try context.line(nested.indent);

    return context.joined(&.{ keyword.text, separator, text });
}

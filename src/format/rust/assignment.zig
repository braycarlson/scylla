const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Indent = @import("shape.zig").Indent;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const find_uncommented_last = @import("classes.zig").find_uncommented_last;
const is_single_line = @import("text.zig").is_single_line;
const line_first_ends_with = @import("text.zig").line_first_ends_with;
const line_last_width = @import("text.zig").line_last_width;
const newline_count = @import("text.zig").newline_count;
const trim_end = @import("text.zig").trim_end;
const trim_start = @import("text.zig").trim_start;
const width_of = @import("text.zig").width_of;

pub const Side = struct {
    kind: Side.Kind = .expression,
    node: u32,
    value: u32 = 0,

    pub const Kind = enum { bounds, expression, type };

    fn rewrite(side: *const Side, context: *const Context, shape: Shape) Failure![]const u8 {
        assert(shape.valid());

        return switch (side.kind) {
            .bounds => context.ask(.bounds, side.node, shape, .{ .value = side.value }),
            .expression => context.expression(side.node, shape),
            .type => context.type_of(side.node, shape),
        };
    }
};

pub const Tactics = enum { default, forced, overflow };

const Choice = struct {
    commented: bool,
    original: Attempt,
    shape: Shape,
    side: *const Side,
    tactics: Tactics,
};

pub const Gap = struct {
    extends: bool,
    range: Range,
};

fn chosen(context: *const Context, choice: *const Choice) Failure![]const u8 {
    const shape = choice.shape;

    assert(shape.valid());

    if (choice.original.text) |text| {
        if (text.len == 0) return "";

        const fits = is_single_line(text) and width_of(text) <= shape.width;
        if (fits) return context.joined(&.{ " ", text });
    }

    const next = try shape_next(context, shape, choice.tactics);
    const moved: Attempt = try .of(&choice.side.rewrite(context, next));
    const before: []const u8 = if (choice.commented) "" else " ";

    if (choice.original.text) |original| {
        const text = moved.text orelse return context.joined(&.{ before, original });

        const moves = context.is_fit(text, next) and
            prefers_next(&.{ .next = text, .original = original }, choice.tactics);

        if (!moves) return context.joined(&.{ before, original });
    }

    if (moved.text) |text| {
        const indent: Indent = shape.indent.deeper(context.config());

        return context.joined(&.{ try context.line(indent), text });
    }

    if (choice.tactics != .overflow) return error.Unfit;

    const held = try choice.side.rewrite(context, shape.infinite());

    return context.joined(&.{ before, held });
}

pub fn prefers_next(
    options: *const struct { next: []const u8, original: []const u8 },
    tactics: Tactics,
) bool {
    if (tactics == .forced) return true;
    if (is_single_line(options.next)) return true;
    if (newline_count(options.original) > newline_count(options.next) + 1) return true;

    return for ("([{") |open| {
        const ends = line_first_ends_with(options.original, open);
        const lost = ends and !line_first_ends_with(options.next, open);
        if (lost) break true;
    } else false;
}

pub fn rewrite(
    context: *const Context,
    left: []const u8,
    side: *const Side,
    shape: Shape,
    tactics: Tactics,
) Failure![]const u8 {
    assert(left.len <= std.math.maxInt(u32));
    assert(shape.valid());

    const right = try right_of(context, left, side, shape, tactics);

    return context.joined(&.{ left, right });
}

pub fn right_of(
    context: *const Context,
    left: []const u8,
    side: *const Side,
    shape: Shape,
    tactics: Tactics,
) Failure![]const u8 {
    assert(left.len <= std.math.maxInt(u32));
    assert(shape.valid());

    const width = line_last_width(left, context.tab());
    const taken = if (is_single_line(left)) width else width -| shape.indent.width();
    const cramped: Shape = shape.offset_added(taken + 1).with_width(0);
    const held: Shape = shape.offset_left(taken + 1) catch cramped;

    const commented = if (find_uncommented_last(&.{ .needle = "=", .text = left })) |at|
        trim_end(left).len > at + 1
    else
        false;

    return chosen(context, &.{
        .commented = commented,
        .original = try .of(&side.rewrite(context, held)),
        .shape = held,
        .side = side,
        .tactics = tactics,
    });
}

fn shape_next(context: *const Context, shape: Shape, tactics: Tactics) error{Unfit}!Shape {
    assert(shape.valid());

    const config = context.config();
    if (tactics == .forced) return shape.with_width_max(config).sub_width(shape.indent.width());

    const wide: Shape = .indented(shape.indent.deeper(config), config);

    return wide.sub_width(shape.overhead(config));
}

pub fn with_comments(
    context: *const Context,
    left: []const u8,
    side: *const Side,
    shape: Shape,
    tactics: Tactics,
    gap: Gap,
) Failure![]const u8 {
    assert(left.len <= std.math.maxInt(u32));
    assert(gap.range.end <= context.unit.source.len);
    assert(shape.valid());

    if (!context.unit.comment_in(gap.range)) return rewrite(context, left, side, shape, tactics);

    const inner = try shape.block_left(context.tab());
    const right = try right_of(context, left, side, inner, tactics);

    return context.combined(&.{
        .extends = gap.extends,
        .gap = context.unit.slice(gap.range),
        .next = trim_start(right),
        .previous = left,
        .shape = inner,
    });
}

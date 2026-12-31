const std = @import("std");
const assert = std.debug.assert;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Item = @import("list.zig").Item;
const Shape = @import("shape.zig").Shape;
const Trailing = @import("list.zig").Trailing;
const Unit = @import("unit.zig").Unit;
const overflow = @import("overflow.zig");

fn arguments_fill(
    context: *const Context,
    bounds: struct { node: u32, open: u32 },
    kind: Item.Kind,
) Failure!void {
    assert(bounds.node < context.unit.nodes.len);

    const unit = context.unit;

    assert(bounds.open < unit.raw.len);

    var parts = unit.parts(bounds.node);

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        if (unit.first(part) < bounds.open) continue;

        try context.items_push(.{
            .kind = kind,
            .node = part,
            .range = .{ .end = unit.offset_end(part), .start = unit.outer_start(part) },
            .text = null,
            .unit = context.index,
        });
    }
}

pub fn ends_with_comma(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    const close = unit.last(node);
    const before = unit.previous(close) orelse return false;

    assert(before < close);

    return switch (unit.raw[close]) {
        .brace_close, .bracket_close, .paren_close => unit.raw[before] == .comma,
        else => false,
    };
}

pub fn rewrite(
    context: *const Context,
    callee: []const u8,
    bounds: struct { node: u32, open: u32 },
    shape: Shape,
) Failure![]const u8 {
    assert(bounds.node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const mark = context.items_mark();

    assert(unit.raw[bounds.open] == .paren_open);

    try arguments_fill(context, .{ .node = bounds.node, .open = bounds.open }, .argument);

    return overflow.rewrite(context, context.items_from(mark), &.{
        .forced = trailing_of(context, bounds.node),
        .name = callee,
        .range = .{ .end = unit.offset_end(bounds.node), .start = unit.end_of(bounds.open) },
        .shape = shape,
        .width_max = context.config().call_width,
    });
}

pub fn rewrite_array(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_array);
    assert(shape.valid());

    const unit = context.unit;
    const mark = context.items_mark();
    const open = unit.code_first(node);

    assert(unit.raw[open] == .bracket_open);

    try arguments_fill(context, .{ .node = node, .open = open }, .argument);

    return overflow.rewrite(context, context.items_from(mark), &.{
        .close = "]",
        .forced = trailing_of(context, node),
        .name = "",
        .open = "[",
        .range = .{ .end = unit.offset_end(node), .start = unit.end_of(open) },
        .shape = shape,
        .width_max = context.config().array_width,
    });
}

pub fn rewrite_tuple(
    context: *const Context,
    node: u32,
    shape: Shape,
    kind: Item.Kind,
) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const mark = context.items_mark();
    const open = unit.code_first(node);

    assert(unit.raw[open] == .paren_open);

    try arguments_fill(context, .{ .node = node, .open = open }, kind);

    const items = context.items_from(mark);
    const sole: ?Trailing = if (items.len == 1) .always else null;

    return overflow.rewrite(context, items, &.{
        .forced = trailing_of(context, node) orelse sole,
        .name = "",
        .range = .{ .end = unit.offset_end(node), .start = unit.end_of(open) },
        .shape = shape,
        .width_max = context.config().call_width,
    });
}

pub fn trailing_of(context: *const Context, node: u32) ?Trailing {
    assert(node < context.unit.nodes.len);

    if (!context.flags.macro) return null;

    return if (ends_with_comma(context.unit, node)) .always else .never;
}

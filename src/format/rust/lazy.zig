const std = @import("std");
const assert = std.debug.assert;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Invocation = @import("macro.zig").Invocation;
const Shape = @import("shape.zig").Shape;
const Stop = @import("engine.zig").Stop;
const Unit = @import("unit.zig").Unit;
const assignment = @import("assignment.zig");
const parsed = @import("snippet.zig").parsed;
const qualifiers_first = @import("header.zig").qualifiers_first;
const visibility = @import("header.zig").visibility;

fn element_rewrite(
    context: *const Context,
    node: u32,
    shape: Shape,
) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const name = unit.child_of(node, .ident).?;
    const typed = unit.part_after(name).?;
    const value = unit.part_last(node).?;

    const left = try context.joined(&.{
        try visibility(context, node),
        "static ref ",
        unit.text(name),
        ": ",
        try context.type_of(typed, shape),
        " =",
    });

    const side: assignment.Side = .{ .node = value };
    const text = try assignment.rewrite(context, left, &side, try shape.sub_width(1), .default);

    return context.joined(&.{ text, ";" });
}

fn is_element(unit: *const Unit, node: u32) bool {
    if (unit.kind(node) != .item_static) return false;
    if (unit.has_attributes(node)) return false;
    if (unit.token_in(node, .mut_keyword) != null) return false;
    if (unit.raw[qualifiers_first(unit, node)] != .static_keyword) return false;
    return unit.token_in(node, .equal) != null;
}

pub fn parsed_all(context: *const Context, invocation: *const Invocation) Stop!bool {
    const file = try parsed(context, invocation.node, invocation.inner(), .lazy);
    const index = file.unit orelse return false;
    const unit = &context.engine.units.const_slice()[index];
    var attributes = unit.attributes_inner(0);
    var count: u32 = 0;
    var parts = unit.parts(0);

    assert(index > context.index);

    if (attributes.next() != null) return false;

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        if (!is_element(unit, part)) return false;

        count += 1;
    }

    return count > 0;
}

pub fn rewrite(
    context: *const Context,
    invocation: *const Invocation,
    shape: Shape,
) Failure![]const u8 {
    assert(shape.valid());

    const file = try parsed(context, invocation.node, invocation.inner(), .lazy);
    const nested = shape.block_indent(context.tab()).with_width_max(context.config());
    var held = context.*;

    held.index = file.unit.?;
    held.unit = &context.engine.units.slice()[held.index];

    const unit = held.unit;
    var parts = unit.parts(0);
    var pending = false;

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;

        const text = element_rewrite(&held, part, nested) catch |failure| switch (failure) {
            error.Exhausted, error.Unfit => |other| return other,
            error.Pending => {
                pending = true;
                continue;
            },
        };

        try context.items_push(.{ .text = text });
    }

    if (pending) return error.Pending;

    var out = context.builder();

    try out.push_all(&.{ invocation.name, " {" });

    for (context.items_from(0)) |*item| {
        try out.push_line(context.config(), nested.indent);
        try out.push(item.text.?);
    }

    try out.push_line(context.config(), shape.indent);
    try out.push_byte('}');

    return out.done();
}

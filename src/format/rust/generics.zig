const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Kind = @import("unit.zig").Kind;
const Shape = @import("shape.zig").Shape;
const attributes_rewrite = @import("attribute.zig").rewrite;
const bounds = @import("bounds.zig");
const gap_of = @import("attribute.zig").gap_of;
const left_of = @import("types.zig").left_of;
const types = @import("types.zig");

fn associated_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const ident = unit.part(node).?;
    const spelled = unit.next(unit.last(ident));
    const after = if (unit.raw[spelled] == .colon_colon) unit.next(spelled) else spelled;
    var out = context.builder();

    try out.push(unit.text(ident));

    if (unit.raw[after] == .paren_open) {
        const held = try left_of(shape, out.length);

        try out.push(try types.function_rewrite(context, .{ .node = node, .open = after }, held));
    }

    if (unit.raw[after] == .less) {
        const mark = context.items_mark();
        const kind = unit.kind(node);
        const ends: Kind = if (kind == .constraint) .colon else .equal;
        const split = unit.token_in(node, ends).?;
        const close = unit.previous(split).?;

        try types.arguments_fill(context, .{ .close = close, .node = node, .open = after });

        const items = context.items_from(mark);

        if (items.len > 0) {
            const text = try types.angles_rewrite(
                context,
                "",
                items,
                .{ .end = unit.end_of(close), .start = unit.end_of(after) },
                try left_of(shape, out.length),
            );

            try out.push(text);
        }
    }

    if (unit.kind(node) == .constraint) {
        try out.push(": ");
        try out.push(try bounds.rewrite(context, node, try left_of(shape, out.length), true));

        return out.done();
    }

    const value = unit.part_last(node).?;

    try out.push(" = ");

    const held = try left_of(shape, out.length);

    try out.push(try value_rewrite(context, value, held));

    return out.done();
}

fn parameter_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const name = unit.part(node).?;
    var out = context.builder();

    if (unit.kind(node) == .const_param) {
        const kind = unit.part_after(name).?;

        try out.push_all(&.{ "const ", unit.text(name), ": ", try context.type_of(kind, shape) });

        if (unit.part_after(kind)) |default| {
            try out.push(" = ");

            if (shape.width < out.length) return error.Unfit;

            const held: Shape = .legacy(shape.width - out.length, shape.indent);

            try out.push(try value_rewrite(context, default, held));
        }

        return out.done();
    }

    try out.push(unit.text(name));

    if (bounds.has_bounds(unit, node)) {
        try out.push_all(&.{ ": ", try bounds.rewrite(context, node, shape, true) });
    }

    if (unit.kind(node) != .type_param) return out.done();
    if (unit.token_in(node, .equal) == null) return out.done();

    try out.push(" = ");

    const held = try left_of(shape, out.length);

    try out.push(try context.type_of(unit.part_last(node).?, held));

    return out.done();
}

pub fn rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;

    switch (unit.kind(node)) {
        .assoc_const, .assoc_type, .constraint => return associated_rewrite(context, node, shape),
        .const_param, .lifetime_param, .type_param => {},
        else => return error.Unfit,
    }

    const text = try parameter_rewrite(context, node, shape);
    if (!unit.has_attributes(node)) return text;

    const attributes = unit.attributes_of(node);
    const attempt: Attempt = try .of(&attributes_rewrite(context, attributes, node, shape));
    const before = attempt.text orelse "";
    const gap = gap_of(unit, node);
    const doc = unit.is_doc(unit.previous(unit.code_first(node)).?);

    if (unit.comment_in(gap)) {
        return context.combined(&.{
            .extends = !doc,
            .gap = unit.slice(gap),
            .next = text,
            .previous = before,
            .shape = shape,
        });
    }

    const separator: []const u8 = if (doc)
        try context.line(shape.indent)
    else if (before.len > 0)
        " "
    else
        "";

    return context.joined(&.{ before, separator, text });
}

fn value_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    if (context.unit.kind(node).is_type()) return context.type_of(node, shape);

    return context.expression(node, shape);
}

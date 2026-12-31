const std = @import("std");
const assert = std.debug.assert;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Item = @import("list.zig").Item;
const Kind = @import("unit.zig").Kind;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Unit = @import("unit.zig").Unit;
const assignment = @import("assignment.zig");
const attributes_rewrite = @import("attribute.zig").rewrite;
const gap_of = @import("attribute.zig").gap_of;
const is_single_line = @import("text.zig").is_single_line;
const line_last_extendable = @import("text.zig").line_last_extendable;
const line_last_width = @import("text.zig").line_last_width;
const trim_end = @import("text.zig").trim_end;
const trim_start = @import("text.zig").trim_start;
const types = @import("types.zig");

const Pass = struct {
    forced: bool,
    indented: bool,
    ordered: bool,
};

const Modifiers = struct {
    asyncness: []const u8,
    constness: []const u8,
    polarity: []const u8,
};

pub fn binder_parameters(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    var out = context.builder();
    var parts = unit.parts(node);
    var pending = false;

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;

        const text = context.ask(.generic, part, shape, .none) catch |failure| switch (failure) {
            error.Exhausted, error.Unfit => |other| return other,
            error.Pending => {
                pending = true;
                continue;
            },
        };

        try out.push_all(&.{ if (out.length == 0) "" else ", ", text });
    }

    if (pending) return error.Pending;

    return out.done();
}

pub fn binder_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .bound_lifetimes);
    assert(shape.valid());

    const text = try binder_parameters(context, node, shape);

    return if (text.len == 0) "" else context.joined(&.{ "for<", text, "> " });
}

pub fn bound_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;

    return switch (unit.kind(node)) {
        .lifetime => unit.text(node),
        .precise_capture => capture_rewrite(context, node, shape),
        .trait_bound => trait_rewrite(context, node, shape),
        else => error.Unfit,
    };
}

fn capture_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .precise_capture);
    assert(shape.valid());

    const unit = context.unit;
    const open = unit.token_in(node, .less).?;
    const mark = context.items_mark();

    try types.arguments_fill(context, .{ .close = unit.last(node), .node = node, .open = open });

    return types.angles_rewrite(
        context,
        "use",
        context.items_from(mark),
        .{ .end = unit.offset_end(node), .start = unit.end_of(open) },
        shape,
    );
}

fn colon_of(unit: *const Unit, node: u32) u32 {
    assert(node < unit.nodes.len);

    return switch (unit.kind(node)) {
        .item_trait_alias => unit.token_in(node, .equal).?,
        .type_impl_trait, .type_trait_object => unit.first(node),
        else => unit.token_in(node, .colon) orelse unit.last(node),
    };
}

pub fn has_bounds(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    const colon = colon_of(unit, node);
    var parts = unit.parts(node);

    assert(colon < unit.raw.len);

    return for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break false;
        if (unit.first(part) < colon) continue;
        if (is_bound(unit.kind(part))) break true;
    } else false;
}

fn is_bound(kind: Kind) bool {
    return switch (kind) {
        .lifetime, .precise_capture, .trait_bound => true,
        else => false,
    };
}

fn is_extendable(unit: *const Unit, item: *const Item) bool {
    if (unit.kind(item.node) == .lifetime) return true;

    return line_last_extendable(item.inner());
}

fn is_ordered(unit: *const Unit, items: []const Item) bool {
    var lifetime = false;

    return for (items) |*item| {
        if (unit.kind(item.node) == .lifetime) {
            lifetime = true;
        } else if (lifetime) {
            break false;
        } else {
            assert(!lifetime);
        }
    } else true;
}

fn is_plural(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    if (unit.kind(node) == .precise_capture) {
        const first = unit.part(node) orelse return false;

        return unit.part_after(first) != null;
    }

    if (unit.kind(node) != .trait_bound) return false;

    const path = unit.child_of(node, .path) orelse return false;
    const segment = unit.child_first(path).?;
    if (unit.sibling(segment) != null) return true;
    if (unit.token_in(segment, .less) == null) return false;

    const ident = unit.child_first(segment).?;
    const first = unit.part_after(ident) orelse return false;

    return unit.part_after(first) != null;
}

fn is_unwrapped(unit: *const Unit, options: struct { node: u32, path: u32 }) bool {
    assert(options.path < unit.nodes.len);
    assert(unit.kind(options.node) == .trait_bound);

    const parent = unit.parent(options.node) orelse return false;
    if (unit.kind(parent) != .type_trait_object) return false;
    if (unit.first(parent) != unit.first(options.node)) return false;

    return unit.next(unit.first(options.node)) != unit.first(options.path);
}

fn items_fill(context: *const Context, node: u32) Failure!void {
    assert(node < context.unit.nodes.len);

    const unit = context.unit;
    const colon = colon_of(unit, node);
    var parts = unit.parts(node);

    assert(colon < unit.raw.len);

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        if (unit.first(part) < colon) continue;
        if (!is_bound(unit.kind(part))) continue;

        try context.items_push(.{ .node = part, .range = unit.range(part), .text = null });
    }
}

fn joined(
    context: *const Context,
    items: []Item,
    shape: Shape,
    pass: Pass,
) Failure![]const u8 {
    assert(shape.valid());
    assert(items.len > 0);

    const unit = context.unit;
    const wide = shape.block_indent(context.tab()).with_width_max(context.config());
    const widened = pass.indented and pass.forced;
    const held = if (widened) wide else shape;
    const line = try context.joined(&.{ try context.line(held.indent), "+ " });

    try joined_fill(context, items, held);

    var out = context.builder();
    var extendable = false;
    var trailing: ?Range = null;

    for (items, 0..) |*item, index| {
        if (index == 0) {
            try out.push(item.inner());
        } else {
            const plus = unit.next(unit.last(items[index - 1].node));
            const leading: Range = .{ .end = item.range.start, .start = unit.end_of(plus) };
            const commented = unit.comment_in(leading);
            const breaks = pass.forced and (!extendable or !pass.ordered);
            var joiner: []const u8 = if (breaks) line else " + ";

            if (commented) joiner = trim_end(joiner);
            if (trailing != null) joiner = trim_start(joiner);

            const text = if (commented)
                try context.combined(&.{
                    .extends = true,
                    .gap = unit.slice(leading),
                    .next = item.inner(),
                    .previous = joiner,
                    .shape = held,
                })
            else
                try context.joined(&.{ joiner, item.inner() });

            if (trailing) |range| {
                const whole = try context.combined(&.{
                    .extends = true,
                    .gap = unit.slice(range),
                    .next = text,
                    .previous = out.done(),
                    .shape = held,
                });

                out.truncate(0);
                try out.push(whole);
            } else {
                try out.push(text);
            }
        }

        extendable = is_extendable(unit, item);
        trailing = trailing_of(unit, items, index);
    }

    return out.done();
}

fn joined_fill(context: *const Context, items: []Item, shape: Shape) Failure!void {
    assert(shape.valid());

    var pending = false;

    for (items) |*item| {
        item.text = context.ask(.bound, item.node, shape, .none) catch |failure| switch (failure) {
            error.Exhausted, error.Unfit => |other| return other,
            error.Pending => {
                pending = true;
                continue;
            },
        };
    }

    if (pending) return error.Pending;
}

fn modifiers_of(unit: *const Unit, options: struct { node: u32, path: u32 }) Modifiers {
    var modifiers: Modifiers = .{ .asyncness = "", .constness = "", .polarity = "" };
    var maybe = false;

    assert(unit.first(options.node) <= unit.first(options.path));

    for (unit.first(options.node)..unit.first(options.path)) |at| {
        switch (unit.raw[at]) {
            .async_keyword => modifiers.asyncness = "async ",
            .bang => modifiers.polarity = "!",
            .bracket_open, .tilde => maybe = true,
            .const_keyword => modifiers.constness = if (maybe) "[const] " else "const ",
            .question => modifiers.polarity = "?",
            else => {},
        }
    }

    return modifiers;
}

pub fn predicate_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const text = try predicate_text(context, node, shape);
    if (!unit.has_attributes(node)) return text;

    const before = try attributes_rewrite(context, unit.attributes_of(node), node, shape);
    const gap = gap_of(unit, node);

    if (unit.comment_in(gap)) {
        const last = unit.previous(unit.code_first(node)).?;

        return context.combined(&.{
            .extends = !unit.is_doc(last),
            .gap = unit.slice(gap),
            .next = text,
            .previous = before,
            .shape = shape.with_width(0),
        });
    }

    return context.joined(&.{ before, try context.line(shape.indent), text });
}

fn predicate_text(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;

    if (unit.kind(node) == .predicate_lifetime) {
        const name = unit.text(unit.part(node).?);
        if (!has_bounds(unit, node)) return context.joined(&.{ name, ":" });

        const used = line_last_width(name, context.tab()) + 2;
        const text = try rewrite(context, node, try shape.sub_width(used), true);

        return context.joined(&.{ name, ": ", text });
    }

    assert(unit.kind(node) == .predicate_type);

    const binder = unit.child_of(node, .bound_lifetimes);
    const subject = if (binder) |held| unit.part_after(held).? else unit.part(node).?;
    const text = try context.type_of(subject, shape);
    const start = if (binder) |held| try binder_rewrite(context, held, shape) else "";

    return assignment.rewrite(
        context,
        try context.joined(&.{ start, text, ":" }),
        &.{ .kind = .bounds, .node = node },
        shape,
        .default,
    );
}

pub fn rewrite(
    context: *const Context,
    node: u32,
    shape: Shape,
    indented: bool,
) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const mark = context.items_mark();

    try items_fill(context, node);

    const items = context.items_from(mark);
    if (items.len == 0) return "";

    const ordered = is_ordered(unit, items);

    const text = try joined(context, items, shape, .{
        .forced = false,
        .indented = indented,
        .ordered = ordered,
    });

    const fits = is_single_line(text) and text.len <= shape.width;
    const sole = items.len == 1 and !is_plural(unit, items[0].node);
    if (fits) return text;
    if (sole) return text;

    return joined(context, items, shape, .{
        .forced = true,
        .indented = indented,
        .ordered = ordered,
    });
}

fn trailing_of(unit: *const Unit, items: []const Item, index: usize) ?Range {
    assert(index < items.len);

    if (index + 1 == items.len) return null;

    const plus = unit.next(unit.last(items[index].node));
    const range: Range = .{ .end = unit.offset_of(plus), .start = items[index].range.end };

    return if (unit.comment_in(range)) range else null;
}

fn trait_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .trait_bound);
    assert(shape.valid());

    const unit = context.unit;
    const path = unit.child_of(node, .path) orelse return error.Unfit;
    const enclosed = unit.raw[unit.first(node)] == .paren_open;
    const parenthesized = enclosed and !is_unwrapped(unit, .{ .node = node, .path = path });
    var held = shape;
    var start: []const u8 = "";

    if (unit.child_of(node, .bound_lifetimes)) |binder| {
        start = try binder_rewrite(context, binder, shape);

        held = try held.offset_left(@intCast(start.len));
    }

    const modifiers = modifiers_of(unit, .{ .node = node, .path = path });

    held = try held.offset_left(@intCast(modifiers.constness.len + modifiers.polarity.len));

    const text = try types.path_only(context, path, held, .type);

    return context.joined(&.{
        if (parenthesized) "(" else "",
        start,
        modifiers.constness,
        modifiers.asyncness,
        modifiers.polarity,
        text,
        if (parenthesized) ")" else "",
    });
}

const std = @import("std");
const assert = std.debug.assert;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Item = @import("list.zig").Item;
const Shape = @import("shape.zig").Shape;
const Unit = @import("unit.zig").Unit;
const attached = @import("attribute.zig").attached;
const gaps_fill = @import("list.zig").gaps_fill;
const has_name = @import("attribute.zig").has_name;
const has_skip = @import("attribute.zig").has_skip;
const newline_count = @import("text.zig").newline_count;
const visibility = @import("header.zig").visibility;
const whitespace_at = @import("text.zig").whitespace_at;
pub const Kind = enum { extern_crate, module, other, use };

const Order = struct {
    unit: *const Unit,

    fn less(order: Order, left: Item, right: Item) bool {
        assert(left.node < order.unit.nodes.len);
        assert(right.node < order.unit.nodes.len);

        const unit = order.unit;

        if (unit.kind(left.node) == .item_mod) {
            const name = unprefixed(name_of(unit, left.node));

            return std.mem.order(u8, name, unprefixed(name_of(unit, right.node))) == .lt;
        }

        const first = crate_names(unit, left.node);
        const second = crate_names(unit, right.node);
        const names = std.mem.order(u8, first.name, second.name);
        if (names != .eq) return names == .lt;

        const alias = second.alias orelse return false;
        const other = first.alias orelse return true;

        return std.mem.order(u8, other, alias) == .lt;
    }
};

const Names = struct {
    alias: ?[]const u8,
    name: []const u8,
};

fn collapsed(context: *const Context, source: []const u8) Failure![]const u8 {
    var out = context.builder();
    var at: usize = 0;
    var spaced = false;

    assert(source.len > 0);

    for (0..source.len) |_| {
        if (at >= source.len) break;

        const space = whitespace_at(source, at);

        if (space > 0) {
            spaced = out.length > 0;
            at += space;
            continue;
        }

        const separated = spaced and source[at] != ';';
        if (separated) try out.push_byte(' ');

        try out.push_byte(source[at]);
        spaced = false;
        at += 1;
    }

    return out.done();
}

pub fn count_of(unit: *const Unit, bounds: struct { first: u32, limit: u32 }) u32 {
    assert(bounds.first < unit.nodes.len);
    assert(bounds.limit > 0);

    const kind = kind_of(unit, bounds.first);
    if (kind == .other) return 0;

    var count: u32 = 0;
    var held: ?u32 = bounds.first;
    var last: ?u32 = null;

    for (0..@min(bounds.limit, unit.nodes.len)) |_| {
        const node = held orelse break;
        if (kind_of(unit, node) != kind) break;

        if (last) |before| {
            if (!is_adjacent(unit, .{ .before = before, .node = node })) break;
        }

        count += 1;
        last = node;
        held = unit.part_after(node);
    }

    assert(count > 0);

    return count;
}

fn crate_names(unit: *const Unit, node: u32) Names {
    assert(unit.kind(node) == .item_extern_crate);

    var parts = unit.parts(node);
    var names: Names = .{ .alias = null, .name = "" };

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        if (unit.kind(part) == .vis_restricted) continue;

        if (names.name.len == 0) {
            names.name = unprefixed(unit.text(part));
        } else {
            names.alias = unprefixed(unit.text(part));
        }
    }

    return names;
}

pub fn extern_crate_rewrite(
    context: *const Context,
    node: u32,
    shape: Shape,
) Failure![]const u8 {
    assert(context.unit.kind(node) == .item_extern_crate);
    assert(shape.valid());

    const unit = context.unit;
    const range = unit.range(node);
    const commented = unit.comment_in(range);

    const text = if (commented)
        try context.verbatim(range)
    else
        try collapsed(context, unit.slice(range));

    return attached(context, node, text, shape, false);
}

fn is_adjacent(unit: *const Unit, options: struct { before: u32, node: u32 }) bool {
    assert(options.before < options.node);

    const gap = unit.slice(.{
        .end = unit.outer_start(options.node),
        .start = unit.offset_end(options.before),
    });

    return newline_count(gap) < 2;
}

pub fn kind_of(unit: *const Unit, node: u32) Kind {
    assert(node < unit.nodes.len);

    const kind: Kind = switch (unit.kind(node)) {
        .item_extern_crate => .extern_crate,
        .item_mod => if (unit.token_in(node, .brace_open) == null) .module else .other,
        .item_use => .use,
        else => .other,
    };

    if (kind == .other) return .other;
    if (!unit.has_attributes(node)) return kind;

    const attributes = unit.attributes_of(node);
    if (has_name(unit, attributes, "macro_use")) return .other;
    if (has_skip(unit, attributes)) return .other;
    return kind;
}

pub fn module_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .item_mod);
    assert(shape.valid());

    const unit = context.unit;

    const text = try context.joined(&.{
        try visibility(context, node),
        if (unit.token_in(node, .unsafe_keyword) == null) "" else "unsafe ",
        "mod ",
        name_of(unit, node),
        ";",
    });

    const held = try context.spared(text, unit.range(node));

    return attached(context, node, held, shape, false);
}

fn name_of(unit: *const Unit, node: u32) []const u8 {
    assert(unit.kind(node) == .item_mod);

    const name = unit.child_of(node, .ident).?;

    return unit.text(name);
}

pub fn rewrite(
    context: *const Context,
    options: struct { count: u32, first: u32 },
    shape: Shape,
) Failure![]const u8 {
    assert(options.first < context.unit.nodes.len);
    assert(shape.valid());
    assert(options.count > 0);

    const unit = context.unit;
    const mark = context.items_mark();
    var held: ?u32 = options.first;
    var pending = false;

    for (0..options.count) |_| {
        const node = held.?;

        held = unit.part_after(node);

        const text = context.ask(.item, node, shape, .none) catch |failure| switch (failure) {
            error.Exhausted, error.Unfit => |other| return other,
            error.Pending => {
                pending = true;
                continue;
            },
        };

        try context.items_push(.{
            .node = node,
            .range = .{ .end = unit.offset_end(node), .start = unit.outer_start(node) },
            .text = text,
        });
    }

    if (pending) return error.Pending;

    const items = context.items_from(mark);

    try gaps_fill(items, &.{
        .arena = &context.engine.arena,
        .end = items[items.len - 1].range.end,
        .separator = ";",
        .source = unit.source,
        .start = items[0].range.start,
        .terminator = "",
    });

    std.mem.sort(Item, items, Order{ .unit = unit }, Order.less);

    return context.listed(items, &.{
        .aligned = false,
        .separator = "",
        .shape = shape,
        .tactic = .vertical,
    });
}

fn unprefixed(name: []const u8) []const u8 {
    assert(name.len > 0);

    const held = std.mem.cutPrefix(u8, name, "r#") orelse name;

    assert(held.len > 0);

    return held;
}

const std = @import("std");
const assert = std.debug.assert;
const Attributes = @import("unit.zig").Attributes;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Item = @import("list.zig").Item;
const Literal = @import("list.zig").Literal;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Tactic = @import("list.zig").Tactic;
const Trailing = @import("list.zig").Trailing;
const Unit = @import("unit.zig").Unit;
const attributes_rewrite = @import("attribute.zig").rewrite;
const fields_wrapped = @import("expression.zig").fields_wrapped;
const gap_of = @import("attribute.zig").gap_of;
const gaps_fill = @import("list.zig").gaps_fill;
const is_single_line = @import("text.zig").is_single_line;
const literal_layout = @import("list.zig").literal_layout;
const macro = @import("macro.zig");
const overflow = @import("overflow.zig");
const range_rewrite = @import("expression.zig").range_rewrite;
const reference_prefix = @import("expression.zig").reference_prefix;
const rewrite_bare = @import("expression.zig").rewrite_bare;
const separator_bar = @import("list.zig").separator_bar;
const tactic_of = @import("list.zig").tactic_of;
const types = @import("types.zig");
const short_width_max: u32 = 20;

fn binding_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .pat_ident);
    assert(shape.valid());

    const unit = context.unit;
    const ident = unit.child_of(node, .ident).?;
    const name = unit.first(ident);
    var keywords: []const u8 = "";
    var taken: u32 = 0;
    var before = unit.first(node);

    for (unit.first(node)..name) |at| {
        const position: u32 = @intCast(at);
        if (unit.is_comment(position)) continue;

        const text = unit.token_text(position);

        taken += @intCast(text.len);

        keywords = if (keywords.len == 0) text else try context.combined(&.{
            .extends = true,
            .gap = unit.slice(.{ .end = unit.offset_of(position), .start = unit.end_of(before) }),
            .next = text,
            .previous = keywords,
            .shape = shape,
        });

        before = position;
    }

    const next = try binding_tail(context, shape, .{ .ident = ident, .taken = taken });

    if (keywords.len == 0) return next;

    return context.combined(&.{
        .extends = true,
        .gap = unit.slice(.{ .end = unit.offset_of(name), .start = unit.end_of(before) }),
        .next = next,
        .previous = keywords,
        .shape = shape,
    });
}

fn binding_tail(
    context: *const Context,
    shape: Shape,
    options: struct { ident: u32, taken: u32 },
) Failure![]const u8 {
    assert(context.unit.kind(options.ident) == .ident);
    assert(shape.valid());
    assert(options.taken <= std.math.maxInt(u16));

    const unit = context.unit;
    const name = unit.text(options.ident);
    const inner = unit.part_after(options.ident) orelse return name;
    const at = unit.next(unit.last(options.ident));
    const used = options.taken + @as(u32, @intCast(name.len)) + 2;

    assert(unit.raw[at] == .at);

    if (shape.width < used) return error.Unfit;

    const held: Shape = .legacy(shape.width - used, shape.indent);

    const tail = try context.combined(&.{
        .extends = true,
        .gap = unit.slice(.{ .end = unit.offset_start(inner), .start = unit.end_of(at) }),
        .next = try context.pattern(inner, held),
        .previous = "@",
        .shape = shape,
    });

    return context.combined(&.{
        .extends = true,
        .gap = unit.slice(.{ .end = unit.offset_of(at), .start = unit.offset_end(options.ident) }),
        .next = tail,
        .previous = name,
        .shape = shape,
    });
}

fn choice_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .pat_or);
    assert(shape.valid());

    const unit = context.unit;
    const mark = context.items_mark();
    var parts = unit.parts(node);
    var pending = false;

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;

        const text = context.pattern(part, shape) catch |failure| switch (failure) {
            error.Exhausted, error.Unfit => |other| return other,
            error.Pending => {
                pending = true;
                continue;
            },
        };

        try context.items_push(.{ .node = part, .text = text });
    }

    if (pending) return error.Pending;

    const items = context.items_from(mark);

    const short = for (items) |*item| {
        if (!is_short(unit, item.node, item.inner())) break false;
    } else true;

    const tactic: Tactic = if (short)
        .mixed
    else
        tactic_of(items, .horizontal_vertical, .{
            .separator_width = separator_bar,
            .width = shape.width,
        });

    return context.listed(items, &.{
        .ends_with_newline = false,
        .front = true,
        .separator = " |",
        .shape = shape,
        .tactic = tactic,
    });
}

pub fn field_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .field_pat);
    assert(shape.valid());

    const unit = context.unit;
    const attributes = unit.attributes_of(node);
    const member = unit.part(node).?;
    const pattern = unit.part_after(member) orelse member;
    const name = unit.code_first(node);
    const before = try attributes_rewrite(context, attributes, node, shape);
    const text = try guarded_rewrite(context, pattern, shape);
    const shorthand = member == pattern;
    const nested = shape.block_indent(context.tab());

    const held = if (shorthand) text else blk: {
        const ident = unit.token_text(name);

        if (ident.len + 2 + text.len <= shape.width) {
            break :blk try context.joined(&.{ ident, ": ", text });
        }

        const moved = try guarded_rewrite(context, pattern, nested);

        break :blk try context.joined(&.{ ident, ":", try context.line(nested.indent), moved });
    };

    if (before.len == 0) return held;

    return context.combined(&.{
        .extends = false,
        .gap = unit.slice(gap_of(unit, node)),
        .next = held,
        .previous = before,
        .shape = if (shorthand) shape else nested,
    });
}

fn guard_of(unit: *const Unit, node: u32) ?u32 {
    assert(node < unit.nodes.len);

    const after = unit.part_after(node) orelse return null;
    const before = unit.previous(unit.outer_first(after)).?;

    return if (unit.raw[before] == .if_keyword) after else null;
}

fn guarded_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const guard = guard_of(unit, node) orelse return context.pattern(node, shape);

    return context.verbatim(.{ .end = unit.offset_end(guard), .start = unit.offset_start(node) });
}

fn is_plural(unit: *const Unit, node: ?u32) bool {
    assert(node == null or node.? < unit.nodes.len);

    const held = node orelse return false;

    return unit.part_after(guard_of(unit, held) orelse held) != null;
}

fn is_short(unit: *const Unit, node: u32, text: []const u8) bool {
    assert(node < unit.nodes.len);

    if (text.len > short_width_max) return false;
    if (!is_single_line(text)) return false;

    var at = node;

    return for (0..unit.nodes.len) |_| {
        const descends = switch (unit.kind(at)) {
            .expr_const, .expr_lit, .pat_rest, .pat_wild => false,
            .pat_ident => blk: {
                if (unit.part_after(unit.child_of(at, .ident).?) != null) break false;
                break :blk false;
            },
            .pat_or, .pat_reference => true,
            .pat_paren => if (guard_of(unit, unit.part(at).?) == null) true else break false,
            .pat_tuple => blk: {
                if (is_plural(unit, unit.part(at))) break false;
                break :blk false;
            },
            .pat_tuple_struct => blk: {
                const path = unit.child_of(at, .path) orelse break false;
                if (is_plural(unit, unit.child_first(path))) break false;
                if (is_plural(unit, unit.part_after(path))) break false;
                break :blk false;
            },
            else => break false,
        };

        at = unit.following(.{ .node = at, .root = node }, descends) orelse break true;
    } else false;
}

fn item_push(context: *const Context, node: u32, kind: Item.Kind) Failure!bool {
    assert(node < context.unit.nodes.len);

    const unit = context.unit;

    const guard = guard_of(unit, node) orelse {
        try context.items_push(.{
            .kind = kind,
            .node = node,
            .range = unit.range(node),
            .text = null,
            .unit = context.index,
        });

        return false;
    };

    const range: Range = .{ .end = unit.offset_end(guard), .start = unit.offset_start(node) };

    try context.items_push(.{
        .node = node,
        .range = range,
        .text = try context.verbatim(range),
        .unit = context.index,
    });

    return true;
}

pub fn rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const before = unit.previous(unit.first(node));
    const built_in = if (before) |held| unit.raw[held] == .pound else false;
    if (built_in) return error.Unfit;

    return switch (unit.kind(node)) {
        .expr_macro => macro.rewrite(context, unit.part(node).?, shape, .pattern),
        .expr_path => types.path_rewrite(context, node, shape, .expression),
        .expr_range => range_rewrite(context, node, shape, .pattern),
        .expr_const, .expr_lit => rewrite_bare(context, node, shape, true),
        .pat_ident => binding_rewrite(context, node, shape),
        .pat_or => choice_rewrite(context, node, shape),
        .pat_paren => {
            const held = try (try shape.offset_left(1)).sub_width(1);
            const text = try guarded_rewrite(context, unit.part(node).?, held);

            return context.joined(&.{ "(", text, ")" });
        },
        .pat_reference => {
            const prefix = reference_prefix(unit, node);
            const held = try shape.offset_left(@intCast(prefix.len));

            return context.joined(&.{ prefix, try context.pattern(unit.part(node).?, held) });
        },
        .pat_rest => if (shape.width >= 1) ".." else error.Unfit,
        .pat_slice => slice_rewrite(context, node, shape),
        .pat_struct => struct_rewrite(context, node, shape),
        .pat_tuple => tuple_rewrite(
            context,
            .{ .node = node, .open = unit.first(node) },
            "",
            shape,
        ),
        .pat_tuple_struct => {
            const path = unit.child_of(node, .path).?;
            const text = try types.path_rewrite(context, node, shape, .expression);

            return tuple_rewrite(
                context,
                .{ .node = node, .open = unit.next(unit.last(path)) },
                text,
                shape,
            );
        },
        .pat_wild => {
            const named = unit.raw[unit.first(node)] != .bang;
            const fits = named and shape.width >= 1;

            return if (fits) "_" else error.Unfit;
        },
        else => error.Unfit,
    };
}

fn slice_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .pat_slice);
    assert(shape.valid());

    const unit = context.unit;
    const mark = context.items_mark();
    var parts = unit.parts(node);

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        const guarded = try item_push(context, part, .pattern);

        if (guarded) _ = parts.next();
    }

    return overflow.rewrite(context, context.items_from(mark), &.{
        .close = "]",
        .name = "",
        .open = "[",
        .range = .{ .end = unit.offset_end(node), .start = unit.end_of(unit.first(node)) },
        .shape = shape,
        .width_max = context.config().array_width,
    });
}

fn struct_items(
    context: *const Context,
    options: struct { brace: u32, node: u32 },
    shape: Shape,
) Failure!void {
    assert(context.unit.kind(options.node) == .pat_struct);
    assert(shape.valid());

    const unit = context.unit;
    var parts = unit.parts(options.node);
    var pending = false;

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        if (unit.first(part) < options.brace) continue;
        if (unit.kind(part) == .pat_rest) break;

        const attempt = context.attempt(.field, part, shape, .none) catch |failure| {
            switch (failure) {
                error.Exhausted => return error.Exhausted,
                error.Pending => pending = true,
            }

            continue;
        };

        try context.items_push(.{
            .node = part,
            .range = .{ .end = unit.offset_end(part), .start = unit.outer_start(part) },
            .text = attempt.text,
        });
    }

    if (pending) return error.Pending;
}

fn struct_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .pat_struct);
    assert(shape.valid());

    const unit = context.unit;
    const path = try types.path_rewrite(context, node, try shape.sub_width(2), .expression);
    const brace = unit.token_in(node, .brace_open).?;
    const mark = context.items_mark();
    const wide = shape.block_indent(context.tab()).with_width_max(context.config());
    const rest = unit.child_of(node, .pat_rest);

    try struct_items(context, .{ .brace = brace, .node = node }, wide);

    const items = context.items_from(mark);
    const empty = items.len == 0 and rest == null;
    if (empty) return context.joined(&.{ path, " {}" });

    const suffix: u32 = if (rest == null) 2 else 6;

    const held: Literal = .init(shape, context.config(), .{
        .prefix = @intCast(path.len + 3),
        .suffix = suffix,
    });

    try gaps_fill(items, &.{
        .arena = &context.engine.arena,
        .end = unit.offset_end(node),
        .source = unit.source,
        .start = unit.end_of(brace),
        .terminator = if (rest == null) "}" else "..",
    });

    const tactic = held.tactic_for(items);
    const nested = held.shape_for(tactic);
    const layout = literal_layout(nested, tactic, false);
    const width = if (held.horizontal) |single| single.width else 0;
    var fields = try context.listed(items, &layout);

    if (rest != null) {
        const trailed = tactic == .vertical;
        const comma: []const u8 = if (trailed) "" else ",";
        const breaks = !is_single_line(fields) or fields.len > width;

        fields = if (breaks)
            try context.joined(&.{ fields, comma, try context.line(nested.indent), ".." })
        else if (fields.len > 0)
            try context.joined(&.{ fields, comma, " .." })
        else
            "..";
    }

    const none: Attributes = .{ .end = 0, .inner = false, .position = 0, .unit = unit };

    const wrapped = try fields_wrapped(context, fields, &.{
        .attributes = none,
        .nested = held.vertical,
        .owner = node,
        .shape = shape,
        .width = width,
    });

    return context.joined(&.{ path, " {", wrapped, "}" });
}

fn tuple_rewrite(
    context: *const Context,
    bounds: struct { node: u32, open: u32 },
    path: []const u8,
    shape: Shape,
) Failure![]const u8 {
    assert(bounds.node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const mark = context.items_mark();

    assert(unit.raw[bounds.open] == .paren_open);

    var parts = unit.parts(bounds.node);

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        if (unit.first(part) < bounds.open) continue;

        const guarded = try item_push(context, part, .pattern_field);

        if (guarded) _ = parts.next();
    }

    const items = context.items_from(mark);
    if (items.len == 0) return context.joined(&.{ path, "()" });

    const sole = path.len == 0 and items.len == 1 and unit.kind(items[0].node) != .pat_rest;

    const range: Range = .{
        .end = unit.offset_end(bounds.node),
        .start = unit.end_of(bounds.open),
    };

    const forced: ?Trailing = if (sole) .always else null;

    return overflow.rewrite(context, items, &.{
        .forced = forced,
        .name = path,
        .range = range,
        .shape = shape,
        .width_max = context.config().width_max,
    });
}

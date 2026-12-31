const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Block = @import("block.zig").Block;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Shape = @import("shape.zig").Shape;
const Unit = @import("unit.zig").Unit;
const binder_rewrite = @import("bounds.zig").binder_rewrite;
const control = @import("control.zig");
const gaps_fill = @import("list.zig").gaps_fill;
const has_attributes_any = @import("attribute.zig").has_attributes_any;
const is_single_line = @import("text.zig").is_single_line;
const line_last_width = @import("text.zig").line_last_width;
const newline_count = @import("text.zig").newline_count;
const predicate = @import("predicate.zig");
const separator_comma = @import("list.zig").separator_comma;
const tactic_of = @import("list.zig").tactic_of;
const types = @import("types.zig");

const Closure = struct {
    binder: ?u32,
    body: u32,
    close: u32,
    node: u32,
    open: u32,
    output: ?u32,

    fn of(unit: *const Unit, node: u32) Closure {
        assert(unit.kind(node) == .expr_closure);

        const binder = unit.child_of(node, .bound_lifetimes);
        const body = unit.part_last(node).?;

        if (unit.token_in(node, .or_or)) |bars| {
            return .{
                .binder = binder,
                .body = body,
                .close = bars,
                .node = node,
                .open = bars,
                .output = output_of(unit, .{ .body = body, .close = bars }),
            };
        }

        const open = unit.token_in(node, .@"or").?;
        var close = open;
        var parts = unit.parts(node);

        for (0..unit.nodes.len) |_| {
            const part = parts.next() orelse break;
            const inside = unit.first(part) > open and part != body;
            if (!inside) continue;

            const after = unit.next(unit.last(part));
            const listed = unit.raw[after] == .comma or unit.raw[after] == .@"or";
            if (!listed) break;

            close = if (unit.raw[after] == .comma) unit.next(after) else after;
            if (unit.raw[close] == .@"or") break;
        }

        if (close == open) close = unit.next(open);

        assert(unit.raw[close] == .@"or");

        return .{
            .binder = binder,
            .body = body,
            .close = close,
            .node = node,
            .open = open,
            .output = output_of(unit, .{ .body = body, .close = close }),
        };
    }

    fn output_of(unit: *const Unit, bounds: struct { body: u32, close: u32 }) ?u32 {
        assert(bounds.close < unit.first(bounds.body));

        const after = unit.next(bounds.close);
        if (unit.raw[after] != .r_arrow) return null;

        var parts = unit.parts(unit.parent(bounds.body).?);

        return for (0..unit.nodes.len) |_| {
            const part = parts.next() orelse break null;
            if (unit.first(part) > after) break if (part == bounds.body) null else part;
        } else null;
    }
};

const Prefix = struct {
    text: []const u8,
    width: u32,
};

const lines_collapsed_max: u32 = 7;

fn block_rewrite(
    context: *const Context,
    body: u32,
    prefix: []const u8,
    shape: Shape,
) Failure![]const u8 {
    assert(body < context.unit.nodes.len);
    assert(shape.valid());

    const held = try context.expression(body, shape);

    return context.joined(&.{ prefix, " ", held });
}

fn body_expression(context: *const Context, node: u32, prefix: []const u8) u32 {
    assert(node < context.unit.nodes.len);

    const unit = context.unit;
    var held = node;

    for (0..unit.nodes.len) |_| {
        if (unit.kind(held) != .expr_block) break;

        const block: Block = .of(unit, held);
        if (needs_block(unit, &block, prefix)) break;

        const statement = block.sole(unit) orelse break;
        if (statement.kind != .expression) break;

        held = statement.node;
    }

    assert(held >= node);

    return held;
}

fn body_last(context: *const Context, body: u32) u32 {
    assert(body < context.unit.nodes.len);

    const unit = context.unit;
    if (context.flags.macro) return body;
    if (unit.kind(body) != .expr_block) return body;

    const block: Block = .of(unit, body);
    if (block.label != null) return body;
    if (!block.is_simple(unit)) return body;

    const held = block.sole(unit).?.node;

    assert(held > body);

    return held;
}

fn expression_rewrite(
    context: *const Context,
    node: u32,
    prefix: []const u8,
    shape: Shape,
) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const allowed = predicate.allows_lines(context.unit, node) or context.flags.macro;
    const held = try context.expression(node, shape);
    const accepted = allowed or is_single_line(held);
    if (!accepted) return error.Unfit;

    return context.joined(&.{ prefix, " ", held });
}

fn is_forced(context: *const Context, node: u32) bool {
    assert(node < context.unit.nodes.len);

    if (context.flags.macro) return false;

    return predicate.is_forced(context.unit, node);
}

fn needs_block(unit: *const Unit, block: *const Block, prefix: []const u8) bool {
    if (block.label != null) return true;
    if (!is_single_line(prefix)) return true;
    if (block.has_attributes(unit)) return true;
    if (block.has_comment(unit)) return true;

    const statement = block.sole(unit) orelse return true;
    if (statement.kind == .empty) return true;

    return has_attributes_any(unit, statement.node);
}

fn parameters_fill(
    context: *const Context,
    closure: *const Closure,
    shape: Shape,
) Failure!void {
    assert(shape.valid());

    const unit = context.unit;
    const mark = context.items_mark();
    if (closure.open == closure.close) return;

    var pending = false;
    var parts = unit.parts(closure.node);

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        if (unit.first(part) < closure.open) continue;
        if (unit.first(part) > closure.close) break;

        const attempt = context.attempt(.parameter, part, shape, .none) catch |failure| {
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

    try gaps_fill(context.items_from(mark), &.{
        .arena = &context.engine.arena,
        .end = unit.offset_start(closure.body),
        .source = unit.source,
        .start = unit.end_of(closure.open),
        .terminator = "|",
    });
}

fn prefix_of(context: *const Context, closure: *const Closure, shape: Shape) Failure!Prefix {
    assert(shape.valid());

    const unit = context.unit;
    const mark = context.items_mark();
    var keywords = context.builder();

    if (closure.binder) |node| {
        const binder = try binder_rewrite(context, node, shape);

        try keywords.push(if (binder.len == 0) "for<> " else binder);
    }

    const first = if (closure.binder) |node| unit.last(node) + 1 else unit.first(closure.node);

    for (first..closure.open) |at| {
        const position: u32 = @intCast(at);
        if (unit.is_comment(position)) continue;

        try keywords.push(unit.token_text(position));
        try keywords.push_byte(' ');
    }

    const offset: u32 = keywords.length;
    const nested = try (try shape.shrink_left(offset)).sub_width(4);
    var above = nested.indent;

    above.alignment += 1;

    const wide = (try nested.offset_left(1)).visual_indent(0);
    const output = try types.output_rewrite(context, closure.output, wide);

    try parameters_fill(context, closure, wide);

    const items = context.items_from(mark);
    const taken: u32 = @intCast(output.len + 1);
    const budget = nested.width -| taken;

    const tactic = tactic_of(items, .horizontal_vertical, .{
        .separator_width = separator_comma,
        .width = budget,
    });

    const listed = try context.listed(items, &.{
        .preserves_newline = true,
        .shape = if (tactic == .horizontal) try wide.sub_width(taken) else wide,
        .tactic = tactic,
    });

    var out = context.builder();

    try out.push_all(&.{ keywords.done(), "|", listed, "|" });

    if (output.len > 0) {
        if (is_single_line(out.done())) {
            try out.push_byte(' ');
        } else {
            try out.push_line(context.config(), above);
        }

        try out.push(output);
    }

    const text = out.done();

    return .{ .text = text, .width = line_last_width(text, context.tab()) + 1 };
}

pub fn rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_closure);
    assert(shape.valid());

    const unit = context.unit;
    const closure: Closure = .of(unit, node);
    const prefix = try prefix_of(context, &closure, shape);
    const body_shape = try shape.offset_left(prefix.width);
    const body = closure.body;
    const kind = unit.kind(body);
    const blocked = kind == .expr_block or kind == .expr_unsafe;

    if (!blocked) {
        const attempt: Attempt = try .of(
            &expression_rewrite(context, body, prefix.text, body_shape),
        );

        return attempt.text orelse with_block(context, body, prefix.text, body_shape);
    }

    const block: Block = .of(unit, body);
    const hollow = !block.has_any_statement(unit) and !block.has_comment(unit);
    if (hollow) return block_rewrite(context, body, prefix.text, shape);

    const reducible = closure.output == null and !context.flags.macro;

    if (reducible) {
        const attempt: Attempt = try .of(
            &without_block(context, body, prefix.text, &.{
                .body_shape = body_shape,
                .shape = shape,
            }),
        );

        if (attempt.text) |text| return text;
    }

    return block_rewrite(context, body, prefix.text, body_shape);
}

pub fn rewrite_last(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_closure);
    assert(shape.valid());

    const unit = context.unit;
    const closure: Closure = .of(unit, node);
    const prefix = try prefix_of(context, &closure, shape);
    if (!is_single_line(prefix.text)) return error.Unfit;

    const body = body_last(context, closure.body);
    const body_shape = try shape.offset_left(prefix.width);

    if (is_forced(context, body)) {
        const held = try with_block(context, body, prefix.text, body_shape);

        const short = closure.output == null and
            newline_count(held) + 1 <= lines_collapsed_max;

        if (!short) return held;

        const attempt: Attempt = try .of(&expression_rewrite(context, body, prefix.text, shape));
        const single = attempt.text orelse return held;

        return if (is_single_line(single)) single else held;
    }

    const attempt: Attempt = try .of(&control.condition(context, body, body_shape));

    if (attempt.text) |condition| {
        const wide = !is_single_line(condition) or condition.len > body_shape.width;
        if (wide) return with_block(context, body, prefix.text, body_shape);
    }

    return context.expression(node, shape);
}

fn with_block(
    context: *const Context,
    node: u32,
    prefix: []const u8,
    shape: Shape,
) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;

    const vetoed = predicate.vetoes_block(unit, node) and
        predicate.is_statement_like(unit, predicate.leftmost(unit, node));

    if (vetoed) return error.Unfit;

    const held = try context.wrapped(node, shape);

    return context.joined(&.{ prefix, " ", held });
}

fn without_block(
    context: *const Context,
    node: u32,
    prefix: []const u8,
    options: *const struct { body_shape: Shape, shape: Shape },
) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(options.shape.valid());
    assert(options.body_shape.valid());

    const held = body_expression(context, node, prefix);
    if (is_forced(context, held)) return with_block(context, held, prefix, options.shape);

    return expression_rewrite(context, held, prefix, options.body_shape);
}

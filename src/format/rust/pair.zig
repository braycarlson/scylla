const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Item = @import("list.zig").Item;
const Shape = @import("shape.zig").Shape;
const Stop = @import("engine.zig").Stop;
const Unit = @import("unit.zig").Unit;
const is_single_line = @import("text.zig").is_single_line;
const line_first = @import("text.zig").line_first;
const line_first_width = @import("text.zig").line_first_width;
const line_last_width = @import("text.zig").line_last_width;
const predicate = @import("predicate.zig");
const trim_end = @import("text.zig").trim_end;
const trim_start = @import("text.zig").trim_start;
const trimmed_last_line_width = @import("text.zig").trimmed_last_line_width;

pub const Pair = struct {
    back: bool = false,
    infix: []const u8,
    left: u32,
    left_kind: Pair.Kind = .expression,
    prefix: []const u8 = "",
    right: u32,
    right_kind: Pair.Kind = .expression,
    suffix: []const u8 = "",

    pub const Kind = enum {
        expression,
        pattern,
        type,

        pub fn rewrite(
            kind: Pair.Kind,
            context: *const Context,
            node: u32,
            shape: Shape,
        ) Failure![]const u8 {
            assert(node < context.unit.nodes.len);
            assert(shape.valid());

            return switch (kind) {
                .expression => context.expression(node, shape),
                .pattern => context.pattern(node, shape),
                .type => context.type_of(node, shape),
            };
        }
    };

    fn right_attempt(
        pair: *const Pair,
        context: *const Context,
        left: []const u8,
        shape: Shape,
    ) Stop!Attempt {
        assert(left.len > 0);
        assert(shape.valid());

        const taken = line_last_width(left, context.tab()) + @as(u32, @intCast(pair.infix.len));
        const held = shape.offset_left(taken) catch return .{ .text = null };
        const inner = held.sub_width(@intCast(pair.suffix.len)) catch return .{ .text = null };

        return .of(&pair.right_kind.rewrite(context, pair.right, inner));
    }
};

const Pairs = struct {
    context: *const Context,
    items: []Item,
    operator: []const u8,
    shape: Shape,

    fn joined(pairs: *const Pairs, item: *const Item, before: []const u8) Stop!Attempt {
        assert(before.len > 0);

        const operator: u32 = @intCast(pairs.operator.len);
        const taken = operator + 2 + trimmed_last_line_width(before);
        const shape = pairs.shape.offset_left(taken) catch return .{ .text = null };

        return .of(&pairs.context.expression(item.node, shape));
    }

    fn line(pairs: *const Pairs) Failure![]const u8 {
        const context = pairs.context;
        const items = pairs.items;
        const shape = pairs.shape;

        assert(items.len >= 2);

        var out = context.builder();

        for (items[0 .. items.len - 1]) |*item| {
            const text = item.text orelse return error.Unfit;
            if (!is_single_line(text)) return error.Unfit;
            if (out.length > shape.width) return error.Unfit;

            try out.push_all(&.{ text, " ", pairs.operator, " " });
        }

        const taken = out.length;
        const width = line_last_width(out.done(), context.tab());
        const held = try shape.block().offset_left(width);
        const last = try context.expression(items[items.len - 1].node, held);

        try out.push(last);

        const text = out.done();
        if (line_first_width(text) > shape.width) return error.Unfit;

        const short = taken <= context.tab() and !std.mem.startsWith(u8, last, "(");
        const settled = short or is_single_line(text) or std.mem.startsWith(u8, last, "{");
        if (!settled) return error.Unfit;

        return context.fit(text, shape);
    }

    fn lines(pairs: *const Pairs) Failure![]const u8 {
        const context = pairs.context;
        const items = pairs.items;
        const shape = pairs.shape;
        const nested = try nested_of(context, shape);
        const operator = pairs.operator;

        assert(items.len >= 2);

        var out = context.builder();
        var pending = false;

        try out.push(items[0].text orelse return error.Unfit);

        for (items[1..]) |*item| {
            const taken = line_last_width(out.done(), context.tab());
            const offset = if (is_single_line(out.done())) shape.used_width() else 0;

            if (taken + offset <= nested.used_width()) {
                const attempt = pairs.joined(item, out.done()) catch |failure| switch (failure) {
                    error.Exhausted => return error.Exhausted,
                    error.Pending => {
                        pending = true;
                        break;
                    },
                };

                if (attempt.text) |text| {
                    try out.push_all(&.{ " ", operator, " ", text });
                    continue;
                }
            }

            try out.push_line(context.config(), nested.indent);
            try out.push_all(&.{ operator, " ", item.text orelse return error.Unfit });
        }

        return if (pending) error.Pending else out.done();
    }
};

fn chain_is_single(unit: *const Unit, items: []const Item) bool {
    assert(items.len >= 2);

    if (items.len != 2) return false;
    if (!is_name(unit, items[0].node)) return false;

    return unit.kind(items[1].node) == .expr_let;
}

fn has_let(unit: *const Unit, items: []const Item) bool {
    return for (items) |*item| {
        if (unit.kind(item.node) == .expr_let) break true;
    } else false;
}

fn is_name(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    var held = node;

    return for (0..unit.nodes.len) |_| {
        switch (unit.kind(held)) {
            .expr_lit => {
                const kind = unit.raw[unit.first(held)];

                break kind == .true_keyword or kind == .false_keyword;
            },
            .expr_path => break predicate.is_simple(unit, held),
            .expr_paren, .expr_raw_addr, .expr_reference, .expr_try, .expr_unary => {
                held = unit.part(held).?;
            },
            else => break false,
        }
    } else false;
}

fn items_fill(context: *const Context, node: u32, shape: Shape) Failure!u32 {
    assert(context.unit.kind(node) == .expr_binary);
    assert(shape.valid());

    const unit = context.unit;
    const operator = predicate.operator_of(unit, node);
    const text = operator_text(unit, operator);
    const mark = context.items_mark();
    var at = node;

    for (0..unit.nodes.len) |_| {
        const same = unit.kind(at) == .expr_binary and
            std.mem.eql(u8, operator_text(unit, predicate.operator_of(unit, at)), text);

        if (!same) break;

        try context.items_push(.{ .node = unit.part_last(at).?, .text = null });
        at = unit.part(at).?;
    }

    try context.items_push(.{ .node = at, .text = null });
    std.mem.reverse(Item, context.items_from(mark));

    const width: u32 = @intCast(text.len);

    assert(width > 0);

    return width;
}

fn items_rewrite(
    context: *const Context,
    items: []Item,
    operator_width: u32,
    shape: Shape,
) Failure!void {
    assert(shape.valid());
    assert(operator_width > 0);

    const config = context.config();
    const wide = shape.block_indent(config.tab_spaces).with_width_max(config);
    const below = wide.sub_width_fit(shape.overhead(config));
    const nested = if (below) |inner| inner.offset_left_fit(operator_width + 1) else null;
    var pending = false;

    for (items, 0..) |*item, index| {
        const held = if (index == 0) shape else nested orelse continue;

        const attempt = context.attempt(.expression, item.node, held, .{
            .subexpression = true,
        }) catch |failure| {
            switch (failure) {
                error.Exhausted => return error.Exhausted,
                error.Pending => pending = true,
            }

            continue;
        };

        item.text = attempt.text;
    }

    if (pending) return error.Pending;
}

fn nested_of(context: *const Context, shape: Shape) error{Unfit}!Shape {
    assert(shape.valid());

    const config = context.config();
    const held = shape.block_indent(config.tab_spaces).with_width_max(config);

    return held.sub_width(shape.overhead(config));
}

pub fn operator_text(unit: *const Unit, position: u32) []const u8 {
    assert(position < unit.raw.len);

    const start = unit.offset_of(position);
    var end = unit.end_of(position);

    for (position + 1..unit.raw.len) |at| {
        const token: u32 = @intCast(at);
        if (unit.offset_of(token) != end) break;

        const joins = switch (unit.raw[position]) {
            .ampersand, .greater, .less, .@"or" => unit.raw[token] == unit.raw[position],
            else => false,
        };

        const second = joins and token == position + 1;
        if (!second) break;

        end = unit.end_of(token);
    }

    return unit.slice(.{ .end = end, .start = start });
}

pub fn rewrite(context: *const Context, pair: *const Pair, shape: Shape) Failure![]const u8 {
    assert(shape.valid());

    const infix = pair.infix;
    const back: u32 = @intCast(pair.prefix.len + trim_end(infix).len);
    const overhead = shape.used_width() + if (pair.back) back else 0;
    const left_shape = shape.with_width(context.budget(overhead));
    const left_text = try pair.left_kind.rewrite(context, pair.left, left_shape);
    const left = try context.joined(&.{ pair.prefix, left_text });
    const attempt = try pair.right_attempt(context, left, shape);

    if (attempt.text) |right| {
        const brace = std.mem.endsWith(u8, line_first(right), "{");
        const tab = context.tab();
        const infix_width: u32 = @intCast(infix.len);
        const suffix_width: u32 = @intCast(pair.suffix.len);

        const width = line_last_width(left, tab) + infix_width +
            line_first_width(right) + suffix_width;

        const joins = is_single_line(right) or left.len <= tab or brace;
        const beside = joins and width <= shape.width;
        if (beside) return context.joined(&.{ left, infix, right, pair.suffix });
    }

    const config = context.config();
    const wide: Shape = .indented(shape.indent.deeper(config), config);
    var held = try wide.sub_width(shape.overhead(config));
    const line = try context.line(held.indent);

    if (pair.back) {
        const right = try pair.right_kind.rewrite(context, pair.right, held);

        return context.joined(&.{ left, trim_end(infix), line, right, pair.suffix });
    }

    const operator = trim_start(infix);

    held = try held.offset_left(@intCast(operator.len));

    const right = try pair.right_kind.rewrite(context, pair.right, held);

    return context.joined(&.{ left, line, operator, right, pair.suffix });
}

pub fn rewrite_all(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_binary);
    assert(shape.valid());

    const unit = context.unit;
    const mark = context.items_mark();
    const width = try items_fill(context, node, shape);
    const items = context.items_from(mark);

    try items_rewrite(context, items, width, shape);

    const pairs: Pairs = .{
        .context = context,
        .items = items,
        .operator = operator_text(unit, predicate.operator_of(unit, node)),
        .shape = shape,
    };

    const single = !has_let(unit, items) or chain_is_single(unit, items);

    if (single) {
        const attempt: Attempt = try .of(&pairs.line());
        if (attempt.text) |text| return text;
    }

    return pairs.lines();
}

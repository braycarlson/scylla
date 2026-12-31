const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Block = @import("block.zig").Block;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Indent = @import("shape.zig").Indent;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Stop = @import("engine.zig").Stop;
const Unit = @import("unit.zig").Unit;
const attached = @import("attribute.zig").attached;
const attributes_rewrite = @import("attribute.zig").rewrite;
const condition = @import("control.zig").condition;
const extra_offset = @import("text.zig").extra_offset;
const gaps_fill = @import("list.zig").gaps_fill;
const has_attributes_any = @import("attribute.zig").has_attributes_any;
const has_skip = @import("attribute.zig").has_skip;
const is_blank = @import("text.zig").is_blank;
const is_single_line = @import("text.zig").is_single_line;
const line_first_width = @import("text.zig").line_first_width;
const line_last_extendable = @import("text.zig").line_last_extendable;
const prefers_next = @import("assignment.zig").prefers_next;
const trim = @import("text.zig").trim;
const trim_start = @import("text.zig").trim_start;
const trimmed_last_line_width = @import("text.zig").trimmed_last_line_width;
const width_of = @import("text.zig").width_of;

const Arm = struct {
    arrow: u32,
    body: u32,
    guard: ?u32,
    node: u32,
    pattern: u32,

    fn of(unit: *const Unit, node: u32) ?Arm {
        assert(unit.kind(node) == .arm);

        const arrow = unit.token_in(node, .fat_arrow) orelse return null;
        const pattern = unit.part(node).?;
        const body = unit.part_last(node).?;
        const after = unit.part_after(pattern).?;

        assert(arrow < unit.first(body));

        return .{
            .arrow = arrow,
            .body = body,
            .guard = if (after == body) null else after,
            .node = node,
            .pattern = pattern,
        };
    }

    fn comment(arm: *const Arm, unit: *const Unit) []const u8 {
        const range: Range = .{
            .end = unit.outer_start(arm.body),
            .start = unit.end_of(arm.arrow),
        };

        assert(range.start <= range.end);

        return trim(unit.slice(range));
    }

    fn guard_rewrite(
        arm: *const Arm,
        context: *const Context,
        pattern: []const u8,
        shape: Shape,
    ) Failure![]const u8 {
        assert(pattern.len > 0);

        const guard = arm.guard orelse return "";
        const tab = context.tab();
        const width = trimmed_last_line_width(pattern);
        const below = !is_single_line(pattern) and width > tab;

        assert(shape.valid());

        if (!below) {
            const held = try guard_attempt(context, shape, .{ .node = guard, .width = width });

            if (held.text) |text| {
                const fits = is_single_line(text) or width <= tab;
                if (fits) return context.joined(&.{ " if ", text });
            }
        }

        const nested: Shape = .indented(shape.indent.deeper(context.config()), context.config());
        const text = try context.expression(guard, try (try nested.offset_left(3)).sub_width(5));

        return context.joined(&.{ try context.line(nested.indent), "if ", text });
    }
};

const Body = struct {
    arm: *const Arm,
    block: ?Block,
    comma: []const u8,
    comment: []const u8,
    extends: bool,
    forbidden: bool,
    head: []const u8,
    node: u32,
    shape: Shape,

    fn below(body: *const Body, context: *const Context, text: []const u8) Failure![]const u8 {
        const nested = try context.line(body.nested_indent(context));
        const line = try context.line(body.shape.indent);
        const commented = body.comment.len > 0;

        assert(body.head.len > 0);

        if (body.block != null) {
            return context.joined(&.{
                body.head,
                " =>",
                if (commented) nested else "",
                body.comment,
                nested,
                text,
                body.comma,
            });
        }

        const opens = body.forbidden or commented;

        const start: []const u8 = if (context.flags.macro)
            ""
        else if (opens)
            try context.joined(&.{ line, "{" })
        else
            " {";

        const jumps = !context.flags.definition and is_jump(context.unit, body.node);
        const semicolon: []const u8 = if (jumps) ";" else "";

        const end = if (context.flags.macro)
            ","
        else
            try context.joined(&.{ semicolon, line, "}" });

        return context.joined(&.{
            body.head,
            " =>",
            if (commented) line else "",
            body.comment,
            start,
            nested,
            text,
            end,
        });
    }

    fn beside(body: *const Body, context: *const Context, text: []const u8) Failure![]const u8 {
        assert(body.head.len > 0);

        return context.joined(&.{ body.head, " => ", text, body.comma });
    }

    fn hollow(body: *const Body, unit: *const Unit) bool {
        const block = &(body.block orelse return false);

        return block.is_empty(unit);
    }

    fn nested_indent(body: *const Body, context: *const Context) Indent {
        assert(body.shape.valid());

        const blocked = body.block != null and !body.hollow(context.unit);
        if (blocked) return body.shape.indent;

        return body.shape.indent.deeper(context.config());
    }

    fn rewrite(body: *const Body, context: *const Context) Failure![]const u8 {
        const nested: Shape = .indented(body.nested_indent(context), context.config());
        const inner = shape_beside(body.shape, body.head, @intCast(body.comma.len));
        const refused = body.forbidden or body.comment.len > 0 or inner == null;
        const width = if (inner) |shape| shape.width else 0;

        assert(nested.valid());

        const original: Attempt = if (refused)
            .{ .text = null }
        else
            try statement(context, body.node, inner.?);

        if (original.text) |text| {
            const fits = is_single_line(text) and width_of(text) <= width;
            const settled = body.block != null or fits;
            if (settled) return body.beside(context, text);
        }

        const moved = try statement(context, body.node, nested);
        const text = original.text orelse {
            return body.below(context, moved.text orelse return error.Unfit);
        };

        if (moved.text) |next| {
            if (prefers_next(&.{ .next = next, .original = text }, .default)) {
                return body.below(context, next);
            }
        }

        const extends = body.extends and line_first_width(text) <= width;
        if (extends) return body.beside(context, text);

        if (moved.text) |next| {
            if (!is_single_line(text)) return body.below(context, next);
        }

        return body.beside(context, text);
    }
};

const Flat = struct {
    extends: bool,
    node: u32,
};

const Flattened = struct {
    expression: ?u32,
};

const Room = struct {
    shape: ?Shape,

    const unbounded: Room = .{ .shape = null };
};

pub fn arm_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .arm);
    assert(shape.valid());

    const unit = context.unit;
    const arm = Arm.of(unit, node) orelse return error.Unfit;

    if (has_skip(unit, unit.attributes_of(node))) {
        const flat = try flatten(context, arm.body, .unbounded);

        const text = try context.verbatim(.{
            .end = unit.offset_end(arm.body),
            .start = unit.outer_start(node),
        });

        return context.joined(&.{ text, comma_of(unit, flat.node) });
    }

    const labelled = unit.kind(arm.body) == .expr_block;
    const label = if (labelled) unit.child_of(arm.body, .label) else null;
    const label_width: u32 = if (label) |held| width_of(unit.text(unit.part(held).?)) + 2 else 0;
    const pattern_shape = try shape.sub_width(5 + label_width);
    const pattern = try context.pattern(arm.pattern, pattern_shape);
    const guard = try arm.guard_rewrite(context, pattern, shape);
    const start = try context.joined(&.{ pattern, guard });
    const head = try attached(context, node, start, shape, false);
    const held = shape_beside(shape, head, 0);
    const flat = try flatten(context, arm.body, .{ .shape = held });
    const kind = unit.kind(flat.node);
    const is_block = kind == .expr_block or kind == .expr_unsafe;
    const block: ?Block = if (is_block) .of(unit, flat.node) else null;
    const guarded = !is_single_line(guard) and !is_single_line(head);
    const hollow = if (block) |inner| inner.is_empty(unit) else false;
    const comment = arm.comment(unit);

    const body: Body = .{
        .arm = &arm,
        .block = block,
        .comma = comma_of(unit, flat.node),
        .comment = if (comment.len == 0) "" else try context.commenter().rewritten(comment, &.{
            .doc = false,
            .indent = shape.indent,
        }),
        .extends = flat.extends,
        .forbidden = (guarded and !hollow) or has_attributes_any(unit, flat.node),
        .head = head,
        .node = flat.node,
        .shape = shape,
    };

    return body.rewrite(context);
}

fn arms_rewrite(
    context: *const Context,
    bounds: struct { node: u32, start: u32 },
    shape: Shape,
) Failure![]const u8 {
    assert(context.unit.kind(bounds.node) == .expr_match);
    assert(shape.valid());

    const unit = context.unit;
    const mark = context.items_mark();
    const nested = shape.block_indent(context.tab()).with_width_max(context.config());
    var parts = unit.parts(bounds.node);
    var pending = false;

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        if (unit.kind(part) != .arm) continue;

        const text = context.ask(.arm, part, nested, .none) catch |failure| switch (failure) {
            error.Exhausted, error.Unfit => |other| return other,
            error.Pending => {
                pending = true;
                continue;
            },
        };

        const body = unit.part_last(part).?;

        try context.items_push(.{
            .range = .{ .end = unit.offset_end(body), .start = unit.outer_start(part) },
            .text = text,
        });
    }

    if (pending) return error.Pending;

    const items = context.items_from(mark);

    try gaps_fill(items, &.{
        .arena = &context.engine.arena,
        .commas = true,
        .end = unit.offset_end(bounds.node),
        .separator = "|",
        .source = unit.source,
        .start = bounds.start,
        .terminator = "}",
    });

    return context.listed(items, &.{
        .preserves_newline = true,
        .separator = "",
        .shape = nested,
        .tactic = .vertical,
    });
}

fn comma_of(unit: *const Unit, node: u32) []const u8 {
    assert(node < unit.nodes.len);

    return if (unit.kind(node) == .expr_block) "" else ",";
}

fn extends_around(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    var at = node;

    return for (0..unit.nodes.len) |_| {
        switch (unit.kind(at)) {
            .expr_array,
            .expr_block,
            .expr_call,
            .expr_closure,
            .expr_loop,
            .expr_macro,
            .expr_match,
            .expr_method_call,
            .expr_repeat,
            .expr_struct,
            .expr_tuple,
            .expr_unsafe,
            => break true,
            .expr_cast,
            .expr_index,
            .expr_raw_addr,
            .expr_reference,
            .expr_try,
            .expr_unary,
            => at = unit.part(at).?,
            else => break false,
        }
    } else false;
}

fn flatten(context: *const Context, node: u32, room: Room) Failure!Flat {
    assert(node < context.unit.nodes.len);
    assert(room.shape == null or room.shape.?.valid());

    const unit = context.unit;
    var at = node;
    var held = room.shape;

    assert(node < unit.nodes.len);

    for (0..unit.nodes.len) |_| {
        const inner = flattened(context, at) orelse break;

        if (inner.expression) |expression| {
            switch (unit.kind(expression)) {
                .expr_block, .expr_unsafe => {
                    if (has_attributes_any(unit, expression)) {
                        return .{ .extends = true, .node = at };
                    }

                    at = expression;
                    held = null;
                    continue;
                },
                else => {},
            }

            if (held) |outer| {
                const attempt: Attempt = try .of(&condition(context, expression, outer));
                const many = if (attempt.text) |text| !is_single_line(text) else false;
                if (many) return .{ .extends = false, .node = at };
            }

            return .{ .extends = extends_around(unit, expression), .node = expression };
        }

        return .{ .extends = false, .node = at };
    }

    return .{ .extends = extends_around(unit, at), .node = at };
}

fn flattened(context: *const Context, node: u32) ?Flattened {
    const unit = context.unit;
    if (unit.kind(node) != .expr_block) return null;
    if (context.flags.macro) return null;

    const block: Block = .of(unit, node);
    if (block.label != null) return null;
    if (!block.is_simple(unit)) return null;

    const held = block.sole(unit).?;

    assert(held.kind == .expression);

    if (unit.kind(held.node) == .expr_macro) return null;

    return .{ .expression = held.node };
}

fn guard_attempt(
    context: *const Context,
    shape: Shape,
    options: struct { node: u32, width: u32 },
) Stop!Attempt {
    assert(options.node < context.unit.nodes.len);
    assert(options.width <= std.math.maxInt(u32) / 2);
    assert(shape.valid());

    const left = shape.offset_left(options.width + 4) catch return .{ .text = null };
    const held = left.sub_width(5) catch return .{ .text = null };

    return .of(&context.expression(options.node, held));
}

fn is_jump(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    return switch (unit.kind(node)) {
        .expr_break, .expr_continue, .expr_return => true,
        else => false,
    };
}

pub fn rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_match);
    assert(shape.valid());

    const unit = context.unit;
    const config = context.config();
    const subject = unit.part(node).?;
    const open = unit.token_in(node, .brace_open).?;
    const wide = shape.with_width(context.budget(shape.used_width()));
    const held = try wide.offset_left(6);
    const text = try context.expression(subject, held);
    const broken = !is_single_line(text) or text.len + 2 > held.width;
    const breaks = broken and !line_last_extendable(text);
    const postfix = unit.raw[unit.previous(open).?] == .match_keyword;
    var attributes = unit.attributes_inner(open + 1);
    var start = unit.end_of(open);
    var before: []const u8 = "";

    if (attributes.next()) |first| {
        var last = first;

        for (0..unit.raw.len) |_| last = attributes.next() orelse break;

        start = unit.end_of(last.last);
        attributes = unit.attributes_inner(open + 1);

        const nested = shape.block_indent(context.tab());
        const inner = try attributes_rewrite(context, attributes, node, nested);

        before = try context.joined(&.{ try context.line(shape.indent.deeper(config)), inner });
    }

    if (unit.child_of(node, .arm) == null) {
        const gap = unit.slice(.{ .end = unit.offset_end(node) - 1, .start = start });
        const bare = before.len == 0 and is_blank(gap);
        if (!bare) return context.verbatim(unit.range(node));

        return context.joined(&.{ "match ", text, " {}" });
    }

    return context.joined(&.{
        if (postfix) "" else "match ",
        text,
        if (postfix) ".match" else "",
        if (breaks) try context.line(shape.indent) else " ",
        "{",
        before,
        try context.line(shape.indent.deeper(config)),
        try arms_rewrite(context, .{ .node = node, .start = start }, shape),
        try context.line(shape.indent),
        "}",
    });
}

fn shape_beside(shape: Shape, head: []const u8, taken: u32) ?Shape {
    assert(head.len > 0);
    assert(taken <= std.math.maxInt(u32) / 2);
    assert(shape.valid());

    const arrow_width: u32 = " => ".len;
    const width = extra_offset(head, shape) + arrow_width;
    const held = shape.offset_left_fit(width) orelse return null;

    return held.sub_width_fit(taken);
}

fn statement(context: *const Context, node: u32, shape: Shape) Stop!Attempt {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const attempt: Attempt = try .of(&context.expression_as(node, shape, false));
    const text = attempt.text orelse return attempt;
    const inner = std.mem.cutPrefix(u8, text, "{") orelse return attempt;
    const hollow = shape.width >= "{}".len and trim_start(inner).len == 1;

    return if (hollow) .{ .text = "{}" } else attempt;
}

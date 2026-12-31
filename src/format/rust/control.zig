const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Block = @import("block.zig").Block;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Statement = @import("block.zig").Statement;
const Stop = @import("engine.zig").Stop;
const Unit = @import("unit.zig").Unit;
const assignment = @import("assignment.zig");
const block_visited = @import("block.zig").visited;
const find_uncommented = @import("classes.zig").find_uncommented;
const is_single_line = @import("text.zig").is_single_line;
const label_text = @import("block.zig").label_text;
const line_last_extendable = @import("text.zig").line_last_extendable;
const line_last_width = @import("text.zig").line_last_width;
const predicate = @import("predicate.zig");
const statement_rewrite = @import("block.zig").statement_rewrite;
const whitespace_at = @import("text.zig").whitespace_at;
const width_unlimited = @import("shape.zig").width_unlimited;

const Condition = struct {
    text: []const u8,
    width: u32,
};

const Control = struct {
    awaited: ?u32,
    block: u32,
    choice: ?u32,
    condition: ?u32,
    connector: []const u8,
    first: u32,
    keyword: []const u8,
    label: ?u32,
    matcher: ?u32,
    nested: bool,
    node: u32,
    pattern: ?u32,
    single: bool,

    fn of(unit: *const Unit, node: u32, options: struct { nested: bool, single: bool }) Control {
        assert(node < unit.nodes.len);

        const kind = unit.kind(node);
        const label = unit.child_of(node, .label);
        const keyword = if (label) |held| unit.next(unit.last(held)) else unit.first(node);
        const block = unit.child_of(node, .block).?;

        assert(unit.raw[keyword].is_token());

        var control: Control = .{
            .awaited = null,
            .block = block,
            .choice = null,
            .condition = null,
            .connector = "",
            .first = keyword,
            .keyword = unit.token_text(keyword),
            .label = label,
            .matcher = null,
            .nested = options.nested,
            .node = node,
            .pattern = null,
            .single = options.single and kind == .expr_if,
        };

        switch (kind) {
            .expr_loop => {},
            .expr_for_loop => {
                const pattern = if (label) |held| unit.part_after(held) else unit.part(node);
                const follower = unit.next(keyword);

                if (unit.raw[follower] == .await_keyword) control.awaited = follower;

                control.connector = " in";
                control.pattern = pattern;
                control.condition = unit.part_after(pattern.?);
            },
            .expr_if, .expr_while => {
                const held = if (label) |at| unit.part_after(at) else unit.part(node);

                control.condition = held;
                if (kind == .expr_if) control.choice = unit.part_after(block);

                const matches = unit.kind(held.?) == .expr_let and !unit.has_attributes(held.?);

                if (matches) {
                    control.connector = " =";
                    control.matcher = unit.first(held.?);
                    control.pattern = unit.part(held.?);
                    control.condition = unit.part_last(held.?);
                }
            },
            else => unreachable,
        }

        return control;
    }

    fn after_condition(control: *const Control, unit: *const Unit) Range {
        const end = unit.offset_start(control.block);
        const subject = control.condition orelse return .{ .end = end, .start = end };

        return .{ .end = end, .start = unit.offset_end(subject) };
    }

    fn after_connector(control: *const Control, unit: *const Unit) u32 {
        const pattern = control.pattern.?;
        const connector = unit.next(unit.last(pattern));

        assert(unit.raw[connector] == .equal or unit.raw[connector] == .in_keyword);

        return unit.end_of(connector);
    }

    fn between(control: *const Control, unit: *const Unit) Range {
        const start = unit.end_of(control.awaited orelse control.first);

        const end = if (control.matcher) |matcher|
            unit.offset_of(matcher)
        else if (control.pattern) |pattern|
            unit.offset_start(pattern)
        else if (control.condition) |subject|
            unit.outer_start(subject)
        else
            unit.offset_start(control.block);

        assert(start <= end);

        return .{ .end = end, .start = start };
    }

    fn head(
        control: *const Control,
        context: *const Context,
        shape: Shape,
        offset: u32,
    ) Failure![]const u8 {
        assert(offset <= std.math.maxInt(u32) / 2);
        assert(shape.valid());

        const subject = control.condition orelse return "";
        const inner = try shape.offset_left(offset);

        if (control.pattern) |pattern| {
            const matcher: []const u8 = if (control.matcher == null) "" else "let ";
            const left = try inner.offset_left(@intCast(matcher.len));
            const held = try left.sub_width(@intCast(control.connector.len));
            const text = try context.pattern(pattern, held);
            const start = try context.joined(&.{ matcher, text, control.connector });
            const side: assignment.Side = .{ .node = subject };
            const unit = context.unit;

            return assignment.with_comments(context, start, &side, inner, .default, .{
                .extends = true,
                .range = .{
                    .end = unit.outer_start(subject),
                    .start = control.after_connector(unit),
                },
            });
        }

        const attempt: Attempt = try .of(&context.expression(subject, inner));

        if (attempt.text) |text| return text;
        if (std.mem.eql(u8, control.keyword, "if")) return error.Unfit;

        const nested = shape.block_indent(context.tab()).with_width_max(context.config());
        const text = try context.expression(subject, nested);

        return context.joined(&.{ try context.line(nested.indent), text });
    }

    fn keyword_text(
        control: *const Control,
        context: *const Context,
        shape: Shape,
    ) Failure![]const u8 {
        assert(control.keyword.len > 0);
        assert(shape.valid());

        const awaited = control.awaited orelse return control.keyword;
        const unit = context.unit;
        const gap: Range = .{ .end = unit.offset_of(awaited), .start = unit.end_of(control.first) };

        return context.combined(&.{
            .extends = true,
            .gap = unit.slice(gap),
            .next = unit.token_text(awaited),
            .previous = control.keyword,
            .shape = shape,
        });
    }

    fn rewrite_head(
        control: *const Control,
        context: *const Context,
        shape: Shape,
        separator: []const u8,
    ) Failure!Condition {
        assert(shape.valid());

        const unit = context.unit;
        const fresh = shape.with_width(context.budget(shape.used_width()));
        const inner = if (control.nested) try fresh.offset_left(7) else fresh;
        const label = label_text(context, control.label);
        const label_width: u32 = @intCast(label[0].len + label[1].len);
        const keyword = try control.keyword_text(context, shape);
        const keyword_width = line_last_width(keyword, context.tab());
        const offset = keyword_width + label_width + 1;
        const head_text = try control.head(context, inner, offset);
        const budget = context.budget(inner.used_width() + offset + 2);
        const single = is_single_line(head_text);

        const broken = (!single or head_text.len > budget) and
            (!line_last_extendable(head_text) or
                is_offset(head_text, shape.used_width()));

        if (control.single) {
            const attempt = try control.single_line(context, head_text, shape.width);

            if (attempt.text) |text| {
                if (text.len <= context.config().choice_width) return .{ .text = text, .width = 0 };
            }
        }

        const before = try comment_of(context, control.between(unit), shape);
        const after = try comment_of(context, control.after_condition(unit), shape);
        const joined = control.condition == null and before.len > 0;

        const gap: []const u8 = if (joined)
            ""
        else if (broken)
            separator
        else
            " ";

        const hollow = head_text.len == 0 or head_text[0] == '\n';
        const lead: []const u8 = if (hollow) "" else " ";

        const text = try context.joined(&.{
            label[0],
            label[1],
            keyword,
            if (before.len > 0) before else lead,
            head_text,
            if (after.len > 0) after else gap,
        });

        const width = if (single)
            label_width + keyword_width + @as(u32, @intCast(head_text.len)) + 2
        else
            line_last_width(head_text, context.tab());

        return .{ .text = text, .width = width };
    }

    fn single_line(
        control: *const Control,
        context: *const Context,
        head_text: []const u8,
        width: u32,
    ) Stop!Attempt {
        assert(head_text.len > 0);
        assert(width <= std.math.maxInt(u32) / 2);
        assert(control.single);

        const unit = context.unit;
        const choice = control.choice orelse return .{ .text = null };
        if (unit.kind(choice) != .expr_block) return .{ .text = null };
        if (!is_single_line(head_text)) return .{ .text = null };

        const block: Block = .{ .node = control.block };
        const other = Block.of(unit, choice).bare();
        if (!block.is_simple(unit)) return .{ .text = null };
        if (!other.is_simple(unit)) return .{ .text = null };

        const taken = head_text.len + control.keyword.len + "  {  } else {  }".len;
        if (taken > width) return .{ .text = null };

        const inner = width - @as(u32, @intCast(taken));

        const texts = try single_parts(
            context,
            &.{ block.sole(unit).?, other.sole(unit).? },
            inner,
        );

        const first = texts[0].text orelse return .{ .text = null };
        const second = texts[1].text orelse return .{ .text = null };

        const text = try context.joined(&.{
            control.keyword,
            " ",
            head_text,
            " { ",
            first,
            " } else { ",
            second,
            " }",
        });

        const fits = text.len <= width;

        return .{ .text = if (fits) text else null };
    }
};

fn choice_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const wide: Shape = .indented(shape.indent, context.config());

    if (context.kind(node) == .expr_if) return context.ask(.choice, node, wide, .none);

    return context.expression_as(node, wide.with_width(@min(1, wide.width)), false);
}

fn comment_of(context: *const Context, range: Range, shape: Shape) Stop![]const u8 {
    assert(range.end <= context.unit.source.len);
    assert(shape.valid());

    const attempt: Attempt = try .of(&context.missing(range, shape));
    const text = attempt.text orelse return "";
    if (text.len == 0) return "";

    const line = try context.line(shape.indent);

    return context.joined(&.{ line, text, line });
}

pub fn condition(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;

    if (unit.kind(node) == .expr_match) {
        return context.expression(unit.part(node).?, try shape.offset_left(8));
    }

    if (!predicate.is_control(unit, node)) return error.Unfit;

    const control: Control = .of(unit, node, .{ .nested = false, .single = true });
    const separator = try context.line(shape.indent.block_only());
    const held = try control.rewrite_head(context, shape, separator);

    return held.text;
}

fn is_offset(text: []const u8, column: u32) bool {
    assert(text.len <= std.math.maxInt(u32));

    var count: u32 = 0;
    const start = if (std.mem.findScalarLast(u8, text, '\n')) |at| at + 1 else 0;
    var at = start;

    for (start..text.len) |_| {
        const width = whitespace_at(text, at);
        if (width == 0) break;

        at += width;
        count += 1;
    }

    assert(count <= text.len);

    return count > column;
}

pub fn keyword_else(
    context: *const Context,
    range: Range,
    shape: Shape,
    broken: bool,
) Failure![]const u8 {
    assert(range.start < range.end);
    assert(shape.valid());

    const unit = context.unit;
    const text = unit.slice(range);
    const at = find_uncommented(&.{ .needle = "else", .text = text }).?;
    const start = range.start + @as(u32, @intCast(at));
    const before = try comment_of(context, .{ .end = start, .start = range.start }, shape);
    const after = try comment_of(context, .{ .end = range.end, .start = start + 4 }, shape);
    const gap = if (broken) try context.line(shape.indent) else " ";

    return context.joined(&.{
        if (before.len > 0) before else gap,
        "else",
        if (after.len > 0) after else " ",
    });
}

pub fn rewrite(
    context: *const Context,
    node: u32,
    shape: Shape,
    options: struct { nested: bool, single: bool },
) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;

    const control: Control = .of(unit, node, .{
        .nested = options.nested,
        .single = options.single,
    });

    const line = try context.line(shape.indent);
    const held = try control.rewrite_head(context, shape, line);
    if (held.width == 0) return held.text;

    const inner = unit.kind(node) != .expr_if;

    const block: Block = .{
        .node = control.block,
        .owner = if (inner) node else null,
    };

    const narrow = control.choice != null or control.nested;
    const rest = shape.width -| held.width;
    const block_shape = shape.with_width(if (narrow) @min(1, rest) else rest);

    const body = block_visited(
        context,
        &block,
        "",
        block_shape,
        control.choice != null,
    ) catch |failure| switch (failure) {
        error.Pending => {
            if (control.choice) |choice| _ = try choice_rewrite(context, choice, shape);

            return error.Pending;
        },
        error.Exhausted, error.Unfit => |other| return other,
    };

    const choice = control.choice orelse return context.joined(&.{ held.text, body });
    const text = try choice_rewrite(context, choice, shape);

    const keyword = try keyword_else(
        context,
        .{ .end = unit.offset_start(choice), .start = unit.offset_end(control.block) },
        .indented(shape.indent, context.config()),
        false,
    );

    return context.joined(&.{ held.text, body, keyword, text });
}

fn single_parts(
    context: *const Context,
    statements: *const [2]Statement,
    width: u32,
) Stop![2]Attempt {
    const none: [2]Attempt = .{ .{ .text = null }, .{ .text = null } };

    assert(width < width_unlimited);

    const first: Attempt = try .of(
        &statement_rewrite(context, &statements[0], true, .legacy(width, .empty)),
    );

    const held = first.text orelse return none;
    if (held.len > width) return none;

    const rest = width - @as(u32, @intCast(held.len));

    const second: Attempt = try .of(
        &statement_rewrite(context, &statements[1], true, .legacy(rest, .empty)),
    );

    const text = second.text orelse return none;
    if (!is_single_line(held)) return none;
    if (!is_single_line(text)) return none;

    return .{ first, second };
}

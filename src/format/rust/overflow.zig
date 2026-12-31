const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Item = @import("list.zig").Item;
const Meta = @import("attribute.zig").Meta;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Stop = @import("engine.zig").Stop;
const Tactic = @import("list.zig").Tactic;
const Trailing = @import("list.zig").Trailing;
const closure = @import("closure.zig");
const control = @import("control.zig");
const extra_offset = @import("text.zig").extra_offset;
const gaps_fill = @import("list.zig").gaps_fill;
const has_attributes_any = @import("attribute.zig").has_attributes_any;
const is_single_line = @import("text.zig").is_single_line;
const line_first = @import("text.zig").line_first;
const line_first_width = @import("text.zig").line_first_width;
const line_last_width = @import("text.zig").line_last_width;
const meta_at = @import("attribute.zig").meta_at;
const newline_count = @import("text.zig").newline_count;
const predicate = @import("predicate.zig");
const separator_comma = @import("list.zig").separator_comma;
const tactic_of = @import("list.zig").tactic_of;

pub const Call = struct {
    close: []const u8 = ")",
    forced: ?Trailing = null,
    name: []const u8,
    open: []const u8 = "(",
    range: Range,
    shape: Shape,
    terminator: ?[]const u8 = null,
    width_max: u32,
};

const Overflow = struct {
    call: *const Call,
    context: *const Context,
    items: []Item,
    nested: Shape,
    single: Shape,
    width: u32,

    fn init(context: *const Context, items: []Item, call: *const Call) Overflow {
        assert(call.shape.valid());
        assert(call.range.start <= call.range.end);

        const shape = call.shape;
        const used = extra_offset(call.name, shape) + 2;
        const name_width = line_last_width(call.name, context.tab());

        const single: Shape = blk: {
            const left = shape.offset_left(name_width + 1) catch break :blk shape.with_width(0);

            break :blk left.sub_width(1) catch shape.with_width(0);
        };

        const wide = shape.block().block_indent(context.tab()).with_width_max(context.config());

        return .{
            .call = call,
            .context = context,
            .items = items,
            .nested = wide.sub_width_most(1),
            .single = single,
            .width = shape.width -| used,
        };
    }

    fn assembled(overflow: *const Overflow, text: []const u8, extends: bool) Failure![]const u8 {
        assert(text.len <= std.math.maxInt(u32));

        const call = overflow.call;
        const context = overflow.context;
        const width = call.shape.width -| line_last_width(call.name, context.tab());
        const taken = if (text.len == 0) 2 else line_first_width(text) + 1;

        assert(overflow.nested.valid());

        const beside = extends and taken <= width;
        if (beside) return context.joined(&.{ call.name, call.open, text, call.close });

        const line = try context.line(call.shape.block().indent);

        if (text.len == 0) return context.joined(&.{ call.name, call.open, line, call.close });

        return context.joined(&.{
            call.name,
            call.open,
            try context.line(overflow.nested.indent),
            text,
            line,
            call.close,
        });
    }

    fn attempt_last(overflow: *const Overflow, combined: bool) Stop!Attempt {
        const items = overflow.items;
        const last = &items[items.len - 1];
        const shape = overflow.shape_last() orelse return .{ .text = null };
        var held = item_context(overflow.context, last);

        assert(shape.valid());

        if (is_expression(last)) {
            const chained = !combined and predicate.is_method_call(held.unit, last.node);

            if (chained) held.flags.one_line_chain = true;
        }

        const attempt = try overflow.rewrite_last(&held, last, shape);
        const text = attempt.text orelse return attempt;

        last.text = line_first(text);

        return attempt;
    }

    fn fill(overflow: *const Overflow) Failure!void {
        const items = overflow.items;
        const terminator = overflow.call.terminator orelse overflow.call.close;

        assert(terminator.len > 0);

        var pending = false;

        for (items, 0..) |*item, index| {
            item.text = null;

            if (index + 1 == items.len) break;

            const attempt = rewrite_item(overflow.context, item, overflow.nested) catch |failure| {
                switch (failure) {
                    error.Exhausted => return error.Exhausted,
                    error.Pending => pending = true,
                }

                continue;
            };

            item.text = attempt.text;
        }

        if (pending) return error.Pending;

        try gaps_fill(items, &.{
            .arena = &overflow.context.engine.arena,
            .end = overflow.call.range.end,
            .source = overflow.context.unit.source,
            .start = overflow.call.range.start,
            .terminator = terminator,
        });
    }

    fn has_closures(overflow: *const Overflow) bool {
        var count: u32 = 0;

        for (overflow.items) |*item| {
            if (!is_expression(item)) continue;

            const unit = item_context(overflow.context, item).unit;

            count += @intFromBool(unit.kind(item.node) == .expr_closure);
        }

        assert(count <= overflow.items.len);

        return count > 1;
    }

    fn is_combined(overflow: *const Overflow) bool {
        assert(overflow.items.len > 0);

        if (overflow.items.len > 1) return false;
        if (overflow.call.name.len >= overflow.context.tab()) return false;

        const item = &overflow.items[0];
        if (!is_expression(item)) return false;

        return !has_attributes_any(item_context(overflow.context, item).unit, item.node);
    }

    fn is_overflowable(overflow: *const Overflow) bool {
        const items = overflow.items;

        assert(items.len > 0);

        const last = &items[items.len - 1];
        const sole = items.len == 1;
        const unit = item_context(overflow.context, last).unit;

        return switch (last.kind) {
            .argument,
            .macro_expression,
            => predicate.overflows(unit, last.node, sole),
            .macro_item => sole,
            .macro_type, .type => predicate.overflows_type(unit, last.node, sole),
            .meta => sole and meta_kind(overflow.context, last) != .literal,
            .pattern_field => predicate.overflows_pattern(unit, last.node, sole),
            .capture,
            .expression,
            .field,
            .generic,
            .macro_keyword,
            .macro_pattern,
            .none,
            .pattern,
            => false,
        };
    }

    fn limited(overflow: *const Overflow) Tactic {
        assert(overflow.call.width_max > 0);

        return tactic_of(overflow.items, .{ .limited = overflow.call.width_max }, .{
            .separator_width = separator_comma,
            .width = overflow.width,
        });
    }

    fn rewrite_last(
        overflow: *const Overflow,
        context: *const Context,
        last: *const Item,
        shape: Shape,
    ) Stop!Attempt {
        assert(shape.valid());

        if (last.kind != .argument) return rewrite_within(context, last, shape);

        const kind = context.unit.kind(last.node);

        if (kind == .expr_closure) {
            if (overflow.has_closures()) return .{ .text = null };

            return .of(&closure.rewrite_last(context, last.node, shape));
        }

        const controlled = kind == .expr_match or predicate.is_control(context.unit, last.node);

        if (controlled) {
            const condition: Attempt = try .of(&control.condition(context, last.node, shape));

            if (condition.text) |text| {
                if (!is_single_line(text)) return .{ .text = null };
            }
        }

        return rewrite_within(context, last, shape);
    }

    fn settled_last(
        overflow: *const Overflow,
        last: *const Item,
        text: []const u8,
    ) Failure![]const u8 {
        assert(last.text != null);

        if (overflow.items.len > 1) return text;
        if (newline_count(text) != 1) return text;

        const attempt = try rewrite_item(overflow.context, last, overflow.nested);
        const nested = attempt.text orelse return text;

        return if (is_single_line(nested)) nested else text;
    }

    fn shape_last(overflow: *const Overflow) ?Shape {
        const items = overflow.items;
        const last = &items[items.len - 1];
        const held = item_context(overflow.context, last);
        const nested = is_expression(last) and predicate.is_nested_call(held.unit, last.node);
        const sole = items.len == 1 and !nested;
        if (sole) return overflow.single;

        var offset: u64 = 0;

        for (items[0 .. items.len - 1]) |*item| offset += item.inner().len + 2;

        const width = @min(overflow.call.width_max, overflow.single.width);
        if (offset > width) return null;

        return overflow.single.with_width(width).offset_left_fit(@intCast(offset));
    }

    fn tactic(overflow: *const Overflow) Failure!Tactic {
        const items = overflow.items;
        if (items.len == 0) return overflow.limited();

        const last = &items[items.len - 1];
        const combined = overflow.is_combined();
        const overflows = combined or overflow.is_overflowable();

        assert(last.text == null);

        const attempt: Attempt = if (overflows)
            try overflow.attempt_last(combined)
        else
            .{ .text = null };

        if (attempt.text) |text| {
            const held = overflow.limited();

            if (held == .horizontal) {
                last.text = try overflow.settled_last(last, text);

                return held;
            }
        }

        const nested = try rewrite_item(overflow.context, last, overflow.nested);

        last.text = nested.text;

        const sole = items.len == 1 and
            overflow.width != 0 and
            !last.has_comment() and
            is_single_line(last.inner()) and
            last.total_width() <= overflow.width;

        if (sole) return .horizontal;

        const found = overflow.limited();
        if (found != .vertical) return found;

        return overflow.vertical();
    }

    fn vertical(overflow: *const Overflow) Tactic {
        const items = overflow.items;

        assert(items.len > 0);

        const before = special_of(overflow.call.name, items[0].kind) orelse {
            const short = is_every_simple(overflow.context, items) and
                has_only_short(items);

            return if (short) .mixed else .vertical;
        };

        if (items.len <= before) return .vertical;
        if (!is_every_simple(overflow.context, items[0..before])) return .vertical;
        if (!is_every_simple(overflow.context, items[before + 1 ..])) return .vertical;

        const width = overflow.nested.width;

        const head = tactic_of(items[0..before], .horizontal_vertical, .{
            .separator_width = separator_comma,
            .width = width,
        });

        const tail = tactic_of(items[before + 1 ..], .horizontal_vertical, .{
            .separator_width = separator_comma,
            .width = width,
        });

        const single = head == .horizontal and tail == .horizontal;

        return if (single) .{ .special = before } else .vertical;
    }
};

const Special = struct {
    before: u32,
    name: []const u8,
};

const short_width_max: u32 = 10;

const specials = [_]Special{
    .{ .before = 0, .name = "eprint!" },
    .{ .before = 0, .name = "eprintln!" },
    .{ .before = 0, .name = "format!" },
    .{ .before = 0, .name = "format_args!" },
    .{ .before = 0, .name = "print!" },
    .{ .before = 0, .name = "println!" },
    .{ .before = 0, .name = "panic!" },
    .{ .before = 0, .name = "unreachable!" },
    .{ .before = 0, .name = "debug!" },
    .{ .before = 0, .name = "error!" },
    .{ .before = 0, .name = "info!" },
    .{ .before = 0, .name = "warn!" },
    .{ .before = 0, .name = "trace!" },
    .{ .before = 1, .name = "assert!" },
    .{ .before = 1, .name = "debug_assert!" },
    .{ .before = 1, .name = "write!" },
    .{ .before = 1, .name = "writeln!" },
    .{ .before = 2, .name = "assert_eq!" },
    .{ .before = 2, .name = "assert_ne!" },
    .{ .before = 2, .name = "debug_assert_eq!" },
    .{ .before = 2, .name = "debug_assert_ne!" },
};

fn has_only_short(items: []const Item) bool {
    return for (items) |*item| {
        if (item.inner().len > short_width_max) break false;
    } else true;
}

fn is_every_simple(context: *const Context, items: []const Item) bool {
    return for (items) |*item| {
        const simple = switch (item.kind) {
            .argument,
            .macro_expression,
            => predicate.is_simple(item_context(context, item).unit, item.node),
            .macro_keyword => true,
            .meta => switch (meta_kind(context, item)) {
                .literal, .word => true,
                .list, .value => false,
            },
            .capture,
            .expression,
            .field,
            .generic,
            .macro_item,
            .macro_pattern,
            .macro_type,
            .none,
            .pattern,
            .pattern_field,
            .type,
            => false,
        };

        if (!simple) break false;
    } else true;
}

fn is_expression(item: *const Item) bool {
    return item.kind == .argument or item.kind == .macro_expression;
}

pub fn item_context(context: *const Context, item: *const Item) Context {
    if (item.unit == context.index) return context.*;

    assert(item.unit < context.engine.units.count());

    var held = context.*;

    held.index = item.unit;
    held.unit = &context.engine.units.slice()[item.unit];

    return held;
}

fn meta_kind(context: *const Context, item: *const Item) Meta.Kind {
    assert(item.kind == .meta);

    const unit = item_context(context, item).unit;

    return meta_at(unit, .{ .end = @intCast(unit.raw.len), .position = item.node }).?.kind;
}

pub fn rewrite(context: *const Context, items: []Item, call: *const Call) Failure![]const u8 {
    assert(items.len <= std.math.maxInt(u32));
    assert(call.shape.valid());

    const overflow: Overflow = .init(context, items, call);

    try overflow.fill();

    const tactic = try overflow.tactic();

    const text = try context.listed(items, &.{
        .ends_with_newline = tactic == .vertical or tactic == .mixed,
        .shape = overflow.nested,
        .tactic = tactic,
        .trailing = call.forced orelse .vertical,
    });

    return overflow.assembled(text, tactic == .horizontal);
}

fn rewrite_item(context: *const Context, item: *const Item, shape: Shape) Stop!Attempt {
    assert(shape.valid());

    const held = item_context(context, item);

    return rewrite_within(&held, item, shape);
}

fn rewrite_within(context: *const Context, item: *const Item, shape: Shape) Stop!Attempt {
    assert(shape.valid());

    return .of(&(switch (item.kind) {
        .argument,
        .expression,
        .macro_expression,
        => context.expression(item.node, shape),
        .capture, .macro_keyword, .none => context.unit.slice(item.range),
        .field => context.ask(.field, item.node, shape, .none),
        .generic => context.ask(.generic, item.node, shape, .none),
        .macro_item => context.visiting().ask(.visit, item.node, shape, .{ .value = 1 }),
        .macro_pattern, .pattern, .pattern_field => context.pattern(item.node, shape),
        .macro_type, .type => context.type_of(item.node, shape),
        .meta => context.ask(.meta, item.node, shape, .none),
    }));
}

fn special_of(name: []const u8, kind: Item.Kind) ?u32 {
    return switch (kind) {
        .macro_expression, .macro_item, .macro_keyword, .macro_pattern, .macro_type => {
            return for (specials) |special| {
                if (std.mem.eql(u8, special.name, name)) break special.before;
            } else null;
        },
        .meta => if (std.mem.eql(u8, name, "fail")) 0 else null,
        else => null,
    };
}

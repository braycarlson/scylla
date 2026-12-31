const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Break = @import("text.zig").Break;
const Builder = @import("text.zig").Builder;
const Combine = @import("comment.zig").Combine;
const Commenter = @import("comment.zig").Commenter;
const Config = @import("shape.zig").Config;
const Engine = @import("engine.zig").Engine;
const Failure = @import("engine.zig").Failure;
const Flags = @import("engine.zig").Flags;
const Indent = @import("shape.zig").Indent;
const Item = @import("list.zig").Item;
const Kind = @import("unit.zig").Kind;
const Layout = @import("list.zig").Layout;
const Query = @import("engine.zig").Query;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Task = @import("engine.zig").Task;
const Unit = @import("unit.zig").Unit;
const comments_changed = @import("classes.zig").comments_changed;
const comments_resized = @import("classes.zig").comments_resized;
const fits = @import("classes.zig").fits;
const is_single_line = @import("text.zig").is_single_line;
const list = @import("list.zig");
const literal = @import("literal.zig");

pub const Extra = struct {
    choice: bool = false,
    last: bool = false,
    subexpression: bool = false,
    value: u32 = 0,

    pub const none: Extra = .{};
};

pub const Context = struct {
    engine: *Engine,
    flags: Flags,
    index: u32,
    unit: *Unit,

    pub fn of(engine: *Engine, query: *const Query) Context {
        assert(query.unit < engine.units.count());
        assert(query.shape.valid());

        return .{
            .engine = engine,
            .flags = .{
                .definition = query.flags.definition,
                .macro = query.flags.macro,
                .one_line_chain = query.flags.one_line_chain,
                .recovers = query.flags.recovers or query.task == .expression,
            },
            .index = query.unit,
            .unit = &engine.units.slice()[query.unit],
        };
    }

    pub fn ask(
        context: *const Context,
        task: Task,
        node: u32,
        shape: Shape,
        extra: Extra,
    ) Failure![]const u8 {
        assert(shape.valid());

        var flags = context.flags;

        flags.choice = extra.choice;
        flags.last = extra.last;
        flags.subexpression = extra.subexpression;

        return context.engine.ask(&.{
            .flags = flags,
            .node = node,
            .shape = shape,
            .task = task,
            .unit = context.index,
            .value = extra.value,
        });
    }

    pub fn attempt(
        context: *const Context,
        task: Task,
        node: u32,
        shape: Shape,
        extra: Extra,
    ) error{ Exhausted, Pending }!Attempt {
        assert(shape.valid());

        return .of(&context.ask(task, node, shape, extra));
    }

    pub fn block(
        context: *const Context,
        node: u32,
        shape: Shape,
        extra: Extra,
    ) Failure![]const u8 {
        assert(shape.valid());

        const bare = context.visiting();

        return bare.ask(.block, node, .{ .indent = shape.indent, .offset = 0, .width = 0 }, extra);
    }

    pub fn budget(context: *const Context, used: u32) u32 {
        const held = context.config().width_max -| used;

        assert(held <= context.config().width_max);

        return held;
    }

    pub fn builder(context: *const Context) Builder {
        assert(context.unit.source.len <= std.math.maxInt(u32));

        return context.engine.arena.builder();
    }

    pub fn combined(context: *const Context, combine: *const Combine) Failure![]const u8 {
        assert(combine.shape.valid());

        return context.commenter().combined(combine);
    }

    pub fn commenter(context: *const Context) Commenter {
        assert(context.unit.config.valid());

        return .{ .arena = &context.engine.arena, .config = &context.unit.config };
    }

    pub fn config(context: *const Context) *const Config {
        assert(context.unit.config.valid());

        return &context.unit.config;
    }

    pub fn copied(context: *const Context, held: []const u8, indent: Indent) Failure![]const u8 {
        assert(held.len <= std.math.maxInt(u32));
        assert(indent.valid());

        const drifts = context.unit.definition and !is_single_line(held);
        const comment = std.mem.startsWith(u8, held, "/");
        if (!drifts) return held;
        if (!comment) return held;

        return context.commenter().rewritten(held, &.{ .doc = false, .indent = indent });
    }

    pub fn entered(context: *const Context) Context {
        var held = context.*;

        held.flags.macro = true;

        assert(held.flags.macro);

        return held;
    }

    pub fn expression(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
        assert(node < context.unit.nodes.len);
        assert(shape.valid());

        return context.expression_as(node, shape, true);
    }

    pub fn expression_as(
        context: *const Context,
        node: u32,
        shape: Shape,
        subexpression: bool,
    ) Failure![]const u8 {
        assert(node < context.unit.nodes.len);
        assert(shape.valid());

        if (literal.is_leaf(context, node)) return literal.rewrite(context, node, shape);

        return context.ask(.expression, node, shape, .{ .subexpression = subexpression });
    }

    pub fn fit(context: *const Context, held: []const u8, shape: Shape) Failure![]const u8 {
        assert(held.len <= std.math.maxInt(u32));
        assert(shape.valid());

        return if (context.is_fit(held, shape)) held else error.Unfit;
    }

    pub fn indented(context: *const Context, indent: Indent) error{Exhausted}![]const u8 {
        assert(indent.valid());

        if (!context.config().hard_tabs) {
            const width = indent.width();
            if (width < line_spaces.len) return line_spaces[1..][0..width];
        }

        var out = context.builder();

        try out.push_indent(context.config(), indent);

        return out.done();
    }

    pub fn is_fit(context: *const Context, held: []const u8, shape: Shape) bool {
        assert(held.len <= std.math.maxInt(u32));
        assert(shape.valid());

        return fits(held, &.{
            .width_max = context.config().width_max,
            .shape = shape,
            .tab_spaces = context.config().tab_spaces,
        });
    }

    pub fn items_from(context: *const Context, mark: u32) []Item {
        const items = &context.engine.items;

        assert(mark <= items.count());

        return items.slice()[mark..];
    }

    pub fn items_mark(context: *const Context) u32 {
        const held = context.engine.items.count();

        assert(held <= context.engine.items.capacity());

        return held;
    }

    pub fn items_push(context: *const Context, item: Item) Failure!void {
        assert(item.range.start <= item.range.end);

        context.engine.items.pushed(item) catch return error.Unfit;
    }

    pub fn items_release(context: *const Context, mark: u32) void {
        assert(mark <= context.engine.items.count());

        context.engine.items.truncate(mark);
    }

    pub fn joined(
        context: *const Context,
        parts: []const []const u8,
    ) error{Exhausted}![]const u8 {
        assert(parts.len > 0);

        return context.engine.arena.joined(parts);
    }

    pub fn kept(context: *const Context, held: []const u8, range: Range) []const u8 {
        assert(held.len <= std.math.maxInt(u32));
        assert(range.start <= range.end);

        if (!context.unit.comment_in(range)) return held;

        const source = context.unit.slice(range);
        if (std.mem.eql(u8, source, held)) return held;
        if (!comments_changed(&.{ .after = held, .before = source })) return held;

        context.refused();

        return source;
    }

    pub fn kind(context: *const Context, node: u32) Kind {
        assert(node < context.unit.nodes.len);

        const held = context.unit.kind(node);

        assert(held.is_node());

        return held;
    }

    pub fn line(context: *const Context, indent: Indent) error{Exhausted}![]const u8 {
        assert(indent.valid());

        if (!context.config().hard_tabs) {
            const width = indent.width();
            if (width < line_spaces.len) return line_spaces[0 .. width + 1];
        }

        var out = context.builder();

        try out.push_line(context.config(), indent);

        return out.done();
    }

    pub fn lines_kept(
        context: *const Context,
        held: []const u8,
        line_break: Break,
    ) error{Exhausted}![]const u8 {
        assert(held.len <= std.math.maxInt(u32));

        const settled = !context.unit.definition or is_single_line(held);
        if (settled) return held;

        var from: usize = 0;
        var out = context.builder();

        for (0..held.len) |_| {
            const at = std.mem.findScalarPos(u8, held, from, '\n') orelse break;

            try out.push_all(&.{ held[from..at], line_break.text() });
            from = at + 1;
        }

        try out.push(held[from..]);

        return out.done();
    }

    pub fn listed(
        context: *const Context,
        items: []Item,
        layout: *const Layout,
    ) Failure![]const u8 {
        assert(items.len <= std.math.maxInt(u32));
        assert(layout.shape.valid());

        const held = context.commenter();

        return list.written(&held, items, layout);
    }

    pub fn missing(context: *const Context, range: Range, shape: Shape) Failure![]const u8 {
        assert(range.end <= context.unit.source.len);
        assert(shape.valid());

        if (range.start >= range.end) return "";

        return context.commenter().missing(context.unit.slice(range), shape.indent);
    }

    pub fn pattern(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
        assert(shape.valid());

        return context.ask(.pattern, node, shape, .none);
    }

    pub fn recovered(
        context: *const Context,
        range: Range,
        shape: Shape,
        used_width: u32,
    ) Failure![]const u8 {
        assert(range.end <= context.unit.source.len);
        assert(shape.valid());
        assert(used_width <= std.math.maxInt(u32) / 2);

        if (range.start >= range.end) return "";

        return context.commenter().recovered(context.unit.slice(range), shape, used_width);
    }

    pub fn refused(context: *const Context) void {
        const units = context.engine.units.slice();
        var index = context.index;

        assert(index < units.len);

        for (0..units.len) |_| {
            units[index].failed = true;
            index = (units[index].origin orelse break).unit;
        }
    }

    pub fn spared(
        context: *const Context,
        held: []const u8,
        range: Range,
    ) error{Exhausted}![]const u8 {
        assert(held.len <= std.math.maxInt(u32));
        assert(range.start <= range.end);

        if (context.flags.recovers) return held;
        if (!context.unit.comment_in(range)) return held;

        if (!comments_resized(&.{ .after = held, .before = context.unit.slice(range) })) {
            return held;
        }

        return context.verbatim(range);
    }

    pub fn tab(context: *const Context) u32 {
        const held = context.config().tab_spaces;

        assert(held > 0);

        return held;
    }

    pub fn text(context: *const Context, node: u32) []const u8 {
        assert(node < context.unit.nodes.len);

        return context.unit.text(node);
    }

    pub fn type_of(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
        assert(shape.valid());

        return context.ask(.type, node, shape, .none);
    }

    pub fn unnested(context: *const Context) Context {
        var held = context.*;

        held.flags.macro = false;
        held.flags.one_line_chain = false;

        assert(!held.flags.macro);

        return held;
    }

    pub fn verbatim(context: *const Context, range: Range) error{Exhausted}![]const u8 {
        assert(range.start <= range.end);

        return context.lines_kept(context.unit.slice(range), .written);
    }

    pub fn visiting(context: *const Context) Context {
        var held = context.unnested();

        held.flags.definition = false;

        assert(!held.flags.definition);

        return held;
    }

    pub fn wrapped(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
        assert(shape.valid());

        const bare = context.visiting();

        return bare.ask(
            .closure_body,
            node,
            .{
                .indent = shape.indent,
                .offset = 0,
                .width = 0,
            },
            .none,
        );
    }
};

const line_spaces = "\n" ++ @as([512]u8, @splat(' '));

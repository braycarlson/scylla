const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Context = @import("context.zig").Context;
const Engine = @import("engine.zig").Engine;
const Failure = @import("engine.zig").Failure;
const Item = @import("list.zig").Item;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Unit = @import("unit.zig").Unit;
const attached = @import("attribute.zig").attached;
const gaps_fill = @import("list.zig").gaps_fill;
const is_single_line = @import("text.zig").is_single_line;
const separator_comma = @import("list.zig").separator_comma;
const tactic_of = @import("list.zig").tactic_of;
const version_order = @import("version_order.zig").version_order;
const visibility = @import("header.zig").visibility;

pub const List = struct {
    count: u32,
    first: u32,
    node: u32,
    owner: ?u32 = null,
    shape: ?Shape = null,
    text: ?[]const u8 = null,
};

pub const Segment = struct {
    alias: ?[]const u8 = null,
    kind: Segment.Kind,
    list: u32 = 0,
    name: []const u8,

    pub const Kind = enum(u8) { self, super, crate, ident, glob, list };

    fn width(segment: *const Segment) u32 {
        const alias_width = if (segment.alias) |alias| separator_alias.len + alias.len else 0;
        const held: u32 = @intCast(segment.name.len + alias_width);

        assert(held >= alias_width);

        return held;
    }
};

pub const Use = struct {
    container: ?u32,
    count: u32,
    first: u32,
    item: Item,

    fn less(engine: *const Engine, left: Use, right: Use) bool {
        return compared(engine, .{ .left = &left, .right = &right }, false) == .lt;
    }
};

const Atom = struct {
    alias: []const u8 = "",
    name: []const u8 = "",
    rank: Rank,

    const Rank = enum(u8) { list_end, path_end, self, super, crate, ident, glob, list };

    fn compared(
        pair: struct { left: *const Atom, right: *const Atom },
        exact: bool,
    ) std.math.Order {
        const ranks = std.math.order(@backingInt(pair.left.rank), @backingInt(pair.right.rank));
        if (ranks != .eq) return ranks;

        if (exact) {
            if (!std.mem.eql(u8, pair.left.name, pair.right.name)) return .lt;

            return if (std.mem.eql(u8, pair.left.alias, pair.right.alias)) .eq else .lt;
        }

        if (pair.left.rank != .ident) return .eq;

        return version_order(&.{
            .left = unprefixed(pair.left.name),
            .right = unprefixed(pair.right.name),
        });
    }
};

const Cursor = struct {
    at: u32 = 0,
    depth: u32 = 0,
    engine: *const Engine,
    segment: u32 = 0,
    state: State = .path,
    use: Use,

    const State = enum { done, element, path };

    fn init(engine: *const Engine, use: *const Use) Cursor {
        assert(use.first + use.count <= engine.segments.count());

        return .{ .engine = engine, .use = use.* };
    }

    fn next(cursor: *Cursor) ?Atom {
        assert(cursor.segment <= cursor.use.count);

        return switch (cursor.state) {
            .done => null,
            .element => cursor.next_element(),
            .path => cursor.next_segment(),
        };
    }

    fn next_element(cursor: *Cursor) Atom {
        const list = cursor.engine.lists.get(cursor.use.container.?);

        assert(cursor.depth > 0);

        if (cursor.at < list.first + list.count) {
            cursor.use = cursor.engine.uses.get(cursor.at);
            cursor.at += 1;
            cursor.segment = 0;
            cursor.state = .path;

            return cursor.next_segment();
        }

        cursor.depth -= 1;

        if (cursor.depth == 0) {
            cursor.state = .done;
        } else {
            cursor.at = list.owner.? + 1;
            cursor.use = cursor.engine.uses.get(list.owner.?);
            cursor.segment = cursor.use.count;
        }

        return .{ .rank = .list_end };
    }

    fn next_segment(cursor: *Cursor) Atom {
        const use = &cursor.use;

        assert(cursor.state == .path);

        if (cursor.segment == use.count) {
            cursor.state = if (cursor.depth == 0) .done else .element;

            return .{ .rank = .path_end };
        }

        const segment = cursor.engine.segments.get(use.first + cursor.segment);

        cursor.segment += 1;

        if (segment.kind == .list) {
            const list = cursor.engine.lists.get(segment.list);

            cursor.at = list.first;
            cursor.depth += 1;
            cursor.state = .element;
            cursor.use = .{ .container = segment.list, .count = 0, .first = 0, .item = use.item };
            cursor.segment = 0;

            return .{ .rank = .list };
        }

        return .{
            .alias = segment.alias orelse "",
            .name = segment.name,
            .rank = switch (segment.kind) {
                .crate => .crate,
                .glob => .glob,
                .ident => .ident,
                .list => .list,
                .self => .self,
                .super => .super,
            },
        };
    }
};

const Path = struct {
    context: *const Context,
    first: u32,
    raw: bool,

    fn finish(path: *const Path, options: struct { attributed: bool, visible: bool }) Failure!void {
        const segments = &path.context.engine.segments;
        if (path.raw) return;

        const held = segments.slice()[path.first..];

        assert(held.len > 0);

        const last = held[held.len - 1];
        const before: ?*Segment = if (held.len > 1) &held[held.len - 2] else null;
        const listed = last.kind == .list and !options.attributed;

        if (listed) {
            const list = path.context.engine.lists.get(last.list);
            if (list.count == 0) segments.truncate(path.first);

            return;
        }

        if (last.kind != .self) return;

        const previous = before orelse {
            const lone = options.visible and !options.attributed and last.alias == null;
            if (lone) segments.truncate(path.first);

            return;
        };

        if (last.alias == null) {
            if (previous.kind != .self) segments.truncate(segments.count() - 1);

            return;
        }

        const renamed = previous.kind == .ident and previous.alias == null;
        if (!renamed) return;

        previous.alias = last.alias;
        segments.truncate(segments.count() - 1);
    }

    fn push(path: *const Path, segment: *const Segment) Failure!void {
        assert(segment.name.len <= std.math.maxInt(u32));
        assert(path.first <= path.context.engine.segments.count());

        path.context.engine.segments.pushed(segment.*) catch return error.Exhausted;
    }

    fn push_last(path: *const Path, node: u32, naming: *const Naming) Failure!void {
        assert(node < path.context.unit.nodes.len);
        assert(naming.alias == null or naming.alias.?.len > 0);

        if (!naming.global) return path.push_name(node, naming);

        const unit = path.context.unit;
        const open = unit.previous(unit.first(node)).?;

        assert(unit.raw[open] == .colon_colon);

        try path.push(&.{
            .alias = naming.alias,
            .kind = .ident,
            .name = unit.slice(.{ .end = unit.offset_end(node), .start = unit.offset_of(open) }),
        });
    }

    fn push_name(path: *const Path, node: u32, naming: *const Naming) Failure!void {
        assert(node < path.context.unit.nodes.len);
        assert(naming.alias == null or naming.alias.?.len > 0);

        const context = path.context;
        const text = context.text(node);

        assert(text.len > 0);

        const kind: Segment.Kind = if (std.mem.eql(u8, text, "self"))
            .self
        else if (std.mem.eql(u8, text, "super"))
            .super
        else if (std.mem.eql(u8, text, "crate"))
            .crate
        else
            .ident;

        const prefixed = naming.global and kind == .ident;

        try path.push(&.{
            .alias = naming.alias,
            .kind = kind,
            .name = if (prefixed) try context.joined(&.{ "::", text }) else text,
        });
    }

    fn walk(path: *const Path, node: u32) Failure!void {
        assert(node < path.context.unit.nodes.len);

        const context = path.context;
        const unit = context.unit;
        var at = node;
        var global = is_global(unit, node);

        for (0..unit.nodes.len) |_| {
            const child = unit.part(at);

            switch (unit.kind(at)) {
                .use_path => {
                    try path.push_name(child.?, &.{ .global = global });
                    global = false;
                    at = unit.part_after(child.?).?;
                    continue;
                },
                .use_glob => {
                    if (global) try path.push(&.{ .kind = .ident, .name = "" });

                    return path.push(&.{ .kind = .glob, .name = "*" });
                },
                .use_group => {
                    if (global) try path.push(&.{ .kind = .ident, .name = "" });

                    if (list_at(context.engine, at)) |list| {
                        return path.push(&.{ .kind = .list, .list = list, .name = "" });
                    }

                    at = child.?;
                    global = is_global(unit, at);
                    continue;
                },
                .use_name => return path.push_last(child.?, &.{ .global = global }),
                .use_rename => {
                    const alias = alias_of(unit, .{
                        .alias = unit.part_after(child.?).?,
                        .name = child.?,
                    });

                    return path.push_last(child.?, &.{ .alias = alias, .global = global });
                },
                else => return error.Unfit,
            }
        }

        return error.Unfit;
    }
};

const Naming = struct {
    alias: ?[]const u8 = null,
    global: bool,
};

const Building = struct {
    attributed: bool = false,
    container: ?u32 = null,
    raw: bool,
    visible: bool = false,
};

const keyword = "use ";
const separator_alias = " as ";

fn alias_of(unit: *const Unit, options: struct { alias: u32, name: u32 }) ?[]const u8 {
    assert(options.name < options.alias);

    const text = unit.text(options.alias);
    const same = std.mem.eql(u8, unprefixed(text), unprefixed(unit.text(options.name)));

    return if (same) null else text;
}

fn compared(
    engine: *const Engine,
    pair: struct { left: *const Use, right: *const Use },
    exact: bool,
) std.math.Order {
    var first: Cursor = .init(engine, pair.left);
    var second: Cursor = .init(engine, pair.right);

    for (0..engine.segments.count() * 3 + 3) |_| {
        const left_atom = first.next() orelse return .eq;
        const right_atom = second.next() orelse return .eq;
        const order = Atom.compared(.{ .left = &left_atom, .right = &right_atom }, exact);
        if (order != .eq) return order;
    }

    return .eq;
}

fn is_global(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    const before = unit.previous(unit.first(node)) orelse return false;

    assert(before < unit.raw.len);

    return unit.raw[before] == .colon_colon;
}

fn is_self(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    switch (unit.kind(node)) {
        .use_name, .use_rename => {},
        else => return false,
    }

    const name = unit.part(node).?;

    assert(name > node);

    return std.mem.eql(u8, unit.text(name), "self");
}

fn items_fill(context: *const Context, node: u32) Failure![]Item {
    assert(context.unit.kind(node) == .use_group);

    const unit = context.unit;
    const mark = context.items_mark();
    var parts = unit.parts(node);

    assert(unit.kind(node) == .use_group);

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        const first = unit.first(part);
        const opening = if (is_global(unit, part)) unit.previous(first).? else first;
        const range: Range = .{ .end = unit.offset_end(part), .start = unit.offset_of(opening) };

        try context.items_push(.{ .node = part, .range = range, .text = null });
    }

    const items = context.items_from(mark);

    if (items.len > 0) {
        try gaps_fill(items, &.{
            .arena = &context.engine.arena,
            .end = unit.offset_end(node),
            .source = unit.source,
            .start = unit.end_of(unit.first(node)),
            .terminator = "}",
        });
    }

    return items;
}

fn list_at(engine: *const Engine, node: u32) ?u32 {
    const lists = engine.lists.const_slice();
    var low: u32 = 0;
    var high: u32 = @intCast(lists.len);

    for (0..64) |_| {
        if (low >= high) break;

        const middle = low + (high - low) / 2;

        if (lists[middle].node > node) low = middle + 1 else high = middle;
    }

    assert(low == high);

    if (low == lists.len) return null;
    if (lists[low].node != node) return null;
    return @intCast(low);
}

fn list_build(context: *const Context, node: u32, raw: bool) Failure!void {
    assert(context.unit.kind(node) == .use_group);

    const engine = context.engine;
    const mark = context.items_mark();
    const items = try items_fill(context, node);
    const first = engine.uses.count();
    const id = engine.lists.count();

    assert(items.len <= std.math.maxInt(u32));

    const single = !raw and items.len == 1 and
        !items[0].has_comment() and
        !is_self(context.unit, items[0].node);

    const prefixed = is_global(context.unit, node);
    const collapses = single and !(prefixed and opens_globally(context, items[0].node));

    if (collapses) {
        engine.items.truncate(mark);

        return;
    }

    for (items) |*item| {
        try use_push(context, item, .{ .container = id, .raw = raw });
    }

    engine.items.truncate(mark);

    if (!raw) sorted(engine, first);

    const count = engine.uses.count() - first;

    engine.lists.pushed(.{ .count = count, .first = first, .node = node }) catch {
        return error.Exhausted;
    };

    owners_fill(engine, first);
}

fn list_text(context: *const Context, list: *const List) Failure![]const u8 {
    const engine = context.engine;
    const shape = list.shape orelse return error.Unfit;
    const nested = nested_shape(context, shape) orelse return error.Unfit;
    const mark = context.items_mark();
    var lists = false;

    assert(shape.valid());
    for (engine.uses.const_slice()[list.first..][0..list.count]) |*use| {
        const attempt: Attempt = try .of(&use_text(context, use, nested));
        var item = use.item;

        item.text = attempt.text;
        try context.items_push(item);

        if (use.count == 0) continue;

        const last = engine.segments.get(use.first + use.count - 1);
        if (last.kind == .list) lists = true;
    }

    const items = context.items_from(mark);
    const width = if (lists) 0 else shape.width -| 2;

    const tactic = tactic_of(items, .mixed, .{
        .separator_width = separator_comma,
        .width = width,
    });

    const horizontal = tactic == .horizontal;

    const text = try context.listed(items, &.{
        .ends_with_newline = !horizontal,
        .nested = lists,
        .preserves_newline = true,
        .shape = nested,
        .tactic = tactic,
        .trailing = if (horizontal) .never else .vertical,
    });

    engine.items.truncate(mark);

    const breaks = !is_single_line(text) or text.len > width or tactic == .vertical;
    if (!breaks) return context.joined(&.{ "{", text, "}" });

    return context.joined(&.{
        "{",
        try context.line(nested.indent),
        text,
        try context.line(shape.indent),
        "}",
    });
}

fn lists_build(
    context: *const Context,
    bounds: struct { end: u32, first: u32 },
    raw: bool,
) Failure!void {
    assert(bounds.first < bounds.end);

    for (bounds.first..bounds.end) |offset| {
        const node: u32 = @intCast(bounds.end - 1 - (offset - bounds.first));
        if (context.unit.kind(node) != .use_group) continue;

        try list_build(context, node, raw);
    }
}

fn nested_shape(context: *const Context, shape: Shape) ?Shape {
    assert(shape.valid());

    const wide = shape.block_indent(context.tab()).with_width_max(context.config());

    return wide.sub_width_fit(1);
}

fn opens_globally(context: *const Context, node: u32) bool {
    assert(node < context.unit.nodes.len);

    const unit = context.unit;
    var held = node;

    return for (0..unit.nodes.len) |_| {
        if (is_global(unit, held)) break true;
        if (unit.kind(held) != .use_group) break false;
        if (list_at(context.engine, held) != null) break false;

        held = unit.part(held) orelse break false;
    } else false;
}

fn owners_fill(engine: *Engine, first: u32) void {
    assert(first <= engine.uses.count());

    for (engine.uses.const_slice()[first..], first..) |*use, index| {
        if (use.count == 0) continue;

        const last = engine.segments.get(use.first + use.count - 1);
        if (last.kind == .list) engine.lists.slice()[last.list].owner = @intCast(index);
    }
}

pub fn rewrite(context: *const Context, node: u32, shape: Shape, raw: bool) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const texts = try rewrite_uses(context, .{ .count = 1, .first = node }, shape, raw);

    assert(texts.len == 1);
    const text = texts[0].text orelse return error.Unfit;

    return attached(context, node, text, shape, false);
}

pub fn rewrite_group(
    context: *const Context,
    options: struct { count: u32, first: u32 },
    shape: Shape,
) Failure![]const u8 {
    assert(options.first < context.unit.nodes.len);
    assert(shape.valid());
    assert(options.count > 0);

    const nested = try (try shape.offset_left(keyword.len)).sub_width(1);

    const uses = try rewrite_uses(
        context,
        .{ .count = options.count, .first = options.first },
        nested,
        false,
    );

    const mark = context.items_mark();
    var pending = false;

    for (uses) |*use| {
        var item = use.*;
        const text = item.text orelse return error.Unfit;
        const result = attached(context, item.node, text, nested, false);

        item.text = result catch |failure| switch (failure) {
            error.Exhausted, error.Unfit => |other| return other,
            error.Pending => blk: {
                pending = true;
                break :blk "";
            },
        };

        try context.items_push(item);
    }

    if (pending) return error.Pending;

    return context.listed(context.items_from(mark), &.{
        .aligned = false,
        .separator = "",
        .shape = nested,
        .tactic = .vertical,
    });
}

fn rewrite_uses(
    context: *const Context,
    options: struct { count: u32, first: u32 },
    shape: Shape,
    raw: bool,
) Failure![]Item {
    assert(options.first < context.unit.nodes.len);
    assert(options.count > 0);

    const unit = context.unit;
    const mark = context.items_mark();

    assert(shape.valid());

    var held: ?u32 = options.first;
    var last = options.first;

    for (0..options.count) |_| {
        last = held.?;
        held = unit.part_after(last);

        try context.items_push(.{
            .node = last,
            .range = .{
                .end = unit.offset_end(unit.part_last(last).?),
                .start = unit.outer_start(last),
            },
            .text = null,
        });
    }

    const items = context.items_from(mark);

    try gaps_fill(items, &.{
        .arena = &context.engine.arena,
        .end = items[items.len - 1].range.end,
        .separator = ";",
        .source = unit.source,
        .start = items[0].range.start,
        .terminator = "",
    });

    const end = unit.following(
        .{ .node = last, .root = 0 },
        false,
    ) orelse @as(u32, @intCast(unit.nodes.len));

    try lists_build(context, .{ .end = end, .first = options.first }, raw);
    try uses_fill(context, items, shape, raw);

    return items;
}

fn shape_of(engine: *const Engine, use: *const Use, base: Shape) ?Shape {
    assert(base.valid());

    var held = base;

    return for (0..use.count) |index| {
        const segment = engine.segments.get(use.first + @as(u32, @intCast(index)));

        if (index + 1 == use.count) {
            const inner = held.offset_left_fit(1) orelse break null;

            break inner.sub_width_fit(1);
        }

        held = held.offset_left_fit(segment.width() + 2) orelse break null;
    } else null;
}

fn shapes_fill(context: *const Context, shape: Shape) Failure!void {
    const engine = context.engine;
    const lists = engine.lists.slice();

    assert(shape.valid());

    for (0..lists.len) |offset| {
        const list = &lists[lists.len - 1 - offset];
        const owner = list.owner orelse continue;
        const use = engine.uses.get(owner);

        if (use.container) |container| {
            const outer = lists[container].shape orelse continue;
            const nested = nested_shape(context, outer) orelse continue;

            list.shape = shape_of(engine, &use, nested);
        } else {
            const visible = try visibility(context, use.item.node);
            const held = shape.offset_left_fit(@intCast(visible.len)) orelse continue;

            list.shape = shape_of(engine, &use, held);
        }
    }
}

fn sorted(engine: *Engine, first: u32) void {
    assert(first <= engine.uses.count());

    const uses = engine.uses.slice()[first..];

    std.mem.sort(Use, uses, @as(*const Engine, engine), Use.less);

    var count: u32 = 0;

    for (uses, 0..) |*use, index| {
        if (index > 0) {
            if (compared(engine, .{ .left = &uses[count - 1], .right = use }, true) == .eq) {
                continue;
            }
        }

        uses[count] = use.*;
        count += 1;
    }

    assert(count <= uses.len);

    engine.uses.truncate(first + count);
}

fn texts_fill(context: *const Context) Failure!void {
    const lists = context.engine.lists.slice();

    for (lists) |*list| {
        if (list.owner == null) continue;

        const attempt: Attempt = try .of(&list_text(context, list));

        list.text = attempt.text;
    }

    assert(lists.len == context.engine.lists.count());
}

fn unprefixed(name: []const u8) []const u8 {
    assert(name.len <= std.math.maxInt(u32));

    var held = name;

    for (0..name.len) |_| held = std.mem.cutPrefix(u8, held, "r#") orelse break;

    assert(held.len <= name.len);

    return held;
}

fn use_push(context: *const Context, item: *const Item, building: Building) Failure!void {
    assert(building.container orelse 0 <= context.engine.lists.count());

    const engine = context.engine;
    const unit = context.unit;
    const top = unit.kind(item.node) == .item_use;
    const node = if (top) unit.part_last(item.node).? else item.node;

    const path: Path = .{
        .context = context,
        .first = engine.segments.count(),
        .raw = building.raw,
    };

    try path.walk(node);
    try path.finish(.{ .attributed = building.attributed, .visible = building.visible });

    const count = engine.segments.count() - path.first;

    assert(path.first <= engine.segments.count());

    engine.uses.pushed(.{
        .container = building.container,
        .count = count,
        .first = path.first,
        .item = item.*,
    }) catch return error.Exhausted;
}

fn use_text(context: *const Context, use: *const Use, base: ?Shape) Failure![]const u8 {
    const engine = context.engine;
    var out = context.builder();
    var held = base orelse return error.Unfit;

    assert(held.valid());

    for (0..use.count) |index| {
        const segment = engine.segments.get(use.first + @as(u32, @intCast(index)));
        const start = out.length;

        if (index > 0) try out.push("::");

        if (segment.kind == .list) {
            const list = engine.lists.get(segment.list);

            try out.push(list.text orelse return error.Unfit);
        } else {
            try out.push(segment.name);

            if (segment.alias) |alias| try out.push_all(&.{ separator_alias, alias });
        }

        if (index + 1 == use.count) break;

        assert(start <= out.length);

        held = try held.offset_left(segment.width() + 2);
    }

    return out.done();
}

fn uses_fill(context: *const Context, items: []Item, shape: Shape, raw: bool) Failure!void {
    const engine = context.engine;
    const start = engine.uses.count();

    assert(items.len > 0);
    assert(shape.valid());

    for (items) |*item| {
        const attributed = context.unit.has_attributes(item.node);

        try use_push(context, item, .{ .attributed = attributed, .raw = raw, .visible = true });
    }

    const uses = engine.uses.slice()[start..];

    if (!raw) std.mem.sort(Use, uses, @as(*const Engine, engine), Use.less);

    owners_fill(engine, start);
    try shapes_fill(context, shape);
    try texts_fill(context);

    const end = items[items.len - 1].range.end;

    for (uses, items) |*use, *item| {
        const visible = try visibility(context, use.item.node);
        const held = shape.offset_left_fit(@intCast(visible.len));
        const attempt: Attempt = try .of(&use_text(context, use, held));

        item.* = use.item;
        item.text = null;

        const inner = attempt.text orelse continue;
        const empty = inner.len == 0;
        const text = if (empty) "" else try context.joined(&.{ visible, keyword, inner, ";" });
        const last = item.range.end == end;

        const statement = try context.spared(text, .{
            .end = if (last) context.unit.offset_end(item.node) else item.range.end,
            .start = context.unit.offset_start(item.node),
        });

        const closed = statement.len == 0 or std.mem.endsWith(u8, statement, ";");

        item.text = if (closed) statement else try context.joined(&.{ statement, ";" });
    }
}

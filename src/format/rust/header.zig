const std = @import("std");
const assert = std.debug.assert;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Indent = @import("shape.zig").Indent;
const Item = @import("list.zig").Item;
const Kind = @import("unit.zig").Kind;
const Option = @import("clause.zig").Option;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Unit = @import("unit.zig").Unit;
const clause = @import("clause.zig");
const is_last_block = @import("comment.zig").is_last_block;
const line_last_width_used = @import("text.zig").line_last_width_used;
const types = @import("types.zig");
pub const Brace = enum { automatic, none, same_line };

pub const Generics = struct {
    brace: Brace,
    clause: ?u32,
    node: ?u32,
    offset: Indent,
    range: Range,
    width: u32,
};

pub fn budgeted(context: *const Context, used: u32, indent: Indent) Shape {
    assert(indent.valid());

    const held: Shape = .legacy(context.budget(used), indent);

    assert(held.valid());

    return held;
}

pub fn generics_header(context: *const Context, generics: *const Generics) Failure![]const u8 {
    const unit = context.unit;
    const offset = generics.offset;
    const tab = context.tab();
    const shape = budgeted(context, generics.width + offset.width(), offset);

    assert(generics.range.start <= generics.range.end);

    const text = try generics_rewrite(context, "", generics.node, shape);
    const start = if (generics.node) |node| unit.offset_end(node) else generics.range.start;
    var out = context.builder();
    var same = true;
    var lined = false;

    try out.push(text);

    if (clause.count_of(unit, generics.clause) > 0) {
        const used = line_last_width_used(text, .{ .offset = offset.width(), .tab_spaces = tab });
        var option: Option = .snuggled(text, tab);

        option.bare = generics.brace == .none;

        try out.push(try clause.rewrite(context, &.{
            .end = generics.range.end,
            .node = generics.clause,
            .option = option,
            .shape = budgeted(context, used, offset.block_only()),
            .start = start,
            .terminator = "{",
        }));

        same = generics.brace == .same_line;
    } else {
        const end = if (generics.brace == .none) generics.range.end else generics.range.end - 1;

        const attempt = try missing_of(
            context,
            .{ .end = @max(start, end), .start = start },
            shape,
        );

        if (attempt.len > 0) {
            lined = !is_last_block(attempt);
            try out.push_all(&.{ if (lined) "\n" else " ", attempt });
        }
    }

    if (generics.brace == .none) return out.done();

    const total = line_last_width_used(out.done(), .{
        .offset = generics.width,
        .tab_spaces = tab,
    });

    const overhead: u32 = if (generics.brace == .same_line) 3 else 2;
    const forbidden = lined or overhead > context.budget(total);
    const beside = same and !forbidden;

    if (beside) {
        try out.push_byte(' ');
    } else {
        try out.push_line(context.config(), offset.block_only());
    }

    try out.push_byte('{');

    return out.done();
}

pub fn generics_rewrite(
    context: *const Context,
    name: []const u8,
    node: ?u32,
    shape: Shape,
) Failure![]const u8 {
    assert(node == null or context.unit.kind(node.?) == .generics);
    assert(shape.valid());

    const unit = context.unit;
    const held = node orelse return name;
    const mark = context.items_mark();
    var parts = unit.parts(held);

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;

        try context.items_push(.{
            .kind = .generic,
            .node = part,
            .range = .{ .end = unit.offset_end(part), .start = unit.outer_start(part) },
            .text = null,
            .unit = context.index,
        });
    }

    const items: []Item = context.items_from(mark);
    if (items.len == 0) return name;

    return types.angles_rewrite(
        context,
        name,
        items,
        .{ .end = unit.offset_end(held), .start = unit.end_of(unit.first(held)) },
        shape,
    );
}

pub fn missing_of(context: *const Context, range: Range, shape: Shape) Failure![]const u8 {
    assert(range.end <= context.unit.source.len);
    assert(shape.valid());

    return context.missing(range, shape) catch |failure| switch (failure) {
        error.Exhausted, error.Pending => |other| return other,
        error.Unfit => "",
    };
}

pub fn named(
    context: *const Context,
    options: struct { keyword: u32, node: u32 },
    name: []const u8,
    offset: Indent,
) Failure![]const u8 {
    assert(options.node < context.unit.nodes.len);
    assert(options.keyword < context.unit.raw.len);
    assert(offset.valid());

    const unit = context.unit;
    const text = try context.joined(&.{ unit.token_text(options.keyword), " " });
    const before = visibility_last(unit, options.node);

    if (before) |last| {
        const visible = try visibility(context, options.node);

        const held = try context.combined(&.{
            .extends = true,
            .gap = unit.slice(.{
                .end = unit.offset_of(options.keyword),
                .start = unit.end_of(last),
            }),
            .next = text,
            .previous = std.mem.trimEnd(u8, visible, " "),
            .shape = .indented(offset, context.config()),
        });

        return context.joined(&.{ held, name });
    }

    return context.joined(&.{ text, name });
}

pub fn qualifiers_first(unit: *const Unit, node: u32) u32 {
    assert(node < unit.nodes.len);

    const last = visibility_last(unit, node) orelse return unit.code_first(node);

    return unit.next(last);
}

pub fn restriction(context: *const Context, node: u32, keyword: Kind) Failure![]const u8 {
    assert(node < context.unit.nodes.len);

    const unit = context.unit;
    const first = unit.token_in(node, keyword) orelse return "";
    const open = unit.next(first);
    if (unit.raw[open] != .paren_open) return error.Unfit;

    var out = context.builder();

    try out.push(unit.token_text(first));

    var position = open;

    for (open..unit.raw.len) |_| {
        const kind = unit.raw[position];
        if (kind == .doc_comment) return error.Unfit;

        const spaced = kind == .in_keyword or kind == .paren_close;

        try out.push(unit.token_text(position));

        if (spaced) try out.push_byte(' ');
        if (kind == .paren_close) break;

        position = unit.next(position);
    }

    return out.done();
}

pub fn visibility(context: *const Context, node: u32) Failure![]const u8 {
    assert(node < context.unit.nodes.len);

    const unit = context.unit;
    const first = unit.code_first(node);
    if (unit.raw[first] != .pub_keyword) return "";

    const restricted = unit.child_of(node, .vis_restricted) orelse return "pub ";
    const path = unit.child_of(restricted, .path).?;
    var out = context.builder();
    var parts = unit.parts(path);

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;

        try out.push_all(&.{ if (out.length == 0) "" else "::", unit.text(part) });
    }

    const text = out.done();

    const keyword = std.mem.eql(u8, text, "crate") or
        std.mem.eql(u8, text, "self") or
        std.mem.eql(u8, text, "super");

    return context.joined(&.{ "pub(", if (keyword) "" else "in ", text, ") " });
}

pub fn visibility_last(unit: *const Unit, node: u32) ?u32 {
    assert(node < unit.nodes.len);

    const first = unit.code_first(node);

    assert(first < unit.raw.len);

    if (unit.raw[first] != .pub_keyword) return null;

    const restricted = unit.child_of(node, .vis_restricted) orelse return first;

    return unit.last(restricted);
}

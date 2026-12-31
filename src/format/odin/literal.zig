const std = @import("std");
const assert = std.debug.assert;
const Builder = @import("build.zig").Builder;
const Element = @import("nodes.zig").Element;
const Elements = @import("nodes.zig").Elements;
const Error = @import("document.zig").Error;
const Operand = @import("build.zig").Operand;

pub fn literal(builder: *Builder, operand: Operand) Error!void {
    assert(operand.first <= operand.last);

    const node = operand.last;
    const open = builder.nodes.token_find(node, .brace_open).?;

    if (!is_typed(builder, node)) {
        return builder.machine.plan(&.{
            .{ .handle = .nil },
            .{ .visit = .{ .literal = operand } },
        });
    }

    try builder.machine.plan(&.{
        .{ .visit = .{ .prefix = .{ .member = operand.member, .node = node, .open = open } } },
        .{ .group = .{} },
        .{ .visit = .{ .literal = operand } },
    });
}

fn is_typed(builder: *const Builder, node: u32) bool {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;

    return !nodes.is_token(nodes.token_beyond(nodes.start_of(node)), .brace_open);
}

pub fn body(builder: *Builder, operand: Operand) Error!void {
    assert(operand.first <= operand.last);

    const nodes = builder.nodes;
    const node = operand.last;
    const open = nodes.token_find(node, .brace_open).?;
    const close = nodes.end_of(node) - 1;
    const held = nodes.elements(node, .{ .end = close, .start = open + 1 });

    assert(nodes.is_token(close, .brace_close));

    if (matrix_shape(builder, node, held)) |shape| {
        try filled(builder, node, held, shape);
    } else if (is_lined(builder, operand, held)) {
        try lined(builder, operand, held);
    } else {
        try compact(builder, held, is_typed(builder, node));
    }
}

fn compact(builder: *Builder, held: Elements, is_spaced: bool) Error!void {
    var elements = held;

    if (elements.next() == null) {
        return builder.machine.plan(&.{
            .{ .text = "{" },
            .{ .text = "}" },
            .{ .concatenate = 3 },
            .{ .group = .{} },
        });
    }

    try builder.machine.plan(&.{
        .{ .text = if (is_spaced) " " else "" },
        .{ .handle = .nil },
        .{ .choice = .unnamed },
        .{ .text = "{" },
        .{ .space = .{ .breaks = true, .text = "" } },
        .{ .handle = .nil },
        .{ .visit = .{ .list = .{ .elements = held, .is_grouped = true } } },
        .{ .concatenate = 2 },
        .{ .nest = .{} },
        .{ .text = "," },
        .{ .handle = .nil },
        .{ .choice = .unnamed },
        .{ .space = .{ .breaks = true, .text = "" } },
        .{ .text = "}" },
        .{ .concatenate = 6 },
        .{ .group = .{} },
        .{ .concatenate = 2 },
        .{ .group = .{} },
    });
}

fn lined(builder: *Builder, operand: Operand, held: Elements) Error!void {
    assert(operand.first <= operand.last);

    const start = builder.start_position(&operand);
    const end = builder.end_position(operand.last);
    var elements = held;

    const first = elements.next() orelse {
        return builder.machine.plan(&.{
            .{ .mark = start },
            .{ .text = "{" },
            .glue,
            .{ .comments_enclosed = end.offset },
            .{ .nest = .{} },
            .{ .newline = 1 },
            .{ .comments_enclosed = end.offset },
            .{ .text = "}" },
            .{ .concatenate = 5 },
        });
    };

    const alignment = alignment_of(builder, held);

    try builder.machine.plan(&.{
        .{ .mark = start },
        .{ .text = "{" },
        .glue,
        .{ .comments = builder.offset_of(builder.nodes.start_of(first.first)) },
        .{ .newline = 1 },
        .{ .comments_lead = builder.offset_of(builder.nodes.start_of(first.first)) },
        .{ .visit = .{ .entries = .{
            .alignment = alignment,
            .elements = held,
            .end = end.offset,
            .is_padded = !is_any_block(builder, held),
        } } },
        .{ .concatenate = 3 },
        .{ .nest = .{} },
        .{ .newline = 1 },
        .{ .comments_enclosed = end.offset },
        .{ .text = "}" },
        .{ .concatenate = 5 },
    });
}

fn filled(builder: *Builder, node: u32, held: Elements, shape: Shape) Error!void {
    assert(node < builder.nodes.tree.count());
    assert(shape.row_count > 0);

    const start = builder.start_position(&.{ .first = node, .last = node });
    const end = builder.end_position(node);
    var elements = held;
    const first = elements.next().?;

    try builder.machine.plan(&.{
        .{ .mark = start },
        .{ .text = "{" },
        .{ .comments = builder.offset_of(builder.nodes.start_of(first.first)) },
        .{ .newline = 1 },
        .{ .handle = .nil },
        .{ .visit = .{ .cells = .{
            .column = 0,
            .column_count = shape.column_count,
            .elements = held,
            .remaining = shape.row_count * shape.column_count,
        } } },
        .{ .concatenate = 3 },
        .{ .nest = .{} },
        .{ .locate = end },
        .{ .newline = 1 },
        .{ .comments_enclosed = end.offset },
        .{ .text = "}" },
        .{ .concatenate = 6 },
    });
}

pub fn alignment_of(builder: *const Builder, held: Elements) u32 {
    var elements = held;
    var longest: u32 = 0;

    for (0..builder.nodes.tree.count()) |_| {
        const operand = builder.operand_of(elements.next() orelse break);
        const split = builder.equal_within(operand) orelse return 0;

        if (literal_of(builder, operand.last)) |value| {
            if (is_any_field(builder, elements_of(builder, value))) return 0;
        }

        longest = @max(longest, builder.nodes.width_of(split.left));
    }

    return longest;
}

fn elements_of(builder: *const Builder, node: u32) Elements {
    assert(literal_of(builder, node) == node);

    const open = builder.nodes.token_find(node, .brace_open).?;

    return builder.nodes.elements(node, .{ .end = builder.nodes.end_of(node), .start = open + 1 });
}

fn is_any_block(builder: *const Builder, held: Elements) bool {
    var elements = held;

    for (0..builder.nodes.tree.count()) |_| {
        const operand = builder.operand_of(elements.next() orelse return false);
        if (builder.equal_within(operand) == null) continue;

        switch (builder.nodes.kind_of(builder.nodes.unwrapped(operand.last))) {
            .procedure, .procedure_type => return true,
            else => {},
        }
    }

    return false;
}

fn is_any_field(builder: *const Builder, held: Elements) bool {
    var elements = held;

    for (0..builder.nodes.tree.count()) |_| {
        const operand = builder.operand_of(elements.next() orelse return false);
        if (builder.equal_within(operand) != null) return true;
    }

    return false;
}

fn is_lined(builder: *const Builder, operand: Operand, held: Elements) bool {
    assert(operand.first <= operand.last);

    const range = builder.nodes.tree.at(operand.last);
    const is_commented = builder.machine.is_commented(.{
        .end = builder.nodes.tokens[range.token_end - 1].end(),
        .start = builder.offset_of(range.token_start),
    });

    if (is_commented) return true;
    if (!is_any_field(builder, held)) return false;

    return switch (operand.caller) {
        .assignment, .value_declaration => true,
        .binary, .generic => false,
        .call => is_any_block(builder, held),
    };
}

pub fn literal_of(builder: *const Builder, node: u32) ?u32 {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    var held = nodes.unwrapped(node);

    for (0..nodes.tree.count()) |_| {
        switch (nodes.kind_of(held)) {
            .@"struct", .bit_set, .map, .matrix => return held,
            .member_expression => held = nodes.tree.child_last_of(held) orelse return null,
            else => return null,
        }
    }

    return null;
}

fn matrix_shape(builder: *const Builder, node: u32, held: Elements) ?Shape {
    const nodes = builder.nodes;

    if (nodes.kind_of(node) != .matrix) return null;

    const open = nodes.token_find(node, .brace_open).?;
    var sizes = nodes.elements(node, .{ .end = open, .start = nodes.start_of(node) });
    const row_count = count_of(builder, sizes.next() orelse return null) orelse return null;
    const column_count = count_of(builder, sizes.next() orelse return null) orelse return null;

    if (row_count == 0) return null;
    if (column_count == 0) return null;

    var elements = held;

    for (0..row_count * column_count) |_| {
        _ = elements.next() orelse return null;
    }

    return .{ .column_count = column_count, .row_count = row_count };
}

fn count_of(builder: *const Builder, element: Element) ?u32 {
    assert(element.first <= element.last);

    const node = builder.nodes.unwrapped(element.first);

    if (builder.nodes.kind_of(node) != .number_node) return null;

    const text = builder.nodes.text_of(node);

    const count = std.fmt.parseInt(u32, text, 0) catch |failure| switch (failure) {
        error.InvalidCharacter, error.Overflow => return null,
    };

    if (count > matrix_side_max) return null;
    return count;
}

const Shape = struct { column_count: u32, row_count: u32 };
const matrix_side_max = 64;

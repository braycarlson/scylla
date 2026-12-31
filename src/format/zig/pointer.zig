const std = @import("std");
const assert = std.debug.assert;
const Renderer = @import("render.zig").Renderer;
const Space = @import("render.zig").Space;
const Step = @import("render.zig").Step;
const child_count_max = @import("render.zig").child_count_max;

const Qualifiers = struct {
    address_space: ?u32 = null,
    alignment: ?u32 = null,
    allowzero_token: ?u32 = null,
    const_token: ?u32 = null,
    volatile_token: ?u32 = null,
};

pub fn pointer_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .ptr_type);

    const codes = &renderer.codes;
    const start = codes.first(node);

    try renderer.token(start, .none);

    if (codes.kind_at(start) == .star) {
        return renderer.then(&.{
            .{ .at = start + 1, .kind = .pointer_tail, .node = node, .space = space },
        });
    }

    assert(codes.kind_at(start) == .bracket_open);

    var index = start + 1;

    for (0..2) |_| {
        switch (codes.kind_at(index)) {
            .identifier, .star => try renderer.token(index, .none),
            else => break,
        }

        index += 1;
    }

    try renderer.token(index, .none);

    if (codes.kind_at(index) == .bracket_close) {
        return renderer.then(&.{
            .{ .at = index + 1, .kind = .pointer_tail, .node = node, .space = space },
        });
    }

    const sentinel = renderer.child_first(node).?;
    const close = codes.last(sentinel) + 1;

    assert(codes.kind_at(index) == .colon);
    assert(codes.kind_at(close) == .bracket_close);

    try renderer.then(&.{
        .{ .kind = .expression, .node = sentinel },
        .{ .at = close, .kind = .token },
        .{ .at = close + 1, .kind = .pointer_tail, .node = node, .space = space },
    });
}

pub fn tail_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    assert(renderer.kind(step.node) == .ptr_type);

    const codes = &renderer.codes;
    const pointee = renderer.child_last(step.node).?;
    const end = codes.first(pointee);
    const held = qualifiers_of(renderer, step, end);
    const lined = codes.kind_at(end) == .text_line;
    var after: Space = if (lined) .none else .space;

    assert(step.at <= end);

    try renderer.then(&.{.{ .kind = .expression, .node = pointee, .space = step.space }});

    if (held.volatile_token) |index| {
        try qualifier_push(renderer, .{ .index = index, .node = step.node }, after);

        after = .space;
    }

    if (held.const_token) |index| {
        try qualifier_push(renderer, .{ .index = index, .node = step.node }, after);

        after = .space;
    }

    if (held.address_space) |node| {
        const start = codes.first(node);

        try renderer.then(&.{
            .{ .at = start - 2, .kind = .token },
            .{ .at = start - 1, .kind = .token },
            .{ .kind = .expression, .node = node },
            .{ .at = codes.last(node) + 1, .kind = .token, .space = after },
        });

        after = .space;
    }

    if (held.alignment) |node| {
        try alignment_push(renderer, node, after);

        after = .space;
    }

    if (held.allowzero_token) |index| {
        try qualifier_push(renderer, .{ .index = index, .node = step.node }, after);
    }
}

fn alignment_push(renderer: *Renderer, node: u32, after: Space) error{Overflow}!void {
    assert(node > 0);

    const codes = &renderer.codes;
    const start = codes.first(node);
    const colon = codes.last(node) + 1;

    assert(codes.kind_at(start - 1) == .paren_open);
    assert(codes.kind_at(start - 2) == .align_keyword);

    if (codes.kind_at(colon) == .colon) {
        const range_start = renderer.sibling(node).?;
        const range_end = renderer.sibling(range_start).?;

        try renderer.then(&.{
            .{ .at = colon, .kind = .token },
            .{ .kind = .expression, .node = range_start },
            .{ .at = codes.last(range_start) + 1, .kind = .token },
            .{ .kind = .expression, .node = range_end },
            .{ .at = codes.last(range_end) + 1, .kind = .token, .space = after },
        });
    } else {
        try renderer.then(&.{.{ .at = colon, .kind = .token, .space = after }});
    }

    try renderer.then(&.{
        .{ .at = start - 2, .kind = .token },
        .{ .at = start - 1, .kind = .token },
        .{ .kind = .expression, .node = node },
    });
}

fn qualifier_push(
    renderer: *Renderer,
    options: struct { index: u32, node: u32 },
    after: Space,
) error{Overflow}!void {
    assert(renderer.kind(options.node) == .ptr_type);
    assert(after == .none or after == .space);
    assert(options.index > renderer.codes.first(options.node));

    try renderer.then(&.{
        .{ .at = options.index, .kind = .qualifier, .node = options.node, .space = after },
    });
}

fn qualifiers_of(renderer: *const Renderer, step: *const Step, end: u32) Qualifiers {
    const codes = &renderer.codes;
    var held: Qualifiers = .{};
    var index = step.at;

    assert(step.at <= end);
    assert(renderer.kind(step.node) == .ptr_type);

    for (step.at..end) |_| {
        if (index >= end) break;

        switch (codes.kind_at(index)) {
            .align_keyword => held.alignment = child_at(renderer, .{
                .node = step.node,
                .start = index + 2,
            }),
            .addrspace_keyword => held.address_space = child_at(renderer, .{
                .node = step.node,
                .start = index + 2,
            }),
            .allowzero_keyword => held.allowzero_token = held.allowzero_token orelse index,
            .const_keyword => held.const_token = held.const_token orelse index,
            .volatile_keyword => held.volatile_token = held.volatile_token orelse index,
            else => unreachable,
        }

        index = qualifier_next(renderer, .{ .index = index, .node = step.node });
    }

    assert(index == end);

    return held;
}

fn qualifier_next(renderer: *const Renderer, options: struct { index: u32, node: u32 }) u32 {
    const codes = &renderer.codes;

    assert(renderer.kind(options.node) == .ptr_type);
    assert(options.index < codes.last(options.node));

    switch (codes.kind_at(options.index)) {
        .addrspace_keyword, .align_keyword => {},
        else => return options.index + 1,
    }

    var child = child_at(renderer, .{ .node = options.node, .start = options.index + 2 });

    for (0..3) |_| {
        const after = codes.last(child) + 1;

        assert(after > options.index);

        if (codes.kind_at(after) != .colon) return after + 1;

        child = renderer.sibling(child).?;
    }

    unreachable;
}

fn child_at(renderer: *const Renderer, bounds: struct { node: u32, start: u32 }) u32 {
    assert(renderer.kind(bounds.node) == .ptr_type);
    assert(bounds.start > renderer.codes.first(bounds.node));

    var child = renderer.child_first(bounds.node).?;

    for (0..child_count_max) |_| {
        if (renderer.codes.first(child) == bounds.start) return child;

        child = renderer.sibling(child).?;
    }

    unreachable;
}

pub fn qualifier_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const kind = codes.kind_at(step.at);
    const end = codes.first(renderer.child_last(step.node).?);

    assert(step.at < end);
    assert(step.space == .none or step.space == .space);

    try renderer.stream.write(codes.text(step.at));

    var commented = false;
    var index = step.at;

    for (step.at..end) |_| {
        if (codes.kind_at(index) == kind) {
            const held = try renderer.comments(.{
                .end = codes.at(index + 1).start,
                .start = codes.at(index).end,
            });

            commented = commented or held;
        }

        index = qualifier_next(renderer, .{ .index = index, .node = step.node });

        if (index >= end) break;
    }

    assert(index == end);

    if (commented) return;
    if (step.space == .space) try renderer.stream.write(" ");
}

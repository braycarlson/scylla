const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../zig.zig").Kind;
const Renderer = @import("render.zig").Renderer;
const Space = @import("render.zig").Space;
const Step = @import("render.zig").Step;
const child_count_max = @import("render.zig").child_count_max;
const expression = @import("expression.zig");

fn head_render(renderer: *Renderer, node: u32) error{Overflow}!u32 {
    assert(node > 0);

    const codes = &renderer.codes;
    var index = codes.first(node);

    assert(index < codes.last(node));

    if (codes.kind_at(index) == .identifier) {
        try renderer.name(index, .none, .eagerly_unquote);
        try renderer.token(index + 1, .space);

        index += 2;
    }

    if (codes.kind_at(index) == .inline_keyword) {
        try renderer.token(index, .space);

        index += 1;
    }

    try renderer.token(index, .space);

    assert(codes.kind_at(index + 1) == .paren_open);

    return index + 1;
}

pub fn while_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .@"if" or renderer.kind(node) == .@"while");

    const open = try head_render(renderer, node);
    const condition = renderer.child_first(node).?;

    assert(renderer.codes.first(condition) == open + 1);

    try renderer.token(open, .none);
    try renderer.then(&.{
        .{ .kind = .expression, .node = condition },
        .{ .kind = .while_tail, .node = node, .space = space },
    });
}

pub fn while_tail_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const condition = renderer.child_first(step.node).?;
    var last = codes.last(condition) + 1;

    assert(codes.kind_at(last) == .paren_close);
    assert(condition > step.node);

    if (codes.kind_at(last + 1) == .pipe) {
        try renderer.token(last, .space);

        last = try capture_render(renderer, last + 1);
    }

    if (codes.kind_at(last + 1) != .colon) {
        return then_render(renderer, &.{
            .at = last,
            .kind = .then_else,
            .node = step.node,
            .space = step.space,
        });
    }

    const advance = renderer.sibling(condition).?;

    assert(codes.first(advance) == last + 3);

    try renderer.token(last, .space);
    try renderer.token(last + 1, .space);
    try renderer.token(last + 2, .none);
    try renderer.then(&.{
        .{ .kind = .expression, .node = advance },
        .{
            .at = codes.last(advance) + 1,
            .kind = .then_else,
            .node = step.node,
            .space = step.space,
        },
    });
}

fn capture_render(renderer: *Renderer, open: u32) error{Overflow}!u32 {
    assert(renderer.codes.kind_at(open) == .pipe);

    const codes = &renderer.codes;
    var index = open + 1;

    try renderer.token(open, .none);

    if (codes.kind_at(index) == .star) {
        try renderer.token(index, .none);

        index += 1;
    }

    try renderer.name(index, .none, .preserve_when_shadowing);

    if (codes.kind_at(index + 1) == .comma) {
        try renderer.token(index + 1, .space);
        try renderer.name(index + 2, .none, .preserve_when_shadowing);

        index += 2;
    }

    assert(codes.kind_at(index + 1) == .pipe);

    return index + 1;
}

pub fn then_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const stream = &renderer.stream;
    const start = step.at + 1;
    const body = child_at(renderer, .{ .node = step.node, .start = start });
    const is_block = renderer.kind(body) == .block;
    const joined = codes.on_one_line(.{ .from = step.at, .to = start });
    const parted = !joined or codes.kind_at(start) == .text_line;
    const indented = !is_block and parted;

    assert(body > step.node);
    assert(codes.first(body) == start);

    if (indented) try stream.indent(.normal);

    const over_indented = is_block and stream.is_line_over_indented();

    if (over_indented) {
        stream.committing_disabled = true;

        try renderer.token(step.at, .newline);

        stream.committing_disabled = false;
    } else {
        try renderer.token(step.at, if (indented) .newline else .space);
    }

    const alternative = renderer.sibling(body);

    if (alternative) |node| {
        try renderer.then(&.{.{
            .at = @intFromBool(indented),
            .kind = .else_tail,
            .node = node,
            .space = step.space,
        }});
    }

    if (indented) try renderer.then(&.{.{ .kind = .dedent }});

    const spread: Space = if (indented) .newline else .space;

    try renderer.then(&.{.{
        .kind = .expression,
        .node = body,
        .space = if (alternative == null) step.space else spread,
    }});
}

fn child_at(renderer: *const Renderer, bounds: struct { node: u32, start: u32 }) u32 {
    assert(bounds.node > 0);
    assert(bounds.start > renderer.codes.first(bounds.node));

    var child = renderer.child_first(bounds.node).?;

    assert(child > bounds.node);

    for (0..child_count_max) |_| {
        if (renderer.codes.first(child) == bounds.start) return child;

        child = renderer.sibling(child).?;
    }

    unreachable;
}

pub fn else_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const start = codes.first(step.node);
    const captured = codes.kind_at(start - 1) == .pipe;
    const kind = renderer.kind(step.node);
    const bare = kind != .block and !is_control(kind);
    const hangs = step.at == 1 and bare;
    const indented = hangs or codes.kind_at(start) == .text_line;

    assert(step.at <= 1);

    if (captured) {
        assert(codes.kind_at(start - 4) == .else_keyword);

        try renderer.token(start - 4, .space);
        try renderer.token(start - 3, .none);
        try renderer.name(start - 2, .none, .preserve_when_shadowing);
    } else {
        assert(codes.kind_at(start - 1) == .else_keyword);
    }

    if (indented) {
        try renderer.stream.indent(.normal);
        try renderer.token(start - 1, .newline);
        try renderer.then(&.{
            .{ .kind = .expression, .node = step.node, .space = step.space },
            .{ .kind = .dedent },
        });
    } else {
        try renderer.token(start - 1, .space);
        try renderer.then(&.{
            .{ .kind = .expression, .node = step.node, .space = step.space },
        });
    }
}

fn is_control(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .@"for", .@"if", .@"switch", .@"while" => true,
        else => false,
    };
}

pub fn for_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .@"for");

    const open = try head_render(renderer, node);
    const input = renderer.child_first(node).?;
    const close = expression.arguments_close(renderer, open, input);

    assert(renderer.codes.kind_at(close + 1) == .pipe);

    try renderer.then(&.{
        .{ .at = close + 1, .kind = .for_tail, .node = node, .space = space },
    });

    try expression.arguments_render(renderer, &.{
        .first = input,
        .open = open,
        .space = .space,
    });
}

pub fn for_tail_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    var close = step.at + 1;

    assert(codes.kind_at(step.at) == .pipe);
    assert(renderer.kind(step.node) == .@"for");

    for (close..codes.last(step.node)) |_| {
        if (codes.kind_at(close) == .pipe) break;

        close += 1;
    }

    assert(codes.kind_at(close) == .pipe);

    const trailing = codes.kind_at(close - 1) == .comma;

    if (trailing) try renderer.stream.indent(.normal);

    try renderer.token(step.at, if (trailing) .newline else .none);

    for (step.at + 1..close) |index| {
        const position: u32 = @intCast(index);

        switch (codes.kind_at(position)) {
            .comma => try renderer.token(position, if (trailing) .newline else .space),
            .identifier => try renderer.name(position, .none, .preserve_when_shadowing),
            .star => try renderer.token(position, .none),
            else => unreachable,
        }
    }

    if (trailing) renderer.stream.dedent();

    try then_render(renderer, &.{
        .at = close,
        .kind = .then_else,
        .node = step.node,
        .space = step.space,
    });
}

pub fn switch_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .@"switch");

    const codes = &renderer.codes;
    const open = try head_render(renderer, node);
    const condition = renderer.child_first(node).?;
    const close = codes.last(condition) + 1;

    assert(codes.kind_at(close) == .paren_close);
    assert(codes.kind_at(close + 1) == .brace_open);

    try renderer.token(open, .none);
    try renderer.then(&.{
        .{ .kind = .expression, .node = condition },
        .{ .at = close, .kind = .token, .space = .space },
        .{ .at = close + 1, .kind = .switch_body, .node = node, .space = space },
    });
}

pub fn switch_body_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    assert(renderer.kind(step.node) == .@"switch");

    const codes = &renderer.codes;
    const stream = &renderer.stream;
    const close = codes.last(step.node);

    assert(codes.kind_at(step.at) == .brace_open);

    try stream.indent(.normal);

    const prong = renderer.sibling(renderer.child_first(step.node).?) orelse {
        try renderer.token(step.at, .none);

        stream.dedent();
        return renderer.token(close, step.space);
    };

    try renderer.token(step.at, .newline);
    try stream.space_push(.comma);
    try renderer.then(&.{
        .{ .kind = .expressions, .node = prong, .space = .comma },
        .{ .kind = .space_pop },
        .{ .at = close, .kind = .close, .space = step.space },
    });
}

pub fn case_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .switch_case);

    const codes = &renderer.codes;
    const arrow = arrow_of(renderer, node);
    const value = renderer.child_first(node).?;
    var index = codes.first(node);

    assert(codes.kind_at(arrow) == .arrow);

    if (codes.kind_at(index) == .inline_keyword) {
        try renderer.token(index, .maybe_space);

        index += 1;
    }

    const prong: Step = .{ .at = arrow, .kind = .prong, .node = node, .space = space };

    if (index + 1 == arrow) {
        if (codes.kind_at(index) == .else_keyword) {
            try renderer.token(index, .space);
            return renderer.then(&.{prong});
        }
    }

    const trailing = codes.kind_at(arrow - 1) == .comma;
    const commented = codes.has_comment(.{ .from = codes.first(value), .to = arrow });
    const spread = trailing or commented;

    if (!spread) {
        return renderer.then(&.{
            .{ .kind = .expressions, .node = value, .space = .comma_maybe_space },
            prong,
        });
    }

    try renderer.stream.space_push(.comma);
    try renderer.then(&.{
        .{ .kind = .expressions, .node = value, .space = .comma },
        .{ .kind = .space_pop },
        prong,
    });
}

fn arrow_of(renderer: *const Renderer, node: u32) u32 {
    assert(renderer.kind(node) == .switch_case);

    const codes = &renderer.codes;
    const target = renderer.child_last(node).?;
    const before = codes.first(target) - 1;

    assert(target > node);
    assert(before > codes.first(node));

    if (codes.kind_at(before) == .arrow) return before;

    assert(codes.kind_at(before) == .pipe);

    var index = before - 1;

    for (codes.first(node)..before) |_| {
        assert(index < before);

        if (codes.kind_at(index) == .arrow) return index;

        index -= 1;
    }

    unreachable;
}

pub fn prong_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const target = renderer.child_last(step.node).?;

    assert(codes.kind_at(step.at) == .arrow);
    assert(renderer.kind(step.node) == .switch_case);

    try renderer.token(step.at, .maybe_space);

    if (codes.first(target) > step.at + 1) {
        const close = try capture_render(renderer, step.at + 1);

        try renderer.token(close, .maybe_space);
    }

    try renderer.then(&.{.{ .kind = .expression, .node = target, .space = step.space }});
}

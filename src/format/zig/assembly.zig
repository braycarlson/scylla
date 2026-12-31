const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../zig.zig").Kind;
const Renderer = @import("render.zig").Renderer;
const Space = @import("render.zig").Space;
const Step = @import("render.zig").Step;
const child_count_max = @import("render.zig").child_count_max;
const delta_assembly = @import("stream.zig").delta_assembly;

const Parts = struct {
    clobbers: ?u32,
    colons: [3]?u32,
    input: ?u32,
    output: ?u32,
    template: u32,
};

pub fn assembly_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .@"asm");

    const codes = &renderer.codes;
    const stream = &renderer.stream;
    const close = codes.last(node);
    const parts = parts_of(renderer, node);
    const bare = parts.input == null and parts.output == null;

    for (codes.first(node)..codes.first(parts.template) - 1) |index| {
        try renderer.token(@intCast(index), .space);
    }

    try renderer.token(codes.first(parts.template) - 1, .none);
    try stream.indent_forced();
    try renderer.then(&.{.{ .at = close, .kind = .close, .space = space }});

    if (bare) {
        if (parts.clobbers) |clobbers| {
            const start = codes.first(clobbers);

            return renderer.then(&.{
                .{ .kind = .expression, .node = parts.template, .space = .space },
                .{ .at = start - 3, .kind = .token },
                .{ .at = start - 2, .kind = .token },
                .{ .at = start - 1, .kind = .token, .space = .maybe_space },
                .{ .kind = .expression, .node = clobbers },
            });
        }

        if (parts.colons[0] == null) {
            return renderer.then(&.{.{ .kind = .expression, .node = parts.template }});
        }
    }

    try renderer.then(&.{.{ .at = stream.delta, .kind = .delta }});

    if (parts.colons[2]) |colon| {
        try renderer.then(&.{
            .{ .at = colon, .kind = .token, .space = .maybe_space },
            .{ .kind = .expression, .node = parts.clobbers.? },
            .{ .kind = .indent_last_forced },
        });
    }

    if (parts.colons[1]) |colon| {
        try renderer.then(&.{
            .{ .at = colon, .kind = .assembly_colon, .node = parts.input orelse 0 },
        });
    }

    try renderer.then(&.{
        .{ .kind = .expression, .node = parts.template, .space = .newline },
        .{ .kind = .indent_last_forced },
        .{ .at = delta_assembly, .kind = .delta },
        .{ .at = parts.colons[0].?, .kind = .assembly_colon, .node = parts.output orelse 0 },
    });
}

fn parts_of(renderer: *const Renderer, node: u32) Parts {
    assert(renderer.kind(node) == .@"asm");

    const codes = &renderer.codes;
    const template = renderer.child_first(node).?;
    const output = operand_first(renderer, template, .asm_output);
    const input = operand_first(renderer, template, .asm_input);
    const last = renderer.child_last(node).?;

    const clobbers = switch (renderer.kind(last)) {
        .asm_input, .asm_output => null,
        else => if (last == template) null else last,
    };

    var parts: Parts = .{
        .clobbers = clobbers,
        .colons = @splat(null),
        .input = input,
        .output = output,
        .template = template,
    };

    const close = codes.last(node);
    const colon = codes.last(template) + 1;
    if (colon == close) return parts;

    assert(codes.kind_at(colon) == .colon);

    var second = colon + 1;

    if (output) |operand| {
        second = operands_end(renderer, operand);
        parts.colons[0] = colon;
    } else if (codes.has_comment(.{ .from = colon, .to = second })) {
        parts.colons[0] = colon;
    } else {
        assert(second <= close);
    }

    if (second == close) return parts;

    assert(codes.kind_at(second) == .colon);

    const reaches = input != null or
        clobbers != null or
        codes.has_comment(.{ .from = second, .to = second + 1 });

    if (reaches) {
        parts.colons[0] = colon;
        parts.colons[1] = second;
    }

    if (clobbers) |operand| parts.colons[2] = codes.first(operand) - 1;

    return parts;
}

fn operand_first(renderer: *const Renderer, template: u32, kind: Kind) ?u32 {
    assert(template > 0);
    assert(kind == .asm_input or kind == .asm_output);

    var held = renderer.sibling(template);

    for (0..child_count_max) |_| {
        const node = held orelse return null;
        if (renderer.kind(node) == kind) return node;

        held = renderer.sibling(node);
    }

    unreachable;
}

fn operands_end(renderer: *const Renderer, operand: u32) u32 {
    assert(operand > 0);

    const codes = &renderer.codes;
    const kind = renderer.kind(operand);
    var held = operand;

    assert(kind == .asm_input or kind == .asm_output);

    for (0..child_count_max) |_| {
        const next = renderer.sibling(held) orelse break;
        if (renderer.kind(next) != kind) break;

        held = next;
    }

    const after = codes.last(held) + 1;

    assert(after < codes.items.count());

    return after + @intFromBool(codes.kind_at(after) == .comma);
}

pub fn colon_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    assert(renderer.codes.kind_at(step.at) == .colon);
    assert(renderer.stream.delta == delta_assembly);

    if (step.node == 0) return renderer.token(step.at, .newline);

    try renderer.token(step.at, .space);
    try renderer.stream.indent_forced();
    try renderer.then(&.{
        .{ .kind = .assembly_operand, .node = step.node },
        .{ .kind = .dedent },
    });
}

pub fn operand_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const start = codes.first(step.node);
    const close = codes.last(step.node);
    const kind = renderer.kind(step.node);

    assert(kind == .asm_input or kind == .asm_output);
    assert(codes.kind_at(start) == .bracket_open);
    assert(codes.kind_at(close) == .paren_close);

    try renderer.token(start, .none);
    try renderer.name(start + 1, .none, .eagerly_unquote);
    try renderer.token(start + 2, .space);
    try renderer.token(start + 3, .space);
    try renderer.token(start + 4, .none);

    const next = if (renderer.sibling(step.node)) |node|
        (if (renderer.kind(node) == kind) node else null)
    else
        null;

    if (next) |node| {
        const after = codes.last(step.node) + 1;

        try renderer.then(&.{
            .{ .at = close, .kind = .token },
            .{ .at = after, .kind = .token, .space = .newline },
            .{ .at = codes.first(node), .kind = .newline_extra },
            .{ .kind = .assembly_operand, .node = node },
        });
    } else {
        try renderer.stream.space_push(.comma);
        try renderer.then(&.{
            .{ .at = close, .kind = .token, .space = .comma },
            .{ .kind = .space_pop },
        });
    }

    if (codes.kind_at(start + 5) == .minus_greater) try renderer.token(start + 5, .maybe_space);

    if (renderer.child_first(step.node)) |child| {
        try renderer.then(&.{.{ .kind = .expression, .node = child }});
    } else {
        try renderer.name(start + 5, .none, .eagerly_unquote);
    }
}

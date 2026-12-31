const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../zig.zig").Kind;
const Renderer = @import("render.zig").Renderer;
const Space = @import("render.zig").Space;
const Step = @import("render.zig").Step;
const array = @import("array.zig");
const assembly = @import("assembly.zig");
const child_count_max = @import("render.zig").child_count_max;
const control = @import("control.zig");
const declaration = @import("declaration.zig");
const pointer = @import("pointer.zig");

const Arguments = struct {
    first: ?u32,
    open: u32,
    space: Space,
};

const casts = [_][]const u8{
    "@ptrCast",
    "@alignCast",
    "@addrSpaceCast",
    "@constCast",
    "@volatileCast",
};

pub fn expression_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(node > 0);

    const codes = &renderer.codes;
    const start = codes.first(node);
    const kind = renderer.kind(node);

    assert(start < codes.items.count());

    switch (kind) {
        .identifier_node => try renderer.name(start, space, .preserve_when_shadowing),
        .anyframe_literal, .char_literal, .number_literal => try renderer.token(start, space),
        .string_literal, .unreachable_literal => try renderer.token(start, space),
        .multiline_string_literal => try text_render(renderer, node, space),
        .enum_literal => {
            try renderer.token(start, .none);
            try renderer.name(start + 1, space, .eagerly_unquote);
        },
        .error_value => {
            try renderer.token(start, .none);
            try renderer.token(start + 1, .none);
            try renderer.name(start + 2, space, .eagerly_unquote);
        },
        .block => try block_render(renderer, node, space),
        .@"comptime", .@"defer", .@"errdefer", .@"nosuspend", .@"resume", .@"suspend", .@"try" => {
            try renderer.token(start, .maybe_space);
            try operand_push(renderer, node, space);
        },
        .address_of, .bit_not, .bool_not, .negation, .negation_wrap, .optional_type => {
            try renderer.token(start, .none);
            try operand_push(renderer, node, space);
        },
        .anyframe_type => {
            try renderer.token(start, .none);
            try renderer.token(start + 1, .none);
            try operand_push(renderer, node, space);
        },
        .@"return" => {
            const operand = renderer.child_first(node);

            try renderer.token(start, if (operand == null) space else .maybe_space);

            if (operand != null) try operand_push(renderer, node, space);
        },
        .@"break", .@"continue" => try jump_render(renderer, node, space),
        .grouped_expression => {
            try renderer.stream.indent(.normal);
            try renderer.token(start, .none);
            try renderer.then(&.{
                .{ .kind = .expression, .node = renderer.child_first(node).? },
                .{ .at = codes.last(node), .kind = .close, .space = space },
            });
        },
        else => try expression_suffixed_render(renderer, node, space),
    }
}

fn expression_suffixed_render(
    renderer: *Renderer,
    node: u32,
    space: Space,
) error{Overflow}!void {
    assert(node > 0);

    const codes = &renderer.codes;
    const last = codes.last(node);

    assert(last >= codes.first(node));

    switch (renderer.kind(node)) {
        .deref => try renderer.then(&.{
            .{ .kind = .expression, .node = renderer.child_first(node).? },
            .{ .at = last, .kind = .token, .space = space },
        }),
        .unwrap_optional => try renderer.then(&.{
            .{ .kind = .expression, .node = renderer.child_first(node).? },
            .{ .at = last - 1, .kind = .token },
            .{ .at = last, .kind = .token, .space = space },
        }),
        .field_access => try field_access_render(renderer, node, space),
        .call => {
            const callee = renderer.child_first(node).?;

            try renderer.then(&.{
                .{ .kind = .expression, .node = callee },
                .{ .kind = .arguments, .node = node, .space = space },
            });
        },
        .array_access => try renderer.then(&.{
            .{ .kind = .expression, .node = renderer.child_first(node).? },
            .{ .kind = .index, .node = node, .space = space },
        }),
        .slice => try slice_render(renderer, node, space),
        .builtin_call => try builtin_render(renderer, node, space),
        .array_type => try array_type_render(renderer, node, space),
        .ptr_type => try pointer.pointer_render(renderer, node, space),
        .array_init, .array_init_dot => try array.array_render(renderer, node, space),
        .struct_init, .struct_init_dot => try initializer_render(renderer, node, space),
        .container_decl, .tagged_union => {
            try declaration.container_render(renderer, node, space);
        },
        .error_set_decl => try error_set_render(renderer, node, space),
        .fn_proto => try declaration.proto_render(renderer, node, space),
        .@"asm" => try assembly.assembly_render(renderer, node, space),
        .@"for" => try control.for_render(renderer, node, space),
        .@"if", .@"while" => try control.while_render(renderer, node, space),
        .@"switch" => try control.switch_render(renderer, node, space),
        .switch_case => try control.case_render(renderer, node, space),
        .assign_destructure => try destructure_render(renderer, node, space),
        .var_decl => try declaration.variable_render(renderer, node, space),
        else => try operation_render(renderer, node, space),
    }
}

fn operand_push(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(node > 0);

    const operand = renderer.child_first(node).?;

    assert(operand > node);
    assert(renderer.sibling(operand) == null);

    try renderer.then(&.{.{ .kind = .expression, .node = operand, .space = space }});
}

fn text_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .multiline_string_literal);

    const codes = &renderer.codes;
    const stream = &renderer.stream;
    const first = codes.first(node);
    const last = codes.last(node);

    assert(codes.kind_at(first) == .text_line);
    assert(codes.kind_at(last) == .text_line);

    if (!stream.line_empty) try stream.newline();

    for (first..last) |index| try renderer.token(@intCast(index), .newline);

    if (space == .skip) {
        try renderer.token(last, .skip);
        try stream.newline();
    } else {
        try renderer.token(last, .newline);
    }

    const next = last + 1;
    const kind_next = codes.kind_at(next);

    if (kind_next != .colon) stream.dedent_past_text();

    switch (space) {
        .comma, .semicolon => |held| {
            const wanted: Kind = if (held == .comma) .comma else .semicolon;
            if (kind_next != wanted) return;

            try stream.write(codes.text(next));

            stream.space_mode_start(if (held == .comma) .comma else .semicolon);

            try renderer.spaced(next, .newline);
        },
        .comma_maybe_space => {
            if (kind_next == .comma) try renderer.token(next, .maybe_space);
        },
        .comma_space => {
            if (kind_next == .comma) try renderer.token(next, .space);
        },
        .maybe_space, .newline, .none, .skip, .space => {},
    }
}

fn block_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .block);

    const codes = &renderer.codes;
    const stream = &renderer.stream;
    const close = codes.last(node);
    var open = codes.first(node);

    if (codes.kind_at(open) == .identifier) {
        try renderer.name(open, .none, .eagerly_unquote);
        try renderer.token(open + 1, .space);

        open += 2;
    }

    assert(codes.kind_at(open) == .brace_open);

    try stream.indent(.normal);

    const statement = renderer.child_first(node) orelse {
        try renderer.token(open, .none);

        stream.dedent();
        return renderer.token(close, space);
    };

    try renderer.token(open, .newline);
    try renderer.then(&.{
        .{ .kind = .statement, .node = statement, .space = .none },
        .{ .at = close, .kind = .close, .space = space },
    });
}

pub fn statement_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const node = step.node;
    const codes = &renderer.codes;

    assert(node > 0);
    assert(step.space == .none or step.space == .newline);

    if (step.space == .newline) try renderer.newline_extra(codes.first(node));

    try renderer.stream.space_push(.semicolon);

    if (renderer.sibling(node)) |next| {
        try renderer.then(&.{.{ .kind = .statement, .node = next, .space = .newline }});
    }

    try renderer.then(&.{
        .{ .kind = .expression, .node = node, .space = .semicolon },
        .{ .kind = .space_pop },
    });
}

fn jump_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .@"break" or renderer.kind(node) == .@"continue");

    const codes = &renderer.codes;
    const start = codes.first(node);
    const operand = renderer.child_first(node);
    const before_operand: Space = if (operand == null) space else .maybe_space;
    const last = if (operand) |held| codes.first(held) - 1 else codes.last(node);
    const labelled = last > start;

    assert(last == start or last == start + 2);

    try renderer.token(start, if (labelled) .space else before_operand);

    if (labelled) {
        try renderer.token(start + 1, .none);
        try renderer.name(start + 2, before_operand, .eagerly_unquote);
    }

    if (operand != null) try operand_push(renderer, node, space);
}

fn field_access_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .field_access);

    const codes = &renderer.codes;
    const base = renderer.child_first(node).?;
    const last = codes.last(base);
    const field = codes.last(node);
    const joined = codes.on_one_line(.{ .from = last, .to = field });
    const numbered = codes.kind_at(last) == .number and joined;

    assert(field == last + 2);

    try renderer.stream.indent(.field_access);
    try renderer.then(&.{
        .{ .kind = .expression, .node = base, .space = if (numbered) .space else .none },
        .{ .at = field, .kind = .field_tail, .space = space },
    });
}

pub fn field_tail_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const field = step.at;
    const last = field - 2;
    const joined = codes.on_one_line(.{ .from = last, .to = field });
    const parted = !joined and !codes.has_comment(.{ .from = last, .to = field - 1 });

    assert(codes.kind_at(field - 1) == .dot);
    assert(codes.kind_at(field) == .identifier);

    if (parted) try renderer.stream.newline();

    try renderer.token(field - 1, .none);
    try renderer.name(field, step.space, .eagerly_unquote);

    renderer.stream.dedent();
}

fn operation_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(node > 0);

    const left = renderer.child_first(node).?;
    const right = renderer.sibling(left);

    assert(left > node);
    assert(renderer.codes.first(left) == renderer.codes.first(node));

    const joined = switch (renderer.kind(node)) {
        .error_union, .for_range, .switch_range => true,
        else => false,
    };

    if (!joined) {
        return renderer.then(&.{
            .{ .kind = .expression, .node = left, .space = .space },
            .{ .kind = .operation_tail, .node = node, .space = space },
        });
    }

    const operator = renderer.codes.last(left) + 1;

    if (right) |operand| {
        return renderer.then(&.{
            .{ .kind = .expression, .node = left },
            .{ .at = operator, .kind = .token, .space = dots_space(renderer, operator) },
            .{ .kind = .expression, .node = operand, .space = space },
        });
    }

    return renderer.then(&.{
        .{ .kind = .expression, .node = left },
        .{ .at = operator, .kind = .token, .space = space },
    });
}

fn dots_space(renderer: *const Renderer, operator: u32) Space {
    const codes = &renderer.codes;

    assert(operator + 1 < codes.items.count());
    assert(codes.kind_at(operator) != .text_line);

    const merges = codes.kind_at(operator) == .dot_dot and codes.kind_at(operator + 1) == .dot;

    return if (merges) .space else .none;
}

pub fn operation_tail_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const stream = &renderer.stream;
    const left = renderer.child_first(step.node).?;
    const right = renderer.sibling(left).?;
    const operator = codes.last(left) + 1;
    const kind = renderer.kind(step.node);

    assert(operator < codes.first(right));
    assert(renderer.sibling(right) == null);

    if (kind == .@"catch") {
        const fallback = codes.first(right);
        const last = fallback - 1;
        const joined = codes.on_one_line(.{ .from = operator, .to = fallback }) and
            codes.kind_at(fallback) != .text_line;

        try stream.indent(.normal);

        if (last > operator) {
            try renderer.token(operator, .space);
            try renderer.token(operator + 1, .none);
            try renderer.name(operator + 2, .none, .preserve_when_shadowing);
        }

        try renderer.token(last, if (joined) .space else .newline);
    } else {
        try stream.indent(if (is_assignment(kind)) .after_equals else .operation);
        try renderer.token(operator, renderer.value_space(operator));
    }

    try renderer.then(&.{
        .{ .kind = .expression, .node = right, .space = step.space },
        .{ .kind = .dedent },
    });
}

fn is_assignment(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .assign,
        .assign_add,
        .assign_add_sat,
        .assign_add_wrap,
        .assign_bit_and,
        .assign_bit_or,
        .assign_bit_xor,
        .assign_destructure,
        .assign_div,
        .assign_mod,
        .assign_mul,
        .assign_mul_sat,
        .assign_mul_wrap,
        .assign_shl,
        .assign_shl_sat,
        .assign_shr,
        .assign_sub,
        .assign_sub_sat,
        .assign_sub_wrap,
        => true,
        else => false,
    };
}

fn destructure_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .assign_destructure);

    const codes = &renderer.codes;
    const start = codes.first(node);
    const before = if (start == 0) start else start - 1;

    assert(before <= start);

    for ([_]u32{ start, before }) |index| {
        if (codes.kind_at(index) != .comptime_keyword) continue;

        try renderer.token(index, .maybe_space);
        break;
    }

    try renderer.then(&.{
        .{ .kind = .destructure_target, .node = renderer.child_first(node).?, .space = space },
    });
}

pub fn destructure_target_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const next = renderer.sibling(step.node).?;
    const final = renderer.sibling(next) == null;

    assert(step.node > 0);
    assert(next > step.node);

    try renderer.then(&.{
        .{
            .kind = .expression,
            .node = step.node,
            .space = if (final) .maybe_space else .comma_maybe_space,
        },
        .{
            .kind = if (final) .field_value else .destructure_target,
            .node = next,
            .space = step.space,
        },
    });
}

pub fn expressions_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const node = step.node;
    const follows = step.at == 1 and step.space == .comma;
    const after = codes.last(node) + 1;
    const next = after + @intFromBool(codes.kind_at(after) == .comma);
    const final = codes.kind_at(next) == .arrow or codes.kind_at(next) == .brace_close;

    assert(step.at <= 1);
    assert(step.space == .comma or step.space == .comma_maybe_space);

    if (follows) try renderer.newline_extra(codes.first(node));

    if (!final) {
        try renderer.then(&.{.{
            .at = 1,
            .kind = .expressions,
            .node = renderer.sibling(node).?,
            .space = step.space,
        }});
    }

    try renderer.then(&.{.{ .kind = .expression, .node = node, .space = step.space }});
}

pub fn arguments_render(renderer: *Renderer, arguments: *const Arguments) error{Overflow}!void {
    const codes = &renderer.codes;
    const open = arguments.open;
    const close = arguments_close(renderer, open, arguments.first);

    assert(codes.kind_at(open) == .paren_open);
    assert(codes.kind_at(close) == .paren_close);

    try renderer.stream.indent(.normal);

    const first = arguments.first orelse {
        try renderer.token(open, .none);

        renderer.stream.dedent();
        return renderer.token(close, arguments.space);
    };

    const trailing = codes.kind_at(close - 1) == .comma;

    try renderer.token(open, if (trailing) .newline else .none);
    try renderer.then(&.{
        .{ .at = @intFromBool(trailing), .kind = .argument, .node = first },
        .{ .at = close, .kind = .close, .space = arguments.space },
    });
}

pub fn arguments_close(renderer: *const Renderer, open: u32, first: ?u32) u32 {
    assert(renderer.codes.kind_at(open) == .paren_open);
    assert(first == null or first.? > 0);

    const codes = &renderer.codes;
    var held = first orelse return open + 1;

    assert(codes.kind_at(open) == .paren_open);
    assert(codes.first(held) == open + 1);

    for (0..child_count_max) |_| {
        const after = codes.last(held) + 1;
        const close = after + @intFromBool(codes.kind_at(after) == .comma);

        assert(close > open);

        if (codes.kind_at(close) == .paren_close) return close;

        held = renderer.sibling(held).?;
    }

    unreachable;
}

pub fn argument_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const node = step.node;
    const trailing = step.at == 1;
    const comma = codes.last(node) + 1;
    const final = if (trailing)
        codes.kind_at(comma + 1) == .paren_close
    else
        codes.kind_at(comma) == .paren_close;

    assert(step.at <= 1);
    assert(comma < codes.items.count());

    const follows = trailing and step.space == .newline;
    if (follows) try renderer.newline_extra(codes.first(node));

    if (!final) {
        return renderer.then(&.{
            .{ .kind = .expression, .node = node },
            .{ .at = comma, .kind = .token, .space = if (trailing) .newline else .maybe_space },
            .{
                .at = step.at,
                .kind = .argument,
                .node = renderer.sibling(node).?,
                .space = .newline,
            },
        });
    }

    if (!trailing) return renderer.then(&.{.{ .kind = .expression, .node = node }});

    try renderer.stream.space_push(.comma);

    try renderer.then(&.{
        .{ .kind = .expression, .node = node, .space = .comma },
        .{ .kind = .space_pop },
    });
}

pub fn call_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    assert(renderer.kind(step.node) == .call);

    const callee = renderer.child_first(step.node).?;

    assert(callee > step.node);

    try arguments_render(renderer, &.{
        .first = renderer.sibling(callee),
        .open = renderer.codes.last(callee) + 1,
        .space = step.space,
    });
}

fn builtin_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .builtin_call);

    const codes = &renderer.codes;
    const start = codes.first(node);
    const text = codes.text(cast_canonical(renderer, node));
    const first = renderer.child_first(node);
    const inverted = std.mem.eql(u8, text, "@enumFromInt");

    assert(codes.kind_at(start) == .builtin);

    const renamed = if (inverted)
        "@fromBackingInt(@intCast"
    else if (std.mem.eql(u8, text, "@intFromEnum"))
        "@backingInt"
    else
        text;

    try renderer.stream.write(renamed);
    try renderer.spaced(start, .none);

    if (inverted) {
        const close = arguments_close(renderer, start + 1, first);

        try renderer.then(&.{
            .{ .kind = .paren_close },
            .{ .at = close, .kind = .space_after, .space = space },
        });
    }

    try arguments_render(renderer, &.{
        .first = first,
        .open = start + 1,
        .space = if (inverted) .skip else space,
    });
}

fn cast_canonical(renderer: *const Renderer, node: u32) u32 {
    assert(renderer.kind(node) == .builtin_call);

    const codes = &renderer.codes;
    const start = codes.first(node);
    const argument = renderer.child_first(node) orelse return start;

    assert(codes.kind_at(start) == .builtin);

    if (renderer.sibling(argument) != null) return start;

    const cast = cast_of(renderer, start) orelse return start;
    var held: [casts.len]?u32 = @splat(null);
    var skipped: u32 = 0;
    var before = start;

    held[cast] = start;

    for (0..casts.len) |_| {
        if (before < 2) break;

        before -= 2;

        const position = cast_of(renderer, before) orelse break;
        if (held[position] != null) return start;
        if (codes.has_comment(.{ .from = before, .to = before + 2 })) return start;

        held[position] = before;
        skipped += 1;
    }

    var after = start + 2;

    for (0..casts.len) |_| {
        if (codes.has_comment(.{ .from = after - 2, .to = after })) return start;

        const position = cast_of(renderer, after) orelse break;
        if (held[position] != null) return start;

        held[position] = after;
        after += 2;
    }

    for (held) |slot| {
        const token = slot orelse continue;
        if (skipped == 0) return token;

        skipped -= 1;
    }

    unreachable;
}

fn cast_of(renderer: *const Renderer, index: u32) ?u32 {
    const codes = &renderer.codes;

    assert(index < codes.items.count());
    assert(casts.len < std.math.maxInt(u8));

    if (codes.kind_at(index) != .builtin) return null;

    for (casts, 0..) |cast, position| {
        if (std.mem.eql(u8, codes.text(index), cast)) return @intCast(position);
    }

    return null;
}

fn slice_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .slice);

    const sliced = renderer.child_first(node).?;

    assert(sliced > node);

    try renderer.then(&.{
        .{ .kind = .expression, .node = sliced },
        .{ .kind = .slice_tail, .node = node, .space = space },
    });
}

pub fn slice_tail_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    assert(renderer.kind(step.node) == .slice);

    const codes = &renderer.codes;
    const start = renderer.sibling(renderer.child_first(step.node).?).?;
    const dots = codes.last(start) + 1;
    const second = renderer.sibling(start);
    const bounded = if (second) |node| codes.first(node) == dots + 1 else false;
    const end = if (bounded) second else null;
    const sentinel = if (bounded) renderer.sibling(second.?) else second;
    const spaced = is_slice_spaced(renderer, start) or
        (bounded and is_slice_spaced(renderer, second.?));

    assert(codes.kind_at(dots) == .dot_dot);

    const end_space: Space = if (sentinel == null) .none else .space;
    const bounded_space: Space = if (spaced) .maybe_space else dots_space(renderer, dots);
    const dots_after = if (end == null) end_space else bounded_space;

    try renderer.token(codes.first(start) - 1, .none);
    try renderer.then(&.{.{ .at = codes.last(step.node), .kind = .token, .space = step.space }});

    if (sentinel) |node| {
        try renderer.then(&.{
            .{ .at = codes.first(node) - 1, .kind = .token },
            .{ .kind = .expression, .node = node },
        });
    }

    if (end) |node| {
        try renderer.then(&.{.{ .kind = .expression, .node = node, .space = end_space }});
    }

    try renderer.then(&.{
        .{ .kind = .expression, .node = start, .space = if (spaced) .space else .none },
        .{ .at = dots, .kind = .token, .space = dots_after },
    });
}

fn is_slice_spaced(renderer: *const Renderer, node: u32) bool {
    assert(node > 0);

    return switch (renderer.kind(node)) {
        .add,
        .add_wrap,
        .array_cat,
        .bang_equal_node,
        .bit_and,
        .bit_or,
        .bit_xor,
        .bool_and,
        .bool_or,
        .@"catch",
        .div,
        .equal_equal_node,
        .error_union,
        .greater_or_equal,
        .greater_than,
        .less_or_equal,
        .less_than,
        .merge_error_sets,
        .mod,
        .mul,
        .mul_wrap,
        .@"orelse",
        .shl,
        .shr,
        .sub,
        .sub_wrap,
        => true,
        else => false,
    };
}

pub fn index_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    assert(renderer.kind(step.node) == .array_access);

    const codes = &renderer.codes;
    const operand = renderer.sibling(renderer.child_first(step.node).?).?;
    const open = codes.first(operand) - 1;
    const close = codes.last(operand) + 1;

    assert(codes.kind_at(open) == .bracket_open);
    assert(codes.kind_at(close) == .bracket_close);

    if (!codes.on_one_line(.{ .from = open, .to = close })) {
        return index_finish(renderer, step, .newline);
    }

    if (renderer.is_joined()) return index_finish(renderer, step, .none);
    if (renderer.stream.disabled != null) return index_finish(renderer, step, .newline);

    try renderer.then(&.{.{ .kind = .index_probed, .node = step.node, .space = step.space }});

    renderer.stream.probe_start(.held);

    try renderer.probe_start(&.{.{ .kind = .expression, .node = operand }});
}

pub fn index_probed(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    assert(renderer.kind(step.node) == .array_access);

    const probe = renderer.probe_end();
    if (probe.broken) return index_finish(renderer, step, .newline);

    renderer.joined = renderer.step_count() + 1;

    try index_finish(renderer, step, .none);

    assert(renderer.is_joined());
}

fn index_finish(renderer: *Renderer, step: *const Step, inner: Space) error{Overflow}!void {
    const codes = &renderer.codes;
    const operand = renderer.sibling(renderer.child_first(step.node).?).?;

    assert(inner == .newline or inner == .none);
    assert(operand > step.node);

    try renderer.stream.indent(.normal);
    try renderer.token(codes.first(operand) - 1, inner);
    try renderer.then(&.{
        .{ .kind = .expression, .node = operand, .space = inner },
        .{ .at = codes.last(operand) + 1, .kind = .close, .space = step.space },
    });
}

fn array_type_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .array_type);

    const codes = &renderer.codes;
    const step: Step = .{ .kind = .array_type_probed, .node = node, .space = space };
    const count = renderer.child_first(node).?;
    const second = renderer.sibling(count).?;
    const element = renderer.sibling(second) orelse second;
    const open = codes.first(node);
    const close = codes.first(element) - 1;

    assert(codes.kind_at(open) == .bracket_open);
    assert(codes.kind_at(close) == .bracket_close);

    if (!codes.on_one_line(.{ .from = open, .to = close })) {
        return array_type_finish(renderer, &step, .newline);
    }

    if (renderer.is_joined()) return array_type_finish(renderer, &step, .none);
    if (renderer.stream.disabled != null) return array_type_finish(renderer, &step, .newline);

    try renderer.then(&.{step});

    renderer.stream.probe_start(.held);

    if (second == element) {
        try renderer.probe_start(&.{.{ .kind = .expression, .node = count }});
    } else {
        try renderer.probe_start(&.{
            .{ .kind = .expression, .node = count },
            .{ .kind = .expression, .node = second },
        });
    }
}

pub fn array_type_probed(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    assert(renderer.kind(step.node) == .array_type);

    const probe = renderer.probe_end();
    if (probe.broken) return array_type_finish(renderer, step, .newline);

    renderer.joined = renderer.step_count() + 2;

    try array_type_finish(renderer, step, .none);

    assert(renderer.is_joined());
}

fn array_type_finish(renderer: *Renderer, step: *const Step, inner: Space) error{Overflow}!void {
    const codes = &renderer.codes;
    const count = renderer.child_first(step.node).?;
    const second = renderer.sibling(count).?;
    const element = renderer.sibling(second) orelse second;

    assert(inner == .newline or inner == .none);
    assert(element >= second);

    try renderer.stream.indent(.normal);
    try renderer.token(codes.first(step.node), inner);
    try renderer.then(&.{
        .{ .at = codes.first(element) - 1, .kind = .close },
        .{ .kind = .expression, .node = element, .space = step.space },
    });

    if (second != element) {
        try renderer.then(&.{
            .{ .at = codes.first(second) - 1, .kind = .token, .space = inner },
            .{ .kind = .expression, .node = second, .space = inner },
        });
    }

    try renderer.then(&.{.{ .kind = .expression, .node = count, .space = inner }});
}

fn initializer_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(node > 0);

    const body: Step = .{ .kind = .initializer_body, .node = node, .space = space };

    if (renderer.kind(node) == .struct_init) {
        const type_of = renderer.child_first(node).?;

        return renderer.then(&.{ .{ .kind = .expression, .node = type_of }, body });
    }

    assert(renderer.kind(node) == .struct_init_dot);

    try renderer.token(renderer.codes.first(node), .none);
    try renderer.then(&.{body});
}

pub fn initializer_body_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const typed = renderer.kind(step.node) == .struct_init;
    const head = renderer.child_first(step.node);
    const open = if (typed) codes.last(head.?) + 1 else codes.first(step.node) + 1;
    const close = codes.last(step.node);

    assert(codes.kind_at(open) == .brace_open);
    assert(codes.kind_at(close) == .brace_close);

    const value = (if (typed) renderer.sibling(head.?) else head) orelse {
        try renderer.stream.indent(.normal);
        try renderer.token(open, .none);

        renderer.stream.dedent();
        return renderer.token(close, step.space);
    };

    const trailing = codes.kind_at(close - 1) == .comma;
    const spread = trailing or codes.has_comment(.{ .from = open, .to = close });

    if (spread) try renderer.stream.indent(.normal);

    try renderer.token(open, if (spread) .newline else .space);
    try renderer.then(&.{
        .{ .at = @intFromBool(spread), .kind = .initializer_field, .node = value },
        .{ .at = close, .kind = if (spread) .close else .token, .space = step.space },
    });
}

pub fn initializer_field_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const start = codes.first(step.node);
    const spread = step.at == 1;
    const follows = spread and step.space == .newline;

    assert(step.at <= 1);
    assert(codes.kind_at(start - 1) == .equal);

    if (follows) try renderer.newline_extra(start - 3);

    try renderer.token(start - 3, .none);
    try renderer.name(start - 2, .space, .eagerly_unquote);
    try renderer.token(start - 1, .maybe_space);

    if (renderer.sibling(step.node)) |next| {
        try renderer.then(&.{
            .{ .at = step.at, .kind = .initializer_field, .node = next, .space = .newline },
        });
    }

    if (!spread) {
        return renderer.then(&.{
            .{ .kind = .expression, .node = step.node, .space = .comma_space },
        });
    }

    try renderer.stream.space_push(.comma);
    try renderer.then(&.{
        .{ .kind = .expression, .node = step.node, .space = .comma },
        .{ .kind = .space_pop },
    });
}

fn error_set_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .error_set_decl);

    const codes = &renderer.codes;
    const open = codes.first(node) + 1;
    const close = codes.last(node);
    const trailing = codes.kind_at(close - 1) == .comma;
    const documented = codes.has_doc(.{ .from = open + 1, .to = close });
    const commented = codes.has_comment(.{ .from = open, .to = close });
    const spread = trailing or documented or commented;

    assert(codes.kind_at(open) == .brace_open);

    try renderer.token(open - 1, .none);

    if (spread) {
        try error_set_spread(renderer, .{ .close = close, .open = open });
    } else if (close - open <= 2) {
        try renderer.token(open, .none);

        if (open + 1 < close) try renderer.name(open + 1, .none, .eagerly_unquote);
    } else {
        try renderer.token(open, .space);

        for (open + 1..close) |index| {
            const position: u32 = @intCast(index);
            const named = codes.kind_at(position) == .identifier;

            if (named) try renderer.name(position, .comma_space, .eagerly_unquote);
        }
    }

    try renderer.token(close, space);
}

fn error_set_spread(
    renderer: *Renderer,
    bounds: struct { close: u32, open: u32 },
) error{Overflow}!void {
    const codes = &renderer.codes;
    const stream = &renderer.stream;

    assert(codes.kind_at(bounds.open) == .brace_open);
    assert(bounds.open < bounds.close);

    try stream.indent(.normal);
    try renderer.token(bounds.open, .newline);

    for (bounds.open + 1..bounds.close) |index| {
        const position: u32 = @intCast(index);
        if (codes.kind_at(position) == .comma) continue;
        if (position > bounds.open + 1) try renderer.newline_extra(position);

        if (codes.kind_at(position) == .doc_comment) {
            try renderer.token(position, .newline);
        } else {
            try stream.space_push(.comma);
            try renderer.name(position, .comma, .eagerly_unquote);

            stream.space_pop();
        }
    }

    stream.dedent();
}

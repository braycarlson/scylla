const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("unit.zig").Kind;
const Unit = @import("unit.zig").Unit;
const has_attributes_any = @import("attribute.zig").has_attributes_any;
const is_single_line = @import("text.zig").is_single_line;
const trimmed_last_line_width = @import("text.zig").trimmed_last_line_width;

pub fn allows_lines(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    const held = unwrapped(unit, node);

    return switch (unit.kind(held)) {
        .expr_async,
        .expr_block,
        .expr_loop,
        .expr_match,
        .expr_struct,
        .expr_try_block,
        .expr_unsafe,
        => true,
        else => false,
    };
}

pub fn is_assignment(unit: *const Unit, node: u32) bool {
    if (unit.kind(node) == .expr_assign) return true;
    if (unit.kind(node) != .expr_binary) return false;

    return is_assignment_token(unit.raw[operator_of(unit, node)]);
}

fn is_assignment_token(kind: Kind) bool {
    return switch (kind) {
        .ampersand_equal,
        .caret_equal,
        .equal,
        .greater_greater_equal,
        .less_less_equal,
        .minus_equal,
        .or_equal,
        .percent_equal,
        .plus_equal,
        .slash_equal,
        .star_equal,
        => true,
        else => false,
    };
}

pub fn is_block_like(
    unit: *const Unit,
    text: []const u8,
    options: struct { node: u32, tab_spaces: u32 },
) bool {
    assert(options.node < unit.nodes.len);
    assert(text.len > 0);
    assert(options.tab_spaces > 0);

    var held = options.node;

    return for (0..unit.nodes.len) |_| {
        switch (unit.kind(held)) {
            .expr_array,
            .expr_async,
            .expr_block,
            .expr_call,
            .expr_const,
            .expr_for_loop,
            .expr_if,
            .expr_loop,
            .expr_macro,
            .expr_match,
            .expr_method_call,
            .expr_struct,
            .expr_try_block,
            .expr_unsafe,
            .expr_while,
            => break !is_single_line(text),
            .expr_binary => {
                if (is_assignment(unit, held)) break false;

                held = unit.part_last(held).?;
            },
            .expr_closure, .expr_index, .expr_paren, .expr_try, .expr_unary => {
                held = unit.part_last(held).?;
            },
            .expr_yield => held = unit.part(held) orelse break false,
            .expr_lit => {
                if (is_single_line(text)) break false;
                break trimmed_last_line_width(text) <= options.tab_spaces;
            },
            else => break false,
        }
    } else false;
}

pub fn is_chain(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    return switch (unit.kind(node)) {
        .expr_await, .expr_field, .expr_method_call, .expr_try => true,
        else => false,
    };
}

pub fn is_control(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    return switch (unit.kind(node)) {
        .expr_for_loop, .expr_if, .expr_loop, .expr_while => true,
        else => false,
    };
}

pub fn is_forced(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    return is_control(unit, unwrapped(unit, node));
}

pub fn is_method_call(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    return unit.kind(unwrapped(unit, node)) == .expr_method_call;
}

pub fn is_nested_call(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    return switch (unit.kind(unwrapped(unit, node))) {
        .expr_call, .expr_macro => true,
        else => false,
    };
}

pub fn is_simple(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    var at = node;

    return for (0..unit.nodes.len) |_| {
        const inner = switch (unit.kind(at)) {
            .attribute, .expr_lit, .ident, .index => false,
            .expr_path => blk: {
                if (!is_simple_path(unit, at)) break false;
                break :blk false;
            },
            .expr_cast,
            .expr_field,
            .expr_index,
            .expr_raw_addr,
            .expr_reference,
            .expr_repeat,
            .expr_try,
            .expr_unary,
            => true,
            else => blk: {
                if (!unit.kind(at).is_type()) break false;
                break :blk false;
            },
        };

        at = unit.following(.{ .node = at, .root = node }, inner) orelse break true;
    } else false;
}

fn is_simple_path(unit: *const Unit, node: u32) bool {
    assert(unit.kind(node) == .expr_path);

    const held = unit.nodes[node];
    if (held.token_end - held.token_start == 1) return true;
    if (unit.raw[unit.code_first(node)] == .less) return false;
    if (unit.raw[unit.code_first(node)] == .colon_colon) return false;

    const path = unit.child_of(node, .path) orelse return false;
    const segment = unit.child_first(path) orelse return false;

    return unit.sibling(segment) == null;
}

pub fn is_statement_like(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    return switch (unit.kind(node)) {
        .expr_block,
        .expr_for_loop,
        .expr_if,
        .expr_loop,
        .expr_match,
        .expr_try_block,
        .expr_unsafe,
        .expr_while,
        => true,
        else => false,
    };
}

pub fn leftmost(unit: *const Unit, node: u32) u32 {
    assert(node < unit.nodes.len);

    var held = node;

    for (0..unit.nodes.len) |_| {
        const descends = switch (unit.kind(held)) {
            .expr_assign,
            .expr_binary,
            .expr_call,
            .expr_cast,
            .expr_field,
            .expr_index,
            .expr_try,
            => true,
            .expr_range => unit.raw[unit.code_first(held)] != .dot_dot and
                unit.raw[unit.code_first(held)] != .dot_dot_equal,
            else => false,
        };

        if (!descends) break;

        held = unit.part(held).?;
    }

    assert(held >= node);

    return held;
}

pub fn operator_of(unit: *const Unit, node: u32) u32 {
    assert(unit.kind(node) == .expr_binary or unit.kind(node) == .expr_assign);

    const left = unit.part(node).?;
    const held = unit.next(unit.last(left));

    assert(held < unit.last(node));

    return held;
}

pub fn overflows(unit: *const Unit, node: u32, sole: bool) bool {
    assert(node < unit.nodes.len);

    var held = node;

    return for (0..unit.nodes.len) |_| {
        if (has_attributes_any(unit, held)) break false;

        switch (unit.kind(held)) {
            .expr_async,
            .expr_block,
            .expr_closure,
            .expr_try_block,
            .expr_unsafe,
            => break true,
            .expr_array,
            .expr_call,
            .expr_for_loop,
            .expr_if,
            .expr_loop,
            .expr_macro,
            .expr_match,
            .expr_method_call,
            .expr_struct,
            .expr_tuple,
            .expr_while,
            => break sole,
            else => {},
        }

        held = unwrapped_once(unit, held) orelse break false;
    } else false;
}

pub fn overflows_pattern(unit: *const Unit, node: u32, sole: bool) bool {
    assert(node < unit.nodes.len);

    var held = node;

    return for (0..unit.nodes.len) |_| {
        switch (unit.kind(held)) {
            .expr_path, .pat_struct, .pat_tuple, .pat_tuple_struct => break sole,
            .pat_reference => held = unit.part_last(held).?,
            else => break false,
        }
    } else false;
}

pub fn overflows_type(unit: *const Unit, node: u32, sole: bool) bool {
    assert(node < unit.nodes.len);

    var held = node;

    return for (0..unit.nodes.len) |_| {
        switch (unit.kind(held)) {
            .type_tuple => break sole,
            .type_ptr, .type_reference => held = unit.part_last(held).?,
            else => break false,
        }
    } else false;
}

fn unwrapped(unit: *const Unit, node: u32) u32 {
    assert(node < unit.nodes.len);

    var held = node;

    for (0..unit.nodes.len) |_| held = unwrapped_once(unit, held) orelse break;

    assert(held >= node);

    return held;
}

fn unwrapped_once(unit: *const Unit, node: u32) ?u32 {
    assert(node < unit.nodes.len);

    return switch (unit.kind(node)) {
        .expr_cast, .expr_raw_addr, .expr_reference, .expr_try, .expr_unary => unit.part(node),
        else => null,
    };
}

pub fn vetoes_block(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    return switch (unit.kind(node)) {
        .expr_assign,
        .expr_binary,
        .expr_call,
        .expr_cast,
        .expr_field,
        .expr_index,
        .expr_range,
        .expr_try,
        => true,
        else => false,
    };
}

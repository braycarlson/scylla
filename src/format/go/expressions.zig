const std = @import("std");
const assert = std.debug.assert;
const Error = @import("layout.zig").Error;
const Layout = @import("layout.zig").Layout;
const Nodes = @import("nodes.zig").Nodes;
const Plan = @import("layout.zig").Plan;
const Slice = @import("nodes.zig").Slice;
const Space = @import("printer.zig").Space;
const doc = @import("doc.zig");
const lists = @import("lists.zig");
const number = @import("number.zig");
const precedence_of = @import("nodes.zig").precedence_of;

pub const Binary = struct {
    depth: u32,
    is_spaced: bool,
    node: u32,
};

pub const CallEnd = struct {
    is_indented: bool,
    node: u32,
};

pub const Context = struct {
    depth: u32,
    node: u32,
};

pub const Expression = struct {
    depth: u32,
    node: u32,
    precedence: u8,
};

pub const KeyValue = struct {
    node: u32,
    space: Space,
};

pub const Selector = struct {
    is_method: bool,
    node: u32,
};

const keyword_width: u32 = 4;
const precedence_highest: u8 = 7;
const precedence_unary: u8 = 6;

pub fn expression(layout: *Layout, held: Expression) Error!void {
    assert(held.depth > 0);
    assert(held.precedence <= precedence_highest);

    const printer = &layout.printer;
    const nodes = &printer.nodes;
    const node = held.node;

    printer.position_set(nodes.offset_of(node));

    return switch (nodes.kind_of(node)) {
        .array_type => array_type(layout, node),
        .basic_lit => literal(layout, node),
        .binary_expr => binary(layout, held),
        .call_expr => call(layout, .{ .depth = held.depth, .node = node }),
        .chan_type => channel_type(layout, node),
        .composite_lit => composite(layout, .{ .depth = held.depth, .node = node }),
        .ellipsis => ellipsis(layout, node),
        .func_lit => function(layout, node),
        .func_type => {
            try printer.print_token(.func_keyword);
            try layout.tasks.pushed(.{ .signature = node });
        },
        .ident => printer.print_identifier(nodes.text_at(nodes.token_first(node))),
        .index_expr, .index_list_expr, .slice_expr => index(layout, held),
        .interface_type => {
            try printer.print_token(.interface_keyword);
            try layout.tasks.pushed(.{ .field_list = node });
        },
        .key_value_expr => layout.plan(&.{
            .plain(nodes.child_first(node)),
            .{ .key_value = .{ .node = node, .space = .blank } },
        }),
        .map_type => map_type(layout, node),
        .paren_expr => parenthesized(layout, held),
        .selector_expr => selector(layout, .{ .depth = held.depth, .node = node }, false),
        .star_expr => {
            try printer.print_token(.star);
            try layout.tasks.pushed(.plain(nodes.child_first(node)));
        },
        .struct_type => {
            try printer.print_token(.struct_keyword);
            try layout.tasks.pushed(.{ .field_list = node });
        },
        .type_assert_expr => layout.plan(&.{
            .{ .expression = .{
                .depth = held.depth,
                .node = nodes.child_first(node),
                .precedence = precedence_highest,
            } },
            .{ .type_assert_end = node },
        }),
        .unary_expr => unary(layout, held),
        else => error.SourceInvalid,
    };
}

fn array_type(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(node) == .array_type);

    const first = nodes.child_first(node);

    try printer.print_token(.bracket_open);

    if (nodes.sibling(first)) |element| {
        return layout.plan(&.{
            .plain(first),
            .{ .token = .bracket_close },
            .plain(element),
        });
    }

    try printer.print_token(.bracket_close);
    try layout.tasks.pushed(.plain(first));
}

fn binary(layout: *Layout, held: Expression) error{Overflow}!void {
    const nodes = &layout.printer.nodes;

    assert(nodes.kind_of(held.node) == .binary_expr);

    const left = nodes.child_first(held.node);
    const precedence = nodes.precedence_at(held.node);
    const is_level = nodes.precedence_at(left) == precedence;
    const cutoff = layout.operators.get(held.node).cutoff(held.depth);

    assert(precedence >= held.precedence);

    try layout.plan(&.{
        .{ .expression = .{
            .depth = held.depth + @intFromBool(!is_level),
            .node = left,
            .precedence = precedence,
        } },
        .{ .binary_right = .{
            .depth = held.depth,
            .is_spaced = precedence < cutoff,
            .node = held.node,
        } },
    });
}

pub fn binary_right(layout: *Layout, held: Binary) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(held.node) == .binary_expr);

    const operator = nodes.operator_of(held.node);
    const right = nodes.sibling(nodes.child_first(held.node)).?;

    if (held.is_spaced) try printer.print_space(.blank);

    const line = printer.state.position.line;
    const line_right = layout.line_of(right);
    var is_broken = false;

    try printer.print_token_at(operator);

    if (line != line_right) {
        const count = try printer.print_linebreak(.{
            .is_section = true,
            .line = line_right,
            .minimum = 1,
            .space = .indent,
        });

        is_broken = count > 0;
    }

    const is_blank = held.is_spaced and !is_broken;

    if (is_blank) try printer.print_space(.blank);
    if (is_broken) try layout.tasks.pushed(.{ .space = .unindent });

    try layout.tasks.pushed(.{ .expression = .{
        .depth = held.depth + 1,
        .node = right,
        .precedence = precedence_of(nodes.kinds[operator]) + 1,
    } });
}

fn call(layout: *Layout, held: Context) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(held.node) == .call_expr);

    const called = nodes.call_of(held.node);
    const count = if (called.arguments) |arguments| arguments.count else 0;
    const function_kind = nodes.kind_of(called.function);
    const inner: Context = .{ .depth = held.depth + @intFromBool(count > 1), .node = held.node };

    if (function_kind == .selector_expr) {
        try layout.tasks.pushed(.{ .call_arguments = inner });
        return selector(layout, .{ .depth = inner.depth, .node = called.function }, true);
    }

    const is_receiver = nodes.kinds[nodes.token_first(called.function)] == .arrow;
    const is_channel = function_kind == .chan_type and is_receiver;
    const is_enclosed = function_kind == .func_type or is_channel;
    var plan: Plan = .empty;

    if (is_enclosed) try printer.print_token(.paren_open);

    plan.add(.{ .expression = .{
        .depth = inner.depth,
        .node = called.function,
        .precedence = precedence_highest,
    } });

    if (is_enclosed) plan.add(.{ .token = .paren_close });

    plan.add(.{ .call_arguments = inner });
    try layout.plan(plan.slice());
}

pub fn call_arguments(layout: *Layout, held: Context) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(held.node) == .call_expr);

    const called = nodes.call_of(held.node);
    const is_selector = nodes.kind_of(called.function) == .selector_expr;

    try printer.print_token_at(called.open);

    try layout.tasks.pushed(.{ .call_end = .{
        .is_indented = is_selector and layout.is_indented,
        .node = held.node,
    } });

    try lists.list(layout, &.{
        .depth = held.depth,
        .elements = called.arguments,
        .is_enclosed = true,
        .is_indent_kept = false,
        .is_terminated = called.ellipsis == null,
        .line_next = layout.line_of_token(called.ellipsis orelse called.close),
        .line_previous = layout.line_of_token(called.open),
    });
}

pub fn call_end(layout: *Layout, held: CallEnd) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(held.node) == .call_expr);

    const called = nodes.call_of(held.node);

    if (called.ellipsis) |token| {
        try printer.print_token_at(token);

        if (layout.line_of_token(token) < layout.line_of_token(called.close)) {
            try printer.print_token(.comma);
            try printer.print_space(.formfeed);
        }
    }

    try printer.print_token_at(called.close);

    if (held.is_indented) try printer.print_space(.unindent);
}

fn channel_type(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(node) == .chan_type);

    const first = nodes.token_first(node);

    if (nodes.kinds[first] == .arrow) {
        try printer.print_token(.arrow);
        try printer.print_token(.chan_keyword);
    } else {
        const next = nodes.token_next(first);

        try printer.print_token(.chan_keyword);

        if (nodes.kinds[next] == .arrow) try printer.print_token_at(next);
    }

    try printer.print_space(.blank);
    try layout.tasks.pushed(.plain(nodes.child_first(node)));
}

fn composite(layout: *Layout, held: Context) error{Overflow}!void {
    assert(held.depth > 0);

    const typed = layout.printer.nodes.composite_type(held.node) orelse {
        return composite_elements(layout, held.node);
    };

    try layout.plan(&.{
        .{ .expression = .{
            .depth = held.depth,
            .node = typed,
            .precedence = precedence_highest,
        } },
        .{ .composite_elements = held.node },
    });
}

pub fn composite_elements(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(node) == .composite_lit);

    const typed = nodes.composite_type(node);
    const first = if (typed) |held| nodes.sibling(held) else nodes.tree.child_first_of(node);
    const open = if (typed) |held| nodes.after(held) else nodes.token_first(node);

    printer.state.level += 1;
    try printer.print_token_at(open);
    try layout.tasks.pushed(.{ .composite_end = node });

    try lists.list(layout, &.{
        .depth = 1,
        .elements = nodes.elements(first, nodes.token_count()),
        .is_enclosed = true,
        .is_indent_kept = false,
        .is_terminated = true,
        .line_next = layout.line_of_token(nodes.token_last(node)),
        .line_previous = layout.line_of_token(open),
    });
}

pub fn composite_end(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;
    const state = &printer.state;

    assert(nodes.kind_of(node) == .composite_lit);
    assert(state.level > 0);

    const typed = nodes.composite_type(node);
    const first = if (typed) |held| nodes.sibling(held) else nodes.tree.child_first_of(node);

    try printer.print_space(.indent);
    try printer.print_space(.unindent);

    state.is_blank_kept = first != null;
    state.is_linebreak_kept = true;
    try printer.print_token_at(nodes.token_last(node));

    state.is_blank_kept = false;
    state.is_linebreak_kept = false;
    state.level -= 1;
}

fn ellipsis(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;

    assert(printer.nodes.kind_of(node) == .ellipsis);

    try printer.print_token(.dot_dot_dot);

    const element = printer.nodes.tree.child_first_of(node) orelse return;

    try layout.tasks.pushed(.plain(element));
}

fn function(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(node) == .func_lit);

    const typed = nodes.child_first(node);

    try printer.print_token(.func_keyword);

    assert(printer.state.column > keyword_width);

    try layout.plan(&.{
        .{ .signature = typed },
        .{ .body = .{
            .column = printer.state.column - keyword_width,
            .node = nodes.sibling(typed).?,
            .space = .blank,
        } },
    });
}

fn index(layout: *Layout, held: Expression) error{Overflow}!void {
    const nodes = &layout.printer.nodes;

    assert(held.depth > 0);

    const context: Context = .{ .depth = held.depth, .node = held.node };
    const is_slice = nodes.kind_of(held.node) == .slice_expr;

    try layout.plan(&.{
        .{ .expression = .{
            .depth = 1,
            .node = nodes.child_first(held.node),
            .precedence = precedence_highest,
        } },
        if (is_slice) .{ .slice_end = context } else .{ .index_end = context },
    });
}

pub fn index_end(layout: *Layout, held: Context) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(held.depth > 0);

    const operand = nodes.child_first(held.node);
    const close = nodes.token_last(held.node);
    const first = nodes.sibling(operand).?;
    const open = nodes.after(operand);

    try printer.print_token_at(open);
    try layout.tasks.pushed(.{ .token_at = close });

    if (nodes.kind_of(held.node) == .index_expr) {
        return layout.tasks.pushed(.{ .expression = .{
            .depth = held.depth + 1,
            .node = first,
            .precedence = 0,
        } });
    }

    try lists.list(layout, &.{
        .depth = held.depth + 1,
        .elements = nodes.elements(first, nodes.token_count()),
        .is_enclosed = true,
        .is_indent_kept = false,
        .is_terminated = true,
        .line_next = layout.line_of_token(close),
        .line_previous = layout.line_of_token(open),
    });
}

pub fn key_value(layout: *Layout, held: KeyValue) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(held.node) == .key_value_expr);

    const key = nodes.child_first(held.node);

    try printer.print_token_at(nodes.after(key));
    try printer.print_space(held.space);
    try layout.tasks.pushed(.plain(nodes.sibling(key).?));
}

pub fn literal(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;

    assert(printer.nodes.kind_of(node) == .basic_lit);

    const token = printer.nodes.token_first(node);
    const text = printer.nodes.text_at(token);

    layout.literals.clear();

    if (printer.nodes.kinds[token] != .number) {
        return printer.print_literal(try doc.literal_of(text, &layout.literals), false);
    }

    const is_integer = number.is_integer(text);
    if (layout.is_measuring()) return printer.print_literal(text, is_integer);

    try number.push(text, &layout.literals);
    try printer.print_literal(layout.literals.const_slice(), is_integer);
}

fn map_type(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(node) == .map_type);

    const key = nodes.child_first(node);

    try printer.print_token(.map_keyword);
    try printer.print_token(.bracket_open);

    try layout.plan(&.{
        .plain(key),
        .{ .token = .bracket_close },
        .plain(nodes.sibling(key).?),
    });
}

fn parenthesized(layout: *Layout, held: Expression) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(held.node) == .paren_expr);

    const inner = nodes.child_first(held.node);

    if (nodes.kind_of(inner) == .paren_expr) {
        return layout.tasks.pushed(.{ .expression = .{
            .depth = held.depth,
            .node = inner,
            .precedence = 0,
        } });
    }

    try printer.print_token(.paren_open);

    try layout.plan(&.{
        .{ .expression = .{
            .depth = @max(held.depth - 1, 1),
            .node = inner,
            .precedence = 0,
        } },
        .{ .token_at = nodes.token_last(held.node) },
    });
}

fn selector(layout: *Layout, held: Context, is_method: bool) error{Overflow}!void {
    const nodes = &layout.printer.nodes;

    assert(nodes.kind_of(held.node) == .selector_expr);

    try layout.plan(&.{
        .{ .expression = .{
            .depth = held.depth,
            .node = nodes.child_first(held.node),
            .precedence = precedence_highest,
        } },
        .{ .selector_end = .{ .is_method = is_method, .node = held.node } },
    });
}

pub fn selector_end(layout: *Layout, held: Selector) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(held.node) == .selector_expr);

    const name = nodes.token_last(held.node);

    try printer.print_token(.dot);

    const is_below = printer.state.position.line < layout.line_of_token(name);

    layout.is_indented = is_below;

    if (is_below) {
        try printer.print_space(.indent);
        try printer.print_space(.newline);
    }

    printer.position_set(nodes.tokens[name].offset);
    try printer.print_identifier(nodes.text_at(name));

    const is_dedented = is_below and !held.is_method;

    if (is_dedented) try printer.print_space(.unindent);
}

pub fn slice_end(layout: *Layout, held: Context) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(held.node) == .slice_expr);

    const slice = nodes.slice_of(held.node);
    const is_spaced = held.depth == 1 and is_slice_spaced(nodes, &slice);
    var plan: Plan = .empty;

    for (slice.indices[0..slice.count], 0..) |position, at| {
        if (at > 0) {
            const is_after = is_spaced and slice.indices[at - 1] != null;
            const is_before = is_spaced and position != null;

            if (is_after) plan.add(.{ .space = .blank });

            plan.add(.{ .token = .colon });

            if (is_before) plan.add(.{ .space = .blank });
        }

        const node = position orelse continue;

        plan.add(.{ .expression = .{
            .depth = held.depth + 1,
            .node = node,
            .precedence = 0,
        } });
    }

    plan.add(.{ .token_at = nodes.token_last(held.node) });
    try printer.print_token_at(slice.open);
    try layout.plan(plan.slice());
}

fn is_slice_spaced(nodes: *const Nodes, slice: *const Slice) bool {
    assert(slice.count > 1);

    var count: u32 = 0;
    var is_binary = false;

    for (slice.indices) |position| {
        const node = position orelse continue;

        count += 1;
        is_binary = is_binary or nodes.kind_of(node) == .binary_expr;
    }

    return count > 1 and is_binary;
}

pub fn type_assert_end(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(node) == .type_assert_expr);

    const operand = nodes.child_first(node);
    const close = nodes.token_last(node);
    const dot = nodes.after(operand);

    try printer.print_token(.dot);
    try printer.print_token_at(nodes.token_next(dot));

    if (nodes.sibling(operand)) |typed| {
        return layout.plan(&.{ .plain(typed), .{ .token_at = close } });
    }

    try printer.print_token(.type_keyword);
    try printer.print_token_at(close);
}

fn unary(layout: *Layout, held: Expression) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(held.node) == .unary_expr);
    assert(held.precedence <= precedence_unary);

    try printer.print_token(nodes.kinds[nodes.token_first(held.node)]);

    try layout.tasks.pushed(.{ .expression = .{
        .depth = held.depth,
        .node = nodes.child_first(held.node),
        .precedence = precedence_unary,
    } });
}

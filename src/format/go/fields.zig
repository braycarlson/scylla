const std = @import("std");
const assert = std.debug.assert;
const Field = @import("nodes.zig").Field;
const Fit = @import("layout.zig").Fit;
const Layout = @import("layout.zig").Layout;
const Plan = @import("layout.zig").Plan;
const Space = @import("printer.zig").Space;
const Start = @import("lists.zig").Start;
const Task = @import("layout.zig").Task;
const lists = @import("lists.zig");
const size_unfit = @import("layout.zig").size_unfit;
const size_unknown = @import("layout.zig").size_unknown;

pub const Fields = struct {
    index: u32,
    is_structure: bool,
    line: u32,
    list: u32,
    next: ?u32,
    space: Space,
};

pub const Parameters = struct {
    index: u32,
    is_typed: bool,
    line_previous: u32,
    list: u32,
    next: ?u32,
    space: Space,
};

pub const ParametersStart = struct {
    is_typed: bool,
    node: u32,
};

const Line = struct {
    field: u32,
    node: u32,
};

const line_size_max: u32 = 30;

pub fn field_end(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(layout.frame().fields.is_structure);
    assert(nodes.kind_of(node) == .field);

    const space = layout.frame().fields.space;
    const field = nodes.field_of(node);
    const is_named = field.names != null;

    if (field.tag) |tag| {
        const is_column = is_named and space == .vtab;

        if (is_column) try printer.print_space(space);
        try printer.print_space(space);
        return layout.tasks.pushed(.plain(tag));
    }

    if (printer.comments.trailing(nodes, node) == null) return;

    if (!is_named) try printer.print_space(space);
    try printer.print_space(space);
}

pub fn field_line_end(layout: *Layout, list: u32) error{Overflow}!void {
    const printer = &layout.printer;

    assert(printer.nodes.kind_of(list) == .field_list);

    try printer.print_space(.blank);
    try printer.print_token_at(printer.nodes.token_last(list));
}

pub fn field_list(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(node > 0);

    const list = nodes.child_first(node);

    assert(nodes.kind_of(list) == .field_list);

    const close = nodes.token_last(list);
    const open = nodes.token_first(list);
    const first = nodes.tree.child_first_of(list);
    const end = printer.lines.position_of(nodes.tokens[close].offset);
    const is_commented = printer.comment_before(end);
    const is_line = layout.line_of_token(open) == end.line and !is_commented;

    if (is_line) {
        const field = first orelse {
            try printer.print_token_at(open);
            return printer.print_token_at(close);
        };

        if (nodes.sibling(field) == null) {
            const line: Line = .{ .field = field, .node = node };

            switch (try field_line_fit(layout, line)) {
                .pending => return,
                .short => return field_line(layout, line),
                .wide => {},
            }
        }
    }

    if (printer.state.measure) |*measure| {
        measure.failure = .broken;

        return;
    }

    try printer.print_space(.blank);
    try printer.print_token_at(open);
    try printer.print_space(.indent);

    const is_filled = is_commented or first != null;

    if (is_filled) try printer.print_space(.formfeed);

    const is_only = if (first) |field| nodes.sibling(field) == null else false;

    try layout.frames.pushed(.{ .fields = .{
        .index = 0,
        .is_structure = nodes.kind_of(node) == .struct_type,
        .line = 0,
        .list = list,
        .next = first,
        .space = if (is_only) .blank else .vtab,
    } });

    try layout.tasks.pushed(.field_next);
}

fn field_line(layout: *Layout, line: Line) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(line.field > line.node);

    const list = nodes.child_first(line.node);
    const held = nodes.field_of(line.field);

    assert(held.tag == null);

    try printer.print_token_at(nodes.token_first(list));
    try printer.print_space(.blank);

    if (nodes.kind_of(line.node) == .interface_type) {
        return layout.plan(&.{
            interface_task(layout, &held) orelse try method(layout, &held),
            .{ .field_line_end = list },
        });
    }

    if (held.names) |names| {
        var name = names.first;

        for (0..names.count) |index| {
            if (index > 0) {
                name = nodes.sibling(name).?;
                try printer.print_token(.comma);
                try printer.print_space(.blank);
            }

            printer.position_set(nodes.offset_of(name));
            try printer.print_identifier(nodes.text_at(nodes.token_first(name)));
        }

        try printer.print_space(.blank);
    }

    try layout.plan(&.{ .plain(held.type), .{ .field_line_end = list } });
}

fn field_line_fit(layout: *Layout, line: Line) error{Overflow}!Fit {
    const nodes = &layout.printer.nodes;

    assert(line.field > line.node);

    const held = nodes.field_of(line.field);

    assert(nodes.sibling(line.field) == null);

    if (held.tag != null) return .wide;
    if (layout.printer.comments.trailing(nodes, line.field) != null) return .wide;

    const size = layout.sizes.get(held.type);

    if (size == size_unknown) {
        try layout.tasks.pushed(.{ .field_list = line.node });
        try layout.measure(.{ .limit = line_size_max, .node = held.type });

        return .pending;
    }

    if (size == size_unfit) return .wide;
    return if (size + @intFromBool(held.names != null) <= line_size_max) .short else .wide;
}

pub fn field_next(layout: *Layout) error{Overflow}!void {
    const held = &layout.frame().fields;
    const node = held.next orelse return fields_end(layout);
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(!layout.is_measuring());

    if (held.index > 0) {
        _ = try printer.print_linebreak(.{
            .is_section = printer.state.line > held.line,
            .line = layout.line_of(node),
            .minimum = 1,
            .space = .ignore,
        });
    }

    printer.state.line_slot = &held.line;
    held.index += 1;
    held.next = nodes.sibling(node);

    const field = nodes.field_of(node);

    if (!held.is_structure) {
        return layout.plan(&.{
            interface_task(layout, &field) orelse try method(layout, &field),
            .field_next,
        });
    }

    var plan: Plan = .empty;

    if (field.names != null) plan.add(.{ .space = held.space });

    plan.add(.plain(field.type));
    plan.add(.{ .field_end = node });
    plan.add(.field_next);
    try layout.plan(plan.slice());
    try lists.list(layout, &.bare(field.names, true));
}

fn fields_end(layout: *Layout) error{Overflow}!void {
    const printer = &layout.printer;
    const list = layout.frame().fields.list;

    assert(layout.frame().fields.next == null);

    layout.frames.truncate(layout.frames.count() - 1);
    try printer.print_space(.unindent);
    try printer.print_space(.formfeed);
    try printer.print_token_at(printer.nodes.token_last(list));
}

fn interface_task(layout: *const Layout, field: *const Field) ?Task {
    assert(field.type < layout.printer.nodes.tree.count());

    if (field.names != null) return null;
    return .plain(field.type);
}

fn method(layout: *Layout, field: *const Field) error{Overflow}!Task {
    const printer = &layout.printer;
    const nodes = &printer.nodes;
    const name = field.names.?.first;

    assert(nodes.kind_of(name) == .ident);

    printer.position_set(nodes.offset_of(name));
    try printer.print_identifier(nodes.text_at(nodes.token_first(name)));

    return .{ .signature = field.type };
}

pub fn parameter_next(layout: *Layout) error{Overflow}!void {
    const held = &layout.frame().parameters;
    const node = held.next orelse return parameters_end(layout);
    const printer = &layout.printer;
    const nodes = &printer.nodes;
    const line = layout.line_of(node);
    const is_below = held.line_previous < line;

    assert(held.line_previous > 0);

    if (held.index > 0) {
        if (!is_below) printer.position_set(nodes.offset_of(node));
        try printer.print_token(.comma);
    }

    var count: u32 = 0;

    if (is_below) {
        count = try printer.print_linebreak(.{
            .is_section = true,
            .line = line,
            .minimum = 0,
            .space = held.space,
        });
    }

    const is_blank = count == 0 and held.index > 0;

    if (count > 0) held.space = .ignore;
    if (is_blank) try printer.print_space(.blank);

    held.index += 1;
    held.line_previous = layout.line_of_end(node);
    held.next = nodes.sibling(node);

    const field = nodes.field_of(node);
    const is_indent_kept = held.space == .ignore;
    var plan: Plan = .empty;

    if (field.names != null) plan.add(.{ .space = .blank });

    plan.add(.plain(nodes.stripped(field.type)));
    plan.add(.parameter_next);
    try layout.plan(plan.slice());
    try lists.list(layout, &.bare(field.names, is_indent_kept));
}

pub fn parameters(layout: *Layout, start: ParametersStart) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(start.node) == .field_list);

    const open = nodes.token_first(start.node);

    try printer.print_token_at(open);

    const first = nodes.tree.child_first_of(start.node) orelse {
        return printer.print_token_at(nodes.token_last(start.node));
    };

    try layout.frames.pushed(.{ .parameters = .{
        .index = 0,
        .is_typed = start.is_typed,
        .line_previous = layout.line_of_token(open),
        .list = start.node,
        .next = first,
        .space = .indent,
    } });

    try layout.tasks.pushed(.parameter_next);
}

fn parameters_end(layout: *Layout) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;
    const held = layout.frame().parameters;
    const close = nodes.token_last(held.list);
    const line = layout.line_of_token(close);

    assert(held.next == null);

    if (held.line_previous < line) {
        try printer.print_token(.comma);

        _ = try printer.print_linebreak(.{
            .is_section = true,
            .line = line,
            .minimum = 0,
            .space = .ignore,
        });
    } else if (held.is_typed) {
        const field = nodes.field_of(nodes.child_first(held.list));
        const is_only = nodes.field_count(held.list) == 1;
        const is_ended = is_only and nodes.combines_with_name(nodes.stripped(field.type));

        if (is_ended) try printer.print_token(.comma);
    } else {}

    if (held.space == .ignore) try printer.print_space(.unindent);

    layout.frames.truncate(layout.frames.count() - 1);
    try printer.print_token_at(close);
}

pub fn results(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(node) == .func_type);

    const list = nodes.signature_of(node).results orelse return;

    assert(nodes.kind_of(list) == .field_list);

    const first = nodes.tree.child_first_of(list) orelse return;

    try printer.print_space(.blank);

    const field = nodes.field_of(first);
    const is_only = nodes.sibling(first) == null and field.names == null;

    if (is_only) return layout.tasks.pushed(.plain(nodes.stripped(field.type)));
    try layout.tasks.pushed(.{ .parameters = .{ .is_typed = false, .node = list } });
}

pub fn signature(layout: *Layout, node: u32) error{Overflow}!void {
    assert(layout.printer.nodes.kind_of(node) == .func_type);

    const held = layout.printer.nodes.signature_of(node);
    var plan: Plan = .empty;

    if (held.types) |types| {
        plan.add(.{ .parameters = .{ .is_typed = false, .node = types } });
    }

    plan.add(.{ .parameters = .{ .is_typed = false, .node = held.parameters } });
    plan.add(.{ .results = node });
    try layout.plan(plan.slice());
}

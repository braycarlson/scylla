const std = @import("std");
const assert = std.debug.assert;
const Elements = @import("nodes.zig").Elements;
const Layout = @import("layout.zig").Layout;
const Sizes = @import("ratio.zig").Sizes;
const Space = @import("printer.zig").Space;
const Task = @import("layout.zig").Task;
const size_unfit = @import("layout.zig").size_unfit;
const size_unknown = @import("layout.zig").size_unknown;

pub const List = struct {
    broken_next: u32,
    count: u32,
    depth: u32,
    element: u32,
    index: u32,
    is_enclosed: bool,
    is_indent_kept: bool,
    is_measured: bool,
    is_single_line: bool,
    is_terminated: bool,
    last: u32,
    line_next: u32,
    line_previous: u32,
    next: ?u32,
    sizes: Sizes,
    space: Space,
};

pub const Start = struct {
    depth: u32,
    elements: ?Elements,
    is_enclosed: bool,
    is_indent_kept: bool,
    is_terminated: bool,
    line_next: u32,
    line_previous: u32,

    pub fn bare(elements: ?Elements, is_indent_kept: bool) Start {
        if (elements) |held| assert(held.count > 0);

        return .{
            .depth = 1,
            .elements = elements,
            .is_enclosed = false,
            .is_indent_kept = is_indent_kept,
            .is_terminated = false,
            .line_next = 0,
            .line_previous = 0,
        };
    }
};

const size_max: u32 = 1_000_000;

pub fn list(layout: *Layout, start: *const Start) error{Overflow}!void {
    assert(start.depth > 0);

    const elements = start.elements orelse return;
    const line = layout.line_of(elements.first);
    const is_flat = line == layout.line_of_end(elements.last);
    const is_single_line = is_flat and start.line_previous == line;

    var held: List = .{
        .broken_next = 0,
        .count = elements.count,
        .depth = start.depth,
        .element = elements.first,
        .index = 0,
        .is_enclosed = start.is_enclosed,
        .is_indent_kept = start.is_indent_kept,
        .is_measured = !is_single_line and is_measured(layout, start),
        .is_single_line = is_single_line,
        .is_terminated = start.is_terminated,
        .last = elements.last,
        .line_next = start.line_next,
        .line_previous = start.line_previous,
        .next = elements.first,
        .sizes = .empty,
        .space = if (start.is_indent_kept) .ignore else .indent,
    };

    const is_below = start.line_previous > 0 and start.line_previous < line;

    if (is_below) {
        const count = try layout.printer.print_linebreak(.{
            .is_section = true,
            .line = line,
            .minimum = 0,
            .space = held.space,
        });

        if (count > 0) {
            if (is_broken_measuring(layout)) return;

            held.broken_next = 1;
            held.space = .ignore;
        }
    }

    try layout.frames.pushed(.{ .list = held });
    try layout.tasks.pushed(.list_next);
}

pub fn comma_before(layout: *Layout, node: u32) error{Overflow}!void {
    assert(node > 0);

    const printer = &layout.printer;

    printer.position_set(printer.nodes.offset_of(node));
    try printer.print_token(.comma);
    try printer.print_space(.blank);
}

fn element_size(layout: *Layout, node: u32) error{Overflow}!u32 {
    assert(!layout.is_measuring());
    assert(node > 0);

    const nodes = &layout.printer.nodes;
    const size = layout.sizes.get(node);

    if (size == size_unknown) {
        try layout.tasks.pushed(.list_next);
        try layout.measure(.{ .limit = size_max, .node = node });

        return size_unknown;
    }

    if (size == size_unfit) return 0;
    if (nodes.kind_of(node) != .key_value_expr) return size;

    const key = nodes.child_first(node);
    const size_key = layout.sizes.get(key);

    if (size_key == size_unknown) {
        try layout.tasks.pushed(.list_next);
        try layout.measure(.{ .limit = size_max, .node = key });

        return size_unknown;
    }

    assert(size_key <= size);

    return size_key;
}

fn is_broken_measuring(layout: *Layout) bool {
    assert(layout.frames.count() <= layout.frames.capacity());

    if (layout.printer.state.measure) |*measure| {
        measure.failure = .broken;

        return true;
    }

    return false;
}

fn is_measured(layout: *Layout, start: *const Start) bool {
    assert(start.elements != null);

    if (layout.is_measuring()) return false;
    if (start.line_next == 0) return false;
    if (start.line_previous == 0) return false;

    const elements = start.elements.?;
    if (elements.count == 1) return false;

    var line_previous = start.line_previous;
    var node = elements.first;

    for (0..elements.count) |index| {
        const line = layout.line_of(node);
        if (line_previous < line) return true;

        line_previous = line;

        if (index + 1 < elements.count) node = layout.printer.nodes.sibling(node).?;
    }

    return false;
}

pub fn list_next(layout: *Layout) error{Overflow}!void {
    const held = &layout.frame().list;
    const node = held.next orelse return list_end(layout);
    const nodes = &layout.printer.nodes;
    var size: u32 = 0;

    if (held.is_measured) {
        size = try element_size(layout, node);

        if (size == size_unknown) return;
    }

    const line = layout.line_of(node);
    const is_below = held.line_previous > 0 and held.line_previous < line;

    if (held.index > 0) {
        if (try separator(layout, held, .{
            .is_below = is_below,
            .line = line,
            .node = node,
            .size = size,
        })) return;
    }

    held.sizes.add(size);
    held.element = node;
    held.index += 1;
    held.line_previous = line;
    held.next = if (node == held.last) null else nodes.sibling(node);

    const is_pair = nodes.kind_of(node) == .key_value_expr;
    const is_column = is_pair and size > 0 and is_below and held.count > 1;

    if (is_column) {
        return layout.plan(&.{
            .plain(nodes.child_first(node)),
            .{ .key_value = .{ .node = node, .space = .vtab } },
            .list_next,
        });
    }

    try layout.plan(&.{
        .{ .expression = .{ .depth = held.depth, .node = node, .precedence = 0 } },
        .list_next,
    });
}

const Separated = struct {
    is_below: bool,
    line: u32,
    node: u32,
    size: u32,
};

fn separator(layout: *Layout, held: *List, wanted: Separated) error{Overflow}!bool {
    assert(held.index > 0);
    assert(wanted.line > 0);

    const printer = &layout.printer;
    const is_below = wanted.is_below and !held.is_single_line;

    if (!is_below) {
        try comma_before(layout, wanted.node);

        return false;
    }

    try printer.print_token(.comma);

    const count = try printer.print_linebreak(.{
        .is_section = held.sizes.is_apart(wanted.size) or held.broken_next < held.index,
        .line = wanted.line,
        .minimum = 0,
        .space = held.space,
    });

    if (count == 0) {
        try printer.print_space(.blank);

        return false;
    }

    if (is_broken_measuring(layout)) {
        layout.frames.truncate(layout.frames.count() - 1);

        return true;
    }

    held.broken_next = held.index + 1;
    held.space = .ignore;

    if (count > 1) held.sizes.reset();
    return false;
}

fn list_end(layout: *Layout) error{Overflow}!void {
    assert(layout.frame().list.next == null);

    const held = layout.frame().list;
    const printer = &layout.printer;
    const is_dedented = held.space == .ignore and !held.is_indent_kept;
    const is_ended = held.is_terminated and !held.is_single_line and held.line_next > 0;
    const is_closed_below = is_ended and printer.state.position.line < held.line_next;

    layout.frames.truncate(layout.frames.count() - 1);

    if (is_closed_below) {
        if (is_broken_measuring(layout)) return;

        try printer.print_token(.comma);

        if (is_dedented) try printer.print_space(.unindent);

        return printer.print_space(.formfeed);
    }

    if (is_dedented) try printer.print_space(.unindent);
}

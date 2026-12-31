const std = @import("std");
const assert = std.debug.assert;
const Block = @import("imports.zig").Block;
const Error = @import("layout.zig").Error;
const Import = @import("imports.zig").Import;
const Kind = @import("../../syntax.zig").go.Kind;
const Layout = @import("layout.zig").Layout;
const Nodes = @import("nodes.zig").Nodes;
const Plan = @import("layout.zig").Plan;
const Space = @import("printer.zig").Space;
const Start = @import("lists.zig").Start;
const doc = @import("doc.zig");
const imports = @import("imports.zig");
const lists = @import("lists.zig");

pub const Declarations = struct {
    keyword: ?Kind,
    next: ?u32,
};

pub const Specifications = struct {
    block: ?Block,
    count: u32,
    index: u32,
    is_kept: bool,
    is_run: bool,
    line: u32,
    next: ?u32,
    node: u32,
};

pub const Values = struct {
    node: u32,
    space: Space,
};

const keyword_width: u32 = 5;

pub fn comment_after(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;

    assert(printer.nodes.kind_of(node) != .field);

    try printer.comment_set(printer.comments.trailing(&printer.nodes, node));
}

pub fn declaration(layout: *Layout, node: u32) Error!void {
    const nodes = &layout.printer.nodes;

    assert(node > 0);

    return switch (nodes.kind_of(node)) {
        .func_decl => function(layout, node),
        .gen_decl => general(layout, node),
        else => error.SourceInvalid,
    };
}

pub fn declaration_next(layout: *Layout) Error!void {
    const held = &layout.frame().declarations;

    const node = held.next orelse {
        layout.frames.truncate(layout.frames.count() - 1);

        return;
    };

    const printer = &layout.printer;
    const nodes = &printer.nodes;
    const token = nodes.token_first(node);
    const keyword = nodes.kinds[token];
    const is_commented = printer.comments.lead_at(token) != null;
    const is_changed = if (held.keyword) |previous| previous != keyword else true;
    const is_function = keyword == .func_keyword;
    const is_separated = is_changed or is_commented;

    assert(printer.state.written > 0);

    _ = try printer.print_linebreak(.{
        .is_section = is_function and layout.line_of(node) != layout.line_of_end(node),
        .line = layout.line_of(node),
        .minimum = if (is_separated) 2 else 1,
        .space = .ignore,
    });

    held.keyword = keyword;
    held.next = nodes.sibling(node);
    try layout.tasks.pushed(.declaration_next);
    try declaration(layout, node);
}

pub fn file(layout: *Layout) Error!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;
    const name = nodes.tree.child_first_of(0) orelse return error.SourceInvalid;
    const keyword = nodes.token_leading();

    assert(layout.frames.empty());

    if (nodes.kinds[keyword] != .package_keyword) return error.SourceInvalid;

    try printer.print_token_at(keyword);
    try printer.print_space(.blank);

    try layout.frames.pushed(.{ .declarations = .{
        .keyword = null,
        .next = nodes.sibling(name),
    } });

    try layout.plan(&.{ .plain(name), .declaration_next });
}

fn function(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(node) == .func_decl);

    const typed = nodes.child_first(node);
    const signature = nodes.signature_of(typed);
    var plan: Plan = .empty;

    try printer.print_token_at(nodes.token_first(node));
    try printer.print_space(.blank);

    assert(printer.state.column >= keyword_width);

    if (signature.receiver) |receiver| {
        plan.add(.{ .parameters = .{ .is_typed = false, .node = receiver } });
        plan.add(.{ .space = .blank });
    }

    plan.add(.plain(signature.name.?));
    plan.add(.{ .signature = typed });

    if (nodes.sibling(typed)) |held| {
        plan.add(.{ .body = .{
            .column = printer.state.column - keyword_width,
            .node = held,
            .space = .vtab,
        } });
    }

    try layout.plan(plan.slice());
}

fn general(layout: *Layout, node: u32) Error!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(node) == .gen_decl);

    const keyword = nodes.token_first(node);
    const next = nodes.token_next(keyword);
    const first = nodes.tree.child_first_of(node);

    try printer.print_token_at(keyword);
    try printer.print_space(.blank);

    if (nodes.kinds[next] != .paren_open) {
        return specification(layout, first orelse return error.SourceInvalid, .{
            .is_column = false,
            .is_first_indented = true,
        });
    }

    try printer.print_token_at(next);

    if (first == null) return printer.print_token_at(nodes.token_last(node));

    try printer.print_space(.indent);
    try printer.print_space(.formfeed);

    const block = layout.imports.block_of(node);

    const count = if (block) |held|
        held.count
    else
        nodes.elements(first, nodes.token_count()).?.count;

    try layout.frames.pushed(.{ .specifications = .{
        .block = block,
        .count = count,
        .index = 0,
        .is_kept = false,
        .is_run = false,
        .line = 0,
        .next = first,
        .node = node,
    } });

    try layout.tasks.pushed(.specification_next);
}

pub fn specification_next(layout: *Layout) Error!void {
    const held = &layout.frame().specifications;

    if (held.index == held.count) return specifications_end(layout);

    const printer = &layout.printer;
    const nodes = &printer.nodes;
    const node = held.next.?;
    var line = layout.line_of(node);
    var import: ?*const Import = null;

    if (held.block) |block| {
        import = &layout.imports.items.const_slice()[block.first + held.index];
        line = printer.lines.line_of(import.?.start);
    } else {
        held.next = nodes.sibling(node);
    }

    if (held.index > 0) {
        _ = try printer.print_linebreak(.{
            .is_section = printer.state.line > held.line,
            .line = line,
            .minimum = 1,
            .space = .ignore,
        });
    }

    printer.state.line_slot = &held.line;
    held.index += 1;
    try layout.tasks.pushed(.specification_next);

    if (import) |item| return specification_import(layout, item);

    const is_column = held.count > 1;
    const is_value = nodes.kind_of(node) == .value_spec;
    const is_aligned = is_column and is_value;

    if (!is_aligned) {
        return specification(layout, node, .{
            .is_column = is_column,
            .is_first_indented = false,
        });
    }

    const is_filled = nodes.specification_of(node).values != null;
    const is_started = is_filled and !held.is_run;

    if (is_started) held.is_kept = is_run_typed(nodes, node);

    held.is_run = is_filled;
    try specification_aligned(layout, node, is_filled and held.is_kept);
}

fn specifications_end(layout: *Layout) error{Overflow}!void {
    const printer = &layout.printer;
    const node = layout.frame().specifications.node;

    assert(printer.nodes.kind_of(node) == .gen_decl);

    layout.frames.truncate(layout.frames.count() - 1);
    try printer.print_space(.unindent);
    try printer.print_space(.formfeed);
    try printer.print_token_at(printer.nodes.token_last(node));
}

const Shape = struct {
    is_column: bool,
    is_first_indented: bool,
};

fn specification(layout: *Layout, node: u32, shape: Shape) Error!void {
    const nodes = &layout.printer.nodes;

    assert(node > 0);

    return switch (nodes.kind_of(node)) {
        .import_spec => {
            const token = nodes.token_first(node);
            const is_named = nodes.kinds[token] != .string_literal;

            const item: Import = .plain(.{
                .name = if (is_named) token else null,
                .node = node,
                .path = if (is_named) nodes.token_next(token) else token,
            });

            try specification_import(layout, &item);
        },
        .type_spec => specification_type(layout, node, shape.is_column),
        .value_spec => {
            const held = nodes.specification_of(node);
            var plan: Plan = .empty;

            if (held.type) |typed| {
                plan.add(.{ .space = .blank });
                plan.add(.plain(typed));
            }

            if (held.values != null) {
                plan.add(.{ .specification_values = .{ .node = node, .space = .blank } });
            }

            plan.add(.{ .comment_after = node });
            try layout.plan(plan.slice());
            try lists.list(layout, &.bare(held.names, !shape.is_first_indented));
        },
        else => error.SourceInvalid,
    };
}

fn specification_aligned(layout: *Layout, node: u32, is_kept: bool) error{Overflow}!void {
    const printer = &layout.printer;

    assert(!layout.is_measuring());
    assert(printer.nodes.kind_of(node) == .value_spec);

    const held = printer.nodes.specification_of(node);
    const is_typed = held.type != null or is_kept;
    const is_commented = printer.comments.trailing(&printer.nodes, node) != null;
    var plan: Plan = .empty;

    if (is_typed) plan.add(.{ .space = .vtab });
    if (held.type) |typed| plan.add(.plain(typed));

    if (held.values != null) {
        plan.add(.{ .specification_values = .{ .node = node, .space = .vtab } });
    }

    if (is_commented) {
        const count = @as(u32, 3) - @intFromBool(is_typed) - @intFromBool(held.values != null);

        for (0..count) |_| plan.add(.{ .space = .vtab });
    }

    if (plan.count > 0) try layout.plan(plan.slice());
    try lists.list(layout, &.bare(held.names, true));
}

fn specification_import(layout: *Layout, item: *const Import) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kinds[item.path] == .string_literal);

    if (item.name) |name| {
        printer.position_set(if (item.is_moved) item.start else nodes.tokens[name].offset);
        try printer.print_identifier(nodes.text_at(name));
        try printer.print_space(.blank);
    }

    layout.literals.clear();

    const text = try doc.literal_of(nodes.text_at(item.path), &layout.literals);

    const quoted = imports.sanitized(text, &layout.literals) catch |err| switch (err) {
        error.Overflow => |held| return held,
        error.PathInvalid => text,
    };

    printer.position_set(if (item.is_moved) item.start else nodes.tokens[item.path].offset);
    try printer.print_literal(quoted, false);
    try comment_after(layout, item.node);

    if (item.is_moved) printer.position_set(item.end);
}

fn specification_type(layout: *Layout, node: u32, is_column: bool) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(node) == .type_spec);

    const name = nodes.child_first(node);
    var plan: Plan = .empty;
    var typed = nodes.sibling(name).?;

    printer.position_set(nodes.offset_of(name));
    try printer.print_identifier(nodes.text_at(nodes.token_first(name)));

    if (nodes.kind_of(typed) == .field_list) {
        plan.add(.{ .parameters = .{ .is_typed = true, .node = typed } });
        typed = nodes.sibling(typed).?;
    }

    plan.add(.{ .space = if (is_column) .vtab else .blank });

    if (nodes.is_alias(typed)) {
        plan.add(.{ .token = .equal });
        plan.add(.{ .space = .blank });
    }

    plan.add(.plain(typed));
    plan.add(.{ .comment_after = node });
    try layout.plan(plan.slice());
}

pub fn specification_values(layout: *Layout, held: Values) error{Overflow}!void {
    const printer = &layout.printer;

    assert(printer.nodes.kind_of(held.node) == .value_spec);

    const values = printer.nodes.specification_of(held.node).values;

    assert(values != null);

    try printer.print_space(held.space);
    try printer.print_token(.equal);
    try printer.print_space(.blank);
    try lists.list(layout, &.bare(values, false));
}

fn is_run_typed(nodes: *const Nodes, first: u32) bool {
    assert(nodes.kind_of(first) == .value_spec);

    var next: ?u32 = first;

    for (0..nodes.tree.count()) |_| {
        const node = next orelse return false;
        const held = nodes.specification_of(node);
        if (held.values == null) return false;
        if (held.type != null) return true;

        next = nodes.sibling(node);
    }

    return false;
}

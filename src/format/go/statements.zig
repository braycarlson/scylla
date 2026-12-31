const std = @import("std");
const assert = std.debug.assert;
const Elements = @import("nodes.zig").Elements;
const Error = @import("layout.zig").Error;
const Fit = @import("layout.zig").Fit;
const Layout = @import("layout.zig").Layout;
const Plan = @import("layout.zig").Plan;
const Space = @import("printer.zig").Space;
const Start = @import("lists.zig").Start;
const declarations = @import("declarations.zig");
const is_semicolon = @import("nodes.zig").is_semicolon;
const lists = @import("lists.zig");
const size_unfit = @import("layout.zig").size_unfit;
const size_unknown = @import("layout.zig").size_unknown;

pub const Block = struct {
    is_indented: bool,
    node: u32,
};

pub const Body = struct {
    column: u32,
    node: u32,
    space: Space,
};

pub const BodyEnd = struct {
    level: u32,
    node: u32,
};

pub const BodyNext = struct {
    end: BodyEnd,
    statement: u32,
};

pub const Statement = struct {
    is_brace_next: bool,
    node: u32,
};

pub const Statements = struct {
    count: u32,
    index: u32,
    is_brace_next: bool,
    is_indented: bool,
    line: u32,
    next: ?u32,
    previous: ?u32,
};

const StatementsStart = struct {
    elements: ?Elements,
    is_brace_next: bool,
    is_indented: bool,
};

const body_count_max: u32 = 5;
const body_size_max: u32 = 100;
const offset_wide: i64 = 1 << 40;
const separator_size: u32 = 2;

fn assignment(layout: *Layout, node: u32) error{Overflow}!void {
    const nodes = &layout.printer.nodes;

    assert(nodes.kind_of(node) == .assign_stmt);

    const held = nodes.assignment_of(node);
    const is_deep = held.left.count > 1 and held.right.count > 1;

    assert(held.operator > 0);

    try layout.tasks.pushed(.{ .assignment_values = node });

    try lists.list(layout, &.{
        .depth = @as(u32, 1) + @intFromBool(is_deep),
        .elements = held.left,
        .is_enclosed = false,
        .is_indent_kept = false,
        .is_terminated = false,
        .line_next = layout.line_of_token(held.operator),
        .line_previous = layout.line_of(node),
    });
}

pub fn assignment_values(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;

    assert(printer.nodes.kind_of(node) == .assign_stmt);

    const held = printer.nodes.assignment_of(node);
    const is_deep = held.left.count > 1 and held.right.count > 1;

    assert(held.operator > 0);

    try printer.print_space(.blank);
    try printer.print_token_at(held.operator);
    try printer.print_space(.blank);

    try lists.list(layout, &.{
        .depth = @as(u32, 1) + @intFromBool(is_deep),
        .elements = held.right,
        .is_enclosed = false,
        .is_indent_kept = false,
        .is_terminated = false,
        .line_next = 0,
        .line_previous = layout.line_of_token(held.operator),
    });
}

pub fn block(layout: *Layout, held: Block) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(held.node) == .block_stmt);

    if (printer.state.measure) |*measure| {
        measure.failure = .broken;

        return;
    }

    try printer.print_token_at(nodes.token_first(held.node));
    try layout.tasks.pushed(.{ .block_end = held.node });

    const first = nodes.tree.child_first_of(held.node);

    try list(layout, .{
        .elements = nodes.elements(first, nodes.token_count()),
        .is_brace_next = true,
        .is_indented = held.is_indented,
    });
}

pub fn block_end(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;

    assert(printer.nodes.kind_of(node) == .block_stmt);

    const close = printer.nodes.token_last(node);

    assert(printer.nodes.kinds[close] == .brace_close);

    _ = try printer.print_linebreak(.{
        .is_section = true,
        .line = layout.line_of_token(close),
        .minimum = 1,
        .space = .ignore,
    });

    try printer.print_token_at(close);
}

pub fn body(layout: *Layout, held: Body) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;
    const state = &printer.state;
    const level = state.level;

    assert(nodes.kind_of(held.node) == .block_stmt);

    const start = nodes.tree.parent_of(held.node).?;
    const is_line = layout.line_of(start) == state.position.line;

    if (is_line) {
        const size = @as(i64, state.column) - held.column;

        switch (try body_fit(layout, held, size)) {
            .pending => return,
            .short => {
                state.level = 0;

                return body_line(layout, held, level);
            },
            .wide => {},
        }
    }

    state.level = 0;
    try printer.print_space(.blank);
    try layout.tasks.pushed(.{ .level = level });
    try block(layout, .{ .is_indented = true, .node = held.node });
}

pub fn body_end(layout: *Layout, held: BodyEnd) error{Overflow}!void {
    const printer = &layout.printer;

    assert(printer.nodes.kind_of(held.node) == .block_stmt);

    const close = printer.nodes.token_last(held.node);

    assert(printer.nodes.kinds[close] == .brace_close);

    printer.state.is_linebreak_kept = true;
    try printer.print_token_at(close);

    printer.state.is_linebreak_kept = false;
    printer.state.level = held.level;
}

fn body_fit(layout: *Layout, held: Body, header_size: i64) error{Overflow}!Fit {
    const nodes = &layout.printer.nodes;

    assert(nodes.kind_of(held.node) == .block_stmt);
    assert(header_size < offset_wide);

    const first = nodes.tree.child_first_of(held.node);
    const elements = nodes.elements(first, nodes.token_count());
    const count = if (elements) |statements_held| statements_held.count else 0;
    const line_close = layout.line_of_token(nodes.token_last(held.node));
    const is_counted = layout.line_of(held.node) == line_close and count <= body_count_max;
    var size = body_size_max + 1;

    if (is_counted) {
        size = try body_size(layout, held);

        if (size == size_unknown) return .pending;
    }

    return if (header_size + size <= body_size_max) .short else .wide;
}

fn body_line(layout: *Layout, held: Body, level: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(level <= nodes.tree.count());
    assert(nodes.kind_of(held.node) == .block_stmt);

    const end: BodyEnd = .{ .level = level, .node = held.node };

    try printer.print_space(held.space);
    try printer.print_token_at(nodes.token_first(held.node));

    const first = nodes.tree.child_first_of(held.node) orelse return body_end(layout, end);

    try printer.print_space(.blank);
    try body_statement(layout, .{ .end = end, .statement = first });
}

pub fn body_next(layout: *Layout, held: BodyNext) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(held.statement > held.end.node);

    const next = nodes.sibling(held.statement) orelse {
        try printer.print_space(.blank);

        return body_end(layout, held.end);
    };

    try printer.print_token(.semicolon);
    try printer.print_space(.blank);
    try body_statement(layout, .{ .end = held.end, .statement = next });
}

fn body_size(layout: *Layout, held: Body) error{Overflow}!u32 {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(held.node) == .block_stmt);

    const close = nodes.tokens[nodes.token_last(held.node)].offset;
    var next = nodes.tree.child_first_of(held.node);
    var size = printer.comment_size_before(printer.lines.position_of(close));

    for (0..body_count_max) |index| {
        if (size > body_size_max) break;

        const node = next orelse break;
        const size_node = layout.sizes.get(node);

        if (size_node == size_unknown) {
            try layout.tasks.pushed(.{ .body = held });
            try layout.measure(.{ .limit = body_size_max, .node = node });

            return size_unknown;
        }

        if (index > 0) size += separator_size;

        next = nodes.sibling(node);
        size += if (size_node == size_unfit) body_size_max + 1 else size_node;
    }

    assert(size < size_unfit);

    return size;
}

fn body_statement(layout: *Layout, held: BodyNext) error{Overflow}!void {
    const nodes = &layout.printer.nodes;

    assert(held.statement > held.end.node);

    try layout.plan(&.{
        .{ .statement = .{
            .is_brace_next = nodes.sibling(held.statement) == null,
            .node = held.statement,
        } },
        .{ .body_next = held },
    });
}

fn branch(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(node) == .branch_stmt);

    try printer.print_token(nodes.kinds[nodes.token_first(node)]);

    const label = nodes.tree.child_first_of(node) orelse return;

    try printer.print_space(.blank);
    try layout.tasks.pushed(.plain(label));
}

fn clause(layout: *Layout, held: Statement) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(held.node > 0);

    const clause_held = nodes.clause_of(held.node);

    assert(nodes.kinds[clause_held.colon] == .colon);

    try layout.tasks.pushed(.{ .clause_body = held });

    const cases = clause_held.cases orelse return printer.print_token(.default_keyword);

    try printer.print_token(.case_keyword);
    try printer.print_space(.blank);

    if (nodes.kind_of(held.node) == .comm_clause) {
        return layout.tasks.pushed(.{ .statement = .{
            .is_brace_next = false,
            .node = cases.first,
        } });
    }

    try lists.list(layout, &.{
        .depth = 1,
        .elements = cases,
        .is_enclosed = false,
        .is_indent_kept = false,
        .is_terminated = false,
        .line_next = layout.line_of_token(clause_held.colon),
        .line_previous = layout.line_of(held.node),
    });
}

pub fn clause_body(layout: *Layout, held: Statement) error{Overflow}!void {
    const printer = &layout.printer;

    assert(held.node > 0);

    const clause_held = printer.nodes.clause_of(held.node);

    assert(printer.nodes.kinds[clause_held.colon] == .colon);

    try printer.print_token_at(clause_held.colon);

    try list(layout, .{
        .elements = clause_held.body,
        .is_brace_next = held.is_brace_next,
        .is_indented = true,
    });
}

fn control(layout: *Layout, held: Statement) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(held.node > 0);

    const header = nodes.header_of(held.node);
    const keyword = nodes.kinds[nodes.token_first(held.node)];

    try printer.print_token(keyword);
    try printer.print_space(.blank);

    const is_split = header.initial != null or header.post != null;
    var is_blank = header.condition != null;
    var plan: Plan = .empty;

    if (header.initial) |initial| {
        plan.add(.{ .statement = .{ .is_brace_next = false, .node = initial } });
    }

    if (is_split) {
        plan.add(.{ .token = .semicolon });
        plan.add(.{ .space = .blank });
    }

    if (header.condition) |condition| plan.add(.plain(nodes.header_stripped(condition)));

    const is_post = is_split and keyword == .for_keyword;

    if (is_post) {
        plan.add(.{ .token = .semicolon });
        plan.add(.{ .space = .blank });

        is_blank = header.post != null;
    }

    if (header.post) |post| {
        plan.add(.{ .statement = .{ .is_brace_next = false, .node = post } });
    }

    if (is_blank) plan.add(.{ .space = .blank });

    const is_indented = keyword != .switch_keyword;

    plan.add(.{ .block = .{ .is_indented = is_indented, .node = header.block } });

    if (nodes.sibling(header.block)) |other| {
        plan.add(.{ .else_branch = .{ .is_brace_next = held.is_brace_next, .node = other } });
    }

    try layout.plan(plan.slice());
}

pub fn else_branch(layout: *Layout, held: Statement) error{Overflow}!void {
    const printer = &layout.printer;

    assert(held.node > 0);

    try printer.print_space(.blank);
    try printer.print_token(.else_keyword);
    try printer.print_space(.blank);
    try layout.tasks.pushed(.{ .statement = held });
}

fn labeled(layout: *Layout, held: Statement) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(held.node) == .labeled_stmt);

    const label = nodes.child_first(held.node);
    const colon = nodes.after(label);

    assert(nodes.kinds[colon] == .colon);

    try printer.print_space(.unindent);
    printer.position_set(nodes.offset_of(label));
    try printer.print_identifier(nodes.text_at(nodes.token_first(label)));
    try printer.print_token_at(colon);
    try printer.print_space(.indent);

    const next = nodes.sibling(label);
    const is_empty = if (next) |node| nodes.kind_of(node) == .empty_stmt else true;

    if (is_empty) {
        const token = if (next) |node| nodes.token_first(node) else nodes.token_next(colon);

        if (!held.is_brace_next) try printer.print_space(.newline);

        printer.position_set(nodes.tokens[token].offset);

        if (!held.is_brace_next) try printer.print_token(.semicolon);
        return;
    }

    _ = try printer.print_linebreak(.{
        .is_section = true,
        .line = layout.line_of(next.?),
        .minimum = 1,
        .space = .ignore,
    });

    try layout.tasks.pushed(.{ .statement = .{
        .is_brace_next = held.is_brace_next,
        .node = next.?,
    } });
}

fn list(layout: *Layout, start: StatementsStart) error{Overflow}!void {
    assert(!layout.is_measuring());

    if (start.elements) |elements| assert(elements.count > 0);

    const count = if (start.elements) |elements| elements.count else 0;

    if (start.is_indented) try layout.printer.print_space(.indent);

    try layout.frames.pushed(.{ .statements = .{
        .count = count,
        .index = 0,
        .is_brace_next = start.is_brace_next,
        .is_indented = start.is_indented,
        .line = 0,
        .next = if (start.elements) |elements| elements.first else null,
        .previous = null,
    } });

    try layout.tasks.pushed(.statement_next);
}

fn range(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(node) == .range_stmt);

    const held = nodes.range_of(node);
    var plan: Plan = .empty;

    try printer.print_token(.for_keyword);
    try printer.print_space(.blank);

    if (held.key) |key| {
        plan.add(.plain(key));

        if (held.value) |value| {
            plan.add(.{ .comma_before = value });
            plan.add(.plain(value));
        }

        plan.add(.{ .space = .blank });
        plan.add(.{ .token_at = held.operator });
        plan.add(.{ .space = .blank });
    }

    plan.add(.{ .token = .range_keyword });
    plan.add(.{ .space = .blank });
    plan.add(.plain(nodes.header_stripped(held.expression)));
    plan.add(.{ .space = .blank });

    plan.add(.{ .block = .{
        .is_indented = true,
        .node = nodes.sibling(held.expression).?,
    } });

    try layout.plan(plan.slice());
}

fn returned(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(node) == .return_stmt);

    const first = nodes.tree.child_first_of(node);
    const elements = nodes.elements(first, nodes.token_count());

    try printer.print_token(.return_keyword);

    const held = elements orelse return;

    try printer.print_space(.blank);

    const is_indented = is_list_indented(layout, held);

    if (is_indented) {
        try printer.print_space(.indent);
        try layout.tasks.pushed(.{ .space = .unindent });
    }

    try lists.list(layout, &.bare(held, is_indented));
}

fn is_list_indented(layout: *Layout, elements: Elements) bool {
    assert(elements.count > 0);

    if (elements.count < 2) return false;

    var count: u32 = 0;
    var line = layout.line_of(elements.first);
    var next: ?u32 = elements.first;

    if (line == layout.line_of_end(elements.last)) return false;

    for (0..elements.count) |_| {
        const node = next orelse break;
        const line_first = layout.line_of(node);
        const line_last = layout.line_of_end(node);
        if (line < line_first) return true;

        count += @intFromBool(line_first < line_last);
        line = line_last;
        next = layout.printer.nodes.sibling(node);
    }

    return count > 1;
}

fn select(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(node) == .select_stmt);

    const held = nodes.child_first(node);

    assert(nodes.kind_of(held) == .block_stmt);

    try printer.print_token(.select_keyword);
    try printer.print_space(.blank);

    const close = nodes.token_last(held);
    const end = printer.lines.position_of(nodes.tokens[close].offset);
    const is_empty = nodes.tree.child_first_of(held) == null;
    const is_bare = is_empty and !printer.comment_before(end);

    if (is_bare) {
        try printer.print_token_at(nodes.token_first(held));
        return printer.print_token_at(close);
    }

    try block(layout, .{ .is_indented = false, .node = held });
}

pub fn statement(layout: *Layout, held: Statement) Error!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(held.node > 0);

    const node = held.node;

    printer.position_set(nodes.offset_of(node));

    return switch (nodes.kind_of(node)) {
        .assign_stmt => assignment(layout, node),
        .block_stmt => block(layout, .{ .is_indented = true, .node = node }),
        .branch_stmt => branch(layout, node),
        .case_clause, .comm_clause => clause(layout, held),
        .decl_stmt => declarations.declaration(layout, nodes.child_first(node)),
        .defer_stmt, .go_stmt => {
            try printer.print_token(nodes.kinds[nodes.token_first(node)]);
            try printer.print_space(.blank);
            try layout.tasks.pushed(.plain(nodes.child_first(node)));
        },
        .empty_stmt => {},
        .expr_stmt => layout.tasks.pushed(.plain(nodes.child_first(node))),
        .for_stmt, .if_stmt, .switch_stmt => control(layout, held),
        .inc_dec_stmt => layout.plan(&.{
            .{ .expression = .{
                .depth = 2,
                .node = nodes.child_first(node),
                .precedence = 0,
            } },
            .{ .token_at = nodes.token_last(node) },
        }),
        .labeled_stmt => labeled(layout, held),
        .range_stmt => range(layout, node),
        .return_stmt => returned(layout, node),
        .select_stmt => select(layout, node),
        .send_stmt => send(layout, node),
        .type_switch_stmt => type_switch(layout, node),
        else => error.SourceInvalid,
    };
}

pub fn statement_next(layout: *Layout) error{Overflow}!void {
    const held = &layout.frame().statements;
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    if (held.previous) |previous| held.line += nodes.label_count(previous);

    var next = held.next;

    for (held.index..held.count) |_| {
        const node = next orelse break;
        if (nodes.kind_of(node) != .empty_stmt) break;

        next = nodes.sibling(node);
    }

    const node = next orelse {
        const is_indented = held.is_indented;

        layout.frames.truncate(layout.frames.count() - 1);

        if (is_indented) try printer.print_space(.unindent);
        return;
    };

    assert(printer.state.written > 0);

    const is_section = held.index == 0 or !held.is_indented or printer.state.line > held.line;

    _ = try printer.print_linebreak(.{
        .is_section = is_section,
        .line = layout.line_of(node),
        .minimum = 1,
        .space = .ignore,
    });

    const is_last = held.index + 1 == held.count;

    printer.state.line_slot = &held.line;
    held.index += 1;
    held.next = nodes.sibling(node);
    held.previous = node;

    try layout.plan(&.{
        .{ .statement = .{ .is_brace_next = held.is_brace_next and is_last, .node = node } },
        .statement_next,
    });
}

fn send(layout: *Layout, node: u32) error{Overflow}!void {
    const nodes = &layout.printer.nodes;

    assert(nodes.kind_of(node) == .send_stmt);

    const channel = nodes.child_first(node);

    try layout.plan(&.{
        .plain(channel),
        .{ .space = .blank },
        .{ .token_at = nodes.after(channel) },
        .{ .space = .blank },
        .plain(nodes.sibling(channel).?),
    });
}

fn type_switch(layout: *Layout, node: u32) error{Overflow}!void {
    const printer = &layout.printer;
    const nodes = &printer.nodes;

    assert(nodes.kind_of(node) == .type_switch_stmt);

    const first = nodes.child_first(node);
    const second = nodes.sibling(first).?;
    const is_guard_last = nodes.kind_of(second) != .block_stmt;
    const is_split = is_semicolon(nodes.kinds[nodes.after(first)]);
    var plan: Plan = .empty;

    assert(is_split or !is_guard_last);

    try printer.print_token(.switch_keyword);
    try printer.print_space(.blank);
    plan.add(.{ .statement = .{ .is_brace_next = false, .node = first } });

    if (is_split) plan.add(.{ .token = .semicolon });

    plan.add(.{ .space = .blank });

    if (is_guard_last) {
        plan.add(.{ .statement = .{ .is_brace_next = false, .node = second } });
        plan.add(.{ .space = .blank });
    }

    plan.add(.{ .block = .{
        .is_indented = false,
        .node = if (is_guard_last) nodes.sibling(second).? else second,
    } });

    try layout.plan(plan.slice());
}

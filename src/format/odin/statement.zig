const std = @import("std");
const assert = std.debug.assert;
const Builder = @import("build.zig").Builder;
const Caller = @import("build.zig").Caller;
const Elements = @import("nodes.zig").Elements;
const Error = @import("document.zig").Error;
const Kind = @import("../../syntax.zig").odin.Kind;
const Nodes = @import("nodes.zig").Nodes;
const Operand = @import("build.zig").Operand;
const Range = @import("nodes.zig").Range;
const Shape = @import("build.zig").Shape;
const Step = @import("build.zig").Step;
const declarations = @import("declaration.zig");
pub const Owner = enum { generic, selection };

pub const Block = struct {
    close: u32,
    is_do: bool = false,
    is_fitted: bool = false,
    is_moved: bool = false,
    node: u32,
    owner: Owner = .generic,
    start: u32,
};

pub const Branch = struct { end: u32, node: u32, start: u32 };

pub const Run = struct {
    first: u32,
    last: u32,
    line: u32 = 0,
    owner: Owner = .generic,
};

pub const Statements = struct {
    child: ?u32,
    end: u32,
    is_fitted: bool,
    line_previous: ?u32 = null,
};

pub const Condition = struct { has_initial: bool, is_call: bool };

pub fn run_of(nodes: *const Nodes, first: u32) Run {
    assert(first < nodes.tree.count());

    var last = first;

    for (0..nodes.tree.count()) |_| {
        if (nodes.kind_of(last) != .tag) break;

        const next = nodes.tree.sibling_next_of(last) orelse break;

        last = next;

        if (nodes.is_token(nodes.token_behind(nodes.start_of(next)), .paren_open)) {
            last = nodes.tree.sibling_next_of(next) orelse break;
        }
    }

    return .{ .first = first, .last = last };
}

pub fn statements(builder: *Builder, held: *const Statements) Error!void {
    assert(held.end <= builder.nodes.tokens.len);

    const nodes = builder.nodes;
    const machine = builder.machine;
    const first = held.child orelse return machine.plan(&.{.{ .concatenate = 1 }});

    if (nodes.start_of(first) >= held.end) return machine.plan(&.{.{ .concatenate = 1 }});

    const run = run_of(nodes, first);
    const core = core_of(nodes, run);
    const line = nodes.position_of(&machine.lines, start_of(nodes, core)).line;
    const is_joined = held.line_previous == line and machine.comments.region_at(line) == null;

    try machine.plan(&.{
        .{ .concatenate = 2 },
        .{ .visit = .{ .statements = .{
            .child = nodes.tree.sibling_next_of(run.last),
            .end = held.end,
            .is_fitted = held.is_fitted,
            .line_previous = builder.end_position(run.last).line,
        } } },
    });

    if (held.is_fitted) try machine.plan(&.{.{ .group = .{ .mode = .fitted } }});

    try machine.plan(&.{.{ .visit = .{ .statement = run } }});

    if (is_joined) {
        try machine.plan(&.{
            .{ .space = .{ .text = "; " } },
            .{ .concatenate = 2 },
            .{ .group = .{} },
        });
    }
}

pub fn statement(builder: *Builder, run: Run) Error!void {
    assert(run.first <= run.last);

    const nodes = builder.nodes;
    const machine = builder.machine;
    const core = core_of(nodes, run);
    var position = nodes.position_of(&machine.lines, start_of(nodes, core));

    if (run.line > 0) position.line = run.line;
    if (machine.comments.region_at(position.line) != null) return region(builder, run, core);
    if (declarations.is_declaration(nodes, core)) {
        return declarations.declaration(builder, .{ .core = core, .run = run });
    }

    try machine.plan(&.{
        .{ .locate = builder.end_position(run.last) },
        .{ .concatenate = 2 },
    });

    try body_plan(builder, &.{ .first = run.first, .last = core, .owner = run.owner });
    try lead_plan(builder, run);

    try machine.plan(&.{.{ .move = .{ .position = position } }});
}

fn region(builder: *Builder, run: Run, core: u32) Error!void {
    assert(core < builder.nodes.tree.count());
    assert(run.first <= core);

    const nodes = builder.nodes;
    const machine = builder.machine;
    const first = nodes.start_of(run.first);
    const token = if (nodes.child_of(core, .attributes)) |_| first else start_of(nodes, core);
    const position = nodes.position_of(&machine.lines, start_of(nodes, core));
    const held = machine.comments.region_at(position.line).?;

    if (machine.region_end > position.line) {
        return machine.plan(&.{.{ .handle = .empty }});
    }

    machine.region_end = held.line_end;

    var end = builder.end_position(run.last);

    end.line = held.line_end;

    try machine.plan(&.{.{ .region = .{
        .end = end,
        .position = nodes.position_of(&machine.lines, token),
        .text = held.text,
    } }});
}

fn core_of(nodes: *const Nodes, run: Run) u32 {
    assert(run.first <= run.last);

    var held = run.last;

    for (0..nodes.tree.count()) |_| {
        switch (nodes.kind_of(held)) {
            .label_statement, .tagged_block => held = nodes.tree.child_last_of(held).?,
            else => break,
        }
    }

    return held;
}

fn start_of(nodes: *const Nodes, core: u32) u32 {
    assert(core < nodes.tree.count());

    return switch (nodes.kind_of(core)) {
        .using_statement => blk: {
            const inner = nodes.tree.child_last_of(core).?;

            break :blk if (declarations.is_declaration(nodes, inner))
                declarations.start_of(nodes, inner)
            else
                nodes.start_of(core);
        },
        else => declarations.start_of(nodes, core),
    };
}

pub fn lead_plan(builder: *Builder, run: Run) Error!void {
    assert(run.first <= run.last);

    const nodes = builder.nodes;
    const core = core_of(nodes, run);
    const is_switch = nodes.kind_of(core) == .switch_statement;

    if (is_switch) {
        try label_plan(builder, run);
        try directives_plan(builder, run, .rest);
    } else {
        try directives_plan(builder, run, .rest);
        try label_plan(builder, run);
    }

    try directives_plan(builder, run, .state);
    try builder.machine.plan(&.{.{ .handle = .nil }});
}

fn label_plan(builder: *Builder, run: Run) Error!void {
    assert(run.first <= run.last);

    const nodes = builder.nodes;

    if (nodes.kind_of(run.last) != .label_statement) return;

    const label = nodes.tree.child_first_of(run.last).?;

    try builder.machine.plan(&.{
        .{ .visit = .{ .expression = .single(label) } },
        .{ .text = ":" },
        .{ .space = .{} },
        .{ .concatenate = 4 },
    });
}

fn directives_plan(builder: *Builder, run: Run, wanted: enum { rest, state }) Error!void {
    assert(run.first <= run.last);

    const nodes = builder.nodes;
    var held: ?u32 = core_of(nodes, run);

    for (0..nodes.tree.count()) |_| {
        const node = held orelse return;

        if (nodes.kind_of(node) == .tag) {
            const is_state = is_state_directive(nodes, node);

            if (is_state == (wanted == .state)) try directive_plan(builder, node);
        }

        if (node == run.first) return;

        held = nodes.tree.sibling_previous_of(node) orelse blk: {
            const parent = nodes.tree.parent_of(node) orelse return;

            break :blk switch (nodes.kind_of(parent)) {
                .label_statement, .tagged_block => parent,
                else => null,
            };
        };
    }
}

fn directive_plan(builder: *Builder, tag: u32) Error!void {
    assert(tag < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const open = nodes.token_beyond(nodes.end_of(tag));
    const value = nodes.tree.sibling_next_of(tag).?;
    const is_enclosing = nodes.start_of(value) > open;

    if (is_enclosing) {
        assert(nodes.is_token(open, .paren_open));

        return builder.machine.plan(&.{
            try builder.directive(tag),
            .{ .text = "(" },
            .{ .visit = .{ .expression = .single(value) } },
            .{ .text = ") " },
            .{ .concatenate = 5 },
        });
    }

    try builder.machine.plan(&.{
        try builder.directive(tag),
        .{ .space = .{ .breaks = false } },
        .{ .concatenate = 3 },
    });
}

fn is_state_directive(nodes: *const Nodes, node: u32) bool {
    assert(node < nodes.tree.count());

    for (state_directives) |name| {
        if (nodes.is_directive(node, name)) return true;
    }

    return false;
}

fn body_plan(builder: *Builder, run: *const Run) Error!void {
    assert(run.first <= run.last);

    const nodes = builder.nodes;
    const node = run.last;

    switch (nodes.kind_of(node)) {
        .assignment_statement, .update_statement => try assignment(builder, node),
        .block => try builder.machine.plan(&.{
            .{ .visit = .{ .block = block_of(nodes, node) } },
            .{ .concatenate = 2 },
        }),
        .break_statement, .continue_statement, .fallthrough_statement => {
            try jump(builder, node);
        },
        .defer_statement => try deferral(builder, node),
        .for_statement => try loop(builder, node),
        .if_statement, .when_statement => try builder.machine.plan(&.{
            .{ .visit = .{ .branch = .{
                .end = nodes.end_of(node),
                .node = node,
                .start = nodes.start_of(node),
            } } },
            .{ .concatenate = 2 },
        }),
        .in_expression => {
            if (run.owner == .selection) {
                try membership(builder, node);
            } else {
                try expression(builder, node);
            }
        },
        .return_statement => try returned(builder, node),
        .switch_case => try case(builder, node),
        .switch_statement => try selection(builder, node),
        .using_statement => try using(builder, node),
        else => try expression(builder, node),
    }
}

pub fn block_of(nodes: *const Nodes, node: u32) Block {
    assert(nodes.kind_of(node) == .block);

    return .{ .close = nodes.end_of(node) - 1, .node = node, .start = nodes.start_of(node) };
}

pub fn block(builder: *Builder, held: Block) Error!void {
    assert(held.start <= held.close);

    const nodes = builder.nodes;
    const machine = builder.machine;
    const start = nodes.position_of(&machine.lines, held.start);
    const child = child_from(nodes, .{ .node = held.node, .token = held.start });

    if (held.is_do) {
        const run = run_of(nodes, child.?);
        const end = builder.end_position(run.last);

        return machine.plan(&.{
            .{ .text = "do" },
            .{ .space = .{ .breaks = false } },
            .{ .locate = start },
            .{ .handle = .nil },
            .{ .visit = .{ .statements = .{
                .child = child,
                .end = nodes.end_of(run.last),
                .is_fitted = held.is_fitted,
            } } },
            .{ .comments = end.offset },
            .{ .concatenate = 4 },
        });
    }

    const end = nodes.end_position(&machine.lines, held.close + 1);

    try machine.plan(&.{
        .{ .move = .{ .position = end } },
        .{ .text = "}" },
        .{ .concatenate = 4 },
    });

    if (held.owner != .selection) try machine.plan(&.{.{ .nest = .{} }});

    try machine.plan(&.{
        .{ .mark = start },
        .{ .text = "{" },
        .{ .handle = .nil },
        .{ .visit = .{ .statements = .{
            .child = child,
            .end = held.close,
            .is_fitted = held.is_fitted,
        } } },
        .{ .comments_enclosed = end.offset },
        .{ .concatenate = 2 },
    });
}

const Bound = struct { node: u32, token: u32 };

fn child_from(nodes: *const Nodes, bound: Bound) ?u32 {
    assert(bound.node < nodes.tree.count());

    var child = nodes.tree.child_first_of(bound.node);

    for (0..nodes.tree.count()) |_| {
        const held = child orelse return null;
        if (nodes.start_of(held) >= bound.token) return held;

        child = nodes.tree.sibling_next_of(held);
    }

    return null;
}

fn body_block(builder: *const Builder, bound: Bound) Block {
    assert(bound.node < builder.nodes.tree.count());
    assert(bound.token < builder.nodes.tokens.len);

    const node = bound.node;
    const nodes = builder.nodes;

    if (nodes.token_within(
        node,
        .do_keyword,
        .{ .end = nodes.end_of(node), .start = bound.token },
    )) |keyword| {
        const child = child_from(nodes, .{ .node = node, .token = keyword }).?;

        return .{
            .close = nodes.end_of(run_of(nodes, child).last),
            .is_do = true,
            .node = node,
            .start = nodes.start_of(child),
        };
    }

    return block_of(nodes, nodes.child_of(node, .block).?);
}

fn block_plan(builder: *Builder, held: Block) Error!void {
    assert(held.start <= held.close);

    const nodes = builder.nodes;
    const machine = builder.machine;
    const start = nodes.position_of(&machine.lines, held.start);
    const token_end = if (held.is_do) held.close else held.close + 1;
    const end = nodes.end_position(&machine.lines, token_end);

    try machine.plan(&.{
        .{ .move = .{ .position = start } },
        .{ .visit = .{ .block = held } },
        .{ .concatenate = 2 },
        .glue,
        .{ .locate = end },
    });

    if (!held.is_moved) try machine.plan(&.{.{ .locate = start }});
}

pub fn branch(builder: *Builder, held: Branch) Error!void {
    assert(held.node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const node = held.node;
    const is_when = nodes.is_token(held.start, .when_keyword);
    const body = body_block(builder, .{ .node = node, .token = held.start });
    const clause = clause_next(nodes, node);
    const is_fitted = body.is_do and !is_when;

    if (is_fitted) {
        try builder.machine.plan(&.{.{ .group = .{ .mode = .fitted } }});
    }

    if (clause) |following| {
        try otherwise_plan(builder, .{
            .clause = following,
            .end = held.end,
            .is_broken = body.is_do and !is_when,
            .is_when = is_when,
        });
    }

    try block_plan(builder, body);

    const body_start = if (body.is_do) nodes.token_behind(body.start) else body.start;

    if (is_when) {
        const outer: Range = .{ .end = body_start, .start = held.start + 1 };
        const subject = operand_within(builder, node, outer).?;

        return builder.machine.plan(&.{
            .{ .text = "when" },
            .{ .visit = .{ .expression = subject } },
            .glue,
        });
    }

    try header_plan(builder, .{ .end = body_start, .node = node, .start = held.start + 1 });
}

fn clause_next(nodes: *const Nodes, node: u32) ?u32 {
    assert(node < nodes.tree.count());

    const first = switch (nodes.kind_of(node)) {
        .if_statement, .when_statement => nodes.tree.child_first_of(node),
        else => nodes.tree.sibling_next_of(node),
    };

    var child = first;

    for (0..nodes.tree.count()) |_| {
        const held = child orelse return null;

        switch (nodes.kind_of(held)) {
            .else_clause, .else_if_clause, .else_when_clause => return held,
            else => child = nodes.tree.sibling_next_of(held),
        }
    }

    return null;
}

fn otherwise_plan(
    builder: *Builder,
    held: struct { clause: u32, end: u32, is_broken: bool, is_when: bool },
) Error!void {
    assert(held.clause < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const machine = builder.machine;
    const clause = held.clause;

    if (held.is_broken) {
        try machine.plan(&.{.{ .concatenate = 2 }});
    } else {
        try machine.plan(&.{if (held.is_when) .glue else .separate});
    }

    if (nodes.kind_of(clause) == .else_clause) {
        const body = body_block(builder, .{ .node = clause, .token = nodes.start_of(clause) });

        try block_plan(builder, body);
        try machine.plan(&.{.{ .text = "else" }});
    } else {
        const start = nodes.token_beyond(nodes.start_of(clause) + 1);
        const position = nodes.position_of(&machine.lines, start);

        try machine.plan(&.{
            .{ .text = "else" },
            .{ .locate = position },
            .{ .move = .{ .position = position } },
            .{ .visit = .{ .branch = .{ .end = held.end, .node = clause, .start = start } } },
            .{ .locate = nodes.end_position(&machine.lines, held.end) },
            .{ .concatenate = 2 },
            .glue,
        });
    }

    if (held.is_broken) {
        const token = nodes.start_of(clause);
        const token_end = nodes.token_behind(token) + 1;
        const end = nodes.end_position(&machine.lines, token_end);
        const start = nodes.position_of(&machine.lines, token);

        const comments: Step = if (start.line > end.line)
            .{ .comments = builder.offset_of(token) }
        else
            .{ .handle = .nil };

        try machine.plan(&.{ comments, .{ .newline = 1 }, .{ .concatenate = 3 } });
    }
}

const Header = struct { end: u32, node: u32, start: u32 };

fn header_plan(builder: *Builder, held: Header) Error!void {
    assert(held.node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const range: Range = .{ .end = held.end, .start = held.start };
    const semicolon = nodes.token_within(held.node, .semicolon, range);
    const rest: Range = .{ .end = held.end, .start = semicolon orelse held.start };
    const subject = operand_within(builder, held.node, rest).?;

    const initial = initial: {
        const end = semicolon orelse break :initial null;
        const bound: Bound = .{ .node = held.node, .token = held.start };
        const child = child_from(nodes, bound) orelse break :initial null;

        break :initial if (nodes.start_of(child) < end) run_of(nodes, child) else null;
    };

    const run = initial orelse {
        const shape = builder.shape_of(subject);

        return builder.machine.plan(&.{
            .{ .text = "if" },
            .{ .space = .{ .breaks = false } },
            .{ .visit = .{ .expression = subject } },
            .{ .group = .{} },
            .{ .concatenate = 2 },
            .{ .visit = .{ .condition = .{
                .has_initial = false,
                .is_call = switch (shape) {
                    .call, .call_negated, .selector_call, .selector_call_negated => true,
                    else => false,
                },
            } } },
        });
    };

    try builder.machine.plan(&.{
        .{ .text = "if" },
        .{ .visit = .{ .statement = run } },
        .{ .group = .{ .name = .initial } },
        .{ .text = ";" },
        .{ .concatenate = 2 },
        .glue,
        .{ .space = .{} },
        .{ .visit = .{ .expression = subject } },
        .{ .group = .{} },
        .{ .concatenate = 2 },
        .{ .group = .{} },
        .{ .visit = .{ .condition = .{
            .has_initial = true,
            .is_call = is_ending_with_call(builder, run.last),
        } } },
    });
}

fn is_ending_with_call(builder: *const Builder, node: u32) bool {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;

    switch (nodes.kind_of(node)) {
        .assignment_statement, .update_statement, .variable_declaration => {},
        else => return false,
    }

    const operator = operator_of(nodes, node) orelse return false;
    var elements = nodes.elements(node, .{ .end = nodes.end_of(node), .start = operator });
    var shape: Shape = .other;

    for (0..nodes.tree.count()) |_| {
        shape = builder.shape_of(builder.operand_of(elements.next() orelse break));
    }

    return shape == .call or shape == .selector_call;
}

pub fn condition(builder: *Builder, held: Condition) Error!void {
    const documents = &builder.machine.documents;
    const end = builder.machine.values.pop().?;
    const begin = builder.machine.values.pop().?;

    const inner = if (held.is_call) blk: {
        const hung = try documents.nest(.{ .columns = 3, .inner = end });
        const choice = try documents.break_or(.{
            .broken = end,
            .fitting = if (held.has_initial) hung else end,
            .name = .initial,
        });

        break :blk try documents.concatenate(&.{ begin, choice });
    } else try documents.nest(.{
        .columns = 3,
        .inner = try documents.concatenate(&.{ begin, end }),
    });

    const grouped = try documents.group(.{ .inner = inner });

    try builder.machine.values.pushed(grouped);
}

fn assignment(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const operator = operator_of(nodes, node).?;
    const left = nodes.elements(node, .{ .end = operator, .start = nodes.start_of(node) });
    const right = nodes.elements(node, .{ .end = nodes.end_of(node), .start = operator });

    try values_plan(builder, right, .assignment);

    try builder.machine.plan(&.{
        .{ .handle = .nil },
        .{ .visit = .{ .list = .{ .elements = left, .is_glued = true } } },
        .{ .text = " " },
        .{ .text = nodes.token_text(operator) },
        .{ .concatenate = 3 },
        .{ .group = .{} },
        .{ .concatenate = 2 },
    });
}

fn membership(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const left = nodes.tree.child_first_of(node).?;
    const operator = nodes.token_beyond(nodes.end_of(left));
    const right = nodes.elements(node, .{ .end = nodes.end_of(node), .start = operator });

    try values_plan(builder, right, .assignment);

    if (std.mem.eql(u8, nodes.text_of(left), "_")) {
        return builder.machine.plan(&.{
            .{ .text = "_" },
            .{ .space = .{} },
            .{ .text = "in" },
            .{ .concatenate = 4 },
        });
    }

    try builder.machine.plan(&.{
        .{ .visit = .{ .expression = .single(left) } },
        .{ .text = " in" },
        .{ .concatenate = 2 },
        .{ .group = .{} },
        .{ .concatenate = 2 },
    });
}

pub fn values_plan(
    builder: *Builder,
    elements: Elements,
    caller: Caller,
) Error!void {
    const layout = builder.layout_of(elements);

    switch (layout) {
        .choice => try builder.machine.plan(&.{
            .{ .group = .{} },
            .{ .nest_broken = .assignments },
            .{ .concatenate = 2 },
            .{ .group = .{} },
        }),
        .joined => try builder.machine.plan(&.{ .{ .group = .{} }, .glue, .{ .group = .{} } }),
        .nested => try builder.machine.plan(&.{
            .{ .group = .{} },
            .separate,
            .{ .nest = .{} },
            .{ .group = .{} },
        }),
    }

    try builder.machine.plan(&.{
        .{ .handle = .nil },
        .{ .visit = .{ .list = .{ .caller = caller, .elements = elements } } },
    });

    if (layout == .choice) {
        try builder.machine.plan(&.{
            .{ .space = .{} },
            .{ .nest = .{} },
            .{ .group = .{ .name = .assignments } },
            .{ .concatenate = 2 },
        });
    }
}

fn operator_of(nodes: *const Nodes, node: u32) ?u32 {
    assert(node < nodes.tree.count());

    var child = nodes.tree.child_first_of(node);
    var token = nodes.start_of(node);

    for (nodes.start_of(node)..nodes.end_of(node)) |_| {
        if (token >= nodes.end_of(node)) return null;

        if (child) |held| {
            if (nodes.start_of(held) <= token) {
                token = @max(token, nodes.end_of(held));
                child = nodes.tree.sibling_next_of(held);

                continue;
            }
        }

        if (is_assignment(nodes.kinds[token])) return token;

        token += 1;
    }

    return null;
}

fn is_assignment(kind: Kind) bool {
    return switch (kind) {
        .ampersand_ampersand_equal,
        .ampersand_equal,
        .ampersand_tilde_equal,
        .bar_bar_equal,
        .bar_equal,
        .colon_equal,
        .equal,
        .greater_greater_equal,
        .less_less_equal,
        .minus_equal,
        .percent_equal,
        .percent_percent_equal,
        .plus_equal,
        .slash_equal,
        .star_equal,
        .tilde_equal,
        => true,
        else => false,
    };
}

fn expression(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    try builder.machine.plan(&.{
        .{ .visit = .{ .expression = .single(node) } },
        .{ .concatenate = 2 },
    });
}

fn jump(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const keyword = nodes.token_text(nodes.start_of(node));

    const label = nodes.tree.child_first_of(node) orelse {
        return builder.machine.plan(&.{ .{ .text = keyword }, .{ .concatenate = 2 } });
    };

    try builder.machine.plan(&.{
        .{ .text = keyword },
        .{ .concatenate = 2 },
        .{ .visit = .{ .expression = .single(label) } },
        .glue,
    });
}

fn deferral(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    const run = run_of(builder.nodes, builder.nodes.tree.child_first_of(node).?);

    try builder.machine.plan(&.{
        .{ .text = "defer" },
        .{ .concatenate = 2 },
        .{ .visit = .{ .statement = run } },
        .glue,
    });
}

fn using(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const start = nodes.start_of(node);
    const held = nodes.elements(node, .{ .end = nodes.end_of(node), .start = start + 1 });

    try builder.machine.plan(&.{
        .{ .text = "using" },
        .{ .handle = .nil },
        .{ .visit = .{ .list = .{ .elements = held } } },
        .glue,
        .{ .concatenate = 2 },
    });
}

fn returned(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const start = nodes.start_of(node);
    const held = nodes.elements(node, .{ .end = nodes.end_of(node), .start = start + 1 });
    var elements = held;
    var count: u32 = 0;
    var last: Operand = undefined;

    for (0..nodes.tree.count()) |_| {
        last = builder.operand_of(elements.next() orelse break);
        count += 1;
    }

    if (count == 0) {
        return builder.machine.plan(&.{ .{ .text = "return" }, .{ .concatenate = 2 } });
    }

    if (count == 1) {
        const inner = builder.stripped(last);

        switch (builder.shape_of(inner)) {
            .call, .literal => {},
            else => return returned_enclosed(builder, inner),
        }
    }

    const shape = builder.shape_of(last);

    if (shape == .literal) {
        return builder.machine.plan(&.{
            .{ .text = "return" },
            .{ .text = " " },
            .{ .handle = .nil },
            .{ .visit = .{ .list = .{ .elements = held } } },
            .{ .concatenate = 4 },
        });
    }

    if (shape == .call) {
        return builder.machine.plan(&.{
            .{ .text = "return" },
            .{ .concatenate = 2 },
            .{ .handle = .nil },
            .{ .visit = .{ .list = .{ .elements = held } } },
            .glue,
        });
    }

    try builder.machine.plan(&.{
        .{ .text = "return" },
        .{ .concatenate = 2 },
        .{ .handle = .nil },
        .{ .visit = .{ .list = .{ .elements = held, .is_grouped = true } } },
        .{ .nest = .{} },
        .{ .group = .{} },
        .glue,
    });
}

fn returned_enclosed(builder: *Builder, inner: Operand) Error!void {
    assert(inner.last < builder.nodes.tree.count());

    try builder.machine.plan(&.{
        .{ .text = "return" },
        .{ .text = "(" },
        .{ .handle = .nil },
        .{ .choice = .unnamed },
        .{ .space = .{} },
        .{ .visit = .{ .expression = inner } },
        .{ .concatenate = 5 },
        .{ .nest = .{} },
        .{ .text = " \\" },
        .{ .handle = .nil },
        .{ .choice = .unnamed },
        .{ .space = .{ .text = "" } },
        .{ .text = ")" },
        .{ .handle = .nil },
        .{ .choice = .unnamed },
        .{ .concatenate = 4 },
        .{ .group = .{} },
    });
}

fn loop(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const machine = builder.machine;
    const body = body_block(builder, .{ .node = node, .token = nodes.start_of(node) });
    const body_start = if (body.is_do) nodes.token_behind(body.start) else body.start;
    const start = nodes.start_of(node) + 1;
    const range: Range = .{ .end = body_start, .start = start };

    if (body.is_do) try machine.plan(&.{.{ .group = .{ .mode = .fitted } }});

    try block_plan(builder, body);

    if (nodes.token_within(node, .in_keyword, range)) |keyword| {
        const held: Domain = .{ .end = body_start, .keyword = keyword, .start = start };

        return loop_range(builder, node, held);
    }

    try machine.plan(&.{
        .{ .nest = .{ .columns = 4 } },
        .{ .group = .{} },
        .{ .concatenate = 2 },
    });

    const first = nodes.token_within(node, .semicolon, range) orelse {
        if (operand_within(builder, node, .{ .end = body_start, .start = start })) |held| {
            try condition_plan(builder, held, false);
        }

        return machine.plan(&.{.{ .text = "for" }});
    };

    try clauses_plan(builder, node, .{ .end = body_start, .semicolon = first, .start = start });
}

const Clauses = struct { end: u32, semicolon: u32, start: u32 };

fn clauses_plan(builder: *Builder, node: u32, clauses: Clauses) Error!void {
    assert(clauses.start <= clauses.end);
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const machine = builder.machine;
    const first = clauses.semicolon;
    const end = clauses.end;
    const rest: Range = .{ .end = end, .start = first + 1 };
    const second = nodes.token_within(node, .semicolon, rest) orelse end;
    const initial = operand_within(builder, node, .{ .end = first, .start = clauses.start });
    const held = operand_within(builder, node, .{ .end = second, .start = first });
    const post = operand_within(builder, node, .{ .end = end, .start = second });
    const is_separated = held != null and initial != null;

    if (post) |after| {
        try machine.plan(&.{
            .{ .text = ";" },
            .{ .concatenate = 2 },
            .{ .locate = builder.start_position(&after) },
            .{ .visit = .{ .statement = .{ .first = after.first, .last = after.last } } },
            .{ .group = .{} },
            .separate,
        });
    } else if (is_separated) {
        try machine.plan(&.{ .{ .text = ";" }, .{ .concatenate = 2 } });
    } else {
        assert(second <= end);
    }

    if (held) |inner| try condition_plan(builder, inner, initial != null);

    if (initial) |before| {
        return machine.plan(&.{
            .{ .text = "for" },
            .{ .locate = builder.start_position(&before) },
            .{ .visit = .{ .statement = .{ .first = before.first, .last = before.last } } },
            .{ .group = .{} },
            .{ .text = ";" },
            .{ .concatenate = 2 },
            .glue,
        });
    }

    if (post != null) {
        return machine.plan(&.{ .{ .text = "for" }, .{ .text = ";" }, .glue });
    }

    try machine.plan(&.{.{ .text = "for" }});
}

fn condition_plan(builder: *Builder, held: Operand, is_breaking: bool) Error!void {
    assert(held.first <= held.last);

    try builder.machine.plan(&.{
        .{ .locate = builder.start_position(&held) },
        .{ .space = .{ .breaks = is_breaking } },
        .{ .visit = .{ .expression = held } },
        .{ .group = .{} },
        .{ .concatenate = 3 },
    });
}

const Domain = struct { end: u32, keyword: u32, start: u32 };

fn loop_range(builder: *Builder, node: u32, held: Domain) Error!void {
    assert(held.start <= held.end);
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const machine = builder.machine;
    const semicolon = nodes.token_within(
        node,
        .semicolon,
        .{ .end = held.keyword, .start = held.start },
    );

    const start = semicolon orelse held.start;
    const names = nodes.elements(node, .{ .end = held.keyword, .start = start });
    const source = operand_within(builder, node, .{ .end = held.end, .start = held.keyword }).?;

    try machine.plan(&.{
        .{ .handle = .nil },
        .{ .visit = .{ .list = .{ .elements = names } } },
        .separate,
        .{ .text = "in" },
        .separate,
        .{ .visit = .{ .expression = source } },
        .separate,
        .{ .group = .{ .mode = .fitted } },
        .{ .concatenate = 2 },
    });

    if (semicolon) |token| {
        const initial = operand_within(builder, node, .{ .end = token, .start = held.start }).?;

        return machine.plan(&.{
            .{ .text = "for" },
            .{ .space = .{} },
            .{ .visit = .{ .statement = .{ .first = initial.first, .last = initial.last } } },
            .{ .text = ";" },
            .{ .concatenate = 4 },
        });
    }

    try machine.plan(&.{.{ .text = "for" }});
}

fn is_over_type(builder: *const Builder, node: u32, range: Range) bool {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;

    if (nodes.token_within(node, .in_keyword, range) != null) return true;
    if (nodes.token_within(node, .semicolon, range) != null) return false;

    const held = operand_within(builder, node, range) orelse return false;

    return nodes.kind_of(held.last) == .in_expression;
}

fn selection(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const machine = builder.machine;
    const start = nodes.start_of(node) + 1;
    const end = nodes.end_of(node);
    const open = nodes.token_within(node, .brace_open, .{ .end = end, .start = start }).?;
    const range: Range = .{ .end = open, .start = start };

    try block_plan(builder, .{
        .close = end - 1,
        .is_moved = is_over_type(builder, node, range),
        .node = node,
        .owner = .selection,
        .start = open,
    });

    if (nodes.token_within(node, .in_keyword, range)) |keyword| {
        const right = nodes.elements(node, .{ .end = open, .start = keyword });

        try machine.plan(&.{.glue});
        try values_plan(builder, right, .assignment);

        return machine.plan(&.{
            .{ .text = "switch" },
            .{ .concatenate = 2 },
            .{ .text = "_" },
            .{ .space = .{} },
            .{ .text = "in" },
            .{ .concatenate = 3 },
        });
    }

    const semicolon = nodes.token_within(node, .semicolon, range);
    const split = semicolon orelse start;
    const held = operand_within(builder, node, .{ .end = open, .start = split });
    const initial = operand_within(builder, node, .{ .end = split, .start = start });

    if (held) |inner| {
        const is_member = nodes.kind_of(inner.last) == .in_expression and initial == null;

        if (is_member) {
            return machine.plan(&.{
                .{ .text = "switch" },
                .{ .concatenate = 2 },
                .{ .visit = .{ .statement = .{
                    .first = inner.first,
                    .last = inner.last,
                    .owner = .selection,
                } } },
                .glue,
            });
        }

        try machine.plan(&.{ .{ .visit = .{ .expression = inner } }, .separate });
    }

    if (initial) |before| {
        try machine.plan(&.{
            .{ .visit = .{ .statement = .{ .first = before.first, .last = before.last } } },
            .separate,
            .{ .text = ";" },
            .{ .concatenate = 2 },
        });
    }

    try machine.plan(&.{ .{ .text = "switch" }, .{ .concatenate = 2 } });
}

fn case(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const machine = builder.machine;
    const start = nodes.start_of(node);
    const end = nodes.end_of(node);
    const colon = nodes.token_within(node, .colon, .{ .end = end, .start = start }).?;
    const child = child_from(nodes, .{ .node = node, .token = colon });
    const held = nodes.elements(node, .{ .end = colon, .start = start + 1 });
    var elements = held;

    if (child) |first| {
        const core = core_of(nodes, run_of(nodes, first));

        try machine.plan(&.{
            .{ .locate = nodes.position_of(&machine.lines, start_of(nodes, core)) },
            .{ .newline = 1 },
            .{ .handle = .nil },
            .{ .visit = .{ .statements = .{ .child = child, .end = end, .is_fitted = false } } },
            .{ .concatenate = 2 },
            .{ .nest = .{} },
            .{ .concatenate = 2 },
        });
    }

    try machine.plan(&.{ .{ .text = ":" }, .{ .concatenate = 2 } });

    if (elements.next()) |first| {
        const is_commented = machine.is_commented(.{
            .end = nodes.tokens[nodes.token_behind(colon)].end(),
            .start = builder.offset_of(nodes.start_of(first.first)),
        });

        const list: Step = if (is_commented)
            .{ .visit = .{ .lines = .{ .elements = held } } }
        else
            .{ .visit = .{ .list = .{ .elements = held } } };

        try machine.plan(&.{ .{ .handle = .nil }, list, .{ .group = .{} }, .alignment, .glue });
    }

    try machine.plan(&.{ .{ .text = "case" }, .{ .concatenate = 2 } });
}

fn operand_within(builder: *const Builder, node: u32, range: Range) ?Operand {
    assert(node < builder.nodes.tree.count());

    if (range.start >= range.end) return null;
    return builder.operand_within(node, range);
}

const state_directives = [_][]const u8{
    "#bounds_check",
    "#no_bounds_check",
    "#no_type_assert",
    "#type_assert",
};

const std = @import("std");
const assert = std.debug.assert;
const Builder = @import("build.zig").Builder;
const Error = @import("document.zig").Error;
const Field = @import("field.zig").Field;
const Operand = @import("build.zig").Operand;
const Step = @import("build.zig").Step;
const block_of = @import("statement.zig").block_of;
const field_beyond = @import("field.zig").field_beyond;
const field_next = @import("field.zig").field_next;
const name_next = @import("field.zig").name_next;
pub const Names = struct { end: u32, is_glued: bool = false, start: u32 };

pub const Signature = struct {
    close: u32,
    is_blank_removed: bool = false,
    is_bodied: bool,
    is_lined: bool = false,
    node: u32,
    start: u32,
};

pub const Single = struct { field: Field, is_blank_removed: bool };

pub fn names(builder: *Builder, held: Names) Error!void {
    const nodes = builder.nodes;

    const name = name_next(nodes, .{ .end = held.end, .start = held.start }) orelse {
        return builder.machine.plan(&.{.{ .concatenate = 1 }});
    };

    const position = nodes.position_of(&builder.machine.lines, name.token);
    const is_last = name.end >= held.end;

    try builder.machine.plan(&.{
        .{ .locate = position },
        .{ .comments = position.offset },
        .{ .text = if (name.is_generic) "$" else "" },
        .{ .text = nodes.token_text(name.token) },
        .{ .concatenate = 3 },
        if (held.is_glued) .glue else .separate,
        .{ .text = if (is_last) "" else "," },
        .{ .concatenate = 2 },
        .{ .visit = .{ .names = .{
            .end = held.end,
            .is_glued = held.is_glued,
            .start = name.end,
        } } },
    });
}

pub fn signature(builder: *Builder, held: Signature) Error!void {
    assert(held.node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const range = .{ .end = held.close, .start = held.start };
    const comments_end = builder.offset_of(held.close);

    const field = field_next(nodes, held.node, .{ .end = range.end, .start = range.start }) orelse {
        return builder.machine.plan(&.{ .{ .comments = comments_end }, .{ .concatenate = 2 } });
    };

    const start = field_beyond(nodes, &field, held.close);
    const following = field_next(nodes, held.node, .{ .end = held.close, .start = start });
    const step: Step = .{ .visit = .{ .single = .{
        .field = field,
        .is_blank_removed = held.is_blank_removed,
    } } };

    if (following) |next| {
        var rest = held;

        rest.start = start;

        const comments: Step = if (held.is_lined)
            .{ .comments = builder.offset_of(next.names_start(nodes)) }
        else
            .{ .handle = .nil };

        return builder.machine.plan(&.{
            step,
            .{ .text = "," },
            comments,
            if (held.is_lined) .{ .newline = 1 } else .{ .space = .{} },
            .{ .concatenate = 5 },
            .{ .visit = .{ .signature = rest } },
        });
    }

    if (held.is_lined) {
        return builder.machine.plan(&.{
            step,
            .{ .text = "," },
            .{ .comments = comments_end },
            .{ .concatenate = 4 },
        });
    }

    const is_first = held.start == signature_start(builder, held);
    const is_trailed = held.is_bodied or !is_first;

    try builder.machine.plan(&.{
        step,
        .{ .text = if (is_trailed) "," else "" },
        .{ .handle = .nil },
        .{ .choice = .unnamed },
        .{ .comments = comments_end },
        .{ .concatenate = 4 },
    });
}

fn signature_start(builder: *const Builder, held: Signature) u32 {
    assert(held.node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const open = nodes.token_find(held.node, .paren_open) orelse return held.start;

    return nodes.token_beyond(open + 1);
}

pub fn single(builder: *Builder, held: Single) Error!void {
    assert(held.field.start <= held.field.end);

    const nodes = builder.nodes;
    const field = held.field;
    const start = field.names_start(nodes);
    const position = nodes.position_of(&builder.machine.lines, start);

    try builder.machine.plan(&.{.{ .group = .{} }});
    try value_plan(builder, field);

    const is_plain = if (held.is_blank_removed) !field.is_named(nodes) else false;

    if (!is_plain) {
        const list: Step = if (field.colon) |colon|
            .{ .visit = .{ .names = .{ .end = colon, .start = start } } }
        else
            .{ .text = "_" };

        try names_plan(builder, field, list);
    }

    try builder.machine.plan(&.{ .{ .locate = position }, .{ .handle = .nil } });
}

fn names_plan(builder: *Builder, field: Field, list: Step) Error!void {
    assert(field.start <= field.end);

    const is_typed = field_type(builder, field) != null;

    if (is_typed) {
        try builder.machine.plan(&.{
            .{ .text = ":" },
            .{ .space = .{ .breaks = false } },
            .{ .concatenate = 3 },
        });
    }

    try builder.machine.plan(&.{ .glue, .{ .concatenate = 2 } });

    if (list == .visit) {
        try builder.machine.plan(&.{ .{ .handle = .nil }, list });
    } else {
        try builder.machine.plan(&.{list});
    }

    var index = flags.len;

    for (0..flags.len) |_| {
        index -= 1;

        if (!field.is_flagged(builder.nodes, flags[index])) continue;

        try builder.machine.plan(&.{ .{ .text = flags[index] }, .glue });
    }

    try builder.machine.plan(&.{.{ .handle = .nil }});
}

fn value_plan(builder: *Builder, field: Field) Error!void {
    assert(field.start <= field.end);

    const range = .{ .end = field.end, .start = field.equal orelse field.end };
    const value = builder.operand_within(
        field.node,
        .{ .end = range.end, .start = range.start },
    );

    const typed = field_type(builder, field) orelse {
        return builder.machine.plan(&.{
            .{ .text = ":" },
            .glue,
            .{ .text = "=" },
            .{ .concatenate = 2 },
            .{ .visit = .{ .expression = value.? } },
            .glue,
        });
    };

    if (value) |held| {
        try builder.machine.plan(&.{
            .{ .text = "=" },
            .glue,
            .{ .visit = .{ .expression = held } },
            .glue,
        });
    }

    try builder.machine.plan(&.{ .{ .visit = .{ .expression = typed } }, .{ .concatenate = 2 } });
}

pub fn field_type(builder: *const Builder, field: Field) ?Operand {
    assert(field.start <= field.end);

    const nodes = builder.nodes;

    if (nodes.kind_of(field.node) == .type) {
        if (field.colon == null) return .{ .first = field.node, .last = field.node };
    }

    const start = field.colon orelse field.names_start(nodes);
    const end = field.equal orelse field.end;

    if (start >= end) return null;

    var held = builder.operand_within(field.node, .{ .end = end, .start = start }) orelse {
        return null;
    };

    if (held.first == held.last) return held;
    if (nodes.kind_of(held.last) != .string) return held;

    held.last = nodes.tree.sibling_previous_of(held.last).?;

    return held;
}

pub fn procedure(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;

    if (nodes.child_of(node, .block)) |block| {
        const start = nodes.position_of(&builder.machine.lines, nodes.start_of(block));

        try builder.machine.plan(&.{
            .{ .locate = start },
            .{ .move = .{ .position = start } },
            .{ .visit = .{ .block = block_of(nodes, block) } },
            .{ .concatenate = 2 },
            .{ .group = .{} },
            .glue,
        });
    } else if (nodes.child_of(node, .uninitialized)) |mark| {
        try builder.machine.plan(&.{ .{ .text = nodes.text_of(mark) }, .glue });
    } else {
        assert(nodes.child_of(node, .parameters) != null);
    }

    try tags_plan(builder, node);

    try builder.machine.plan(&.{.{ .group = .{} }});

    if (nodes.child_of(node, .where_clause)) |clause| {
        try builder.machine.plan(&.{ .{ .visit = .{ .clause = clause } }, .glue });
    }

    try procedure_type(builder, node);
}

fn tags_plan(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    var index = procedure_tags.len;

    try builder.machine.plan(&.{ .glue, .{ .group = .{} }, .{ .concatenate = 2 } });

    for (0..procedure_tags.len) |_| {
        index -= 1;

        if (nodes.tag_of(node, procedure_tags[index]) == null) continue;

        try builder.machine.plan(&.{ .{ .text = procedure_tags[index] }, .glue });
    }

    try builder.machine.plan(&.{
        .phantom,
        .{ .handle = .nil },
        .{ .choice = .unnamed },
        .{ .handle = .nil },
    });
}

pub fn procedure_type(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const parameters = nodes.child_of(node, .parameters).?;
    const returned = nodes.child_of(node, .type);
    const close = nodes.end_of(parameters) - 1;
    const last = returned orelse parameters;
    const is_lined = builder.machine.is_commented(.{
        .end = nodes.tokens[nodes.end_of(last) - 1].end(),
        .start = builder.offset_of(nodes.start_of(node)),
    });

    if (is_lined) try builder.machine.plan(&.{.{ .group = .{ .mode = .broken } }});
    if (returned != null) try results_plan(builder, node);

    const start = nodes.token_beyond(nodes.start_of(parameters) + 1);
    const is_empty = start == close;

    try builder.machine.plan(&.{
        .{ .handle = if (is_empty) .empty else .nil },
        if (is_empty) .{ .handle = .empty } else .{ .space = .{ .text = "" } },
        .{ .concatenate = 2 },
        .{ .visit = .{ .signature = .{
            .close = close,
            .is_bodied = true,
            .is_lined = is_lined,
            .node = parameters,
            .start = start,
        } } },
        .{ .nest = .{} },
        .{ .space = .{ .text = "" } },
        .{ .text = ")" },
        .{ .concatenate = 4 },
    });

    const convention = nodes.child_of(node, .calling_convention) orelse {
        return builder.machine.plan(&.{.{ .text = "proc(" }});
    };

    try builder.machine.plan(&.{
        .{ .text = "proc" },
        .{ .text = nodes.text_of(convention) },
        .glue,
        .{ .text = "(" },
        .glue,
    });
}

fn results_plan(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const returned = nodes.child_of(node, .type).?;
    const inner = nodes.unwrapped(returned);

    if (nodes.kind_of(inner) == .empty_type) {
        return builder.machine.plan(&.{ .{ .text = "->" }, .glue, .{ .text = "!" }, .glue });
    }

    const is_tuple = nodes.kind_of(inner) == .tuple_type;

    if (is_tuple) {
        const close = nodes.end_of(inner) - 1;
        const start = nodes.token_beyond(nodes.start_of(inner) + 1);
        const first = field_next(nodes, inner, .{ .end = close, .start = start }) orelse return;
        const is_sole = field_beyond(nodes, &first, close) >= close;
        const is_plain = is_sole and !first.is_named(nodes);

        try builder.machine.plan(&.{.glue});

        if (is_plain) {
            try result_plan(builder, .{ .field = first, .node = node });
        } else {
            try builder.machine.plan(&.{
                .{ .text = "(" },
                .{ .space = .{ .text = "" } },
                .{ .visit = .{ .signature = .{
                    .close = close,
                    .is_blank_removed = true,
                    .is_bodied = true,
                    .node = inner,
                    .start = start,
                } } },
                .{ .nest = .{} },
                .{ .space = .{ .text = "" } },
                .{ .text = ")" },
                .{ .concatenate = 4 },
            });
        }
    } else {
        try builder.machine.plan(&.{.glue});

        const field: Field = .{
            .colon = null,
            .end = nodes.end_of(returned),
            .equal = null,
            .node = returned,
            .start = nodes.start_of(returned),
        };

        try result_plan(builder, .{ .field = field, .node = node });
    }

    try builder.machine.plan(&.{ .{ .text = "->" }, .glue });
}

fn result_plan(
    builder: *Builder,
    held: struct { field: Field, node: u32 },
) Error!void {
    assert(held.node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const typed = field_type(builder, held.field).?;
    const kind = nodes.kind_of(nodes.unwrapped(typed.last));
    const is_procedure = kind == .procedure_type or kind == .procedure;
    const is_claused = nodes.child_of(held.node, .where_clause) != null;

    try builder.machine.plan(&.{
        .{ .visit = .{ .single = .{ .field = held.field, .is_blank_removed = true } } },
        .{ .visit = .{ .result = .{
            .is_choice = is_procedure and !is_claused,
            .is_enclosed = is_procedure and is_claused,
        } } },
    });
}

pub fn result(builder: *Builder, held: ResultForm) Error!void {
    const documents = &builder.machine.documents;
    const field = builder.machine.values.pop().?;
    const comma = try documents.break_or(.{ .broken = try documents.text(",") });
    const trailed = try documents.concatenate(&.{ field, comma });
    const plain = try documents.nest(.{ .inner = try documents.group(.{ .inner = field }) });
    const edge = try documents.space(&.{ .text = "" });
    const enclosed = try documents.concatenate(&.{
        try documents.text("("),
        try documents.nest(.{ .inner = try documents.concatenate(&.{ edge, trailed }) }),
        edge,
        try documents.text(")"),
    });

    const chosen = if (held.is_enclosed)
        enclosed
    else if (held.is_choice)
        try documents.break_or(.{ .broken = enclosed, .fitting = plain })
    else
        plain;

    try builder.machine.values.pushed(chosen);
}

pub const ResultForm = struct { is_choice: bool, is_enclosed: bool };

const flags = [_][]const u8{
    "#any_int",
    "#c_vararg",
    "#const",
    "#no_alias",
    "#subtype",
    "#by_ptr",
    "using",
    "#no_broadcast",
    "#no_capture",
};

const procedure_tags = [_][]const u8{
    "#bounds_check",
    "#no_bounds_check",
    "#optional_ok",
    "#optional_allocator_error",
};

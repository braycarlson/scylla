const std = @import("std");
const assert = std.debug.assert;
const Builder = @import("build.zig").Builder;
const Caller = @import("build.zig").Caller;
const Error = @import("document.zig").Error;
const Field = @import("field.zig").Field;
const Position = @import("../lines.zig").Position;
const Signature = @import("signature.zig").Signature;
const Step = @import("build.zig").Step;
const field_beyond = @import("field.zig").field_beyond;
const field_next = @import("field.zig").field_next;
const field_type = @import("signature.zig").field_type;
const literals = @import("literal.zig");

pub const Member = struct {
    alignment: u32,
    close: u32,
    is_bits: bool = false,
    node: u32,
    start: u32,
    type_width: u32 = 0,
};

pub const Record = struct { caller: Caller = .generic, keyword: u32, node: u32 };

pub fn record(builder: *Builder, held: Record) Error!void {
    assert(held.node < builder.nodes.tree.count());

    return switch (builder.nodes.kinds[held.keyword]) {
        .bit_field_keyword => bit_field(builder, held),
        .enum_keyword => enumeration(builder, held),
        .struct_keyword => structure(builder, held),
        .union_keyword => union_plan(builder, held),
        else => unreachable,
    };
}

fn structure(builder: *Builder, held: Record) Error!void {
    assert(held.node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const machine = builder.machine;
    const node = held.node;
    const open = brace_of(builder, held);
    const close = nodes.end_of(node) - 1;
    const end = builder.end_position(node);
    const start = nodes.position_of(&machine.lines, held.keyword);
    const inner = nodes.token_beyond(open + 1);

    const first = field_next(nodes, node, .{ .end = close, .start = inner }) orelse {
        const opened: []const Step = if (held.caller == .generic)
            &.{ .{ .text = "{" }, .{ .concatenate = 2 } }
        else
            &.{ .{ .text = "{" }, .glue };

        const is_commented = machine.is_commented(.{
            .end = end.offset,
            .start = start.offset,
        });

        if (is_commented) {
            try machine.plan(&.{
                .{ .comments_enclosed = end.offset },
                .{ .nest = .{} },
                .{ .newline = 1 },
                .{ .text = "}" },
                .{ .concatenate = 4 },
            });
        } else {
            try machine.plan(&.{ .{ .text = "}" }, .{ .concatenate = 2 } });
        }

        try machine.plan(opened);

        return structure_head(builder, held, open);
    };

    const position = nodes.position_of(&machine.lines, first.names_start(nodes));

    try machine.plan(&.{
        .{ .space = .{ .breaks = false } },
        .{ .mark = start },
        .{ .text = "{" },
        .{ .locate = nodes.position_of(&machine.lines, inner) },
        .{ .newline = 1 },
        .{ .locate = position },
        .{ .comments_lead = position.offset },
        .{ .visit = .{ .members = .{
            .alignment = alignment_of(builder, .{ .close = close, .node = node, .start = inner }),
            .close = close,
            .node = node,
            .start = inner,
        } } },
        .{ .group = .{} },
        .{ .concatenate = 2 },
        .{ .nest = .{} },
        .{ .locate = nodes.position_of(&machine.lines, close) },
        .{ .newline = 1 },
        .{ .comments_enclosed = end.offset },
        .{ .text = "}" },
        .{ .concatenate = 7 },
    });

    try structure_head(builder, held, open);
}

fn structure_head(builder: *Builder, held: Record, open: u32) Error!void {
    assert(held.node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const node = held.node;

    if (nodes.child_of(node, .where_clause)) |clause| {
        try builder.machine.plan(&.{ .{ .visit = .{ .clause = clause } }, .glue });
    }

    for ([_][]const u8{ "#min_field_align", "#field_align", "#max_field_align" }) |name| {
        const value = value_of(builder, node, name) orelse continue;
        const text = if (std.mem.eql(u8, name, "#field_align")) "#min_field_align" else name;

        try builder.machine.plan(&.{
            .{ .text = text },
            .glue,
            .{ .visit = .{ .expression = .single(value) } },
            .{ .concatenate = 2 },
        });
    }

    if (value_of(builder, node, "#align")) |value| {
        try builder.machine.plan(&.{
            .{ .text = "#align" },
            .glue,
            .{ .visit = .{ .expression = .single(value) } },
            .glue,
        });
    }

    for ([_][]const u8{ "#simple", "#all_or_none", "#no_copy", "#raw_union", "#packed" }) |name| {
        if (nodes.tag_of(node, name) == null) continue;

        try builder.machine.plan(&.{ .{ .text = name }, .glue });
    }

    if (nodes.child_of(node, .polymorphic_parameters)) |parameters| {
        assert(nodes.start_of(parameters) < open);

        try builder.machine.plan(&.{
            .{ .text = "(" },
            .{ .space = .{ .text = "" } },
            .{ .visit = .{ .signature = signature_of(builder, parameters, false) } },
            .{ .nest = .{} },
            .{ .space = .{ .text = "" } },
            .{ .text = ")" },
            .{ .concatenate = 5 },
        });
    }

    try builder.machine.plan(&.{.{ .text = "struct" }});
}

fn union_plan(builder: *Builder, held: Record) Error!void {
    assert(held.node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const node = held.node;
    const open = brace_of(builder, held);

    try variants_plan(builder, held, .{ .is_glued = true, .open = open });

    if (nodes.child_of(node, .where_clause)) |clause| {
        try builder.machine.plan(&.{ .{ .visit = .{ .clause = clause } }, .glue });
    }

    if (value_of(builder, node, "#align")) |value| {
        try builder.machine.plan(&.{
            .{ .text = "#align" },
            .glue,
            .{ .visit = .{ .expression = .single(value) } },
            .{ .concatenate = 2 },
        });
    }

    for ([_][]const u8{ "#no_nil", "#shared_nil" }) |name| {
        if (nodes.tag_of(node, name) == null) continue;

        try builder.machine.plan(&.{ .{ .text = name }, .separate });
    }

    if (nodes.child_of(node, .polymorphic_parameters)) |parameters| {
        try builder.machine.plan(&.{
            .{ .text = "(" },
            .{ .handle = .nil },
            .{ .visit = .{ .signature = signature_of(builder, parameters, true) } },
            .{ .text = ")" },
            .{ .concatenate = 4 },
        });
    }

    try builder.machine.plan(&.{.{ .text = "union" }});
}

fn enumeration(builder: *Builder, held: Record) Error!void {
    assert(held.node < builder.nodes.tree.count());

    const open = brace_of(builder, held);

    try variants_plan(builder, held, .{ .is_glued = false, .open = open });
    try base_plan(builder, held, open);

    try builder.machine.plan(&.{.{ .text = "enum" }});
}

fn bit_field(builder: *Builder, held: Record) Error!void {
    assert(held.node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const machine = builder.machine;
    const open = brace_of(builder, held);
    const close = nodes.end_of(held.node) - 1;
    const inner = nodes.token_beyond(open + 1);

    if (inner == close) {
        try machine.plan(&.{ .{ .text = "{" }, .glue, .{ .text = "}" }, .{ .concatenate = 2 } });
    } else {
        const position = nodes.position_of(&machine.lines, inner);
        const range: Members = .{ .close = close, .node = held.node, .start = inner };

        try lined_plan(builder, held, .{
            .content = .{ .visit = .{ .members = .{
                .alignment = alignment_of(builder, range),
                .close = close,
                .is_bits = true,
                .node = held.node,
                .start = inner,
                .type_width = type_width_of(builder, range),
            } } },
            .is_glued = false,
            .open = open,
            .position = position,
        });
    }

    try base_plan(builder, held, open);
    try machine.plan(&.{.{ .text = "bit_field" }});
}

fn base_plan(builder: *Builder, held: Record, open: u32) Error!void {
    assert(held.node < builder.nodes.tree.count());

    const range = .{ .end = open, .start = held.keyword };

    const base = builder.operand_within(held.node, .{
        .end = range.end,
        .start = range.start,
    }) orelse return;

    try builder.machine.plan(&.{ .{ .visit = .{ .expression = base } }, .glue });
}

fn variants_plan(
    builder: *Builder,
    held: Record,
    form: struct { is_glued: bool, open: u32 },
) Error!void {
    assert(held.node < builder.nodes.tree.count());
    assert(form.open < builder.nodes.tokens.len);

    const nodes = builder.nodes;
    const machine = builder.machine;
    const close = nodes.end_of(held.node) - 1;
    const elements = nodes.elements(held.node, .{ .end = close, .start = form.open + 1 });
    var upcoming = elements;

    const first = upcoming.next() orelse {
        return machine.plan(&.{ .{ .text = "{" }, .glue, .{ .text = "}" }, .{ .concatenate = 2 } });
    };

    try lined_plan(builder, held, .{
        .content = .{ .visit = .{ .entries = .{
            .alignment = literals.alignment_of(builder, elements),
            .elements = elements,
            .end = builder.end_position(held.node).offset,
            .is_padded = true,
        } } },
        .is_glued = form.is_glued,
        .open = form.open,
        .position = nodes.position_of(&machine.lines, nodes.start_of(first.first)),
    });
}

fn lined_plan(
    builder: *Builder,
    held: Record,
    form: struct {
        content: Step,
        is_glued: bool,
        open: u32,
        position: Position,
    },
) Error!void {
    assert(form.open < builder.nodes.tokens.len);
    assert(held.node < builder.nodes.tree.count());

    const machine = builder.machine;
    const end = builder.end_position(held.node);
    const start = builder.nodes.position_of(&machine.lines, held.keyword);
    const lead = if (form.is_glued) start.offset else builder.offset_of(form.open);

    try machine.plan(&.{
        .{ .space = .{ .breaks = !form.is_glued } },
        .{ .mark = start },
        .{ .text = "{" },
        .{ .locate = form.position },
        .{ .comments = lead },
        .{ .newline = 1 },
        .{ .comments_lead = form.position.offset },
        form.content,
        .{ .concatenate = 3 },
        .{ .nest = .{} },
        .{ .locate = end },
        .{ .newline = 1 },
        .{ .comments_enclosed = end.offset },
        .{ .text = "}" },
        .{ .concatenate = 7 },
    });
}

pub fn members(builder: *Builder, held: *const Member) Error!void {
    assert(held.start <= held.close + 1);

    const nodes = builder.nodes;
    const machine = builder.machine;
    const range = .{ .end = held.close, .start = held.start };
    const field = field_next(nodes, held.node, .{ .end = range.end, .start = range.start }).?;
    const start = field_beyond(nodes, &field, held.close);

    if (field_next(nodes, held.node, .{ .end = held.close, .start = start })) |next| {
        var rest = held.*;

        rest.start = start;

        try machine.plan(&.{
            .{ .text = "," },
            .{ .comments = builder.offset_of(next.names_start(nodes)) },
            .{ .newline = 1 },
            .{ .concatenate = 4 },
            .{ .visit = .{ .members = rest } },
        });
    } else {
        const comments: Step = if (held.is_bits)
            .{ .comments_enclosed = nodes.tokens[held.close].end() }
        else
            .{ .comments = builder.offset_of(held.close) };

        try machine.plan(&.{ .{ .text = "," }, comments, .{ .concatenate = 3 } });
    }

    if (nodes.token_within(field.node, .text, .{ .end = field.end, .start = field.start })) |tag| {
        try tag_plan(builder, tag);
    } else if (tag_node_of(builder, field)) |tag| {
        try tag_plan(builder, nodes.start_of(tag));
    } else {}

    if (held.is_bits) {
        try bits_plan(builder, held, field);
    } else {
        try member_plan(builder, held, field);
    }
}

fn tag_plan(builder: *Builder, token: u32) Error!void {
    assert(token < builder.nodes.tokens.len);

    try builder.machine.plan(&.{
        .{ .comments = builder.offset_of(token) },
        .{ .text = builder.nodes.token_text(token) },
        .{ .concatenate = 2 },
        .glue,
    });
}

fn member_plan(builder: *Builder, held: *const Member, field: Field) Error!void {
    assert(field.start <= field.end);

    const nodes = builder.nodes;
    const start = field.names_start(nodes);
    const is_using = field.is_flagged(nodes, "using");
    const is_subtype = field.is_flagged(nodes, "#subtype");
    const using_width: u32 = if (is_using) 6 else 0;
    const subtype_width: u32 = if (is_subtype) 9 else 0;
    const width = field.names_width(nodes) + using_width + subtype_width;
    const typed = field_type(builder, field).?;

    try builder.machine.plan(&.{
        .{ .text = ":" },
        .{ .text = try builder.padding_of(held.alignment -| width) },
        .{ .concatenate = 6 },
        .{ .visit = .{ .expression = typed } },
        .glue,
    });

    if (field.colon) |colon| {
        try builder.machine.plan(&.{
            .{ .handle = .nil },
            .{ .visit = .{ .names = .{ .end = colon, .start = start } } },
        });
    } else {
        try builder.machine.plan(&.{.{ .text = "_" }});
    }

    try builder.machine.plan(&.{
        .{ .locate = nodes.position_of(&builder.machine.lines, start) },
        .{ .text = if (is_using) "using " else "" },
        .{ .text = if (is_subtype) "#subtype " else "" },
    });
}

fn bits_plan(builder: *Builder, held: *const Member, field: Field) Error!void {
    assert(field.start <= field.end);

    const nodes = builder.nodes;
    const colon = field.colon.?;
    const range = .{ .end = field.end, .start = colon };
    const bar = nodes.token_within(
        field.node,
        .bar,
        .{ .end = range.end, .start = range.start },
    ).?;

    const typed = builder.operand_within(field.node, .{ .end = bar, .start = colon }).?;
    const size = builder.operand_within(field.node, .{ .end = field.end, .start = bar }).?.first;
    const name_width = field.names_width(nodes);
    const type_width = nodes.width_of(typed.last);

    try builder.machine.plan(&.{
        .{ .handle = .nil },
        .{ .visit = .{ .names = .{ .end = colon, .start = field.names_start(nodes) } } },
        .{ .comments = nodes.tokens[nodes.token_behind(colon)].end() },
        .{ .text = ":" },
        .{ .concatenate = 3 },
        .{ .text = try builder.padding_of(held.alignment -| name_width) },
        .{ .visit = .{ .expression = typed } },
        .{ .concatenate = 2 },
        .{ .text = try builder.padding_of(held.type_width -| type_width) },
        .{ .comments = builder.end_position(typed.last).offset },
        .{ .text = "|" },
        .{ .concatenate = 3 },
        .{ .visit = .{ .expression = .single(size) } },
        .glue,
        .glue,
        .glue,
        .{ .concatenate = 2 },
    });
}

const Members = struct { close: u32, node: u32, start: u32 };

fn alignment_of(builder: *const Builder, held: Members) u32 {
    assert(held.start <= held.close + 1);

    const nodes = builder.nodes;
    var longest: u32 = 0;
    var start = held.start;

    for (held.start..held.close + 1) |_| {
        const field = field_next(
            nodes,
            held.node,
            .{ .end = held.close, .start = start },
        ) orelse break;

        const using_width: u32 = if (field.is_flagged(nodes, "using")) 6 else 0;

        longest = @max(longest, field.names_width(nodes) + using_width);
        start = field_beyond(nodes, &field, held.close);
    }

    assert(longest <= nodes.source.len);

    return longest;
}

fn type_width_of(builder: *const Builder, held: Members) u32 {
    assert(held.start <= held.close + 1);

    const nodes = builder.nodes;
    var longest: u32 = 0;
    var start = held.start;

    for (held.start..held.close + 1) |_| {
        const field = field_next(
            nodes,
            held.node,
            .{ .end = held.close, .start = start },
        ) orelse break;

        if (field_type(builder, field)) |typed| {
            longest = @max(longest, nodes.width_of(typed.first));
        }

        start = field_beyond(nodes, &field, held.close);
    }

    assert(longest <= nodes.source.len);

    return longest;
}

fn brace_of(builder: *const Builder, held: Record) u32 {
    assert(held.node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const range = .{ .end = nodes.end_of(held.node), .start = held.keyword };

    return nodes.token_within(
        held.node,
        .brace_open,
        .{ .end = range.end, .start = range.start },
    ).?;
}

fn signature_of(builder: *const Builder, node: u32, is_bodied: bool) Signature {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;

    return .{
        .close = nodes.end_of(node) - 1,
        .is_bodied = is_bodied,
        .node = node,
        .start = nodes.token_beyond(nodes.start_of(node) + 1),
    };
}

fn tag_node_of(builder: *const Builder, field: Field) ?u32 {
    assert(field.start <= field.end);

    const colon = field.colon orelse return null;
    var elements = builder.nodes.elements(field.node, .{ .end = field.end, .start = colon });
    const element = elements.next() orelse return null;

    if (element.first == element.last) return null;
    if (builder.nodes.kind_of(element.last) != .string) return null;
    return element.last;
}

fn value_of(builder: *const Builder, node: u32, name: []const u8) ?u32 {
    assert(name.len > 0);
    assert(node < builder.nodes.tree.count());

    const tag = builder.nodes.tag_of(node, name) orelse return null;

    return builder.nodes.tree.sibling_next_of(tag);
}

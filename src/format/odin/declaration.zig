const std = @import("std");
const assert = std.debug.assert;
const Builder = @import("build.zig").Builder;
const Caller = @import("build.zig").Caller;
const Element = @import("nodes.zig").Element;
const Error = @import("document.zig").Error;
const Nodes = @import("nodes.zig").Nodes;
const Position = @import("../lines.zig").Position;
const Range = @import("nodes.zig").Range;
const Run = @import("statement.zig").Run;
const Visit = @import("build.zig").Visit;
const block_of = @import("statement.zig").block_of;
const lead_plan = @import("statement.zig").lead_plan;
const names_skipped = @import("field.zig").names_skipped;
const values_plan = @import("statement.zig").values_plan;
pub const Attribute = struct { node: u32 };
pub const Declaration = struct { core: u32, run: Run };

pub fn is_declaration(nodes: *const Nodes, node: u32) bool {
    assert(node < nodes.tree.count());

    if (nodes.kind_of(node) != .using_statement) return is_declared(nodes, node);

    return is_declared(nodes, nodes.tree.child_last_of(node).?);
}

fn is_declared(nodes: *const Nodes, node: u32) bool {
    assert(node < nodes.tree.count());

    return switch (nodes.kind_of(node)) {
        .assignment_statement => blk: {
            const range: Range = .{ .end = nodes.end_of(node), .start = nodes.start_of(node) };

            break :blk nodes.token_within(node, .colon_equal, range) != null;
        },
        .bit_field_declaration,
        .const_declaration,
        .const_type_declaration,
        .enum_declaration,
        .foreign_block,
        .import_declaration,
        .overloaded_procedure_declaration,
        .procedure_declaration,
        .struct_declaration,
        .union_declaration,
        .var_declaration,
        .variable_declaration,
        => true,
        else => false,
    };
}

pub fn start_of(nodes: *const Nodes, node: u32) u32 {
    assert(node < nodes.tree.count());

    const attributes = nodes.child_of(node, .attributes) orelse return nodes.start_of(node);

    return nodes.token_beyond(nodes.end_of(attributes));
}

pub fn declaration(builder: *Builder, held: Declaration) Error!void {
    assert(held.core < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const machine = builder.machine;
    const is_using = nodes.kind_of(held.core) == .using_statement;
    const node = if (is_using) nodes.tree.child_last_of(held.core).? else held.core;
    var end = builder.end_position(node);
    var position = nodes.position_of(&machine.lines, start_of(nodes, node));

    if (held.run.line > 0) {
        end.line = held.run.line;
        position.line = held.run.line;
    }

    try machine.plan(&.{
        .{ .locate = end },
        .{ .concatenate = 4 },
    });

    switch (nodes.kind_of(node)) {
        .foreign_block => try foreign_block(builder, node),
        .import_declaration => try import(builder, node),
        else => try valued(builder, node, is_using),
    }

    try lead_plan(builder, held.run);
    try machine.plan(&.{.{ .move = .{ .position = position } }});

    const attributes = nodes.child_of(held.core, .attributes) orelse
        nodes.child_of(node, .attributes) orelse {
        return machine.plan(&.{.{ .handle = .nil }});
    };

    try attributes_plan(builder, .{
        .is_moved = held.run.line > 0,
        .node = attributes,
        .position = position,
    });
}

fn attributes_plan(
    builder: *Builder,
    held: struct { is_moved: bool, node: u32, position: Position },
) Error!void {
    assert(held.node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const machine = builder.machine;
    const first = nodes.tree.child_first_of(held.node).?;
    const position = held.position;
    var start = nodes.position_of(&machine.lines, nodes.start_of(first));

    if (held.is_moved) start.line = position.line;

    if (nodes.tree.sibling_next_of(first) == null) {
        if (word_of(nodes, first)) |word| {
            if (is_inline(nodes.text_of(word))) {
                return machine.plan(&.{
                    .{ .move = .{ .position = start } },
                    .{ .text = "@(" },
                    .{ .visit = .{ .expression = .single(word) } },
                    .{ .text = ")" },
                    .{ .space = .{ .breaks = false } },
                    .{ .concatenate = 5 },
                    .{ .locate = position },
                });
            }
        }
    }

    try machine.plan(&.{
        .{ .move = .{ .position = start } },
        .{ .visit = .{ .attribute = .{ .node = first } } },
        .{ .newline = if (start.line == position.line) 1 else 0 },
        .{ .concatenate = 2 },
    });
}

fn word_of(nodes: *const Nodes, node: u32) ?u32 {
    assert(node < nodes.tree.count());

    const child = nodes.tree.child_first_of(node) orelse return null;

    if (nodes.kind_of(child) != .identifier_node) return null;
    if (nodes.tree.sibling_next_of(child) != null) return null;
    return child;
}

fn is_inline(name: []const u8) bool {
    return std.mem.eql(u8, name, "require") or std.mem.eql(u8, name, "static");
}

pub fn attribute(builder: *Builder, held: Attribute) Error!void {
    assert(held.node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const node = held.node;
    const following = nodes.tree.sibling_next_of(node);
    const elements = nodes.elements(node, .{
        .end = nodes.end_of(node),
        .start = nodes.start_of(node),
    });

    if (following) |next| {
        try builder.machine.plan(&.{
            .{ .newline = 1 },
            .{ .concatenate = 2 },
            .{ .visit = .{ .attribute = .{ .node = next } } },
        });
    }

    try builder.machine.plan(&.{
        .{ .text = "@(" },
        .{ .handle = .nil },
        .{ .visit = .{ .list = .{ .elements = elements } } },
        .{ .text = ")" },
        .{ .concatenate = 4 },
    });
}

fn foreign_block(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const machine = builder.machine;
    const inner = nodes.child_of(node, .block).?;
    const start = nodes.position_of(&machine.lines, nodes.start_of(inner));
    var held = block_of(nodes, inner);

    held.is_fitted = true;

    try machine.plan(&.{
        .{ .text = "foreign" },
        if (nodes.child_of(node, .identifier_node)) |library|
            .{ .visit = .{ .expression = .single(library) } }
        else
            .{ .text = "_" },
        .separate,
        .{ .move = .{ .position = start } },
        .{ .visit = .{ .block = held } },
        .{ .concatenate = 2 },
        .glue,
    });
}

fn import(builder: *Builder, node: u32) Error!void {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const machine = builder.machine;
    const start = start_of(nodes, node);
    const range: Range = .{ .end = nodes.end_of(node), .start = start };
    const keyword = nodes.token_within(node, .import_keyword, range).?;
    const open = nodes.token_within(node, .brace_open, range);
    const name = nodes.token_beyond(keyword + 1);
    const is_foreign = nodes.is_token(start, .foreign_keyword);
    const is_named = nodes.is_token(name, .identifier);

    if (!is_foreign) {
        const path = nodes.token_behind(nodes.end_of(node));

        return machine.plan(&.{
            .{ .comments = builder.offset_of(keyword) },
            .{ .text = "import" },
            .{ .space = .{} },
            .{ .comments = if (is_named) builder.offset_of(name) else 0 },
            .{ .text = if (is_named) nodes.token_text(name) else "" },
            if (is_named) .{ .space = .{} } else .{ .handle = .nil },
            .{ .text = nodes.token_text(path) },
            .{ .concatenate = 7 },
        });
    }

    const sole = path_sole_of(nodes, node, open) orelse {
        const elements = nodes.elements(node, .{ .end = nodes.end_of(node), .start = open.? });

        try machine.plan(&.{
            .{ .text = "{" },
            .{ .handle = .nil },
            .{ .visit = .{ .list = .{ .elements = elements } } },
            .{ .text = "}" },
            .{ .concatenate = 3 },
            .glue,
        });

        return foreign_head_plan(builder, if (is_named) name else null);
    };

    const position = nodes.position_of(&machine.lines, sole);

    try machine.plan(&.{
        .{ .locate = position },
        .{ .comments_joined = position.offset },
        .{ .text = nodes.token_text(sole) },
        .{ .concatenate = 2 },
        .glue,
    });

    try foreign_head_plan(builder, if (is_named) name else null);
}

fn foreign_head_plan(builder: *Builder, name: ?u32) Error!void {
    if (name) |token| assert(token < builder.nodes.tokens.len);

    if (name) |token| {
        try builder.machine.plan(&.{ .{ .text = builder.nodes.token_text(token) }, .separate });
    }

    try builder.machine.plan(&.{ .{ .text = "foreign" }, .{ .text = "import" }, .separate });
}

fn path_sole_of(nodes: *const Nodes, node: u32, open: ?u32) ?u32 {
    assert(node < nodes.tree.count());
    if (open) |token| assert(nodes.is_token(token, .brace_open));

    const brace = open orelse return nodes.token_behind(nodes.end_of(node));
    const token = nodes.token_beyond(brace + 1);

    if (!nodes.is_token(token, .text)) return null;

    var close = nodes.token_beyond(token + 1);

    if (nodes.is_token(close, .comma)) close = nodes.token_beyond(close + 1);
    if (close != nodes.end_of(node) - 1) return null;
    return token;
}

fn valued(builder: *Builder, node: u32, is_using: bool) Error!void {
    assert(node < builder.nodes.tree.count());

    const nodes = builder.nodes;
    const machine = builder.machine;
    const start = start_of(nodes, node);
    const held = separators_of(nodes, node, .{ .end = nodes.end_of(node), .start = start });

    if (held.values_start) |values_start| {
        const is_plain = held.is_constant and held.typed != null;
        const caller: Caller = if (is_plain) .generic else .value_declaration;
        const range: Range = .{ .end = nodes.end_of(node), .start = values_start };

        try values(builder, node, range, caller);
    } else {
        try machine.plan(&.{.{ .group = .{} }});
    }

    if (held.typed) |typed| {
        if (held.values_start != null) {
            try machine.plan(&.{ .{ .text = if (held.is_constant) ":" else "=" }, .glue });
        }

        try machine.plan(&.{
            .{ .text = ":" },
            .{ .concatenate = 2 },
            .{ .visit = .{ .expression = builder.operand_of(typed) } },
            .glue,
        });
    } else {
        try machine.plan(&.{ .{ .text = if (held.is_constant) "::" else ":=" }, .glue });
    }

    const elements = nodes.elements(node, .{ .end = held.names_end, .start = start });
    var rest = elements;

    const names: Visit = if (names_skipped(nodes, &rest) == null)
        .{ .names = .{ .end = held.names_end, .is_glued = true, .start = start } }
    else
        .{ .list = .{ .elements = elements, .is_glued = true } };

    try machine.plan(&.{
        if (is_using) .{ .text = "using " } else .{ .handle = .nil },
        .{ .handle = .nil },
        .{ .visit = names },
        .{ .concatenate = 2 },
    });
}

fn values(builder: *Builder, node: u32, range: Range, caller: Caller) Error!void {
    assert(node < builder.nodes.tree.count());
    assert(range.start < range.end);

    const nodes = builder.nodes;
    const machine = builder.machine;
    const keyword = nodes.token_beyond(range.start);
    const position = nodes.position_of(&machine.lines, keyword);

    switch (nodes.kind_of(node)) {
        .bit_field_declaration, .enum_declaration, .struct_declaration, .union_declaration => {
            return machine.plan(&.{
                .{ .group = .{} },
                .{ .locate = position },
                .{ .comments = position.offset },
                .{ .visit = .{ .record = .{
                    .caller = .value_declaration,
                    .keyword = keyword,
                    .node = node,
                } } },
                .{ .concatenate = 2 },
                .{ .group = .{} },
                .glue,
                .{ .group = .{} },
            });
        },
        .overloaded_procedure_declaration => return machine.plan(&.{
            .{ .group = .{} },
            .{ .locate = position },
            .{ .comments = position.offset },
            .{ .visit = .{ .procedures = .{ .keyword = keyword, .node = node } } },
            .{ .concatenate = 2 },
            .{ .group = .{} },
            .glue,
            .{ .group = .{} },
        }),
        else => {},
    }

    const elements = nodes.elements(node, range);

    try values_plan(builder, elements, caller);

    if (builder.layout_of(elements) == .joined) try machine.plan(&.{.{ .group = .{} }});
}

const Separators = struct {
    is_constant: bool,
    names_end: u32,
    typed: ?Element,
    values_start: ?u32,
};

fn separators_of(nodes: *const Nodes, node: u32, range: Range) Separators {
    assert(node < nodes.tree.count());
    assert(range.start < range.end);

    if (nodes.token_within(node, .colon_equal, range)) |token| {
        return .{
            .is_constant = false,
            .names_end = token,
            .typed = null,
            .values_start = token + 1,
        };
    }

    const colon = nodes.token_within(node, .colon, range);
    const joint = nodes.token_within(node, .colon_colon, range);

    if (joint) |token| {
        const is_first = token < (colon orelse range.end);

        if (is_first) {
            return .{
                .is_constant = true,
                .names_end = token,
                .typed = null,
                .values_start = token + 1,
            };
        }
    }

    const first = colon.?;
    const rest: Range = .{ .end = range.end, .start = first + 1 };
    const equal = nodes.token_within(node, .equal, rest);
    const second = equal orelse nodes.token_within(node, .colon, rest);
    var elements = nodes.elements(node, .{ .end = second orelse range.end, .start = first });

    return .{
        .is_constant = second != null and equal == null,
        .names_end = first,
        .typed = elements.next(),
        .values_start = if (second) |token| token + 1 else null,
    };
}

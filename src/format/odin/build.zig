const std = @import("std");
const assert = std.debug.assert;
const Element = @import("nodes.zig").Element;
const Elements = @import("nodes.zig").Elements;
const Error = @import("document.zig").Error;
const Handle = @import("document.zig").Handle;
const Kind = @import("../../syntax.zig").odin.Kind;
const MachineType = @import("machine.zig").MachineType;
const Mode = @import("document.zig").Mode;
const Nodes = @import("nodes.zig").Nodes;
const Position = @import("../lines.zig").Position;
const Range = @import("nodes.zig").Range;
const declarations = @import("declaration.zig");
const literals = @import("literal.zig");
const records = @import("record.zig");
const signatures = @import("signature.zig");
const statements = @import("statement.zig");
pub const Machine = MachineType(Visit);
pub const Step = Machine.Step;
pub const Caller = enum { assignment, binary, call, generic, value_declaration };

pub const Enclosing = enum(u32) {
    none = std.math.maxInt(u32),
    _,

    fn node(enclosing: Enclosing) ?u32 {
        if (enclosing == .none) return null;

        const index = @backingInt(enclosing);

        assert(index < std.math.maxInt(u32));

        return index;
    }

    fn of(index: u32) Enclosing {
        assert(index < std.math.maxInt(u32));

        return @fromBackingInt(index);
    }
};

pub const Operand = struct {
    caller: Caller = .generic,
    first: u32,
    last: u32,
    member: Enclosing = .none,

    pub fn single(node: u32) Operand {
        assert(node < std.math.maxInt(u32));

        return .{ .first = node, .last = node };
    }
};

pub const Visit = union(enum) {
    arguments: Arguments,
    binary: Binary,
    body: Operand,
    cells: Cells,
    element: Operand,
    entries: Entries,
    expression: Operand,
    clause: u32,
    lines: Lines,
    list: List,
    literal: Operand,
    members: records.Member,
    names: signatures.Names,
    prefix: Prefix,
    result: signatures.ResultForm,
    signature: signatures.Signature,
    single: signatures.Single,
    attribute: declarations.Attribute,
    block: statements.Block,
    branch: statements.Branch,
    condition: statements.Condition,
    procedures: records.Record,
    record: records.Record,
    statement: statements.Run,
    statements: statements.Statements,

    pub const Lines = struct { elements: Elements, is_trailed: bool = false };
    pub const Arguments = struct { close: u32, elements: Elements };
    pub const Binary = struct { is_nested: bool, node: u32 };

    pub const Cells = struct {
        column: u32,
        column_count: u32,
        elements: Elements,
        remaining: u32,
    };

    pub const Entries = struct { alignment: u32, elements: Elements, end: u32, is_padded: bool };

    pub const List = struct {
        caller: Caller = .generic,
        elements: Elements,
        is_glued: bool = false,
        is_grouped: bool = false,
    };

    pub const Prefix = struct { member: Enclosing = .none, node: u32, open: u32 };
};

pub const Builder = struct {
    machine: *Machine,
    nodes: *const Nodes,

    pub fn run(builder: *Builder, visit: *const Visit) Error!Handle {
        const machine = builder.machine;

        assert(machine.tasks.empty());
        assert(machine.values.empty());

        try machine.plan(&.{.{ .visit = visit.* }});

        const step_count_max = @as(u64, machine.tasks.capacity()) * steps_per_task;

        for (0..step_count_max) |_| {
            const step = machine.tasks.pop() orelse break;

            switch (step) {
                .visit => |*held| try builder.expand(held),
                else => try machine.step(&step),
            }
        } else return error.Overflow;

        assert(machine.values.count() == 1);

        return machine.values.pop().?;
    }

    fn expand(builder: *Builder, visit: *const Visit) Error!void {
        switch (visit.*) {
            .arguments => |held| try builder.arguments(held),
            .binary => |held| try builder.binary(held),
            .body => |held| try builder.body(held),
            .cells => |held| try builder.cells(held),
            .element => |held| try builder.element(held),
            .entries => |held| try builder.entries(held),
            .expression => |held| try builder.expression(held),
            .clause => |node| try builder.clause(node),
            .lines => |held| try builder.lines(held),
            .list => |held| try builder.list(held),
            .literal => |held| try literals.body(builder, held),
            .members => |*held| try records.members(builder, held),
            .names => |held| try signatures.names(builder, held),
            .prefix => |held| try builder.prefix(held),
            .result => |held| try signatures.result(builder, held),
            .signature => |held| try signatures.signature(builder, held),
            .single => |held| try signatures.single(builder, held),
            .attribute => |held| try declarations.attribute(builder, held),
            .block => |held| try statements.block(builder, held),
            .branch => |held| try statements.branch(builder, held),
            .condition => |held| try statements.condition(builder, held),
            .procedures => |held| try builder.procedures(held),
            .record => |held| try records.record(builder, held),
            .statement => |held| try statements.statement(builder, held),
            .statements => |*held| try statements.statements(builder, held),
        }
    }

    fn expression(builder: *Builder, operand: Operand) Error!void {
        assert(operand.first <= operand.last);

        const start = builder.start_position(&operand);

        try builder.machine.plan(&.{
            .{ .locate = start },
            .{ .comments = start.offset },
            .{ .visit = .{ .body = operand } },
            .{ .locate = builder.end_position(operand.last) },
            .{ .concatenate = 2 },
        });
    }

    fn element(builder: *Builder, operand: Operand) Error!void {
        assert(operand.first <= operand.last);

        const split = builder.equal_within(operand) orelse {
            return builder.expression(operand);
        };

        const start = builder.start_position(&operand);

        try builder.machine.plan(&.{
            .{ .locate = start },
            .{ .comments = start.offset },
            .{ .visit = .{ .expression = .{ .first = operand.first, .last = split.left } } },
            .{ .comments = builder.offset_of(split.token) },
            .{ .text = "=" },
            .{ .concatenate = 2 },
            .{ .visit = .{ .expression = .{ .first = split.right, .last = operand.last } } },
            .glue,
            .glue,
            .{ .locate = builder.end_position(operand.last) },
            .{ .concatenate = 2 },
        });
    }

    fn body(builder: *Builder, operand: Operand) Error!void {
        assert(operand.first <= operand.last);

        const nodes = builder.nodes;

        if (operand.first != operand.last) return builder.prefixed(operand);

        const node = nodes.unwrapped(operand.last);

        if (nodes.kind_of(node) == .type) {
            const first = nodes.tree.child_first_of(node) orelse return builder.leaf(operand);
            const last = nodes.tree.child_last_of(node).?;
            const inner: Operand = .{ .caller = operand.caller, .first = first, .last = last };

            return builder.machine.plan(&.{.{ .visit = .{ .body = inner } }});
        }

        try builder.form(&.{
            .caller = operand.caller,
            .first = node,
            .last = node,
            .member = operand.member,
        });
    }

    fn form(builder: *Builder, held: *const Operand) Error!void {
        const node = held.last;

        switch (builder.nodes.kind_of(node)) {
            .@"struct", .bit_set, .map, .matrix => try literals.literal(builder, held.*),
            .address => try builder.postfix(held.*, .caret),
            .array_type, .bit_set_type, .map_type, .matrix_type => {
                try builder.prefix(.{ .node = node, .open = builder.nodes.end_of(node) });
            },
            .binary_expression, .in_expression, .range_expression => {
                if (!builder.nodes.is_binary(node)) return builder.fallback(node);

                try builder.machine.plan(&.{
                    .{ .visit = .{ .binary = .{ .is_nested = false, .node = node } } },
                });
            },
            .call_expression, .polymorphic_type => try builder.call(held.*),
            .cast_expression => try builder.cast(node),
            .constant_type,
            .pointer_type,
            .unary_expression,
            .variadic_expression,
            .variadic_type,
            => try builder.unary(node),
            .distinct_type => try builder.distinct(node),
            .field_type,
            .member_expression,
            .selector_call_expression,
            => try builder.member(held.*),
            .index_expression => try builder.index(held.*),
            .or_break_expression,
            .or_continue_expression,
            .or_return_expression,
            => try builder.branch(node),
            .parenthesized_expression => try builder.parenthesized(node),
            .slice_expression => try builder.slice(held.*),
            .specialized_type => try builder.specialized(node),
            .bit_field_type, .enum_type, .struct_type, .union_type => {
                try records.record(builder, .{
                    .caller = held.caller,
                    .keyword = builder.nodes.start_of(node),
                    .node = node,
                });
            },
            .procedure => try signatures.procedure(builder, node),
            .procedure_group => try builder.procedures(.{
                .keyword = builder.nodes.start_of(node),
                .node = node,
            }),
            .procedure_type => {
                try builder.machine.plan(&.{.{ .group = .{} }});
                try signatures.procedure_type(builder, node);
            },
            .conditional_type, .ternary_expression => try builder.ternary(node),
            .tuple_type => {
                const first = builder.nodes.tree.child_first_of(node);
                const is_sole = first != null and first == builder.nodes.tree.child_last_of(node);

                if (is_sole) try builder.parenthesized(node) else try builder.leaf(held.*);
            },
            .where_clause => try builder.clause(node),
            else => try builder.leaf(held.*),
        }
    }

    fn prefixed(builder: *Builder, operand: Operand) Error!void {
        const nodes = builder.nodes;

        assert(operand.first != operand.last);

        const is_glued = is_tight(nodes, operand.first);
        const is_shared = is_glued or is_attached(nodes, operand.first);
        const rest: Operand = .{
            .caller = if (is_shared) operand.caller else .generic,
            .first = nodes.tree.sibling_next_of(operand.first).?,
            .last = operand.last,
        };

        const spacing: Step = if (is_glued) .{ .handle = .nil } else .{
            .space = .{ .breaks = false },
        };

        try builder.machine.plan(&.{
            try builder.spelled(operand.first),
            spacing,
            .{ .visit = .{ .expression = rest } },
            .{ .concatenate = 3 },
        });
    }

    fn prefix(builder: *Builder, held: Visit.Prefix) Error!void {
        assert(held.node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const node = held.node;
        const start = nodes.start_of(node);
        const first = nodes.tree.child_first_of(node);
        const is_flat = first == null or nodes.start_of(first.?) != start;
        const kind = if (is_flat) nodes.kinds[start] else .identifier;

        return switch (kind) {
            .bracket_open => builder.array(held),
            .bit_set_keyword => builder.bit_set(held),
            .map_keyword => builder.map(held),
            .matrix_keyword => builder.matrix(held),
            else => {
                var operand = builder.operand_within(node, .{ .end = held.open, .start = start }).?;

                operand.member = held.member;

                try builder.machine.plan(&.{.{ .visit = .{ .expression = operand } }});
            },
        };
    }

    fn array(builder: *Builder, held: Visit.Prefix) Error!void {
        assert(held.node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const open = nodes.start_of(held.node);
        const close = nodes.token_find(held.node, .bracket_close).?;
        const inner = nodes.token_beyond(open + 1);
        const value = builder.operand_within(held.node, .{ .end = held.open, .start = close }).?;

        try builder.machine.plan(&.{
            .{ .text = "]" },
            .{ .visit = .{ .expression = value } },
            .{ .concatenate = 4 },
        });

        if (nodes.is_token(inner, .dynamic_keyword)) {
            const range: Range = .{ .end = close, .start = inner };
            const size = builder.operand_within(held.node, range) orelse {
                return builder.machine.plan(&.{ .{ .text = "[" }, .{ .text = "dynamic" } });
            };

            return builder.machine.plan(&.{
                .{ .text = "[" },
                .{ .text = "dynamic;" },
                .{ .visit = .{ .expression = size } },
                .separate,
            });
        }

        if (nodes.is_token(inner, .dollar)) {
            const name = nodes.token_beyond(inner + 1);

            return builder.machine.plan(&.{
                .{ .text = "[$" },
                .{ .text = nodes.token_text(name) },
            });
        }

        const size = builder.operand_within(held.node, .{ .end = close, .start = open }) orelse {
            const text = if (inner == close) "" else nodes.token_text(inner);

            return builder.machine.plan(&.{ .{ .text = "[" }, .{ .text = text } });
        };

        try builder.machine.plan(&.{
            .{ .text = "[" },
            .{ .visit = .{ .expression = size } },
        });
    }

    fn bit_set(builder: *Builder, held: Visit.Prefix) Error!void {
        assert(held.node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const open = nodes.token_find(held.node, .bracket_open).?;
        const close = nodes.token_find(held.node, .bracket_close).?;
        const semicolon = nodes.token_find(held.node, .semicolon) orelse close;
        const value = builder.operand_within(held.node, .{ .end = semicolon, .start = open }).?;

        const backing = builder.operand_within(
            held.node,
            .{ .end = close, .start = semicolon },
        ) orelse {
            return builder.machine.plan(&.{
                .{ .text = "bit_set[" },
                .{ .visit = .{ .expression = value } },
                .{ .text = "]" },
                .{ .concatenate = 3 },
            });
        };

        try builder.machine.plan(&.{
            .{ .text = "bit_set[" },
            .{ .visit = .{ .expression = value } },
            .{ .text = ";" },
            .{ .visit = .{ .expression = backing } },
            .{ .text = "]" },
            .{ .concatenate = 5 },
        });
    }

    fn map(builder: *Builder, held: Visit.Prefix) Error!void {
        assert(held.node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const open = nodes.token_find(held.node, .bracket_open).?;
        const close = nodes.token_find(held.node, .bracket_close).?;
        const key = builder.operand_within(held.node, .{ .end = close, .start = open }).?;
        const value = builder.operand_within(held.node, .{ .end = held.open, .start = close }).?;

        try builder.machine.plan(&.{
            .{ .text = "map[" },
            .{ .visit = .{ .expression = key } },
            .{ .text = "]" },
            .{ .visit = .{ .expression = value } },
            .{ .concatenate = 4 },
        });
    }

    fn matrix(builder: *Builder, held: Visit.Prefix) Error!void {
        assert(held.node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const open = nodes.token_find(held.node, .bracket_open).?;
        const close = nodes.token_find(held.node, .bracket_close).?;
        const value = builder.operand_within(held.node, .{ .end = held.open, .start = close }).?;
        var sizes = nodes.elements(held.node, .{ .end = close, .start = open });
        const row = sizes.next().?;
        const column = sizes.next().?;

        try builder.machine.plan(&.{
            .{ .text = "matrix[" },
            .{ .visit = .{ .expression = builder.operand_of(row) } },
            .{ .text = "," },
            .{ .concatenate = 3 },
            .{ .visit = .{ .expression = builder.operand_of(column) } },
            .separate,
            .{ .text = "]" },
            .{ .concatenate = 2 },
            .{ .group = .{} },
            .{ .visit = .{ .expression = value } },
            .{ .concatenate = 2 },
        });
    }

    fn branch(builder: *Builder, node: u32) Error!void {
        assert(node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const first = nodes.tree.child_first_of(node).?;
        const last = nodes.tree.child_last_of(node).?;
        const keyword = nodes.token_beyond(nodes.end_of(first));
        const label: Step = if (first == last) .{ .handle = .nil } else .{
            .visit = .{ .expression = .single(last) },
        };

        try builder.machine.plan(&.{
            .{ .visit = .{ .expression = .single(first) } },
            .{ .comments = builder.offset_of(keyword) },
            .{ .text = nodes.token_text(keyword) },
            .{ .concatenate = 2 },
            .glue,
            label,
            .glue,
        });
    }

    fn cast(builder: *Builder, node: u32) Error!void {
        assert(node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const start = nodes.start_of(node);
        const last = nodes.tree.child_last_of(node).?;

        switch (nodes.kinds[start]) {
            .auto_cast_keyword => return builder.machine.plan(&.{
                .{ .text = nodes.token_text(start) },
                .{ .visit = .{ .expression = .single(last) } },
                .glue,
            }),
            .paren_open => return builder.parenthesized(node),
            else => {},
        }

        const close = nodes.token_find(node, .paren_close).?;
        const target = builder.operand_within(node, .{ .end = close, .start = start }).?;
        const range = .{ .end = nodes.end_of(node), .start = close };
        const value = builder.operand_within(node, .{ .end = range.end, .start = range.start }).?;

        try builder.machine.plan(&.{
            .{ .text = nodes.token_text(start) },
            .{ .text = "(" },
            .{ .visit = .{ .expression = target } },
            .{ .text = ")" },
            .{ .visit = .{ .expression = value } },
            .{ .concatenate = 5 },
        });
    }

    fn distinct(builder: *Builder, node: u32) Error!void {
        assert(node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const first = nodes.tree.child_first_of(node).?;
        const last = nodes.tree.child_last_of(node).?;

        try builder.machine.plan(&.{
            .{ .text = "distinct" },
            .{ .visit = .{ .expression = .{ .first = first, .last = last } } },
            .separate,
        });
    }

    fn slice(builder: *Builder, operand: Operand) Error!void {
        assert(operand.first <= operand.last);

        const nodes = builder.nodes;
        const node = operand.last;
        const callee = nodes.tree.child_first_of(node).?;
        const open = nodes.token_find(node, .bracket_open).?;
        const colon = nodes.token_find(node, .colon).?;
        const close = nodes.end_of(node) - 1;
        const low = builder.operand_within(node, .{ .end = colon, .start = open });
        const high = builder.operand_within(node, .{ .end = close, .start = colon });

        try builder.machine.plan(&.{
            .{ .visit = .{ .expression = builder.receiver_of(operand, callee) } },
            .{ .text = "[" },
            optional(&low),
            .{ .text = ":" },
            optional(&high),
            .{ .text = "]" },
            .{ .concatenate = 6 },
        });
    }

    fn specialized(builder: *Builder, node: u32) Error!void {
        assert(node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const first = nodes.tree.child_first_of(node).?;
        const last = nodes.tree.child_last_of(node).?;

        const is_commented = builder.machine.is_commented(.{
            .end = builder.offset_of(nodes.start_of(last)),
            .start = nodes.tokens[nodes.end_of(first) - 1].end(),
        });

        try builder.machine.plan(&.{
            .{ .visit = .{ .expression = .single(first) } },
            .{ .text = if (is_commented) "/ " else "/" },
            .{ .visit = .{ .expression = .single(last) } },
            .{ .concatenate = 3 },
        });
    }

    fn ternary(builder: *Builder, node: u32) Error!void {
        assert(node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const is_enclosed = nodes.is_token(nodes.start_of(node), .paren_open) and
            nodes.kind_of(node) == .conditional_type;

        const start = nodes.start_of(node) + @intFromBool(is_enclosed);
        const when = nodes.token_find(node, .when_keyword);
        const split_first = when orelse
            nodes.token_find(node, .if_keyword) orelse
            nodes.token_find(node, .question).?;

        const split_second = nodes.token_find(node, .else_keyword) orelse
            nodes.token_find(node, .colon).?;

        const range_last = .{
            .end = nodes.end_of(node) - @intFromBool(is_enclosed),
            .start = split_second,
        };

        const parts = [_]Operand{
            builder.operand_within(node, .{ .end = split_first, .start = start }).?,
            builder.operand_within(node, .{ .end = split_second, .start = split_first }).?,
            builder.operand_within(node, .{
                .end = range_last.end,
                .start = range_last.start,
            }).?,
        };

        if (when != null) {
            return builder.conditional(&.{
                .is_enclosed = is_enclosed,
                .parts = parts,
                .split_first = split_first,
                .split_second = split_second,
            });
        }

        try builder.machine.plan(&.{
            .{ .concatenate = 3 },
            .{ .group = .{} },
            .{ .group = .{ .mode = .fitted } },
        });

        try builder.ternary_part(split_second, parts[2]);
        try builder.ternary_part(split_first, parts[1]);

        try builder.machine.plan(&.{
            .{ .visit = .{ .expression = parts[0] } },
            .{ .group = .{} },
        });
    }

    fn conditional(builder: *Builder, held: *const Conditional) Error!void {
        assert(held.split_first < held.split_second);

        if (held.is_enclosed) {
            try builder.machine.plan(&.{
                .{ .nest = .{} },
                .{ .text = ")" },
                .{ .concatenate = 3 },
                .{ .group = .{} },
            });
        }

        try builder.machine.plan(&.{
            .{ .visit = .{ .expression = held.parts[0] } },
            .{ .comments = builder.offset_of(held.split_first) },
            .{ .text = "when" },
            .{ .concatenate = 2 },
            .glue,
            .{ .visit = .{ .expression = held.parts[1] } },
            .glue,
            .{ .comments = builder.offset_of(held.split_second) },
            .{ .text = "else" },
            .{ .concatenate = 2 },
            .glue,
            .{ .visit = .{ .expression = held.parts[2] } },
            .glue,
        });

        if (held.is_enclosed) try builder.machine.plan(&.{.{ .text = "(" }});
    }

    fn ternary_part(builder: *Builder, token: u32, operand: Operand) Error!void {
        assert(token < builder.nodes.tokens.len);

        try builder.machine.plan(&.{
            .{ .text = " \\" },
            .{ .handle = .nil },
            .{ .choice = .unnamed },
            .{ .space = .{} },
            .{ .comments = builder.offset_of(token) },
            .{ .text = builder.nodes.token_text(token) },
            .{ .space = .{ .breaks = false } },
            .{ .visit = .{ .expression = operand } },
            .{ .group = .{} },
            .{ .concatenate = 6 },
        });
    }

    fn cells(builder: *Builder, held: Visit.Cells) Error!void {
        assert(held.column < held.column_count);

        if (held.remaining == 0) return builder.machine.plan(&.{.{ .concatenate = 1 }});

        var elements = held.elements;
        const operand = builder.operand_of(elements.next().?);
        const is_last = held.column + 1 == held.column_count;
        const is_done = held.remaining == 1;
        const rest: Visit.Cells = .{
            .column = if (is_last) 0 else held.column + 1,
            .column_count = held.column_count,
            .elements = elements,
            .remaining = held.remaining - 1,
        };

        const is_broken = is_last and !is_done;
        const breaks: Step = if (is_broken) .{ .newline = 1 } else .{ .handle = .nil };

        try builder.machine.plan(&.{
            .{ .visit = .{ .element = operand } },
            .{ .text = if (is_last) "," else ", " },
            breaks,
            .{ .concatenate = 4 },
            .{ .visit = .{ .cells = rest } },
        });
    }

    fn entries(builder: *Builder, held: Visit.Entries) Error!void {
        var elements = held.elements;
        const operand = builder.operand_of(elements.next().?);
        const split = builder.equal_within(operand);
        var upcoming = elements;

        if (upcoming.next()) |following| {
            try builder.machine.plan(&.{
                .{ .text = "," },
                .{ .comments = builder.offset_of(builder.nodes.start_of(following.first)) },
                .{ .newline = 1 },
                .{ .concatenate = 4 },
                .{ .visit = .{ .entries = .{
                    .alignment = held.alignment,
                    .elements = elements,
                    .end = held.end,
                    .is_padded = held.is_padded,
                } } },
            });
        } else {
            try builder.machine.plan(&.{
                .{ .text = "," },
                .{ .comments_enclosed = held.end },
                .{ .concatenate = 3 },
            });
        }

        const is_split = held.alignment > 0 and split != null;

        if (!is_split) {
            return builder.machine.plan(&.{
                .{ .visit = .{ .element = operand } },
                .{ .concatenate = 2 },
                .{ .group = .{} },
            });
        }

        const field = split.?;
        const width = builder.nodes.width_of(field.left);
        const padding = if (held.is_padded) held.alignment -| width else 0;

        try builder.machine.plan(&.{
            .{ .visit = .{ .expression = .{ .first = operand.first, .last = field.left } } },
            .{ .text = try builder.padding_of(padding) },
            .{ .comments = builder.offset_of(field.token) },
            .{ .text = "=" },
            .{ .concatenate = 3 },
            .{ .visit = .{ .expression = .{ .first = field.right, .last = operand.last } } },
            .glue,
            .glue,
            .{ .concatenate = 2 },
        });
    }

    fn clause(builder: *Builder, node: u32) Error!void {
        assert(node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const start = nodes.start_of(node);
        const held = nodes.elements(node, .{ .end = nodes.end_of(node), .start = start + 1 });

        assert(nodes.is_token(start, .where_keyword));

        try builder.machine.plan(&.{
            .{ .text = "where" },
            .{ .handle = .nil },
            .{ .visit = .{ .lines = .{ .elements = held } } },
            .glue,
            .{ .nest = .{} },
        });
    }

    fn lines(builder: *Builder, held: Visit.Lines) Error!void {
        var elements = held.elements;
        const operand = builder.operand_of(elements.next().?);
        var upcoming = elements;

        if (upcoming.next()) |following| {
            return builder.machine.plan(&.{
                .{ .visit = .{ .element = operand } },
                .{ .text = "," },
                .{ .comments = builder.offset_of(builder.nodes.start_of(following.first)) },
                .{ .newline = 1 },
                .{ .concatenate = 5 },
                .{ .visit = .{ .lines = .{
                    .elements = elements,
                    .is_trailed = held.is_trailed,
                } } },
            });
        }

        try builder.machine.plan(&.{
            .{ .visit = .{ .element = operand } },
            .{ .text = if (held.is_trailed) "," else "" },
            .{ .comments = builder.end_position(operand.last).offset },
            .{ .concatenate = 4 },
        });
    }

    pub fn layout_of(builder: *const Builder, held: Elements) Layout {
        var elements = held;
        const operand = builder.operand_of(elements.next() orelse return .joined);

        if (elements.next() != null) return .nested;

        return switch (builder.shape_of(operand)) {
            .call, .call_negated, .literal, .or_return => .choice,
            .nested => .nested,
            .other, .selector_call, .selector_call_negated => .joined,
        };
    }

    pub fn shape_of(builder: *const Builder, operand: Operand) Shape {
        assert(operand.first <= operand.last);

        const nodes = builder.nodes;

        if (operand.first != operand.last) {
            if (!is_attached(nodes, operand.first)) return .other;
        }

        var is_negated = false;
        var node = nodes.unwrapped(operand.last);

        for (0..nodes.tree.count()) |_| {
            switch (nodes.kind_of(node)) {
                .member_expression, .selector_call_expression => |kind| {
                    const last = nodes.tree.child_last_of(node).?;

                    if (nodes.tree.child_first_of(node).? == last) return .other;

                    if (kind == .selector_call_expression) {
                        return if (is_negated) .selector_call_negated else .selector_call;
                    }

                    switch (nodes.kind_of(last)) {
                        .cast_expression, .parenthesized_expression => return .other,
                        else => node = last,
                    }
                },
                .unary_expression => {
                    if (is_negated) return .other;

                    is_negated = true;
                    node = nodes.unwrapped(nodes.tree.child_last_of(node).?);
                },
                else => break,
            }
        }

        const shape = builder.shape_plain(node);

        if (!is_negated) return shape;
        return if (shape == .call) .call_negated else .other;
    }

    fn shape_plain(builder: *const Builder, node: u32) Shape {
        assert(node < builder.nodes.tree.count());

        const nodes = builder.nodes;

        return switch (nodes.kind_of(node)) {
            .@"struct", .bit_set, .map, .matrix => .literal,
            .binary_expression,
            .boolean,
            .field_type,
            .in_expression,
            .nil,
            .parenthesized_expression,
            .range_expression,
            .ternary_expression,
            => .nested,
            .call_expression, .polymorphic_type => .call,
            .identifier_node => blk: {
                const is_context = nodes.is_token(nodes.start_of(node), .context_keyword);

                break :blk if (is_context) .other else .nested;
            },
            .index_expression => blk: {
                const first = nodes.tree.child_first_of(node).?;
                const start = nodes.end_of(first);
                var elements = nodes.elements(node, .{
                    .end = nodes.end_of(node),
                    .start = start,
                });

                _ = elements.next();

                break :blk if (elements.next() == null) .nested else .other;
            },
            .or_return_expression => .or_return,
            else => .other,
        };
    }

    pub fn stripped(builder: *const Builder, operand: Operand) Operand {
        assert(operand.first <= operand.last);

        const nodes = builder.nodes;

        if (operand.first != operand.last) return operand;
        if (nodes.kind_of(operand.last) != .parenthesized_expression) return operand;

        return .{
            .first = nodes.tree.child_first_of(operand.last).?,
            .last = nodes.tree.child_last_of(operand.last).?,
        };
    }

    pub fn padding_of(builder: *const Builder, width: u32) Error![]const u8 {
        assert(builder.nodes.tokens.len > 0);

        if (width > spaces.len) return error.Overflow;
        return spaces[0..width];
    }

    pub fn procedures(builder: *Builder, held: records.Record) Error!void {
        assert(held.node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const machine = builder.machine;
        const close = nodes.end_of(held.node) - 1;
        const range = .{ .end = close, .start = held.keyword };
        const open = nodes.token_within(
            held.node,
            .brace_open,
            .{ .end = range.end, .start = range.start },
        ).?;

        const elements = nodes.elements(held.node, .{ .end = close, .start = open + 1 });
        var upcoming = elements;
        const first = upcoming.next().?;
        const position = nodes.position_of(&machine.lines, nodes.start_of(first.first));

        try machine.plan(&.{
            .{ .text = nodes.token_text(held.keyword) },
            .{ .mark = nodes.position_of(&machine.lines, held.keyword) },
            .{ .text = "{" },
            .glue,
            .{ .locate = position },
            .{ .comments = position.offset },
            .{ .newline = 1 },
            .{ .handle = .nil },
            .{ .visit = .{ .lines = .{ .elements = elements, .is_trailed = true } } },
            .{ .concatenate = 3 },
            .{ .nest = .{} },
            .{ .shut = builder.end_position(held.node) },
            .{ .text = "}" },
            .{ .concatenate = 4 },
        });
    }

    fn list(builder: *Builder, held: Visit.List) Error!void {
        var elements = held.elements;

        const current = elements.next() orelse {
            return builder.machine.plan(&.{.{ .concatenate = 1 }});
        };

        var operand = builder.operand_of(current);

        operand.caller = held.caller;

        var upcoming = elements;

        if (upcoming.next() != null) {
            var rest = held;

            rest.elements = elements;

            try builder.machine.plan(&.{
                .{ .text = "," },
                .{ .concatenate = 2 },
                .{ .visit = .{ .list = rest } },
            });
        }

        try builder.machine.plan(&.{if (held.is_glued) .glue else .separate});
        if (held.is_grouped) try builder.machine.plan(&.{.{ .group = .{} }});
        try builder.machine.plan(&.{.{ .visit = .{ .element = operand } }});
    }

    pub fn directive(builder: *Builder, tag: u32) Error!Step {
        assert(tag < builder.nodes.tree.count());

        const documents = &builder.machine.documents;
        const word = builder.nodes.directive_word(tag);
        const parts = [_]Handle{ try documents.text("#"), try documents.text(word) };

        return .{ .handle = try documents.concatenate(&parts) };
    }

    fn spelled(builder: *Builder, node: u32) Error!Step {
        assert(node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        if (nodes.kind_of(node) == .tag) return builder.directive(node);
        return .{ .text = nodes.text_of(node) };
    }

    fn leaf(builder: *Builder, operand: Operand) Error!void {
        assert(operand.first <= operand.last);

        const nodes = builder.nodes;
        const text = try builder.spelled(operand.last);

        const member_node = operand.member.node() orelse {
            return builder.machine.plan(&.{text});
        };

        const receiver = nodes.tree.child_first_of(member_node).?;
        const name = nodes.start_of(operand.last);
        const dot = nodes.token_behind(name);
        const is_spaced = nodes.is_directive(receiver, "#branch_location");

        assert(dot < name);

        try builder.machine.plan(&.{
            .{ .visit = .{ .expression = .single(receiver) } },
            .{ .comments = builder.offset_of(dot) },
            .{ .text = if (is_spaced) " " else "" },
            .{ .text = nodes.token_text(dot) },
            .{ .locate = builder.start_position(&.single(operand.last)) },
            .{ .comments = builder.offset_of(name) },
            text,
            .{ .concatenate = 6 },
            .{ .group = .{ .mode = .fitted } },
        });
    }

    fn member(builder: *Builder, operand: Operand) Error!void {
        assert(operand.first <= operand.last);

        const nodes = builder.nodes;
        const node = operand.last;
        const first = nodes.tree.child_first_of(node).?;
        const last = nodes.tree.child_last_of(node).?;

        if (first == last) {
            const is_implicit = nodes.is_token(nodes.start_of(node), .dot);
            if (!is_implicit) return builder.unwrap(node);

            return builder.machine.plan(&.{
                .{ .text = "." },
                .{ .comments = builder.offset_of(nodes.start_of(first)) },
                .{ .text = nodes.text_of(first) },
                .{ .concatenate = 3 },
            });
        }

        switch (nodes.kind_of(last)) {
            .cast_expression, .parenthesized_expression => {
                const inner = nodes.tree.child_first_of(last).?;

                try builder.machine.plan(&.{
                    .{ .visit = .{ .expression = .single(first) } },
                    .{ .text = "." },
                    .{ .text = "(" },
                    .{ .visit = .{ .expression = .single(inner) } },
                    .{ .text = ")" },
                    .{ .concatenate = 5 },
                });
            },
            else => try builder.machine.plan(&.{
                .{ .visit = .{ .body = .{
                    .caller = operand.caller,
                    .first = last,
                    .last = last,
                    .member = .of(node),
                } } },
            }),
        }
    }

    fn unwrap(builder: *Builder, node: u32) Error!void {
        assert(node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const mark = nodes.end_of(node) - 1;
        const receiver = nodes.tree.child_first_of(node).?;

        assert(nodes.is_token(mark, .question));

        try builder.machine.plan(&.{
            .{ .visit = .{ .expression = .single(receiver) } },
            .{ .text = "." },
            .{ .locate = nodes.position_of(&builder.machine.lines, mark) },
            .{ .comments = builder.offset_of(mark) },
            .{ .text = "?" },
            .{ .concatenate = 4 },
        });
    }

    fn postfix(builder: *Builder, operand: Operand, wanted: Kind) Error!void {
        assert(operand.first <= operand.last);

        const nodes = builder.nodes;
        const inner = nodes.tree.child_first_of(operand.last).?;
        const token = nodes.end_of(operand.last) - 1;

        assert(nodes.is_token(token, wanted));

        try builder.machine.plan(&.{
            .{ .visit = .{ .expression = builder.receiver_of(operand, inner) } },
            .{ .comments = builder.offset_of(token) },
            .{ .text = nodes.token_text(token) },
            .{ .concatenate = 3 },
        });
    }

    fn unary(builder: *Builder, node: u32) Error!void {
        assert(node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const text = nodes.token_text(nodes.start_of(node));

        const first = nodes.tree.child_first_of(node) orelse {
            return builder.machine.plan(&.{.{ .text = text }});
        };

        const last = nodes.tree.child_last_of(node).?;
        const following = nodes.token_text(nodes.start_of(first));
        const is_doubling = std.mem.findScalar(u8, "&+-", text[0]) != null;
        const is_merged = is_doubling and std.mem.eql(u8, following, text);

        try builder.machine.plan(&.{
            .{ .text = text },
            if (is_merged) .{ .text = " " } else .{ .handle = .nil },
            .{ .visit = .{ .expression = .{ .first = first, .last = last } } },
            .{ .concatenate = 3 },
        });
    }

    fn parenthesized(builder: *Builder, node: u32) Error!void {
        assert(node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const first = nodes.tree.child_first_of(node).?;
        const last = nodes.tree.child_last_of(node).?;

        try builder.machine.plan(&.{
            .{ .text = "(" },
            .{ .visit = .{ .expression = .{ .first = first, .last = last } } },
            .{ .nest = .{} },
            .{ .text = ")" },
            .{ .concatenate = 3 },
            .{ .group = .{} },
        });
    }

    fn index(builder: *Builder, operand: Operand) Error!void {
        assert(operand.first <= operand.last);

        const nodes = builder.nodes;
        const node = operand.last;
        const callee = nodes.tree.child_first_of(node).?;
        const open = nodes.token_find(node, .bracket_open).?;
        var held = nodes.elements(node, .{ .end = nodes.end_of(node), .start = open + 1 });
        const row = held.next().?;

        const column = held.next() orelse {
            return builder.machine.plan(&.{
                .{ .visit = .{ .expression = builder.receiver_of(operand, callee) } },
                .{ .text = "[" },
                .{ .space = .{ .breaks = true, .text = "" } },
                .{ .visit = .{ .expression = builder.operand_of(row) } },
                .{ .group = .{} },
                .{ .text = " \\" },
                .{ .handle = .empty },
                .{ .choice = .unnamed },
                .{ .concatenate = 3 },
                .{ .nest = .{} },
                .{ .space = .{ .breaks = true, .text = "" } },
                .{ .text = "]" },
                .{ .concatenate = 5 },
                .{ .group = .{ .mode = .fitted } },
            });
        };

        try builder.machine.plan(&.{
            .{ .visit = .{ .expression = builder.receiver_of(operand, callee) } },
            .{ .text = "[" },
            .{ .visit = .{ .expression = builder.operand_of(row) } },
            .{ .text = "," },
            .{ .concatenate = 4 },
            .{ .visit = .{ .expression = builder.operand_of(column) } },
            .separate,
            .{ .text = "]" },
            .{ .concatenate = 2 },
        });
    }

    fn fallback(builder: *Builder, node: u32) Error!void {
        assert(node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const operator = nodes.token_find(node, .or_else_keyword).?;
        const end = nodes.end_of(node);
        const start = nodes.start_of(node);
        const left = builder.operand_within(node, .{ .end = operator, .start = start }).?;
        const right = builder.operand_within(node, .{ .end = end, .start = operator }).?;

        try builder.machine.plan(&.{
            .{ .visit = .{ .expression = left } },
            .{ .comments = builder.offset_of(operator) },
            .{ .text = "or_else" },
            .{ .concatenate = 2 },
            .glue,
            .{ .visit = .{ .expression = right } },
            .glue,
        });
    }

    fn trail_of(builder: *Builder, operator: u32, gap: Range) ?Position {
        assert(gap.start <= operator);
        assert(operator < gap.end);

        const nodes = builder.nodes;
        const positions = &builder.machine.lines;

        const comment = for (gap.start..gap.end) |token| {
            const is_line = std.mem.startsWith(u8, nodes.token_text(@intCast(token)), "//");

            if (is_line) break positions.position_of(nodes.tokens[token].offset);
        } else return null;

        const beside = positions.position_of(nodes.tokens[operator].offset);

        return if (comment.line == beside.line)
            beside
        else
            nodes.end_position(positions, gap.start);
    }

    fn binary(builder: *Builder, held: Visit.Binary) Error!void {
        assert(held.node < builder.nodes.tree.count());

        const nodes = builder.nodes;
        const operator = nodes.operator_of(held.node);
        const start = nodes.start_of(held.node);
        const end = nodes.end_of(held.node);
        const first = builder.operand_within(held.node, .{ .end = operator, .start = start }).?;
        const second = builder.operand_within(held.node, .{ .end = end, .start = operator }).?;
        const left = first.last;
        const right = second.last;
        const rank = rank_of(nodes.kinds[operator]);

        assert(left != right);

        const gap: Range = .{ .end = nodes.start_of(second.first), .start = nodes.end_of(left) };
        const trail = builder.trail_of(operator, gap);

        const visit: Visit = if (nodes.is_binary(right))
            .{ .binary = .{ .is_nested = true, .node = right } }
        else
            .{ .expression = .{ .caller = .binary, .first = second.first, .last = right } };

        try builder.machine.plan(&.{
            .{ .visit = visit },
            .{ .nest = .{} },
            .{ .group = .{} },
            if (trail == null) .separate else .{ .concatenate = 4 },
        });

        if (trail) |position| {
            try builder.machine.plan(&.{
                .{ .locate = position },
                .{ .comments = builder.offset_of(gap.end) },
                .hard_line,
            });
        }

        try builder.machine.plan(&.{ .{ .text = nodes.token_text(operator) }, .glue });

        if (!nodes.is_binary(left)) {
            const caller: Caller = if (held.is_nested) .binary else .generic;

            return builder.machine.plan(&.{
                .{ .visit = .{ .expression = .{
                    .caller = caller,
                    .first = first.first,
                    .last = left,
                } } },
            });
        }

        const left_operator = nodes.operator_of(left);
        const is_nested = rank_of(nodes.kinds[left_operator]) != rank;

        if (is_nested) try builder.machine.plan(&.{ .{ .nest = .{} }, .{ .group = .{} } });

        try builder.machine.plan(&.{
            .{ .visit = .{ .binary = .{ .is_nested = is_nested, .node = left } } },
        });
    }

    fn call(builder: *Builder, operand: Operand) Error!void {
        assert(operand.first <= operand.last);

        const nodes = builder.nodes;
        const node = operand.last;
        const callee = nodes.tree.child_first_of(node).?;
        const close = nodes.end_of(node) - 1;
        const open = nodes.token_beyond(nodes.end_of(callee));

        assert(nodes.is_token(open, .paren_open));
        assert(nodes.is_token(close, .paren_close));

        const held = nodes.elements(node, .{ .end = close, .start = open + 1 });
        const is_nestable = builder.is_call_nestable(held);
        const is_commented = builder.machine.is_commented(.{
            .end = builder.offset_of(close),
            .start = builder.offset_of(open),
        });

        const mode: Mode = if (is_commented)
            .broken
        else if (builder.is_do_within(.{ .end = close, .start = open }))
            .fitted
        else
            .flat;

        try builder.machine.plan(&.{
            .{ .group = .{ .mode = mode, .name = .call_expression } },
        });

        if (operand.caller == .binary) {
            try builder.machine.plan(&.{.{ .nest = .{ .is_negated = true } }});
        }

        try builder.machine.plan(&.{
            .{ .space = .{ .breaks = true, .text = "" } },
            .{ .text = ")" },
            .{ .concatenate = 5 },
        });

        if (is_nestable) {
            try builder.machine.plan(&.{.{ .nest = .{} }});
        } else {
            try builder.machine.plan(&.{.{ .nest_broken = .call_expression }});
        }

        try builder.machine.plan(&.{
            .{ .visit = .{ .expression = builder.receiver_of(operand, callee) } },
            .{ .text = "(" },
            .{ .space = .{ .breaks = true, .text = "" } },
            .{ .visit = .{ .arguments = .{ .close = close, .elements = held } } },
            .{ .concatenate = 2 },
        });
    }

    fn arguments(builder: *Builder, held: Visit.Arguments) Error!void {
        assert(held.close < builder.nodes.tokens.len);

        var elements = held.elements;

        const current = elements.next() orelse {
            return builder.machine.plan(&.{.{ .handle = .empty }});
        };

        var argument = builder.operand_of(current);

        argument.caller = .call;

        var upcoming = elements;

        if (upcoming.next()) |following| {
            return builder.machine.plan(&.{
                .{ .visit = .{ .element = argument } },
                .{ .group = .{} },
                .{ .text = "," },
                .{ .comments = builder.offset_of(builder.nodes.start_of(following.first)) },
                .{ .space = .{ .breaks = true, .text = " " } },
                .{ .visit = .{ .arguments = .{ .close = held.close, .elements = elements } } },
                .{ .concatenate = 5 },
            });
        }

        try builder.machine.plan(&.{
            .{ .visit = .{ .element = argument } },
            .{ .group = .{} },
            .{ .text = "," },
            .{ .handle = .empty },
            .{ .choice = .unnamed },
            .{ .comments = builder.offset_of(held.close) },
            .{ .concatenate = 3 },
        });
    }

    fn is_call_nestable(builder: *const Builder, elements: Elements) bool {
        var held = elements;
        var last: ?Element = null;

        for (0..builder.nodes.tree.count()) |_| {
            last = held.next() orelse break;
        }

        const element_last = last orelse return true;
        if (builder.equal_within(builder.operand_of(element_last)) != null) return true;

        if (literals.literal_of(builder, element_last.last) != null) return false;

        const node = builder.nodes.unwrapped(element_last.last);

        return switch (builder.nodes.kind_of(node)) {
            .procedure, .procedure_type => false,
            else => true,
        };
    }

    fn is_do_within(builder: *const Builder, range: Range) bool {
        assert(range.start <= range.end);

        const kinds = builder.nodes.kinds[range.start..range.end];

        return std.mem.findScalar(Kind, kinds, .do_keyword) != null;
    }

    pub fn equal_within(builder: *const Builder, operand: Operand) ?Split {
        const nodes = builder.nodes;

        if (operand.first == operand.last) return null;

        var node = operand.first;

        for (0..nodes.tree.count()) |_| {
            if (node == operand.last) return null;

            const right = nodes.tree.sibling_next_of(node).?;
            const token = nodes.token_behind(nodes.start_of(right));

            if (nodes.is_token(token, .equal)) {
                if (token >= nodes.end_of(node)) {
                    return .{ .left = node, .right = right, .token = token };
                }
            }

            node = right;
        }

        return null;
    }

    pub fn operand_of(builder: *const Builder, held: Element) Operand {
        assert(held.first <= held.last);

        if (held.first == held.last) {
            const nodes = builder.nodes;

            if (nodes.kind_of(held.first) == .struct_field) {
                return .{
                    .first = nodes.tree.child_first_of(held.first).?,
                    .last = nodes.tree.child_last_of(held.first).?,
                };
            }
        }

        return .{ .first = held.first, .last = held.last };
    }

    pub fn operand_within(builder: *const Builder, node: u32, range: Range) ?Operand {
        assert(node < builder.nodes.tree.count());
        assert(range.end <= builder.nodes.tokens.len);

        var elements = builder.nodes.elements(node, range);

        return builder.operand_of(elements.next() orelse return null);
    }

    fn receiver_of(builder: *const Builder, operand: Operand, node: u32) Operand {
        assert(operand.first <= operand.last);
        assert(node < builder.nodes.tree.count());

        return .{ .first = node, .last = node, .member = operand.member };
    }

    pub fn start_position(builder: *Builder, operand: *const Operand) Position {
        assert(operand.first <= operand.last);

        const node = operand.member.node() orelse operand.first;

        return builder.nodes.position_of(&builder.machine.lines, builder.nodes.start_of(node));
    }

    pub fn end_position(builder: *Builder, node: u32) Position {
        assert(node < builder.nodes.tree.count());

        return builder.nodes.end_position(&builder.machine.lines, builder.nodes.end_of(node));
    }

    pub fn offset_of(builder: *const Builder, token: u32) u32 {
        assert(token < builder.nodes.tokens.len);

        return builder.nodes.tokens[token].offset;
    }
};

const spaces: [columns_max]u8 = @splat(' ');

const Conditional = struct {
    is_enclosed: bool,
    parts: [3]Operand,
    split_first: u32,
    split_second: u32,
};

const Layout = enum { choice, joined, nested };

pub const Shape = enum {
    call,
    call_negated,
    literal,
    nested,
    or_return,
    other,
    selector_call,
    selector_call_negated,
};

const Split = struct { left: u32, right: u32, token: u32 };
const columns_max = 1024;
const steps_per_task = 64;

fn is_attached(nodes: *const Nodes, node: u32) bool {
    assert(node < nodes.tree.count());

    for ([_][]const u8{
        "#bounds_check",
        "#force_inline",
        "#force_no_inline",
        "#must_tail",
        "#no_bounds_check",
        "#partial",
    }) |name| {
        if (nodes.is_directive(node, name)) return true;
    }

    return false;
}

fn is_tight(nodes: *const Nodes, node: u32) bool {
    assert(node < nodes.tree.count());

    for ([_][]const u8{ "#simd", "#soa", "#sparse" }) |name| {
        if (nodes.is_directive(node, name)) return true;
    }

    return false;
}

fn optional(operand: *const ?Operand) Step {
    const held = operand.* orelse return .{ .handle = .nil };

    return .{ .visit = .{ .expression = held } };
}

fn rank_of(kind: Kind) u32 {
    assert(kind.is_token());

    return switch (kind) {
        .dot_dot, .dot_dot_equal, .dot_dot_less => 2,
        .bar_bar => 3,
        .ampersand_ampersand => 4,
        .bang_equal,
        .equal_equal,
        .greater,
        .greater_equal,
        .less,
        .less_equal,
        => 5,
        .bar, .in_keyword, .minus, .not_in_keyword, .plus, .tilde => 6,
        .ampersand,
        .ampersand_tilde,
        .greater_greater,
        .less_less,
        .percent,
        .percent_percent,
        .slash,
        .star,
        => 7,
        else => 1,
    };
}

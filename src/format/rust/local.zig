const std = @import("std");
const assert = std.debug.assert;
const Block = @import("block.zig").Block;
const Builder = @import("text.zig").Builder;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Statements = @import("block.zig").Statements;
const Unit = @import("unit.zig").Unit;
const assignment = @import("assignment.zig");
const attributes_rewrite = @import("attribute.zig").rewrite;
const block_rewrite = @import("block.zig").rewrite;
const gap_of = @import("attribute.zig").gap_of;
const is_single_line = @import("text.zig").is_single_line;
const keyword_else = @import("control.zig").keyword_else;
const line_last = @import("text.zig").line_last;
const line_last_width = @import("text.zig").line_last_width;
const trim = @import("text.zig").trim;
const whitespace_at = @import("text.zig").whitespace_at;

const Local = struct {
    choice: ?u32,
    pattern: u32,
    type: ?u32,
    value: ?u32,

    fn of(unit: *const Unit, node: u32) Local {
        assert(unit.kind(node) == .local);

        const first = unit.part(node).?;
        const typed = unit.kind(first) == .pat_type;
        const equal = unit.token_in(node, .equal);
        const value = if (equal == null) null else unit.part_after(first);

        return .{
            .choice = if (value) |held| unit.part_after(held) else null,
            .pattern = if (typed) unit.part(first).? else first,
            .type = if (typed) unit.part_last(first).? else null,
            .value = value,
        };
    }
};

const Choice = struct {
    block: Block,
    breaks: bool,
    offset: u32,
    value: u32,
};

fn choice_push(
    context: *const Context,
    out: *Builder,
    choice: *const Choice,
    shape: Shape,
) Failure!void {
    assert(shape.valid());

    const start = out.done()[choice.offset..];
    const nested = try shape.sub_width(1);

    const range: Range = .{
        .end = context.unit.offset_start(choice.block.node),
        .start = context.unit.offset_end(choice.value),
    };

    const beside = try is_same_line(context, start, range, nested);
    const breaks = choice.breaks or !beside;

    try out.push(try keyword_else(context, range, shape, breaks));

    const head = out.done()[choice.offset..];
    const width = @min(shape.width, context.config().let_else_width);
    const space = width -| @as(u32, @intCast(head.len));
    const allowed = !breaks and space > 0 and is_single_line(head) and is_short(context, choice);
    const single = try block_rewrite(context, &choice.block, shape, allowed);
    const wide = allowed and is_single_line(single) and single.len + 1 > space;

    try out.push(if (wide) try block_rewrite(context, &choice.block, shape, false) else single);
}

fn is_same_line(
    context: *const Context,
    text: []const u8,
    range: Range,
    shape: Shape,
) error{Exhausted}!bool {
    assert(range.start <= range.end);
    assert(shape.valid());
    assert(text.len > 0);

    if (is_single_line(text)) return shape.width -| text.len >= 7;

    switch (text[text.len - 1]) {
        ')', ']', '}' => {},
        else => return false,
    }

    const between = trim(context.unit.slice(range));
    if (!std.mem.eql(u8, between, "else")) return false;

    var margin = context.builder();

    try margin.push_indent(context.config(), shape.indent);

    const line = line_last(text);
    if (!std.mem.startsWith(u8, line, margin.done())) return false;

    return whitespace_at(line, margin.length) == 0;
}

fn is_short(context: *const Context, choice: *const Choice) bool {
    var statements: Statements = .init(context.unit, choice.block.node);

    assert(choice.block.owner == null);

    if (statements.next() == null) return true;

    return statements.next() == null;
}

fn keyword_of(unit: *const Unit, node: u32) []const u8 {
    assert(unit.kind(node) == .local);

    return if (unit.token_in(node, .super_keyword) == null) "let " else "super let ";
}

pub fn rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .local);
    assert(shape.valid());

    const unit = context.unit;
    const local: Local = .of(unit, node);
    const start = try start_of(context, node, shape);
    const keyword: u32 = @intCast(keyword_of(unit, node).len);
    const held = try (try shape.offset_left(keyword)).sub_width(1);
    const pattern = try context.pattern(local.pattern, held);
    var out = context.builder();

    try out.push_all(&.{ start, pattern });

    if (local.type) |node_type| {
        const wide = if (is_single_line(pattern)) shape else shape.with_width_max(context.config());
        const taken = line_last_width(out.done(), context.tab()) + 2;
        const inner = try (try wide.offset_left(taken)).sub_width(2);

        try out.push_all(&.{ ": ", try context.type_of(node_type, inner) });
    }

    const value = local.value orelse {
        try out.push_byte(';');

        return out.done();
    };

    try out.push(" =");

    const nested = try shape.sub_width(1);
    const left = out.done();
    const text = try assignment.rewrite(context, left, &.{ .node = value }, nested, .default);

    out = context.builder();
    try out.push(text);

    if (local.choice) |choice| {
        try choice_push(
            context,
            &out,
            &.{
                .block = Block.of(unit, choice).bare(),
                .breaks = !is_single_line(pattern),
                .offset = @as(u32, @intCast(start.len)) - keyword,
                .value = value,
            },
            shape,
        );
    }

    try out.push_byte(';');

    return out.done();
}

fn start_of(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .local);
    assert(shape.valid());

    const unit = context.unit;
    const keyword = keyword_of(unit, node);
    if (!unit.has_attributes(node)) return keyword;

    return context.combined(&.{
        .extends = false,
        .gap = unit.slice(gap_of(unit, node)),
        .next = keyword,
        .previous = try attributes_rewrite(context, unit.attributes_of(node), node, shape),
        .shape = shape,
    });
}

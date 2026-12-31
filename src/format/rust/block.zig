const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Stop = @import("engine.zig").Stop;
const Unit = @import("unit.zig").Unit;
const is_single_line = @import("text.zig").is_single_line;
const line_last_width = @import("text.zig").line_last_width;
const newline_count = @import("text.zig").newline_count;
const trim = @import("text.zig").trim;

pub const Block = struct {
    keyword: ?u32 = null,
    label: ?u32 = null,
    node: u32,
    owner: ?u32 = null,

    pub fn of(unit: *const Unit, node: u32) Block {
        assert(node < unit.nodes.len);

        if (unit.kind(node) == .block) return .{ .node = node };

        const block = unit.child_of(node, .block).?;
        const label = unit.child_of(node, .label);

        const unsafe = if (unit.kind(node) == .expr_unsafe)
            unit.token_in(node, .unsafe_keyword)
        else
            null;

        return .{ .keyword = unsafe, .label = label, .node = block, .owner = node };
    }

    pub fn bare(block: *const Block) Block {
        assert(block.node > 0);

        return .{ .keyword = block.keyword, .label = block.label, .node = block.node };
    }

    pub fn has_any_statement(block: *const Block, unit: *const Unit) bool {
        var statements: Statements = .init(unit, block.node);

        return statements.next() != null;
    }

    pub fn has_attributes(block: *const Block, unit: *const Unit) bool {
        const owner = block.owner orelse return false;
        if (block.has_inner(unit)) return true;
        if (unit.kind(owner) == .item_const) return false;

        return unit.has_attributes(owner);
    }

    pub fn has_comment(block: *const Block, unit: *const Unit) bool {
        const held = block.range(unit);

        assert(held.start < held.end);

        return unit.comment_in(held);
    }

    pub fn has_inner(block: *const Block, unit: *const Unit) bool {
        if (block.owner == null) return false;

        var attributes = unit.attributes_inner(unit.first(block.node) + 1);

        return attributes.next() != null;
    }

    pub fn has_statements(block: *const Block, unit: *const Unit) bool {
        var statements: Statements = .init(unit, block.node);

        return for (0..unit.raw.len) |_| {
            const statement = statements.next() orelse break false;
            if (statement.kind != .empty) break true;
        } else false;
    }

    pub fn is_empty(block: *const Block, unit: *const Unit) bool {
        if (block.has_statements(unit)) return false;
        if (block.has_comment(unit)) return false;
        return !block.has_inner(unit);
    }

    pub fn is_simple(block: *const Block, unit: *const Unit) bool {
        const statement = block.sole(unit) orelse return false;
        if (statement.kind != .expression) return false;
        if (block.has_comment(unit)) return false;
        return !block.has_attributes(unit);
    }

    pub fn is_simple_statement(block: *const Block, unit: *const Unit) bool {
        var statements: Statements = .init(unit, block.node);
        const several = statements.next() != null and statements.next() != null;
        if (several) return false;
        if (block.has_comment(unit)) return false;
        return !block.has_attributes(unit);
    }

    pub fn range(block: *const Block, unit: *const Unit) Range {
        const end = unit.offset_end(block.node);
        const brace = unit.first(block.node);
        if (block.label) |label| return .{ .end = end, .start = unit.offset_start(label) };

        return .{ .end = end, .start = unit.offset_of(block.keyword orelse brace) };
    }

    pub fn sole(block: *const Block, unit: *const Unit) ?Statement {
        var statements: Statements = .init(unit, block.node);
        const first = statements.next() orelse return null;
        if (statements.next() != null) return null;

        assert(first.first <= first.last);

        return first;
    }
};

pub const Statement = struct {
    first: u32,
    kind: Kind,
    last: u32,
    node: u32,

    pub const Kind = enum { empty, expression, item, local, macro, semicolon };

    pub fn range(statement: *const Statement, unit: *const Unit) Range {
        assert(statement.first <= statement.last);

        return .{ .end = unit.end_of(statement.last), .start = unit.offset_of(statement.first) };
    }
};

pub const Statements = struct {
    child: ?u32,
    end: u32,
    position: u32,
    unit: *const Unit,

    pub fn init(unit: *const Unit, node: u32) Statements {
        assert(unit.kind(node) == .block or unit.kind(node) == .file);

        const file = unit.kind(node) == .file;
        const held = unit.nodes[node];

        return .{
            .child = unit.child_first(node),
            .end = if (file) held.token_end else held.token_end - 1,
            .position = if (file) held.token_start else held.token_start + 1,
            .unit = unit,
        };
    }

    pub fn next(statements: *Statements) ?Statement {
        const unit = statements.unit;

        assert(statements.end <= unit.raw.len);

        for (statements.position..statements.end + 1) |_| {
            if (statements.position >= statements.end) return null;

            const position = statements.position;

            if (statements.child) |child| {
                if (unit.nodes[child].token_start == position) {
                    statements.child = unit.sibling(child);
                    statements.position = unit.nodes[child].token_end;

                    if (unit.kind(child) == .attribute) continue;

                    return statements.taken(child);
                }
            }

            statements.position += 1;

            if (unit.raw[position] == .semicolon) {
                return .{ .first = position, .kind = .empty, .last = position, .node = 0 };
            }
        }

        return null;
    }

    fn taken(statements: *Statements, node: u32) Statement {
        assert(node < statements.unit.nodes.len);

        const unit = statements.unit;
        const kind = kind_of(unit, node);
        const first = unit.outer_first(node);
        const last = unit.last(node);

        assert(first <= last);

        if (kind != .expression) {
            return .{ .first = first, .kind = kind, .last = last, .node = node };
        }

        const after = unit.next(last);
        const ended = after < statements.end and unit.raw[after] == .semicolon;

        if (ended) statements.position = after + 1;

        return .{
            .first = first,
            .kind = if (ended) .semicolon else .expression,
            .last = if (ended) after else last,
            .node = node,
        };
    }
};

fn comment_body(context: *const Context, block: *const Block, shape: Shape) ?[]const u8 {
    assert(shape.valid());

    const unit = context.unit;
    if (block.keyword != null) return null;
    if (block.label != null) return null;

    const text = unit.text(block.node);
    const held = trim(text[1 .. text.len - 1]);
    var statements: Statements = .init(unit, block.node);

    if (statements.next() != null) return null;
    if (!is_single_line(held)) return null;
    if (std.mem.startsWith(u8, held, "//")) return null;

    const fits = held.len + "{  }".len <= shape.width;

    return if (fits) held else null;
}

pub fn empty(
    context: *const Context,
    block: *const Block,
    prefix: []const u8,
    shape: Shape,
) Stop!Attempt {
    assert(shape.valid());

    const unit = context.unit;
    if (block.has_statements(unit)) return .{ .text = null };
    if (block.has_inner(unit)) return .{ .text = null };

    const label = label_text(context, block.label);
    const hollow = !block.has_comment(unit) and shape.width >= "{}".len;

    if (hollow) {
        return .{ .text = try context.joined(&.{ prefix, label[0], label[1], "{}" }) };
    }

    const comment = comment_body(context, block, shape) orelse return .{ .text = null };
    const parts = [_][]const u8{ prefix, label[0], label[1], "{ ", comment, " }" };

    return .{ .text = try context.joined(&parts) };
}

pub fn is_last_expression(unit: *const Unit, statement: *const Statement) bool {
    if (statement.kind != .expression) return false;

    return switch (unit.kind(statement.node)) {
        .expr_break, .expr_continue, .expr_return => false,
        else => true,
    };
}

fn kind_of(unit: *const Unit, node: u32) Statement.Kind {
    assert(node < unit.nodes.len);

    return switch (unit.kind(node)) {
        .local => .local,
        .stmt_macro => .macro,
        .item_const,
        .item_enum,
        .item_extern_crate,
        .item_fn,
        .item_foreign_mod,
        .item_impl,
        .item_macro,
        .item_mod,
        .item_static,
        .item_struct,
        .item_trait,
        .item_trait_alias,
        .item_type,
        .item_union,
        .item_use,
        => .item,
        else => .expression,
    };
}

pub fn label_text(context: *const Context, label: ?u32) [2][]const u8 {
    const node = label orelse return .{ "", "" };

    assert(context.kind(node) == .label);

    return .{ context.text(context.unit.child_first(node).?), ": " };
}

pub fn prefix_of(
    context: *const Context,
    block: *const Block,
    shape: Shape,
) Failure![]const u8 {
    assert(shape.valid());

    const unit = context.unit;
    const keyword = block.keyword orelse return "";

    const comment = trim(unit.slice(.{
        .end = unit.offset_of(unit.first(block.node)),
        .start = unit.end_of(keyword),
    }));

    if (comment.len == 0) return "unsafe ";

    var indent = shape.indent;

    indent.alignment += 7;
    if (shape.width < 9) return error.Unfit;

    const held = try context.commenter().rewritten(comment, &.{ .doc = false, .indent = indent });

    return context.joined(&.{ "unsafe ", held, " " });
}

pub fn rewrite(
    context: *const Context,
    block: *const Block,
    shape: Shape,
    single: bool,
) Failure![]const u8 {
    assert(shape.valid());

    const prefix = try prefix_of(context, block, shape);
    const hollow = try empty(context, block, prefix, shape);
    if (hollow.text) |text| return text;

    const held = try visited(context, block, prefix, shape, false);
    const line_count = newline_count(held) + @intFromBool(!std.mem.endsWith(u8, held, "\n"));
    const short = single and line_count <= 3;

    if (short) {
        const attempt: Attempt = try .of(&single_line(context, block, prefix, shape));
        if (attempt.text) |text| return text;
    }

    return held;
}

pub fn single_line(
    context: *const Context,
    block: *const Block,
    prefix: []const u8,
    shape: Shape,
) Failure![]const u8 {
    assert(prefix.len <= std.math.maxInt(u32));
    assert(shape.valid());

    if (!block.is_simple(context.unit)) return error.Unfit;

    const statement = block.sole(context.unit).?;
    const taken = line_last_width(prefix, context.tab());
    const held = try statement_rewrite(context, &statement, true, try shape.offset_left(taken));
    const label = label_text(context, block.label);
    const text = try context.joined(&.{ prefix, label[0], label[1], "{ ", held, " }" });

    if (text.len > shape.width) return error.Unfit;

    return if (is_single_line(text)) text else error.Unfit;
}

pub fn statement_of(unit: *const Unit, node: u32) Statement {
    assert(node < unit.nodes.len);

    const kind = kind_of(unit, node);
    const first = unit.outer_first(node);
    const last = unit.last(node);

    assert(first <= last);

    const after = unit.next(last);
    const ended = kind == .expression and unit.kind_at(after) == .semicolon;

    return .{
        .first = first,
        .kind = if (ended) .semicolon else kind,
        .last = if (ended) after else last,
        .node = node,
    };
}

pub fn statement_rewrite(
    context: *const Context,
    statement: *const Statement,
    last: bool,
    shape: Shape,
) Failure![]const u8 {
    assert(shape.valid());

    const unit = context.unit;
    const range = statement.range(unit);

    switch (statement.kind) {
        .empty, .item, .macro => return error.Unfit,
        .local => {
            const held = try context.ask(.item, statement.node, shape, .none);

            return context.kept(held, range);
        },
        .expression, .semicolon => {
            const tail = last and is_last_expression(unit, statement);
            const ends = statement.kind == .semicolon and wants_semicolon(unit, statement.node);
            const held_shape = try shape.sub_width(@intFromBool(ends));
            const held = try context.expression_as(statement.node, held_shape, tail);
            const text = if (ends) try context.joined(&.{ held, ";" }) else held;

            return context.kept(text, range);
        },
    }
}

pub fn visited(
    context: *const Context,
    block: *const Block,
    prefix: []const u8,
    shape: Shape,
    choice: bool,
) Failure![]const u8 {
    assert(shape.valid());

    const hollow = try empty(context, block, prefix, shape);
    if (hollow.text) |text| return text;

    const label = label_text(context, block.label);

    const held = try context.block(block.node, shape, .{
        .choice = choice,
        .value = @intFromBool(block.owner != null),
    });

    const bare = prefix.len == 0 and block.label == null;
    if (bare) return held;

    return context.joined(&.{ prefix, label[0], label[1], held });
}

fn wants_semicolon(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    return switch (unit.kind(node)) {
        .expr_for_loop, .expr_loop, .expr_while => false,
        else => true,
    };
}

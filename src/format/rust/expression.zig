const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Attributes = @import("unit.zig").Attributes;
const Block = @import("block.zig").Block;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Kind = @import("unit.zig").Kind;
const Literal = @import("list.zig").Literal;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Unit = @import("unit.zig").Unit;
const assignment = @import("assignment.zig");
const attached = @import("attribute.zig").attached;
const attributes_rewrite = @import("attribute.zig").rewrite;
const block = @import("block.zig");
const call = @import("call.zig");
const chain = @import("chain.zig");
const closure = @import("closure.zig");
const contains = @import("text.zig").contains;
const control = @import("control.zig");
const gaps_fill = @import("list.zig").gaps_fill;
const has_skip = @import("attribute.zig").has_skip;
const has_skip_any = @import("attribute.zig").has_skip_any;
const is_single_line = @import("text.zig").is_single_line;
const line_last_width = @import("text.zig").line_last_width;
const literal = @import("literal.zig");
const literal_layout = @import("list.zig").literal_layout;
const macro = @import("macro.zig");
const match = @import("match.zig");
const pair = @import("pair.zig");
const predicate = @import("predicate.zig");
const types = @import("types.zig");

pub const Wrap = struct {
    attributes: Attributes,
    nested: Shape,
    owner: u32,
    shape: Shape,
    width: u32,
};

const Bounds = struct {
    left: ?u32,
    operator: u32,
    right: ?u32,

    fn of(unit: *const Unit, node: u32) Bounds {
        assert(unit.kind(node) == .expr_range);

        const first = unit.code_first(node);

        if (is_range_operator(unit.raw[first])) {
            return .{ .left = null, .operator = first, .right = unit.part(node) };
        }

        const left = unit.part(node).?;
        const operator = unit.next(unit.last(left));

        assert(is_range_operator(unit.raw[operator]));

        return .{ .left = left, .operator = operator, .right = unit.part_after(left) };
    }
};

fn assignment_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const left = unit.part(node).?;
    const operator = unit.token_text(predicate.operator_of(unit, node));
    const held = try shape.sub_width(@intCast(operator.len + 1));
    const text = try context.expression(left, held);
    const start = try context.joined(&.{ text, " ", operator });
    const value: assignment.Side = .{ .node = unit.part_last(node).? };

    return assignment.rewrite(context, start, &value, shape, .default);
}

fn async_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const held: Block = .of(unit, node);
    if (unit.child_first(node) != held.node) return bikeshed_rewrite(context, node, shape);

    const taken: u32 = if (unit.kind(node) == .expr_try_block) 9 else 6;
    var keywords = context.builder();
    var position = unit.code_first(node);

    for (0..unit.raw.len) |_| {
        if (position >= unit.first(held.node)) break;

        try keywords.push_all(&.{ unit.token_text(position), " " });
        position = unit.next(position);
    }

    const prefix = keywords.done();
    const attempt: Attempt = try .of(&block.single_line(context, &held, prefix, shape));

    if (attempt.text) |text| return text;

    const narrow: Shape = .legacy(shape.width -| taken, shape.indent);
    const text = try block.rewrite(context, &held, narrow, true);

    return context.joined(&.{ prefix, text });
}

fn base_push(
    context: *const Context,
    bounds: struct { node: u32, position: u32 },
    shape: Shape,
) Failure!void {
    assert(context.unit.kind(bounds.node) == .expr_struct);
    assert(bounds.position < context.unit.raw.len);
    assert(shape.valid());

    const unit = context.unit;
    const last = unit.part_last(bounds.node);
    const after = if (last) |at| unit.first(at) > bounds.position else false;
    const base = if (after) last else null;
    const ranged = if (base) |at| is_range_operator(unit.raw[unit.code_first(at)]) else false;
    const prefix: []const u8 = if (ranged) ".. " else "..";
    const wide = try shape.offset_left(@intCast(prefix.len));

    assert(unit.raw[bounds.position] == .dot_dot);

    const text: ?[]const u8 = if (base) |at| blk: {
        const held = try context.attempt(.expression, at, wide, .{ .subexpression = true });

        break :blk if (held.text) |found| try context.joined(&.{ prefix, found }) else null;
    } else "..";

    const end = if (base) |at| unit.offset_end(at) else unit.end_of(bounds.position);

    try context.items_push(.{
        .node = base orelse 0,
        .range = .{ .end = end, .start = unit.offset_of(bounds.position) },
        .text = text,
    });
}

fn bikeshed_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const held: Block = .of(unit, node);
    const keyword = "try bikeshed ";
    const narrow = try (try shape.shrink_left(keyword.len)).sub_width(2);
    const text = try context.type_of(unit.part(node).?, narrow);
    const prefix = try context.joined(&.{ keyword, text, " " });
    const attempt: Attempt = try .of(&block.single_line(context, &held, prefix, shape));
    if (attempt.text) |line| return line;

    const width = shape.width -| @as(u32, @intCast(prefix.len));
    const body = try block.rewrite(context, &held, .legacy(width, shape.indent), true);

    return context.joined(&.{ prefix, body });
}

fn binary_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_binary);
    assert(shape.valid());

    if (predicate.is_assignment(context.unit, node)) {
        return assignment_rewrite(context, node, shape);
    }

    const attempt: Attempt = try .of(&pair.rewrite_all(context, node, shape));

    if (attempt.text) |text| return text;

    const unit = context.unit;
    const operator = pair.operator_text(unit, predicate.operator_of(unit, node));

    return pair.rewrite(
        context,
        &.{
            .infix = try context.joined(&.{ " ", operator, " " }),
            .left = unit.part(node).?,
            .right = unit.part_last(node).?,
        },
        shape,
    );
}

fn block_rewrite(
    context: *const Context,
    node: u32,
    shape: Shape,
    subexpression: bool,
) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const held: Block = .of(context.unit, node);
    if (subexpression) return block.rewrite(context, &held, shape, true);
    if (held.keyword != null) return block.rewrite(context, &held, shape, true);

    return block.visited(context, &held, "", shape, false);
}

fn call_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_call);
    assert(shape.valid());

    const unit = context.unit;
    const callee = unit.part(node).?;
    const text = try context.expression(callee, shape);

    return call.rewrite(
        context,
        text,
        .{ .node = node, .open = unit.next(unit.last(callee)) },
        shape,
    );
}

fn const_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_const);
    assert(shape.valid());

    const held: Block = .of(context.unit, node);

    return context.joined(&.{ "const ", try block.rewrite(context, &held, shape, true) });
}

fn ends_in_dot(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    const last = unit.last(node);
    if (unit.raw[last] != .number) return false;

    return std.mem.endsWith(u8, unit.token_text(last), ".");
}

fn ends_with_semicolon(context: *const Context, node: u32) bool {
    assert(node < context.unit.nodes.len);

    if (context.flags.definition) return false;

    return switch (context.unit.kind(node)) {
        .expr_break, .expr_continue, .expr_return => true,
        else => false,
    };
}

pub fn field_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .field_value);
    assert(shape.valid());

    const unit = context.unit;
    const attributes = unit.attributes_of(node);

    if (has_skip(unit, attributes)) {
        return context.verbatim(.{ .end = unit.offset_end(node), .start = unit.outer_start(node) });
    }

    var before = try attributes_rewrite(context, attributes, node, shape);

    if (before.len > 0) {
        before = try context.joined(&.{ before, try context.line(shape.indent) });
    }

    const name = unit.code_first(node);
    const name_text = unit.token_text(name);
    if (unit.last(node) == name) return context.joined(&.{ before, name_text });

    const value = unit.part_last(node).?;
    const inner = try shape.offset_left(@intCast(name_text.len + 2));
    const attempt: Attempt = try .of(&context.expression(value, inner));

    if (attempt.text) |text| return context.joined(&.{ before, name_text, ": ", text });

    const config = context.config();
    const nested: Shape = .indented(shape.indent.deeper(config), config);
    const text = try context.expression(value, nested);

    return context.joined(&.{ before, name_text, ":", try context.line(nested.indent), text });
}

pub fn fields_wrapped(
    context: *const Context,
    fields: []const u8,
    wrap: *const Wrap,
) Failure![]const u8 {
    assert(wrap.shape.valid());
    assert(wrap.nested.valid());

    const line = try context.line(wrap.nested.indent);
    const end = try context.line(wrap.shape.indent);
    var attributes = wrap.attributes;

    if (attributes.next() == null) {
        const single = is_single_line(fields) and fields.len <= wrap.width;
        if (single) return context.joined(&.{ " ", fields, " " });

        return context.joined(&.{ line, fields, end });
    }

    const held = try attributes_rewrite(context, wrap.attributes, wrap.owner, wrap.shape);

    return context.joined(&.{ line, held, line, fields, end });
}

fn index_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_index);
    assert(shape.valid());

    const unit = context.unit;
    const config = context.config();
    const index = unit.part_last(node).?;
    const text = try context.expression(unit.part(node).?, shape);
    const offset = line_last_width(text, context.tab()) + 1;
    const overhead = shape.overhead(config);

    const original: Attempt = blk: {
        const single = is_single_line(text);
        const wide = if (single) shape else Shape.legacy(config.width_max, shape.indent);
        const after = wide.offset_left(offset) catch break :blk .{ .text = null };
        const taken = if (single) 1 else 1 + overhead;
        const held = after.sub_width(taken) catch break :blk .{ .text = null };

        break :blk try .of(&context.expression(index, held));
    };

    if (original.text) |held| {
        if (is_single_line(held)) return context.joined(&.{ text, "[", held, "]" });
    }

    const indent = shape.indent.deeper(config);
    const wide = try Shape.indented(indent, config).offset_left(1);
    const nested = try wide.sub_width(1 + overhead);
    const moved: Attempt = try .of(&context.expression(index, nested));

    if (moved.text) |held| {
        const wins = is_single_line(held) or original.text == null;
        const line = try context.line(indent);
        if (wins) return context.joined(&.{ text, line, "[", held, "]" });
    }

    const held = original.text orelse return error.Unfit;

    return context.joined(&.{ text, "[", held, "]" });
}

fn is_range_operator(kind: Kind) bool {
    return switch (kind) {
        .dot_dot, .dot_dot_dot, .dot_dot_equal => true,
        else => false,
    };
}

fn jump_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const first = unit.code_first(node);
    const yeet = unit.raw[first] == .do_keyword;
    const keyword = if (yeet) "do yeet" else unit.token_text(first);
    const label = unit.child_of(node, .lifetime);
    const value = if (label) |held| unit.part_after(held) else unit.part(node);

    const text = if (label) |held|
        try context.joined(&.{ keyword, " ", unit.text(held) })
    else
        keyword;

    const held = value orelse return text;

    return prefixed(context, try context.joined(&.{ text, " " }), held, shape);
}

fn let_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_let);
    assert(shape.valid());

    const unit = context.unit;
    const pattern = unit.part(node).?;
    const value = unit.part_last(node).?;
    const text = try context.pattern(pattern, try shape.offset_left(4));
    const equal = unit.next(unit.last(pattern));

    assert(unit.raw[equal] == .equal);

    return assignment.with_comments(
        context,
        try context.joined(&.{ "let ", text, " =" }),
        &.{ .node = value },
        shape,
        .default,
        .{
            .extends = true,
            .range = .{ .end = unit.outer_start(value), .start = unit.end_of(equal) },
        },
    );
}

fn literal_items(
    context: *const Context,
    options: struct { brace: u32, node: u32 },
    rest: ?u32,
    shape: Shape,
) Failure!void {
    assert(context.unit.kind(options.node) == .expr_struct);
    assert(rest == null or rest.? < context.unit.raw.len);
    assert(shape.valid());

    const unit = context.unit;
    var parts = unit.parts(options.node);
    var pending = false;

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        if (unit.first(part) < options.brace) continue;
        if (unit.kind(part) != .field_value) break;

        const narrow = try shape.sub_width(1);
        const attempt = context.attempt(.field, part, narrow, .none) catch |failure| {
            switch (failure) {
                error.Exhausted => return error.Exhausted,
                error.Pending => pending = true,
            }

            continue;
        };

        try context.items_push(.{
            .node = part,
            .range = .{ .end = unit.offset_end(part), .start = unit.outer_start(part) },
            .text = attempt.text,
        });
    }

    if (rest) |position| {
        base_push(
            context,
            .{ .node = options.node, .position = position },
            shape,
        ) catch |failure| switch (failure) {
            error.Exhausted, error.Unfit => |other| return other,
            error.Pending => pending = true,
        };
    }

    if (pending) return error.Pending;
}

fn literal_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_struct);
    assert(shape.valid());

    const unit = context.unit;
    const path = try types.path_rewrite(context, node, try shape.sub_width(2), .expression);
    const brace = unit.token_in(node, .brace_open).?;
    const rest = unit.token_in(node, .dot_dot);
    const mark = context.items_mark();

    const held: Literal = .init(shape, context.config(), .{
        .prefix = @intCast(path.len + 3),
        .suffix = 2,
    });

    try literal_items(context, .{ .brace = brace, .node = node }, rest, held.vertical);

    const items = context.items_from(mark);
    if (items.len == 0) return context.joined(&.{ path, " {}" });

    const open = rest != null and items.len == 1 and items[0].node == 0;
    if (open) return context.joined(&.{ path, " { .. }" });

    try gaps_fill(items, &.{
        .arena = &context.engine.arena,
        .end = unit.offset_end(node),
        .source = unit.source,
        .start = unit.end_of(brace),
        .terminator = "}",
    });

    const tactic = held.tactic_for(items);
    const bare = rest != null or (context.flags.macro and !call.ends_with_comma(unit, node));
    const layout = literal_layout(held.shape_for(tactic), tactic, bare);

    const fields = try fields_wrapped(context, try context.listed(items, &layout), &.{
        .attributes = unit.attributes_inner(brace + 1),
        .nested = held.vertical,
        .owner = node,
        .shape = shape,
        .width = if (held.horizontal) |single| single.width else 0,
    });

    return context.joined(&.{ path, " {", fields, "}" });
}

fn macro_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_macro);
    assert(shape.valid());

    const held = context.unit.child_of(node, .macro) orelse return error.Unfit;
    const attempt: Attempt = try .of(&macro.rewrite(context, held, shape, .expression));

    return attempt.text orelse context.fit(context.text(node), shape);
}

fn paren_lines(
    context: *const Context,
    node: u32,
    shape: Shape,
    options: struct { after: Range, before: Range },
) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());
    assert(options.before.end <= options.after.start);

    const config = context.config();
    const nested: Shape = .indented(shape.indent.deeper(config), config);
    const line = try context.line(nested.indent);
    const head = try context.missing(options.before, nested);
    const tail = try context.missing(options.after, nested);
    const text = try context.expression(node, nested);

    return context.joined(&.{
        "(",
        if (head.len > 0) line else "",
        head,
        line,
        text,
        if (tail.len > 0) line else "",
        tail,
        try context.line(shape.indent),
        ")",
    });
}

fn paren_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_paren);
    assert(shape.valid());

    const unit = context.unit;
    var outer = node;
    var inner = unit.part(node).?;
    var before: Range = undefined;
    var after: Range = undefined;
    var head: []const u8 = "";
    var tail: []const u8 = "";

    for (0..unit.nodes.len) |_| {
        before = .{ .end = unit.outer_start(inner), .start = unit.offset_start(outer) + 1 };
        after = .{ .end = unit.offset_end(outer) - 1, .start = unit.offset_end(inner) };
        head = try context.missing(before, shape);
        tail = try context.missing(after, shape);

        const nested = unit.kind(inner) == .expr_paren and
            !unit.has_attributes(inner) and
            head.len == 0 and
            tail.len == 0;

        if (!nested) break;

        outer = inner;
        inner = unit.part(inner).?;
    }

    const held = try (try shape.offset_left(1)).sub_width(1);
    const text = try context.expression(inner, held);

    const lined = contains(&.{ .needle = "//", .text = head }) or
        contains(&.{ .needle = "//", .text = tail });

    if (lined) return paren_lines(context, inner, shape, .{ .after = after, .before = before });

    return context.joined(&.{ "(", head, text, tail, ")" });
}

fn prefix_of(unit: *const Unit, node: u32) []const u8 {
    assert(node < unit.nodes.len);

    if (unit.kind(node) != .expr_unary) return reference_prefix(unit, node);

    return unit.token_text(unit.code_first(node));
}

fn prefixed(
    context: *const Context,
    prefix: []const u8,
    node: u32,
    shape: Shape,
) Failure![]const u8 {
    assert(prefix.len > 0);
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const held = try shape.offset_left(@intCast(prefix.len));

    return context.joined(&.{ prefix, try context.expression(node, held) });
}

pub fn range_rewrite(
    context: *const Context,
    node: u32,
    shape: Shape,
    kind: pair.Pair.Kind,
) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_range);
    assert(shape.valid());

    const unit = context.unit;
    const held: Bounds = .of(unit, node);
    const text = unit.token_text(held.operator);

    const before: []const u8 = if (held.left) |left|
        if (ends_in_dot(unit, left)) " " else ""
    else
        "";

    const opens = if (held.right) |right|
        unit.kind(right) == .expr_range and is_range_operator(unit.raw[unit.code_first(right)])
    else
        false;

    const infix = try context.joined(&.{ before, text, if (opens) " " else "" });

    if (held.left) |left| {
        if (held.right) |right| {
            return pair.rewrite(
                context,
                &.{
                    .infix = infix,
                    .left = left,
                    .left_kind = kind,
                    .right = right,
                    .right_kind = kind,
                },
                shape,
            );
        }

        const narrow = try shape.sub_width(@intCast(infix.len));

        return context.joined(&.{ try kind.rewrite(context, left, narrow), infix });
    }

    const right = held.right orelse return text;
    const narrow = try shape.offset_left(@intCast(infix.len));

    return context.joined(&.{ infix, try kind.rewrite(context, right, narrow) });
}

pub fn reference_prefix(unit: *const Unit, node: u32) []const u8 {
    assert(node < unit.nodes.len);

    const operand = unit.part_last(node).?;
    const last = unit.previous(unit.outer_first(operand)).?;
    const word = if (unit.previous(last)) |before| unit.token_text(before) else "";
    const raw = std.mem.eql(u8, word, "raw");
    const pinned = std.mem.eql(u8, word, "pin");

    return switch (unit.raw[last]) {
        .const_keyword => if (raw) "&raw const " else "&pin const ",
        .mut_keyword => if (raw) "&raw mut " else if (pinned) "&pin mut " else "&mut ",
        else => "&",
    };
}

fn repeat_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_repeat);
    assert(shape.valid());

    return pair.rewrite(
        context,
        &.{
            .back = true,
            .infix = "; ",
            .left = context.unit.part(node).?,
            .prefix = "[",
            .right = context.unit.part_last(node).?,
            .suffix = "]",
        },
        shape,
    );
}

pub fn rewrite(
    context: *const Context,
    node: u32,
    shape: Shape,
    subexpression: bool,
) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;

    if (has_skip_any(unit, node)) {
        return context.verbatim(.{ .end = unit.offset_end(node), .start = unit.outer_start(node) });
    }

    const ends = !subexpression and ends_with_semicolon(context, node);
    const held = try shape.sub_width(@intFromBool(ends));
    const text = try rewrite_bare(context, node, held, subexpression);

    return attached(context, node, text, held, false);
}

pub fn rewrite_bare(
    context: *const Context,
    node: u32,
    shape: Shape,
    subexpression: bool,
) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const text = try written(context, node, shape, subexpression);

    return context.kept(text, context.unit.range(node));
}

fn written(
    context: *const Context,
    node: u32,
    shape: Shape,
    subexpression: bool,
) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;

    return switch (unit.kind(node)) {
        .expr_array => call.rewrite_array(context, node, shape),
        .expr_assign => assignment_rewrite(context, node, shape),
        .expr_async, .expr_try_block => async_rewrite(context, node, shape),
        .expr_await,
        .expr_field,
        .expr_method_call,
        .expr_try,
        => chain.rewrite(context, node, shape),
        .expr_binary => binary_rewrite(context, node, shape),
        .expr_block, .expr_unsafe => block_rewrite(context, node, shape, subexpression),
        .expr_break,
        .expr_continue,
        .expr_return,
        .expr_yield,
        => jump_rewrite(context, node, shape),
        .expr_call => call_rewrite(context, node, shape),
        .expr_cast => pair.rewrite(
            context,
            &.{
                .infix = " as ",
                .left = unit.part(node).?,
                .right = unit.part_last(node).?,
                .right_kind = .type,
            },
            shape,
        ),
        .expr_closure => closure.rewrite(context, node, shape),
        .expr_const => const_rewrite(context, node, shape),
        .expr_for_loop,
        .expr_if,
        .expr_loop,
        .expr_while,
        => control.rewrite(context, node, shape, .{ .nested = false, .single = subexpression }),
        .expr_index => index_rewrite(context, node, shape),
        .expr_infer => "_",
        .expr_let => let_rewrite(context, node, shape),
        .expr_lit => literal.rewrite(context, node, shape),
        .expr_macro => macro_rewrite(context, node, shape),
        .expr_match => match.rewrite(context, node, shape),
        .expr_paren => paren_rewrite(context, node, shape),
        .expr_path => types.path_rewrite(context, node, shape, .expression),
        .expr_range => range_rewrite(context, node, shape, .expression),
        .expr_raw_addr,
        .expr_reference,
        .expr_unary,
        => prefixed(context, prefix_of(unit, node), unit.part(node).?, shape),
        .expr_repeat => repeat_rewrite(context, node, shape),
        .expr_struct => literal_rewrite(context, node, shape),
        .expr_tuple => call.rewrite_tuple(context, node, shape, .argument),
        else => error.Unfit,
    };
}

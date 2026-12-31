const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Item = @import("list.zig").Item;
const Kind = @import("unit.zig").Kind;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Unit = @import("unit.zig").Unit;
const is_single_line = @import("text.zig").is_single_line;
const is_skipped = @import("attribute.zig").is_skipped;
const lazy = @import("lazy.zig");
const line_last = @import("text.zig").line_last;
const overflow = @import("overflow.zig");
const parsed = @import("snippet.zig").parsed;
const trim = @import("text.zig").trim;
pub const Position = enum(u32) { item, statement, expression, pattern };

pub const Invocation = struct {
    close: u32,
    comma: bool,
    name: []const u8,
    node: u32,
    open: u32,
    position: Position,
    unit: *const Unit,

    fn of(context: *const Context, node: u32, position: Position) Failure!Invocation {
        assert(context.unit.kind(node) == .macro);

        const unit = context.unit;
        const path = unit.part(node).?;
        const close = unit.last(node);
        const bang = unit.next(unit.last(path));
        const open = unit.next(bang);

        assert(unit.raw[bang] == .bang);
        assert(open < close);

        return .{
            .close = close,
            .comma = unit.raw[unit.previous(close).?] == .comma,
            .name = try name_of(context, path),
            .node = node,
            .open = open,
            .position = position,
            .unit = unit,
        };
    }

    pub fn code_after(invocation: *const Invocation, position: u32) u32 {
        assert(position >= invocation.open);

        return invocation.unit.next(position);
    }

    pub fn inner(invocation: *const Invocation) Range {
        const unit = invocation.unit;
        const range: Range = .{
            .end = unit.offset_of(invocation.close),
            .start = unit.end_of(invocation.open),
        };

        assert(range.start <= range.end);

        return range;
    }

    fn is_empty(invocation: *const Invocation) bool {
        assert(invocation.open < invocation.close);

        return invocation.code_after(invocation.open) == invocation.close;
    }

    fn style(invocation: *const Invocation) Style {
        return switch (invocation.unit.raw[invocation.open]) {
            .brace_open => .brace,
            .bracket_open => .bracket,
            else => .parenthesis,
        };
    }
};

const Arguments = enum { items, list, refused, repeated };
const Nesting = enum { angle, bracket };

const Piece = struct {
    end: u32,
    first: u32,
};

const Reach = struct {
    contained: bool,
    placed: bool,
    unit: u32,

    fn of(context: *const Context, node: u32) Reach {
        assert(node < context.unit.nodes.len);

        const units = context.engine.units.const_slice();
        var at = node;
        var reach: Reach = .{ .contained = false, .placed = true, .unit = context.index };

        for (0..step_count_max) |_| {
            const unit = &units[reach.unit];
            const held = unit.kind(at);
            const above = if (at == unit.entry) null else unit.parent(at);

            if (above) |parent| {
                switch (unit.kind(parent)) {
                    .impl_item_fn, .item_fn, .trait_item_fn => {
                        reach.contained = reach.contained or held != .block;
                    },
                    .item_impl, .item_trait => reach.placed = false,
                    else => |kind| reach.contained = reach.contained or is_container(kind),
                }

                at = parent;
                continue;
            }

            const origin = unit.origin orelse break;
            if (held == .file) reach.placed = false;

            at = origin.node;
            reach.unit = origin.unit;
        }

        return reach;
    }
};

const Style = enum {
    brace,
    bracket,
    parenthesis,

    fn close(style: Style) []const u8 {
        return switch (style) {
            .brace => "}",
            .bracket => "]",
            .parenthesis => ")",
        };
    }

    fn open(style: Style) []const u8 {
        return switch (style) {
            .brace => " {",
            .bracket => "[",
            .parenthesis => "(",
        };
    }
};

const step_count_max: u64 = 1 << 32;

const words_reserved = [_][]const u8{
    "_",
    "abstract",
    "as",
    "async",
    "await",
    "become",
    "box",
    "break",
    "const",
    "continue",
    "crate",
    "do",
    "dyn",
    "else",
    "enum",
    "extern",
    "false",
    "final",
    "fn",
    "for",
    "gen",
    "if",
    "impl",
    "in",
    "let",
    "loop",
    "macro",
    "match",
    "mod",
    "move",
    "mut",
    "override",
    "priv",
    "pub",
    "ref",
    "return",
    "self",
    "Self",
    "static",
    "struct",
    "super",
    "trait",
    "true",
    "try",
    "type",
    "typeof",
    "unsafe",
    "unsized",
    "use",
    "virtual",
    "where",
    "while",
    "yield",
};

fn alone_push(context: *const Context, unit: *const Unit, position: u32) Failure!void {
    assert(position < unit.raw.len);

    try context.items_push(.{
        .kind = .macro_keyword,
        .range = .{ .end = unit.end_of(position), .start = unit.offset_of(position) },
        .text = null,
        .unit = context.index,
    });
}

fn arguments_gather(
    context: *const Context,
    invocation: *const Invocation,
    forced: bool,
) Failure!Arguments {
    assert(invocation.open < invocation.close);

    if (invocation.is_empty()) return .refused;

    const node = invocation.node;
    const whole = try parsed(context, node, invocation.inner(), .array);

    if (whole.unit) |index| {
        const unit = &context.engine.units.const_slice()[index];

        if (unit.kind(unit.entry) == .expr_repeat) {
            if (!forced) return .refused;

            try elements_push(context, index);

            return .repeated;
        }

        if (unit.part(unit.entry) == null) return .refused;

        try elements_push(context, index);

        return .list;
    }

    const repeated = forced and try repeated_gather(context, invocation);
    if (repeated) return .repeated;

    var first = invocation.code_after(invocation.open);

    for (0..context.unit.raw.len) |count| {
        if (first == invocation.close) return if (count == 0) .refused else .list;

        const near = piece_at(invocation, first, .bracket);
        const far = piece_at(invocation, first, .angle);
        const pushed = try piece_push(context, invocation, &near);
        const retried = pushed == .refused and far.end != near.end;
        const held = if (retried) try piece_push(context, invocation, &far) else pushed;
        const piece = if (retried) far else near;
        const alone = count == 0 and piece.end == invocation.close;

        switch (held) {
            .items => if (alone) return .items,
            .list => {},
            .refused, .repeated => return .refused,
        }

        const mixed = held == .items and !is_sole(context);
        if (mixed) return .refused;

        if (piece.end == invocation.close) return .list;

        first = invocation.code_after(piece.end);
    }

    unreachable;
}

fn array_rewrite(
    context: *const Context,
    invocation: *const Invocation,
    shape: Shape,
    forced: bool,
) Failure![]const u8 {
    assert(shape.valid());

    var bare = context.*;

    if (forced) bare.flags.macro = false;

    const text = try overflow.rewrite(&bare, bare.items_from(0), &.{
        .close = "]",
        .forced = if (forced) .vertical else if (invocation.comma) .always else .never,
        .name = invocation.name,
        .open = "[",
        .range = range_of(invocation),
        .shape = shape,
        .terminator = invocation.style().close(),
        .width_max = context.config().array_width,
    });

    return context.joined(&.{ text, if (invocation.position == .item) ";" else "" });
}

fn brace_rewrite(
    context: *const Context,
    invocation: *const Invocation,
    shape: Shape,
) Failure![]const u8 {
    assert(shape.valid());

    const unit = context.unit;

    const source = unit.slice(.{
        .end = unit.offset_end(invocation.node),
        .start = unit.offset_of(invocation.open),
    });

    const commenter = context.commenter();

    const text = commenter.preserved(source, shape.indent) catch |failure| switch (failure) {
        error.Exhausted => return error.Exhausted,
        error.Unfit => source,
    };

    return context.joined(&.{ invocation.name, " ", text });
}

fn elements_push(context: *const Context, index: u32) Failure!void {
    assert(index < context.engine.units.count());

    const unit = &context.engine.units.const_slice()[index];
    var parts = unit.parts(unit.entry);

    assert(index > context.index);

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;

        const keyword = is_keyword(unit, .{
            .first = unit.outer_first(part),
            .last = unit.last(part),
        });

        try context.items_push(.{
            .kind = if (keyword) .macro_keyword else .macro_expression,
            .node = part,
            .range = .{ .end = unit.offset_end(part), .start = unit.outer_start(part) },
            .text = null,
            .unit = index,
        });
    }
}

fn empty_rewrite(
    context: *const Context,
    invocation: *const Invocation,
    style: Style,
) Failure![]const u8 {
    const ends = invocation.position == .item and style != .brace;

    assert(invocation.is_empty());

    return context.joined(&.{
        invocation.name,
        style.open(),
        style.close(),
        if (ends) ";" else "",
    });
}

fn fallback(
    context: *const Context,
    invocation: *const Invocation,
    shape: Shape,
) Failure![]const u8 {
    assert(shape.valid());

    const unit = context.unit;
    const range = unit.range(invocation.node);
    const source = unit.slice(range);

    const closers = for (trim(line_last(source))) |byte| {
        switch (byte) {
            ')', ']', '}' => {},
            else => break false,
        }
    } else true;

    const reach: Reach = .of(context, invocation.node);
    if (!reach.contained) context.refused();
    if (closers) return context.commenter().preserved(source, shape.indent);

    const placed = reach.contained and reach.placed;
    if (placed) context.engine.refusal_push(reach.unit, range) catch context.refused();

    const kept = if (placed) source else try context.verbatim(range);
    if (invocation.position != .item) return kept;

    return context.joined(&.{ kept, ";" });
}

fn is_container(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .foreign_item_fn,
        .foreign_item_macro,
        .foreign_item_static,
        .foreign_item_type,
        .impl_item_const,
        .impl_item_type,
        .item_const,
        .item_enum,
        .item_static,
        .item_struct,
        .item_trait_alias,
        .item_type,
        .item_union,
        .trait_item_const,
        .trait_item_type,
        => true,
        else => false,
    };
}

fn is_item_like(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    const first = unit.code_first(node);
    const attributed = unit.has_attributes(node);

    return switch (unit.kind(node)) {
        .item_impl => attributed or unit.raw[first] != .impl_keyword,
        .item_macro => std.mem.eql(u8, unit.token_text(first), "macro_rules") or
            unit.raw[first] != .identifier,
        else => unit.raw[first] != .identifier,
    };
}

fn is_keyword(unit: *const Unit, pair: struct { first: u32, last: u32 }) bool {
    assert(pair.first <= pair.last);

    if (pair.first != pair.last) return false;

    const text = unit.token_text(pair.first);

    return for (words_reserved) |word| {
        if (std.mem.eql(u8, text, word)) break true;
    } else false;
}

fn is_sole(context: *const Context) bool {
    const items = context.items_from(0);
    const last = &items[items.len - 1];
    const unit = &context.engine.units.const_slice()[last.unit];

    assert(last.kind == .macro_item);

    return unit.part_after(last.node) == null;
}

fn items_rewrite(
    context: *const Context,
    invocation: *const Invocation,
    shape: Shape,
    style: Style,
) Failure![]const u8 {
    assert(shape.valid());

    const items = context.items_from(0);
    const config = context.config();
    const indent = shape.indent.deeper(config);
    const ends = invocation.position == .item and style != .brace;
    var held = context.visiting();

    held.index = items[0].unit;
    held.unit = &context.engine.units.slice()[held.index];

    const text = try held.ask(.visit, 0, .{ .indent = indent, .offset = 0, .width = 0 }, .none);

    const whole = try context.joined(&.{
        invocation.name,
        style.open(),
        try context.line(indent),
        trim(text),
        try context.line(shape.indent),
        style.close(),
        if (ends) ";" else "",
    });

    return context.kept(whole, context.unit.range(invocation.node));
}

fn list_rewrite(
    context: *const Context,
    invocation: *const Invocation,
    shape: Shape,
) Failure![]const u8 {
    assert(shape.valid());

    const text = try overflow.rewrite(context, context.items_from(0), &.{
        .forced = if (invocation.comma) .always else .never,
        .name = invocation.name,
        .range = range_of(invocation),
        .shape = shape,
        .terminator = invocation.style().close(),
        .width_max = context.config().call_width,
    });

    return context.joined(&.{ text, if (invocation.position == .item) ";" else "" });
}

fn name_of(context: *const Context, path: u32) Failure![]const u8 {
    assert(context.unit.kind(path) == .path);

    const unit = context.unit;
    const first = unit.first(path);
    const last = unit.last(path);

    assert(unit.kind(path) == .path);

    const generic = std.mem.findScalar(Kind, unit.raw[first..last], .less) != null;
    if (generic) return context.joined(&.{ unit.text(path), "!" });

    var out = context.builder();

    for (first..last + 1) |at| {
        if (!unit.is_comment(@intCast(at))) try out.push(unit.token_text(@intCast(at)));
    }

    try out.push_byte('!');

    return out.done();
}

fn piece_at(invocation: *const Invocation, first: u32, nesting: Nesting) Piece {
    const unit = invocation.unit;
    var angles: u32 = 0;
    var depth: u32 = 0;

    assert(first < invocation.close);

    const end = for (first..invocation.close) |at| {
        const outside = depth == 0 and angles == 0;

        switch (unit.raw[at]) {
            .brace_open, .bracket_open, .paren_open => depth += 1,
            .brace_close, .bracket_close, .paren_close => depth -|= 1,
            .comma => if (outside) break at,
            .greater => angles -|= @intFromBool(depth == 0),
            .less => angles += @intFromBool(depth == 0 and nesting == .angle),
            else => {},
        }
    } else invocation.close;

    return .{ .end = @intCast(end), .first = first };
}

fn piece_push(
    context: *const Context,
    invocation: *const Invocation,
    piece: *const Piece,
) Failure!Arguments {
    const unit = invocation.unit;
    const node = invocation.node;
    if (piece.first == piece.end) return .refused;

    const last = unit.previous(piece.end).?;

    if (is_keyword(unit, .{ .first = piece.first, .last = last })) {
        try alone_push(context, unit, piece.first);

        return .list;
    }

    const range: Range = .{
        .end = unit.offset_of(piece.end),
        .start = unit.offset_of(piece.first),
    };

    assert(range.start < range.end);

    const expression = try parsed(context, node, range, .array);
    if (expression.stopped) return .refused;

    if (expression.unit) |index| {
        const held = &context.engine.units.const_slice()[index];
        if (held.kind(held.entry) == .expr_repeat) return .refused;

        try elements_push(context, index);

        return .list;
    }

    const typed = try parsed(context, node, range, .type);
    if (typed.stopped) return .refused;
    if (typed.unit) |index| return single_push(context, index, range, .macro_type);

    const pattern = try parsed(context, node, range, .pattern);
    if (pattern.unit) |index| return single_push(context, index, range, .macro_pattern);

    const leads = piece.first == invocation.code_after(invocation.open);
    const start = if (leads) unit.end_of(invocation.open) else range.start;
    const file = try parsed(context, node, .{ .end = range.end, .start = start }, .file);
    const index = file.unit orelse return .refused;
    const held = &context.engine.units.const_slice()[index];
    var attributes = held.attributes_inner(0);
    var parts = held.parts(0);

    if (attributes.next() != null) return .refused;

    for (0..held.nodes.len) |_| {
        const part = parts.next() orelse break;
        if (!is_item_like(held, part)) return .refused;
    }

    const first = held.part(0) orelse return .refused;

    try context.items_push(.{
        .kind = .macro_item,
        .node = first,
        .range = range,
        .text = null,
        .unit = index,
    });

    return .items;
}

fn range_of(invocation: *const Invocation) Range {
    const unit = invocation.unit;

    assert(invocation.open < invocation.close);

    return .{ .end = unit.end_of(invocation.close), .start = unit.end_of(invocation.open) };
}

fn repeated_gather(context: *const Context, invocation: *const Invocation) Failure!bool {
    const unit = context.unit;
    const last = unit.previous(invocation.close).?;

    assert(last >= invocation.open);

    switch (unit.raw[last]) {
        .comma, .semicolon => {},
        else => return false,
    }

    const range: Range = .{ .end = unit.offset_of(last), .start = invocation.inner().start };
    const held = try parsed(context, invocation.node, range, .array);
    const index = held.unit orelse return false;
    const inner = &context.engine.units.const_slice()[index];
    if (inner.kind(inner.entry) != .expr_repeat) return false;

    try elements_push(context, index);

    return true;
}

fn repeated_rewrite(
    context: *const Context,
    invocation: *const Invocation,
    shape: Shape,
    style: Style,
) Failure![]const u8 {
    assert(shape.valid());

    const items = context.items_from(0);
    const held = try shape.offset_left(@intCast(invocation.name.len));
    const nested = held.block_indent(context.tab());
    const child = overflow.item_context(context, &items[0]);
    const first = try child.attempt(.expression, items[0].node, nested, .{ .subexpression = true });
    const second = try child.expression(items[1].node, nested);
    const text = first.text orelse return error.Unfit;
    const taken = text.len + second.len + "vec![; ]".len;
    const single = is_single_line(text) and is_single_line(second) and taken <= shape.width;

    if (single) {
        return context.joined(&.{
            invocation.name,
            style.open(),
            text,
            "; ",
            second,
            style.close(),
        });
    }

    const line = try context.line(nested.indent);

    return context.joined(&.{
        invocation.name,
        style.open(),
        line,
        text,
        ";",
        line,
        second,
        try context.line(shape.indent),
        style.close(),
    });
}

pub fn rewrite(
    context: *const Context,
    node: u32,
    shape: Shape,
    position: Position,
) Failure![]const u8 {
    assert(context.unit.kind(node) == .macro);
    assert(shape.valid());

    const unit = context.unit;
    const path = unit.part(node).?;
    if (try is_skipped(context, node, .macros, unit.text(path))) return error.Unfit;

    const inner = context.entered();
    const result = rewrite_entered(&inner, node, shape, position, context.flags.macro);

    return result catch |failure| switch (failure) {
        error.Exhausted, error.Pending => |other| other,
        error.Unfit => {
            const reach: Reach = .of(context, node);
            if (!reach.contained) context.refused();

            return error.Unfit;
        },
    };
}

fn rewrite_entered(
    context: *const Context,
    node: u32,
    shape: Shape,
    position: Position,
    nested: bool,
) Failure![]const u8 {
    assert(context.unit.kind(node) == .macro);
    assert(shape.valid());

    const invocation: Invocation = try .of(context, node, position);
    const named = std.mem.eql(u8, invocation.name, "vec!");
    const forced = named and !nested;
    const style = if (forced) .bracket else invocation.style();
    const commented = context.unit.comment_in(context.unit.range(node));

    if (!commented) {
        if (invocation.is_empty()) return empty_rewrite(context, &invocation, style);

        if (std.mem.eql(u8, invocation.name, "lazy_static!")) {
            const held = try lazy.parsed_all(context, &invocation);
            if (held) return lazy.rewrite(context, &invocation, shape);
        }
    }

    if (style == .brace) return brace_rewrite(context, &invocation, shape);

    return switch (try arguments_gather(context, &invocation, named)) {
        .items => items_rewrite(context, &invocation, shape, style),
        .list => switch (style) {
            .brace => unreachable,
            .bracket => array_rewrite(context, &invocation, shape, forced),
            .parenthesis => list_rewrite(context, &invocation, shape),
        },
        .refused => fallback(context, &invocation, shape),
        .repeated => repeated_rewrite(context, &invocation, shape, style),
    };
}

fn single_push(
    context: *const Context,
    index: u32,
    range: Range,
    kind: Item.Kind,
) Failure!Arguments {
    assert(index < context.engine.units.count());

    const unit = &context.engine.units.const_slice()[index];

    assert(range.start < range.end);

    try context.items_push(.{
        .kind = kind,
        .node = unit.entry,
        .range = unit.range(unit.entry),
        .text = null,
        .unit = index,
    });

    return .list;
}

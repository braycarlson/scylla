const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Builder = @import("text.zig").Builder;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Indent = @import("shape.zig").Indent;
const Item = @import("list.zig").Item;
const Kind = @import("unit.zig").Kind;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const assignment = @import("assignment.zig");
const attached = @import("attribute.zig").attached;
const attributes_rewrite = @import("attribute.zig").rewrite;
const budgeted = @import("header.zig").budgeted;
const clause = @import("clause.zig");
const gap_of = @import("attribute.zig").gap_of;
const gaps_fill = @import("list.zig").gaps_fill;
const generics_header = @import("header.zig").generics_header;
const generics_rewrite = @import("header.zig").generics_rewrite;
const has_skip = @import("attribute.zig").has_skip;
const is_extendable = @import("attribute.zig").is_extendable;
const is_single_line = @import("text.zig").is_single_line;
const line_first_has_comment = @import("text.zig").line_first_has_comment;
const line_last_has_comment = @import("text.zig").line_last_has_comment;
const line_last_width = @import("text.zig").line_last_width;
const line_last_width_used = @import("text.zig").line_last_width_used;
const named = @import("header.zig").named;
const overflow = @import("overflow.zig");
const restriction = @import("header.zig").restriction;
const separator_comma = @import("list.zig").separator_comma;
const tactic_of = @import("list.zig").tactic_of;
const trim = @import("text.zig").trim;
const trim_start = @import("text.zig").trim_start;
const trimmed_last_line_width = @import("text.zig").trimmed_last_line_width;
const visibility = @import("header.zig").visibility;
const width_unlimited = @import("shape.zig").width_unlimited;

const Hollow = struct {
    close: []const u8,
    offset: Indent,
    open: []const u8,
    range: Range,
};

const Structure = struct {
    clause: ?u32,
    fields: ?u32,
    generics: ?u32,
    header: []const u8,
    name: u32,
    node: u32,
    offset: Indent,
    typed: bool,
    width: ?u32,

    fn brace_push(
        structure: *const Structure,
        context: *const Context,
        out: *Builder,
        open: u32,
        empty: bool,
    ) Failure!void {
        assert(open < context.unit.raw.len);

        const unit = context.unit;
        const offset = structure.offset;
        const header = structure.header;
        const width_max = context.config().width_max;

        assert(header.len > 0);

        if (!structure.typed) {
            const overhead: u32 = if (empty) 3 else 2;
            if (overhead + header.len <= width_max) return out.push(" {");

            try out.push_line(context.config(), offset.block_only());
            try out.push_byte('{');

            return;
        }

        const text = try generics_header(context, &.{
            .brace = if (empty) .same_line else .automatic,
            .clause = structure.clause,
            .node = structure.generics,
            .offset = offset,
            .range = .{ .end = unit.end_of(open), .start = unit.offset_end(structure.name) },
            .width = line_last_width(header, context.tab()),
        });

        const total = header.len + text.len + @intFromBool(empty);
        const wide = is_single_line(text) and total > width_max;

        if (wide) {
            try out.push_line(context.config(), offset);
            try out.push(trim_start(text));
        } else {
            try out.push(text);
        }
    }

    fn named_rewrite(structure: *const Structure, context: *const Context) Failure![]const u8 {
        const unit = context.unit;
        const config = context.config();
        const fields = structure.fields.?;
        const offset = structure.offset;
        const open = unit.first(fields);
        const empty = unit.part(fields) == null;

        assert(unit.raw[open] == .brace_open);

        var out = context.builder();

        try out.push(structure.header);
        try structure.brace_push(context, &out, open, empty);

        if (empty) {
            try hollow_push(context, &out, &.{
                .close = "}",
                .offset = offset,
                .open = "",
                .range = .{ .end = unit.offset_end(fields) - 1, .start = unit.end_of(open) },
            });

            return out.done();
        }

        const held = out.done();
        const taken: u32 = @intCast(held.len);
        const budget = context.budget(taken + 3 + offset.width());
        const width = @min(structure.width orelse 0, budget);
        const nested: Shape = .indented(offset.deeper(config), config);

        const list = try fields_rewrite(context, try nested.sub_width(1), .{
            .node = fields,
            .width = width,
        });

        const single = is_single_line(list) and
            is_single_line(held) and
            list.len <= width and
            !line_last_has_comment(list);

        if (single) return context.joined(&.{ held, " ", list, " }" });

        return context.joined(&.{
            held,
            try context.line(offset.deeper(config)),
            list,
            try context.line(offset),
            "}",
        });
    }

    fn tuple_rewrite(structure: *const Structure, context: *const Context) Failure![]const u8 {
        const unit = context.unit;
        const config = context.config();
        const fields = structure.fields.?;
        const offset = structure.offset;
        const header = structure.header;
        const open = unit.first(fields);

        assert(unit.raw[open] == .paren_open);

        const width = line_last_width(header, context.tab());
        const generics_shape = budgeted(context, width, offset);
        const generics = try generics_rewrite(context, "", structure.generics, generics_shape);
        const start = try context.joined(&.{ header, generics });
        const used = line_last_width(start, context.tab());

        const where = try clause.rewrite(context, &.{
            .node = structure.clause,
            .option = .{ .bare = true },
            .shape = budgeted(context, used, offset.block_only()),
            .start = unit.offset_end(fields),
            .terminator = ";",
        });

        var out = context.builder();

        if (unit.part(fields) == null) {
            try out.push(start);

            try hollow_push(context, &out, &.{
                .close = ")",
                .offset = offset,
                .open = "(",
                .range = .{ .end = unit.offset_end(fields) - 1, .start = unit.end_of(open) },
            });
        } else {
            try out.push(try tuple_fields(context, fields, start, offset));
        }

        const held = out.done();
        const total = offset.block + held.len + where.len + 1;
        const wide = !is_single_line(held) or total > config.width_max;
        const below = wide and where.len > 0 and is_single_line(where);

        if (below) {
            var indent = offset.block_only();

            indent.alignment += context.tab() - 1;
            try out.push_line(config, indent);
        }

        try out.push(where);

        return out.done();
    }

    fn unit_rewrite(structure: *const Structure, context: *const Context) Failure![]const u8 {
        const unit = context.unit;

        assert(structure.fields == null);

        const text = try generics_header(context, &.{
            .brace = .none,
            .clause = structure.clause,
            .node = structure.generics,
            .offset = structure.offset,
            .range = .{
                .end = unit.offset_of(unit.last(structure.node)),
                .start = unit.offset_end(structure.name),
            },
            .width = line_last_width(structure.header, context.tab()),
        });

        return context.joined(&.{ structure.header, text, ";" });
    }
};

fn enum_body(
    context: *const Context,
    bounds: struct { node: u32, open: u32 },
    indent: Indent,
) Failure![]const u8 {
    assert(context.unit.kind(bounds.node) == .item_enum);
    assert(bounds.open < context.unit.raw.len);
    assert(indent.valid());

    const unit = context.unit;
    const config = context.config();
    const mark = context.items_mark();
    const nested: Shape = .indented(indent.deeper(config), config);

    const range: Range = .{
        .end = unit.offset_end(bounds.node),
        .start = unit.end_of(bounds.open),
    };

    try variants_fill(context, nested, .{
        .node = bounds.node,
        .open = bounds.open,
        .width = config.variant_width,
    });

    var items = context.items_from(mark);

    if (items.len == 0) return hollow_enum_body(context, range, indent);

    if (is_mixed(items)) {
        context.engine.items.truncate(mark);

        try variants_fill(context, nested, .{
            .node = bounds.node,
            .open = bounds.open,
            .width = 0,
        });

        items = context.items_from(mark);
    }

    try gaps_fill(items, &.{
        .arena = &context.engine.arena,
        .end = range.end,
        .source = unit.source,
        .start = range.start,
        .terminator = "}",
    });

    const list = try context.listed(items, &.{
        .preserves_newline = true,
        .shape = try nested.sub_width(2),
        .tactic = .vertical,
        .trailing = .vertical,
    });

    return context.joined(&.{
        try context.line(nested.indent),
        list,
        try context.line(indent),
        "}",
    });
}

pub fn enum_rewrite(context: *const Context, node: u32, indent: Indent) Failure![]const u8 {
    assert(context.unit.kind(node) == .item_enum);
    assert(indent.valid());

    const unit = context.unit;
    const name = unit.child_of(node, .ident).?;
    const keyword = unit.token_in(node, .enum_keyword).?;
    const open = unit.token_in(node, .brace_open).?;

    const header = try named(
        context,
        .{ .keyword = keyword, .node = node },
        unit.text(name),
        indent,
    );

    const empty = unit.child_of(node, .variant) == null;

    const text = try generics_header(context, &.{
        .brace = if (empty) .same_line else .automatic,
        .clause = unit.child_of(node, .where_clause),
        .node = unit.child_of(node, .generics),
        .offset = indent,
        .range = .{ .end = unit.end_of(open), .start = unit.offset_end(name) },
        .width = line_last_width(header, context.tab()),
    });

    const start = try context.joined(&.{ header, text });
    const range: Range = .{ .end = unit.end_of(open), .start = unit.offset_start(node) };
    const attempt: Attempt = try .of(&enum_body(context, .{ .node = node, .open = open }, indent));
    const held = context.kept(start, range);

    if (attempt.text) |body| return context.joined(&.{ held, body });

    const source = try context.verbatim(.{
        .end = unit.offset_end(node),
        .start = unit.end_of(open),
    });

    return context.joined(&.{
        held,
        try context.line(indent.deeper(context.config())),
        trim(source),
    });
}

pub fn field_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .field);
    assert(shape.valid());

    const unit = context.unit;
    const name = unit.child_of(node, .ident);
    const attributes = unit.attributes_of(node);
    const range: Range = .{ .end = unit.offset_end(node), .start = unit.outer_start(node) };

    if (has_skip(unit, attributes)) return context.verbatim(range);
    if (unit.token_in(node, .equal) != null) return error.Unfit;

    const prefix = try context.joined(&.{
        try visibility(context, node),
        try restriction(context, node, .mut_keyword),
        if (unit.token_in(node, .unsafe_keyword) == null) "" else "unsafe ",
        if (name) |held| unit.text(held) else "",
        if (name == null) "" else ":",
    });

    const text = try field_text(context, node, name != null, prefix, shape);

    return context.kept(text, range);
}

fn field_text(
    context: *const Context,
    node: u32,
    is_named: bool,
    prefix: []const u8,
    shape: Shape,
) Failure![]const u8 {
    assert(context.unit.kind(node) == .field);
    assert(prefix.len <= std.math.maxInt(u32));
    assert(shape.valid());

    const unit = context.unit;
    const inner = unit.part_last(node).?;
    const attributed = unit.has_attributes(node);
    const attributes = try attributes_rewrite(context, unit.attributes_of(node), node, shape);
    const extends = !is_named and is_extendable(attributes);
    const offset = unit.offset_start(node);

    const range: Range = if (attributed)
        gap_of(unit, node)
    else
        .{ .end = offset, .start = offset };

    const start = if (attributed) try context.combined(&.{
        .extends = extends,
        .gap = unit.slice(range),
        .next = prefix,
        .previous = attributes,
        .shape = shape,
    }) else prefix;

    const spaced = is_named or (prefix.len == 0 and attributes.len > 0 and extends);
    const spacing: []const u8 = if (spaced) " " else "";
    const overhead = trimmed_last_line_width(start) + @as(u32, @intCast(spacing.len));

    if (shape.offset_left_fit(overhead)) |held| {
        const attempt: Attempt = try .of(&context.type_of(inner, held));

        if (attempt.text) |text| {
            const single = is_single_line(text) and !unit.comment_in(range);
            if (single) return context.joined(&.{ start, spacing, text });
        }
    }

    const side: assignment.Side = .{ .kind = .type, .node = inner };
    const text = try assignment.rewrite(context, prefix, &side, shape, .default);
    const held = if (prefix.len == 0) trim_start(text) else text;
    if (!attributed) return held;

    return context.combined(&.{
        .extends = false,
        .gap = unit.slice(range),
        .next = held,
        .previous = attributes,
        .shape = shape,
    });
}

fn fields_fill(context: *const Context, node: u32, kind: Item.Kind) Failure!void {
    assert(node < context.unit.nodes.len);

    const unit = context.unit;
    var parts = unit.parts(node);

    assert(kind == .field);

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;

        try context.items_push(.{
            .kind = kind,
            .node = part,
            .range = .{ .end = unit.offset_end(part), .start = unit.outer_start(part) },
            .text = null,
            .unit = context.index,
        });
    }
}

fn fields_rewrite(
    context: *const Context,
    shape: Shape,
    options: struct { node: u32, width: u32 },
) Failure![]const u8 {
    assert(context.unit.kind(options.node) == .fields_named);
    assert(shape.valid());
    assert(options.width < width_unlimited);

    const unit = context.unit;
    const mark = context.items_mark();

    try fields_fill(context, options.node, .field);

    const items = context.items_from(mark);
    var pending = false;

    for (items) |*item| {
        const attempt = context.attempt(.field, item.node, shape, .none) catch |failure| {
            switch (failure) {
                error.Exhausted => return error.Exhausted,
                error.Pending => pending = true,
            }

            continue;
        };

        item.text = attempt.text;
    }

    if (pending) return error.Pending;

    try gaps_fill(items, &.{
        .arena = &context.engine.arena,
        .end = unit.offset_end(options.node),
        .source = unit.source,
        .start = unit.end_of(unit.first(options.node)),
        .terminator = "}",
    });

    return context.listed(items, &.{
        .preserves_newline = true,
        .shape = shape,
        .tactic = tactic_of(items, .horizontal_vertical, .{
            .separator_width = separator_comma,
            .width = options.width,
        }),
        .trailing = .vertical,
    });
}

fn hollow_enum_body(context: *const Context, range: Range, indent: Indent) Failure![]const u8 {
    assert(range.start < range.end);
    assert(indent.valid());

    var out = context.builder();

    try hollow_push(context, &out, &.{
        .close = "}",
        .offset = indent,
        .open = "",
        .range = .{ .end = range.end - 1, .start = range.start },
    });

    return out.done();
}

fn hollow_push(context: *const Context, out: *Builder, hollow: *const Hollow) Failure!void {
    const config = context.config();
    const offset = hollow.offset;
    const nested: Shape = .indented(offset.deeper(config), config);

    const used = line_last_width_used(out.done(), .{
        .offset = offset.width(),
        .tab_spaces = context.tab(),
    }) + 3;

    assert(hollow.close.len > 0);

    if (used > config.width_max) try out.push_line(config, offset);

    try out.push(hollow.open);

    const attempt: Attempt = try .of(&context.missing(hollow.range, nested));
    const text = attempt.text orelse try context.verbatim(hollow.range);

    if (text.len > 0) {
        const many = !is_single_line(text);
        const above = many or line_first_has_comment(text);
        const below = many or line_last_has_comment(text);

        if (above) try out.push_line(config, nested.indent);

        try out.push(text);

        if (below) try out.push_line(config, offset);
    }

    try out.push(hollow.close);
}

fn is_mixed(items: []const Item) bool {
    var many = false;
    var single = false;

    for (items) |*item| {
        if (is_single_line(item.inner())) single = true else many = true;
    }

    return many and single;
}

pub fn rewrite(context: *const Context, node: u32, indent: Indent) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(indent.valid());

    const unit = context.unit;
    const kind = unit.kind(node);
    const token: Kind = if (kind == .item_union) .union_keyword else .struct_keyword;
    const name = unit.child_of(node, .ident).?;
    const keyword = unit.token_in(node, token) orelse unit.previous(unit.first(name)).?;
    const fields_named = unit.child_of(node, .fields_named);
    const fields = fields_named orelse unit.child_of(node, .fields_unnamed);

    const structure: Structure = .{
        .clause = unit.child_of(node, .where_clause),
        .fields = fields,
        .generics = unit.child_of(node, .generics),
        .header = try named(
            context,
            .{ .keyword = keyword, .node = node },
            unit.text(name),
            indent,
        ),
        .name = name,
        .node = node,
        .offset = indent,
        .typed = true,
        .width = null,
    };

    const text = if (fields == null)
        try structure.unit_rewrite(context)
    else if (fields_named == null)
        try context.joined(&.{ try structure.tuple_rewrite(context), ";" })
    else
        try structure.named_rewrite(context);

    return context.kept(text, unit.range(node));
}

fn tuple_fields(
    context: *const Context,
    node: u32,
    start: []const u8,
    offset: Indent,
) Failure![]const u8 {
    assert(context.unit.kind(node) == .fields_unnamed);
    assert(offset.valid());

    const unit = context.unit;
    const mark = context.items_mark();
    const shape: Shape = .indented(offset, context.config());

    try fields_fill(context, node, .field);

    return overflow.rewrite(context, context.items_from(mark), &.{
        .name = start,
        .range = .{ .end = unit.offset_end(node), .start = unit.end_of(unit.first(node)) },
        .shape = try shape.sub_width(1),
        .width_max = context.config().call_width,
    });
}

pub fn variant_rewrite(
    context: *const Context,
    shape: Shape,
    options: struct { node: u32, width: u32 },
) Failure![]const u8 {
    assert(context.unit.kind(options.node) == .variant);
    assert(shape.valid());
    assert(options.width < width_unlimited);

    const unit = context.unit;

    const range: Range = .{
        .end = unit.offset_end(options.node),
        .start = unit.outer_start(options.node),
    };

    if (has_skip(unit, unit.attributes_of(options.node))) return context.verbatim(range);

    const name = unit.child_of(options.node, .ident).?;
    const fields_named = unit.child_of(options.node, .fields_named);
    const fields = fields_named orelse unit.child_of(options.node, .fields_unnamed);
    const visible = try visibility(context, options.node);

    const structure: Structure = .{
        .clause = null,
        .fields = fields,
        .generics = null,
        .header = try context.joined(&.{ visible, unit.text(name) }),
        .name = name,
        .node = options.node,
        .offset = shape.indent,
        .typed = false,
        .width = options.width,
    };

    const body = if (fields == null)
        structure.header
    else if (fields_named == null)
        try structure.tuple_rewrite(context)
    else
        try structure.named_rewrite(context);

    const text = if (unit.token_in(options.node, .equal) == null) body else try assignment.rewrite(
        context,
        try context.joined(&.{ body, " =" }),
        &.{ .node = unit.part_last(options.node).? },
        try shape.sub_width(1),
        .overflow,
    );

    return context.kept(try attached(context, options.node, text, shape, false), range);
}

fn variants_fill(
    context: *const Context,
    shape: Shape,
    bounds: struct { node: u32, open: u32, width: u32 },
) Failure!void {
    assert(context.unit.kind(bounds.node) == .item_enum);
    assert(shape.valid());
    assert(bounds.width < width_unlimited);

    const unit = context.unit;
    var parts = unit.parts(bounds.node);
    var pending = false;

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        if (unit.first(part) < bounds.open) continue;

        const result = context.attempt(.variant, part, shape, .{ .value = bounds.width });

        const attempt = result catch |failure| {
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

    if (pending) return error.Pending;
}

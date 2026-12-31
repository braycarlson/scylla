const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Attribute = @import("unit.zig").Attribute;
const Attributes = @import("unit.zig").Attributes;
const Context = @import("context.zig").Context;
const Engine = @import("engine.zig").Engine;
const Failure = @import("engine.zig").Failure;
const Query = @import("engine.zig").Query;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Stop = @import("engine.zig").Stop;
const Unit = @import("unit.zig").Unit;
const ends_in_line_comment = @import("classes.zig").ends_in_line_comment;
const gaps_fill = @import("list.zig").gaps_fill;
const has_comment = @import("classes.zig").has_comment;
const is_single_line = @import("text.zig").is_single_line;
const line_last_has_comment = @import("text.zig").line_last_has_comment;
const literal = @import("literal.zig");
const newline_count = @import("text.zig").newline_count;
const overflow = @import("overflow.zig");
const separator_comma = @import("list.zig").separator_comma;
const tactic_of = @import("list.zig").tactic_of;
const whitespace_before = @import("text.zig").whitespace_before;

pub const Meta = struct {
    close: u32 = 0,
    end: u32,
    first: u32,
    kind: Meta.Kind,
    name_end: u32,

    pub const Kind = enum { list, literal, value, word };

    fn is_named(meta: *const Meta, unit: *const Unit, name: []const u8) bool {
        if (meta.kind == .literal) return false;
        if (unit.next(meta.first) < meta.name_end) return false;

        return std.mem.eql(u8, unit.token_text(meta.first), name);
    }

    pub fn range(meta: *const Meta, unit: *const Unit) Range {
        assert(meta.first < meta.end);

        return .{ .end = unit.end_of(meta.end - 1), .start = unit.offset_of(meta.first) };
    }
};

pub const Metas = struct {
    close: u32,
    position: u32,
    unit: *const Unit,

    pub fn init(unit: *const Unit, meta: *const Meta) Metas {
        assert(meta.kind == .list);
        assert(meta.name_end < meta.close);

        return .{ .close = meta.close, .position = unit.next(meta.name_end), .unit = unit };
    }

    pub fn next(metas: *Metas) ?Meta {
        assert(metas.position <= metas.close);

        if (metas.position == metas.close) return null;

        const meta = meta_at(metas.unit, .{
            .end = metas.close,
            .position = metas.position,
        }) orelse return null;

        const after = metas.unit.next(meta.end - 1);
        const comma = metas.unit.kind_at(after) == .comma;

        metas.position = if (comma) metas.unit.next(after) else metas.close;

        return meta;
    }
};

pub const Skip = enum { attributes, macros };

const Run = struct {
    kind: Run.Kind,
    last: Attribute,
    text: []const u8,

    const Kind = enum { derive, doc, other };
};

const Span = struct {
    end: u32,
    first: u32,
    unsafe: bool,
};

const step_count_max: u64 = 1 << 32;

pub fn attached(
    context: *const Context,
    node: u32,
    text: []const u8,
    shape: Shape,
    extends: bool,
) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    if (!unit.has_attributes(node)) return text;

    const held = try rewrite(context, unit.attributes_of(node), node, shape);

    return context.combined(&.{
        .extends = extends,
        .gap = unit.slice(gap_of(unit, node)),
        .next = text,
        .previous = held,
        .shape = shape,
    });
}

fn between(
    unit: *const Unit,
    pair: struct { after: *const Attribute, before: *const Attribute },
) Range {
    assert(pair.before.last < pair.after.first);

    return .{ .end = unit.offset_of(pair.after.first), .start = unit.end_of(pair.before.last) };
}

pub fn body_of(unit: *const Unit, node: u32) ?u32 {
    assert(node < unit.nodes.len);

    return switch (unit.kind(node)) {
        .impl_item_fn, .item_fn, .trait_item_fn => {
            const block = unit.child_of(node, .block) orelse return null;

            return unit.first(block);
        },
        .expr_match, .item_foreign_mod, .item_impl, .item_mod, .item_trait => {
            return unit.token_in(node, .brace_open);
        },
        .expr_async,
        .expr_block,
        .expr_const,
        .expr_for_loop,
        .expr_loop,
        .expr_try_block,
        .expr_unsafe,
        .expr_while,
        => unit.first(unit.child_of(node, .block) orelse return null),
        else => null,
    };
}

fn close_of(unit: *const Unit, bounds: struct { end: u32, open: u32 }) ?u32 {
    assert(unit.raw[bounds.open] == .paren_open);
    assert(bounds.end <= unit.raw.len);

    var depth: u32 = 0;

    const close: ?u32 = for (bounds.open..bounds.end) |at| {
        switch (unit.raw[at]) {
            .paren_open => depth += 1,
            .paren_close => {
                depth -= 1;
                if (depth == 0) break @intCast(at);
            },
            else => {},
        }
    } else null;

    if (close) |at| assert(unit.raw[at] == .paren_close);

    return close;
}

fn derive_items(context: *const Context, attribute: *const Attribute) Failure!void {
    const unit = context.unit;
    const mark = context.items_mark();

    assert(!attribute.doc);

    const meta = meta_of(unit, attribute) orelse return error.Unfit;
    if (meta.kind != .list) return error.Unfit;

    var metas: Metas = .init(unit, &meta);

    for (0..unit.raw.len) |_| {
        const inner = metas.next() orelse break;
        const range = inner.range(unit);

        try context.items_push(.{ .range = range, .text = unit.slice(range) });
    }

    try gaps_fill(context.items_from(mark), &.{
        .arena = &context.engine.arena,
        .end = unit.end_of(attribute.last),
        .source = unit.source,
        .start = unit.end_of(meta.name_end),
        .terminator = ")",
    });
}

fn derive_rewrite(
    context: *const Context,
    attributes: *Attributes,
    shape: Shape,
) Failure!Run {
    assert(shape.valid());

    const unit = context.unit;
    const mark = context.items_mark();
    defer context.items_release(mark);

    const prefix: []const u8 = if (attributes.inner) "#!" else "#";
    var last: Attribute = undefined;
    var count: u32 = 0;

    for (0..unit.raw.len) |_| {
        var ahead = attributes.*;
        const attribute = ahead.next() orelse break;
        if (!is_derive(unit, &attribute)) break;

        if (count > 0) {
            const gap = unit.slice(between(unit, .{ .after = &attribute, .before = &last }));
            if (newline_count(gap) >= 2) break;
            if (std.mem.findScalar(u8, gap, '/') != null) break;
        }

        attributes.* = ahead;
        last = attribute;
        count += 1;
        try derive_items(context, &attribute);
    }

    assert(count > 0);

    const wide = shape.block_indent(context.tab()).with_width_max(context.config());
    const taken = 10 + @as(u32, @intCast(prefix.len));
    const line = try (try shape.offset_left(taken)).sub_width(3);
    const items = context.items_from(mark);

    const held = try context.listed(items, &.{
        .ends_with_newline = false,
        .shape = wide,
        .tactic = tactic_of(items, .horizontal_vertical, .{
            .separator_width = separator_comma,
            .width = wide.width,
        }),
        .trailing = .always,
    });

    const bare = std.mem.cutSuffix(u8, held, ",") orelse held;
    const nested = !is_single_line(held) or ends_in_line_comment(held) or held.len > line.width;

    const text = if (nested)
        try context.joined(&.{
            prefix,
            "[derive(",
            try context.line(wide.indent),
            held,
            try context.line(shape.indent),
            ")]",
        })
    else
        try context.joined(&.{ prefix, "[derive(", bare, ")]" });

    return .{ .kind = .derive, .last = last, .text = text };
}

fn docs_rewrite(
    context: *const Context,
    attributes: *Attributes,
    shape: Shape,
) Failure!Run {
    assert(shape.valid());

    const unit = context.unit;
    var out = context.builder();
    var last: Attribute = undefined;
    var count: u32 = 0;

    for (0..unit.raw.len) |_| {
        var ahead = attributes.*;
        const attribute = ahead.next() orelse break;
        if (!attribute.doc) break;

        if (count > 0) {
            const gap = unit.slice(between(unit, .{ .after = &attribute, .before = &last }));
            if (newline_count(gap) >= 2) break;
            if (std.mem.findScalar(u8, gap, '/') != null) break;

            try out.push_byte('\n');
        }

        try out.push(unit.token_text(attribute.first));
        attributes.* = ahead;
        last = attribute;
        count += 1;
    }

    assert(count > 0);

    const text = try context.commenter().rewritten(out.done(), &.{
        .doc = true,
        .indent = shape.indent,
    });

    return .{ .kind = .doc, .last = last, .text = text };
}

pub fn gap_of(unit: *const Unit, node: u32) Range {
    assert(node < unit.nodes.len);

    const code = unit.code_first(node);
    const before = unit.previous(code).?;

    assert(before < code);

    return .{ .end = unit.offset_of(code), .start = unit.end_of(before) };
}

fn gap_rewrite(
    context: *const Context,
    run: *const Run,
    next: *const Attribute,
    shape: Shape,
) Failure![]const u8 {
    assert(shape.valid());

    const unit = context.unit;
    const range = between(unit, .{ .after = next, .before = &run.last });
    const gap = unit.slice(range);
    const comment = try context.recovered(range, shape.with_width_max(context.config()), 0);
    const start = std.mem.findScalar(u8, gap, '/');
    const spaced = newline_count(gap[0 .. start orelse gap.len]) > 1;
    const ends = if (start == null) spaced else newlines_trailing(gap) > 1;
    const before: []const u8 = if (spaced) "\n" else "";
    const after: []const u8 = if (ends) "\n" else "";
    const indent = try context.indented(shape.indent);

    if (run.kind != .doc) {
        return context.joined(&.{ comment, if (next.doc) after else "", "\n", indent });
    }

    if (comment.len == 0) return context.joined(&.{ "\n", after, indent });

    return context.joined(&.{ before, comment, "\n", after, indent });
}

pub fn has_attributes_any(unit: *const Unit, node: u32) bool {
    if (unit.has_attributes(node)) return true;

    var inner = inner_of(unit, node) orelse return false;

    return inner.next() != null;
}

pub fn has_name(unit: *const Unit, attributes: Attributes, name: []const u8) bool {
    assert(name.len > 0);

    var held = attributes;

    return for (0..unit.raw.len) |_| {
        const attribute = held.next() orelse break false;
        const meta = meta_named(unit, &attribute) orelse continue;
        if (meta.is_named(unit, name)) break true;
    } else false;
}

pub fn has_skip(unit: *const Unit, attributes: Attributes) bool {
    assert(attributes.end <= unit.raw.len);

    var held = attributes;

    return for (0..unit.raw.len) |_| {
        const attribute = held.next() orelse break false;
        if (attribute.doc) continue;

        const meta = meta_of(unit, &attribute) orelse continue;
        if (is_skip(unit, &meta)) break true;
    } else false;
}

pub fn has_skip_any(unit: *const Unit, node: u32) bool {
    if (has_skip(unit, unit.attributes_of(node))) return true;

    const inner = inner_of(unit, node) orelse return false;

    return has_skip(unit, inner);
}

fn inner_of(unit: *const Unit, node: u32) ?Attributes {
    assert(node < unit.nodes.len);

    if (unit.kind(node) == .file) return unit.attributes_inner(0);

    const open = body_of(unit, node) orelse return null;

    assert(unit.raw[open] == .brace_open);

    return unit.attributes_inner(open + 1);
}

fn is_derive(unit: *const Unit, attribute: *const Attribute) bool {
    const meta = meta_named(unit, attribute) orelse return false;
    if (!meta.is_named(unit, "derive")) return false;

    const open = unit.next(meta.first);
    const close = unit.previous(attribute.last).?;
    const listed = unit.raw[open] == .paren_open and unit.raw[close] == .paren_close;
    if (!listed) return true;

    const before: Range = .{
        .end = unit.offset_of(open),
        .start = unit.offset_of(attribute.first),
    };

    const after: Range = .{ .end = unit.end_of(attribute.last), .start = unit.end_of(close) };

    return !unit.comment_in(before) and !unit.comment_in(after);
}

pub fn is_extendable(text: []const u8) bool {
    if (!is_single_line(text)) return false;

    return !line_last_has_comment(text);
}

fn is_literal(unit: *const Unit, position: u32) bool {
    assert(position < unit.raw.len);

    return switch (unit.kind_at(position)) {
        .byte_literal,
        .byte_string_literal,
        .c_string_literal,
        .char_literal,
        .false_keyword,
        .number,
        .string_literal,
        .true_keyword,
        => literal.is_interpreted(unit.token_text(position)),
        else => false,
    };
}

fn is_name(unit: *const Unit, position: u32) bool {
    if (position >= unit.raw.len) return false;

    const text = unit.token_text(position);

    return switch (text[0]) {
        'A'...'Z', '_', 'a'...'z', 0x80...0xFF => switch (unit.raw[position]) {
            .byte_literal, .byte_string_literal, .c_string_literal, .string_literal => false,
            else => true,
        },
        else => false,
    };
}

fn is_outermost(unit: *const Unit, position: u32) bool {
    assert(position > 0);

    const before = unit.previous(position).?;
    if (unit.raw[before] == .bracket_open) return true;

    assert(before > 0);

    const wrapped = unit.previous(before).?;

    return unit.raw[before] == .paren_open and unit.raw[wrapped] == .unsafe_keyword;
}

fn is_path(unit: *const Unit, meta: *const Meta, names: []const []const u8) bool {
    assert(names.len > 0);

    var position = meta.first;

    for (names, 0..) |name, index| {
        if (index > 0) {
            if (position >= meta.name_end) return false;

            position = unit.next(position);
        }

        if (position >= meta.name_end) return false;
        if (!std.mem.eql(u8, unit.token_text(position), name)) return false;

        position = unit.next(position);
    }

    return position >= meta.name_end;
}

fn is_skip(unit: *const Unit, meta: *const Meta) bool {
    var held = meta.*;

    return for (0..unit.raw.len) |_| {
        switch (held.kind) {
            .literal, .value => break false,
            .word => break is_skip_name(unit, &held),
            .list => {
                if (!held.is_named(unit, "cfg_attr")) break false;

                var metas: Metas = .init(unit, &held);

                _ = metas.next() orelse break false;
                held = metas.next() orelse break false;
                if (metas.next() != null) break false;
            },
        }
    } else false;
}

fn is_skip_name(unit: *const Unit, meta: *const Meta) bool {
    assert(meta.kind == .word);

    if (meta.is_named(unit, "rustfmt_skip")) return true;

    return is_path(unit, meta, &.{ "rustfmt", "skip" });
}

pub fn is_skipped(
    context: *const Context,
    node: u32,
    what: Skip,
    name: []const u8,
) Stop!bool {
    assert(node < context.unit.nodes.len);
    assert(name.len > 0);

    const engine = context.engine;
    var at: ?u32 = node;
    var index = context.index;

    if (!context.unit.skips) return false;

    return for (0..step_count_max) |_| {
        const unit = &engine.units.const_slice()[index];

        const held = at orelse {
            const origin = unit.origin orelse break false;

            at = origin.node;
            index = origin.unit;
            continue;
        };

        const skipped = try names_tool(engine, .{ .index = index, .node = held }) and
            names_skip(unit, held, what, name);

        if (skipped) break true;

        at = unit.parent(held);
    } else false;
}

fn literal_end(unit: *const Unit, position: u32) u32 {
    assert(is_literal(unit, position));

    return position + 1;
}

pub fn meta_at(unit: *const Unit, bounds: struct { end: u32, position: u32 }) ?Meta {
    assert(bounds.position <= bounds.end);

    if (bounds.position == bounds.end) return null;

    if (is_literal(unit, bounds.position)) {
        const after = literal_end(unit, bounds.position);

        return .{ .end = after, .first = bounds.position, .kind = .literal, .name_end = after };
    }

    return meta_named_at(unit, .{ .end = bounds.end, .position = bounds.position });
}

fn meta_named(unit: *const Unit, attribute: *const Attribute) ?Meta {
    if (attribute.doc) return null;

    const held = span_of(unit, attribute);
    if (held.first >= held.end) return null;

    return meta_named_at(unit, .{ .end = held.end, .position = held.first }) orelse {
        const name_end = path_end(unit, .{
            .end = held.end,
            .position = held.first,
        }) orelse return null;

        return .{ .end = name_end, .first = held.first, .kind = .word, .name_end = name_end };
    };
}

fn meta_named_at(unit: *const Unit, bounds: struct { end: u32, position: u32 }) ?Meta {
    assert(bounds.position < bounds.end);

    const name_end = path_end(unit, .{
        .end = bounds.end,
        .position = bounds.position,
    }) orelse return null;

    const after = unit.next(name_end - 1);
    const listed = after < bounds.end and unit.raw[after] == .paren_open;
    const valued = after < bounds.end and unit.raw[after] == .equal;

    if (listed) {
        const close = close_of(unit, .{ .end = bounds.end, .open = after }) orelse return null;

        return .{
            .close = close,
            .end = close + 1,
            .first = bounds.position,
            .kind = .list,
            .name_end = after,
        };
    }

    if (valued) {
        const value = unit.next(after);
        if (value >= bounds.end) return null;
        if (!is_literal(unit, value)) return null;

        return .{
            .end = literal_end(unit, value),
            .first = bounds.position,
            .kind = .value,
            .name_end = name_end,
        };
    }

    return .{ .end = name_end, .first = bounds.position, .kind = .word, .name_end = name_end };
}

fn meta_of(unit: *const Unit, attribute: *const Attribute) ?Meta {
    assert(!attribute.doc);

    const held = span_of(unit, attribute);
    if (!meta_valid(unit, .{ .end = held.end, .first = held.first })) return null;

    return meta_named_at(unit, .{ .end = held.end, .position = held.first });
}

pub fn meta_rewrite(context: *const Context, position: u32, shape: Shape) Failure![]const u8 {
    assert(position < context.unit.raw.len);
    assert(shape.valid());

    const unit = context.unit;
    const meta = meta_at(unit, .{ .end = @intCast(unit.raw.len), .position = position }).?;

    if (meta.kind == .literal) {
        const text = unit.token_text(position);
        if (literal.is_continued_string(text)) return text;

        return context.fit(text, shape);
    }

    const name = try path_text(context, .{ .end = meta.name_end, .position = position });
    if (name.len > shape.width) return error.Unfit;

    switch (meta.kind) {
        .literal => unreachable,
        .word => return name,
        .value => {
            const text = unit.token_text(meta.end - 1);

            _ = try shape.shrink_left(@as(u32, @intCast(name.len)) + 3);

            return context.joined(&.{ name, " = ", text });
        },
        .list => {},
    }

    const mark = context.items_mark();
    var metas: Metas = .init(unit, &meta);

    for (0..unit.raw.len) |_| {
        const inner = metas.next() orelse break;

        try context.items_push(.{
            .kind = .meta,
            .node = inner.first,
            .range = inner.range(unit),
            .text = null,
            .unit = context.index,
        });
    }

    const comma = unit.raw[unit.previous(meta.close).?] == .comma;
    const ends = comma and !is_outermost(unit, position);

    return overflow.rewrite(context, context.items_from(mark), &.{
        .forced = if (ends) .always else .never,
        .name = name,
        .range = .{ .end = unit.end_of(meta.close), .start = unit.end_of(meta.name_end) },
        .shape = try shape.sub_width(1),
        .width_max = context.config().attribute_width,
    });
}

fn meta_valid(unit: *const Unit, bounds: struct { end: u32, first: u32 }) bool {
    assert(bounds.first <= bounds.end);

    var depth: u32 = 0;
    var position = bounds.first;
    var wanted = true;

    return for (bounds.first..bounds.end + 1) |_| {
        if (position >= bounds.end) break depth == 0 and !wanted;

        const kind = unit.raw[position];
        const closes = kind == .paren_close and depth > 0;

        if (closes) {
            depth -= 1;
            wanted = false;
            position = unit.next(position);
        } else if (wanted) {
            const held = if (depth == 0)
                meta_named_at(unit, .{ .end = bounds.end, .position = position })
            else
                meta_at(unit, .{ .end = bounds.end, .position = position });

            const meta = held orelse break false;
            const list = meta.kind == .list;

            wanted = list;
            depth += @intFromBool(list);
            position = unit.next(if (list) meta.name_end else meta.end - 1);
        } else {
            const comma = kind == .comma and depth > 0;
            if (!comma) break false;

            wanted = true;
            position = unit.next(position);
        }
    } else false;
}

fn meta_valued(context: *const Context, held: *const Span, shape: Shape) Failure![]const u8 {
    assert(held.first <= held.end);
    assert(shape.valid());

    if (!meta_valid(context.unit, .{ .end = held.end, .first = held.first })) return error.Unfit;

    return context.ask(.meta, held.first, shape, .none);
}

fn names_skip(unit: *const Unit, node: u32, what: Skip, name: []const u8) bool {
    assert(node < unit.nodes.len);
    assert(name.len > 0);

    const outer = unit.kind(node) != .file and
        names_skip_in(unit, unit.attributes_of(node), what, name);

    if (outer) return true;

    const inner = inner_of(unit, node) orelse return false;

    return names_skip_in(unit, inner, what, name);
}

fn names_skip_in(
    unit: *const Unit,
    attributes: Attributes,
    what: Skip,
    name: []const u8,
) bool {
    assert(name.len > 0);

    var held = attributes;

    return for (0..unit.raw.len) |_| {
        const attribute = held.next() orelse break false;
        if (attribute.doc) continue;

        const meta = meta_of(unit, &attribute) orelse continue;
        if (meta.kind != .list) continue;
        if (!is_path(unit, &meta, &.{ "rustfmt", "skip", @tagName(what) })) continue;

        var metas: Metas = .init(unit, &meta);

        const found = for (0..unit.raw.len) |_| {
            const inner = metas.next() orelse break false;
            if (inner.is_named(unit, name)) break true;
        } else false;

        if (found) break true;
    } else false;
}

fn names_tool(engine: *Engine, options: struct { index: u32, node: u32 }) Stop!bool {
    assert(options.index < engine.units.count());
    assert(options.node < engine.units.const_slice()[options.index].nodes.len);

    const unit = &engine.units.const_slice()[options.index];

    switch (unit.kind(options.node)) {
        .file,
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
        => {},
        else => return false,
    }

    const query: Query = .{
        .flags = .{},
        .node = options.node,
        .shape = .{ .indent = .empty, .offset = 0, .width = 0 },
        .task = .tool,
        .unit = options.index,
        .value = 0,
    };

    if (engine.find(&query)) |entry| return entry.value == 1;

    const outer = unit.kind(options.node) != .file and
        names_tool_in(unit.attributes_of(options.node));

    const inner = if (inner_of(unit, options.node)) |attributes|
        names_tool_in(attributes)
    else
        false;

    const held = outer or inner;

    try engine.answer(&query, .refused, @intFromBool(held));

    return held;
}

fn names_tool_in(attributes: Attributes) bool {
    assert(attributes.position <= attributes.end);

    const unit = attributes.unit;
    var held = attributes;

    return for (0..unit.raw.len) |_| {
        const attribute = held.next() orelse break false;
        if (attribute.doc) continue;

        const first = span_of(unit, &attribute).first;
        if (std.mem.eql(u8, unit.token_text(first), "rustfmt")) break true;
    } else false;
}

fn newlines_trailing(text: []const u8) u32 {
    assert(text.len <= std.math.maxInt(u32));

    var at = text.len;
    var count: u32 = 0;

    for (0..text.len) |_| {
        const width = whitespace_before(text, at);
        if (width == 0) break;

        at -= width;
        count += @intFromBool(text[at] == '\n');
    }

    assert(count <= text.len);

    return count;
}

fn path_end(unit: *const Unit, bounds: struct { end: u32, position: u32 }) ?u32 {
    assert(bounds.position < bounds.end);
    assert(bounds.end <= unit.raw.len);

    var at = bounds.position;

    if (unit.raw[at] == .colon_colon) at = unit.next(at);

    const last: ?u32 = for (bounds.position..bounds.end) |_| {
        if (at >= bounds.end) break null;
        if (!is_name(unit, at)) break null;

        const after = unit.next(at);
        const continues = after < bounds.end and unit.raw[after] == .colon_colon;
        if (!continues) break at + 1;

        at = unit.next(after);
    } else null;

    if (last) |held| assert(held > bounds.position);

    return last;
}

fn path_text(
    context: *const Context,
    bounds: struct { end: u32, position: u32 },
) Failure![]const u8 {
    assert(bounds.position < bounds.end);

    const unit = context.unit;

    if (bounds.end == bounds.position + 1) return unit.token_text(bounds.position);

    var out = context.builder();
    var at = bounds.position;

    for (bounds.position..bounds.end) |_| {
        if (at >= bounds.end) break;
        if (unit.raw[at] == .paren_open) break;

        try out.push(unit.token_text(at));
        at = unit.next(at);
    }

    return out.done();
}

pub fn rewrite(
    context: *const Context,
    attributes: Attributes,
    owner: u32,
    shape: Shape,
) Failure![]const u8 {
    assert(owner < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    var out = context.builder();
    var pending = false;
    var rest = attributes;

    for (0..unit.raw.len) |_| {
        var ahead = rest;
        const attribute = ahead.next() orelse break;

        const run = run_of(context, &rest, &attribute, owner, shape) catch |failure| {
            switch (failure) {
                error.Exhausted, error.Unfit => |other| return other,
                error.Pending => pending = true,
            }

            assert(rest.position > attribute.first);

            continue;
        };

        assert(rest.position > attribute.first);

        try out.push(run.text);

        var after = rest;
        const next = after.next() orelse break;

        try out.push(try gap_rewrite(context, &run, &next, shape));
    }

    if (pending) return error.Pending;

    return out.done();
}

fn rewrite_one(
    context: *const Context,
    attribute: *const Attribute,
    owner: u32,
    shape: Shape,
) Failure![]const u8 {
    assert(owner < context.unit.nodes.len);
    assert(shape.valid());
    assert(!attribute.doc);

    const unit = context.unit;

    const range: Range = .{
        .end = unit.end_of(attribute.last),
        .start = unit.offset_of(attribute.first),
    };

    if (has_comment(unit.slice(range))) return context.verbatim(range);

    if (meta_named(unit, attribute)) |meta| {
        const single = meta.name_end == meta.first + 1;
        const name = unit.token_text(meta.first);
        const skipped = single and try is_skipped(context, owner, .attributes, name);
        if (skipped) return context.verbatim(range);
    }

    const inner = unit.attribute_is_inner(attribute.node);
    const prefix: []const u8 = if (inner) "#!" else "#";
    const meta_shape = try shape.offset_left(@as(u32, @intCast(prefix.len)) + 1);
    const held = span_of(unit, attribute);
    const attempt: Attempt = try .of(&meta_valued(context, &held, meta_shape));
    const meta = attempt.text orelse return context.verbatim(range);

    if (held.unsafe) return context.joined(&.{ prefix, "[unsafe(", meta, ")]" });

    return context.joined(&.{ prefix, "[", meta, "]" });
}

fn run_of(
    context: *const Context,
    attributes: *Attributes,
    attribute: *const Attribute,
    owner: u32,
    shape: Shape,
) Failure!Run {
    assert(owner < context.unit.nodes.len);
    assert(shape.valid());

    if (attribute.doc) return docs_rewrite(context, attributes, shape);

    const derive = is_derive(context.unit, attribute) and
        !try is_skipped(context, owner, .attributes, "derive");

    if (derive) return derive_rewrite(context, attributes, shape);

    _ = attributes.next().?;

    return .{
        .kind = .other,
        .last = attribute.*,
        .text = try rewrite_one(context, attribute, owner, shape),
    };
}

fn span_of(unit: *const Unit, attribute: *const Attribute) Span {
    assert(!attribute.doc);
    assert(unit.raw[attribute.first] == .pound);

    var first = unit.next(attribute.first);

    if (unit.raw[first] == .bang) first = unit.next(first);

    first = unit.next(first);

    const wrapped = unit.kind_at(first) == .unsafe_keyword and
        unit.kind_at(unit.next(first)) == .paren_open;

    if (!wrapped) return .{ .end = attribute.last, .first = first, .unsafe = false };

    const close = unit.previous(attribute.last).?;

    return .{ .end = close, .first = unit.next(unit.next(first)), .unsafe = true };
}

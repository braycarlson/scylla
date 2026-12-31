const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Builder = @import("text.zig").Builder;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Indent = @import("shape.zig").Indent;
const Option = @import("clause.zig").Option;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Slices = @import("classes.zig").Slices;
const Unit = @import("unit.zig").Unit;
const assignment = @import("assignment.zig");
const bounds = @import("bounds.zig");
const budgeted = @import("header.zig").budgeted;
const clause = @import("clause.zig");
const comment_width = @import("shape.zig").comment_width;
const generics_rewrite = @import("header.zig").generics_rewrite;
const is_blank = @import("text.zig").is_blank;
const is_single_line = @import("text.zig").is_single_line;
const line_last_has_comment = @import("text.zig").line_last_has_comment;
const line_last_width = @import("text.zig").line_last_width;
const qualifiers_first = @import("header.zig").qualifiers_first;
const restriction = @import("header.zig").restriction;
const trim_end = @import("text.zig").trim_end;
const types = @import("types.zig");
const visibility = @import("header.zig").visibility;

const Block = struct {
    clause: ?u32,
    empty: bool,
    indent: Indent,
    node: u32,
    open: u32,

    fn of(unit: *const Unit, node: u32, indent: Indent) Block {
        assert(node < unit.nodes.len);

        const open = unit.token_in(node, .brace_open).?;

        assert(indent.valid());

        return .{
            .clause = unit.child_of(node, .where_clause),
            .empty = item_after(unit, .{ .node = node, .open = open }) == null,
            .indent = indent,
            .node = node,
            .open = open,
        };
    }

    fn body_push(block: *const Block, context: *const Context, out: *Builder) Failure!bool {
        const config = context.config();
        const indent = block.indent.block_only();
        if (block.is_hollow(context.unit)) return false;

        assert(out.length > 0);

        const bare = context.visiting();

        const text = try bare.ask(
            .visit,
            block.node,
            .{ .indent = indent, .offset = 0, .width = 0 },
            .none,
        );

        try out.push_line(config, indent.deeper(config));
        try out.push(text);
        try out.push_line(config, indent);

        return true;
    }

    fn body_rewrite(
        block: *const Block,
        context: *const Context,
        out: *Builder,
        options: struct { above: bool, breaks: bool },
    ) Failure![]const u8 {
        assert(out.length > 0);

        const config = context.config();

        if (options.above) {
            try out.push_line(config, block.indent);
        } else {
            try out.push_byte(' ');
        }

        try out.push_byte('{');

        const filled = try block.body_push(context, out);
        const lined = options.breaks and !filled;

        if (lined) try out.push_line(config, block.indent);

        try out.push_byte('}');

        return out.done();
    }

    fn is_hollow(block: *const Block, unit: *const Unit) bool {
        const range: Range = .{
            .end = unit.offset_end(block.node),
            .start = unit.end_of(block.open),
        };

        assert(range.start < range.end);

        if (!block.empty) return false;
        if (unit.comment_in(range)) return false;

        var attributes = unit.attributes_inner(block.open + 1);

        return attributes.next() == null;
    }
};

const Header = struct {
    trait: ?u32,
    type: ?u32,

    fn of(unit: *const Unit, node: u32) Header {
        assert(unit.kind(node) == .item_impl);

        var parts = unit.parts(node);

        const trait = for (0..unit.nodes.len) |_| {
            const part = parts.next() orelse break null;
            if (unit.kind(part) == .path) break part;
        } else null;

        parts = unit.parts(node);

        const typed = for (0..unit.nodes.len) |_| {
            const part = parts.next() orelse break null;
            if (unit.kind(part).is_type()) break part;
        } else null;

        assert(typed != null or unit.token_in(node, .dot_dot) != null);

        return .{ .trait = trait, .type = typed };
    }

    fn end(header: *const Header, unit: *const Unit, node: u32) u32 {
        assert(unit.kind(node) == .item_impl);

        if (header.type) |typed| return unit.offset_end(typed);

        return unit.end_of(unit.token_in(node, .dot_dot).?);
    }

    fn is_constant(header: *const Header, unit: *const Unit, node: u32) bool {
        assert(unit.kind(node) == .item_impl);

        const trait = header.trait orelse return false;
        const keyword = unit.token_in(node, .impl_keyword).?;
        const generics = unit.child_of(node, .generics);
        const from = if (generics) |inner| unit.last(inner) else keyword;

        return for (from..unit.first(trait)) |at| {
            if (unit.raw[at] == .const_keyword) break true;
        } else false;
    }

    fn type_rewrite(
        header: *const Header,
        context: *const Context,
        shape: Shape,
    ) Failure![]const u8 {
        assert(shape.valid());

        return context.type_of(header.type orelse return "..", shape);
    }
};

pub const bounds_alias: u32 = 2;
const qualifiers = [_][]const u8{ "auto", "const", "default", "final", "unsafe" };

pub fn alias_bounds_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const text = try bounds.rewrite(context, node, shape, true);
    const held = unit.child_of(node, .where_clause);

    const where = try clause.rewrite(context, &.{
        .node = held,
        .option = .{ .bare = true, .single = true, .space = .none },
        .shape = shape,
        .start = if (held) |inner| unit.offset_start(inner) else unit.offset_end(node),
        .terminator = ";",
    });

    const sole = text.len == 0 or where.len == 0;

    const single = is_single_line(text) and
        is_single_line(where) and
        text.len + where.len < shape.width;

    const separator: []const u8 = if (sole)
        ""
    else if (single)
        " "
    else
        try context.line(shape.indent);

    return context.joined(&.{ text, separator, where });
}

pub fn alias_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const name = unit.child_of(node, .ident).?;
    const held = try (try shape.offset_left(6)).sub_width(2);
    const generics = unit.child_of(node, .generics);
    const text = try generics_rewrite(context, unit.text(name), generics, held);
    const constness = unit.token_in(node, .const_keyword) != null;

    const left = try context.joined(&.{
        try visibility(context, node),
        if (constness) "const " else "",
        "trait ",
        text,
        " =",
    });

    const side: assignment.Side = .{ .kind = .bounds, .node = node, .value = bounds_alias };
    const nested = try shape.sub_width(1);
    const held_text = try assignment.rewrite(context, left, &side, nested, .default);

    return context.joined(&.{ held_text, ";" });
}

fn bound_last(unit: *const Unit, node: u32) u32 {
    assert(unit.kind(node) == .item_trait);

    const colon = unit.token_in(node, .colon).?;
    var last: ?u32 = null;
    var parts = unit.parts(node);

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        if (unit.first(part) < colon) continue;

        switch (unit.kind(part)) {
            .lifetime, .precise_capture, .trait_bound => last = part,
            else => break,
        }
    }

    return last.?;
}

fn header_keep(context: *const Context, out: *Builder, block: *const Block) Failure!bool {
    const unit = context.unit;

    const source = unit.slice(.{
        .end = unit.offset_of(block.open),
        .start = unit.offset_start(block.node),
    });

    const start = unit.offset_start(block.node);
    const end = start + @as(u32, @intCast(trim_end(source).len));
    const text = context.kept(out.done(), .{ .end = end, .start = start });

    assert(text.len > 0);

    if (text.ptr == out.done().ptr) return false;

    out.truncate(0);
    try out.push(text);

    return true;
}

fn header_rewrite(
    context: *const Context,
    header: *const Header,
    node: u32,
    indent: Indent,
) Failure![]const u8 {
    assert(context.unit.kind(node) == .item_impl);
    assert(indent.valid());

    const unit = context.unit;
    const config = context.config();
    const tab = context.tab();
    var out = context.builder();
    const keyword = unit.token_in(node, .impl_keyword).?;

    try qualifiers_push(context, &out, .{ .end = keyword, .node = node });

    var held = indent;
    const generics = unit.child_of(node, .generics);

    held.alignment += line_last_width(out.done(), tab);

    const shape: Shape = .indented(held, config);

    try out.push(try generics_rewrite(context, "impl", generics, shape));

    if (header.is_constant(unit, node)) try out.push(" const");

    if (header.trait) |trait| {
        const polarity = unit.raw[unit.previous(unit.first(trait)).?] == .bang;

        try trait_push(context, &out, trait, indent, if (polarity) "!" else "");
    }

    const bare = clause.count_of(unit, unit.child_of(node, .where_clause)) == 0;
    const trait_overhead: u32 = if (header.trait == null) 0 else 4;
    const brace_overhead: u32 = if (bare) 2 else 0;
    const used = line_last_width(out.done(), tab) + trait_overhead + brace_overhead;
    const budget = context.budget(used + 1);
    const held_type: Shape = .legacy(budget, indent);
    const attempt: Attempt = try .of(&header.type_rewrite(context, held_type));

    if (attempt.text) |text| {
        if (is_single_line(text)) {
            try out.push_all(&.{ if (header.trait == null) " " else " for ", text });

            return out.done();
        }
    }

    const nested = indent.deeper(config);

    try out.push_line(config, nested);

    if (header.trait != null) try out.push("for ");

    const rest = context.budget(line_last_width(out.done(), tab));

    try out.push(try header.type_rewrite(context, .legacy(rest, nested)));

    return out.done();
}

fn hollow_rewrite(
    context: *const Context,
    out: *Builder,
    block: *const Block,
    options: struct { count: u32, nested: bool },
) Failure![]const u8 {
    assert(out.length > 0);
    assert(block.is_hollow(context.unit));

    const beside = !options.nested and !line_last_has_comment(out.done());
    const separated = options.nested and options.count == 1;

    if (separated) try out.push_byte(',');
    if (!beside) return block.body_rewrite(context, out, .{ .above = true, .breaks = true });

    try out.push(" {}");

    return out.done();
}

fn is_bare_comment(text: []const u8) bool {
    assert(text.len > 0);

    var slices: Slices = .init(text);

    return for (0..text.len) |_| {
        const slice = slices.next() orelse break true;
        const code = !slice.comment and !is_blank(slice.text);
        if (code) break false;
    } else true;
}

fn item_after(unit: *const Unit, options: struct { node: u32, open: u32 }) ?u32 {
    assert(options.node < unit.nodes.len);

    var parts = unit.parts(options.node);

    assert(unit.raw[options.open] == .brace_open);

    return for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break null;
        if (unit.first(part) > options.open) break part;
    } else null;
}

fn qualifiers_push(
    context: *const Context,
    out: *Builder,
    options: struct { end: u32, node: u32 },
) Failure!void {
    assert(options.node < context.unit.nodes.len);

    const unit = context.unit;
    const trait = unit.kind(options.node) == .item_trait;
    const restricted = if (trait) unit.token_in(options.node, .paren_close) else null;

    const first = if (restricted) |close|
        unit.next(close)
    else
        qualifiers_first(unit, options.node);

    try out.push(try visibility(context, options.node));

    if (trait) try out.push(try restriction(context, options.node, .impl_keyword));

    assert(first <= options.end);

    for (first..options.end) |at| {
        const text = unit.token_text(@intCast(at));

        const held = for (qualifiers) |qualifier| {
            if (std.mem.eql(u8, text, qualifier)) break true;
        } else false;

        if (held) try out.push_all(&.{ text, " " });
    }
}

pub fn rewrite(context: *const Context, node: u32, indent: Indent) Failure![]const u8 {
    assert(context.unit.kind(node) == .item_impl);
    assert(indent.valid());

    const unit = context.unit;
    const config = context.config();
    const header: Header = .of(unit, node);
    const block: Block = .of(unit, node, indent);
    const start = try header_rewrite(context, &header, node, indent);
    const count = clause.count_of(unit, block.clause);
    const end = header.end(unit, node);
    const where = try where_rewrite(context, &block, start, end);
    var out = context.builder();

    try out.push(start);

    if (count == 0) {
        const range: Range = .{ .end = unit.offset_of(block.open), .start = end };
        const used = line_last_width(start, context.tab());
        const held: Shape = .indented(indent, config);
        const attempt: Attempt = try .of(&context.recovered(range, held, used));

        try out.push(attempt.text orelse "");
    }

    const hollow = block.is_hollow(unit) and
        is_single_line(out.done()) and
        out.length + where.len <= config.width_max;

    try out.push(where);

    const kept = try header_keep(context, &out, &block);
    const nested = !kept and !is_single_line(where);

    if (hollow) return hollow_rewrite(context, &out, &block, .{ .count = count, .nested = nested });

    const breaks = line_last_has_comment(out.done()) or !is_single_line(out.done());

    return block.body_rewrite(context, &out, .{
        .above = breaks or where.len > 0,
        .breaks = breaks,
    });
}

fn trait_comment_push(
    context: *const Context,
    out: *Builder,
    block: *const Block,
) Failure!void {
    const unit = context.unit;
    const source = unit.text(block.node);
    const slash = std.mem.findScalar(u8, source, '/') orelse return;
    const generics = unit.child_of(block.node, .generics);

    const end = if (generics) |node|
        unit.offset_start(node) - 1
    else
        unit.end_of(block.open) - 1;

    const start = unit.offset_start(block.node) + @as(u32, @intCast(slash));
    if (start >= end) return;
    if (!is_bare_comment(unit.slice(.{ .end = end, .start = start }))) return;

    const shape: Shape = .indented(block.indent, context.config());
    const used = line_last_width(out.done(), context.tab());

    const attempt: Attempt = try .of(
        &context.recovered(.{ .end = end, .start = start }, shape, used),
    );

    assert(shape.valid());

    try out.push(attempt.text orelse "");
}

fn trait_push(
    context: *const Context,
    out: *Builder,
    node: u32,
    indent: Indent,
    polarity: []const u8,
) Failure!void {
    assert(context.unit.kind(node) == .path);
    assert(polarity.len <= 1);
    assert(indent.valid());

    const config = context.config();
    var held = indent;

    held.alignment += line_last_width(out.done(), context.tab()) + 1 +
        @as(u32, @intCast(polarity.len));

    const shape: Shape = .indented(held, config);
    const attempt: Attempt = try .of(&types.path_only(context, node, shape, .type));

    if (attempt.text) |text| {
        if (is_single_line(text)) return out.push_all(&.{ " ", polarity, text });
    }

    const nested = indent.deeper(config);
    const text = try types.path_only(context, node, .indented(nested, config), .type);

    try out.push_line(config, nested);
    try out.push_all(&.{ polarity, text });
}

pub fn trait_rewrite(context: *const Context, node: u32, indent: Indent) Failure![]const u8 {
    assert(context.unit.kind(node) == .item_trait);
    assert(indent.valid());

    const unit = context.unit;
    const config = context.config();
    const tab = context.tab();
    const block: Block = .of(unit, node, indent);
    const name = unit.child_of(node, .ident).?;
    const keyword = unit.previous(unit.first(name)).?;
    const plural = bounds.has_bounds(unit, node);
    var out = context.builder();

    try qualifiers_push(context, &out, .{ .end = keyword, .node = node });
    try out.push("trait ");

    const wide: Shape = .indented(indent, config);
    const shape = try wide.offset_left(out.length);
    const generics = unit.child_of(node, .generics);
    const start = try generics_rewrite(context, unit.text(name), generics, shape);

    try out.push(start);

    if (plural) {
        const last = bound_last(unit, node);
        const range: Range = .{ .end = unit.offset_end(last), .start = unit.offset_end(name) };
        if (unit.comment_in(range)) return error.Unfit;

        const left = try context.joined(&.{ out.done(), ":" });
        const side: assignment.Side = .{ .kind = .bounds, .node = node };
        const text = try assignment.rewrite(context, left, &side, shape, .forced);

        out = context.builder();
        try out.push(text);
    }

    if (clause.count_of(unit, block.clause) > 0) {
        try trait_where_push(context, &out, &block, .snuggled(start, tab));
    } else {
        try trait_comment_push(context, &out, &block);
    }

    _ = try header_keep(context, &out, &block);

    const width = line_last_width(out.done(), tab) + 2;
    const guarded = clause.count_of(unit, block.clause) > 0 and !block.empty;

    const breaks = guarded or
        !is_single_line(out.done()) or
        line_last_has_comment(out.done()) or
        width > context.budget(indent.width());

    return block.body_rewrite(context, &out, .{ .above = breaks, .breaks = breaks });
}

fn trait_where_push(
    context: *const Context,
    out: *Builder,
    block: *const Block,
    option: Option,
) Failure!void {
    const unit = context.unit;
    const indent = block.indent;
    const node = block.clause.?;
    const used = line_last_width(out.done(), context.tab());
    const plural = bounds.has_bounds(unit, block.node);

    assert(clause.count_of(unit, node) > 0);

    const text = try clause.rewrite(context, &.{
        .node = node,
        .option = option,
        .shape = budgeted(context, used, indent.block_only()),
        .start = if (plural) unit.offset_end(
            bound_last(unit, block.node),
        ) else unit.offset_start(node),
        .terminator = "{",
    });

    const wide = is_single_line(text) and used + text.len + indent.width() > comment_width;

    if (wide) {
        const config = context.config();

        try out.push_line(config, .{
            .alignment = indent.block + context.tab() - 1,
            .block = 0,
        });
    }

    try out.push(text);
}

fn where_rewrite(
    context: *const Context,
    block: *const Block,
    header: []const u8,
    start: u32,
) Failure![]const u8 {
    assert(header.len > 0);

    const unit = context.unit;
    const tab = context.tab();
    const single = is_single_line(header);
    const width = if (single) line_last_width(header, tab) else 0;

    const compact = single and
        block.is_hollow(unit) and
        clause.count_of(unit, block.clause) == 1;

    assert(start <= unit.offset_of(block.open));

    return clause.rewrite(context, &.{
        .end = unit.offset_of(block.open),
        .node = block.clause,
        .option = if (compact)
            .{ .bare = true, .single = true, .space = .space }
        else
            .snuggled(header, tab),
        .shape = budgeted(context, width, block.indent.block_only()),
        .start = start,
        .terminator = "{",
    });
}

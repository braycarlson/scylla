const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Block = @import("block.zig").Block;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Indent = @import("shape.zig").Indent;
const Option = @import("clause.zig").Option;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Unit = @import("unit.zig").Unit;
const assignment = @import("assignment.zig");
const attached = @import("attribute.zig").attached;
const block = @import("block.zig");
const bounds = @import("bounds.zig");
const budgeted = @import("header.zig").budgeted;
const clause = @import("clause.zig");
const generics_header = @import("header.zig").generics_header;
const generics_rewrite = @import("header.zig").generics_rewrite;
const group = @import("group.zig");
const implementation = @import("implementation.zig");
const line_last_width = @import("text.zig").line_last_width;
const local = @import("local.zig");
const qualifiers_first = @import("header.zig").qualifiers_first;
const structure = @import("structure.zig");
const trim_end = @import("text.zig").trim_end;
const visibility = @import("header.zig").visibility;

const Alias = struct {
    after: ?u32,
    before: ?u32,
    generics: ?u32,
    name: u32,
    node: u32,
    type: ?u32,

    fn of(unit: *const Unit, node: u32) Alias {
        assert(node < unit.nodes.len);

        const equal = unit.token_in(node, .equal);

        var alias: Alias = .{
            .after = null,
            .before = null,
            .generics = unit.child_of(node, .generics),
            .name = unit.child_of(node, .ident).?,
            .node = node,
            .type = null,
        };

        var parts = unit.parts(node);

        assert(alias.name > node);

        for (0..unit.nodes.len) |_| {
            const part = parts.next() orelse break;
            const assigned = if (equal) |at| unit.first(part) > at else false;

            if (unit.kind(part) == .where_clause) {
                if (assigned) alias.after = part else alias.before = part;
            } else if (assigned) {
                alias.type = part;
            } else {
                assert(!assigned);
            }
        }

        return alias;
    }

    fn end_before(alias: *const Alias, unit: *const Unit) u32 {
        const equal = unit.token_in(alias.node, .equal) orelse unit.last(alias.node);

        return unit.end_of(unit.previous(equal).?);
    }

    fn is_commented(alias: *const Alias, unit: *const Unit) bool {
        assert(alias.name < unit.nodes.len);

        const where = alias.before orelse return false;
        if (!bounds.has_bounds(unit, alias.node)) return false;

        return unit.comment_in(.{ .end = unit.offset_start(where), .start = alias.start(unit) });
    }

    fn start(alias: *const Alias, unit: *const Unit) u32 {
        assert(alias.name < unit.nodes.len);

        return unit.offset_end(alias.generics orelse alias.name);
    }
};

pub const bounds_opaque: u32 = 1;

fn alias_left(
    context: *const Context,
    alias: *const Alias,
    text: []const u8,
    indent: Indent,
) Failure![]const u8 {
    assert(text.len > 0);

    const unit = context.unit;
    const config = context.config();
    const equal = unit.token_in(alias.node, .equal).?;
    const range: Range = .{ .end = unit.offset_of(equal), .start = alias.end_before(unit) };

    assert(indent.valid());

    if (!unit.comment_in(range)) return context.joined(&.{ text, "=" });

    const wide: Shape = .indented(indent, config);
    const guarded = clause.count_of(unit, alias.before) > 0;

    return context.combined(&.{
        .extends = true,
        .gap = unit.slice(range),
        .next = "=",
        .previous = trim_end(text),
        .shape = if (guarded) wide else try wide.block_left(context.tab()),
    });
}

fn alias_rewrite(context: *const Context, node: u32, indent: Indent) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(indent.valid());

    const unit = context.unit;
    const config = context.config();
    const tab = context.tab();
    const wide: Shape = .indented(indent, config);
    const alias: Alias = .of(unit, node);

    if (alias.is_commented(unit)) {
        context.refused();

        return error.Unfit;
    }

    const start = try alias_start(context, &alias, indent);
    const guarded = clause.count_of(unit, alias.before) > 0;
    const trailed = clause.count_of(unit, alias.after) > 0;
    var option: Option = .snuggled(start, tab);

    if (alias.type == null) option.bare = true;

    const where = try clause.rewrite(context, &.{
        .node = alias.before,
        .option = option,
        .shape = budgeted(context, line_last_width(start, tab), indent),
        .start = alias.start(unit),
        .terminator = "=",
    });

    const head = try context.joined(&.{ start, where });
    const typed = alias.type orelse return context.joined(&.{ head, ";" });

    const separator: []const u8 = if (guarded)
        try context.line(indent)
    else if (trailed)
        try context.line(indent.deeper(config))
    else
        " ";

    const left = try alias_left(context, &alias, try context.joined(&.{ head, separator }), indent);
    const opaque_type = unit.kind(typed) == .type_impl_trait;

    const side: assignment.Side = .{
        .kind = if (opaque_type) .bounds else .type,
        .node = typed,
        .value = if (opaque_type) bounds_opaque else 0,
    };

    const shape = if (trailed) wide else try wide.sub_width(1);
    const text = try assignment.rewrite(context, left, &side, shape, .default);

    const after = try clause.rewrite(context, &.{
        .node = alias.after,
        .option = .{ .bare = true },
        .shape = wide,
        .start = unit.offset_end(typed),
        .terminator = ";",
    });

    return context.joined(&.{ text, after, ";" });
}

fn alias_start(
    context: *const Context,
    alias: *const Alias,
    indent: Indent,
) Failure![]const u8 {
    assert(indent.valid());

    const unit = context.unit;
    const wide: Shape = .indented(indent, context.config());
    var out = context.builder();

    try out.push(try visibility(context, alias.node));

    try out.push_all(&.{ defaultness_of(unit, alias.node), "type " });

    if (alias.generics) |generics| {
        const shape = try (try wide.offset_left(out.length)).sub_width(2);

        try out.push(try generics_rewrite(context, unit.text(alias.name), generics, shape));
    } else {
        try out.push(unit.text(alias.name));
    }

    if (bounds.has_bounds(unit, alias.node)) {
        const shape = try wide.offset_left(out.length + 2);

        try out.push_all(&.{ ": ", try bounds.rewrite(context, alias.node, shape, true) });
    }

    return out.done();
}

fn block_rewrite(context: *const Context, node: u32, indent: Indent) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(indent.valid());

    const held: Block = .of(context.unit, node);
    const visible = try visibility(context, node);
    const used = indent.block + @as(u32, @intCast(visible.len));
    const shape: Shape = .legacy(context.budget(used), indent.block_only());
    const text = try block.rewrite(context, &held, shape, true);

    return context.kept(
        try context.joined(&.{ visible, "const ", text }),
        context.unit.range(node),
    );
}

fn constant_rewrite(context: *const Context, node: u32, indent: Indent) Failure![]const u8 {
    assert(indent.valid());

    const unit = context.unit;
    const config = context.config();
    if (clause.count_of(unit, unit.child_of(node, .where_clause)) > 0) return error.Unfit;

    const equal = unit.token_in(node, .equal);
    const value = if (equal == null) null else unit.part_last(node);
    const typed = type_of(unit, node);
    const named = unit.child_of(node, .generics) orelse unit.child_of(node, .ident).?;

    if (unit.comment_in(.{ .end = unit.offset_start(typed), .start = unit.offset_end(named) })) {
        context.refused();

        return error.Unfit;
    }

    const start = try constant_start(context, .{ .node = node, .typed = typed }, indent);
    const flat = indent.block_only();
    const wide: Shape = .indented(flat, config);
    const used = line_last_width(start, context.tab());
    const nested = indent.deeper(config);
    const shape = try wide.offset_left(used + 3);
    const attempt: Attempt = try .of(&context.type_of(typed, shape));

    const left = if (attempt.text) |text|
        try context.joined(&.{ start, " ", text })
    else
        try context.joined(&.{
            start,
            try context.line(nested),
            try context.type_of(typed, .indented(nested, config)),
        });

    const held = value orelse return context.joined(&.{ left, ";" });

    const text = try assignment.with_comments(
        context,
        try context.joined(&.{ left, " =" }),
        &.{ .node = held },
        .legacy(context.budget(indent.block + 1), flat),
        .default,
        .{
            .extends = true,
            .range = .{ .end = unit.outer_start(held), .start = unit.end_of(equal.?) },
        },
    );

    const kept = context.kept(text, unit.range(node));
    if (std.mem.endsWith(u8, kept, ";")) return kept;

    return context.joined(&.{ kept, ";" });
}

fn constant_start(
    context: *const Context,
    options: struct { node: u32, typed: u32 },
    indent: Indent,
) Failure![]const u8 {
    assert(options.node < context.unit.nodes.len);
    assert(options.typed < context.unit.nodes.len);
    assert(indent.valid());

    const unit = context.unit;
    const name = unit.child_of(options.node, .ident).?;
    const constant = unit.token_in(options.node, .const_keyword) != null;
    const mutable = unit.token_in(options.node, .mut_keyword) != null;
    var generics: []const u8 = "";

    if (constant) {
        const attempt: Attempt = try .of(&generics_header(context, &.{
            .brace = .none,
            .clause = null,
            .node = unit.child_of(options.node, .generics),
            .offset = indent,
            .range = .{ .end = unit.offset_start(options.typed), .start = unit.offset_end(name) },
            .width = indent.block,
        }));

        generics = attempt.text orelse "";
    }

    return context.joined(&.{
        try visibility(context, options.node),
        defaultness_of(unit, options.node),
        safety_of(unit, options.node),
        if (constant) "const " else "static ",
        if (mutable) "mut " else "",
        unit.text(name),
        generics,
        ":",
    });
}

fn defaultness_of(unit: *const Unit, node: u32) []const u8 {
    assert(node < unit.nodes.len);

    if (has_qualifier(unit, node, "default")) return "default ";
    if (has_qualifier(unit, node, "final")) return "final ";
    return "";
}

fn foreign_function(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .foreign_item_fn);
    assert(shape.valid());

    const unit = context.unit;
    const held: Shape = .indented(shape.indent, context.config());

    const body = unit.child_of(node, .block) orelse {
        return context.ask(.signature, node, held, .none);
    };

    const inner = try context.attempt(
        .block,
        body,
        .{ .indent = shape.indent, .offset = 0, .width = 0 },
        .{ .value = 1 },
    );

    const text = try context.ask(.signature, node, held, .none);
    if (std.mem.endsWith(u8, text, "{}")) return text;

    return context.joined(&.{ text, inner.text orelse try context.verbatim(unit.range(body)) });
}

fn foreign_macro(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .foreign_item_macro);
    assert(shape.valid());

    const unit = context.unit;
    const held = unit.child_of(node, .macro).?;
    const text = try context.ask(.macro, held, shape, .{ .value = 0 });
    const braces = unit.raw[unit.last(held)] == .brace_close;
    const ended = braces or std.mem.endsWith(u8, text, ";");

    return if (ended) text else context.joined(&.{ text, ";" });
}

fn foreign_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;

    const text = switch (unit.kind(node)) {
        .foreign_item_fn => try foreign_function(context, node, shape),
        .foreign_item_macro => try foreign_macro(context, node, shape),
        .foreign_item_static => try foreign_static(context, node, shape),
        .foreign_item_type => try alias_rewrite(context, node, shape.indent),
        else => return error.Unfit,
    };

    return attached(context, node, text, shape, false);
}

fn foreign_static(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .foreign_item_static);
    assert(shape.valid());

    const unit = context.unit;
    if (unit.token_in(node, .equal) != null) return error.Unfit;

    const name = unit.child_of(node, .ident).?;
    const mutable = unit.token_in(node, .mut_keyword) != null;

    const left = try context.joined(&.{
        try visibility(context, node),
        safety_of(unit, node),
        "static ",
        if (mutable) "mut " else "",
        unit.text(name),
        ":",
    });

    const side: assignment.Side = .{ .kind = .type, .node = type_of(unit, node) };
    const text = try assignment.rewrite(context, left, &side, try shape.sub_width(1), .default);

    return context.joined(&.{ text, ";" });
}

fn has_qualifier(unit: *const Unit, node: u32, word: []const u8) bool {
    assert(node < unit.nodes.len);
    assert(word.len > 0);

    const first = qualifiers_first(unit, node);
    const end = unit.first(unit.child_of(node, .ident).?);

    assert(first <= end);

    return for (first..end) |at| {
        if (std.mem.eql(u8, unit.token_text(@intCast(at)), word)) break true;
    } else false;
}

pub fn opaque_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const text = try bounds.rewrite(context, node, try shape.offset_left(5), true);

    return context.joined(&.{ "impl ", text });
}

pub fn rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const indent = shape.indent;
    const range = unit.range(node);

    return switch (unit.kind(node)) {
        .local => local.rewrite(context, node, shape),
        .foreign_item_fn,
        .foreign_item_macro,
        .foreign_item_static,
        .foreign_item_type,
        => foreign_rewrite(context, node, shape),
        .impl_item_const, .item_const, .item_static, .trait_item_const => {
            if (unit.child_of(node, .block) != null) return block_rewrite(context, node, indent);

            return constant_rewrite(context, node, indent);
        },
        .impl_item_type, .item_type, .trait_item_type => {
            return context.kept(try alias_rewrite(context, node, indent), range);
        },
        .item_enum => structure.enum_rewrite(context, node, indent),
        .item_extern_crate => group.extern_crate_rewrite(context, node, shape),
        .item_impl => implementation.rewrite(context, node, indent),
        .item_mod => group.module_rewrite(context, node, shape),
        .item_struct, .item_union => structure.rewrite(context, node, indent),
        .item_trait => implementation.trait_rewrite(context, node, indent),
        .item_trait_alias => implementation.alias_rewrite(context, node, shape),
        else => error.Unfit,
    };
}

fn safety_of(unit: *const Unit, node: u32) []const u8 {
    assert(node < unit.nodes.len);

    if (has_qualifier(unit, node, "unsafe")) return "unsafe ";
    if (has_qualifier(unit, node, "safe")) return "safe ";
    return "";
}

fn type_of(unit: *const Unit, node: u32) u32 {
    assert(node < unit.nodes.len);

    var parts = unit.parts(node);

    const held = for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break null;
        if (unit.kind(part).is_type()) break part;
    } else null;

    return held.?;
}

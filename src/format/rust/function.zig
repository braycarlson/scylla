const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Block = @import("block.zig").Block;
const Builder = @import("text.zig").Builder;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Indent = @import("shape.zig").Indent;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Tactic = @import("list.zig").Tactic;
const Unit = @import("unit.zig").Unit;
const abi_text = @import("types.zig").abi_text;
const clause = @import("clause.zig");
const contains = @import("text.zig").contains;
const gaps_fill = @import("list.zig").gaps_fill;
const generics_rewrite = @import("header.zig").generics_rewrite;
const is_single_line = @import("text.zig").is_single_line;
const line_first_width = @import("text.zig").line_first_width;
const line_last = @import("text.zig").line_last;
const line_last_has_comment = @import("text.zig").line_last_has_comment;
const line_last_width = @import("text.zig").line_last_width;
const line_last_width_used = @import("text.zig").line_last_width_used;
const output_rewrite = @import("types.zig").output_rewrite;
const separator_comma = @import("list.zig").separator_comma;
const starts_with_newline = @import("text.zig").starts_with_newline;
const tactic_of = @import("list.zig").tactic_of;
const trim = @import("text.zig").trim;
const visibility = @import("header.zig").visibility;
const Brace = enum { next_line, none, same_line };

const Budgets = struct {
    many: u32,
    single: u32,
};

const Parts = struct {
    body: ?u32,
    close: u32,
    end: u32,
    generics: ?u32,
    keyword: u32,
    name: u32,
    node: u32,
    open: u32,
    output: ?u32,
    signature: u32,
    where: ?u32,

    fn of(unit: *const Unit, node: u32) Parts {
        assert(node < unit.nodes.len);

        const signature = unit.child_of(node, .signature).?;
        const body = unit.child_of(node, .block);
        const close = unit.token_in(signature, .paren_close).?;
        const after = unit.next(close);
        const typed = after <= unit.last(signature) and unit.raw[after] == .r_arrow;
        var output: ?u32 = null;

        if (typed) {
            var parts = unit.parts(signature);

            output = for (0..unit.nodes.len) |_| {
                const part = parts.next() orelse break null;
                if (unit.first(part) > close) break part;
            } else null;
        }

        return .{
            .body = body,
            .close = close,
            .end = if (body) |held| unit.offset_start(held) else unit.offset_of(unit.last(node)),
            .generics = unit.child_of(signature, .generics),
            .keyword = unit.token_in(signature, .fn_keyword).?,
            .name = unit.child_of(signature, .ident).?,
            .node = node,
            .open = unit.token_in(signature, .paren_open).?,
            .output = output,
            .signature = signature,
            .where = unit.child_of(signature, .where_clause),
        };
    }

    fn variadic(parts: *const Parts, unit: *const Unit) bool {
        const before = unit.previous(parts.close).?;
        const comma = unit.raw[before] == .comma;
        const last = if (comma) unit.previous(before).? else before;

        assert(last >= parts.open);

        return unit.raw[last] == .dot_dot_dot;
    }
};

const Writer = struct {
    brace: Brace,
    context: *const Context,
    empty: bool,
    forced: bool,
    indent: Indent,
    out: Builder,
    parts: *const Parts,
    text: []const u8,
    wide: bool,

    fn comments_push(writer: *Writer) Failure!void {
        const context = writer.context;
        const parts = writer.parts;
        const unit = context.unit;
        const output = parts.output orelse return;
        if (clause.count_of(unit, parts.where) > 0) return;

        const start = unit.offset_end(output);
        const source = unit.slice(.{ .end = @max(start, parts.end), .start = start });
        const text = trim(source);
        if (text.len == 0) return;

        const breaks = starts_with_newline(std.mem.trimStart(u8, source, " "));
        const indent = if (breaks) Indent.empty else writer.indent;

        try writer.out.push_byte(if (breaks) '\n' else ' ');
        try writer.out.push(try context.copied(text, indent));

        if (source[source.len - 1] == '\n') writer.forced = true;
    }

    fn list_push(writer: *Writer, budget: u32, output: []const u8) Failure!bool {
        assert(output.len <= std.math.maxInt(u32));

        const context = writer.context;
        const text = writer.text;

        writer.wide = !writer.empty and (!is_single_line(text) or text.len > budget);

        assert(writer.out.length > 0);

        if (writer.wide) {
            const nested = writer.indent.deeper(context.config());

            try writer.out.push_line(context.config(), nested);
            try writer.out.push(text);
            try writer.out.push_line(context.config(), writer.indent);
            try writer.out.push_byte(')');

            return false;
        }

        try writer.out.push(text);

        const done = writer.out.done();

        const used = line_last_width_used(done, .{
            .offset = writer.indent.width(),
            .tab_spaces = context.tab(),
        });

        const width = used + line_first_width(output) + 1;

        if (contains(&.{ .needle = "//", .text = line_last(text) })) {
            try writer.out.push_line(context.config(), writer.indent);
            try writer.out.push_byte(')');

            return true;
        }

        try writer.out.push_byte(')');

        const over = writer.empty and width > context.config().width_max;

        if (over) try writer.out.push_line(context.config(), writer.indent);

        return over;
    }

    fn output_nests(writer: *const Writer, output: []const u8) bool {
        assert(output.len <= std.math.maxInt(u32));

        const context = writer.context;
        const done = writer.out.done();
        const single = is_single_line(done) and is_single_line(output);
        if (writer.wide) return false;
        if (writer.empty) return false;
        if (contains(&.{ .needle = "//", .text = line_last(writer.text) })) return false;
        if (!single) return true;

        const bare = clause.count_of(context.unit, writer.parts.where) == 0;
        const extra: u32 = if (bare) 3 else 1;
        const width = done.len + writer.indent.width() + output.len + extra;

        return width > context.config().width_max;
    }

    fn output_push(writer: *Writer, output: []const u8, over: bool) Failure!void {
        assert(output.len <= std.math.maxInt(u32));

        const context = writer.context;
        const config = context.config();
        const node = writer.parts.output orelse return;
        const many = !is_single_line(output);
        const nested = writer.output_nests(output);

        assert(output.len > 0);

        var shape: Shape = .indented(writer.indent, config);

        if (nested) {
            if (writer.text.len == 0) {
                writer.forced = true;
                shape = shape.offset_left_fit(4) orelse shape;
            }

            try writer.out.push_line(config, shape.indent);
        } else {
            const spaced = writer.text.len > 0 or !over;
            if (spaced) try writer.out.push_byte(' ');

            const width = line_last_width(writer.out.done(), context.tab());

            shape = shape.offset_left_fit(width) orelse shape;
        }

        const again = many or nested;

        try writer.out.push(if (again) try output_rewrite(context, node, shape) else output);
    }

    fn where_push(writer: *Writer, output: []const u8, shape: Shape) Failure!void {
        const context = writer.context;
        const parts = writer.parts;
        const unit = context.unit;
        const spaced = writer.wide and output.len == 0;
        const start = if (parts.output) |held| unit.offset_end(held) else unit.end_of(parts.close);

        assert(shape.valid());

        const text = try clause.rewrite(context, &.{
            .end = parts.end,
            .node = parts.where,
            .option = .{
                .bare = writer.brace == .none,
                .space = if (spaced) .space else .newline,
            },
            .shape = .indented(writer.indent, context.config()),
            .start = start,
            .terminator = "{",
        });

        const bare = text.len == 0 and parts.output == null;

        if (bare) {
            const width = line_last_width(writer.out.done(), context.tab());
            const range: Range = .{ .end = @max(start, parts.end), .start = start };
            const attempt: Attempt = try .of(&context.recovered(range, shape, width));
            const missing = attempt.text orelse "";

            if (missing.len > 0) {
                try writer.out.push(missing);
                writer.forced = true;
            }
        }

        try writer.out.push(text);

        if (line_last_has_comment(writer.out.done())) writer.forced = true;
    }
};

fn budgets_of(
    context: *const Context,
    indent: Indent,
    options: *const struct { output: []const u8, text: []const u8 },
    brace: Brace,
) Budgets {
    assert(indent.valid());
    assert(options.output.len <= std.math.maxInt(u32));
    assert(options.text.len > 0);

    const nested = indent.deeper(context.config()).width();
    const many = context.budget(nested + 1);
    const single = is_single_line(options.text) and is_single_line(options.output);
    if (!single) return .{ .many = many, .single = 0 };

    const overhead: u32 = if (options.output.len == 0) 2 else 3;

    const closing: u32 = switch (brace) {
        .next_line => 0,
        .none => 1,
        .same_line => 2,
    };

    const taken: u32 = @intCast(options.text.len + options.output.len);
    const used = indent.width() + taken + overhead + closing;

    return .{ .many = many, .single = context.budget(used) };
}

fn is_hollow(context: *const Context, parts: *const Parts) bool {
    const unit = context.unit;
    const body = parts.body orelse return false;
    const block: Block = .{ .node = body };

    assert(unit.kind(body) == .block);

    if (block.has_statements(unit)) return false;
    if (block.has_comment(unit)) return false;

    var attributes = unit.attributes_inner(unit.first(body) + 1);

    return attributes.next() == null;
}

fn parameters_fill(context: *const Context, parts: *const Parts, shape: Shape) Failure!void {
    assert(shape.valid());

    const unit = context.unit;
    var held = unit.parts(parts.signature);
    var pending = false;

    for (0..unit.nodes.len) |_| {
        const part = held.next() orelse break;
        if (unit.first(part) < parts.open) continue;
        if (unit.first(part) > parts.close) break;

        const range: Range = .{ .end = unit.offset_end(part), .start = unit.outer_start(part) };

        const attempt = context.attempt(.parameter, part, shape, .none) catch |failure| {
            switch (failure) {
                error.Exhausted => return error.Exhausted,
                error.Pending => pending = true,
            }

            continue;
        };

        try context.items_push(.{
            .range = range,
            .text = attempt.text orelse try context.verbatim(range),
        });
    }

    if (pending) return error.Pending;
}

fn parameters_rewrite(
    context: *const Context,
    parts: *const Parts,
    budgets: Budgets,
    indent: Indent,
) Failure![]const u8 {
    assert(budgets.many <= context.config().width_max);
    assert(indent.valid());

    const unit = context.unit;
    const mark = context.items_mark();
    const nested = indent.deeper(context.config());
    const range: Range = .{ .end = unit.end_of(parts.close), .start = unit.end_of(parts.open) };

    try parameters_fill(context, parts, .legacy(budgets.many, nested));

    const items = context.items_from(mark);

    if (items.len == 0) {
        return trim(try context.verbatim(.{ .end = range.end - 1, .start = range.start }));
    }

    try gaps_fill(items, &.{
        .arena = &context.engine.arena,
        .end = range.end,
        .source = unit.source,
        .start = range.start,
        .terminator = ")",
    });

    const tactic: Tactic = tactic_of(items, .horizontal_vertical, .{
        .separator_width = separator_comma,
        .width = budgets.single,
    });

    const horizontal = tactic == .horizontal;

    return context.listed(items, &.{
        .ends_with_newline = !horizontal,
        .preserves_newline = true,
        .shape = .legacy(if (horizontal) budgets.single else budgets.many, nested),
        .tactic = tactic,
        .trailing = if (parts.variadic(unit)) .never else .vertical,
    });
}

fn qualifiers_push(context: *const Context, out: *Builder, parts: *const Parts) Failure!void {
    const unit = context.unit;
    const abi = unit.child_of(parts.signature, .abi);

    try out.push(try visibility(context, parts.node));

    const restricted = unit.child_of(parts.node, .vis_restricted);
    const first = unit.code_first(parts.node);

    const start = if (restricted) |held|
        unit.last(held) + 1
    else if (unit.raw[first] == .pub_keyword)
        first + 1
    else
        first;

    assert(start <= parts.keyword);

    for (start..parts.keyword) |at| {
        const position: u32 = @intCast(at);
        if (unit.is_comment(position)) continue;

        if (abi) |held| {
            const inside = position >= unit.first(held) and position <= unit.last(held);
            if (position == unit.first(held)) try out.push(try abi_text(context, held));
            if (inside) continue;
        }

        try out.push(unit.token_text(position));
        try out.push_byte(' ');
    }

    try out.push("fn ");
}

pub fn rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const parts: Parts = .of(unit, node);
    const indent = shape.indent;

    const brace: Brace = if (parts.body == null)
        .none
    else if (clause.count_of(unit, parts.where) > 0)
        .next_line
    else
        .same_line;

    var writer: Writer = .{
        .brace = brace,
        .context = context,
        .empty = unit.next(parts.open) == parts.close,
        .forced = false,
        .indent = indent,
        .out = context.builder(),
        .parts = &parts,
        .text = "",
        .wide = false,
    };

    try written(&writer);

    const start = unit.offset_start(node);
    const source = trim(unit.slice(.{ .end = parts.end, .start = start }));
    const range: Range = .{ .end = start + @as(u32, @intCast(source.len)), .start = start };
    const held = context.kept(writer.out.done(), range);
    const lined = line_last_has_comment(held);

    if (parts.body == null) {
        if (!lined) return context.joined(&.{ held, ";" });

        return context.joined(&.{ held, try context.line(indent), ";" });
    }

    const width = line_last_width(held, context.tab()) + 2;
    const breaks = brace == .next_line or writer.forced or lined or
        width > Shape.indented(indent, context.config()).width;

    const total = indent.width() + held.len + " {}".len;
    const fits = is_single_line(held) and !lined and total <= context.config().width_max;
    const hollow = fits and is_hollow(context, &parts);
    if (hollow) return context.joined(&.{ held, " {}" });

    return context.joined(&.{ held, if (breaks) try context.line(indent) else " " });
}

fn written(writer: *Writer) Failure!void {
    const context = writer.context;
    const parts = writer.parts;
    const unit = context.unit;
    const indent = writer.indent;

    assert(writer.out.length == 0);

    try qualifiers_push(context, &writer.out, parts);

    const head = writer.out.done();

    const used = line_last_width_used(head, .{
        .offset = indent.width(),
        .tab_spaces = context.tab(),
    });

    const overhead: u32 = if (writer.brace == .same_line) 4 else 2;

    const shape: Shape = .{
        .indent = indent,
        .offset = used,
        .width = context.budget(used + overhead),
    };

    const name = unit.text(parts.name);
    const generics = try generics_rewrite(context, name, parts.generics, shape);

    try writer.out.push(generics);

    const output = try output_rewrite(context, parts.output, .indented(indent, context.config()));

    const budgets = budgets_of(
        context,
        indent,
        &.{ .output = output, .text = writer.out.done() },
        writer.brace,
    );

    try writer.out.push_byte('(');

    writer.text = try parameters_rewrite(context, parts, budgets, indent);

    const over = try writer.list_push(budgets.single, output);

    try writer.output_push(output, over);
    try writer.comments_push();
    try writer.where_push(output, shape);
}

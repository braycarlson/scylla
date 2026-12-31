const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Builder = @import("text.zig").Builder;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Item = @import("list.zig").Item;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Tactic = @import("list.zig").Tactic;
const Unit = @import("unit.zig").Unit;
const bounds = @import("bounds.zig");
const call = @import("call.zig");
const extra_offset = @import("text.zig").extra_offset;
const gaps_fill = @import("list.zig").gaps_fill;
const is_single_line = @import("text.zig").is_single_line;
const line_first_width = @import("text.zig").line_first_width;
const line_last_width = @import("text.zig").line_last_width;
const macro = @import("macro.zig");
const overflow = @import("overflow.zig");
const pair = @import("pair.zig");
const separator_comma = @import("list.zig").separator_comma;
const tactic_of = @import("list.zig").tactic_of;
const trim = @import("text.zig").trim;
const trim_end = @import("text.zig").trim_end;
const trim_start = @import("text.zig").trim_start;
pub const Style = enum { expression, type };

const Inputs = struct {
    close: u32,
    open: u32,
    output: ?u32,
    variadic: bool,

    fn of(unit: *const Unit, options: struct { node: u32, open: u32 }) Inputs {
        assert(options.node < unit.nodes.len);
        assert(unit.raw[options.open] == .paren_open);

        var inputs: Inputs = .{
            .close = unit.token_in(options.node, .paren_close).?,
            .open = options.open,
            .output = null,
            .variadic = false,
        };

        const returns = unit.kind_at(unit.next(inputs.close)) == .r_arrow;
        var parts = unit.parts(options.node);

        for (0..unit.nodes.len) |_| {
            const part = parts.next() orelse break;

            if (unit.first(part) > inputs.close) {
                if (returns) inputs.output = part;
                break;
            }

            if (unit.kind(part) == .bare_variadic) inputs.variadic = true;
        }

        return inputs;
    }
};

const List = struct {
    inputs: *const Inputs,
    nested: Shape,
    node: u32,
    output: []const u8,
    shape: Shape,
};

const Segments = struct {
    first: u32,
    last: u32,
    node: u32,
    style: Style,
};

pub fn abi_text(context: *const Context, node: u32) Failure![]const u8 {
    const unit = context.unit;

    assert(unit.kind(node) == .abi);

    const literal = unit.part(node) orelse return "extern \"C\" ";
    const text = unit.text(literal);
    const bare = std.mem.trim(u8, text, "r#");

    assert(bare.len >= 2);

    const marked = std.mem.findAny(u8, bare[1 .. bare.len - 1], "\"\\") != null;

    return context.joined(&.{ "extern ", if (marked) text else bare, " " });
}

pub fn angles_rewrite(
    context: *const Context,
    name: []const u8,
    items: []Item,
    range: Range,
    shape: Shape,
) Failure![]const u8 {
    assert(items.len <= std.math.maxInt(u32));
    assert(shape.valid());
    assert(range.start <= range.end);

    return overflow.rewrite(context, items, &.{
        .close = ">",
        .name = name,
        .open = "<",
        .range = range,
        .shape = shape,
        .width_max = context.config().width_max,
    });
}

pub fn arguments_fill(
    context: *const Context,
    options: struct { close: u32, node: u32, open: u32 },
) Failure!void {
    assert(options.node < context.unit.nodes.len);

    const unit = context.unit;

    assert(options.open < options.close);

    var parts = unit.parts(options.node);

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        if (unit.first(part) < options.open) continue;
        if (unit.first(part) > options.close) break;

        const kind: Item.Kind = switch (unit.kind(part)) {
            .assoc_const, .assoc_type, .constraint => .generic,
            .ident, .lifetime => .capture,
            else => |held| if (held.is_type()) .type else .expression,
        };

        try context.items_push(.{
            .kind = kind,
            .node = part,
            .range = unit.range(part),
            .text = null,
            .unit = context.index,
        });
    }
}

fn array_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .type_array);
    assert(shape.valid());

    return pair.rewrite(
        context,
        &.{
            .back = true,
            .infix = "; ",
            .left = context.unit.part(node).?,
            .left_kind = .type,
            .prefix = "[",
            .right = context.unit.part_last(node).?,
            .suffix = "]",
        },
        shape,
    );
}

fn bare_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .type_bare_fn);
    assert(shape.valid());

    const unit = context.unit;
    const keyword = unit.token_in(node, .fn_keyword).?;
    var out = context.builder();

    if (unit.child_of(node, .bound_lifetimes)) |binder| {
        try out.push(try bounds.binder_rewrite(context, binder, shape));
    }

    try qualifiers_push(context, &out, .{ .keyword = keyword, .node = node });
    try out.push("fn");

    const held = try shape.offset_left(out.length);

    try out.push(
        try function_rewrite(context, .{ .node = node, .open = unit.next(keyword) }, held),
    );

    return out.done();
}

fn function_empty(
    context: *const Context,
    inputs: *const Inputs,
    options: *const struct { nested: Shape, shape: Shape },
) Failure![]const u8 {
    assert(options.shape.valid());
    assert(options.nested.valid());

    const unit = context.unit;
    if (unit.raw[unit.next(inputs.open)] == .dot_dot) return "(..)";

    const written = trim(unit.slice(.{
        .end = unit.offset_of(inputs.close),
        .start = unit.end_of(inputs.open),
    }));

    const comment = try context.copied(written, options.nested.indent);

    if (!std.mem.startsWith(u8, comment, "//")) return context.joined(&.{ "(", comment, ")" });

    return context.joined(&.{
        "(",
        try context.line(options.nested.indent),
        comment,
        try context.line(options.shape.block().indent),
        ")",
    });
}

fn function_items(
    context: *const Context,
    node: u32,
    inputs: *const Inputs,
    shape: Shape,
) Failure!void {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    var parts = unit.parts(node);
    var pending = false;

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        if (unit.first(part) < inputs.open) continue;
        if (unit.first(part) > inputs.close) break;

        const kind = unit.kind(part);
        const parameter = kind == .bare_fn_arg or kind == .bare_variadic;

        const attempt = if (parameter)
            context.attempt(.parameter, part, shape, .none)
        else
            context.attempt(.type, part, shape, .none);

        const held = attempt catch |failure| {
            switch (failure) {
                error.Exhausted => return error.Exhausted,
                error.Pending => pending = true,
            }

            continue;
        };

        const before = unit.previous(unit.first(part)).?;
        const mutable = unit.raw[before] == .mut_keyword;
        const start = if (mutable) unit.offset_of(before) else unit.outer_start(part);

        const text = if (held.text) |text|
            try context.joined(&.{ if (mutable) "mut " else "", text })
        else
            null;

        try context.items_push(.{
            .range = .{ .end = unit.offset_end(part), .start = start },
            .text = text,
        });
    }

    if (pending) return error.Pending;
}

fn function_list(context: *const Context, items: []Item, list: *const List) Failure![]const u8 {
    const unit = context.unit;
    const nested = list.nested;

    assert(items.len <= std.math.maxInt(u32));

    try gaps_fill(items, &.{
        .arena = &context.engine.arena,
        .end = unit.offset_end(list.node),
        .source = unit.source,
        .start = unit.end_of(list.inputs.open),
        .terminator = ")",
    });

    const taken: u32 = @intCast(2 + list.output.len);

    const tactic: Tactic = if (is_single_line(list.output))
        tactic_of(items, .horizontal_vertical, .{
            .separator_width = separator_comma,
            .width = list.shape.width -| taken,
        })
    else
        .vertical;

    const text = try context.listed(items, &.{
        .ends_with_newline = tactic != .horizontal,
        .preserves_newline = true,
        .shape = nested,
        .tactic = tactic,
        .trailing = if (list.inputs.variadic) .never else .vertical,
    });

    if (tactic == .horizontal) return context.joined(&.{ "(", text, ")" });

    return context.joined(&.{
        "(",
        try context.line(nested.indent),
        text,
        try context.line(list.shape.block().indent),
        ")",
    });
}

pub fn function_rewrite(
    context: *const Context,
    options: struct { node: u32, open: u32 },
    shape: Shape,
) Failure![]const u8 {
    assert(options.node < context.unit.nodes.len);
    assert(options.open < context.unit.raw.len);
    assert(shape.valid());

    const unit = context.unit;
    const config = context.config();
    const inputs: Inputs = .of(unit, .{ .node = options.node, .open = options.open });
    const nested: Shape = .indented(shape.block().indent.deeper(config), config);
    const mark = context.items_mark();
    const narrow = try shape.offset_left(4);

    const output = if (inputs.output) |held| blk: {
        const text = try context.type_of(held, narrow);

        break :blk try context.joined(&.{ " -> ", text });
    } else "";

    try function_items(context, options.node, &inputs, nested);

    const items = context.items_from(mark);

    const list = if (items.len == 0)
        try function_empty(context, &inputs, &.{ .nested = nested, .shape = shape })
    else
        try function_list(context, items, &.{
            .inputs = &inputs,
            .nested = nested,
            .node = options.node,
            .output = output,
            .shape = shape,
        });

    if (output.len == 0) return list;

    if (line_last_width(list, context.tab()) + line_first_width(output) <= shape.width) {
        return context.joined(&.{ list, output });
    }

    return context.joined(&.{ list, try context.line(nested.indent), trim_start(output) });
}

pub fn left_of(shape: Shape, used: u32) error{Unfit}!Shape {
    assert(shape.valid());

    if (shape.width < used) return error.Unfit;

    var indent = shape.indent;

    indent.alignment += used;

    const held: Shape = .legacy(shape.width - used, indent);

    assert(held.valid());

    return held;
}

fn object_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .type_trait_object);
    assert(shape.valid());

    const unit = context.unit;
    const bound = unit.child_first(node);
    const dynamic = bound == null or unit.first(node) < unit.first(bound.?);
    const held = if (dynamic) try shape.offset_left(4) else shape;
    const text = try bounds.rewrite(context, node, held, true);

    const trailed = context.flags.macro and
        unit.raw[unit.last(node)] == .plus and
        !std.mem.endsWith(u8, text, "+");

    return context.joined(&.{
        if (dynamic) "dyn " else "",
        text,
        if (trailed) "+" else "",
    });
}

pub fn output_rewrite(context: *const Context, node: ?u32, shape: Shape) Failure![]const u8 {
    assert(shape.valid());

    const held = node orelse return "";
    const text = try context.type_of(held, try shape.offset_left(3));

    return context.joined(&.{ "-> ", text });
}

fn paren_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .type_paren);
    assert(shape.valid());

    const inner = context.unit.part(node).?;

    if (shape.sub_width_fit(2)) |held| {
        const attempt: Attempt = try .of(&context.type_of(inner, held));

        if (attempt.text) |text| {
            if (is_single_line(text)) return context.joined(&.{ "(", text, ")" });
        }
    }

    const nested = shape.block_indent(context.tab()).with_width_max(context.config());
    const text = try context.type_of(inner, nested);
    const line = try context.line(nested.indent);

    return context.joined(&.{ "(", line, text, try context.line(shape.indent), ")" });
}

pub fn path_only(
    context: *const Context,
    node: u32,
    shape: Shape,
    style: Style,
) Failure![]const u8 {
    assert(shape.valid());

    const unit = context.unit;
    var out = context.builder();

    assert(unit.kind(node) == .path);

    if (unit.raw[unit.first(node)] == .colon_colon) try out.push("::");

    try segments_push(
        context,
        &out,
        &.{ .first = unit.first(node), .last = unit.last(node), .node = node, .style = style },
        shape,
    );

    return out.done();
}

pub fn path_rewrite(
    context: *const Context,
    node: u32,
    shape: Shape,
    style: Style,
) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const path = unit.child_of(node, .path).?;
    if (unit.raw[unit.code_first(node)] != .less) return path_only(context, path, shape, style);

    const self = unit.part(node).?;
    const text = try context.type_of(self, shape);
    const after = unit.next(unit.last(self));
    var out = context.builder();
    var first = unit.first(path);

    try out.push_all(&.{ "<", text });

    if (unit.raw[after] == .as_keyword) {
        const close = unit.token_in(path, .greater).?;

        try out.push(" as ");

        if (unit.raw[first] == .colon_colon) try out.push("::");

        try segments_push(
            context,
            &out,
            &.{ .first = first, .last = close, .node = path, .style = .type },
            try shape.sub_width(3),
        );

        first = close;
    }

    try out.push(">::");

    try segments_push(
        context,
        &out,
        &.{ .first = first, .last = unit.last(path), .node = path, .style = style },
        shape,
    );

    return out.done();
}

fn pointer_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .type_ptr);
    assert(shape.valid());

    const unit = context.unit;
    const mutable = unit.token_in(node, .mut_keyword) != null;
    const prefix: []const u8 = if (mutable) "*mut " else "*const ";
    const held = try shape.offset_left(@intCast(prefix.len));

    return context.joined(&.{ prefix, try context.type_of(unit.part(node).?, held) });
}

fn qualifiers_push(
    context: *const Context,
    out: *Builder,
    options: struct { keyword: u32, node: u32 },
) Failure!void {
    assert(context.unit.kind(options.node) == .type_bare_fn);
    assert(context.unit.raw[options.keyword] == .fn_keyword);

    const unit = context.unit;
    const abi = unit.child_of(options.node, .abi);
    const abi_first = if (abi) |held| unit.first(held) else options.keyword;
    const binder = unit.child_of(options.node, .bound_lifetimes);
    const first = if (binder) |held| unit.next(unit.last(held)) else unit.code_first(options.node);
    var position = first;

    for (first..options.keyword) |_| {
        if (position >= options.keyword) break;

        if (position == abi_first) {
            try out.push(try abi_text(context, abi.?));

            position = unit.next(unit.last(abi.?));
        } else {
            try out.push_all(&.{ unit.token_text(position), " " });

            position = unit.next(position);
        }
    }
}

fn reference_push(
    context: *const Context,
    out: *Builder,
    range: Range,
    text: []const u8,
    shape: Shape,
) Failure!void {
    assert(range.start <= range.end);
    assert(shape.valid());

    if (!context.unit.comment_in(range)) return out.push(text);

    const held = try context.combined(&.{
        .extends = true,
        .gap = context.unit.slice(range),
        .next = text,
        .previous = trim_end(out.done()),
        .shape = shape,
    });

    out.truncate(0);
    try out.push(held);
}

fn reference_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .type_reference);
    assert(shape.valid());

    const unit = context.unit;
    const inner = unit.part_last(node).?;
    var out = context.builder();
    var position = unit.first(node);

    try out.push("&");

    if (unit.child_of(node, .lifetime)) |lifetime| {
        const first = unit.first(lifetime);

        try reference_push(
            context,
            &out,
            .{ .end = unit.offset_of(first), .start = unit.end_of(position) },
            unit.text(lifetime),
            shape,
        );

        try out.push_byte(' ');
        position = unit.last(lifetime);
    }

    const word = unit.next(position);
    const pinned = word < unit.first(inner) and std.mem.eql(u8, unit.token_text(word), "pin");

    if (pinned) {
        const constant = unit.raw[unit.next(word)] == .const_keyword;

        try out.push(if (constant) "pin const " else "pin ");
        position = if (constant) unit.next(word) else word;
    }

    if (unit.token_in(node, .mut_keyword)) |mutable| {
        try reference_push(
            context,
            &out,
            .{ .end = unit.offset_of(mutable), .start = unit.end_of(position) },
            "mut ",
            shape,
        );

        position = mutable;
    }

    const range: Range = .{ .end = unit.offset_start(inner), .start = unit.end_of(position) };

    if (unit.comment_in(range)) {
        const text = try context.type_of(inner, shape);

        try reference_push(context, &out, range, text, shape);

        return out.done();
    }

    const used = line_last_width(out.done(), context.tab());

    try out.push(try context.type_of(inner, try left_of(shape, used)));

    return out.done();
}

pub fn rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;

    return switch (unit.kind(node)) {
        .type_array => array_rewrite(context, node, shape),
        .type_bare_fn => bare_rewrite(context, node, shape),
        .type_group => {
            if (unit.token_in(node, .unsafe_keyword) == null) return error.Unfit;

            const binder = unit.child_of(node, .generics).?;
            const held = try bounds.binder_parameters(context, binder, shape);
            const text = try context.joined(&.{ "unsafe<", held, "> " });
            const nested = try shape.offset_left(@intCast(text.len));

            return context.joined(&.{ text, try context.type_of(unit.part_last(node).?, nested) });
        },
        .type_impl_trait => {
            const text = try bounds.rewrite(context, node, shape, false);

            return context.joined(&.{ "impl", if (text.len > 0) " " else "", text });
        },
        .type_infer => if (shape.width >= 1) "_" else error.Unfit,
        .type_macro => macro.rewrite(context, unit.part(node).?, shape, .expression),
        .type_never => "!",
        .type_paren => paren_rewrite(context, node, shape),
        .type_path => path_rewrite(context, node, shape, .type),
        .type_ptr => pointer_rewrite(context, node, shape),
        .type_reference => reference_rewrite(context, node, shape),
        .type_slice => {
            if (shape.width < 4) return error.Unfit;

            const held = try (try left_of(shape, 1)).sub_width(3);

            return context.joined(&.{ "[", try context.type_of(unit.part(node).?, held), "]" });
        },
        .type_trait_object => object_rewrite(context, node, shape),
        .type_tuple => call.rewrite_tuple(context, node, shape, .type),
        else => error.Unfit,
    };
}

fn segment_rewrite(
    context: *const Context,
    node: u32,
    shape: Shape,
    style: Style,
) Failure![]const u8 {
    assert(context.unit.kind(node) == .path_segment);
    assert(shape.valid());

    const unit = context.unit;
    const ident = unit.child_first(node).?;
    const name = unit.text(ident);
    const held = try shape.offset_left(@intCast(name.len));
    if (unit.last(ident) == unit.last(node)) return name;

    const after = unit.next(unit.last(ident));
    const spelled = unit.raw[after] == .colon_colon;
    const open = if (spelled) unit.next(after) else after;

    if (unit.raw[open] == .paren_open) {
        const prefix: []const u8 = if (style == .expression) "::" else "";
        const inner = try held.offset_left(@intCast(prefix.len));

        return context.joined(&.{
            name,
            prefix,
            try function_rewrite(context, .{ .node = node, .open = open }, inner),
        });
    }

    assert(unit.raw[open] == .less);

    const mark = context.items_mark();

    try arguments_fill(context, .{ .close = unit.last(node), .node = node, .open = open });

    const items = context.items_from(mark);
    if (items.len == 0) return name;

    const text = try angles_rewrite(
        context,
        "",
        items,
        .{ .end = unit.offset_end(node), .start = unit.end_of(open) },
        held,
    );

    const separates = style == .expression or (context.flags.macro and spelled);
    const separator: []const u8 = if (separates) "::" else "";

    return context.joined(&.{ name, separator, text });
}

fn segments_push(
    context: *const Context,
    out: *Builder,
    segments: *const Segments,
    shape: Shape,
) Failure!void {
    assert(shape.valid());

    const unit = context.unit;
    const held = shape.visual_indent(0);
    var first = true;
    var parts = unit.parts(segments.node);

    for (0..unit.nodes.len) |_| {
        const part = parts.next() orelse break;
        if (unit.first(part) < segments.first) continue;
        if (unit.first(part) > segments.last) break;

        if (!first) try out.push("::");

        const inner = try held.shrink_left(extra_offset(out.done(), held));

        try out.push(try segment_rewrite(context, part, inner, segments.style));
        first = false;
    }
}

pub fn turbofish_rewrite(
    context: *const Context,
    options: struct { name: u32, node: u32, open: u32 },
    shape: Shape,
) Failure![]const u8 {
    assert(options.name < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    var out = context.builder();
    var part = unit.part_after(options.name);
    var pending = false;

    assert(unit.kind(options.node) == .expr_method_call);

    for (0..unit.nodes.len) |_| {
        const held = part orelse break;
        if (unit.first(held) > options.open) break;

        part = unit.part_after(held);

        const result = switch (unit.kind(held)) {
            .assoc_const, .assoc_type, .constraint => context.ask(.generic, held, shape, .none),
            .lifetime => unit.text(held),
            else => |kind| if (kind.is_type())
                context.type_of(held, shape)
            else
                context.expression(held, shape),
        };

        const text = result catch |failure| switch (failure) {
            error.Exhausted, error.Unfit => |other| return other,
            error.Pending => {
                pending = true;
                continue;
            },
        };

        try out.push_all(&.{ if (out.length == 0) "::<" else ", ", text });
    }

    if (pending) return error.Pending;
    if (out.length > 0) try out.push_byte('>');

    return out.done();
}

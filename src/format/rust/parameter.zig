const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Unit = @import("unit.zig").Unit;
const attributes_rewrite = @import("attribute.zig").rewrite;
const gap_of = @import("attribute.zig").gap_of;
const is_single_line = @import("text.zig").is_single_line;
const line_last_width = @import("text.zig").line_last_width;
const reference_prefix = @import("expression.zig").reference_prefix;

const Head = struct {
    attributes: []const u8,
    documented: bool,
    gap: Range,

    fn of(context: *const Context, node: u32, shape: Shape) Failure!Head {
        assert(node < context.unit.nodes.len);
        assert(shape.valid());

        const unit = context.unit;

        if (!unit.has_attributes(node)) {
            const start = unit.offset_start(node);

            return .{
                .attributes = "",
                .documented = false,
                .gap = .{ .end = start, .start = start },
            };
        }

        var attributes = unit.attributes_of(node);

        const documented = for (0..unit.raw.len) |_| {
            const attribute = attributes.next() orelse break false;
            if (attribute.doc) break true;
        } else false;

        const held: Shape = .legacy(shape.width, shape.indent);

        return .{
            .attributes = try attributes_rewrite(context, unit.attributes_of(node), node, held),
            .documented = documented,
            .gap = gap_of(unit, node),
        };
    }

    fn combined(
        head: *const Head,
        context: *const Context,
        options: *const struct { before: []const u8, text: []const u8 },
        shape: Shape,
    ) Failure![]const u8 {
        assert(shape.valid());

        if (options.before.len == 0) return options.text;

        return context.combined(&.{
            .extends = is_single_line(head.attributes) and !head.documented,
            .gap = context.unit.slice(head.gap),
            .next = options.text,
            .previous = options.before,
            .shape = shape,
        });
    }
};

const Named = struct {
    name: []const u8,
    name_end: u32,
    type: u32,
};

fn argument_rewrite(
    context: *const Context,
    node: u32,
    head: *const Head,
    shape: Shape,
) Failure![]const u8 {
    assert(context.unit.kind(node) == .bare_fn_arg);
    assert(shape.valid());

    const unit = context.unit;
    const name = unit.part(node).?;
    const inner = unit.part_last(node).?;

    if (name == inner) {
        const text = try context.type_of(inner, shape);
        const held = try prefixed(context, .{ .node = node, .target = name }, text, shape);

        return head.combined(context, &.{ .before = head.attributes, .text = held }, shape);
    }

    const held = try prefixed(context, .{ .node = node, .target = name }, unit.text(name), shape);

    if (unit.raw[unit.first(name)] == .self_lower) {
        const text = try context.type_of(inner, .legacy(context.config().width_max, .empty));
        const receiver = try context.joined(&.{ held, ": ", text });

        return head.combined(context, &.{ .before = head.attributes, .text = receiver }, shape);
    }

    return named_rewrite(
        context,
        head,
        &.{ .name = held, .name_end = unit.offset_end(name), .type = inner },
        shape,
    );
}

fn comments_of(
    context: *const Context,
    named: *const Named,
    shape: Shape,
) Failure![2][]const u8 {
    assert(shape.valid());

    const unit = context.unit;
    const range: Range = .{ .end = unit.offset_start(named.type), .start = named.name_end };
    if (!unit.comment_in(range)) return .{ "", "" };

    const colon = unit.previous(unit.code_first(named.type)).?;

    assert(unit.raw[colon] == .colon);

    const before: Attempt = try .of(&context.missing(
        .{ .end = unit.offset_of(colon), .start = range.start },
        shape,
    ));

    const after: Attempt = try .of(&context.missing(
        .{ .end = range.end, .start = unit.end_of(colon) },
        shape,
    ));

    const first = before.text orelse "";
    const second = after.text orelse "";

    return .{
        if (first.len == 0) "" else try context.joined(&.{ " ", first }),
        if (second.len == 0) "" else try context.joined(&.{ second, " " }),
    };
}

fn named_rewrite(
    context: *const Context,
    head: *const Head,
    named: *const Named,
    shape: Shape,
) Failure![]const u8 {
    assert(shape.valid());

    const comments = try comments_of(context, named, shape);

    const start = try head.combined(
        context,
        &.{ .before = head.attributes, .text = named.name },
        shape,
    );

    const text = try context.joined(&.{ start, comments[0], ": ", comments[1] });
    const attempt = try type_attempt(context, text, named.type, shape);

    if (attempt.text) |held| return context.joined(&.{ text, held });
    if (line_last_width(text, context.tab()) > shape.width) return error.Unfit;

    const before = if (head.attributes.len == 0)
        ""
    else
        try context.joined(&.{ head.attributes, try context.line(shape.indent) });

    const again = try head.combined(context, &.{ .before = before, .text = named.name }, shape);
    const other = try context.joined(&.{ again, comments[0], ": ", comments[1] });
    const moved = try type_attempt(context, other, named.type, shape);

    return context.joined(&.{ other, moved.text orelse return error.Unfit });
}

fn prefixed(
    context: *const Context,
    options: struct { node: u32, target: u32 },
    text: []const u8,
    shape: Shape,
) Failure![]const u8 {
    assert(options.target < context.unit.nodes.len);
    assert(text.len <= std.math.maxInt(u32));
    assert(shape.valid());

    const unit = context.unit;
    const last = unit.first(options.target);
    var out = context.builder();

    assert(unit.parent(options.target) == options.node);

    for (unit.code_first(options.node)..last) |at| {
        const position: u32 = @intCast(at);
        if (unit.is_comment(position)) continue;

        if (unit.raw[position] == .mut_keyword) return context.combined(&.{
            .extends = true,
            .gap = unit.slice(.{ .end = unit.offset_of(last), .start = unit.end_of(position) }),
            .next = text,
            .previous = "mut",
            .shape = shape,
        });

        try out.push(unit.token_text(position));
    }

    if (out.length == 0) return text;

    try out.push(text);

    return out.done();
}

fn receiver_rewrite(context: *const Context, node: u32) Failure![]const u8 {
    assert(context.unit.kind(node) == .receiver);

    const unit = context.unit;
    const inner = unit.part(node).?;
    const mutable = unit.token_in(node, .mut_keyword) != null;
    const prefix: []const u8 = if (mutable) "mut " else "";

    assert(unit.kind(node) == .receiver);

    if (unit.token_in(node, .colon) != null) {
        const wide: Shape = .legacy(context.config().width_max, .empty);
        const text = try context.type_of(unit.part_last(node).?, wide);

        return context.joined(&.{ prefix, "self: ", text });
    }

    if (unit.kind(inner) != .type_reference) return context.joined(&.{ prefix, "self" });

    const lifetime = unit.child_of(inner, .lifetime);

    return context.joined(&.{
        "&",
        if (lifetime) |held| unit.text(held) else "",
        if (lifetime == null) "" else " ",
        reference_prefix(unit, inner)[1..],
        "self",
    });
}

pub fn rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;
    const kind = unit.kind(node);
    const head: Head = try .of(context, node, shape);
    const held: Shape = .legacy(shape.width, shape.indent);

    switch (kind) {
        .receiver => {
            const text = try receiver_rewrite(context, node);

            return head.combined(context, &.{ .before = head.attributes, .text = text }, shape);
        },
        .bare_variadic, .variadic => {
            const text = try variadic_rewrite(context, node, held);

            return head.combined(context, &.{ .before = head.attributes, .text = text }, shape);
        },
        .pat_type => {
            const pattern = unit.part(node).?;
            const inner = unit.part_last(node).?;

            return named_rewrite(
                context,
                &head,
                &.{
                    .name = try context.pattern(pattern, held),
                    .name_end = unit.offset_end(pattern),
                    .type = inner,
                },
                shape,
            );
        },
        .bare_fn_arg => return argument_rewrite(context, node, &head, shape),
        else => {
            const text = if (kind.is_type())
                try context.type_of(node, shape)
            else
                try context.pattern(node, held);

            return head.combined(context, &.{ .before = head.attributes, .text = text }, shape);
        },
    }
}

fn type_attempt(
    context: *const Context,
    text: []const u8,
    node: u32,
    shape: Shape,
) error{ Exhausted, Pending }!Attempt {
    assert(text.len <= std.math.maxInt(u32));
    assert(shape.valid());

    const taken = line_last_width(text, context.tab());
    if (shape.width < taken) return .{ .text = null };

    return .of(&context.type_of(node, .legacy(shape.width - taken, shape.indent)));
}

fn variadic_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit: *const Unit = context.unit;
    const name = unit.part(node) orelse return "...";

    const text = if (unit.kind(name) == .ident)
        try prefixed(context, .{ .node = node, .target = name }, unit.text(name), shape)
    else
        try context.pattern(name, shape);

    return context.joined(&.{ text, ": ..." });
}

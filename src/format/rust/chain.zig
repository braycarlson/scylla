const std = @import("std");
const assert = std.debug.assert;
const Attempt = @import("engine.zig").Attempt;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const Slices = @import("classes.zig").Slices;
const Unit = @import("unit.zig").Unit;
const call = @import("call.zig");
const is_blank = @import("text.zig").is_blank;
const is_single_line = @import("text.zig").is_single_line;
const line_first_width = @import("text.zig").line_first_width;
const line_last_extendable = @import("text.zig").line_last_extendable;
const line_last_width = @import("text.zig").line_last_width;
const newline_count = @import("text.zig").newline_count;
const predicate = @import("predicate.zig");
const trim = @import("text.zig").trim;
const types = @import("types.zig");
const width_of = @import("text.zig").width_of;

pub const Link = struct {
    comment: []const u8 = "",
    kind: Link.Kind,
    node: u32 = 0,
    range: Range,
    text: []const u8 = "",
    tries: u32 = 0,

    pub const Kind = enum { comment_below, comment_beside, parent, parent_dotted, suffix };

    fn is_comment(link: *const Link) bool {
        return link.kind == .comment_below or link.kind == .comment_beside;
    }

    fn rewrite(link: *const Link, context: *const Context, shape: Shape) Failure![]const u8 {
        assert(shape.valid());

        const inner = try shape.sub_width(link.tries);

        const text = switch (link.kind) {
            .comment_below, .comment_beside => return context.commenter().rewritten(
                link.comment,
                &.{ .doc = false, .indent = inner.indent },
            ),
            .parent => try context.expression(link.node, inner),
            .parent_dotted => blk: {
                const held = try (try inner.sub_width(1)).offset_left(1);
                const parent = try context.expression(link.node, held);

                break :blk try context.joined(&.{ "(", parent, ")" });
            },
            .suffix => try suffix_rewrite(context, link.node, inner),
        };

        if (link.tries == 0) return text;

        var out = context.builder();

        try out.push(text);
        try out.push_repeated('?', link.tries);

        return out.done();
    }
};

const Chain = struct {
    child_count: u32,
    context: *const Context,
    links: []Link,
    root: []const u8,
    single: bool,

    fn children_rewrite(chain: *Chain, shape: Shape) Failure!void {
        assert(chain.links.len > 0);
        assert(shape.valid());

        var pending = false;

        for (chain.links[0 .. chain.links.len - 1]) |*link| {
            link.text = link.rewrite(chain.context, shape) catch |failure| switch (failure) {
                error.Exhausted, error.Unfit => |other| return other,
                error.Pending => {
                    pending = true;
                    continue;
                },
            };
        }

        if (pending) return error.Pending;
    }

    fn is_flat(chain: *const Chain) bool {
        if (!is_single_line(chain.root)) return false;

        return for (chain.links, 1..) |*link, count| {
            if (link.is_comment()) break false;
            if (count == chain.links.len) continue;
            if (!is_single_line(link.text)) break false;
        } else true;
    }

    fn joined(chain: *const Chain, shape: Shape) Failure![]const u8 {
        assert(shape.valid());

        const context = chain.context;
        const refused = context.flags.one_line_chain and !chain.single;
        if (refused) return error.Unfit;

        const connector = if (chain.single) "" else try context.line(shape.indent);
        var out = context.builder();

        try out.push(chain.root);

        for (chain.links) |*link| {
            try out.push(if (link.kind == .comment_beside) " " else connector);
            try out.push(link.text);
        }

        return out.done();
    }

    fn rewrite_last(
        chain: *Chain,
        options: *const struct { child: Shape, shape: Shape },
    ) Failure!void {
        assert(options.shape.valid());
        assert(options.child.valid());

        const context = chain.context;
        const config = context.config();
        const last = &chain.links[chain.links.len - 1];
        const extends = line_last_extendable(chain.root);
        const taken = chain.width_taken(extends) + last.tries;
        const chain_width = if (chain.child_count == 1) options.shape.width else config.chain_width;
        const budget = @min(options.shape.width, chain_width) -| taken;
        const flat = chain.is_flat() and budget > 0;
        const overhead = options.shape.overhead(config) + last.tries;

        const held = if (flat)
            try options.shape.sub_width(last.tries)
        else if (extends)
            try options.child.sub_width(last.tries)
        else
            try options.child.sub_width(overhead);

        const joins = flat or extends;
        const single = if (joins) held.offset_left_fit(taken) else null;

        const found: Attempt = if (single) |line|
            try chain.rewrite_single(last, line, .{
                .budget = budget,
                .child = options.child,
                .flat = flat,
                .overhead = overhead,
            })
        else
            .{ .text = null };

        const text = try last.rewrite(context, held);

        last.text = found.text orelse text;
    }

    fn rewrite_single(
        chain: *Chain,
        last: *const Link,
        shape: Shape,
        limits: Limits,
    ) Failure!Attempt {
        assert(limits.child.valid());
        assert(shape.valid());

        const context = chain.context;
        const attempt: Attempt = try .of(&last.rewrite(context, shape));
        const text = attempt.text orelse return attempt;
        const count = line_count(text);
        const fits = line_first_width(text) <= limits.budget;
        const tall = fits and count >= 5;

        if (tall) {
            chain.single = limits.flat;

            return attempt;
        }

        const below = try limits.child.sub_width(limits.overhead);
        const other: Attempt = try .of(&last.rewrite(context, below));

        if (other.text) |held| {
            if (!fits) return other;
            if (line_count(held) < count) return other;
        }

        chain.single = fits and limits.flat;

        return attempt;
    }

    fn root_rewrite(chain: *Chain, parent: *const Link, shape: Shape) Failure!bool {
        assert(shape.valid());

        const context = chain.context;
        const tab = context.tab();
        var out = context.builder();

        try out.push(try parent.rewrite(context, shape));

        var block = predicate.is_block_like(context.unit, out.done(), .{
            .node = parent.node,
            .tab_spaces = tab,
        });

        for (0..chain.links.len) |_| {
            if (out.length > tab -| shape.offset) break;
            if (!is_single_line(out.done())) break;

            const link = &chain.links[0];
            if (link.is_comment()) break;

            const inner = try shape.offset_left(out.length);
            const attempt: Attempt = try .of(&link.rewrite(context, inner));

            try out.push(attempt.text orelse break);

            block = line_last_extendable(out.done());
            chain.links = chain.links[1..];
        }

        chain.root = out.done();

        return block;
    }

    fn width_taken(chain: *const Chain, extends: bool) u32 {
        assert(chain.links.len > 0);

        if (extends) return line_last_width(chain.root, chain.context.tab());

        var width: u64 = width_of(chain.root);

        for (chain.links[0 .. chain.links.len - 1]) |*link| width += width_of(link.text);

        const taken: u32 = @intCast(@min(width, width_most));

        assert(taken <= width);

        return taken;
    }
};

const Limits = struct {
    budget: u32,
    child: Shape,
    flat: bool,
    overhead: u32,
};

const width_most: u32 = 1 << 20;

fn arguments_open(unit: *const Unit, name: u32) u32 {
    assert(name < unit.nodes.len);

    var held = unit.next(unit.last(name));

    if (unit.raw[held] == .paren_open) return held;

    var child = unit.part_after(name);

    for (0..unit.nodes.len) |_| {
        const at = child orelse break;
        const after = unit.next(unit.last(at));

        if (unit.raw[after] == .greater) {
            held = unit.next(after);
            break;
        }

        const ends = unit.raw[after] == .comma and unit.raw[unit.next(after)] == .greater;

        if (ends) {
            held = unit.next(unit.next(after));
            break;
        }

        child = unit.part_after(at);
    }

    for (held..unit.raw.len) |at| {
        if (unit.raw[held] == .paren_open) break;

        held = @intCast(at);
    }

    assert(unit.raw[held] == .paren_open);

    return held;
}

fn comment_above(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    const held = trim(text);
    if (std.mem.endsWith(u8, held, "*/")) return held;
    if (std.mem.startsWith(u8, held, "//")) return held;
    if (std.mem.startsWith(u8, held, "/*")) return held;

    return "";
}

fn is_beside(text: []const u8) bool {
    const slash = std.mem.findScalar(u8, text, '/') orelse return false;
    const newline = std.mem.findScalar(u8, text, '\n') orelse return true;

    return slash < newline;
}

fn is_dotted(unit: *const Unit, node: u32) bool {
    assert(node < unit.nodes.len);

    const held = if (unit.kind(node) == .expr_closure) unit.part_last(node).? else node;

    return switch (unit.kind(held)) {
        .expr_lit => std.mem.endsWith(u8, unit.text(held), "."),
        .expr_range => held != node and unit.token_in(held, .dot_dot) != null,
        else => false,
    };
}

fn is_tries(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    return for (trim(text)) |byte| {
        if (byte != '?') break false;
    } else true;
}

fn line_count(text: []const u8) u32 {
    const count = newline_count(text) + @intFromBool(!std.mem.endsWith(u8, text, "\n"));

    return if (text.len == 0) 0 else count;
}

fn links_comment(context: *const Context) Failure!void {
    const links = &context.engine.links;
    const count = links.count();

    assert(count > 0);

    links.pushed(links.get(0)) catch return error.Exhausted;

    var end = links.get(0).range.end;

    if (count > 1) try post_push(context, &end, links.get(1).range.start, true);

    for (1..count) |index| {
        const link = links.get(@intCast(index));
        const gap = context.unit.slice(.{ .end = link.range.start, .start = end });
        const above = comment_above(try tries_trimmed(context, gap));

        if (above.len > 0) {
            links.pushed(.{
                .comment = above,
                .kind = .comment_below,
                .range = .{ .end = link.range.start, .start = end },
            }) catch return error.Exhausted;
        }

        links.pushed(link) catch return error.Exhausted;
        end = link.range.end;

        if (index + 1 < count) {
            try post_push(context, &end, links.get(@intCast(index + 1)).range.start, false);
        }
    }

    const held = links.slice();
    const total = held.len - count;

    std.mem.copyForwards(Link, held[0..total], held[count..]);
    links.truncate(@intCast(total));
}

fn links_fill(context: *const Context, node: u32) Failure![]Link {
    assert(node < context.unit.nodes.len);

    const unit = context.unit;
    const links = &context.engine.links;

    links.clear();

    var at = node;
    var tries: u32 = 0;

    for (0..unit.nodes.len) |_| {
        if (unit.kind(at) == .expr_try) {
            tries += 1;
        } else {
            const parent = !predicate.is_chain(unit, at);
            const dotted = parent and at != node and is_dotted(unit, at);
            const kind: Link.Kind = if (dotted) .parent_dotted else .parent;

            links.pushed(.{
                .kind = if (parent) kind else .suffix,
                .node = at,
                .range = if (parent) unit.range(at) else suffix_range(unit, at),
                .tries = tries,
            }) catch return error.Exhausted;

            tries = 0;
            if (parent) break;
        }

        at = unit.part(at).?;
    }

    std.mem.reverse(Link, links.slice());

    if (unit.comment_in(unit.range(node))) try links_comment(context);

    return links.slice();
}

fn post_push(context: *const Context, end: *u32, next: u32, first: bool) Failure!void {
    assert(end.* <= next);

    const range: Range = .{ .end = next, .start = end.* };
    const gap = context.unit.slice(range);
    const tried = first and is_tries(gap);
    if (tried) return;
    if (std.mem.startsWith(u8, std.mem.trim(u8, gap, " \t"), "\n")) return;

    const text = try tries_trimmed(context, gap);
    if (!is_beside(text)) return;

    context.engine.links.pushed(.{
        .comment = trim(text),
        .kind = .comment_beside,
        .range = range,
    }) catch return error.Exhausted;

    end.* = next;
}

pub fn rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const links = try links_fill(context, node);
    const parent = &links[0];
    if (links.len == 1) return parent.rewrite(context, shape);

    var chain: Chain = .{
        .child_count = @intCast(links.len - 1),
        .context = context,
        .links = links[1..],
        .root = "",
        .single = false,
    };

    const block = try chain.root_rewrite(parent, shape);
    if (chain.links.len == 0) return context.fit(chain.root, shape);

    const delta = if (block) 0 else context.tab();
    const child = shape.block_indent(delta).with_width_max(context.config());

    try chain.children_rewrite(child);
    try chain.rewrite_last(&.{ .child = child, .shape = shape });

    return context.fit(try chain.joined(child), shape);
}

pub fn rewrite_call(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(context.unit.kind(node) == .expr_method_call);
    assert(shape.valid());

    const unit = context.unit;
    const receiver = unit.part(node).?;
    const name = unit.part_after(receiver).?;
    const open = arguments_open(unit, name);

    const turbofish = try types.turbofish_rewrite(
        context,
        .{ .name = name, .node = node, .open = open },
        shape,
    );

    const callee = try context.joined(&.{ ".", unit.text(name), turbofish });

    return call.rewrite(context, callee, .{ .node = node, .open = open }, shape);
}

fn suffix_range(unit: *const Unit, node: u32) Range {
    assert(node < unit.nodes.len);

    const receiver = unit.part(node).?;
    const dot = unit.next(unit.last(receiver));

    assert(unit.raw[dot] == .dot);

    return .{ .end = unit.offset_end(node), .start = unit.offset_of(dot) };
}

fn suffix_rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const unit = context.unit;

    return switch (unit.kind(node)) {
        .expr_await => ".await",
        .expr_field => {
            const receiver = unit.part(node).?;
            const dot = unit.next(unit.last(receiver));
            const name = unit.next(dot);
            const glued = name == dot + 1 and unit.end_of(dot) == unit.offset_of(name);

            if (glued) {
                return unit.slice(.{ .end = unit.offset_end(node), .start = unit.offset_of(dot) });
            }

            return context.joined(&.{ ".", unit.token_text(name) });
        },
        .expr_method_call => context.ask(.chain_item, node, shape, .none),
        else => unreachable,
    };
}

fn tries_trimmed(context: *const Context, text: []const u8) Failure![]const u8 {
    assert(text.len <= std.math.maxInt(u32));

    var line = context.builder();
    var out = context.builder();
    var slices: Slices = .init(text);

    for (0..text.len + 1) |_| {
        const slice = slices.next() orelse break;

        for (slice.text) |byte| {
            const tried = byte == '?' and !slice.comment;
            if (tried) continue;

            if (byte == '\n') {
                const kept = out.length == 0 or !is_blank(line.done());

                if (kept) {
                    try out.push(line.done());
                    try out.push_byte('\n');
                }

                line.truncate(0);
            } else {
                try line.push_byte(byte);
            }
        }
    }

    if (!is_blank(line.done())) try out.push(line.done());

    return out.done();
}

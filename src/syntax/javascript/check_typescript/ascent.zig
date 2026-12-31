const std = @import("std");
const assert = std.debug.assert;
const resolve = @import("resolve.zig");
const symbols = @import("symbols.zig");
const Table = symbols.Table;
const offset_none = @import("../scratch.zig").offset_none;

pub const Ascent = struct {
    deferral: u32,
    depth: u32,
    jump: u32,
    node: u32,
    parameter: u32,
    parameter_from: u32,
    parent: u32,

    const root: Ascent = .{
        .deferral = offset_none,
        .depth = 0,
        .jump = offset_none,
        .node = 0,
        .parameter = offset_none,
        .parameter_from = offset_none,
        .parent = offset_none,
    };
};

pub const Raised = struct {
    deferred: bool,
    inner: u32,
    parameter: ?u32,
};

pub const Wanted = struct {
    anchor: u32,
    inner: u32,
};

const levels_below_anchor: u32 = 4;

fn at(table: *const Table, offset: u32) *Ascent {
    assert(offset != offset_none);

    const ascent = table.context.scratch.at(Ascent, offset);

    assert(ascent.node < table.tree.count());

    return ascent;
}

fn ascent_of(table: *const Table, inner: u32) ?u32 {
    const ascents = &table.answers_of().ascents;
    const scratch = table.context.scratch;

    assert(inner < table.tree.count());

    const used = scratch.used;
    defer scratch.release(used);

    var above: u32 = offset_none;
    var held = inner;

    for (0..table.tree.count()) |_| {
        if (ascents.first(scratch, held)) |ascent| {
            above = scratch.offset_of(ascent);

            break;
        }

        _ = scratch.create(u32, held) orelse return null;

        held = resolve.inner_above(table.tree, held) orelse break;
    }

    const passed = scratch.items_from(u32, used);
    var index = passed.len;

    for (0..passed.len) |_| {
        index -= 1;

        const created = if (above == offset_none)
            Ascent.root
        else
            extended(table, .{ .above = above, .node = passed[index] });

        const kept = ascents.insert_kept(scratch, passed[index], created) orelse return null;

        above = scratch.offset_of(kept);
    }

    assert(at(table, above).node == inner);

    return above;
}

fn extended(table: *const Table, options: struct { above: u32, node: u32 }) Ascent {
    assert(options.node > 0);
    assert(options.node < table.tree.count());

    const parent = at(table, options.above);
    const effect = resolve.effect_of(table, options.node);
    const parameter = effect.parameter orelse offset_none;
    const is_parameter = effect.parameter != null;

    return .{
        .deferral = if (effect.deferred) options.node else parent.deferral,
        .depth = parent.depth + 1,
        .jump = jump_from(table, options.above),
        .node = options.node,
        .parameter = if (is_parameter) parameter else parent.parameter,
        .parameter_from = if (is_parameter) options.node else parent.parameter_from,
        .parent = options.above,
    };
}

fn jump_from(table: *const Table, offset: u32) u32 {
    assert(offset != offset_none);

    const ascent = at(table, offset);

    if (ascent.jump == offset_none) return offset;

    const first = at(table, ascent.jump);

    if (first.jump == offset_none) return offset;

    const second = at(table, first.jump);

    assert(second.depth < first.depth);
    assert(first.depth < ascent.depth);

    return if (ascent.depth - first.depth == first.depth - second.depth) first.jump else offset;
}

fn nearest_outside(table: *const Table, options: struct { anchor: u32, start: u32 }) u32 {
    assert(options.anchor < table.tree.count());
    assert(is_below(table, .{ .anchor = options.anchor, .offset = options.start }));

    var offset = options.start;

    for (0..table.tree.count()) |_| {
        const ascent = at(table, offset);

        if (is_below(table, .{ .anchor = options.anchor, .offset = ascent.jump })) {
            offset = ascent.jump;
        } else if (is_below(table, .{ .anchor = options.anchor, .offset = ascent.parent })) {
            offset = ascent.parent;
        } else {
            return offset;
        }
    }

    unreachable;
}

fn is_below(table: *const Table, options: struct { anchor: u32, offset: u32 }) bool {
    assert(options.anchor < table.tree.count());

    if (options.offset == offset_none) return false;

    const scope = table.tree.parent_of(at(table, options.offset).node) orelse return false;

    return scope > options.anchor;
}

fn level(table: *const Table, options: struct { depth: u32, start: u32 }) u32 {
    assert(options.depth <= at(table, options.start).depth);
    assert(options.start != offset_none);

    var offset = options.start;

    for (0..table.tree.count()) |_| {
        const ascent = at(table, offset);

        if (ascent.depth == options.depth) return offset;

        const reached = at(table, ascent.jump).depth;

        offset = if (reached >= options.depth) ascent.jump else ascent.parent;
    }

    unreachable;
}

pub fn raise(table: *const Table, wanted: Wanted) ?Raised {
    assert(wanted.anchor < wanted.inner);
    assert(wanted.inner < table.tree.count());

    const start = ascent_of(table, wanted.inner) orelse return null;

    if (!is_below(table, .{ .anchor = wanted.anchor, .offset = start })) return null;

    const below = at(table, start);
    const last = at(table, nearest_outside(table, .{ .anchor = wanted.anchor, .start = start }));
    const depth = last.depth + levels_below_anchor;

    if (depth >= below.depth) return null;

    const inner = at(table, level(table, .{ .depth = depth, .start = start })).node;
    const passes_deferral = below.deferral != offset_none and below.deferral > inner;
    const passes_parameter = below.parameter_from != offset_none and below.parameter_from > inner;

    assert(inner < wanted.inner);

    return .{
        .deferred = passes_deferral,
        .inner = inner,
        .parameter = if (passes_parameter) below.parameter else null,
    };
}

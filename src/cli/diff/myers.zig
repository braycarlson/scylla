const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Span = @import("../../stdx.zig").bounded.Span;
const StaticAllocator = @import("../../stdx.zig").StaticAllocator;
const Step = @import("../diff.zig").Step;
const Terminal = @import("../terminal.zig");
const texts_module = @import("texts.zig");
const Texts = texts_module.Texts;
const lines_exact_of = texts_module.lines_exact_of;
const no_newline_note = texts_module.no_newline_note;

after: ArrayType(Span),
backward: []u32,
before: ArrayType(Span),
forward: []u32,
grouped: ArrayType(Op),
groups: ArrayType(Group),
merged: ArrayType(Op),
operations: ArrayType(Op),
stack: ArrayType(Task),
table: []u8,
texts: Texts,

const Myers = @This();
pub const CapacityError = error{LinesExhausted};

pub const Options = struct {
    context_line_count: u32 = context_line_count_default,
};

pub const Tag = enum { delete, equal, insert, replace };

pub const Op = struct {
    index_new: u32,
    index_old: u32,
    length_new: u32,
    length_old: u32,
    tag: Tag,

    fn is_empty(operation: *const Op) bool {
        if (operation.tag == .equal) assert(operation.length_old == operation.length_new);
        if (operation.tag == .delete) assert(operation.length_new == 0);

        if (operation.length_old > 0) return false;
        return operation.length_new == 0;
    }

    fn lengths_grow(operation: *Op, amount: u32) void {
        assert(operation.length_old <= std.math.maxInt(u32) - amount);
        assert(operation.length_new <= std.math.maxInt(u32) - amount);

        switch (operation.tag) {
            .delete => operation.length_old += amount,
            .insert => operation.length_new += amount,
            .equal, .replace => {
                operation.length_old += amount;
                operation.length_new += amount;
            },
        }

        if (operation.tag == .equal) assert(operation.length_old == operation.length_new);
        if (operation.tag == .insert) assert(operation.length_old == 0);
    }

    fn lengths_shrink(operation: *Op, amount: u32) void {
        assert(operation.tag == .insert or amount <= operation.length_old);
        assert(operation.tag == .delete or amount <= operation.length_new);

        switch (operation.tag) {
            .delete => operation.length_old -= amount,
            .insert => operation.length_new -= amount,
            .equal, .replace => {
                operation.length_old -= amount;
                operation.length_new -= amount;
            },
        }

        if (operation.tag == .equal) assert(operation.length_old == operation.length_new);
        if (operation.tag == .delete) assert(operation.length_new == 0);
    }

    fn shift_left(operation: *Op, amount: u32) void {
        assert(amount <= operation.index_old);
        assert(amount <= operation.index_new);

        operation.index_old -= amount;
        operation.index_new -= amount;
    }

    fn shift_right(operation: *Op, amount: u32) void {
        assert(operation.index_old <= std.math.maxInt(u32) - amount);
        assert(operation.index_new <= std.math.maxInt(u32) - amount);

        operation.index_old += amount;
        operation.index_new += amount;
    }
};

pub const Group = struct {
    end: u32,
    first: u32,
};

pub const Ranges = struct {
    end_new: u32,
    end_old: u32,
    start_new: u32,
    start_old: u32,
};

pub const Task = union(enum) {
    conquer: Ranges,
    equal: Op,
};

const Snake = struct {
    new: u32,
    old: u32,
};

const Side = enum { after, before };

const Adjacent = struct {
    current: *const Op,
    neighbor: *const Op,
};

const Anchor = struct {
    common: u32,
    skip_new: u32,
    skip_old: u32,
};

const AnchorPair = struct {
    candidate: Anchor,
    held: Anchor,
};

const Cell = struct {
    column: u32,
    row: u32,
};

const Counts = struct {
    new: u32,
    old: u32,
};

const FrontierWrite = struct {
    diagonal: i64,
    offset: u32,
    value: u32,
};

const Grid = struct {
    columns: u32,
    rows: u32,
};

const LineSpan = struct {
    end: u32,
    start: u32,
};

const LineWindow = struct {
    count: u32,
    first: u32,
};

const OperationSpan = struct {
    index_new: u32,
    index_old: u32,
    length: u32,
};

const PendingChanges = struct {
    delete: *?Op,
    insert: *?Op,
};

const Point = struct {
    x: i64,
    y: i64,
};

const Size = struct {
    new: i64,
    old: i64,
};

const anchor_common_min: u32 = 96;
const anchor_skip_max: u32 = 4;
const small_side_large_min: u32 = 512;
const small_side_max: u32 = 64;
const small_side_work_max: u64 = 64_000_000;
const stack_depth_max: u32 = 1 << 10;
const context_line_count_default: u32 = 3;
const test_out_bytes_max: u32 = 1 << 12;

pub fn init(gpa: std.mem.Allocator, line_count_max: u32) std.mem.Allocator.Error!Myers {
    assert(line_count_max > 0);

    var myers: Myers = undefined;

    myers.after = try .init(gpa, line_count_max);
    errdefer myers.after.deinit(gpa);

    myers.before = try .init(gpa, line_count_max);
    errdefer myers.before.deinit(gpa);

    myers.forward = try gpa.alloc(u32, line_count_max * 2 + 4);
    errdefer gpa.free(myers.forward);

    myers.backward = try gpa.alloc(u32, line_count_max * 2 + 4);
    errdefer gpa.free(myers.backward);

    myers.table = try gpa.alloc(u8, (small_side_max + 1) * (line_count_max + 1));
    errdefer gpa.free(myers.table);

    const op_count_max = line_count_max * 4 + 16;

    myers.operations = try .init(gpa, op_count_max);
    errdefer myers.operations.deinit(gpa);

    myers.merged = try .init(gpa, op_count_max);
    errdefer myers.merged.deinit(gpa);

    myers.grouped = try .init(gpa, op_count_max * 2);
    errdefer myers.grouped.deinit(gpa);

    myers.groups = try .init(gpa, op_count_max);
    errdefer myers.groups.deinit(gpa);

    myers.stack = try .init(gpa, stack_depth_max);
    myers.texts = .{ .after = "", .before = "" };

    assert(myers.forward.len == myers.backward.len);

    return myers;
}

pub fn deinit(myers: *Myers, gpa: std.mem.Allocator) void {
    assert(myers.forward.len == myers.backward.len);
    assert(myers.merged.count() <= myers.merged.capacity());

    myers.stack.deinit(gpa);
    myers.groups.deinit(gpa);
    myers.grouped.deinit(gpa);
    myers.merged.deinit(gpa);
    myers.operations.deinit(gpa);
    gpa.free(myers.table);
    gpa.free(myers.backward);
    gpa.free(myers.forward);
    myers.before.deinit(gpa);
    myers.after.deinit(gpa);
    myers.* = undefined;
}

pub fn after_at(myers: *const Myers, line_index: u32) []const u8 {
    assert(line_index < myers.after.count());

    const line = myers.after.get(line_index);

    assert(line.end() <= myers.texts.after.len);

    return line.text(myers.texts.after);
}

pub fn before_at(myers: *const Myers, line_index: u32) []const u8 {
    assert(line_index < myers.before.count());

    const line = myers.before.get(line_index);

    assert(line.end() <= myers.texts.before.len);

    return line.text(myers.texts.before);
}

pub fn merged_slice(myers: *const Myers) []const Op {
    assert(myers.merged.count() <= myers.merged.capacity());
    assert(myers.merged.count() <= myers.operations.count());

    return myers.merged.const_slice();
}

pub fn write_unified(
    myers: *Myers,
    out: *Terminal,
    path: []const u8,
    texts: *const Texts,
    options: Options,
) CapacityError!void {
    assert(options.context_line_count > 0);
    assert(path.len <= std.math.maxInt(u32));

    try myers.align_lines(texts);
    myers.groups_build(options.context_line_count);

    if (myers.groups.empty()) return;

    out.push_line("--- {s}\n+++ {s}", .{ path, path });

    for (myers.groups.const_slice()) |group| {
        myers.hunk_write(out, group);
    }

    assert(myers.groups.count() > 0);
}

pub fn align_lines(myers: *Myers, texts: *const Texts) CapacityError!void {
    myers.after.clear();
    myers.before.clear();
    myers.operations.clear();
    myers.merged.clear();
    myers.texts = texts.*;

    try lines_exact_of(texts.before, &myers.before);
    try lines_exact_of(texts.after, &myers.after);

    const count_old = myers.before.count();
    const count_new = myers.after.count();
    const offset = distance_max(.{ .new = count_new, .old = count_old });

    assert(offset * 2 <= myers.forward.len);

    @memset(myers.forward[0 .. offset * 2], 0);
    @memset(myers.backward[0 .. offset * 2], 0);

    myers.conquer_all(
        .{
            .end_new = count_new,
            .end_old = count_old,
            .start_new = 0,
            .start_old = 0,
        },
        offset,
    );

    myers.compact();
    myers.replace_merge();

    assert(myers.merged.count() <= myers.operations.count());
}

fn distance_max(counts: Counts) u32 {
    assert(counts.old < std.math.maxInt(u32));
    assert(counts.new < std.math.maxInt(u32));

    const held = @divFloor(counts.old + counts.new + 1, 2) + 1;

    assert(held > 0);
    assert(held <= counts.old + counts.new + 1);

    return held;
}

fn conquer_all(myers: *Myers, whole: Ranges, offset: u32) void {
    assert(whole.start_old == 0);
    assert(whole.start_new == 0);
    assert(offset < std.math.maxInt(u32));

    myers.stack.clear();
    myers.stack.push(.{ .conquer = whole });

    const step_max = (whole.end_old + whole.end_new) * 4 + 16;

    for (0..step_max) |_| {
        const task = myers.stack.pop() orelse break;

        switch (task) {
            .equal => |operation| myers.emit(&operation),
            .conquer => |ranges| myers.conquer(ranges, offset),
        }
    } else unreachable;

    assert(myers.stack.empty());
}

fn conquer(myers: *Myers, whole: Ranges, offset: u32) void {
    assert(whole.start_old <= whole.end_old);
    assert(whole.start_new <= whole.end_new);
    assert(offset < std.math.maxInt(u32));

    var ranges = whole;
    const prefix = myers.prefix_length(ranges);

    if (prefix > 0) {
        const head = op_equal(.{
            .index_new = ranges.start_new,
            .index_old = ranges.start_old,
            .length = prefix,
        });

        myers.emit(&head);
    }

    ranges.start_old += prefix;
    ranges.start_new += prefix;

    const suffix = myers.suffix_length(ranges);

    ranges.end_old -= suffix;
    ranges.end_new -= suffix;

    const tail: Op = .{
        .index_new = ranges.end_new,
        .index_old = ranges.end_old,
        .length_new = suffix,
        .length_old = suffix,
        .tag = .equal,
    };

    myers.anchors_peel(&ranges);

    if (myers.middle_emit(ranges, offset, &tail)) return;

    if (suffix > 0) myers.emit(&tail);
}

fn middle_emit(myers: *Myers, ranges: Ranges, offset: u32, tail: *const Op) bool {
    assert(ranges.start_old <= ranges.end_old);
    assert(offset < std.math.maxInt(u32));
    assert(tail.tag == .equal);
    assert(tail.length_old == tail.length_new);

    const length_old = ranges.end_old - ranges.start_old;
    const length_new = ranges.end_new - ranges.start_new;

    assert(ranges.start_new <= ranges.end_new);

    if (length_new == 0) {
        if (length_old > 0) myers.emit_delete(ranges, length_old);

        return false;
    }

    if (length_old == 0) {
        myers.emit_insert(ranges, length_new);

        return false;
    }

    if (small_exact_fits(.{ .new = length_new, .old = length_old })) {
        myers.small_exact(ranges);

        return false;
    }

    const snake = myers.middle_snake(ranges, offset) orelse {
        myers.emit_delete(ranges, length_old);
        myers.emit_insert(ranges, length_new);

        return false;
    };

    if (tail.length_old > 0) myers.stack.push(.{ .equal = tail.* });

    myers.stack.push(.{ .conquer = .{
        .end_new = ranges.end_new,
        .end_old = ranges.end_old,
        .start_new = snake.new,
        .start_old = snake.old,
    } });

    myers.stack.push(.{ .conquer = .{
        .end_new = snake.new,
        .end_old = snake.old,
        .start_new = ranges.start_new,
        .start_old = ranges.start_old,
    } });

    return true;
}

fn emit_delete(myers: *Myers, ranges: Ranges, length: u32) void {
    assert(length > 0);
    assert(ranges.start_old <= std.math.maxInt(u32) - length);

    const deleted = op_delete(.{
        .index_new = ranges.start_new,
        .index_old = ranges.start_old,
        .length = length,
    });

    myers.emit(&deleted);
}

fn emit_insert(myers: *Myers, ranges: Ranges, length: u32) void {
    assert(length > 0);
    assert(ranges.start_new <= std.math.maxInt(u32) - length);

    const inserted = op_insert(.{
        .index_new = ranges.start_new,
        .index_old = ranges.start_old,
        .length = length,
    });

    myers.emit(&inserted);
}

fn anchors_peel(myers: *Myers, ranges: *Ranges) void {
    const step_max = ranges.end_old - ranges.start_old + 1;

    for (0..step_max) |_| {
        if (ranges.start_old >= ranges.end_old) break;
        if (ranges.start_new >= ranges.end_new) break;
        if (!myers.anchor_emit(ranges)) break;
    }

    assert(ranges.start_old <= ranges.end_old);
    assert(ranges.start_new <= ranges.end_new);
}

fn anchor_emit(myers: *Myers, ranges: *Ranges) bool {
    const best = myers.anchor_best(ranges.*) orelse return false;

    assert(best.common >= anchor_common_min);
    assert(best.skip_old == 0 or best.skip_new == 0);

    if (best.skip_new > 0) {
        const inserted = op_insert(.{
            .index_new = ranges.start_new,
            .index_old = ranges.start_old,
            .length = best.skip_new,
        });

        myers.emit(&inserted);
    }

    if (best.skip_old > 0) {
        const deleted = op_delete(.{
            .index_new = ranges.start_new,
            .index_old = ranges.start_old,
            .length = best.skip_old,
        });

        myers.emit(&deleted);
    }

    const at_old = ranges.start_old + best.skip_old;
    const at_new = ranges.start_new + best.skip_new;
    const matched = op_equal(.{ .index_new = at_new, .index_old = at_old, .length = best.common });

    myers.emit(&matched);

    ranges.start_old = at_old + best.common;
    ranges.start_new = at_new + best.common;

    return true;
}

fn anchor_best(myers: *const Myers, ranges: Ranges) ?Anchor {
    assert(ranges.start_old <= ranges.end_old);
    assert(ranges.start_new <= ranges.end_new);

    const length_old = ranges.end_old - ranges.start_old;
    const length_new = ranges.end_new - ranges.start_new;

    if (length_old <= anchor_common_min) return null;
    if (length_new <= anchor_common_min) return null;
    if (@max(length_old, length_new) < @min(length_old, length_new) *| 2) return null;

    const prefer_insert = length_new > length_old;
    const side_length = if (prefer_insert) length_new else length_old;
    const skip_max = @min(side_length - 1, anchor_skip_max);
    var best: ?Anchor = null;

    assert(length_old != length_new);

    for (1..skip_max + 1) |skip_index| {
        const skip: u32 = @intCast(skip_index);
        const skip_old: u32 = if (prefer_insert) 0 else skip;
        const skip_new: u32 = if (prefer_insert) skip else 0;
        const at_old = ranges.start_old + skip_old;
        const at_new = ranges.start_new + skip_new;

        assert(at_old < ranges.end_old);
        assert(at_new < ranges.end_new);

        if (!myers.line_equal(.{ .new = at_new, .old = at_old })) continue;

        const common = myers.prefix_length(.{
            .end_new = ranges.end_new,
            .end_old = ranges.end_old,
            .start_new = at_new,
            .start_old = at_old,
        });

        if (common < anchor_common_min) continue;

        const candidate: Anchor = .{
            .common = common,
            .skip_new = skip_new,
            .skip_old = skip_old,
        };

        if (common >= anchor_common_min * 8) return candidate;

        if (best) |held| {
            if (anchor_better(&.{ .candidate = candidate, .held = held })) best = candidate;
        } else {
            best = candidate;
        }
    }

    return best;
}

fn anchor_better(pair: *const AnchorPair) bool {
    const candidate = pair.candidate;
    const held = pair.held;

    assert(candidate.common >= anchor_common_min);
    assert(held.common >= anchor_common_min);

    if (candidate.common != held.common) return candidate.common > held.common;

    const candidate_span = @max(candidate.skip_old, candidate.skip_new);
    const held_span = @max(held.skip_old, held.skip_new);
    if (candidate_span != held_span) return candidate_span < held_span;
    if (candidate.skip_old != held.skip_old) return candidate.skip_old > held.skip_old;
    return candidate.skip_new > held.skip_new;
}

fn small_exact_fits(counts: Counts) bool {
    assert(counts.old < std.math.maxInt(u32));
    assert(counts.new < std.math.maxInt(u32));

    const small = @min(counts.old, counts.new);
    const large = @max(counts.old, counts.new);
    const work = @as(u64, counts.old) * counts.new;

    assert(small <= large);

    if (small == 0) return false;
    if (small > small_side_max) return false;
    if (large < small_side_large_min) return false;
    return work <= small_side_work_max;
}

fn small_exact(myers: *Myers, ranges: Ranges) void {
    assert(ranges.start_old <= ranges.end_old);
    assert(ranges.start_new <= ranges.end_new);

    const length_old = ranges.end_old - ranges.start_old;
    const length_new = ranges.end_new - ranges.start_new;
    const rows_old = length_old <= length_new;
    const rows = if (rows_old) length_old else length_new;
    const columns = if (rows_old) length_new else length_old;
    const width = columns + 1;

    assert((rows + 1) * width <= myers.table.len);
    assert(rows <= small_side_max);

    const table = myers.table[0 .. (rows + 1) * width];

    @memset(table, 0);

    for (0..rows) |row_reversed| {
        const row: u32 = rows - 1 - @as(u32, @intCast(row_reversed));

        for (0..columns) |column_reversed| {
            const column: u32 = columns - 1 - @as(u32, @intCast(column_reversed));
            const same = myers.small_same(ranges, rows_old, .{ .column = column, .row = row });

            table[row * width + column] = if (same)
                table[(row + 1) * width + column + 1] + 1
            else
                @max(table[(row + 1) * width + column], table[row * width + column + 1]);
        }
    }

    myers.small_walk(ranges, rows_old, .{ .columns = columns, .rows = rows });
}

fn small_walk(myers: *Myers, ranges: Ranges, rows_old: bool, grid: Grid) void {
    assert(grid.rows <= small_side_max);
    assert((grid.rows + 1) * (grid.columns + 1) <= myers.table.len);
    assert(ranges.start_old <= ranges.end_old);
    assert(ranges.start_new <= ranges.end_new);

    const width = grid.columns + 1;
    var cell: Cell = .{ .column = 0, .row = 0 };

    for (0..grid.rows + grid.columns + 1) |_| {
        if (cell.row >= grid.rows) break;
        if (cell.column >= grid.columns) break;

        myers.small_walk_run(ranges, rows_old, grid, width, &cell);
    }

    if (cell.row < grid.rows) {
        myers.small_emit(ranges, rows_old, .delete, cell, grid.rows - cell.row);
    }

    if (cell.column < grid.columns) {
        myers.small_emit(ranges, rows_old, .insert, cell, grid.columns - cell.column);
    }
}

fn small_walk_run(
    myers: *Myers,
    ranges: Ranges,
    rows_old: bool,
    grid: Grid,
    width: u32,
    cell: *Cell,
) void {
    assert(cell.row < grid.rows);
    assert(cell.column < grid.columns);
    assert(ranges.start_old <= ranges.end_old);
    assert(ranges.start_new <= ranges.end_new);
    assert(width == grid.columns + 1);

    const start = cell.*;

    if (myers.small_match(ranges, rows_old, cell.*, width)) {
        for (0..grid.rows) |_| {
            if (cell.row >= grid.rows) break;
            if (cell.column >= grid.columns) break;
            if (!myers.small_match(ranges, rows_old, cell.*, width)) break;

            cell.row += 1;
            cell.column += 1;
        }

        myers.small_emit(ranges, rows_old, .equal, start, cell.row - start.row);
    } else if (myers.small_down(cell.*, width)) {
        for (0..grid.rows) |_| {
            if (cell.row >= grid.rows) break;
            if (myers.small_match(ranges, rows_old, cell.*, width)) break;
            if (!myers.small_down(cell.*, width)) break;

            cell.row += 1;
        }

        myers.small_emit(ranges, rows_old, .delete, start, cell.row - start.row);
    } else {
        for (0..grid.columns) |_| {
            if (cell.column >= grid.columns) break;
            if (myers.small_match(ranges, rows_old, cell.*, width)) break;
            if (myers.small_down(cell.*, width)) break;

            cell.column += 1;
        }

        myers.small_emit(ranges, rows_old, .insert, start, cell.column - start.column);
    }
}

fn small_down(myers: *const Myers, cell: Cell, width: u32) bool {
    assert(cell.column < width);
    assert(cell.row < std.math.maxInt(u32));

    const down = myers.table[(cell.row + 1) * width + cell.column];
    const right = myers.table[cell.row * width + cell.column + 1];

    assert(down <= small_side_max);

    return down >= right;
}

fn small_match(
    myers: *const Myers,
    ranges: Ranges,
    rows_old: bool,
    cell: Cell,
    width: u32,
) bool {
    assert(cell.column < width);
    assert(cell.row <= small_side_max);

    if (!myers.small_same(ranges, rows_old, cell)) return false;

    const here = myers.table[cell.row * width + cell.column];
    const diagonal = myers.table[(cell.row + 1) * width + cell.column + 1];

    return here == diagonal + 1;
}

fn small_same(myers: *const Myers, ranges: Ranges, rows_old: bool, cell: Cell) bool {
    assert(cell.row < std.math.maxInt(u32));
    assert(cell.column < std.math.maxInt(u32));
    assert(ranges.start_old <= ranges.end_old);
    assert(ranges.start_new <= ranges.end_new);

    const at_old = ranges.start_old + if (rows_old) cell.row else cell.column;
    const at_new = ranges.start_new + if (rows_old) cell.column else cell.row;

    assert(at_old < ranges.end_old);
    assert(at_new < ranges.end_new);

    return myers.line_equal(.{ .new = at_new, .old = at_old });
}

fn small_emit(
    myers: *Myers,
    ranges: Ranges,
    rows_old: bool,
    step: Step,
    cell: Cell,
    length: u32,
) void {
    assert(length > 0);
    assert(cell.row < std.math.maxInt(u32));
    assert(cell.column < std.math.maxInt(u32));
    assert(ranges.start_old <= ranges.end_old);
    assert(ranges.start_new <= ranges.end_new);
    if (step == .equal) assert(myers.small_same(ranges, rows_old, cell));

    const at_old = ranges.start_old + if (rows_old) cell.row else cell.column;
    const at_new = ranges.start_new + if (rows_old) cell.column else cell.row;
    const deletes = (step == .delete) == rows_old;
    const span: OperationSpan = .{ .index_new = at_new, .index_old = at_old, .length = length };

    switch (step) {
        .equal => {
            const matched = op_equal(span);

            myers.emit(&matched);
        },
        .delete, .insert => if (deletes) {
            const deleted = op_delete(span);

            myers.emit(&deleted);
        } else {
            const inserted = op_insert(span);

            myers.emit(&inserted);
        },
    }

    assert(myers.operations.count() > 0);
}

fn middle_snake(myers: *Myers, ranges: Ranges, offset: u32) ?Snake {
    assert(offset < std.math.maxInt(u32));
    assert(ranges.start_old <= ranges.end_old);
    assert(ranges.start_new <= ranges.end_new);

    const length_old: i64 = ranges.end_old - ranges.start_old;
    const length_new: i64 = ranges.end_new - ranges.start_new;
    const delta = length_old - length_new;
    const odd = @mod(delta, 2) == 1;
    const depth_max: i64 = distance_max(.{
        .new = @intCast(length_new),
        .old = @intCast(length_old),
    });

    assert(length_old > 0);
    assert(length_new > 0);

    frontier_set(myers.forward, .{ .diagonal = 1, .offset = offset, .value = 0 });
    frontier_set(myers.backward, .{ .diagonal = 1, .offset = offset, .value = 0 });

    var depth: i64 = 0;

    while (depth < depth_max) : (depth += 1) {
        if (myers.snake_forward(ranges, offset, depth, odd)) |snake| return snake;
        if (myers.snake_backward(ranges, offset, depth, odd)) |snake| return snake;
    }

    return null;
}

fn snake_forward(myers: *Myers, ranges: Ranges, offset: u32, depth: i64, odd: bool) ?Snake {
    assert(ranges.start_old < ranges.end_old);
    assert(offset < std.math.maxInt(u32));
    assert(depth >= 0);

    const length_old: i64 = ranges.end_old - ranges.start_old;
    const length_new: i64 = ranges.end_new - ranges.start_new;
    const delta = length_old - length_new;
    var diagonal = depth;

    assert(ranges.start_new < ranges.end_new);

    while (diagonal >= -depth) : (diagonal -= 2) {
        const plus = diagonal == -depth or (diagonal != depth and
            frontier_get(myers.forward, offset, diagonal - 1) <
                frontier_get(myers.forward, offset, diagonal + 1));

        var x: i64 = if (plus)
            frontier_get(myers.forward, offset, diagonal + 1)
        else
            frontier_get(myers.forward, offset, diagonal - 1) + 1;

        const y = x - diagonal;
        const x_start = x;

        if (inside(.{ .x = x, .y = y }, .{ .new = length_new, .old = length_old })) {
            x += myers.prefix_length(.{
                .end_new = ranges.end_new,
                .end_old = ranges.end_old,
                .start_new = ranges.start_new + @as(u32, @intCast(y)),
                .start_old = ranges.start_old + @as(u32, @intCast(x)),
            });
        }

        frontier_set(myers.forward, .{
            .diagonal = diagonal,
            .offset = offset,
            .value = @intCast(x),
        });

        if (!odd) continue;
        if (@abs(diagonal - delta) > depth - 1) continue;

        const ahead = frontier_get(myers.forward, offset, diagonal);
        const reverse = ahead + frontier_get(myers.backward, offset, delta - diagonal);
        if (reverse < length_old) continue;
        return snake_of(ranges, .{ .x = x_start, .y = y });
    }

    return null;
}

fn snake_backward(myers: *Myers, ranges: Ranges, offset: u32, depth: i64, odd: bool) ?Snake {
    assert(ranges.start_old < ranges.end_old);
    assert(offset < std.math.maxInt(u32));
    assert(depth >= 0);

    const length_old: i64 = ranges.end_old - ranges.start_old;
    const length_new: i64 = ranges.end_new - ranges.start_new;
    const delta = length_old - length_new;
    var diagonal = depth;

    assert(ranges.start_new < ranges.end_new);

    while (diagonal >= -depth) : (diagonal -= 2) {
        const plus = diagonal == -depth or (diagonal != depth and
            frontier_get(myers.backward, offset, diagonal - 1) <
                frontier_get(myers.backward, offset, diagonal + 1));

        var x: i64 = if (plus)
            frontier_get(myers.backward, offset, diagonal + 1)
        else
            frontier_get(myers.backward, offset, diagonal - 1) + 1;

        var y = x - diagonal;

        if (inside(.{ .x = x, .y = y }, .{ .new = length_new, .old = length_old })) {
            const advance = myers.suffix_length(.{
                .end_new = ranges.start_new + @as(u32, @intCast(length_new - y)),
                .end_old = ranges.start_old + @as(u32, @intCast(length_old - x)),
                .start_new = ranges.start_new,
                .start_old = ranges.start_old,
            });

            x += advance;
            y += advance;
        }

        frontier_set(myers.backward, .{
            .diagonal = diagonal,
            .offset = offset,
            .value = @intCast(x),
        });

        if (odd) continue;
        if (@abs(diagonal - delta) > depth) continue;

        const behind = frontier_get(myers.backward, offset, diagonal);
        const forward = behind + frontier_get(myers.forward, offset, delta - diagonal);
        if (forward < length_old) continue;
        return snake_of(ranges, .{ .x = length_old - x, .y = length_new - y });
    }

    return null;
}

fn inside(point: Point, size: Size) bool {
    assert(size.old > 0);
    assert(size.new > 0);

    if (point.x >= size.old) return false;
    if (point.y < 0) return false;
    return point.y < size.new;
}

fn snake_of(ranges: Ranges, point: Point) Snake {
    assert(point.x >= 0);
    assert(point.y >= 0);
    assert(ranges.start_old <= ranges.end_old);
    assert(ranges.start_new <= ranges.end_new);

    const old = ranges.start_old + @as(u32, @intCast(point.x));
    const new = ranges.start_new + @as(u32, @intCast(point.y));

    assert(old <= ranges.end_old);
    assert(new <= ranges.end_new);

    return .{ .new = new, .old = old };
}

fn frontier_get(frontier: []const u32, offset: u32, diagonal: i64) i64 {
    assert(offset < std.math.maxInt(u32));
    assert(diagonal < std.math.maxInt(u32));

    const index = diagonal + offset;

    assert(index >= 0);
    assert(index < frontier.len);

    return frontier[@intCast(index)];
}

fn frontier_set(frontier: []u32, write: FrontierWrite) void {
    assert(write.offset < std.math.maxInt(u32));
    assert(write.diagonal < std.math.maxInt(u32));
    assert(write.value < std.math.maxInt(u32));

    const index = write.diagonal + write.offset;

    assert(index >= 0);
    assert(index < frontier.len);

    frontier[@intCast(index)] = write.value;
}

fn prefix_length(myers: *const Myers, ranges: Ranges) u32 {
    assert(ranges.start_old <= ranges.end_old);

    const length_old = ranges.end_old - ranges.start_old;
    const length_max = @min(length_old, ranges.end_new - ranges.start_new);
    var count: u32 = 0;

    for (0..length_max) |_| {
        if (!myers.line_equal(.{
            .new = ranges.start_new + count,
            .old = ranges.start_old + count,
        })) break;

        count += 1;
    }

    assert(count <= length_max);

    return count;
}

fn suffix_length(myers: *const Myers, ranges: Ranges) u32 {
    assert(ranges.start_new <= ranges.end_new);

    const length_old = ranges.end_old - ranges.start_old;
    const length_max = @min(length_old, ranges.end_new - ranges.start_new);
    var count: u32 = 0;

    for (0..length_max) |_| {
        if (!myers.line_equal(.{
            .new = ranges.end_new - count - 1,
            .old = ranges.end_old - count - 1,
        })) break;

        count += 1;
    }

    assert(count <= length_max);

    return count;
}

fn line_equal(myers: *const Myers, pair: struct { new: u32, old: u32 }) bool {
    assert(pair.old < myers.before.count());
    assert(pair.new < myers.after.count());

    const left = myers.before.get(pair.old).text(myers.texts.before);
    const right = myers.after.get(pair.new).text(myers.texts.after);

    return std.mem.eql(u8, left, right);
}

fn emit(myers: *Myers, operation: *const Op) void {
    assert(!operation.is_empty());
    assert(!myers.operations.full());

    myers.operations.push(operation.*);
}

fn compact(myers: *Myers) void {
    const step_max = myers.operations.count() * 4 + 16;

    inline for (.{ Tag.delete, Tag.insert }) |moving| {
        var pointer: u32 = 0;

        for (0..step_max) |_| {
            if (pointer >= myers.operations.count()) break;

            if (myers.operations.get(pointer).tag == moving) {
                pointer = myers.shift_up(pointer);
                pointer = myers.shift_down(pointer);
            }

            pointer += 1;
        }
    }

    myers.cursors_normalize();

    assert(myers.operations.count() <= myers.operations.capacity());
}

fn shift_up(myers: *Myers, start: u32) u32 {
    assert(start < std.math.maxInt(u32));

    var pointer = start;
    const step_max = myers.after.count() + myers.before.count() + myers.operations.count() + 16;

    assert(pointer < myers.operations.count());

    for (0..step_max) |_| {
        if (pointer == 0) break;

        const this = myers.operations.get(pointer);
        const previous = myers.operations.get(pointer - 1);

        switch (previous.tag) {
            .equal => if (!myers.shift_up_over_equal(&pointer, .{
                .current = &this,
                .neighbor = &previous,
            })) break,
            .delete, .insert => if (this.tag == previous.tag) {
                myers.operations.slice()[pointer - 1].lengths_grow(
                    this.length_old + this.length_new,
                );

                myers.op_remove(pointer);
                pointer -= 1;
            } else {
                myers.operations_swap(pointer - 1);
                pointer -= 1;
            },
            .replace => unreachable,
        }
    }

    assert(pointer < myers.operations.count());

    return pointer;
}

fn shift_up_over_equal(myers: *Myers, pointer: *u32, pair: Adjacent) bool {
    const this = pair.current;
    const previous = pair.neighbor;

    assert(previous.tag == .equal);
    assert(pointer.* > 0);
    assert(std.meta.eql(myers.operations.get(pointer.*), this.*));

    if (this.tag == .delete) {
        if (pointer.* < 2) return false;
        if (myers.operations.get(pointer.* - 2).tag != .delete) return false;
    }

    const shift = if (this.tag == .insert)
        myers.suffix_length(.{
            .end_new = myers.op_end_new(this),
            .end_old = myers.op_end_old(previous),
            .start_new = this.index_new,
            .start_old = previous.index_old,
        })
    else
        myers.suffix_length(.{
            .end_new = myers.op_end_new(previous),
            .end_old = myers.op_end_old(this),
            .start_new = previous.index_new,
            .start_old = this.index_old,
        });

    if (shift > 0) {
        const next = pointer.* + 1;

        const equal_after = next < myers.operations.count() and
            myers.operations.get(next).tag == .equal;

        if (equal_after) {
            myers.operations.slice()[next].shift_left(shift);
            myers.operations.slice()[next].lengths_grow(shift);
        } else {
            const old = if (this.tag == .insert) previous else this;
            const new = if (this.tag == .insert) this else previous;
            const end_old = myers.op_end_old(old);
            const end_new = myers.op_end_new(new);
            const inserted = op_equal(.{
                .index_new = end_new - shift,
                .index_old = end_old - shift,
                .length = shift,
            });

            myers.op_insert_at(next, &inserted);
        }

        myers.operations.slice()[pointer.*].shift_left(shift);
        myers.operations.slice()[pointer.* - 1].lengths_shrink(shift);
    }

    if (myers.operations.const_slice()[pointer.* - 1].is_empty()) {
        myers.op_remove(pointer.* - 1);
        pointer.* -= 1;

        return true;
    }

    return shift > 0;
}

fn shift_down(myers: *Myers, start: u32) u32 {
    assert(start < std.math.maxInt(u32));

    var pointer = start;
    const step_max = myers.after.count() + myers.before.count() + myers.operations.count() + 16;

    assert(pointer < myers.operations.count());

    for (0..step_max) |_| {
        if (pointer + 1 >= myers.operations.count()) break;

        const this = myers.operations.get(pointer);
        const next = myers.operations.get(pointer + 1);

        switch (next.tag) {
            .equal => if (!myers.shift_down_over_equal(&pointer, .{
                .current = &this,
                .neighbor = &next,
            })) break,
            .delete, .insert => if (this.tag == next.tag) {
                myers.operations.slice()[pointer].lengths_grow(next.length_old + next.length_new);
                myers.op_remove(pointer + 1);
            } else {
                myers.operations_swap(pointer);
                pointer += 1;
            },
            .replace => unreachable,
        }
    }

    assert(pointer < myers.operations.count());

    return pointer;
}

fn shift_down_over_equal(myers: *Myers, pointer: *u32, pair: Adjacent) bool {
    const this = pair.current;
    const next = pair.neighbor;

    assert(next.tag == .equal);
    assert(pointer.* + 1 < myers.operations.count());
    assert(std.meta.eql(myers.operations.get(pointer.*), this.*));

    if (this.tag == .delete) {
        if (pointer.* + 2 >= myers.operations.count()) return false;
        if (myers.operations.get(pointer.* + 2).tag != .delete) return false;
    }

    const shift = if (this.tag == .insert)
        myers.prefix_length(.{
            .end_new = myers.op_end_new(this),
            .end_old = myers.op_end_old(next),
            .start_new = this.index_new,
            .start_old = next.index_old,
        })
    else
        myers.prefix_length(.{
            .end_new = myers.op_end_new(next),
            .end_old = myers.op_end_old(this),
            .start_new = next.index_new,
            .start_old = this.index_old,
        });

    if (shift > 0) {
        const equal_before = pointer.* > 0 and myers.operations.get(pointer.* - 1).tag == .equal;

        if (equal_before) {
            myers.operations.slice()[pointer.* - 1].lengths_grow(shift);
        } else {
            const start_old = if (this.tag == .insert) next.index_old else this.index_old;
            const inserted = op_equal(.{
                .index_new = this.index_new,
                .index_old = start_old,
                .length = shift,
            });

            myers.op_insert_at(pointer.*, &inserted);
            pointer.* += 1;
        }

        myers.operations.slice()[pointer.*].shift_right(shift);
        myers.operations.slice()[pointer.* + 1].shift_right(shift);
        myers.operations.slice()[pointer.* + 1].lengths_shrink(shift);
    }

    if (myers.operations.const_slice()[pointer.* + 1].is_empty()) {
        myers.op_remove(pointer.* + 1);

        return true;
    }

    return shift > 0;
}

fn operations_swap(myers: *Myers, left: u32) void {
    assert(left < myers.operations.count());

    const operations = myers.operations.slice();
    const right = left + 1;
    const start_old = operations[left].index_old;
    const end_old = myers.op_end_old(&operations[right]);
    const start_new = operations[left].index_new;
    const end_new = myers.op_end_new(&operations[right]);

    assert(operations[left].tag != operations[right].tag);
    assert(operations[left].tag != .equal);

    std.mem.swap(Op, &operations[left], &operations[right]);

    if (operations[left].tag == .insert) {
        operations[left].index_old = start_old;
    } else {
        operations[left].index_new = start_new;
    }

    if (operations[right].tag == .insert) {
        operations[right].index_old = end_old;
    } else {
        operations[right].index_new = end_new;
    }
}

fn cursors_normalize(myers: *Myers) void {
    const operations = myers.operations.slice();
    if (operations.len == 0) return;

    var cursor_old = operations[0].index_old;
    var cursor_new = operations[0].index_new;

    for (operations) |*operation| {
        switch (operation.tag) {
            .equal, .replace => {
                cursor_old = myers.op_end_old(operation);
                cursor_new = myers.op_end_new(operation);
            },
            .delete => {
                operation.index_new = cursor_new;
                cursor_old = myers.op_end_old(operation);
            },
            .insert => {
                operation.index_old = cursor_old;
                cursor_new = myers.op_end_new(operation);
            },
        }
    }

    assert(cursor_old <= myers.before.count());
    assert(cursor_new <= myers.after.count());
}

fn op_end_new(myers: *const Myers, operation: *const Op) u32 {
    if (operation.tag == .delete) assert(operation.length_new == 0);
    if (operation.tag == .equal) assert(operation.length_old == operation.length_new);

    const end = operation.index_new + operation.length_new;

    assert(end <= myers.after.count());

    return end;
}

fn op_end_old(myers: *const Myers, operation: *const Op) u32 {
    if (operation.tag == .insert) assert(operation.length_old == 0);
    if (operation.tag == .equal) assert(operation.length_old == operation.length_new);

    const end = operation.index_old + operation.length_old;

    assert(end <= myers.before.count());

    return end;
}

fn op_insert_at(myers: *Myers, index: u32, operation: *const Op) void {
    assert(index <= myers.operations.count());
    assert(!myers.operations.full());

    myers.operations.shift_tail(.{ .from = index, .to = index + 1 });
    myers.operations.slice()[index] = operation.*;
}

fn op_remove(myers: *Myers, index: u32) void {
    assert(index < myers.operations.count());

    const count = myers.operations.count();

    myers.operations.shift_tail(.{ .from = index + 1, .to = index });

    assert(myers.operations.count() + 1 == count);
}

fn replace_merge(myers: *Myers) void {
    var pending_equal: ?Op = null;
    var pending_delete: ?Op = null;
    var pending_insert: ?Op = null;

    myers.merged.clear();

    for (myers.operations.const_slice()) |*operation| {
        switch (operation.tag) {
            .equal => {
                myers.changes_flush(.{ .delete = &pending_delete, .insert = &pending_insert });
                pending_equal = op_merged(&pending_equal, operation);
            },
            .delete => {
                myers.equal_flush(&pending_equal);
                pending_delete = op_merged(&pending_delete, operation);
            },
            .insert => {
                myers.equal_flush(&pending_equal);
                pending_insert = op_merged(&pending_insert, operation);
            },
            .replace => unreachable,
        }
    }

    myers.equal_flush(&pending_equal);
    myers.changes_flush(.{ .delete = &pending_delete, .insert = &pending_insert });

    assert(myers.merged.count() <= myers.operations.count());
}

fn op_merged(pending: *const ?Op, operation: *const Op) Op {
    assert(operation.tag != .replace);
    if (pending.*) |merging| assert(merging.tag == operation.tag);

    var held = pending.* orelse return operation.*;

    assert(held.tag == operation.tag);

    held.length_old += operation.length_old;
    held.length_new += operation.length_new;

    return held;
}

fn equal_flush(myers: *Myers, pending_equal: *?Op) void {
    const held = pending_equal.* orelse return;

    assert(held.tag == .equal);
    assert(!myers.merged.full());

    myers.merged.push(held);
    pending_equal.* = null;
}

fn changes_flush(myers: *Myers, pending: PendingChanges) void {
    defer pending.delete.* = null;
    defer pending.insert.* = null;

    if (pending.insert.*) |held| assert(held.tag == .insert);

    const deleted = pending.delete.* orelse {
        if (pending.insert.*) |inserted| myers.merged.push(inserted);

        return;
    };

    assert(deleted.tag == .delete);

    const inserted = pending.insert.* orelse return myers.merged.push(deleted);

    myers.merged.push(.{
        .index_new = inserted.index_new,
        .index_old = deleted.index_old,
        .length_new = inserted.length_new,
        .length_old = deleted.length_old,
        .tag = .replace,
    });
}

fn groups_build(myers: *Myers, context_lines: u32) void {
    assert(context_lines < std.math.maxInt(u32));

    myers.grouped.clear();
    myers.groups.clear();

    const operations = myers.merged.const_slice();
    if (operations.len == 0) return;

    var group_first: u32 = 0;

    for (operations, 0..) |held, index| {
        var operation = held;

        if (operation.tag == .equal) {
            if (index == 0) {
                const shift = operation.length_old -| context_lines;

                operation.shift_right(shift);
                operation.lengths_shrink(shift);
            }

            if (index + 1 == operations.len) {
                operation.lengths_shrink(operation.length_old -| context_lines);
            }

            if (operation.length_old > context_lines * 2) {
                var head = operation;
                var rest = operation;

                head.lengths_shrink(operation.length_old - context_lines);
                rest.shift_right(operation.length_old - context_lines);
                rest.lengths_shrink(operation.length_old - context_lines);

                myers.grouped.push(head);
                myers.group_close(group_first);
                group_first = myers.grouped.count();

                myers.grouped.push(rest);

                continue;
            }
        }

        myers.grouped.push(operation);
    }

    myers.group_close(group_first);

    assert(myers.groups.count() <= myers.grouped.count());
    assert(myers.grouped.count() >= operations.len);
}

fn group_close(myers: *Myers, first: u32) void {
    const end = myers.grouped.count();

    assert(first <= end);

    if (end == first) return;

    const lone = end - first == 1;

    if (lone) {
        if (myers.grouped.get(first).tag == .equal) return;
    }

    assert(!myers.groups.full());

    myers.groups.push(.{ .end = end, .first = first });
}

fn hunk_write(myers: *const Myers, out: *Terminal, group: Group) void {
    assert(group.first < group.end);

    const operations = myers.grouped.const_slice()[group.first..group.end];
    const first = &operations[0];
    const last = &operations[operations.len - 1];

    assert(operations.len > 0);

    out.push("@@ -");
    range_write(out, .{ .end = myers.op_end_old(last), .start = first.index_old });
    out.push(" +");
    range_write(out, .{ .end = myers.op_end_new(last), .start = first.index_new });
    out.push(" @@\n");

    for (operations) |operation| {
        switch (operation.tag) {
            .equal => myers.lines_write(out, " ", .before, .{
                .count = operation.length_old,
                .first = operation.index_old,
            }),
            .delete => myers.lines_write(out, "-", .before, .{
                .count = operation.length_old,
                .first = operation.index_old,
            }),
            .insert => myers.lines_write(out, "+", .after, .{
                .count = operation.length_new,
                .first = operation.index_new,
            }),
            .replace => {
                myers.lines_write(out, "-", .before, .{
                    .count = operation.length_old,
                    .first = operation.index_old,
                });
                myers.lines_write(out, "+", .after, .{
                    .count = operation.length_new,
                    .first = operation.index_new,
                });
            },
        }
    }
}

fn range_write(out: *Terminal, span: LineSpan) void {
    assert(span.start <= span.end);
    assert(out.capacity() > 0);

    const length = span.end - span.start;
    if (length == 1) return out.push_format("{d}", .{span.start + 1});

    const shown = if (length == 0) span.start else span.start + 1;

    out.push_format("{d},{d}", .{ shown, length });
}

fn lines_write(
    myers: *const Myers,
    out: *Terminal,
    marker: []const u8,
    side: Side,
    window: LineWindow,
) void {
    const text = if (side == .after) myers.texts.after else myers.texts.before;
    const lines = if (side == .after) &myers.after else &myers.before;

    assert(marker.len == 1);
    assert(window.first + window.count <= lines.count());

    for (window.first..window.first + window.count) |index| {
        const held = lines.get(@intCast(index)).text(text);
        const last = held[held.len - 1];
        const terminated = last == '\n' or last == '\r';

        out.push(marker);
        out.push(held);

        if (!terminated) {
            out.push("\n");
            out.push(no_newline_note);
        }
    }

    assert(lines.count() <= lines.capacity());
}

fn op_equal(span: OperationSpan) Op {
    assert(span.length > 0);
    assert(span.index_old <= std.math.maxInt(u32) - span.length);
    assert(span.index_new < std.math.maxInt(u32));

    return .{
        .index_new = span.index_new,
        .index_old = span.index_old,
        .length_new = span.length,
        .length_old = span.length,
        .tag = .equal,
    };
}

fn op_delete(span: OperationSpan) Op {
    assert(span.length > 0);
    assert(span.index_old <= std.math.maxInt(u32) - span.length);
    assert(span.index_new < std.math.maxInt(u32));

    return .{
        .index_new = span.index_new,
        .index_old = span.index_old,
        .length_new = 0,
        .length_old = span.length,
        .tag = .delete,
    };
}

fn op_insert(span: OperationSpan) Op {
    assert(span.length > 0);
    assert(span.index_new <= std.math.maxInt(u32) - span.length);
    assert(span.index_old < std.math.maxInt(u32));

    return .{
        .index_new = span.index_new,
        .index_old = span.index_old,
        .length_new = span.length,
        .length_old = 0,
        .tag = .insert,
    };
}

fn test_unified(texts: *const Texts, expected: []const u8) !void {
    assert(texts.before.len <= std.math.maxInt(u32));
    assert(texts.after.len <= std.math.maxInt(u32));

    var static_allocator: StaticAllocator = .init(std.testing.allocator);
    defer static_allocator.deinit();

    const gpa = static_allocator.allocator();
    var myers = try Myers.init(gpa, 1 << 6);
    defer myers.deinit(gpa);

    var out = try Terminal.init(gpa, &.{
        .buffer_bytes_max = test_out_bytes_max,
        .target = .memory,
    });

    defer out.deinit(gpa);

    static_allocator.transition_from_init_to_static();
    defer static_allocator.transition_from_static_to_deinit();

    try myers.write_unified(
        &out,
        "a.txt",
        texts,
        .{ .context_line_count = context_line_count_default },
    );

    try std.testing.expectEqualStrings(expected, out.contents());
}

test Myers {
    const gpa = std.testing.allocator;
    var myers: Myers = try .init(gpa, 16);
    defer myers.deinit(gpa);

    try myers.align_lines(&.{ .after = "a\nB\nc\n", .before = "a\nb\nc\n" });

    const operations = myers.merged_slice();

    try std.testing.expectEqual(@as(usize, 3), operations.len);
    try std.testing.expectEqual(Tag.replace, operations[1].tag);
    try std.testing.expectEqualStrings("b\n", myers.before_at(operations[1].index_old));
    try std.testing.expectEqualStrings("B\n", myers.after_at(operations[1].index_new));
}

test "a myers diff notes the missing final newline" {
    try test_unified(
        &.{ .after = "a\n", .before = "a" },
        "--- a.txt\n+++ a.txt\n@@ -1 +1 @@\n-a\n\\ No newline at end of file\n+a\n",
    );

    try test_unified(&.{ .after = "a\nb\n", .before = "a\nb\n" }, "");
}

test "a myers diff groups far changes into two hunks" {
    try test_unified(
        &.{
            .after = "A\nb\nc\nd\ne\nf\ng\nh\ni\nJ\n",
            .before = "a\nb\nc\nd\ne\nf\ng\nh\ni\nj\n",
        },
        "--- a.txt\n+++ a.txt\n@@ -1,4 +1,4 @@\n-a\n+A\n b\n c\n d\n" ++
            "@@ -7,4 +7,4 @@\n g\n h\n i\n-j\n+J\n",
    );
}

test "a myers diff refuses a text past its line table" {
    const gpa = std.testing.allocator;
    var myers: Myers = try .init(gpa, 2);
    defer myers.deinit(gpa);

    const refused = myers.align_lines(&.{ .after = "a\n", .before = "a\nb\nc\n" });

    try std.testing.expectError(error.LinesExhausted, refused);
}

const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Calls = @import("../calls.zig").Calls;
const Enclosures = @This();
const Front = @import("../front.zig").Front;
const PythonKind = @import("../python.zig").Kind;
const PythonView = @import("../python.zig").View;
const View = @import("../view.zig").View;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const python_encloses_body = @import("../front.zig").python_encloses_body;

entries: ArrayType(Entry),

const Entry = struct {
    call: u32 = none,
    owner: u32 = none,
    row: u32 = none,
};

const none: u32 = std.math.maxInt(u32);

const python_kinds = [_]PythonKind{
    .ann_assign,
    .arg,
    .async_function_def,
    .class_def,
    .function_def,
    .lambda,
    .param_spec,
    .type_alias,
    .type_var,
    .type_var_tuple,
};

comptime {
    for (python_kinds) |kind| assert(kind.is_boundary());
}

pub fn init(gpa: std.mem.Allocator, node_count_max: u32) std.mem.Allocator.Error!Enclosures {
    assert(node_count_max > 0);
    assert(node_count_max < none);

    return .{ .entries = try .init(gpa, node_count_max) };
}

pub fn deinit(enclosures: *Enclosures, gpa: std.mem.Allocator) void {
    assert(enclosures.entries.capacity() > 0);
    assert(enclosures.entries.count() <= enclosures.entries.capacity());

    enclosures.entries.deinit(gpa);
    enclosures.* = undefined;
}

pub fn begin(enclosures: *Enclosures, front: *const Front) void {
    enclosures.clear();

    if (front.node_count() == 0) return;

    const root = front.view(0) orelse return;

    switch (root) {
        inline else => |file| enclosures.extend(@TypeOf(file), &file),
    }

    assert(enclosures.entries.count() == front.node_count());
}

pub fn call_at(enclosures: *const Enclosures, node: u32) ?u32 {
    assert(node < enclosures.entries.count());

    const call = enclosures.entries.get(node).call;
    if (call == none) return null;

    assert(call <= node);

    return call;
}

pub fn clear(enclosures: *Enclosures) void {
    enclosures.entries.clear();

    assert(enclosures.entries.empty());
}

pub fn extend(enclosures: *Enclosures, comptime Held: type, file: *const Held) void {
    const first = enclosures.entries.count();
    const nodes = file.tree.nodes.const_slice();

    assert(first < nodes.len);
    assert(nodes.len <= enclosures.entries.capacity());

    for (nodes[first..], first..) |*node, position| {
        const index: u32 = @intCast(position);
        const is_inside = node.parent < index;
        var entry: Entry = if (is_inside) enclosures.entries.get(node.parent) else .{};

        switch (node.kind.category()) {
            .call => entry.call = index,
            .function, .lambda => entry.owner = index,
            else => {},
        }

        enclosures.entries.push(entry);
    }

    assert(enclosures.entries.count() == nodes.len);
}

pub fn owner_at(enclosures: *const Enclosures, node: u32) ?u32 {
    assert(node < enclosures.entries.count());

    const owner = enclosures.entries.get(node).owner;
    if (owner == none) return null;

    assert(owner <= node);

    return owner;
}

pub fn row_at(enclosures: *const Enclosures, node: u32) ?u32 {
    assert(node < enclosures.entries.count());

    const row = enclosures.entries.get(node).row;
    if (row == none) return null;

    assert(row < none);

    return row;
}

pub fn rows_mark(enclosures: *Enclosures, calls: *const Calls, front: *const Front) void {
    assert(calls.nodes.count() == calls.rows.count());
    assert(enclosures.entries.count() == front.node_count());

    if (enclosures.entries.empty()) return;

    switch (front.view(0).?) {
        .python => |file| enclosures.rows_mark_python(calls, front, &file),
        inline else => |file| enclosures.rows_mark_nearest(calls, @TypeOf(file), &file),
    }
}

fn rows_inherit(
    enclosures: *Enclosures,
    comptime Node: type,
    nodes: []const Node,
    range: struct { start: u32, stop: u32 },
) void {
    const entries = enclosures.entries.slice();

    assert(entries.len == nodes.len);
    assert(range.start > 0);

    for (nodes[range.start..range.stop], entries[range.start..range.stop]) |*node, *entry| {
        entry.row = entries[node.parent].row;
    }
}

fn rows_mark_nearest(
    enclosures: *Enclosures,
    calls: *const Calls,
    comptime Held: type,
    file: *const Held,
) void {
    const nodes = file.tree.nodes.const_slice();
    const rows = calls.rows.const_slice();
    var start: u32 = 1;

    assert(nodes.len > 0);

    for (calls.nodes.const_slice()) |row| {
        const node = rows[row].node;

        assert(node > 0);
        assert(nodes[node].kind.is_boundary());

        if (node < start) continue;

        enclosures.rows_inherit(@TypeOf(nodes[0]), nodes, .{ .start = start, .stop = node });
        enclosures.entries.slice()[node].row = row;
        start = node + 1;
    }

    const stop: u32 = @intCast(nodes.len);

    enclosures.rows_inherit(@TypeOf(nodes[0]), nodes, .{ .start = start, .stop = stop });
}

fn rows_mark_python(
    enclosures: *Enclosures,
    calls: *const Calls,
    front: *const Front,
    file: *const PythonView,
) void {
    const entries = enclosures.entries.slice();
    const nodes = file.tree.nodes.const_slice();

    assert(front.language == .python);
    assert(entries.len == nodes.len);

    for (nodes[1..], 1..) |*node, position| {
        const above = node.parent;

        entries[position].row = if (nodes[above].kind.is_boundary())
            enclosures.python_row_above(calls, front, @intCast(position)) orelse none
        else
            entries[above].row;
    }
}

fn python_assigns_in_class(assign: PythonView) bool {
    assert(assign.kind() == .ann_assign);
    assert(assign.node < assign.tree.count());

    const tree = assign.tree;
    var child = tree.rise_of(assign.node).top;

    for (0..frame_depth_max) |_| {
        const held = tree.parent_of(child) orelse return true;

        switch (tree.kind_at(held)) {
            .async_function_def, .function_def => return false,
            .class_def => return true,
            else => child = tree.rise_of(held).top,
        }
    }

    return true;
}

fn python_defers(front: *const Front, parent: PythonView, child: u32) bool {
    assert(front.language == .python);
    assert(parent.node < child);

    const semantic = switch (front.bindings()) {
        .python => |held| held,
        else => return false,
    };

    const has_future = semantic.extension.has_future_annotations;
    const version = semantic.extension.version;
    const is_lazy = has_future or version.at_least(.py314);

    switch (parent.kind()) {
        .param_spec, .type_alias, .type_var, .type_var_tuple => return true,
        .arg => return is_lazy,
        .async_function_def, .function_def => {
            if (!is_lazy) return false;

            const function = parent.as_function().?;
            const returned = function.returns_annotation() orelse return false;

            return returned.node == child;
        },
        .ann_assign => {
            const annotation = parent.as_assign().?.annotation() orelse return false;
            if (annotation.node != child) return false;
            if (!python_assigns_in_class(parent)) return true;
            if (version.at_least(.py314)) return true;
            if (!has_future) return false;
            if (version.at_least(.py310)) return true;

            return parent.child_first().?.kind() == .name_node;
        },
        else => return false,
    }
}

fn python_row_above(
    enclosures: *const Enclosures,
    calls: *const Calls,
    front: *const Front,
    child: u32,
) ?u32 {
    assert(child > 0);
    assert(child < front.node_count());

    const inner = front.view(child).?;
    const held = inner.parent().?;

    assert(held.python.kind().is_boundary());

    if (python_defers(front, held.python, child)) return null;

    if (calls.row_of_node(held.index())) |row| {
        if (python_encloses_body(held, inner)) return row;
    }

    return enclosures.row_at(held.index());
}

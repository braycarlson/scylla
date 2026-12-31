const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
pub const Error = error{Overflow};
pub const GroupName = enum { assignments, call_expression, initial, unnamed };

pub const Handle = enum(u32) {
    nil = 0,
    empty = 1,
    _,

    fn index(handle: Handle) u32 {
        const held = @backingInt(handle);

        assert(held < std.math.maxInt(u32));

        return held;
    }

    fn is_blank(handle: Handle) bool {
        return handle == .empty or handle == .nil;
    }
};

pub const Mode = enum { flat, broken, fitted, filled };

pub const Documents = struct {
    children: ArrayType(Handle),
    nodes: ArrayType(Node),

    pub fn init(gpa: std.mem.Allocator, capacity: u32) std.mem.Allocator.Error!Documents {
        assert(capacity > reserved_count);

        var children: ArrayType(Handle) = try .init(gpa, capacity);
        errdefer children.deinit(gpa);

        var nodes: ArrayType(Node) = try .init(gpa, capacity);

        nodes.push(.nil);
        nodes.push(.empty);

        assert(nodes.count() == reserved_count);

        return .{ .children = children, .nodes = nodes };
    }

    pub fn deinit(documents: *Documents, gpa: std.mem.Allocator) void {
        assert(documents.nodes.count() > 0);

        documents.nodes.deinit(gpa);
        documents.children.deinit(gpa);
        documents.* = undefined;
    }

    pub fn clear(documents: *Documents) void {
        assert(documents.nodes.count() > 0);

        documents.children.clear();
        documents.nodes.truncate(reserved_count);

        assert(documents.nodes.count() == reserved_count);
    }

    pub fn alignment(documents: *Documents, inner: Handle) Error!Handle {
        assert(inner.index() < documents.nodes.count());

        return documents.add(&.{ .alignment = inner });
    }

    pub fn break_or(documents: *Documents, choice: Choice) Error!Handle {
        assert(choice.broken.index() < documents.nodes.count());
        assert(choice.fitting.index() < documents.nodes.count());

        return documents.add(&.{ .choice = choice });
    }

    pub fn concatenate(documents: *Documents, parts: []const Handle) Error!Handle {
        assert(parts.len <= std.math.maxInt(u32));
        assert(documents.nodes.count() > 0);

        const start = documents.children.count();

        for (parts) |part| {
            assert(part.index() < documents.nodes.count());

            if (part.is_blank()) continue;

            try documents.children.pushed(part);
        }

        const count = documents.children.count() - start;

        return switch (count) {
            0 => .empty,
            else => documents.add(&.{ .concatenation = .{ .count = count, .start = start } }),
        };
    }

    pub fn group(documents: *Documents, held: Group) Error!Handle {
        assert(held.inner.index() < documents.nodes.count());

        return documents.add(&.{ .group = held });
    }

    pub fn phantom(documents: *Documents) Error!Handle {
        return documents.add(&.phantom);
    }

    pub fn hard_line(documents: *Documents) Error!Handle {
        assert(documents.nodes.count() > 0);

        return documents.add(&.hard_line);
    }

    pub fn nest(documents: *Documents, held: Nest) Error!Handle {
        assert(held.inner.index() < documents.nodes.count());
        assert(held.columns <= columns_max);

        return documents.add(&.{ .nest = held });
    }

    pub fn newline(documents: *Documents, amount: u32) Error!Handle {
        assert(documents.nodes.count() > 0);
        assert(amount <= newlines_max);

        if (amount == 0) return .empty;
        return documents.add(&.{ .newline = amount });
    }

    pub fn space(documents: *Documents, held: *const Space) Error!Handle {
        assert(held.text.len <= columns_max);

        return documents.add(&.{ .space = held.* });
    }

    pub fn suffix(documents: *Documents, bytes: []const u8) Error!Handle {
        assert(bytes.len <= std.math.maxInt(u32));

        return documents.add(&.{ .suffix = bytes });
    }

    pub fn text(documents: *Documents, bytes: []const u8) Error!Handle {
        assert(bytes.len <= std.math.maxInt(u32));

        if (bytes.len == 0) return .empty;
        return documents.add(&.{ .text = bytes });
    }

    pub fn is_parted(documents: *const Documents, handle: Handle) bool {
        assert(handle.index() < documents.nodes.count());

        const last = switch (documents.at(handle)) {
            .choice => |choice| documents.at(choice.broken),
            else => |node| node,
        };

        return switch (last) {
            .text => |bytes| std.mem.eql(u8, bytes, ","),
            else => false,
        };
    }

    fn add(documents: *Documents, node: *const Node) Error!Handle {
        assert(documents.nodes.count() > 0);
        assert(node.* != .empty);
        assert(node.* != .nil);

        const index = documents.nodes.count();

        try documents.nodes.pushed(node.*);

        return @fromBackingInt(index);
    }

    fn at(documents: *const Documents, handle: Handle) Node {
        assert(handle.index() < documents.nodes.count());

        return documents.nodes.get(handle.index());
    }

    fn step_count_max(documents: *const Documents) u64 {
        assert(documents.nodes.count() > 0);

        return 2 * @as(u64, documents.nodes.count()) + documents.children.count() + 1;
    }
};

pub const Printer = struct {
    measured: ArrayType(Measured),
    pending: ArrayType(Pending),
    suffixes: ArrayType([]const u8),

    pub fn init(gpa: std.mem.Allocator, capacity: u32) std.mem.Allocator.Error!Printer {
        assert(capacity > 0);

        var measured: ArrayType(Measured) = try .init(gpa, capacity *| pending_per_element);
        errdefer measured.deinit(gpa);

        var pending: ArrayType(Pending) = try .init(gpa, capacity *| pending_per_element);
        errdefer pending.deinit(gpa);

        const suffixes: ArrayType([]const u8) = try .init(gpa, capacity);

        assert(measured.capacity() == pending.capacity());

        return .{ .measured = measured, .pending = pending, .suffixes = suffixes };
    }

    pub fn deinit(printer: *Printer, gpa: std.mem.Allocator) void {
        assert(printer.measured.capacity() == printer.pending.capacity());

        printer.suffixes.deinit(gpa);
        printer.pending.deinit(gpa);
        printer.measured.deinit(gpa);
        printer.* = undefined;
    }

    pub fn print(
        printer: *Printer,
        documents: *const Documents,
        page: Page,
        out: *Buffer,
    ) Error!void {
        assert(page.width > 0);
        assert(page.root.index() < documents.nodes.count());

        printer.pending.clear();
        printer.suffixes.clear();

        var state: State = .{
            .column = 0,
            .documents = documents,
            .is_stale = false,
            .modes = .initFill(.flat),
            .out = out,
            .page = page,
            .printer = printer,
        };

        try state.push(.{ .columns = 0, .handle = page.root, .levels = 0, .mode = .flat });

        for (0..documents.step_count_max()) |_| {
            const pending = printer.pending.pop() orelse return;

            try state.step(pending);
        }

        return error.Overflow;
    }
};

pub const Choice = struct {
    broken: Handle,
    fitting: Handle = .nil,
    name: GroupName = .unnamed,
};

pub const Group = struct {
    inner: Handle,
    mode: Mode = .flat,
    name: GroupName = .unnamed,
};

pub const Nest = struct {
    columns: u32 = 0,
    inner: Handle,
    is_negated: bool = false,
};

pub const Page = struct {
    indent_width: u32,
    root: Handle,
    tabs: bool,
    width: u32,
};

pub const Space = struct {
    breaks: bool = true,
    text: []const u8 = " ",
};

const Concatenation = struct { count: u32, start: u32 };
const Measured = struct { handle: Handle, mode: Mode };

const Node = union(enum) {
    alignment: Handle,
    choice: Choice,
    concatenation: Concatenation,
    empty,
    group: Group,
    hard_line,
    nest: Nest,
    newline: u32,
    nil,
    phantom,
    space: Space,
    suffix: []const u8,
    text: []const u8,
};

const Pending = struct { columns: u32, handle: Handle, levels: i32, mode: Mode };

const State = struct {
    column: u32,
    documents: *const Documents,
    is_stale: bool,
    modes: std.EnumArray(GroupName, Mode),
    out: *Buffer,
    page: Page,
    printer: *Printer,

    fn step(state: *State, pending: Pending) Error!void {
        assert(pending.handle.index() < state.documents.nodes.count());

        var next = pending;

        switch (state.documents.at(pending.handle)) {
            .alignment => |inner| {
                next.columns = state.column -| state.indentation(pending.levels);
                next.handle = inner;

                try state.push(next);
            },
            .empty, .nil, .phantom => {},
            .choice => |choice| {
                const is_named = choice.name != .unnamed;
                const mode = if (is_named) state.modes.get(choice.name) else pending.mode;

                next.handle = if (mode == .broken) choice.broken else choice.fitting;

                try state.push(next);
            },
            .concatenation => |held| try state.step_concatenation(pending, held),
            .group => |group| try state.step_group(pending, group),
            .hard_line => try state.step_newline(pending, 1),
            .nest => |nest| {
                next.handle = nest.inner;

                if (nest.columns > 0) {
                    next.columns += nest.columns;
                } else {
                    next.levels += if (nest.is_negated) -1 else 1;
                }

                try state.push(next);
            },
            .newline => |amount| try state.step_newline(pending, amount),
            .space => |*space| try state.step_space(pending, space),
            .suffix => |bytes| try state.printer.suffixes.pushed(bytes),
            .text => |bytes| try state.write(bytes),
        }
    }

    fn step_concatenation(state: *State, pending: Pending, held: Concatenation) Error!void {
        assert(pending.handle.index() < state.documents.nodes.count());
        assert(held.count > 0);
        assert(held.start + held.count <= state.documents.children.count());

        const parts = state.documents.children.const_slice()[held.start..][0..held.count];

        for (0..parts.len) |offset| {
            var next = pending;

            next.handle = parts[parts.len - 1 - offset];

            try state.push(next);
        }
    }

    fn step_group(state: *State, pending: Pending, group: Group) Error!void {
        assert(pending.handle.index() < state.documents.nodes.count());
        assert(group.inner.index() < state.documents.nodes.count());

        var next = pending;

        next.handle = group.inner;

        if (pending.mode == .flat) {
            if (!state.is_stale) {
                next.mode = group.mode;

                return state.push(next);
            }
        }

        state.is_stale = false;
        next.mode = try state.mode_of(pending.mode, group);
        state.modes.set(group.name, next.mode);

        try state.push(next);
    }

    fn mode_of(state: *State, outer: Mode, group: Group) Error!Mode {
        assert(group.inner.index() < state.documents.nodes.count());

        if (outer == .fitted) return .fitted;

        const may_flatten = switch (group.mode) {
            .broken, .fitted => false,
            .filled, .flat => true,
        };

        if (may_flatten) {
            if (try state.fits(group.inner)) return .flat;
        }

        if (outer == .filled) return .filled;

        return switch (group.mode) {
            .broken, .flat => .broken,
            .filled => .filled,
            .fitted => .fitted,
        };
    }

    fn step_newline(state: *State, pending: Pending, amount: u32) Error!void {
        assert(pending.handle.index() < state.documents.nodes.count());
        assert(amount > 0);

        try state.flush();

        const written = std.mem.trimEnd(u8, state.out.const_slice(), " ");

        state.out.truncate(@intCast(written.len));

        for (0..amount) |_| try state.out.push("\n");

        try state.indent(pending);

        if (pending.mode == .flat) state.is_stale = true;
    }

    fn step_space(state: *State, pending: Pending, space: *const Space) Error!void {
        assert(pending.handle.index() < state.documents.nodes.count());
        assert(space.text.len <= columns_max);

        const is_broken = switch (pending.mode) {
            .broken => space.breaks,
            .filled => space.breaks and state.column >= state.page.width,
            .fitted, .flat => false,
        };

        if (!is_broken) return state.write(space.text);

        try state.flush();
        try state.out.push("\n");
        try state.indent(pending);
    }

    fn fits(state: *State, inner: Handle) Error!bool {
        assert(inner.index() < state.documents.nodes.count());

        const measured = &state.printer.measured;
        const rest = state.printer.pending.const_slice();
        var remaining: i64 = @as(i64, state.page.width) - state.column;
        var rest_count = rest.len;

        measured.clear();
        try measured.pushed(.{ .handle = inner, .mode = .flat });

        for (0..state.documents.step_count_max()) |_| {
            var held: Measured = undefined;

            if (measured.pop()) |top| {
                held = top;
            } else {
                if (rest_count == 0) return remaining > 0;

                rest_count -= 1;
                held = .{ .handle = rest[rest_count].handle, .mode = rest[rest_count].mode };
            }

            if (remaining <= 0) return false;
            if (state.documents.at(held.handle) == .hard_line) return rest_count < rest.len;

            switch (try state.measure(held)) {
                .settled => |is_fitting| return is_fitting,
                .width => |width| remaining -= width,
            }
        }

        return error.Overflow;
    }

    fn measure(state: *State, held: Measured) Error!Measure {
        assert(held.handle.index() < state.documents.nodes.count());

        var next = held;

        switch (state.documents.at(held.handle)) {
            .alignment => |inner| next.handle = inner,
            .choice => |choice| {
                next.handle = if (held.mode == .broken) choice.broken else choice.fitting;
            },
            .concatenation => |parts| {
                const children = state.documents.children.const_slice();
                const slice = children[parts.start..][0..parts.count];

                for (0..slice.len) |offset| {
                    next.handle = slice[slice.len - 1 - offset];

                    try state.printer.measured.pushed(next);
                }

                return .{ .width = 0 };
            },
            .group => |group| {
                next.handle = group.inner;

                if (group.mode == .broken) next.mode = .broken;
            },
            .nest => |nest| next.handle = nest.inner,
            .hard_line, .newline => return .{ .settled = true },
            .empty, .nil, .suffix => return .{ .width = 0 },
            .phantom => return .{ .width = 1 },
            .space => |space| {
                const is_broken = held.mode == .broken and space.breaks;

                if (is_broken) return .{ .settled = true };
                return .{ .width = @intCast(space.text.len) };
            },
            .text => |bytes| return .{ .width = @intCast(bytes.len) },
        }

        try state.printer.measured.pushed(next);

        return .{ .width = 0 };
    }

    fn flush(state: *State) Error!void {
        assert(state.printer.suffixes.count() <= state.printer.suffixes.capacity());

        for (state.printer.suffixes.const_slice()) |bytes| try state.out.push(bytes);

        state.printer.suffixes.clear();
    }

    fn indent(state: *State, pending: Pending) Error!void {
        assert(pending.columns <= std.math.maxInt(u32) / 2);

        const levels: u32 = @intCast(@max(pending.levels, 0));
        const repeat = if (state.page.tabs) 1 else state.page.indent_width;
        const unit = if (state.page.tabs) "\t" else " ";

        for (0..levels * repeat) |_| try state.out.push(unit);
        for (0..pending.columns) |_| try state.out.push(" ");

        state.column = state.indentation(pending.levels) + pending.columns;
    }

    fn indentation(state: *const State, levels: i32) u32 {
        assert(state.page.indent_width > 0);
        assert(@abs(levels) <= state.documents.nodes.count());

        return @as(u32, @intCast(@max(levels, 0))) * state.page.indent_width;
    }

    fn push(state: *State, pending: Pending) Error!void {
        assert(pending.handle.index() < state.documents.nodes.count());

        if (pending.handle.is_blank()) return;

        try state.printer.pending.pushed(pending);
    }

    fn write(state: *State, bytes: []const u8) Error!void {
        assert(bytes.len <= std.math.maxInt(u32));

        try state.out.push(bytes);

        state.column += @intCast(bytes.len);
    }
};

const Measure = union(enum) { settled: bool, width: u32 };
const columns_max = 64;
const newlines_max = 3;
const pending_per_element = 12;
const reserved_count = 2;

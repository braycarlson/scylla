const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const Options = @import("../print.zig").Options;

pub const Stream = struct {
    applied: u32,
    committing_disabled: bool,
    count: u32,
    delta: u32,
    disabled: ?u32,
    indents: ArrayType(Indent),
    indents_floor: u32,
    line_empty: bool,
    options: Options,
    out: *Buffer,
    probe: ?Probe,
    space_mode: ?u32,
    spaces: ArrayType(SpaceIndent),
    spaces_floor: u32,

    pub fn init(gpa: std.mem.Allocator, scope_count_max: u32) std.mem.Allocator.Error!Stream {
        assert(scope_count_max > 0);

        var indents = try ArrayType(Indent).init(gpa, scope_count_max);
        errdefer indents.deinit(gpa);

        const spaces = try ArrayType(SpaceIndent).init(gpa, scope_count_max);

        assert(indents.capacity() == spaces.capacity());

        return .{
            .applied = 0,
            .committing_disabled = false,
            .count = 0,
            .delta = delta_normal,
            .disabled = null,
            .indents = indents,
            .indents_floor = 0,
            .line_empty = true,
            .options = .default,
            .out = undefined,
            .probe = null,
            .space_mode = null,
            .spaces = spaces,
            .spaces_floor = 0,
        };
    }

    pub fn deinit(stream: *Stream, gpa: std.mem.Allocator) void {
        assert(stream.indents.capacity() == stream.spaces.capacity());
        assert(stream.indents.count() <= stream.indents.capacity());

        stream.spaces.deinit(gpa);
        stream.indents.deinit(gpa);
        stream.* = undefined;
    }

    pub fn reset(stream: *Stream, options: *const Options, out: *Buffer) void {
        assert(options.indent_width > 0);
        assert(out.empty());

        stream.applied = 0;
        stream.committing_disabled = false;
        stream.count = 0;
        stream.delta = delta_normal;
        stream.disabled = null;
        stream.indents.clear();
        stream.indents_floor = 0;
        stream.line_empty = true;
        stream.options = options.*;
        stream.out = out;
        stream.probe = null;
        stream.space_mode = null;
        stream.spaces.clear();
        stream.spaces_floor = 0;
    }

    fn indent_applied(stream: *Stream) error{Overflow}!void {
        if (!stream.line_empty) return;

        const indent_wanted = stream.indent_current();

        stream.applied = indent_wanted;
        stream.line_empty = false;

        if (stream.probe != null) return;
        if (stream.disabled != null) return;

        const width = stream.options.indent_width;

        if (stream.options.tabs) {
            try stream.repeated('\t', @divFloor(indent_wanted, delta_normal));
            try stream.repeated(' ', @divFloor(indent_wanted % delta_normal * width, delta_normal));
        } else {
            try stream.repeated(' ', @divFloor(indent_wanted * width, delta_normal));
        }

        assert(!stream.line_empty);
    }

    fn indent_current(stream: *const Stream) u32 {
        assert(stream.delta == delta_normal or stream.delta == delta_assembly);

        const count = stream.space_mode orelse stream.count;
        const columns = count * stream.delta;

        assert(columns >= count);

        return columns;
    }

    fn line_reset(stream: *Stream) void {
        assert(stream.indents.count() >= stream.indents_floor);

        stream.line_empty = true;

        if (stream.committing_disabled) return;

        const indents = stream.indents.slice()[stream.indents_floor..];
        if (indents.len == 0) return;

        const top = &indents[indents.len - 1];

        if (indents.len >= 2) {
            const under = &indents[indents.len - 2];
            const continues = under.scope == .after_equals and under.realized;
            const nested = continues and top.scope == .operation;
            if (nested) return;
        }

        const realized = &stream.indents.slice()[@max(top.base, stream.indents_floor)];
        if (realized.realized) return;

        realized.realized = true;
        stream.count += 1;
    }

    fn repeated(stream: *Stream, byte: u8, count: u32) error{Overflow}!void {
        assert(count < std.math.maxInt(u32));
        assert(stream.probe == null);
        assert(stream.disabled == null);

        for (0..count) |_| try stream.out.push_byte(byte);
    }

    pub fn delta_set(stream: *Stream, delta: u32) void {
        assert(delta == delta_normal or delta == delta_assembly);
        assert(stream.count * stream.delta % delta == 0);

        stream.count = @divFloor(stream.count * stream.delta, delta);
        stream.delta = delta;
    }

    pub fn is_line_over_indented(stream: *const Stream) bool {
        assert(stream.indents.count() >= stream.indents_floor);

        if (stream.line_empty) return false;
        return stream.applied > stream.indent_current();
    }

    pub fn dedent(stream: *Stream) void {
        assert(stream.indents.count() > stream.indents_floor);

        const popped = stream.indents.pop().?;

        if (popped.realized) {
            assert(stream.count > 0);

            stream.count -= 1;
        }
    }

    pub fn dedent_past_text(stream: *Stream) void {
        assert(stream.indents.count() >= stream.indents_floor);

        if (stream.indents.count() == stream.indents_floor) return;

        const spaces = stream.spaces.const_slice()[stream.spaces_floor..];
        const floor = if (spaces.len == 0) 0 else spaces[spaces.len - 1].count * stream.delta;
        if (floor >= stream.indent_current()) return;

        const top = &stream.indents.slice()[stream.indents.count() - 1];
        if (!top.realized) return;

        assert(stream.count > 0);

        top.realized = false;
        stream.count -= 1;
    }

    pub fn indent(stream: *Stream, scope: Scope) error{Overflow}!void {
        const index = stream.indents.count();

        assert(index >= stream.indents_floor);

        var base = index;

        if (index > stream.indents_floor) {
            const under = stream.indents.get(index - 1);
            const chained = scope == .field_access and under.scope == .field_access;

            if (chained) base = under.base;
        }

        try stream.indents.pushed(.{ .base = base, .realized = false, .scope = scope });
    }

    pub fn indent_forced(stream: *Stream) error{Overflow}!void {
        try stream.indent(.normal);

        stream.indent_last_forced();

        assert(stream.count > 0);
    }

    pub fn indent_last_forced(stream: *Stream) void {
        assert(stream.indents.count() > stream.indents_floor);

        const top = &stream.indents.slice()[stream.indents.count() - 1];
        if (top.realized) return;

        top.realized = true;
        stream.count += 1;
    }

    pub fn newline(stream: *Stream) error{Overflow}!void {
        if (stream.probe) |*probe| {
            probe.broken = true;
        } else if (stream.disabled == null) {
            try stream.out.push_byte('\n');
        } else {
            assert(stream.disabled.? <= std.math.maxInt(u32));
        }

        stream.line_reset();

        assert(stream.line_empty);
    }

    pub fn padding(stream: *Stream, count: u32) error{Overflow}!void {
        assert(count < std.math.maxInt(u32));
        assert(stream.probe == null);

        if (count == 0) return;

        try stream.indent_applied();

        assert(!stream.line_empty);

        if (stream.disabled != null) return;

        try stream.repeated(' ', count);
    }

    pub fn probe_end(stream: *Stream) Probe {
        const probe = stream.probe.?;

        assert(stream.indents.count() >= stream.indents_floor);

        stream.applied = probe.held.applied;
        stream.committing_disabled = probe.held.committing_disabled;
        stream.count = probe.held.count;
        stream.delta = probe.held.delta;
        stream.indents.truncate(stream.indents_floor);
        stream.indents_floor = probe.held.indents_floor;
        stream.line_empty = probe.held.line_empty;
        stream.probe = null;
        stream.space_mode = probe.held.space_mode;
        stream.spaces.truncate(stream.spaces_floor);
        stream.spaces_floor = probe.held.spaces_floor;

        assert(stream.indents.count() >= stream.indents_floor);

        return probe;
    }

    pub fn probe_start(stream: *Stream, start: ProbeStart) void {
        assert(stream.probe == null);
        assert(stream.indents.count() >= stream.indents_floor);

        stream.probe = .{
            .aligned = true,
            .broken = false,
            .held = .{
                .applied = stream.applied,
                .committing_disabled = stream.committing_disabled,
                .count = stream.count,
                .delta = stream.delta,
                .indents_floor = stream.indents_floor,
                .line_empty = stream.line_empty,
                .space_mode = stream.space_mode,
                .spaces_floor = stream.spaces_floor,
            },
            .width = 0,
        };

        stream.committing_disabled = false;
        stream.indents_floor = stream.indents.count();
        stream.space_mode = null;
        stream.spaces_floor = stream.spaces.count();

        if (start == .fresh) {
            stream.applied = 0;
            stream.count = 0;
            stream.delta = delta_normal;
            stream.line_empty = false;
        }
    }

    pub fn space_mode_end(stream: *Stream) void {
        assert(stream.spaces.count() >= stream.spaces_floor);

        stream.space_mode = null;
    }

    pub fn space_mode_start(stream: *Stream, mode: SpaceMode) void {
        assert(stream.spaces.count() >= stream.spaces_floor);

        if (stream.spaces.count() == stream.spaces_floor) return;

        const top = stream.spaces.get(stream.spaces.count() - 1);
        if (top.mode != mode) return;

        stream.space_mode = top.count;
    }

    pub fn space_pop(stream: *Stream) void {
        assert(stream.spaces.count() > stream.spaces_floor);

        _ = stream.spaces.pop().?;
    }

    pub fn space_push(stream: *Stream, mode: SpaceMode) error{Overflow}!void {
        assert(stream.spaces.count() >= stream.spaces_floor);

        try stream.spaces.pushed(.{ .count = stream.count, .mode = mode });
    }

    pub fn write(stream: *Stream, bytes: []const u8) error{Overflow}!void {
        assert(std.mem.findScalar(u8, bytes, '\n') == null);

        if (bytes.len == 0) return;

        try stream.indent_applied();

        if (stream.probe) |*probe| {
            probe.width += @intCast(bytes.len);

            for (bytes) |byte| {
                if (!std.ascii.isPrint(byte)) probe.aligned = false;
            }
        } else if (stream.disabled == null) {
            try stream.out.push(bytes);
        } else {
            assert(!stream.line_empty);
        }
    }

    pub fn write_line_raw(stream: *Stream, bytes: []const u8) error{Overflow}!void {
        assert(bytes.len > 0);
        assert(stream.probe == null);
        assert(stream.disabled != null);

        try stream.out.push(bytes);
        try stream.out.push_byte('\n');

        stream.disabled = null;
        stream.line_reset();
    }

    pub fn write_source(stream: *Stream, bytes: []const u8) error{Overflow}!void {
        assert(stream.probe == null);
        assert(stream.disabled != null);

        for (bytes) |byte| {
            switch (byte) {
                '\t' => for (0..delta_normal) |_| try stream.out.push_byte(' '),
                '\r' => {},
                else => try stream.out.push_byte(byte),
            }
        }
    }
};

pub const Probe = struct {
    aligned: bool,
    broken: bool,
    held: Held,
    width: u32,
};

pub const ProbeStart = enum { fresh, held };
pub const Scope = enum { after_equals, field_access, normal, operation };
pub const SpaceMode = enum { comma, semicolon };

const Held = struct {
    applied: u32,
    committing_disabled: bool,
    count: u32,
    delta: u32,
    indents_floor: u32,
    line_empty: bool,
    space_mode: ?u32,
    spaces_floor: u32,
};

const Indent = struct {
    base: u32,
    realized: bool,
    scope: Scope,
};

const SpaceIndent = struct {
    count: u32,
    mode: SpaceMode,
};

pub const delta_assembly: u32 = 2;
pub const delta_normal: u32 = 4;

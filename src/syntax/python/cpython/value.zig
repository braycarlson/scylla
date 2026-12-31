const std = @import("std");
const assert = std.debug.assert;
const grammar = @import("grammar.zig");
const NodeKind = grammar.NodeKind;
const Target = grammar.Target;

pub const Value = packed struct(u64) {
    kind: NodeKind,
    start: u24,
    payload: u32,

    pub const none: Value = .{ .kind = .none, .payload = 0, .start = 0 };
    pub const sequence_empty: Value = .{ .kind = .sequence, .payload = 0, .start = 0 };

    pub fn composed(kind: NodeKind, bounds: struct { composite: u32, start: u32 }) Value {
        assert(bounds.start <= std.math.maxInt(u24));
        assert(bounds.composite < std.math.maxInt(u32));

        const value: Value = .{
            .kind = kind,
            .payload = bounds.composite,
            .start = @intCast(bounds.start),
        };

        assert(value.is_composite());

        return value;
    }

    pub fn is_composite(value: Value) bool {
        return switch (value.kind) {
            .arguments, .comparison, .list, .sequence, .starred, .tuple => true,
            else => false,
        };
    }

    pub fn is_present(value: Value) bool {
        if (value.kind == .none) assert(value == none);

        return value.kind != .none;
    }

    pub fn spanning(kind: NodeKind, bounds: struct { end: u32, start: u32 }) Value {
        assert(bounds.start <= bounds.end);

        const value: Value = .{
            .kind = kind,
            .payload = bounds.end,
            .start = @intCast(bounds.start),
        };

        assert(!value.is_composite());

        return value;
    }
};

pub const Composite = struct {
    count: u32,
    end: u32,
    first: Value,
    has_bytes: bool,
    has_format: bool,
    has_text: bool,
    has_unpacking: bool,
    invalid: [Target.count]Value,
    last: Value,
    starred_count: u32,
    starred_last: Value,

    pub const empty: Composite = .{
        .count = 0,
        .end = 0,
        .first = .none,
        .has_bytes = false,
        .has_format = false,
        .has_text = false,
        .has_unpacking = false,
        .invalid = @splat(.none),
        .last = .none,
        .starred_count = 0,
        .starred_last = .none,
    };
};

pub const Composites = struct {
    count: u32,
    items: [composites_max]Composite,

    pub fn reset(composites: *Composites) void {
        composites.count = 1;
        composites.items[0] = .empty;
    }

    pub fn add(composites: *Composites, composite: *const Composite) error{Exhausted}!u32 {
        assert(composites.count > 0);

        if (composites.count == composites.items.len) return error.Exhausted;

        const index = composites.count;

        composites.items[index] = composite.*;
        composites.count += 1;

        return index;
    }

    pub fn at(composites: *const Composites, value: Value) *const Composite {
        assert(value.is_composite());
        assert(value.payload < composites.count);

        return &composites.items[value.payload];
    }

    pub fn append(composites: *const Composites, target: *Composite, item: Value) void {
        assert(item.is_present());

        if (target.count == 0) target.first = item;

        target.count += 1;
        target.end = composites.end_of(item);
        target.last = item;

        switch (item.kind) {
            .constant_bytes => target.has_bytes = true,
            .constant_string => target.has_text = true,
            .joined_string => {
                target.has_format = true;
                target.has_text = true;
            },
            .keyword_unpacking => target.has_unpacking = true,
            .starred => {
                target.starred_count += 1;
                target.starred_last = item;
            },
            else => {},
        }

        for (&target.invalid, std.enums.values(Target)) |*invalid, kind| {
            if (!invalid.is_present()) invalid.* = composites.invalid_target(item, kind);
        }
    }

    pub fn end_of(composites: *const Composites, value: Value) u32 {
        assert(value.is_present());

        if (value.is_composite()) return composites.at(value).end;

        return value.payload;
    }

    pub fn invalid_target(composites: *const Composites, value: Value, target: Target) Value {
        assert(value.is_present() or value == Value.none);

        const index = @backingInt(target);

        return switch (value.kind) {
            .attribute, .name, .none, .subscript => .none,
            .comparison => if (target == .loop) composites.at(value).invalid[index] else value,
            .list, .tuple => composites.at(value).invalid[index],
            .starred => if (target == .delete) value else composites.at(value).invalid[index],
            else => value,
        };
    }

    pub fn join(composites: *const Composites, target: *Composite, tail: Value) void {
        assert(tail.kind == .sequence);

        const items = composites.at(tail);

        if (items.count == 0) return;
        if (target.count == 0) target.first = items.first;

        target.count += items.count;
        target.end = items.end;
        target.has_bytes = target.has_bytes or items.has_bytes;
        target.has_format = target.has_format or items.has_format;
        target.has_text = target.has_text or items.has_text;
        target.has_unpacking = target.has_unpacking or items.has_unpacking;
        target.last = items.last;
        target.starred_count += items.starred_count;

        if (items.starred_count > 0) target.starred_last = items.starred_last;

        for (&target.invalid, items.invalid) |*invalid, other| {
            if (!invalid.is_present()) invalid.* = other;
        }
    }
};

const composites_max: u32 = 1 << 16;

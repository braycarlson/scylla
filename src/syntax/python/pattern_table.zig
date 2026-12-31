const std = @import("std");
const assert = std.debug.assert;
const Span = @import("../../stdx.zig").bounded.Span;

pub const CaptureTable = struct {
    slots: []Span,

    pub const Entry = struct {
        digest: u32,
        index: u32,
    };

    pub fn init(slots: []Span) CaptureTable {
        assert(slots.len > 0);
        assert(slots.len <= std.math.maxInt(u32));

        @memset(slots, .{ .offset = 0, .length = 0 });

        return .{ .slots = slots };
    }

    pub fn first(table: *const CaptureTable, digest: u64) ?u32 {
        assert(digest <= std.math.maxInt(u32));
        assert(table.slots.len > 0);

        return index_of(table.slots[bucket_of(table.slots, digest)].offset);
    }

    pub fn next(table: *const CaptureTable, index: u32) ?u32 {
        assert(index < table.slots.len);

        const found = index_of(table.slots[index].length);
        if (found) |earlier| assert(earlier < index);

        return found;
    }

    pub fn pop(table: *CaptureTable, entry: Entry) void {
        assert(entry.index < table.slots.len);

        const bucket = &table.slots[bucket_of(table.slots, entry.digest)];

        assert(bucket.offset == entry.index + 1);

        bucket.offset = table.slots[entry.index].length;
    }

    pub fn push(table: *CaptureTable, entry: Entry) void {
        assert(entry.index < table.slots.len);

        const bucket = &table.slots[bucket_of(table.slots, entry.digest)];

        assert(bucket.offset <= entry.index);

        table.slots[entry.index].length = bucket.offset;
        bucket.offset = entry.index + 1;
    }
};

pub const KeyTable = struct {
    slots: []Span,
    used: u32,

    pub const Probe = struct {
        digest: u32,
        slot: u32,

        pub fn step(probe: *Probe, table: *const KeyTable) void {
            assert(probe.slot < table.slots.len);

            probe.slot += 1;
            if (probe.slot == table.slots.len) probe.slot = 0;

            assert(probe.slot < table.slots.len);
        }
    };

    pub fn init(slots: []Span) KeyTable {
        assert(slots.len > 0);
        assert(slots.len <= std.math.maxInt(u32));

        @memset(slots, .{ .offset = 0, .length = 0 });

        return .{ .slots = slots, .used = 0 };
    }

    pub fn held(table: *const KeyTable, probe: Probe) ?Span {
        assert(probe.slot < table.slots.len);
        assert(table.used < table.slots.len);

        const span = table.slots[probe.slot];

        return if (span.length == 0) null else span;
    }

    pub fn insert(table: *KeyTable, probe: Probe, node: u32) void {
        assert(table.used + 1 < table.slots.len);
        assert(table.slots[probe.slot].length == 0);

        table.slots[probe.slot] = .{ .offset = node, .length = probe.digest };
        table.used += 1;
    }

    pub fn probe_of(table: *const KeyTable, digest: u64) Probe {
        assert(digest <= std.math.maxInt(u32));
        assert(table.slots.len > 0);

        const marked: u32 = @intCast(digest | 1);

        return .{ .digest = marked, .slot = bucket_of(table.slots, marked >> 1) };
    }
};

fn bucket_of(slots: []const Span, digest: u64) u32 {
    assert(digest <= std.math.maxInt(u32));
    assert(slots.len > 0);

    const bucket: u32 = @intCast(digest % slots.len);

    assert(bucket < slots.len);

    return bucket;
}

fn index_of(stored: u32) ?u32 {
    assert(stored < std.math.maxInt(u32));

    return if (stored == 0) null else stored - 1;
}
